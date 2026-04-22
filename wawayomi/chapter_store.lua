-- Chapter store: CBZ assembly, prefetch state, and cache retention.

local ok_api, api = pcall(require, "wawayomi.api")
local ok_net, net = pcall(require, "wawayomi.net")
local ok_log, log = pcall(require, "wawayomi.log")
local ok_archiver, Archiver = pcall(require, "ffi/archiver")
local ok_datastorage, DataStorage = pcall(require, "datastorage")
local ok_lfs, lfs = pcall(require, "lfs")
local ok_uimanager, UIManager = pcall(require, "ui/uimanager")

local M = {}

local prefetch_registry = {}
local chapter_cache_dir = nil

if ok_datastorage and DataStorage and type(DataStorage.getSettingsDir) == "function" then
    chapter_cache_dir = DataStorage:getSettingsDir() .. "/plugins/wawayomi.koplugin/cache/chapters/"
end

local function err(message, type_name)
    return { message = tostring(message), type = type_name or "unknown" }
end

local function key_of(source_id, manga_id, chapter_id)
    return tostring(source_id or "unknown") .. ":" .. tostring(manga_id) .. ":" .. tostring(chapter_id)
end

local function sanitize_filename(name)
    return tostring(name or ""):gsub("[^%w%-%._]", "_")
end

local function shell_quote(s)
    return "'" .. tostring(s or ""):gsub("'", "'\\''") .. "'"
end

local function ensure_dir(path)
    if not path or path == "" then
        return false, err("invalid path", "invalid")
    end

    if ok_lfs and lfs then
        if not lfs.attributes(path, "mode") then
            local ok_mkdir, mk_err = lfs.mkdir(path)
            if not ok_mkdir then
                return false, err(mk_err or "mkdir failed", "io")
            end
        end
        return true, nil
    end

    local ok_exec = os.execute("mkdir -p '" .. path .. "'")
    if ok_exec then
        return true, nil
    end
    return false, err("unable to create directory", "io")
end

local function ensure_cache_dir()
    if not chapter_cache_dir then
        return false, err("cache directory unavailable", "invalid")
    end
    return ensure_dir(chapter_cache_dir)
end

local function list_cbz_files()
    local files = {}
    if not chapter_cache_dir then
        return files
    end

    if ok_lfs and lfs then
        for entry in lfs.dir(chapter_cache_dir) do
            if entry ~= "." and entry ~= ".." and entry:sub(-4) == ".cbz" then
                files[#files + 1] = chapter_cache_dir .. entry
            end
        end
        return files
    end

    if io and io.popen then
        local cmd = "find " .. shell_quote(chapter_cache_dir) .. " -maxdepth 1 -type f -name '*.cbz' 2>/dev/null"
        local p = io.popen(cmd, "r")
        if p then
            for line in p:lines() do
                if line and line ~= "" then
                    files[#files + 1] = line
                end
            end
            p:close()
        end
    end

    return files
end

local function remove_file(path)
    local ok_rm = os.remove(path)
    if ok_rm then
        return true
    end

    local ok_exec = os.execute("rm -f " .. shell_quote(path))
    return ok_exec and true or false
end

local function file_exists(path)
    if not path then
        return false
    end

    if ok_lfs and lfs then
        return lfs.attributes(path, "mode") == "file"
    end

    local f = io.open(path, "rb")
    if f then
        f:close()
        return true
    end
    return false
end


local function get_page_ext(url)
    if type(url) ~= "string" then
        return "jpg"
    end
    local name = url:match("[^/\\?]+") or ""
    local ext = name:match("%.([a-zA-Z0-9]+)$")
    if not ext then
        return "jpg"
    end
    ext = ext:lower()
    if ext == "jpeg" then
        return "jpg"
    end
    return ext
end

local function chapter_path(source_id, manga_id, chapter_id)
    if not chapter_cache_dir then
        return nil
    end
    return chapter_cache_dir
        .. sanitize_filename(source_id or "unknown")
        .. "_"
        .. sanitize_filename(manga_id)
        .. "_"
        .. sanitize_filename(chapter_id)
        .. ".cbz"
end

local function build_cbz(path, page_urls, opts)
    if not ok_archiver or not Archiver then
        return nil, err("archive writer unavailable", "dependency")
    end
    if not ok_net or not net or type(net.download) ~= "function" then
        return nil, err("network client unavailable", "dependency")
    end

    local ok_cache, cache_err = ensure_cache_dir()
    if not ok_cache then
        return nil, cache_err
    end

    local tmp_path = path .. ".tmp"
    local writer = Archiver.Writer:new{}
    if not writer:open(tmp_path, "zip") then
        return nil, err(writer.err or "failed to open archive", "io")
    end

    writer:setZipCompression("deflate")

    opts = opts or {}
    local started_at = os.time()

    for index, url in ipairs(page_urls or {}) do
        if os.time() - started_at > 60 or (opts.cancelled and opts.cancelled.flag) then
            writer:close()
            os.remove(tmp_path)
            local msg = opts.cancelled and opts.cancelled.flag and "download cancelled - cancellation" or "download cancelled - timeout"
            local typ = opts.cancelled and opts.cancelled.flag and "cancelled" or "timeout"
            return nil, { message = msg, type = typ, partial_pages = index - 1, total_pages = #page_urls }
        end
        local ok_fetch, bytes, status, fetch_err = net.download(url)
        if not ok_fetch then
            writer:close()
            os.remove(tmp_path)
            return nil, err(fetch_err and fetch_err.message or status or "page download failed", "download")
        end

        local entry_name = string.format("%04d.%s", index, get_page_ext(url))
        local added = writer:addFileFromMemory(entry_name, bytes, os.time())
        if not added then
            writer:close()
            os.remove(tmp_path)
            return nil, err(writer.err or "failed to add page to archive", "io")
        end

        if opts.progress_callback then
            opts.progress_callback(index, #page_urls)
        end
    end

    writer:close()

    local renamed, rename_err = os.rename(tmp_path, path)
    if not renamed then
        os.remove(tmp_path)
        return nil, err(rename_err or "failed to finalize archive", "io")
    end

    return path, nil
end

local function set_prefetch_state(source_id, manga_id, chapter_id, state, detail)
    prefetch_registry[key_of(source_id, manga_id, chapter_id)] = {
        state = state,
        detail = detail,
        updated_at = os.time(),
    }
end

function M.get_chapter_cache_path(source_id, manga_id, chapter_id)
    return chapter_path(source_id, manga_id, chapter_id)
end

function M.get_cached_chapter_path(source_id, manga_id, chapter_id)
    local path = chapter_path(source_id, manga_id, chapter_id)
    if path and file_exists(path) then
        return path
    end
    return nil
end

function M.get_prefetch_state(source_id, manga_id, chapter_id)
    return prefetch_registry[key_of(source_id, manga_id, chapter_id)]
end

function M.prepare_chapter(source_id, manga_id, chapter_id, opts)
    opts = opts or {}

    if manga_id == nil or chapter_id == nil then
        return nil, err("invalid chapter identity", "invalid")
    end
    if not ok_api or not api or type(api.fetch_chapter_page_urls) ~= "function" then
        return nil, err("api module unavailable", "dependency")
    end

    local existing = M.get_cached_chapter_path(source_id, manga_id, chapter_id)
    if existing then
        set_prefetch_state(source_id, manga_id, chapter_id, "ready", existing)
        return {
            cbz = existing,
            source_id = source_id,
            manga_id = manga_id,
            chapter_id = chapter_id,
            from_cache = true,
        }, nil
    end

    set_prefetch_state(source_id, manga_id, chapter_id, "running", "fetching_pages")
    local urls, fetch_err = api.fetch_chapter_page_urls(chapter_id, opts.format)
    if fetch_err then
        set_prefetch_state(source_id, manga_id, chapter_id, "failed", fetch_err and fetch_err.message or "no pages")
        return nil, err(fetch_err and fetch_err.message or "no page urls", "fetch_urls")
    end
    if not urls or #urls == 0 then
        set_prefetch_state(source_id, manga_id, chapter_id, "failed", "no pages")
        return nil, err("no page urls", "fetch_urls")
    end

    if opts.progress_callback then
        opts.progress_callback(0, #urls)
    end

    local path = chapter_path(source_id, manga_id, chapter_id)
    if not path then
        set_prefetch_state(source_id, manga_id, chapter_id, "failed", "cache_path")
        return nil, err("unable to determine cache path", "io")
    end

    local built, build_err = build_cbz(path, urls, opts)
    if not built then
        set_prefetch_state(source_id, manga_id, chapter_id, "failed", build_err and build_err.message or "build_failed")
        return nil, build_err
    end

    set_prefetch_state(source_id, manga_id, chapter_id, "ready", built)
    return {
        cbz = built,
        source_id = source_id,
        manga_id = manga_id,
        chapter_id = chapter_id,
        from_cache = false,
    }, nil
end

function M.prefetch_chapter(source_id, manga_id, chapter_id, opts)
    opts = opts or {}

    local state = M.get_prefetch_state(source_id, manga_id, chapter_id)
    if state and (state.state == "running" or state.state == "ready") then
        return true, nil
    end

    set_prefetch_state(source_id, manga_id, chapter_id, "queued", "scheduled")

    if opts.sync then
        local _, prepare_err = M.prepare_chapter(source_id, manga_id, chapter_id, opts)
        if prepare_err then
            return false, prepare_err
        end
        return true, nil
    end

    if not ok_uimanager or not UIManager or type(UIManager.scheduleIn) ~= "function" then
        local _, prepare_err = M.prepare_chapter(source_id, manga_id, chapter_id, opts)
        if prepare_err then
            return false, prepare_err
        end
        return true, nil
    end

    UIManager:scheduleIn(0, function()
        local _, prepare_err = M.prepare_chapter(source_id, manga_id, chapter_id, opts)
        if prepare_err and ok_log and log and type(log.warn) == "function" then
            log.warn("session_transition event=prefetch status=failed source=", tostring(source_id), " manga=", tostring(manga_id), " chapter=", tostring(chapter_id), " reason=", tostring(prepare_err.message))
        end
    end)

    return true, nil
end

function M.retain_window(source_id, manga_id, keep_chapter_ids)
    if not ok_lfs or not lfs then
        return false, err("lfs unavailable", "dependency")
    end

    local ok_cache, cache_err = ensure_cache_dir()
    if not ok_cache then
        return false, cache_err
    end

    local keep = keep_chapter_ids or {}
    local prefix = sanitize_filename(source_id or "unknown") .. "_" .. sanitize_filename(manga_id) .. "_"

    for entry in lfs.dir(chapter_cache_dir) do
        if entry ~= "." and entry ~= ".." and entry:sub(1, #prefix) == prefix and entry:sub(-4) == ".cbz" then
            local chapter_token = entry:sub(#prefix + 1, -5)
            if not keep[tostring(chapter_token)] then
                os.remove(chapter_cache_dir .. entry)
            end
        end
    end

    return true, nil
end

function M.retain_global(keep_file_paths)
    local ok_cache, cache_err = ensure_cache_dir()
    if not ok_cache then
        return false, cache_err
    end

    local keep = keep_file_paths or {}
    local removed = 0
    local files = list_cbz_files()
    for _, full_path in ipairs(files) do
        if not keep[full_path] then
            if remove_file(full_path) then
                removed = removed + 1
            end
        end
    end

    return true, { removed = removed }
end

return M
