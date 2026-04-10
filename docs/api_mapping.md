# Suwayomi API Mapping (Verified)

This document captures the verified API contracts for Suwayomi as of the latest server behavior. Suwayomi is **GraphQL-first** for plugin-facing browsing and metadata, with a **REST v1** backend used primarily for serving chapter image bytes and some legacy list endpoints.

---

## Auth
- Supported mechanisms (all apply to GraphQL and REST):
  - Bearer token (`Authorization: Bearer <token>`)
  - Session cookie
  - Token query parameter (`?token=<token>`)
  - Legacy BASIC_AUTH / SIMPLE_LOGIN modes (not covered in this plugin yet)

---

## GraphQL Endpoint (Primary)
- URL: **`/api/graphql`**
- Requests: POST with JSON payload `{ "query": "...", "variables": { ... } }`
- Response: `{ "data": { ... } }` (or `{ "errors": [...] }` on failure)

### 1) Sources List
**Query**: `sources`

**Response shape (relevant fields):**
```json
{
  "data": {
    "sources": {
      "nodes": [
        {
          "id": "...",
          "name": "...",
          "displayName": "...",
          "lang": "en",
          "iconUrl": "...",
          "supportsLatest": true,
          "isConfigurable": false,
          "isNsfw": false,
          "baseUrl": "..."
        }
      ]
    }
  }
}
```

### 2) Source Manga Browse / Search (GraphQL mutation)
**Mutation**: `fetchSourceManga(source, type, page, query?, filters?)`

- `type`: one of `SEARCH`, `POPULAR`, `LATEST`
- Returns:
  - `mangas.nodes` (list of manga metadata)
  - `hasNextPage` (boolean)

**Manga node fields (relevant):**
- `id`, `sourceId`, `url`, `title`, `thumbnailUrl`, `author`, `description`, `status`, `inLibrary`, `latestUploadedChapter`

### 3) Manga Detail
**Query**: `manga(id)`

**Manga fields (relevant):**
- `id`, `sourceId`, `url`, `title`, `thumbnailUrl`, `description`, `author`, `artist`, `genre`, `status`, `inLibrary`, `latestUploadedChapter`

### 4) Chapter List
**Query**: `chapters(mangaId, page)`

**Chapter node fields (relevant):**
- `id`, `url`, `name`, `uploadDate`, `chapterNumber`, `pageCount`, `isRead`, `isBookmarked`, `lastPageRead`

### 5) Chapter Pages (URL list)
**Mutation**: `fetchChapterPages(chapterId, format?)`
- Returns `{ urls: ["https://...", ...] }` (not bytes)
- **Use case**: Generate page URLs to feed into reader download logic.

---

## REST v1 (Secondary)

### 1) Legacy source list endpoint
- `GET /api/v1/source/list`
- Response: array of `SourceDataClass` (fields similar to GraphQL nodes)

### 2) Legacy browse/search endpoints (non-GraphQL)
- `GET /api/v1/source/{sourceId}/popular/{pageNum}`
- `GET /api/v1/source/{sourceId}/latest/{pageNum}`
- `GET /api/v1/source/{sourceId}/search?searchTerm=...&pageNum=...`
- `POST /api/v1/source/{sourceId}/quick-search?pageNum=...`

Response shape: `PagedMangaListDataClass` containing:
- `mangaList` (array)
- `hasNextPage` (bool)

### 3) Manga REST endpoints
- `GET /api/v1/manga/{mangaId}`
- `GET /api/v1/manga/{mangaId}/full`

Response: `MangaDataClass` (fields match GraphQL `MangaType`)

### 4) Chapter REST endpoints
- `GET /api/v1/manga/{mangaId}/chapter` ... (list/details)
- Actual image bytes served via:
  - `/api/v1/manga/{mangaId}/chapter/{chapterIndex}/page/{index}?updateProgress=...&format=...&opds=...`

---

## Known Limitations & Compatibility Notes
- **Global cross-source search depends on server capability**: the plugin calls a fan-out endpoint (`/api/v1/sources/all/search`) and expects grouped source results.
- If the server/instance does not expose this endpoint, the plugin returns a normalized failure/unsupported error to UI.
- **Chapter pages are hybrid**: GraphQL provides URLs; REST serves the actual image bytes.
- Some older Suwayomi deployments may lack `fetchChapterPages`; plugin should be prepared to fall back or surface an error.
- Field names across GraphQL and REST are close but not identical; adapter normalization is required.

---

## Plugin Mapping Strategy
- **GraphQL-first** for sources, browsing, manga metadata, and chapter listings.
- **REST-only** for obtaining actual image bytes (`/page/{index}` URL).
- **Fallback**: if GraphQL query is unavailable or fails, plugin may optionally fall back to REST lists (not implemented yet).

---

## Implementation Notes (Plugin)

The plugin's `suwayomi/api.lua` adapter normalizes server responses to stable internal models.

### Field normalization
- Source fields (`id`, `sourceId`, `key`) are normalized to `id`.
- Manga fields (`id`, `mangaId`, `uuid`) are normalized to `id`.
- Chapter fields (`id`, `chapterId`) are normalized to `id`.
- Page fields (`index`, `order`) are normalized to `index`; (`url`, `image`) normalized to `url`.

### Global search group handling
- The plugin accepts several group response shapes and collapses them into a unified `groups` table.
- Each group includes:
  - `source` metadata
  - `mangas` list
  - `hasNext` boolean
  - optional `error` object for per-source failures

### Chapter page URL construction
- The plugin prefers GraphQL `fetchChapterPages` for URL lists.
- For actual image bytes, it builds REST URLs like:
  `/api/v1/manga/{mangaId}/chapter/{chapterIndex}/page/{pageIndex}?updateProgress=...&format=...&opds=...`
