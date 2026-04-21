-- Suwayomi menu UI for KOReader.
-- Uses KOReader's widget menu system for reliable on-device interaction.

local ok_menu, BaseMenu = pcall(require, "ui/widget/menu")
local ok_uimanager, UIManager = pcall(require, "ui/uimanager")
local ok_gettext, _ = pcall(require, "gettext")

local catalog = require("wawayomi.catalog")
local settings = require("wawayomi.settings")
local first_run = require("wawayomi.first_run")
local config = require("wawayomi.config")
local ui = require("wawayomi.ui")
local ok_fav, favorites = pcall(require, "wawayomi.favorites")

-- Fallback translations
if not ok_gettext then
    _ = function(s) return s end
end

local function unsupportedUI()
    ui.alert("Suwayomi UI menu is not supported on this KOReader build. Please provide KOReader version/logs for further analysis.")
end

if not ok_menu or not ok_uimanager then
    -- UI menu modules not available; provide a no-op menu that alerts.
    local StubMenu = {}
    function StubMenu:new()
        return setmetatable({}, { __index = StubMenu })
    end

    function StubMenu:open()
        unsupportedUI()
    end

    return StubMenu
end

local SuwayomiMenu = BaseMenu:extend({})

function SuwayomiMenu:init()
    self.title = _("Suwayomi")
    self.item_table = {
        {
            text = _("Browse sources"),
            callback = function()
                if not config.is_configured() then
                    first_run.ensure_configured(function(ok)
                        if ok then
                            catalog.show_catalog_menu_fallback()
                        end
                    end)
                    return
                end
                catalog.show_catalog_menu_fallback()
            end,
        },
        {
            text = _("Settings"),
            callback = function()
                settings.show_settings()
            end,
        },
        {
            text = _("Favorites"),
            callback = function()
                if ok_fav then
                    favorites.show_favorites()
                end
            end,
        },
        {
            text = _("Exit"),
            callback = function()
                UIManager:close(self)
            end,
        },
    }

    BaseMenu.init(self)
end

function SuwayomiMenu:open()
    UIManager:show(self)
end

return SuwayomiMenu
