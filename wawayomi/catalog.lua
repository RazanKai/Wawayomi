-- Suwayomi Source Catalog UI for KOReader
-- Provides a lightweight source browsing experience with a global search entry.

local api = require("wawayomi.api")
local results_menu = require("wawayomi.results_menu")
local MangaInfoWidget = require("wawayomi.widgets.MangaInfoWidget")
local reading_session = require("wawayomi.reading_session")
local ui = require("wawayomi.ui")
local logger = require("logger")
local ok_cfg, config = pcall(require, "wawayomi.config")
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
            self.context = self.context or {}
            self.title = _("Chapters")
            self.item_table = {}

            table.insert(self.item_table, {
                text = _("Sort Chapters"),
                callback = function()
                    local sort_options = {
                        { label = _("Date (newest)"), value = "date_newest" },
                        { label = _("Date (oldest)"), value = "date_oldest" },
                                                { label = _("Chapter number"), value = "chapter_number" },
                    }

                    local SortMenu = BaseMenu:extend({})
                    function SortMenu:init()
                        self.title = _("Sort Chapters")
                        self.item_table = {}

                        for _, opt in ipairs(sort_options) do
                            local opt_val = opt
                            table.insert(self.item_table, {
                                text = opt.label,
                                callback = function()
                                    if ok_config and config and type(config.set_chapter_sort) == "function" then
                                        config.set_chapter_sort(opt_val.value)
                                    end
                                    UIManager:close(self)
                                    UIManager:close(self.parent)
                                    open_chapters_menu(self.parent.context)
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

                    local sort_menu = SortMenu:new{ parent = self }
                    UIManager:show(sort_menu)
                end,
            })

            
            table.insert(self.item_table, {
                text = _("Filter Scanlators"),
                callback = function()
                    local unique_scans = {}
                    local scan_list = {}
                    for _, chap in ipairs(chapters or {}) do
                        local scan_name = (type(chap) == "table" and chap.scanlator) or ""
                        if scan_name == "" then scan_name = "Unknown" end
                        if not unique_scans[scan_name] then
                            unique_scans[scan_name] = true
                            table.insert(scan_list, scan_name)
                        end
                    end
                    table.sort(scan_list)

                    local FilterMenu = BaseMenu:extend({})
                    function FilterMenu:init()
                        self.title = _("Filter Scanlators")
                        self.item_table = {}
                        local excluded = {}
                        if ok_config and config and type(config.get_excluded_scanlators) == "function" then
                            excluded = config.get_excluded_scanlators()
                        end

                        for _, scan_name in ipairs(scan_list) do
                            local s_name = scan_name
                            local prefix = excluded[s_name] and "[X] " or "[ ] "
                            table.insert(self.item_table, {
                                text = prefix .. s_name,
                                callback = function()
                                    if ok_config and config and type(config.toggle_excluded_scanlator) == "function" then
                                        config.toggle_excluded_scanlator(s_name)
                                    end
                                    UIManager:close(self)
                                    UIManager:close(self.parent)
                                    open_chapters_menu(self.parent.context)
                                end
                            })
                        end
                        table.insert(self.item_table, { text = _("Back"), callback = function() UIManager:close(self) end })
                        BaseMenu.init(self)
                    end
                    UIManager:show(FilterMenu:new{ parent = self })
                end,
            })

table.insert(self.item_table, {
                text = _("---"),
                enabled = false,
            })

            
            local excluded = {}
            if ok_config and config and type(config.get_excluded_scanlators) == "function" then
                excluded = config.get_excluded_scanlators()
            end
            local filtered_chapters = {}
            for _, chap in ipairs(chapters or {}) do
                local scan_name = (type(chap) == "table" and chap.scanlator) or ""
                if scan_name == "" then scan_name = "Unknown" end
                if not excluded[scan_name] then
                    table.insert(filtered_chapters, chap)
                end
            end

            for _, chap in ipairs(filtered_chapters) do
                local scanlator_str = ""
                if type(chap) == "table" and chap.scanlator and chap.scanlator ~= "" then
                    scanlator_str = string.format(" [%s]", chap.scanlator)
                end
                local label = string.format("%s (%.2f)%s", chap.title or "<chapter>", tonumber(chap.number) or 0, scanlator_str)
                table.insert(self.item_table, {
                    text = label,
                    callback = function()
                        local ok, open_err = reading_session.open_chapter({
                            source_id = context.source_id,
                            manga_id = context.manga_id,
                            chapter = chap,
                            chapters = filtered_chapters,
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

        UIManager:show(ChaptersMenu:new{ context = context })
    end

    local function open_manga_menu(source, manga)
        local enriched, detail_err = api.fetch_manga_detail(manga.id)
        if enriched then
            manga = enriched
        elseif detail_err then
            logger.warn("[wawayomi] open_manga_menu failed to enrich:", tostring(detail_err.message or detail_err))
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
    local language_filter = (ok_cfg and config and type(config.get_language_filter) == "function" and config.get_language_filter()) or ""
    local sources, fetch_err = api.list_sources()
    if sources and type(sources) == "table" then
        sort_sources(sources)
    end

    local function show_global_search(initial_query, sources)
        local query = initial_query or ""

        local function search_and_render()
            local result = api.faux_global_search(sources or {}, query)
            if not result then
                show_alert("Global search failed: unexpected nil result")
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
                                    local mangas, hasNext_or_err = api.fetch_source_manga(grp.source.id, "SEARCH", target_page, query)
                                    if not mangas then
                                        return nil, nil, hasNext_or_err
                                    end
                                    return mangas, hasNext_or_err, nil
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
                search_and_render()
            end)
            return
        end

        search_and_render()
    end

    local function open_source_list_menu()
        local display_sources = {}
        if sources and type(sources) == "table" then
            display_sources = filter_sources(sources, filter)
        end

        -- Apply language filter after name filter.
        if language_filter ~= "" then
            local filtered = {}
            for _, src in ipairs(display_sources) do
                if (src.language or ""):lower() == language_filter:lower() then
                    filtered[#filtered + 1] = src
                end
            end
            display_sources = filtered
        end

        local SourcesMenu = BaseMenu:extend({})
        function SourcesMenu:init()
            local title = _("Suwayomi Source Catalog")
            if language_filter ~= "" then
                title = title .. " [" .. language_filter .. "]"
            end
            self.title = title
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
                        show_global_search(query, display_sources)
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
                text = _("Filter by language"),
                callback = function()
                    -- Collect unique non-empty language values from the full unfiltered source list.
                    local lang_set = {}
                    local lang_list = {}
                    if sources and type(sources) == "table" then
                        for _, src in ipairs(sources) do
                            local lang = src.language or ""
                            if lang ~= "" and not lang_set[lang] then
                                lang_set[lang] = true
                                lang_list[#lang_list + 1] = lang
                            end
                        end
                    end
                    table.sort(lang_list)

                    local sources_menu_self = self
                    local LangMenu = BaseMenu:extend({})
                    function LangMenu:init()
                        self.title = _("Filter by language")
                        self.item_table = {}

                        -- "All" option clears the language filter.
                        table.insert(self.item_table, {
                            text = _("All"),
                            callback = function()
                                language_filter = ""
                                if ok_cfg and config and type(config.set_language_filter) == "function" then
                                    config.set_language_filter(language_filter)
                                end
                                UIManager:close(self)
                                UIManager:close(sources_menu_self)
                                open_source_list_menu()
                            end,
                        })

                        for _, lang in ipairs(lang_list) do
                            local lang_val = lang
                            table.insert(self.item_table, {
                                text = lang_val,
                                callback = function()
                                    language_filter = lang_val
                                    if ok_cfg and config and type(config.set_language_filter) == "function" then
                                        config.set_language_filter(language_filter)
                                     UIManager:setDirty("partial")
                                    end
                                    UIManager:close(self)
                                    UIManager:close(sources_menu_self)
                                    open_source_list_menu()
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

                    UIManager:show(LangMenu:new())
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

local M = {}
M.show_catalog_menu_fallback = function()
    reading_session.on_plugin_open()
    return show_catalog_menu_fallback()
end
return M
