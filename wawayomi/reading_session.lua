-- Reading session orchestrator for chapter open/prefetch/next transitions.

local ok_store, chapter_store = pcall(require, "wawayomi.chapter_store")
local ok_resolver, chapter_resolver = pcall(require, "wawayomi.chapter_resolver")
local ok_bridge_mod, reader_bridge_mod = pcall(require, "wawayomi.reader_bridge")
local ok_ui, ui = pcall(require, "wawayomi.ui")
local ok_log, log = pcall(require, "wawayomi.log")
local ok_config, config = pcall(require, "wawayomi.config")

local M = {}

local function err(message, type_name)
    return { message = tostring(message), type = type_name or "unknown" }
end

local session = {
    active = false,
    transitioning = false,
    source_id = nil,
    manga_id = nil,
    chapters = nil,
    current_chapter = nil,
    next_chapter = nil,
    on_return_callback = nil,
    bridge = nil,
}

local function structured_log(event_name, fields)
    if not ok_log or not log or type(log.info) ~= "function" then
        return
    end

    local parts = { "session_transition event=" .. tostring(event_name) }
    for k, v in pairs(fields or {}) do
        table.insert(parts, tostring(k) .. "=" .. tostring(v))
    end
    log.info(table.concat(parts, " "))
end

local function chapter_id_of(chapter)
    if type(chapter) ~= "table" then
        return nil
    end
    return chapter.id or chapter.chapter_id
end

local function resolve_next_for_current()
    if not session.current_chapter or not session.chapters then
        session.next_chapter = nil
        return nil, nil
    end

    local next_chapter, resolve_err = chapter_resolver.resolve_next(session.chapters, chapter_id_of(session.current_chapter))
    if resolve_err then
        session.next_chapter = nil
        return nil, resolve_err
    end

    session.next_chapter = next_chapter
    return next_chapter, nil
end

local function retain_cache_window()
    if not session.source_id or not session.manga_id or not session.current_chapter then
        return
    end

    local keep_files = {}

    local current_path = chapter_store.get_chapter_cache_path(session.source_id, session.manga_id, chapter_id_of(session.current_chapter))
    if current_path then
        keep_files[current_path] = true
    end

    if session.next_chapter then
        local next_path = chapter_store.get_chapter_cache_path(session.source_id, session.manga_id, chapter_id_of(session.next_chapter))
        if next_path then
            keep_files[next_path] = true
        end
    end

    local ok_retain, retain_result = chapter_store.retain_global(keep_files)
    if not ok_retain then
        structured_log("retain_window", { status = "failed", reason = tostring(retain_result and retain_result.message or retain_result) })
        return
    end

    structured_log("retain_window", { status = "ok", removed = tostring(retain_result and retain_result.removed or 0) })
end

local function schedule_prefetch_for_next()
    if not session.manga_id or not session.next_chapter then
        return
    end

    local next_id = chapter_id_of(session.next_chapter)
    if next_id == nil then
        return
    end

    local ok_prefetch, prefetch_err = chapter_store.prefetch_chapter(session.source_id, session.manga_id, next_id, { sync = false })
    if not ok_prefetch and ok_log and log and type(log.warn) == "function" then
        log.warn("session_transition event=prefetch status=failed chapter=", tostring(next_id), " reason=", tostring(prefetch_err and prefetch_err.message or prefetch_err))
    else
        structured_log("prefetch", { status = "queued", chapter = tostring(next_id) })
    end
end

local function fallback_to_list(message)
    if ok_ui and ui and type(ui.alert) == "function" then
        ui.alert(message)
    end

    if type(session.on_return_callback) == "function" then
        pcall(session.on_return_callback)
    end
end

local function return_to_last_session()
    if not session.active then
        return false
    end

    local return_cb = session.on_return_callback
    local function finish_return()
        session.active = false
        session.transitioning = false
        session.current_chapter = nil
        session.next_chapter = nil
        if type(return_cb) == "function" then
            pcall(return_cb)
        end
    end

    if session.bridge and type(session.bridge.close_reader_ui) == "function" then
        session.bridge:close_reader_ui(finish_return)
    else
        finish_return()
    end

    structured_log("go_back", { status = "ok" })
    return true
end

local function on_end_of_book()
    if session.transitioning then
        return true
    end

    session.transitioning = true
    structured_log("end_of_book", { status = "received", manga = tostring(session.manga_id), chapter = tostring(chapter_id_of(session.current_chapter)) })

    local next_chapter, resolve_err = resolve_next_for_current()
    if resolve_err then
        structured_log("resolve_next", { status = "failed", reason = tostring(resolve_err.message) })
        session.transitioning = false
        fallback_to_list("Unable to determine the next chapter.")
        return false
    end

    if not next_chapter then
        structured_log("resolve_next", { status = "none" })
        session.transitioning = false
        fallback_to_list("No next chapter available.")
        return false
    end

    local next_id = chapter_id_of(next_chapter)
    local prepared, prepare_err = chapter_store.prepare_chapter(session.source_id, session.manga_id, next_id, {})
    if not prepared then
        structured_log("prepare_next", { status = "failed", chapter = tostring(next_id), reason = tostring(prepare_err and prepare_err.message or prepare_err) })
        session.transitioning = false
        fallback_to_list("Could not prepare the next chapter. Returning to chapter list.")
        return false
    end

    local ok_open, open_err = session.bridge:open_or_switch(prepared.cbz)
    if not ok_open then
        structured_log("switch_next", { status = "failed", chapter = tostring(next_id), reason = tostring(open_err and open_err.message or open_err) })
        session.transitioning = false
        fallback_to_list("Could not switch to the next chapter.")
        return false
    end

    session.current_chapter = next_chapter
    resolve_next_for_current()
    retain_cache_window()
    schedule_prefetch_for_next()

    structured_log("switch_next", { status = "ok", chapter = tostring(next_id) })

    session.transitioning = false
    return true
end

local function on_reader_event(event_name, payload)
    if event_name == "end_of_book" then
        return on_end_of_book()
    end

    if event_name == "reader_closed" then
        structured_log("reader_closed", { status = "ok" })
        session.active = false
        return false
    end

    if event_name == "reader_opened" then
        structured_log("reader_opened", { status = "ok", mode = tostring(payload and payload.mode or "unknown") })
        return true
    end

    if event_name == "switch_failed" then
        structured_log("switch", { status = "failed", reason = tostring(payload and payload.error or "unknown") })
        return false
    end

    if event_name == "go_back_requested" then
        return return_to_last_session()
    end

    return false
end

local function ensure_bridge()
    if session.bridge then
        return true
    end

    if not ok_bridge_mod or not reader_bridge_mod or type(reader_bridge_mod.new) ~= "function" then
        return false
    end

    session.bridge = reader_bridge_mod.new({
        on_event = on_reader_event,
    })
    return true
end

function M.open_chapter(opts)
    if type(opts) ~= "table" then
        return false, err("opts must be a table", "invalid")
    end
    if not ok_store or not chapter_store then
        return false, err("chapter store unavailable", "dependency")
    end
    if not ok_resolver or not chapter_resolver then
        return false, err("chapter resolver unavailable", "dependency")
    end

    local manga_id = opts.manga_id
    local chapter = opts.chapter
    local source_id = opts.source_id or (type(chapter) == "table" and (chapter.source_id or chapter.sourceId)) or "unknown"
    local chapters = opts.chapters

    if manga_id == nil or type(chapter) ~= "table" then
        return false, err("missing manga or chapter", "invalid")
    end

    local chapter_id = chapter_id_of(chapter)
    if chapter_id == nil then
        return false, err("chapter id is missing", "invalid")
    end

    if not ensure_bridge() then
        return false, err("reader bridge unavailable", "dependency")
    end

    if not ok_popup or not BlockingDownloadPopup then
        return false, err("blocking download popup unavailable", "dependency")
    end

    local cancelled = { flag = false }
    local popup = BlockingDownloadPopup:new {
        cancelled = cancelled,
    }
    UIManager:show(popup)

    local prepared, prep_err = chapter_store.prepare_chapter(source_id, manga_id, chapter_id, {
        cancelled = cancelled,
        progress_callback = function(current, total)
            popup:updateProgress(current, total)
        end,
    })

    UIManager:close(popup)

    if not prepared then
        if prep_err and (prep_err.type == "cancelled" or prep_err.type == "timeout") then
            local msg = string.format("Download %s: %d pages downloaded.", prep_err.type, prep_err.partial_pages or 0)
            if ok_ui and ui and type(ui.alert) == "function" then
                ui.alert(msg)
            end
        else
            if ok_ui and ui and type(ui.alert) == "function" then
                ui.alert("Failed to prepare chapter: " .. tostring(prep_err and prep_err.message or prep_err))
            end
        end
        return false, prep_err
    end
    if not prepared then
        return false, prep_err
    end

    session.active = true
    session.transitioning = false
    session.source_id = source_id
    session.manga_id = manga_id
    session.chapters = chapters or {}

    if session.chapters and #session.chapters > 0 then
        if ok_config and config and type(config.get_chapter_sort) == "function" then
            local sort_pref = config.get_chapter_sort()
            if sort_pref == "scanlator" then
                table.sort(session.chapters, function(a, b)
                    local a_scan = (type(a) == "table" and a.scanlator) or "Unknown"
                    local b_scan = (type(b) == "table" and b.scanlator) or "Unknown"
                    if a_scan ~= b_scan then
                        return a_scan < b_scan
                    end
                    local a_num = (type(a) == "table" and a.chapterNumber) or 0
                    local b_num = (type(b) == "table" and b.chapterNumber) or 0
                    return a_num < b_num
                end)
            elseif sort_pref == "chapter_number" then
                table.sort(session.chapters, function(a, b)
                    local a_num = (type(a) == "table" and a.chapterNumber) or 0
                    local b_num = (type(b) == "table" and b.chapterNumber) or 0
                    return a_num < b_num
                end)
            elseif sort_pref == "date_newest" then
                table.sort(session.chapters, function(a, b)
                    local a_date = (type(a) == "table" and a.uploadDate) or 0
                    local b_date = (type(b) == "table" and b.uploadDate) or 0
                    return a_date > b_date
                end)
            elseif sort_pref == "date_oldest" then
                table.sort(session.chapters, function(a, b)
                    local a_date = (type(a) == "table" and a.uploadDate) or 0
                    local b_date = (type(b) == "table" and b.uploadDate) or 0
                    return a_date < b_date
                end)
            end
        end
    end
    session.current_chapter = chapter
    session.on_return_callback = opts.on_return_callback

    local _, resolve_err = resolve_next_for_current()
    if resolve_err then
        structured_log("resolve_next", { status = "failed", reason = tostring(resolve_err.message) })
    end

    retain_cache_window()
    schedule_prefetch_for_next()

    local ok_open, open_err = session.bridge:open_or_switch(prepared.cbz)
    if not ok_open then
        return false, open_err
    end

    return true, nil
end

function M.on_plugin_open()
    if not ok_store or not chapter_store then
        return false, err("chapter store unavailable", "dependency")
    end

    -- User expectation: reopening Suwayomi should clear downloaded chapter CBZ files.
    -- Always purge here; stale session flags should not block cleanup.

    local ok_retain, retain_result = chapter_store.retain_global({})
    if not ok_retain then
        structured_log("plugin_open_purge", { status = "failed", reason = tostring(retain_result and retain_result.message or retain_result) })
        return false, retain_result
    end

    session.active = false
    session.transitioning = false
    session.current_chapter = nil
    session.next_chapter = nil

    structured_log("plugin_open_purge", { status = "ok", removed = tostring(retain_result and retain_result.removed or 0) })
    return true, nil
end

function M.get_state()
    return {
        active = session.active,
        manga_id = session.manga_id,
        current_chapter_id = session.current_chapter and chapter_id_of(session.current_chapter) or nil,
        next_chapter_id = session.next_chapter and chapter_id_of(session.next_chapter) or nil,
    }
end

return M
