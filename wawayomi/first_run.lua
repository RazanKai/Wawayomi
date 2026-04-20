-- First-run flow for Suwayomi KOReader plugin.
-- Prompts the user to enter the Suwayomi base URL and stores it.

local config = require("wawayomi.config")
local ui = require("wawayomi.ui")

-- Minimal URL validation for first-run.
local function validate_url(url)
    if type(url) ~= "string" then
        return false
    end
    url = url:match("^%s*(.-)%s*$") or ""

    -- Accept hostnames, IPs and optional ports/paths.
    -- Examples: http://suwayomi:4567, https://192.168.1.10, https://example.com/path
    return url:match("^https?://[%w%-%.%[%]:]+") ~= nil
end

local function show_input_dialog(prompt, default)
    return ui.input(prompt, default)
end

local function show_alert(message)
    ui.alert(message)
end

local M = {}

--- Ensure the plugin has a configured server URL.
--- Calls `callback(ok)` when done (ok is true if configured).
function M.ensure_configured(callback)
    if config.is_configured() then
        if callback then
            callback(true)
        end
        return
    end

    show_alert("Suwayomi is not configured. Please enter your Suwayomi server URL.")

    show_input_dialog("Enter Suwayomi base URL (e.g. https://suwayomi.local):", config.get_server_url(), function(value)
        local normalized = value and (value:match("^%s*(.-)%s*$") or "") or ""

        if normalized == "" then
            show_alert("Suwayomi server URL is required to use the plugin.")
            if callback then callback(false) end
            return
        end

        if not validate_url(normalized) then
            show_alert("Invalid URL. Ensure it starts with http:// or https:// and includes a host (hostname, IP, or domain).")
            if callback then callback(false) end
            return
        end

        local ok = config.set_server_url(normalized)
        local read_back = config.get_server_url()
        if ok and read_back and read_back == normalized then
            show_alert("Saved Suwayomi server URL: " .. read_back)
            if callback then callback(true) end
            return
        end

        local backend = config.get_backend_type and config.get_backend_type() or "unknown"
        show_alert("Failed to persist server URL (backend: " .. backend .. "). Please check storage permissions.")
        if callback then callback(false) end
    end)
end

function M.show_first_run()
    M.ensure_configured()
end

return M
