---@type TaintWatch
local TaintWatch = QuestieLoader:ImportModule("TaintWatch")
---@type QuestieCompat
local QuestieCompat = QuestieLoader:ImportModule("QuestieCompat")

---@type QuestieQuest
local QuestieQuest = QuestieLoader:ImportModule("QuestieQuest")
---@type HBD
local HBD = QuestieLoader:ImportModule("HBD")

---@class TrackerUtils
---@field questToReveal QuestId? Focus to reveal on the next quest layout.
local TrackerUtils = QuestieLoader:ImportModule("TrackerUtils")
-------------------------
--Import QuestieTracker modules.
-------------------------
---@type QuestieTracker
local QuestieTracker = QuestieLoader:ImportModule("QuestieTracker")
---@type Sorter
local Sorter = QuestieLoader:ImportModule("Sorter")
---@type QuestAcceptOrder
local QuestAcceptOrder = QuestieLoader:ImportModule("QuestAcceptOrder")
---@type TrackerLinePool
local TrackerLinePool = QuestieLoader:ImportModule("TrackerLinePool")
TrackerUtils.trackerLines = TrackerLinePool
---@type QuestFocusButton
local QuestFocusButton = QuestieLoader:ImportModule("QuestFocusButton")
---@type TrackerItemButton
local TrackerItemButton = QuestieLoader:ImportModule("TrackerItemButton")
---@type TrackerLayout
local TrackerLayout = QuestieLoader:ImportModule("TrackerLayout")
---@type AchievementTracking
local AchievementTracking = QuestieLoader:ImportModule("AchievementTracking")
---@type TrackerData
local TrackerData = QuestieLoader:ImportModule("TrackerData")
---@type TrackerQuestTimers
local TrackerQuestTimers = QuestieLoader:ImportModule("TrackerQuestTimers")
---@type TrackerRecipes
local TrackerRecipes = QuestieLoader:ImportModule("TrackerRecipes")
---@type TrackerMapEligibility
local TrackerMapEligibility = QuestieLoader:ImportModule("TrackerMapEligibility")
---@type TrackerFadeTicker
local TrackerFadeTicker = QuestieLoader:ImportModule("TrackerFadeTicker")
---@type QuestieCombatQueue
local QuestieCombatQueue = QuestieLoader:ImportModule("QuestieCombatQueue")
-------------------------
--Import Questie modules.
-------------------------
---@type Expansions
local Expansions = QuestieLoader:ImportModule("Expansions")
---@type ActiveQuests
local ActiveQuests = QuestieLoader:ImportModule("ActiveQuests")
---@type QuestieDB
local QuestieDB = QuestieLoader:ImportModule("QuestieDB")
---@type QuestieMap
local QuestieMap = QuestieLoader:ImportModule("QuestieMap")
---@type QuestieCoords
local QuestieCoords = QuestieLoader:ImportModule("QuestieCoords")
---@type ZoneDB
local ZoneDB = QuestieLoader:ImportModule("ZoneDB")
---@type DistanceUtils
local DistanceUtils = QuestieLoader:ImportModule("DistanceUtils")
---@type QuestieLib
local QuestieLib = QuestieLoader:ImportModule("QuestieLib")
---@type l10n
local l10n = QuestieLoader:ImportModule("l10n")
---@type QuestieWaypoints
local QuestieWaypoints = QuestieLoader:ImportModule("QuestieWaypoints")


local IsAddOnLoaded = QuestieCompat.IsAddOnLoaded
local GetItemCount = QuestieCompat.GetItemCount
local GetItemSpell = QuestieCompat.GetItemSpell
local IsEquippableItem = QuestieCompat.IsEquippableItem

local tinsert = table.insert

local objectiveFlashTicker
-- Time between two steps of the map icon flash animation.
local FLASH_STEP_SECONDS = 0.065
---@type table<number, table> Icons of the running flash, to restore their size when a new flash starts.
local flashingIcons = {}
local zoneCache = {}
local questProximityTimer
local questZoneProximityTimer

local _QuestLogScrollBar = (QuestLogListScrollFrame and QuestLogListScrollFrame.ScrollBar) or QuestLogListScrollFrameScrollBar

---@param quest table The table provided by QuestieDB.GetQuest(questId)
function TrackerUtils:ShowQuestLog(quest)
    -- Opening it from addon code taints Forever's gamepad bindings, which leads to a crash
    if Questie.IsForever and InputUtil and InputUtil.IsGamepadUIEnabled() then
        Questie:Print(l10n("Opening the quest log from DeV’s Quest Tracker is disabled in controller mode. Open it with your controller instead."))
        return
    end

    -- Forever's Blizzard quest log opens the embedded details by quest ID.
    -- Classic can expose both interfaces, so preserve its standalone log and addon replacements.
    local questFrame = QuestLogExFrame or ClassicQuestLog or QuestLogFrame
    if Questie.IsForever or (QuestMapFrame_OpenToQuestDetails and not questFrame) then
        -- The modern quest log owns selection and scrolling, and takes a quest ID rather than a log index.
        if not InCombatLockdown() then
            TaintWatch.Note("QuestMapFrame_OpenToQuestDetails", quest.Id)
            QuestMapFrame_OpenToQuestDetails(quest.Id)
        else
            Questie:Print(l10n("Can't open Quest Log while in combat. Open it manually."))
        end
        return
    end

    --HideUIPanel(questFrame) -- don't use as I don't see why to use and protected function taints in combat
    local questLogIndex = QuestieCompat.GetQuestLogIndexByID(quest.Id)
    QuestieCompat.SelectQuestLogEntry(questLogIndex)

    -- Scroll to the quest in the quest log
    local scrollSteps = _QuestLogScrollBar:GetValueStep()
    _QuestLogScrollBar:SetValue(questLogIndex * scrollSteps - scrollSteps * 3)

    if not questFrame:IsShown() then
        if not InCombatLockdown() then
            ShowUIPanel(questFrame)

            --Addon specific behaviors
            if (QuestLogEx) then
                QuestLogEx:Maximize()
            end
        else
            Questie:Print(l10n("Can't open Quest Log while in combat. Open it manually."))
        end
    end

    QuestieCompat.QuestLog_UpdateQuestDetails()
    QuestieCompat.QuestLog_Update()
end

---Checks for TomTom's waypoint API, which other addons may provide as well.
---Its tracker shortcut, menu entries and option are offered only while this is true.
---@return boolean
function TrackerUtils.IsTomTomAvailable()
    return TomTom ~= nil and TomTom.AddWaypoint ~= nil
end

---@param title string The name of the WayPoint
---@param zone number The zone ID number
---@param x number X coordinate
---@param y number Y coordinate
function TrackerUtils:SetTomTomTarget(title, zone, x, y)
    if TrackerUtils.IsTomTomAvailable() then
        if Questie.db.char._tom_waypoint and TomTom.RemoveWaypoint then -- remove old waypoint
            TomTom:RemoveWaypoint(Questie.db.char._tom_waypoint)
        end
        local uiMapId = ZoneDB:GetUiMapIdByAreaId(zone)
        Questie.db.char._tom_waypoint = TomTom:AddWaypoint(uiMapId, x / 100, y / 100, {title = title, crazy = true, from = "DevsQuestTracker"})
    end
end

---Quest navigation and ctrl-click use the same eligibility as the menu, evaluated against current data.
---@param questId QuestId
---@param expectedQuest Quest? Original quest captured by the initiating row or menu.
---@return boolean
function TrackerUtils.SetQuestTomTomTarget(questId, expectedQuest)
    local quest, capabilities = TrackerMapEligibility.RefreshAndGetCapabilities(questId, expectedQuest)
    if not (capabilities and capabilities.canNavigateQuest) then
        return false
    end
    local spawn, zone, name = DistanceUtils.GetNearestSpawnForQuest(quest)
    if not spawn then
        return false
    end
    TrackerUtils:SetTomTomTarget(name, zone, spawn[1], spawn[2])
    return true
end

---Opens the world map on the zone of the quest's nearest objective or finisher and flashes the quest's icons.
---@param questId QuestId
---@param expectedQuest Quest? Original quest captured by the initiating row.
---@return boolean
function TrackerUtils.ShowQuestOnMap(questId, expectedQuest)
    local quest, capabilities = TrackerMapEligibility.RefreshAndGetCapabilities(questId, expectedQuest)
    if not (capabilities and capabilities.canNavigateQuest) then
        return false
    end
    local spawn, zone = DistanceUtils.GetNearestSpawnForQuest(quest)
    if not spawn then
        return false
    end
    if (not QuestieCompat.OpenWorldMap(ZoneDB:GetUiMapIdByAreaId(zone))) then
        -- Flashing hides all other icons, which must not happen on a map that did not switch.
        return false
    end
    -- FlashFinisher flashes all map icons of a quest, not only its finisher.
    TrackerUtils:FlashFinisher(capabilities.quest)
    return true
end

---@param objective QuestObjective
function TrackerUtils:ShowObjectiveOnMap(objective)
    local _, zoneId = DistanceUtils.GetNearestObjective(objective.spawnList)
    if zoneId then
        if QuestieCompat.OpenWorldMap(ZoneDB:GetUiMapIdByAreaId(zoneId)) then
            TrackerUtils:FlashObjective(objective)
        end
    end
end

---@param objectives QuestObjective[]
---@return AreaId?
local function _GetNearestObjectiveZone(objectives)
    local bestZone, bestDistance
    for _, objective in pairs(objectives) do
        local spawn, zone, _, distance = DistanceUtils.GetNearestObjective(objective.spawnList)
        if spawn and (not bestDistance or distance < bestDistance) then
            bestZone, bestDistance = zone, distance
        end
    end
    return bestZone
end

---Opens the map at the nearest objective and flashes all given objectives together.
---@param objectives QuestObjective[]
function TrackerUtils:ShowQuestObjectivesOnMap(objectives)
    local zoneId = _GetNearestObjectiveZone(objectives)
    if zoneId then
        if QuestieCompat.OpenWorldMap(ZoneDB:GetUiMapIdByAreaId(zoneId)) then
            TrackerUtils:FlashObjectives(objectives)
        end
    end
end

---@param quest Quest The table provided by QuestieDB.GetQuest(questId)
function TrackerUtils:ShowFinisherOnMap(quest)
    local _, zoneId = DistanceUtils.GetNearestFinisherOrStarter(quest.Finisher)
    if zoneId then
        if QuestieCompat.OpenWorldMap(ZoneDB:GetUiMapIdByAreaId(zoneId)) then
            TrackerUtils:FlashFinisher(quest)
        end
    end
end

---Calls the callback for every world map icon, including townsfolk icons, but skips minimap icons.
---@param callback fun(icon: table)
local function _ForEachFlashableIcon(callback)
    for _, framelist in pairs(QuestieMap.questIdFrames) do
        for _, frameName in pairs(framelist) do
            local icon = _G[frameName]
            if icon and (not icon.miniMapIcon) then
                callback(icon)
            end
        end
    end
    for _, townsfolk in pairs(QuestieMap.manualFrames or {}) do
        for _, framelist in pairs(townsfolk) do
            for _, frameName in pairs(framelist) do
                local icon = _G[frameName]
                if icon and (not icon.miniMapIcon) then
                    callback(icon)
                end
            end
        end
    end
end

---Hides townsfolk icons while a flash runs; _StopFlash shows them again.
local function _HideManualIconsForFlash()
    for _, townsfolk in pairs(QuestieMap.manualFrames or {}) do
        for _, framelist in pairs(townsfolk) do
            for _, frameName in pairs(framelist) do
                local icon = _G[frameName]
                if icon and (not icon.miniMapIcon) and icon:IsShown() then
                    icon._hidden_by_flash = true
                    icon:Hide()
                end
            end
        end
    end
end

---Ends a running flash right away, so a new flash starts from the icons' real sizes and visibility.
local function _StopFlash()
    if (not objectiveFlashTicker) then
        return
    end
    objectiveFlashTicker:Cancel()
    objectiveFlashTicker = nil
    for _, frame in pairs(flashingIcons) do
        if frame._size then
            frame:SetWidth(frame._size)
            frame:SetHeight(frame._size)
            frame._size = nil
        end
    end
    flashingIcons = {}
    _ForEachFlashableIcon(function(icon)
        if icon._hidden_by_flash then
            icon._hidden_by_flash = nil
            icon:Show()
        end
    end)
    QuestieWaypoints.SetSolo(nil)
end

---@param objective table The table provided by QuestieDB.GetQuest(questId).Objectives[objective]
function TrackerUtils:FlashObjective(objective)
    TrackerUtils:FlashObjectives({objective})
end

---Flashes the map icons of all given objectives together, hiding every other icon during the flash.
---@param objectives table[] Tables provided by QuestieDB.GetQuest(questId).Objectives
function TrackerUtils:FlashObjectives(objectives)
    local hasSpawned = false
    for _, objective in pairs(objectives) do
        if objective.AlreadySpawned and next(objective.AlreadySpawned) then
            hasSpawned = true
            break
        end
    end
    if hasSpawned then
        _StopFlash()
        _HideManualIconsForFlash()
        local toFlash = {}
        -- ugly code
        for _, framelist in pairs(QuestieMap.questIdFrames) do
            for _, frameName in pairs(framelist) do
                local icon = _G[frameName]
                if not icon.miniMapIcon then
                    -- todo: move into frame.session
                    if icon:IsShown() then
                        icon._hidden_by_flash = true
                        icon:Hide()
                    end
                end
            end
        end


        -- Only the flashed objectives' patrol paths show during the flash.
        local flashedData = {}
        -- A frame shared by two objectives must be resized once per tick, not twice.
        local queued = {}
        for _, objective in pairs(objectives) do
            for _, spawn in pairs(objective.AlreadySpawned or {}) do
                if spawn.mapRefs then
                    for _, frame in pairs(spawn.mapRefs) do
                        if not queued[frame] then
                            queued[frame] = true
                            tinsert(toFlash, frame)
                            if frame._hidden_by_flash then
                                frame:Show()
                            end

                            -- todo: move into frame.session
                            frame._hidden_by_flash = nil
                            frame._size = frame:GetWidth()

                            if frame.data then
                                flashedData[frame.data] = true
                            end
                        end
                    end
                end
            end
        end
        QuestieWaypoints.SetSolo(flashedData)
        local flashW = 1
        local flashB = true
        local flashDone = 0
        flashingIcons = toFlash
        local ticker
        ticker = C_Timer.NewTicker(FLASH_STEP_SECONDS, function()
            for _, frame in pairs(toFlash) do
                frame:SetWidth(frame._size + flashW)
                frame:SetHeight(frame._size + flashW)
            end
            if flashB then
                if flashW < 10 then
                    flashW = flashW + (16 - flashW) / 2 + 0.06
                    if flashW >= 9.5 then
                        flashB = false
                    end
                end
            else
                if flashW > 0 then
                    flashW = flashW - 2
                    --flashW = (flashW + (-flashW) / 3) - 0.06
                    if flashW < 1 then
                        --flashW = 0
                        flashB = true
                        -- ugly code
                        if flashDone > 0 then
                            C_Timer.After(0.1, function()
                                if objectiveFlashTicker ~= ticker then
                                    return
                                end
                                ticker:Cancel()
                                for _, frame in pairs(toFlash) do
                                    frame:SetWidth(frame._size)
                                    frame:SetHeight(frame._size)
                                    frame._size = nil
                                end
                            end)
                            C_Timer.After(0.5, function()
                                if objectiveFlashTicker == ticker then
                                    _StopFlash()
                                end
                            end)
                        end
                        flashDone = flashDone + 1
                    end
                end
            end
        end)
        objectiveFlashTicker = ticker
    end
end

---@param quest table The table provided by QuestieDB.GetQuest(questId)
function TrackerUtils:FlashFinisher(quest)
    _StopFlash()
    _HideManualIconsForFlash()
    local toFlash = {}
    -- Only the flashed quest's patrol paths show during the flash.
    local flashedData = {}
    -- ugly code
    for questId, framelist in pairs(QuestieMap.questIdFrames) do
        if questId ~= quest.Id then
            for _, frameName in pairs(framelist) do
                local icon = _G[frameName]
                if not icon.miniMapIcon then
                    -- todo: move into frame.session
                    if icon:IsShown() then
                        icon._hidden_by_flash = true
                        icon:Hide()
                    end
                end
            end
        else
            for _, frameName in pairs(framelist) do
                local icon = _G[frameName]
                if not icon.miniMapIcon then
                    icon._size = icon:GetWidth()
                    tinsert(toFlash, icon)
                    if icon.data then
                        flashedData[icon.data] = true
                    end
                end
            end
        end
    end
    QuestieWaypoints.SetSolo(flashedData)

    local flashW = 1
    local flashB = true
    local flashDone = 0
    flashingIcons = toFlash
    local ticker
    ticker = C_Timer.NewTicker(FLASH_STEP_SECONDS, function()
        for _, frame in pairs(toFlash) do
            frame:SetWidth(frame._size + flashW)
            frame:SetHeight(frame._size + flashW)
        end
        if flashB then
            if flashW < 10 then
                flashW = flashW + (16 - flashW) / 2 + 0.06
                if flashW >= 9.5 then
                    flashB = false
                end
            end
        else
            if flashW > 0 then
                flashW = flashW - 2
                --flashW = (flashW + (-flashW) / 3) - 0.06
                if flashW < 1 then
                    --flashW = 0
                    flashB = true
                    -- ugly code
                    if flashDone > 0 then
                        C_Timer.After(0.1, function()
                            if objectiveFlashTicker ~= ticker then
                                return
                            end
                            ticker:Cancel()
                            for _, frame in pairs(toFlash) do
                                frame:SetWidth(frame._size)
                                frame:SetHeight(frame._size)
                                frame._size = nil
                            end
                        end)
                        C_Timer.After(0.5, function()
                            if objectiveFlashTicker == ticker then
                                _StopFlash()
                            end
                        end)
                    end
                    flashDone = flashDone + 1
                end
            end
        end
    end)
    objectiveFlashTicker = ticker
end

---@param itemId number
---@return boolean
function TrackerUtils:IsQuestItemUsable(itemId)
    if itemId and (GetItemSpell(itemId) or IsEquippableItem(itemId)) then
        return true
    end

    return false
end

---@param quest Quest
---@return string|nil completionText Quest Completion text string or nil
function TrackerUtils:GetCompletionText(quest)
    local completionText
    if GetQuestLogCompletionText then
        local questIndex = QuestieCompat.GetQuestLogIndexByID(quest.Id)
        completionText = GetQuestLogCompletionText(questIndex)
    end

    if completionText then
        return completionText
    elseif quest.Description and next(quest.Description) then
        local descr = quest.Description[1]
        return descr
    end
end

---@param zoneId number Zone ID number
---@return string @Zone Name (Localized) or l10n("Unknown Zone")
local function GetZoneNameByIDFallback(zoneId)
    if zoneCache[zoneId] then
        return zoneCache[zoneId]
    end

    if zoneId <= 0 or type(zoneId) ~= "number" then
        return l10n("Unknown Zone")
    end

    for _, zone in pairs(l10n.zoneLookup) do
        if zone[zoneId] then
            zoneCache[zoneId] = zone[zoneId]
            return zoneCache[zoneId]
        end
    end

    Questie.Debug(Questie.DEBUG_CRITICAL, "[GetZoneNameByIDFallback]: Unable to find a zone name for zoneId", zoneId)

    return l10n("Unknown Zone")
end

---@param zoneId number Zone ID number
---@return string @Zone Name (Localized)
function TrackerUtils:GetZoneNameByID(zoneId)
    if zoneCache[zoneId] then
        return zoneCache[zoneId]
    end

    if C_Map.GetAreaInfo(zoneId) then
        zoneCache[zoneId] = C_Map.GetAreaInfo(zoneId)
    elseif ZoneDB:GetLocalizedDungeonName(zoneId) then
        zoneCache[zoneId] = ZoneDB:GetLocalizedDungeonName(zoneId)
    else
        zoneCache[zoneId] = GetZoneNameByIDFallback(zoneId)
    end

    return zoneCache[zoneId]
end

---@param catId number Catagory ID number
---@return string CatagoryName Catagory Name (Localized) or "Unknown Category"
function TrackerUtils:GetCategoryNameByID(catId)
    if zoneCache[catId] then
        return zoneCache[catId]
    end

    if type(catId) == "number" and catId < 0 and type(l10n.questCategoryLookup[catId]) == "string" then
        zoneCache[catId] = l10n(l10n.questCategoryLookup[catId])
        return zoneCache[catId]
    end

    return "Unknown Category"
end

---Clears Blizzard super tracking only when it points at the quest Questie focused, so other super tracking stays.
---@param questId QuestId
local function _ClearSuperTrackedQuest(questId)
    if QuestieCompat.GetSuperTrackedQuestID() == questId then
        QuestieCompat.ClearSuperTrackedQuest()
    end
end

function TrackerUtils:UnFocus(keepNavigation)
    TrackerUtils.questToReveal = nil
    -- reset HideIcons to match savedvariable state
    if (not Questie.db.char.TrackerFocus) then
        return
    end
    for questId in ActiveQuests.Iterate() do
        local quest = QuestieDB.GetQuest(questId)

        if quest then
            quest.FadeIcons = nil
            if next(quest.Objectives) then
                if Questie.db.char.TrackerHiddenQuests[quest.Id] then
                    quest.HideIcons = true
                    quest.FadeIcons = nil
                else
                    quest.HideIcons = nil
                    quest.FadeIcons = nil
                end
            end
        end
    end

    -- Clear the focus first: the super tracking change may notify TrackerSuperTrack right away.
    local focus = Questie.db.char.TrackerFocus
    Questie.db.char.TrackerFocus = nil
    local localOnly = Questie.db.char.trackerLocalSelection == focus
    Questie.db.char.trackerLocalSelection = nil
    if not localOnly and not keepNavigation then _ClearSuperTrackedQuest(focus) end
end

---@param questId number Quest ID number
---@param expectedQuest Quest? Original quest captured by a menu.
---@return boolean
function TrackerUtils.WatchTurnIns(ids, mode)
    local need = (#ids > 1 or Questie.db.profile.betaDistance) and mode ~= "byProximity" and mode ~= "byProximityReversed"
        and mode ~= "byZonePlayerProximity" and mode ~= "byZonePlayerProximityReversed"
    if not need then
        if TrackerUtils.turnInTimer then TrackerUtils.turnInTimer:Cancel() TrackerUtils.turnInTimer = nil end
        return
    end
    if TrackerUtils.turnInTimer then return end
    local prevX, prevY, prevMap
    TrackerUtils.turnInTimer = C_Timer.NewTicker(5, function()
        if not Questie.db.profile.trackerEnabled or InCombatLockdown() then return end
        local pos, map = QuestieCoords.GetPlayerMapPosition()
        if not pos or not pos.x then return end
        if prevMap ~= map or not prevX or math.abs(prevX-pos.x)+math.abs(prevY-pos.y) > 0.001 then
            prevX, prevY, prevMap = pos.x, pos.y, map
            QuestieTracker:Update()
        end
    end)
end

function TrackerUtils.SortTurnIns(ids, details)
    local distances, rank = {}, {}
    for i, id in ipairs(ids) do
        local q = details[id].quest
        local d
        if q.Finisher then
            d = select(4, DistanceUtils.GetNearestSpawnForQuest(q))
        end
        rank[id], distances[id] = i, d or math.huge
    end
    table.sort(ids, function(a, b)
        if distances[a] == distances[b] then return rank[a] < rank[b] end
        return distances[a] < distances[b]
    end)
end

-- Polestar 0.5.1 exposes fractional map coordinates through Nav.API.
-- Only explicit route requests may replace a guide target.
local function PolestarAPI()
    local p = _G.Polestar
    local api = p and p.Nav and p.Nav.API
    if not api or api.version ~= 1 or type(api.Navigate) ~= "function" then return end
    -- Hidden guides may still keep the navigation arrow visible.
    local hidden = p.ArrowHidden or p.Hidden
    if hidden then
        local ok, off = pcall(hidden)
        if not ok or off then return end
    end
    return api
end

-- Follow the guide as a display-only selection. It must never start another
-- journey, change the character's focus or add an automatic pin.
local following, listening, refreshPending
local function ReadGuideQuest()
    local api = PolestarAPI()
    if not api or not api.Target or not Questie.db.profile.trackerPolestarHighlight then return end
    local point = api.Target()
    local id = point and point.quest
    if type(id) == "number" and id > 0 and C_QuestLog.IsOnQuest(id) then return id end
end

function TrackerUtils.RefreshPolestarQuest()
    local ok, id = pcall(ReadGuideQuest)
    if not ok then id = nil end
    if TrackerUtils.polestarQuestID == id then return end
    TrackerUtils.polestarQuestID = id
    if refreshPending then return end
    refreshPending = true
    local queued = QuestieCombatQueue:Queue(function()
        refreshPending = nil
        if TrackerUtils.refreshGuideMap then TrackerUtils.refreshGuideMap() end
        if TrackerUtils.refreshGuideLog then TrackerUtils.refreshGuideLog() end
        if QuestieTracker.started and Questie.db.profile.trackerEnabled then QuestieTracker:Update() end
    end)
    if queued == false then refreshPending = nil end
end

function TrackerUtils.WatchPolestar()
    if not (Questie.db and Questie.db.profile) then return end
    local p = _G.Polestar
    if p and p.On and listening ~= p then
        listening = p
        pcall(p.On, "POLESTAR_HIDDEN", TrackerUtils.WatchPolestar)
        pcall(p.On, "MODE_CHANGED", TrackerUtils.WatchPolestar)
    end
    local api = Questie.db.profile.trackerPolestarHighlight and PolestarAPI() or nil
    if following and following ~= api then
        pcall(following.Unfollow, "DevsQuestTracker")
        following = nil
    end
    if api and not following and api.Target and api.Follow and api.Unfollow then
        -- No pin/shows flags: Polestar keeps its own arrow and waypoints.
        local ok, accepted = pcall(api.Follow, "DevsQuestTracker", TrackerUtils.RefreshPolestarQuest)
        if ok and accepted then following = api end
    end
    TrackerUtils.RefreshPolestarQuest()
end

local function PolestarGuiding()
    local api = PolestarAPI()
    if not api or not api.Active then return false end
    local ok, active = pcall(api.Active)
    return ok and active == true
end

function TrackerUtils.PolestarNavigation()
    local api = PolestarAPI()
    if not api then return end
    local path = _G.ShortestPathForever and _G.ShortestPathForever.API
    if Questie.db.profile.trackerPolestarNavigation ~= false or not (path and path.Navigate) then return api end
end

function TrackerUtils.TryPolestarRoute(mapID, x, y, title)
    local api = TrackerUtils.PolestarNavigation()
    if not api or not (type(mapID) == "number" and mapID > 0 and type(x) == "number" and x >= 0 and x <= 1
        and type(y) == "number" and y >= 0 and y <= 1) then return false end
    local ok, routed = pcall(api.Navigate, "DevsQuestTracker", mapID, x, y, title)
    if not ok or routed ~= true then return false end
    -- SPF checks ownership before cancelling. Never clear a player's route
    -- or a journey Polestar itself handed off.
    local path = _G.ShortestPathForever and _G.ShortestPathForever.API
    if path and path.Cancel and path.CurrentStop then
        local read, stop = pcall(path.CurrentStop, "DevsQuestTracker")
        if read and stop then pcall(path.Cancel, "DevsQuestTracker") end
    end
    return true
end

local guideSource, refreshQueued
local function RefreshGuide()
    if refreshQueued or not Questie.db.profile.trackerPolestarTurnIns or not Questie.db.profile.trackerEnabled then return end
    refreshQueued = true
    C_Timer.After(0.2, function()
        QuestieCombatQueue:Queue(function()
            refreshQueued = false
            if Questie.db.profile.trackerEnabled then QuestieTracker:Update() end
        end)
    end)
end

local function GuideCaption(p, id)
    if guideSource ~= p and p.On then
        guideSource = p
        for _, event in ipairs({"GUIDE_CHANGED", "STEP_CHANGED", "STEP_UPDATED", "GUIDE_COMPLETED", "GUIDES_REGISTERED",
            "PACKS_CHANGED", "ROUTE_CHOSEN", "TABS_CHANGED", "STEP_SKIPPED", "POLESTAR_HIDDEN", "MODE_CHANGED"}) do
            p.On(event, RefreshGuide)
        end
    end
    if (p.Hidden and p.Hidden()) or (p.LiteMode and p.LiteMode()) or not p.Engine.GetGuide() then return end
    if p.Compat and p.Compat.IsQuestReadyForTurnIn and not p.Compat.IsQuestReadyForTurnIn(id) then return end
    local plan = p.RoutePlan.GetTurnIn(id)
    if not plan or plan.status == "noGuide" then return end
    local description = p.RoutePlan.Describe(plan)
    if type(description) ~= "string" or description == "" then return end
    local warning = plan.pickupOnly or plan.status == "missed" or plan.status == "skipped"
        or plan.status == "passed" or plan.status == "unplanned"
    return "\n" .. (warning and "|cffffbb55" or "|cffb4bdcf") .. "Polestar: " .. description .. "|r"
end

function TrackerUtils.PolestarCaption(id)
    local p = _G.Polestar
    if not (p and p.Engine and p.RoutePlan and Questie.db.profile.trackerPolestarTurnIns) then return "" end
    local ok, caption = pcall(GuideCaption, p, id)
    return ok and caption or ""
end

local function NavigateQuest(api, quest, manual)
    local mapID, x, y
    if TrackerMapEligibility.GetCapabilities(quest).canNavigateQuest then
        local location, area = DistanceUtils.GetNearestSpawnForQuest(quest)
        mapID = area and ZoneDB:GetUiMapIdByAreaId(area)
        if location and type(location[1]) == "number" and type(location[2]) == "number" then
            x, y = location[1] / 100, location[2] / 100
        end
    end
    if (not mapID or not x) and C_QuestLog and C_QuestLog.GetNextWaypoint then
        mapID, x, y = C_QuestLog.GetNextWaypoint(quest.Id)
    end
    if type(mapID) == "number" and mapID > 0 and type(x) == "number" and type(y) == "number"
        and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
        if manual and TrackerUtils.TryPolestarRoute(mapID, x, y, quest.name) then return end
        if api and api.Navigate then pcall(api.Navigate, "DevsQuestTracker", mapID, x, y, quest.name) end
    end
end

function TrackerUtils.RouteSelectedQuest(id)
    local api = _G.ShortestPathForever and _G.ShortestPathForever.API
    if Questie.db.char.TrackerFocus ~= id or not ((api and api.Navigate) or TrackerUtils.PolestarNavigation()) then return end
    local quest = TrackerData.RefreshQuest(id)
    if quest then NavigateQuest(api, quest, true) end
end

function TrackerUtils.AcceptAndReveal(id)
    local char = Questie.db.char
    local current = QuestieCompat.GetSuperTrackedQuestID()
    local free = not char.TrackerFocus and (not current or current == 0 or current == id)
    TrackerUtils.acceptedGroups = TrackerUtils.acceptedGroups or {}
    TrackerUtils.openLogGroups = TrackerUtils.openLogGroups or {}
    TrackerUtils.acceptedGroups[id], TrackerUtils.openLogGroups[id] = true, true
    char.collapsedQuests[id] = nil
    if char.betaSnooze then char.betaSnooze[id] = nil end
    local function apply()
        if not C_QuestLog.IsOnQuest(id) then
            TrackerUtils.acceptedGroups[id], TrackerUtils.openLogGroups[id] = nil, nil
            return
        end
        local quest = TrackerData.RefreshQuest(id)
        if quest and quest.zoneName and TrackerUtils.UsesQuestZoneGrouping() then
            TrackerUtils.SetQuestZoneCollapsed(quest.zoneName, false)
        end
        local tracked = QuestieCompat.GetSuperTrackedQuestID()
        -- Even before Polestar picks its next target, native super-tracking
        -- can start a parallel Shortest Path journey.
        if free and not TrackerUtils.PolestarNavigation() and not PolestarGuiding() and not char.TrackerFocus and (not tracked or tracked == 0 or tracked == id) then
            if TrackerUtils:FocusQuest(id) then
                QuestieQuest.ToggleQuestNotes(false)
            else
                -- A native quest can be focused even when the database has no location.
                char.TrackerFocus = id
                if tracked ~= id then QuestieCompat.SetSuperTrackedQuestID(id) end
            end
            local api = _G.ShortestPathForever and _G.ShortestPathForever.API
            if quest and api and api.Navigate and (not api.Active or not api.Active())
                and QuestieCompat.GetSuperTrackedQuestID() == id then
                NavigateQuest(api, quest)
            end
        end
        QuestieTracker:Update()
    end
    C_Timer.After(0, function() QuestieCombatQueue:Queue(apply) end)
end

-- Tracker extras are opt-in and never change the default title layout.
function TrackerUtils.BetaSuffix(quest)
    local p = Questie.db.profile
    local extra = ""
    if p.betaDifficulty and C_QuestLog.GetQuestTagInfo then
        local tag = C_QuestLog.GetQuestTagInfo(quest.Id)
        if tag and tag.tagName then extra = " |cffffbf65[" .. tag.tagName .. "]|r" end
    end
    if not p.betaDistance then return extra end
    local pt, area, _, yards = DistanceUtils.GetNearestSpawnForQuest(quest)
    if not pt or not area or not yards or yards >= 500000 then return extra end
    local mapID = ZoneDB:GetUiMapIdByAreaId(area)
    local px, py, instance = HBD:GetPlayerWorldPosition()
    if not px or not mapID then return extra end
    local tx, ty, other = HBD:GetWorldCoordinatesFromZone(pt[1]/100, pt[2]/100, mapID)
    if not tx or instance ~= other then return extra end
    -- HereBeDragons returns west-positive X and north-positive Y. Count from north toward west.
    local angle = math.atan2(tx-px,ty-py)
    local direction = ({"N","NW","W","SW","S","SE","E","NE"})[1 + math.floor(angle*4/math.pi+0.5)%8]
    return extra .. (" |cffccb888%d yd %s|r"):format(math.floor(yards+0.5), direction)
end

---@type QuestieCorrections
local chainCorrections = QuestieLoader:ImportModule("QuestieCorrections")

-- Walk the recorded links only. An OR branch must never read like a sequence.
function TrackerUtils.ChainRows(id)
    local rows, seen = {}, {}
    local query = QuestieDB.QueryQuestSingle
    local hidden = chainCorrections.hiddenQuests or {}
    local function add(n, label, current)
        if type(n) ~= "number" or n <= 0 or seen[n] or (not current and hidden[n]) then return false end
        seen[n] = true
        local name = query(n, "name")
        if not name and C_QuestLog and C_QuestLog.GetTitleForQuestID then name = C_QuestLog.GetTitleForQuestID(n) end
        rows[#rows+1] = {id=n, label=label, name=name or ("Quest "..n), current=current}
        return true
    end
    local function previous(key, label)
        local ids = query(id, key)
        if type(ids) ~= "table" then return end
        for _, n in ipairs(ids) do
            if type(n) == "number" and math.abs(n) ~= id then add(math.abs(n), label) end
        end
    end
    previous("preQuestSingle", "Requires any")
    previous("preQuestGroup", "Requires all")
    add(id, "Selected", true)
    for i=1,64 do
        local n = query(id, "nextQuestInChain")
        local breadcrumb = not n or n == 0
        if breadcrumb then n = query(id, "breadcrumbForQuestId") end
        if not add(n, breadcrumb and "Leads to" or ("Next "..i)) then break end
        id = n
    end
    return rows
end

local chainFrame
local function _ChainWindow()
    local f = CreateFrame("Frame", "DevsTrackerQuestChain", UIParent, "BackdropTemplate")
    f:SetSize(454, 356)
    f:SetPoint("CENTER")
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8", edgeFile="Interface\\Tooltips\\UI-Tooltip-Border", edgeSize=13})
    f:SetBackdropColor(0.035, 0.041, 0.052, 0.98)
    f:SetBackdropBorderColor(0.82, 0.64, 0.32, 1)
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -3, -3)
    close:SetScript("OnClick", function() f:Hide() end)
    table.insert(UISpecialFrames, f:GetName())
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 18, -16)
    title:SetText("Quest chain")
    local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 16, -49)
    scroll:SetPoint("BOTTOMRIGHT", -36, 49)
    local list = CreateFrame("Frame", nil, scroll)
    list:SetSize(400, 1)
    scroll:SetScrollChild(list)
    local back = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    back:SetSize(70, 24)
    back:SetText("Back")
    back:SetPoint("BOTTOMLEFT", 15, 13)
    local tip = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    tip:SetPoint("LEFT", back, "RIGHT", 9, 0)
    local buttons, history = {}, {}
    local function show(id)
        local rows, y, current = TrackerUtils.ChainRows(id), 0, 0
        for i, info in ipairs(rows) do
            local b = buttons[i]
            if not b then
                b = CreateFrame("Button", nil, list)
                buttons[i] = b
                b:SetWidth(400)
                b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
                b.fill = b:CreateTexture(nil, "BACKGROUND")
                b.fill:SetAllPoints()
                b.label = b:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
                b.label:SetPoint("LEFT", 8, 0)
                b.text = b:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
                b.text:SetPoint("LEFT", 102, 0)
                b.text:SetWidth(290)
                b.text:SetJustifyH("LEFT")
                b:SetScript("OnClick", function(self)
                    if self.id ~= f.id then
                        history[#history+1] = f.id
                        show(self.id)
                    end
                end)
            end
            b.id = info.id
            b.label:SetText(info.label)
            local done = Questie.db.char.complete and Questie.db.char.complete[info.id]
            local active = TrackerData.ContainsQuest(info.id)
            local status = done and "  |cff74d995Done|r" or active and "  |cff87cefaIn log|r" or ""
            b.text:SetText(info.name .. status)
            b.fill:SetColorTexture(0.98, 0.71, 0.18, info.current and 0.23 or i%2 == 0 and 0.045 or 0)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", 0, -y)
            if info.current then current = y end
            local h = math.max(36, b.text:GetStringHeight()+16)
            b:SetHeight(h)
            b:Show()
            y = y + h
        end
        for i=#rows+1,#buttons do buttons[i]:Hide() end
        f.id = id
        list:SetHeight(math.max(1,y))
        back:SetEnabled(#history > 0)
        tip:SetText(#rows == 1 and "No linked quests recorded for this quest." or "Click a linked quest to see its prerequisites and next steps.")
        f:Show()
        scroll:SetVerticalScroll(math.max(0,math.min(current-72,y-scroll:GetHeight())))
    end
    back:SetScript("OnClick", function() if #history > 0 then show(table.remove(history)) end end)
    function f:Open(id)
        wipe(history)
        show(id)
    end
    return f
end

function TrackerUtils.ShowChain(id)
    if type(id) ~= "number" or id <= 0 then return end
    chainFrame = chainFrame or _ChainWindow()
    chainFrame:Open(id)
end

function TrackerUtils.Snooze(q)
    local char = Questie.db.char
    char.betaSnooze = char.betaSnooze or {}
    char.betaSnooze[q.Id] = {zone=q.zoneName, since=GetRealZoneText()}
    if char.TrackerFocus == q.Id then
        TrackerUtils:UnFocus()
        QuestieQuest.ToggleQuestNotes(true)
    end
    QuestieTracker:Update()
    Questie:Print("Quest snoozed. Type /devswake to restore all snoozed quests.")
end

if Questie and Questie.IsForever and SlashCmdList then
    SLASH_DEVSWAKE1 = "/devswake"
    SlashCmdList.DEVSWAKE = function()
        Questie.db.char.betaSnooze = nil
        QuestieCombatQueue:Queue(function() QuestieTracker:Update() end)
    end
    local zones = CreateFrame("Frame")
    zones:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    zones:SetScript("OnEvent", function()
        local list = Questie.db and Questie.db.char and Questie.db.char.betaSnooze
        if not list then return end
        local name, changed = GetRealZoneText(), false
        for id, entry in pairs(list) do
            if entry.zone == name and entry.since ~= name then
                list[id], changed = nil, true
            else
                entry.since = name
            end
        end
        if changed then QuestieCombatQueue:Queue(function() QuestieTracker:Update() end) end
    end)
end

function TrackerUtils:FocusQuest(questId, expectedQuest, localOnly)
    local snapshot, capabilities = TrackerMapEligibility.RefreshAndGetCapabilities(questId, expectedQuest)
    -- Local selection also works for native quests with no known spawn.
    if not (capabilities and capabilities.canFocusQuest) and not (localOnly and snapshot) then
        return false
    end

    if Questie.db.char.TrackerFocus ~= questId then
        if Questie.db.char.TrackerFocus then
            TrackerUtils:UnFocus(localOnly)
        end
        TrackerUtils.questToReveal = questId
    end

    Questie.db.char.TrackerFocus = questId
    Questie.db.char.trackerLocalSelection = localOnly and questId or nil
    if not localOnly and QuestieCompat.GetSuperTrackedQuestID() ~= questId then
        QuestieCompat.SetSuperTrackedQuestID(questId)
    end
    for questLogQuestId in ActiveQuests.Iterate() do
        local quest = QuestieDB.GetQuest(questLogQuestId)
        if quest then
            if questLogQuestId == questId then
                quest.HideIcons = nil
                quest.FadeIcons = nil
            else
                quest.FadeIcons = true
            end
        end
    end
    return true
end

---@return table|nil position Returns Players current X/Y coordinates or nil if a Players postion can't be determined
local function _GetWorldPlayerPosition()
    -- Turns coords into 'world' coords so it can be compared with any coords in another zone
    local mapPosition, mapID = QuestieCoords.GetPlayerMapPosition()
    if (not mapPosition) or (not mapPosition.x) then
        return nil
    end

    local worldPosition = select(2, C_Map.GetWorldPosFromMapPos(mapID, mapPosition))
    local position = {
        x = worldPosition.x,
        y = worldPosition.y
    }

    return position
end

---@param uiMapId number Continent ID number
---@return string Continent Returns Continent Name or "UNKNOW"
local function _GetContinent(uiMapId)
    if (not uiMapId) then
        return "UNKNOWN"
    end

    local useUiMapId = uiMapId
    local mapInfo = C_Map.GetMapInfo(useUiMapId)
    while mapInfo and mapInfo.mapType ~= 2 and mapInfo.parentMapID ~= useUiMapId do
        useUiMapId = mapInfo.parentMapID
        mapInfo = C_Map.GetMapInfo(useUiMapId)
    end

    if mapInfo ~= nil then
        return mapInfo.name
    else
        return "UNKNOWN"
    end
end

function TrackerUtils.UsesQuestZoneGrouping()
    local sort = Questie.db.profile.trackerSortObjectives
    return sort == "byZone" or sort == "byZonePlayerProximity" or sort == "byZonePlayerProximityReversed"
end

local trackedPlayerZone
local openZoneNames
local zoneOverrides = {}
local zoneProfile

---Refreshes temporary zone folds when the player enters a new zone.
function TrackerUtils.RefreshAutoQuestZone()
    local profile = Questie.db.profile
    if not (profile.trackerAutoOpenCurrentZone and TrackerUtils.UsesQuestZoneGrouping()) then
        local wasActive = trackedPlayerZone ~= nil
        trackedPlayerZone, openZoneNames, zoneProfile = nil, nil, nil
        return wasActive
    end

    local realZoneName = GetRealZoneText()
    local mapId = C_Map.GetBestMapForUnit("player")
    local mapInfo = mapId and C_Map.GetMapInfo(mapId)
    local mapZoneName = mapInfo and mapInfo.mapType > Enum.UIMapType.Continent and mapInfo.name
    local zone = realZoneName and realZoneName ~= "" and realZoneName or mapZoneName or nil
    if zone ~= trackedPlayerZone or profile ~= zoneProfile then
        zoneOverrides = {}
        trackedPlayerZone, zoneProfile = zone, profile
        openZoneNames = zone and {[zone] = true} or nil
        if openZoneNames and mapZoneName and mapZoneName ~= "" then
            openZoneNames[mapZoneName] = true
        end
        return true
    end
    return false
end

function TrackerUtils.IsQuestZoneCollapsed(zoneName)
    local char = Questie.db.char
    if char.trackerManuallyOpenedZones and char.trackerManuallyOpenedZones[zoneName] then
        return false
    end
    if openZoneNames then
        local override = zoneOverrides[zoneName]
        if override ~= nil then
            return override
        end
        return not openZoneNames[zoneName]
    end
    return Questie.db.char.collapsedZones[zoneName] == true
end

function TrackerUtils.SetQuestZoneCollapsed(zoneName, collapsed, manual)
    local char = Questie.db.char
    if manual then
        char.trackerManuallyOpenedZones = char.trackerManuallyOpenedZones or {}
        char.trackerManuallyOpenedZones[zoneName] = not collapsed or nil
        char.collapsedZones[zoneName] = collapsed or nil
    end
    if openZoneNames then
        zoneOverrides[zoneName] = collapsed
    elseif not manual then
        char.collapsedZones[zoneName] = collapsed or nil
    end
end

---@param zoneOrSort ZoneOrSort
---@param questId QuestId
---@return string zoneName Returns the zone name for a quest based on the quests zoneOrSort value and the current tracker sorting method. If the quest has no explicit zone or category, it will return "Unknown Zone".
--- If the sorting method is not byZone, it will return a custom zone name based on the sorting type.
local function _GetZoneName(zoneOrSort, questId, nativeHeader)
    local zoneName
    local sortObj = Questie.db.profile.trackerSortObjectives
    if TrackerUtils.UsesQuestZoneGrouping() then
        if nativeHeader then
            return nativeHeader
        elseif not zoneOrSort then
            return l10n("Unknown Zone")
        elseif zoneOrSort > 0 then
            -- Valid ZoneID
            zoneName = TrackerUtils:GetZoneNameByID(zoneOrSort)
        elseif (zoneOrSort) < 0 then
            -- Valid CategoryID
            zoneName = TrackerUtils:GetCategoryNameByID(zoneOrSort)
        else
            -- The quest has no explicit zone or category. Fallback to "Unknown Zone"
            zoneName = l10n("Unknown Zone")
            Questie.Debug(Questie.DEBUG_CRITICAL, "[TrackerUtils:_GetZoneName] zoneOrSort", zoneOrSort, "of quest", questId, "is not in the Database!")
        end
    else
        -- Let's create custom Zones based on Sorting type.
        if sortObj == "byComplete" then
            zoneName = l10n("Quests (By %% Complete)")
        elseif sortObj == "byCompleteReversed" then
            zoneName = l10n("Quests (By %% Complete Reversed)")
        elseif sortObj == "byLevel" then
            zoneName = l10n("Quests (By Level)")
        elseif sortObj == "byLevelReversed" then
            zoneName = l10n("Quests (By Level Reversed)")
        elseif sortObj == "byLatest" then
            zoneName = l10n("Quests (By Latest)")
        elseif sortObj == "byLatestReversed" then
            zoneName = l10n("Quests (By Latest Reversed)")
        elseif sortObj == "byProximity" then
            zoneName = l10n("Quests (By Proximity)")
        elseif sortObj == "byProximityReversed" then
            zoneName = l10n("Quests (By Proximity Reversed)")
        end
    end
    return zoneName or l10n("Unknown Zone")
end

---Returns the tracker group a quest is listed under; `collapsedZones` is keyed by this name.
---@param quest TrackerQuest
---@return string groupName The zone or category when sorting by zone, otherwise the sort mode's single group.
function TrackerUtils.GetQuestGroupName(quest)
    return _GetZoneName(quest.zoneOrSort, quest.Id, quest.zoneName)
end

---@return table sortedQuestIds Table with sorted Quest ID's by Sort Type
---@return table questDetails Display records, completion fractions and grouping labels.
---@return QuestId[] pinnedQuestIds Pinned quests in the selected sort order.
---@return QuestId[] completedQuestIds Ready-to-turn-in quests in the selected sort order.
function TrackerUtils:GetSortedQuestIds()
    TrackerUtils.RefreshAutoQuestZone()
    ---@type QuestId[]
    local sortedQuestIds = {}
    ---@type table<QuestId, QuestSortDetails>
    local questDetails = {}
    local sortObj = Questie.db.profile.trackerSortObjectives
    local acceptOrder = (sortObj == "byLatest" or sortObj == "byLatestReversed") and QuestAcceptOrder.Get()

    -- Update quest objectives
    for questId, quest in pairs(TrackerData.GetQuests()) do
        if quest then
            tinsert(sortedQuestIds, questId)

            local completionState = quest:IsComplete()
            local percent = 0
            if completionState == 1 or quest.isComplete then
                percent = 1
            elseif #quest.Objectives > 0 then
                for _, objective in ipairs(quest.Objectives) do
                    if objective.Completed then
                        percent = percent + 1
                    elseif objective.Needed and objective.Needed > 0 and objective.Collected then
                        percent = percent + math.min(1, math.max(0, objective.Collected / objective.Needed))
                    end
                end
                percent = percent / #quest.Objectives
            end

            questDetails[questId] = {
                quest = quest,
                zoneName = TrackerUtils.GetQuestGroupName(quest),
                questCompletePercent = percent,
                readyToTurnIn = completionState == 1 or (completionState ~= -1 and quest.isComplete == true),
                acceptOrder = acceptOrder and acceptOrder[questId] or 0,
            }
        end
    end

    -- Quests and objectives sort
    if sortObj == "byZone" then
        Sorter.byZone(sortedQuestIds, questDetails)
    elseif sortObj == "byComplete" then
        Sorter.byComplete(sortedQuestIds, questDetails)
    elseif sortObj == "byCompleteReversed" then
        Sorter.byCompleteReverse(sortedQuestIds, questDetails)
    elseif sortObj == "byLevel" then
        Sorter.byLevel(sortedQuestIds, questDetails)
    elseif sortObj == "byLevelReversed" then
        Sorter.byLevelReverse(sortedQuestIds, questDetails)
    elseif sortObj == "byLatest" then
        Sorter.byLatest(sortedQuestIds, questDetails)
    elseif sortObj == "byLatestReversed" then
        Sorter.byLatestReverse(sortedQuestIds, questDetails)
    elseif sortObj == "byZonePlayerProximity" or sortObj == "byZonePlayerProximityReversed" then
        local toSort = {}
        local zoneDistances = {}
        local continent = _GetContinent(C_Map.GetBestMapForUnit("player"))

        for _, questId in pairs(sortedQuestIds) do
            local sortData = {}
            sortData.questId = questId
            sortData.q = questDetails[questId].quest

            local _, zone, _, distance = DistanceUtils.GetNearestSpawnForQuest(sortData.q)
            sortData.zone = zone
            sortData.distance = distance
            sortData.continent = _GetContinent(ZoneDB:GetUiMapIdByAreaId(zone))
            toSort[questId] = sortData

            -- Rank each group by its nearest visible, tracked quest location.
            -- DistanceUtils uses unfinished objectives, or the finisher for completed quests.
            TrackerQuestTimers:UpdateAndGetRemainingTime(sortData.q)
            local complete = sortData.q:IsComplete()
            local showQuest = QuestieTracker.IsTrackedByQuestie(questId)
                and ((complete ~= 1 and not sortData.q.isComplete)
                    or Questie.db.profile.trackerShowCompleteQuests or sortData.q.trackTimedQuest)
            local zoneName = questDetails[questId].zoneName
            if showQuest and zone and distance then
                zoneDistances[zoneName] = math.min(zoneDistances[zoneName] or math.huge, distance)
            end
        end

        local function _CompareZones(zoneA, zoneB)
            local distanceA = zoneDistances[zoneA]
            local distanceB = zoneDistances[zoneB]
            if distanceA == distanceB then
                return zoneA < zoneB
            end
            -- Groups without a known location follow groups with coordinates in either direction.
            if not distanceA then
                return false
            elseif not distanceB then
                return true
            end
            if sortObj == "byZonePlayerProximityReversed" then
                return distanceA > distanceB
            end
            return distanceA < distanceB
        end

        local sorter = function(a, b)
            local qAZone = questDetails[a].zoneName
            local qBZone = questDetails[b].zoneName

            -- Within the same tracker group, sort quests by proximity.
            if qAZone == qBZone then
                a = toSort[a]
                b = toSort[b]
                if ((continent == a.continent) and (continent == b.continent)) or ((continent ~= a.continent) and (continent ~= b.continent)) then
                    if a.distance == b.distance then
                        -- Same distance then sort by Level
                        return a.q and b.q and a.q.level < b.q.level
                    end

                    if not a.distance and b.distance then
                        return false
                    elseif a.distance and not b.distance then
                        return true
                    end

                    return a.distance < b.distance
                elseif (continent == a.continent) and (continent ~= b.continent) then
                    return true
                elseif (continent ~= a.continent) and (continent == b.continent) then
                    return false
                end
            else
                return _CompareZones(qAZone, qBZone)
            end
        end

        local sorterReversed = function(a, b)
            local qAZone = questDetails[a].zoneName
            local qBZone = questDetails[b].zoneName

            -- Within the same tracker group, sort quests by proximity.
            if qAZone == qBZone then
                a = toSort[a]
                b = toSort[b]
                if ((continent == a.continent) and (continent == b.continent)) or ((continent ~= a.continent) and (continent ~= b.continent)) then
                    if a.distance == b.distance then
                        -- Same distance then sort by Level
                        return a.q and b.q and a.q.level > b.q.level
                    end

                    if not a.distance and b.distance then
                        return true
                    elseif a.distance and not b.distance then
                        return false
                    end

                    return a.distance > b.distance
                elseif (continent == a.continent) and (continent ~= b.continent) then
                    return false
                elseif (continent ~= a.continent) and (continent == b.continent) then
                    return true
                end
            else
                return _CompareZones(qAZone, qBZone)
            end
        end

        if sortObj == "byZonePlayerProximity" then
            table.sort(sortedQuestIds, sorter)
        else
            table.sort(sortedQuestIds, sorterReversed)
        end

        if not questZoneProximityTimer and not IsInInstance() then
            -- Check location often and update if you've moved
            Questie.Debug(Questie.DEBUG_DEVELOP, "[TrackerUtils:GetSortedQuestIds] - Zone Proximity Timer Started!")

            local playerPosition
            questZoneProximityTimer = C_Timer.NewTicker(5.0, function()
                if IsInInstance() and questZoneProximityTimer then
                    Questie.Debug(Questie.DEBUG_DEVELOP, "[TrackerUtils:GetSortedQuestIds] - Zone Proximity Timer Stopped!")
                    questZoneProximityTimer:Cancel()
                    questZoneProximityTimer = nil
                else
                    local position = _GetWorldPlayerPosition()
                    if position then
                        local distance = playerPosition and QuestieLib.Euclid(position.x, position.y, playerPosition.x, playerPosition.y)
                        if not distance or distance > 0.01 then -- Position has changed
                            Questie.Debug(Questie.DEBUG_SPAM, "[TrackerUtils:GetSortedQuestIds] - Zone Proximity Timer Updated!")
                            playerPosition = position
                            local orderCopy = {}

                            for index, val in pairs(sortedQuestIds) do
                                orderCopy[index] = val
                            end

                            if sortObj == "byZonePlayerProximity" then
                                table.sort(sortedQuestIds, sorter)
                            else
                                table.sort(sortedQuestIds, sorterReversed)
                            end

                            for index, val in pairs(sortedQuestIds) do
                                if orderCopy[index] ~= val then -- The order has changed
                                    break
                                end
                            end

                            QuestieCombatQueue:Queue(function()
                                -- Don't update tracker if we're in a pet battle
                                if Expansions.Current >= Expansions.MoP and Questie.db.profile.hideTrackerInPetBattles and C_PetBattles and C_PetBattles.IsInBattle() then
                                    Questie.Debug(Questie.DEBUG_DEVELOP, "[TrackerUtils] Skipped zone proximity timer tracker update - in pet battle")
                                    return
                                end
                                TrackerUtils.FilterProximityTimer = true
                                QuestieTracker:Update()
                            end)
                        end
                    end
                end
            end)
        end
    elseif sortObj == "byProximity" or sortObj == "byProximityReversed" then
        local toSort = {}
        local continent = _GetContinent(C_Map.GetBestMapForUnit("player"))

        for _, questId in pairs(sortedQuestIds) do
            local sortData = {}
            sortData.questId = questId
            sortData.q = questDetails[questId].quest

            local _, zone, _, distance = DistanceUtils.GetNearestSpawnForQuest(sortData.q)
            sortData.zone = zone
            sortData.distance = distance
            sortData.continent = _GetContinent(ZoneDB:GetUiMapIdByAreaId(zone))
            toSort[questId] = sortData
        end

        local sorter = function(a, b)
            a = toSort[a]
            b = toSort[b]
            if ((continent == a.continent) and (continent == b.continent)) or ((continent ~= a.continent) and (continent ~= b.continent)) then
                if a.distance == b.distance then
                    return a.q and b.q and a.q.level < b.q.level
                end

                if not a.distance and b.distance then
                    return false
                elseif a.distance and not b.distance then
                    return true
                end

                return a.distance < b.distance
            elseif (continent == a.continent) and (continent ~= b.continent) then
                return true
            elseif (continent ~= a.continent) and (continent == b.continent) then
                return false
            end
        end

        local sorterReversed = function(a, b)
            a = toSort[a]
            b = toSort[b]
            if ((continent == a.continent) and (continent == b.continent)) or ((continent ~= a.continent) and (continent ~= b.continent)) then
                if a.distance == b.distance then
                    return a.q and b.q and a.q.level > b.q.level
                end

                if not a.distance and b.distance then
                    return true
                elseif a.distance and not b.distance then
                    return false
                end

                return a.distance > b.distance
            elseif (continent == a.continent) and (continent ~= b.continent) then
                return false
            elseif (continent ~= a.continent) and (continent == b.continent) then
                return true
            end
        end

        if sortObj == "byProximity" then
            table.sort(sortedQuestIds, sorter)
        else
            table.sort(sortedQuestIds, sorterReversed)
        end

        if not questProximityTimer and not IsInInstance() then
            -- Check location often and update if you've moved
            Questie.Debug(Questie.DEBUG_DEVELOP, "[TrackerUtils:GetSortedQuestIds] - Proximity Timer Started!")

            local playerPosition
            questProximityTimer = C_Timer.NewTicker(5.0, function()
                if IsInInstance() and questProximityTimer then
                    Questie.Debug(Questie.DEBUG_DEVELOP, "[TrackerUtils:GetSortedQuestIds] - Proximity Timer Stopped!")
                    questProximityTimer:Cancel()
                    questProximityTimer = nil
                else
                    local position = _GetWorldPlayerPosition()
                    if position then
                        local distance = playerPosition and QuestieLib.Euclid(position.x, position.y, playerPosition.x, playerPosition.y)
                        if not distance or distance > 0.01 then -- Position has changed
                            Questie.Debug(Questie.DEBUG_SPAM, "[TrackerUtils:GetSortedQuestIds] - Proximity Timer Updated!")
                            playerPosition = position
                            local orderCopy = {}

                            for index, val in pairs(sortedQuestIds) do
                                orderCopy[index] = val
                            end

                            if sortObj == "byProximity" then
                                table.sort(sortedQuestIds, sorter)
                            else
                                table.sort(sortedQuestIds, sorterReversed)
                            end

                            for index, val in pairs(sortedQuestIds) do
                                if orderCopy[index] ~= val then -- The order has changed
                                    break
                                end
                            end

                            QuestieCombatQueue:Queue(function()
                                -- Don't update tracker if we're in a pet battle
                                if Expansions.Current >= Expansions.MoP and Questie.db.profile.hideTrackerInPetBattles and C_PetBattles and C_PetBattles.IsInBattle() then
                                    Questie.Debug(Questie.DEBUG_DEVELOP, "[TrackerUtils] Skipped proximity timer tracker update - in pet battle")
                                    return
                                end
                                TrackerUtils.FilterProximityTimer = true
                                QuestieTracker:Update()
                            end)
                        end
                    end
                end
            end)
        end
    end


    if (sortObj ~= strmatch(sortObj, "byProximity.*")) and questProximityTimer and questProximityTimer ~= nil then
        Questie.Debug(Questie.DEBUG_DEVELOP, "[TrackerUtils:GetSortedQuestIds] - Proximity Timer Stopped!")
        questProximityTimer:Cancel()
        TrackerUtils.FilterProximityTimer = nil
        questProximityTimer = nil
    end

    if (sortObj ~= strmatch(sortObj, "byZonePlayerProximity.*")) and questZoneProximityTimer and questZoneProximityTimer ~= nil then
        Questie.Debug(Questie.DEBUG_DEVELOP, "[TrackerUtils:GetSortedQuestIds] - Zone Proximity Timer Stopped!")
        questZoneProximityTimer:Cancel()
        TrackerUtils.FilterProximityTimer = nil
        questZoneProximityTimer = nil
    end

    local pinnedQuestIds = {}
    local completedQuestIds = {}
    local pins = Questie.db.char.PinnedQuests
    local focusedPin = QuestFocusButton.GetAutoPinnedQuestId()
    local groupCompleted = Questie.db.profile.trackerGroupCompletedQuests
    if focusedPin or groupCompleted or next(pins) then
        local groupedQuestIds = {}
        for _, questId in ipairs(sortedQuestIds) do
            if groupCompleted and questDetails[questId].readyToTurnIn and QuestieTracker.IsTrackedByQuestie(questId) then
                -- Keep navigation focused on the turn-in without pinning its tracker row.
                pins[questId] = nil
                completedQuestIds[#completedQuestIds + 1] = questId
            elseif questId == focusedPin or pins[questId] then
                pinnedQuestIds[#pinnedQuestIds + 1] = questId
            else
                groupedQuestIds[#groupedQuestIds + 1] = questId
            end
        end
        sortedQuestIds = groupedQuestIds
    end

    if Questie.IsForever and C_Timer and C_Timer.NewTicker then
        TrackerUtils.WatchTurnIns(completedQuestIds, sortObj)
    end
    if Questie.IsForever and #completedQuestIds > 1 then
        TrackerUtils.SortTurnIns(completedQuestIds, questDetails)
    end
    return sortedQuestIds, questDetails, pinnedQuestIds, completedQuestIds
end

-- Spoken disables AI_VoiceOver and takes over the VoiceOver global when both are installed
function TrackerUtils:IsVoiceOverLoaded()
    if (IsAddOnLoaded("AI_VoiceOver") and IsAddOnLoaded("AI_VoiceOverData_Vanilla")) and (not self:IsSpokenLoaded()) then
        return true
    end

    return false
end

function TrackerUtils:IsSpokenLoaded()
    return IsAddOnLoaded("Spoken") and IsAddOnLoaded("Spoken_Quests")
end

---@param questId QuestId
---@return boolean
function TrackerUtils.CanShareQuest(questId)
    return IsInGroup() and QuestieCompat.IsQuestPushable(questId)
end

---@param questId QuestId
function TrackerUtils.ShareQuest(questId)
    -- QuestLogPushQuest is blocked in combat
    if InCombatLockdown() then
        Questie:Print(l10n("Can't share a Quest while in combat."))
        return
    end
    QuestieCompat.PushQuest(questId)
end

function TrackerUtils:UpdateVoiceOverPlayButtons()
    if self:IsVoiceOverLoaded() then
        if Questie_BaseFrame.isSizing == true or Questie_BaseFrame.isMoving == true then
            Questie.Debug(Questie.DEBUG_SPAM, "[TrackerUtils:UpdateVoiceOverPlayButtons]")
        else
            Questie.Debug(Questie.DEBUG_INFO, "[TrackerUtils:UpdateVoiceOverPlayButtons]")
        end

        for i = 1, 75 do
            local title, _, _, isHeader, _, _, _, questId = QuestieCompat.GetQuestLogTitle(i)

            if not (title and questId) then
                break
            end

            if not isHeader then
                if not VoiceOver.QuestOverlayUI.questPlayButtons[questId] then
                    VoiceOver.QuestOverlayUI:CreatePlayButton(questId)
                    table.insert(VoiceOver.QuestOverlayUI.displayedButtons, VoiceOver.QuestOverlayUI.questPlayButtons[questId])
                end
            end
        end
    end
end

---Owned, usable items the tracker shows buttons for, in button order. Reads bags, never frames.
---@param quest TrackerQuest
---@param complete number @0 if the quest is not complete, 1 if the quest is complete, -1 if the quest is failed
---@return ItemId[] usableQuestItems
---@return ItemId? nativeItemId Blizzard's quest item, even when not owned. Its button skips the database item-class check.
function TrackerUtils.GetQuestItemIds(quest, complete)
    local usableQuestItems = {}
    local nativeItemId
    local questComplete = complete == 1 or quest.isComplete == true

    -- Blizzard identifies the primary quest action even when neither the quest nor item is in QuestieDB.
    -- It skips only the button's database item-class check. It must still be owned like other candidates:
    -- a primary button that fails to set up stops the rest, so an unowned native item would hide owned database items.
    if GetQuestLogSpecialItemInfo then
        local index = QuestieCompat.GetQuestLogIndexByID(quest.Id)
        if index and index > 0 then
            local link, _, _, showWhenComplete = GetQuestLogSpecialItemInfo(index)
            nativeItemId = link and tonumber(link:match("item:(%d+)"))
            if nativeItemId and (not questComplete or showWhenComplete) and (GetItemCount(nativeItemId) or 0) > 0 then
                tinsert(usableQuestItems, nativeItemId)
            end
        end
    end

    local function AddDatabaseItem(itemId)
        if not questComplete and itemId and not tContains(usableQuestItems, itemId)
            and (GetItemCount(itemId) or 0) > 0 and TrackerUtils:IsQuestItemUsable(itemId) then
            tinsert(usableQuestItems, itemId)
        end
    end

    AddDatabaseItem(quest.sourceItemId)
    for _, itemId in pairs(quest.requiredSourceItems or {}) do
        AddDatabaseItem(itemId)
    end
    for _, objective in pairs(quest.ObjectiveData) do
        if objective.Type == "item" then
            AddDatabaseItem(objective.Id)
        end
    end

    return usableQuestItems, nativeItemId
end

---Adds usable item buttons to the right of the quest title.
---@param quest TrackerQuest
---@param complete number
---@param line TrackerLineFrame
---@param isMinimizable boolean
---@param showSecondary boolean Whether a second item is needed for this row
---@return boolean shouldContinue, number rightInset
function TrackerUtils.AddQuestItemButtons(quest, complete, line, isMinimizable, showSecondary)
    line.expandQuest:SetShown(not (Questie.db.profile.collapseCompletedQuests and isMinimizable))
    local inCombat = InCombatLockdown()
    local combatToggles = Questie.IsForever and Questie.db.profile.trackerCombatCategoryToggles
    if (inCombat and not combatToggles) or Questie.db.char.collapsedQuests[quest.Id] then
        return true, 0
    end

    local usableQuestItems, nativeItemId = TrackerUtils.GetQuestItemIds(quest, complete)
    local itemSize = TrackerLayout.GetMargins().itemButtonSize
    local gap = TrackerLayout.ITEM_BUTTON_GAP
    local numButtons = 0
    local shouldContinue = true
    for index = 1, math.min(#usableQuestItems, showSecondary and 2 or 1) do
        local itemId = usableQuestItems[index]
        local xOffset = -numButtons * (itemSize + gap)
        if not inCombat then
            local button = TrackerLinePool.GetNextItemButton()
            if not button then
                shouldContinue = false
                break
            end
            if not button:SetItem(itemId, quest.Id, itemSize, itemId == nativeItemId) then
                break
            end
            if combatToggles then
                TrackerLinePool.PlaceDetachedItemButton(button, line, xOffset)
            else
                if button.detachedLine then
                    TrackerItemButton.ClearDetachedPosition(button)
                end
                button:ClearAllPoints()
                button:SetPoint("TOPRIGHT", line, "TOPRIGHT", xOffset, 1)
                button:SetParent(line)
                button:Show()
            end
        end

        if combatToggles then
            local texture = QuestieCompat.GetItemIcon(itemId) or "Interface\\Icons\\INV_Misc_QuestionMark"
            TrackerLinePool.AddCombatItemIcon(line, index, texture, itemSize, xOffset)
        end
        numButtons = numButtons + 1
    end

    local rightInset = math.max(0, numButtons * (itemSize + gap) - TrackerLayout.ITEM_BUTTON_RIGHT_EXTENSION)
    return shouldContinue, rightInset
end

---@return boolean @true if the Tracker tracks a quest, false if not
function TrackerUtils.HasQuest()
    local hasQuest

    if (QuestieTracker.GetNumTrackedQuests() == 0) then
        if Expansions.Current >= Expansions.Wotlk then
            if (not next(AchievementTracking.GetTrackedIds())) then
                hasQuest = false
            else
                hasQuest = true
            end
        else
            hasQuest = false
        end
    else
        if not Questie.db.profile.trackerShowCompleteQuests then
            local isTrackingIncompleteQuest = false
            for _, quest in pairs(TrackerData.GetQuests()) do
                if QuestieTracker.IsTrackedByQuestie(quest.Id)
                    and ((quest:IsComplete() ~= 1 and not quest.isComplete) or quest.trackTimedQuest) then
                    isTrackingIncompleteQuest = true
                    break
                end
            end

            -- This hides the Tracker when all tracked Quests are complete
            if (not isTrackingIncompleteQuest) then
                hasQuest = false
            else
                hasQuest = true
            end
        else
            hasQuest = true
        end
    end

    -- Recipes whose data is not loaded yet are not shown, so only the shown ones keep the tracker visible
    if (not hasQuest) and TrackerRecipes.HasShownRecipes() then
        hasQuest = true
    end

    Questie.Debug(Questie.DEBUG_SPAM, "[TrackerUtils.HasQuest] - ", hasQuest)
    return hasQuest
end
