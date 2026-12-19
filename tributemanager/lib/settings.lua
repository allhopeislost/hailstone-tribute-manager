-- The tribute manager's settings: one Lua data file per character, read with loadfile and written with mq.pickle.
-- The caller passes the file functions, so the tests can run this without the client.

local logic = require('lib.logic')

local settings = {}

local MS_PER_SECOND = 1000

-- EQEmu's personal tribute period is ten minutes (Tribute_duration, zone/tribute.cpp).
local DEFAULT_PERIOD_SECONDS = 600
local DEFAULT_MARGIN_SECONDS = 10
local DEFAULT_RETRY_SECONDS = 60
local MIN_PERIOD_SECONDS = 60
local MAX_PERIOD_SECONDS = 3600
-- Above the loop's tick and a server round trip: a period's known end is never 0 ms away (logic.remaining_ms),
-- so a margin of 0 would never turn tribute off in time.
local MIN_MARGIN_SECONDS = 2
local MAX_MARGIN_SECONDS = 120
local MIN_RETRY_SECONDS = 5
local MAX_RETRY_SECONDS = 3600

settings.MS_PER_SECOND = MS_PER_SECOND

function settings.defaults()
  return {
    defaultMode = 'manual',
    periodSeconds = DEFAULT_PERIOD_SECONDS,
    offMarginSeconds = DEFAULT_MARGIN_SECONDS,
    retrySeconds = DEFAULT_RETRY_SECONDS,
    showWindow = false,
    mini = false,
    zones = {},
    zoneNames = {}, -- display names learned from the server, only for zones with a rule
  }
end

-- A whole number within [low, high], else the fallback.
local function bounded(value, low, high, fallback)
  if type(value) ~= 'number' or value ~= value then return fallback end
  value = math.floor(value)
  if value < low or value > high then return fallback end
  return value
end

-- Settings taken from a loaded table: unknown modes, zone names and out-of-range numbers fall back to the
-- defaults. The second value lists what was dropped, for one chat line.
function settings.clean(raw)
  local out = settings.defaults()
  local dropped = {}
  if type(raw) ~= 'table' then return out, dropped end
  if raw.defaultMode ~= nil then
    local mode = logic.normalize_mode(raw.defaultMode)
    if mode then out.defaultMode = mode else dropped[#dropped + 1] = 'defaultMode' end
  end
  out.periodSeconds = bounded(raw.periodSeconds, MIN_PERIOD_SECONDS, MAX_PERIOD_SECONDS, DEFAULT_PERIOD_SECONDS)
  out.offMarginSeconds = bounded(raw.offMarginSeconds, MIN_MARGIN_SECONDS, MAX_MARGIN_SECONDS, DEFAULT_MARGIN_SECONDS)
  if type(raw.showWindow) == 'boolean' then out.showWindow = raw.showWindow end
  out.mini = raw.mini == true
  out.retrySeconds = bounded(raw.retrySeconds, MIN_RETRY_SECONDS, MAX_RETRY_SECONDS, DEFAULT_RETRY_SECONDS)
  if type(raw.zones) == 'table' then
    for zone, mode in pairs(raw.zones) do
      local key, value = logic.zone_key(zone), logic.normalize_mode(mode)
      if key and value then
        out.zones[key] = value
        local name = type(raw.zoneNames) == 'table' and raw.zoneNames[key]
        if type(name) == 'string' and name ~= '' then out.zoneNames[key] = name end
      else
        dropped[#dropped + 1] = 'zones.' .. tostring(zone)
      end
    end
  end
  return out, dropped
end

-- The settings file's name for a server and character: <server>_<character>.lua as MQ2TributeManager's
-- <server>_<character>.ini, with anything but letters, digits, '-' and '_' made '_'.
function settings.file_name(server, character)
  local function safe(text)
    text = tostring(text or '')
    if text == '' then text = 'unknown' end
    return (text:gsub('[^%w%-_]', '_'))
  end
  return safe(server) .. '_' .. safe(character) .. '.lua'
end

-- Reads the settings. files is {exists(path), loadfile(path)}. Returns settings, and an error text when the file
-- exists but could not be read (the defaults are used then).
function settings.load(files, path)
  if not files.exists(path) then return settings.defaults(), nil end
  local chunk, err = files.loadfile(path)
  if not chunk then return settings.defaults(), tostring(err) end
  local ok, raw = pcall(chunk)
  if not ok then return settings.defaults(), tostring(raw) end
  local clean, dropped = settings.clean(raw)
  if #dropped > 0 then
    table.sort(dropped)
    return clean, 'ignored ' .. table.concat(dropped, ', ')
  end
  return clean, nil
end

-- Writes the settings. files is {pickle(path, table)}. Returns true, or false and why.
function settings.save(files, path, values)
  local ok, err = pcall(files.pickle, path, values)
  if not ok then return false, tostring(err) end
  return true
end

return settings
