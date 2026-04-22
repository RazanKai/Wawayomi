-- Settings UI for Suwayomi KOReader plugin.
-- Provides an action to update the configured server URL.

local ok_menu, BaseMenu = pcall(require, "ui/widget/menu")
local ok_uimanager, UIManager = pcall(require, "ui/uimanager")
local ok_gettext, _ = pcall(require, "gettext")

local config = require("wawayomi.config")
local net = require("wawayomi.net")
local ui = require("wawayomi.ui")

if not ok_gettext then
    _ = function(s) return s end
end

local function unsupported_ui()
    ui.alert("Settings menu is not supported on this KOReader build.")
end

local M = {}

function M.show_settings()
    if not ok_menu or not ok_uimanager then
        unsupported_ui()
        return
    end

    local SettingsMenu = BaseMenu:extend({})

    function SettingsMenu:refreshItems()
        local current = config.get_server_url()
        local tls_mode = config.is_unsafe_tls_enabled() and "(unsafe TLS enabled)" or "(strict TLS)"
        local configured_state = config.is_configured() and "yes" or "no"
        local hijack_mode = config.is_reader_filemanager_hijack_enabled() and _("enabled") or _("disabled")

        self.item_table = {
            {
                text = _("Configured") .. ": " .. configured_state,
                enabled = false,
            },
            {
                text = _("Current URL") .. ": " .. tostring(current ~= "" and current or "<empty>"),
                enabled = false,
            },
            {
                text = _("TLS mode") .. ": " .. tls_mode,
                enabled = false,
            },
            {
                text = _("Edit server URL"),
                callback = function()
                    ui.input("Enter new Suwayomi base URL:", config.get_server_url(), function(updated)
                        local normalized = updated and (updated:match("^%s*(.-)%s*$") or "") or ""
                        if normalized == "" then
                            return
                        end
                        if not normalized:match("^https?://") then
                            ui.alert("URL must start with http:// or https://")
                            return
                        end

                        local ok = config.set_server_url(normalized)
                        local read_back = config.get_server_url()
                        if ok and read_back and read_back == normalized then
                             ui.alert("Saved Suwayomi server URL: " .. read_back)
                             self:refreshItems()
                        else
                            local backend = config.get_backend_type and config.get_backend_type() or "unknown"
                            local diag = config.get_persistence_diagnostics and config.get_persistence_diagnostics() or "no diagnostics"
                            ui.alert("Failed to persist server URL (backend: " .. backend .. ").\n\n" .. diag)
                        end
                    end)
                end,
            },
            {
                text = _("Toggle TLS verification"),
                callback = function()
                    local enabled = config.is_unsafe_tls_enabled()
                    config.set_unsafe_tls_enabled(not enabled)
                    local mode = config.is_unsafe_tls_enabled() and "UNSAFE (no cert validation)" or "STRICT (validate certificates)"
                     ui.alert("TLS mode set to: " .. mode)
                     self:refreshItems()
                end,
            },
            {
                text = _("Reader file-cabinet hijack") .. ": " .. hijack_mode,
                callback = function()
                    local enabled = config.is_reader_filemanager_hijack_enabled()
                    config.set_reader_filemanager_hijack_enabled(not enabled)
                    local mode = config.is_reader_filemanager_hijack_enabled() and _("enabled") or _("disabled")
                     ui.alert(_("Reader file-cabinet hijack") .. ": " .. mode)
                     self:refreshItems()
                end,
            },
            {
                text = _("Check connection"),
                callback = function()
                    local ok, err = net.health_check()
                    if ok then
                        ui.alert("Success: Suwayomi reachable.")
                    else
                        ui.alert("Failure: " .. (err and err.message or "Unknown"))
                    end
                end,
            },
            {
                text = _("Diagnostics"),
                callback = function()
                    local pdiag = config.get_persistence_diagnostics and config.get_persistence_diagnostics() or "Persistence diagnostics unavailable"
                    local ndiag = net.get_transport_diagnostics and net.get_transport_diagnostics() or "Transport diagnostics unavailable"
                    ui.alert(pdiag .. "\n\n" .. ndiag)
                end,
            },
            {
                text = _("Back"),
                callback = function()
                    UIManager:close(self)
                end,
            },
        }

        if self.item_group then
            if self.updateItems then
                self:updateItems()
            else
                UIManager:setDirty("partial")
            end
        end
    end

    function SettingsMenu:init()
        self.title = _("Suwayomi Settings")
        self:refreshItems()
        BaseMenu.init(self)
    end

    local menu = SettingsMenu:new()
    UIManager:show(menu)
end

return M
