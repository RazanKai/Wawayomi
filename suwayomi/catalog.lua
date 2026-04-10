-- Suwayomi Source Catalog UI for KOReader
-- Provides a lightweight source browsing experience with a global search entry.

local api = require("suwayomi.api")
local cover_results = require("suwayomi.coverbrowser_results")
local pipeline = require("suwayomi.chapter_pipeline")
local ui = require("suwayomi.ui")
local ok_menu, BaseMenu = pcall(require, "ui/widget/menu")
local ok_uimanager, UIManager = pcall(require, "ui/uimanager")
local ok_gettext, _ = pcall(require, "gettext")

-- Forward declarations for helpers used by menu fallback.
local sort_sources
local filter_sources
local prompt_input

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

    local function open_chapters_menu(context, page)
        page = page or 1
        local chapters, has_next, ch_err = api.get_chapter_list(context.manga_id, page)
        if ch_err then
            show_alert("Failed to load chapters: " .. tostring(ch_err.message or ch_err))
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
                        local result, err = pipeline.prepare_chapter_assets(context.manga_id, chap.id)
                        if not result then
                            show_alert("Failed to prepare chapter: " .. tostring(err and err.message or err))
                            return
                        end
                        local ok, open_err = pipeline.open_assets_in_reader(result)
                        if not ok then
                            show_alert("Failed to open chapter: " .. tostring(open_err and open_err.message or open_err))
                            pipeline.cleanup_temp_dir(result.dir)
                        end
                    end,
                })
            end

            if page > 1 then
                table.insert(self.item_table, {
                    text = _("< Previous page"),
                    callback = function()
                        UIManager:close(self)
                        open_chapters_menu(context, page - 1)
                    end,
                })
            end
            if has_next then
                table.insert(self.item_table, {
                    text = _("Next page >"),
                    callback = function()
                        UIManager:close(self)
                        open_chapters_menu(context, page + 1)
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
        local ctx = {
            manga_id = manga.id,
            source_id = source.id,
            source_name = source.name,
            title = manga.title,
            cover = manga.cover,
            author = manga.author,
            status = manga.status,
        }

        local MangaMenu = BaseMenu:extend({})
        function MangaMenu:init()
            self.title = _("Manga")
            self.item_table = {
                { text = _("Title") .. ": " .. tostring(manga.title or "<unknown>"), enabled = false },
                { text = _("Author") .. ": " .. tostring(manga.author or ""), enabled = false },
                { text = _("Status") .. ": " .. tostring(manga.status or ""), enabled = false },
                {
                    text = _("View chapters"),
                    callback = function()
                        open_chapters_menu(ctx, 1)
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

        UIManager:show(MangaMenu:new())
    end

    local function open_source_results_menu(source, kind, page)
        local function launch_results(search_query)
            local ok, err = cover_results.show({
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
                text = _("Exit"),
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

prompt_input = function(prompt, default)
    return ui.input(prompt, default)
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

local function build_menu_items(sources, filter)
    local items = {}
    local mapping = {}

    local function add(item_label, payload)
        table.insert(items, item_label)
        table.insert(mapping, payload)
    end

    add("Global Search", { type = "global_search" })
    local filter_label = "Filter sources"
    if filter and filter ~= "" then
        filter_label = filter_label .. " (current: " .. filter .. ")"
    end
    add(filter_label, { type = "filter" })
    add("Refresh sources", { type = "refresh" })
    add("Exit", { type = "exit" })

    -- Separator for readability (not selectable in dialogs that present only selectable items)
    add("---", { type = "separator" })

    if #sources == 0 then
        add("(No sources available)", { type = "empty" })
    else
        for i, src in ipairs(sources) do
            local title = string.format("%s (%s)", src.name or "<unknown>", src.language or "??")
            add(title, { type = "source", source = src })
        end
    end

    return items, mapping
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

local function render_manga_entry(manga, view_mode)
    local title = manga.title or "<untitled>"
    local author = (manga.author and manga.author ~= "") and (" — " .. manga.author) or ""
    local cover = manga.cover or manga.thumbnailUrl or ""
    local cover_label = cover ~= "" and "[Cover]" or "[No cover]"

    if view_mode == "mosaic" then
        return string.format("%s %s%s", cover_label, title, author)
    end

    -- list view: include more metadata inline
    local status = manga.status and (#manga.status > 0 and " | " .. manga.status or "") or ""
    return string.format("%s %s%s%s", cover_label, title, author, status)
end

local function build_manga_context(manga, source)
    return {
        manga_id = manga and manga.id,
        source_id = source and source.id,
        source_name = (source and (source.name or source.id)) or nil,
        title = manga and manga.title,
        cover = manga and (manga.cover or manga.thumbnailUrl),
        author = manga and manga.author,
        status = manga and manga.status,
    }
end

local function show_manga_detail(context)
    if not context or not context.manga_id then
        show_alert("Cannot show manga detail: missing manga ID.")
        return
    end

    local detail, err = api.get_manga_detail(context.manga_id)
    if not detail then
        show_alert("Failed to load manga details: " .. tostring(err and err.message or "Unknown"))
        return
    end

    local page = 1
    while true do
        local cover = detail.thumbnailUrl or detail.cover or context.cover or ""
        local cover_line = cover ~= "" and ("Cover: " .. cover) or "Cover: (none)"
        local author = detail.author or ""
        local artist = detail.artist or ""
        local genre = detail.genre or ""
        local status = detail.status or ""

        local metadata_lines = {}
        table.insert(metadata_lines, "Source: " .. (context.source_name or "<unknown>"))
        if author ~= "" then
            table.insert(metadata_lines, "Author: " .. author)
        end
        if artist ~= "" then
            table.insert(metadata_lines, "Artist: " .. artist)
        end
        if genre ~= "" then
            table.insert(metadata_lines, "Genre: " .. genre)
        end
        if status ~= "" then
            table.insert(metadata_lines, "Status: " .. status)
        end

        local header = string.format(
            "%s\n%s\n\n%s\n\n%s",
            detail.title or "<unknown>",
            cover_line,
            table.concat(metadata_lines, " | "),
            detail.description or "(No description)"
        )

        local choices = {"View chapters", "Back"}
        local choice = choose_from_list("Manga Detail", header, choices)
        if not choice or choice == "Back" then
            return
        end

        if choice == "View chapters" then
            while true do
                local chapters, has_next, ch_err = api.get_chapter_list(context.manga_id, page)
                if ch_err then
                    show_alert("Failed to load chapters: " .. tostring(ch_err.message or ch_err))
                    break
                end

                local items = {}
                local mapping = {}
                local function add(label, payload)
                    table.insert(items, label)
                    table.insert(mapping, payload)
                end

                for _, chap in ipairs(chapters or {}) do
                    local label = string.format("%s (%.2f)", chap.title or "<chapter>", chap.number or 0)
                    add(label, { type = "chapter", chapter = chap })
                end

                if page > 1 then
                    add("< Previous page", { type = "prev" })
                end
                if has_next then
                    add("Next page >", { type = "next" })
                end
                add("Back", { type = "back" })

                local choice2 = choose_from_list("Chapters", "Select a chapter to view or navigate pages.", items)
                local action = parse_selection(choice2, items, mapping)
                if not action or action.type == "back" then
                    break
                end
                if action.type == "next" then
                    page = page + 1
                    goto continue_chapters
                end
                if action.type == "prev" then
                    if page > 1 then
                        page = page - 1
                    end
                    goto continue_chapters
                end
                if action.type == "chapter" then
                    local chapter = action.chapter
                    local result, err = pipeline.prepare_chapter_assets(context.manga_id, chapter.id)
                    if not result then
                        show_alert("Failed to prepare chapter: " .. tostring(err and err.message or err))
                    else
                        local ok, open_err = pipeline.open_assets_in_reader(result)
                        if not ok then
                            show_alert("Failed to open chapter: " .. tostring(open_err and open_err.message or open_err))
                            pipeline.cleanup_temp_dir(result.dir)
                        else
                            show_alert(
                                string.format(
                                    "Chapter opened successfully (%d pages). Temporary assets stored at %s.",
                                    result.count,
                                    result.dir
                                )
                            )
                        end
                    end
                end

                ::continue_chapters::
            end
        end
    end
end

local function show_manga_list(title, manga_list, page, has_next, view_mode, source_context)
    local items = {}
    local mapping = {}

    local function add(label, payload)
        table.insert(items, label)
        table.insert(mapping, payload)
    end

    local list_items = {}
    for _, manga in ipairs(manga_list or {}) do
        table.insert(list_items, manga)
    end

    local local_has_next = has_next
    local display_page = page or 1

    if view_mode == "mosaic" then
        local page_size = 6
        local start_idx = (display_page - 1) * page_size + 1
        local end_idx = math.min(display_page * page_size, #list_items)
        local slice = {}
        for i = start_idx, end_idx do
            if list_items[i] then
                table.insert(slice, list_items[i])
            end
        end
        list_items = slice

        -- Determine if there is a next mosaic page within the current result set.
        local total_pages = math.ceil(#(manga_list or {}) / page_size)
        local_has_next = display_page < total_pages
    end

    for _, manga in ipairs(list_items) do
        local line = render_manga_entry(manga, view_mode)
        add(line, { type = "manga", manga = manga, context = build_manga_context(manga, source_context) })
    end

    if #items == 0 then
        add("(No results)", { type = "empty" })
    end

    if display_page and display_page > 1 then
        add("< Previous page", { type = "prev" })
    end
    if local_has_next then
        add("Next page >", { type = "next" })
    end

    add("Back", { type = "back" })

    local choice = choose_from_list(title, "Select a manga to view details or navigate pages.", items)
    local action = parse_selection(choice, items, mapping)
    return action
end

local function show_source_detail(source)
    local tab = "Popular"
    local view_mode = "list"
    local page = 1
    local query = ""
    local filters = nil

    while true do
        local message = string.format(
            "Source: %s (%s)\nTab: %s | View: %s | Page: %d",
            source.name or "<unknown>",
            source.language or "??",
            tab,
            view_mode,
            page
        )

        local choice = choose_from_list(
            "Source Detail",
            message,
            {"Toggle view", "Popular", "Latest", "Search", "Back"}
        )

        if choice == "Back" or not choice then
            return
        end

        if choice == "Toggle view" then
            view_mode = (view_mode == "list") and "mosaic" or "list"
            goto continue
        end

        if choice == "Popular" or choice == "Latest" then
            tab = choice
            query = ""
            filters = nil
            page = 1
        elseif choice == "Search" then
            tab = "Search"
            page = 1
            query = prompt_input("Search query (leave blank to cancel):", query)
            if not query or query == "" then
                -- Cancel search and return to tab selection.
                goto continue
            end
            local filter_input = prompt_input(
                "Optional filters (JSON or key=value, comma-separated). Leave blank to skip:",
                ""
            )
            filters = parse_filter_input(filter_input)
        end

        ::continue::
        if tab == "Search" and (not query or query == "") then
            goto continue
        end

        local kind = (tab == "Popular" and "POPULAR") or (tab == "Latest" and "LATEST") or "SEARCH"
        local title = string.format("%s — %s", source.name or "<source>", tab)

        -- Load manga list
        local mangas, has_next, err = api.fetch_source_manga(source.id, kind, page, (tab == "Search" and query) or nil, filters)
        if err then
            show_alert("Failed to load " .. tab:lower() .. ": " .. tostring(err.message or err))
            goto continue
        end

        if not mangas then
            show_alert("No data returned for " .. tab:lower() .. ".")
            goto continue
        end

        local action = show_manga_list(title, mangas, page, has_next, view_mode, source)
        if not action or action.type == "back" then
            -- Return to tab selection.
            page = 1
            query = ""
            filters = nil
            goto continue
        elseif action.type == "next" then
            page = page + 1
            goto continue
        elseif action.type == "prev" then
            if page > 1 then
                page = page - 1
            end
            goto continue
        elseif action.type == "manga" then
            show_manga_detail(action.context)
            goto continue
        end
    end
end

local function show_source_catalog()
    local filter = ""
    local sources, fetch_err = api.list_sources()
    if sources and type(sources) == "table" then
        sort_sources(sources)
    end

    while true do
        local display_sources = {}
        if sources and type(sources) == "table" then
            display_sources = filter_sources(sources, filter)
        end

        local message = "Select a source to browse."
        if fetch_err then
            message = "Error fetching sources: " .. tostring(fetch_err.message or fetch_err)
        elseif not sources or #sources == 0 then
            message = "No sources available. You may need to refresh or check your server configuration."
        end

        local items, mapping = build_menu_items(display_sources, filter)
        local choice = choose_from_list("Suwayomi Source Catalog", message, items)
        local action = parse_selection(choice, items, mapping)

        if not action then
            ui.alert("Unable to show source catalog selection UI on this device. Please check KOReader build/API support and logs.")
            return
        end

        if action.type == "exit" then
            return
        elseif action.type == "refresh" then
            sources, fetch_err = api.list_sources()
            if sources and type(sources) == "table" then
                sort_sources(sources)
            end
        elseif action.type == "filter" then
            local input = prompt_input("Filter sources by name (leave empty to clear):", filter)
            if input then
                filter = input
            end
        elseif action.type == "global_search" then
            local query = prompt_input("Global Search Query (cross-source):", "")
            if query and query ~= "" then
                show_global_search(query)
            end
        elseif action.type == "source" then
            local src = action.source
            show_source_detail(src)
        end
    end
end

local function show_global_search(initial_query)
    local query = initial_query or ""
    local view_mode = "list"
    local page = 1

    while true do
        local title = "Global Search Results"
        local header = "Query: " .. tostring(query) .. " | Page: " .. tostring(page) .. " | View: " .. tostring(view_mode)
        local result, err = api.global_search(query, page)
        if not result then
            show_alert("Global search failed: " .. tostring(err and err.message or "Unknown error"))
            return
        end
        if not result.supported then
            show_alert("Global search not supported by your Suwayomi server. This is a known limitation.")
            return
        end

        local items = {}
        local mapping = {}
        local function add(label, payload)
            table.insert(items, label)
            table.insert(mapping, payload)
        end

        add("Toggle view (current: " .. view_mode .. ")", { type = "toggle_view" })
        add("New search", { type = "new_search" })
        add("Refresh", { type = "refresh" })
        add("---", { type = "separator" })

        -- Group list
        for _, grp in ipairs(result.groups or {}) do
            local src_name = (grp.source and (grp.source.name or grp.source.id)) or "<unknown>"
            local label
            if grp.error then
                label = string.format("%s — ERROR: %s", src_name, tostring(grp.error.message or "unknown"))
            else
                local count = grp.mangas and #grp.mangas or 0
                label = string.format("%s — %d result%s", src_name, count, (count == 1 and "" or "s"))
            end
            add(label, { type = "group", group = grp })
        end

        if result.hasNext then
            add("Next page >", { type = "next" })
        end
        if page > 1 then
            add("< Previous page", { type = "prev" })
        end
        add("Back", { type = "back" })

        local choice = choose_from_list(title, header, items)
        local action = parse_selection(choice, items, mapping)

        if not action or action.type == "back" then
            return
        end

        if action.type == "toggle_view" then
            view_mode = (view_mode == "list") and "mosaic" or "list"
            goto continue
        end

        if action.type == "new_search" then
            local new_q = prompt_input("Global Search Query (cross-source):", query)
            if not new_q or new_q == "" then
                return
            end
            query = new_q
            page = 1
            goto continue
        end

        if action.type == "refresh" then
            goto continue
        end

        if action.type == "next" then
            page = page + 1
            goto continue
        end

        if action.type == "prev" then
            if page > 1 then
                page = page - 1
            end
            goto continue
        end

        if action.type == "group" then
            local grp = action.group
            if grp.error then
                show_alert("Source " .. ((grp.source and (grp.source.name or grp.source.id)) or "<unknown>") .. ": " .. tostring(grp.error.message or "unknown"))
                goto continue
            end

            local source_id = grp.source and grp.source.id
            local source_name = grp.source and (grp.source.name or source_id) or "<unknown>"
            local group_page = page

            while true do
                local group_title = string.format("%s (%s)", source_name, query)
                local album_action = show_manga_list(group_title, grp.mangas, group_page, grp.hasNext, view_mode, grp.source)

                if not album_action or album_action.type == "back" then
                    break
                elseif album_action.type == "next" then
                    group_page = group_page + 1
                elseif album_action.type == "prev" then
                    if group_page > 1 then
                        group_page = group_page - 1
                    end
                elseif album_action.type == "manga" then
                    show_manga_detail(album_action.context)
                end

                if album_action and (album_action.type == "next" or album_action.type == "prev") then
                    -- Re-fetch global search page to update group listings.
                    local refreshed, ferr = api.global_search(query, group_page)
                    if not refreshed then
                        show_alert("Global search refresh failed: " .. tostring(ferr and ferr.message or "Unknown"))
                        break
                    end
                    if not refreshed.supported then
                        show_alert("Global search unsupported after refresh.")
                        break
                    end

                    result = refreshed
                    -- Find the same group again.
                    grp = nil
                    for _, g in ipairs(result.groups or {}) do
                        if g.source and g.source.id == source_id then
                            grp = g
                            break
                        end
                    end
                    if not grp then
                        show_alert("Source group not found on refreshed page.")
                        break
                    end
                end
            end
        end

        ::continue::
    end
end

local M = {}
M.show_source_catalog = function()
    if ui.supports_select ~= true then
        return show_catalog_menu_fallback()
    end
    return show_source_catalog()
end
return M
