--------------------------------------------------------------------------------
-- Quest objectives and available quests on the stitched map and the controller view.
-- On the stitched map, OpenMap draws both layers while Quests from every zone is enabled.
-- Blizzard still refreshes quest data for the current map.
--------------------------------------------------------------------------------

local _, ns = ...
local function Gold(line) return ns.GoldKeys and ns.GoldKeys(line) or line end   -- (a tooltip's keys in gold: Panel.lua)
local S = ns.MapStitch
local icons = ns.MapIcons
local mod = ns:GetModule("worldmap")
local L = ns.L
local trackerUtils = QuestieLoader:ImportModule("TrackerUtils")
local miniHBD = QuestieLoader:ImportModule("HBD")
local questDB = QuestieLoader:ImportModule("QuestieDB")
local questLib = QuestieLoader:ImportModule("QuestieLib")
local questEvents = QuestieLoader:ImportModule("QuestieEvent")
local questieQuests = QuestieLoader:ImportModule("QuestieQuest")
local questMap = QuestieLoader:ImportModule("QuestieMap")
-- (the quest log's functions: the game's, looked up as they're used)
local function G(name) return _G[name] end

mod.defaults.questOfferTypes = true
for _, symbol in ipairs(ns.QuestPinStyle.offerSymbols) do mod.defaults[symbol[1]] = false end
mod.defaults.allQuests = true   -- the quests in your log from every zone (off: Blizzard's, the zone's own map only)

local style = ns.QuestPinStyle
local BADGE, FOCUSED = style.badge, style.focused
local SizeIcon = style.Size
local SAME = 0.002              -- world (normalized): one quest's icons this close are one
local EVERY = 0.15              -- seconds: the quest log changes in bursts
local READ_MS = 1.5               -- ms a frame spent reading the zones' quests (READ_MAPS: zones a frame, with no clock)
local READ_MAPS = 3
local NONE = {}
local set, offerSet, map, maps, events
local dirty = false             -- a refresh is wanted (Soon)
local waiting = false           -- ... and on its timer
local reading                   -- the zones being read: { list, at, found, seen, ids, ... } (RefreshQuests)
local lastReadError
local lastRead                  -- the last reading, for /devsmap status: { zones, ms, frames, worst }

-- the controller view is the map now (Blizzard's under it, unseen)
-- (and the own view in a fight, OwnView.lua: Blizzard's quest pins under it, unseen)
local function PadView() return (mod.PadViewOn and mod.PadViewOn()) or (mod.OwnViewOn and mod.OwnViewOn() and not (mod.own and mod.own.motionPreview)) end

-- the maps the quests are read from: the stitched zones and cities (a city's quests are its zone's
-- too, at the same place: one icon, SAME)
local function Maps()
	if maps then return maps end
	maps = {}
	for _, info in ipairs(C_Map.GetMapChildrenInfo(S.WORLD, Enum.UIMapType.Zone, true) or NONE) do
		if S.Rect(info.mapID) then maps[#maps + 1] = info.mapID end
	end
	return maps
end

local areaPin, areaID, watchingAreas
local function ClearAreaHover()
    if not areaPin then return end
    if areaPin.UnlockHighlight then areaPin:UnlockHighlight() end
    if GameTooltip:IsOwned(areaPin) then GameTooltip:Hide() end
    areaPin, areaID, mod.hoverAreaQuest = nil, nil, nil
end

local function QuestTip(pin, q, fromArea)
    GameTooltip:SetOwner(pin, fromArea and "ANCHOR_TOP" or "ANCHOR_RIGHT")
	local title = C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(q.id)
	-- (its level and difficulty colour, "[39+] ", as Blizzard's own quest pins show it: their
	-- QuestPinMixin:OnMouseEnter, WoW Forever's DifficultyUtil)
	local decorate = G("SetQuestTitleLevelAndDifficultyColor")
	if title and decorate then title = decorate(q.id, title) end
	GameTooltip:SetText(title or "?", 1, 0.82, 0)
    if not fromArea and pin.serviceFloorHint then GameTooltip:AddLine(pin.serviceFloorHint, 1, 0.85, 0.5) end
	local index = C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(q.id)
	if q.complete then
		GameTooltip:AddLine(_G.QUEST_WATCH_QUEST_READY or L["Completed"], 0.5, 0.95, 0.4)
	elseif index and G("GetNumQuestLeaderBoards") and G("GetQuestLogLeaderBoard") then
		for i = 1, G("GetNumQuestLeaderBoards")(index) or 0 do
			local text, _, finished = G("GetQuestLogLeaderBoard")(i, index)
			if text and not finished then GameTooltip:AddLine((_G.QUEST_DASH or "- ") .. text, 1, 1, 1, true) end
		end
	end
    if not fromArea then GameTooltip:AddLine(Gold(L["Click: zoom to this quest"]), 0.6, 0.6, 0.6) end
	GameTooltip:Show()
end

local function Enter(pin)
    ClearAreaHover()
    local q = pin.data
    if not q then return end
    QuestTip(pin, q)
	-- (the quest's area, as Blizzard's map shows it for its own icons: PadView.lua)
	if mod.PadQuestArea then mod.PadQuestArea(q.id, q.map) end
end

local function Leave()
	GameTooltip_Hide()
	if mod.PadQuestArea then mod.PadQuestArea(nil) end
end

-- The focused (super-tracked) quest's icon in Blizzard's look for it (gold), and its area shown while
-- no other quest is hovered (PadView.lua), as Blizzard's map shows its own
local focusTint                 -- (a client without the gold atlas: the badge tinted gold instead)
local drawn = {}                -- the quests' icons up now (Draw)
local offered = {}              -- the "!" up now (Draw)
local focusedPin                -- the one of them in the focused look (Focus)

-- Forever's QuestDataProvider and QuestOfferDataProvider can draw pins independently
-- of the stitched map. The hub and objective area have no single quest category.
local NATIVE_TEMPLATES = {
	QuestPinTemplate = "active",
	QuestOfferPinTemplate = "offer",
	StorylineQuestPinTemplate = "offer",
	QuestHubPinTemplate = "questHubs",
	QuestBlobPinTemplate = "questAreas",
	FlightPointPinTemplate = "flight",
	DungeonEntrancePinTemplate = "icons",
}
for _, row in ipairs(icons.WorldMarkerRows) do
	for i = 3, #row do NATIVE_TEMPLATES[row[i]] = row[1] end
end
local hiddenNative = {}
local observedPins = setmetatable({}, { __mode = "k" })
local drawnByQuest, offeredByQuest = {}, {}
local Focus, QuestIconType

local function NativeCategoryHidden(kind, pin, filtered)
	if kind == "offer" and not icons.QuestOffersEnabled() then return true end
	local id = pin.questID
	if kind == "active" then
		local complete = id and C_QuestLog.IsComplete and C_QuestLog.IsComplete(id)
		if not complete then return mod.db.iconActiveQuests == false end
		if Questie.db.profile.enableTurnins == false then return true end
	end
	return filtered and id ~= nil and not icons.QuestCategoryVisible(QuestIconType(id, kind == "active" and true or nil), false)
end

local function PinWorld(mapID, x, y)
	if S.Rect(mapID) then return mod.ToWorld(mapID, x, y) end
end

local function QuestiePinAt(kind, id, u, v)
	local pins = mod.QuestieModule()
	if not pins or not pins.worldmapPins then return false end
	return style.HasQuestiePin(pins.worldmapPins, questMap:GetFramesForQuest(id), kind, u, v, PinWorld, SAME)
end

local function NativePinWorld(pin)
	local position = pin.GetGlobalPosition or pin.GetPosition
	if not position then return end
	local x, y = position(pin)
	if ns.Safe and not (ns.Safe.Finite(x, y)) then return end
	if x and y then return PinWorld(map:GetMapID(), x, y) end
end

mod.ExternalPinWorld = NativePinWorld

local function NativeQuestHasReplacement(kind, pin)
	if not pin.questID then return false end
	local u, v = NativePinWorld(pin)
	if not u then return false end
	local complete = kind == "active" and C_QuestLog.IsComplete and C_QuestLog.IsComplete(pin.questID) or false
	local questieKind = kind == "offer" and "available" or complete and "complete"
	if questieKind and QuestiePinAt(questieKind, pin.questID, u, v) then return true end
	if not mod.IsStitched() then return false end
	local candidates = kind == "offer" and offeredByQuest or drawnByQuest
	for _, other in ipairs(candidates[pin.questID] or NONE) do
		if other:IsVisible() and (kind == "offer" or complete == other.data.complete)
			and (other.u - u)^2 + (other.v - v)^2 <= SAME^2 then return true end
	end
	return false
end

local function HasStitchedPlace(kind, pin, name)
	if not mod.IsStitched() then return false end
	local set = S.GetPinSet(kind == "icons" and "dungeons" or kind)
    if not (set and set.on and set.shownNow) or set.nativeReady == false then return false end
	local u, v = NativePinWorld(pin)
	if not u then return false end
	local node = kind == "flight" and pin.poiInfo and pin.poiInfo.nodeID
	for _, other in ipairs(set.pins) do
		if other:IsVisible() and (not name or other.data and name == other.data.name)
			and (not node or node == other.node)
			and (other.u - u)^2 + (other.v - v)^2 <= SAME^2 then return true end
	end
	return false
end

local function NativePinHidden(kind, pin, hideQuests, filtered)
    if kind == "waypoint" and mod.IsStitched() and mod.WaypointMarkerAt then
        local worldX, worldY = NativePinWorld(pin)
        if worldX and mod.WaypointMarkerAt(worldX, worldY) then return true end
    end
	if kind == "flight" or kind == "icons" then
		return mod.db[kind] == false or (kind=="flight" and pin.poiInfo and mod.externalFlights
            and mod.externalFlights[pin.poiInfo.nodeID]) or HasStitchedPlace(kind, pin)
	elseif kind == "active" or kind == "offer" then
		return hideQuests or NativeCategoryHidden(kind, pin, filtered) or NativeQuestHasReplacement(kind, pin)
	elseif kind == "questHubs" or kind == "questAreas" or kind == "worldQuests" then
		return hideQuests or not S.IconLayerVisible(kind)
	elseif kind == "dungeonBosses" then
		return mod.db.dungeonBosses == false
	elseif kind == "vignettes" then
		local guid = pin.GetVignetteGUID and pin:GetVignetteGUID()
		local info = guid and C_VignetteInfo and C_VignetteInfo.GetVignetteInfo(guid)
		if info and info.atlasName and info.atlasName:find("VignetteKill", 1, true) then
			return not S.IconLayerVisible("rareMobs") or HasStitchedPlace("tf_rare", pin, info.name)
		end
	end
	return not S.IconLayerVisible(kind)
end

local QueueNativeRefresh
local function UpdateNativePins()
	if not (map and mod.db and Questie.db) then return end
	local shown = map:IsShown()
	local hideQuests = not icons.WorldQuestsEnabled()
	local filtered = Questie.db.profile.questMapVisibility ~= nil
	local previous = hiddenNative
	hiddenNative = {}
	for template, kind in pairs(NATIVE_TEMPLATES) do
		for pin in map:EnumeratePinsByTemplate(template) do
			if pin.HookScript and not observedPins[pin] then
				observedPins[pin] = true
				pin:HookScript("OnShow", function(self)
					if hiddenNative[self] then QueueNativeRefresh() end
				end)
			end
			if shown and mod.NativeMarkerStyle and not InCombatLockdown() then
				if not (pin.IsForbidden and pin:IsForbidden()) and not (pin.IsProtected and pin:IsProtected()) then
					mod.NativeMarkerStyle(pin,kind,NativePinWorld(pin))
				end
			end
			if shown and NativePinHidden(kind, pin, hideQuests, filtered) then
				if pin:IsShown() then
					hiddenNative[pin] = true
					pin:Hide()
				elseif previous[pin] then
					hiddenNative[pin] = true
				end
			elseif previous[pin] then
				pin:Show()
			end
		end
	end
end

-- The provider may recreate its pins during the same event. Check once after it refreshes.
local nativeRefresh = CreateFrame("Frame")
local function FlushNativeRefresh(self)
	self:SetScript("OnUpdate", nil)
	UpdateNativePins()
end

function QueueNativeRefresh()
	nativeRefresh:SetScript("OnUpdate", FlushNativeRefresh)
end

function mod.RefreshNativeMapIcons()
	if map then QueueNativeRefresh() end
end

-- Use the same Questie categories for its pins and the stitched map's fallback badges.
function QuestIconType(id, complete)
	if complete == false then return end
	if complete then
		if questEvents.IsEventQuest(id) then return Questie.ICON_TYPE_EVENTQUEST_COMPLETE end
		if questDB.IsPvPQuest(id) then return Questie.ICON_TYPE_PVPQUEST_COMPLETE end
		if questDB.IsRepeatable(id) then return Questie.ICON_TYPE_REPEATABLE_COMPLETE end
		return Questie.ICON_TYPE_COMPLETE
	end
	local quest = questDB.GetQuest(id)
	return quest and questLib.GetQuestIcon(quest) or Questie.ICON_TYPE_AVAILABLE
end

function mod.WorldIconKey(pin)
    local key = pin.omIconKey
    local data = pin.data
    if key == "quests" or key == "questoffers" then
        if data.complete == false then return "active" end
        return nil, data.iconType or QuestIconType(data.id, data.complete)
    end
    if key then return key end
    local template = pin.pinTemplate
    if not template or template:find("Blob", 1, true) or template:find("Overlay", 1, true) then return end
    local kind = NATIVE_TEMPLATES[template]
    if kind == "active" or kind == "offer" then
        if not pin.questID then return end
        if kind == "active" and not (C_QuestLog.IsComplete and C_QuestLog.IsComplete(pin.questID)) then return "active" end
        return nil, QuestIconType(pin.questID, kind == "active" and true or nil)
    end
    if kind == "vignettes" and pin.GetVignetteGUID and C_VignetteInfo then
        local guid = pin:GetVignetteGUID()
        local info = guid and C_VignetteInfo.GetVignetteInfo(guid)
        if info and info.atlasName and info.atlasName:find("VignetteKill", 1, true) then return "tf_rare" end
    end
    return kind
end

local function UpdateVisibility()
	local enabled = icons.WorldQuestsEnabled()
	local filtered = Questie.db.profile.questMapVisibility ~= nil
	local zoneOnly = PadView() and mod.db.allQuests == false and map:GetMapID()
	for _, pins in ipairs({ drawn, offered }) do
		for _, pin in ipairs(pins) do
			local visible = true
			if pins == offered and not icons.QuestOffersEnabled() then
				visible = false
			elseif pin.data.complete and Questie.db.profile.enableTurnins == false then
                visible = false
            elseif pin.data.complete == false then
				visible = mod.db.iconActiveQuests ~= false
			elseif enabled and filtered then
				if not pin.data.iconType then
					pin.data.iconType = QuestIconType(pin.data.id, pin.data.complete)
				end
				visible = icons.QuestCategoryVisible(pin.data.iconType, false)
			end
			if visible and enabled and pin.data.complete and QuestiePinAt("complete", pin.data.id, pin.u, pin.v) then
                visible = false
            end
            pin:SetShown(visible and enabled and (not zoneOnly or pin.data.map == zoneOnly))
		end
	end
	if S.Declutter then S.Declutter() end
	Focus()
end

function mod.RefreshQuestIconVisibility()
	UpdateVisibility()
	if map then QueueNativeRefresh() end
end

-- one icon in a look: the badge, or the focused quest's gold one
local function Style(pin, on)
	pin:SetFrameLevel(on and not S.BetaLevel and set.frame:GetFrameLevel() + S.QUEST_PIN_LEVELS or pin.usualQuestLevel)
	local look = on and FOCUSED or BADGE
	pin.look = look
	SizeIcon(pin, look)
	S.Look(pin.Icon, look)
	S.Look(pin.Highlight, look)
	if on and focusTint then pin.Icon:SetVertexColor(1, 0.82, 0) else pin.Icon:SetVertexColor(1, 1, 1) end
end

local miniActive, miniSpare = {}, {}
local function LocalQuest()
    local char = Questie.db and Questie.db.char
    if char and char.trackerLocalSelection then return char.trackerLocalSelection end
    if not (char and char.TrackerFocus) then return trackerUtils.polestarQuestID end
end

local function SelectedQuest()
    return LocalQuest() or (C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID and C_SuperTrack.GetSuperTrackedQuestID())
end

local function StyleMini(pin, selected)
    local look = pin.questID == selected and FOCUSED or BADGE
    if pin.badgeLook ~= look then
        S.Look(pin.badge, look)
        pin.badgeLook = look
    end
end

-- Inspect drawn shapes, not enabled layers. Polestar can draw only icons,
-- clip a hull off the minimap, or show different layers on the two maps.
local worldAreas, scratchAreas, miniAreas = {}, {}, {}
-- Secondary guide goals have no refs. Match by the exact region polygon
-- shared with the guide, never by proximity to another quest's marker.
local function GuideHulls(p)
    local engine, layers = p.Engine, p.Nav and p.Nav.layers
    local ids = {}
    if not (engine and layers and layers.Regions) then return ids end
    local function add(goal)
        if not (goal and goal.quest and goal.spots and goal.map) then return end
        if engine.SpotsExact and engine.SpotsExact(goal) then return end
        for _, region in ipairs(layers.Regions(goal) or {}) do
            if region.hull then ids[region.hull] = goal.quest end
        end
    end
    local guide = engine.GetGuide and engine.GetGuide()
    local step = guide and guide.steps and engine.GetStepIndex and guide.steps[engine.GetStepIndex()]
    for _, goal in ipairs(step and step.goals or {}) do add(goal) end
    if engine.AlongGoal then
        for _, group in ipairs(engine.GetAlong and engine.GetAlong() or {}) do
            for _, v in ipairs(group.goals or {}) do add(engine.AlongGoal(v.step, v.index)) end
        end
        for _, v in ipairs(engine.GetWhileHereList and engine.GetWhileHereList() or {}) do
            add(engine.AlongGoal(v.step, v.index))
        end
    end
    return ids
end

local function CollectAreas(out, frames, p, layerName)
    local hulls
    for _, frame in ipairs(frames or {}) do
        local data = frame.data or frame
        local layer = layerName or (data.layer and data.layer.name)
        if layer == "quests.objectives" then
            for _, ref in ipairs(data.pin and data.pin.refs or {}) do
                local id = tonumber(type(ref) == "table" and ref.q or ref)
                if id then out[id] = true end
            end
        elseif layer == "nav.goalAreas" or layer == "nav.hereAreas" then
            hulls = hulls or GuideHulls(p)
            local id = data.pin and hulls[data.pin.hull]
            if id then out[id] = true end
        elseif layer == "nav.target" or layer == "nav.areas" then
            -- Guide hulls carry no quest refs. Only the current target's
            -- layers can safely be attributed to the navigation target.
            local api = p.Nav and p.Nav.API
            local target = api and api.Target and api.Target()
            if target and target.quest then out[target.quest] = true end
        end
    end
end

local function ReadAreas(out, mini, p)
    local pins = p.Pins
    if mini then
        if pins.GetMinimapHulls then
            CollectAreas(out, pins.GetMinimapHulls("quests.objectives"), p, "quests.objectives")
            CollectAreas(out, pins.GetMinimapHulls("nav.areas"), p, "nav.areas")
            CollectAreas(out, pins.GetMinimapHulls("nav.hereAreas"), p, "nav.hereAreas")
        end
        if pins.GetMinimapAreas then
            CollectAreas(out, pins.GetMinimapAreas("nav.target"), p, "nav.target")
        end
    elseif pins.GetWorldFrames then
        CollectAreas(out, pins.GetWorldFrames("hulls"), p)
        CollectAreas(out, pins.GetWorldFrames("areas"), p)
    end
end

local function ScanAreas(out, mini)
    wipe(out)
    local p = Polestar
    if p and p.Pins and not pcall(ReadAreas, out, mini, p) then wipe(out) end
end

local function Missing(a, b)
    for id in pairs(a) do if not b[id] then return true end end
end

local areaElapsed = 1
local function UpdateWorldAreas(elapsed)
    areaElapsed = areaElapsed + elapsed
    if areaElapsed < 0.2 then return end
    areaElapsed = 0
    ScanAreas(scratchAreas, false)
    if Missing(worldAreas, scratchAreas) or Missing(scratchAreas, worldAreas) then
        worldAreas, scratchAreas = scratchAreas, worldAreas
        mod.polestarWorldAreas = worldAreas
        if mod.RefreshQuestAreas then mod.RefreshQuestAreas() end
    end
end

-- Forever's native minimap follows super-tracking. A local click must not
-- change that target (Shortest Path listens to SUPER_TRACKING_CHANGED).
-- Project the same QuestPOIFrame as PadView onto a clipped, north-up view.
local miniClip, miniBlob, miniID, miniZone, miniRadius, miniWidth, miniHeight
local function PositionMiniArea(clip, elapsed)
    clip.elapsed = (clip.elapsed or 0) + elapsed
    if clip.elapsed < 0.05 then return end
    elapsed = clip.elapsed
    clip.elapsed = 0
    if LocalQuest() ~= miniID then
        clip:Hide()
        miniZone = nil
        return
    end
    clip.areaElapsed = (clip.areaElapsed or 0) + elapsed
    if clip.areaElapsed >= 0.2 then
        clip.areaElapsed = 0
        ScanAreas(miniAreas, true)
        clip.covered = miniAreas[miniID]
    end
    if clip.covered then
        miniZone = nil
        miniBlob:Hide()
        return
    end
    local pins = mod.QuestieModule()
    if not pins or not pins.GetMinimapView then miniZone = nil miniBlob:Hide() return end
    local radius, rotating = pins:GetMinimapView()
    local x, y, zone = miniHBD:GetPlayerZonePosition()
    if rotating or (issecretvalue and (issecretvalue(radius) or issecretvalue(x) or issecretvalue(y)))
        or not radius or radius <= 0 or not x or not y or not zone then
        miniZone = nil
        miniBlob:Hide()
        return
    end
    local width, height = miniHBD:GetZoneSize(zone)
    local w, h = clip:GetSize()
    if width <= 0 or height <= 0 or w <= 0 or h <= 0 then miniZone = nil miniBlob:Hide() return end
    local sx, sy = width*w/(2*radius), height*h/(2*radius)
    local redraw = zone ~= miniZone or radius ~= miniRadius or w ~= miniWidth or h ~= miniHeight
    if not redraw and x == clip.x and y == clip.y then return end
    clip.x, clip.y = x, y
    miniBlob:ClearAllPoints()
    miniBlob:SetPoint("TOPLEFT", clip, "CENTER", -x*sx, y*sy)
    if not redraw then return end
    miniZone, miniRadius, miniWidth, miniHeight = zone, radius, w, h
    miniBlob:SetSize(sx, sy)
    if miniBlob.SetMapID then pcall(miniBlob.SetMapID, miniBlob, zone) end
    miniBlob:Show()
    miniBlob:GetRect()
    miniBlob:DrawNone()
    local ok, result = pcall(miniBlob.DrawBlob, miniBlob, miniID, true)
    if not ok or result == false then miniBlob:Hide() end
end

local function RefreshMiniArea(id, force)
    if not id or not Minimap or not Minimap.GetSize or Questie.db.profile.enabled == false
        or Questie.db.profile.enableMiniMapIcons == false
        or (GetCVarBool and not GetCVarBool("questPOI"))
        or (C_QuestLog.IsComplete and C_QuestLog.IsComplete(id))
        or (C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID and C_SuperTrack.GetSuperTrackedQuestID() == id) then
        if miniClip then miniClip:Hide() end
        miniID, miniZone = nil, nil
        return
    end
    if not force and miniID == id and miniClip and miniClip:IsShown() then return end
    miniZone = nil
    if not miniClip then
        miniClip = CreateFrame("Frame", nil, Minimap)
        miniClip:SetAllPoints(Minimap)
        miniClip:SetClipsChildren(true)
        miniClip:EnableMouse(false)
        miniClip:Hide()
        miniBlob = CreateFrame("QuestPOIFrame", nil, miniClip)
        miniBlob:EnableMouse(false)
        miniBlob:SetFillTexture("Interface\\WorldMap\\UI-QuestBlob-Inside")
        miniBlob:SetBorderTexture("Interface\\WorldMap\\UI-QuestBlob-Outside")
        miniBlob:SetFillAlpha(65)
        miniBlob:SetBorderAlpha(190)
        miniBlob:SetBorderScalar(1)
        miniClip:SetScript("OnUpdate", PositionMiniArea)
    end
    miniID = id
    miniClip:Show()
    PositionMiniArea(miniClip, 1)
end

function Focus()
    local tracked = SelectedQuest()
    local localID = LocalQuest()
    RefreshMiniArea(localID)
    for _, pin in pairs(miniActive) do StyleMini(pin, tracked) end
	if not set then return end
	if focusTint == nil then
		focusTint = not (C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(FOCUSED.atlas))
	end
    local preferred = localID and GetQuestUiMapID and GetQuestUiMapID(localID)
    if preferred == 0 or (preferred and not S.Rect(preferred)) then preferred = nil end
    local found
    if tracked then
		for _, pin in ipairs(drawn) do
			if pin.data and pin.data.id == tracked then
                found = found or pin
                if pin.data.map == preferred then found = pin break end
            end
		end
	end
	if found ~= focusedPin then
		if focusedPin then Style(focusedPin, false) end
		if found then Style(found, true) end
		focusedPin = found
	end
    local area = found and (found:IsVisible() or (mod.OwnViewOn and mod.OwnViewOn() and found:IsShown()))
    local zone = area and found.data.map
    if localID then
        -- A hidden or decluttered badge must not hide a locally selected area.
        zone = preferred or (found and found.data.map) or (miniActive[localID] and miniActive[localID].zone)
        if not icons.WorldQuestsEnabled() or (GetCVarBool and not GetCVarBool("questPOI"))
            or (C_QuestLog.IsComplete and C_QuestLog.IsComplete(localID)) then zone = nil end
    end
    if mod.PadQuestFocus then mod.PadQuestFocus(zone and tracked or nil, zone) end
end

mod.RefreshQuestFocus = Focus
ns.RefreshQuestFocus = Focus

-- for PadView.lua: where a quest's icon is (world, normalized) and the map it's from. Its icon up now (the
-- one on `mapID`, the quest log's map for it, if it has one there), else read from that map, as the icons
-- are; nil: no icon (as Blizzard's map shows none)
function mod.QuestWorld(questID, mapID)
	local other
	for _, pin in ipairs(drawn) do
		local q = pin.data
		if q and q.id == questID then
			if q.map == mapID then return pin.u, pin.v, q.map end
			other = other or pin
		end
	end
	if other then return other.u, other.v, other.data.map end
	if not (mapID and S.Rect(mapID) and C_QuestLog.GetQuestsOnMap) then return end
	for _, q in ipairs(C_QuestLog.GetQuestsOnMap(mapID) or NONE) do
		if q.questID == questID and q.x and q.y then
			local u, v = mod.ToWorld(mapID, q.x, q.y)
			return u, v, mapID
		end
	end
end

-- a quest you can start: its name, and the quest line it begins (the game's own words)
local function EnterOffer(pin)
	local q = pin.data
	if not q then return end
	GameTooltip:SetOwner(pin, "ANCHOR_RIGHT")
	GameTooltip:SetText(q.name or "?", 1, 0.82, 0)
    if pin.serviceFloorHint then GameTooltip:AddLine(pin.serviceFloorHint, 1, 0.85, 0.5) end
	if q.line and q.line ~= "" and q.line ~= q.name then GameTooltip:AddLine(q.line, 0.6, 0.6, 0.6) end
	GameTooltip:AddLine(Gold(L["Click: zoom to this quest"]), 0.6, 0.6, 0.6)
	GameTooltip:Show()
end

local function Click(pin)
    local q = pin.data
    if not q then return end
    icons.ActivateQuest(q.id, q.map, q.x, q.y, pin.u, pin.v, q.complete ~= nil, not IsModifierKeyDown())
end

-- the state mark over a pin's badge (made once: pins are pooled, and this set's are only ever quests)
local function Mark(pin, look)
	if not pin.questMark then
		if pin.SetFlattensRenderLayers then pin:SetFlattensRenderLayers(true) end
		pin.questMark = pin:CreateTexture(nil, "OVERLAY")
		pin.questMark:SetPoint("CENTER")
	end
	local m = pin.questMark
	SizeIcon(m, look)
	S.Look(m, look)
	m:Show()
end

-- one zone's "!" into the reading `r`: the quests you can start there (its quest lines' starts, as
-- Blizzard's pins for them show on its own map); not another floor's, nor a hidden one. Only read, never
-- asked for (C_QuestLine.RequestQuestLinesForMap is Blizzard's map's, for the zone it's on): a zone the
-- game has none for has none here either.
local function ReadOffers(r, mapID)
	local same = Enum.QuestLineFloorLocation and Enum.QuestLineFloorLocation.Same or 2
	for _, q in ipairs(C_QuestLine.GetAvailableQuestLines(mapID) or NONE) do
		local id = q.questID
		if id and q.x and q.y and not q.isHidden and not q.inProgress
			and (q.floorLocation == nil or q.floorLocation == same) then
			local u, v = mod.ToWorld(mapID, q.x, q.y)
			local key = u and (id .. ":" .. math.floor(u / SAME) .. ":" .. math.floor(v / SAME))
			if key and not r.offerSeen[key] then
				r.offerSeen[key] = true
				r.offers[#r.offers + 1] = { u, v, id, q.questName, q.questLineName, mapID, key, q.x, q.y }
			end
		end
	end
end

-- Reuse each surviving button so its hover and click state survive refreshes.
local function Reconcile(pinSet, previous, nextPins, key, u, v, look, data)
	local pin = previous[key]
	if pin then
		previous[key] = nil
		S.MovePin(pinSet, pin, u, v)
	else
		pin = S.AddPin(pinSet, u, v, look, data)
		pin.questKey = key
	end
	if ns.BindTerrainPin and (not pin.terrainTarget or pin.data.map ~= data.map
        or pin.data.x ~= data.x or pin.data.y ~= data.y) then
        ns.BindTerrainPin(pin, data.map, data.x, data.y, true)
    end
    nextPins[#nextPins + 1] = pin
	return pin
end

local function IndexPins(pins)
	local index = {}
	for _, pin in ipairs(pins) do index[pin.questKey] = pin end
	return index
end

local elapsedHover, lastU, lastV, hitID, hitZone = 0
function mod.WatchQuestAreas(enabled)
    watchingAreas = enabled
    lastU = nil
    if not enabled then ClearAreaHover() end
end

local function AreaBadge(id, zone)
    local fallback
    for _, pin in ipairs(drawnByQuest[id] or NONE) do
        if pin.data and pin.data.id == id and not pin.data.complete and pin:IsVisible()
            and pin:GetEffectiveAlpha() > 0 then
            if pin.data.map == zone then return pin end
            fallback = fallback or pin
        end
    end
    if fallback then return fallback end
    if mod.db.allQuests == false then
        for pin in map:EnumeratePinsByTemplate("QuestPinTemplate") do
            if pin.questID == id and pin:IsVisible() and pin:GetEffectiveAlpha() > 0 then return pin end
        end
    end
end

-- Read the shape without enabling mouse capture on it. A direct hover,
-- an open menu or a drag always takes precedence over this preview.
local function UpdateAreaHover(_, elapsed)
    UpdateWorldAreas(elapsed)
    if not watchingAreas then return end
    elapsedHover = elapsedHover + elapsed
    if elapsedHover < 0.05 then return end
    elapsedHover = 0
    local sc = map.ScrollContainer
    if not sc or not sc:IsMouseOver() or PadView() or InCombatLockdown()
        or IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton") or (mod.Zooming and mod.Zooming()) then return ClearAreaHover() end
    local focus = GetMouseFoci and (GetMouseFoci() or NONE)[1]
    if focus and focus ~= sc and focus ~= map and focus ~= map:GetCanvas()
        and ((focus.IsForbidden and focus:IsForbidden()) or focus.pinTemplate ~= "QuestBlobPinTemplate") then
        return ClearAreaHover()
    end
    if GameTooltip:IsShown() and not (areaPin and GameTooltip:IsOwned(areaPin)) then
        local owner = GameTooltip:GetOwner()
        if not owner or (owner.IsForbidden and owner:IsForbidden()) or owner.pinTemplate ~= "QuestBlobPinTemplate" then
            return ClearAreaHover()
        end
    end
    local u, v = mod.CursorWorld()
    if not u then return ClearAreaHover() end
    if u ~= lastU or v ~= lastV then
        lastU, lastV = u, v
        hitID, hitZone = mod.QuestAreaAt(u, v)
    end
    local pin = hitID and AreaBadge(hitID, hitZone)
    if not pin then return ClearAreaHover() end
    if pin == areaPin and hitID == areaID and GameTooltip:IsShown() and GameTooltip:IsOwned(pin) then return end
    ClearAreaHover()
    areaPin, areaID, mod.hoverAreaQuest = pin, hitID, hitID
    if pin.LockHighlight then pin:LockHighlight() end
    QuestTip(pin, {id=hitID}, true)
end

local function IndexQuestLocations(pins, index)
	wipe(index)
	for _, pin in ipairs(pins) do
		local id = pin.data.id
		index[id] = index[id] or {}
		table.insert(index[id], pin)
	end
end

local function ScaleQuestBadge(pin, usesQuestScale)
	local scale = questMap.utils.GetQuestBadgeScale(usesQuestScale and Questie.db.profile.availableScale or nil)
	if S.MarkerFactor then
        local kind = usesQuestScale and (pin.data.iconType or QuestIconType(pin.data.id, pin.data.complete))
        scale = scale * S.MarkerFactor(kind and ("quest:" .. kind) or "active")
    end
    pin:SetScale(math.max(1 / BADGE.size, scale))
end

local function RescaleQuestBadges()
	for _, pin in ipairs(drawn) do ScaleQuestBadge(pin, pin.data.complete) end
	for _, pin in ipairs(offered) do ScaleQuestBadge(pin, true) end
	if S.Declutter then S.Declutter() end
end

local function DrawOffers(r)
	local previous = IndexPins(offered)
	wipe(offered)
	local done = C_QuestLog.IsQuestFlaggedCompleted
	local baseLevel = offerSet.frame:GetFrameLevel()
	for _, o in ipairs(r.offers) do
		local id = o[3]
		if not r.ids[id] and not (done and done(id)) and not QuestiePinAt("available", id, o[1], o[2]) then
			local data = { id = id, name = o[4], line = o[5], map = o[6], x = o[8], y = o[9], iconType = QuestIconType(id) }
			local retained = previous[o[7]]
			local texture = style.OfferTexture(data.iconType)
            local look = retained and retained.look
            if not look or look.texture ~= texture then look = {texture=texture, size=style.available.size} end
            local pin = Reconcile(offerSet, previous, offered, o[7], o[1], o[2], look, data)
            if retained and pin.look ~= look then
                pin.look = look
                S.Look(pin.Icon, look)
                S.Look(pin.Highlight, look)
            end
			pin.data = data
			ScaleQuestBadge(pin, true)
			local level = baseLevel + math.min(#offered - 1, S.QUEST_PIN_LEVELS - 1)
            if S.BetaLevel then level = S.BetaLevel("questoffers", data, #offered-1) end
			if pin:GetFrameLevel() ~= level then pin:SetFrameLevel(level) end
			if not retained then
				SizeIcon(pin, BADGE)
				for _, region in ipairs({ pin.Icon, pin.Highlight }) do
					region:ClearAllPoints()
					region:SetPoint("CENTER")
					SizeIcon(region, look)
				end
				pin.OnClick = Click
				pin:SetScript("OnEnter", EnterOffer)
				pin:SetScript("OnLeave", GameTooltip_Hide)
			end
		end
	end
	for _, pin in pairs(previous) do S.RemovePin(offerSet, pin) end
end

-- Reading the zones' quests is a call into the game for every stitched zone and city (C_QuestLog.
-- GetQuestsOnMap: dozens of them), and it all landed in one frame half a second after every opening of
-- the map, again after each burst of quest log updates while it was open (and once more after it
-- closed, if one was still waiting). So: the zones are read a few a frame (READ_MS), and the icons are
-- put up together once every zone is in, those on the map staying until then; and nothing is read
-- while the map is closed (it's read as it next opens). /devsmap status says what the last reading cost.

-- one zone's quests into the reading `r`
local function ReadMap(r, mapID)
	for _, q in ipairs(C_QuestLog.GetQuestsOnMap(mapID) or NONE) do
		local id = q.questID
		if id and q.x and q.y and not q.isMapIndicatorQuest then
			local u, v = mod.ToWorld(mapID, q.x, q.y)
			local key = u and (id .. ":" .. math.floor(u / SAME) .. ":" .. math.floor(v / SAME))
			if key and not r.seen[key] then
				local complete = C_QuestLog.IsComplete and C_QuestLog.IsComplete(id) or false
				r.seen[key] = true
				r.ids[id] = true
				r.found[#r.found + 1] = { u, v, id, complete, mapID, key, q.x, q.y }
			end
		end
	end
end

-- Keep visible pins until a completed scan is ready to replace their data.
local function Draw(r)
    if mod.SetActiveQuestAreas then mod.SetActiveQuestAreas(r.found) end
    if r.areasOnly then return end
	local previous = IndexPins(drawn)
	wipe(drawn)
	local baseLevel = set.frame:GetFrameLevel()
	for _, f in ipairs(r.found) do
		if not (f[4] and QuestiePinAt("complete", f[3], f[1], f[2])) then
			local index = #drawn + 1
			local data = { id = f[3], complete = f[4], map = f[5], x = f[7], y = f[8] }
			local retained = previous[f[6]]
			local pin = Reconcile(set, previous, drawn, f[6], f[1], f[2], BADGE, data)
			-- Give the whole badge its own level so a front pin covers the rear pin's state mark.
			pin.usualQuestLevel = baseLevel + math.min(index - 1, S.QUEST_PIN_LEVELS - 1)
            if S.BetaLevel then pin.usualQuestLevel = S.BetaLevel("quests", data, index-1) end
            local level = pin == focusedPin and not S.BetaLevel and baseLevel + S.QUEST_PIN_LEVELS or pin.usualQuestLevel
            if pin:GetFrameLevel() ~= level then pin:SetFrameLevel(level) end
			if not retained then
				SizeIcon(pin, BADGE)
				pin:SetScript("OnEnter", Enter)
				pin:SetScript("OnLeave", Leave)
				pin.OnClick = Click
			end
			if data.complete then
                data.iconType = QuestIconType(data.id, true)
                if not retained or not pin.data.complete then Mark(pin, style.complete) end
            elseif not retained or pin.data.complete then
                Mark(pin, style.active)
            end
			pin.data = data
			ScaleQuestBadge(pin, data.complete)
		end
	end
	for _, pin in pairs(previous) do
		if pin == focusedPin then Style(pin, false) focusedPin = nil end
        if pin == areaPin then ClearAreaHover() end
		S.RemovePin(set, pin)
	end
	if r.offers and not r.offerError then DrawOffers(r) end
	IndexQuestLocations(drawn, drawnByQuest)
	IndexQuestLocations(offered, offeredByQuest)
	QueueNativeRefresh()
	UpdateVisibility()
end

local Soon
local reader = CreateFrame("Frame")
reader:Hide()
reader:SetScript("OnUpdate", function(self)
	local r = reading
	if not r then self:Hide() return end
	local list, n = r.list, 0
    -- Share the opening frames with terrain and other map providers.
    local budget = r.frames < 2 and 0.75 or READ_MS
	local t0 = debugprofilestop and debugprofilestop()
	while r.at <= #list do
		local mapID = list[r.at]
		r.at, n = r.at + 1, n + 1
		local ok, err = pcall(ReadMap, r, mapID)
		if not ok then
			reading = nil
			self:Hide()
			if not lastReadError then geterrorhandler()(err) end
			lastReadError = err
			if dirty then Soon() end
			return
		end
		if r.offers and not r.offerError then
			local offerOK, offerError = pcall(ReadOffers, r, mapID)
			if not offerOK then r.offerError = offerError end
		end
		if t0 and debugprofilestop() - t0 >= budget or not t0 and n >= READ_MAPS then break end
	end
	r.frames = r.frames + 1
	if t0 then
		local ms = debugprofilestop() - t0
		r.ms, r.worst = r.ms + ms, math.max(r.worst, ms)
	end
	if r.at <= #list then return end
	reading = nil
	self:Hide()
	lastRead = { zones = #list, ms = r.ms, frames = r.frames, worst = r.worst }
	lastReadError = nil
	Draw(r)
	if dirty then Soon() end                        -- (the quest log changed while it was read: once more)
end)

-- for /devsmap status: what the last reading of the zones' quests cost
function mod.QuestsStatus()
	if not lastRead then return "Quests from every zone: not read yet." end
	return ("Quests from every zone: %d zones read in %.0f ms over %d frames (the longest %.1f ms)%s."):format(
		lastRead.zones, lastRead.ms, lastRead.frames, lastRead.worst, reading and "; reading again now" or "")
end

-- for /devsmap padview: where the controller view's quest icons stand (none up: which step stopped them)
function mod.QuestsPadDiag()
	local first = drawn[1]
	local cell = first and first:GetParent()
	return ("Quest icons: set %s, on %s, shown %s, visible %s; %d up%s; read %s%s; all quests %s, Quest Objectives %s, view %s."):format(
		set and "made" or "not made", tostring(set and set.on), tostring(set and set.shownNow),
		tostring(set and set.frame:IsVisible() or false), #drawn,
		first and (" (the first: shown %s, visible %s, its cell %s, at %.3f, %.3f)"):format(tostring(first:IsShown()),
			tostring(first:IsVisible()), tostring(cell and cell:IsShown()), first.u or -1, first.v or -1) or "",
		lastRead and (lastRead.zones .. " zones") or "not yet", reading and ", reading now" or "",
		tostring(mod.db.allQuests ~= false), tostring(not (GetCVarBool and not GetCVarBool("questPOI"))),
		tostring(PadView() and true or false))
end

function mod:RefreshQuests()
	if not map then return end
	QueueNativeRefresh()
	if not set and S.IsBuilt() then
		set = S.PinSet("quests", 1, S.QUEST_PIN_BASE)
		set.iconScale = 1
	end
	if not set then return end
	if not offerSet then
		offerSet = S.PinSet("questoffers", 1, S.QUEST_OFFER_BASE)
		offerSet.iconScale = set.iconScale
	end
	local pad = PadView()
	local all = mod.db.allQuests ~= false
	local on = icons.WorldQuestsEnabled() and (all or pad) and (mod.IsStitched() or pad) and C_QuestLog.GetQuestsOnMap ~= nil
		and not (GetCVarBool and not GetCVarBool("questPOI"))
	local hasOffers = offerSet and C_QuestLine and C_QuestLine.GetAvailableQuestLines
	S.SetPinSetOn(set, on)
	if offerSet then S.SetPinSetOn(offerSet, on and hasOffers) end
	local persistent = mod.db.alwaysQuestAreas and icons.WorldQuestsEnabled() and S.IconLayerVisible("questAreas")
        and (mod.IsStitched() or pad) and C_QuestLog.GetQuestsOnMap ~= nil
    if not persistent and mod.SetActiveQuestAreas then mod.SetActiveQuestAreas(nil) end
    if not on and not persistent then
        reading = nil
		reader:Hide()
        if LocalQuest() then
            Focus()
        elseif mod.PadQuestFocus then
            mod.PadQuestFocus(nil)
        end
		return
	end
	UpdateVisibility()
	local zone = not all and map:GetMapID() or nil
	if reading and reading.zone == zone and reading.areasOnly == (not on) then return end
	local list = zone and (S.Rect(zone) and { zone } or NONE) or Maps()
	dirty = false
	reading = { list = list, zone = zone, at = 1, found = {}, seen = {}, ids = {}, ms = 0, frames = 0, worst = 0,
		areasOnly = not on, offers = on and hasOffers and {} or nil, offerSeen = {} }
	reader:Show()
end

-- (a burst of quest log updates: one refresh)
Soon = function()
	dirty = true
	if waiting then return end
	waiting = true
	C_Timer.After(EVERY, function()
		waiting = false
		-- (the map closed meanwhile: it's read as it next opens; a reading under way: again once it's done)
		if dirty and not reading and map and map:IsShown() then mod:RefreshQuests() end
	end)
end

mod.QueueQuestIconRefresh = Soon

-- Active quest badges use the local quest POIs, independently of objective spawn pins.
local miniPending
local function NewActiveBadge()
    local pin = CreateFrame("Button", nil, Minimap)
    pin:Hide()
    local badge = pin:CreateTexture(nil, "ARTWORK")
    badge:SetAllPoints(pin)
    pin.badge = badge
    local glyph = pin:CreateTexture(nil, "OVERLAY")
    glyph:SetPoint("CENTER")
    S.Look(glyph, style.active)
    pin.glyph = glyph
    pin.activeQuestBadge = true
    pin:EnableMouse(true)
    pin:RegisterForClicks("LeftButtonUp")
    pin:SetScript("OnClick", function(self, button)
        if button == "LeftButton" then
            icons.ActivateMinimapQuest(self.questID, self.zone, self.px, self.py)
        end
    end)
    pin:SetScript("OnEnter", function(self)
        local title = C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(self.questID)
        if title then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(title, 1, 0.82, 0)
            if self.serviceFloorHint then GameTooltip:AddLine(self.serviceFloorHint, 1, 0.85, 0.5) end
            GameTooltip:Show()
        end
    end)
    pin:SetScript("OnLeave", GameTooltip_Hide)
    return pin
end

function mod.RefreshActiveMinimap()
    local pins = mod.QuestieModule()
    if not pins or not pins.AddMinimapIconMap then return end
    local profile = Questie.db and Questie.db.profile
    local enabled = profile and profile.enabled ~= false and profile.enableMiniMapIcons ~= false
        and profile.showActiveMinimap and C_Map.GetBestMapForUnit and C_QuestLog.GetQuestsOnMap
    local zone = enabled and C_Map.GetBestMapForUnit("player")
    local wanted = {}
    if zone then
        for _, q in ipairs(C_QuestLog.GetQuestsOnMap(zone) or NONE) do
            local id = q.questID
            if id and q.x and q.y and not q.isMapIndicatorQuest and not q.isHidden
                and not (C_QuestLog.IsComplete and C_QuestLog.IsComplete(id)) then
                wanted[id] = q
            end
        end
    end
    for id, pin in pairs(miniActive) do
        if not wanted[id] then
            if GameTooltip and GameTooltip:IsOwned(pin) then GameTooltip:Hide() end
            pins:RemoveMinimapIcon(miniActive, pin)
            if pin.ReleaseServiceFloor then pin:ReleaseServiceFloor() end
            pin.questID, pin.zone, pin.px, pin.py = nil, nil, nil, nil
            miniActive[id] = nil
            miniSpare[#miniSpare+1] = pin
        end
    end
    if not next(wanted) then return end
    local size = 18 * icons.Size(true) * icons.Size(true, "active")
    local glyphSize = size * style.active.size / style.badge.size
    local selected = SelectedQuest()
    for id, q in pairs(wanted) do
        local pin = miniActive[id]
        local moved = not pin or pin.zone ~= zone or pin.px ~= q.x or pin.py ~= q.y
        if not pin then
            pin = table.remove(miniSpare) or NewActiveBadge()
            miniActive[id] = pin
        end
        if pin.activeBadgeSize ~= size then
            pin:SetSize(size, size)
            pin.glyph:SetSize(glyphSize, glyphSize)
            pin.activeBadgeSize = size
        end
        if moved then
            pin.questID, pin.zone, pin.px, pin.py = id, zone, q.x, q.y
            if ns.BindTerrainPin then ns.BindTerrainPin(pin, zone, q.x, q.y, true) end
            pins:AddMinimapIconMap(miniActive, pin, zone, q.x, q.y, false, false)
        end
        StyleMini(pin, selected)
    end
end

local function QueueActiveMinimap()
    if miniPending or not Questie.db then return end
    if not Questie.db.profile.showActiveMinimap and not next(miniActive) then return end
    miniPending = true
    C_Timer.After(EVERY, function()
        miniPending = nil
        mod.RefreshActiveMinimap()
    end)
end

function mod:SetupQuests(worldMap)
	map = worldMap
	if events then return end                   -- (once: its events and hooks)
	events = CreateFrame("Frame")
	hooksecurefunc(questMap, "RescaleIcons", RescaleQuestBadges)
	-- ToggleNotes also runs from the legacy Icons settings and the tracker menu.
	local enabled = icons.WorldQuestsEnabled()
	hooksecurefunc(questieQuests, "ToggleNotes", function()
		local wanted = icons.WorldQuestsEnabled()
		if enabled ~= wanted then
			enabled = wanted
			mod:RefreshQuests()
		end
	end)
	hooksecurefunc(map, "AcquirePin", function(_, template)
		if NATIVE_TEMPLATES[template] then QueueNativeRefresh() end
	end)
	local pins = mod.QuestieModule()
	if pins then
		local function PinsChanged(_, _, pin)
			local kind = pin and pin.data and pin.data.Type
			if kind == "available" or kind == "complete" then Soon() end
		end
		hooksecurefunc(pins, "AddWorldMapIconMap", PinsChanged)
		hooksecurefunc(pins, "RemoveWorldMapIcon", PinsChanged)
	end
	for _, e in ipairs({ "QUEST_LOG_UPDATE", "QUEST_POI_UPDATE", "QUEST_WATCH_LIST_CHANGED", "SUPER_TRACKING_CHANGED", "CVAR_UPDATE", "QUESTLINE_UPDATE" }) do
		pcall(events.RegisterEvent, events, e)
	end
	for _, event in ipairs({"PLAYER_ENTERING_WORLD","ZONE_CHANGED_NEW_AREA","ZONE_CHANGED","ZONE_CHANGED_INDOORS"}) do
        events:RegisterEvent(event)
    end
    trackerUtils.refreshGuideMap = Focus
    QueueActiveMinimap()
    events:SetScript("OnEvent", function(_, event, cvar)
        if event == "PLAYER_ENTERING_WORLD" or event:find("^ZONE_CHANGED") then
            if event == "PLAYER_ENTERING_WORLD" and trackerUtils.WatchPolestar then trackerUtils.WatchPolestar() end
            Focus()
            QueueActiveMinimap()
            return
        end
        if event == "QUEST_LOG_UPDATE" then
            if trackerUtils.RefreshPolestarQuest then trackerUtils.RefreshPolestarQuest() end
            RefreshMiniArea(LocalQuest())
        elseif event == "QUEST_POI_UPDATE" or event == "SUPER_TRACKING_CHANGED" or (event == "CVAR_UPDATE" and cvar == "questPOI") then
            RefreshMiniArea(LocalQuest(), true)
        end
        if event == "QUEST_LOG_UPDATE" or event == "QUEST_POI_UPDATE" or event == "SUPER_TRACKING_CHANGED" then QueueActiveMinimap() end
		if event == "CVAR_UPDATE" and cvar ~= "questPOI" then return end
		if not map:IsShown() then return end
		QueueNativeRefresh()
		if event == "CVAR_UPDATE" then
			mod:RefreshQuests()
		elseif event == "SUPER_TRACKING_CHANGED" then
			Focus()
			Soon()
		else
			Soon()
		end
	end)
	hooksecurefunc(map, "OnMapChanged", function()
		-- The stitched sets already cover every zone. Leave their frames and order in
		-- place when only the map underneath changes.
		if set and set.on and mod.IsStitched() and not PadView() and mod.db.allQuests ~= false then
			QueueNativeRefresh()
		elseif map:IsShown() then
			mod:RefreshQuests()
		else
			QueueNativeRefresh()
		end
	end)
    map:HookScript("OnUpdate", UpdateAreaHover)
	map:HookScript("OnShow", function() mod:RefreshQuests() end)
	-- (closed while its zones were being read: left there, and read as the map next opens)
	map:HookScript("OnHide", function()
        if mod.SetActiveQuestAreas then mod.SetActiveQuestAreas(nil) end
        QueueNativeRefresh()
		if reading then
			reading = nil
			reader:Hide()
			dirty = true
		end
	end)
end
