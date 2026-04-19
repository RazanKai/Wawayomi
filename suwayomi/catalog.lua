-- Suwayomi Source Catalog UI for KOReader
-- Provides a lightweight source browsing experience with a global search entry.

local api = require("suwayomi.api")
local results_menu = require("suwayomi.results_menu")
local MangaInfoWidget = require("suwayomi.widgets.MangaInfoWidget")
local reading_session = require("suwayomi.reading_session")
local ui = require("suwayomi.ui")
local logger = require("logger")
local ok_menu, BaseMenu = pcall(require, "ui/widget/menu")
local ok_uimanager, UIManager = pcall(require, "ui/uimanager")
local ok_gettext, _ = pcall(require, "gettext")

-- Forward declarations for helpers used by menu fallback.
local sort_sources
local filter_sources

if not ok_gettext then
    _ = function(s) return s end
end

local function show_alert(message)
    ui.alert(message)
end

local function show_catalog_menu_fallback()
    if not ok_menu or not ok_uimanager then
        show_alert("Unable to show source catalog selection UI on this device. Please check KOReader build/API support and logs.")
        return
    end

    local function open_chapters_menu(context)
        local chapters, ch_err = api.fetch_chapters(context.manga_id)
        if ch_err then
            show_alert("Failed to load chapters: " .. tostring(ch_err.message or ch_err))
            return
        end
        if not chapters or #chapters == 0 then
            show_alert("No chapters available for this manga.")
            return
        end

        local ChaptersMenu = BaseMenu:extend({})
        function ChaptersMenu:init()
            self.title = _("Chapters")
            self.item_table = {}

            for _, chap in ipairs(chapters or {}) do
                local label = string.format("%s (%.2f)", chap.title or "<chapter>", chap.number or 0)
                table.insert(self.item_table, {
                    text = label,
                    callback = function()
                        local ok, open_err = reading_session.open_chapter({
                            source_id = context.source_id,
                            manga_id = context.manga_id,
                            chapter = chap,
                            chapters = chapters,
                            on_return_callback = function()
                                open_chapters_menu(context)
                            end,
                        })
                        if not ok then
                            show_alert("Failed to open chapter: " .. tostring(open_err and open_err.message or open_err))
                            return
                        end
                    end,
                })
            end

            table.insert(self.item_table, {
                text = _("Back"),
                callback = function()
                    UIManager:close(self)
                end,
            })

            BaseMenu.init(self)
        end

        UIManager:show(ChaptersMenu:new())
    end

    local function open_manga_menu(source, manga)
        local enriched, detail_err = api.fetch_manga_detail(manga.id)
        if enriched then
            manga = enriched
        elseif detail_err then
            logger.warn("[suwayomi] open_manga_menu failed to enrich:", tostring(detail_err.message or detail_err))
        end

        local ctx = {
            manga_id = manga.id,
            source_id = source.id,
            source_name = source.name,
            title = manga.title,
            cover = manga.cover,
            author = manga.author,
            artist = manga.artist,
            genre = manga.genre,
            status = manga.status,
            description = manga.description,
        }

        local info_widget = MangaInfoWidget:new {
            title = manga.title or _("Manga"),
            source = source,
            manga = manga,
            on_view_chapters = function()
                open_chapters_menu(ctx)
            end,
        }

        UIManager:show(info_widget)
    end

    local function open_source_results_menu(source, kind, page)
        local function launch_results(search_query)
            local ok, err = results_menu.show({
                source = source,
                kind = kind,
                fetch_page = function(target_page)
                    return api.fetch_source_manga(source.id, kind, target_page, search_query, nil)
                end,
                on_manga_select = function(manga, src)
                    open_manga_menu(src or source, manga)
                end,
            })

            if not ok then
                show_alert("Cover mosaic unavailable: " .. tostring(err or "unknown") .. "\nFalling back to simple menu.")
            end
        end

        if kind == "SEARCH" then
            ui.input("Search query:", "", function(value)
                local q = value and (value:match("^%s*(.-)%s*$") or "") or ""
                if q == "" then
                    show_alert("Search cancelled: no query entered.")
                    return
                end
                launch_results(q)
            end)
            return
        end

        launch_results(nil)
    end

    local function open_source_action_menu(source)
        local SourceMenu = BaseMenu:extend({})
        function SourceMenu:init()
            self.title = _("Source")
            self.item_table = {
                {
                    text = _("Popular"),
                    callback = function()
                        open_source_results_menu(source, "POPULAR", 1)
                    end,
                },
                {
                    text = _("Latest"),
                    callback = function()
                        open_source_results_menu(source, "LATEST", 1)
                    end,
                },
                {
                    text = _("Search"),
                    callback = function()
                        open_source_results_menu(source, "SEARCH", 1)
                    end,
                },
                {
                    text = _("Back"),
                    callback = function()
                        UIManager:close(self)
                    end,
                },
            }
            BaseMenu.init(self)
        end

        UIManager:show(SourceMenu:new())
    end

    local filter = ""
    local sources, fetch_err = api.list_sources()
    if sources and type(sources) == "table" then
        sort_sources(sources)
    end

    local function open_source_list_menu()
        local display_sources = {}
        if sources and type(sources) == "table" then
            display_sources = filter_sources(sources, filter)
        end

        local SourcesMenu = BaseMenu:extend({})
        function SourcesMenu:init()
            self.title = _("Suwayomi Source Catalog")
            self.item_table = {}

            if fetch_err then
                table.insert(self.item_table, {
                    text = _("Error fetching sources: ") .. tostring(fetch_err.message or fetch_err),
                    enabled = false,
                })
            elseif not sources or #sources == 0 then
                table.insert(self.item_table, {
                    text = _("No sources available."),
                    enabled = false,
                })
            end

            table.insert(self.item_table, {
                text = _("Global Search"),
                callback = function()
                    ui.input(_("Global Search query (cross-source):"), "", function(value)
                        local query = value and (value:match("^%s*(.-)%s*$") or "") or ""
                        if query == "" then
                            show_alert(_("Global search cancelled: no query entered."))
                            return
                        end
                        UIManager:close(self)
                        show_global_search(query)
                    end)
                end,
            })

            table.insert(self.item_table, {
                text = _("Filter sources"),
                callback = function()
                    ui.input("Filter sources by name (leave empty to clear):", filter, function(value)
                        filter = value or ""
                        UIManager:close(self)
                        open_source_list_menu()
                    end)
                end,
            })

            table.insert(self.item_table, {
                text = _("Refresh sources"),
                callback = function()
                    sources, fetch_err = api.list_sources()
                    if sources and type(sources) == "table" then
                        sort_sources(sources)
                    end
                    UIManager:close(self)
                    open_source_list_menu()
                end,
            })

            for _, src in ipairs(display_sources) do
                table.insert(self.item_table, {
                    text = string.format("%s (%s)", src.name or "<unknown>", src.language or "??"),
                    callback = function()
                        open_source_action_menu(src)
                    end,
                })
            end

            table.insert(self.item_table, {
                text = _("Back"),
                callback = function()
                    UIManager:close(self)
                end,
            })

            BaseMenu.init(self)
        end

        UIManager:show(SourcesMenu:new())
    end

    open_source_list_menu()
end

local function choose_from_list(title, message, items)
    return ui.select(title, message, items)
end

sort_sources = function(sources)
    table.sort(sources, function(a, b)
        local a_name = (a and a.name) or ""
        local b_name = (b and b.name) or ""
        return a_name:lower() < b_name:lower()
    end)
end

filter_sources = function(sources, filter)
    if not filter or filter == "" then
        return sources
    end

    local lower = filter:lower()
    local out = {}
    for _, s in ipairs(sources) do
        local name = (s.name or "")
        if name:lower():find(lower, 1, true) then
            table.insert(out, s)
        end
    end
    return out
end

local function parse_selection(selected, items, mapping)
    if not selected then
        return nil
    end

    -- Some dialog implementations return the selected index (number) instead of the string.
    if type(selected) == "number" and items[selected] then
        return mapping[selected]
    end

    -- If the selection matches an entry exactly, map it.
    for i, item in ipairs(items) do
        if item == selected then
            return mapping[i]
        end
    end

    -- Try numeric prefix parsing (fallback for dialogs where selection may include a number).
    local num = tonumber((selected or ""):match("^%s*(%d+)%s*"))
    if num and items[num] then
        return mapping[num]
    end

    return nil
end

local function parse_filter_input(input)
    if not input or input == "" then
        return nil
    end

    local json_ok, json = pcall(require, "json")
    if json_ok and type(json.decode) == "function" then
        local ok, parsed = pcall(json.decode, input)
        if ok and type(parsed) == "table" then
            return parsed
        end
    end

    -- Fallback: parse key=value pairs separated by commas.
    local out = {}
    for pair in input:gmatch("([^,]+)") do
        local k, v = pair:match("^%s*([^=]+)%s*=%s*(.-)%s*$")
        if k and v then
            out[k] = v
        end
    end

    if next(out) == nil then
        return nil
    end
    return out
end

local function show_global_search(initial_query)
    local query = initial_query or ""
    local page = 1

    local function search_and_render()
        local result, err = api.global_search(query, page)
        if not result then
            show_alert("Global search failed: " .. tostring(err and err.message or "Unknown error"))
            return
        end
        if not result.supported then
            show_alert("Global search not supported by your Suwayomi server.")
            return
        end

        local GlobalSearchMenu = BaseMenu:extend({})

        function GlobalSearchMenu:init()
            self.title = _("Global Search")
            self.item_table = {}

            table.insert(self.item_table, {
                text = _("New search"),
                callback = function()
                    UIManager:close(self)
                    ui.input(_("Global Search query (cross-source):"), query, function(value)
                        local new_query = value and (value:match("^%s*(.-)%s*$") or "") or ""
                        if new_query == "" then
                            show_alert(_("Global search cancelled: no query entered."))
                            return
                        end
                        query = new_query
                        page = 1
                        search_and_render()
                    end)
                end,
            })

            table.insert(self.item_table, {
                text = _("Refresh"),
                callback = function()
                    UIManager:close(self)
                    search_and_render()
                end,
            })

            if page > 1 then
                table.insert(self.item_table, {
                    text = _("< Previous page"),
                    callback = function()
                        UIManager:close(self)
                        page = math.max(1, page - 1)
                        search_and_render()
                    end,
                })
            end

            if result.hasNext then
                table.insert(self.item_table, {
                    text = _("Next page >"),
                    callback = function()
                        UIManager:close(self)
                        page = page + 1
                        search_and_render()
                    end,
                })
            end

            table.insert(self.item_table, {
                text = _("Back"),
                callback = function()
                    UIManager:close(self)
                end,
            })

            table.insert(self.item_table, {
                text = _("---"),
                enabled = false,
            })

            for _, grp in ipairs(result.groups or {}) do
                local src_name = (grp.source and (grp.source.name or grp.source.id)) or "<unknown>"
                local count = grp.mangas and #grp.mangas or 0
                local label = string.format("%s — %d result%s", src_name, count, (count == 1 and "" or "s"))
                table.insert(self.item_table, {
                    text = label,
                    callback = function()
                        UIManager:close(self)
                        local ok, err = results_menu.show({
                            source = grp.source,
                            kind = query,
                            fetch_page = function(target_page)
                                local refreshed, refresh_err = api.global_search(query, target_page)
                                if not refreshed then
                                    return nil, nil, refresh_err
                                end
                                if not refreshed.supported then
                                    return {}, false, { message = _("Global search unsupported by your Suwayomi server.") }
                                end

                                local selected_group
                                for _, g in ipairs(refreshed.groups or {}) do
                                    if g.source and grp.source and g.source.id == grp.source.id then
                                        selected_group = g
                                        break
                                    end
                                end
                                if not selected_group then
                                    return {}, false, { message = _("Source group not found on refreshed page.") }
                                end
                                return selected_group.mangas or {}, selected_group.hasNext, nil
                            end,
                            on_manga_select = function(manga, src)
                                open_manga_menu(src or grp.source, manga)
                            end,
                        })
                        if not ok then
                            show_alert("Failed to show search results: " .. tostring(err or "unknown"))
                        end
                    end,
                })
            end

            if #result.groups == 0 then
                table.insert(self.item_table, {
                    text = _("No results"),
                    enabled = false,
                })
            end

            BaseMenu.init(self)
        end

        UIManager:show(GlobalSearchMenu:new())
    end

    if query == "" then
        ui.input(_("Global Search query (cross-source):"), "", function(value)
            local new_query = value and (value:match("^%s*(.-)%s*$") or "") or ""
            if new_query == "" then
                show_alert(_("Global search cancelled: no query entered."))
                return
            end
            query = new_query
            page = 1
            search_and_render()
        end)
        return
    end

    search_and_render()
end

local M = {}
M.show_catalog_menu_fallback = function()
    reading_session.on_plugin_open()
    return show_catalog_menu_fallback()
end
return M
