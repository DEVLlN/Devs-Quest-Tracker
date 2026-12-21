# DeV's Better Map and Quest Tracker

An unofficial fork of [Questie](https://github.com/Questie/Questie) for WoW Forever 1.60.1 with an integrated world map, minimap markers and a customizable quest tracker.

## Install on WoW Forever

1. Install [DeV's Better Map and Quest Tracker on CurseForge](https://www.curseforge.com/wow/addons/devs-quest-tracker) or download the installable `DevsQuestTracker-12.15.5.zip` from the [GitHub release](https://github.com/DEVLlN/Devs-Quest-Tracker/releases/tag/v12.15.5). For manual installation, extract the `DevsQuestTracker` folder into `World of Warcraft/_forever_/Interface/AddOns/`.
2. Install [QuestieDB](https://github.com/Questie/QuestieDB/releases) separately if your addon manager hasn't installed it. Disable stock Questie and OpenMap before enabling this fork.
3. Open **Map → Icons** for world map and minimap markers. Use `/dbm` for map settings and `/devstracker settings` for tracker options.

To bring over existing Questie or OpenMap settings, exit WoW after extracting the ZIP and run `Import-PreviousSettings.cmd` from the installed `DevsQuestTracker` folder before your first login with the fork. It imports missing account and character settings from the old addons and keeps any settings the fork has already saved. Disable stock Questie and OpenMap when you enable the fork.

## What's new in 12.15.5

### Minimap and world map

- Gold arrows point to nearby markers above you. Blue arrows point to markers below you. When the terrain data cannot distinguish the floors, the arrow stays hidden. This works on both maps for supported quest, service, travel, waypoint and RareScanner pins.
- Flight masters can now appear on the minimap with faction colors and discovery icons. Open **Map → Icons → Flight masters → ShortestPathForever** to adjust visibility and size. If Blizzard's flight master tracking is active, it takes priority. Turn it off to see the addon's markers.
- Set minimap icon sizes independently of the world map for RareScanner rares, treasures and events, and Shortest Path Forever transport markers. Adjust sizes from 50% to 200% in **Map → Icons**.

### Performance settings

- Removed the map FPS limiter. Opening the map, running a benchmark and logging out now leave your FPS and VSync settings alone.

## Tracker changes

- Quest titles and objectives wrap. The auto-width slider goes down to 5%.
- Quest focus buttons scale independently up to 200%. Quest item buttons appear on the right.
- The optional Classic header fills the tracker width and scales with the font, including the settings and minimize buttons. The question mark can be hidden or faded until hover.
- The tracker can open the current zone and collapse other zone groups. Pinned quests stay at the top, with completed quests grouped below when **Group Completed Quests** is enabled.
- Ctrl-right-click a quest in the tracker to pin or unpin it. The shortcut is configurable under Tracker. If automatic pinning is enabled, focusing a quest also puts it in the pinned group until you clear focus. A manual pin survives that change.
- **Combat Category Toggles (Beta)** allows the tracker to refresh quest rows and expand or collapse groups during combat when possible. Quest-item buttons dim until combat ends.
- Shortest Path Forever's attached tracker follows the quest tracker when it moves or resizes.

## Build from source

Clone the repository with Git and run `python -X utf8 build.py --standalone --forever --release --version 12.15.5`. The installable ZIP is under `releases/`.

Credit for the original addon goes to the Questie team and contributors. See [LICENSE.md](LICENSE.md) for the upstream licensing terms and [gpl-3.0.md](gpl-3.0.md) for the GPLv3 license text. Third-party notices remain with their respective files.

The elevation index is derived from [Shortest Path Forever 1.59.5](https://github.com/cjber/shortest-path-forever) by cjber, including spawn heights from [CMaNGOS classic-db](https://github.com/cmangos/classic-db). See [the data credits](BetterMap/LICENSES/Elevation.md). To rebuild the index, run `python cli/build_floor_index.py <ShortestPathForever-folder>` before packaging.
