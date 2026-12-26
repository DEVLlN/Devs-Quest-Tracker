local _, ns = ...
local S = ns.MapStitch
local mod = ns:GetModule("worldmap")
local questMap = QuestieLoader:ImportModule("QuestieMap")
local quests = QuestieLoader:ImportModule("QuestieQuest")
local questMenu = QuestieLoader:ImportModule("QuestieMenu")

local focusButton = QuestieLoader:ImportModule("QuestFocusButton")
local questLinks = QuestieLoader:ImportModule("HandleSetHyperlink")
local trackerUtils = QuestieLoader:ImportModule("TrackerUtils")
local tracker = QuestieLoader:ImportModule("QuestieTracker")
local icons = {}
ns.MapIcons = icons

-- Forever's WorldMap and SharedMapDataProviders use these templates.
-- Keep paired views on the same layer key wherever the addon draws them too.
icons.WorldMarkerRows = {
    { "questAreas", "Quest objective areas", "QuestBlobPinTemplate" },
    { "questHubs", "Quest hubs", "QuestHubPinTemplate" },
    { "areaPOIs", "Points of interest", "AreaPOIPinTemplate" },
    { "mapLinks", "Map links", "MapLinkPinTemplate" },
    { "gossip", "NPC points of interest", "GossipPinTemplate" },
    { "events", "World events", "AreaPOIEventPinTemplate", "InvasionPinTemplate",
        "WorldMapInvasionOverlayPinTemplate", "WorldMapThreatOverlayPinTemplate" },
    { "vignettes", "Discoveries and encounters", "VignettePinTemplate",
        "VignettePinPOIButtonTemplate", "FyrakkFlightVignettePinTemplate" },
    { "bonusObjectives", "Bonus objectives", "BonusObjectivePinTemplate",
        "BonusObjectiveBlobPinTemplate", "ThreatObjectivePinTemplate" },
    { "scenarios", "Scenario objectives", "ScenarioPinTemplate", "ScenarioBlobPinTemplate" },
    { "worldQuests", "World quests", "WorldQuestPinTemplate", "WorldQuestSpellEffectPinTemplate" },
    { "battlegroundFlags", "Battleground objectives", "BattlefieldFlagPinTemplate" },
    { "vehicles", "Vehicles", "VehiclePinTemplate" },
    { "graveyards", "Graveyards and release points", "DeathReleasePinTemplate", "SelectableGraveyardPinTemplate" },
    { "corpse", "Corpse marker", "CorpsePinTemplate" },
    { "waypoint", "Waypoint", "WaypointLocationPinTemplate", "SuperTrackWaypointPinTemplate" },
    { "dungeonBosses", "Dungeon bosses", "EncounterJournalPinTemplate", "EncounterMapTrackingPinTemplate" },
    { "delves", "Delve entrances", "DelveEntrancePinTemplate" },
    { "petTamers", "Pet tamers", "PetTamerPinTemplate" },
    { "digSites", "Dig sites", "DigSitePinTemplate" },
    { "races", "Dragonriding races", "DragonridingRacePinTemplate" },
    { "content", "Tracked content", "ContentTrackingPinTemplate" },
    { "contributions", "Contribution collectors", "ContributionCollectorPinTemplate" },
    { "garrison", "Garrison plots", "GarrisonPlotPinTemplate" },
    { "housing", "Housing plots", "OccupiedPlotPinTemplate", "UnoccupiedPlotPinTemplate",
        "PlayersPlotPinTemplate", "FriendsPlotPinTemplate" },
}

-- Forever's Blizzard tracking menu identifies town services by filter ID.
-- The list indices can move when a character learns a tracking spell.
local trackingFilters = {
    ["Flight Master"] = "TaxiNode",
    ["Repair"] = "Repair",
    ["Innkeeper"] = "Innkeeper",
    ["Banker"] = "Banker",
    ["Mailbox"] = "Mailbox",
    ["Auctioneer"] = "Auctioneer",
    ["Stable Master"] = "Stablemaster",
    ["Class Trainer"] = "TrainerClass",
    ["Battlemaster"] = "Battlemaster",
    ["Ammo"] = "VendorAmmo",
    ["Reagents"] = "VendorReagent",
    ["Poisons"] = "VendorPoison",
    ["Transmogrifier"] = "Transmogrifier",
    ["Barber"] = "Barber",
    ["Profession trainers"] = "TrainerProfession",
}
local nativeServices = {}
local worldServices = {}

function icons.TrackingEntries()
    local entries = {}
    if not (C_Minimap and C_Minimap.GetTrackingFilter and C_Minimap.GetTrackingInfo) then return entries end
    local shared = {}
    for key, filterName in pairs(trackingFilters) do
        local id = Enum.MinimapTrackingFilter[filterName]
        if id then shared[id] = key end
    end
    for index = 1, C_Minimap.GetNumTrackingTypes() do
        local filter = C_Minimap.GetTrackingFilter(index)
        local info = C_Minimap.GetTrackingInfo(index)
        -- Match Blizzard's tracking menu, including learned tracking spells.
        local spell = filter and info and (filter.spellID or info.spellID)
        if filter and info and (spell or MinimapConstants.OPTIONAL_FILTERS[filter.filterID]) then
            entries[#entries + 1] = {
                index = index, id = filter.filterID, spell = spell, name = info.name,
                texture = info.texture, active = info.active, service = shared[filter.filterID],
            }
        end
    end
    return entries
end

function icons.FindTrackingEntry(entry)
    for _, current in ipairs(icons.TrackingEntries()) do
        if (entry.service and entry.service == current.service)
            or (not entry.service and entry.id == current.id and entry.spell == current.spell and entry.name == current.name)
        then
            return current
        end
    end
end

local function SetTracking(entry, shown)
    local current = icons.FindTrackingEntry(entry)
    if current and current.active ~= shown then
        MinimapUtil.SetTrackingFilterByFilterIndex(current.index, shown)
    end
end

function icons.SetTracking(entry, shown)
    ns.OutOfCombat("mapTracking:" .. entry.name, function() SetTracking(entry, shown) end)
end

function icons.MinimapServiceVisible(key)
    local native = trackingFilters[key] and icons.FindTrackingEntry({ service = key })
    return (native and native.active) or icons.TownsfolkCategoryVisible(key, true)
end

function icons.NativeTrainersVisible()
    return nativeServices["Profession trainers"] == true
end

function icons.SetMinimapServiceVisible(key, shown)
    if not trackingFilters[key] then return icons.SetTownsfolkCategoryVisible(key, true, shown) end
    ns.OutOfCombat("mapService:" .. tostring(key), function()
        local native = icons.FindTrackingEntry({ service = key })
        -- Use the live game marker where this character has the native filter.
        local config = Questie.db.profile and Questie.db.profile.miniMarkerSizes
        local useNative = native and (not config or (config["service:" .. key] or 1) == 1)
        if native then SetTracking(native, shown and useNative) end
        icons.SetTownsfolkCategoryVisible(key, true, shown and not useNative)
    end)
end

function icons.RegisterWorldService(key, mapKey)
    if key then worldServices[key] = mapKey end
end

function icons.RefreshServicePins()
    quests.RefreshMapIconVisibility()
end

if ns.RegisterEvent then
    local townsfolk = QuestieLoader:ImportModule("Townsfolk")
    local shouldShow = questMap.ShouldShowManualIcon
    function questMap.ShouldShowManualIcon(pin)
        local key = pin.manualType
        if pin.miniMapIcon and (nativeServices[key] or (icons.NativeTrainersVisible()
            and townsfolk.professionTrainers[key])) then return false end
        local mapKey = not pin.miniMapIcon and worldServices[key]
        if mapKey and mod.enabled and mod.IsStitched() then
            local set = S.GetPinSet(mapKey)
            if set and set.on then return false end
        end
        return shouldShow(pin)
    end
    local events = {}
    local function RefreshTracking()
        local changed, active = false, {}
        for _, entry in ipairs(icons.TrackingEntries()) do
            if entry.service and entry.active then active[entry.service] = true end
        end
        for key in pairs(trackingFilters) do
            if active[key] ~= nativeServices[key] then changed = true break end
        end
        local flightChanged = active["Flight Master"] ~= nativeServices["Flight Master"]
        nativeServices = active
        if flightChanged and mod.RefreshFlightMinimap then mod.RefreshFlightMinimap() end
        if changed and Questie.db then ns.OutOfCombat("mapServicePins", icons.RefreshServicePins) end
        if ns.NotifyOptions then ns.NotifyOptions() end
    end
    for _, event in ipairs({ "PLAYER_LOGIN", "MINIMAP_UPDATE_TRACKING", "SPELLS_CHANGED" }) do
        ns.RegisterEvent(events, event, RefreshTracking)
    end
end

local function QuestVisibilityKey(minimap)
    return minimap and "questMinimapVisibility" or "questMapVisibility"
end

-- Multipliers preserve the user's existing zoom and advanced icon scales.
local function sizes(mini)
    local profile = Questie.db.profile
    local field = mini and "miniMarkerSizes" or "worldMarkerSizes"
    profile[field] = profile[field] or {}
    return profile[field]
end

function icons.Size(mini, key)
    return sizes(mini)[key or "all"] or 1
end

function S.MarkerFactor(key)
    local config = Questie.db.profile.worldMarkerSizes
    if not config then return 1 end
    if key == "friendzones" then key = "friends" end
    if type(key) == "string" and key:match("^explore%d+$") then key = "explore" end
    return (config.all or 1) * (config[key] or 1)
end

local batch
function icons.SetSize(mini, key, value, service)
    local config = sizes(mini)
    local switchService = mini and service and trackingFilters[service]
        and ((icons.Size(true, "service:" .. service) == 1) ~= (value == 1))
        and icons.MinimapServiceVisible(service)
    config[key or "all"] = value
    if service then config["service:" .. service] = value end
    if switchService then icons.SetMinimapServiceVisible(service, true) end
    if batch then
        if mini then batch.miniSize = true else batch.worldSize = true end
        return
    end
    local addonSize = mini and type(key) == "string" and key:sub(1, 6) == "addon:"
    if mini and (not key or addonSize) and mod.RefreshMinimapMarkers then mod.RefreshMinimapMarkers(key) end
    if addonSize then return end
    questMap:RescaleIcons()
    if mini and (not key or key == "active") and mod.RefreshActiveMinimap then mod.RefreshActiveMinimap() end
    if not mini then
        for id, set in pairs(S.PinSets()) do
            if not set.iconScale and (not key or id == key or (key == "friends" and id == "friendzones")
                or (key == "explore" and id:match("^explore%d+$"))) then
                if set.iconHost then set.iconHost:SetScale((S.iconScale or 1) * S.MarkerFactor(id)) end
            end
        end
        if mod.RefreshNativeMapIcons then mod.RefreshNativeMapIcons() end
        if S.Declutter then S.Declutter() end
        if not key and mod.RefreshExternalMarkers then mod.RefreshExternalMarkers() end
    end
end

-- Each checkbox in the compact list explicitly targets one surface. Keep
-- the advanced settings link preference intact, including after setter errors.
local singleSurface = false
function icons.SetOneSurface(option, shown)
    local previous = singleSurface
    singleSurface = true
    local ok, err = pcall(option.set, nil, shown)
    singleSurface = previous
    if not ok then error(err, 0) end
end

function icons.Linked()
    return not singleSurface and Questie.db.profile.linkMapIconVisibility == true
end

function icons.BatchVisibility(callback)
    if batch then return callback() end
    batch = {}
    local ok, message = pcall(callback)
    local changes = batch
    batch = nil
    if changes.worldSize then icons.SetSize(false, nil, icons.Size(false)) end
    if changes.miniSize then icons.SetSize(true, nil, icons.Size(true)) end
    if changes.flight and mod.enabled then mod:Refresh()
    elseif changes.townsfolk and mod.enabled then mod:RefreshTownsfolk() end
    if changes.flight and mod.RefreshNativeMapIcons then mod.RefreshNativeMapIcons() end
    if changes.quests then mod.RefreshQuestIconVisibility() end
    if changes.services or changes.quests then
        quests.RefreshMapIconVisibility(changes.quests and mod.QueueQuestIconRefresh or nil)
    end
    if mod.RefreshPanel then mod:RefreshPanel() end
    if ns.NotifyOptions then ns.NotifyOptions() end
    if not ok then error(message, 0) end
end

function icons.QuestCategoryVisible(iconType, minimap)
    local choices = Questie.db.profile[QuestVisibilityKey(minimap)]
    return not choices or choices[iconType] ~= false
end

function icons.SetQuestCategoryVisible(iconType, minimap, shown)
    local profile = Questie.db.profile
    local function Store(surface)
        local field = QuestVisibilityKey(surface)
        profile[field] = profile[field] or {}
        profile[field][iconType] = shown
    end
    Store(minimap)
    if icons.Linked() then
        Store(not minimap)
        minimap = false
    end
    if batch then batch.quests = true return end
    if not minimap then mod.RefreshQuestIconVisibility() end
    quests.RefreshMapIconVisibility(not minimap and mod.QueueQuestIconRefresh or nil)
end

function icons.TownsfolkCategoryVisible(key, minimap)
    return questMenu.GetTownsfolkVisibility(key, minimap)
end

function icons.SetTownsfolkCategoryVisible(key, minimap, shown)
    questMenu.SetTownsfolkVisibility(key, minimap, shown)
    if minimap and key == "Flight Master" and mod.RefreshFlightMinimap then mod.RefreshFlightMinimap() end
    if batch then batch.services = true return end
    quests.RefreshMapIconVisibility()
end

function icons.SetProfileVisibility(key, shown)
    local profile = Questie.db.profile
    if icons.Linked() and (key == "enableMapIcons" or key == "enableMiniMapIcons") then
        profile.enableMiniMapIcons = shown
        key = "enableMapIcons"
    end
    profile[key] = shown
    if mod.RefreshActiveMinimap and (key == "enableMiniMapIcons" or key == "enableMapIcons") then mod.RefreshActiveMinimap() end
    if key == "enableTurnins" or key == "enableMinimapTurnins" then
        local world = key == "enableTurnins"
        if world and not shown then mod.RefreshQuestIconVisibility() end
        quests.RefreshMapIconVisibility(world and function()
            mod.RefreshQuestIconVisibility()
            if mod.QueueQuestIconRefresh then mod.QueueQuestIconRefresh() end
        end or nil)
        return
    end
    if shown then
        quests:ToggleNotes(true)
    else
        quests.RefreshMapIconVisibility()
    end
    if key == "enableMapIcons" or key == "showAvailableQuests" then
        mod.RefreshQuestIconVisibility()
    end
end

-- Each shared service has a world-map provider and may also have Questie pins.
-- Preserve saved choices from either provider and apply the user's next change to both.
function icons.WorldServiceVisible(key, manual, flight)
    if key == "rare" then return S.IconLayerVisible("rareMobs") end
    local world = flight and mod.db.flight or not flight and mod.db.townsfolk[key]
    return world or (manual and icons.TownsfolkCategoryVisible(manual, false)) or false
end

function icons.SetWorldServiceVisible(key, manual, flight, shown)
    if manual and icons.Linked() and not batch then
        return icons.BatchVisibility(function() icons.SetWorldServiceVisible(key, manual, flight, shown) end)
    end
    if flight then
        mod.db.flight = shown
        if batch then batch.flight = true elseif mod.enabled then mod:Refresh() end
    else
        mod.db.townsfolk[key] = shown
        if batch then batch.townsfolk = true elseif mod.enabled then mod:RefreshTownsfolk() end
    end
    if key == "rare" then icons.SetLayerVisible("rareMobs", shown) end
    if manual then icons.SetTownsfolkCategoryVisible(manual, false, shown and not (flight and mod.enabled)) end
    if manual and icons.Linked() then icons.SetMinimapServiceVisible(manual, shown) end
    if batch then return end
    if flight and mod.RefreshNativeMapIcons then mod.RefreshNativeMapIcons() end
    if mod.RefreshPanel then mod:RefreshPanel() end
    if ns.NotifyOptions then ns.NotifyOptions() end
end

-- Size-specific exploration sets share the exploration marker setting.
function S.IconLayerVisible(key)
    local visibility = mod.db and mod.db.iconLayers
    if not visibility then return true end
    if key:match("^explore%d") then key = "explore" end
    return visibility[key] ~= false
end

-- The group switch controls both zoom ranges. Older profiles can have
-- the provider enabled with both of its drawing layers hidden.
function mod.ExploreEnabled()
    return mod.db.explore and (S.IconLayerVisible("explore") or S.IconLayerVisible("exploreCount"))
end

function mod.SetExploreEnabled(shown)
    mod.db.explore = shown
    if shown then
        local layers = mod.db.iconLayers or {}
        layers.explore, layers.exploreCount = true, true
        mod.db.iconLayers = layers
    end
    mod.RefreshExplore()
    if S.IsBuilt() then S.RefreshIconLayers() end
    if mod.RefreshPanel then mod:RefreshPanel() end
end

function icons.SetLayerVisible(key, shown)
    mod.db.iconLayers = mod.db.iconLayers or {}
    mod.db.iconLayers[key] = shown
    S.RefreshIconLayers()
    if key == "questAreas" and mod.RefreshQuests then mod:RefreshQuests() end
    if key == "areaPOIs" and mod.RefreshMapPoints then mod.RefreshMapPoints() end
    if mod.RefreshNativeMapIcons then mod.RefreshNativeMapIcons() end
end

-- The old switches gate quest generation. Keep them on while either map
-- needs pins. An absent exclusion preserves existing profiles on both maps.
function icons.QuestGroupEnabled(key, mini)
    local profile = Questie.db.profile
    return profile[key] ~= false and profile[key .. "HiddenOn"] ~= (mini and "mini" or "world")
end

function icons.QuestOffersEnabled()
    return icons.QuestGroupEnabled("showAvailableQuests", false)
end

function icons.QuestGroupControls(key, master)
    local field = key .. "HiddenOn"
    local setBoth = master.set
    master.set = function(_, value)
        Questie.db.profile[field] = nil
        setBoth(nil, value)
    end
    local function control(mini)
        return {
            enabled = function() return not master.enabled or master.enabled() end,
            get = function() return icons.QuestGroupEnabled(key, mini) end,
            set = function(_, value)
                local profile = Questie.db.profile
                local other = icons.QuestGroupEnabled(key, not mini)
                local any = value or other
                local changed = (profile[key] ~= false) ~= any
                profile[field] = nil
                if value ~= other then
                    local hideWorld = (mini and value) or (not mini and not value)
                    profile[field] = hideWorld and "world" or "mini"
                end
                if changed then
                    -- Also rebuild missing objectives and party pins after both were off.
                    setBoth(nil, any)
                else
                    quests.RefreshMapIconVisibility(mod.QueueQuestIconRefresh)
                end
                if key == "showAvailableQuests" then mod.RefreshQuestIconVisibility() end
            end,
        }
    end
    return control(false), control(true)
end

function icons.RouteStitchedPoint(zone, x, y)
    local p = _G.Polestar
    local allowed = true
    if p and p.Get then
        local ok, enabled = pcall(p.Get, "nav.mapPlan")
        allowed = ok and enabled == true
    end
    if allowed and trackerUtils and trackerUtils.TryPolestarRoute and trackerUtils.TryPolestarRoute(zone, x, y) then return true end
    local api = _G.ShortestPathForever and _G.ShortestPathForever.API
    if not api or type(api.Navigate) ~= "function" then return false end
    local ok, started = pcall(api.Navigate, "DevsQuestTracker", zone, x, y)
    return ok and started == true
end

function icons.WorldQuestsEnabled()
    local profile = Questie.db.profile
    return profile.enabled ~= false and profile.enableMapIcons ~= false
end

-- Keep quest watches and the quest log panel under Blizzard's control. Updating
-- either from a pin can taint the objective tracker or the quest log.
function icons.FocusQuest(questID, mapID, x, y, route)
    if not (questID and C_SuperTrack and C_SuperTrack.SetSuperTrackedQuestID
        and C_QuestLog.IsOnQuest(questID)) then return end

    ns.OutOfCombat("quest", function()
        if not C_QuestLog.IsOnQuest(questID) then return end
        if route and trackerUtils and trackerUtils.TryPolestarRoute
            and trackerUtils.TryPolestarRoute(mapID, x, y, C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(questID)) then
            if focusButton.SelectQuest(questID) then tracker:Update() end
            if mod.RefreshQuestFocus then mod.RefreshQuestFocus() end
            return
        end
        local ok = pcall(C_SuperTrack.SetSuperTrackedQuestID, questID)
        if not ok or C_SuperTrack.GetSuperTrackedQuestID() ~= questID then return end

        if mod.RefreshQuestFocus then mod.RefreshQuestFocus() end
        local path = route and _G.ShortestPathForever and _G.ShortestPathForever.API
        if x and y and path and path.RouteToFocusedMapQuest then
            path.RouteToFocusedMapQuest(questID, mapID, x, y)
        end
    end)
end

-- Snapshot the clicked location before a refresh can recycle the minimap button.
-- Never super track here: that would start an unsolicited route to a different spawn.
function icons.ActivateMinimapQuest(id, mapID, x, y, offer, title)
    if not id or (IsAltKeyDown and IsAltKeyDown()) then return end
    if IsControlKeyDown and IsControlKeyDown() then
        if C_QuestLog.IsOnQuest(id) then tracker.ToggleQuestPin(id) end
        return
    end
    local route = IsShiftKeyDown()
    ns.OutOfCombat("quest", function()
        if C_QuestLog.IsOnQuest(id) then
            if not focusButton.SelectQuest(id) then return end
            tracker:Update()
            if mod.RefreshQuestFocus then mod.RefreshQuestFocus() end
        elseif offer then
            if not route then questLinks.TryShowQuestTooltip("questie:" .. id .. ":0") end
        else
            return
        end
        if not route then return end
        local name = C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(id)
        if trackerUtils and trackerUtils.TryPolestarRoute and trackerUtils.TryPolestarRoute(mapID, x, y, name or title) then return end
        local api = _G.ShortestPathForever and _G.ShortestPathForever.API
        if api and api.Navigate and type(mapID) == "number" and mapID > 0
            and type(x) == "number" and x >= 0 and x <= 1 and type(y) == "number" and y >= 0 and y <= 1 then
            pcall(api.Navigate, "DevsQuestTracker", mapID, x, y, name or title)
        end
    end)
end

function icons.UsesPolestar()
    return trackerUtils and trackerUtils.PolestarNavigation and trackerUtils.PolestarNavigation() ~= nil
end

function icons.ActivateQuest(questID, mapID, x, y, u, v, accepted, route)
    if accepted then
        -- Inspecting a quest should not replace the active guide. Use the same
        -- local selection and explicit Shift route as the minimap.
        if icons.UsesPolestar() then
            icons.ActivateMinimapQuest(questID, mapID, x, y)
        else
            icons.FocusQuest(questID, mapID, x, y, route)
        end
    end
    if u and v and S.GlideToWorld then
        S.GlideToWorld(u, v, 6)
        return true
    end
    return false
end

-- Questie coordinates are percentages. Its manual icons keep the normal zone
-- click in the native view and can be centered in the stitched view.
function icons.ActivateQuestie(pin, u, v)
    local data, mapID = pin.data, pin.UiMapID
    if not (data and mapID) then return false end
    local x, y = pin.x and pin.x / 100, pin.y and pin.y / 100
    if not u and x and y and S.Rect(mapID)
        and (mod.IsStitched() or (mod.PadViewOn and mod.PadViewOn()) or (mod.OwnViewOn and mod.OwnViewOn())) then
        u, v = mod.ToWorld(mapID, x, y)
    end
    return icons.ActivateQuest(data.Id, mapID, x, y, u, v, data.QuestData and data.Type ~= "available", true)
end

function icons.Activate(pin)
    if pin.OnClick then return pin:OnClick() end
end

-- Measure once on expansion, before the slider starts changing pin sizes.
function icons.Measure(e, mini, panel, value)
    if not panel.GetEffectiveScale or value <= 0 then return end
    local function units(pin)
        if pin and pin.IsVisible and pin:IsVisible() and pin.GetEffectiveScale and pin:GetWidth() > 0 then
            return pin:GetWidth() * pin:GetEffectiveScale() / (panel:GetEffectiveScale() * value)
        end
    end
    if mini and e.miniSizeKey and not e.mini then return end
    local option = mini and e.mini or e.control
    if not mini and S.GetPinSet then
        local key = e.markerID == "active" and "quests" or e.turnin and "quests"
            or e.section == "Available quests" and "questoffers" or e.sizeKey
        local set = key and S.GetPinSet(key)
        if set then
            for _, pin in ipairs(set.pins) do
                local data = pin.data
                if (key ~= "quests" and key ~= "questoffers") or (data and
                    ((e.markerID == "active" and not data.complete) or (option.category and data.iconType == option.category))) then
                    local measured = units(pin)
                    if measured then return measured end
                end
            end
        end
    end
    local provider = mod.QuestieModule and mod.QuestieModule()
    local pins = provider and (mini and provider.activeMinimapPins or provider.worldmapPins)
    if not pins then return end
    for pin in pairs(pins) do
        if (e.service and pin.manualType == e.service) or (option.category and pin.data and pin.data.Icon == option.category) then
            local measured = units(pin)
            if measured then return measured end
        end
    end
end

-- Map Icons bulk commands operate on the exact preferences behind each checkbox.
-- Do not derive a child's stored value from a temporarily disabled parent.
local function _ReadSurface(e, mini)
    local option = mini and e.mini or (not mini and e.control)
    local key = mini and e.miniSizeKey or (not mini and e.sizeKey)
    -- Some addons expose individual artwork sizes but only one visibility switch.
    if not option then
        if mini and key then return {size=icons.Size(true, key)} end
        return
    end
    local on
    if option.storedVisible then on = option.storedVisible()
    elseif option.category then on = icons.QuestCategoryVisible(option.category, mini)
    else on = option.get() end
    local size = option.getSize and option.getSize() or key and icons.Size(mini, key) or nil
    return {on=not not on, size=size}
end

local function _WriteSurface(e, mini, target)
    if not target then return end
    local now = _ReadSurface(e, mini)
    if not now then return end
    local option = mini and e.mini or (not mini and e.control)
    if target.size and now.size and now.size ~= target.size then
        if option and option.setSize then option.setSize(target.size)
        else icons.SetSize(mini, mini and e.miniSizeKey or e.sizeKey, target.size, e.service) end
    end
    if option and target.on ~= nil and target.on ~= now.on then icons.SetOneSurface(option, target.on) end
end

local function _ReadRow(e)
    return {world=_ReadSurface(e, false), mini=_ReadSurface(e, true)}
end

local function _Storage()
    local p = Questie.db.profile
    if not p.iconTools then p.iconTools = {stars={}, original={}} end
    return p.iconTools
end

local function _Changed(a,b)
    return a and b and (a.on ~= b.on or a.size ~= b.size) or false
end

function icons.Modified(e)
    local now = _ReadRow(e)
    return _Changed(now.world, e.defaults.world) or _Changed(now.mini, e.defaults.mini)
end

function icons.PrepareRows(entries)
    local store = _Storage()
    for _, e in ipairs(entries) do
        local id = e.markerID
        local oldKey = e.section .. "/" .. (id or e.label:gsub("|T.-|t", ""):gsub("|A.-|a", ""))
        local key = e.control and e.control.catalogKey
        e.prefKey = key and ("marker/" .. key) or oldKey
        -- Labels used to collide for different crops of the same texture.
        -- Import each profile once, including a favorite that is later removed.
        if key and not store.original[e.prefKey] then
            local function import(previous)
                for _, data in ipairs({store.stars, store.original, store.custom and store.custom.rows or {},
                    store.undo and store.undo.rows or {}}) do
                    if data[e.prefKey] == nil then data[e.prefKey] = data[previous] end
                end
            end
            import(oldKey)
            for _, label in ipairs(e.control.oldLabels or {}) do
                import(e.section .. "/ " .. label .. "  |cffe0b965" .. e.source .. "|r")
            end
        end
        e.star = store.stars[e.prefKey]
        local row = _ReadRow(e)
        e.defaults = row
        local original = store.original[e.prefKey] or {}
        store.original[e.prefKey] = original
        for side, value in pairs(row) do
            if original[side] == nil then original[side] = value.on end
            value.on = original[side]
            if value.size then value.size = 1 end
            if (side == "mini" and e.mini and e.mini.projected) or (side == "world" and e.control and e.control.projected) then value.on = false
            elseif id == "active" then value.on = side == "world"
            elseif id == "explore" or id == "exploreCount" then value.on = false
            elseif e.objective or e.turnin or e.control and e.control.category or id == "enableTurnins"
                or id == "enableObjectives" or id == "showAvailableQuests" or id == "questie" then
                value.on = true
            elseif id and mod.defaults and type(mod.defaults[id]) == "boolean" then value.on = mod.defaults[id]
            elseif id and e.section == "World map markers" then value.on = true end
        end
    end
end

function icons.Favorite(e)
    e.star = not e.star or nil
    _Storage().stars[e.prefKey] = e.star
end

local function _Snapshot(entries)
    local snapshot = {rows={}, world=icons.Size(false), mini=icons.Size(true)}
    for _, e in ipairs(entries) do
        if not e.flightGroup and e.markerID ~= "vendors" and e.markerID ~= "trainers" then
            snapshot.rows[e.prefKey] = _ReadRow(e)
        end
    end
    return snapshot
end

local function _Preset(e, mode)
    if not e.markerID then return end
    local id = e.markerID
    if id == "explore" or id == "exploreCount" then return mode == "Exploration" end
    if id == "questie" then return true end
    if id == "enableTurnins" then return true end
    if id == "active" then return mode ~= "Minimal" end
    if id == "showAvailableQuests" or id == "enableObjectives" then return mode == "Questing" end
    if e.control and e.control.category then return true end
    if e.section == "Profession trainers" or e.section == "Vendors" then return mode == "Professions" end
    if e.section == "Town services" then
        return mode == "Professions" or (mode ~= "Minimal" and (e.service == "Innkeeper" or e.service == "Repair"))
    end
    if e.section == "Places and travel" or e.betterFlight then return mode ~= "Minimal" end
end

function icons.ApplyTool(entries, action, section)
    if InCombatLockdown and InCombatLockdown() then return false end
    local store = _Storage()
    local old = _Snapshot(entries)
    if action == "Save Custom" then store.custom = old return true end
    local restore = action == "Custom" and store.custom or action == "Undo" and store.undo
    if (action == "Custom" or action == "Undo") and not restore then return false end
    local copy = action == "World to Mini" or action == "Mini to World"
    local preset = action == "Questing" or action == "Minimal" or action == "Professions" or action == "Exploration"
    if preset and not store.custom then store.custom = old end
    store.undo = old
    icons.BatchVisibility(function()
        local function global(mini, value)
            if value and icons.Size(mini) ~= value then icons.SetSize(mini, nil, value) end
        end
        if restore then
            global(false, restore.world)
            global(true, restore.mini)
        elseif copy then
            if action == "World to Mini" then global(true, old.world) else global(false, old.mini) end
        end
        for _, e in ipairs(entries) do
            local row = old.rows[e.prefKey]
            if row then
                local dest
                if restore then dest = restore.rows[e.prefKey]
                elseif action == "Reset" and (e.objective and "Quest objectives" or e.section) == section then
                    dest = e.defaults
                elseif copy and row.world and row.mini then
                    if action == "World to Mini" then dest = {mini=row.world} else dest = {world=row.mini} end
                elseif preset then
                    local value = _Preset(e, action)
                    if value ~= nil then dest = {world={on=value}, mini={on=value}} end
                end
                if dest then
                    _WriteSurface(e, false, dest.world)
                    _WriteSurface(e, true, dest.mini)
                end
            end
        end
    end)
    return true
end

function icons.VisibilityHint(e, mini)
    local p = Questie.db.profile
    local option = mini and e.mini or e.control
    local id = e.markerID
    if e.objective or e.turnin or (option and option.category) or id == "active" or id == "showAvailableQuests"
        or id == "enableTurnins" or id == "enableObjectives" or id == "questie" then
        if p.enabled == false then return "Quest markers are disabled in settings." end
        if (mini and p.enableMiniMapIcons == false) or (not mini and p.enableMapIcons == false) then
            return "Enable All quest markers on this map."
        end
        if e.objective and not icons.QuestGroupEnabled("enableObjectives", mini) then return "Enable Objectives on this map." end
        if e.turnin and ((mini and p.enableMinimapTurnins == false) or (not mini and p.enableTurnins == false)) then
            return "Enable Show quest turn-ins on this map."
        end
        if e.section == "Available quests" and not icons.QuestGroupEnabled("showAvailableQuests", mini) then
            return "Enable Available quests on this map."
        end
    end
    if id == "explore" or id == "exploreCount" then
        if not mod.db.explore then return "Show places to explore is off. Enabling this row turns it on." end
        local _, _, zoom = mod.ViewNow()
        if id == "explore" and zoom and zoom < 3 then return "Zoom in to see individual unexplored places." end
        if id == "exploreCount" and zoom and zoom >= 3 then return "Zoom out to see remaining counts." end
        return "Only zones with unexplored places and known location data are marked."
    end
    if option and type(option.enabled) == "function" and not option.enabled() then
        if mini and e.miniSizeKey == "addon:ShortestPathForever:flight" then
            return "Turn off the regular Flight masters minimap checkbox to use Shortest Path icons."
        end
        if mini and e.section == "Profession trainers" and icons.NativeTrainersVisible() then
            return "Disable Blizzard's All profession trainers filter to choose individual trainers."
        end
        return "This provider or its parent setting is unavailable."
    end
    if option and option.projected then
        if mini then return "Show nearby copies when the map provides artwork and a location. Open the map to discover markers." end
        return "Show a copy while the addon supplies minimap coordinates."
    end
    if option and not option.get() then return "Off on this map." end
    if mini then return "Only nearby locations appear within minimap range." end
    if e.section == "Town services" or e.section == "Vendors" or e.section == "Profession trainers" then
        return "Zoom in for services. Check World map marker behavior in icon settings for overlap options."
    end
    if e.objective or e.turnin then return "Requires matching quest progress and known locations." end
end
