-- Suwayomi KOReader Plugin
-- Registers a runtime menu entry in KOReader's main menu.

local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")
local config = require("suwayomi.config")
local first_run = require("suwayomi.first_run")
local SuwayomiMenu = require("suwayomi.menu")
local ui = require("suwayomi.ui")

local function show_main_menu()
    -- Sanity check: ensure the plugin activation path is visible on device.
    ui.alert("Suwayomi plugin activated. If no UI appears, check KOReader logs.")

    local menu
    if SuwayomiMenu and type(SuwayomiMenu.new) == "function" then
        menu = SuwayomiMenu:new()
    else
        ui.alert("Suwayomi UI menu is not supported on this KOReader build. Please provide KOReader version/logs for further analysis.")
        return
    end

    if menu and type(menu.open) == "function" then
        menu:open()
    else
        ui.alert("Suwayomi UI menu could not be opened. Please provide KOReader version/logs for further analysis.")
    end
end

local Suwayomi = WidgetContainer:extend{
    name = "suwayomi",
    is_doc_only = false,
}

function Suwayomi:init()
    if self.ui and self.ui.menu then
        self.ui.menu:registerToMainMenu(self)
    end
end

function Suwayomi:addToMainMenu(menu_items)
    menu_items.suwayomi = {
        text = _("Suwayomi"),
        -- Put it near search-oriented entries when possible.
        sorting_hint = "search",
        callback = function()
            show_main_menu()
        end,
    }
end

return Suwayomi
