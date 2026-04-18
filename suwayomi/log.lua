local M = {}

local ok_datastorage, DataStorage = pcall(require, "datastorage")
local ok_lfs, lfs = pcall(require, "lfs")

local log_dir = nil
if ok_datastorage and DataStorage and type(DataStorage.getSettingsDir) == "function" then
    local settings_dir = DataStorage:getSettingsDir()
    if type(settings_dir) == "string" and settings_dir ~= "" then
        log_dir = settings_dir .. "/plugins/suwayomi.koplugin/log/"
    end
end

local function ensure_dir(path)
    if not path or path == "" then
        return false, "invalid path"
    end
    if ok_lfs and lfs then
        if not lfs.attributes(path, "mode") then
            local ok, err = lfs.mkdir(path)
            if not ok then
                return false, err
            end
        end
        return true
    end
    local ok, err = os.execute("mkdir -p '" .. path .. "'")
    if ok then
        return true
    end
    return false, err
end

local function get_log_path()
    if not log_dir then
        return nil
    end
    return log_dir .. "suwayomi.log"
end

local function format_message(...)
    local out = {}
    for i = 1, select("#", ...) do
        local value = select(i, ...)
        if type(value) == "table" then
            local json_ok, serpent = pcall(require, "ffi/serpent")
            if json_ok and serpent and type(serpent.block) == "function" then
                table.insert(out, serpent.block(value, { indent = "  ", nocode = true, maxlevel = 3 }))
            else
                table.insert(out, tostring(value))
            end
        else
            table.insert(out, tostring(value))
        end
    end
    return table.concat(out, " ")
end

local function write(level, ...)
    local path = get_log_path()
    if not path then
        return false, "log path unavailable"
    end
    local ok, err = ensure_dir(log_dir)
    if not ok then
        return false, err
    end
    local fh, open_err = io.open(path, "a")
    if not fh then
        return false, open_err
    end
    local message = format_message(...)
    fh:write(os.date("%Y-%m-%d %H:%M:%S"), " [", level, "] ", message, "\n")
    fh:close()
    return true
end

function M.debug(...)
    return write("DEBUG", ...)
end

function M.info(...)
    return write("INFO", ...)
end

function M.warn(...)
    return write("WARN", ...)
end

function M.error(...)
    return write("ERROR", ...)
end

function M.get_log_path()
    return get_log_path()
end

return M
