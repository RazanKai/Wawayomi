-- Suwayomi Favorites UI for KOReader
-- Displays manga that the user has added to their Suwayomi library (inLibrary = true).

local ok_api, api = pcall(require, "wawayomi.api")
local ok_ui, ui = pcall(require, "wawayomi.ui")
local ok_cover_cache, cover_cache = pcall(require, "wawayomi.cover_cache")
local ok_manga_info, MangaInfoWidget = pcall(require, "wawayomi.widgets.MangaInfoWidget")
local ok_uimanager, UIManager = pcall(require, "ui/uimanager")
local ok_logger, logger = pcall(require, "logger")
if not ok_logger then logger = { warn = function() end } end
local ok_gettext, _ = pcall(require, "gettext")
if not ok_gettext then _ = function(s) return s end end

local MenuCustom = require("wawayomi.widgets.MenuCustom")
local MenuItemGrid = require("wawayomi.widgets.MenuItemGrid")

local M = {}

local function show_alert(message)
    if ok_ui and ui and type(ui.alert) == "function" then
        ui.alert(message)
    else
        print("[wawayomi/favorites] " .. tostring(message))
    end
end

-- Open the MangaInfoWidget for a given manga, following catalog.lua's open_manga_menu pattern.
local function open_manga_info(manga)
    if not ok_manga_info then
        show_alert(_("Unable to open manga detail: MangaInfoWidget not available."))
        return
    end
    if not ok_uimanager then
        show_alert(_("Unable to open manga detail: UIManager not available."))
        return
    end

    if ok_api and api and type(api.fetch_manga_detail) == "function" then
        local enriched, detail_err = api.fetch_manga_detail(manga.id)
        if enriched then
            manga = enriched
        elseif detail_err then
            logger.warn("[wawayomi/favorites] fetch_manga_detail failed:", tostring(detail_err.message or detail_err))
        end
    end

    local source_stub = { id = manga.source_id or "" }

    local info_widget = MangaInfoWidget:new {
        title = manga.title or _("Manga"),
        source = source_stub,
        manga = manga,
        on_view_chapters = nil,
    }

    UIManager:show(info_widget)
end

function M.show_favorites()
    if not ok_uimanager then
        show_alert(_("Favorites UI is not supported on this KOReader build."))
        return
    end

    if not ok_api then
        show_alert(_("Favorites: API module unavailable."))
        return
    end

    local mangas, err = api.list_library_manga()

    if err then
        show_alert(_("Failed to load favorites: ") .. tostring(err.message or err))
        return
    end

    local FavoritesMenu = MenuCustom:extend {
        grid_columns = 3,
    }

    function FavoritesMenu:_build_items(manga_list)
        local items = {}
        local uncached = {}

        if not manga_list or #manga_list == 0 then
            table.insert(items, {
                text = _("No favorites yet. Tap \xe2\x99\xa5 on a manga to add it here."),
                enabled = false,
            })
        else
            for _, manga in ipairs(manga_list) do
                local cover_path = nil
                if ok_cover_cache and cover_cache then
                    cover_path = cover_cache:get_cover_path(manga.source_id, manga.id)
                end
                if not cover_path and manga.cover ~= nil and manga.cover ~= "" then
                    table.insert(uncached, manga)
                end
                table.insert(items, {
                    text = tostring(manga.title or "<untitled>"),
                    manga_cover = cover_path,
                    wawayomi_manga = manga,
                })
            end

            if #uncached > 0 and ok_cover_cache and cover_cache and ok_uimanager then
                local menu_ref = self
                local function download_next(i)
                    if i > #uncached then return end
                    local manga = uncached[i]
                    local ok_dl = cover_cache:download_cover(manga.cover, manga.source_id, manga.id)
                    if ok_dl then
                        local path = cover_cache:get_cover_path(manga.source_id, manga.id)
                        for _, item in ipairs(menu_ref.item_table) do
                            if item.wawayomi_manga and item.wawayomi_manga.id == manga.id then
                                item.manga_cover = path
                                break
                            end
                        end
                        menu_ref:updateItems(MenuItemGrid, menu_ref.page, false)
                    end
                    UIManager:scheduleIn(0, function() download_next(i + 1) end)
                end
                UIManager:scheduleIn(0, function() download_next(1) end)
            end
        end

        table.insert(items, {
            text = _("Back"),
            wawayomi_nav = "back",
        })

        return items
    end

    function FavoritesMenu:init()
        self.title = _("Favorites")
        self.item_table = self:_build_items(mangas)
        MenuCustom.init(self)
        self:updateItems(MenuItemGrid, 1, false)
    end

    function FavoritesMenu:onMenuSelect(item)
        if item.wawayomi_nav == "back" then
            UIManager:close(self)
            return true
        end
        if item.wawayomi_manga then
            open_manga_info(item.wawayomi_manga)
            return true
        end
        return true
    end

    UIManager:show(FavoritesMenu:new())
end

return M
