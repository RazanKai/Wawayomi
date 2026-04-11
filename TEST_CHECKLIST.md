# Suwayomi Plugin — Device Test Checklist

Run these steps on-device after deploying the updated plugin. Tap sequence → expected result.

1. **No activation message** — Open KOReader main menu → tap "Suwayomi" → no "Suwayomi plugin activated" dialog appears before the UI loads. The plugin should open directly to its menu.

2. **Back label — catalog** — Open plugin → tap "Browse Sources" (or equivalent entry to the source list) → confirm the bottom/last menu item reads "Back" (not "Exit") → tap "Back" → returns to the previous screen.

3. **Back label — settings** — Open plugin → tap "Settings" → confirm the last menu item reads "Back" (not "Exit") → tap "Back" → returns to the prior screen.

4. **Cover images** — Open plugin → Browse Sources → select any source → tap "Popular" or "Latest" → verify manga entries in the mosaic/list view display cover images rather than placeholder text. Virtual items are now pre-populated in BookInfoManager's DB when registered, so `extractInBackground` sees them as already processed and skips the subprocess entirely (the previous crash is fixed). If covers still do not appear, check the KOReader log for `"suwayomi: RenderImage unavailable"` — this indicates the rendering backend did not load and is a KOReader version or environment issue rather than a plugin bug.

5. **Search results** — Browse Sources → select a source → tap "Search" → enter a query → confirm results load with manga titles. Note: if a source does not support search, the server may return 0 results with a "Next page >" button — this is source-level behavior, not a plugin bug.

6. **Chapter list and download** — Tap any manga from Popular/Latest/Search → tap "View chapters" → confirm the chapter list populates (not empty) → tap any chapter → chapter downloads and opens in the reader. (`fetchChapterPages` now requests the `pages` field (the correct field name in `FetchChapterPagesPayload`) and prepends the server base URL to relative page paths before download.)

7. **GraphQL argument style summary** — On-device testing confirmed: `fetchSourceManga` uses top-level arguments; `fetchChapters` and `fetchManga` require the `input:` wrapper. All three mutations are correctly configured in this patch. No manual intervention needed.
