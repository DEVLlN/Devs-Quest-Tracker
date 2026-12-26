--------------------------------------------------------------------------------
-- Init: loaded last. Settings at ADDON_LOADED; the map, options and slash
-- commands at PLAYER_LOGIN.
--
--   /dbm                options
--   /dbm addons         other addons and their world map markers
--   /dbm icons          map icon visibility and previews
--   /dbm status         what the map is doing
--   /dbm notes          map notes (paint areas, say what's there, export them)
--   /dbm debug          the debug overlay (frame rate, frame times, what OpenMap costs)
--   /dbm bench [zoom]   times the map at several zooms, each part off in turn (Bench.lua)
--   /dbm pins           the map pins (Pins.lua)
--   /dbm draw           the quill: draw on the map (Sketch.lua)
--   /dbm dungeons       which map each dungeon entrance opens (Dungeons.lua)
--   /dbm entrance <name>  where you stand, as a dungeon entrance for tools/map-data (Dungeons.lua)
--   /dbm highlights     where the game draws each zone's highlight, for tools/map-preview (Debug.lua)
--------------------------------------------------------------------------------

local ADDON, ns = ...
if ns.loadMs.start then ns.loadMs.files = debugprofilestop() - ns.loadMs.start end

local combatQueue = QuestieLoader:ImportModule("QuestieCombatQueue")
local settings = QuestieLoader:ImportModule("QuestieOptionsEngine")
settings.title = "DeV's Better Map and Quest Tracker"
settings.overview = true
settings.groupedPages = true

local controlTypes = {
    toggle = "checkbox", range = "slider", select = "dropdown", color = "colorPicker",
    execute = "button", description = "text", header = "divider",
}

StaticPopupDialogs.DEVSBETTERMAP_CONFIRM_SETTING = {
    text = "%s",
    button1 = YES,
    button2 = NO,
    OnAccept = function(_, apply) apply() end,
    timeout = 0, whileDead = true, hideOnEscape = true,
}

local function GetOptionValue(value, info)
    if type(value) == "function" then return value(info) end
    return value
end

-- Map labels are already translated. Pass them as values so literal percent signs stay intact.
local function OptionText(value)
    if value then return { "%s", value } end
end

function ns.MapOptionItem(key, option)
    local info = { key, type = option.type, option = option }
    if GetOptionValue(option.hidden, info) then return end

    local name = GetOptionValue(option.name, info)
    local item = {
        type = controlTypes[option.type], title = OptionText(name),
        order = option.order, width = option.width or "full", tooltip = OptionText(option.desc),
        enabled = function() return not GetOptionValue(option.disabled, info) end,
        min = option.min, max = option.max, step = option.step, isPercent = option.isPercent,
        options = option.values, sortOrder = option.sorting, hasOpacity = option.hasAlpha,
    }
    if option.get then item.get = function() return option.get(info) end end
    if option.set then
        local function Set(...) option.set(info, ...) end
        if option.type == "toggle" or option.type == "range" then
            item.set = function(_, value) Set(value) end
        else
            item.set = Set
        end
    end
    if option.type == "description" then
        item.title = ""
        item.description = OptionText(name)
    elseif option.type == "execute" then
        item.btnLabel = OptionText(name)
        local function Apply()
            option.func(info)
            settings:QueueRefresh()
        end
        item.func = function()
            if option.confirm then
                StaticPopup_Show("DEVSBETTERMAP_CONFIRM_SETTING", option.confirmText or name, nil, Apply)
            else
                Apply()
            end
        end
    end
    return item
end

-- Map presentation and navigation live here. Marker controls are in the Icons tab.
local mapTab = settings.tabs.map
function mapTab:Initialize()
    local mod = ns:GetModule("worldmap")
    local options = mod:Options()
    options.enabled = { type = "toggle", name = ns.L["Enable stitched world map"], order = 0,
        desc = ns.L["Turns the stitched world map on or off after a UI reload."],
        get = function() return mod.db.enabled end,
        set = function(_, value)
            mod.db.enabled = value
            ns:Print(ns.L["Takes effect after a /reload."])
        end }
    if mod.padWaits and not (mod.PadViewOn and mod.PadViewOn()) then
        options.padWaits = { type = "description", order = 0.5, name = mod.PadOffText() }
    end
    local onMap = {}
    if mod.AddMenuOptions then mod.AddMenuOptions(options, onMap) end

    local items, tools, help, travel, dungeons = {}, {}, {}, {}, {}
    local placement = { unexploredOwn = 4.1, tabRail = 40.1, zoneBorders = 20.1, friendsShare = 44.6 }
    local headings = { lookHeader = "Appearance", extrasHeader = "Map behavior", closeHeader = "Terrain and minimap" }
    for key, option in pairs(options) do
        if not ns.MapIcons.IsIconOption(key, onMap) then
            local item = ns.MapOptionItem(key, option)
            if item then
                if headings[key] then item.title = headings[key] end
                if key == "terrainView" then item.order = 3 end
                if key == "unexplored" then item.order = 4 end
                if placement[key] then item.order = placement[key] end
                if key == "unexploredOwn" then item.title = "Use separate unexplored area settings for this character" end
                if key == "tabRail" then item.title = "Show map buttons as edge tabs" end
                if key == "intro" or key == "resetSliders" then
                    help[key] = item
                elseif key == "paint" then
                    tools[key] = item
                elseif key == "routes" or key == "foundOnly" then
                    travel[key] = item
                elseif key:match("^dungeon") or key == "entranceClick" or key == "questSource" then
                    dungeons[key] = item
                else
                    items[key] = item
                end
            end
        end
    end
    local function Section(key, order, title, controls)
        if next(controls) then items[key] = { type = "container", order = order, title = title, items = controls } end
    end
    Section("travel", 30, "Travel routes", travel)
    Section("dungeons", 31, "Dungeon maps", dungeons)
    Section("tools", 200, "Tools", tools)
    Section("help", 300, "Help and reset", help)
    if items.zoneLevels then items.zoneLevels.order, items.zoneLevels.title = 1.2, "Zone level range" end
    if items.fishingLevels then items.fishingLevels.order, items.fishingLevels.title = 1.3, "Fishing skill required" end
    if items.zoneLevels or items.fishingLevels then
        items.zoneInfo = { type = "divider", title = "Zone information", order = 1 }
    end
    return { title = ns.L["World Map"], order = 1, items = items }
end

function settings.PrepareWorkspace(tabs)
    local map = tabs.map.data.items
    if map.debug and tabs.advanced then
        map.debug.order, map.debug.title = 5.056, "World map debug overlay (FPS)"
        tabs.advanced.data.items.mapDebug, map.debug = map.debug, nil
    end
    local interface = tabs.general.data.items.interface_options_group.items
    local bar, title = map.coords, interface.mapCoordinatesEnabled
    if not bar or not title then return end
    local precision = interface.mapCoordinatePrecision
    local mini = interface.minimapCoordinatesEnabled
    interface.mapCoordinatesEnabled, interface.mapCoordinatePrecision, interface.minimapCoordinatesEnabled = nil, nil, nil
    map.coords = nil
    local location = {
        type = "dropdown", title = "Player and cursor coordinates", order = 1, width = "half",
        tooltip = "Choose where coordinates appear on the world map. The map bar requires the stitched map.",
        options = { off = "Off", bar = "Map bar", title = "Map title", both = "Both locations" },
        sortOrder = { "off", "bar", "title", "both" },
        get = function()
            if bar.get() then return title.get() and "both" or "bar" end
            return title.get() and "title" or "off"
        end,
        set = function(key)
            local showBar, showTitle = key == "bar" or key == "both", key == "title" or key == "both"
            if showBar ~= bar.get() then bar.set(nil, showBar) end
            if showTitle ~= title.get() then title.set(nil, showTitle) end
        end,
    }
    precision.title, precision.order = "Decimal places", 2
    precision.enabled = function() return bar.get() or title.get() end
    mini.title, mini.order = "Show player coordinates on the minimap", 3
    map.coordinates = { type = "container", order = 2, title = "Coordinates", items = {
        location = location, precision = precision, minimap = mini,
    } }
end

local function OpenOptions(tab)
    if InCombatLockdown() then
        combatQueue:Queue(function() settings:ShowFrame(tab) end)
        return
    end
    settings:ShowFrame(tab)
end
ns.OpenOptions = OpenOptions

local function Slash(msg)
	local raw = (msg or ""):match("^%s*(.-)%s*$")
	msg = raw:lower()
	if msg == "news" and ns.MapChangelog then
		local latest = ns.MapChangelog[1]
		ns:Print("What's new in %s", latest.version)
		for _, line in ipairs(latest.items) do ns:Print("%s", line) end
		return
	end
	if msg == "icons" or msg == "addons" or msg == "map" then return OpenOptions(msg) end
	local mod = ns:GetModule("worldmap")
	local word, rest = msg:match("^(%S+)%s+(.+)$")
    local takes = { bench = true, entrance = true, bisect = true, mirror = true }
	if takes[word] then msg, rest = word, raw:match("^%S+%s+(.+)$") end
	local run = {
        smooth = "ToggleSmoothZoom",
        renderer = "ToggleRenderer",
        mirror = "TogglePinMirror",
		status = "Diag", paint = "TogglePaint", notes = "TogglePaint", debug = "ToggleDebugOverlay",
		bench = "Bench", pins = "TogglePins", entrance = "Entrance", draw = "ToggleSketch", dungeons = "DungeonDiag", bosses = "ToggleBossPlacer", forgetflights = "ForgetFlights",
		welcome = "ShowWelcome", highlights = "Highlights", warm = "ToggleWarm",
		follow = "ToggleFollow",   -- (Follow mode on or off: WorldMap.lua)
		reset = "ResetWindow",   -- (reset: the windowed map's size and place, for one off the screen)
		combatcheck = "CombatCheck",   -- (the map in a fight, OwnView.lua: where its frames are, saved for a report)
		bg = "BattlegroundDiag",   -- (a battleground's map: its zoom steps and minimap detail, Battlegrounds.lua)
	}
	-- (the controller view's diagnostics: it runs while OpenMap's usual map is off, PadView.lua)
	-- (a test build's: parts of OpenMap's map left out at login, WorldMap.lua's mod.Bisect; works with the map off too)
	if msg == "bisect" and mod.Bisect then return mod:Bisect(rest) end
	if msg == "padview" and mod.PadViewDiag then return mod.PadViewDiag() end
	-- the controller view's map (PadView.lua): what works on it, its status its own
	if run[msg] and mod.padWaits and mod.PadViewOn and mod.PadViewOn() then
		local onView = { pins = true, draw = true }
		if msg == "status" and mod.PadViewDiag then mod.PadViewDiag()
		elseif onView[msg] and mod[run[msg]] then mod[run[msg]](mod)
		else ns:Print(ns.L["That isn't available with the Gamepad UI yet."]) end
		return
	end
	if run[msg] then
		if mod.enabled and mod[run[msg]] then mod[run[msg]](mod, takes[msg] and rest or nil)
		elseif mod.padWaits then ns:Print(mod.PadOffText())
		else ns:Print(ns.L["The map is off."]) end
	else
		OpenOptions()
	end
end

local boot = CreateFrame("Frame")
boot:RegisterEvent("ADDON_LOADED")
boot:RegisterEvent("PLAYER_LOGIN")
boot:SetScript("OnEvent", function(self, event, name)
	if event == "ADDON_LOADED" and name == ADDON then
		ns:InitDB()
		self:UnregisterEvent("ADDON_LOADED")
	elseif event == "PLAYER_LOGIN" then
		self:UnregisterEvent("PLAYER_LOGIN")
		SLASH_DEVSBETTERMAP1 = "/dbm"
		SlashCmdList.DEVSBETTERMAP = Slash
		local loaded = C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
		if loaded and (loaded("DevsBetterMap") or loaded("OpenMap") or loaded("BetterMaps") or loaded("BetterMap")) then
			ns:Print("Disable the other world map addon on this character to use this map.")
			return
		end
		local t0 = debugprofilestop and debugprofilestop()
		ns:EnableModules()
		-- The panel also filters Blizzard's map when the stitched view is disabled.
		if EventUtil and EventUtil.ContinueOnAddOnLoaded then
			EventUtil.ContinueOnAddOnLoaded("Blizzard_WorldMap", function()
				local mod = ns:GetModule("worldmap")
				mod:SetupQuests(WorldMapFrame)
			end)
		end
		if t0 then ns.loadMs.login = debugprofilestop() - t0 end
	end
end)

function ns.NotifyOptions()
    settings:QueueRefresh()
end
