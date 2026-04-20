-- JSON codec compatibility wrapper for KOReader plugin runtime.
-- Tries multiple common JSON libraries and exposes stable encode/decode helpers.

local M = {}

local provider = nil

local function init_provider()
    if provider then
        return provider
    end

    local ok_json, json = pcall(require, "json")
    if ok_json and type(json) == "table" and type(json.decode) == "function" and type(json.encode) == "function" then
        provider = {
            name = "json",
            encode = function(v) return json.encode(v) end,
            decode = function(s) return json.decode(s) end,
        }
        return provider
    end

    local ok_rapid, rapidjson = pcall(require, "rapidjson")
    if ok_rapid and type(rapidjson) == "table" and type(rapidjson.decode) == "function" and type(rapidjson.encode) == "function" then
        provider = {
            name = "rapidjson",
            encode = function(v) return rapidjson.encode(v) end,
            decode = function(s) return rapidjson.decode(s) end,
        }
        return provider
    end

    local ok_cjsafe, cjson_safe = pcall(require, "cjson.safe")
    if ok_cjsafe and type(cjson_safe) == "table" and type(cjson_safe.decode) == "function" and type(cjson_safe.encode) == "function" then
        provider = {
            name = "cjson.safe",
            encode = function(v)
                local out, err = cjson_safe.encode(v)
                if not out then
                    error(err or "cjson.safe encode failed")
                end
                return out
            end,
            decode = function(s)
                local out, err = cjson_safe.decode(s)
                if out == nil and err then
                    error(err)
                end
                return out
            end,
        }
        return provider
    end

    local ok_cj, cjson = pcall(require, "cjson")
    if ok_cj and type(cjson) == "table" and type(cjson.decode) == "function" and type(cjson.encode) == "function" then
        provider = {
            name = "cjson",
            encode = function(v) return cjson.encode(v) end,
            decode = function(s) return cjson.decode(s) end,
        }
        return provider
    end

    local ok_dk, dkjson = pcall(require, "dkjson")
    if ok_dk and type(dkjson) == "table" and type(dkjson.decode) == "function" and type(dkjson.encode) == "function" then
        provider = {
            name = "dkjson",
            encode = function(v)
                local out, err = dkjson.encode(v)
                if not out then
                    error(err or "dkjson encode failed")
                end
                return out
            end,
            decode = function(s)
                local out, _, err = dkjson.decode(s)
                if err then
                    error(err)
                end
                return out
            end,
        }
        return provider
    end

    local ok_lj, lunajson = pcall(require, "lunajson")
    if ok_lj and type(lunajson) == "table" and type(lunajson.decode) == "function" and type(lunajson.encode) == "function" then
        provider = {
            name = "lunajson",
            encode = function(v) return lunajson.encode(v) end,
            decode = function(s) return lunajson.decode(s) end,
        }
        return provider
    end

    provider = {
        name = nil,
        encode = nil,
        decode = nil,
    }
    return provider
end

function M.available()
    local p = init_provider()
    return p and p.name ~= nil
end

function M.provider_name()
    local p = init_provider()
    return p and p.name or nil
end

function M.encode(value)
    local p = init_provider()
    if not p or not p.encode then
        return nil, "JSON module not available"
    end
    local ok, out = pcall(p.encode, value)
    if not ok then
        return nil, tostring(out)
    end
    return out, nil
end

function M.decode(raw)
    local p = init_provider()
    if not p or not p.decode then
        return nil, "JSON module not available"
    end
    local ok, out = pcall(p.decode, raw)
    if not ok then
        return nil, tostring(out)
    end
    return out, nil
end

return M
