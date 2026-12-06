# HealerMana

**Shows your group's healers' mana at the top of the screen.**

Every healer in your party or raid gets a tile with their class icon. The tile's fill drains as their mana drops, with the % in the middle and their name underneath. When someone drops below the low-mana threshold (25% by default), their tile gets bigger, turns red and pulses, so you know to slow down without looking at the raid frames.

A healer who sits down to drink gets a cup icon on their tile, so you know they're getting mana back.

Prefer plain text? `/hm style text` shows each healer's name and mana % instead.

Version 1.4.0 · Made for WoW Forever (interface 16001)

---

## Installing

1. Unzip the file.
2. Copy the **`HealerMana`** folder into:
   ```
   World of Warcraft\_forever_\Interface\AddOns\
   ```
   It should end up as `...\Interface\AddOns\HealerMana\HealerMana.toc`.
3. Start the game (or type `/reload`), and check that **HealerMana** is ticked in the AddOns list.

---

## Who counts as a healer

| Mode | Who's shown |
|---|---|
| `auto` (default) | Players with the Healer role. If nobody has a role set, every Priest, Druid, Shaman and Paladin. |
| `role` | Only players with the Healer role |
| `class` | Every Priest, Druid, Shaman and Paladin |

---

## Commands

| Command | What it does |
|---|---|
| `/hm` | Open the settings window (also in Options > AddOns > HealerMana). While it's open, you can drag the display to move it. If you're not in a group, it shows test healers so you can see what you're placing. |
| `/hm scale 120` | Overall size of the display, 50–200% |
| `/hm unlock` · `/hm lock` | Keep the display draggable with the settings closed, then lock it again |
| `/hm style tiles` · `text` | Class icon tiles (default) or plain text |
| `/hm tilesize 40` | Tile size in pixels. Low-mana tiles are 30% bigger. |
| `/hm low 30` | Set the low-mana threshold in % |
| `/hm size 14` | Font size for normal lines (text style) |
| `/hm lowsize 26` | Font size for low-mana lines (text style) |
| `/hm mode auto` · `role` · `class` | How healers are picked |
| `/hm self on` · `off` | Include yourself if you're a healer |
| `/hm solo on` · `off` | Show yourself when you're not in a group |
| `/hm pulse on` · `off` | Pulse low-mana names |
| `/hm drink on` · `off` | Show a cup on healers who are drinking (on by default) |
| `/hm test` | Show fake healers so you can preview the layout |
| `/hm reset` | Reset the position and all settings |

`/healermana` works too.
