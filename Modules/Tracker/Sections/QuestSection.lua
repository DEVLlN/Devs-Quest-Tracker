---@type TrackerCategoryOrder
local TrackerCategoryOrder = QuestieLoader:ImportModule("TrackerCategoryOrder")

---@class QuestSection
local QuestSection = QuestieLoader:CreateModule("QuestSection")

---@type TrackerLayout
local TrackerLayout = QuestieLoader:ImportModule("TrackerLayout")
---@type LineBuilder
local LineBuilder = QuestieLoader:ImportModule("LineBuilder")
---@type TrackerLinePool
local TrackerLinePool = QuestieLoader:ImportModule("TrackerLinePool")
---@type TrackerData
local TrackerData = QuestieLoader:ImportModule("TrackerData")
---@type TrackerUtils
local TrackerUtils = QuestieLoader:ImportModule("TrackerUtils")
---@type TrackerQuestTimers
local TrackerQuestTimers = QuestieLoader:ImportModule("TrackerQuestTimers")
---@type l10n
local l10n = QuestieLoader:ImportModule("l10n")

---@type QuestieTracker
local QuestieTracker = QuestieLoader:ImportModule("QuestieTracker")
---@type QuestieCombatQueue
local QuestieCombatQueue = QuestieLoader:ImportModule("QuestieCombatQueue")

local SOURCES_PER_PAGE = 20
-- Keep only one loot list open so several long lists cannot fill the tracker together.
local expandedSourcesQuest, expandedSourcesObjective
local firstSource = 1

local function _RefreshSources()
    QuestieCombatQueue:Queue(function()
        QuestieTracker:Update()
    end)
end

local function _DrawEnemySources(line, quest, objectiveIndex, enemyNames, rightInset, margins)
    local expanded = expandedSourcesQuest == quest.Id and expandedSourcesObjective == objectiveIndex
    local button = line.expandQuest
    button:ClearAllPoints()
    button:SetPoint("TOPRIGHT", line.label, "TOPLEFT", -2, 1)
    button:SetMode(expanded and 1 or 0)
    button.onToggleSources = function()
        if expandedSourcesQuest == quest.Id and expandedSourcesObjective == objectiveIndex then
            expandedSourcesQuest, expandedSourcesObjective = nil, nil
        else
            expandedSourcesQuest, expandedSourcesObjective = quest.Id, objectiveIndex
            firstSource = 1
        end
        _RefreshSources()
    end
    button:Show()
    if not expanded then
        return line
    end

    local count = #enemyNames
    local lastPageStart = math.floor((count - 1) / SOURCES_PER_PAGE) * SOURCES_PER_PAGE + 1
    local first = math.min(firstSource, lastPageStart)
    local last = math.min(first + SOURCES_PER_PAGE - 1, count)
    local marginLeft = margins.objective + 10
    if count > SOURCES_PER_PAGE then
        line = LineBuilder.AddObjective({
            text = l10n("Sources %d to %d of %d (click for next page)", first, last, count),
            clickMode = "quest",
            target = quest,
            marginLeft = marginLeft,
            rightInset = rightInset,
        })
        if not line then
            return nil
        end
        line.onNextSources = function()
            firstSource = last < count and last + 1 or 1
            _RefreshSources()
        end
    end
    for index = first, last do
        local name = enemyNames[index]
        line = LineBuilder.AddObjective({
            text = name,
            clickMode = "quest",
            target = quest,
            marginLeft = marginLeft,
            rightInset = rightInset,
        })
        if not line then
            return nil
        end
        line.targetName = name
    end
    return line
end

local SPECIAL_GROUPS = {
    pinned = {key = TrackerCategoryOrder.Pinned, title = "Pinned Quests"},
    completed = {key = TrackerCategoryOrder.Completed, title = "Completed Quests"},
}

local DUNGEON_CATEGORY = 2
-- Forever's Group Finder can omit these activities from its current listing.
local UNLISTED_DUNGEON_ACTIVITIES = {802, 1607, 1693}
-- Quest log headers can use the parent instance name instead of a Group Finder wing name,
-- or use the area name where Group Finder uses a shorter name.
local DUNGEON_HEADER_AREAS = {717, 796, 1477, 1581, 1583, 2017, 2557, 16919}
local dungeonHeaders

function QuestSection.GetDungeonHeaders()
    if dungeonHeaders then
        return dungeonHeaders
    end

    local groupFinder = _G.C_LFGList
    local headers = {}
    for _, areaId in ipairs(DUNGEON_HEADER_AREAS) do
        local name = C_Map.GetAreaInfo and C_Map.GetAreaInfo(areaId)
        if name then
            headers[name] = true
        end
    end

    local function _AddActivity(activityId)
        local info = groupFinder.GetActivityInfoTable(activityId)
        if info then
            if info.fullName and info.fullName ~= "" then
                headers[info.fullName] = true
            end
            if info.shortName and info.shortName ~= "" then
                headers[info.shortName] = true
            end
        end
    end

    if not (groupFinder and groupFinder.GetAvailableActivities and groupFinder.GetActivityInfoTable) then
        return headers
    end
    local activities = groupFinder.GetAvailableActivities(DUNGEON_CATEGORY)
    for _, activityId in ipairs(activities or {}) do
        _AddActivity(activityId)
    end
    for _, activityId in ipairs(UNLISTED_DUNGEON_ACTIVITIES) do
        _AddActivity(activityId)
    end
    if activities and #activities > 0 then
        dungeonHeaders = headers
    end
    return headers
end

---@param questId QuestId
---@param quest TrackerQuest
---@param complete number
---@return boolean
local function _IsQuestShown(questId, quest, complete)
    if Questie.IsForever and Questie.db.char.betaSnooze and Questie.db.char.betaSnooze[questId] then return false end
    local timedQuest = quest.trackTimedQuest
    return ((complete ~= 1 and (not quest.isComplete)) or Questie.db.profile.trackerShowCompleteQuests or timedQuest)
        and ((Questie.db.profile.autoTrackQuests and (not Questie.db.char.AutoUntrackedQuests[questId]))
        or (not Questie.db.profile.autoTrackQuests and Questie.db.char.TrackedQuests[questId])) and true or false
end

---Sort the visible quest categories while retaining the objective sort within each category.
function QuestSection.DrawOrdered(ids, details, pinnedIds, completedIds, beforeRegular)
    local categories = {}
    local dungeonNames = TrackerUtils.UsesQuestZoneGrouping() and QuestSection.GetDungeonHeaders() or {}
    local function add(questIds, special)
        local group = SPECIAL_GROUPS[special]
        for _, id in ipairs(questIds or {}) do
            local detail = details[id]
            if _IsQuestShown(id, detail.quest, detail.quest:IsComplete()) then
                local key = group and group.key or detail.zoneName
                local category = categories[key]
                if not category then
                    category = {ids = {}, special = special, dungeon = not group and dungeonNames[key]}
                    categories[key] = category
                end
                category.ids[#category.ids + 1] = id
            end
        end
    end
    add(pinnedIds, "pinned")
    add(completedIds, "completed")
    add(ids)
    TrackerCategoryOrder.SetCategories(categories)

    for _, key in ipairs(TrackerCategoryOrder.GetOrder()) do
        local category = categories[key]
        if category then
            if not category.special and beforeRegular then
                beforeRegular()
                beforeRegular = nil
            end
            QuestSection.Draw(category.ids, details, category.special)
        end
    end
    if beforeRegular then beforeRegular() end
end

local function _IsMinimizable(quest, complete)
    return complete == 1 or complete == -1 or (#quest.Objectives == 0 and quest.isComplete == true)
end

---Checks the requested layout without allocating any quest item buttons.
---@param sortedQuestIds QuestId[]
---@param questDetails table<QuestId, {quest: TrackerQuest, zoneName: string}>
---@param specialGroup ("pinned"|"completed")?
function QuestSection.HasVisibleQuestItems(sortedQuestIds, questDetails, specialGroup)
    local autoCollapse = Questie.db.profile.collapseCompletedQuests
    local group = SPECIAL_GROUPS[specialGroup]
    for _, questId in ipairs(sortedQuestIds) do
        local detail = questDetails[questId]
        local quest = detail.quest
        local complete = quest:IsComplete()
        local collapsed
        if group then
            collapsed = Questie.db.char.collapsedZones[group.key]
        else
            collapsed = TrackerUtils.IsQuestZoneCollapsed(detail.zoneName)
        end
        if not collapsed and not Questie.db.char.collapsedQuests[questId]
            and not (autoCollapse and not quest.trackTimedQuest and _IsMinimizable(quest, complete))
            and _IsQuestShown(questId, quest, complete)
            and #TrackerUtils.GetQuestItemIds(quest, complete) > 0 then
            return true
        end
    end
    return false
end

---@param sortedQuestIds QuestId[]
---@param questDetails table<QuestId, {quest: TrackerQuest, zoneName: string}>
---@param specialGroup ("pinned"|"completed")?
function QuestSection.Draw(sortedQuestIds, questDetails, specialGroup)
    local margins = TrackerLayout.GetMargins()
    local profile = Questie.db.profile
    local objectiveColor = profile.trackerColorObjectives
    local group = SPECIAL_GROUPS[specialGroup]
    local markedHeaders = Questie.IsForever and profile.trackerShowDungeonMarker and not group
        and TrackerUtils.UsesQuestZoneGrouping() and QuestSection.GetDungeonHeaders()

    local groupsWithCompletedQuests, groupCounts = {}, {}
    for _, questId in ipairs(sortedQuestIds) do
        local detail = questDetails[questId]
        local quest = detail.quest
        local complete = quest:IsComplete()
        if _IsQuestShown(questId, quest, complete) then
            local groupKey = group and group.key or detail.zoneName
            groupCounts[groupKey] = (groupCounts[groupKey] or 0) + 1
            if complete == 1 or (complete ~= -1 and quest.isComplete) then
                groupsWithCompletedQuests[groupKey] = true
            end
            -- The sorted layout already accounts for completed quests and automatic pins.
            if TrackerUtils.questToReveal == questId or (TrackerUtils.acceptedGroups and TrackerUtils.acceptedGroups[questId]) then
                if TrackerUtils.questToReveal == questId then TrackerUtils.questToReveal = nil end
                if TrackerUtils.acceptedGroups then TrackerUtils.acceptedGroups[questId] = nil end
                if group then
                    Questie.db.char.collapsedZones[groupKey] = nil
                elseif TrackerUtils.IsQuestZoneCollapsed(groupKey) then
                    TrackerUtils.SetQuestZoneCollapsed(groupKey, false, true)
                end
            end
        end
    end

    local line
    local currentGroup
    local groupCollapsed = false

    for _, questId in ipairs(sortedQuestIds) do
        if (not questId) then
            break
        end

        ---@type TrackerQuest
        local quest = questDetails[questId].quest
        local complete = quest:IsComplete()
        local groupKey = group and group.key or questDetails[questId].zoneName

        TrackerQuestTimers:UpdateAndGetRemainingTime(quest, nil, true)
        local timedQuest = quest.trackTimedQuest

        if _IsQuestShown(questId, quest, complete) then
            if currentGroup ~= groupKey then
                local title = group and l10n(group.title) or groupKey
                if markedHeaders and markedHeaders[groupKey] then
                    title = profile.trackerDungeonMarkerPosition == "after" and (title .. " [D]") or ("[D] " .. title)
                end
                if profile.betaCounts and specialGroup ~= "completed" then title = title .. " |cffd9be75(" .. (groupCounts[groupKey] or 0) .. ")|r" end
                local collapsedText
                if specialGroup == "completed" then
                    collapsedText = title .. " |cffd9be75(" .. groupCounts[groupKey] .. " ready)|r |T" .. Questie.icons["complete"] .. ":0|t +"
                elseif groupsWithCompletedQuests[groupKey] then
                    collapsedText = title .. " |T" .. Questie.icons["complete"] .. ":0|t +"
                end
                line, groupCollapsed = LineBuilder.AddHeader({
                    key = groupKey, text = title, collapsedText = collapsedText, questZone = not group, sortable = true,
                })
                if not line then
                    break
                end
                currentGroup = groupKey
            end

            if not groupCollapsed then
                -- Set Completion Text
                local completionText = TrackerUtils:GetCompletionText(quest)

                -- Clear Blizzard Completion Text
                if (Questie.db.profile.hideBlizzardCompletionText or objectiveColor == "minimal") and (not timedQuest or complete ~= 0) or complete == -1 then
                    completionText = nil
                end

                -- This removes any blank lines from Completion Text
                if completionText ~= nil then
                    if strfind(completionText, "\r\n") then
                        completionText = completionText:gsub("\r\n", "")
                    else
                        completionText = completionText:gsub("(.\r?\n?)\r?\n?", "%1")
                    end

                    -- Completion Text should always be green
                    completionText = "|cFF28FF28" .. completionText
                end

                -- Set minimizable quest flag
                local isMinimizable = _IsMinimizable(quest, complete)

                -- Handles the collapseCompletedQuests option from the Questie Config --> Tracker options.
                if Questie.db.profile.collapseCompletedQuests and isMinimizable and (not timedQuest) then
                    if (not Questie.db.char.collapsedQuests[quest.Id]) then
                        Questie.db.char.collapsedQuests[quest.Id] = true
                    end
                end

                -- Set Quest Title - This handles the "Auto Minimize Completed Quests" option but we don't auto-minimize timed quests.
                local coloredQuestName

                if timedQuest then
                    local showTimedState = isMinimizable and (Questie.db.profile.collapseCompletedQuests or Questie.db.char.collapsedQuests[quest.Id] ~= nil)
                    coloredQuestName = TrackerData.GetColoredQuestName(quest, Questie.db.profile.trackerShowQuestLevel, showTimedState)
                else
                    coloredQuestName = TrackerData.GetColoredQuestName(quest, Questie.db.profile.trackerShowQuestLevel,
                        ((isMinimizable and Questie.db.profile.collapseCompletedQuests) or Questie.db.char.collapsedQuests[quest.Id] ~= nil))
                end

                if Questie.IsForever and (profile.betaDifficulty or profile.betaDistance) then
                    coloredQuestName = coloredQuestName .. TrackerUtils.BetaSuffix(quest)
                end
                if Questie.IsForever and profile.trackerPolestarTurnIns and (complete == 1 or (complete ~= -1 and quest.isComplete)) then
                    coloredQuestName = coloredQuestName .. TrackerUtils.PolestarCaption(quest.Id)
                end
                line = LineBuilder.AddTitle({
                    text = coloredQuestName,
                    colored = true,
                    clickMode = "quest",
                    target = quest,
                    collapseId = quest.Id,
                    zoneKey = groupKey,
                })
                if (not line) then
                    break
                end

                line.questFocus:SetQuest(quest, complete == 1 or (complete ~= -1 and quest.isComplete == true))

                -- Adds the AI_VoiceOver Play Buttons
                line.playButton:SetPlayButton(questId)

                local isCompletionText = ((complete == 1 and completionText ~= nil and #quest.Objectives == 0)
                    or (quest.isComplete == true and completionText ~= nil)) and objectiveColor ~= "minimal"
                local shouldContinue, rightInset = TrackerUtils.AddQuestItemButtons(quest, complete, line, isMinimizable, not isCompletionText)
                line.questItemInset = rightInset
                TrackerLayout.TrackLineWidth(line.label:GetUnboundedStringWidth() + margins.quest + rightInset)

                if not shouldContinue then
                    break -- We exceeded the button pool
                end

                -- Add Quest Timers (if applicable) - always shown for timed quests, even when collapsed
                if timedQuest then
                    local timerText = nil
                    local activeTimer = false

                    local timeRemainingString, timeRemaining = TrackerQuestTimers:GetRemainingTimeByQuestId(quest.Id)
                    if timeRemaining then
                        if timeRemaining <= 0 then
                            timerText = Questie:Colorize(l10n("Time's up!"), "lightBlue")
                        else
                            timerText = Questie:Colorize(timeRemainingString, "lightBlue")
                            activeTimer = true
                        end
                    end

                    if timerText then
                        line = LineBuilder.AddTimer({
                            text = timerText,
                            target = quest,
                            activeTimer = activeTimer,
                            rightInset = rightInset,
                        })
                        if (not line) then
                            break
                        end

                        if activeTimer then
                            TrackerQuestTimers:UpdateAndGetRemainingTime(quest, line, false)
                        end
                    end
                end

                -- Add quest Objectives (if applicable)
                if (not Questie.db.char.collapsedQuests[quest.Id]) then
                    -- Add incomplete Quest Objectives
                    if complete == 0 and quest.isComplete ~= true then
                        for index, objective in ipairs(quest.Objectives) do
                            if (not Questie.db.profile.hideCompletedQuestObjectives) or (not objective.Completed) then
                                line = LineBuilder.AddObjective({
                                    text = TrackerData.GetObjectiveText(objective),
                                    clickMode = "quest",
                                    target = quest,
                                    objective = objective,
                                    rightInset = rightInset,
                                })
                                if (not line) then
                                    break
                                end
                                if Questie.IsForever and profile.betaGlow then
                                    local progress = objective.Description
                                    if objective.betaPrevious and objective.betaPrevious ~= progress then
                                        if not line.betaPulse then
                                            local glow = line.label:GetParent():CreateTexture(nil, "BACKGROUND")
                                            glow:SetAllPoints(line.label)
                                            glow:SetColorTexture(1, 0.77, 0.22, 0.32)
                                            glow:Hide()
                                            line.betaPulse = glow
                                        end
                                        local glow = line.betaPulse
                                        glow:Show()
                                        C_Timer.After(0.9, function() glow:Hide() end)
                                    end
                                    objective.betaPrevious = progress
                                end
                                local enemyNames = objective.enemyNames
                                if Questie.IsForever and enemyNames then
                                    if #enemyNames == 1 then
                                        line.targetName = enemyNames[1]
                                    elseif #enemyNames > 1 then
                                        line = _DrawEnemySources(line, quest, objective.NativeIndex or index, enemyNames, rightInset, margins)
                                        if not line then
                                            break
                                        end
                                    end
                                end
                            end
                        end

                        -- Add complete/failed Quest Objectives and tag them as either complete or failed so as to always have at least one objective.
                        -- Some quests have "Blizzard Completion Text" that is displayed to show where to go next or where to turn in the quest.
                    elseif (complete == 1 or complete == -1 or quest.isComplete == true) and (not (timedQuest and isMinimizable and Questie.db.profile.collapseCompletedQuests)) then
                        local objectiveText
                        if isCompletionText then
                            -- Blizzard Completion text for single objectives
                            objectiveText = completionText
                        elseif complete == 1 or (#quest.Objectives == 0 and quest.isComplete == true and completionText == nil and complete ~= -1) then
                            objectiveText = Questie:Colorize(l10n("Quest Complete!"), "28FF28")
                        elseif complete == -1 then
                            objectiveText = Questie:Colorize(l10n("Quest Failed!"), "red")
                        end

                        line = LineBuilder.AddObjective({
                            text = objectiveText or "",
                            clickMode = "quest",
                            target = quest,
                            rightInset = rightInset,
                        })
                        if (not line) then
                            break
                        end
                    end
                end

                LineBuilder.FinishEntry(line, true)
            end
        end
    end
end
