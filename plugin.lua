-- Wawayomi KOReader Plugin
-- Registers a runtime menu entry in KOReader's main menu.

local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")
local config = require("wawayomi.config")
local first_run = require("wawayomi.first_run")
local SuwayomiMenu = require("wawayomi.menu")
local ui = require("wawayomi.ui")
local cbz_document = require("wawayomi.cbz_document")

local function show_main_menu()
    local menu
    if SuwayomiMenu and type(SuwayomiMenu.new) == "function" then
        menu = SuwayomiMenu:new()
    else
        ui.alert("Wawayomi UI menu is not supported on this KOReader build. Please provide KOReader version/logs for further analysis.")
        return
    end

    if menu and type(menu.open) == "function" then
        menu:open()
    else
        ui.alert("Wawayomi UI menu could not be opened. Please provide KOReader version/logs for further analysis.")
    end
end

local Suwayomi = WidgetContainer:extend{
    name = "wawayomi",
    is_doc_only = false,
}

function Suwayomi:init()
    if self.ui and self.ui.menu then
        self.ui.menu:registerToMainMenu(self)
    end
end

function Suwayomi:addToMainMenu(menu_items)
    menu_items.wawayomi = {
        text = _("Wawayomi"),
        -- Put it near search-oriented entries when possible.
        sorting_hint = "search",
        callback = function()
            show_main_menu()
        end,
    }
end

return Suwayomi
