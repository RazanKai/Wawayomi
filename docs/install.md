# Suwayomi KOReader Plugin — Installation

This document supplements the README quickstart with full installation and update details.

## Prerequisites

- A running Suwayomi server accessible on your local network (no authentication required).
- KOReader installed on the target device.

## Installation

Copy the `suwayomi.koplugin/` folder into KOReader's plugins directory. On Kindle PaperWhite 6 the typical path is:

```
<koreader_root>/plugins/suwayomi.koplugin/
```

For the step-by-step quickstart, see `README.md §1 Quickstart`.

Restart KOReader after copying the files. The plugin appears in the main menu under its registered name.

## First-Run Configuration

On first launch, a server URL prompt appears automatically. Enter the full base URL of the Suwayomi server:

```
http://192.168.1.138:4567
```

- No trailing slash.
- Must begin with `http://` or `https://`.
- HTTP-only setups work without additional configuration.

To change the server URL later, use **Settings → Edit server URL**.

## Compatibility

| Component | Version |
|-----------|---------|
| KOReader | v2026.03 |
| Device | Kindle PaperWhite 6 |
| Suwayomi server | v2.1.x (v2.1.1867 tested) |
| Protocol | HTTP only |
| Authentication | Not required |

## Updating

1. Copy the new `suwayomi.koplugin/` folder over the existing one on the device, replacing all files.
2. Restart KOReader.

Settings (server URL, TLS preference) persist across updates.

## Known Limitations

See `README.md §4 Known Limitations` for the full list.

Additional limitation: global search depends on server-side support for the all-sources search endpoint. Some Suwayomi configurations do not expose this endpoint; in those cases, global search is unavailable and only source-specific browsing works.
