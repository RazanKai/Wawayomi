# Wawayomi Plugin Architecture (KOReader)

This document captures the current architecture and module responsibilities for the Wawayomi KOReader plugin as of Stage 2.

## High-level Structure

- **Entry point**: `plugin.lua` exposes a single `Wawayomi` action to KOReader.
- **UI flow**: Menu-driven CLI dialogs (via `koreader.dialogs`) with fallbacks to plain stdin/stdout.
- **Core domains**:
  - **Configuration** (`wawayomi/config.lua`) — server URL + TLS mode
  - **Network/HTTP** (`wawayomi/net.lua`) — request orchestration, TLS policy, query parameter handling
  - **API adapter** (`wawayomi/api.lua`) — GraphQL-first contracts with normalization and fallback for global search; three `normalize_manga` field corrections handle varying server field names
  - **Cover subsystem** — custom Menu subclass, `cover_cache` for disk-backed cover storage, `MangaInfoWidget` for manga detail display; no CoverBrowser dependency
  - **Chapter subsystem** — four-layer reading session architecture (`ReadingSession`, `ChapterResolver`, `ChapterStore`, `ReaderBridge`) providing deterministic prefetch, CBZ assembly, cache retention, and reader lifecycle hooks
  - **Manga detail subsystem** (`MangaInfoWidget`) — full-screen manga info with cover, metadata, and description

## Module Map (wawayomi/ tree)

```
wawayomi/
├── api.lua              # GraphQL/REST adapter, response normalization
├── catalog.lua          # Source/manga/chapter browsing UI
├── cbz_document.lua     # CBZ document provider registration
├── chapter_resolver.lua # Deterministic next-chapter selection
├── chapter_store.lua    # CBZ assembly, cache paths, prefetch state, retention
├── config.lua           # Server URL + TLS settings persistence
├── cover_cache.lua      # Disk-backed cover image cache with extension detection
├── favorites.lua        # UI module that loads and renders the user's library manga from the Suwayomi server
├── first_run.lua        # First-run server URL prompt
├── log.lua              # Structured logging facade
├── menu.lua             # Core menu widget
├── net.lua              # HTTP client (koreader.http plus ssl.https / socket.http + ltn12 fallback)
├── reader_bridge.lua    # Reader lifecycle event hooks + reader open/switch
├── reading_session.lua  # Chapter-open orchestrator: prefetch, retention, transitions
├── results_menu.lua     # Search results menu
├── settings.lua         # Settings menu UI
└── widgets/
    ├── MangaInfoWidget.lua  # Full-screen manga detail widget
    ├── MenuCustom.lua       # Customized list/mosaic menu
    ├── MenuItem.lua         # List-style menu item
    ├── MenuItemCover.lua    # Cover image menu item (thumbnail + text)
    └── MenuItemGrid.lua     # Grid-style menu item
```

## Cover Subsystem

### Menu (subclass chain)

```mermaid
graph TD
    A[BaseMenu<br/>ui/widget/menu] --> B[Menu<br/>wawayomi/widgets/Menu]
```

`wawayomi/widgets/Menu.lua` extends `ui/widget/menu` (BaseMenu) with:
- `onNetworkConnected` / `onNetworkDisconnected` — updates offline subtitle
- `updateOfflineSubtitle` — shows `[Offline mode]` banner when disconnected
- Context menu support via `with_context_menu` flag

### Cover Cache

`wawayomi/cover_cache.lua` provides disk-backed cover image storage:

- Cache location: `~/.config/koreader/plugins/wawayomi.koplugin/cache/covers/`
- Key: `<sourceId>_<mangaId>`
- Supports `.jpg`, `.png`, `.webp` — extension is detected from PNG and RIFF/WEBP headers; JPG is a silent fallback when the filename does not carry an explicit extension.
- Download: `socket.http` + `ltn12` (KOReader) with shell fallback (`curl`/`wget`)
- No CoverBrowser dependency — covers stored as plain files

### Manga Detail Widget

`wawayomi/widgets/MangaInfoWidget.lua` — full-screen modal showing manga metadata:

- Cover image with aspect-ratio scaling and gray border
- Metadata grid: Title, Author, Artist, Genre, Status
- Scrollable description area
- Action buttons: "View chapters", heart toggle (♥/♡ for favorites), "Back"
- Swipe/dismiss support

```mermaid
graph TD
    A[MangaInfoWidget] --> B[TitleBar]
    A --> C[HorizontalGroup<br/>cover + metadata]
    A --> D[ScrollTextWidget<br/>description]
    A --> E[ButtonTable<br/>View chapters / ♥ heart / Back]
```

## Chapter Subsystem — Four-Layer Reading Session

```mermaid
sequenceDiagram
    participant U as User
    participant RS as ReadingSession
    participant CR as ChapterResolver
    participant CS as ChapterStore
    participant RB as ReaderBridge
    participant RD as ReaderUI

    U->>RS: open_chapter(opts)
    RS->>CS: prepare_chapter(source, manga, chapter)
    CS->>CS: fetch page URLs via API
    CS->>CS: build CBZ via Archiver.Writer
    CS-->>RS: { cbz, from_cache }
    RS->>RB: open_or_switch(cbz)
    RB->>RD: switchDocument / showReader
    RD-->>RB: reader_opened
    RB-->>RS: opened
    RS->>CS: retain_window(keep)
    RS->>CS: prefetch_chapter(next)

    Note over RS: on_end_of_book fires
    RS->>CR: resolve_next(chapters, current)
    CR-->>RS: next_chapter
    RS->>CS: prepare_chapter(next)
    RS->>RB: open_or_switch(next_cbz)
```

### Layer 1 — ReadingSession (`wawayomi/reading_session.lua`)

Orchestrates the chapter-open and chapter-transition lifecycle:

- `open_chapter(opts)` — entry point; prepares current chapter, resolves next, retains cache window, schedules prefetch, opens reader
- `on_end_of_book()` — called when reader signals end-of-book; resolves next chapter, prepares it, switches reader
- `on_reader_event(event_name, payload)` — routes reader events: `end_of_book`, `reader_closed`, `reader_opened`, `switch_failed`, `go_back_requested`
- `on_plugin_open()` — purges all chapter cache on plugin restart (always; stale session flags do not block cleanup)
- `get_state()` — returns current session state for debugging

Retains cache for current + next chapter only; evicts everything else via `retain_global({})`.

### Layer 2 — ChapterResolver (`wawayomi/chapter_resolver.lua`)

Deterministic next-chapter selection:

- Prefers **smallest chapter number** greater than current (`chapterNumber` / `number` fields)
- Falls back to **source-order neighbor** when numbering is absent or ambiguous
- Returns `(next_chapter, nil)` on success, `(nil, nil)` when at end of chapter list

### Layer 3 — ChapterStore (`wawayomi/chapter_store.lua`)

CBZ assembly, cache management, prefetch scheduling, and retention:

- **CBZ assembly**: uses `ffi/archiver` (`Archiver.Writer`) to build `.cbz` archives from downloaded page bytes; page extension inferred from URL filename
- **Cache path**: `~/.config/koreader/plugins/wawayomi.koplugin/cache/chapters/<sourceId>_<mangaId>_<chapterId>.cbz`
- **Prefetch**: `prefetch_chapter(source, manga, chapter, opts)` — queues work via `UIManager:scheduleIn` when async; runs sync when `opts.sync = true`; dedupes concurrent prefetches via `prefetch_registry` state table
- **Retention**:
  - `retain_window(source, manga, keep_chapter_ids)` — evicts per-manga chapter CBZ files not in keep list
  - `retain_global(keep_file_paths)` — global purge; keeps only explicitly listed file paths; used by `on_plugin_open()` to clear all on restart

### Layer 4 — ReaderBridge (`wawayomi/reader_bridge.lua`)

Abstractions over KOReader reader lifecycle and event hooks:

- **`open_or_switch(path)`** — opens a CBZ in KOReader; uses `switchDocument` if reader already open, otherwise `showReader`; ensures hooks after either path
- **`close_reader_ui(done_callback)`** — closes reader via `ReaderUI.instance:onClose()`, reinitializes FileManager
- **`ensure_hooks()`** — installs `WidgetContainer` listener into `ReaderUI.instance` to emit: `end_of_book` (on EndOfBook event), `reader_closed` (on CloseWidget), `reader_opened`; retries via `UIManager:nextTick` if `ReaderUI.instance` not yet available
- **`_wire_return_actions(ui)`** — injects "Go back to Wawayomi..." menu item into the reader's FileManager menu; optionally hijacks FileManager callback to intercept back navigation when `config.is_reader_filemanager_hijack_enabled()` returns true

### CBZ Document Support (`wawayomi/cbz_document.lua`)

Registers `CbzDocument` (extends `PdfDocument`) as a document provider for `.cbz` files with MIME types `application/vnd.comicbook+zip` and `application/x-cbz`. Priority 110 ensures it is tried before generic zip handlers.

## Manga Detail Subsystem

`wawayomi/widgets/MangaInfoWidget.lua` (detailed above) is invoked from the catalog UI when a user selects a manga from a source. It receives the normalized manga object and source reference, fetches the cover from `cover_cache`, and displays metadata from the normalized manga model.

## API Layer — normalize_manga Corrections

`wawayomi/api.lua` applies three field-name corrections in `normalize_manga` to handle varying Suwayomi server response shapes:

1. **id**: prefers `raw.id`, falls back to `raw.mangaId`, then `raw.uuid`
2. **source_id**: prefers `raw.sourceId`, falls back to `raw.source`
3. **cover**: prefers `raw.cover`, falls back to `raw.thumbnailUrl`; relative paths (`/...`) are resolved to absolute URLs using `config.get_server_url()`

## Validation Model

Plugin changes are validated using the **virdevenv** development environment:

- KOReader AppImage (v2026.03) runs under Xvfb on display `:87`
- x11vnc exposes port `5987` (password: `virdevenv`) for VNC connections
- Plugin symlinked into `~/.config/koreader/plugins/wawayomi.koplugin/`
- Crash output written to `~/.config/koreader/crash.log`
- Lua changes require full KOReader restart (`virdevenv-stop.sh && virdevenv-start.sh`)

## Data Flow Summary

1. **User selects "Browse sources"** → `catalog.show_catalog_menu_fallback()` → `api.list_sources()`
   - Source list can be filtered by name (client-side) or by language (client-side in-memory; selection persisted via `config.set_language_filter()`). An active language filter is shown in the source list title as `[<lang>]`.
2. **Select source** → `catalog.show_catalog_menu_fallback()` → `api.fetch_source_manga()`
3. **Select manga** → `MangaInfoWidget` shown via `catalog` → user taps "View chapters"
4. **Select chapter** → `ReadingSession.open_chapter()`:
   - `ChapterStore.prepare_chapter()` fetches page URLs, builds CBZ
   - `ReaderBridge.open_or_switch()` opens CBZ in KOReader
   - `ChapterResolver.resolve_next()` finds next chapter
   - `ChapterStore.retain_window()` evicts stale cache
   - `ChapterStore.prefetch_chapter()` queues next chapter for background download
5. **End of chapter** → reader emits `EndOfBook` → `ReadingSession.on_end_of_book()` auto-advances to next
6. **User back navigation** → `go_back_requested` event → `ReaderBridge.close_reader_ui()` → returns to catalog
7. **Global search** → `catalog.show_global_search(display_sources, query)` → `api.faux_global_search(sources, query)`: iterates visible sources sequentially calling `api.fetch_source_manga` for each; results grouped by source; per-source errors collected without aborting the fan-out.
8. **User selects "Favorites"** (main menu) → `favorites.show_favorites()` → `api.list_library_manga()` → results shown in a `BaseMenu`; tapping a manga opens `MangaInfoWidget` (with `api.fetch_manga_detail()` enrichment, non-fatal on failure).
9. **Heart button in MangaInfoWidget** → `api.update_manga_library(manga.id, new_state)` → toggles `is_favorited` state and repaints via `UIManager:setDirty`.

## Notes on Drift Prevention

- This document reflects the exact implemented state as of Stage 2.
- The `docs/api_mapping.md` file is the single source of truth for server contract expectations.
- Changes to API adapters, UI behavior, or chapter pipeline should be reflected here and in the `docs/` folder.