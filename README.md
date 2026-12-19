# Tribute Manager

Tribute costs favour for as long as it is on. Tribute Manager turns your personal tribute on and off for you,
so you only pay for it where you want it. For example: always on in a raid zone, only during fights with a named
monster in a group zone, and off in the Guild Lobby.

## Install

1. On Hailstone's login screen, open **Add-ons**.
2. Paste `https://github.com/allhopeislost/hailstone-tribute-manager` and press **Look**, then **Install**.
3. In the game, type `/lua run tributemanager` to start it.
4. Type `/tribman` to open the window.

To have it start by itself each time a character logs in, open **Lua Scripts** in the EQ menu and turn on
**Autorun** for tributemanager. Do this once for each character.

## The window

- **Zone rules**: the zones you gave their own setting. Search them, change a setting in the list, or click
  **x** to remove one. **Add rule** adds a zone by its short name, such as `guildlobby`.
- **Current zone**: the setting for the zone you are in. **Use default** removes its rule.
- **Default mode**: the setting for every zone without its own rule.
- **Turn off now**: turns tribute off right away. It stays off until you change zones or change the setting.
- **Tribute window**: opens the game's own tribute window.
- **Mini**: a small display with tribute, the zone and its setting. You can click straight through it to
  whatever is under it. Drag the dots on its right side to move it, and click the arrow to open the full
  window again.

## The settings

| Setting | What happens |
|---|---|
| Manual (`manual`) | Nothing. You turn tribute on and off yourself. This is how it starts. |
| Always on (`on`) | Tribute stays on. |
| Off at renewal (`off`) | Tribute goes off at the end of the time you already paid for. |
| Force off (`forceoff`) | Tribute goes off right away. The time you already paid for is lost. |
| In combat (`auto`) | Tribute turns on when you fight. |
| Named only (`named`) | Tribute turns on when you fight a named monster. |

With In combat and Named only, tribute goes off again after the fight, at the end of the time you already paid
for. So you are not charged again after the fight.

## Commands

You can also type these in chat instead of using the window.

- `/tribman`: open the window.
- `/tribman ui`: show or hide the window.
- `/tribman show`: show your tribute and this zone's setting in chat.
- `/tribman zone named`: give the zone you are in its own setting (here: Named only).
- `/tribman auto`: change the default setting (here: In combat).
- `/tribman help`: show all commands.

## Good to know

- This add-on only handles your personal tribute, not guild tribute.
- Your settings are saved per character.
- If you do not have enough favour, it waits a minute and then tries again.
