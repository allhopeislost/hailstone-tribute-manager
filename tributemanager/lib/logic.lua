-- Pure decision logic for the tribute manager: no client calls, so the tests run it in plain Lua.
--
-- Modes follow MQ2TributeManager (RedGuides), with "on" and "off" as lasting states instead of one-shot commands,
-- so a zone can be set to either:
--   manual    leave tribute alone
--   on        keep personal tribute on
--   off       turn it off when the paid period is about to end, so the next period is not charged
--   forceoff  turn it off at once, giving up the rest of the paid period
--   auto      on in combat; off out of combat when the paid period is about to end
--   named     on in combat with a named NPC; off otherwise when the paid period is about to end

local logic = {}

logic.MODES = { 'manual', 'on', 'off', 'forceoff', 'auto', 'named' }

local KNOWN = {}
for _, mode in ipairs(logic.MODES) do KNOWN[mode] = true end

-- The mode in lower case when it is one of logic.MODES, else nil.
function logic.normalize_mode(text)
  if type(text) ~= 'string' then return nil end
  local mode = text:lower()
  if KNOWN[mode] then return mode end
  return nil
end

-- A zone short name as the settings key: lower case, nil when empty or not a string.
function logic.zone_key(zone)
  if type(zone) ~= 'string' or zone == '' then return nil end
  return zone:lower()
end

-- The mode for a zone, and where it came from ('zone' or 'default').
function logic.mode_for(settings, zone)
  local key = logic.zone_key(zone)
  local zone_mode = key and settings.zones[key]
  if zone_mode then return zone_mode, 'zone' end
  return settings.defaultMode, 'default'
end

-- Milliseconds left of the paid period, from when tribute was seen turning on. nil when that moment is unknown
-- (tribute was already on when the script first looked). The server charges again at the start of each period
-- while tribute stays on (EQEmu zone/tribute.cpp: the tribute timer runs out, ToggleTribute(true) charges anew).
function logic.remaining_ms(on_since, now, period_ms)
  if not on_since or period_ms <= 0 then return nil end
  local elapsed = now - on_since
  if elapsed < 0 then elapsed = 0 end
  return period_ms - (elapsed % period_ms)
end

-- True when turning tribute off now gives up little of what was paid: the period ends within the margin, or its
-- end is unknown. An unknown end turns it off at once: waiting could let the server charge a new period.
function logic.period_ending(remaining, margin_ms)
  return remaining == nil or remaining <= margin_ms
end

-- What to do now: 'on', 'off' or nil (nothing). state holds:
--   mode      the effective mode
--   active    personal tribute is on
--   combat    the player is in combat
--   named     the player or the group's or raid's main assist targets a named NPC
--   ending    logic.period_ending for the current period
--   can_pay   the player has favour to pay for a period (false skips a turn-on the server would refuse)
function logic.decide(state)
  local mode, active = state.mode, state.active
  if mode == 'on' then
    if not active and state.can_pay then return 'on' end
  elseif mode == 'off' then
    if active and state.ending then return 'off' end
  elseif mode == 'forceoff' then
    if active then return 'off' end
  elseif mode == 'auto' or mode == 'named' then
    local wanted = state.combat and (mode == 'auto' or state.named)
    if wanted then
      if not active and state.can_pay then return 'on' end
    elseif active and state.ending then
      return 'off'
    end
  end
  return nil
end

return logic
