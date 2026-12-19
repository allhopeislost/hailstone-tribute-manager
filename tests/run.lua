-- Plain Lua 5.4 or 5.5: lua tests/run.lua from the repository's top.
local root = arg[0]:match('^(.*)/tests/run%.lua$') or '.'
package.path = root .. '/tributemanager/?.lua;' .. package.path

local logic = require('lib.logic')
local settings = require('lib.settings')

local passed, failed = 0, 0
local current = ''

local function check(cond, what)
  if cond then
    passed = passed + 1
  else
    failed = failed + 1
    print(string.format('FAIL [%s] %s', current, what or ''))
  end
end

local function eq(a, b, what)
  check(a == b, (what or '') .. ': expected ' .. tostring(b) .. ', got ' .. tostring(a))
end

local function case(name, fn)
  current = name
  local ok, err = pcall(fn)
  if not ok then
    failed = failed + 1
    print('ERROR [' .. name .. '] ' .. tostring(err))
  end
end

local PERIOD = 600000
local MARGIN = 10000

local function state(over)
  local s = { mode = 'manual', active = false, combat = false, named = false, ending = false, can_pay = true }
  for k, v in pairs(over) do s[k] = v end
  return s
end

case('modes are normalised and unknown ones refused', function()
  eq(logic.normalize_mode('AUTO'), 'auto', 'upper case')
  eq(logic.normalize_mode('forceoff'), 'forceoff', 'forceoff')
  eq(logic.normalize_mode('sometimes'), nil, 'unknown')
  eq(logic.normalize_mode(3), nil, 'not a string')
end)

case('a zone setting wins over the default', function()
  local s = settings.defaults()
  s.defaultMode = 'auto'
  s.zones.poknowledge = 'off'
  local mode, source = logic.mode_for(s, 'PoKnowledge')
  eq(mode, 'off', 'zone mode')
  eq(source, 'zone', 'zone source')
  mode, source = logic.mode_for(s, 'gunthak')
  eq(mode, 'auto', 'default mode')
  eq(source, 'default', 'default source')
  eq(logic.mode_for(s, nil), 'auto', 'no zone yet')
end)

case('the paid period counts down and repeats', function()
  eq(logic.remaining_ms(nil, 5000, PERIOD), nil, 'unknown start')
  eq(logic.remaining_ms(1000, 1000, PERIOD), PERIOD, 'just paid')
  eq(logic.remaining_ms(0, PERIOD - 1, PERIOD), 1, 'about to end')
  eq(logic.remaining_ms(0, PERIOD + 2000, PERIOD), PERIOD - 2000, 'second period')
  eq(logic.remaining_ms(5000, 1000, PERIOD), PERIOD, 'clock before start')
  check(logic.period_ending(nil, MARGIN), 'unknown end counts as ending')
  check(logic.period_ending(MARGIN, MARGIN), 'within the margin')
  check(not logic.period_ending(MARGIN + 1, MARGIN), 'outside the margin')
end)

case('manual never acts', function()
  eq(logic.decide(state({ mode = 'manual', active = true, ending = true })), nil, 'on')
  eq(logic.decide(state({ mode = 'manual', combat = true })), nil, 'off')
end)

case('on keeps tribute on when it can be paid', function()
  eq(logic.decide(state({ mode = 'on' })), 'on', 'turns on')
  eq(logic.decide(state({ mode = 'on', can_pay = false })), nil, 'no favour')
  eq(logic.decide(state({ mode = 'on', active = true })), nil, 'already on')
end)

case('off waits for the end of the period, forceoff does not', function()
  eq(logic.decide(state({ mode = 'off', active = true })), nil, 'mid period')
  eq(logic.decide(state({ mode = 'off', active = true, ending = true })), 'off', 'period ending')
  eq(logic.decide(state({ mode = 'forceoff', active = true })), 'off', 'forceoff')
  eq(logic.decide(state({ mode = 'forceoff' })), nil, 'already off')
end)

case('auto follows combat', function()
  eq(logic.decide(state({ mode = 'auto', combat = true })), 'on', 'combat starts')
  eq(logic.decide(state({ mode = 'auto', combat = true, can_pay = false })), nil, 'no favour')
  eq(logic.decide(state({ mode = 'auto', active = true, combat = true, ending = true })), nil, 'still fighting')
  eq(logic.decide(state({ mode = 'auto', active = true })), nil, 'out of combat mid period')
  eq(logic.decide(state({ mode = 'auto', active = true, ending = true })), 'off', 'out of combat, period ending')
end)

case('named needs a named NPC in the fight', function()
  eq(logic.decide(state({ mode = 'named', combat = true })), nil, 'trash')
  eq(logic.decide(state({ mode = 'named', combat = true, named = true })), 'on', 'named')
  eq(logic.decide(state({ mode = 'named', active = true, combat = true, ending = true })), 'off', 'trash, ending')
  eq(logic.decide(state({ mode = 'named', active = true, combat = true, named = true, ending = true })), nil,
    'named, ending')
end)

case('settings are cleaned', function()
  local clean, dropped = settings.clean({
    defaultMode = 'NAMED',
    periodSeconds = 1,
    offMarginSeconds = 30,
    retrySeconds = 'soon',
    zones = { PoKnowledge = 'Off', gunthak = 'never', [1] = 'on' },
  })
  eq(clean.defaultMode, 'named', 'default mode')
  eq(clean.periodSeconds, 600, 'period out of range')
  eq(clean.offMarginSeconds, 30, 'margin')
  eq(clean.retrySeconds, 60, 'retry not a number')
  eq(clean.zones.poknowledge, 'off', 'zone key lower case')
  eq(clean.zones.gunthak, nil, 'unknown zone mode')
  eq(#dropped, 2, 'dropped entries')
  eq(settings.clean({ offMarginSeconds = 0 }).offMarginSeconds, 10, 'margin of 0 falls back')
  local defaults = settings.clean('nonsense')
  eq(defaults.defaultMode, 'manual', 'not a table')
end)

case('settings file names are safe', function()
  eq(settings.file_name('Project Triune', 'Joe'), 'Project_Triune_Joe.lua', 'space')
  eq(settings.file_name('a/b:c', nil), 'a_b_c_unknown.lua', 'separators and no name')
end)

case('settings load and save through the given file functions', function()
  local stored = {}
  local files = {
    exists = function(path) return stored[path] ~= nil end,
    loadfile = function(path)
      local value = stored[path]
      if value == 'broken' then return nil, 'syntax error' end
      return function() return value end
    end,
    pickle = function(path, values) stored[path] = values end,
  }
  local values, err = settings.load(files, 'x.lua')
  eq(err, nil, 'missing file is no error')
  eq(values.defaultMode, 'manual', 'missing file gives defaults')
  values.zones.poknowledge = 'off'
  check(settings.save(files, 'x.lua', values), 'save')
  values, err = settings.load(files, 'x.lua')
  eq(err, nil, 'reads back')
  eq(values.zones.poknowledge, 'off', 'zone kept')
  stored['y.lua'] = 'broken'
  values, err = settings.load(files, 'y.lua')
  eq(err, 'syntax error', 'broken file reported')
  eq(values.defaultMode, 'manual', 'broken file gives defaults')
  files.pickle = function() error('disk full', 0) end
  local ok, why = settings.save(files, 'x.lua', values)
  check(not ok and why == 'disk full', 'failed save reported')
end)

case('the window setting is kept', function()
  eq(settings.defaults().showWindow, false, 'hidden by default')
  eq(settings.clean({ showWindow = true }).showWindow, true, 'kept')
  eq(settings.clean({ showWindow = 'yes' }).showWindow, false, 'not a boolean')
end)

-- A stand-in for MQ's ImGui: every call is a no-op unless the test gives it an answer.
local function fake_imgui(answers)
  ImGuiCond = { FirstUseEver = 4, Always = 1 }
  ImGuiCol, ImGuiStyleVar = {}, { Alpha = 1 }
  ImGuiWindowFlags = { NoTitleBar = 1, NoScrollbar = 2, NoScrollWithMouse = 4,
    NoResize = 8, NoFocusOnAppearing = 16, NoMove = 32, NoSavedSettings = 64, NoInputs = 128 }
  answers.GetIO = { width = 1280, height = 720, uiScale = 1 }
  answers.GetWindowPos = answers.GetWindowPos or function() return 0, 0 end
  answers.GetWindowSize = function() return 940, 620 end
  answers.GetScrollY = answers.GetScrollY or 0
  answers.BeginChild = answers.BeginChild ~= false
  answers.CalcTextSize = function(text) return #text * 7, 14 end
  answers.InputTextWithHint = answers.InputTextWithHint or function(_, _, text) return text, false end
  local calls = {}
  local imgui = setmetatable({}, {
    __index = function(_, name)
      return function(...)
        calls[#calls + 1] = { name = name, args = { ... } }
        local answer = answers[name]
        if type(answer) == 'function' then return answer(...) end
        return answer
      end
    end,
  })
  return imgui, calls
end

local window = require('lib.window')

local function view(over)
  local v = {
    zone = 'poknowledge', zone_long = 'Plane of Knowledge', active = true, favour = 100, cost = 75,
    remaining = 30000,
    period_ms = PERIOD, mode = 'named', source = 'zone', zone_mode = 'named', default_mode = 'manual',
    held = false, zones = { { zone = 'poknowledge', mode = 'named' } }, file = 'x.lua',
    personal = { 'Aura of Clarity (tier 2)' }, guild = {},
  }
  for k, val in pairs(over or {}) do v[k] = val end
  return v
end

case('the window clock', function()
  eq(window.clock(0), '0:00', 'zero')
  eq(window.clock(378999), '6:18', 'minutes and seconds')
end)

case('numbers are grouped by thousands', function()
  eq(window.thousands(0), '0', 'zero')
  eq(window.thousands(999), '999', 'under a thousand')
  eq(window.thousands(113270), '113,270', 'six digits')
  eq(window.thousands(1234567), '1,234,567', 'seven digits')
  eq(window.thousands(-4500), '-4,500', 'negative')
end)

case('the window shows favour and the active cost', function()
  local texts = function(v)
    local imgui, calls = fake_imgui({ Begin = function() return true, true end })
    window.draw(imgui, v, {})
    local out = {}
    for _, c in ipairs(calls) do
      if c.name == 'DrawText' then out[#out + 1] = c.args[7] end
    end
    return table.concat(out, '|')
  end
  local on = texts(view({ favour = 113270, cost = 1350 }))
  check(on:find('113,270', 1, true) and on:find('1,350', 1, true), 'values: ' .. on)
  check(not on:find('Career', 1, true), 'no career favour row')
  local unknown_cost = view()
  unknown_cost.cost = nil
  check(texts(unknown_cost):find('Cost per period|Unknown', 1, true), 'cost unknown while on')
  local off = texts(view({ active = false, cost = 139, next_period = 600000 }))
  check(off:find('Cost per period|139', 1, true), 'cost while off: ' .. off)
  check(off:find('Next period|10:00', 1, true), 'next period while off: ' .. off)
  check(texts(view({ active = false })):find('Next period|Unknown', 1, true), 'no next period known')
  check(texts(view({ unsaved = true })):find('Could not save', 1, true), 'failed save is visible')
end)

case('the window waits for the game and reports closing', function()
  local imgui = fake_imgui({ Begin = function() return false, true end })
  local actions = {}
  check(not window.draw(imgui, nil, actions), 'closed')
  eq(#actions, 0, 'no clicks')
end)

case('picking a mode in the window queues it', function()
  local imgui = fake_imgui({
    Begin = function() return true, true end,
    BeginCombo = function(id) return id == '##zonemode' end,
    Selectable = function(choice) return choice == 'In combat', choice == 'In combat' end,
  })
  local actions = {}
  check(window.draw(imgui, view(), actions), 'still open')
  eq(#actions, 1, 'one click')
  eq(actions[1].kind, 'zone', 'zone action')
  eq(actions[1].zone, 'poknowledge', 'this zone')
  eq(actions[1].mode, 'auto', 'picked mode')
end)

case('the default choice clears the zone, the buttons queue their actions', function()
  local imgui = fake_imgui({
    Begin = function() return true, true end,
    BeginCombo = function(id) return id == '##zonemode' end,
    Selectable = function(choice) return choice == 'Use default', choice == 'Use default' end,
    Button = function(text) return text == 'Turn off now' or text == '×##remove' end,
  })
  local actions = {}
  window.draw(imgui, view(), actions)
  local kinds = {}
  for _, a in ipairs(actions) do kinds[#kinds + 1] = a.kind .. ':' .. tostring(a.mode) end
  eq(table.concat(kinds, ','), 'zone:nil,off_now:nil,zone:nil', 'table clear, off now, clear')
end)

case('the window lists the chosen benefits and opens the game\'s window', function()
  local imgui, calls = fake_imgui({
    Begin = function() return true, true end,
    Button = function(text) return text == 'Tribute window' or text == 'Benefits' end,
  })
  local actions = {}
  window.draw(imgui, view({ guild = { 'Guild Haste (tier 1)' } }), actions)
  local bullets = {}
  for _, c in ipairs(calls) do
    if c.name == 'BulletText' then bullets[#bullets + 1] = c.args[2] end
  end
  eq(table.concat(bullets, '|'), 'Aura of Clarity (tier 2)|Guild Haste (tier 1)', 'personal then guild')
  eq(#actions, 1, 'one click')
  eq(actions[1].kind, 'benefit_window', 'open the benefit window')
  window.reset()
end)

case('begin and end stay paired in every state', function()
  local unknown_end, no_zone = view(), view()
  unknown_end.remaining = nil
  no_zone.zone, no_zone.zone_long, no_zone.zone_mode = nil, nil, nil
  for _, v in ipairs({ view(), view({ active = false }), unknown_end, no_zone, view({ zones = {} }),
      view({ personal = {}, guild = { 'Guild Haste (tier 1)' } }) }) do
    local imgui, calls = fake_imgui({ Begin = function() return true, true end, BeginCombo = true })
    window.draw(imgui, v, {})
    local depth = { Begin = 0, BeginDisabled = 0, BeginCombo = 0, BeginChild = 0, PushStyleColor = 0, PushID = 0,
      PushStyleVar = 0, PushClipRect = 0, PushFont = 0 }
    local closer = { End = 'Begin', EndDisabled = 'BeginDisabled', EndCombo = 'BeginCombo', EndChild = 'BeginChild',
      PopStyleColor = 'PushStyleColor', PopID = 'PushID', PopStyleVar = 'PushStyleVar',
      PopFont = 'PushFont', PopClipRect = 'PushClipRect' }
    for _, c in ipairs(calls) do
      if depth[c.name] then depth[c.name] = depth[c.name] + 1 end
      if closer[c.name] then depth[closer[c.name]] = depth[closer[c.name]] - (c.args[1] or 1) end
    end
    for name, d in pairs(depth) do eq(d, 0, name .. ' balanced') end
  end
end)

-- Script a frame through the same MQ calls that the window uses. Only the
-- second result of Selectable represents a click, even for a selected item.
local function frame(v, input)
  local actions, ids, texts = {}, {}, {}
  local imgui, calls = fake_imgui({
    Begin = function() return true, true end,
    GetScrollY = input.scroll,
    Button = function(id) return id == input.button end,
    BeginCombo = function(id) return id == input.combo end,
    Selectable = function(label, selected) return selected, label == input.pick end,
    InputTextWithHint = function(id, _, value)
      if input[id] then return input[id], input[id] ~= value end
      return value, false
    end,
  })
  local open = window.draw(imgui, v, actions)
  for _, call in ipairs(calls) do
    if call.name == 'PushID' then ids[#ids + 1] = call.args[1] end
    if call.name == 'DrawText' then texts[#texts + 1] = call.args[7] end
  end
  return actions, table.concat(ids, ','), table.concat(texts, '|'), open
end

case('rules open first, search combines with mode and reset clears filters', function()
  window.reset()
  local v = view({ zones = {
    { zone = 'guildlobby', name = 'Guild Lobby', mode = 'off' },
    { zone = 'poknowledge', name = 'Plane of Knowledge', mode = 'named' },
    { zone = 'sebilis', name = 'Old Sebilis', mode = 'named' },
  } })
  local _, ids = frame(v, {})
  eq(ids, 'poknowledge,guildlobby,sebilis', 'current rule first')
  _, ids = frame(v, { ['##search'] = 'oLd SE' })
  eq(ids, 'sebilis', 'full name ignores case')
  local actions, filtered, texts = frame(v, { combo = '##filter', pick = 'Off at renewal' })
  eq(filtered, '', 'both conditions apply')
  check(texts:find('No matching zones', 1, true), 'no matches')
  eq(#actions, 0, 'filter does not edit')
  _, ids = frame(v, { ['##search'] = 'GUILDL' })
  eq(ids, 'guildlobby', 'short name')
  _, ids = frame(v, { ['##search'] = '[' })
  eq(ids, '', 'literal pattern characters')
  _, ids = frame(v, { button = 'Clear' })
  eq(ids, 'poknowledge,guildlobby,sebilis', 'clear resets both controls')
  frame(v, { button = 'Zone  ###sort' })
  _, ids = frame(v, {})
  eq(ids, 'poknowledge,sebilis,guildlobby', 'reverse sort keeps the pin')
  frame(v, { button = 'Benefits' })
  window.reset()
  _, ids = frame(v, {})
  eq(ids, 'poknowledge,guildlobby,sebilis', 'reopening returns to all rules')
end)

case('add a short name and edit a remote rule without touching the current mode', function()
  window.reset()
  local v = view()
  frame(v, { button = '+ Add rule' })
  eq(#frame(v, { button = 'Add', ['##shortname'] = 'POKNOWLEDGE' }), 0, 'no duplicates')
  eq(#frame(v, { button = 'Add', ['##shortname'] = 'bad name' }), 0, 'short names only')
  local a = frame(v, { button = 'Add', ['##shortname'] = '  GuildLobby ', combo = '##newmode', pick = 'Force off' })
  eq(#a, 1, 'one new rule')
  eq(a[1].zone, 'guildlobby', 'normalised key')
  eq(a[1].mode, 'forceoff', 'new mode')
  eq(#v.zones, 1, 'snapshot unchanged')
  v.zones = { { zone = 'guildlobby', mode = 'forceoff' } }
  a = frame(v, { combo = '##rule', pick = 'Always on' })
  eq(a[1].zone, 'guildlobby', 'remote key')
  eq(a[1].mode, 'on', 'updated mode')
  a = frame(v, { button = '×##remove' })
  eq(a[1].zone, 'guildlobby', 'remove only the remote rule')
  eq(a[1].mode, nil, 'returns to default')
  a = frame(v, { combo = '##defaultmode', pick = 'Named only' })
  eq(a[1].kind, 'default', 'default edit')
  eq(a[1].mode, 'named', 'default mode')
  a = frame(v, { button = 'Reload file' })
  eq(a[1].kind, 'reload', 'file reload')
  local _, _, _, open = frame(v, { button = 'Done' })
  check(not open, 'Done closes')
end)

case('long lists submit only visible rows and the pinned zone', function()
  window.reset()
  local v = view()
  for i = 1, 500 do v.zones[#v.zones + 1] = { zone = 'zone' .. i, mode = 'auto' } end
  frame(v, {})
  local _, ids = frame(v, { scroll = 4000 })
  check(ids:find('poknowledge,zone101,', 1, true) == 1, 'scrolled position')
  check(not ids:find('zone111', 1, true), 'no offscreen controls')
end)

case('Mini leaves the status area click-through and keeps only the handle interactive', function()
  window.reset()
  local v = view()
  local queued = frame(v, { button = 'Mini' })
  eq(#queued, 1, 'one header action')
  eq(queued[1].kind, 'mini', 'Mini requested')
  v.mini, v.zones, v.personal, v.guild = true, nil, nil, nil
  local function draw_mini(mouse, expand)
    local current, labels, alpha, flags, actions = nil, {}, nil, {}, {}
    local imgui, calls = fake_imgui({
      Begin = function(name, _, mask) current = name; flags[name] = mask; return true end,
      GetWindowPos = function() return current == '##tributemanager-grip' and 246 or 16, 16 end,
      GetMousePos = function() return mouse, 30 end,
      InvisibleButton = function(id)
        eq(current, '##tributemanager-grip', 'only handle receives clicks')
        return expand and id == '##expand'
      end,
    })
    check(window.draw(imgui, v, actions), 'Mini stays open')
    local styles, colors, windows = 0, 0, 0
    for _, call in ipairs(calls) do
      local name, args = call.name, call.args
      if name == 'DrawText' then labels[args[7]] = true end
      if name == 'PushStyleVar' and args[1] == ImGuiStyleVar.Alpha then alpha = args[2] end
      if name == 'PushStyleVar' then styles = styles + 1 end
      if name == 'PopStyleVar' then styles = styles - (args[1] or 1) end
      if name == 'PushStyleColor' then colors = colors + 1 end
      if name == 'PopStyleColor' then colors = colors - (args[1] or 1) end
      if name == 'Begin' then windows = windows + 1 end
      if name == 'End' then windows = windows - 1 end
    end
    eq(styles, 0, 'balanced styles')
    eq(colors, 0, 'balanced colours')
    eq(windows, 0, 'balanced windows')
    eq(flags[window.NAME], nil, 'full window hidden')
    check(flags['##tributemanager-status'] & ImGuiWindowFlags.NoInputs ~= 0, 'clicks pass through')
    check(flags['##tributemanager-grip'] & ImGuiWindowFlags.NoInputs == 0, 'handle interactive')
    return labels, alpha, actions
  end
  local labels, normal, actions = draw_mini(400)
  check(labels.On and labels['0:30'] and labels['Named only'] and labels['Plane of Knowledge'], 'active snapshot')
  eq(#actions, 0, 'no changes')
  v.active, v.held, v.remaining = false, true, nil
  local faded
  labels, faded = draw_mini(100)
  check(faded < normal and faded <= 0.25, 'fade over the readout')
  check(labels.Off and labels.Paused and not labels['0:30'], 'hold replaces countdown')
  v.active, v.held = nil, false
  labels, normal, actions = draw_mini(260, true)
  check(labels.Unknown, 'unknown status')
  eq(#actions, 1, 'one action')
  eq(actions[1].kind, 'expand', 'expand restores editor')
end)

case('Mini starts below the Gamepad health bars and respects a moved handle', function()
  local moved, position
  local imgui = fake_imgui({
    FindWindowRect = function(name)
      if name == 'HUD Player' then return 20, 18, 313, 100 end
      if moved then return 550, 28, 28, 54 end
    end,
    SetNextWindowPos = function(_, y, cond)
      if cond == ImGuiCond.FirstUseEver then position = y end
    end,
    GetMousePos = function() return 0, 0 end,
    GetWindowPos = function() return 550, 28 end,
  })
  window.draw(imgui, view({ mini = true }), {})
  check(position and position > 118, 'health bars clear')
  moved, position = true, nil
  window.draw(imgui, view({ mini = true }), {})
  eq(position, nil, 'no new initial position')
end)

dofile(root .. '/tests/commands.lua')(case, check, eq, root)

print(string.format('%d passed, %d failed', passed, failed))
os.exit(failed == 0 and 0 or 1)
