# HealerMana

**Shows your group's healers' mana at the top of the screen.**

Every healer in your party or raid gets a line with their mana %. When someone drops below the low-mana threshold (25% by default), their line gets big, red and pulses, so you know to slow down without looking at the raid frames.

Version 1.0.0 · Made for WoW Forever (interface 16001)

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
| `/hm` | Open the settings window (also in Options > AddOns > HealerMana) |
| `/hm unlock` · `/hm lock` | Unlock the bar so you can drag it, then lock it again |
| `/hm low 30` | Set the low-mana threshold in % |
| `/hm size 14` | Font size for normal lines |
| `/hm lowsize 26` | Font size for low-mana lines |
| `/hm mode auto` · `role` · `class` | How healers are picked |
| `/hm self on` · `off` | Include yourself if you're a healer |
| `/hm solo on` · `off` | Show yourself when you're not in a group |
| `/hm pulse on` · `off` | Pulse low-mana names |
| `/hm test` | Show fake healers so you can preview the layout |
| `/hm reset` | Reset the position and all settings |

`/healermana` works too.
