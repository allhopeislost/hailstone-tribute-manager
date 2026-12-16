# Tribute Manager

Turns your personal tribute on and off for you, by zone and by fight. Based on MacroQuest's
MQ2TributeManager, with one addition: every zone can have its own mode.

## Modes

| Mode | What it does |
|---|---|
| `manual` | Leaves tribute alone (the default). |
| `on` | Keeps tribute on. |
| `off` | Turns tribute off just before the paid period ends, so you are not charged again. |
| `forceoff` | Turns tribute off at once. The rest of the paid period is lost. |
| `auto` | On in combat. Out of combat, off just before the paid period ends. |
| `named` | On in combat with a named NPC (your target, or the group's or raid's main assist's target). Otherwise off just before the paid period ends. |

A zone with its own mode uses that. Other zones use the default mode.

## Window

`/tribman ui` shows or hides the window. It remembers whether it was open. The window shows:

- the zone, whether tribute is on, your favour, the active cost per period and how long the paid
  period still runs;
- the mode in use now, and whether it comes from the zone or the default;
- your chosen personal tribute benefits with their tier, and the guild's when it has any;
- a choice for this zone's mode (or `(default)`) and for the default mode;
- every zone setting, with a button to clear one;
- **Reload file**, **Turn off now** and **Tribute window** (opens the game's tribute benefit window). Turn off now turns tribute off at once, once. The script then does not
  turn it on again until you zone or change a mode.

## Commands

- `/tribman` or `/tribman show`: the mode in this zone, and whether tribute is on.
- `/tribman <mode>`: set the default mode.
- `/tribman zone <mode> [zone]`: set the mode for this zone, or for the named zone (its short name, like `poknowledge`).
- `/tribman zone clear [zone]`: the zone uses the default again.
- `/tribman list`: the default and every zone setting.
- `/tribman reload`: read the settings file again after you edited it.
- `/tribman ui`: show or hide the window.
- `/tribman help`: the commands.

## Settings file

One file per character: `scripts/config/tributemanager/<server>_<character>.lua`. You can edit it by hand and
then type `/tribman reload`. The commands above rewrite the file, so comments you add there are lost.

```lua
return {
  defaultMode = "manual",
  offMarginSeconds = 10,   -- turn off this many seconds before the period ends (2 to 120)
  periodSeconds = 600,     -- the server's tribute period (EQEmu: 10 minutes)
  retrySeconds = 60,       -- wait this long after the server refused a change
  showWindow = false,      -- the window is open
  zones = {
    poknowledge = "forceoff",
    gunthak = "named",
  },
}
```

## Good to know

- The time left and the active cost come from the client (`${Me.TributeTimer}`, `${Me.ActiveFavorCost}`). An
  older Hailstone without them shows the cost as unknown, and the script times the paid period itself from the
  moment it sees tribute turn on. If tribute was already on then, it does not know when the period ends, and a
  mode that waits for the end turns tribute off at once, so you are never charged for a period you did not want.
- Only personal tribute. Guild tribute is not touched.
- When tribute does not turn on (not enough favour), the script waits `retrySeconds` before it tries again.

## Install

Install it from Hailstone's Add-ons screen: paste `https://github.com/allhopeislost/hailstone-tribute-manager`.
Or put this repository's `tributemanager` folder in `scripts/lua/` and run `/lua run tributemanager`.
