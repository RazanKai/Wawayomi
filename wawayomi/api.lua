-- Suwayomi API adapter
-- Normalizes Suwayomi server responses into stable plugin-safe models.

local net = require("wawayomi.net")
local json_codec = require("wawayomi.json_codec")
local ok_cfg, config = pcall(require, "wawayomi.config")
local ok_log, log = pcall(require, "wawayomi.log")

local M = {}

-- Utility to normalize an array of objects into consistent plugin models.
local function normalize_items(items, mapper)
    local out = {}
    if type(items) ~= "table" then
        return out
    end
    for _, item in ipairs(items) do
        local ok, mapped = pcall(mapper, item)
        if ok and mapped then
            table.insert(out, mapped)
        end
    end
    return out
end

local function safe_field(obj, field, alt)
    if type(obj) == "table" and obj[field] ~= nil then
        return obj[field]
    end
    return alt
end

local function safe_text(value, alt)
    if value == nil then
        return alt
    end
    local t = type(value)
    if t == "string" then
        return value
    end
    if t == "number" or t == "boolean" then
        return tostring(value)
    end
    -- Reject userdata/table/function/thread values (e.g. rapidjson/cjson null sentinels).
    return alt
end

local function normalize_source(raw)
    return {
        id = safe_field(raw, "id") or safe_field(raw, "sourceId") or safe_field(raw, "key"),
        name = safe_field(raw, "name") or safe_field(raw, "displayName") or "",
        language = safe_field(raw, "lang") or safe_field(raw, "language") or "",
        icon = safe_field(raw, "iconUrl") or safe_field(raw, "icon") or "",
        supports_latest = safe_field(raw, "supportsLatest") or false,
        is_configurable = safe_field(raw, "isConfigurable") or false,
        is_nsfw = safe_field(raw, "isNsfw") or false,
        base_url = safe_field(raw, "baseUrl") or "",
    }
end

local function normalize_manga(raw)
    local title = safe_text(safe_field(raw, "title") or safe_field(raw, "name"), "")
    local author = safe_text(safe_field(raw, "author"), "")
    local artist = safe_text(safe_field(raw, "artist"), "")
    local genre_raw = safe_field(raw, "genre")
    local genre = ""
    if type(genre_raw) == "table" then
        local pieces = {}
        for _, part in ipairs(genre_raw) do
            if type(part) == "string" and part:match("%S") then
                table.insert(pieces, part)
            end
        end
        genre = table.concat(pieces, ", ")
    else
        genre = safe_text(genre_raw, "")
    end
    local description = safe_text(safe_field(raw, "description"), "")
    local status = safe_text(safe_field(raw, "status"), "")
    local cover = safe_text(safe_field(raw, "cover") or safe_field(raw, "thumbnailUrl"), "")
    if type(cover) == "string" and cover:sub(1, 1) == "/" and ok_cfg and config and type(config.get_server_url) == "function" then
        local base = config.get_server_url() or ""
        if base:sub(-1) == "/" then
            base = base:sub(1, -2)
        end
        cover = base .. cover
    end
    local updated_at = safe_field(raw, "latestUploadedChapter")
    if type(updated_at) == "table" then
        updated_at = safe_text(safe_field(updated_at, "id") or safe_field(updated_at, "url") or safe_field(updated_at, "name"), "")
    end
    return {
        id = safe_field(raw, "id") or safe_field(raw, "mangaId") or safe_field(raw, "uuid"),
        source_id = safe_field(raw, "sourceId") or safe_field(raw, "source") or "",
        title = title,
        url = safe_field(raw, "url") or "",
        cover = cover,
        author = author,
        artist = artist,
        genre = genre,
        description = description,
        status = status,
        in_library = safe_field(raw, "inLibrary") or false,
        updated_at = updated_at,
    }
end

local function normalize_chapter(raw)
    return {
        id = safe_field(raw, "id") or safe_field(raw, "chapterId") or "",
        manga_id = safe_field(raw, "mangaId") or "",
        title = safe_field(raw, "name") or safe_field(raw, "title") or "",
        number = safe_field(raw, "chapterNumber") or safe_field(raw, "chapter") or nil,
        scanlator = safe_field(raw, "scanlator") or "",
        upload_date = safe_field(raw, "uploadDate") or nil,
        page_count = safe_field(raw, "pageCount") or nil,
        is_read = safe_field(raw, "isRead") or false,
        is_bookmarked = safe_field(raw, "isBookmarked") or false,
        last_page_read = safe_field(raw, "lastPageRead") or nil,
    }
end


local function apply_chapter_sort(chapters)
    if not ok_cfg or not config or type(config.get_chapter_sort) ~= "function" then
        if ok_log then log.warn("[api] apply_chapter_sort: config missing or failed") end
        return chapters
    end
    local sort_pref = config.get_chapter_sort()
    if ok_log then log.info("[api] apply_chapter_sort: using sort_pref = " .. tostring(sort_pref)) end

    local function get_num(c) return tonumber((type(c) == "table" and c.number) or 0) or 0 end
    local function get_date(c)
        local d = (type(c) == "table" and c.upload_date) or ""
        -- If it's a numeric timestamp (epoch), compare as number
        local num_d = tonumber(d)
        if num_d ~= nil then
            return num_d
        end
        return tostring(d)
    end

    if sort_pref == "chapter_number" then
        table.sort(chapters, function(a, b)
            local a_num, b_num = get_num(a), get_num(b)
            if a_num == b_num then return false end
            return a_num < b_num
        end)
    elseif sort_pref == "date_newest" or sort_pref == nil or sort_pref == "" then
        table.sort(chapters, function(a, b)
            local a_date, b_date = get_date(a), get_date(b)
            if type(a_date) == type(b_date) and a_date ~= b_date then
                return a_date > b_date
            elseif type(a_date) ~= type(b_date) then
                return tostring(a_date) > tostring(b_date)
            end
            local a_num, b_num = get_num(a), get_num(b)
            if a_num == b_num then return false end
            return a_num > b_num
        end)
    elseif sort_pref == "date_oldest" then
        table.sort(chapters, function(a, b)
            local a_date, b_date = get_date(a), get_date(b)
            if type(a_date) == type(b_date) and a_date ~= b_date then
                return a_date < b_date
            elseif type(a_date) ~= type(b_date) then
                return tostring(a_date) < tostring(b_date)
            end
            local a_num, b_num = get_num(a), get_num(b)
            if a_num == b_num then return false end
            return a_num < b_num
        end)
    end
    return chapters
end



local function extract_manga_nodes(parsed)
    if type(parsed) ~= "table" then
        return {}, false
    end

    if parsed.mangaList and type(parsed.mangaList) == "table" then
        local ml = parsed.mangaList
        if type(ml[1]) == "table" then
            return ml, parsed.hasNextPage or parsed.hasNext or false
        end
    end

    return {}, false
end

-- ========= GraphQL API Contracts =========

local GRAPHQL_SOURCES_QUERY = [[
query sources {
  sources {
    nodes {
      id
      name
      displayName
      lang
      iconUrl
      supportsLatest
      isConfigurable
      isNsfw
      baseUrl
    }
  }
}
]]

local GRAPHQL_SOURCES_QUERY_NO_BASEURL = [[
query sources {
    sources {
        nodes {
            id
            name
            displayName
            lang
            iconUrl
            supportsLatest
            isConfigurable
            isNsfw
        }
    }
}
]]

local GRAPHQL_SOURCES_QUERY_MINIMAL = [[
query sources {
    sources {
        nodes {
            id
            name
            lang
        }
    }
}
]]

-- Schema note (Suwayomi v2.1.x): fetchSourceManga uses FetchSourceMangaInput with
-- fields: source (LongString), type (FetchSourceMangaType enum: SEARCH/POPULAR/LATEST),
-- page (Int), query (String?). Response FetchSourceMangaPayload has:
-- mangas: [MangaType!]! (direct array, NOT a Relay connection with nodes),
-- hasNextPage: Boolean.
-- Confirmed on-device: server requires an input: wrapper for this mutation.
local GRAPHQL_FETCH_SOURCE_MANGA = [[
mutation fetchSourceManga($input: FetchSourceMangaInput!) {
  fetchSourceManga(input: $input) {
    mangas {
      id
      sourceId
      url
      title
      thumbnailUrl
      author
      artist
      genre
      description
      status
      inLibrary
      latestUploadedChapter {
        id
      }
    }
    hasNextPage
  }
}
]]


-- Confirmed on-device mutation argument styles:
-- fetchSourceManga: top-level args (no input: wrapper)
-- fetchChapters, fetchManga, fetchChapterPages: input: wrapper required
-- chapterId uses Int! — the ID scalar is not recognized by this server.
-- FetchChapterPagesPayload has a `pages` field ([String!]!), not `urls`.
-- Confirmed from Suwayomi v2.1.1867 server source.
local GRAPHQL_FETCH_CHAPTER_PAGES = [[
mutation fetchChapterPages($chapterId: Int!, $format: String) {
  fetchChapterPages(input: { chapterId: $chapterId, format: $format }) {
    pages
  }
}
]]

-- Schema note (Suwayomi v2.1.x): fetchChapters mutation uses FetchChaptersInput with
-- field mangaId: Int!. Response FetchChaptersPayload has:
-- chapters: [ChapterType!]! (direct array, NOT paginated — returns complete chapter list).
-- Confirmed on-device: server requires input: wrapper. Note: fetchSourceManga also uses input wrapper.
local GRAPHQL_FETCH_CHAPTERS = [[
mutation fetchChapters($mangaId: Int!) {
  fetchChapters(input: { mangaId: $mangaId }) {
    chapters {
      id
      url
      name
      chapterNumber
      scanlator
      uploadDate
      pageCount
      isRead
      isBookmarked
      lastPageRead
    }
  }
}
]]

-- Schema note (Suwayomi v2.1.x): updateManga mutation uses UpdateMangaInput with
-- fields: id (Int!, required), patch (UpdateMangaPatchInput!, required).
-- UpdateMangaPatchInput only exposes inLibrary: Boolean.
-- Response UpdateMangaPayload has: manga: MangaType! (non-null).
-- Confirmed via live server introspection.
local GRAPHQL_UPDATE_MANGA = [[
mutation updateManga($id: Int!, $inLibrary: Boolean!) {
  updateManga(input: { id: $id, patch: { inLibrary: $inLibrary } }) {
    manga {
      id
      sourceId
      url
      title
      thumbnailUrl
      description
      author
      artist
      genre
      status
      inLibrary
      latestUploadedChapter {
        id
      }
    }
  }
}
]]

-- Schema note (Suwayomi v2.1.x): mangas query accepts a condition argument
-- (MangaConditionInput) with an inLibrary: Boolean field. Response is
-- MangaNodeList with a nodes array (not a Relay connection with edges/cursor pagination).
-- Confirmed via live server introspection and test query.
local GRAPHQL_LIST_LIBRARY_MANGA = [[
query listLibraryManga {
  mangas(condition: { inLibrary: true }) {
    nodes {
      id
      sourceId
      url
      title
      thumbnailUrl
      description
      author
      artist
      genre
      status
      inLibrary
      latestUploadedChapter {
        id
      }
    }
  }
}
]]

-- Schema note (Suwayomi v2.1.x): fetchManga mutation uses FetchMangaInput with
-- field id: Int!. Response FetchMangaPayload has:
-- manga: MangaType (nested under fetchManga.manga in the response data).
-- Confirmed by analogy with fetchChapters (same mutation family): server requires input: wrapper.
local GRAPHQL_FETCH_MANGA = [[
mutation fetchManga($id: Int!) {
  fetchManga(input: { id: $id }) {
    manga {
      id
      sourceId
      url
      title
      thumbnailUrl
      description
      author
      artist
      genre
      status
      inLibrary
      latestUploadedChapter {
        id
      }
    }
  }
}
]]

-- ========= Adapter functions =========

function M.list_sources()
    local queries = {
        GRAPHQL_SOURCES_QUERY,
        GRAPHQL_SOURCES_QUERY_NO_BASEURL,
        GRAPHQL_SOURCES_QUERY_MINIMAL,
    }

    local last_err = nil
    for _, q in ipairs(queries) do
        local ok, data, status, err = net.graphql(q)
        if ok then
            local nodes = {}
            if data and data.sources and data.sources.nodes then
                nodes = data.sources.nodes
            end
            return normalize_items(nodes, normalize_source), nil
        end
        last_err = err
    end

    if last_err then
        return nil, last_err
    end
    return nil, { message = "Failed to load sources", type = "unknown" }
end

function M.fetch_source_manga(source_id, kind, page, query, filters)
    local kind_u = tostring(kind or "POPULAR")

    -- Route SEARCH through the GraphQL fetchSourceManga mutation.
    -- The REST search endpoint was unreliable in v2.1.x; the GraphQL mutation
    -- explicitly supports type=SEARCH with a query string argument.
    if kind_u == "SEARCH" then
        local vars = {
            input = {
                source = tostring(source_id),
                type = "SEARCH",
                page = page or 1,
                query = query or "",
            },
        }
        local ok_gql, gql_data, _, gql_err = net.graphql(GRAPHQL_FETCH_SOURCE_MANGA, vars)
        if not ok_gql then
            return nil, gql_err
        end
        local fsm = gql_data and safe_field(gql_data, "fetchSourceManga")
        if not fsm then
            return nil, { message = "fetchSourceManga response missing", type = "parse_error" }
        end
        -- mangas is a direct array in FetchSourceMangaPayload (not a Relay connection)
        local mangas_raw = safe_field(fsm, "mangas") or {}
        if type(mangas_raw) ~= "table" then
            mangas_raw = {}
        end
        local hasNext = safe_field(fsm, "hasNextPage") or false
        return normalize_items(mangas_raw, normalize_manga), hasNext
    end

    -- Prefer REST for POPULAR/LATEST browsing; response contracts are stable
    -- across server variants (`PagedMangaListDataClass`).
    local rest_path
    if kind_u == "POPULAR" then
        rest_path = string.format("/source/%s/popular/%s", tostring(source_id), tostring(page or 1))
    elseif kind_u == "LATEST" then
        rest_path = string.format("/source/%s/latest/%s", tostring(source_id), tostring(page or 1))
    else
        rest_path = string.format("/source/%s/popular/%s", tostring(source_id), tostring(page or 1))
    end

    local ok_rest, body, status_rest, rest_err = net.get(rest_path, nil)
    if not ok_rest then
        return nil, rest_err
    end

    local parsed, dec_err = json_codec.decode(body)
    if not parsed then
        return nil, { message = "Failed to parse source response: " .. tostring(dec_err), type = "parse_error" }
    end

    local nodes, hasNext = extract_manga_nodes(parsed)
    local list = normalize_items(nodes, normalize_manga)
    return list, hasNext
end

function M.get_chapter_list(manga_id, page)
    local ok, data, status, err = net.graphql(GRAPHQL_FETCH_CHAPTERS, {
        mangaId = tonumber(manga_id) or manga_id,
    })
    if not ok then
        return nil, nil, err
    end

    local nodes = {}
    if data and data.fetchChapters and data.fetchChapters.chapters then
        nodes = data.fetchChapters.chapters
    end
    local list = normalize_items(nodes, normalize_chapter)
    return apply_chapter_sort(list), false, nil
end

function M.global_search(query, page)
    -- Global source search (fan-out) endpoint.
    -- Expected route: /api/v1/sources/all/search?query=...&page=...
    -- Returns grouped results per source, with per-source errors possible.
    if not query or query == "" then
        return nil, { message = "Query is required", type = "invalid" }
    end

    local params = {
        query = query,
        page = page or 1,
    }

    local ok, body, status, err = net.get_raw("/sources/all/search", params)
    if not ok and status == 404 then
        ok, body, status, err = net.get("/sources/all/search", params)
    end
    if not ok then
        return nil, err
    end

    if not json_codec.available() then
        return nil, { message = "JSON module not available", type = "missing_dependency" }
    end

    local parsed, dec_err = json_codec.decode(body)
    if type(parsed) ~= "table" then
        return nil, { message = "Failed to parse global search response", type = "parse_error" }
    end

    -- Determine the result structure; support a few variations.
    local groups = {}
    local hasNext = false

    -- If response is wrapped in `results` field.
    if parsed.results and type(parsed.results) == "table" then
        for _, entry in ipairs(parsed.results) do
            local src = nil
            if entry.source then
                src = normalize_source(entry.source)
            elseif entry.sourceId then
                src = { id = entry.sourceId, name = entry.sourceId }
            end

            local mangas = {}
            local groupHasNext = false
            if entry.mangas then
                if entry.mangas.nodes then
                    mangas = normalize_items(entry.mangas.nodes, normalize_manga)
                elseif type(entry.mangas) == "table" then
                    mangas = normalize_items(entry.mangas, normalize_manga)
                end
                groupHasNext = entry.mangas.hasNextPage or entry.mangas.hasNext or false
            end

            local groupErr = nil
            if entry.error then
                groupErr = { message = tostring(entry.error.message or entry.error), type = entry.error.type }
            end

            table.insert(groups, {
                source = src or { id = "unknown", name = "Unknown" },
                mangas = mangas,
                hasNext = groupHasNext,
                error = groupErr,
            })
        end

        hasNext = parsed.hasNext or (parsed.page and parsed.totalPages and parsed.page < parsed.totalPages)
    elseif parsed.sources and type(parsed.sources) == "table" then
        -- Alternate structure: sources list with embedded results.
        for _, entry in ipairs(parsed.sources) do
            local src = normalize_source(entry)
            local mangas = {}
            local groupHasNext = entry.hasNext or false
            if entry.mangas and entry.mangas.nodes then
                mangas = normalize_items(entry.mangas.nodes, normalize_manga)
                groupHasNext = entry.mangas.hasNextPage or groupHasNext
            end
            local errMessage = entry.error and entry.error.message
            local groupErr = errMessage and { message = tostring(errMessage), type = entry.error.type }
            table.insert(groups, {
                source = src,
                mangas = mangas,
                hasNext = groupHasNext,
                error = groupErr,
            })
        end
        hasNext = parsed.hasNext or false
    else
        -- Fallback: if returned an object of sourceId -> results mapping
        for key, value in pairs(parsed) do
            if type(value) == "table" then
                local src = { id = key, name = key }
                local mangas = {}
                local groupHasNext = false
                local groupErr = nil
                if value.error then
                    groupErr = { message = tostring(value.error.message or value.error), type = value.error.type }
                end
                if value.results then
                    mangas = normalize_items(value.results, normalize_manga)
                elseif value.mangas then
                    mangas = normalize_items(value.mangas, normalize_manga)
                end
                if value.hasNext ~= nil then
                    groupHasNext = value.hasNext
                end
                table.insert(groups, {
                    source = src,
                    mangas = mangas,
                    hasNext = groupHasNext,
                    error = groupErr,
                })
            end
        end
    end

    return {
        supported = true,
        query = query,
        page = page or 1,
        hasNext = hasNext,
        groups = groups,
    }, nil
end

function M.fetch_chapter_page_urls(chapter_id, format)
    local ok, data, status, err = net.graphql(GRAPHQL_FETCH_CHAPTER_PAGES, { chapterId = chapter_id, format = format })
    if not ok then
        return nil, err
    end
    local raw_pages = {}
    if data and data.fetchChapterPages and data.fetchChapterPages.pages then
        raw_pages = data.fetchChapterPages.pages
    end
    local urls = {}
    for _, page in ipairs(raw_pages) do
        if type(page) == "string" then
            if page:sub(1, 1) == "/" then
                local base = ok_cfg and config.get_server_url() or ""
                table.insert(urls, base .. page)
            else
                table.insert(urls, page)
            end
        end
    end
    return urls, nil
end

function M.fetch_chapters(manga_id)
    local ok, data, _, err = net.graphql(GRAPHQL_FETCH_CHAPTERS, { mangaId = manga_id })
    if not ok then
        return nil, err
    end
    local payload = data and safe_field(data, "fetchChapters")
    if not payload then
        return nil, { message = "fetchChapters response missing", type = "parse_error" }
    end
    local chapters_raw = safe_field(payload, "chapters") or {}
    if type(chapters_raw) ~= "table" then
        chapters_raw = {}
    end
    local normalized = normalize_items(chapters_raw, normalize_chapter)
    return apply_chapter_sort(normalized), nil
end

function M.fetch_manga_detail(manga_id)
    local ok, data, _, err = net.graphql(GRAPHQL_FETCH_MANGA, { id = manga_id })
    if not ok then
        return nil, err
    end
    local payload = data and safe_field(data, "fetchManga")
    if not payload then
        return nil, { message = "fetchManga response missing", type = "parse_error" }
    end
    local raw = safe_field(payload, "manga")
    if not raw then
        return nil, { message = "fetchManga manga field missing", type = "not_found" }
    end
    return normalize_manga(raw), nil
end

function M.update_manga_library(manga_id, in_library)
    local ok_pcall, result, err = pcall(function()
        local vars = {
            id = tonumber(manga_id),
            inLibrary = in_library,
        }
        local ok, data, _, gql_err = net.graphql(GRAPHQL_UPDATE_MANGA, vars)
        if not ok then
            return nil, gql_err
        end
        local payload = data and safe_field(data, "updateManga")
        if not payload then
            return nil, { message = "updateManga response missing", type = "parse_error" }
        end
        local raw = safe_field(payload, "manga")
        if not raw then
            return nil, { message = "updateManga manga field missing", type = "not_found" }
        end
        return normalize_manga(raw), nil
    end)
    if not ok_pcall then
        return nil, { message = tostring(result), type = "internal" }
    end
    return result, err
end

function M.list_library_manga()
    local ok_pcall, result, err = pcall(function()
        local ok, data, _, gql_err = net.graphql(GRAPHQL_LIST_LIBRARY_MANGA)
        if not ok then
            return nil, gql_err
        end
        local nodes = {}
        if data and data.mangas and type(data.mangas.nodes) == "table" then
            nodes = data.mangas.nodes
        end
        return normalize_items(nodes, normalize_manga), nil
    end)
    if not ok_pcall then
        return nil, { message = tostring(result), type = "internal" }
    end
    return result, err
end

function M.faux_global_search(sources, query)
    local groups = {}
    if type(sources) == "table" then
        for _, src in ipairs(sources) do
            local results, has_next_or_err = M.fetch_source_manga(src.id, "SEARCH", 1, query)
            if results ~= nil then
                -- fetch_source_manga returns (list, hasNext) on success
                table.insert(groups, {
                    source = src,
                    mangas = results,
                    hasNext = has_next_or_err or false,
                })
            else
                -- has_next_or_err is the error struct on failure
                table.insert(groups, {
                    source = src,
                    mangas = nil,
                    error = has_next_or_err,
                })
            end
        end
    end
    return {
        supported = true,
        query = query,
        groups = groups,
    }
end

function M.build_page_image_url(manga_id, chapter_index, page_index, opts)
    -- REST endpoint used for actual image bytes.
    -- Example: /api/v1/manga/{mangaId}/chapter/{chapterIndex}/page/{index}?updateProgress=...&format=...&opds=...
    opts = opts or {}
    local query = {
        updateProgress = opts.updateProgress and "true" or nil,
        format = opts.format,
        opds = opts.opds and "true" or nil,
    }
    local path = string.format("/manga/%s/chapter/%s/page/%s", tostring(manga_id), tostring(chapter_index), tostring(page_index))
    local url, err = net.build_api_v1_url(path, query)
    if not url then
        return nil, err
    end
    return url, nil
end

return M
