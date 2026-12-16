-- The Tribute Manager window, drawn each frame with MQ's ImGui names. It only draws what the main loop last saw
-- (view) and queues what the player clicked (actions); the main loop acts on the queue, so the draw function never
-- sends a command or writes a file.

local logic = require('lib.logic')

local window = {}

window.NAME = 'Tribute Manager'

local WIDTH, HEIGHT = 360, 570
local LABEL_WIDTH = 104
local BAR_HEIGHT = 16
local CLEAR_COLUMN_WIDTH = 28
local MS_PER_SECOND = 1000
local SECONDS_PER_MINUTE = 60
local DEFAULT_CHOICE = '(default)'

local GREEN = { 0.37, 0.86, 0.42, 1 }
local RED = { 1, 0.42, 0.42, 1 }
local TEAL = { 0.37, 0.83, 0.83, 1 }
local BAR = { 0.9, 0.7, 0.1, 1 }

local HELP = {
  [DEFAULT_CHOICE] = 'Uses the default mode.',
  manual = 'manual: leaves tribute alone.',
  on = 'on: keeps tribute on.',
  off = 'off: off just before the paid period ends.',
  forceoff = 'forceoff: off at once; the rest of the period is lost.',
  auto = 'auto: on in combat; otherwise off just before the period ends.',
  named = 'named: on in combat with a named NPC; otherwise off just before the period ends.',
}

function window.clock(ms)
  local seconds = math.floor(ms / MS_PER_SECOND)
  return string.format('%d:%02d', seconds // SECONDS_PER_MINUTE, seconds % SECONDS_PER_MINUTE)
end

-- A whole number with thousands grouped: 113270 -> 113,270.
function window.thousands(n)
  local text = tostring(math.floor(n))
  local sign, digits = text:match('^(-?)(%d+)$')
  if not digits then return text end
  local grouped = digits:reverse():gsub('(%d%d%d)', '%1,'):reverse()
  return sign .. grouped:gsub('^,', '')
end

local function colored(ImGui, color, text)
  ImGui.TextColored(color[1], color[2], color[3], color[4], '%s', text)
end

local function label(ImGui, text)
  ImGui.Text('%s', text)
  ImGui.SameLine(LABEL_WIDTH)
end

-- A combo of the modes; extra is a first choice before them (nil for none). Returns the picked choice or nil.
local function mode_combo(ImGui, id, current, extra)
  local picked = nil
  ImGui.SetNextItemWidth(-1)
  if ImGui.BeginCombo(id, current) then
    local choices = {}
    if extra then choices[1] = extra end
    for _, mode in ipairs(logic.MODES) do choices[#choices + 1] = mode end
    for _, choice in ipairs(choices) do
      local _, pressed = ImGui.Selectable(choice, choice == current)
      if pressed then picked = choice end
      if ImGui.IsItemHovered() then ImGui.SetTooltip('%s', HELP[choice]) end
    end
    ImGui.EndCombo()
  end
  return picked
end

local function status(ImGui, view)
  label(ImGui, 'Zone')
  ImGui.Text('%s', view.zone_long or view.zone or '-')
  if view.zone and view.zone_long then
    ImGui.SameLine()
    ImGui.TextDisabled('(%s)', view.zone)
  end

  label(ImGui, 'Tribute')
  if view.active == nil then
    ImGui.TextDisabled('unknown')
  elseif view.active then
    colored(ImGui, GREEN, 'On')
  else
    colored(ImGui, RED, 'Off')
  end

  label(ImGui, 'Favour')
  ImGui.Text('%s', window.thousands(view.favour))

  label(ImGui, 'Active cost')
  if view.cost == nil then
    ImGui.TextDisabled('unknown')
  else
    ImGui.Text('%s', window.thousands(view.cost))
    ImGui.SameLine()
    ImGui.TextDisabled('per period')
  end

  label(ImGui, 'Period left')
  if not view.active then
    if view.next_period then
      ImGui.TextDisabled('%s', window.clock(view.next_period) .. ' when turned on')
    else
      ImGui.TextDisabled('-')
    end
  elseif view.remaining == nil then
    ImGui.TextDisabled('unknown')
  else
    ImGui.PushStyleColor(ImGuiCol.PlotHistogram, BAR[1], BAR[2], BAR[3], BAR[4])
    ImGui.ProgressBar(math.min(view.remaining / view.period_ms, 1), -1, BAR_HEIGHT, window.clock(view.remaining))
    ImGui.PopStyleColor()
  end

  label(ImGui, 'Now')
  colored(ImGui, TEAL, view.mode)
  ImGui.SameLine()
  ImGui.TextDisabled(view.source == 'zone' and '(zone setting)' or '(default)')
  if view.held then
    ImGui.TextDisabled('Turned off by hand: no turning on until you zone or change a mode.')
  end
end

local function benefit_list(ImGui, title, rows)
  ImGui.TextDisabled('%s', title)
  if #rows == 0 then
    ImGui.SameLine(LABEL_WIDTH)
    ImGui.TextDisabled('none chosen')
    return
  end
  for _, row in ipairs(rows) do ImGui.BulletText('%s', row) end
end

-- The chosen benefits; the guild's only when the guild has any.
local function benefits(ImGui, view)
  benefit_list(ImGui, 'Personal', view.personal)
  if #view.guild > 0 then benefit_list(ImGui, 'Guild', view.guild) end
end

local function choices(ImGui, view, actions)
  local zone_choice = view.zone_mode or DEFAULT_CHOICE
  label(ImGui, 'This zone')
  if not view.zone then ImGui.BeginDisabled() end
  local picked = mode_combo(ImGui, '##zonemode', zone_choice, DEFAULT_CHOICE)
  if not view.zone then ImGui.EndDisabled() end
  if picked and picked ~= zone_choice then
    actions[#actions + 1] = { kind = 'zone', zone = view.zone, mode = picked ~= DEFAULT_CHOICE and picked or nil }
  end

  label(ImGui, 'Default')
  picked = mode_combo(ImGui, '##defaultmode', view.default_mode, nil)
  if picked and picked ~= view.default_mode then actions[#actions + 1] = { kind = 'default', mode = picked } end

  ImGui.TextDisabled('%s', HELP[zone_choice])
end

local function zone_table(ImGui, view, actions)
  if not ImGui.CollapsingHeader(string.format('Zone settings (%d)###zones', #view.zones)) then return end
  if #view.zones == 0 then
    ImGui.TextDisabled('No zone has its own mode.')
    return
  end
  if ImGui.BeginTable('##zonetable', 3, ImGuiTableFlags.RowBg) then
    ImGui.TableSetupColumn('Zone')
    ImGui.TableSetupColumn('Mode')
    ImGui.TableSetupColumn('', ImGuiTableColumnFlags.WidthFixed, CLEAR_COLUMN_WIDTH)
    ImGui.TableHeadersRow()
    for _, row in ipairs(view.zones) do
      ImGui.TableNextRow()
      ImGui.TableNextColumn()
      if row.zone == logic.zone_key(view.zone) then colored(ImGui, TEAL, row.zone) else ImGui.Text('%s', row.zone) end
      ImGui.TableNextColumn()
      ImGui.Text('%s', row.mode)
      ImGui.TableNextColumn()
      ImGui.PushID(row.zone)
      if ImGui.SmallButton('x') then actions[#actions + 1] = { kind = 'zone', zone = row.zone, mode = nil } end
      if ImGui.IsItemHovered() then ImGui.SetTooltip('%s uses the default again', row.zone) end
      ImGui.PopID()
    end
    ImGui.EndTable()
  end
end

local function buttons(ImGui, view, actions)
  if ImGui.Button('Reload file') then actions[#actions + 1] = { kind = 'reload' } end
  if ImGui.IsItemHovered() then ImGui.SetTooltip('%s', view.file or '') end
  ImGui.SameLine()
  if not view.active then ImGui.BeginDisabled() end
  if ImGui.Button('Turn off now') then actions[#actions + 1] = { kind = 'off_now' } end
  if not view.active then ImGui.EndDisabled() end
  if ImGui.IsItemHovered() then
    ImGui.SetTooltip('Off at once, once. The rest of the period is lost; modes stay as they are.')
  end
  ImGui.SameLine()
  if ImGui.Button('Tribute window') then actions[#actions + 1] = { kind = 'benefit_window' } end
  if ImGui.IsItemHovered() then ImGui.SetTooltip('Opens the game\'s tribute benefit window') end
end

-- Draws the window. view is nil before the main loop saw the game. Returns false when the player closed it.
function window.draw(ImGui, view, actions)
  ImGui.SetNextWindowSize(WIDTH, HEIGHT, ImGuiCond.FirstUseEver)
  local still_open, visible = ImGui.Begin(window.NAME, true)
  if visible then
    if not view then
      ImGui.TextDisabled('Waiting for the game...')
    else
      status(ImGui, view)
      ImGui.Separator()
      benefits(ImGui, view)
      ImGui.Separator()
      choices(ImGui, view, actions)
      ImGui.Separator()
      zone_table(ImGui, view, actions)
      ImGui.Separator()
      buttons(ImGui, view, actions)
    end
  end
  ImGui.End()
  return still_open ~= false
end

return window
