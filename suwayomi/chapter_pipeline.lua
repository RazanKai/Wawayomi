-- Chapter Asset Pipeline
-- Downloads chapter image assets using Suwayomi GraphQL/REST contracts and prepares a temporary local folder for reading.

local api = require("suwayomi.api")
local net = require("suwayomi.net")

local M = {}

local last_temp_dir = nil

local function safe_require(mod)
    local ok, m = pcall(require, mod)
    if ok and m then
        return m
    end
    return nil
end

local remove_dir -- forward declaration for cleanup helper

local function cleanup_last_temp_dir()
    if last_temp_dir and last_temp_dir ~= "" then
        if remove_dir then
            remove_dir(last_temp_dir)
        end
        last_temp_dir = nil
    end
end

local function get_plugin_root()
    -- Attempt to derive the plugin root path based on this file's location.
    local info = debug.getinfo(1, "S")
    if not info or not info.source then
        return nil
    end
    local path = tostring(info.source)
    if path:sub(1, 1) == "@" then
        path = path:sub(2)
    end
    -- Remove filename (chapter_pipeline.lua)
    path = path:match("^(.*)/[^/]+$") or path
    return path
end

local function ensure_dir(path)
    if not path or path == "" then
        return false, "invalid path"
    end
    local ok, err = os.execute("mkdir -p '" .. path .. "'")
    if not ok then
        return false, err
    end
    return true
end

local function remove_dir(path)
    if not path or path == "" then
        return false, "invalid path"
    end
    local ok, err = os.execute("rm -rf '" .. path .. "'")
    if not ok then
        return false, err
    end
    return true
end

local function sanitize_filename(name)
    if not name then
        return ""
    end
    return name:gsub("[^%w%-%._]", "_")
end

local function build_temp_dir(manga_id, chapter_id)
    local root = get_plugin_root()
    if not root then
        return nil, "unable to determine plugin path"
    end

    local tmp_dir = root .. "/tmp"
    local subdir = string.format("%s/%s_%s", tmp_dir, sanitize_filename(tostring(manga_id)), sanitize_filename(tostring(chapter_id)))

    local ok, err = ensure_dir(subdir)
    if not ok then
        return nil, err
    end
    return subdir
end

local function write_file(path, data)
    local fh, err = io.open(path, "wb")
    if not fh then
        return false, err
    end
    fh:write(data)
    fh:close()
    return true
end

local function download_and_save(url, dest_path)
    local ok, data, status, err = net.download(url)
    if not ok then
        return false, err
    end
    local written, werr = write_file(dest_path, data)
    if not written then
        return false, werr
    end
    return true
end

-- Opens a file or directory in the KOReader reader.
-- Uses apps/reader/readerui (confirmed KOReader module path; validated against koreader/koreader master).
-- ReaderUI:showReader(file) accepts a file path; ReaderUI.instance:switchDocument(file) switches
-- an already-open reader to a new document.
-- If path is a directory, falls back to opening the first sorted file inside it.
local function open_with_koreader(path)
    local ok_rui, ReaderUI = pcall(require, "apps/reader/readerui")
    if not ok_rui or type(ReaderUI) ~= "table" then
        return false, "ReaderUI module unavailable"
    end

    -- Resolve directory paths to the first sorted file inside.
    local open_path = path
    local ok_lfs2, lfs2 = pcall(require, "lfs")
    if ok_lfs2 and lfs2 then
        local attr_ok, attr = pcall(lfs2.attributes, path, "mode")
        if attr_ok and attr == "directory" then
            local files = {}
            local iter_ok, iter_err = pcall(function()
                for name in lfs2.dir(path) do
                    if name ~= "." and name ~= ".." then
                        table.insert(files, name)
                    end
                end
            end)
            if iter_ok and #files > 0 then
                table.sort(files)
                open_path = path .. "/" .. files[1]
            end
        end
    end

    -- If a reader is already open, switch it to the new document.
    if ReaderUI.instance and type(ReaderUI.instance.switchDocument) == "function" then
        local ok, err = pcall(ReaderUI.instance.switchDocument, ReaderUI.instance, open_path)
        if ok then
            return true
        end
        -- Fall through to showReader on failure.
    end

    -- Open a new reader instance.
    if type(ReaderUI.showReader) == "function" then
        local ok, err = pcall(ReaderUI.showReader, ReaderUI, open_path)
        if ok then
            return true
        end
        return false, tostring(err)
    end

    return false, "No known KOReader open API available"
end

function M.prepare_chapter_assets(manga_id, chapter_id, opts)
    -- opts: { format = "", updateProgress = true }
    local urls, err = api.fetch_chapter_page_urls(chapter_id, opts and opts.format)
    if not urls then
        return nil, { message = tostring(err and err.message or err or "failed to fetch page URLs"), type = "fetch_urls" }
    end

    if type(urls) ~= "table" or #urls == 0 then
        return nil, { message = "No page URLs returned", type = "no_pages" }
    end

    local tmp_dir, td_err = build_temp_dir(manga_id, chapter_id)
    if not tmp_dir then
        return nil, { message = tostring(td_err or "failed to create temp dir"), type = "io" }
    end

    local page_paths = {}
    local success = true
    local failure_reason = nil

    for i, url in ipairs(urls) do
        local ext = url:match("%.([a-zA-Z0-9]+)%??") or "jpg"
        local filename = string.format("%04d.%s", i, ext)
        local dest = tmp_dir .. "/" .. filename

        local ok, derr = download_and_save(url, dest)
        if not ok then
            success = false
            failure_reason = derr
            break
        end
        table.insert(page_paths, dest)
    end

    if not success then
        remove_dir(tmp_dir)
        return nil, { message = tostring(failure_reason or "download failed"), type = "download" }
    end

    return {
        success = true,
        dir = tmp_dir,
        pages = page_paths,
        count = #page_paths,
    }, nil
end

function M.open_assets_in_reader(result)
    if not result or not result.dir then
        return false, { message = "No prepared assets provided", type = "invalid" }
    end

    -- Clean up any previously created temp directory before opening new chapter.
    cleanup_last_temp_dir()

    local ok, err = open_with_koreader(result.dir)
    if not ok then
        -- Failure should clean up the purchased assets to avoid stale storage.
        remove_dir(result.dir)
        return false, { message = tostring(err or "failed to open in reader"), type = "open" }
    end

    -- If open succeeded, keep directory around until next open or explicit cleanup.
    last_temp_dir = result.dir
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
    return true
end

return M
