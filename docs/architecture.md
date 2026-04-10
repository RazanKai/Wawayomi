# Suwayomi Plugin Architecture (KOReader)

This document captures the current architecture and module responsibilities for the Suwayomi KOReader plugin as implemented in Phases 1–4.

## High-level Structure

- **Entry point**: `plugin.lua` exposes a single `Suwayomi` action to KOReader.
- **UI flow**: Menu-driven CLI dialogs (via `koreader.dialogs`) with fallbacks to plain stdin/stdout.
- **Core domains**:
  - **Configuration** (`suwayomi/config.lua`) - server URL + TLS mode
  - **Network/HTTP** (`suwayomi/net.lua`) - request orchestration, TLS policy, query parameter handling
  - **API adapter** (`suwayomi/api.lua`) - GraphQL-first contracts with normalization and fallback support for global search
  - **UI navigation** (`suwayomi/catalog.lua`) - sources → manga → chapters, list/mosaic toggle, filters, global search
  - **Chapter pipeline** (`suwayomi/chapter_pipeline.lua`) - download + temp storage + KOReader opening logic

## Module Responsibilities

### `plugin.lua`
- Provides `M.init()` which returns the KOReader action table.
- Shows the main menu: **Browse sources**, **Settings**, **Exit**.
- Enforces first-run configuration (server URL required) before allowing source browsing.

### `suwayomi/config.lua`
- Stores plugin settings with `koreader.settings` when available.
- Provides:
  - `get_server_url()`, `set_server_url(url)`
  - `is_configured()`
  - `is_unsafe_tls_enabled()`, `set_unsafe_tls_enabled(bool)`
- Falls back gracefully if KOReader settings API is unavailable.

### `suwayomi/first_run.lua`
- Prompts the user for the Suwayomi server base URL.
- Validates that URL begins with `http://` or `https://` and contains a hostname.
- Stores the URL using `config.set_server_url`.

### `suwayomi/settings.lua`
- Presents settings menu options:
  - Edit server URL
  - Toggle TLS verification (strict vs unsafe)
  - Check connection (launches `net.health_check()`)

### `suwayomi/catalog.lua`
- Implements the browsing UI:
  - **Sources list** (fetched via `api.list_sources()`)
  - **Source detail** (popular/latest/search tabs)
  - **Global search** (fan-out call to `/sources/all/search` via `api.global_search()`)
  - **Manga detail** and **chapter list** (calls `api.get_manga_detail()` and `api.get_chapter_list()`)
- UI behavior rules:
  - Supports list/mosaic toggle in source lists.
  - Supports filter input (key=value / JSON) at source level.
  - Global search shows grouped results per source and handles partial failures per group.

### `suwayomi/api.lua`
- GraphQL-first contract adapter; defines query/mutation strings and normalizes responses.
- Normalization strategy:
  - `normalize_source`, `normalize_manga`, `normalize_chapter`, `normalize_page` map raw server fields to plugin model fields.
  - Handles varying server field names (`id` / `sourceId` / `key`, etc.).
- Global search:
  - Uses REST endpoint `/api/v1/sources/all/search`.
  - Accepts multiple possible response shapes and produces a consistent `groups` output with per-source errors.
- Chapter page retrieval:
  - Uses GraphQL `fetchChapterPages` for URLs.
  - Provides `build_page_image_url()` to derive REST URLs used to download bytes.

### `suwayomi/net.lua`
- Provides HTTP client with two backends:
  1. KOReader internal `koreader.http` (preferred)
  2. LuaSec (`ssl.https`) + `ltn12` fallback
- Builds URLs via `build_url()` and `build_api_v1_url()`.
- Handles query parameters consistently (fixing earlier query forwarding issues).
- Exposes `get`, `post`, `download`, `graphql`, and `health_check`.

### `suwayomi/chapter_pipeline.lua`
- Downloads chapter pages and prepares a local temporary folder:
  - Builds `tmp/<mangaId>_<chapterId>/` under plugin root.
  - Downloads each page URL into sequentially numbered files.
  - On success, returns `{ dir, pages, count }`.
- Clean-up policy:
  - `last_temp_dir` is tracked.
  - When opening a new chapter, the previous temp dir is removed (`cleanup_last_temp_dir`).
  - Explicit cleanup is available via `M.cleanup_temp_dir(path)` and `M.cleanup_last()`.
- Opening in KOReader:
  - Attempts several KOReader APIs (`koreader.open`, `koreader.book.open`, `koreader.reader.open`).
  - Fallback: tries `xdg-open` on the directory.

## Data Flow Summary

1. **User selects “Browse sources”** → `catalog.show_source_catalog()` → `api.list_sources()`
2. **Select source** → `catalog.show_source_detail()` → `api.fetch_source_manga()`
3. **Select manga** → `catalog.show_manga_detail()` → `api.get_chapter_list()`
4. **Select chapter** → `pipeline.prepare_chapter_assets()`:
   - `api.fetch_chapter_page_urls()` via GraphQL
   - Downloads files via `net.download()` (REST image URLs)
5. **Open in reader** → `pipeline.open_assets_in_reader()` → KOReader open API or `xdg-open`

## Notes on Drift Prevention
- Docs are maintained against actual implementation code (this document reflects exact behavior as of Phase 4).
- The `docs/api_mapping.md` file is the single source of truth for server contract expectations.
- Changes to API adapters or UI behavior should be reflected here and in the `docs/` folder.
