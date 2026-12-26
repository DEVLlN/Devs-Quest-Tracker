-- Latest Forever update notes for /dbm news.
local _, ns = ...

ns.MapChangelog = {
    { version = "v12.15.24", date = "2026-12-26", heads = { [1] = "Navigation markers" }, items = {
        "Matching waypoints and unnumbered Shortest Path destinations now give way to a visible Polestar target on the world map.",
        "Accepting a quest while Polestar navigation is preferred no longer starts a second route between guide steps.",
    } },
    { version = "v12.15.23", date = "2026-12-26", heads = { [1] = "Polestar quest areas" }, items = {
        "When Polestar draws a matching quest area, DeV's hides its duplicate shading on that map. The world map and minimap adapt independently.",
    } },
    { version = "v12.15.22", date = "2026-12-26", heads = { [1] = "Polestar quest highlights" }, items = {
        "The map, minimap, quest log and tracker highlight the current Polestar quest when it is in your log. Your selection takes priority.",
        "With Polestar navigation, click a world map quest to inspect it or Shift-click to route. You can turn off Highlight Polestar Quest in Tracker settings.",
    } },
    { version = "v12.15.21", date = "2026-12-26", heads = { [1] = "Polestar" }, items = {
        "Polestar turn-ins and navigation are now on by default when available. You can change either option in Tracker settings.",
        "When the Polestar arrow is hidden or cannot route, Shortest Path Forever can take over.",
    } },
    { version = "v12.15.20", date = "2026-12-26", heads = { [1] = "Tracker and Polestar" }, items = {
        "The last tracker row keeps its full height while text loads, including collapsed headers such as Camping +.",
        "Polestar Turn-Ins shows the active guide's planned step below ready quests. Amber marks missed, skipped or unplanned hand-ins.",
        "Enable Prefer Polestar Navigation in Tracker settings for quest and recipe routes. Shortest Path Forever remains the default when both are available.",
        "Accepting a quest leaves active Polestar guidance alone. Shift-clicks across stitched zones now support Polestar map planning.",
    } },
    { version = "v12.15.19", date = "2026-12-26", heads = { [1] = "Quest tracker" }, items = {
        "The optional distance display now points in the correct compass direction.",
        "Objective text wraps to the actual tracker width and leaves room for quest items.",
        "Quest item buttons clear stale range dots and handle missing bag counts during updates.",
        "Removed repeated words from tracker settings and the toggle key binding.",
    } },
    { version = "v12.15.18", date = "2026-12-26", heads = { [1] = "Map icons" }, items = {
        "Addon markers keep their chosen size after a redraw. Enlarged minimap markers can be resized back to normal.",
        "Hiding and showing a minimap marker preserves its original click and hover behavior.",
        "Optional world map copies of minimap markers clear when switching to a separate map such as Zephras Isle.",
    } },
    { version = "v12.15.17", date = "2026-12-23", heads = { [1] = "Zephras Isle" }, items = {
        "Zephras Isle now respects world map icon visibility and size settings for RareScanner and other supported addon markers.",
    } },
    { version = "v12.15.16", date = "2026-12-21", heads = { [1] = "Map icons" }, items = {
        "Choose world map and minimap visibility and sizes independently for more Blizzard, Better Map and detected addon markers. Expand a row to change sizes.",
        "Optional copies start off. Open the world map to discover locations. Protected markers and tracking filters without editable artwork have limited controls.",
    } },
    { version = "v12.15.15", date = "2026-12-21", heads = { [1] = "Map icons" }, items = {
        "RareScanner icon styles and Shortest Path Forever transport markers now have separate world map and minimap checkboxes. Use the arrow to adjust sizes.",
    } },
    { version = "v12.15.14", date = "2026-12-21", heads = { [1] = "Minimap" }, items = {
        "Minimap quest givers and turn-ins now use only Blizzard's elevation arrows. World map arrows are unchanged.",
    } },
    { version = "v12.15.13", date = "2026-12-21", heads = { [1] = "World map" }, items = {
        "Outside combat, Escape closes the world map without interrupting your current action.",
    } },
    { version = "v12.15.12", date = "2026-12-21", heads = { [1] = "Quest areas" }, items = {
        "Selecting a quest from the tracker or minimap updates its blue objective area without starting a route.",
        "Other active areas dim while a quest is highlighted. North-up minimaps show the selected area when the game supplies a shape.",
    } },
    { version = "v12.15.11", date = "2026-12-21", heads = { [1] = "Tracker" }, items = {
        "Ctrl-click a tracker or minimap quest icon to pin or unpin it without changing selection.",
        "Auto-Pin Selected Quests is off by default and separate from Auto-Pin Tracked Quests.",
    } },
    { version = "v12.15.10", date = "2026-12-21", heads = { [1] = "Minimap" }, items = {
        "Turn-in question marks now use your minimap size when a world map pin is reused or resized.",
    } },
    { version = "v12.15.9", date = "2026-12-21", heads = { [1] = "Minimap quests" }, items = {
        "Click a minimap quest icon to select the quest. Click an available quest to preview it.",
        "Shift-click to route to the exact minimap icon with Shortest Path Forever, including quest givers and turn-ins.",
    } },
    { version = "v12.15.8", date = "2026-12-21", heads = { [1] = "Quest tracker" }, items = {
        "Click a tracker icon to select or deselect the quest without starting a route.",
        "Shift-click the icon to select the quest and route to its nearest objective or turn-in with Shortest Path Forever.",
        "Pinned quests move to Completed Quests when ready for turn-in.",
    } },
    { version = "v12.15.7", date = "2026-12-21", heads = { [1] = "Quest tracker" }, items = {
        "Pinned quests now move to Completed Quests when ready for turn-in. Your navigation focus stays active.",
    } },
    { version = "v12.15.6", date = "2026-12-21", heads = { [1] = "Fishing" }, items = {
        "The map now shows Fishing 225 for Riverglades and 425 for Mount Hyjal.",
        "Shen'dralas shows a catch reported at 281. Fish may still get away at that skill.",
    } },
}
