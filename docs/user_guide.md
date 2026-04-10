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
- If you enter an invalid URL, you will be prompted again.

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
From the manga detail screen, choose **View chapters**.

- Use page navigation (`< Previous page`, `Next page >`) if there are multiple pages.
- Select a chapter to download and open.

## Reading Chapters

When you open a chapter:

1. The plugin downloads all page images into a temporary folder under `tmp/` inside the plugin directory.
2. The plugin attempts to open that folder in KOReader via available APIs.
3. If it cannot open via KOReader APIs, it falls back to `xdg-open`.

**Temporary folder behavior**:
- The previous chapter’s temp folder is deleted when opening a new chapter.
- If opening the chapter fails, the temp folder is deleted immediately to avoid stale storage.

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

### Global search shows “not supported”
- The server does not implement the global search endpoint; only source-specific browsing is available.

### Chapters fail to open
- The plugin may fail to open if your KOReader build does not expose required open APIs.
- In that case, the plugin attempts `xdg-open`, which may not work on some devices.
