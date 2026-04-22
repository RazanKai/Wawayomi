# Wawayomi — KOReader Suwayomi Client

Wawayomi is a **KOReader plugin** that lets you browse and read manga from a running **Suwayomi server** directly on your device.

This plugin is designed for **KOReader environments** (e.g., Kobo, Android, Linux) that support Lua plugins and provides a lightweight UI for:

- Browsing sources and manga via the Suwayomi API
- Viewing manga details and chapter lists
- Downloading chapter pages into a CBZ archive and opening them in KOReader
- Configuring the Suwayomi server URL and TLS verification

> Note: This plugin does **not** include a Suwayomi server implementation. You must run a compatible Suwayomi backend separately.

---

## 1) Quickstart (First Run)

### 1.1 Install the plugin
1. Extract the `wawayomi.koplugin/` folder from the release zip into your KOReader plugins directory (e.g., `~/.koreader/plugins/` or your device's plugin folder).
2. Launch KOReader and open the **Plugins** menu.
3. Select **Wawayomi** to start the plugin.

### 1.2 Configure server URL (First Run)

On first run, the plugin prompts you to enter your Suwayomi server base URL (e.g., `https://suwayomi.local`).

- The URL must begin with `http://` or `https://` and include a hostname.
- Trailing slashes are stripped automatically.
- If you are using a self-signed certificate, you can toggle TLS verification later under **Settings → Toggle TLS verification**.
- If you need to change the server URL later, go to **Settings → Edit server URL**.

### 1.3 Browse and open a chapter
1. From the main menu, choose **Browse sources**.
2. Select a source (e.g., a manga source provided by your Suwayomi server).
3. Browse **Popular**, **Latest**, or **Search** to find a manga.
4. Select a manga, then choose **View chapters**.
5. Select a chapter to download and open it.

On success, the plugin downloads the chapter pages, builds a `.cbz` archive in the plugin cache directory, and opens it in KOReader.

---

## 2) Features

- **Source listing**: Browse sources available on the server with optional language filtering.
- **Manga listing**: View popular/latest manga and search within a source.
- **Global search**: Search across all filtered sources simultaneously (client-side fan-out).
- **Manga detail**: See metadata (title, author, description, status, cover, etc.).
- **Favorites**: Add manga to your Suwayomi library with the heart button; view all favorites from the main menu.
- **Chapter browsing**: List chapters and download pages for a selected chapter.
- **Chapter open flow**: Downloads chapter pages into a CBZ archive and opens it in KOReader.
- **Settings**: Update server URL, toggle TLS verification, and run a basic health check.

> This plugin does not use an `xdg-open` fallback path for chapter opening.

---

## 3) Configuration details

### Server URL
The server URL is stored in KOReader settings and is required for all API calls.

- Enter it during first-run, or use **Settings → Edit server URL**.
- The URL must begin with `http://` or `https://` and include a hostname.
- Trailing slashes are stripped automatically.

### TLS verification
By default, TLS certificate validation is enabled.

- Toggle it via **Settings → Toggle TLS verification**.
- Use this only when connecting to a Suwayomi server with a self-signed certificate.

---

## 4) Known limitations

- **Server dependency**: The plugin only works with a running Suwayomi backend that implements the expected API contracts.
- **Temporary storage**: Downloaded chapter pages are stored in a CBZ archive under the plugin cache directory.
- **Favorites backed by server**: Favorites are stored in the Suwayomi server's library system — they persist across devices but require a live server connection to load.
- **KOReader API variance**: The plugin uses KOReader reader open APIs; failures must be resolved through KOReader compatibility rather than an `xdg-open` fallback.

---

## 5) Development and troubleshooting

- If the plugin fails to load, ensure your KOReader installation supports Lua plugins and that the plugin folder is in the correct location.
- If the plugin cannot connect, confirm the server URL is correct and reachable from the device/network.
- Use **Settings → Check connection** to validate connectivity.

---

## 6) Where to look for more details

- Implementation reference: `wawayomi/` (Lua source)
- API mapping: `docs/api_mapping.md`
- Architecture notes: `docs/architecture.md`
- User guide: `docs/user_guide.md`
- Milestone change notes: `docs/milestone_notes.md`
- Plugin entry point: `plugin.lua`
- Reading session and chapter flow: `wawayomi/reading_session.lua`
