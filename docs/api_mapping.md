# Suwayomi API Mapping (Verified)

This document captures the verified API contracts for the Stage-2 Suwayomi plugin.
The plugin is GraphQL-first for browsing and metadata, with REST used for page-image bytes and the live popular/latest endpoints.

## Auth
- The plugin expects unauthenticated server access. It does not send credentials.
- If a server requires authentication, the plugin will not authenticate and requests will fail.

## GraphQL Endpoint (Primary)
- URL: **`/api/graphql`**
- Requests: POST with JSON payload `{ "query": "...", "variables": { ... } }`
- Response: standard GraphQL `{ "data": { ... } }` or `{ "errors": [...] }`

### 1) Sources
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

### 2) Source manga browse / search
**Mutation**: `fetchSourceManga(input: FetchSourceMangaInput!)`

**Input shape:**
- `source: LongString!`
- `type: FetchSourceMangaType!` (`SEARCH`, `POPULAR`, `LATEST`)
- `page: Int!`
- `query: String`
- `filters: [FilterChangeInput!]`
- `clientMutationId: String`

**Response shape:**
```json
{
  "data": {
    "fetchSourceManga": {
      "mangas": [
        {
          "id": 123,
          "sourceId": "...",
          "url": "...",
          "title": "...",
          "thumbnailUrl": "...",
          "author": "...",
          "artist": "...",
          "genre": ["..."],
          "description": "...",
          "status": "...",
          "inLibrary": false,
          "latestUploadedChapter": {
            "id": 456
          }
        }
      ],
      "hasNextPage": true
    }
  }
}
```

> Important: `fetchSourceManga` returns `mangas: [MangaType!]!` as a direct array, not as a Relay-style `mangas.nodes` connection.

### 3) Manga detail
**Mutation**: `fetchManga(input: FetchMangaInput!)`

**Input shape:**
- `id: Int!`
- `clientMutationId: String`

**Response shape:**
```json
{
  "data": {
    "fetchManga": {
      "manga": {
        "id": 123,
        "sourceId": "...",
        "url": "...",
        "title": "...",
        "thumbnailUrl": "...",
        "description": "...",
        "author": "...",
        "artist": "...",
        "genre": ["..."],
        "status": "...",
        "inLibrary": false,
        "latestUploadedChapter": {
          "id": 456
        }
      }
    }
  }
}
```

### 4) Chapter list
**Mutation**: `fetchChapters(input: FetchChaptersInput!)`

**Input shape:**
- `mangaId: Int!`
- `clientMutationId: String`

**Response shape:**
```json
{
  "data": {
    "fetchChapters": {
      "chapters": [
        {
          "id": 789,
          "mangaId": 123,
          "name": "...",
          "chapterNumber": 1.0,
          "uploadDate": "...",
          "pageCount": 12,
          "isRead": false,
          "isBookmarked": false,
          "lastPageRead": 0,
          "url": "..."
        }
      ]
    }
  }
}
```

### 5) Chapter pages
**Mutation**: `fetchChapterPages(input: FetchChapterPagesInput!)`

**Input shape:**
- `chapterId: Int!`
- `format: String`
- `clientMutationId: String`

**Response shape:**
```json
{
  "data": {
    "fetchChapterPages": {
      "pages": [
        "https://...",
        "https://..."
      ]
    }
  }
}
```

> Important: the payload field is `pages: [String!]!`, not `urls`.

## REST v1 (Secondary)
The plugin uses REST only for the live popular/latest browse endpoints and for actual chapter image bytes.

### Browse / list fallback
- `GET /api/v1/source/{sourceId}/popular/{page}`
- `GET /api/v1/source/{sourceId}/latest/{page}`

The response is parsed as a `PagedMangaListDataClass` containing a `mangaList` array and `hasNextPage` boolean.

### Chapter image bytes
The plugin builds image URLs with:
- `/api/v1/manga/{mangaId}/chapter/{chapterIndex}/page/{pageIndex}?updateProgress=...&format=...&opds=...`

This URL returns the actual page image bytes for CBZ assembly.

## Implementation notes
- `fetchSourceManga` is used for `SEARCH` queries.
- `POPULAR` and `LATEST` browsing are handled through REST fallback endpoints.
- `fetchChapters` and `fetchManga` both require an `input:` wrapper.
- `fetchSourceManga` returns a direct `mangas` array, not a Relay-style connection.
- `fetchChapterPages` returns page URL strings in `pages`.
