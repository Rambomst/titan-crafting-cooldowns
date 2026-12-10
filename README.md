# Titan Panel [Crafting Cooldowns]

Your crafting cooldowns on the Titan Panel bar, for World of Warcraft: Forever: Mooncloth, the transmutes, the Salt
Shaker, the Snowmaster 9000 and Dedicated Study, for every character on your account, with a reminder when one is
ready.

## What it shows

The bar names your next cooldown with its icon and the time left: **Mooncloth 3d 4h**. When one is ready the text
turns green: **Mooncloth ready**, or **Mooncloth ready +1** when another is ready too. Another character's cooldown
carries that character's first name: **Mooncloth ready (Mira)**.

Hover it for every character's cooldowns, each character in its class colour, with the time left and the day and
time each one is ready. Under each cooldown is what that character had of its reagents in bags and bank when you last
played it, **Felcloth 6/2**, green when there is enough for a craft and red when there is not.

## Reminders

- When a cooldown comes ready, one line in chat says so, with a short sound:

      Crafting Cooldowns: Mooncloth is ready.

  Once per cooldown, including one that came ready while you were logged out.
- At login, one line lists everything ready and still unused, on every character:

      Crafting Cooldowns: Ready now: Mooncloth, Salt Shaker (Mira Vale).

- Optional: a heads-up 15 minutes or an hour before a cooldown is ready, and a flash of the game's taskbar icon.
- Messages wait until a fight is over.

## What it tracks

| Cooldown | Profession | Length on Forever |
|---|---|---|
| Mooncloth | Tailoring | 95 hours |
| Transmute: Arcanite, Transmute: Legionite | Alchemy | 47 hours |
| The elemental transmutes | Alchemy | 23 hours |
| Transmute: Iron to Gold, Transmute: Mithril to Truesilver | Alchemy | 1 hour each |
| Salt Shaker | Leatherworking | 71 hours |
| Snowmaster 9000 | Engineering | 23 hours |
| Dedicated Study | Legacy talent | 23 hours |

Arcanite, Legionite and the elemental transmutes share one timer in the game, so they show as one line, Transmute.
Iron to Gold and Mithril to Truesilver each have their own hour and start unticked under **Cooldowns to show**.
Forever runs each of these an hour shorter than the original game did.

Cooldowns Forever adds later are picked up as you play: a recipe your profession window shows on cooldown, or a spell
of yours that starts a cooldown of 6 hours or more, is tracked from then on, and a chat line says so.

## Getting started

Log in on each crafter and open the profession that has the cooldown once: Tailoring for Mooncloth, Alchemy for
transmutes. From then on every character's timers keep counting while you play the others, and a craft starts its
timer the moment you make it. The Salt Shaker and the Snowmaster 9000 are read from your bags, and Dedicated Study
from your spell book.

## Clicks

- **Left-click**: open the recipe that is ready, or your next one. For the transmutes, the one you made last.
- **Right-click**: Titan's menu, with
  - **Chat message when one is ready**, **Sound when one is ready**, **Flash the taskbar icon when one is ready**
  - **Remind at login while one is ready**
  - **Heads-up before one is ready**: off, 15 minutes or 1 hour before
  - **Only this character**: hide the others' cooldowns, and their messages
  - **Cooldowns to show**: tick the ones you want
  - **Forget a character**: drop a character you deleted or that dropped the profession. One you forget comes back,
    with what it still knows, the next time it logs in.
  - Titan's usual options: show the icon, the label and coloured text, right side, and hide.

The options hold for all your characters.

## Notes

- In combat, boss fights and battlegrounds the game hides cooldowns from addons. The plugin reads them again once that
  ends, and a cooldown with time left never turns ready early because of a zone change.
- The first time it loads, the plugin goes on your first Titan bar. After that it stays where you put it, and Titan's
  menus can move or hide it like any plugin.
- Needs Titan Panel 9.3.7 or later.

## Install

Install it from [CurseForge](https://www.curseforge.com/wow/addons/titan-panel-crafting-cooldowns) or
[Wago Addons](https://addons.wago.io/addons/titan-panel-crafting-cooldowns), by hand or with an addon manager, or
extract the zip from the newest
[release](https://github.com/Rambomst/titan-crafting-cooldowns/releases) into
`World of Warcraft/_forever_/Interface/AddOns`, next to Titan Panel.

## Bugs and ideas

Report them as an [issue](https://github.com/Rambomst/titan-crafting-cooldowns/issues), with the cooldown and what
the plugin showed.

## Support

If it saves you a forgotten Mooncloth and you'd like to say thanks, you can
[buy me a coffee on Ko-fi](https://ko-fi.com/ram01). It's free either way.

## Tests

`tests/run.sh` runs the scenarios on forever_sim, the headless Forever client from cjber/forever-core, with the real
Titan Panel (fetched at test time). The cooldown APIs are answered from a small model in the test file.

## License

MIT. See `LICENSE`.
