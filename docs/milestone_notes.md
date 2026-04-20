# Milestone Change Notes (Phases 1–4)

This document captures key implementation milestones and change notes to reduce drift between the codebase and documentation.

> NOTE: Sections above **Stage 2 Rework** are historical. They describe the original v1 temp-folder chapter pipeline and reader-open fallbacks that were replaced by the current Stage-2 architecture.

## Phase 1 – Plugin Core and First-Run Flow
- Established plugin entrypoint (`plugin.lua`) and KOReader action table (`M.init`).
- Implemented configuration persistence via KOReader settings (`wawayomi/config.lua`).
- Added first-run server URL prompt with simple validation (`wawayomi/first_run.lua`).

## Phase 2 – Browsing UI (Sources / Manga)
- Added source catalog UI with list/mosaic toggle and filters (`wawayomi/catalog.lua`).
- Implemented GraphQL-based browsing via `wawayomi/api.lua`.
- Introduced source detail view with tabbed "Popular", "Latest", and "Search".
- Added support for global search with grouped results and source-level error handling.

## Phase 3 – Chapter Pipeline and Reader Opening
- Added chapter list view and chapter selection flow.
- Implemented chapter pipeline to download page assets into `tmp/` and open in KOReader (`wawayomi/chapter_pipeline.lua`).
- Implemented multiple KOReader open API fallbacks plus `xdg-open` fallback.
- Added cleanup policy to remove previous chapter temp folders when opening a new chapter.

## Phase 4 – Stability Fixes & Cleanup
- Fixed query parameter forwarding in network helper (`wawayomi/net.lua`).
- Consolidated cleanup logic in `chapter_pipeline.lua` so there is a single cleanup function and a single module return.
- Validated that chapter open flow remains integrated from manga detail in catalog UI.
- Confirmed Task 4.3 log is complete and accurate.

## Stage 2 Rework — 2026-04-18

This session replaced three subsystems that were insufficient for reliable chapter reading on device:

- **Cover subsystem**: Custom `Menu` subclass chain replaced CoverBrowser. `CoverCache` stores covers on disk with magic-byte extension detection; `MangaInfoWidget` provides a dedicated manga detail screen. No CoverBrowser dependency.
- **Chapter subsystem**: Four-layer architecture (`ReadingSession`, `ChapterResolver`, `ChapterStore`, `ReaderBridge`) replaced the `chapter_pipeline` download-and-open flow. Features: deterministic prefetch, cache retention scoped to current+next chapter, CBZ-based reader open via `DocumentRegistry`, and automatic next-chapter advancement on `EndOfBook` events.
- **Reader lifecycle**: `ReaderBridge` hooks into `ReaderUI.instance` via `WidgetContainer` injection to emit structured events (`end_of_book`, `reader_closed`, `reader_opened`, `go_back_requested`), replacing the fragile menu callback hijack pattern.

**Why v1 subsystems were insufficient**: The v1 `chapter_pipeline` used a temp-directory-per-chapter model with no cache scoping — every chapter opened scavenged disk space indefinitely and the previous temp directory was removed before the next was ready, causing race conditions. The old reader-open path relied on menu callbacks that fired unpredictably relative to the reader lifecycle, producing silent failures and lost navigation state. No prefetch meant chapter transitions required a full download wait. The new architecture addresses all three: scoped cache retention, event-driven reader state machine, and background prefetch of the next chapter.

**Patterns adopted from rakuyomi**: Session-level orchestrator (`ReadingSession`) driving a clear layer separation; `ChapterResolver` for deterministic chapter ordering; `ChapterStore` as the single authoritative cache entry point; `ReaderBridge` as the sole reader lifecycle abstraction; structured `session_transition` logging for observability.

---

## v1 Release — 2026-04-11

- Removed activation message shown on plugin load.
- Corrected the settings menu and catalog fallback menu label from `Exit` to `Back`; the primary main menu still uses `Exit`.
- Fixed cover image rendering: relative thumbnail URLs are now resolved to absolute URLs before display.
- Fixed source search returning no results: search requests now reach the server correctly and return results.
- Fixed chapter loading and download pipeline: live chapter page URLs are now fetched at open time, and the pipeline return contract is correct end-to-end.

## How to Use This Document

- When making changes to browsing behavior, update both `docs/architecture.md` and `docs/user_guide.md`.
- When updating API calls or normalization logic, update `docs/api_mapping.md` and reference the relevant section in `docs/architecture.md`.
