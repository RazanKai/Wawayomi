# Wawayomi KOReader Plugin — User Guide

This document explains how to use the Wawayomi KOReader plugin with a running Suwayomi backend.

## Getting Started

### Install the plugin
1. Copy the `wawayomi.koplugin/` folder into KOReader's plugins directory (e.g., `~/.koreader/plugins/`).
2. Launch KOReader.
3. Open the **Plugins** menu and select **Wawayomi**.

### First-run setup
When you launch Wawayomi for the first time, you will be prompted to enter your Suwayomi server base URL (e.g., `https://suwayomi.local`).

- The URL must begin with `http://` or `https://` and include a hostname.
- Trailing slashes are stripped automatically.

## Main Menu

After configuration, the main menu offers:

- **Browse sources** – Browse available manga sources.
- **Favorites** – View manga you have added to your library.
- **Settings** – Modify server URL, toggle TLS verification, or check connection.
- **Exit** – Quit the plugin.

## Browsing Sources

### Source list
The plugin fetches sources from the Suwayomi server and displays them alphabetically.

### Source detail
Within a source, you can switch between tabs:

- **Popular** — Popular manga from that source.
- **Latest** — Recently added manga.
- **Search** — Enter a search query.

You can also toggle between **List** and **Mosaic** views.

### Filters
You can filter sources by name via the “Filter sources” menu option. You can also filter by language — see [Language filter](#language-filter) below.

## Global Search

Global search fans out your query across all currently-visible sources entirely client-side — no server support required.

- Results are grouped by source.
- If a single source fails to respond, the remaining sources still return results; per-source errors are shown inline without interrupting the overall search.
- The set of sources searched is scoped to whatever is currently visible in the source list. If you have a language filter active, only sources matching that filter are searched.

## Manga Detail & Chapters

### Manga Detail
Selecting a manga shows metadata (title, author, description, status).

### Chapter list
From the manga detail screen, choose **View chapters**.

- Use page navigation (`< Previous page`, `Next page >`) if there are multiple pages.
- Select a chapter to download and open.

## Reading Chapters

When you open a chapter:

1. The plugin resolves the chapter’s page URLs via GraphQL.
2. It downloads the page images and assembles them into a single `.cbz` archive under `~/.config/koreader/plugins/wawayomi.koplugin/cache/chapters/`.
3. The archive is opened in KOReader using the reader open APIs. If a reader session is already open, KOReader switches documents; otherwise it opens the reader.
4. When the chapter finishes, the plugin can automatically advance to the next chapter on `EndOfBook`.

**Cache behavior:**
- The plugin retains the current and next chapter CBZ files.
- Older chapter archives are evicted automatically to avoid stale cache growth.

## Settings

From **Settings**, you can:

- **Edit server URL** — Update the configured Suwayomi server.
- **Toggle TLS verification** — Switch between strict TLS and “unsafe” mode (no certificate validation).
- **Check connection** — Test connectivity to the configured server.

## Troubleshooting

### Cannot connect to server
- Ensure the server URL is correct and reachable from your device.
- If using HTTPS with a self-signed certificate, enable “unsafe” TLS verification in Settings.

### No sources are shown
- Confirm the server is running and that the configured server URL points to the correct backend.

### Chapters fail to open
- The plugin downloads and opens chapters as CBZ archives in KOReader.
- If opening fails, use the KOReader logs and `~/.config/koreader/crash.log` to diagnose the issue.

## v0.2.0 Features

### Language filter

The source list can be filtered by the language a source serves, in addition to filtering by name.

**To apply a language filter:**

1. Open **Browse sources** from the main menu.
2. Select **Filter by language** from the source list menu.
3. Pick a language from the list. Only languages that appear in at least one of your installed sources are shown, plus an **All** option to clear the filter.
4. The source list updates immediately to show only matching sources. The active filter is shown in the source list title as `[en]` (or whichever language code is selected).

**To remove the filter:** Open **Filter by language** again and select **All**.

The language filter also scopes global search — only sources that are currently visible after filtering are searched.

### Global search

Global search now works entirely client-side without requiring any server-side endpoint. When you run a global search, the plugin queries each currently-visible source sequentially and groups the results by source.

- No "not supported" error will appear — global search always works as long as at least one source is reachable.
- If an individual source fails (network timeout, source error), the plugin records the error for that source and continues searching the rest. You see results from all sources that responded successfully.
- If a language filter is active, only the filtered sources are searched.

### View chapters

The manga detail button that opens the chapter list has been renamed from **Read chapters** to **View chapters**. The behavior is unchanged — tapping it opens the chapter list for that manga. The new label more accurately describes what the button does (browsing the chapter list rather than immediately starting to read).

### Favorites

You can save a manga to your favorites directly from the manga detail screen and then browse all your saved manga from the main menu.

**To add a manga to favorites:**

1. Open any manga's detail screen (tap the manga from a source or search result).
2. Tap the **♡** (heart outline) button in the action bar.
3. The button changes to **♥** (filled heart) to confirm the manga has been added to your library.

**To remove a manga from favorites:**

1. Open the manga's detail screen.
2. Tap the **♥** (filled heart) button.
3. The button changes back to **♡** to confirm the manga has been removed.

**To browse your favorites:**

1. From the main menu, select **Favorites**.
2. Your library manga are shown in a list with cover images.
3. Tap any manga to open its detail screen.

Favorites are stored on the Suwayomi server using its native library system. They persist across KOReader sessions and across devices that connect to the same server.

## Known Limitations

- **Server dependency**: The plugin only works with a running Suwayomi backend that implements the expected API contracts.
- **Global search performance**: Global search runs client-side by querying each source sequentially. On installs with many sources this may take a moment to complete.
- **Temporary storage**: Downloaded chapter archives are stored under `cache/chapters/` inside the plugin cache directory.
- **Favorites are server-side**: Favorites are stored in the Suwayomi server's library and persist across sessions and devices. They are not stored locally in KOReader.
- **KOReader API variance**: The plugin uses KOReader reader open APIs; if reader open fails, the issue must be resolved through KOReader compatibility rather than an `xdg-open` fallback.

## Development and troubleshooting

- If the plugin fails to load, ensure your KOReader installation supports Lua plugins and that the plugin folder is in the correct location.
- If the plugin cannot connect, confirm the server URL is correct and reachable from the network.
- Use **Settings → Check connection** to validate connectivity.

## Where to look for more details

- Implementation reference: `wawayomi/` (Lua source)
- API mapping: `docs/api_mapping.md`
- Architecture notes: `docs/architecture.md`
- User guide: `docs/user_guide.md`
- Milestone change notes: `docs/milestone_notes.md`
- Plugin entry point: `plugin.lua`
- Reading session and chapter flow: `wawayomi/reading_session.lua`
