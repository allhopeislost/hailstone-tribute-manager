# Tribute Manager

Tribute costs favour for as long as it is on. Tribute Manager turns your personal tribute on and off for you,
so you only pay for it where you want it.

You choose a setting for each zone. For example: always on in a raid zone, only during fights with a named
monster in a group zone, and off in the Guild Lobby.

## Install

1. On Hailstone's login screen, open **Add-ons**.
2. Paste `https://github.com/allhopeislost/hailstone-tribute-manager` and press **Look**, then **Install**.
3. In the game, type `/lua run tributemanager` to start it.
4. Type `/tribman ui` to open the window.

To have it start by itself each time a character logs in, open **Lua Scripts** in the EQ menu and turn on
**Autorun** for tributemanager. Do this once for each character.

## The window

- At the top you see your zone, whether tribute is on, your favour, what tribute costs, and how long the time
  you paid for still lasts.
- **This zone**: the setting for the zone you are in.
- **Default**: the setting for every zone you did not set yourself.
- **Zone settings**: the zones you gave their own setting. Click **x** to remove one.
- **Turn off now**: turns tribute off right away.
- **Tribute window**: opens the game's own tribute window.

## The settings

| Setting | What happens |
|---|---|
| `manual` | Nothing. You turn tribute on and off yourself. This is how it starts. |
| `on` | Tribute stays on. |
| `off` | Tribute goes off at the end of the time you already paid for. |
| `forceoff` | Tribute goes off right away. |
| `auto` | Tribute turns on when you fight. |
| `named` | Tribute turns on when you fight a named monster. |

With `auto` and `named`, tribute goes off again after the fight, at the end of the time you already paid
for. So you are not charged again after the fight.

## Commands

You can also type these in chat instead of using the window.

- `/tribman ui`: open or close the window.
- `/tribman zone named`: give the zone you are in its own setting (here: `named`).
- `/tribman auto`: change the default setting (here: `auto`).
- `/tribman help`: show all commands.

## Good to know

- This add-on only handles your personal tribute, not guild tribute.
- Your settings are saved per character.
- If you do not have enough favour, it waits a minute and then tries again.
