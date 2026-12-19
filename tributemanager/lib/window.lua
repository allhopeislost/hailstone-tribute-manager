-- Only presentation state lives here. The loop
-- supplies a snapshot and handles each queued action outside the draw callback.
local logic = require('lib.logic')
local window = { NAME = 'Tribute Manager' }

local function rgb(n)
  return { (n >> 16) / 255, (n >> 8 & 255) / 255, (n & 255) / 255, 1 }
end

-- Match the Modern managers without depending on a particular UI pack.
local shell, title, side = rgb(0x161c25), rgb(0x232e3d), rgb(0x1a222d)
local inset, control, border = rgb(0x111822), rgb(0x202a37), rgb(0x334153)
local edge, line, selected = rgb(0x495b71), rgb(0x273341), rgb(0x233d53)
local text, muted, accent = rgb(0xebf0f7), rgb(0xa7b6c7), rgb(0x9ad4f5)
local hover, green, red = rgb(0x2a4054), rgb(0x78dfbd), rgb(0xffafa4)
local gold, lilac, clear = rgb(0xffd08a), rgb(0xcbb3ff), { 0, 0, 0, 0 }
local danger, danger_edge = rgb(0x36272f), rgb(0x64434a)
local colors = {
  Text = text, TextDisabled = muted, Border = border, WindowBg = shell, ChildBg = clear, PopupBg = side,
  FrameBg = inset, FrameBgHovered = control, FrameBgActive = control, Button = control, ButtonHovered = hover,
  ButtonActive = selected, Header = selected, HeaderHovered = hover, HeaderActive = selected, CheckMark = accent,
  ScrollbarBg = inset, ScrollbarGrab = edge, ScrollbarGrabHovered = muted, ScrollbarGrabActive = accent,
  ResizeGrip = border, ResizeGripHovered = muted, ResizeGripActive = accent,
}

local modes = {
  manual = { 'Manual', muted, 'You control tribute yourself.' },
  on = { 'Always on', green, 'Keeps personal tribute on.' },
  off = { 'Off at renewal', gold, 'Turns off before the next charge.' },
  forceoff = { 'Force off', red, 'Turns off now. Unused time is lost.' },
  auto = { 'In combat', accent, 'Turns on when you fight.', 'Off before the next charge after combat.' },
  named = { 'Named only', lilac, 'Turns on when you fight a named NPC.', 'Off before the next charge after the fight.' },
  inherit = { 'Use default', muted, 'Remove this rule and follow the default.' },
  all = { 'All modes', text },
}

function window.clock(ms)
  local seconds = math.floor(ms / 1000)
  return string.format('%d:%02d', seconds // 60, seconds % 60)
end

function window.thousands(n)
  local value = tostring(math.floor(n))
  local sign, digits = value:match('^(-?)(%d+)$')
  if not digits then return value end
  local grouped = digits:reverse():gsub('(%d%d%d)', '%1,'):reverse()
  return sign .. grouped:gsub('^,', '')
end

local page, query, filter, adding, draft, draft_mode, focus, reverse
local matches, cached_rows, pinned, scroll_top, summary = {}, nil, nil, true
local reveal, reveal_index, draft_key, duplicate, focus_draft
local previous, labels = {}, {}

function window.reset()
  page, query, filter, adding, focus, reverse = 'rules', '', 'all', false, true, false
  cached_rows, scroll_top, reveal, reveal_index = nil, true, nil, nil
end
window.reset()

-- The loop replaces the rule list only when its contents or the current zone
-- change. Search is literal so punctuation in a zone name is safe.
local function filtered(view)
  if cached_rows == view.zones then return end
  cached_rows = view.zones
  local needle, current = query:lower(), logic.zone_key(view.zone)
  pinned, duplicate = nil, false
  local n = 0
  for i = 1, #cached_rows do
    local row = cached_rows[reverse and #cached_rows - i + 1 or i]
    if adding and row.zone == draft_key then duplicate = true end
    if (filter == 'all' or row.mode == filter) and (row.zone:find(needle, 1, true)
        or (row.name and (row.sort_name or row.name:lower()):find(needle, 1, true))) then
      if row.zone == current then
        pinned = row
      else
        n = n + 1
        matches[n] = row
        if row.zone == reveal then reveal_index = n end
      end
      if row.zone == reveal then reveal = nil end
    end
  end
  for i = #matches, n + 1, -1 do matches[i] = nil end
  local total = #cached_rows
  local shown = n + (pinned and 1 or 0)
  labels.count = tostring(total)
  summary = (total == shown and labels.count or (shown .. ' of ' .. labels.count))
    .. (total == 1 and ' zone rule' or ' zone rules') .. '  ·  Changes save automatically'
end

local function clear_search()
  query, filter, cached_rows, scroll_top = '', 'all', nil, true
end

-- Coordinates below are in logical pixels relative to the window.
local I, s, left, top
local function at(x, y) I.SetCursorScreenPos(left + x*s, top + y*s) end

local function rect(x, y, w, h, c, round)
  I.DrawRectFilled(left+x*s, top+y*s, left+(x+w)*s, top+(y+h)*s, c[1], c[2], c[3], 1, (round or 0)*s)
end

local function stroke(x, y, x2, y2, c)
  I.DrawLine(left+x*s, top+y*s, left+x2*s, top+y2*s, c[1], c[2], c[3], 1, 1.3*s)
end

local function label(x, y, value, c, size, width)
  c = c or text
  local px, py = left+x*s, top+y*s
  if width then I.PushClipRect(px, py, px + width*s, py + 23*s, true) end
  I.DrawText(px, py, c[1], c[2], c[3], 1, value, (size or 14)*s)
  if width then I.PopClipRect() end
end

local function right(x, y, value, c)
  label(x - I.CalcTextSize(value)/s, y, value, c)
end

local function tip(value)
  if value and I.IsItemHovered() then I.SetTooltip('%s', value) end
end

local function button(id, x, y, w, h, ink, bg)
  at(x, y)
  if ink then I.PushStyleColor(ImGuiCol.Text, ink) end
  if bg then
    I.PushStyleColor(ImGuiCol.Button, bg)
    I.PushStyleColor(ImGuiCol.Border, clear)
  end
  local pressed = I.Button(id, w*s, h*s)
  if bg then I.PopStyleColor(2) end
  if ink then I.PopStyleColor() end
  return pressed
end

local function option(key, current)
  local info = modes[key]
  I.PushStyleColor(ImGuiCol.Text, info[2])
  local _, pressed = I.Selectable(info[1], key == current)
  I.PopStyleColor()
  tip(info[3])
  if pressed and key ~= current then return key end
end

local function combo(id, current, extra, x, y, w, preview)
  at(x, y)
  I.SetNextItemWidth(w*s)
  I.PushStyleColor(ImGuiCol.Text, modes[current][2])
  I.PushStyleVar(ImGuiStyleVar.WindowPadding, 8*s, 6*s)
  local open = I.BeginCombo(id, preview or modes[current][1])
  I.PopStyleVar()
  I.PopStyleColor()
  if not open then
    tip(modes[current][3])
    return
  end
  local choice
  if extra then choice = option(extra, current) end
  for _, key in ipairs(logic.MODES) do choice = option(key, current) or choice end
  I.EndCombo()
  return choice
end

local function zone_action(actions, zone, mode)
  if mode == 'inherit' then mode = nil end
  actions[#actions + 1] = { kind = 'zone', zone = zone, mode = mode }
end

local function tab(id, active, x, w)
  local pressed = button(id, x, 55, w, 36, active and accent or muted, active and selected or clear)
  if active then rect(x, 89, w, 2, accent) end
  return pressed
end

local function toolbar(view, w)
  rect(16, 90, w-32, 1, border)
  if tab('##rulesTab', page == 'rules', 16, 140) then page = 'rules' end
  local ink = page == 'rules' and accent or muted
  for y = 68, 78, 5 do
    rect(27, y, 2, 1.5, ink)
    rect(31, y, 10, 1.5, ink)
  end
  label(49, 66, 'Zone rules', ink)
  rect(119, 63, 30, 20, hover, 4)
  label(134-I.CalcTextSize(labels.count)/s/2, 66, labels.count, accent, 13)
  if tab('Benefits', page == 'benefits', 160, 90) then page, adding = 'benefits', false end
  if page ~= 'rules' then return end
  if button('+ Add rule', w-118, 55, 102, 29, accent, clear) then
    adding, draft, draft_mode, draft_key, duplicate = not adding, '', view.default_mode, nil, false
    focus_draft = adding
  end
  at(16, 104)
  I.SetNextItemWidth((w-237)*s)
  local value, changed = I.InputTextWithHint('##search', '      Search zones or short names', query)
  if query == '' and not I.IsItemActive() then
    I.DrawCircle(left+31*s, top+115*s, 5*s, table.unpack(muted))
    stroke(35, 119, 39, 123, muted)
  end
  if changed then query, cached_rows, scroll_top = value, nil, true end
  local picked = combo('##filter', filter, 'all', w-212, 104, 144)
  if picked then filter, cached_rows, scroll_top = picked, nil, true end
  I.BeginDisabled(query == '' and filter == 'all')
  if button('Clear', w-63, 104, 47, 27, muted, clear) then clear_search() end
  I.EndDisabled()
end

local function add_rule(view, actions, w)
  local y = 146
  at(16, y)
  if focus_draft then I.SetKeyboardFocusHere(); focus_draft = false end
  I.SetNextItemWidth((w-310)*s)
  local value, changed = I.InputTextWithHint('##shortname', 'Zone short name', draft)
  if changed then
    draft, cached_rows = value, nil
    draft_key = logic.zone_key(draft:match('^%s*([%w_%-]+)%s*$'))
    filtered(view)
  end
  draft_mode = combo('##newmode', draft_mode, nil, w-285, y, 134) or draft_mode
  local key = draft_key
  I.BeginDisabled(not key or duplicate)
  if button('Add', w-143, y, 54, 27, accent) and key and not duplicate then
    zone_action(actions, key, draft_mode)
    adding, reveal = false, key
    clear_search()
  end
  I.EndDisabled()
  if button('Cancel', w-82, y, 66, 27) then adding = false end
  if duplicate then label(17, y+32, 'A rule already exists. Edit its mode in the list.', gold, 13)
  elseif not key then label(17, y+32, 'Use a short name such as poknowledge.', muted, 13) end
end

local function pin(x, y, c)
  local px, py = left+x*s, top+y*s
  I.DrawCircle(px, py, 5*s, c[1], c[2], c[3], 1, 1.4*s)
  I.DrawCircleFilled(px, py, 1.6*s, table.unpack(c))
  stroke(x-4, y+3, x, y+9, c)
  stroke(x+4, y+3, x, y+9, c)
end

local function rule_row(view, actions, row, y, w, short, mode)
  local here = row == pinned
  local name = row.name or (here and view.zone_long)
  if here then
    rect(16, y, w-32, 40, selected)
    rect(16, y, 3, 40, accent)
    pin(33, y+18, accent)
    local here_x = math.min(short-46, 58 + I.CalcTextSize(name or row.zone)/s)
    label(here_x, y+13, 'Here', accent, 13)
  end
  rect(16, y+39, w-32, 1, line)
  local x = here and 48 or 30
  label(x, y+13, name or row.zone, here and accent or text, 14, short-x-(here and 50 or 6))
  label(short, y+13, name and row.zone or '—', muted, 14, mode-short-5)
  if I.IsWindowHovered() and I.IsMouseHoveringRect(left+16*s, top+y*s, left+mode*s, top+(y+40)*s) then
    if name then I.SetTooltip('%s (%s)', name, row.zone)
    else I.SetTooltip('%s is a short name. Visit this zone to see its full name.', row.zone) end
  end
  I.PushID(row.zone)
  local picked = combo('##rule', row.mode, nil, mode, y+6, 139)
  if picked then zone_action(actions, row.zone, picked) end
  if button('×##remove', w-66, y+6, 27, 27, muted, clear) then zone_action(actions, row.zone) end
  if I.IsItemHovered() then I.SetTooltip('Remove %s and use the default mode', row.zone) end
  I.PopID()
end

local function empty_rules(y, w)
  label(30, y+23, 'No zone rules yet', text, 16)
  label(30, y+50, 'Choose a mode for this zone or add a rule by short name.', muted, 13)
  rect(30, y+84, w-60, 1, border)
  for i, key in ipairs(logic.MODES) do
    local info = modes[key]
    local row_y = y+104 + (i-1)*28
    label(30, row_y, info[1], info[2])
    label(157, row_y, info[3], muted, 13)
  end
end

local function zone_table(view, actions, w, bottom)
  filtered(view)
  local y = adding and 204 or 145
  local short, mode = math.floor((w-196)*0.60), w-211
  rect(16, y, w-32, 31, control, 3)
  if button('Zone  ###sort', 16, y, 64, 31, muted, clear) then
    reverse, cached_rows, scroll_top = not reverse, nil, true
  end
  local dy = reverse and 5 or -5
  stroke(71, y+16-dy, 71, y+16+dy, accent)
  stroke(67, y+16, 71, y+16+dy, accent)
  stroke(75, y+16, 71, y+16+dy, accent)
  tip('Reverse alphabetical order. Your current zone stays first.')
  label(short, y+8, 'Short name', muted)
  label(mode+8, y+8, 'Mode', muted)
  y = y + 31
  if pinned then
    rule_row(view, actions, pinned, y, w, short, mode)
    y = y + 40
  end
  local h, step = bottom-y-8, 40
  at(16, y)
  if I.BeginChild('##rules', (w-32)*s, h*s, false) then
    if scroll_top then I.SetScrollY(0); scroll_top = false end
    if #view.zones == 0 then
      empty_rules(y, w)
    elseif #matches == 0 and not pinned then
      label(30, y+23, 'No matching zones', text, 16)
      label(30, y+50, 'Clear the search or try another mode.', muted, 13)
    else
      -- Only submit visible widgets. The spacer preserves the full scroll range.
      local offset = I.GetScrollY()/s
      local first = 1 + math.floor(offset/step)
      local last = math.min(#matches, math.ceil((offset+h)/step))
      if reveal_index then
        I.SetScrollY(math.max(0, ((reveal_index-0.5)*step - h/2)*s))
        reveal_index = nil
      end
      for i = first, last do
        rule_row(view, actions, matches[i], y + (i-1)*step - offset, w, short, mode)
      end
      if #matches > 0 then
        at(16, y + #matches*step - offset - 1)
        I.Dummy(1, s)
      end
    end
  end
  I.EndChild()
end

local function benefits(title_text, rows, y, w)
  label(21, y, title_text, accent, 16)
  rect(21, y+27, w-42, 1, border)
  y = y + 37
  if #rows == 0 then label(25, y, 'None chosen', muted) end
  for _, value in ipairs(rows) do
    at(25, y)
    I.BulletText('%s', value)
    y = y + 31
  end
  return y + (#rows == 0 and 31 or 0) + 17
end

local function tribute_state(active)
  if active == nil then return 'Unknown', muted end
  if active then return 'On', green end
  return 'Off', red
end

local function period_label(ms)
  local seconds = ms and math.floor(ms / 1000)
  if seconds ~= previous.seconds then
    previous.seconds, labels.time = seconds, ms and window.clock(ms)
  end
  return labels.time or 'Unknown'
end

local function status(view, actions, x, w)
  if previous.favour ~= view.favour then
    previous.favour, labels.favour = view.favour, window.thousands(view.favour)
  end
  if previous.cost ~= view.cost then
    previous.cost, labels.cost = view.cost, view.cost and window.thousands(view.cost)
  end
  local active = view.active
  local ms = active and view.remaining or (active == false and view.next_period)
  local state, tint = tribute_state(active)
  label(x, 66, 'Personal tribute', text, 16)
  right(x+w, 67, state, tint)
  I.DrawCircleFilled(left+(x+w-10)*s-I.CalcTextSize(state), top+74*s, 3.5*s, table.unpack(tint))
  label(x, 106, 'Favour', muted)
  right(x+w, 106, labels.favour, gold)
  label(x, 133, 'Cost per period', muted)
  right(x+w, 133, labels.cost or 'Unknown', text)
  label(x, 160, active == false and 'Next period' or 'Period left', muted)
  right(x+w, 160, period_label(ms), text)
  rect(x, 185, w, 6, inset, 3)
  if active and ms and ms > 0 then rect(x, 185, w * math.min(ms/view.period_ms, 1), 6, green, 3) end
  I.BeginDisabled(not active)
  I.PushStyleColor(ImGuiCol.Border, danger_edge)
  I.PushStyleColor(ImGuiCol.Button, danger)
  if button('Turn off now', x, 208, w, 30, red) then actions[#actions + 1] = { kind = 'off_now' } end
  I.PopStyleColor(2)
  I.EndDisabled()
  tip('Turns tribute off immediately. Unused time is lost.')
end

local function sidebar(view, actions, split, width)
  local x, w = split+18, width-split-36
  status(view, actions, x, w)
  rect(x, 257, w, 1, border)
  label(x, 276, 'Current zone', muted)
  if view.zone_long and view.zone then right(x+w, 276, view.zone, muted) end
  pin(x+6, 311, accent)
  label(x+22, 303, view.zone_long or view.zone or 'Waiting for zone', text, 17, w-22)
  local inherit = not view.zone_mode
  if previous.default ~= view.default_mode then
    previous.default = view.default_mode
    labels.inherit = 'Use default  ·  ' .. modes[view.default_mode][1]
  end
  I.BeginDisabled(not view.zone)
  local picked = combo('##zonemode', view.zone_mode or 'inherit', 'inherit', x, 336, w, inherit and labels.inherit)
  I.EndDisabled()
  if picked and view.zone then zone_action(actions, view.zone, picked) end
  local mode = modes[view.mode]
  label(x, 371, mode[3], muted, 13)
  if mode[4] then label(x, 387, mode[4], muted, 13) end
  rect(x, 407, w, 1, border)
  label(x, 426, 'Default mode', text, 15)
  picked = combo('##defaultmode', view.default_mode, nil, x, 454, w)
  if picked then actions[#actions + 1] = { kind = 'default', mode = picked } end
  label(x, 493, 'Applies to zones without a rule.', muted, 13)
end

local function trophy(x, y)
  stroke(x-6, y, x+6, y, accent)
  for i = -1, 1, 2 do
    stroke(x+6*i, y, x+4*i, y+9, accent)
    stroke(x+4*i, y+9, x, y+12, accent)
    stroke(x+6*i, y+2, x+10*i, y+2, accent)
    stroke(x+10*i, y+2, x+8*i, y+6, accent)
    stroke(x+8*i, y+6, x+5*i, y+7, accent)
  end
  stroke(x, y+12, x, y+16, accent)
  stroke(x-5, y+16, x+5, y+16, accent)
end

local function header(w, actions)
  rect(1, 1, w-2, 45, title, 6)
  rect(1, 45, w-2, 1, border)
  trophy(25, 15)
  label(48, 13, window.NAME, text, 18)
  if button('Mini', w-273, 8, 76, 29, accent) then actions[#actions + 1] = { kind = 'mini' } end
  tip('Show a small, click-through tribute display')
  rect(w-261, 25, 9, 1.5, accent)
  if button('Tribute window', w-181, 8, 131, 29, text, clear) then
    actions[#actions + 1] = { kind = 'benefit_window' }
  end
  stroke(w-176, 27, w-167, 18, accent)
  stroke(w-167, 18, w-167, 25, accent)
  stroke(w-167, 18, w-174, 18, accent)
  tip('Open the game’s Tribute Benefits window')
  return button('×##close', w-41, 8, 30, 29, muted, clear)
end

local MINI_HANDLE = '##tributemanager-grip'
local MINI_READOUT = '##tributemanager-status'
local MINI_WIDTH, HANDLE_WIDTH, MINI_HEIGHT = 230, 28, 54

local function mini_readout(view)
  local state, tint = tribute_state(view.active)
  local mode = modes[view.mode]
  trophy(19, 8)
  label(36, 9, 'Tribute', text, 15)
  I.DrawCircleFilled(left+97*s, top+16*s, 3*s, table.unpack(tint))
  label(106, 9, state, tint, 13)
  if view.active then
    right(219, 9, view.remaining and period_label(view.remaining) or '–:––', text)
  elseif view.held then
    right(219, 9, 'Paused', gold)
  end
  local zone = view.zone_long or view.zone or 'Waiting for zone'
  local available = 200 - I.CalcTextSize(mode[1])/s
  if I.CalcTextSize(zone) > available*s then zone = view.zone or zone end
  label(11, 29, zone, muted, 13, available)
  right(219, 29, mode[1], mode[2])
  if view.active and view.remaining and view.remaining > 0 then
    rect(10, 47, 210, 3, border, 1.5)
    rect(10, 47, 210 * math.min(view.remaining/view.period_ms, 1), 3, green, 1.5)
  end
end

-- ImGui saves and drags only the narrow handle. Giving the readout its own
-- NoInputs window lets item clicks through even as the pointer first enters it.
local function mini(view, actions, io)
  local f, v = ImGuiWindowFlags, ImGuiStyleVar
  local flags = f.NoTitleBar | f.NoResize | f.NoScrollbar | f.NoScrollWithMouse | f.NoFocusOnAppearing
  s = math.min(io.uiScale or 1, io.width/(MINI_WIDTH + HANDLE_WIDTH), io.height/MINI_HEIGHT)
  local width, grip, height = math.floor(MINI_WIDTH*s), math.floor(HANDLE_WIDTH*s), math.floor(MINI_HEIGHT*s)
  I.PushStyleVar(v.WindowPadding, 0, 0)
  I.PushStyleVar(v.WindowMinSize, 1, 1)
  I.PushStyleVar(v.WindowRounding, 5*s)
  I.PushStyleVar(v.WindowBorderSize, 1)
  I.PushStyleColor(ImGuiCol.Border, edge)
  I.PushStyleColor(ImGuiCol.WindowBg, title)
  local x, y = I.FindWindowRect(MINI_HANDLE)
  if x then
    local cx = math.max(width, math.min(io.width-grip, x))
    local cy = math.max(0, math.min(io.height-height, y))
    if cx ~= x or cy ~= y then I.SetNextWindowPos(cx, cy, ImGuiCond.Always) end
  else
    -- The Gamepad pack puts the player's health bars in the top left.
    local inset = 16*s
    local px, py, pw, ph = I.FindWindowRect('HUD Player')
    local start = inset
    if px and px < inset+width+grip and px+pw > inset and py < inset+height and py+ph > inset then
      start = py+ph+8*s
    end
    I.SetNextWindowPos(math.min(width+inset, io.width-grip), math.min(start, io.height-height), ImGuiCond.FirstUseEver)
  end
  I.SetNextWindowSize(grip, height, ImGuiCond.Always)
  local visible = I.Begin(MINI_HANDLE, nil, flags)
  left, top = I.GetWindowPos()
  if visible then
    for dx = 11, 17, 6 do
      for dy = 8, 18, 5 do I.DrawCircleFilled(left+dx*s, top+dy*s, 1.3*s, table.unpack(muted)) end
    end
    at(0, 26)
    if I.InvisibleButton('##expand', grip, height-26*s) then
      actions[#actions + 1] = { kind = 'expand' }
      focus = true
    end
    if I.IsItemHovered() then
      rect(1, 26, 26, 27, hover, 4)
      I.SetTooltip('Open Tribute Manager')
    end
    stroke(8, 46, 20, 34, accent)
    stroke(8, 46, 8, 40, accent)
    stroke(8, 46, 14, 46, accent)
    stroke(20, 34, 14, 34, accent)
    stroke(20, 34, 20, 40, accent)
  end
  I.End()
  I.PopStyleColor()
  I.PushStyleColor(ImGuiCol.WindowBg, shell)
  I.SetNextWindowPos(left-width, top, ImGuiCond.Always)
  I.SetNextWindowSize(width, height, ImGuiCond.Always)
  local mx, my = I.GetMousePos()
  local over = mx >= left-width and mx < left and my >= top and my < top+height
  I.PushStyleVar(v.Alpha, over and 0.18 or 0.94)
  if I.Begin(MINI_READOUT, nil, flags | f.NoInputs | f.NoMove | f.NoSavedSettings) then
    left, top = I.GetWindowPos()
    I.PushFont(3, 13*s/(io.uiScale or 1))
    mini_readout(view)
    I.PopFont()
  end
  I.End()
  I.PopStyleColor(2)
  I.PopStyleVar(5)
  return true
end

local function body(view, actions, w, h)
  local split, footer = w-300, h-48
  rect(split, 46, w-split-1, footer-46, side)
  rect(split, 46, 1, footer-46, border)
  filtered(view)
  toolbar(view, split)
  if page == 'rules' then
    if adding then add_rule(view, actions, split) end
    zone_table(view, actions, split, footer)
  else
    local y = benefits('Personal benefits', view.personal, 113, split)
    benefits('Guild benefits', view.guild, y, split)
    label(21, footer-40, 'Zone rules control personal tribute only.', muted, 13)
  end
  sidebar(view, actions, split, w)
  rect(1, footer, w-2, 47, side, 6)
  rect(1, footer, w-2, 1, border)
  if view.unsaved then
    label(16, footer+16, 'Could not save changes. See chat for details.', red)
  elseif view.held then
    label(16, footer+16, 'Off by hand until you zone or change the current mode.', gold)
  else
    stroke(17, footer+24, 21, footer+28, green)
    stroke(21, footer+28, 28, footer+19, green)
    label(39, footer+16, summary, muted)
  end
  if button('Reload file', w-200, footer+9, 99, 30) then actions[#actions + 1] = { kind = 'reload' } end
  tip(view.file)
  return button('Done', w-91, footer+9, 75, 30, accent, selected)
end

function window.draw(ImGui, view, actions)
  I = ImGui
  local io = I.GetIO()
  if view and view.mini then return mini(view, actions, io) end
  s = math.min(io.uiScale or 1, (io.width-12)/810, (io.height-12)/570)
  local w, h = math.min(940*s, io.width-12), math.min(620*s, io.height-12)
  I.SetNextWindowSize(w, h, ImGuiCond.FirstUseEver)
  I.SetNextWindowPos((io.width-w)/2, (io.height-h)/2, ImGuiCond.FirstUseEver)
  I.SetNextWindowSizeConstraints(810*s, 570*s, io.width-4, io.height-4)
  if focus then I.SetNextWindowFocus(); focus = false end
  local n = 0
  for key, c in pairs(colors) do
    I.PushStyleColor(ImGuiCol[key], c)
    n = n + 1
  end
  local v = ImGuiStyleVar
  I.PushStyleVar(v.WindowPadding, 0, 0)
  I.PushStyleVar(v.WindowRounding, 7*s)
  I.PushStyleVar(v.WindowBorderSize, s)
  I.PushStyleVar(v.FrameRounding, 4*s)
  I.PushStyleVar(v.FrameBorderSize, s)
  I.PushStyleVar(v.FramePadding, 8*s, 6*s)
  I.PushStyleVar(v.ScrollbarSize, 10*s)
  local f = ImGuiWindowFlags
  local open, visible = I.Begin(window.NAME, true, f.NoTitleBar | f.NoScrollbar | f.NoScrollWithMouse)
  if visible then
    left, top = I.GetWindowPos()
    w, h = I.GetWindowSize()
    I.PushFont(3, 14*s/(io.uiScale or 1))
    if header(w/s, actions) then open = false end
    if view then
      if body(view, actions, w/s, h/s) then open = false end
    else
      label(20, 70, 'Waiting for the game...', muted)
    end
    I.PopFont()
  end
  I.End()
  I.PopStyleVar(7)
  I.PopStyleColor(n)
  return open ~= false
end

return window
