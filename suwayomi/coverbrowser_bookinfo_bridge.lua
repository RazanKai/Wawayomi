-- Bridge virtual Suwayomi entries into KOReader CoverBrowser BookInfoManager.
-- This allows Mosaic/List cover renderers to consume non-filesystem manga entries.

local M = {}

local net = require("suwayomi.net")
local ok_lfs, lfs = pcall(require, "lfs")

local installed = false
local BookInfoManager = nil
local RenderImage = nil
local original_getBookInfo = nil

-- filepath -> metadata
local registry = {}

local function string_or_nil(value)
    if value == nil then
        return nil
    end
    local t = type(value)
    if t == "string" then
        return value
    end
    if t == "number" or t == "boolean" then
        return tostring(value)
    end
    -- Reject userdata/table/function/thread values.
    return nil
end

local function string_or_empty(value)
    return string_or_nil(value) or ""
end

local function to_authors(meta)
    local author = string_or_empty(meta.author)
    if author ~= "" then
        return author
    end
    return ""
end

local function build_virtual_bookinfo(meta, do_cover_image)
    local info = {
        been_opened = false,
        status = nil,
        percent_finished = nil,
        pages = tonumber(meta.pages) or 0,
        title = string_or_empty(meta.title),
        authors = to_authors(meta),
        series = string_or_empty(meta.series),
        series_index = nil,
        language = string_or_empty(meta.language) ~= "" and string_or_empty(meta.language) or "en",
        keywords = nil,
        description = string_or_nil(meta.description),
        has_meta = true,
        cover_fetched = true,
        cover_sizetag = "",
        has_cover = nil,
        ignore_meta = nil,
        ignore_cover = nil,
    }

    if do_cover_image and meta.cover_url and meta.cover_url ~= "" and RenderImage and type(RenderImage.renderImageData) == "function" then
        local cover_url = meta.cover_url or ""
        if cover_url:sub(1, 1) == "/" then
            local ok_cfg, config = pcall(require, "suwayomi.config")
            if ok_cfg then
                cover_url = config.get_server_url() .. cover_url
            end
        end
        local ok, data, _, err = net.download(cover_url)
        if ok and data and #data > 0 then
            local bb = RenderImage:renderImageData(data, #data)
            if bb then
                info.cover_bb = bb
                info.cover_w = bb.w
                info.cover_h = bb.h
                info.cover_bb_type = bb:getType()
                info.cover_bb_stride = tonumber(bb.stride)
                info.has_cover = true
            end
        end
    end

    return info
end

function M.register_items(items)
    if type(items) ~= "table" then
        return
    end
    for filepath, meta in pairs(items) do
        if type(filepath) == "string" and type(meta) == "table" then
            registry[filepath] = {
                meta = meta,
                cached_no_cover = nil,
                cached_with_cover = nil,
            }
            -- Pre-populate BookInfoManager DB so extractInBackground sees this filepath as already
            -- processed and skips spawning a subprocess. The subprocess would crash on lfs.attributes
            -- for virtual paths; KOReader's captured function references prevent our extractInBackground
            -- patch from intercepting the call.
            if BookInfoManager and type(BookInfoManager.saveBookInfo) == "function" then
                local dummy = { has_meta = true, cover_fetched = true, has_cover = false }
                pcall(BookInfoManager.saveBookInfo, BookInfoManager, filepath, dummy)
            end
        end
    end
end

function M.clear_items()
    registry = {}
end

function M.install()
    if installed then
        return true
    end

    local ok_bi, bi = pcall(require, "bookinfomanager")
    if not ok_bi or type(bi) ~= "table" then
        return false
    end

    local ok_ri, ri = pcall(require, "ui/renderimage")
    if ok_ri and type(ri) == "table" and type(ri.renderImageData) == "function" then
        RenderImage = ri
    end
    if not RenderImage then
        local ok_log, log = pcall(require, "logger")
        if ok_log then
            log.warn("suwayomi: RenderImage unavailable — covers will not render in mosaic view")
        end
    end

    BookInfoManager = bi
    original_getBookInfo = BookInfoManager.getBookInfo
    if type(original_getBookInfo) ~= "function" then
        return false
    end

    BookInfoManager.getBookInfo = function(self, filepath, do_cover_image)
        local node = registry[filepath]
        if node then
            if do_cover_image then
                if not node.cached_with_cover then
                    node.cached_with_cover = build_virtual_bookinfo(node.meta, true)
                end
                return node.cached_with_cover
            end
            if not node.cached_no_cover then
                node.cached_no_cover = build_virtual_bookinfo(node.meta, false)
            end
            return node.cached_no_cover
        end

        return original_getBookInfo(self, filepath, do_cover_image)
    end

    local original_extractInBackground = BookInfoManager.extractInBackground
    if type(original_extractInBackground) == "function" then
        BookInfoManager.extractInBackground = function(self, file, ...)
            if type(file) == "string" and registry[file] then
                -- Virtual item: getBookInfo handles synchronous lookup.
                -- Skip background extraction — the file does not exist on the filesystem
                -- and extractBookInfo would crash on lfs.attributes returning nil.
                return
            end
            if type(file) == "string" and ok_lfs and lfs and not lfs.attributes(file) then
                return
            end
            return original_extractInBackground(self, file, ...)
        end
    end

    installed = true
    return true
end

return M
