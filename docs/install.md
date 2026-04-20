# Wawayomi KOReader Plugin — Installation

This document supplements the README quickstart with full installation and update details.

## Prerequisites

- A running Suwayomi server accessible on your local network (no authentication required).
- KOReader installed on the target device.

## Development Environment Setup

This section covers the virdevenv workflow for developing the plugin on a Linux desktop machine. The virdevenv runs KOReader in a headless environment with VNC access, allowing you to develop and test without dedicated KOReader hardware.

### Overview

The development environment consists of:
- **KOReader AppImage** (v2026.03) running under Xvfb (virtual framebuffer)
- **x11vnc** providing VNC access on port `5987`
- **Symbolic link** from the repository to `~/.config/koreader/plugins/wawayomi.koplugin/`
- Suwayomi server running at `http://localhost:4567` on the development host

### Prerequisites

- Linux desktop with `bash`
- Suwayomi server running on the development host at `http://localhost:4567`
- Xvfb, x11vnc, and a VNC client (such as `Remmina` or `vinagre`)

### Setup

#### 1. Obtain the KOReader AppImage

Download the exact AppImage matching your development KOReader version:

```
~/koreader/koreader-v2026.03-x86_64.AppImage
```

If the `~/koreader/` directory does not exist yet, create it and place the AppImage there.

#### 2. Extract the AppImage

The AppImage is a self-contained filesystem that must be extracted before use:

```
chmod +x ~/koreader/koreader-v2026.03-x86_64.AppImage
cd ~/koreader
./koreader-v2026.03-x86_64.AppImage --appimage-extract
```

This produces `~/koreader/squashfs-root/` containing the extracted KOReader filesystem.

#### 3. Link the plugin repository

Symlink the plugin repository into KOReader's plugins directory so changes are picked up immediately:

```
mkdir -p ~/.config/koreader/plugins
ln -sfn /path/to/wawayomi.koplugin ~/.config/koreader/plugins/wawayomi.koplugin
```

### Running the development environment

#### Start

From the repository directory, run:

```
cd /path/to/wawayomi.koplugin
./scripts/virdevenv-start.sh
```

This script:
- Starts Xvfb on display `:87`
- Starts x11vnc on port `5987` with password `virdevenv`
- Launches the extracted KOReader AppImage under Xvfb
- Creates symlinks and PID files under `/tmp/`

Output confirms the environment is ready:
```
virdevenv started on :87 with VNC port 5987.
Logs: /tmp/virdevenv-xvfb.log, /tmp/virdevenv-x11vnc.log, /tmp/virdevenv-koreader.log
```

#### Connect via VNC

Connect your VNC client to:

```
vnc://<host>:5987
```

When prompted for a password, use: `virdevenv`

#### Stop

```
./scripts/virdevenv-stop.sh
```

This cleanly terminates KOReader, x11vnc, and Xvfb in sequence.

### crash.log

Lua errors and `logger.warn` / `logger.dbg` / `logger.err` output are written to:

```
~/.config/koreader/crash.log
```

Read this file first when diagnosing unexpected behavior in the plugin.

### Reload workflow

Lua changes require a full KOReader restart to take effect — simply reloading the module in-game does not pick up edits. To restart:

```
./scripts/virdevenv-stop.sh && ./scripts/virdevenv-start.sh
```

## Kindle Production Install

### Installation

Copy the `wawayomi.koplugin/` folder into KOReader's plugins directory. On Kindle PaperWhite 6 the typical path is:

```
<koreader_root>/plugins/wawayomi.koplugin/
```

For the step-by-step quickstart, see `README.md §1 Quickstart`.

Restart KOReader after copying the files. The plugin appears in the main menu under its registered name.

### First-Run Configuration

On first launch, a server URL prompt appears automatically. Enter the full base URL of the Suwayomi server:

```
http://192.168.1.138:4567
```

- Trailing slashes are stripped automatically.
- Must begin with `http://` or `https://`.
- HTTP and HTTPS (strict or unsafe TLS) are both supported.

To change the server URL later, use **Settings → Edit server URL**.

## Compatibility

| Component | Version |
|-----------|---------|
| KOReader | v2026.03 |
| Device | Kindle PaperWhite 6 |
| Suwayomi server | v2.1.x (v2.1.1867 tested) |
| Protocol | HTTP and HTTPS (strict or unsafe TLS) |
| Authentication | Not required |

## Updating

### Development environment

Pull the latest changes into your repository working tree, then restart the virdevenv:

```
./scripts/virdevenv-stop.sh && ./scripts/virdevenv-start.sh
```

### Kindle device

1. Copy the new `wawayomi.koplugin/` folder over the existing one on the device, replacing all files.
2. Restart KOReader.

Settings (server URL, TLS preference) persist across updates.

## Known Limitations

See `README.md §4 Known Limitations` for the full list.

Additional limitation: global search depends on server-side support for the all-sources search endpoint. Some Suwayomi configurations do not expose this endpoint; in those cases, global search is unavailable and only source-specific browsing works.
