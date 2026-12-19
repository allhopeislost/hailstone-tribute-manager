-- Tribute Manager: turns personal tribute on and off by zone and by fight, after MQ2TributeManager (RedGuides).
--
-- Each zone can have its own mode; zones without one use the default mode. The modes are in lib/logic.lua.
-- Settings are a Lua data file per character in mq.configDir, <server>_<character>.lua, which the player may edit
-- and reload with /tribman reload.
--
-- The paid period's time left comes from the client's tribute timer (${Me.TributeTimer}). A client without it gives
-- scripts no timer; the script then times the period itself from the moment it sees tribute turn on
-- (lib/logic.lua remaining_ms). The main loop is a coroutine resumed once per frame; every wait is
-- mq.delay, so the client never freezes. The window (lib/window.lua) only queues what the player clicks; the loop
-- acts on the queue.

local mq = require('mq')
local lfs = require('lfs')
local logic = require('lib.logic')
local settings_file = require('lib.settings')
local window = require('lib.window')
local ImGui = require('ImGui')

local TICK_MS = 500                -- how often the loop looks at the game
local CONFIRM_MS = 3000            -- how long a toggle may take before it counts as refused
local COMMAND = '/tribman'
local PREFIX = '\ag[TributeManager]\ax '
local RAID_ASSISTS = 3             -- the raid's main assists, as MQ's ${Me.RaidAssistTarget[1..3]}
local TOGGLE = '/notify TributeBenefitWnd TBWP_ActivateButton leftmouseup'
local MAX_ACTIONS = 16             -- clicks queued between two loop passes; more are dropped
local BENEFIT_WINDOW = 'TributeBenefitWnd'
local PERSONAL_BENEFITS = 5        -- personal tribute's benefit slots (RoF2, EQEmu TRIBUTE_SIZE)
local GUILD_BENEFITS = 2           -- the guild's benefit slots

local MS = settings_file.MS_PER_SECOND

-- Everything the loop keeps between ticks.
local run = {
  key = nil,            -- <server>_<character> the settings belong to
  path = nil,           -- the settings file
  values = settings_file.defaults(),
  zone = nil,           -- the zone short name last seen
  last_active = nil,    -- tribute's state last tick; nil before the first look
  on_since = nil,       -- mq.gettime() when tribute was seen turning on; nil when unknown
  pending = nil,        -- {want = bool, deadline = ms} while a toggle waits for the server
  retry_at = 0,         -- no toggle before this mq.gettime()
  held = false,         -- turned off by hand: no turning on until a zone change or a mode change
  view = nil,           -- what the window shows, made by the loop
  rows = nil,           -- rebuilt only on a rule, name or current zone change
  unsaved = false,
  refresh = false,
  actions = {},         -- what the window's clicks asked for, for the loop
}

local function say(text)
  print(PREFIX .. text)
end

-- A TLO read that never throws: nil when the value or anything before it is missing.
local function read(fn)
  local ok, value = pcall(fn)
  if ok then return value end
  return nil
end

-- GameState stays INGAME through a zone change (docs/scripting-reference.md), so leaving it means the character
-- left the world.
local function in_world()
  return read(function() return mq.TLO.EverQuest.GameState() end) == 'INGAME'
end

local function in_game()
  return in_world() and read(function() return mq.TLO.Me() end) ~= nil
end

-- Forget what was seen of the character's tribute: a new login may start with tribute in any state.
local function forget_tribute()
  run.last_active = nil
  run.on_since = nil
  run.pending = nil
  run.retry_at = 0
  run.held = false
end

local function zone_name()
  return read(function() return mq.TLO.Zone.ShortName() end)
end

-- true or false, or nil when the client could not say: a tick without a known state does nothing.
local function tribute_active()
  local value = read(function() return mq.TLO.Me.TributeActive() end)
  if value == nil then return nil end
  return value == true
end

local function favour()
  return tonumber(read(function() return mq.TLO.Me.CurrentFavor() end)) or 0
end

-- The chosen benefits' cost per period; nil on a client without ${Me.ActiveFavorCost} (an older Hailstone, or
-- MQ's rule of NULL while tribute is off).
local function active_cost()
  return tonumber(read(function() return mq.TLO.Me.ActiveFavorCost() end))
end

-- The client's tribute timer in ms (whole ticks of 6 s); nil on a client without ${Me.TributeTimer}.
local function client_remaining_ms()
  local seconds = tonumber(read(function() return mq.TLO.Me.TributeTimer.TotalSeconds() end))
  if seconds == nil then return nil end
  return seconds * MS
end

-- The paid period's time left while tribute is on (nil while off or unknown): the client's timer when it has one,
-- else the script's own count.
local function remaining_ms(now)
  if not run.last_active then return nil end
  return client_remaining_ms() or logic.remaining_ms(run.on_since, now, run.values.periodSeconds * MS)
end

local function in_combat()
  return read(function() return mq.TLO.Me.CombatState() end) == 'COMBAT'
end

-- True when the spawn value exists and the client calls it a named NPC (MQ's IsNamed).
local function is_named(spawn_fn)
  return read(function()
    local spawn = spawn_fn()
    return spawn() ~= nil and spawn.Named() == true
  end) == true
end

-- MQ2TributeManager's named test: the player's target, the group's main assist's or one of the raid's.
local function fighting_named()
  if is_named(function() return mq.TLO.Target end) then return true end
  if is_named(function() return mq.TLO.Me.GroupAssistTarget end) then return true end
  for i = 1, RAID_ASSISTS do
    if is_named(function() return mq.TLO.Me.RaidAssistTarget(i) end) then return true end
  end
  return false
end

local files = {
  exists = function(path) return lfs.attributes(path, 'mode') == 'file' end,
  loadfile = loadfile,
  pickle = mq.pickle,
}

local function save()
  local ok, err = settings_file.save(files, run.path, run.values)
  run.unsaved = not ok
  if not ok then say('\arcould not save ' .. tostring(run.path) .. ': ' .. err .. '\ax') end
  return ok
end

local function load_settings()
  local values, err = settings_file.load(files, run.path)
  run.values = values
  run.rows, run.unsaved = nil, false
  if err then say('\ay' .. run.path .. ': ' .. err .. '; the rest is used\ax') end
end

-- Loads the character's settings when the character (or server) is new to this run.
local function ensure_settings()
  local server = read(function() return mq.TLO.EverQuest.Server() end)
  local character = read(function() return mq.TLO.Me.Name() end)
  local key = tostring(server) .. '_' .. tostring(character)
  if key == run.key then return end
  run.actions, run.view = {}, nil
  window.reset()
  run.key = key
  run.path = mq.configDir .. '/' .. settings_file.file_name(server, character)
  load_settings()
  run.zone = nil
  forget_tribute()
end

local function mode_line(zone)
  local mode, source = logic.mode_for(run.values, zone)
  return string.format('%s: \at%s\ax (%s)', tostring(zone), mode, source == 'zone' and 'zone setting' or 'default')
end

local function format_ms(ms)
  if not ms then return 'unknown' end
  return window.clock(ms)
end

local function show()
  local remaining = remaining_ms(mq.gettime())
  say(mode_line(run.zone or zone_name()))
  local active = tribute_active()
  local state = active == nil and 'unknown' or active and '\agon\ax' or '\aroff\ax'
  say(string.format('tribute %s, favour %d, period left %s', state,
    favour(), run.last_active and format_ms(remaining) or '-'))
end

local function list()
  say('default: \at' .. run.values.defaultMode .. '\ax; file ' .. tostring(run.path))
  local zones = {}
  for zone in pairs(run.values.zones) do zones[#zones + 1] = zone end
  table.sort(zones)
  if #zones == 0 then say('no zone settings') end
  for _, zone in ipairs(zones) do say('  ' .. zone .. ' = ' .. run.values.zones[zone]) end
end

local function help()
  say(COMMAND .. '  open Tribute Manager')
  say('modes: ' .. table.concat(logic.MODES, ', '))
  say(COMMAND .. ' <mode>  the default mode, for zones without their own')
  say(COMMAND .. ' zone <mode> [zone]  this zone\'s (or that zone\'s) mode')
  say(COMMAND .. ' zone clear [zone]  the zone uses the default again')
  say(COMMAND .. ' ui  show or hide the window')
  say(COMMAND .. ' show | list | reload | help')
end

-- Sends one toggle towards the wanted state, and waits for the server before another.
local function toggle(want, now)
  run.pending = { want = want, deadline = now + CONFIRM_MS }
  mq.cmd(TOGGLE)
end

-- Zone.Name is only available for the current zone. Keep the server's spelling
-- with this character's rule on the next settings save.
local function remember_name(zone, name)
  if zone and run.values.zones[zone] and name and name ~= '' and run.values.zoneNames[zone] ~= name then
    run.values.zoneNames[zone], run.rows = name, nil
  end
end

-- One look at the game: track tribute's state and period, then act on the mode.
local function tick()
  if not in_world() then
    forget_tribute()
    return
  end
  if not in_game() then return end
  ensure_settings()
  local now = mq.gettime()
  local zone = zone_name()
  if zone and zone ~= '' and zone ~= run.zone then
    run.zone = zone
    run.rows = nil
    remember_name(logic.zone_key(zone), read(function() return mq.TLO.Zone.Name() end))
    run.held = false
    say(mode_line(zone))
  end

  local active = tribute_active()
  if active == nil then return end
  if active and run.last_active == false then
    run.on_since = now
  elseif not active then
    run.on_since = nil
  end
  run.last_active = active

  if run.pending then
    if active == run.pending.want then
      run.pending = nil
    elseif now >= run.pending.deadline then
      say(run.pending.want and '\aytribute did not turn on (not enough favour?); trying again later\ax'
        or '\aytribute did not turn off; trying again later\ax')
      run.pending = nil
      run.retry_at = now + run.values.retrySeconds * MS
    end
    return
  end
  if now < run.retry_at then return end

  local mode = logic.mode_for(run.values, zone)
  local remaining = remaining_ms(now)
  local action = logic.decide({
    mode = mode,
    active = active,
    combat = in_combat(),
    named = mode == 'named' and fighting_named(),
    ending = logic.period_ending(remaining, run.values.offMarginSeconds * MS),
    can_pay = favour() > 0,
  })
  if action == 'on' and run.held then action = nil end
  if action == 'on' then
    say('turning tribute on (' .. mode .. ')')
    toggle(true, now)
  elseif action == 'off' then
    say('turning tribute off (' .. mode .. ')')
    toggle(false, now)
  end
end

local function set_default(mode)
  if run.values.defaultMode ~= mode and not run.values.zones[logic.zone_key(run.zone)] then run.held = false end
  run.values.defaultMode = mode
  if save() then say('default mode: \at' .. mode .. '\ax') end
end

-- The zone's own mode, or nil to use the default again.
local function set_zone_mode(zone, mode)
  if zone == logic.zone_key(run.zone) and run.values.zones[zone] ~= mode then run.held = false end
  run.values.zones[zone] = mode
  run.rows = nil
  if not mode then
    run.values.zoneNames[zone] = nil
  elseif zone == logic.zone_key(zone_name()) then
    remember_name(zone, read(function() return mq.TLO.Zone.Name() end))
  end
  if not save() then return end
  if mode then say(zone .. ': \at' .. mode .. '\ax') else say(zone .. ' uses the default again') end
end

local function set_window(shown, mini)
  if mini == nil then mini = run.values.mini end
  if run.values.showWindow == shown and run.values.mini == mini then return end
  run.values.showWindow = shown
  run.values.mini = mini
  save()
end

-- Turns tribute off once, at once, and keeps it off until a zone change or a mode change.
local function off_now()
  if not tribute_active() or run.pending then return end
  run.held = true
  say('turning tribute off (by hand)')
  toggle(false, mq.gettime())
end

local function set_zone(words)
  local what = words[2] and words[2]:lower()
  local zone = logic.zone_key(words[3] or run.zone or zone_name())
  if not what or not zone then
    help()
    return
  end
  if what == 'clear' then
    set_zone_mode(zone, nil)
    return
  end
  local mode = logic.normalize_mode(what)
  if not mode then
    say('\arunknown mode ' .. what .. '\ax')
    help()
    return
  end
  set_zone_mode(zone, mode)
end

local function command(...)
  local words = { ... }
  if not in_game() then
    say('only in the game')
    return
  end
  ensure_settings()
  run.refresh = true
  local first = words[1] and words[1]:lower()
  if not first or first == '' then
    window.reset()
    set_window(true, false)
  elseif first == 'show' then
    show()
  elseif first == 'list' then
    list()
  elseif first == 'reload' then
    load_settings()
    say('settings read again')
    show()
  elseif first == 'zone' then
    set_zone(words)
  elseif first == 'ui' then
    if not run.values.showWindow then window.reset() end
    set_window(not run.values.showWindow)
  elseif logic.normalize_mode(first) then
    set_default(logic.normalize_mode(first))
  else
    help()
  end
end

-- The benefits a list of the game's tribute benefit window holds ("Name (tier n)"), read from the client's state:
-- the window need not be open.
local function benefits(list, slots)
  local rows = {}
  for i = 1, slots do
    local row = read(function() return mq.TLO.Window(BENEFIT_WINDOW).Child(list).List(i)() end)
    if row == nil or row == '' then break end
    rows[#rows + 1] = row
  end
  return rows
end

local function open_benefit_window()
  read(function() return mq.TLO.Window(BENEFIT_WINDOW).DoOpen() end)
end

local function zone_rows()
  if run.rows then return run.rows end
  local rows = {}
  for zone, mode in pairs(run.values.zones) do
    local name = run.values.zoneNames[zone]
    rows[#rows + 1] = { zone = zone, mode = mode, name = name, sort_name = name and name:lower() or zone }
  end
  table.sort(rows, function(a, b)
    if a.sort_name == b.sort_name then return a.zone < b.zone end
    return a.sort_name < b.sort_name
  end)
  run.rows = rows
  return rows
end

-- What the window shows, from what the loop last saw; nil outside the game.
local function make_view()
  if not in_game() or not run.path then return nil end
  local zone = run.zone
  local mode, source = logic.mode_for(run.values, zone)
  local period_ms = run.values.periodSeconds * MS
  local key = logic.zone_key(zone)
  local long = zone == zone_name() and read(function() return mq.TLO.Zone.Name() end) or nil
  if long == '' then long = nil end
  remember_name(key, long)
  local view = {
    mini = run.values.mini,
    zone = zone,
    zone_long = long,
    active = run.last_active,
    remaining = remaining_ms(mq.gettime()),
    period_ms = period_ms,
    mode = mode,
    source = source,
    held = run.held,
    unsaved = run.unsaved,
  }
  if view.mini then return view end
  view.favour = favour()
  view.cost = active_cost()
  -- While off, the client's timer holds the full period the next turn-on pays for.
  view.next_period = not run.last_active and client_remaining_ms() or nil
  view.zone_mode = key and run.values.zones[key] or nil
  view.default_mode = run.values.defaultMode
  view.zones = zone_rows()
  view.file = run.path
  view.personal = benefits('ActiveBenefitList', PERSONAL_BENEFITS)
  view.guild = benefits('GuildBenefitList', GUILD_BENEFITS)
  return view
end

-- Acts on the window's clicks, in the order they came.
local function handle_actions()
  if #run.actions == 0 then return end
  local owner = run.key
  local queued = run.actions
  run.actions = {}
  -- Closing works outside the game too (the window then only waits); the rest needs the character's settings.
  local closed = false
  for _, action in ipairs(queued) do
    if action.kind == 'close' then closed = true end
  end
  if not in_game() then
    if closed then run.values.showWindow = false end
    return
  end
  ensure_settings()
  if owner ~= run.key then return end
  if closed then set_window(false) end
  for _, action in ipairs(queued) do
    if action.kind == 'mini' or action.kind == 'expand' then
      set_window(true, action.kind == 'mini')
    elseif action.kind == 'zone' then
      local zone = logic.zone_key(action.zone)
      local mode = action.mode and logic.normalize_mode(action.mode)
      -- nil mode clears the zone; an unknown one is ignored rather than clearing it.
      if zone and (action.mode == nil or mode) then set_zone_mode(zone, mode or nil) end
    elseif action.kind == 'default' then
      local mode = logic.normalize_mode(action.mode)
      if mode then set_default(mode) end
    elseif action.kind == 'reload' then
      load_settings()
      say('settings read again')
    elseif action.kind == 'off_now' then
      off_now()
    elseif action.kind == 'benefit_window' then
      open_benefit_window()
    end
  end
end

local function draw()
  if not run.values.showWindow or (run.values.mini and not run.view) then return end
  local still_open = window.draw(ImGui, run.view, run.actions)
  if not still_open then run.actions[#run.actions + 1] = { kind = 'close' } end
  if #run.actions <= MAX_ACTIONS then return end
  for i = #run.actions, MAX_ACTIONS + 1, -1 do run.actions[i] = nil end
  -- A dropped Add rule never makes its row, so the window must not wait to scroll to it.
  window.forget_reveal()
end

local function clicked()
  return run.refresh or #run.actions > 0
end

mq.bind(COMMAND, command)
mq.imgui.init('tributemanager', draw)
say('running; ' .. COMMAND .. ' help for the commands')

while true do
  run.refresh = false
  handle_actions()
  tick()
  -- Only an open window needs the view; a closed one costs no reads.
  run.view = run.values.showWindow and make_view() or nil
  mq.delay(TICK_MS, clicked)
end
