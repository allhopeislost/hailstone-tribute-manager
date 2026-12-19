-- Run the script's actual bind and loop in a private environment. Each step resumes
-- the loop through its next mq.delay and then paints a frame.
local settings = require('lib.settings')

local function start(root)
  local host = { character = 'First', chat = {}, saved = {}, active = false, toggles = 0 }
  local me = setmetatable({
    Name = function() return host.character end,
    CurrentFavor = function() return 123 end,
    TributeActive = function() return host.active end,
    CombatState = function() return 'RESTING' end,
  }, { __call = function() return host.character end })
  local mq = {
    configDir = 'config',
    TLO = {
      EverQuest = { GameState = function() return 'INGAME' end, Server = function() return 'Test' end },
      Me = me,
      Zone = { ShortName = function() return 'PoKnowledge' end, Name = function() return 'Plane of Knowledge' end },
    },
    gettime = function() return 0 end,
    delay = coroutine.yield,
    cmd = function(line)
      assert(line == '/notify TributeBenefitWnd TBWP_ActivateButton leftmouseup')
      host.toggles = host.toggles + 1
      host.active = not host.active
    end,
    bind = function(name, fn) if name == '/tribman' then host.command = fn end end,
    imgui = { init = function(_, fn) host.draw = fn end },
    pickle = function(path, values) host.saved[path] = settings.clean(values) end,
  }
  local window = setmetatable({}, { __index = require('lib.window') })
  function window.draw(_, view, actions)
    host.view = view
    if host.click then actions[#actions + 1] = host.click end
    for _, click in ipairs(host.clicks or {}) do actions[#actions + 1] = click end
    return not host.close
  end
  function window.forget_reveal() host.forgotten = (host.forgotten or 0) + 1 end
  local modules = {
    mq = mq, ImGui = {}, ['lib.window'] = window,
    lfs = { attributes = function(path) return host.saved[path] and 'file' end },
  }
  local env = setmetatable({
    require = function(name) return modules[name] or require(name) end,
    loadfile = function(path) return function() return host.saved[path] end end,
    print = function(text) host.chat[#host.chat + 1] = text end,
  }, { __index = _G })
  local tick = coroutine.wrap(assert(loadfile(root .. '/tributemanager/init.lua', 't', env)))
  function host.step(click)
    tick()
    host.view, host.click = nil, click
    host.draw()
    return host.view
  end
  host.step()
  return host
end

return function(case, check, eq, root)
  case('/tribman opens, ui toggles, show prints status', function()
    local host = start(root)
    eq(host.view, nil, 'starts closed')
    host.command()
    check(host.step(), 'bare command opens the window')
    host.command()
    check(host.step(), 'a second bare command keeps it open')
    host.command('ui')
    eq(host.step(), nil, 'ui hides the window')
    host.chat = {}
    host.command('show')
    check(table.concat(host.chat):find('123', 1, true), 'show reports current favour')
    eq(host.step(), nil, 'show leaves the window closed')
    host.command('ui')
    check(host.step(), 'ui reopens the window')
    host.close = true
    local file = host.step().file
    eq(host.step(), nil, 'Done closes the window')
    eq(host.saved[file].showWindow, false, 'close persists')
  end)

  case('Mini follows zone edits and expands without touching tribute', function()
    local host = start(root)
    host.command()
    host.command('zone', 'off', 'guildlobby')
    local file = host.step({ kind = 'mini' }).file
    local mini = host.step()
    eq(mini.mini, true, 'header switches to Mini')
    check(host.saved[file].showWindow and host.saved[file].mini, 'Mini stays visible in saved settings')
    check(mini.zones == nil and mini.personal == nil and mini.guild == nil, 'no editor lists')
    eq(mini.mode, 'manual', 'default mode')
    host.command('zone', 'auto')
    eq(host.step({ kind = 'expand' }).mode, 'auto', 'Mini follows the active rule')
    local full = host.step()
    eq(full.mini, false, 'expanded')
    eq(full.file, file, 'same character')
    eq(#full.zones, 2, 'editor list restored')
    eq(host.saved[file].mini, false, 'expansion saved')
    eq(host.saved[file].zones.poknowledge, 'auto', 'current rule intact')
    eq(host.saved[file].zones.guildlobby, 'off', 'other rule intact')
    eq(host.toggles, 0, 'switching views sends no tribute commands')
  end)

  case('Mini is per character and /tribman brings back the editor', function()
    local host = start(root)
    host.command()
    host.step({ kind = 'mini' })
    host.step()
    host.saved['config/' .. settings.file_name('Test', 'Second')] = { showWindow = true }
    host.character = 'Second'
    eq(host.step().mini, false, 'old settings open the full manager')
    host.character = 'First'
    eq(host.step().mini, true, 'first character resumes Mini')
    host.command()
    eq(host.step({ kind = 'mini' }).mini, false, 'bare command expands Mini')
    eq(host.step().mini, true, 'back in Mini')
    host.command('ui')
    eq(host.step(), nil, 'ui hides Mini')
  end)

  case('chat and queued window edits share per-character rules', function()
    local host = start(root)
    host.command('ui')
    host.command('zone', 'off', 'GuildLobby')
    host.command('zone', 'auto')
    local view = host.step({ kind = 'zone', zone = 'GuildLobby', mode = 'forceoff' })
    eq(view.zone_mode, 'auto', 'current zone set in chat')
    eq(#view.zones, 2, 'both rules visible')
    eq(host.saved[view.file].zoneNames.poknowledge, 'Plane of Knowledge', 'server name saved with current rule')
    eq(host.saved[view.file].zoneNames.guildlobby, nil, 'no borrowed zone name')
    eq(host.saved[view.file].zones.guildlobby, 'off', 'draw queues the edit')
    host.step({ kind = 'zone', zone = 'poknowledge' })
    eq(host.saved[view.file].zones.guildlobby, 'forceoff', 'loop saves the edited rule')
    eq(host.step().source, 'default', 'clearing this zone restores the default')
    eq(host.saved[view.file].zoneNames.poknowledge, nil, 'clearing a rule forgets its label')
    local rows = host.view.zones
    eq(host.step().zones, rows, 'stable ticks reuse the list')

    host.character = 'Second'
    eq(host.step(), nil, 'other character starts closed')
    host.command('ui')
    eq(#host.step().zones, 0, 'other character has no overrides')
    host.character = 'First'
    view = host.step()
    eq(#view.zones, 1, 'saved window and rules restored')
    eq(view.zones[1].mode, 'forceoff', 'remote edit survived switching characters')
    host.command('zone', 'clear', 'guildlobby')
    eq(#host.step().zones, 0, 'chat clear refreshes the list')
  end)

  case('a queued edit cannot follow the player to another character', function()
    local host = start(root)
    host.command('ui')
    host.step({ kind = 'zone', zone = 'guildlobby', mode = 'off' })
    host.character = 'Second'
    host.step()
    host.command('ui')
    eq(#host.step().zones, 0, 'previous character click discarded')
  end)

  case('clicks past the queue limit are dropped and the window stops waiting to reveal a rule', function()
    local host = start(root)
    host.command('ui')
    local limit = 16
    host.clicks = {}
    for i = 1, limit - 1 do host.clicks[i] = { kind = 'zone', zone = 'zone' .. i, mode = 'on' } end
    host.step()
    eq(host.forgotten, nil, 'a full queue keeps everything')
    host.clicks = {}
    for i = 1, limit do host.clicks[i] = { kind = 'zone', zone = 'early' .. i, mode = 'on' } end
    host.clicks[limit + 1] = { kind = 'zone', zone = 'late', mode = 'on' }
    host.step()
    eq(host.forgotten, 1, 'the dropped add cannot leave a reveal armed')
    host.clicks = nil
    local view = host.step()
    eq(#view.zones, 2 * limit - 1, 'only the queued rules were saved')
    for _, row in ipairs(view.zones) do check(row.zone ~= 'late', 'dropped rule not saved') end
  end)

  case('editing a different zone keeps the manual hold', function()
    local host = start(root)
    host.active = true
    host.command('ui')
    host.command('zone', 'on')
    host.step({ kind = 'off_now' })
    local view = host.step({ kind = 'zone', zone = 'guildlobby', mode = 'off' })
    check(view.held and not host.active, 'turned off by hand')
    view = host.step()
    eq(#view.zones, 2, 'other rule saved')
    check(view.held and not host.active, 'remote edit did not spend favour')
    host.command('auto')
    check(host.step().held and not host.active, 'default change cannot lift a held override')
    host.command('zone', 'manual')
    check(not host.step().held, 'changing the current rule releases the hold')
  end)
end
