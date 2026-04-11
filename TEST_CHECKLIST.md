# Suwayomi Plugin — Device Test Checklist

Run these steps on-device after deploying the updated plugin. Tap sequence → expected result.

1. **No activation message** — Open KOReader main menu → tap "Suwayomi" → no "Suwayomi plugin activated" dialog appears before the UI loads. The plugin should open directly to its menu.

2. **Back label — catalog** — Open plugin → tap "Browse Sources" (or equivalent entry to the source list) → confirm the bottom/last menu item reads "Back" (not "Exit") → tap "Back" → returns to the previous screen.

3. **Back label — settings** — Open plugin → tap "Settings" → confirm the last menu item reads "Back" (not "Exit") → tap "Back" → returns to the prior screen.

4. **Cover images** — Open plugin → Browse Sources → select any source → tap "Popular" or "Latest" → verify manga entries in the mosaic/list view display cover images rather than placeholder text. (Previously, relative thumbnail URLs caused silent download failures.)

5. **Search results** — Browse Sources → select a source → tap "Search" → enter a query → confirm results load with manga titles. (Previously, search returned empty results.)

6. **Chapter list and download** — Tap any manga from Popular/Latest/Search → tap "View chapters" → confirm the chapter list populates (not empty) → tap any chapter → chapter downloads and opens in the reader.

7. **GraphQL `input:` wrapper verification** — If steps 5 or 6 fail with no results or a server-side error, check KOReader logs (look for `suwayomi_error.log` in the plugin directory, or the main KOReader crash log). If logs show a GraphQL validation error mentioning `"Unknown argument 'input'"` or `"Field does not exist"`, the `fetchChapters`, `fetchManga`, and/or `fetchSourceManga` mutations in `suwayomi/api.lua` need the `input:` wrapper removed — change `fetchChapters(input: {mangaId: $mangaId})` to `fetchChapters(mangaId: $mangaId)` (and equivalently for the other two mutations).
