-- Suwayomi network client helper.
-- Provides GET/POST wrappers with TLS policy control and normalized errors.

local config = require("suwayomi.config")
local json_codec = require("suwayomi.json_codec")

local M = {}

-- Normalize errors into consistent structure
local function normalize_error(err, code)
    local t = {
        message = tostring(err or "Unknown error"),
        type = "unknown",
        status_code = code,
    }

    if type(err) == "string" then
        if err:match("timeout") then
            t.type = "timeout"
        elseif err:match("certificate") or err:match("tls") or err:match("ssl") then
            t.type = "tls"
        elseif tonumber(code) and tonumber(code) >= 400 then
            t.type = "http"
        else
            t.type = "network"
        end
    end

    return t
end

local function build_url(path, query)
    local base = config.get_server_url() or ""
    if base == "" then
        return nil, "Base URL is not configured"
    end

    -- Strip trailing slash from base
    if base:sub(-1) == "/" then
        base = base:sub(1, -2)
    end

    if not path or path == "" then
        path = "/"
    elseif path:sub(1, 1) ~= "/" then
        path = "/" .. path
    end

    local url = base .. path
    if query and type(query) == "table" then
        local parts = {}
        for k, v in pairs(query) do
            if v ~= nil then
                table.insert(parts, tostring(k) .. "=" .. tostring(v))
            end
        end
        if #parts > 0 then
            url = url .. "?" .. table.concat(parts, "&")
        end
    end
    return url
end

local function get_tls_options()
    local unsafe = config.is_unsafe_tls_enabled()
    return {
        verify = unsafe and "none" or "peer",
        options = "all",
    }
end

local function do_request(method, url, body, headers)
    headers = headers or {}
    local response_body = {}
    local status_code
    local ok, err
    local scheme = tostring(url or ""):match("^(https?)://")

    -- Prefer KOReader's internal http API, if present.
    local http_ok, http = pcall(require, "koreader.http")
    if http_ok and type(http) == "table" and http.request then
        local opts = {
            method = method,
            url = url,
            headers = headers,
            body = body,
            tls = get_tls_options(),
            timeout = 15,
        }

        local res, status = http.request(opts)
        if res then
            status_code = status
            response_body = res
            ok = true
        else
            ok = false
            err = status
        end

        return ok, response_body, status_code, normalize_error(err, status_code)
    end

    -- Fallback transport based on URL scheme.
    local https_ok, https = pcall(require, "ssl.https")
    local http_ok2, socket_http = pcall(require, "socket.http")
    local ltn12_ok, ltn12 = pcall(require, "ltn12")

    if ltn12_ok and scheme == "http" and http_ok2 and type(socket_http) == "table" and type(socket_http.request) == "function" then
        local req = {
            method = method,
            url = url,
            sink = ltn12.sink.table(response_body),
            timeout = 15,
            headers = headers,
        }

        if body then
            req.source = ltn12.source.string(body)
            headers["Content-Length"] = tostring(#body)
        end

        local res, status = socket_http.request(req)
        if res == 1 or res == true then
            ok = true
        else
            ok = false
            err = status
        end
        status_code = tonumber(status)
        return ok, table.concat(response_body), status_code, normalize_error(err, status_code)
    end

    if ltn12_ok and scheme == "https" and https_ok and type(https) == "table" and type(https.request) == "function" then
        local req = {
            method = method,
            url = url,
            sink = ltn12.sink.table(response_body),
            protocol = "any",
            verify = get_tls_options().verify,
            options = get_tls_options().options,
            timeout = 15,
        }

        if body then
            req.source = ltn12.source.string(body)
            headers["Content-Length"] = tostring(#body)
        end

        req.headers = headers

        local res, status, hdr = https.request(req)
        if res == 1 or res == true then
            ok = true
        else
            ok = false
            err = status
        end
        status_code = tonumber(status)
        return ok, table.concat(response_body), status_code, normalize_error(err, status_code)
    end

    return false, nil, nil, normalize_error("No suitable HTTP client available for URL scheme", nil)
end

local function build_api_v1(path, query)
    if not path then
        path = ""
    end
    if path:sub(1, 1) ~= "/" then
        path = "/" .. path
    end
    return build_url("/api/v1" .. path, query)
end

function M.build_api_v1_url(path, query)
    return build_api_v1(path, query)
end

function M.get_raw(path, query)
    local url, err = build_url(path, query)
    if not url then
        return false, nil, nil, normalize_error(err)
    end
    return do_request("GET", url, nil, { ["Accept"] = "application/json" })
end

function M.get(path, query)
    local url, err = build_api_v1(path, query)
    if not url then
        return false, nil, nil, normalize_error(err)
    end
    return do_request("GET", url, nil, { ["Accept"] = "application/json" })
end

function M.post(path, body, headers)
    local url, err = build_api_v1(path)
    if not url then
        return false, nil, nil, normalize_error(err)
    end

    headers = headers or {}
    headers["Content-Type"] = headers["Content-Type"] or "application/json"
    return do_request("POST", url, body, headers)
end

function M.download(url)
    -- Fetch raw bytes from a URL. Returns string data.
    local ok, res, status, err = do_request("GET", url, nil, { ["Accept"] = "*/*" })
    if not ok then
        return false, nil, status, err
    end
    -- If response is table (chunks), concat into string.
    if type(res) == "table" then
        res = table.concat(res)
    end
    return true, res, status, nil
end

function M.graphql(query, variables)
    if not json_codec.available() then
        return false, nil, nil, normalize_error("JSON module not available", nil)
    end

    local payload = {
        query = query,
        variables = variables or {},
    }
    local body, enc_err = json_codec.encode(payload)
    if not body then
        return false, nil, nil, normalize_error("Failed to encode GraphQL payload: " .. tostring(enc_err), nil)
    end

    local url, err = build_url("/api/graphql")
    if not url then
        return false, nil, nil, normalize_error(err)
    end

    local ok, res, status, http_err = do_request("POST", url, body, { ["Content-Type"] = "application/json" })
    if not ok then
        return false, nil, status, http_err
    end

    local parsed, dec_err = json_codec.decode(res)
    if not parsed then
        return false, nil, status, normalize_error("Failed to parse GraphQL response", status)
    end

    if parsed and parsed.errors and #parsed.errors > 0 then
        return false, parsed.errors, status, normalize_error(parsed.errors[1].message or "GraphQL error", status)
    end

    return true, parsed.data, status, nil
end

function M.health_check()
    -- Probe a stable endpoint on the documented REST API surface.
    local ok, body, status, err = M.get("/settings/about")
    if not ok then
        -- Auth-protected servers may respond with auth errors while still being reachable.
        if status == 401 or status == 403 then
            return true, nil
        end
        return false, err
    end
    if status and status >= 200 and status < 500 then
        return true, nil
    end
    return false, normalize_error("Unexpected status", status)
end

function M.get_transport_diagnostics()
    local base = config.get_server_url() or ""
    local scheme = tostring(base):match("^(https?)://") or "<none>"
    local ok_http = pcall(require, "socket.http")
    local ok_https = pcall(require, "ssl.https")
    local ok_kh = pcall(require, "koreader.http")
    local json_provider = json_codec.provider_name() or "<none>"
    return string.format(
        "base_url=%s\nscheme=%s\nmodule.koreader.http=%s\nmodule.socket.http=%s\nmodule.ssl.https=%s\njson.provider=%s",
        tostring(base),
        tostring(scheme),
        tostring(ok_kh),
        tostring(ok_http),
        tostring(ok_https),
        tostring(json_provider)
    )
end

return M
