-- Plain Lua 5.4 or 5.5: lua tests/run.lua from the repository's top.
local root = arg[0]:match('^(.*)/tests/run%.lua$') or '.'
package.path = root .. '/tributemanager/?.lua;' .. package.path

-- MQ's icon table: each name stands for its own glyph, so the tests can read labels.
package.preload['mq/icons'] = function()
  return setmetatable({}, { __index = function(_, name) return '<' .. name .. '>' end })
end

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

-- A stand-in for MQ's ImGui: every call is a no-op unless the test gives it an answer. Each call is recorded with
-- its arguments and first result.
local function fake_imgui(answers)
  local by_name = { __index = function(_, key) return key end }
  ImGuiCond = { FirstUseEver = 4, Always = 1 }
  ImGuiCol = setmetatable({}, by_name)
  ImGuiStyleVar = setmetatable({}, by_name)
  ImGuiWindowFlags = { NoTitleBar = 1, NoScrollbar = 2, NoScrollWithMouse = 4, NoResize = 8,
    NoFocusOnAppearing = 16, NoMove = 32, NoSavedSettings = 64, NoInputs = 128, NoCollapse = 256 }
  ImGuiTableFlags = { ScrollY = 1, BordersInnerH = 2, Sortable = 4 }
  ImGuiTableColumnFlags = { WidthStretch = 1, WidthFixed = 2, NoSort = 4, DefaultSort = 8 }
  ImGuiSortDirection = { Ascending = 1, Descending = 2 }
  local constants = { TabItemFlags = { SetSelected = 2 } }
  local defaults = {
    GetIO = { width = 1280, height = 720, uiScale = 1 },
    GetWindowPos = function() return 0, 0 end,
    GetWindowSize = function() return 940, 620 end,
    GetContentRegionAvail = function() return 600, 400 end,
    GetCursorPos = function() return 0, 0 end,
    GetMousePos = function() return 0, 0 end,
    GetScrollY = 0,
    BeginChild = true,
    BeginTable = true,
    BeginTabBar = true,
    BeginTabItem = function(label) return label:find('###rules', 1, true) ~= nil end,
    CalcTextSize = function(text) return #text * 7, 14 end,
    InputTextWithHint = function(_, _, text) return text, false end,
  }
  for name, answer in pairs(defaults) do
    if answers[name] == nil then answers[name] = answer end
  end
  local calls = {}
  local imgui = setmetatable({}, {
    __index = function(_, name)
      if constants[name] then return constants[name] end
      return function(...)
        local call = { name = name, args = { ... } }
        calls[#calls + 1] = call
        local answer = answers[name]
        if type(answer) == 'function' then
          local results = table.pack(answer(...))
          call.result = results[1]
          return table.unpack(results, 1, results.n)
        end
        call.result = answer
        return answer
      end
    end,
  })
  return imgui, calls
end

-- The name a test uses for a button: the text after '###', the '##id' part, or the label itself.
local function button_name(id)
  return id:match('###(.+)$') or id:match('(##[%w%-]+)$') or id
end

-- Every text the window shows, in order, from the text calls and the foreground DrawText.
local function shown_texts(calls)
  local out = {}
  for _, c in ipairs(calls) do
    local name, args = c.name, c.args
    if name == 'Text' or name == 'TextDisabled' or name == 'TextWrapped' or name == 'BulletText'
        or name == 'SeparatorText' then
      out[#out + 1] = args[1]
    elseif name == 'TextColored' then
      out[#out + 1] = args[2]
    elseif name == 'DrawText' then
      out[#out + 1] = args[7]
    end
  end
  return table.concat(out, '|')
end

-- Windows, children, tables, tabs and combos close in the order they opened; pushes and pops balance.
local SCOPES = { End = 'Begin', EndChild = 'BeginChild', EndTable = 'BeginTable', EndTabBar = 'BeginTabBar',
  EndTabItem = 'BeginTabItem', EndCombo = 'BeginCombo' }
local ONLY_WHEN_TRUE = { BeginTable = true, BeginTabBar = true, BeginTabItem = true, BeginCombo = true }
local COUNTS = { PopStyleColor = 'PushStyleColor', PopStyleVar = 'PushStyleVar', PopID = 'PushID',
  EndDisabled = 'BeginDisabled', PopFont = 'PushFont', PopClipRect = 'PushClipRect' }
local OPENERS = {}
for _, opener in pairs(SCOPES) do OPENERS[opener] = true end

local function balance(calls)
  local stack, depth, problems, foreground = {}, {}, {}, false
  for _, opener in pairs(COUNTS) do depth[opener] = 0 end
  for _, c in ipairs(calls) do
    local name = c.name
    if OPENERS[name] and (not ONLY_WHEN_TRUE[name] or c.result) then
      stack[#stack + 1] = name
    elseif SCOPES[name] then
      if stack[#stack] ~= SCOPES[name] then problems[#problems + 1] = name .. ' out of order' end
      stack[#stack] = nil
    elseif depth[name] then
      depth[name] = depth[name] + 1
    elseif COUNTS[name] then
      local opener = COUNTS[name]
      depth[opener] = depth[opener] - (type(c.args[1]) == 'number' and c.args[1] or 1)
      if depth[opener] < 0 then problems[#problems + 1] = name .. ' below zero' end
    elseif name == 'Foreground' then
      foreground = c.args[1] and true or false
    end
  end
  if #stack > 0 then problems[#problems + 1] = 'left open: ' .. table.concat(stack, ',') end
  for opener, d in pairs(depth) do
    if d ~= 0 then problems[#problems + 1] = opener .. ' unbalanced by ' .. d end
  end
  if foreground then problems[#problems + 1] = 'foreground drawing left on' end
  return table.concat(problems, '; ')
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
    return shown_texts(calls)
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
  local imgui, calls = fake_imgui({ Begin = function() return false, true end })
  local actions = {}
  check(not window.draw(imgui, nil, actions), 'closed')
  eq(#actions, 0, 'no clicks')
  eq(balance(calls), '', 'balanced')
  imgui, calls = fake_imgui({ Begin = function() return true, true end })
  check(window.draw(imgui, nil, actions), 'waiting window stays open')
  check(shown_texts(calls):find('Waiting for the game', 1, true), 'waiting text')
end)

case('the window uses its own title bar and close button', function()
  local title, closable
  local imgui = fake_imgui({ Begin = function(name, open, flags)
    title, closable = name, open
    check(flags & ImGuiWindowFlags.NoTitleBar == 0, 'title bar shown')
    return true, true
  end })
  window.draw(imgui, view(), {})
  check(title:find('###' .. window.NAME, 1, true), 'stable window id: ' .. tostring(title))
  eq(closable, true, 'close button')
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
    Button = function(id) return button_name(id) == 'Turn off now' or button_name(id) == '##remove' end,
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
    Button = function(id) return button_name(id) == 'Tribute window' end,
    BeginTabItem = function(label) return label == 'Benefits' end,
  })
  local actions = {}
  window.draw(imgui, view({ guild = { 'Guild Haste (tier 1)' } }), actions)
  local bullets, titles = {}, {}
  for _, c in ipairs(calls) do
    if c.name == 'BulletText' then bullets[#bullets + 1] = c.args[1] end
    if c.name == 'SeparatorText' then titles[#titles + 1] = c.args[1] end
  end
  eq(table.concat(bullets, '|'), 'Aura of Clarity (tier 2)|Guild Haste (tier 1)', 'personal then guild')
  eq(table.concat(titles, '|'), 'Personal benefits|Guild benefits', 'section titles')
  eq(#actions, 1, 'one click')
  eq(actions[1].kind, 'benefit_window', 'open the benefit window')
  eq(balance(calls), '', 'balanced on the Benefits tab')
  window.reset()
end)

case('scopes and pushes stay paired in every state', function()
  local unknown_end, no_zone = view(), view()
  unknown_end.remaining = nil
  no_zone.zone, no_zone.zone_long, no_zone.zone_mode = nil, nil, nil
  for i, v in ipairs({ view(), view({ active = false }), unknown_end, no_zone, view({ zones = {} }),
      view({ personal = {}, guild = { 'Guild Haste (tier 1)' } }), view({ held = true }), view({ unsaved = true }) }) do
    window.reset()
    local imgui, calls = fake_imgui({ Begin = function() return true, true end, BeginCombo = true })
    window.draw(imgui, v, {})
    eq(balance(calls), '', 'state ' .. i)
  end
  for _, visible in ipairs({ false, true }) do
    local imgui, calls = fake_imgui({ Begin = function() return true, true end, BeginChild = visible,
      BeginTable = visible, BeginTabBar = visible })
    window.draw(imgui, view(), {})
    eq(balance(calls), '', 'children and tables shown: ' .. tostring(visible))
  end
end)

case('reset selects the Zone rules tab for one frame', function()
  window.reset()
  local function flags_of_rules_tab()
    local flags
    local imgui = fake_imgui({ Begin = function() return true, true end, BeginTabItem = function(label, f)
      if label:find('###rules', 1, true) then flags = f end
      return false
    end })
    window.draw(imgui, view(), {})
    return flags
  end
  eq(flags_of_rules_tab(), 2, 'selected after reset')
  eq(flags_of_rules_tab(), 0, 'left to the player afterwards')
end)

-- Script a frame through the same MQ calls that the window uses. Only the
-- second result of Selectable represents a click, even for a selected item.
local function sort_specs(direction)
  return {
    SpecsCount = 1, SpecsDirty = true,
    Specs = function() return { ColumnIndex = 0, SortDirection = direction } end,
  }
end

local function frame(v, input)
  local actions, ids = {}, {}
  local imgui, calls = fake_imgui({
    Begin = function() return true, true end,
    GetScrollY = input.scroll,
    Button = function(id) return button_name(id) == input.button end,
    BeginCombo = function(id) return id == input.combo end,
    Selectable = function(label, selected) return selected, label == input.pick end,
    InputTextWithHint = function(id, _, value)
      if input[id] then return input[id], input[id] ~= value end
      return value, false
    end,
    BeginTabItem = function(label) return (label:match('###(.+)$') or label) == (input.tab or 'rules') end,
    TableGetSortSpecs = input.sort and function() return sort_specs(input.sort) end,
  })
  local open = window.draw(imgui, v, actions)
  for _, call in ipairs(calls) do
    if call.name == 'PushID' then ids[#ids + 1] = call.args[1] end
  end
  return actions, table.concat(ids, ','), shown_texts(calls), open, calls
end

case('rules open first, search combines with mode and reset clears filters', function()
  window.reset()
  local v = view({ zones = {
    { zone = 'guildlobby', name = 'Guild Lobby', mode = 'off' },
    { zone = 'poknowledge', name = 'Plane of Knowledge', mode = 'named' },
    { zone = 'sebilis', name = 'Old Sebilis', mode = 'named' },
  } })
  local _, ids, texts = frame(v, {})
  eq(ids, 'poknowledge,guildlobby,sebilis', 'current rule first')
  check(texts:find('Plane of Knowledge', 1, true), 'pinned row shows the full name')
  _, ids = frame(v, { ['##search'] = 'oLd SE' })
  eq(ids, 'sebilis', 'full name ignores case')
  local actions, filtered
  actions, filtered, texts = frame(v, { combo = '##filter', pick = 'Off at renewal' })
  eq(filtered, '', 'both conditions apply')
  check(texts:find('No matching zones', 1, true), 'no matches')
  eq(#actions, 0, 'filter does not edit')
  _, ids = frame(v, { ['##search'] = 'GUILDL' })
  eq(ids, 'guildlobby', 'short name')
  _, ids = frame(v, { ['##search'] = '[' })
  eq(ids, '', 'literal pattern characters')
  _, ids = frame(v, { button = 'Clear' })
  eq(ids, 'poknowledge,guildlobby,sebilis', 'clear resets both controls')
  frame(v, { sort = ImGuiSortDirection.Descending })
  _, ids = frame(v, {})
  eq(ids, 'poknowledge,sebilis,guildlobby', 'reverse sort keeps the pin')
  frame(v, { tab = 'Benefits' })
  window.reset()
  _, ids = frame(v, { ['##search'] = 'zzz' })
  eq(ids, '', 'search applies after reopening')
  window.reset()
  _, ids = frame(v, {})
  eq(ids, 'poknowledge,sebilis,guildlobby', 'reopening clears filters; the table keeps its sort')
  _, ids = frame(v, { sort = ImGuiSortDirection.Ascending })
  eq(ids, 'poknowledge,guildlobby,sebilis', 'ascending again')
end)

case('the zone table freezes the header and the current zone', function()
  window.reset()
  local function freeze(v)
    local _, _, _, _, calls = frame(v, {})
    for _, c in ipairs(calls) do
      if c.name == 'TableSetupScrollFreeze' then return c.args[2] end
    end
  end
  eq(freeze(view()), 2, 'header and current zone')
  eq(freeze(view({ zones = { { zone = 'guildlobby', mode = 'off' } } })), 1, 'header only')
end)

case('the sort is read after the table layout is declared and before the header row', function()
  window.reset()
  local _, _, _, _, calls = frame(view(), {})
  local order = {}
  for _, c in ipairs(calls) do
    if c.name == 'TableSetupColumn' or c.name == 'TableSetupScrollFreeze' or c.name == 'TableGetSortSpecs'
        or c.name == 'TableHeadersRow' then
      if order[#order] ~= c.name then order[#order + 1] = c.name end
    end
  end
  eq(table.concat(order, ','), 'TableSetupColumn,TableSetupScrollFreeze,TableGetSortSpecs,TableHeadersRow', 'order')
end)

case('add a short name and edit a remote rule without touching the current mode', function()
  window.reset()
  local v = view()
  frame(v, { button = 'Add rule' })
  local _, _, texts = frame(v, {})
  check(texts:find('Use a short name such as poknowledge.', 1, true), 'hint while empty')
  local a
  a, _, texts = frame(v, { button = 'Add', ['##shortname'] = 'POKNOWLEDGE' })
  eq(#a, 0, 'no duplicates')
  check(texts:find('A rule already exists', 1, true), 'duplicate explained')
  eq(#frame(v, { button = 'Add', ['##shortname'] = 'bad name' }), 0, 'short names only')
  a = frame(v, { button = 'Add', ['##shortname'] = '  GuildLobby ', combo = '##newmode', pick = 'Force off' })
  eq(#a, 1, 'one new rule')
  eq(a[1].zone, 'guildlobby', 'normalised key')
  eq(a[1].mode, 'forceoff', 'new mode')
  eq(#v.zones, 1, 'snapshot unchanged')
  v.zones = { { zone = 'guildlobby', mode = 'forceoff' } }
  a = frame(v, { combo = '##rule', pick = 'Always on' })
  eq(a[1].zone, 'guildlobby', 'remote key')
  eq(a[1].mode, 'on', 'updated mode')
  a = frame(v, { button = '##remove' })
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

local function long_view(count)
  local v = view()
  for i = 1, count do v.zones[#v.zones + 1] = { zone = 'zone' .. i, mode = 'auto' } end
  return v
end

case('long lists submit only visible rows and the pinned zone', function()
  window.reset()
  local v = long_view(500)
  frame(v, {})
  local _, ids, _, _, calls = frame(v, { scroll = 4000 })
  check(ids:find('poknowledge,zone1', 1, true) == 1, 'pinned first, then the scrolled rows: ' .. ids)
  local rows = select(2, ids:gsub(',', ''))
  check(rows > 5 and rows < 30, 'only a screenful of rows: ' .. rows)
  check(ids:find('zone140', 1, true) and not ids:find('zone100,', 1, true) and not ids:find('zone200', 1, true),
    'scrolled position: ' .. ids)
  local spacers = 0
  for _, c in ipairs(calls) do
    if c.name == 'Dummy' and c.args[2] > 0 then spacers = spacers + 1 end
  end
  eq(spacers, 2, 'spacer rows above and below')
  eq(balance(calls), '', 'balanced')
end)

case('a forgotten reveal does not scroll the list', function()
  local function scrolls_to_new_rule(forget)
    window.reset()
    local v = long_view(400)
    frame(v, {})
    frame(v, { button = 'Add rule' })
    local a = frame(v, { button = 'Add', ['##shortname'] = 'newzone' })
    eq(#a, 1, 'add queued')
    if forget then window.forget_reveal() end
    table.insert(v.zones, 300, { zone = 'newzone', mode = 'manual' })
    v.zones = { table.unpack(v.zones) }
    local _, _, _, _, calls = frame(v, {})
    for _, c in ipairs(calls) do
      if c.name == 'SetScrollY' and c.args[1] > 0 then return true end
    end
    return false
  end
  check(scrolls_to_new_rule(false), 'a queued add scrolls to its row')
  check(not scrolls_to_new_rule(true), 'a dropped add does not')
end)

case('Mini draws its readout on top, click-through, and keeps only the handle interactive', function()
  window.reset()
  local v = view()
  local queued = frame(v, { button = 'Mini' })
  eq(#queued, 1, 'one action')
  eq(queued[1].kind, 'mini', 'Mini requested')
  v.mini, v.zones, v.personal, v.guild = true, nil, nil, nil
  local function draw_mini(mouse, expand)
    local current, windows, actions = nil, {}, {}
    local imgui, calls = fake_imgui({
      Begin = function(name, _, mask)
        current = name
        windows[#windows + 1] = { name = name, flags = mask }
        return true
      end,
      GetWindowPos = function() return 400, 16 end,
      GetMousePos = function() return mouse, 30 end,
      Button = function(id)
        eq(current, '##tributemanager-grip', 'only the handle receives clicks')
        return expand and button_name(id) == '##expand'
      end,
    })
    check(window.draw(imgui, v, actions), 'Mini stays open')
    eq(balance(calls), '', 'balanced')
    eq(#windows, 1, 'one window: the handle')
    eq(windows[1].name, '##tributemanager-grip', 'handle window')
    check(windows[1].flags & ImGuiWindowFlags.NoInputs == 0, 'handle interactive')
    local foreground, alpha, outside = false, nil, 0
    for _, c in ipairs(calls) do
      if c.name == 'Foreground' then foreground = c.args[1] end
      if c.name:find('^Draw') then
        if not foreground then outside = outside + 1 end
        if c.name == 'DrawRectFilled' and not alpha then alpha = c.args[8] end
      end
    end
    eq(outside, 0, 'readout drawn only on the foreground list')
    return shown_texts(calls), alpha, actions
  end
  local texts, normal, actions = draw_mini(500)
  check(texts:find('On', 1, true) and texts:find('0:30', 1, true) and texts:find('Named only', 1, true)
    and texts:find('Plane of Knowledge', 1, true), 'active snapshot: ' .. texts)
  eq(#actions, 0, 'no changes')
  v.active, v.held, v.remaining = false, true, nil
  local faded
  texts, faded = draw_mini(200)
  check(faded < normal and faded <= 0.25, 'fade over the readout')
  check(texts:find('Off', 1, true) and texts:find('Paused', 1, true) and not texts:find('0:30', 1, true),
    'hold replaces countdown')
  v.active, v.held = nil, false
  texts, normal, actions = draw_mini(410, true)
  check(texts:find('Unknown', 1, true), 'unknown status')
  check(normal > 0.5, 'no fade over the handle')
  eq(#actions, 1, 'one action')
  eq(actions[1].kind, 'expand', 'expand restores editor')
  v.active, v.remaining = true, nil
  texts = draw_mini(500)
  check(texts:find('-:--', 1, true), 'missing timer in plain ASCII')
end)

case('Mini text is measured and drawn in the same font', function()
  local imgui, calls = fake_imgui({ Begin = function() return true end, GetWindowPos = function() return 400, 16 end })
  window.draw(imgui, view({ mini = true }), {})
  for _, c in ipairs(calls) do
    if c.name == 'DrawText' then eq(c.args[8], nil, 'drawn at the measured size: ' .. c.args[7]) end
    check(c.name ~= 'PushFont', 'no font switch')
  end
end)

case('Mini starts at a neutral place and keeps a moved handle on screen', function()
  local found, positions = nil, {}
  local asked = {}
  local imgui = fake_imgui({
    FindWindowRect = function(name)
      asked[#asked + 1] = name
      return found and found[1], found and found[2]
    end,
    SetNextWindowPos = function(x, y, cond) positions[#positions + 1] = { x = x, y = y, cond = cond } end,
    Begin = function() return true end,
    GetWindowPos = function() return 550, 28 end,
  })
  window.draw(imgui, view({ mini = true }), {})
  eq(table.concat(asked, ','), '##tributemanager-grip', 'no pack window is looked up')
  eq(#positions, 1, 'one initial position')
  eq(positions[1].cond, ImGuiCond.FirstUseEver, 'only on first use')
  check(positions[1].x > 0 and positions[1].x < 1280 and positions[1].y >= 0, 'on screen')
  found, positions = { 550, 28 }, {}
  window.draw(imgui, view({ mini = true }), {})
  eq(#positions, 0, 'a moved handle stays put')
  found, positions = { 5000, -40 }, {}
  window.draw(imgui, view({ mini = true }), {})
  eq(#positions, 1, 'off-screen handle moved back')
  check(positions[1].x <= 1280 and positions[1].y == 0 and positions[1].cond == ImGuiCond.Always, 'clamped')
end)

dofile(root .. '/tests/commands.lua')(case, check, eq, root)

print(string.format('%d passed, %d failed', passed, failed))
os.exit(failed == 0 and 0 or 1)
