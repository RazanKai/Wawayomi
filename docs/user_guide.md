# Suwayomi KOReader Plugin — User Guide

This document explains how to use the Suwayomi KOReader plugin with a running Suwayomi backend.

## Getting Started

### Install the plugin
1. Copy the `suwayomi.koplugin/` folder into KOReader’s plugins directory (e.g., `~/.koreader/plugins/`).
2. Launch KOReader.
3. Open the **Plugins** menu and select **Suwayomi**.

### First-run setup
When you launch Suwayomi for the first time, you will be prompted to enter your Suwayomi server base URL (e.g., `https://suwayomi.local`).

- The URL must begin with `http://` or `https://` and include a hostname.
- Trailing slashes are stripped automatically.

## Main Menu

After configuration, the main menu offers:

- **Browse sources** – Browse available manga sources.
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
You can filter sources by name via the “Filter sources” menu option.

## Global Search

Global search is a fan-out search across all sources.

- If the server supports it, results are grouped by source.
- If the server does not support global search, you will see a “not supported” message.
- Individual source groups may fail; the plugin shows errors per group.

## Manga Detail & Chapters

### Manga Detail
Selecting a manga shows metadata (title, author, description, status).

### Chapter list
From the manga detail screen, choose **Read chapters**.

- Use page navigation (`< Previous page`, `Next page >`) if there are multiple pages.
- Select a chapter to download and open.

## Reading Chapters

When you open a chapter:

1. The plugin resolves the chapter’s page URLs via GraphQL.
2. It downloads the page images and assembles them into a single `.cbz` archive under `~/.config/koreader/plugins/suwayomi.koplugin/cache/chapters/`.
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

## Known Limitations

- **Server dependency**: The plugin only works with a running Suwayomi backend that implements the expected API contracts.
- **Global search support**: Global cross-source search depends on server support. If the server does not support it, only source-specific browsing is available.
- **Temporary storage**: Downloaded chapter archives are stored under `cache/chapters/` inside the plugin cache directory.
- **No built-in library/favorites persistence**: There is no local library or bookmark syncing beyond what the server provides.
- **KOReader API variance**: The plugin uses KOReader reader open APIs; if reader open fails, the issue must be resolved through KOReader compatibility rather than an `xdg-open` fallback.

## Development and troubleshooting

- If the plugin fails to load, ensure your KOReader installation supports Lua plugins and that the plugin folder is in the correct location.
- If the plugin cannot connect, confirm the server URL is correct and reachable from the network.
- Use **Settings → Check connection** to validate connectivity.

## Where to look for more details

- Implementation reference: `suwayomi/` (Lua source)
- API mapping: `docs/api_mapping.md`
- Architecture notes: `docs/architecture.md`
- User guide: `docs/user_guide.md`
- Milestone change notes: `docs/milestone_notes.md`
- Plugin entry point: `plugin.lua`
- Reading session and chapter flow: `suwayomi/reading_session.lua`
