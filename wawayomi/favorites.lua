-- Suwayomi Favorites UI for KOReader
-- Displays manga that the user has added to their Suwayomi library (inLibrary = true).

local ok_api, api = pcall(require, "wawayomi.api")
local ok_ui, ui = pcall(require, "wawayomi.ui")
local ok_cover_cache, cover_cache = pcall(require, "wawayomi.cover_cache")
local ok_manga_info, MangaInfoWidget = pcall(require, "wawayomi.widgets.MangaInfoWidget")
local ok_menu, BaseMenu = pcall(require, "ui/widget/menu")
local ok_uimanager, UIManager = pcall(require, "ui/uimanager")
local ok_gettext, _ = pcall(require, "gettext")

if not ok_gettext then
    _ = function(s) return s end
end

local M = {}

-- Show an alert using the ui module if available, or fall back to a print.
local function show_alert(message)
    if ok_ui and ui and type(ui.alert) == "function" then
        ui.alert(message)
    else
        print("[wawayomi/favorites] " .. tostring(message))
    end
end

-- Open the MangaInfoWidget for a given manga, following the same pattern as
-- catalog.lua's open_manga_menu. The source argument only needs an id field
-- for cover lookup; a minimal stub is safe here because MangaInfoWidget only
-- reads self.source.id when checking the cover cache.
local function open_manga_info(manga)
    if not ok_manga_info then
        show_alert(_("Unable to open manga detail: MangaInfoWidget not available."))
        return
    end
    if not ok_uimanager then
        show_alert(_("Unable to open manga detail: UIManager not available."))
        return
    end

    -- Attempt to enrich manga data from the server. This mirrors catalog.lua's
    -- open_manga_menu pattern. Errors are non-fatal; we fall back to cached data.
    if ok_api and api and type(api.fetch_manga_detail) == "function" then
        local enriched, detail_err = api.fetch_manga_detail(manga.id)
        if enriched then
            manga = enriched
        elseif detail_err then
            -- Non-fatal: proceed with the data we already have.
            local ok_logger, logger = pcall(require, "logger")
            if ok_logger and logger then
                logger.warn("[wawayomi/favorites] fetch_manga_detail failed:", tostring(detail_err.message or detail_err))
            end
        end
    end

    -- Build a minimal source stub; MangaInfoWidget only uses source.id for
    -- cover cache lookups. Library manga have source_id set by the normalizer.
    local source_stub = { id = manga.source_id or "" }

    local info_widget = MangaInfoWidget:new {
        title = manga.title or _("Manga"),
        source = source_stub,
        manga = manga,
        -- Favorites view does not provide a chapter callback; the Read chapters
        -- button will be a no-op. A future task can wire chapter browsing here.
        on_view_chapters = nil,
    }

    UIManager:show(info_widget)
end

function M.show_favorites()
    if not ok_menu or not ok_uimanager then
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

    local FavoritesMenu = BaseMenu:extend({})

    function FavoritesMenu:init()
        self.title = _("Favorites")
        self.item_table = {}

        if not mangas or #mangas == 0 then
            table.insert(self.item_table, {
                text = _("No favorites yet. Tap \xe2\x99\xa5 on a manga to add it here."),
                enabled = false,
            })
        else
            local uncached = {}

            for _, manga in ipairs(mangas) do
                -- Check for a locally cached cover image first.
                local cover_path = nil
                if ok_cover_cache and cover_cache then
                    cover_path = cover_cache:get_cover_path(manga.source_id, manga.id)
                end

                -- Schedule a download for mangas whose cover is not yet cached.
                -- manga.cover is the resolved URL (absolute after normalization in api.lua).
                if not cover_path and manga.cover ~= nil and manga.cover ~= "" then
                    table.insert(uncached, manga)
                end

                table.insert(self.item_table, {
                    text = tostring(manga.title or "<untitled>"),
                    manga_cover = cover_path,
                    wawayomi_manga = manga,
                })
            end

            -- Kick off async cover downloads for uncached mangas. Each download
            -- updates the matching item_table entry and triggers a redraw, following
            -- the same pattern used in results_menu.lua's _build_items.
            if #uncached > 0 and ok_cover_cache and cover_cache then
                local menu_ref = self
                local function download_next(i)
                    if i > #uncached then return end
                    local manga = uncached[i]
                    cover_cache:download_cover(manga.cover, manga.source_id, manga.id, function(ok_dl, _dl_err)
                        if ok_dl then
                            local path = cover_cache:get_cover_path(manga.source_id, manga.id)
                            for _, item in ipairs(menu_ref.item_table) do
                                if item.wawayomi_manga and item.wawayomi_manga.id == manga.id then
                                    item.manga_cover = path
                                    break
                                end
                            end
                            -- Trigger a menu redraw using the standard KOReader setDirty path.
                            UIManager:setDirty(menu_ref, "ui")
                        end
                        UIManager:scheduleIn(0, function() download_next(i + 1) end)
                    end)
                end
                UIManager:scheduleIn(0, function() download_next(1) end)
            end
        end

        table.insert(self.item_table, {
            text = _("Back"),
            callback = function()
                UIManager:close(self)
            end,
        })

        BaseMenu.init(self)
    end

    function FavoritesMenu:onMenuSelect(item)
        if item.wawayomi_manga then
            open_manga_info(item.wawayomi_manga)
            return true
        end
        -- "Back" and disabled items fall through to BaseMenu's default handler.
        return BaseMenu.onMenuSelect and BaseMenu.onMenuSelect(self, item) or true
    end

    UIManager:show(FavoritesMenu:new())
end

return M
