# Changelog

## v1.0.0

First release.

- Crafting cooldowns on the Titan bar: the next one with its icon and time left, green when ready, "+1" when more
  are ready, an alt's first name on an alt's cooldown.
- A tooltip with every character's cooldowns, in class colour, with the time left, when each is ready, and the
  reagents each character has in bags and bank.
- A chat line and a short sound when a cooldown comes ready, including one that came ready while logged out; one line
  at login listing everything ready; an optional heads-up 15 minutes or an hour before, and an optional taskbar flash.
  Messages wait until a fight is over.
- Mooncloth, the transmutes as one shared line, Iron to Gold and Mithril to Truesilver (unticked at first), the Salt
  Shaker, the Snowmaster 9000 and Dedicated Study, at their Forever lengths.
- New cooldowns are picked up in play: a recipe the profession window shows on cooldown, or a spell that starts one
  of 6 hours or more.
- Left-click opens the recipe that is ready, the transmute made last for the transmutes.
- Options in Titan's right-click menu, kept for all characters: messages, sound, taskbar flash, login reminder,
  heads-up, only this character, cooldowns to show, forget a character.
- Waits out combat, boss fights and battlegrounds, where the game hides cooldowns; ignores the moment of "no
  cooldown" the game reports on some zone changes; reads cooldowns begun before the session right, though the game
  reports their start 2^32 ms late.
