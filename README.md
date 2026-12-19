# Tribute Manager

Tribute Manager controls personal tribute by zone and by fight. Keep tribute on in a raid zone, use it
only for named fights in a group zone, or stop paying for it in the Guild Lobby.

Open [the interactive preview](preview/index.html) in a browser to try the controls with sample data.
Changes there last until you refresh the page or choose **Reset sample**.

## Install

1. On Hailstone's login screen, open **Add-ons**.
2. Paste `https://github.com/allhopeislost/hailstone-tribute-manager` and press **Look**, then **Install**.
3. In game, type `/lua run tributemanager`.
4. Type **`/tribman`** to open **Zone rules**. Typing it again brings the manager back to that page.

To try a development build before release, replace steps 1 and 2 with a manual install. Copy the
`tributemanager` folder into Hailstone's `scripts/lua/` folder so the entry point is
`scripts/lua/tributemanager/init.lua`. Use one copy of the add-on at a time.

To start the script on login, open **Lua Scripts** in the EQ menu and turn on **Autorun** for
tributemanager. Each character keeps their own rules and last window visibility.

## Mini display

Click **Mini** in the title bar to keep tribute status, the current zone and its effective mode on screen.
While tribute is active, the timer and bar show the paid time remaining. A missing timer reads **–:––**.
Switching views leaves tribute and your rules unchanged. The script remembers the view for this character.

The readout fades under your pointer and lets clicks reach items behind it. Only the narrow strip on the
right takes clicks. Drag the six dots to move Mini. Click the diagonal arrow to expand with your filters
intact, or type `/tribman` to see all rules again. Use `/tribman ui` to hide or show the current display.

In the [Mini preview](preview/index.html#mini), drag the display over a sample inventory slot and select
the item through the readout.

## Zone rules

- Under **Current zone**, choose a mode to create or change a rule where you are. Choose **Use default**
  to remove the rule. **Default mode** applies to every zone without its own rule.
- Use **Add rule** to enter another zone's short name and mode. The add-on cannot check whether that zone
  exists on your server. It learns the full name when you visit and keeps it on the next settings save.
- Search by full or short name, filter by mode, or click **Zone** to reverse the order. The current
  rule stays at the top when it matches. **Clear** resets both filters.
- Edit a mode directly in its row. The **×** on a row removes that rule and restores the default.
  Changes take effect immediately. **Done** closes the manager.
- **Reload file** reads this character's settings again after a manual edit. The file lives in
  `scripts/config/tributemanager/` under the server and character names.

## Personal tribute

The sidebar shows your favour, cost per period and time left or the next period. A value the client
cannot report appears as **Unknown**. **Turn off now** gives up the rest of the paid period without
changing your rules. It pauses automatic activation until you change zones or change the current rule.
Editing another zone leaves the pause in place.

**Benefits** lists the chosen personal and guild benefits. Only personal tribute follows these rules.
**Tribute window** opens the game's own window.

| Mode | Command value | What happens |
|---|---|---|
| Manual | `manual` | You control tribute yourself. This is the starting default. |
| Always on | `on` | Keeps tribute on while you have favour. |
| Off at renewal | `off` | Turns tribute off just before the next charge. |
| Force off | `forceoff` | Turns tribute off immediately, giving up the remaining paid time. |
| In combat | `auto` | Turns tribute on when you fight. |
| Named only | `named` | Turns tribute on when you fight a named NPC. |

The two combat modes turn tribute off just before renewal once the fight no longer qualifies.
If the time left is unknown, the add-on switches off immediately to avoid another charge.

## Commands

| Command | Action |
|---|---|
| `/tribman` | Open the manager on Zone rules. |
| `/tribman ui` | Toggle the window. |
| `/tribman show` | Print current status in chat. |
| `/tribman list` | List the default and all zone rules in chat. |
| `/tribman zone named` | Use Named only in the current zone. |
| `/tribman zone off guildlobby` | Set another zone by short name. |
| `/tribman zone clear [zone]` | Remove a rule. Omit the short name for the current zone. |
| `/tribman auto` | Set the default to In combat. |
| `/tribman reload` | Read the settings file again. |
| `/tribman help` | Show the command list. |

Run `lua tests/run.lua` from the repository root with Lua 5.4 or 5.5 for the offline tests.
