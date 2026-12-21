local _, ns = ...
local S = ns.MapStitch
local icons = ns.MapIcons
local mod = ns:GetModule("worldmap")
local L = ns.L
local settings = QuestieLoader:ImportModule("QuestieOptionsEngine")
local quests = QuestieLoader:ImportModule("QuestieQuest")
local questMenu = QuestieLoader:ImportModule("QuestieMenu")
local townsfolkData = QuestieLoader:ImportModule("Townsfolk")
local l10n = QuestieLoader:ImportModule("l10n")
local professions = QuestieLoader:ImportModule("QuestieProfessions")
local stations = QuestieLoader:ImportModule("ProfessionStations")

local media = ns.Media.path
local waypoint = "Interface\\Minimap\\Ping\\ping5"
local dot = "Interface\\Minimap\\PartyRaidBlips"
local questPin = "Interface\\GossipFrame\\AvailableQuestIcon"
local party = "Interface\\WorldMap\\WorldMapPartyIcon"
local examples = {
    icons = { atlas = "dungeon", texture = "Interface\\Icons\\INV_Misc_Key_03" },
    boats = { atlas = "Ships_CargoShip-Map", texture = "Interface\\Icons\\INV_Misc_Anchor_01" },
    zeppelins = { atlas = "vehicle-air-horde", texture = "Interface\\Vehicles\\SeatIndicator\\Vehicle-HordeZeppelin" },
    dungeonBosses = { atlas = "DungeonSkull", texture = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull" },
    dungeonQuests = questPin,
    areaPOIs = { atlas = "poi-town", texture = "Interface\\Icons\\INV_Misc_Map_01" },
    flight = { atlas = "Taxi_Frame_Green", texture = "Interface\\TaxiFrame\\UI-Taxi-Icon-Green" },
    playerArrow = { atlas = S.PLAYER_ATLAS or "UI-WorldMapArrow", texture = "Interface\\Minimap\\MinimapArrow" },
    group = { atlas = "WhiteCircle-RaidBlips", texture = party },
    friends = { atlas = "socialqueuing-icon-group", texture = "Interface\\FriendsFrame\\UI-Toast-FriendOnlineIcon" },
    guild = { atlas = "WhiteCircle-RaidBlips", texture = party },
    waypoint = { atlas = "Waypoint-MapPin-Tracked", texture = waypoint },
    ping = { atlas = "Waypoint-MapPin-Untracked", texture = waypoint },
    userpins = { atlas = "Waypoint-MapPin-Untracked", texture = waypoint },
    corpse = { atlas = "poi-corpse", texture = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8" },
    explore = { atlas = "WhiteCircle-RaidBlips", texture = dot },
    exploreCount = { atlas = "WhiteCircle-RaidBlips", texture = dot },
    mapButtons = media .. "Textures\\OpenMapIcon",
    minimapButton = media .. "Textures\\OpenMapIconRound",
}

local function _Preview(look)
    if type(look) == "table" then
        if look.atlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(look.atlas) then
            return ("|A:%s:18:18|a "):format(look.atlas)
        end
        local texture = look.texture
        if look.fallback and (not texture or (GetFileIDFromPath and not GetFileIDFromPath(texture))) then
            texture = look.fallback
        end
        look = texture
    end
    return ("|T%s:18:18|t "):format(look or questPin)
end

local function _QuestChoice(iconType, minimap, objective, offer)
    local group = objective and "enableObjectives" or offer and "showAvailableQuests"
    local function enabled() return icons.QuestGroupEnabled(group, minimap) end
    return {
        questCategory = true, sizeKey = iconType and ("quest:" .. iconType),
        enabled = group and enabled or nil,
        get = function()
            if group and not enabled() then return false end
            return icons.QuestCategoryVisible(iconType, minimap)
        end,
        set = function(shown) icons.SetQuestCategoryVisible(iconType, minimap, shown) end,
    }
end

local function _NativeChoice(option, preview)
    return {
        preview = preview,
        get = option.get,
        enabled = option.enabled,
        set = function(shown) option.set(nil, shown) end,
    }
end

local function _TrackingChoice(entry)
    return {
        preview = entry.texture,
        get = function()
            local current = icons.FindTrackingEntry(entry)
            return current and current.active
        end,
        set = function(shown) icons.SetTracking(entry, shown) end,
    }
end

local function _ManualChoice(key, minimap)
    if not key then return end
    local function Get()
        if minimap then return icons.MinimapServiceVisible(key) end
        return icons.TownsfolkCategoryVisible(key, false)
    end
    local function Set(shown)
        if minimap then return icons.SetMinimapServiceVisible(key, shown) end
        if icons.Linked() then
            return icons.BatchVisibility(function()
                icons.SetTownsfolkCategoryVisible(key, false, shown)
                icons.SetMinimapServiceVisible(key, shown)
            end)
        end
        icons.SetTownsfolkCategoryVisible(key, false, shown)
    end
    return {
        service = key,
        preview = key == "any" and party or questMenu.GetTownsfolkIcon(key),
        get = Get,
        enabled = function()
            return not (minimap and townsfolkData.professionTrainers[key] and icons.NativeTrainersVisible())
                and (not stations.stations[key] or stations.IsStationAvailable(key))
        end,
        set = Set,
    }
end

local worldRows, questRows, manualRows = {}, {}, {}
local sharedRows = {}
local hideDialog = "DEVSBETTERMAP_HIDE_ICON_TYPE"

local function _HideChoice(pin)
    if not pin or pin.miniMapIcon then return end
    if pin.UiMapID and type(pin.data) == "table" and pin.data.Type then
        if pin.data.Type == "manual" then return manualRows[pin.manualType] or manualRows[tonumber(pin.manualType)] end
        return questRows[pin.data.Icon]
    end
    local key, iconType = mod.WorldIconKey(pin)
    if iconType then return questRows[iconType] end
    if not key or key == "group" then return end
    if key == "dungeons" then key = "icons"
    elseif key == "friendzones" then key = "friends"
    elseif key:match("^explore%d") then key = "explore"
    elseif key:sub(1, 3) == "tf_" then key = key:sub(4) end
    return worldRows[key]
end

function icons.ConfirmHide(pin)
    local choice = _HideChoice(pin)
    if not choice then return false end
    if not (type(pin.data) == "table" and pin.data.Type == "manual") and not choice.get() then return false end
    local linked = choice.paired and icons.Linked() or false
    local dialog = linked and hideDialog .. "_BOTH" or hideDialog
    if not StaticPopupDialogs[dialog] then
        StaticPopupDialogs[dialog] = {
            text = "Hide icon type?\n|cffffd100%s|r\n" .. (linked and "Both maps." or "World map only.") .. " Restore in Icon Settings.",
            button1 = YES, button2 = NO, timeout = 0, hideOnEscape = true, whileDead = true,
            OnAccept = function(_, selected)
                if not selected then return end
                ns.OutOfCombat("hideIcon:" .. selected.name, function()
                    if selected.paired and icons.Linked() ~= linked then return end
                    selected.set(false)
                    if ns.NotifyOptions then ns.NotifyOptions() end
                end)
            end,
        }
    end
    return StaticPopup_Show(dialog, choice.name, nil, choice) ~= nil
end

local function _AddRow(items, key, name, world, mini, standalone)
    if not (world or mini) then return end
    if world then
        world.name = name
        worldRows[key] = world
    end
    if world and mini and (mini.service or mini.questCategory or key == "questie") then
        world.paired = true
        sharedRows[#sharedRows + 1] = {section = items, world = world, mini = mini}
        if mini.service then
            local independent = mini.set
            mini.set = function(shown)
                if icons.Linked() then return world.set(shown) end
                independent(shown)
            end
        end
    end
    local order = (items.nextOrder or 0) + 1
    items.nextOrder = order
    -- Keep the label and both checkboxes together in page search.
    local searchLabel = name .. " · " .. (world and ns.L["World Map"] or "")
        .. (world and mini and " / " or "") .. (mini and ns.L["Minimap"] or "")
    if not standalone then
        items[key .. "Label"] = {
            type = "text", title = { "%s", _Preview((world or mini).preview) .. name },
            order = order, width = 0.50, newline = true, tooltip = { "%s", searchLabel },
        }
    end
    local function Add(suffix, surface, choice, offset, newline)
        if not choice then return end
        local label = standalone and (_Preview(choice.preview) .. name .. " (" .. surface .. ")") or surface
        items[key .. suffix] = {
            type = "checkbox", title = { "%s", label },
            tooltip = { "%s", _Preview(choice.preview) .. searchLabel },
            order = order + offset, width = standalone and "half" or 0.24,
            newline = newline, enabled = choice.enabled,
            preview = choice.preview, markerID = key, category = choice.category,
            service = choice.service, sizeKey = choice.sizeKey or (choice.service and ("service:" .. choice.service)),
            get = choice.get, set = function(_, shown) choice.set(shown) end,
        }
    end
    Add("World", ns.L["World Map"], world, 0.1, standalone)
    Add("Mini", ns.L["Minimap"], mini, 0.2, standalone and not world)
end

local function _Finish(items)
    items.nextOrder = nil
end

local function _IconsEnabled()
    return Questie.db.profile.enabled ~= false
end

local function _QuestPinsEnabled()
    local profile = Questie.db.profile
    return _IconsEnabled() and (profile.enableMapIcons or profile.enableMiniMapIcons)
end

local function _Require(items, condition)
    for _, item in pairs(items) do
        if item.items then
            _Require(item.items, condition)
        elseif item.set then
            local enabled = item.enabled
            item.enabled = function()
                if not condition() then return false end
                if type(enabled) == "function" then return enabled() end
                return enabled ~= false
            end
        end
    end
end

local function _ServiceGroup(rows, suffix, preview)
    local choices = {}
    for key, row in pairs(rows) do
        if key:sub(-#suffix) == suffix and row.type == "checkbox" then
            choices[#choices + 1] = row
        end
    end
    if #choices == 0 then return end
    return {
        preview = preview,
        enabled = _IconsEnabled,
        get = function()
            for _, choice in ipairs(choices) do
                if not choice.get() then return false end
            end
            return true
        end,
        set = function(shown)
            icons.BatchVisibility(function()
                for _, choice in ipairs(choices) do
                    if choice.get() ~= shown then choice.set(nil, shown) end
                end
            end)
        end,
    }
end

local QUEST_OFFERS = {
    { "AVAILABLE", "Available quests" },
    { "AVAILABLE_GRAY", "Low-level quests" },
    { "REPEATABLE", "Repeatable quests" },
    { "EVENTQUEST", "Event quests" },
    { "PVPQUEST", "PvP quests" },
}
local QUEST_TURNINS = {
    { "COMPLETE", "Quest turn-ins" },
    { "REPEATABLE_COMPLETE", "Repeatable quest turn-ins" },
    { "EVENTQUEST_COMPLETE", "Event quest turn-ins" },
    { "PVPQUEST_COMPLETE", "PvP quest turn-ins" },
}
local QUEST_OBJECTIVES = {
    { "SLAY", "Kill objectives" },
    { "LOOT", "Loot objectives" },
    { "OBJECT", "Object objectives" },
    { "EVENT", "Event objectives" },
    { "TALK", "Talk objectives" },
    { "INTERACT", "Interact objectives" },
}

local SHARED_TOWNSFOLK = {
    repair = "Repair", innkeeper = "Innkeeper", banker = "Banker",
    mailbox = "Mailbox", auctioneer = "Auctioneer", stable = "Stable Master",
    classTrainer = "Class Trainer", spirit = "Spirit Healer", ammo = "Ammo",
    prof_firstaid = professions.professionKeys.FIRST_AID,
}

local ICON_OPTIONS = {
    icons = true, boats = true, zeppelins = true, flight = true, dungeonBosses = true, dungeonQuests = true,
    mapButtons = true, minimapButton = true, group = true, friends = true, guild = true, playerArrow = true,
    iconsFrom = true, iconScale = true, playerArrowScale = true, questOfferTypes = true, explore = true,
    iconHeader = true,
    pinsShared = true, pinsFollowNew = true, pinsShareGroup = true, pinsGroupAdd = true,
    gamePin = true, ctrlClickPin = true, tomtom = true, waypointMeters = true,
}

local MAP_OPTIONS = {
    alwaysQuestAreas = true, coords = true, zoneLevels = true, fishingLevels = true, routes = true, foundOnly = true,
    dungeonMaps = true, dungeonInside = true, dungeonLevels = true, dungeonMinimap = true,
    questSource = true, entranceClick = true, bgMaps = true,
}

function icons.IsIconOption(key, onMap)
    if MAP_OPTIONS[key] then return false end
    return ICON_OPTIONS[key] or onMap[key]
end

function icons.ManualServiceKey(kind)
    if not kind or (kind.key == "stable" and UnitClassBase("player") ~= "HUNTER") then return end
    return SHARED_TOWNSFOLK[kind.key] or (kind.prof and professions.professionKeys[kind.prof:upper()])
end

local function _WorldService(key, manual, flight, preview)
    return {
        sizeKey = flight and "flight" or ("tf_" .. key),
        preview = preview,
        get = function() return icons.WorldServiceVisible(key, manual, flight) end,
        set = function(shown) icons.SetWorldServiceVisible(key, manual, flight, shown) end,
    }
end

local generalTab = settings.tabs.general
local initializeGeneral = generalTab.Initialize
function generalTab:Initialize()
    local tab = initializeGeneral(self)
    tab.items.level_options_group = nil
    local interface = tab.items.interface_options_group.items
    interface.mapShowHideEnabled = nil
    interface.minimapButtonEnabled = nil
    return tab
end

local questieTab = settings.tabs.icons
local initializeQuestieIcons = questieTab.Initialize
local initializeWaypoints = settings.tabs.map.Initialize

function questieTab:Initialize()
    sharedRows = {}
    local generalSettings = initializeGeneral(generalTab).items
    local mapOptions = mod:Options()
    local onMap = {}
    if mod.AddMenuOptions then mod.AddMenuOptions(mapOptions, onMap) end
    local usedMapOptions = {}
    local function MapOption(key)
        local option = mapOptions[key]
        if not option then return end
        local shared = key == "icons" or key == "dungeonBosses"
        usedMapOptions[key] = true
        return {
            preview = examples[key],
            get = function() return option.get({ key }) end,
            set = function(shown)
                if mod.enabled then
                    option.set({ key }, shown)
                else
                    mod.db[key] = shown
                end
                if shared and mod.RefreshNativeMapIcons then mod.RefreshNativeMapIcons() end
            end,
            enabled = option.disabled and function() return shared or not option.disabled({ key }) end,
        }
    end
    local function Layer(key, native)
        return {
            preview = examples[key],
            get = function() return S.IconLayerVisible(key) end,
            set = function(shown) icons.SetLayerVisible(key, shown) end,
            enabled = function() return native or mod.db.enabled end,
        }
    end
    local function ProfileOption(key)
        return {
            enabled = _IconsEnabled,
            get = function() return Questie.db.profile[key] end,
            set = function(shown) icons.SetProfileVisibility(key, shown) end,
        }
    end
    local activeQuests = {
        preview = ns.QuestPinStyle.active,
        get = function() return mod.db.iconActiveQuests ~= false end,
        set = function(shown)
            mod.db.iconActiveQuests = shown
            mod.RefreshQuestIconVisibility()
        end,
    }

    local general, buttons, offers, turnins, objectives = {}, {}, {}, {}, {}
    local places, townsfolk, trainerIcons, vendorIcons, navigation = {}, {}, {}, {}, {}
    _AddRow(general, "questie", "All quest markers", ProfileOption("enableMapIcons"), ProfileOption("enableMiniMapIcons"))
    local interface = generalSettings.interface_options_group.items
    _AddRow(buttons, "questieButton", ns.L["Quest Tracker button"],
        _NativeChoice(interface.mapShowHideEnabled, examples.mapButtons),
        _NativeChoice(interface.minimapButtonEnabled, examples.minimapButton))
    _AddRow(buttons, "mapButton", ns.L["Better Map button"], MapOption("mapButtons"), MapOption("minimapButton"))

    offers.showAvailable = {
        type = "checkbox", order = 0.5, width = "full",
        title = "Show available quest pins",
        tooltip = "Controls available quest pins on both maps. Link icon visibility to keep the choices below in sync.",
        get = function() return Questie.db.profile.showAvailableQuests end,
        set = function(_, shown)
            icons.SetProfileVisibility("showAvailableQuests", shown)
            quests:SmoothReset()
        end,
    }
    local function AddQuestRows(items, categories)
        for _, row in ipairs(categories) do
            local key, name = unpack(row)
            local iconType = Questie["ICON_TYPE_" .. key]
            local world = _QuestChoice(iconType, false, items == objectives, items == offers)
            local mini = _QuestChoice(iconType, true, items == objectives, items == offers)
            world.category, mini.category = iconType, iconType
            local preview = Questie.usedIcons and Questie.usedIcons[iconType]
            world.preview, mini.preview = items == turnins and ns.QuestPinStyle.complete or preview, preview
            _AddRow(items, key, ns.L[name], world, mini)
            if iconType then questRows[iconType] = world end
        end
    end
    AddQuestRows(offers, QUEST_OFFERS)
    _AddRow(offers, "questOfferTypes", ns.L["Quest offer type symbols"], MapOption("questOfferTypes"))
    for _, symbol in ipairs(ns.QuestPinStyle.offerSymbols or {}) do
        _AddRow(offers, symbol[1], ns.L[symbol[2]], MapOption(symbol[1]))
    end
    AddQuestRows(turnins, QUEST_TURNINS)
    AddQuestRows(objectives, QUEST_OBJECTIVES)
    _AddRow(objectives, "active", "Active quests", activeQuests, {
        sizeKey = "active",
        get = function() return Questie.db.profile.showActiveMinimap == true end,
        set = function(shown)
            Questie.db.profile.showActiveMinimap = shown
            if mod.RefreshActiveMinimap then mod.RefreshActiveMinimap() end
        end,
    })

    for _, row in ipairs({
        { "icons", "Dungeons and raids" }, { "boats", "Boats" }, { "zeppelins", "Zeppelins" },
        { "dungeonBosses", "Dungeon bosses" }, { "dungeonQuests", "Dungeon quests" },
    }) do
        _AddRow(places, row[1], ns.L[row[2]], MapOption(row[1]))
    end
    _AddRow(places, "areaPOIs", ns.L["Points of interest"], Layer("areaPOIs", true))
    usedMapOptions.flight = true
    icons.RegisterWorldService("Flight Master", "flight")

    local usedCategories = { ["Flight Master"] = true }
    local function AddManual(items, key, label)
        if not usedCategories[key] then
            usedCategories[key] = true
            _AddRow(items, tostring(key), label, _ManualChoice(key, false), _ManualChoice(key, true))
            manualRows[key] = worldRows[tostring(key)]
        end
    end
    for _, kind in ipairs(mod.TOWNSFOLK or {}) do
        local key = icons.ManualServiceKey(kind)
        local label = kind.prof and (kind.name .. " " .. ns.L["trainers"]) or kind.name
        if key then usedCategories[key] = true end
        icons.RegisterWorldService(key, "tf_" .. kind.key)
        _AddRow(kind.prof and trainerIcons or townsfolk, kind.key, label,
            _WorldService(kind.key, key, false, kind.look), _ManualChoice(key, true))
        if key then manualRows[key] = worldRows[kind.key] end
        usedMapOptions["townsfolk." .. kind.key] = true
    end

    local function AddCategories(items, source, name)
        local keys = {}
        for key in pairs(source or {}) do keys[#keys + 1] = key end
        table.sort(keys, function(a, b) return name(a) < name(b) end)
        for _, key in ipairs(keys) do AddManual(items, key, name(key)) end
    end
    AddCategories(townsfolk, townsfolkData.townsfolk, l10n)
    AddCategories(townsfolk, Questie.db.char.townsfolk, l10n)
    AddCategories(townsfolk, stations.stations, l10n)
    AddCategories(trainerIcons, townsfolkData.professionTrainers, function(key)
        return l10n(professions:GetProfessionName(key) or tostring(key)) .. " " .. ns.L["trainers"]
    end)
    local riding = professions.professionKeys.RIDING
    if riding then AddManual(trainerIcons, riding, l10n("Riding") .. " " .. ns.L["trainers"]) end
    local nativeTrainers = icons.FindTrackingEntry({ service = "Profession trainers" })
    AddCategories(vendorIcons, Questie.db.char.vendorList, l10n)
    local vendorPreview = "Interface\\Icons\\INV_Misc_Coin_01"
    local trainerPreview = questMenu.GetTownsfolkIcon("Profession Trainers")
    local miniTrainers = _ServiceGroup(trainerIcons, "Mini", trainerPreview)
    if nativeTrainers then
        local individual, native = miniTrainers, _TrackingChoice(nativeTrainers)
        miniTrainers = {
            preview = native.preview,
            get = function()
                if individual and icons.Linked() then return individual.get() end
                return native.get()
            end,
            set = function(shown)
                if individual and icons.Linked() then return individual.set(shown) end
                native.set(shown)
            end,
        }
        miniTrainers.enabled = _IconsEnabled
        usedCategories[nativeTrainers.service] = true
    end
    _AddRow(general, "vendors", "All vendors", _ServiceGroup(vendorIcons, "World", vendorPreview),
        _ServiceGroup(vendorIcons, "Mini", vendorPreview))
    _AddRow(general, "trainers", "All profession trainers", _ServiceGroup(trainerIcons, "World", trainerPreview), miniTrainers)
    _AddRow(general, "flight", ns.L["Flight masters"],
        _WorldService("flight", "Flight Master", true, examples.flight), _ManualChoice("Flight Master", true))
    _AddRow(general, "searchPins", ns.L["Search result pins"], _ManualChoice("any", false), _ManualChoice("any", true))
    manualRows["Flight Master"], manualRows.any = worldRows.flight, worldRows.searchPins
    general.linkVisibility = {
        type = "checkbox", order = 0.1, width = "full", title = "Link world map and minimap icons",
        tooltip = "Show shared icons enabled on either map on both. Turn off to edit each map separately without undoing changes.",
        get = icons.Linked,
        set = function(_, enabled)
            ns.OutOfCombat("linkMapIconVisibility", function()
                if icons.Linked() == enabled then return end
                Questie.db.profile.linkMapIconVisibility = enabled
                if enabled then
                    icons.BatchVisibility(function()
                        local trainers = icons.FindTrackingEntry({service = "Profession trainers"})
                        local allTrainers = trainers and trainers.active and general.trainersWorld
                        if allTrainers then icons.SetTracking(trainers, false) end
                        for _, pair in ipairs(sharedRows) do
                            local world, mini = pair.world.get(), pair.mini.get()
                            local trainer = allTrainers and pair.section == trainerIcons
                            if (world or mini or trainer) and not (world and mini) then pair.world.set(true) end
                        end
                    end)
                elseif ns.NotifyOptions then ns.NotifyOptions() end
            end)
        end,
    }
    general.linkHelp = {
        type = "text", order = 0.2, width = "full",
        description = "Start with icons turned on in either column. Changes to either column then apply to both maps.",
    }
    general.layers = {
        type = "text", width = "full", order = 6,
        description = "Flight masters and search results are separate map layers.",
    }
    trainerIcons.knownProfessions = {
        type = "checkbox", order = 0.5, width = "full", title = "Known Professions",
        description = "Show trainers for professions you know on both maps unless a map has its own choice.",
        get = function() return Questie.db.profile.townsfolkKnownProfessions end,
        set = function(_, shown)
            Questie.db.profile.townsfolkKnownProfessions = shown
            questMenu.RefreshKnownProfessionTrainers()
        end,
    }

    for _, row in ipairs({
        { "playerArrow", "Your arrow" }, { "group", "Party and raid members" },
        { "friends", "Friends" }, { "guild", "Guild members" },
    }) do
        _AddRow(navigation, row[1], ns.L[row[2]], MapOption(row[1]))
    end
    for _, row in ipairs({
        { "waypoint", "Waypoint" }, { "ping", "Map pings" }, { "userpins", "Saved pins" },
        { "corpse", "Corpse marker" },
    }) do
        local key = row[1]
        _AddRow(navigation, key, ns.L[row[2]], Layer(key, key == "waypoint" or key == "corpse"))
    end

    if mod.RefreshExplore then
        local function ExplorationLayer(key)
            local layer = Layer(key)
            local set = layer.set
            layer.get = function() return mod.db.explore and S.IconLayerVisible(key) end
            layer.set = function(shown)
                if shown and not mod.db.explore then
                    local other = key == "explore" and "exploreCount" or "explore"
                    icons.SetLayerVisible(other, false)
                    mod.db.explore = true
                end
                set(shown)
                if not mod.ExploreEnabled() then mod.db.explore = false end
                mod.RefreshExplore()
                if mod.RefreshPanel then mod:RefreshPanel() end
            end
            return layer
        end
        _AddRow(navigation, "explore", ns.L["Exploration markers"], ExplorationLayer("explore"))
        _AddRow(navigation, "exploreCount", ns.L["Exploration counts"], ExplorationLayer("exploreCount"))
    end

    local waypoints = initializeWaypoints(settings.tabs.map).items
    waypoints.waypoint_header = nil
    local items = {
        questWaypoints = { type = "container", order = 39, title = "Quest waypoints", items = waypoints },
    }
    local nativeWorld = {}
    local existing = { areaPOIs = true, waypoint = true, corpse = true, dungeonBosses = true }
    for _, row in ipairs(icons.WorldMarkerRows) do
        local key, label = unpack(row)
        if not existing[key] then
            _AddRow(nativeWorld, key, ns.L[label], Layer(key, true))
        end
    end
    -- Reuse the settings controls, including their enabled rules and linked-map behavior.
    local setKeys = {icons="dungeons", boats="boats", zeppelins="zeppelins", active="active",
        group="group", friends="friends", waypoint="waypoint", ping="ping", userpins="userpins", corpse="corpse"}
    icons.mapList = {}
    icons.linkControl = general.linkVisibility
    local miniRows = {
        {section="Icon visibility", label="Link world map and minimap icons", control=general.linkVisibility},
    }
    function icons.MinimapRows()
        local rows, native = {}, {}
        local filters = icons.TrackingEntries()
        for _, entry in ipairs(filters) do
            if entry.service then native[entry.service] = true end
        end
        for _, row in ipairs(miniRows) do
            local service = row.control.service
            local fixed = service and native[service]
            rows[#rows+1] = {section=row.section, label=row.label, control=row.control,
                objective=row.objective, sizeKey=row.control.sizeKey,
                source=fixed and "Blizzard" or nil}
        end
        for _, entry in ipairs(filters) do
            if not entry.service or not usedCategories[entry.service] then
                local choice = _TrackingChoice(entry)
                rows[#rows+1] = {section="Blizzard tracking",label=_Preview(entry.texture) .. entry.name,
                    source="Blizzard",control={get=choice.get,set=function(_,v) choice.set(v) end}}
            end
        end
        return ns.MinimapIconEntries and ns.MinimapIconEntries(rows) or rows
    end
    local eligibilityWorld, eligibilityMini
    function icons.PanelRows()
        local world = ns.MapIconEntries and ns.MapIconEntries(icons.mapList) or icons.mapList
        local rows, paired = {}, {}
        local function append(entry)
            rows[#rows+1] = entry
            return entry
        end
        local gather, active
        local hideMaster = general.questieWorld.get() and general.questieMini.get()
        for _, entry in ipairs(world) do
            if entry.control ~= general.linkVisibility and not (hideMaster and entry.control == general.questieWorld) then
                local row = {}
                for k,v in pairs(entry) do row[k] = v end
                if row.control == eligibilityWorld then
                    row.label, row.mini, row.markerID = "Show quest turn-ins", eligibilityMini, "enableTurnins"
                end
                if row.gathering then gather = row end
                paired[row.mini or row.control] = row
                if row.control == objectives.activeWorld then
                    row.section, row.label = "Icon visibility", "Active quests"
                    active = row
                else
                    append(row)
                end
            end
        end
        if active then table.insert(rows, hideMaster and 2 or 3, active) end
        for _, entry in ipairs(icons.MinimapRows()) do
            local row = paired[entry.control] or (entry.gathering and gather)
            if row then
                row.mini, row.miniSizeKey, row.miniSource = entry.control, entry.sizeKey, entry.source
            elseif entry.control ~= general.linkVisibility and not (hideMaster and entry.control == general.questieMini) then
                append({section=entry.section,label=entry.label,mini=entry.control,miniSource=entry.source,miniSizeKey=entry.sizeKey})
            end
        end
        -- Nest the original controls so saved visibility and size bindings stay intact.
        local parent
        for _, row in ipairs(rows) do
            if row.objectiveGroup then parent = row break end
        end
        if parent then
            local ordered = {}
            for _, row in ipairs(rows) do
                if not row.objective then ordered[#ordered+1] = row end
                if row == parent then
                    for _, child in ipairs(rows) do
                        if child.objective then
                            child.section = parent.section
                            ordered[#ordered+1] = child
                        end
                    end
                end
            end
            return ordered
        end
        return rows
    end
    for _, section in ipairs({
        { "General", "Icon visibility", general, 10 },
        { "Quests", "Available quests", offers, 11 },
        { "turnins", "Quest turn-ins", turnins, 12 },
        { "objectives", "Quest objectives", objectives, 13 },
        { "Townsfolk and services", "Town services", townsfolk, 20 },
        { "Places and travel", "Places and travel", places, 21 },
        { "Profession trainers", "Profession trainers", trainerIcons, 19 },
        { "Vendors", "Vendors", vendorIcons, 18 },
        { "Navigation and players", "Navigation and players", navigation, 24 },
        { "worldMarkers", "World map markers", nativeWorld, 24.5 },
    }) do
        local key, title, controls, order = unpack(section)
        _Finish(controls)
        local group = {}
        for field, control in pairs(controls) do
            local id = field:match("^(.*)World$")
            local label = id and controls[id .. "Label"]
            if label and control.type == "checkbox" then
                local mini = controls[id .. "Mini"]
                if id == "playerArrow" and mapOptions.playerArrowScale then
                    local scale = mapOptions.playerArrowScale
                    control.getSize = function() return scale.get({"playerArrowScale"}) end
                    control.setSize = function(v) scale.set({"playerArrowScale"}, math.max(0.6, math.min(v,2.5))) end
                end
                local travel = id=="boats" or id=="zeppelins" or id=="flight"
                group[#group + 1] = { markerID=id, section = id == "flight" and "Flight masters" or title, betterFlight = id == "flight", label = label.title[2] .. (travel and "  |cffe0b965DeV’s Better Map|r" or ""),
                    sizeKey = control.sizeKey or setKeys[id], service = mini and mini.service,
                    mini = mini, miniLabel = label.title[2], turnin = controls == turnins,
                    source = travel and "DeV’s Better Map" or nil, control = control, objective = controls == objectives and id ~= "active" }
            end
        end
        table.sort(group, function(a,b) return a.control.order < b.control.order end)
        for _, entry in ipairs(group) do
            icons.mapList[#icons.mapList + 1] = entry
            if entry.mini then
                miniRows[#miniRows+1] = {section=title,label=entry.miniLabel,control=entry.mini,objective=entry.objective}
            end
        end
        if next(controls) then
            items[key] = { type = "container", order = order, title = title, items = controls }
        end
    end

    local mapBehavior = {}
    for key, option in pairs(mapOptions) do
        if icons.IsIconOption(key, onMap) and not usedMapOptions[key] and key ~= "iconHeader" then
            local item = ns.MapOptionItem(key, option)
            local row = onMap[key]
            if item and row and item.type == "checkbox" then
                item.title = { "%s", _Preview(row.icon) .. row[1] }
            end
            mapBehavior[key] = item
        end
    end
    if next(mapBehavior) then
        items.worldMarkerBehavior = { type = "container", order = 40, title = "World map marker behavior", items = mapBehavior }
    end
    if mapBehavior.iconScale then
        mapBehavior.iconScale.title = "Stitched map marker size"
    end

    _Finish(buttons)
    items.mapButtons = { type = "container", order = 41, title = "Map buttons", items = buttons }
    local levels = generalSettings.level_options_group
    levels.order = 15
    items.questLevels = levels

    -- Reuse Questie's existing controls and setters. The paired checkboxes above
    -- own surface visibility; eligibility rules and appearance still apply where configured.
    local original = initializeQuestieIcons(self).items
    original.map_settings_group.items.enableMapToggle = nil
    original.minimap_settings_group.items.enableMiniMapToggle = nil
    local eligibility = original.icon_toggles_group
    eligibility.order = 10.5
    eligibility.title = "Quest pins · both maps"
    icons.objectivesOption = eligibility.items.showObjectivesToggle
    eligibility.items.quest_options = nil
    eligibility.items.townsfolk_options = nil
    eligibility.items.townsfolkOptions = nil
    eligibility.items.professionOptions = nil
    eligibility.items.vendorOptions = nil
    if eligibility.items.showObjectivesToggle then
        eligibility.items.showObjectivesToggle.title = "Objectives"
        eligibility.items.showObjectivesToggle.order = 1.4
    end
    if eligibility.items.showCompleteQuests then
        eligibility.items.showCompleteQuests.title = "World map turn-ins"
        eligibility.items.showCompleteQuests.set = function(_, shown) icons.SetProfileVisibility("enableTurnins", shown) end
        eligibility.items.showCompleteQuests.tooltip = "Show completed quest locations on the world map."
        eligibility.items.showMinimapTurnins = {
            type = "checkbox", order = 1.6, width = "half", title = "Minimap turn-ins",
            tooltip = "Show question mark badges at nearby quest turn-in locations.",
            get = function() return Questie.db.profile.enableMinimapTurnins ~= false end,
            set = function(_, value) icons.SetProfileVisibility("enableMinimapTurnins", value) end,
        }
        eligibility.items.showCompleteQuests.order = 1.5
        eligibilityWorld, eligibilityMini = eligibility.items.showCompleteQuests, eligibility.items.showMinimapTurnins
        table.insert(miniRows, 3, {section="Icon visibility",label="Show minimap turn-ins",control=eligibility.items.showMinimapTurnins})
        table.insert(icons.mapList, 2, {section="Icon visibility",label="Show world map turn-ins",control=eligibility.items.showCompleteQuests})
        table.insert(icons.mapList, 1, miniRows[1])
        local function addGroup(index, label, key, master)
            local world, mini = icons.QuestGroupControls(key, master)
            table.insert(icons.mapList, index, {section="Icon visibility",label=label,markerID=key,control=world,mini=mini,objectiveGroup=key == "enableObjectives"})
            table.insert(miniRows, index, {section="Icon visibility",label=label,control=mini})
        end
        addGroup(3, "Available quests", "showAvailableQuests", offers.showAvailable)
        if icons.objectivesOption then addGroup(5, "Objectives", "enableObjectives", icons.objectivesOption) end
    end
    if original.icon_options_group then
        local options = original.icon_options_group.items
        eligibility.items.hideMapIconsForUntrackedToggle = options.hideMapIconsForUntrackedToggle
        options.hideMapIconsForUntrackedToggle = nil
        if options.show_icons then
            options.show_icons.description = "Your selections are kept while these icons are off."
            options.show_icons.order = 2
            options.show_icons.width = "full"
            items.show_icons = options.show_icons
            options.show_icons = nil
        end
    end
    items.icon_toggles_group = eligibility
    eligibility.items.scope = {
        type = "text", width = "full", order = 1,
        description = "These filters apply wherever quest pins are enabled. Choose at least one map under Visibility.",
    }
    eligibility.items.availableHeader = {
        type = "divider", width = "full", order = 2, title = "Available quests · both maps",
    }
    for _, controls in ipairs({ eligibility.items, levels.items, offers, turnins, objectives }) do
        _Require(controls, _QuestPinsEnabled)
    end
    for _, controls in ipairs({ townsfolk, vendorIcons, trainerIcons }) do
        _Require(controls, _IconsEnabled)
    end
    items.appearance = {
        type = "container", order = 30, title = "Icon appearance",
        items = original.icon_options_group and original.icon_options_group.items or {},
    }
    local appearance = items.appearance.items
    local function sizeSlider(mini)
        return {
            type = "slider", order = mini and 0.2 or 0.1, width = "half", newline = not mini,
            title = mini and "Minimap icon size (%)" or "World map icon size (%)",
            tooltip = "Adjust all supported markers on this map. Open Icons on the map to adjust individual markers.",
            min = 50, max = 200, step = 5, showValue = true,
            get = function() return math.floor(icons.Size(mini) * 100 + 0.5) end,
            set = function(_, value, drag)
                if not drag then ns.OutOfCombat(mini and "miniSize" or "worldSize", function()
                    icons.SetSize(mini, nil, value / 100)
                end) end
            end,
        }
    end
    appearance.worldSize, appearance.miniSize = sizeSlider(false), sizeSlider(true)
    for order, pair in ipairs({
        { "icon_scales_group", "globalScale", "icon_scales_group", "globalMiniMapScale" },
        { "icon_scales_group", "globalTownsfolkScale", "icon_scales_group", "globalMiniMapTownsfolkScale" },
        { "map_settings_group", "alwaysGlowMap", "minimap_settings_group", "alwaysGlowMinimap" },
        { "map_settings_group", "questObjectiveColors", "minimap_settings_group", "questMinimapObjectiveColors" },
    }) do
        for index = 1, 3, 2 do
            local group, key = original[pair[index]], pair[index + 1]
            local option = group and group.items[key]
            if option then
                option.order, option.width, option.newline = order + index * 0.1, "half", index == 1
                appearance[key], group.items[key] = option, nil
            end
        end
    end
    if appearance.iconThemePicker then appearance.iconThemePicker.order = 5 end
    for order, info in ipairs({
        { "map_settings_group", "World map only" },
        { "minimap_settings_group", "Minimap only" },
        { "icon_scales_group", "Individual quest icon sizes" },
        { "icon_overrides_group", "Custom icon artwork" },
    }) do
        local group = original[info[1]]
        if group then
            group.order, group.title = order + 5, info[2]
            if info[1] == "icon_scales_group" then
                group.items.pinSizeScope = {
                    type = "text", order = 5, width = "full",
                    description = "These sliders resize DeV's quest and town service pins. Custom service sizes use addon minimap pins. Reset to 100% to use Blizzard tracking where available.",
                }
            end
            items.appearance.items[info[1]] = group
        end
    end
    local otherAddonSignature, trackingSignature
    local function RefreshItems()
        local changed
        if ns.BuildOtherAddonIcons then
            local section, signature = ns.BuildOtherAddonIcons()
            if signature ~= otherAddonSignature then
                if section then section.order = 26 end
                items.otherAddons = section
                otherAddonSignature = signature
                changed = true
            end
        end
        local tracking, names = {}, {}
        for _, entry in ipairs(icons.TrackingEntries()) do
            -- Shared filters live on the corresponding town service row.
            if not entry.service or not usedCategories[entry.service] then
                local key = tostring(entry.id) .. ":" .. tostring(entry.spell) .. ":" .. entry.name
                names[#names + 1] = key
                local label = entry.service == "Profession trainers" and "All profession trainers" or entry.name
                _AddRow(tracking, key, label, nil, _TrackingChoice(entry), true)
            end
        end
        local signature = table.concat(names, "\n")
        if signature ~= trackingSignature then
            _Finish(tracking)
            items.blizzardTracking = next(tracking) and {
                type = "container", order = 25, title = "Blizzard minimap tracking", items = tracking,
            } or nil
            trackingSignature = signature
            changed = true
        end
        return changed
    end
    RefreshItems()
    return {
        title = "Map Icons", order = 1.5,
        items = items, refreshItems = RefreshItems,
    }
end
