-- Only presentation state lives here. The loop supplies a snapshot and handles each queued action outside the
-- draw callback. Layout is ImGui's own; Hailstone already scales the style and fonts with the UI scale, so only
-- the named sizes below are multiplied by it.
local logic = require('lib.logic')
local icons = require('mq/icons')

local window = { NAME = 'Tribute Manager' }

local function rgb(n)
  return { (n >> 16) / 255, (n >> 8 & 255) / 255, (n & 255) / 255, 1 }
end

-- Every colour the window uses. Matches the Modern managers without depending on a particular UI pack.
local PALETTE = {
  shell = rgb(0x161c25), title = rgb(0x232e3d), side = rgb(0x1a222d), inset = rgb(0x111822),
  control = rgb(0x202a37), border = rgb(0x334153), edge = rgb(0x495b71), line = rgb(0x273341),
  selected = rgb(0x233d53), text = rgb(0xebf0f7), muted = rgb(0xa7b6c7), accent = rgb(0x9ad4f5),
  hover = rgb(0x2a4054), green = rgb(0x78dfbd), red = rgb(0xffafa4), gold = rgb(0xffd08a),
  lilac = rgb(0xcbb3ff), clear = { 0, 0, 0, 0 }, danger = rgb(0x36272f), danger_edge = rgb(0x64434a),
}
local P = PALETTE

-- ImGui style colours, pushed for every frame of the window.
local STYLE_COLORS = {
  { 'Text', P.text }, { 'TextDisabled', P.muted }, { 'Border', P.border }, { 'WindowBg', P.shell },
  { 'ChildBg', P.clear }, { 'PopupBg', P.side }, { 'TitleBg', P.title }, { 'TitleBgActive', P.title },
  { 'TitleBgCollapsed', P.title }, { 'FrameBg', P.inset }, { 'FrameBgHovered', P.control },
  { 'FrameBgActive', P.control }, { 'Button', P.control }, { 'ButtonHovered', P.hover },
  { 'ButtonActive', P.selected }, { 'Header', P.selected }, { 'HeaderHovered', P.hover },
  { 'HeaderActive', P.selected }, { 'CheckMark', P.accent }, { 'Separator', P.border },
  { 'Tab', P.clear }, { 'TabHovered', P.hover }, { 'TabSelected', P.selected }, { 'TabSelectedOverline', P.accent },
  { 'TableHeaderBg', P.control }, { 'TableBorderStrong', P.border }, { 'TableBorderLight', P.line },
  { 'PlotHistogram', P.green }, { 'ScrollbarBg', P.inset }, { 'ScrollbarGrab', P.edge },
  { 'ScrollbarGrabHovered', P.muted }, { 'ScrollbarGrabActive', P.accent }, { 'ResizeGrip', P.border },
  { 'ResizeGripHovered', P.muted }, { 'ResizeGripActive', P.accent },
}

local MODES = {
  manual = { label = 'Manual', color = P.muted, hint = 'You control tribute yourself.' },
  on = { label = 'Always on', color = P.green, hint = 'Keeps personal tribute on.' },
  off = { label = 'Off at renewal', color = P.gold, hint = 'Turns off before the next charge.' },
  forceoff = { label = 'Force off', color = P.red, hint = 'Turns off now. Unused time is lost.' },
  auto = { label = 'In combat', color = P.accent, hint = 'Turns on when you fight.',
    detail = 'Off before the next charge after combat.' },
  named = { label = 'Named only', color = P.lilac, hint = 'Turns on when you fight a named NPC.',
    detail = 'Off before the next charge after the fight.' },
  inherit = { label = 'Use default', color = P.muted, hint = 'Remove this rule and follow the default.' },
  all = { label = 'All modes', color = P.text },
}
for _, mode in pairs(MODES) do
  mode.about = mode.detail and (mode.hint .. ' ' .. mode.detail) or mode.hint
end

-- Sizes in pixels at UI scale 1.
local SIZE = {
  window_w = 940, window_h = 620, min_w = 810, min_h = 570, screen_margin = 12,
  window_pad = 12, window_rounding = 7, rounding = 4, border = 1, scrollbar = 10,
  frame_pad_x = 8, frame_pad_y = 5, item_spacing_x = 8, item_spacing_y = 6, cell_pad_x = 8, cell_pad_y = 3,
  popup_pad_x = 8, popup_pad_y = 6,
  sidebar_w = 300, mode_column_w = 150, filter_w = 144, new_mode_w = 134, bar_h = 6,
  mini_w = 240, handle_w = 28, mini_pad = 8, mini_gap = 4, mini_bar_h = 3, mini_top = 16, mini_rounding = 5,
}
local ZONE_WEIGHT, SHORT_WEIGHT = 3, 2   -- the stretch columns' share of the table width
local MARGIN_ROWS = 1                    -- rows drawn beyond each edge of the visible list
local FILL_WIDTH = -1                    -- an item width below zero fills the rest of the line
local READOUT_ALPHA, READOUT_FADED = 0.94, 0.18

local function caption(icon, text)
  local shown = icon .. '  ' .. text
  return { shown = shown, id = shown .. '###' .. text }
end

local LABEL = {
  title = icons.FA_TROPHY .. '  ' .. window.NAME .. '###' .. window.NAME,
  mini = caption(icons.FA_COMPRESS, 'Mini'),
  benefit_window = caption(icons.FA_EXTERNAL_LINK, 'Tribute window'),
  add_rule = caption(icons.FA_PLUS, 'Add rule'),
  off_now = caption(icons.FA_POWER_OFF, 'Turn off now'),
  search = icons.FA_SEARCH .. '  Search zones or short names',
  remove = icons.FA_TIMES .. '##remove',
  expand = icons.FA_EXPAND .. '##expand',
  saved = icons.FA_CHECK,
  warning = icons.FA_EXCLAMATION_TRIANGLE,
  here = icons.FA_MAP_MARKER,
  state = icons.FA_CIRCLE,
  grip = icons.FA_ELLIPSIS_V,
  mini_title = icons.FA_TROPHY .. '  Tribute',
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

local page, query, filter, adding, draft, draft_mode, focus, select_rules
local reverse = false
local matches, cached_rows, pinned, scroll_top, summary = {}, nil, nil, true
local reveal, reveal_index, draft_key, duplicate, focus_draft
local previous, labels = {}, {}

function window.reset()
  page, query, filter, adding, focus, select_rules = 'rules', '', 'all', false, true, true
  cached_rows, scroll_top, reveal, reveal_index = nil, true, nil, nil
end
window.reset()

-- A queued Add can be dropped by the loop's action cap: then no row will appear to scroll to.
function window.forget_reveal()
  reveal, reveal_index = nil, nil
end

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
  local count = tostring(total)
  labels.rules_tab = 'Zone rules (' .. count .. ')###rules'
  summary = (total == shown and count or (shown .. ' of ' .. count))
    .. (total == 1 and ' zone rule' or ' zone rules') .. '  ·  Changes save automatically'
end

local function clear_search()
  query, filter, cached_rows, scroll_top = '', 'all', nil, true
end

-- Per-frame sizes, measured from the current font.
local I
local m = {}
local function metrics(io)
  local scale = io.uiScale or 1
  local _, text_h = I.CalcTextSize('Ag')
  m.scale, m.text_h = scale, text_h
  m.pad_x, m.pad_y = SIZE.frame_pad_x * scale, SIZE.frame_pad_y * scale
  m.spacing_x, m.spacing_y = SIZE.item_spacing_x * scale, SIZE.item_spacing_y * scale
  m.cell_x, m.cell_y = SIZE.cell_pad_x * scale, SIZE.cell_pad_y * scale
  m.frame_h = text_h + 2 * m.pad_y
  m.row_h = m.frame_h + 2 * m.cell_y
  m.header_h = text_h + 2 * m.cell_y
end

local function px(n) return n * m.scale end

local function tip(value)
  if value and I.IsItemHovered() then I.SetTooltip('%s', value) end
end

local function colored(color, value) I.TextColored(color, value) end

local function button_width(shown) return (I.CalcTextSize(shown)) + 2 * m.pad_x end

-- Text beside framed widgets sits lower by the frame padding to share their baseline.
local function align_text()
  local x, y = I.GetCursorPos()
  I.SetCursorPos(x, y + m.pad_y)
end

local function align_right(width)
  local x, y = I.GetCursorPos()
  local avail = I.GetContentRegionAvail()
  I.SetCursorPos(x + math.max(0, avail - width), y)
end

-- Ends the current line with a value against the right edge.
local function right_text(value, color)
  I.SameLine()
  align_right((I.CalcTextSize(value)))
  colored(color, value)
end

local function button(id, width, ink, bg)
  if ink then I.PushStyleColor(ImGuiCol.Text, ink) end
  if bg then I.PushStyleColor(ImGuiCol.Button, bg) end
  local pressed = I.Button(id, width or 0, 0)
  if bg then I.PopStyleColor() end
  if ink then I.PopStyleColor() end
  return pressed
end

local function option(key, current)
  local info = MODES[key]
  I.PushStyleColor(ImGuiCol.Text, info.color)
  local _, pressed = I.Selectable(info.label, key == current)
  I.PopStyleColor()
  tip(info.hint)
  if pressed and key ~= current then return key end
end

-- A mode picker in the mode's colour; returns the picked key. extra is offered before the modes.
local function mode_combo(id, current, extra, width, preview)
  local info = MODES[current]
  I.SetNextItemWidth(width)
  I.PushStyleColor(ImGuiCol.Text, info.color)
  I.PushStyleVar(ImGuiStyleVar.WindowPadding, px(SIZE.popup_pad_x), px(SIZE.popup_pad_y))
  local open = I.BeginCombo(id, preview or info.label)
  I.PopStyleVar()
  I.PopStyleColor()
  if not open then
    tip(info.hint)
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

-- The search box shares its row with the filter, Clear and Add rule: three gaps between four items.
local TOOLBAR_GAPS = 3
local RULE_COLUMNS = 4 -- Zone, Short name, Mode, remove

local function toolbar(view)
  local filter_w = px(SIZE.filter_w)
  local clear_w, add_w = button_width('Clear'), button_width(LABEL.add_rule.shown)
  local avail = I.GetContentRegionAvail()
  I.SetNextItemWidth(math.max(filter_w, avail - filter_w - clear_w - add_w - TOOLBAR_GAPS * m.spacing_x))
  local value, changed = I.InputTextWithHint('##search', LABEL.search, query)
  if changed then query, cached_rows, scroll_top = value, nil, true end
  I.SameLine()
  local picked = mode_combo('##filter', filter, 'all', filter_w)
  if picked then filter, cached_rows, scroll_top = picked, nil, true end
  I.SameLine()
  I.BeginDisabled(query == '' and filter == 'all')
  if button('Clear', clear_w, P.muted) then clear_search() end
  I.EndDisabled()
  I.SameLine()
  if button(LABEL.add_rule.id, add_w, P.accent) then
    adding, draft, draft_mode, draft_key, duplicate = not adding, '', view.default_mode, nil, false
    focus_draft = adding
  end
end

local function add_rule(view, actions)
  local mode_w, add_w, cancel_w = px(SIZE.new_mode_w), button_width('Add'), button_width('Cancel')
  local avail = I.GetContentRegionAvail()
  if focus_draft then I.SetKeyboardFocusHere(); focus_draft = false end
  I.SetNextItemWidth(math.max(mode_w, avail - mode_w - add_w - cancel_w - 3 * m.spacing_x))
  local value, changed = I.InputTextWithHint('##shortname', 'Zone short name', draft)
  if changed then
    draft, cached_rows = value, nil
    draft_key = logic.zone_key(draft:match('^%s*([%w_%-]+)%s*$'))
    filtered(view)
  end
  I.SameLine()
  draft_mode = mode_combo('##newmode', draft_mode, nil, mode_w) or draft_mode
  I.SameLine()
  local key = draft_key
  I.BeginDisabled(not key or duplicate)
  if button('Add', add_w, P.accent) and key and not duplicate then
    zone_action(actions, key, draft_mode)
    adding, reveal = false, key
    clear_search()
  end
  I.EndDisabled()
  I.SameLine()
  if button('Cancel', cancel_w) then adding = false end
  if duplicate then colored(P.gold, 'A rule already exists. Edit its mode in the list.')
  elseif not key then I.TextDisabled('Use a short name such as poknowledge.') end
end

local function zone_cell(row, name)
  align_text()
  if row == pinned then
    colored(P.accent, LABEL.here .. '  ' .. (name or row.zone))
  else
    colored(P.text, name or row.zone)
  end
  if not I.IsItemHovered() then return end
  if name then I.SetTooltip('%s (%s)', name, row.zone)
  else I.SetTooltip('%s is a short name. Visit this zone to see its full name.', row.zone) end
end

local function rule_row(view, actions, row)
  local name = row.name or (row == pinned and view.zone_long)
  I.PushID(row.zone)
  I.TableNextRow()
  I.TableNextColumn()
  zone_cell(row, name)
  I.TableNextColumn()
  align_text()
  colored(P.muted, name and row.zone or '-')
  I.TableNextColumn()
  local picked = mode_combo('##rule', row.mode, nil, FILL_WIDTH)
  if picked then zone_action(actions, row.zone, picked) end
  I.TableNextColumn()
  I.PushStyleColor(ImGuiCol.Text, P.muted)
  I.PushStyleColor(ImGuiCol.Button, P.clear)
  if I.Button(LABEL.remove, m.frame_h, m.frame_h) then zone_action(actions, row.zone) end
  I.PopStyleColor(2)
  if I.IsItemHovered() then I.SetTooltip('Remove %s and use the default mode', row.zone) end
  I.PopID()
end

-- Stands in for rows that are not drawn, so the scroll range stays the full list's.
local function spacer_row(rows)
  if rows <= 0 then return end
  I.TableNextRow()
  I.TableNextColumn()
  I.Dummy(1, rows * m.row_h - 2 * m.cell_y)
end

local function read_sort()
  local specs = I.TableGetSortSpecs()
  if not specs or not specs.SpecsDirty then return end
  local spec = specs.SpecsCount > 0 and specs:Specs(1)
  local descending = spec and spec.SortDirection == ImGuiSortDirection.Descending or false
  if descending ~= reverse then reverse, cached_rows, scroll_top = descending, nil, true end
  specs.SpecsDirty = false
end

local function setup_columns()
  local c = ImGuiTableColumnFlags
  I.TableSetupColumn('Zone', c.WidthStretch | c.DefaultSort, ZONE_WEIGHT)
  I.TableSetupColumn('Short name', c.WidthStretch | c.NoSort, SHORT_WEIGHT)
  I.TableSetupColumn('Mode', c.WidthFixed | c.NoSort, px(SIZE.mode_column_w))
  I.TableSetupColumn('##remove', c.WidthFixed | c.NoSort, m.frame_h)
  -- The header row stays put, and the current zone's row under it when it is listed.
  I.TableSetupScrollFreeze(0, pinned and 2 or 1)
end

-- Only the rows in view are submitted; spacer rows keep the scroll range.
local function visible_rows(view, actions, view_h)
  if scroll_top then I.SetScrollY(0); scroll_top = false end
  if reveal_index then
    I.SetScrollY(math.max(0, (reveal_index - 0.5) * m.row_h - view_h / 2))
    reveal_index = nil
  end
  local top = math.floor(I.GetScrollY() / m.row_h)
  local first = math.max(1, math.min(top + 1 - MARGIN_ROWS, #matches))
  local last = math.min(#matches, top + math.ceil(view_h / m.row_h) + MARGIN_ROWS)
  spacer_row(first - 1)
  for i = first, last do rule_row(view, actions, matches[i]) end
  spacer_row(#matches - math.max(last, first - 1))
end

local function zone_table(view, actions)
  local _, height = I.GetContentRegionAvail()
  local t = ImGuiTableFlags
  if not I.BeginTable('##rules', RULE_COLUMNS, t.ScrollY | t.BordersInnerH | t.Sortable, 0, height) then return end
  filtered(view)
  setup_columns()
  -- The sort is read after the columns are set up: reading it fixes the table's layout for this frame.
  read_sort()
  filtered(view)
  I.TableHeadersRow()
  if pinned then rule_row(view, actions, pinned) end
  visible_rows(view, actions, height - m.header_h - (pinned and m.row_h or 0))
  I.EndTable()
end

local function empty_rules()
  I.Spacing()
  I.Text('No zone rules yet')
  I.TextDisabled('Choose a mode for this zone or add a rule by short name.')
  I.Separator()
  if not I.BeginTable('##modes', 2, 0) then return end
  for _, key in ipairs(logic.MODES) do
    local info = MODES[key]
    I.TableNextRow()
    I.TableNextColumn()
    colored(info.color, info.label)
    I.TableNextColumn()
    I.TextDisabled(info.hint)
  end
  I.EndTable()
end

local function rules_page(view, actions)
  toolbar(view)
  if adding then add_rule(view, actions) end
  filtered(view)
  if #view.zones == 0 then
    empty_rules()
  elseif #matches == 0 and not pinned then
    I.Spacing()
    I.Text('No matching zones')
    I.TextDisabled('Clear the search or try another mode.')
  else
    zone_table(view, actions)
  end
end

local function benefit_list(title, rows)
  I.SeparatorText(title)
  if #rows == 0 then I.TextDisabled('None chosen') end
  for _, value in ipairs(rows) do I.BulletText(value) end
  I.Spacing()
end

local function benefits_page(view)
  benefit_list('Personal benefits', view.personal)
  benefit_list('Guild benefits', view.guild)
  I.TextDisabled('Zone rules control personal tribute only.')
end

-- Mini and Tribute window sit on the tab bar's row, against its right edge, flat like the tabs. The bar holds two
-- short tabs, so they never reach the buttons. The cursor goes back to the row's start for the bar itself.
local function tab_row_buttons(actions)
  local x, y = I.GetCursorPos()
  local mini_w, benefit_w = button_width(LABEL.mini.shown), button_width(LABEL.benefit_window.shown)
  align_right(mini_w + m.spacing_x + benefit_w)
  I.PushStyleColor(ImGuiCol.Button, P.clear)
  I.PushStyleColor(ImGuiCol.Border, P.clear)
  if button(LABEL.mini.id, mini_w, P.accent) then actions[#actions + 1] = { kind = 'mini' } end
  tip('Show a small, click-through tribute display')
  I.SameLine()
  if button(LABEL.benefit_window.id, benefit_w) then actions[#actions + 1] = { kind = 'benefit_window' } end
  tip("Open the game's Tribute Benefits window")
  I.PopStyleColor(2)
  I.SetCursorPos(x, y)
end

local function main_pane(view, actions)
  filtered(view)
  tab_row_buttons(actions)
  if not I.BeginTabBar('##pages') then return end
  local flags = select_rules and I.TabItemFlags.SetSelected or 0
  select_rules = false
  if I.BeginTabItem(labels.rules_tab, flags) then
    page = 'rules'
    rules_page(view, actions)
    I.EndTabItem()
  end
  if I.BeginTabItem('Benefits') then
    if page ~= 'benefits' then page, adding = 'benefits', false end
    benefits_page(view)
    I.EndTabItem()
  end
  I.EndTabBar()
end

local function tribute_state(active)
  if active == nil then return 'Unknown', P.muted end
  if active then return 'On', P.green end
  return 'Off', P.red
end

local function period_label(ms)
  local seconds = ms and math.floor(ms / 1000)
  if seconds ~= previous.seconds then
    previous.seconds, labels.time = seconds, ms and window.clock(ms)
  end
  return labels.time or 'Unknown'
end

local function value_row(name, value, color)
  I.TextDisabled(name)
  right_text(value, color)
end

local function refresh_numbers(view)
  if previous.favour ~= view.favour then
    previous.favour, labels.favour = view.favour, window.thousands(view.favour)
  end
  if previous.cost ~= view.cost then
    previous.cost, labels.cost = view.cost, view.cost and window.thousands(view.cost)
  end
end

local function status(view, actions)
  refresh_numbers(view)
  local active = view.active
  local ms = active and view.remaining or (active == false and view.next_period)
  local state, tint = tribute_state(active)
  I.Text('Personal tribute')
  right_text(LABEL.state .. ' ' .. state, tint)
  I.Spacing()
  value_row('Favour', labels.favour, P.gold)
  value_row('Cost per period', labels.cost or 'Unknown', P.text)
  value_row(active == false and 'Next period' or 'Period left', period_label(ms), P.text)
  local fraction = active and ms and ms > 0 and math.min(ms / view.period_ms, 1) or 0
  I.ProgressBar(fraction, FILL_WIDTH, px(SIZE.bar_h), '')
  local avail = I.GetContentRegionAvail()
  I.BeginDisabled(not active)
  I.PushStyleColor(ImGuiCol.Border, P.danger_edge)
  if button(LABEL.off_now.id, avail, P.red, P.danger) then actions[#actions + 1] = { kind = 'off_now' } end
  I.PopStyleColor()
  I.EndDisabled()
  tip('Turns tribute off immediately. Unused time is lost.')
end

local function current_zone(view, actions)
  I.TextDisabled('Current zone')
  if view.zone_long and view.zone then right_text(view.zone, P.muted) end
  local zone = view.zone_long or view.zone or 'Waiting for zone'
  if previous.zone ~= zone then previous.zone, labels.zone = zone, LABEL.here .. '  ' .. zone end
  colored(P.text, labels.zone)
  if previous.default ~= view.default_mode then
    previous.default = view.default_mode
    labels.inherit = 'Use default  ·  ' .. MODES[view.default_mode].label
  end
  local avail = I.GetContentRegionAvail()
  I.BeginDisabled(not view.zone)
  local preview = not view.zone_mode and labels.inherit or nil
  local picked = mode_combo('##zonemode', view.zone_mode or 'inherit', 'inherit', avail, preview)
  I.EndDisabled()
  if picked and view.zone then zone_action(actions, view.zone, picked) end
  I.PushStyleColor(ImGuiCol.Text, P.muted)
  I.TextWrapped(MODES[view.mode].about)
  I.PopStyleColor()
end

local function default_mode(view, actions)
  I.Text('Default mode')
  local picked = mode_combo('##defaultmode', view.default_mode, nil, (I.GetContentRegionAvail()))
  if picked then actions[#actions + 1] = { kind = 'default', mode = picked } end
  I.PushStyleColor(ImGuiCol.Text, P.muted)
  I.TextWrapped('Applies to zones without a rule.')
  I.PopStyleColor()
end

local function sidebar(view, actions)
  status(view, actions)
  I.Separator()
  current_zone(view, actions)
  I.Separator()
  default_mode(view, actions)
end

local function status_text(view)
  if view.unsaved then
    colored(P.red, LABEL.warning .. '  Could not save changes. See chat for details.')
  elseif view.held then
    colored(P.gold, LABEL.warning .. '  Off by hand until you zone or change the current mode.')
  else
    colored(P.green, LABEL.saved)
    I.SameLine()
    colored(P.muted, summary)
  end
end

-- Returns true when Done was pressed.
local function footer(view, actions)
  local x, y = I.GetCursorPos()
  local avail = I.GetContentRegionAvail()
  local reload_w, done_w = button_width('Reload file'), button_width('Done')
  I.SetCursorPos(x, y + m.pad_y)
  status_text(view)
  I.SetCursorPos(x + math.max(0, avail - reload_w - m.spacing_x - done_w), y)
  if button('Reload file', reload_w) then actions[#actions + 1] = { kind = 'reload' } end
  tip(view.file)
  I.SameLine()
  return button('Done', done_w, P.accent, P.selected)
end

-- Returns true when Done was pressed.
local function body(view, actions)
  filtered(view)
  local avail_w, avail_h = I.GetContentRegionAvail()
  local sidebar_w = px(SIZE.sidebar_w)
  local pane_h = avail_h - m.frame_h - m.spacing_y
  local f = ImGuiWindowFlags
  if I.BeginChild('##main', avail_w - sidebar_w - m.spacing_x, pane_h, false, f.NoScrollbar | f.NoScrollWithMouse) then
    main_pane(view, actions)
  end
  I.EndChild()
  I.SameLine()
  I.PushStyleColor(ImGuiCol.ChildBg, P.side)
  local shown = I.BeginChild('##sidebar', sidebar_w, pane_h, true, 0)
  I.PopStyleColor()
  if shown then sidebar(view, actions) end
  I.EndChild()
  return footer(view, actions)
end

-- Mini: a small handle window the player drags, and a readout drawn on the foreground list beside it. The
-- foreground list stays above every window and takes no input, so clicks reach whatever lies under the readout.
local MINI_HANDLE = '##tributemanager-grip'

local function mini_size()
  local pad, gap = px(SIZE.mini_pad), px(SIZE.mini_gap)
  local width = px(SIZE.mini_w)
  local height = 2 * pad + 2 * m.text_h + 2 * gap + px(SIZE.mini_bar_h)
  return width, height, px(SIZE.handle_w)
end

local function place_mini(io, width, height, grip)
  local x, y = I.FindWindowRect(MINI_HANDLE)
  if x then
    local cx = math.max(width, math.min(io.width - grip, x))
    local cy = math.max(0, math.min(io.height - height, y))
    if cx ~= x or cy ~= y then I.SetNextWindowPos(cx, cy, ImGuiCond.Always) end
  else
    local start = (io.width - width - grip) / 2 + width
    I.SetNextWindowPos(math.max(width, start), px(SIZE.mini_top), ImGuiCond.FirstUseEver)
  end
  I.SetNextWindowSize(grip, height, ImGuiCond.Always)
end

local function draw_text(x, y, color, alpha, value)
  I.DrawText(x, y, color[1], color[2], color[3], color[4] * alpha, value)
end

local function draw_right(right, y, color, alpha, value)
  draw_text(right - (I.CalcTextSize(value)), y, color, alpha, value)
end

-- The zone's full name when it fits beside the mode, else its short name.
local function mini_zone(view, room)
  local zone = view.zone_long or view.zone or 'Waiting for zone'
  if (I.CalcTextSize(zone)) > room then zone = view.zone or zone end
  return zone
end

local function readout_line_one(view, x, y, right, alpha)
  local state, tint = tribute_state(view.active)
  draw_text(x, y, P.text, alpha, LABEL.mini_title)
  local state_x = x + (I.CalcTextSize(LABEL.mini_title)) + m.spacing_x
  draw_text(state_x, y, tint, alpha, LABEL.state .. ' ' .. state)
  if view.active then
    draw_right(right, y, P.text, alpha, view.remaining and period_label(view.remaining) or '-:--')
  elseif view.held then
    draw_right(right, y, P.gold, alpha, 'Paused')
  end
end

local function readout(view, left, top, width, height, alpha)
  local pad, gap = px(SIZE.mini_pad), px(SIZE.mini_gap)
  local x, right = left + pad, left + width - pad
  I.DrawRectFilled(left, top, left + width, top + height, P.shell[1], P.shell[2], P.shell[3], alpha,
    px(SIZE.mini_rounding))
  I.DrawRect(left, top, left + width, top + height, P.edge[1], P.edge[2], P.edge[3], alpha, px(SIZE.mini_rounding))
  readout_line_one(view, x, top + pad, right, alpha)
  local mode = MODES[view.mode]
  local line_two = top + pad + m.text_h + gap
  local mode_w = I.CalcTextSize(mode.label)
  draw_text(x, line_two, P.muted, alpha, mini_zone(view, right - x - mode_w - m.spacing_x))
  draw_text(right - mode_w, line_two, mode.color, alpha, mode.label)
  if not (view.active and view.remaining and view.remaining > 0) then return end
  local bar_top, bar_h = line_two + m.text_h + gap, px(SIZE.mini_bar_h)
  local fill = (right - x) * math.min(view.remaining / view.period_ms, 1)
  I.DrawRectFilled(x, bar_top, right, bar_top + bar_h, P.border[1], P.border[2], P.border[3], alpha)
  I.DrawRectFilled(x, bar_top, x + fill, bar_top + bar_h, P.green[1], P.green[2], P.green[3], alpha)
end

local function mini_handle(actions, grip)
  local avail = I.GetContentRegionAvail()
  align_right((avail + (I.CalcTextSize(LABEL.grip))) / 2)
  I.TextDisabled(LABEL.grip)
  local _, rest = I.GetContentRegionAvail()
  I.PushStyleColor(ImGuiCol.Text, P.accent)
  I.PushStyleColor(ImGuiCol.Button, P.clear)
  if I.Button(LABEL.expand, grip, math.max(rest, m.frame_h)) then
    actions[#actions + 1] = { kind = 'expand' }
    focus = true
  end
  I.PopStyleColor(2)
  tip('Open Tribute Manager')
end

local function mini(view, actions, io)
  local width, height, grip = mini_size()
  place_mini(io, width, height, grip)
  local f, v = ImGuiWindowFlags, ImGuiStyleVar
  local flags = f.NoTitleBar | f.NoResize | f.NoScrollbar | f.NoScrollWithMouse | f.NoFocusOnAppearing
  I.PushStyleVar(v.WindowPadding, 0, px(SIZE.mini_gap))
  I.PushStyleVar(v.WindowMinSize, 1, 1)
  I.PushStyleVar(v.WindowRounding, px(SIZE.mini_rounding))
  I.PushStyleVar(v.WindowBorderSize, px(SIZE.border))
  I.PushStyleColor(ImGuiCol.Border, P.edge)
  I.PushStyleColor(ImGuiCol.WindowBg, P.title)
  if I.Begin(MINI_HANDLE, nil, flags) then
    local left, top = I.GetWindowPos()
    local mx, my = I.GetMousePos()
    local over = mx >= left - width and mx < left and my >= top and my < top + height
    -- Foreground is switched off again even when drawing the readout fails, then the error goes on.
    I.Foreground(true)
    local ok, err = pcall(readout, view, left - width, top, width, height, over and READOUT_FADED or READOUT_ALPHA)
    I.Foreground(false)
    if not ok then error(err, 0) end
    mini_handle(actions, grip)
  end
  I.End()
  I.PopStyleColor(2)
  I.PopStyleVar(4)
  return true
end

local function place_window(io)
  local margin = px(SIZE.screen_margin)
  local w, h = math.min(px(SIZE.window_w), io.width - margin), math.min(px(SIZE.window_h), io.height - margin)
  I.SetNextWindowSize(w, h, ImGuiCond.FirstUseEver)
  I.SetNextWindowPos((io.width - w) / 2, (io.height - h) / 2, ImGuiCond.FirstUseEver)
  I.SetNextWindowSizeConstraints(math.min(px(SIZE.min_w), io.width - margin),
    math.min(px(SIZE.min_h), io.height - margin), io.width, io.height)
end

-- Returns how many colours and style variables it pushed.
local function push_style()
  for _, pair in ipairs(STYLE_COLORS) do I.PushStyleColor(ImGuiCol[pair[1]], pair[2]) end
  local v, count = ImGuiStyleVar, 0
  local function var(index, x, y)
    I.PushStyleVar(index, x, y)
    count = count + 1
  end
  var(v.WindowPadding, px(SIZE.window_pad), px(SIZE.window_pad))
  var(v.WindowRounding, px(SIZE.window_rounding))
  var(v.WindowBorderSize, px(SIZE.border))
  var(v.FrameRounding, px(SIZE.rounding))
  var(v.FrameBorderSize, px(SIZE.border))
  var(v.FramePadding, m.pad_x, m.pad_y)
  var(v.ItemSpacing, m.spacing_x, m.spacing_y)
  var(v.CellPadding, m.cell_x, m.cell_y)
  var(v.ScrollbarSize, px(SIZE.scrollbar))
  return #STYLE_COLORS, count
end

function window.draw(ImGui, view, actions)
  I = ImGui
  local io = I.GetIO()
  metrics(io)
  if view and view.mini then return mini(view, actions, io) end
  place_window(io)
  if focus then I.SetNextWindowFocus(); focus = false end
  local colors, style_vars = push_style()
  local f = ImGuiWindowFlags
  local open, visible = I.Begin(LABEL.title, true, f.NoCollapse | f.NoScrollbar | f.NoScrollWithMouse)
  if visible then
    if not view then
      I.TextDisabled('Waiting for the game...')
    elseif body(view, actions) then
      open = false
    end
  end
  I.End()
  I.PopStyleVar(style_vars)
  I.PopStyleColor(colors)
  return open ~= false
end

return window
