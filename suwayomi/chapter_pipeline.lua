-- Chapter Asset Pipeline
-- Downloads chapter image assets using Suwayomi GraphQL/REST contracts and assembles CBZ archives for KOReader.

local api = require("suwayomi.api")
local net = require("suwayomi.net")
local logger = require("logger")
local log = require("suwayomi.log")

local M = {}

local ok_archiver, Archiver = pcall(require, "ffi/archiver")
local ok_datastorage, DataStorage = pcall(require, "datastorage")
local ok_lfs, lfs = pcall(require, "lfs")
local ok_uimanager, UIManager = pcall(require, "ui/uimanager")
local ok_widgetcontainer, WidgetContainer = pcall(require, "ui/widget/container/widgetcontainer")
local ok_readerui, ReaderUI = pcall(require, "apps/reader/readerui")
local ok_readerstatus, ReaderStatus = pcall(require, "apps/reader/modules/readerstatus")

local last_temp_dir = nil
local current_reader_chapter = nil
local reader_hook_install_scheduled = false

local chapter_cache_dir = nil
if ok_datastorage and DataStorage then
    chapter_cache_dir = DataStorage:getSettingsDir() .. "/plugins/suwayomi.koplugin/cache/chapters/"
end

local function safe_require(mod)
    local ok, m = pcall(require, mod)
    if ok and m then
        return m
    end
    return nil
end

local function ensure_dir(path)
    if not path or path == "" then
        return false, "invalid path"
    end
    if ok_lfs and lfs then
        if not lfs.attributes(path, "mode") then
            local ok, err = lfs.mkdir(path)
            if not ok then
                return false, err
            end
        end
        return true
    end
    local ok, err = os.execute("mkdir -p '" .. path .. "'")
    if ok then
        return true
    end
    return false, err
end

local function remove_dir(path)
    if not path or path == "" then
        return false, "invalid path"
    end
    if ok_lfs and lfs then
        for entry in lfs.dir(path) do
            if entry ~= "." and entry ~= ".." then
                local full = path .. "/" .. entry
                local attrs = lfs.attributes(full)
                if attrs then
                    if attrs.mode == "directory" then
                        remove_dir(full)
                    else
                        os.remove(full)
                    end
                end
            end
        end
        local ok, err = lfs.rmdir(path)
        if not ok then
            return false, err
        end
        return true
    end
    local ok, err = os.execute("rm -rf '" .. path .. "'")
    if ok then
        return true
    end
    return false, err
end

local function sanitize_filename(name)
    if not name then
        return ""
    end
    return tostring(name):gsub("[^%w%-%._]", "_")
end

local function get_chapter_cache_path(manga_id, chapter_id)
    if not chapter_cache_dir then
        return nil
    end
    return chapter_cache_dir .. sanitize_filename(tostring(manga_id)) .. "_" .. sanitize_filename(tostring(chapter_id)) .. ".cbz"
end

local function get_cached_chapter_path(manga_id, chapter_id)
    local path = get_chapter_cache_path(manga_id, chapter_id)
    if not path then
        return nil
    end
    if ok_lfs and lfs then
        if lfs.attributes(path, "mode") == "file" then
            return path
        end
        return nil
    end
    local f = io.open(path, "rb")
    if f then
        f:close()
        return path
    end
    return nil
end
M.get_chapter_cache_path = get_chapter_cache_path
M.get_cached_chapter_path = get_cached_chapter_path

local function ensure_chapter_cache_dir()
    if not chapter_cache_dir then
        return false, "chapter cache dir unavailable"
    end
    return ensure_dir(chapter_cache_dir)
end

local function get_page_ext(url)
    if type(url) ~= "string" then
        return "jpg"
    end
    local path = url:match("[^/\\?]+") or ""
    local ext = path:match("%.([a-zA-Z0-9]+)$")
    if ext then
        ext = ext:lower()
        if ext == "jpeg" then
            return "jpg"
        end
        return ext
    end
    return "jpg"
end

local function build_cbz(path, urls)
    if not ok_archiver or not Archiver then
        return nil, "Archive writer unavailable"
    end
    if not ensure_chapter_cache_dir() then
        return nil, "Unable to create cache directory"
    end

    local tmp_path = path .. ".tmp"
    local writer = Archiver.Writer:new{}
    if not writer:open(tmp_path, "zip") then
        return nil, writer.err or "Failed to open CBZ writer"
    end
    writer:setZipCompression("deflate")

    for i, url in ipairs(urls) do
        local ok, data, status, err = net.download(url)
        if not ok then
            writer:close()
            os.remove(tmp_path)
            return nil, tostring(err or status or "download failed")
        end
        local ext = get_page_ext(url)
        local entry_name = string.format("%04d.%s", i, ext)
        local file_ok = writer:addFileFromMemory(entry_name, data, os.time())
        if not file_ok then
            writer:close()
            os.remove(tmp_path)
            return nil, tostring(writer.err or "Failed to add file to CBZ")
        end
    end

    writer:close()
    local renamed, rename_err = os.rename(tmp_path, path)
    if not renamed then
        os.remove(tmp_path)
        return nil, tostring(rename_err or "rename failed")
    end
    return path, nil
end

local function cleanup_last_temp_dir()
    if last_temp_dir and last_temp_dir ~= "" then
        if remove_dir then
            remove_dir(last_temp_dir)
        end
        last_temp_dir = nil
    end
end

local function patch_reader_status_next_chapter()
    if not ok_readerstatus or not ReaderStatus then
        return
    end
    if ReaderStatus.__suwayomi_reader_status_patched then
        return
    end

    local orig_on_end = ReaderStatus.onEndOfBook
    function ReaderStatus:onEndOfBook()
        log.debug("[suwayomi] ReaderStatus:onEndOfBook called")
        if current_reader_chapter and current_reader_chapter.next_cbz_path then
            local next_path = current_reader_chapter.next_cbz_path
            log.debug("[suwayomi] ReaderStatus next_cbz_path=", tostring(next_path))
            if type(next_path) == "string" and next_path ~= "" then
                local exists = false
                if ok_lfs and lfs then
                    exists = lfs.attributes(next_path, "mode") == "file"
                else
                    local f = io.open(next_path, "rb")
                    if f then
                        exists = true
                        f:close()
                    end
                end
                if exists and ReaderUI.instance and type(ReaderUI.instance.switchDocument) == "function" then
                    ReaderUI.instance:switchDocument(next_path)
                    return true
                end
            end
        end
        return orig_on_end(self)
    end

    local orig_on_open_next = ReaderStatus.onOpenNextOrPreviousFileInFolder
    function ReaderStatus:onOpenNextOrPreviousFileInFolder(prev)
        if not prev and current_reader_chapter and current_reader_chapter.next_cbz_path then
            local next_path = current_reader_chapter.next_cbz_path
            if type(next_path) == "string" and next_path ~= "" then
                local exists = false
                if ok_lfs and lfs then
                    exists = lfs.attributes(next_path, "mode") == "file"
                else
                    local f = io.open(next_path, "rb")
                    if f then
                        exists = true
                        f:close()
                    end
                end
                if exists then
                    UIManager:nextTick(function()
                        if ReaderUI.instance and type(ReaderUI.instance.switchDocument) == "function" then
                            ReaderUI.instance:switchDocument(next_path)
                        elseif type(ReaderUI.showReader) == "function" then
                            ReaderUI.showReader(ReaderUI, next_path)
                        end
                    end)
                    return true
                end
            end
        end
        return orig_on_open_next(self, prev)
    end

    ReaderStatus.__suwayomi_reader_status_patched = true
end

local function install_readerui_end_of_book_hook()
    if not ok_readerui or not ReaderUI or not ok_widgetcontainer or not WidgetContainer then
        return
    end

    local function install_on_instance(ui)
        if not ui or ui.__suwayomi_reader_hook then
            return
        end
        local eventListener = WidgetContainer:new{}
        eventListener.onEndOfBook = function()
            log.debug("[suwayomi] reader UI end-of-book event fired")
            if current_reader_chapter and current_reader_chapter.next_cbz_path then
                local next_path = current_reader_chapter.next_cbz_path
                log.debug("[suwayomi] next_cbz_path=", tostring(next_path))
                if type(next_path) == "string" and next_path ~= "" then
                    local exists = false
                    if ok_lfs and lfs then
                        exists = lfs.attributes(next_path, "mode") == "file"
                    else
                        local f = io.open(next_path, "rb")
                        if f then
                            exists = true
                            f:close()
                        end
                    end
                    if exists then
                        if ReaderUI.instance and type(ReaderUI.instance.switchDocument) == "function" then
                            ReaderUI.instance:switchDocument(next_path)
                            return true
                        elseif type(ReaderUI.showReader) == "function" then
                            ReaderUI.showReader(ReaderUI, next_path)
                            return true
                        end
                    end
                end
            end
            return false
        end
        eventListener.onCloseWidget = function()
            current_reader_chapter = nil
            return false
        end
        table.insert(ui, 2, eventListener)
        ui.__suwayomi_reader_hook = true
        log.debug("[suwayomi] installed ReaderUI end-of-book hook")
    end

    if ReaderUI.instance then
        install_on_instance(ReaderUI.instance)
    else
        log.debug("[suwayomi] ReaderUI.instance not available when installing hook")
        if ok_uimanager and UIManager and not reader_hook_install_scheduled then
            log.debug("[suwayomi] scheduling deferred ReaderUI hook install")
            reader_hook_install_scheduled = true
            UIManager:nextTick(function()
                reader_hook_install_scheduled = false
                log.debug("[suwayomi] retrying ReaderUI hook install")
                install_readerui_end_of_book_hook()
            end)
        end
    end
    patch_reader_status_next_chapter()
end

function M.set_current_reader_chapter(manga_id, chapter_id, next_cbz_path)
    current_reader_chapter = {
        manga_id = manga_id,
        chapter_id = chapter_id,
        next_cbz_path = next_cbz_path,
    }
    log.debug("[suwayomi] set_current_reader_chapter manga=", tostring(manga_id), "chapter=", tostring(chapter_id), "next=", tostring(next_cbz_path))
end

function M.clear_current_reader_chapter()
    current_reader_chapter = nil
end

function M.retain_chapter_cache(manga_id, keep_chapter_ids)
    if not ok_lfs or not lfs then
        return false, "lfs unavailable"
    end
    if not ensure_chapter_cache_dir() then
        return false, "unable to ensure cache dir"
    end
    local prefix = sanitize_filename(tostring(manga_id)) .. "_"
    for entry in lfs.dir(chapter_cache_dir) do
        if entry ~= "." and entry ~= ".." then
            if entry:sub(1, #prefix) == prefix and entry:sub(-4) == ".cbz" then
                local chapter_token = entry:sub(#prefix + 1, -5)
                if not keep_chapter_ids[tostring(chapter_token)] then
                    os.remove(chapter_cache_dir .. entry)
                end
            end
        end
    end
    return true
end

function M.prefetch_chapter_sync(manga_id, chapter_id)
    if not manga_id or not chapter_id then
        return false, "invalid chapter"
    end
    if get_cached_chapter_path(manga_id, chapter_id) then
        return true, nil
    end
    if not ensure_chapter_cache_dir() then
        return false, "unable to ensure cache dir"
    end

    local urls, err = api.fetch_chapter_page_urls(chapter_id)
    if not urls or #urls == 0 then
        return false, tostring(err and err.message or "no urls")
    end

    local path = get_chapter_cache_path(manga_id, chapter_id)
    if not path then
        return false, "cache path unavailable"
    end
    local cbz, cbz_err = build_cbz(path, urls)
    if not cbz then
        return false, tostring(cbz_err)
    end
    return true, nil
end

function M.prefetch_chapter(manga_id, chapter_id)
    if not manga_id or not chapter_id then
        return false, "invalid chapter"
    end
    if get_cached_chapter_path(manga_id, chapter_id) then
        return true, nil
    end
    if not ok_uimanager or not UIManager then
        return false, "UIManager unavailable"
    end

    UIManager:scheduleIn(0, function()
        local urls, err = api.fetch_chapter_page_urls(chapter_id)
        if not urls or #urls == 0 then
            log.warn("[suwayomi] prefetch failed: no urls", tostring(err and err.message or err))
            return
        end
        local path = get_chapter_cache_path(manga_id, chapter_id)
        if not path then
            log.warn("[suwayomi] prefetch failed: cache path unavailable")
            return
        end
        if get_cached_chapter_path(manga_id, chapter_id) then
            return
        end
        local cbz, cbz_err = build_cbz(path, urls)
        if not cbz then
            log.warn("[suwayomi] prefetch failed:", tostring(cbz_err))
        end
    end)
    return true, nil
end

local function open_with_koreader(path)
    local ok_rui, ReaderUI = pcall(require, "apps/reader/readerui")
    if not ok_rui or type(ReaderUI) ~= "table" then
        return false, "ReaderUI module unavailable"
    end

    log.debug("[suwayomi] open_with_koreader checking ReaderUI", tostring(ReaderUI), tostring(ReaderUI and ReaderUI.instance))
    if ReaderUI.instance and type(ReaderUI.instance.switchDocument) == "function" then
        local ok, err = pcall(ReaderUI.instance.switchDocument, ReaderUI.instance, path)
        if ok then
            log.debug("[suwayomi] open_with_koreader switched document")
            return true
        end
        log.error("[suwayomi] open_with_koreader switchDocument error:", tostring(err))
    end

    if type(ReaderUI.showReader) == "function" then
        log.debug("[suwayomi] open_with_koreader calling ReaderUI.showReader")
        local ok, err = pcall(ReaderUI.showReader, ReaderUI, path, nil, nil, nil, function()
            install_readerui_end_of_book_hook()
        end)
        if ok then
            log.debug("[suwayomi] open_with_koreader showReader returned ok")
            return true
        end
        log.error("[suwayomi] open_with_koreader showReader error:", tostring(err))
        return false, tostring(err)
    end

    return false, "No known KOReader open API available"
end

function M.prepare_chapter_assets(manga_id, chapter_id, opts)
    opts = opts or {}
    local urls, err = api.fetch_chapter_page_urls(chapter_id, opts.format)
    if not urls then
        return nil, { message = tostring(err and err.message or err or "failed to fetch page URLs"), type = "fetch_urls" }
    end
    if type(urls) ~= "table" or #urls == 0 then
        return nil, { message = "No page URLs returned", type = "no_pages" }
    end

    local cbz_path = get_cached_chapter_path(manga_id, chapter_id)
    if not cbz_path then
        cbz_path = get_chapter_cache_path(manga_id, chapter_id)
        if not cbz_path then
            return nil, { message = "Unable to determine cache path", type = "io" }
        end
        local built, build_err = build_cbz(cbz_path, urls)
        if not built then
            return nil, { message = tostring(build_err or "Failed to build CBZ"), type = "build" }
        end
    end

    return {
        success = true,
        cbz = cbz_path,
        count = #urls,
        manga_id = manga_id,
        chapter_id = chapter_id,
    }, nil
end

function M.open_assets_in_reader(result, opts)
    if not result or not result.cbz then
        log.warn("[suwayomi] open_assets_in_reader called with invalid result", tostring(result))
        return false, { message = "No prepared assets provided", type = "invalid" }
    end

    log.debug("[suwayomi] open_assets_in_reader cbz=", tostring(result.cbz))
    cleanup_last_temp_dir()

    local ok, err = open_with_koreader(result.cbz)
    if not ok then
        log.error("[suwayomi] open_with_koreader failed:", tostring(err))
        return false, { message = tostring(err or "failed to open in reader"), type = "open" }
    end

    if opts and opts.manga_id and opts.chapter_id then
        log.debug("[suwayomi] open_assets_in_reader opts manga=", tostring(opts.manga_id), "chapter=", tostring(opts.chapter_id), "next=", tostring(opts.next_cbz_path))
        M.set_current_reader_chapter(opts.manga_id, opts.chapter_id, opts.next_cbz_path)
    else
        log.debug("[suwayomi] open_assets_in_reader missing reader chapter opts")
    end

    install_readerui_end_of_book_hook()
    return true, nil
end

function M.cleanup_temp_dir(path)
    if not path or path == "" then
        return false, "invalid path"
    end
    return remove_dir(path)
end

function M.cleanup_last()
    cleanup_last_temp_dir()
    current_reader_chapter = nil
    return true
end

return M
