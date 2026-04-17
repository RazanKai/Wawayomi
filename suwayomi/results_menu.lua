-- Results menu using custom Menu subclass for mosaic display.

local MenuCustom = require("suwayomi.widgets.MenuCustom")
local MenuItemGrid = require("suwayomi.widgets.MenuItemGrid")
local UIManager = require("ui/uimanager")
local _ = require("gettext")
local logger = require("logger")

local cover_cache = require("suwayomi.cover_cache")

local M = {}

function M.show(opts)
    local source = opts.source
    local kind = opts.kind
    local fetch_page = opts.fetch_page
    local on_manga_select = opts.on_manga_select

    local ResultsMenu = MenuCustom:extend{
        title_shrink_font_to_fit = true,
        grid_columns = 3,  -- For mosaic grid
        _page = 1,
        catalog_title = tostring((source and source.name) or "Source") .. " - " .. tostring(kind),
    }

    function ResultsMenu:_build_items(mangas, has_next)
        local items = {}
        local uncached = {}

        for _, manga in ipairs(mangas or {}) do
            local cover_path = cover_cache:get_cover_path(source and source.id, manga.id)
            if not cover_path and manga.cover then
                -- Defer download; show placeholder now and refresh after.
                table.insert(uncached, manga)
            end
            table.insert(items, {
                text = tostring(manga.title or "<untitled>"),
                manga_cover = cover_path,
                suwayomi_manga = manga,
                suwayomi_source = source,
            })
        end

        if #uncached > 0 then
            local function download_next(i)
                if i > #uncached then return end
                local manga = uncached[i]
                local ok, err = cover_cache:download_cover(manga.cover, source and source.id, manga.id)
                if ok then
                    local path = cover_cache:get_cover_path(source and source.id, manga.id)
                    for _, item in ipairs(self.item_table) do
                        if item.suwayomi_manga and item.suwayomi_manga.id == manga.id then
                            item.manga_cover = path
                            break
                        end
                    end
                    self:updateItems(MenuItemGrid, self.page, false)
                else
                    logger.warn("Cover download failed for manga", manga.id, tostring(err))
                end
                UIManager:scheduleIn(0, function() download_next(i + 1) end)
            end
            UIManager:scheduleIn(0, function() download_next(1) end)
        end

        if has_next then
            table.insert(items, {
                text = _("Next page >"),
                suwayomi_nav = "next",
            })
        end
        if self._page > 1 then
            table.insert(items, {
                text = _("< Previous page"),
                suwayomi_nav = "prev",
            })
        end
        if #items == 0 then
            table.insert(items, {
                text = _("(No results)"),
                enabled = false,
            })
        end
        table.insert(items, {
            text = _("Back"),
            suwayomi_nav = "back",
        })

        return items
    end

    function ResultsMenu:_load_page(page)
        local mangas, has_next, err = fetch_page(page)
        if err then
            UIManager:show(require("ui/widget/infomessage"):new{ text = tostring(err.message or err) })
            return false
        end

        if type(mangas) ~= "table" then
            mangas = {}
        end

        if page > 1 and #mangas == 0 and not has_next then
            UIManager:show(require("ui/widget/infomessage"):new{ text = _("No more pages.") })
            return false
        end

        local items = self:_build_items(mangas, has_next)
        self.item_table = items
        self._page = page
        return true
    end

    function ResultsMenu:init()
        self:_load_page(1)
        MenuCustom.init(self)
        self:updateItems(MenuItemGrid, 1, false)
    end

    function ResultsMenu:onMenuSelect(item)
        if item.suwayomi_nav == "back" then
            UIManager:close(self)
            return true
        end
        if item.suwayomi_nav == "next" then
            if self:_load_page(self._page + 1) then
                self.page = 1
                self:updateItems(MenuItemGrid, 1, false)
            end
            return true
        end
        if item.suwayomi_nav == "prev" then
            if self:_load_page(math.max(1, self._page - 1)) then
                self.page = 1
                self:updateItems(MenuItemGrid, 1, false)
            end
            return true
        end
        if item.suwayomi_manga and on_manga_select then
            on_manga_select(item.suwayomi_manga, item.suwayomi_source)
            return true
        end
        return true
    end

    local menu = ResultsMenu:new{}
    UIManager:show(menu)
    return true, nil
end

return M