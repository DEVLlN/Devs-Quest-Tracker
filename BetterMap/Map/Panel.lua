--------------------------------------------------------------------------------
-- The map button opens unified settings. Right-click opens map tools.

local _, ns = ...
local mod = ns:GetModule("worldmap")
local optionsEngine = QuestieLoader:ImportModule("QuestieOptionsEngine")
local utils = QuestieLoader:ImportModule("TrackerUtils")
local S = ns.MapStitch
local L = ns.L

local d = mod.defaults
d.menuPos = false               -- { left, top, screen = true } on the screen once dragged (one on the map, from before: dropped)
d.menuOpen = false
d.menuWidth = 700             -- floating map tools width
d.favorites = {}                -- action and row ids, in the order they were starred: a button each on the map
d.trayOpen = true               -- the favourites' row shown (the arrow beside the OpenMap button folds it)
d.trayStarted = false           -- the first favourites given, once (a fresh install's, or one with none yet)
d.tabRail = true                -- the OpenMap button and the favourites as tabs at the window's edge (off: a row in its bottom-left corner)
d.mapButtons = true             -- the OpenMap button and the favourites on the map at all (off: none; /devsmap opens the menu)
local TRAY_START = { "find", "pin", "quill" }

local map, sc, menu, toggle, trayArrow, favBar, tiles
local toolbar, toolbarEnd
local shortcutsPanel, ToggleShortcuts, iconPanel
local PlaceToolbar, RefreshToolbarSelection
local W, PAD = 700, 16
local MIN_W, MAX_W = 500, 1100
local PAD_ABOVE = 56            -- the controller view: the menu's bottom, over the OpenMap button (Place)
local BAR_X, BAR_Y = 14, 14     -- the OpenMap button's corner: the map's bottom left (room for its slot's frame)
local TOGGLE = 36               -- the OpenMap button (an action button's size)
local FAV = 30                  -- a favourite's button
local TILE_H = 60               -- an action's tile in the menu (room for a label on two lines)
local EDGE = { 0.49, 0.34, 0.17 }
local LIT = { 1, 0.81, 0.34 }
local TILE_FACE = { 0.24, 0.15, 0.077 }
local TILE_ACTIVE = { 0.47, 0.22, 0.073 }

local function Shade(texture, r, g, b)
    texture:SetColorTexture(r, g, b, 1)
    if texture.SetGradient and CreateColor then
        texture:SetGradient("VERTICAL", CreateColor(r * 0.44, g * 0.44, b * 0.44, 1), CreateColor(r, g, b, 1))
    end
end
local STAR = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1"   -- (the raid marker's star: every client has it)

local function HasAtlas(name)
	return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) and true or false
end

-- Blizzard's icons for the menu (an atlas this client lacks falls back to the texture: S.Look).
-- Returns whether it's a square spell icon (framed like an action button) or a map symbol.
local function Icon(name) return { texture = "Interface\\Icons\\" .. name, icon = true } end
-- Find me's icon: the crosshair, or your own arrow (the minimap's) while Follow mode is on
local FIND_ICON = Icon("Ability_Hunter_SniperShot")   -- (a crosshair)
local FOLLOW_ICON = { texture = "Interface\\Minimap\\MinimapArrow", scale = 1.25 }   -- (turned as you face: FindMeTurn)
local function FindMeIcon() return mod.FollowHere and mod.FollowHere() and FOLLOW_ICON or FIND_ICON end
local function SetIcon(tex, look)
	S.Look(tex, look)
	local atlas = look.atlas and (not C_Texture or not C_Texture.GetAtlasInfo or C_Texture.GetAtlasInfo(look.atlas))
	local square = look.icon and not atlas
	if square then tex:SetTexCoord(0.08, 0.92, 0.08, 0.92) end   -- (the spell icons' own frame cut off)
	return square and true or false
end
-- OpenMap's own icon (tools/icon/build.py), framed and trimmed as a spell icon is
local DEVSBETTERMAP_ICON = { texture = ns.Media.path .. "Textures\\OpenMapIcon", icon = true }
-- the map's terrain view (Blizzard's own icon, as the Minimap detail setting uses)
local TERRAIN_ICON = Icon("Spell_Nature_FarSight")
-- ... offered where the imagery has its smaller copies to reach the whole-world view (WoW Forever's)
local TERRAIN = ns.MapMinimapLOD and true or false

-- Blizzard's action-button frame round `tex` (`size` square): this client's, with its rounded
-- mask on the icon, else the classic slot's
local FRAME_ATLAS = "UI-HUD-ActionBar-IconFrame"
local function IconBorder(owner, tex, size, classic)
	local border = owner:CreateTexture(nil, "OVERLAY")
	if not classic and HasAtlas(FRAME_ATLAS) then
		border:SetAtlas(FRAME_ATLAS)
		border:SetAllPoints(tex)
		if HasAtlas(FRAME_ATLAS .. "-Mask") then
			local mask = owner:CreateMaskTexture()
			mask:SetAtlas(FRAME_ATLAS .. "-Mask")
			mask:SetAllPoints(tex)
			tex:AddMaskTexture(mask)
		end
	else
		border:SetTexture("Interface\\Buttons\\UI-Quickslot2")
		local o = size * 14 / 36                -- (the slot art: 64 px round a 36 px button)
		border:SetPoint("TOPLEFT", tex, "TOPLEFT", -o, o)
		border:SetPoint("BOTTOMRIGHT", tex, "BOTTOMRIGHT", o, -o)
	end
	return border
end

-- an icon in that frame, on a dark slot (a map symbol sits a little smaller, in the middle);
-- place it by icon.slot
local function FramedIcon(owner, size, classic)
	local slot = owner:CreateTexture(nil, "BACKGROUND", nil, 1)
	slot:SetSize(size, size)
	slot:SetColorTexture(0, 0, 0, 0.6)
	local icon = owner:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("CENTER", slot)
	icon.slot, icon.size = slot, size
	IconBorder(owner, slot, size, classic)
	return icon
end

local lastFindFacing
local function ShowIcon(icon, look)
    lastFindFacing = nil
	local square = SetIcon(icon, look)
	icon.square = square                        -- (a square picture fills a tab's face: FaceSideTab)
	local s = square and icon.size or math.floor(icon.size * (look.scale or 0.78) + 0.5)   -- (look.scale: a picture's own size)
	icon:SetSize(s, s)
end

-- a tooltip line's keys in gold, the text before its colon ("Shift-right-click: take it off the map")
local function GoldKeys(line)
	local key, rest = line:match("^(.-)([:：].*)$")
	if not key or key == "" then return line end
	return "|cffffd100" .. key .. "|r" .. rest
end
ns.GoldKeys = GoldKeys   -- (the map pins' tooltips too: Pins.lua, Nav.lua)

-- a button's right-click line, for its tooltip: "Right-click: <what it does>", the key in gold (API.lua)
function mod.RightClickTip(text) return GoldKeys(L["Right-click: %s"]:format(text)) end

local function Tip(owner, anchor, title, ...)
	GameTooltip:SetOwner(owner, anchor)
	GameTooltip:AddLine(title, LIT[1], LIT[2], 0)
	for i = 1, select("#", ...) do
		local line = select(i, ...)
		if line then GameTooltip:AddLine(line[1], line[2] or 1, line[3] or 1, line[4] or 1, true) end
	end
	GameTooltip:Show()
end

--------------------------------------------------------------------------------
-- The quest log beside the map (Blizzard's side panel): opened and closed as its own
-- button does, never in combat (it lays the window out again)
--------------------------------------------------------------------------------

-- PadView.lua's controller view on: what would change Blizzard's map or its quest log from here (OpenMap's
-- code, which taints the Gamepad UI) isn't offered, and the menu stays off Escape's list (UISpecialFrames,
-- read by the Gamepad UI's own closing of windows)
local function PadView() return mod.PadViewOn and mod.PadViewOn() or false end

local function QuestLogShown()
	if map.IsSidePanelShown then return map:IsSidePanelShown() and true or false end
	return map.QuestLog and map.QuestLog:IsShown() or false
end

local function ToggleQuestLog()
	if PadView() then
		ns:Print(L["With the controller, the D-pad's right opens the quest log."])
		return
	end
	if InCombatLockdown() then
		ns:Print(L["The quest log can't be opened or closed in combat."])
		return
	end
	-- (full screen: Blizzard's toggle would leave it; Window.lua shows it over the map instead)
	if mod.MaxQuestLog and mod.MaxQuestLog() then mod.ToggleMaxQuestLog() return end
	map:HandleUserActionToggleSidePanel()
	if map.SidePanelToggle and map.SidePanelToggle.Refresh then map.SidePanelToggle:Refresh() end
end

--------------------------------------------------------------------------------
-- What the menu offers
--------------------------------------------------------------------------------

-- the actions: { label, id =, icon =, tip =, run = fn(mouseButton), lit = fn (optional: it's on),
-- right = true (it takes right-clicks itself), grey = fn (optional: its icon greyed, as a setting's off) }
local function Actions()
	local list = {
		{ L["Find me"], id = "find", icon = FindMeIcon(),   -- (a crosshair; your arrow in Follow mode)
			 tip = L["Glide to where you are. Middle-click the map to center on you at the current zoom."],
			run = function(button)   -- (right-click: Follow mode on or off, WorldMap.lua)
				if button ~= "RightButton" then return mod:FindMe() end
				if not (mod.FollowInDungeon and mod.FollowInDungeon()) then mod:ToggleFollow() end
			end, right = true,
			lit = function() return mod.Following and mod.Following() or false end,   -- (lit while the map follows you)
			rightTip = function()   -- (a grey line under its tip; none in a dungeon)
				if not (mod.FollowInDungeon and mod.FollowInDungeon()) then return mod.RightClickTip(L["toggle follow mode"]) end
			end },
		{ L["Drop a pin"], id = "pin", icon = { atlas = "Waypoint-MapPin-Tracked", texture = "Interface\\Icons\\INV_Misc_Map_01" },
			tip = L["Click, then click the map to add a map pin, with a note if you like (Ctrl-click the map does it any time). Right-click: stop following the waypoint."],
			run = function(button)
				if button == "RightButton" then
					mod.SetPinMode(false)
					if mod.ClearPin then mod.ClearPin() end
				else
					mod.SetPinMode(not mod.PinMode())
				end
			end,
			lit = function() return mod.PinMode() end, right = true },
		{ L["Pins"], id = "pins", icon = Icon("INV_Misc_Map_01"),
			tip = L["Every map pin: go to one, share them, or add pins from a code someone gave you. Right-click: hide your pins on the map (this goes grey) or show them again."],
			run = function(button)
				if button == "RightButton" then mod.SetPinsHidden(not mod.PinsHidden()) else mod:TogglePins() end
			end,
			lit = function() return mod.PinsShown and mod.PinsShown() end, right = true,
			grey = function() return mod.PinsHidden and mod.PinsHidden() end },
		{ L["Quill"], id = "quill", icon = Icon("INV_Feather_04"),
			tip = L["Draw on the map in ink: lines, arrows, rings and raid marks, kept for you. A map pin's card can draw on that pin."],
			run = function() if mod.ToggleSketch then mod:ToggleSketch() end end, lit = function() return mod.IsSketching and mod:IsSketching() end },
	}
	if ns.Client == "Forever" then
		table.insert(list, 2, { L["Hearthstone"], id = "hearthstone", icon = Icon("INV_Misc_Rune_01"),
			tip = mod.HearthstoneTip, run = function() mod:FindHearthstone() end })
	end
	if map and map.HandleUserActionToggleSidePanel then
		list[#list + 1] = { L["Quest log"], id = "questlog", icon = Icon("INV_Misc_Book_08"),
			tip = L["Show or hide the quest log beside the map, for more room for the map."],
			run = ToggleQuestLog, lit = QuestLogShown }
	end
	list[#list + 1] = { L["Report a problem"], id = "report", icon = Icon("INV_Misc_Note_01"),
		tip = L["DeV’s World Map is in beta: draw on the map where something looks wrong (a dungeon's map too) and tell us about it."],
		run = function() mod:ToggleReport() end, lit = function() return mod.IsReporting and mod.IsReporting() end }
    list[#list + 1] = { L["Map Icons"], id = "mapIcons", icon = Icon("INV_Misc_Map_01"),
        run = function()
            mod.CloseMenu()
            ns.OpenOptions("icons")
        end }
    list[#list + 1] = { L["Settings"], id = "settings", icon = Icon("INV_Misc_Gear_01"),
        run = function()
            mod.CloseMenu()
            ns.OpenOptions("map")
        end }
	return list
end

-- for PadView.lua: the menu built on Blizzard's map while the controller view is on (its SetupPanel)
function mod.PanelBuilt() return menu ~= nil end

-- the checklist: { header, tab = } or { label, get, set, id = a name for it that doesn't change
-- (favourites), icon = }
local function MapToggle(key)
    if key == "explore" then return mod.ExploreEnabled, mod.SetExploreEnabled end
	return function() return mod.db[key] end, function(value) mod.db[key] = value mod:Refresh() end
end

local function Rows()
	local db = mod.db
	local function row(label, id, icon, get, set) return { label, get, set, id = id, icon = icon } end
	local function optRow(label, key, icon)
        local get, set = MapToggle(key)
        if key == "flight" then
            get = function() return ns.MapIcons.WorldServiceVisible("flight", "Flight Master", true) end
            set = function(v) ns.MapIcons.SetWorldServiceVisible("flight", "Flight Master", true, v) end
        end
        return row(label, key, icon, get, set)
    end
	local faction = ns.Safe.Call(UnitFactionGroup, "player")
	local rows = {
		-- on the map
		{ L["Places"], tab = "show" },
		optRow(L["Dungeons and raids"], "icons", { atlas = "dungeon", texture = "Interface\\Icons\\INV_Misc_Key_13", icon = true }),
		optRow(L["Boats"], "boats", { atlas = "Ships_CargoShip-Map", texture = "Interface\\Icons\\INV_Misc_Spyglass_02", icon = true }),
		optRow(L["Zeppelins"], "zeppelins", { atlas = "vehicle-air-horde", texture = "Interface\\Vehicles\\SeatIndicator\\Vehicle-HordeZeppelin", icon = true }),
		optRow(L["Flight masters"], "flight", { atlas = faction == "Horde" and "TaxiNode_Horde" or "TaxiNode_Alliance",
			texture = "Interface\\Icons\\Ability_Mount_Wyvern_01", icon = true }),
		optRow(L["Only places you've found"], "foundOnly", Icon("INV_Misc_Spyglass_03")),
		optRow(L["Boat and zeppelin routes"], "routes", { atlas = "Ships_CargoShip-Map", texture = "Interface\\Icons\\INV_Misc_Spyglass_02", icon = true }),
		optRow(L["Your arrow"], "playerArrow", { texture = "Interface\\Minimap\\MinimapArrow" }),
		optRow(L["Your arrow over everything"], "playerArrowOnTop", { texture = "Interface\\Minimap\\MinimapArrow" }),
		optRow(L["Party and raid members"], "group", Icon("Spell_Holy_PrayerOfFortitude")),
		optRow(L["Friends on the map"], "friends", Icon("INV_Misc_GroupNeedMore")),
		optRow(L["Guild members on the map"], "guild", Icon("INV_Shirt_GuildTabard_01")),
		optRow(L["Hide world markers in instances"], "hideWorldPinsInInstances", Icon("INV_Misc_Map_01")),
		optRow(L["Your drawings"], "sketchShown", Icon("INV_Feather_04")),
	}
	if mod.defaults.allQuests ~= nil then        -- (Quests.lua: WoW Forever's toc loads it, retail's doesn't)
		rows[#rows + 1] = optRow("Always show active quest areas", "alwaysQuestAreas", ns.QuestPinStyle.active)
        rows[#rows + 1] = optRow(L["Quests from every zone"], "allQuests", { atlas = "UI-QuestPoi-QuestNumber", texture = "Interface\\GossipFrame\\ActiveQuestIcon" })
		rows[#rows + 1] = row(L["Quest offer type symbols"], "questOfferTypes", ns.QuestPinStyle.available,
			function() return db.questOfferTypes ~= false end,
			function(v) db.questOfferTypes = v ns.QuestPinStyle.RefreshOffers() end)
		for _, symbol in ipairs(ns.QuestPinStyle.offerSymbols) do
			local key, label = symbol[1], symbol[2]
			rows[#rows + 1] = row(L[label], key, ns.QuestPinStyle.available,
				function() return db[key] end,
				function(v) db[key] = v ns.QuestPinStyle.RefreshOffers() end)
		end
	end
    rows[#rows + 1] = row("All world map quest markers", "DeV’s Quest Tracker", ns.QuestPinStyle.available,
        function() return Questie.db.profile.enableMapIcons end,
        function(v) ns.MapIcons.SetProfileVisibility("enableMapIcons", v) end)
	-- (it was only in Options, which the menu stands in for: players couldn't find it)
	rows[#rows + 1] = optRow(L["Fade icons while zooming"], "zoomHidePins", Icon("Ability_Stealth"))
	rows[#rows].note = L["Improves performance"]      -- (a second line, so nobody turns it off unaware)
	rows[#rows + 1] = { L["Dungeons"] }
	rows[#rows + 1] = row(L["Dungeon maps"], "dungeonMaps", Icon("INV_Misc_Map_01"), mod.DungeonMapsOn, mod.SetDungeonMaps)
	rows[#rows + 1] = optRow(L["Dungeon maps inside dungeons"], "dungeonInside", Icon("INV_Misc_Key_13"))
	if mod.SetBattlegroundMaps then             -- (Battlegrounds.lua: WoW Forever's toc loads it, retail's doesn't)
		rows[#rows + 1] = row(L["Battleground maps"], "bgMaps", Icon("INV_BannerPVP_02"),
			function() return db.bgMaps ~= false end, mod.SetBattlegroundMaps)
	end
	rows[#rows + 1] = optRow(L["Level ranges"], "dungeonLevels", Icon("Spell_ChargePositive"))
	rows[#rows + 1] = optRow(L["Dungeon bosses"], "dungeonBosses", Icon("INV_Misc_Bone_ElfSkull_01"))
	-- (with Questie, Dungeon Journal or NeedRoll: where they come from is in Options)
	if mod.DungeonQuestSource and mod.DungeonQuestSource() then
		rows[#rows + 1] = optRow(L["Dungeon quests"], "dungeonQuests", { texture = "Interface\\GossipFrame\\ActiveQuestIcon" })
	end
	if mod.HasDungeonJournal and mod.HasDungeonJournal() then
		rows[#rows + 1] = row(L["Entrances open Dungeon Journal"], "entranceClick", Icon("INV_Misc_Book_09"),
			function() return db.entranceClick == "journal" end,
			function(v) db.entranceClick = v and "journal" or "map" if ns.NotifyOptions then ns.NotifyOptions() end end)
	end
	-- (they all come from Questie's NPC database, or one like it another addon gives: without, only the
	-- heading, saying so; a client may have none of it at all, retail: Client.lua)
	local client = ns.ClientMaps or {}
	local folkDB = mod.HasTownsfolk and mod.HasTownsfolk()
	if client.townsfolk ~= false then
		rows[#rows + 1] = { folkDB and L["Townsfolk"] or L["Townsfolk (needs DeV’s Quest Tracker)"] }
	end
	local kinds = {}
	for _, k in ipairs(mod.TOWNSFOLK or {}) do kinds[k.key] = k end
    local function folk(label, key)
        local manual = ns.MapIcons.ManualServiceKey(kinds[key])
        return row(label, "townsfolk." .. key, kinds[key] and kinds[key].look or Icon("INV_Misc_QuestionMark"),
            function() return ns.MapIcons.WorldServiceVisible(key, manual) end,
            function(v) ns.MapIcons.SetWorldServiceVisible(key, manual, false, v) end)
    end
	if folkDB and client.townsfolk ~= false then
		local profHead
		for _, k in ipairs(mod.TOWNSFOLK or {}) do
			if k.prof and not profHead then
				profHead = true
				rows[#rows + 1] = { L["Profession trainers"] }
			end
			if not k.rare and k.key ~= "spirit" then rows[#rows + 1] = folk(k.name, k.key) end
		end
		rows[#rows + 1] = folk(L["Spirit healers"], "spirit")
		rows[#rows + 1] = folk(L["Rare mobs"], "rare")
	end
	-- the look
	-- (darkened or hidden; neither ticked: shown as they are. Darkened takes the colour-matched zones' land
	-- masks, which retail's data has none of: hidden only, there)
	-- icons over one another (Declutter.lua): kept apart by hiding the less important, or moving them
	-- beside each other first
    rows[#rows + 1] = row("Scale icons with map zoom", "scalePins", Icon("INV_Misc_Spyglass_03"),
        function() return db.scalePins == true end,
        function(v) if v ~= db.scalePins then mod.ToggleIconScaling() end end)
	rows[#rows + 1] = { L["Overlapping icons"] }
	rows[#rows + 1] = row(L["Townsfolk icons never cover another icon"], "declutter", Icon("Ability_Hunter_Pathfinding"),
		function() return db.declutter ~= "off" end,
		function(v) db.declutter = v and "hide" or "off" if S.Declutter then S.Declutter() end end)
	rows[#rows + 1] = row(L["Move them beside it instead of hiding them"], "declutterMove", Icon("Ability_Rogue_Sprint"),
		function() return db.declutter == "move" end,
		function(v) db.declutter = v and "move" or "hide" if S.Declutter then S.Declutter() end end)
	rows[#rows + 1] = { L["Unexplored areas"], tab = "look" }
	for _, mode in ipairs({ { "dim", L["Darken unexplored areas"], "Spell_Shadow_Twilight" }, { "hide", L["Hide unexplored areas"], "Ability_Vanish" } }) do
		if mode[1] ~= "dim" or ns.MapGrade then   -- (darkening needs its zones' land masks: not retail's)
			rows[#rows + 1] = row(mode[2], "unexplored." .. mode[1], Icon(mode[3]), function() return mod.Unexplored() == mode[1] end,
				function(v) mod.SetUnexplored(v and mode[1] or "show") end)
		end
	end
	-- (this character's own choice of the two, or every character's)
	rows[#rows + 1] = row(L["Character-specific display"], "unexploredOwn", Icon("INV_Misc_Head_Human_01"),
		function() return mod.char and mod.char.unexploredOwn or false end, function(v) mod.SetUnexploredOwn(v) end)
	if ns.MapExplore then                        -- (the Explore achievements' places: Data\Forever\Explore.lua)
		rows[#rows + 1] = optRow(L["Show places to explore"], "explore", Icon("Ability_Hunter_Pathfinding"))
	end
	rows[#rows + 1] = { L["The map"] }
	if ns.MapChart then                          -- (the sea chart is WoW Forever's: Data\Forever\Chart.lua)
		rows[#rows + 1] = optRow(L["Responsive ocean & border"], "chart", Icon("INV_Misc_Map02"))
	end
    if ns.MapZoneBorders then
        rows[#rows + 1] = optRow(L["Zone borders"], "zoneBorders", Icon("INV_Misc_Map_01"))
    end
	rows[#rows + 1] = optRow(L["Zone highlight on hover"], "hoverHighlight", Icon("Spell_Holy_MindVision"))
	rows[#rows + 1] = optRow(L["Zone levels"], "zoneLevels", Icon("Spell_ChargePositive"))
	if ns.MapFishing then
		rows[#rows + 1] = optRow(L["Fishing levels"], "fishingLevels", Icon("Trade_Fishing"))
	end
	rows[#rows + 1] = optRow(L["Coordinates"], "coords", Icon("INV_Misc_Spyglass_03"))
	rows[#rows + 1] = optRow(L["Buttons as edge tabs"], "tabRail", Icon("INV_Misc_Book_09"))
	rows[#rows + 1] = row(L["DeV’s World Map button on the map"], "mapButtons", Icon("INV_Misc_Map_01"), function() return db.mapButtons end,
		function(v)
			db.mapButtons = v
			if not v then ns:Print(L["The DeV’s World Map button is hidden. Its menu opens with /dbm, the minimap button or the minimap's AddOns list."]) end
			mod:Refresh()
			if ns.NotifyOptions then ns.NotifyOptions() end
		end)
	if TERRAIN then
		rows[#rows + 1] = row(L["Show terrain when zoomed out"], "terrainAll", TERRAIN_ICON,
			function() return db.terrainAll end,
			function(v)
				db.terrainAll = v
				if v then db.terrainView = true end
				mod:Refresh()
				if ns.NotifyOptions then ns.NotifyOptions() end
			end)
	end
	rows[#rows + 1] = row(L["Minimap button"], "minimapButton", DEVSBETTERMAP_ICON, function() return db.minimapButton end,
		function(v)
			db.minimapButton = v
			if mod.RefreshLauncher then mod.RefreshLauncher() end
			if ns.NotifyOptions then ns.NotifyOptions() end
		end)
	-- (Options' own setters, where they do more than set it: the full-screen map is laid out again)
	local options = mod.Options and mod:Options() or {}
	local function fromOptions(label, key, icon)
		local o = options[key]
		if not o then return end
		rows[#rows + 1] = row(label, key, icon, function() return o.get({ key }) and true or false end,
			function(v) o.set({ key }, v) if ns.NotifyOptions then ns.NotifyOptions() end end)
	end
	fromOptions(L["Full-screen map fills the width"], "fullWidth", Icon("INV_Misc_Map_01"))
	fromOptions(L["Chat over the full-screen map"], "chatOverMap", Icon("INV_Letter_15"))
	-- (here too, not only in Options: a player thought it gone)
	fromOptions(L["DeV’s World Map's map with the Gamepad UI (test)"], "padView", Icon("INV_Misc_Map_01"))
	rows[#rows + 1] = { L["Up close"] }
	if TERRAIN then
		rows[#rows + 1] = row(L["Terrain detail"], "terrainView", TERRAIN_ICON,
			function() return db.terrainView end,
			function(v)
				db.terrainView = v
				if not v then db.terrainAll = false end
				mod:Refresh()
				if ns.NotifyOptions then ns.NotifyOptions() end
			end)
	else
		rows[#rows + 1] = optRow(L["Minimap detail"], "minimap", Icon("Spell_Nature_FarSight"))
		rows[#rows + 1] = optRow(L["Minimap detail in major cities"], "cityMinimap", Icon("Spell_Arcane_TeleportStormWind"))
	end
	if ns.MapGaps then                           -- (a client with gaps between its zones)
		rows[#rows + 1] = optRow(L["Minimap in the gaps"], "gapMinimap", Icon("INV_Misc_Map_01"))
	end
	rows[#rows + 1] = optRow(L["Soften and paper grain"], "soften", Icon("INV_Fabric_Linen_01"))
	rows[#rows + 1] = optRow(L["Caves underground"], "underground", Icon("Trade_Mining"))
	-- the rest
	rows[#rows + 1] = { L["Moving about"], tab = "more" }
	rows[#rows + 1] = optRow(L["Load the zone in view"], "autoSwitch", Icon("Ability_Hunter_Pathfinding"))
	fromOptions(L["Ctrl-click drops a pin"], "ctrlClickPin", Icon("INV_Misc_Map_01"))
	fromOptions(L["Use the game's own map pin"], "gamePin", Icon("INV_Misc_Map_01"))
	fromOptions(L["Follow new pins"], "pinsFollowNew", Icon("INV_Misc_Map_01"))
	if _G.TomTom and TomTom.AddWaypoint then      -- (#444: only with TomTom on)
		fromOptions(L["TomTom waypoint too"], "tomtom", Icon("INV_Misc_Map_01"))
	end
	-- (the game's waypoint arrow's distance in meters, Nav.lua: here, as OpenMap's settings open on this menu)
	fromOptions(L["Waypoint distance in meters"], "waypointMeters", Icon("INV_Misc_Map_01"))
	rows[#rows + 1] = { L["Reopen map (choose one)"] }
	for _, choice in ipairs({ { "player", L["Center on player"] }, { "zoom", L["Center on player, keep zoom"] }, { "inzone", L["Center on your zone"] }, { "always", L["Always remember"] },
		{ "visible", L["Remember while visible"] } }) do
		local mode = choice[1]
		rows[#rows + 1] = row(choice[2], "reopenView." .. mode, Icon("INV_Misc_Rune_01"),
			function() return mod.GetReopenView() == mode end,
			function() db.reopenView = mode mod:Refresh() end)
	end
	rows[#rows + 1] = { L["Sharing"] }
	fromOptions(L["Pins others share with you"], "pinsShared", Icon("INV_Misc_Map_01"))
	fromOptions(L["Send new pins to group"], "pinsShareGroup", Icon("INV_Misc_Map_01"))
	fromOptions(L["Auto-add group's pins"], "pinsGroupAdd", Icon("INV_Misc_Map_01"))
	rows[#rows + 1] = optRow(L["Share where you are"], "friendsShare", Icon("Ability_Hunter_EagleEye"))
	rows[#rows].note = L["Your guild and friends see you"]   -- (a second line: what turning it on means)
	rows[#rows + 1] = { L["Tools"] }
	if mod.TogglePaint then
		rows[#rows + 1] = row(L["Map notes"], "paint", Icon("INV_Misc_Note_02"), function() return mod:IsPainting() end,
			function(v) mod:TogglePaint(v) end)
	end
	if mod.ToggleDebugOverlay then
		rows[#rows + 1] = row(L["Debug overlay (FPS)"], "debug", Icon("INV_Misc_PocketWatch_01"), function() return mod:IsDebugOverlay() end,
			function(v) mod:ToggleDebugOverlay(v) end)
	end
	-- other addons' switches (API.lua), each under its own heading in its tab
	for _, r in ipairs(mod.ExtraMenuRows and mod.ExtraMenuRows(row) or {}) do rows[#rows + 1] = r end
	return rows
end

-- Keep menu-only preferences available in the full settings window as well.
function mod.AddMenuOptions(options, onMap)
    local tab, order = "show", 200
    for _, row in ipairs(Rows()) do
        if not row.id then
            tab = row.tab or tab
        end
        if row.id and tab == "show" and onMap and not row.id:find("^ext%.") then onMap[row.id] = row end
        if row.id and not row.id:find("^ext%.") and not options[row.id] and row.id ~= "DeV’s Quest Tracker"
            and not row.id:find("^unexplored%.") and not row.id:find("^reopenView%.") then
            order = order + 1
            options[row.id] = {
                type = "toggle", name = row[1], order = order, desc = row.note,
                get = row[2],
                set = function(_, value)
                    row[3](value)
                    mod:RefreshPanel()
                end,
                disabled = function() return not mod.db.enabled end,
            }
        end
    end
end

local function IsFavorite(id)
	for _, f in ipairs(mod.db.favorites) do if f == id then return true end end
end

local function SetFavorite(id, on)
	local favs = mod.db.favorites
	for i = #favs, 1, -1 do if favs[i] == id then table.remove(favs, i) end end
	if on then favs[#favs + 1] = id end
    local check = shortcutsPanel and shortcutsPanel.checksById[id]
    if check then check:SetChecked(on) end
end

-- an entry's state: on (a setting that's on, an action that's running), off (a setting
-- that's off), or neither (a plain action)
local function State(e)
	if e.run then return e.lit and e.lit() and "on" or nil end
	return e[2]() and "on" or "off"
end

--------------------------------------------------------------------------------
-- The look: icons in Blizzard's action-button frame, glowing while on, greyed while off;
-- the menu's tiles also highlight their border and surface while active
--------------------------------------------------------------------------------

local function SetLit(b, state)
	local e = b.entry
	-- (another addon's switch can light and grey its button apart from its state: litOf, greyOf, API.lua)
	local lit = state == "on"
	if e and e.litOf then lit = e.litOf() end
	if b.boxed and b.faceLit ~= lit then
        b.faceLit = lit
		local c = lit and LIT or EDGE
        Shade(b.face, unpack(lit and TILE_ACTIVE or TILE_FACE))
		b:SetBackdropBorderColor(c[1], c[2], c[3], 1)
	end
	b.glow:SetShown(lit)
	-- (an action can be greyed and lit at once: the Pins list open while your pins are hidden)
	local grey = state == "off" or (e and e.grey and e.grey()) or false
	if e and e.greyOf then grey = e.greyOf() end
	b.icon:SetDesaturated(grey)
	b.icon:SetAlpha(grey and 0.55 or 1)
end

-- iconSize: a tile with a face and an edge, its icon that size at the top (a label goes under
-- it; move icon.slot for elsewhere); none: an action button, the icon filling it
-- classic: the action bar's own slot frame round it (the OpenMap button and the favourites)
local function Tile(parent, w, h, iconSize, classic)
	local b = CreateFrame("Button", nil, parent, iconSize and "BackdropTemplate" or nil)
	b:SetSize(w, h)
	b.boxed = iconSize ~= nil
	b.icon = FramedIcon(b, iconSize or w, classic)
	local slot = b.icon.slot
	if iconSize then
        b:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        b.face = b:CreateTexture(nil, "BACKGROUND")
        b.face:SetPoint("TOPLEFT", 1, -1)
        b.face:SetPoint("BOTTOMRIGHT", -1, 1)
		slot:SetPoint("TOP", 0, -6)
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetPoint("TOPLEFT", 1, -1)
		hl:SetPoint("BOTTOMRIGHT", -1, 1)
		hl:SetColorTexture(LIT[1], LIT[2], LIT[3], 0.16)
	else
		slot:SetPoint("CENTER")
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints(slot)
		if not classic and HasAtlas(FRAME_ATLAS .. "-Mouseover") then hl:SetAtlas(FRAME_ATLAS .. "-Mouseover")
		else hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square") hl:SetBlendMode("ADD") end
	end
	-- while on: the action button's checked glow
	b.glow = b:CreateTexture(nil, "OVERLAY", nil, 1)
	b.glow:SetAllPoints(slot)
	b.glow:SetTexture("Interface\\Buttons\\CheckButtonHilight")
	b.glow:SetBlendMode("ADD")
	b:SetScript("OnMouseDown", function(self) self.icon:SetVertexColor(0.75, 0.75, 0.75) end)
	b:SetScript("OnMouseUp", function(self) self.icon:SetVertexColor(1, 1, 1) end)
	SetLit(b, nil)
	return b
end

-- The header and the body share a solid surface so text stays readable over the map.
local function Dress(f)
    f:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    f:SetBackdropColor(0.105, 0.077, 0.051, 1)
    f:SetBackdropBorderColor(EDGE[1], EDGE[2], EDGE[3], 1)
    local header = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    header:SetPoint("TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(36)
    Shade(header, 0.36, 0.21, 0.095)
    local accent = f:CreateTexture(nil, "ARTWORK")
    accent:SetPoint("TOPLEFT", header)
    accent:SetPoint("TOPRIGHT", header)
    accent:SetHeight(1)
    accent:SetColorTexture(LIT[1], LIT[2], LIT[3], 0.68)
end

local function MakeStar(parent, onChange)
	local star = CreateFrame("Button", nil, parent)
	star:SetSize(14, 14)
	star.icon = star:CreateTexture(nil, "OVERLAY")
	star.icon:SetAllPoints()
	star.icon:SetTexture(STAR)
	star:SetScript("OnClick", function(self)
		SetFavorite(self.id, not IsFavorite(self.id))
		onChange()
	end)
	star:SetScript("OnEnter", function(self)
		self.icon:SetAlpha(1)
		Tip(self, "ANCHOR_RIGHT", IsFavorite(self.id) and L["Take this button off the map"] or L["Put this on the map as a button"],
			{ mod.db.tabRail and L["Favourites are tabs at the window's edge, above the DeV’s World Map tab."]
				or L["Favourites sit in a row beside the DeV’s World Map button, in the map's bottom-left corner."], 0.8, 0.8, 0.8 })
	end)
	star:SetScript("OnLeave", function(self)
		if not IsFavorite(self.id) then self.icon:SetAlpha(0.35) end
		GameTooltip:Hide()
	end)
	return star
end

local function SetStar(star, id)
	star.id = id
	local lit = IsFavorite(id)
	star.icon:SetDesaturated(not lit)
	star.icon:SetAlpha(lit and 1 or 0.35)
end

--------------------------------------------------------------------------------
-- The bar: the OpenMap button in the map's bottom-left corner, then a button for each favourite
-- (the arrow beside it folds them away). Lit while it's on; click to use it,
-- Shift-right-click to take it off the bar.
--------------------------------------------------------------------------------

local RefreshTiles, SetOpen, LightToggle

local function MapButtonClick(_, button)
    GameTooltip:Hide()
    if button == "RightButton" then
        SetOpen(not menu:IsShown())
    else
        mod.CloseMenu()
        ns.OpenOptions("map")
    end
end

local function Entries()
	local byId = {}
	for _, e in ipairs(Actions()) do byId[e.id] = e end
	for _, r in ipairs(Rows()) do if r.id then byId[r.id] = r end end
	return byId
end

-- the bar's place: the map's bottom-left corner, past whatever Blizzard or another addon keeps there
local function BottomLeftInset()
	local left, bottom = sc:GetLeft(), sc:GetBottom()
	local x = BAR_X
	for _, f in ipairs(map.overlayFrames or {}) do
		local fl, fb, fr = f:IsShown() and f:GetLeft(), f:GetBottom(), f:GetRight()
		-- (a button in the corner, not a frame across the map: an addon's can span its width)
		if fl and left and bottom and fb and fr
			and fl - left < 40 and fb - bottom < 40 and fr - fl < 220 then
			x = math.max(x, fr - left + 6)
		end
	end
	return x
end

local function PlaceToggle()
	toggle:ClearAllPoints()
	toggle:SetPoint("BOTTOMLEFT", sc, "BOTTOMLEFT", (toolbarEnd and toolbarEnd + 16) or BottomLeftInset(), BAR_Y)
end

-- Leave the coordinates and quest toggle at the other end of the bottom edge.
local function Room()
	local sr, fl = sc:GetRight(), favBar:GetLeft()
	if not (sr and fl) then return math.huge end   -- (not laid out yet: the next refresh trims it)
	local limit = (mod.BottomControlsLeft and mod.BottomControlsLeft(true)) or sr
	return limit - 8 - fl
end

local RefreshFavorites, RefreshRail

-- a favourite's button (in the row or on the rail): click to use it, Shift-right-click to take it
-- off (a plain right-click took it off too easily)
local function FavClick(self, button)
	if button == "RightButton" and IsShiftKeyDown() then
		SetFavorite(self.entry.id, false)
	elseif button == "RightButton" and self.entry.onRight then   -- (another addon's switch: its own right-click, API.lua)
		self.entry.onRight()
	elseif button == "RightButton" and not self.entry.right then
		return
	elseif self.entry.run then
		self.entry.run(button)
	else
		self.entry[3](not self.entry[2]())
        if ns.NotifyOptions then ns.NotifyOptions() end
	end
	RefreshFavorites()
	if menu and menu:IsShown() then RefreshTiles() end
end

local function ActionTip(entry)
	if type(entry.tip) == "function" then return { entry.tip() } end
	return { entry.tip }
end

local MAP_BINDINGS = {
    find = "Find me", search = "Find a place", pin = "Drop a pin", pins = "Pins",
    quill = "Quill", questlog = "Quest log", menu = "Map Tools",
}

local function BindingName(id)
    return "DEVSBETTERMAP_" .. id:upper()
end

local function BindingTip(id)
    if not MAP_BINDINGS[id] then return end
    local first, second = GetBindingKey(BindingName(id))
    if not first then return end
    local keys = GetBindingText(first)
    if second then keys = keys .. " / " .. GetBindingText(second) end
    return { keys, 1, 0.82, 0 }
end

local function FavEnter(self)
	local e2 = self.entry
	local state = State(e2)
	local off = GoldKeys(L["Shift-right-click: take it off the map"])
	Tip(self, self.tipAnchor or "ANCHOR_TOP", e2[1],
		e2.run and ActionTip(e2) or { state == "on" and L["On: click to turn it off"] or L["Off: click to turn it on"] },
        e2.rightTip and e2.rightTip() and { e2.rightTip(), 0.6, 0.6, 0.6 },
        BindingTip(e2.id),
        { off, 0.6, 0.6, 0.6 })
end

--------------------------------------------------------------------------------
-- The rail (tabRail): the same as tabs on the map's edge, in the look of the quest log's tabs: the
-- OpenMap tab, an arrow by it that folds the favourites away, and a tab for each favourite past it,
-- as many as there's room for. Drag the OpenMap tab anywhere round the inside of the map's edge
-- (its right edge is the quest log's left while that's open): the tabs turn to sit flat to that
-- edge, and the favourites go the way along it there's more room. A dungeon map's two tabs
-- (Dungeons.lua) are on the right edge, past the rail's end when it's there too.
--------------------------------------------------------------------------------

d.railPos = false               -- { edge = "right" | "left" | "top" | "bottom", at = 0..1 along it } once dragged

local rail
local RAIL_MAIN = { 40, 42 }    -- the OpenMap tab: out from the edge, along it (WoW Forever's tab art, a little smaller)
local RAIL_FAV = { 32, 34 }     -- a favourite's
local RAIL_GAP, RAIL_ARROW = 3, 22
local RAIL_END = 44             -- kept clear at each end of an edge (the quest log button, the coordinates)
local RAIL_DEFAULT = { edge = "right", at = 0 }   -- (low on the right, past the end kept clear)
local DUNGEON_TABS = 2 * 42 + 3 -- a dungeon map's two tabs, along the right edge
local VERTICAL = { left = true, right = true }
local TIP_TOWARD = { right = "ANCHOR_LEFT", left = "ANCHOR_RIGHT", top = "ANCHOR_BOTTOM", bottom = "ANCHOR_TOP" }

local function RailPos() return rail and rail.dragPos or mod.db.railPos or RAIL_DEFAULT end

-- a frame on the map's inside edge, its middle `s` along it (from the bottom, or the left)
local function OnEdge(f, edge, s)
	f:ClearAllPoints()
	if edge == "right" then f:SetPoint("RIGHT", sc, "BOTTOMRIGHT", 0, s)
	elseif edge == "left" then f:SetPoint("LEFT", sc, "BOTTOMLEFT", 0, s)
	elseif edge == "top" then f:SetPoint("TOP", sc, "TOPLEFT", s, 0)
	else f:SetPoint("BOTTOM", sc, "BOTTOMLEFT", s, 0) end
end

local function EdgeLength(edge)
	return (VERTICAL[edge] and sc:GetHeight() or sc:GetWidth()) or 0
end

-- a tab `size` ({ out from the edge, along it }) on `edge`
local function SizeFor(f, edge, size)
	if VERTICAL[edge] then f:SetSize(size[1], size[2]) else f:SetSize(size[2], size[1]) end
end

-- a dungeon map's two tabs (Dungeons.lua): low on the right edge, or past the rail's end there
function mod.PlaceDungeonTabsFrame(f)
	local half = DUNGEON_TABS / 2
	local s = RAIL_END + half
	if rail and rail:IsShown() and rail.edge == "right" then
		s = rail.far + rail.dir * (12 + half)
		s = math.max(half, math.min(EdgeLength("right") - half, s))
	end
	OnEdge(f, "right", s)
end

local function RailTab()
	local b = CreateFrame("Button", nil, rail)
	b.bg = b:CreateTexture(nil, "BACKGROUND")
	b.hover = b:CreateTexture(nil, "HIGHLIGHT")
	b.selected = b:CreateTexture(nil, "OVERLAY")
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon.size = 24                            -- (ShowIcon's; Dungeons.lua's FaceSideTab sizes it to the face)
	b.fill = true                               -- (the icon filling the tab's face, cut to its shape)
	b.glow = b.selected                         -- (lit: the tab's selected edge, SetLit)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:SetScript("OnMouseDown", function(self) self.icon:SetVertexColor(0.75, 0.75, 0.75) end)
	b:SetScript("OnMouseUp", function(self) self.icon:SetVertexColor(1, 1, 1) end)
	return b
end

-- dragging the OpenMap tab: the edge nearest the cursor, and how far along it
local function Drag(self, elapsed)
	self.wait = (self.wait or 0) + elapsed
	if self.wait < 0.03 then return end
	self.wait = 0
	local l, b, w, h = sc:GetLeft(), sc:GetBottom(), sc:GetWidth(), sc:GetHeight()
	if not (l and b and w and h and w > 0 and h > 0) then return end
	local x, y = GetCursorPosition()
	local s = sc:GetEffectiveScale()
	x, y = x / s - l, y / s - b
	local near = { left = x, right = w - x, bottom = y, top = h - y }
	local edge = "right"
	for k, v in pairs(near) do if v < near[edge] then edge = k end end
	local at = VERTICAL[edge] and y / h or x / w
	self.dragPos = { edge = edge, at = math.max(0, math.min(1, at)) }
	RefreshRail()
end

local function EndDrag()
	if not rail.dragPos then return end
	rail:SetScript("OnUpdate", nil)
	mod.db.railPos = rail.dragPos
	rail.dragPos, rail.byId = nil, nil
	rail.dragEnd = GetTime()
	RefreshRail()
	LightToggle()
end

local function ShortcutArrowClick(_, button)
    GameTooltip:Hide()
    if button == "RightButton" then
        if toolbar then ToggleShortcuts() end
        return
    end
    mod.db.trayOpen = not mod.db.trayOpen
    RefreshFavorites()
end

local function ShortcutArrowTip(self)
    Tip(self, self.tipAnchor or "ANCHOR_TOP", mod.db.trayOpen and "Collapse shortcuts" or "Show shortcuts",
        toolbar and { "Right-click to edit shortcuts.", 1, 0.82, 0.35 },
        { "Shift-right-click a shortcut to remove it.", 0.8, 0.8, 0.8 })
end

local function BuildRail()
	rail = CreateFrame("Frame", nil, map)
	rail:SetAllPoints(sc)                       -- (its tabs are placed on sc's edges; it takes no clicks itself)
	rail:SetFrameLevel(math.min(sc:GetFrameLevel() + 9300, 9950))   -- (over the map and a dungeon's map)
	rail:SetScript("OnHide", EndDrag)           -- (the map closed mid-drag)
	rail.main = RailTab()
	ShowIcon(rail.main.icon, DEVSBETTERMAP_ICON)
	rail.main:RegisterForDrag("LeftButton")
	rail.main:SetScript("OnClick", function(_, button)
		if rail.dragEnd and GetTime() - rail.dragEnd < 0.3 then return end   -- (the end of a drag, not a click)
		MapButtonClick(nil, button)
	end)
	rail.main:SetScript("OnDragStart", function()
		GameTooltip:Hide()
		local pos = RailPos()
		rail.byId = Entries()                   -- (the favourites as they are: not looked up again each step)
		rail.dragPos = { edge = pos.edge, at = pos.at }
		rail:SetScript("OnUpdate", Drag)
	end)
	rail.main:SetScript("OnDragStop", EndDrag)
	rail.main:SetScript("OnEnter", function(self)
		Tip(self, self.tipAnchor or "ANCHOR_LEFT", "DeV’s World Map", { GoldKeys(L["Click: open settings"]) },
            { mod.RightClickTip(L["open map tools"]), 0.8, 0.8, 0.8 },
			{ GoldKeys(L["Drag: move it anywhere round the map's edge"]), 0.6, 0.6, 0.6 })
	end)
	rail.main:SetScript("OnLeave", GameTooltip_Hide)
	-- the arrow: the way the favourites go to unfold them, back toward the OpenMap tab to fold them
	rail.arrow = CreateFrame("Button", nil, rail)
	rail.arrow.icon = rail.arrow:CreateTexture(nil, "ARTWORK")
	rail.arrow.icon:SetSize(24, 24)
    local backing = rail.arrow:CreateTexture(nil, "BACKGROUND")
    backing:SetAllPoints()
    backing:SetColorTexture(0.08, 0.055, 0.03, 0.86)
	local hl = rail.arrow:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints(rail.arrow.icon)
	hl:SetTexture("Interface\\Buttons\\UI-Common-MouseHilight")
	hl:SetBlendMode("ADD")
	rail.arrow:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    rail.arrow:SetScript("OnClick", ShortcutArrowClick)
    rail.arrow:SetScript("OnEnter", ShortcutArrowTip)
    rail.arrow:SetScript("OnLeave", GameTooltip_Hide)
	rail.favs = {}
	local pad = mod.padRoots                    -- (the gamepad's cursor presses its tabs: Gamepad.lua)
	if pad then pad[#pad + 1] = rail end
end

local function RailEntries(byId)
    local list = {}
    local quest
    for _, id in ipairs(mod.db.favorites) do
        if id == "questlog" and ns.Client == "Forever" then
            quest = byId[id]
        elseif byId[id] then
            list[#list + 1] = byId[id]
        end
    end
    local foldable = #list > 0
    if not mod.db.trayOpen then list = {} end
    if quest then table.insert(list, 1, quest) end
    return list, foldable
end

RefreshRail = function()
	if not rail then BuildRail() end
	if not map:IsShown() then rail:Hide() return end
	local pos = RailPos()
	local edge, len = pos.edge, EdgeLength(pos.edge)
	PlaceToolbar(edge)
	local byId = rail.byId or Entries()
	local list, foldable = RailEntries(byId)
	local open = mod.db.trayOpen
	-- the OpenMap tab where it was put, kept off the edge's ends; the favourites the way along it
	-- there's more room (on the right edge, less a dungeon map's tabs while they show)
	local half = RAIL_MAIN[2] / 2
	local start, finish = RAIL_END, len - RAIL_END
	if edge == "bottom" and toolbarEnd then start = math.max(start, toolbarEnd + 8) end
	if edge == "bottom" and mod.BottomControlsLeft then
		local left, limit = sc:GetLeft(), mod.BottomControlsLeft()
		if left and limit then
			finish = math.min(finish, limit - left - 6)
			-- Give the main tab the end margin if the controls leave very little room.
			start = math.min(start, math.max(0, finish - RAIL_MAIN[2]))
		end
	end
	local s0 = math.max(start + half, math.min(finish - half, (pos.at or 0) * len))
	local before, after = s0 - start, finish - s0
	local dir = (after >= before) and 1 or -1
	local reserve = (edge == "right" and mod.DungeonTabsShown and mod.DungeonTabsShown()) and (DUNGEON_TABS + 12) or 0
	local reach = math.max(before, after) - reserve
	SizeFor(rail.main, edge, RAIL_MAIN)
	OnEdge(rail.main, edge, s0)
	local at = half                             -- (from the OpenMap tab's middle to the stack's far end)
	local function Next(f, along)
		OnEdge(f, edge, s0 + dir * (at + RAIL_GAP + along / 2))
		at = at + RAIL_GAP + along
	end
	-- Keep the quest tab accessible when only one control fits.
    local pinned = list[1] and list[1].id == "questlog" and RAIL_GAP + RAIL_FAV[2] or 0
    local showArrow = foldable and at + RAIL_GAP + RAIL_ARROW + pinned <= reach
	rail.arrow:SetShown(showArrow)
	if showArrow then
		SizeFor(rail.arrow, edge, { RAIL_FAV[1], RAIL_ARROW })
		Next(rail.arrow, RAIL_ARROW)
	end
	for _, b in ipairs(rail.favs) do b:Hide() end
	local shown = { rail.main }
	if #list > 0 then
		for i, e in ipairs(list) do
			if at + RAIL_GAP + RAIL_FAV[2] > reach then break end   -- (no more than there's room for)
			local b = rail.favs[i]
			if not b then
				b = RailTab()
				b:SetScript("OnClick", FavClick)
				b:SetScript("OnEnter", FavEnter)
				b:SetScript("OnLeave", GameTooltip_Hide)
				rail.favs[i] = b
			end
			b.entry = e
			ShowIcon(b.icon, e.icon)
			SizeFor(b, edge, RAIL_FAV)
			Next(b, RAIL_FAV[2])
			b:Show()
			shown[#shown + 1] = b
		end
	end
	rail.edge, rail.dir, rail.far = edge, dir, s0 + dir * at
	-- (the arrow: the page arrow turned the way it points; tooltips toward the map's middle)
	local way = open and -dir or dir
	local angle
	if VERTICAL[edge] then angle = way > 0 and math.pi / 2 or -math.pi / 2 else angle = way > 0 and 0 or math.pi end
	rail.arrow.icon:SetTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up")
	rail.arrow.icon:SetRotation(angle)
	rail.arrow.icon:ClearAllPoints()
	rail.arrow.icon:SetPoint("CENTER")
	local tip = TIP_TOWARD[edge]
	rail.arrow.tipAnchor = tip
	for _, b in ipairs(shown) do
		b.tipAnchor = tip
		if mod.FaceSideTab then mod.FaceSideTab(b, edge, nil) end
		if b ~= rail.main then SetLit(b, State(b.entry)) end
	end
	rail:Show()
	if mod.PlaceDungeonTabs then mod.PlaceDungeonTabs() end
end
function mod.RefreshRail() if mod.db.tabRail and favBar then RefreshFavorites() end end

RefreshFavorites = function()
	if not favBar then return end
    RefreshToolbarSelection()
	PlaceToolbar(mod.db.tabRail and mod.db.mapButtons and RailPos().edge)
	if not mod.db.mapButtons then
		toggle:Hide()
		trayArrow:Hide()
		favBar:Hide()
		if rail then rail:Hide() end
		if mod.PlaceDungeonTabs then mod.PlaceDungeonTabs() end
		return
	end
	-- (the rail, or the row in the bottom-left corner)
	local tabs = mod.db.tabRail and true or false
	toggle:SetShown(not tabs)
	if tabs then
		trayArrow:Hide()
		favBar:Hide()
		RefreshRail()
		LightToggle()
		return
	end
	if rail then rail:Hide() end
	if mod.PlaceDungeonTabs then mod.PlaceDungeonTabs() end
	PlaceToggle()
	local byId = Entries()
	favBar.buttons = favBar.buttons or {}
	for _, b in ipairs(favBar.buttons) do b:Hide() end
	local room, x, n = Room(), 0, 0
	for _, id in ipairs(mod.db.favorites) do
		local e = byId[id]
		if e then
			n = n + 1
			local b = favBar.buttons[n]
			if not b then
				b = Tile(favBar, FAV, FAV, nil, true)
				b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
				b:SetScript("OnClick", FavClick)
				b:SetScript("OnEnter", FavEnter)
				b:SetScript("OnLeave", GameTooltip_Hide)
				favBar.buttons[n] = b
			end
			b.entry = e
			ShowIcon(b.icon, e.icon)
			SetLit(b, State(e))
			b:ClearAllPoints()
			b:SetPoint("BOTTOMLEFT", favBar, "BOTTOMLEFT", x, 0)   -- (the first nearest the button, the rest leftward)
			b:SetShown(x + FAV <= room)             -- (no further than the room there is)
			x = x + FAV + 8
		end
	end
	favBar:SetWidth(math.max(1, x))
	-- the arrow: there with any favourites; folds the row away (into the button) and back out rightward
	local open = mod.db.trayOpen or n == 0
	trayArrow:SetShown(n > 0)
	trayArrow.icon:SetTexture(open and "Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Up" or "Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up")
	favBar:SetShown(open)
end

function mod.RefreshBottomFavorites(cursorOnly)
	if not map or not map:IsShown() then return end
	if mod.db.tabRail and RailPos().edge ~= "bottom" then
		PlaceToolbar(mod.db.mapButtons and RailPos().edge)
		return
	end
	if cursorOnly and not toolbar and mod.db.tabRail then return end
	RefreshFavorites()
end

--------------------------------------------------------------------------------
-- The panel
--------------------------------------------------------------------------------

RefreshTiles = function()
	if not tiles then return end
	for _, t in ipairs(tiles) do
		if t.entry.id == "find" then ShowIcon(t.icon, FindMeIcon()) end   -- (Follow mode on or off)
		SetLit(t, State(t.entry))
		SetStar(t.star, t.entry.id)
		if t.entry.id == "pin" then t.label:SetText(mod.PinMode() and L["Click the map..."] or t.entry[1]) end
	end
end

-- the menu stays where it is on the screen while the map window is dragged about: where you put it,
-- or (not moved yet) where it first opens, above the OpenMap button
local function Place()
	menu:ClearAllPoints()
	if PadView() then           -- (in the view, over the OpenMap button: the pad's cursor can't leave the view)
		menu:SetPoint("BOTTOMLEFT", sc, "BOTTOMLEFT", 4, PAD_ABOVE)
		return
	end
	local p = mod.db.menuPos
	if p and p.screen then menu:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", p[1], p[2]) return end
	-- (beside the OpenMap tab, toward the map's middle from its edge)
	if mod.db.tabRail and rail and rail:IsShown() then
		local e = rail.edge
		if e == "right" then menu:SetPoint("BOTTOMRIGHT", rail.main, "BOTTOMLEFT", -6, 0)
		elseif e == "left" then menu:SetPoint("BOTTOMLEFT", rail.main, "BOTTOMRIGHT", 6, 0)
		elseif e == "top" then menu:SetPoint("TOPLEFT", rail.main, "BOTTOMLEFT", 0, -6)
		else menu:SetPoint("BOTTOMLEFT", rail.main, "TOPLEFT", 0, 6) end
	else
		menu:SetPoint("BOTTOMLEFT", toggle, "TOPLEFT", -6, 12)
	end
	local l, t = menu:GetLeft(), menu:GetTop()
	if l and t then
		menu:ClearAllPoints()
		menu:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l, t)
	end
end

LightToggle = function()
    if not toggle then return end
    local open = menu and menu:IsShown()
    for _, button in ipairs({ toggle, rail and rail.main }) do
        SetLit(button, open and "on" or nil)
    end
end

SetOpen = function(on)
    if on and iconPanel then iconPanel:Hide() end
    if on and shortcutsPanel then shortcutsPanel:Hide() end
	mod.db.menuOpen = on and true or false
	if on then RefreshTiles() Place() menu:Show() else menu:Hide() end
	LightToggle()
	RefreshToolbarSelection()
end

local function CreateToolbarPanel(name, heading)
    local panel = CreateFrame("Frame", name, map, "BackdropTemplate")
    panel:Hide()
    panel:SetFrameStrata("DIALOG")
    panel:SetFrameLevel(toolbar:GetFrameLevel() + 5)
    panel:SetPoint("BOTTOMLEFT", toolbar, "TOPLEFT", 0, 5)
    panel:SetClampedToScreen(true)
    panel:EnableMouse(true)
    Dress(panel)

    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 14, -12)
    title:SetText(heading)

    local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function() panel:Hide() end)
    ns.CloseOnEscape(panel:GetName())
    panel:SetScript("OnHide", function() RefreshToolbarSelection() end)
    return panel
end

local function CreateSearchPanel(name, title, isIcons)
    local panel = CreateToolbarPanel(name, title)

    local scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 10, -70)
    scroll:SetPoint("BOTTOMRIGHT", -30, 8)
    panel.scroll = scroll
    panel.list = CreateFrame("Frame", nil, scroll)
    panel.list:SetSize(1, 1)
    scroll:SetScrollChild(panel.list)
    panel.checks, panel.checksById = {}, {}
    local search = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    panel.search = search
    search:SetAutoFocus(false)
    search:SetHeight(24)
    search:SetPoint("TOPLEFT", 20, -36)
    search:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -18, -36)
    local hint = search:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("LEFT", 3, 0)
    hint:SetText(isIcons and "Search map icons" or "Search shortcuts")
    local empty = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    empty:SetPoint("TOPLEFT", 16, isIcons and -138 or -78)
    empty:SetText(isIcons and "No matching icons" or "No matching shortcuts")
    function panel:Filter(keepScroll)
        local query = search:GetText():lower()
        hint:SetShown(query == "")
        if isIcons then
            if self.LayoutIcons then empty:SetShown(self:LayoutIcons(query, keepScroll) == 0) end
            return
        end
        local count, lastSection = 0, nil
        for _, check in ipairs(self.checks) do
            local match = check.entry and (check.searchText or check.entry[1]):lower():find(query, 1, true)
            if check.heading then
                check.heading:Hide()
                if match and check.entry.section ~= lastSection then
                    lastSection = check.entry.section
                    check.heading:Show()
                    count = count + 1
                end
            end
            check:SetShown(not not match)
            if match then
                check:ClearAllPoints()
                check:SetPoint("TOPLEFT", 0, -count * self.rowHeight)
                count = count + 1
            end
        end
        empty:SetShown(count == 0)
        self.list:SetHeight(math.max(1, count * self.rowHeight))
        self.scroll:SetVerticalScroll(0)
    end
    search:SetScript("OnTextChanged", function() if panel.rowHeight then panel:Filter() end end)
    search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    search:SetScript("OnEscapePressed", function(self) self:SetText("") self:ClearFocus() end)
    panel:HookScript("OnHide", function() search:ClearFocus() end)
    return panel
end

ToggleShortcuts = function()
    if iconPanel then iconPanel:Hide() end
    mod.CloseMenu()
    if not shortcutsPanel then shortcutsPanel = CreateSearchPanel("DevsBetterMapShortcuts", L["Map Shortcuts"]) end
    local panel = shortcutsPanel
    if panel:IsShown() then
        panel:Hide()
        return
    end

    local entries = {}
    for _, entry in pairs(Entries()) do entries[#entries + 1] = entry end
    table.sort(entries, function(a, b)
        local left, right = a[1]:lower(), b[1]:lower()
        if left == right then return a.id < b.id end
        return left < right
    end)

    local rowHeight = 28
    panel.rowHeight = rowHeight
    local width = math.min(330, math.max(180, sc:GetWidth() - 24))
    local height = math.min(400, math.max(140, sc:GetHeight() - 75), 78 + #entries * rowHeight)
    panel:SetSize(width, height)
    panel.list:SetSize(width - 40, math.max(1, #entries * rowHeight))
    wipe(panel.checksById)
    for i, entry in ipairs(entries) do
        local check = panel.checks[i]
        if not check then
            check = CreateFrame("CheckButton", nil, panel.list, "UICheckButtonTemplate")
            check:SetSize(24, 24)
            local hover = check:CreateTexture(nil, "HIGHLIGHT")
            hover:SetPoint("TOPLEFT")
            hover:SetHeight(24)
            hover:SetColorTexture(1, 0.78, 0.32, 0.13)
            check.hover = hover
            check.icon = check:CreateTexture(nil, "ARTWORK")
            check.icon:SetSize(16, 16)
            check.icon:SetPoint("LEFT", check, "RIGHT", 4, 0)
            check.label = check:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            check.label:SetPoint("LEFT", check.icon, "RIGHT", 6, 0)
            check.label:SetJustifyH("LEFT")
            check.label:SetWordWrap(false)
            check:SetScript("OnClick", function(self)
                SetFavorite(self.id, self:GetChecked())
                mod:RefreshPanel()
            end)
            check:SetScript("OnEnter", function(self)
                Tip(self, "ANCHOR_RIGHT", self.entry[1],
                    { self:GetChecked() and "Remove from map shortcuts" or "Add to map shortcuts" }, BindingTip(self.entry.id))
            end)
            check:SetScript("OnLeave", GameTooltip_Hide)
            panel.checks[i] = check
        end
        check.id, check.entry = entry.id, entry
        SetIcon(check.icon, entry.icon)
        check.hover:SetWidth(width - 40)
        check.label:SetWidth(width - 92)
        check.label:SetText(entry[1])
        check:SetHitRectInsets(0, -(width - 64), 0, 0)
        check:SetChecked(IsFavorite(entry.id) == true)
        check:Show()
        panel.checksById[entry.id] = check
    end
    for i = #entries + 1, #panel.checks do panel.checks[i].entry = nil end
    panel.search:SetText("")
    panel:Filter()
    panel:Show()
    RefreshToolbarSelection()
end

local function BindIconList(p, icons)
    local function title(parent, text)
        local label = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        label:SetText(text)
        return label
    end
    local function fade(frame)
        if UIFrameFadeIn then UIFrameFadeIn(frame, 0.11, 0.35, 1) end
    end
    local function button(parent, text, width, help, click)
        local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
        b:SetSize(width, 22)
        b:SetText(text)
        b:SetScript("OnClick", click)
        b:SetScript("OnEnter", function(self) Tip(self, "ANCHOR_RIGHT", text, {help}) end)
        b:SetScript("OnLeave", GameTooltip_Hide)
        return b
    end
    local menu, buttons
    local function closeList()
        if menu then menu:Hide() end
    end
    local function apply(action, section)
        closeList()
        if InCombatLockdown() then return end
        for _, row in ipairs({p.worldSize, p.miniSize, p.worldDetail, p.miniDetail}) do row:Flush() end
        local query = p.search:GetText()
        if icons.ApplyTool(p.entries, action, section) then
            p:Populate()
            p.search:SetText(query)
        end
    end
    local function showList(owner, choices)
        if not menu then
            menu = CreateFrame("Frame", nil, p, "BackdropTemplate")
            menu:SetFrameLevel(p:GetFrameLevel()+30)
            menu:EnableMouse(true)
            menu:SetClampedToScreen(true)
            Dress(menu)
            menu:Hide()
            buttons = {}
        end
        if menu:IsShown() and menu.owner == owner then closeList() return end
        menu.owner = owner
        menu:ClearAllPoints()
        menu:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
        menu:SetSize(164, 26*#choices+12)
        local store = Questie.db.profile.iconTools
        for i, spec in ipairs(choices) do
            local action = spec[1]
            local b = buttons[i] or button(menu, "", 150, "", function(self) apply(self.action) end)
            buttons[i] = b
            b.action = action
            b:SetText(action)
            b:SetEnabled(action ~= "Custom" or store.custom ~= nil)
            b:SetScript("OnEnter", function(self) Tip(self, "ANCHOR_RIGHT", action, {spec[2]}) end)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", 7, -7-(i-1)*26)
            b:Show()
        end
        for i=#choices+1,#buttons do buttons[i]:Hide() end
        menu:Show()
        fade(menu)
    end
    local presets = {
        {"Questing", "Show quest offers, active quests, turn-ins and objectives. Keep travel, inns and repairs."},
        {"Exploration", "Show unexplored places, counts and travel. Hide quest offers and objectives."},
        {"Professions", "Show trainers, vendors, services and travel. Hide quest offers and objectives."},
        {"Minimal", "Keep turn-ins. Hide quest offers, active badges, objectives, travel and services."},
        {"Custom", "Restore your saved choices and sizes. Your first preset saves the previous setup automatically."},
        {"Save Custom", "Replace Custom with the current icon choices and sizes on both maps."},
    }
    local copies = {
        {"World to Mini", "Copy visibility and sizes to the minimap for shared icons, including overall size."},
        {"Mini to World", "Copy visibility and sizes to the world map for shared icons, including overall size."},
    }
    local preset = button(p, "Presets v", 84, "Change the visible icon categories or save Custom.", function(b) showList(b,presets) end)
    preset:SetPoint("TOPLEFT", 12, -65)
    local copy = button(p, "Copy v", 67, "Copy shared preferences in either direction.", function(b) showList(b,copies) end)
    copy:SetPoint("LEFT", preset, "RIGHT", 4, 0)
    p.undo = button(p, "Undo", 58, "Restore the state before the last preset, copy or category reset.", function() apply("Undo") end)
    p.undo:SetPoint("LEFT", copy, "RIGHT", 4, 0)
    p.modified = CreateFrame("CheckButton", nil, p, "UICheckButtonTemplate")
    p.modified:SetSize(23,23)
    p.modified:SetPoint("TOPRIGHT", -96, -64)
    local caption = title(p, "Modified only")
    caption:SetPoint("LEFT", p.modified, "RIGHT", 0, 0)
    p.modified:SetScript("OnClick", function(self)
        closeList()
        p.onlyChanged = self:GetChecked()
        p:Filter()
    end)
    p.modified:SetScript("OnEnter", function(self)
        Tip(self, "ANCHOR_RIGHT", "Modified only", {"Compare against defaults or the first recorded choice for provider settings."})
    end)
    p.modified:SetScript("OnLeave", GameTooltip_Hide)
    title(p, "World Map"):SetPoint("TOPRIGHT", -126, -96)
    title(p, "Minimap"):SetPoint("TOPRIGHT", -65, -96)
    p.scroll:ClearAllPoints()
    p.scroll:SetPoint("TOPLEFT", 10, -114)
    p.scroll:SetPoint("BOTTOMRIGHT", -30, 44)

    local function sizeRow(mini)
        local row = CreateFrame("Frame", nil, p.list)
        row:SetHeight(30)
        title(row, mini and "Minimap" or "World Map"):SetPoint("LEFT", 3, 0)
        local percent = title(row, "")
        percent:SetPoint("RIGHT", -58, 0)
        local slider = CreateFrame("Slider", nil, row, "OptionsSliderTemplate")
        row.slider = slider
        slider:SetPoint("LEFT", 74, 0)
        slider:SetPoint("RIGHT", -102, 0)
        slider:SetHeight(16)
        slider:SetMinMaxValues(50, 200)
        slider:SetValueStep(5)
        slider:SetObeyStepOnDrag(true)
        if slider.Low then slider.Low:Hide() end
        if slider.High then slider.High:Hide() end
        local reset = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        row.reset = reset
        reset:SetSize(52, 21)
        reset:SetPoint("RIGHT", -1, 0)
        reset:SetText("Reset")
        reset:SetScript("OnClick", function() slider:SetValue(100) end)
        -- Reuse the current pin's measured scale when available. For hidden
        -- markers use their artwork dimensions and the saved map multipliers.
        local disk = row:CreateTexture(nil, "ARTWORK")
        disk:SetPoint("CENTER", row, "LEFT", 101, 0)
        disk:Hide()
        local preview = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        preview:SetPoint("CENTER", row, "LEFT", 101, 0)
        local function paint(value)
            if not row.entry then preview:SetText("") return end
            local size = math.max(1, math.floor(row.base * value + 0.5))
            if row.withBadge then
                disk:SetSize(size, size)
                size = math.floor(size * 20 / 27 + 0.5)
            end
            local art = row.art:gsub(":18:18", ":"..size..":"..size)
            preview:SetText(art)
        end
        function row:Preview(e, value)
            slider:ClearAllPoints()
            slider:SetPoint("LEFT", e and 135 or 74, 0)
            slider:SetPoint("RIGHT", -102, 0)
            self.withBadge = e and (e.markerID == "active" or (e.turnin and not mini)) and ns.QuestPinStyle and ns.QuestPinStyle.badge
            if self.withBadge then S.Look(disk, self.withBadge) disk:Show() else disk:Hide() end
            if not e then paint(value) return end
            local look = self.option and self.option.preview or e.control and e.control.preview
            self.art = e.label:match("|T.-|t") or e.label:match("|A.-|a")
            if type(look) == "table" then
                if look.atlas and C_Texture and C_Texture.GetAtlasInfo(look.atlas) then self.art = "|A:"..look.atlas..":18:18|a"
                elseif look.texture then self.art = "|T"..look.texture..":18:18|t" end
            elseif look then self.art = "|T"..look..":18:18|t" end
            self.art = self.art or "|TInterface\\GossipFrame\\IncompleteQuestIcon:18:18|t"
            local base = type(look) == "table" and look.size or 16
            local profile = Questie.db.profile
            if e.markerID == "active" then base = mini and 18 or 27
            elseif mini and e.service then base = 16 * (profile.globalMiniMapTownsfolkScale or 0.7)
            elseif e.objective or (mini and self.option and self.option.category) then
                base = 16 * (mini and profile.globalMiniMapScale or profile.globalScale or 0.7)
            end
            if mini and e.miniSizeKey and mod.MinimapMarkerBase then
                base = mod.MinimapMarkerBase(e.miniSizeKey) or base
            end
            self.base = base * icons.Size(mini)
            if icons.Measure then
                self.base = icons.Measure(e, mini, p, value) or self.base
                slider:ClearAllPoints()
                slider:SetPoint("LEFT", math.max(135, 107 + self.base), 0)
                slider:SetPoint("RIGHT", -102, 0)
            else
                self.base = 12
            end
            paint(value)
        end
        function row:Flush()
            local apply = self.pending
            self.pending = nil
            if apply then ns.OutOfCombat(self, apply) end
        end
        function row:Bind(entry)
            self:Flush()
            self.entry = entry
            self.key = entry and (mini and entry.miniSizeKey or entry.sizeKey)
            self.option = entry and (mini and entry.mini or (not mini and entry.control))
            local value = self.option and self.option.getSize and self.option.getSize() or icons.Size(mini, self.key)
            self:Preview(entry, value)
            self.binding = true
            slider:SetValue(value * 100)
            self.binding = nil
            percent:SetText(math.floor(value * 100 + 0.5) .. "%")
        end
        slider:SetScript("OnValueChanged", function(_, value)
            if row.binding then return end
            if InCombatLockdown() then row:Bind(row.entry) return end
            value = math.floor(value / 5 + 0.5) * 5
            percent:SetText(value .. "%")
            paint(value/100)
            local option, key, entry = row.option, row.key, row.entry
            row.pending = function()
                if option and option.setSize then option.setSize(value / 100)
                else icons.SetSize(mini, key, value / 100, entry and entry.service) end
                if mini and entry and entry.sizeButton then entry.sizeButton:SetText(value .. "%") end
            end
            if not row.waiting then
                row.waiting = true
                C_Timer.After(0.08, function() row.waiting = nil row:Flush() end)
            end
        end)
        return row
    end
    p.allTitle = title(p.list, "All icon sizes")
    p.allTitle:SetPoint("TOPLEFT", 4, -4)
    p.worldSize, p.miniSize = sizeRow(false), sizeRow(true)
    p.worldDetail, p.miniDetail = sizeRow(false), sizeRow(true)

    local function update(box, option, blocked)
        box:SetShown(option ~= nil)
        if not option then return end
        local enabled = option.enabled == nil or option.enabled == true
            or (type(option.enabled) == "function" and option.enabled())
        box:SetEnabled(not blocked and not not enabled)
        local checked, partial = option.get()
        box:SetChecked(not blocked and not not checked)
        return partial
    end
    function p:UpdateChecks()
        for _, row in ipairs(self.checks) do
            local e = row.entry
            if not e then break end
            local profile = Questie.db.profile
            local partial = update(row.world, e.control, e.turnin and profile.enableTurnins == false)
            update(row.mini, e.mini, e.turnin and profile.enableMinimapTurnins == false)
            local suffix = e.flightGroup and partial and "  |cffe0b965(some sources)|r"
                or e.objective and profile.enableObjectives == false and "  |cffb8aa90(off)|r" or ""
            row.label:SetText(e.label .. suffix)
        end
    end
    local function checkbox(row, mini)
        local box = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
        box:SetSize(24, 24)
        box:SetScript("OnClick", function(self)
            if not InCombatLockdown() then
                local entry = row.entry
                icons.SetOneSurface(mini and entry.mini or entry.control, not not self:GetChecked())
                if ns.NotifyOptions then ns.NotifyOptions() end
            end
            p:UpdateChecks()
            if p.onlyChanged then p:Filter(true) end
        end)
        box:SetScript("OnEnter", function(self)
            local e = row.entry
            local surface = mini and "Minimap" or "World Map"
            local source = mini and e.miniSource or (not mini and e.source)
            local help = e.flightGroup and "Toggle all supported world map flight masters."
                or e.turnin and "Show quest turn-ins must be on for this map."
                or e.label == "Show quest turn-ins" and "Show completed quest locations on this map only."
                or e.objectiveGroup and "Toggle all objectives on this map. The arrow opens individual filters and sizes."
                or e.objective and "Toggle this type on this map. Enable Objectives above first."
                or source and ("Provided by " .. source)
                or "Changes only this map, even when linked in advanced settings."
            local reason = icons.VisibilityHint and icons.VisibilityHint(e, mini)
            Tip(self, "ANCHOR_RIGHT", e.label, {surface}, {reason or help}, reason and {help, 0.82, 0.75, 0.6})
        end)
        box:SetScript("OnLeave", GameTooltip_Hide)
        return box
    end
    local function makeRow()
        local row = CreateFrame("Frame", nil, p.list)
        row:SetHeight(26)
        row.heading = title(row, "")
        row.heading:SetPoint("BOTTOMLEFT", row, "TOPLEFT", 4, 6)
        row.star = CreateFrame("Button", nil, row)
        row.star:SetSize(20, 20)
        row.star.icon = row.star:CreateTexture(nil, "ARTWORK")
        row.star.icon:SetSize(15,15)
        row.star.icon:SetPoint("CENTER")
        if row.star.icon.SetTexture then row.star.icon:SetTexture(STAR) end
        row.star:SetHighlightTexture("Interface\\Buttons\\CheckButtonHilight")
        row.star:SetScript("OnLeave", GameTooltip_Hide)
        row.star:SetScript("OnClick", function()
            icons.Favorite(row.entry)
            p:Filter()
        end)
        row.star:SetPoint("LEFT", 1, 0)
        row.star:SetScript("OnEnter", function(self)
            Tip(self, "ANCHOR_RIGHT", row.entry.star and "Remove favorite" or "Pin to Favorites", {row.entry.label})
        end)
        row.restore = button(row, "Reset", 52, "Reset only this category. Provider choices return to their first recorded values.", function()
            apply("Reset", row.category)
        end)
        row.restore:SetPoint("BOTTOMRIGHT", row, "TOPRIGHT", -2, 2)
        row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.label:SetPoint("LEFT", 4, 0)
        row.label:SetJustifyH("LEFT")
        row.label:SetWordWrap(false)
        row.world, row.mini = checkbox(row, false), checkbox(row, true)
        row.mini:SetPoint("RIGHT", -49, 0)
        -- A percentage opens the minimap slider when visibility belongs to the provider.
        row.miniPercent = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        row.miniPercent:SetPoint("RIGHT", -36, 0)
        row.miniPercent:SetSize(50, 21)
        local arrow = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        row.arrow = arrow
        arrow:SetSize(24, 21)
        arrow:SetPoint("RIGHT", -2, 0)
        local function toggleSizes()
            -- Keep the clicked arrow in place when a slider above it closes.
            p.anchorRow, p.anchorTop = row, row.listTop
            if row.entry.objectiveGroup then
                p.objectivesOpen = not p.objectivesOpen
                p.target = nil
            elseif p.target == row.entry then p.target = nil else p.target = row.entry end
            p:Filter(true)
            if p.target then
                if p.worldDetail:IsShown() then fade(p.worldDetail) end
                if p.miniDetail:IsShown() then fade(p.miniDetail) end
            end
            p.anchorRow, p.anchorTop = nil, nil
        end
        arrow:SetScript("OnClick", toggleSizes)
        row.miniPercent:SetScript("OnClick", toggleSizes)
        row.miniPercent:SetScript("OnEnter", function(self)
            Tip(self, "ANCHOR_RIGHT", row.entry.label, {"Click to change minimap size."})
        end)
        row.miniPercent:SetScript("OnLeave", GameTooltip_Hide)
        arrow:SetScript("OnEnter", function(self)
            local e, lines = row.entry, {}
            if e.objectiveGroup then
                Tip(self, "ANCHOR_RIGHT", e.label, {"Show or hide individual objective icons and sizes."})
                return
            end
            if e.miniSource == "Blizzard" and e.miniSizeKey then
                lines[3] = {"Custom minimap sizes use addon pins. Reset restores Blizzard tracking."}
            end
            local function describe(label, mini, key, option)
                if not key and not (option and option.getSize) then return end
                local size = option and option.getSize and option.getSize() or icons.Size(mini, key)
                lines[#lines+1] = {label .. "  " .. math.floor(size * 100 + 0.5) .. "%"}
            end
            describe("World Map", false, e.sizeKey, e.control)
            describe("Minimap", true, e.miniSizeKey, e.mini)
            Tip(self, "ANCHOR_RIGHT", e.label, lines[1], lines[2], lines[3] or {"Click to toggle size sliders."})
        end)
        arrow:SetScript("OnLeave", GameTooltip_Hide)
        return row
    end
    function p:LayoutIcons(query, keepScroll)
        closeList()
        local y, section, count = 0, nil, 0
        local width = self.list:GetWidth()
        local offset = keepScroll and self.scroll:GetVerticalScroll() or 0
        local function place(frame, height)
            frame:ClearAllPoints()
            frame:SetPoint("TOPLEFT", 0, -y)
            frame:SetWidth(width)
            frame:Show()
            y = y + height
        end
        local globals = query == "" and (not self.onlyChanged or icons.Size(false) ~= 1 or icons.Size(true) ~= 1)
        self.allTitle:SetShown(globals)
        self.worldSize:SetShown(globals)
        self.miniSize:SetShown(globals)
        if globals then
            y = 22
            place(self.worldSize, 30)
            place(self.miniSize, 30)
        end
        self.worldDetail:Hide()
        self.miniDetail:Hide()
        local expanded, expandedTop
        local ordered = {}
        for _, row in ipairs(self.checks) do
            if row.entry and row.entry.star then ordered[#ordered+1] = row end
        end
        for _, row in ipairs(self.checks) do
            if not row.entry or not row.entry.star then ordered[#ordered+1] = row end
        end
        for _, row in ipairs(ordered) do
            local e = row.entry
            local match = e and row.searchText:lower():find(query, 1, true)
            if match and self.onlyChanged and not icons.Modified(e) then match = false end
            if match and not self.onlyChanged and not e.star and e.objective and self.hasObjectiveGroup and query == "" and not self.objectivesOpen then match = false end
            row:SetShown(not not match)
            if match then
                count = count + 1
                local group = e.star and "Favorites" or e.objective and self.hasObjectiveGroup and "Quest objectives" or e.section
                row.category = e.objective and "Quest objectives" or e.section
                row.star.icon:SetAlpha(e.star and 1 or 0.36)
                row.heading:SetText(group)
                row.heading:SetShown(section ~= group)
                row.restore:SetShown(not e.star and section ~= group)
                if section ~= group then section = group y = y + 26 end
                if self.anchorRow == row and self.anchorTop then
                    offset = math.max(0, offset + y - self.anchorTop)
                end
                row.listTop = y
                place(row, 26)
                local open = e.objectiveGroup and self.objectivesOpen
                row.arrow:SetShown((e.objectiveGroup and query == "") or e.sizeKey ~= nil or e.miniSizeKey ~= nil or not not (e.control and e.control.setSize))
                row.arrow:SetText((open or self.target == e) and "v" or ">")
                if open and query == "" and self.anchorRow == row then
                    expandedTop, expanded = y - 26, y + self.objectiveCount * 26
                end
                if self.target == e then
                    expandedTop = y - 26
                    if e.sizeKey or (e.control and e.control.setSize) then
                        self.worldDetail:Bind(e)
                        local height = math.max(30, math.ceil(self.worldDetail.base * 2) + 4)
                        self.worldDetail:SetHeight(height)
                        place(self.worldDetail, height)
                    end
                    if e.miniSizeKey then
                        self.miniDetail:Bind(e)
                        local height = math.max(30, math.ceil(self.miniDetail.base * 2) + 4)
                        self.miniDetail:SetHeight(height)
                        place(self.miniDetail, height)
                    end
                    expanded = y
                end
            end
        end
        if not expanded then self.target = nil end
        self.list:SetHeight(math.max(1, y))
        if keepScroll and expanded then
            offset = math.min(expandedTop, math.max(offset, expanded - self.scroll:GetHeight()))
        end
        if keepScroll then offset = math.min(offset, math.max(0, y - self.scroll:GetHeight())) end
        self.scroll:SetVerticalScroll(offset)
        return count + (self.onlyChanged and globals and 1 or 0)
    end
    function p:Populate()
        self.target = nil
        self.worldSize:Bind(nil)
        self.miniSize:Bind(nil)
        local entries = icons.PanelRows()
        self.entries = entries
        if icons.PrepareRows then icons.PrepareRows(entries) end
        local tools = Questie.db.profile.iconTools
        self.undo:SetEnabled(tools and tools.undo ~= nil or false)
        self.objectivesOpen, self.hasObjectiveGroup, self.objectiveCount = false, false, 0
        for _, e in ipairs(entries) do
            if e.objectiveGroup then self.hasObjectiveGroup = true end
            if e.objective then self.objectiveCount = self.objectiveCount + 1 end
        end
        local width = math.min(510, math.max(338, sc:GetWidth() - 24))
        self:SetSize(width, math.min(560, math.max(280, sc:GetHeight() - 85)))
        self.list:SetWidth(width - 40)
        for i, e in ipairs(entries) do
            local row = self.checks[i] or makeRow()
            self.checks[i] = row
            row.entry = e
            local sizeOnly = e.miniSizeKey ~= nil and not e.mini
            row.miniPercent:SetShown(sizeOnly)
            if sizeOnly then
                e.sizeButton = row.miniPercent
                row.miniPercent:SetText(math.floor(icons.Size(true, e.miniSizeKey) * 100 + 0.5) .. "%")
            end
            row.heading:SetText(e.section)
            local indent = e.objective and self.hasObjectiveGroup and 16 or 0
            row.label:ClearAllPoints()
            row.label:SetPoint("LEFT", 25 + indent, 0)
            row.label:SetWidth(width - 210 - indent)
            row.world:ClearAllPoints()
            row.world:SetPoint("RIGHT", -114, 0)

            row.searchText = (e.objective and "Quest objectives" or e.section) .. " " .. e.label:gsub("|T.-|t", ""):gsub("|A.-|a", "")
            if e.miniSizeKey then row.searchText = row.searchText .. " minimap size" end
        end
        for i = #entries+1, #self.checks do self.checks[i].entry = nil end
        self.search:SetText("")
        self:Filter()
        self:UpdateChecks()
    end
    p:HookScript("OnHide", function()
        closeList()
        for _, row in ipairs({p.worldSize,p.miniSize,p.worldDetail,p.miniDetail}) do row:Flush() end
    end)
end

local function ToggleMapIcons()
    if iconPanel and iconPanel:IsShown() then iconPanel:Hide() return end
    if InCombatLockdown() then return end
    local icons = ns.MapIcons
    if not icons.mapList then ns:Print("Map icons are still loading.") return end
    mod.CloseMenu()
    if shortcutsPanel then shortcutsPanel:Hide() end
    if not iconPanel then
        iconPanel = CreateSearchPanel("DevsBetterMapIcons", "Map icons", true)
        local p = iconPanel
        p.rowHeight = 26
        BindIconList(p, icons)
        local settings = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
        settings:SetPoint("BOTTOMLEFT", 12, 10)
        settings:SetPoint("BOTTOMRIGHT", -12, 10)
        settings:SetHeight(24)
        settings:SetText(L["All icon settings"])
        settings:SetScript("OnClick", function() p:Hide() ns.OpenOptions("icons") end)
        hooksecurefunc(optionsEngine, "RefreshStates", function()
            if p:IsVisible() then p:UpdateChecks() end
        end)
    end
    iconPanel:Populate()
    iconPanel:Show()
    RefreshToolbarSelection()
end

local TOOL_GAP, TOOL_PAD, TOOL_COMPACT = 3, 4, 30

RefreshToolbarSelection = function()
    if not toolbar then return end
    for _, button in ipairs(toolbar.buttons) do
        local active = button.isOpen() == true
        button.selected:SetShown(active)
        button.underline:SetShown(active)
        if active then button.label:SetTextColor(1, 0.82, 0.36)
        else button.label:SetTextColor(1, 0.95, 0.85) end
    end
end

PlaceToolbar = function(edge)
    if not toolbar then return end
    local x = math.max(BottomLeftInset(), edge == "left" and 54 or 0)
    local left, right = sc:GetLeft(), sc:GetRight()
    local limit = mod.BottomControlsLeft and mod.BottomControlsLeft(true) or right
    local room = left and limit and limit - left - x - 8 or sc:GetWidth() - x - 8
    local reserve = edge == "bottom" and RAIL_MAIN[2] + RAIL_FAV[2] + RAIL_ARROW + 28 or 0
    if not edge and mod.db.mapButtons then reserve = TOGGLE + 52 end
    -- Keep the primary navigation labels as long as they fit.
    local mode = toolbar.fullWidth + reserve <= room and "full"
        or toolbar.mediumWidth + reserve <= room and "medium" or "compact"
    local width = toolbar[mode .. "Width"]
    local raised = width + reserve > room
    local y = raised and BAR_Y + 54 or BAR_Y
    toolbarEnd = not raised and x + width or nil
    if toolbar.lastX == x and toolbar.lastY == y and toolbar.mode == mode then return end
    toolbar.lastX, toolbar.lastY = x, y
    toolbar:SetWidth(width)
    toolbar:ClearAllPoints()
    toolbar:SetPoint("BOTTOMLEFT", sc, "BOTTOMLEFT", x, y)
    if toolbar.mode == mode then return end
    toolbar.mode = mode
    for _, button in ipairs(toolbar.buttons) do
        local compact = mode == "compact" or (mode == "medium" and not button.primary)
        button:SetWidth(compact and TOOL_COMPACT or button.fullWidth)
        button.label:SetShown(not compact)
        button.icon:ClearAllPoints()
        if compact then button.icon:SetPoint("CENTER")
        else button.icon:SetPoint("LEFT", 6, 0) end
    end
end

-- Forever map controls. Use the live providers' own switches and the existing stitched renderer.
local beta = {}
if ns.Client == "Forever" then
    -- Respect existing draw priorities independently of the toolbar.
    local defaults = {
        "userpins", "complete", "quests", "questoffers", "low", "questAreas", "flight",
        "dungeons", "boats", "vendor", "classTrainer", "mailbox", "innkeeper", "explore",
    }
    local ranks, rankedOrder
    local function rebuild()
        local known, seen, count = {}, {}, 0
        for _, key in ipairs(defaults) do known[key] = true end
        ranks, rankedOrder = {}, mod.db.layerOrder
        for _, list in ipairs({rankedOrder or {}, defaults}) do
            for _, key in ipairs(list) do
                if known[key] and not seen[key] then
                    count = count + 1
                    seen[key] = true
                    ranks[key] = (#defaults - count) * 17 + 6
                end
            end
        end
    end
    function beta.key(key, data)
        if key == "quests" and type(data) == "table" and data.complete then return "complete" end
        if key == "questoffers" and type(data) == "table" and data.iconType == Questie.ICON_TYPE_AVAILABLE_GRAY then return "low" end
        if key == "zeppelins" then return "boats" end
        if key:match("^explore") then return "explore" end
        return key:gsub("^tf_", "")
    end
    function S.BetaLevel(key, data, fallback, original)
        if not S.iconLevel or not mod.db then return original or fallback end
        if not ranks or rankedOrder ~= mod.db.layerOrder then rebuild() end
        local r = ranks[beta.key(key, data)]
        if not r then return original or fallback end
        -- A provider may enumerate the same quests in a different order after
        -- changing maps. Use the quest ID within its layer, never the pool slot.
        local id = type(data) == "table" and (data.Id or data.id)
        local tie = tonumber(fallback) or 0
        if type(id) == "number" and (key == "quests" or key == "questoffers" or key == "complete" or key == "low") then
            tie = id
        end
        return S.iconLevel + r + tie % 16
    end
    local manualLayers = {
        ["Flight Master"]="flight", ["Innkeeper"]="innkeeper", ["Mailbox"]="mailbox",
        ["Class Trainer"]="classTrainer", ["Vendor"]="vendor",
    }
    function S.BetaQuestLevel(icon, fallback)
        local d = icon.data
        if type(d) ~= "table" then return fallback end
        local k
        if icon.isManualIcon then
            k = manualLayers[icon.manualType]
            if not k then return fallback end
        else
            k = d.Type == "available" and "questoffers" or d.Type == "complete" and "complete" or "quests"
            if d.Icon == Questie.ICON_TYPE_AVAILABLE_GRAY or d.IconType == Questie.ICON_TYPE_AVAILABLE_GRAY then k = "low" end
        end
        return S.BetaLevel(k, d, 0, fallback)
    end
    local elapsed, nextScan, hovered = 0
    local view = {}
    local last
    local highlights = {}
    local lines
    local function trackerHover()
        local row = lines and lines.hoverLine
        if row and row.Quest and row:IsVisible() and Questie.db.profile.trackerMapHover ~= false then
            return row.Quest.Id
        end
    end
    local function different(a, b)
        return not b or math.abs(a[3] / b[3] - 1) > 0.015
            or math.max(math.abs(a[1]-b[1]), math.abs(a[2]-b[2])) * a[3] > 0.018
    end
    local function clear()
        if lines and lines.HighlightFromMap then lines.HighlightFromMap(nil) end
        for _, tex in ipairs(highlights) do tex:Hide() end
        hovered = nil
    end
    local function highlight(target, i)
        local tex = highlights[i]
        if not tex then
            tex = CreateFrame("Frame", nil, beta.overlay)
            -- Gold corners with a dark keyline remain visible on both fog and snow.
            for _, x in ipairs({-1,1}) do
                for _, y in ipairs({-1,1}) do
                    for pass=1,2 do
                        local pad = pass == 1 and 2 or 0
                        for axis=1,2 do
                            local bar = tex:CreateTexture(nil, pass == 1 and "BACKGROUND" or "ARTWORK")
                            bar:SetSize((axis == 1 and 10 or 2) + pad, (axis == 1 and 2 or 10) + pad)
                            bar:SetPoint("CENTER", tex, "CENTER", x*(axis == 1 and 12 or 16), y*(axis == 1 and 16 or 12))
                            if pass == 1 then bar:SetColorTexture(0.09,0.04,0.01,1)
                            else bar:SetColorTexture(1,0.78,0.17,1) end
                        end
                    end
                end
            end
            highlights[i] = tex
        end
        tex:ClearAllPoints()
        tex:SetPoint("CENTER", target, "CENTER")
        tex:SetSize(36, 36)
        tex:Show()
    end
    -- Linked highlighting never changes marker visibility or input.
    local function scan(hoverID)
        local glow, over = 0, nil
        local mouse = GetMouseFoci and (GetMouseFoci() or {})[1] or (GetMouseFocus and GetMouseFocus())
        -- The mouse already identifies the pin. Enumerate the log's matching
        -- markers only while the user actually hovers a quest row.
        if mouse and not (mouse.IsForbidden and mouse:IsForbidden()) and not (mouse.IsProtected and mouse:IsProtected()) then
            local pin = mouse.icon or mouse
            if type(pin) ~= "table" or (pin.IsForbidden and pin:IsForbidden()) or type(pin.data) ~= "table" then pin = mouse end
            local d = pin.data
            if type(d) == "table" and pin.IsVisible and pin:IsVisible() and pin:GetEffectiveAlpha() >= 0.15 then
                if pin.omIconKey == "quests" or pin.omIconKey == "questoffers" then over = d.id
                elseif not pin.isManualIcon and not pin.miniMapIcon and d.Id and
                    (pin.UiMapID or pin == mouse.icon or pin:GetParent() == sc) then over = d.Id end
            end
        end
        over = over or mod.hoverAreaQuest
        if lines and lines.HighlightFromMap then
            lines.HighlightFromMap(Questie.db.profile.trackerMapHover ~= false and over or nil)
        end
        if hoverID then
            local function visit(pin, id)
                if id == hoverID and pin:IsVisible() and pin:GetEffectiveAlpha() >= 0.15 then
                    glow = glow+1
                    highlight(pin, glow)
                end
            end
            for _, key in ipairs({"quests","questoffers"}) do
                local set = S.GetPinSet(key)
                if set and set.frame:IsVisible() then
                    for _, pin in ipairs(set.pins) do
                        if type(pin.data) == "table" then visit(pin, pin.data.id) end
                    end
                end
            end
            local each = mod.OwnViewOn and mod.OwnViewOn() and mod.EachMovingQuestMarker or mod.EachQuestMarker
            if each then
                each(function(icon)
                    if not icon.isManualIcon and type(icon.data) == "table" then visit(icon, icon.data.Id) end
                end)
            end
        end
        for i=glow+1,#highlights do highlights[i]:Hide() end
        if over ~= hovered then
            if beta.row then beta.row:Hide() end
            hovered = over
            local row = over and QuestLogQuests_GetQuestButton and QuestLogQuests_GetQuestButton(over)
            if row and row:IsVisible() then
                if not row.betaLit then
                    row.betaLit = row:CreateTexture(nil, "BACKGROUND")
                    row.betaLit:SetAllPoints()
                    row.betaLit:SetColorTexture(0.72, 0.41, 0.04, 0.24)
                    row:HookScript("OnHide", function(self) self.betaLit:Hide() end)
                end
                beta.row = row.betaLit
                beta.row:Show()
            end
        end
    end
    function beta.setup(level)
        local overlay = CreateFrame("Frame", nil, sc)
        beta.overlay = overlay
        overlay:SetAllPoints()
        overlay:SetFrameLevel(level-1)
        overlay:SetClipsChildren(true)
        -- The percentage controls terrain. Exploration markers and counts have separate switches in Icons.
        local function terrainAction()
            local scope = mod.char and mod.char.unexploredOwn and mod.char or mod.db
            local current = mod.Unexplored()
            if current == "hide" or current == "dim" then
                return "show", "Reveal unexplored terrain", scope, current
            end
            if scope.lastUnexploredMode == "dim" then return "dim", "Darken unexplored terrain" end
            return "hide", "Hide unexplored terrain"
        end
        local function terrainTip(button)
            local _, action = terrainAction()
            Tip(button, "ANCHOR_BOTTOM", action, { "Changes the map display only. Exploration progress stays the same." })
        end
        local explore = CreateFrame("Button", nil, overlay, "UIPanelButtonTemplate")
        explore:SetSize(104, 26)
        explore:SetPoint("TOPLEFT", 6, -5)
        explore:SetText("Explore")
        explore:SetScript("OnEnter", terrainTip)
        explore:SetScript("OnLeave", GameTooltip_Hide)
        explore:SetScript("OnClick", function(button)
            if InCombatLockdown() then return end
            local mode, _, scope, previous = terrainAction()
            if scope then scope.lastUnexploredMode = previous end
            mod.SetUnexplored(mode)
            if GameTooltip:GetOwner() == button then terrainTip(button) end
        end)
        lines = utils.trackerLines
        overlay:HookScript("OnHide", function() clear() if beta.row then beta.row:Hide() end end)
        overlay:SetScript("OnUpdate", function(_,dt)
            elapsed = elapsed+dt
            local hoverID = trackerHover() or utils.mapHover
            local moving = mod.Zooming() or (mod.LivePanning and mod.LivePanning()) or false
            local own = mod.OwnViewOn and mod.OwnViewOn() or false
            local switched = beta.own ~= own or beta.moving ~= moving
            if not switched and beta.lastHover == hoverID and elapsed < (moving and 0.06 or 0.10) then return end
            beta.own, beta.moving = own, moving
            elapsed = 0
            local u,v,z = mod.ViewNow()
            local active = u and z and z > 0 and not InCombatLockdown() and not mod.instanceWorldHidden
            if beta.controlsVisible ~= (not not active) then
                beta.controlsVisible = not not active
                explore:SetShown(beta.controlsVisible)
            end
            if not active then
                beta.lastHover, nextScan, last = hoverID, 0, nil
                clear()
                if beta.row then beta.row:Hide() end
                return
            end
            local now = GetTime()
            view[1], view[2], view[3] = u,v,z
            local changed = different(view, last) or switched
            if changed then
                last = last or {}
                last[1], last[2], last[3] = u,v,z
            end
            if switched then nextScan = 0 end
            if now >= (nextScan or 0) or beta.lastHover ~= hoverID then
                beta.lastHover = hoverID
                nextScan = now + (moving and 0.12 or 0.24)
                scan(hoverID)
                if moving then return end
                if not changed and now < (beta.nextExplore or 0) then return end
                beta.nextExplore = now+1
                local chain = S.ChainAt(u,v)
                local id = chain and chain[#chain]
                local pct = id and mod.ExploredPercent and mod.ExploredPercent(id)
                local label = type(pct) == "number" and pct .. "% explored" or "Explore"
                if label ~= beta.exploreLabel then
                    beta.exploreLabel = label
                    explore:SetText(label)
                end
            end
        end)
    end
end

local function SetupMapToolbar(level)
    toolbar = CreateFrame("Frame", nil, map, "BackdropTemplate")
    toolbar:SetHeight(38)
    toolbar:SetFrameLevel(level)
    toolbar:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1,
    })
    toolbar:SetBackdropColor(0.075, 0.058, 0.043, 0.98)
    toolbar:SetBackdropBorderColor(EDGE[1], EDGE[2], EDGE[3], 1)
    toolbar.buttons = {}
    toolbar.fullWidth, toolbar.mediumWidth, toolbar.compactWidth = 2 * TOOL_PAD, 2 * TOOL_PAD, 2 * TOOL_PAD

    local function Add(label, icon, action, isOpen, description, binding, primary, group)
        local button = CreateFrame("Button", nil, toolbar)
        button:SetHeight(30)
        button.primary = primary
        local previous = toolbar.buttons[#toolbar.buttons]
        local gap = previous and (group and 11 or TOOL_GAP) or 0
        if group and previous then
            local rule = button:CreateTexture(nil, "ARTWORK")
            rule:SetSize(1, 20)
            rule:SetPoint("RIGHT", button, "LEFT", -5, 0)
            rule:SetColorTexture(0.8, 0.59, 0.28, 0.55)
        end
        if previous then button:SetPoint("LEFT", previous, "RIGHT", gap, 0)
        else button:SetPoint("LEFT", TOOL_PAD, 0) end
        button.icon = button:CreateTexture(nil, "ARTWORK")
        button.icon:SetSize(18, 18)
        SetIcon(button.icon, icon)
        button.icon:SetPoint("LEFT", 6, 0)
        button.label = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        button.label:SetPoint("LEFT", button.icon, "RIGHT", 5, 0)
        button.label:SetText(label)
        button.fullWidth = math.ceil(button.label:GetStringWidth()) + 37
        button:SetWidth(button.fullWidth)

        local highlight = button:CreateTexture(nil, "HIGHLIGHT")
        highlight:SetAllPoints()
        highlight:SetColorTexture(LIT[1], LIT[2], LIT[3], 0.16)
        button.selected = button:CreateTexture(nil, "BACKGROUND")
        button.selected:SetAllPoints()
        button.selected:SetColorTexture(LIT[1], LIT[2], LIT[3], 0.21)
        button.underline = button:CreateTexture(nil, "OVERLAY")
        button.underline:SetPoint("BOTTOMLEFT", 2, 0)
        button.underline:SetPoint("BOTTOMRIGHT", -2, 0)
        button.underline:SetHeight(2)
        button.underline:SetColorTexture(1, 0.75, 0.32, 1)
        button.isOpen = isOpen
        if binding == "find" then button:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        button:SetScript("OnClick", function(_, mouseButton)
            GameTooltip:Hide()
            if mouseButton == "RightButton" and binding == "find" then
                mod:ToggleFollow()
            else
                action()
            end
            RefreshToolbarSelection()
        end)
        button:SetScript("OnEnter", function(self) Tip(self, "ANCHOR_TOP", label, {description}, binding and BindingTip(binding)) end)
        button:SetScript("OnLeave", GameTooltip_Hide)
        toolbar.fullWidth = toolbar.fullWidth + button.fullWidth + gap
        toolbar.mediumWidth = toolbar.mediumWidth + (primary and button.fullWidth or TOOL_COMPACT) + gap
        toolbar.compactWidth = toolbar.compactWidth + TOOL_COMPACT + gap
        toolbar.buttons[#toolbar.buttons + 1] = button
    end

    if ns.Client == "Forever" then
        Add(L["Find me"], FIND_ICON, function() mod:FindMe() end,
            function() return mod.Following and mod.Following() end, "Center on your character. Right-click to toggle follow mode.", "find", true)
        Add("Bookmarks", Icon("INV_Misc_Map_01"), function() mod:TogglePins() end,
            mod.PinsShown, "Open saved locations. Right-click empty terrain to add one.", "pins")
    end
    Add(L["Icons"], Icon("INV_Misc_Spyglass_03"), ToggleMapIcons,
        function() return iconPanel and iconPanel:IsShown() end, "Search and toggle World Map and Minimap icons.", nil, true, true)
    Add(L["Shortcuts"], { texture = STAR }, ToggleShortcuts,
        function() return shortcutsPanel and shortcutsPanel:IsShown() end, "Search for buttons to add to the map or remove from it.", nil, false, true)
    Add(L["Tools"], Icon("INV_Misc_Gear_01"), function() SetOpen(not menu:IsShown()) end,
        function() return menu and menu:IsShown() end, L["Browse map tools and display options."], "menu", true)
    map:HookScript("OnHide", function()
        if iconPanel then iconPanel:Hide() end
        if shortcutsPanel then shortcutsPanel:Hide() end
    end)
    RefreshToolbarSelection()
end


function mod:SetupPanel(worldMap)
	map, sc = worldMap, worldMap.ScrollContainer
	local level = math.min(sc:GetFrameLevel() + 9300, 9950)
    if not PadView() then SetupMapToolbar(level) if beta.setup then beta.setup(level) end end
	-- (Find me's arrow turned as you face, while the map's shown: mod.TurnFindMe)
	CreateFrame("Frame", nil, map):SetScript("OnUpdate", function() mod.TurnFindMe() end)

	-- the OpenMap button, its icon alone, in the bottom-left corner: placed again whenever
	-- Blizzard refreshes its overlay buttons
	toggle = Tile(map, TOGGLE, TOGGLE, nil, true)
	toggle:SetFrameLevel(level)               -- (over the window's resize grip there: Window.lua)
	ShowIcon(toggle.icon, DEVSBETTERMAP_ICON)
	toggle:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	toggle:SetScript("OnClick", MapButtonClick)
	toggle:SetScript("OnEnter", function(self)
		Tip(self, "ANCHOR_TOP", "DeV’s World Map", { GoldKeys(L["Click: open settings"]) },
            { mod.RightClickTip(L["open map tools"]), 0.8, 0.8, 0.8 })
	end)
	toggle:SetScript("OnLeave", GameTooltip_Hide)
	map:HookScript("OnShow", PlaceToggle)
	map:HookScript("OnShow", LightToggle)
	if map.RefreshOverlayFrames then hooksecurefunc(map, "RefreshOverlayFrames", function() RefreshFavorites() end) end

	-- the favourites, in a row to the right of it, past an arrow that folds them away; the first
	-- time, a few to start with (a star in the menu adds more, a right-click takes one off)
	if not mod.db.trayStarted then
		mod.db.trayStarted = true
		if #mod.db.favorites == 0 then for _, id in ipairs(TRAY_START) do tinsert(mod.db.favorites, id) end end
	end
	trayArrow = CreateFrame("Button", nil, map)
	trayArrow:SetSize(20, FAV)
	trayArrow:SetPoint("BOTTOMLEFT", toggle, "BOTTOMRIGHT", 8, 3)
	trayArrow:SetFrameLevel(level)
	trayArrow.icon = trayArrow:CreateTexture(nil, "ARTWORK")
	trayArrow.icon:SetSize(24, 24)
	trayArrow.icon:SetPoint("CENTER")
	local hl = trayArrow:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints(trayArrow.icon)
	hl:SetTexture("Interface\\Buttons\\UI-Common-MouseHilight")
	hl:SetBlendMode("ADD")
	trayArrow:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    trayArrow:SetScript("OnClick", ShortcutArrowClick)
    trayArrow:SetScript("OnEnter", ShortcutArrowTip)
    trayArrow:SetScript("OnLeave", GameTooltip_Hide)
	favBar = CreateFrame("Frame", nil, map)
	favBar:SetHeight(FAV)
	favBar:SetPoint("BOTTOMLEFT", trayArrow, "BOTTOMRIGHT", 6, 0)
	favBar:SetFrameLevel(level)
	map:HookScript("OnShow", function() RefreshFavorites() C_Timer.After(0, RefreshFavorites) end)   -- (and once laid out)
	sc:HookScript("OnSizeChanged", RefreshFavorites)
	-- (full screen and back: the rail's edge is another)
	for _, method in ipairs({ "Maximize", "Minimize" }) do
		if map[method] then hooksecurefunc(map, method, function() C_Timer.After(0, RefreshFavorites) end) end
	end
	RefreshFavorites()

	-- the window's portrait (Blizzard's quest log book): OpenMap's icon, while it's stitching
	local border = map.BorderFrame
	if border and border.SetPortraitToAsset and not PadView() then
		local function Portrait()
			border:SetPortraitToAsset(mod.IsStitched() and ns.Media.path .. "Textures\\OpenMapIconRound" or "Interface\\QuestFrame\\UI-QuestLog-BookIcon")
		end
		Portrait()
		map:HookScript("OnShow", Portrait)
		if map.Minimize then hooksecurefunc(map, "Minimize", Portrait) end
		mod.RefreshPortrait = Portrait
	end

	-- the floating menu
	menu = CreateFrame("Frame", "DevsBetterMapMenu", map, "BackdropTemplate")
	local pad = mod.padRoots      -- (the gamepad's cursor presses their buttons: Gamepad.lua)
	pad[#pad + 1], pad[#pad + 2], pad[#pad + 3], pad[#pad + 4] = toggle, trayArrow, favBar, menu
	W = math.max(MIN_W, math.min(MAX_W, tonumber(mod.db.menuWidth) or 700))
	-- (the controller view: no wider than the map's view, where the pad's cursor reaches)
	if PadView() and sc:GetWidth() and sc:GetWidth() > 0 then W = math.max(MIN_W, math.min(W, sc:GetWidth() - 8)) end
	menu:SetWidth(W)
	-- (over the quest log, which Blizzard puts in the HIGH strata: the map's own is lower, so at any
	-- frame level the menu went behind it where they overlap)
	menu:SetFrameStrata("DIALOG")
	menu:SetFrameLevel(level + 5)
	Dress(menu)
	menu:EnableMouse(true)
	menu:SetMovable(true)
	menu:SetClampedToScreen(true)
	menu:RegisterForDrag("LeftButton")
	menu:SetScript("OnDragStart", function(self) self:StartMoving() end)
	menu:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		self:SetUserPlaced(false)
		-- kept on the screen, so it stays put while the map window moves
		mod.db.menuPos = { self:GetLeft(), self:GetTop(), screen = true }
		Place()
	end)
	local title = menu:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", PAD, -13)
    title:SetPoint("TOPRIGHT", -44, -13)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    title:SetText(L["Map tools"])
	-- the close button over everything else in the menu, and a little easier to catch than it looks;
	-- Escape closes the menu too (the map stays open)
	local close = CreateFrame("Button", nil, menu, "UIPanelCloseButton")
	close:SetFrameLevel(menu:GetFrameLevel() + 20)
	close:SetHitRectInsets(-4, -4, -4, -4)
	close:SetScript("OnClick", function() SetOpen(false) end)
	if not PadView() then ns.CloseOnEscape("DevsBetterMapMenu") end
	menu:SetScript("OnHide", function()
		-- (Escape, or the X: closed. The map closing hides it too, but then it opens again with the map)
		if map:IsShown() then
			mod.db.menuOpen = false
			LightToggle()
		end
	end)
    close:SetPoint("TOPRIGHT", -3, -3)

    local inner = W - 2 * PAD
    local y = -48
	-- (the search is on the window's title bar now, Nav.lua: always there with OpenMap's map, not one click away)

	-- the actions: a tile each, with its star in the corner
	local actions = Actions()
	local gap = 6
	local perRow = #actions > 6 and math.ceil(#actions / 2) or #actions   -- (past six: two rows, room for their labels)
	local tw = (inner - gap * (perRow - 1)) / perRow
	local actionsY = y
	tiles = {}
	for i, e in ipairs(actions) do
		local t = Tile(menu, tw, TILE_H, 26)
		t:SetPoint("TOPLEFT", PAD + ((i - 1) % perRow) * (tw + gap), y - math.floor((i - 1) / perRow) * (TILE_H + gap))
		t.entry = e
		ShowIcon(t.icon, e.icon)
		t.label = t:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		t.label:SetPoint("TOP", t.icon.slot, "BOTTOM", 0, -4)
		t.label:SetWidth(tw - 10)
        t.label:SetMaxLines(2)
		t.label:SetText(e[1])
		t:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		t:SetScript("OnClick", function(self, button)
			self.entry.run(button)
			RefreshTiles()
			RefreshFavorites()
		end)
		t:SetScript("OnEnter", function(self)
			local e = self.entry
			Tip(self, "ANCHOR_TOP", e[1], ActionTip(e),
				e.rightTip and e.rightTip() and { e.rightTip(), 0.6, 0.6, 0.6 })
		end)
		t:SetScript("OnLeave", GameTooltip_Hide)
		t.star = MakeStar(t, function() RefreshTiles() RefreshFavorites() end)
		t.star:SetPoint("TOPRIGHT", -2, -2)
		tiles[i] = t
	end
	y = y - math.floor((#actions - 1) / perRow) * (TILE_H + gap) - TILE_H - 14

	-- Explain how to pin a tool.
	local hint = menu:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	hint:SetPoint("BOTTOMLEFT", PAD + 2, PAD - 2)
	hint:SetWidth(inner - 24)  -- reserve the bottom-right resize handle
	hint:SetJustifyH("LEFT")
	hint:SetText(L["Star a tool to add it to the map."])

	local function ResizeWidth(width)
		width = math.floor(math.max(MIN_W, math.min(MAX_W, width)) + 0.5)
		if width == W then return end
		W = width
		local inner = W - 2 * PAD
		menu:SetWidth(W)
		local tileW = (inner - gap * (perRow - 1)) / perRow
		for i, t in ipairs(tiles) do
			t:SetWidth(tileW)
			t.label:SetWidth(tileW - 10)
			t:ClearAllPoints()
			t:SetPoint("TOPLEFT", PAD + ((i - 1) % perRow) * (tileW + gap),
				actionsY - math.floor((i - 1) / perRow) * (TILE_H + gap))
		end
		hint:SetWidth(inner - 24)
	end

	local grip = CreateFrame("Button", nil, menu)
	grip:SetSize(18, 18)
	grip:SetPoint("BOTTOMRIGHT", menu, "BOTTOMRIGHT", -5, 6)
	grip:SetFrameLevel(menu:GetFrameLevel() + 21)
	grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
	grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
	grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
	grip:RegisterForDrag("LeftButton")
	grip:RegisterForClicks("LeftButtonUp")
	-- Double-click restores the default width.
	grip:SetScript("OnDoubleClick", function(_, mouse)
		if mouse ~= "LeftButton" then return end
		mod.db.menuWidth = nil
		ResizeWidth(mod.defaults.menuWidth)
	end)
	grip:SetScript("OnDragStart", function(self)
		self.startX = GetCursorPosition()
		self.startWidth = W
		self.dragScale = menu:GetEffectiveScale()
		self:SetScript("OnUpdate", function(handle)
			ResizeWidth(handle.startWidth + (GetCursorPosition() - handle.startX) / handle.dragScale)
		end)
	end)
	grip:SetScript("OnDragStop", function(self)
		self:SetScript("OnUpdate", nil)
		mod.db.menuWidth = W
		menu:SetUserPlaced(false)
	end)
	grip:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
	grip:SetScript("OnEnter", function(self)
		Tip(self, "ANCHOR_TOP", L["Resize the DeV’s World Map menu"],
			{ GoldKeys(L["Drag: change its width"]) })
	end)
	grip:SetScript("OnLeave", GameTooltip_Hide)


	menu:SetHeight(-y + PAD + 14)

	mod.OnPinMode = function() RefreshTiles() RefreshFavorites() end
	-- the quest log opened or closed by Blizzard's own button too
	local log = map.QuestLog or _G.QuestMapFrame
	if log and log.HookScript then
		local function Changed() RefreshTiles() RefreshFavorites() end
		log:HookScript("OnShow", Changed)
		log:HookScript("OnHide", Changed)
	end
	menu:Hide()
	-- (not with the controller view: B closes the map with the menu open, and the menu over the map again
	-- each time it opened would be one more thing to close first)
	map:HookScript("OnShow", function() if mod.db.menuOpen and not PadView() then SetOpen(true) end end)
	map:HookScript("OnHide", function() menu:Hide() mod.SetPinMode(false) end)
	if map:IsShown() and mod.db.menuOpen and not PadView() then SetOpen(true) end
end

-- for PadView.lua: the menu open, and closed (X)
function mod.MenuShown() return menu and menu:IsShown() or false end
function mod.CloseMenu() if menu and menu:IsShown() then SetOpen(false) end end

-- Open the map and its quick menu.
function mod:OpenMenu()
	if not menu then return false end
	if not map:IsShown() then
		ToggleWorldMap()
		C_Timer.After(0, function() if map:IsShown() then SetOpen(true) end end)
	else
		SetOpen(true)
	end
	return true
end

-- Key bindings (Bindings.xml, the game's Key Bindings > AddOns): an action of the menu's by its id,
-- opening the map first if it's closed (a player's request: a key for Find me)
-- (in a section of their own, each named OpenMap: ..., so the bindings' search finds them: in the AddOns
-- section, under a header, they were hard to find)
for id, text in pairs(MAP_BINDINGS) do
    _G["BINDING_NAME_" .. BindingName(id)] = ns.title .. " - " .. L[text]
end
function _G.DevsBetterMap_Binding(id)
	if not (mod.enabled and menu) then return end
	if id == "menu" then mod:OpenMenu() return end
	if id == "search" then if mod.FocusSearch then mod.FocusSearch() end return end
	local run
	for _, e in ipairs(Actions()) do if e.id == id then run = e.run end end
	if not run then return end
	if map:IsShown() then run("LeftButton") return end
	if InCombatLockdown() then return end          -- (as the menu's own button: no opening the map in combat)
	ToggleWorldMap()
	C_Timer.After(0, function() if map:IsShown() then run("LeftButton") end end)
end

-- Refresh tool states and favorites after settings change.
function mod:RefreshPanel()
	if menu and menu:IsShown() then RefreshTiles() end
	LightToggle()
	RefreshFavorites()
end

-- Find me in Follow mode: your arrow on it turned the way you face, as it is on the map (each frame
-- while the map's open, SetupPanel: a few textures, and ShowIcon puts a picture back unturned)
local function FindMeTurn(b, facing)
	if b and b.entry and b.entry.id == "find" and b.icon then b.icon:SetRotation(facing) end
end
local findHere                   -- (Follow mode there as Find me last showed it: into a dungeon and out, it's shown again)
function mod.TurnFindMe()
	if not (map and map:IsShown()) then return end
	local here = mod.FollowHere and mod.FollowHere() or false
	if here ~= findHere then findHere = here mod:RefreshPanel() end
	if not here then return end
	local facing = ns.Safe.Call(GetPlayerFacing) or 0
    if facing == lastFindFacing then return end
    lastFindFacing = facing
	if favBar and favBar.buttons then for _, b in ipairs(favBar.buttons) do FindMeTurn(b, facing) end end
	if rail and rail.favs then for _, b in ipairs(rail.favs) do FindMeTurn(b, facing) end end
	if tiles then for _, b in ipairs(tiles) do FindMeTurn(b, facing) end end
end
