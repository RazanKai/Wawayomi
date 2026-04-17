local ok_lfs, lfs = pcall(require, "lfs")
local ok_socket_http, socket_http = pcall(require, "socket.http")
local ok_ltn12, ltn12 = pcall(require, "ltn12")
local logger = require("logger")
local NetworkMgr = require("ui/network/manager")
local DataStorage = require("datastorage")

local CoverCache = {}

local cache_dir = DataStorage:getSettingsDir() .. "/plugins/suwayomi.koplugin/cache/covers/"

local function mkdir_p(path)
  if ok_lfs and lfs then
    if not lfs.attributes(path, "mode") then
      lfs.mkdir(path)
    end
  else
    os.execute("mkdir -p '" .. path .. "'")
  end
end

-- Ensure cache directory exists
local function ensure_cache_dir()
  mkdir_p(cache_dir)
end

local COVER_EXTS = { ".jpg", ".png", ".webp" }

-- Generate base cache key (no extension)
local function get_cache_key_base(source_id, manga_id)
  return string.format("%s_%s", source_id or "default", manga_id)
end

-- Get cached cover path, trying known extensions
function CoverCache:get_cover_path(source_id, manga_id)
  ensure_cache_dir()
  local base = cache_dir .. get_cache_key_base(source_id, manga_id)
  for _, ext in ipairs(COVER_EXTS) do
    local path = base .. ext
    local exists
    if ok_lfs then
      exists = lfs.attributes(path, "mode") ~= nil
    else
      local f = io.open(path, "rb")
      if f then f:close(); exists = true end
    end
    if exists then
      return "file://" .. path
    end
  end
  return nil
end

-- Detect image extension from first bytes (magic bytes)
local function detect_ext(path)
  local f = io.open(path, "rb")
  if not f then return ".jpg" end
  local header = f:read(12)
  f:close()
  if not header then return ".jpg" end
  if header:sub(1, 4) == "\137PNG" then return ".png" end
  if header:sub(1, 4) == "RIFF" and header:sub(9, 12) == "WEBP" then return ".webp" end
  return ".jpg" -- JFIF, Exif, and baseline JPEG all start with FF D8
end

local function shell_command_exists(cmd)
  local handle = io.popen("command -v " .. cmd .. " 2>/dev/null")
  if not handle then
    return false
  end
  local result = handle:read("*a")
  handle:close()
  return result ~= nil and result ~= ""
end

local function shell_download(url, path)
  local cmd
  if shell_command_exists("curl") then
    cmd = string.format("curl -L -f -s -o %q %q", path, url)
  elseif shell_command_exists("wget") then
    cmd = string.format("wget -q -O %q %q", path, url)
  else
    return false, "curl or wget not available"
  end

  local exit_code = os.execute(cmd)
  if exit_code == 0 or exit_code == true then
    return true
  end

  os.remove(path)
  return false, "shell download failed: " .. tostring(exit_code)
end

local function http_download(url, path)
  if ok_socket_http and ok_ltn12 then
    local out, err = io.open(path, "wb")
    if not out then
      return false, "unable to open cache file: " .. tostring(err)
    end

    local result, status_code = socket_http.request{
      url = url,
      sink = ltn12.sink.file(out),
      redirect = true,
    }

    -- ltn12 sinks may close the file handle automatically; ignore errors closing it twice.
    pcall(function() out:close() end)

    if result and (status_code == 200 or status_code == 201) then
      return true
    end

    os.remove(path)
    return false, "HTTP download failed: " .. tostring(status_code)
  end

  return shell_download(url, path)
end

-- Download and cache cover, naming the file with the correct extension
function CoverCache:download_cover(url, source_id, manga_id, callback)
  ensure_cache_dir()
  local base = cache_dir .. get_cache_key_base(source_id, manga_id)
  local tmp_path = base .. ".tmp"

  local ok, err = http_download(url, tmp_path)
  if not ok then
    os.remove(tmp_path)
    if callback then callback(false, err) end
    return false, err
  end

  local ext = detect_ext(tmp_path)
  local final_path = base .. ext
  local mv_ok = os.rename(tmp_path, final_path)
  if not mv_ok then
    os.remove(tmp_path)
    if callback then callback(false, "rename failed") end
    return false, "rename failed"
  end

  if callback then callback(true, nil) end
  return true, nil
end

return CoverCache
