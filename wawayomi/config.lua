-- Wawayomi plugin configuration storage helper.
-- Uses KOReader settings storage APIs when available and falls back to LuaSettings persistence when needed.

local M = {}

-- Default keys for storing plugin settings
local STORAGE_KEY_PREFIX = "wawayomi_"
local SERVER_URL_KEY = STORAGE_KEY_PREFIX .. "server_url"
local UNSAFE_TLS_KEY = STORAGE_KEY_PREFIX .. "unsafe_tls"
local READER_HIJACK_FILEMANAGER_KEY = STORAGE_KEY_PREFIX .. "reader_hijack_filemanager"
local LANGUAGE_FILTER_KEY = STORAGE_KEY_PREFIX .. "language_filter"
local CHAPTER_SORT_KEY = STORAGE_KEY_PREFIX .. "chapter_sort"
local EXCLUDED_SCANLATORS_KEY = STORAGE_KEY_PREFIX .. "excluded_scanlators"


local backend = nil
local backend_type = nil

local volatile_store = {}

local function trim(value)
    if type(value) ~= "string" then
        return value
    end
    return (value:match("^%s*(.-)%s*$"))
end

local function warn_no_persistence()
    -- Attempt to show a user-visible error if possible.
    local ok_ui, ui = pcall(require, "wawayomi.ui")
    if ok_ui and ui and type(ui.alert) == "function" then
        ui.alert("Wawayomi settings cannot be saved on this device. Persistence backend unavailable.")
    end
    return false
end

local function init_backend()
    if backend then
        return backend
    end

    -- 1) Prefer KOReader global reader settings object if available.
    if type(_G) == "table" and type(_G.G_reader_settings) == "table" then
        local rs = _G.G_reader_settings
        if type(rs.readSetting) == "function" and type(rs.saveSetting) == "function" then
            backend = {
                get = function(key, default)
                    local value = rs:readSetting(key, default)
                    if value == nil then
                        return default
                    end
                    return value
                end,
                set = function(key, value)
                    rs:saveSetting(key, value)
                    if type(rs.flush) == "function" then
                        rs:flush()
                    end
                    return true
                end,
            }
            backend_type = "G_reader_settings"
            return backend
        end
    end

    -- 2) Fall back to KOReader defaults object if it supports read/write settings.
    if type(_G) == "table" and type(_G.G_defaults) == "table" then
        local ds = _G.G_defaults
        if type(ds.readSetting) == "function" and type(ds.saveSetting) == "function" then
            backend = {
                get = function(key, default)
                    local value = ds:readSetting(key, default)
                    if value == nil then
                        return default
                    end
                    return value
                end,
                set = function(key, value)
                    ds:saveSetting(key, value)
                    if type(ds.flush) == "function" then
                        ds:flush()
                    end
                    return true
                end,
            }
            backend_type = "G_defaults"
            return backend
        end
    end

    -- 3) Prefer KOReader settings module if available.
    local ok, s = pcall(require, "koreader.settings")
    if ok and type(s) == "table" and (type(s.get) == "function" or type(s.readSetting) == "function") then
        backend = {
            get = function(key, default)
                if type(s.readSetting) == "function" then
                    local value = s:readSetting(key, default)
                    if value == nil then
                        return default
                    end
                    return value
                end
                if type(s.get) == "function" then
                    local value = s.get(key, default)
                    if value == nil then
                        return default
                    end
                    return value
                end
                return default
            end,
            set = function(key, value)
                if type(s.saveSetting) == "function" then
                    s:saveSetting(key, value)
                elseif type(s.set) == "function" then
                    s.set(key, value)
                else
                    return false
                end
                if type(s.flush) == "function" then
                    s.flush()
                end
                return true
            end,
        }
        backend_type = "koreader.settings"
        return backend
    end

    -- 4) Fall back to LuaSettings + DataStorage if available.
    local ok_ls, LuaSettings = pcall(require, "luasettings")
    local ok_ds, DataStorage = pcall(require, "datastorage")
    if ok_ls and ok_ds and type(LuaSettings) == "table" and type(DataStorage) == "table" then
        local settings_dir = nil
        if type(DataStorage.getSettingsDir) == "function" then
            settings_dir = DataStorage:getSettingsDir()
        end
        if type(settings_dir) == "string" and settings_dir ~= "" then
            -- Ensure directory exists
            if os.execute then
                os.execute("mkdir -p '" .. settings_dir .. "'")
            end

            local settings_file = settings_dir .. "/wawayomi_settings.lua"
            local ok_open, s2 = false, nil
            if type(LuaSettings.open) == "function" then
                -- LuaSettings.open is typically a static function receiving only the file path.
                ok_open, s2 = pcall(LuaSettings.open, settings_file)
                if (not ok_open or not s2) then
                    -- Compatibility fallback for method-style open implementations.
                    ok_open, s2 = pcall(LuaSettings.open, LuaSettings, settings_file)
                end
            end
            if ok_open and s2 and type(s2.readSetting) == "function" and type(s2.saveSetting) == "function" then
                backend = {
                    get = function(key, default)
                        local value = s2:readSetting(key, default)
                        if value == nil then
                            return default
                        end
                        return value
                    end,
                    set = function(key, value)
                        s2:saveSetting(key, value)
                        if type(s2.flush) == "function" then
                            s2:flush()
                        end
                        return true
                    end,
                }
                backend_type = "luasettings"
                return backend
            end
        end
    end

    -- 5) Last-resort volatile in-memory backend.
    -- Keeps behavior deterministic in-session and signals lack of persistent storage.
    backend = {
        get = function(key, default)
            local value = volatile_store[key]
            if value == nil then
                return default
            end
            return value
        end,
        set = function(key, value)
            volatile_store[key] = value
            return true
        end,
    }
    backend_type = "volatile"
    return backend
end

local function persist(key, value)
    local b = init_backend()
    if not b then
        return false
    end

    if type(b.set) == "function" then
        local ok, result = pcall(b.set, key, value)
        if not ok then
            return false
        end
        if result == false then
            return false
        end
        return true
    end

    return false
end

local function retrieve(key, default)
    local b = init_backend()
    if not b then
        return default
    end

    if type(b.get) == "function" then
        local ok, value = pcall(b.get, key, default)
        if ok then
            return value
        end
    end

    return default
end

local function bool_to_string(v)
    if v then
        return "true"
    end
    return "false"
end

local function detect_modules()
    local module_names = {
        "koreader.settings",
        "luasettings",
        "datastorage",
    }
    local out = {}
    for _, name in ipairs(module_names) do
        local ok = pcall(require, name)
        out[name] = ok
    end
    return out
end

local function get_settings_dir_hint()
    local ok_ds, DataStorage = pcall(require, "datastorage")
    if not ok_ds or type(DataStorage) ~= "table" then
        return nil
    end
    if type(DataStorage.getSettingsDir) == "function" then
        local ok, dir = pcall(function()
            return DataStorage:getSettingsDir()
        end)
        if ok and type(dir) == "string" and dir ~= "" then
            return dir
        end
    end
    return nil
end

local function persistence_roundtrip_probe()
    local probe_key = STORAGE_KEY_PREFIX .. "probe"
    local probe_value = "probe-" .. tostring(os.time and os.time() or "0")
    local ok_set = persist(probe_key, probe_value)
    local got = retrieve(probe_key, "")
    local ok_get = (got == probe_value)
    return {
        ok_set = ok_set,
        ok_get = ok_get,
        expected = probe_value,
        actual = tostring(got),
    }
end

function M.get_server_url()
    return retrieve(SERVER_URL_KEY, "") or ""
end

function M.set_server_url(url)
    local normalized = trim(url)
    local ok = persist(SERVER_URL_KEY, normalized)
    if not ok or M.get_backend_type() == "volatile" then
        warn_no_persistence()
    end
    return ok
end

function M.is_configured()
    local url = M.get_server_url()
    return url ~= nil and url ~= ""
end

function M.is_unsafe_tls_enabled()
    return retrieve(UNSAFE_TLS_KEY, false) or false
end

function M.set_unsafe_tls_enabled(enabled)
    local ok = persist(UNSAFE_TLS_KEY, not not enabled)
    if not ok or M.get_backend_type() == "volatile" then
        warn_no_persistence()
    end
    return ok
end

function M.is_reader_filemanager_hijack_enabled()
    local value = retrieve(READER_HIJACK_FILEMANAGER_KEY, true)
    if value == nil then
        return true
    end
    return not not value
end

function M.set_reader_filemanager_hijack_enabled(enabled)
    local ok = persist(READER_HIJACK_FILEMANAGER_KEY, not not enabled)
    if not ok or M.get_backend_type() == "volatile" then
        warn_no_persistence()
    end
    return ok
end

function M.get_language_filter()
    return retrieve(LANGUAGE_FILTER_KEY, "") or ""
end

function M.set_language_filter(lang)
    return persist(LANGUAGE_FILTER_KEY, lang or "")
end

function M.get_backend_type()
    init_backend()
    return backend_type
end

function M.get_persistence_diagnostics()
    local modules = detect_modules()
    local settings_dir = get_settings_dir_hint()
    local probe = persistence_roundtrip_probe()
    local backend_name = M.get_backend_type() or "unknown"
    local saved_url = M.get_server_url() or ""
    local lines = {
        "backend=" .. tostring(backend_name),
        "saved_url=" .. tostring(saved_url),
        "module.koreader.settings=" .. bool_to_string(modules["koreader.settings"]),
        "module.luasettings=" .. bool_to_string(modules["luasettings"]),
        "module.datastorage=" .. bool_to_string(modules["datastorage"]),
        "settings_dir=" .. tostring(settings_dir or "<nil>"),
        "probe.set_ok=" .. bool_to_string(probe.ok_set),
        "probe.readback_ok=" .. bool_to_string(probe.ok_get),
        "probe.expected=" .. tostring(probe.expected),
        "probe.actual=" .. tostring(probe.actual),
    }
    return table.concat(lines, "\n")
end

function M.get_chapter_sort()
    return retrieve(CHAPTER_SORT_KEY, "date_newest")
end


function M.get_excluded_scanlators()
    local val = retrieve(EXCLUDED_SCANLATORS_KEY, {})
    if type(val) ~= "table" then return {} end
    return val
end

function M.toggle_excluded_scanlator(name)
    local excluded = M.get_excluded_scanlators()
    if excluded[name] then
        excluded[name] = nil
    else
        excluded[name] = true
    end
    persist(EXCLUDED_SCANLATORS_KEY, excluded)
end

function M.set_chapter_sort(value)
    local valid_options = {
        "date_newest",
        "date_oldest",
                "chapter_number",
    }
    for _, opt in ipairs(valid_options) do
        if value == opt then
            local ok = persist(CHAPTER_SORT_KEY, value)
            if not ok or M.get_backend_type() == "volatile" then
                warn_no_persistence()
            end
            return ok
        end
    end
    return false
end

return M
