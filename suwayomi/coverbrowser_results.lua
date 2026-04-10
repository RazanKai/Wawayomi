-- CoverBrowser-backed mosaic/list results browser for Suwayomi source pages.

local Menu = require("ui/widget/menu")
local UIManager = require("ui/uimanager")
local _ = require("gettext")
local logger = require("logger")

local bookinfo_bridge = require("suwayomi.coverbrowser_bookinfo_bridge")

local M = {}

local function load_coverbrowser_modules()
    local out = {}
    out.ok_bookinfo, out.BookInfoManager = pcall(require, "bookinfomanager")
    out.ok_covermenu, out.CoverMenu = pcall(require, "covermenu")
    out.ok_listmenu, out.ListMenu = pcall(require, "listmenu")
    out.ok_mosaicmenu, out.MosaicMenu = pcall(require, "mosaicmenu")

    out.available = out.ok_bookinfo and out.ok_covermenu and out.ok_listmenu and out.ok_mosaicmenu
    return out
end

local function build_virtual_filepath(source_id, manga_id)
    return string.format("/suwayomi/%s/%s.swy", tostring(source_id or "source"), tostring(manga_id or "manga"))
end

local function to_virtual_item(source, manga)
    local file = build_virtual_filepath(source and source.id, manga and manga.id)
    return {
        text = tostring(manga.title or "<untitled>"),
        author = tostring(manga.author or ""),
        file = file,
        is_file = true,
        mandatory = "",
        suwayomi_manga = manga,
        suwayomi_source = source,
    }, file
end

local function apply_coverbrowser_enhancements(browser, display_mode)
    local BookInfoManager = browser.BookInfoManager
    local CoverMenu = browser.CoverMenu
    local ListMenu = browser.ListMenu
    local MosaicMenu = browser.MosaicMenu

    -- Method replacement strategy: CoverMenu updateItems + Mosaic/List recalc/build.
    local original_updateItems = CoverMenu.updateItems
    browser.updateItems = function(cover_menu_self, select_number, no_recalculate_dimen)
        if cover_menu_self.item_table and #cover_menu_self.item_table > 0 and cover_menu_self.perpage and cover_menu_self.perpage > 0 then
            local expected_page_num = math.ceil(#cover_menu_self.item_table / cover_menu_self.perpage)
            if cover_menu_self.page_num ~= expected_page_num then
                no_recalculate_dimen = false
            end
        end
        return original_updateItems(cover_menu_self, select_number, no_recalculate_dimen)
    end

    local original_onCloseWidget = CoverMenu.onCloseWidget
    browser.onCloseWidget = function()
        if original_onCloseWidget then
            original_onCloseWidget(browser)
        end
    end

    browser.nb_cols_portrait = BookInfoManager:getSetting("nb_cols_portrait") or 3
    browser.nb_rows_portrait = BookInfoManager:getSetting("nb_rows_portrait") or 3
    browser.nb_cols_landscape = BookInfoManager:getSetting("nb_cols_landscape") or 4
    browser.nb_rows_landscape = BookInfoManager:getSetting("nb_rows_landscape") or 2
    browser.files_per_page = BookInfoManager:getSetting("files_per_page") or 8

    browser.display_mode = display_mode
    browser.display_mode_type = (display_mode and display_mode:gsub("_.*", "")) or "mosaic"

    if browser.display_mode_type == "mosaic" then
        local original_mosaic_recalculate = MosaicMenu._recalculateDimen
        browser._recalculateDimen = function(...)
            local result = original_mosaic_recalculate(browser, ...)
            browser.page_num = math.max(1, browser.page_num or 0)
            return result
        end
        browser._updateItemsBuildUI = MosaicMenu._updateItemsBuildUI
        browser._do_cover_images = display_mode ~= "mosaic_text"
        browser._do_center_partial_rows = true
    else
        local original_list_recalculate = ListMenu._recalculateDimen
        browser._recalculateDimen = function(...)
            local result = original_list_recalculate(browser, ...)
            browser.page_num = math.max(1, browser.page_num or 0)
            return result
        end
        browser._updateItemsBuildUI = ListMenu._updateItemsBuildUI
        browser._do_cover_images = display_mode ~= "list_only_meta"
        browser._do_filename_only = display_mode == "list_image_filename"
    end

    browser._do_hint_opened = true
end

function M.show(opts)
    local cb = load_coverbrowser_modules()
    if not cb.available then
        return false, "CoverBrowser modules unavailable"
    end

    local installed = bookinfo_bridge.install()
    if not installed then
        return false, "BookInfo bridge unavailable"
    end

    local source = opts.source
    local kind = opts.kind
    local fetch_page = opts.fetch_page
    local on_manga_select = opts.on_manga_select

    local Browser = Menu:extend{
        title_shrink_font_to_fit = true,
        has_coverbrowser = true,
        BookInfoManager = cb.BookInfoManager,
        CoverMenu = cb.CoverMenu,
        ListMenu = cb.ListMenu,
        MosaicMenu = cb.MosaicMenu,
        _page = 1,
        _items_by_file = {},
        catalog_title = tostring((source and source.name) or "Source") .. " - " .. tostring(kind),
    }

    function Browser:_build_items(mangas, has_next)
        local items = {}
        local reg = {}

        for _, manga in ipairs(mangas or {}) do
            local item, file = to_virtual_item(source, manga)
            table.insert(items, item)
            reg[file] = {
                title = manga.title,
                author = manga.author,
                description = manga.description,
                cover_url = manga.cover,
                pages = manga.page_count,
                source_id = source and source.id,
                manga_id = manga.id,
            }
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

        self._items_by_file = reg
        bookinfo_bridge.register_items(reg)
        return items
    end

    function Browser:_load_page(page)
        local mangas, has_next, err = fetch_page(page)
        if err then
            UIManager:show(require("ui/widget/infomessage"):new{ text = tostring(err.message or err) })
            mangas = {}
            has_next = false
        end
        local items = self:_build_items(mangas, has_next)
        self.item_table = items
        self._page = page
    end

    function Browser:getBookInfo(filepath)
        local meta = self._items_by_file and self._items_by_file[filepath]
        if meta then
            return {
                been_opened = false,
                pages = tonumber(meta.pages) or 0,
                title = meta.title or "",
                authors = meta.author or "",
                percent_finished = nil,
                status = nil,
            }
        end
        return { been_opened = false }
    end

    function Browser:init()
        self:_load_page(1)

        local display_mode = self.BookInfoManager:getSetting("filemanager_display_mode")
        if not display_mode or display_mode == "" then
            display_mode = "mosaic_image"
        end

        apply_coverbrowser_enhancements(self, display_mode)
        Menu.init(self)
    end

    function Browser:onMenuSelect(item)
        if item.suwayomi_nav == "back" then
            UIManager:close(self)
            return true
        end
        if item.suwayomi_nav == "next" then
            self:_load_page(self._page + 1)
            self:updateItems(1, false)
            return true
        end
        if item.suwayomi_nav == "prev" then
            self:_load_page(math.max(1, self._page - 1))
            self:updateItems(1, false)
            return true
        end
        if item.suwayomi_manga and on_manga_select then
            on_manga_select(item.suwayomi_manga, item.suwayomi_source)
            return true
        end
        return true
    end

    local browser = Browser:new{}
    UIManager:show(browser)
    return true, nil
end

return M
