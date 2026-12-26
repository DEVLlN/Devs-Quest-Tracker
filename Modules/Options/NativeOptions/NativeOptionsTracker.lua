---@type QuestieCompat
local QuestieCompat = QuestieLoader:ImportModule("QuestieCompat")

-------------------------
--Import modules.
-------------------------
---@type QuestieOptionsEngine
local QuestieOptionsEngine = QuestieLoader:ImportModule("QuestieOptionsEngine")
---@type QuestieTracker
local QuestieTracker = QuestieLoader:ImportModule("QuestieTracker")
---@type TrackerBaseFrame
local TrackerBaseFrame = QuestieLoader:ImportModule("TrackerBaseFrame")
---@type TrackerLinePool
local TrackerLinePool = QuestieLoader:ImportModule("TrackerLinePool")
---@type TrackerUtils
local TrackerUtils = QuestieLoader:ImportModule("TrackerUtils")
---@type QuestieCombatQueue
local QuestieCombatQueue = QuestieLoader:ImportModule("QuestieCombatQueue")
---@type TrackerShortcuts
local TrackerShortcuts = QuestieLoader:ImportModule("TrackerShortcuts")
---@type Expansions
local Expansions = QuestieLoader:ImportModule("Expansions")
---@type CommsVisibility
local CommsVisibility = QuestieLoader:ImportModule("CommsVisibility")
---@type l10n
local l10n = QuestieLoader:ImportModule("l10n")

QuestieOptionsEngine.tabs.tracker = { ... }

local SharedMedia = LibStub("LibSharedMedia-3.0")

---@type TrackerCategoryOrder
local TrackerCategoryOrder = QuestieLoader:ImportModule("TrackerCategoryOrder")

local sortModes = {
    distance = { list = "byProximity", zone = "byZonePlayerProximity", forward = "Nearest first", reverse = "Farthest first" },
    level = { list = "byLevel", zone = "byZone", forward = "Lowest first", reverse = "Highest first" },
    progress = { list = "byComplete", forward = "Most first", reverse = "Least first" },
    accepted = { list = "byLatest", forward = "Newest first", reverse = "Oldest first" },
}

local function _TrackerEnabled()
    return Questie.db.profile.trackerEnabled
end

local function _Grouping()
    return TrackerUtils.UsesQuestZoneGrouping() and "zone" or "list"
end

local function _SortKey()
    local current = Questie.db.profile.trackerSortObjectives or "byZone"
    local base = current:gsub("Reversed$", "")
    for key, mode in pairs(sortModes) do
        if base == mode.list or base == mode.zone then return key end
    end
    return "distance"
end

local function _SetSort(group, key, direction)
    local base = sortModes[key][group] or sortModes.distance[group]
    if direction == "reverse" and base ~= "byZone" then base = base .. "Reversed" end
    Questie.db.profile.trackerSortObjectives = base
    QuestieTracker:Update()
end

local function _VisibilityOption(context, title, order)
    local hideKey = "hideTrackerIn" .. context
    local minimizeKey = "minimizeTrackerIn" .. context
    return {
        type = "dropdown", title = title, order = order, width = "half",
        options = { show = "Show", minimize = "Minimize", hide = "Hide" },
        sortOrder = { "show", "minimize", "hide" },
        enabled = _TrackerEnabled,
        get = function()
            local profile = Questie.db.profile
            return profile[hideKey] and "hide" or profile[minimizeKey] and "minimize" or "show"
        end,
        set = function(value)
            local profile = Questie.db.profile
            local hide = QuestieTracker["OnHideIn" .. context .. "Changed"]
            local minimize = QuestieTracker["OnMinimizeIn" .. context .. "Changed"]
            profile[hideKey], profile[minimizeKey] = value == "hide", value == "minimize"
            if value == "minimize" then
                hide(false)
                minimize(true)
            else
                minimize(false)
                hide(value == "hide")
            end
        end,
    }
end

local selectedCategoryPreset

local function _RefreshCategoryOrder()
    QuestieCombatQueue:Queue(function() QuestieTracker:Update() end)
    QuestieOptionsEngine:QueueRefresh()
end

local function _CategoryPresetOptions()
    local options = {}
    for name in pairs(Questie.db.profile.trackerCategoryPresets) do
        options[name] = name
    end
    return options
end

local _GetShortcuts
local _GetObjectiveColors
local _GetGrowthDirections

---Toggle tracker visibility based on a condition
---@param shouldHide boolean Whether to hide (true) or show (false) the tracker
---@param conditionFn fun(): boolean Function that returns true if the condition is met
local function toggleTrackerVisibility(shouldHide, conditionFn)
    local baseFrame = TrackerBaseFrame.baseFrame
    if baseFrame and conditionFn() then
        if shouldHide then
            QuestieTracker:Hide()
        else
            QuestieTracker:Show()
        end
    end
end

local function startFadeTicker()
    local fadeTicker
    local fadeTickerValue = 1

    fadeTicker = C_Timer.NewTicker(0.02, function()
        if fadeTickerValue <= 1 then
            fadeTickerValue = fadeTickerValue - 0.05

            if fadeTickerValue < 0 then
                fadeTickerValue = 0
                fadeTicker:Cancel()
            end

            if Questie.db.char.isTrackerExpanded then
                local c = Questie.db.profile.trackerBackdropColor
                TrackerBaseFrame.baseFrame:SetBackdropColor(c.r, c.g, c.b, fadeTickerValue)

                if Questie.db.profile.trackerBorderEnabled then
                    TrackerBaseFrame.baseFrame:SetBackdropBorderColor(1, 1, 1, fadeTickerValue)
                end
            end
        end
    end)
end

local debounceTimer

local function debounceFadeTicker()
    if debounceTimer then
        debounceTimer:Cancel()
    end

    debounceTimer = C_Timer.NewTimer(1, function()
        startFadeTicker()
    end)
end

function QuestieOptionsEngine.tabs.tracker:Initialize()
    local tab = {
        title = "Quest Tracker",
        subtitle = "Tracker Options",
        order = 2,
        icon = 132212,
        items = {
            enableQuestieTracker = {
                type = "checkbox",
                order = 1,
                title = "Enable Tracker",
                tooltip = "Enabling the Tracker will replace the default Blizzard Quest Tracker with the DeV’s Quest Tracker.\n\nNOTE: Changing this setting will reload the UI.",
                width = "half",
                enabled = function() return not InCombatLockdown() end,
                get = function() return Questie.db.profile.trackerEnabled end,
                set = function(_, val)
                    if val then
                        QuestieTracker:Enable()
                    else
                        QuestieTracker:Disable()
                    end
                end,
            },
            resetTrackerLocation = {
                type = "button",
                order = 2,
                title = "Reset Tracker",
                btnLabel = "Reset Tracker",
                tooltip = "If the DeV’s Quest Tracker is stuck offscreen or lost, you can reset it's location to the center of the screen with this button.",
                width = "half",
                align = "LEFT",
                enabled = function() return Questie.db.profile.trackerEnabled and not InCombatLockdown() end,
                func = function()
                    QuestieTracker:ResetLocation()
                    QuestieTracker:Update()
                end,
            },
            followSuperTracking = {
                type = "checkbox",
                order = 2.1,
                width = "half",
                title = "Follow Blizzard Super Tracking",
                tooltip = "If checked, the Quest Focus follows the quest that is super tracked by Blizzard, e.g. when accepting a quest or clicking it on the map.",
                visible = QuestieCompat.IsSuperTrackingSupported(),
                get = function() return Questie.db.profile.trackerFollowSuperTracking end,
                set = function(_, value)
                    Questie.db.profile.trackerFollowSuperTracking = value
                end
            },
            group_quests = {
                type = "container",
                order = 3,
                title = Expansions.Current >= Expansions.Wotlk and "Quest and Achievement Options" or "Quest Options",
                enabled = function() return Questie.db.profile.trackerEnabled end,
                items = {
                    autoTrackQuests = {
                        type = "checkbox",
                        order = 1,
                        title = "Auto Track Quests",
                        tooltip = "This is the same as \"Enable Automatic Quest Tracking\" in the Blizzard Interface Options. If checked, the DeV’s Quest Tracker will automatically track all Quests in your Quest Log. Disabling this option will untrack all Quests. You will have to manually select which Quests to track.\n\nNOTE: \"Show Complete Quests\" is disabled while this option is not being used.",
                        width = "half",
                        enabled = function() return Questie.db.profile.trackerEnabled end,
                        get = function() return Questie.db.profile.autoTrackQuests end,
                        set = function(_, value)
                            Questie.db.profile.autoTrackQuests = value
                            if value then
                                Questie.db.char.TrackedQuests = {}
                            else
                                local char = Questie.db.char
                                char.AutoUntrackedQuests = {}
                                for questId in pairs(char.PinnedQuests) do
                                    if not char.TrackedQuests[questId] then
                                        char.PinnedQuests[questId] = nil
                                    end
                                end
                            end
                            CommsVisibility:ScheduleSnapshot("AUTO_TRACK_QUESTS")

                            local questLogFrame = QuestLogExFrame or ClassicQuestLog or QuestLogFrame
                            if questLogFrame and questLogFrame:IsShown() then
                                QuestieCompat.QuestLog_Update()
                            end

                            QuestieTracker:Update()
                        end,
                    },
                    autoPinTrackedQuests = {
                        type = "checkbox",
                        order = 1.1,
                        title = "Auto-Pin Tracked Quests",
                        tooltip = "Pins a quest when you manually track it. Untracking the quest removes its pin.",
                        width = "half",
                        enabled = function() return Questie.db.profile.trackerEnabled end,
                        get = function() return Questie.db.profile.trackerAutoPinTrackedQuests end,
                        set = function(_, value)
                            Questie.db.profile.trackerAutoPinTrackedQuests = value
                        end,
                    },
                    autoPinSelectedQuests = {
                        type = "checkbox",
                        order = 1.2,
                        title = "Auto-Pin Selected Quests",
                        tooltip = "Keep the selected quest in Pinned while it is selected. Ctrl-click a tracker or minimap icon to toggle a saved pin.",
                        width = "half", visible = Questie.IsForever == true,
                        enabled = function() return Questie.db.profile.trackerEnabled end,
                        get = function() return Questie.db.profile.trackerAutoPinSelectedQuests end,
                        set = function(_, value)
                            Questie.db.profile.trackerAutoPinSelectedQuests = value
                            QuestieTracker:Update()
                        end,
                    },
                    polestarTurnIns = {
                        type = "checkbox", order = 1.3, width = "half",
                        title = "Polestar Turn-Ins",
                        tooltip = "Show the active guide's planned hand-in step below completed quests. Amber marks skipped, missed or unplanned turn-ins.",
                        visible = Questie.IsForever == true and _G.Polestar ~= nil,
                        get = function() return Questie.db.profile.trackerPolestarTurnIns end,
                        set = function(_, value)
                            Questie.db.profile.trackerPolestarTurnIns = value
                            QuestieTracker:Update()
                        end,
                    },
                    polestarNavigation = {
                        type = "checkbox", order = 1.4, width = "half",
                        title = "Prefer Polestar Navigation",
                        tooltip = "Automatically use Polestar for quest and recipe routes when its arrow is active. Turn this off to prefer Shortest Path Forever.",
                        visible = Questie.IsForever == true and _G.Polestar ~= nil,
                        get = function() return Questie.db.profile.trackerPolestarNavigation end,
                        set = function(_, value) Questie.db.profile.trackerPolestarNavigation = value end,
                    },
                    polestarHighlight = {
                        type = "checkbox", order = 1.5, width = "half",
                        title = "Highlight Polestar Quest",
                        tooltip = "Follow the guide's current quest on the map, minimap, quest log and tracker. Selecting a quest yourself takes priority.",
                        visible = Questie.IsForever == true and _G.Polestar ~= nil,
                        get = function() return Questie.db.profile.trackerPolestarHighlight end,
                        set = function(_, value)
                            Questie.db.profile.trackerPolestarHighlight = value
                            TrackerUtils.WatchPolestar()
                        end,
                    },
                    showQuestLevels = {
                        type = "checkbox",
                        order = 2,
                        title = "Show Quest Level",
                        tooltip = "If checked, the Quest Level Tags for Quest Titles will show in the DeV’s Quest Tracker.",
                        width = "half",
                        enabled = function() return Questie.db.profile.trackerEnabled end,
                        get = function() return Questie.db.profile.trackerShowQuestLevel end,
                        set = function(_, value)
                            Questie.db.profile.trackerShowQuestLevel = value
                            QuestieTracker:Update()
                        end,
                    },
                    betaCounts = {
                        type = "checkbox", order = 2.31, title = "Quest counts on group headers",
                        width = "half", visible = Questie.IsForever == true,
                        get = function() return Questie.db.profile.betaCounts == true end,
                        set = function(_, value)
                            Questie.db.profile.betaCounts = value
                            QuestieTracker:Update()
                        end,
                    },
                    betaDifficulty = {
                        type = "checkbox", order = 2.32, title = "Quest difficulty tags",
                        width = "half", visible = Questie.IsForever == true,
                        get = function() return Questie.db.profile.betaDifficulty == true end,
                        set = function(_, value)
                            Questie.db.profile.betaDifficulty = value
                            QuestieTracker:Update()
                        end,
                    },
                    betaDistance = {
                        type = "checkbox", order = 2.33, title = "Distance and compass direction",
                        width = "half", visible = Questie.IsForever == true,
                        get = function() return Questie.db.profile.betaDistance == true end,
                        set = function(_, value)
                            Questie.db.profile.betaDistance = value
                            QuestieTracker:Update()
                        end,
                    },
                    betaGlow = {
                        type = "checkbox", order = 2.34, title = "Highlight changed objectives",
                        width = "half", visible = Questie.IsForever == true,
                        get = function() return Questie.db.profile.betaGlow == true end,
                        set = function(_, value)
                            Questie.db.profile.betaGlow = value
                            QuestieTracker:Update()
                        end,
                    },
                    showDungeonMarker = {
                        type = "checkbox",
                        order = 2.1,
                        title = "Show Dungeon Marker",
                        tooltip = "Show [D] on dungeon category names in the quest tracker.",
                        width = "half",
                        newline = true,
                        visible = Questie.IsForever == true,
                        get = function() return Questie.db.profile.trackerShowDungeonMarker end,
                        set = function(_, value)
                            Questie.db.profile.trackerShowDungeonMarker = value
                            QuestieTracker:Update()
                        end,
                    },
                    dungeonMarkerPosition = {
                        type = "dropdown",
                        order = 2.2,
                        title = "Dungeon Marker Position",
                        width = "half",
                        visible = Questie.IsForever == true,
                        options = function()
                            return {before = l10n("Before Name"), after = l10n("After Name")}
                        end,
                        enabled = function()
                            local profile = Questie.db.profile
                            return profile.trackerEnabled and profile.trackerShowDungeonMarker
                        end,
                        get = function() return Questie.db.profile.trackerDungeonMarkerPosition end,
                        set = function(key)
                            Questie.db.profile.trackerDungeonMarkerPosition = key
                            QuestieTracker:Update()
                        end,
                    },
                    listAchievementsFirst = {
                        type = "checkbox",
                        order = 4,
                        title = "List Achievements First",
                        tooltip = "If checked, the DeV’s Quest Tracker will list Achievements first then Quests.",
                        width = "half",
                        visible = Expansions.Current >= Expansions.Wotlk,
                        enabled = function() return Questie.db.profile.trackerEnabled end,
                        get = function() return Questie.db.profile.listAchievementsFirst end,
                        set = function(_, value)
                            Questie.db.profile.listAchievementsFirst = value
                            QuestieTracker:Update()
                        end,
                    },
                    group_shortcuts = {
                        type = "container",
                        order = 5,
                        title = "Shortcuts",
                        enabled = function() return Questie.db.profile.trackerEnabled end,
                        items = {
                            openQuestLog = {
                                type = "dropdown",
                                order = 5,
                                title = Expansions.Current >= Expansions.Wotlk and "Show Quest / Achievement" or "Show in Quest Log",
                                tooltip = Expansions.Current >= Expansions.Wotlk and "This shortcut will open the Quest Log with the clicked Quest selected or open Achievements with the clicked Achievement selected." or "This shortcut will open the Quest Log with the clicked Quest selected.",
                                width = "third",
                                newline = true,
                                options = _GetShortcuts,
                                enabled = function() return Questie.db.profile.trackerEnabled end,
                                get = function() return Questie.db.profile.trackerbindOpenQuestLog end,
                                set = function(key)
                                    TrackerShortcuts.Set("trackerbindOpenQuestLog", key)
                                end,
                            },
                            untrackQuest = {
                                type = "dropdown",
                                order = 6,
                                title = Expansions.Current >= Expansions.Wotlk and "Untrack" or "Untrack Quest",
                                tooltip = Expansions.Current >= Expansions.Wotlk and "This shortcut removes a Quest or an Achievement from the DeV’s Quest Tracker." or "This shortcut removes a Quest from the DeV’s Quest Tracker.",
                                width = "third",
                                options = _GetShortcuts,
                                enabled = function() return Questie.db.profile.trackerEnabled end,
                                get = function() return Questie.db.profile.trackerbindUntrack end,
                                set = function(key)
                                    TrackerShortcuts.Set("trackerbindUntrack", key)
                                end,
                            },
                            shareQuest = {
                                type = "dropdown",
                                order = 6.5,
                                title = "Share Quest",
                                tooltip = "This shortcut shares a Quest with your group.",
                                width = "third",
                                options = _GetShortcuts,
                                enabled = function() return Questie.db.profile.trackerEnabled end,
                                get = function() return Questie.db.profile.trackerbindShareQuest end,
                                set = function(key)
                                    TrackerShortcuts.Set("trackerbindShareQuest", key)
                                end,
                            },
                            setTomTom = {
                                type = "dropdown",
                                order = 6.6,
                                title = "Set |cFF54e33bTomTom|r Target",
                                tooltip = Expansions.Current >= Expansions.Wotlk
                                    and "This shortcut will set the TomTom arrow to point to either an NPC or the first incomplete Quest Objective (if location data is available).\n\nNOTE: This will not work with Achievements."
                                    or "This shortcut will set the TomTom arrow to point to either an NPC or the first incomplete Quest Objective (if location data is available).",
                                width = "third",
                                newline = true,
                                options = _GetShortcuts,
                                visible = TrackerUtils.IsTomTomAvailable(),
                                enabled = function() return Questie.db.profile.trackerEnabled end,
                                get = function() return Questie.db.profile.trackerbindSetTomTom end,
                                set = function(key)
                                    TrackerShortcuts.Set("trackerbindSetTomTom", key)
                                end,
                            },
                            pinQuest = {
                                type = "dropdown",
                                order = 6.7,
                                title = "Pin Quest to Top",
                                width = "third",
                                options = _GetShortcuts,
                                enabled = function() return Questie.db.profile.trackerEnabled end,
                                get = function() return Questie.db.profile.trackerbindPinQuest end,
                                set = function(key)
                                    TrackerShortcuts.Set("trackerbindPinQuest", key)
                                end,
                            },
                        },
                    },
                    group_objectives = {
                        type = "container",
                        order = 8,
                        title = "Objectives",
                        enabled = function() return Questie.db.profile.trackerEnabled end,
                        items = {
                            collapseCompletedQuests = {
                                type = "checkbox",
                                order = 2,
                                title = "Auto Minimize Completed Quests",
                                tooltip = "If checked, completed Quests will automatically minimize.",
                                width = "half",
                                enabled = function() return Questie.db.profile.trackerEnabled end,
                                get = function() return Questie.db.profile.collapseCompletedQuests end,
                                set = function(_, value)
                                    Questie.db.profile.collapseCompletedQuests = value
                                    if Questie.db.profile.collapseCompletedQuests == false then
                                        Questie.db.char.collapsedQuests = {}
                                    end
                                    QuestieTracker:Update()
                                end,
                            },
                            hideCompletedQuestObjectives = {
                                type = "checkbox",
                                order = 3,
                                title = "Hide Completed Quest Objectives",
                                tooltip = "If checked, completed Quest Objectives will automatically be removed from the DeV’s Quest Tracker.",
                                width = "half",
                                enabled = function() return Questie.db.profile.trackerEnabled end,
                                get = function() return Questie.db.profile.hideCompletedQuestObjectives end,
                                set = function(_, value)
                                    Questie.db.profile.hideCompletedQuestObjectives = value
                                    QuestieTracker:Update()
                                end,
                            },
                            hideCompletedAchieveObjectives = {
                                type = "checkbox",
                                order = 4,
                                title = "Hide Completed Achieve Objectives",
                                tooltip = "If checked, completed Achievement Objectives will automatically be removed from the DeV’s Quest Tracker.",
                                width = "half",
                                visible = Expansions.Current >= Expansions.Wotlk,
                                enabled = function() return Questie.db.profile.trackerEnabled end,
                                get = function() return Questie.db.profile.hideCompletedAchieveObjectives end,
                                set = function(_, value)
                                    Questie.db.profile.hideCompletedAchieveObjectives = value
                                    QuestieTracker:Update()
                                end,
                            },
                            colorObjectives = {
                                type = "dropdown",
                                order = 5,
                                title = "Objective Color",
                                tooltip = "Change the color of Objectives in the DeV’s Quest Tracker by how complete they are.\n\nNOTE: The Minimalistic option will not display the \"Blizzard Completion Text\" and just label the Quest as either \"Quest Complete!\" or \"Quest Failed!\".",
                                width = "half",
                                newline = true,
                                options = _GetObjectiveColors,
                                enabled = function() return Questie.db.profile.trackerEnabled end,
                                get = function() return Questie.db.profile.trackerColorObjectives end,
                                set = function(key)
                                    Questie.db.profile.trackerColorObjectives = key
                                    QuestieTracker:Update()
                                end,
                            },
                            hideBlizzardCompletionText = {
                                type = "checkbox",
                                order = 6,
                                title = "Hide Blizzard Completion Text",
                                tooltip = "If checked, Blizzard Completion Text will be hidden for completed Quests and instead show the old DeV’s Quest Tracker tags: \"Quest Complete!\" or \"Quest Failed!\"",
                                width = "half",
                                enabled = function()
                                    return Questie.db.profile.trackerEnabled and Questie.db.profile.trackerColorObjectives ~= "minimal"
                                end,
                                get = function() return Questie.db.profile.hideBlizzardCompletionText end,
                                set = function(_, value)
                                    Questie.db.profile.hideBlizzardCompletionText = value
                                    if Questie.db.profile.hideBlizzardCompletionText == false then
                                        Questie.db.char.collapsedQuests = {}
                                    end
                                    QuestieTracker:Update()
                                end,
                            },
                            combatCategoryToggles = {
                                type = "checkbox",
                                order = 9,
                                title = "Combat Category Toggles (Beta)",
                                tooltip = "Expand or collapse tracker categories during combat when possible. The tracker's quest-item buttons dim and cannot be clicked until combat ends.",
                                width = "half",
                                visible = Questie.IsForever == true,
                                enabled = function() return Questie.db.profile.trackerEnabled and not InCombatLockdown() end,
                                get = function() return Questie.db.profile.trackerCombatCategoryToggles end,
                                set = function(_, value)
                                    Questie.db.profile.trackerCombatCategoryToggles = value
                                    QuestieTracker:Update()
                                end,
                            },
                        },
                    },
                },
            },
            group_quest_list = {
                type = "container", order = 3.4, title = "Quest list",
                items = {
                    grouping = {
                        type = "dropdown", order = 1, width = "half", title = "Group quests",
                        options = { zone = "By zone", list = "One list" }, sortOrder = { "zone", "list" },
                        enabled = _TrackerEnabled, get = _Grouping,
                        set = function(group) _SetSort(group, _SortKey()) end,
                    },
                    sortBy = {
                        type = "dropdown", order = 2, width = "half", title = "Sort by",
                        options = function()
                            local options = { distance = "Distance", level = "Level" }
                            if _Grouping() == "list" then
                                options.progress, options.accepted = "Progress", "Date accepted"
                            end
                            return options
                        end,
                        sortOrder = { "distance", "level", "progress", "accepted" },
                        enabled = _TrackerEnabled, get = _SortKey,
                        set = function(key) _SetSort(_Grouping(), key) end,
                    },
                    direction = {
                        type = "dropdown", order = 3, width = "half", title = "Direction",
                        options = function()
                            local mode = sortModes[_SortKey()]
                            return { forward = mode.forward, reverse = mode.reverse }
                        end,
                        sortOrder = { "forward", "reverse" },
                        enabled = function() return _TrackerEnabled() and Questie.db.profile.trackerSortObjectives ~= "byZone" end,
                        get = function()
                            return (Questie.db.profile.trackerSortObjectives or ""):match("Reversed$") and "reverse" or "forward"
                        end,
                        set = function(direction) _SetSort(_Grouping(), _SortKey(), direction) end,
                    },
                    autoOpenCurrentZone = {
                        type = "checkbox", order = 4, width = "half", title = "Auto-open current zone",
                        tooltip = "Requires By zone. Manually opened groups stay open when you change zones.",
                        enabled = function() return _TrackerEnabled() and TrackerUtils.UsesQuestZoneGrouping() end,
                        get = function() return Questie.db.profile.trackerAutoOpenCurrentZone end,
                        set = function(_, value)
                            Questie.db.profile.trackerAutoOpenCurrentZone = value
                            QuestieCombatQueue:Queue(function() QuestieTracker:Update() end)
                        end,
                    },
                },
            },
            group_category_order = {
                type = "container",
                order = 3.5,
                title = "Category order - tracker & map",
                items = {
                    dragCategories = {
                        type = "checkbox", order = 1, width = "full",
                        title = "Allow Shift-drag on tracker group headers",
                        tooltip = "Hold Shift and drag a dungeon or zone header within its category type.",
                        get = function() return Questie.db.profile.trackerReorderCategoriesOnDrag end,
                        set = function(_, value) Questie.db.profile.trackerReorderCategoriesOnDrag = value end,
                    },
                    category = {
                        type = "reorderList", order = 2, width = "full",
                        title = "Drag rows to reorder",
                        tooltip = "Drag a row up or down to change where that category appears in the tracker and quest log.",
                        get = TrackerCategoryOrder.GetTypeOrder,
                        set = function(order)
                            TrackerCategoryOrder.SetTypeOrder(order)
                            _RefreshCategoryOrder()
                        end,
                        options = TrackerCategoryOrder.GetTypeLabels,
                    },
                    resetOrder = {
                        type = "button", order = 5, width = "full",
                        title = "Restore Default Order", btnLabel = "Restore Default Order",
                        tooltip = "Reset to Completed Quests, Pinned Quests, dungeons A-Z, then other categories A-Z.",
                        func = function()
                            TrackerCategoryOrder.Reset()
                            _RefreshCategoryOrder()
                        end,
                    },
                    savePreset = {
                        type = "textbox", order = 6, width = "full",
                        title = "Save Order as Preset",
                        tooltip = "Enter a name and press Enter to save the current order. An existing name is updated.",
                        textBoxCharLimit = 60,
                        get = function() return "" end,
                        set = function(name)
                            name = name:match("^%s*(.-)%s*$")
                            if name == "" then return end
                            TrackerCategoryOrder.SavePreset(name)
                            selectedCategoryPreset = name
                        end,
                    },
                    preset = {
                        type = "dropdown", order = 7, width = "full",
                        title = "Saved Category Order",
                        get = function() return selectedCategoryPreset end,
                        set = function(key) selectedCategoryPreset = key end,
                        options = _CategoryPresetOptions,
                    },
                    loadPreset = {
                        type = "button", order = 8, width = "full",
                        title = "Apply Preset", btnLabel = "Apply Preset",
                        enabled = function()
                            return selectedCategoryPreset and Questie.db.profile.trackerCategoryPresets[selectedCategoryPreset] ~= nil
                        end,
                        func = function()
                            TrackerCategoryOrder.LoadPreset(selectedCategoryPreset)
                            _RefreshCategoryOrder()
                        end,
                    },
                },
            },
            group_visibility = {
                type = "container", order = 2.91, title = "Visibility",
                items = {
                    combat = _VisibilityOption("Combat", "In combat", 1),
                    instances = _VisibilityOption("Instances", "In instances", 2),
                },
            },
            group_completed = {
                type = "container", order = 2.92, title = "Completed quests",
                items = {
                    display = {
                        type = "dropdown", order = 1, width = "half", title = "Display",
                        options = { separate = "Separate group", original = "In original group", hidden = "Hidden" },
                        sortOrder = { "separate", "original", "hidden" }, enabled = _TrackerEnabled,
                        get = function()
                            local profile = Questie.db.profile
                            if not profile.trackerShowCompleteQuests then return "hidden" end
                            return profile.trackerGroupCompletedQuests and "separate" or "original"
                        end,
                        set = function(value)
                            local profile = Questie.db.profile
                            profile.trackerShowCompleteQuests = value ~= "hidden"
                            if value ~= "hidden" then profile.trackerGroupCompletedQuests = value == "separate" end
                            QuestieTracker:Update()
                        end,
                    },
                },
            },
            group_mouse = {
                type = "container", order = 2.93, title = "Mouse interaction",
                items = {
                    dimOnHover = {
                        type = "checkbox", order = 1, width = "full", title = "Dim other quests on hover",
                        tooltip = "Leave off to keep every quest at full brightness.",
                        enabled = _TrackerEnabled,
                        get = function() return not Questie.db.profile.trackerDisableHoverFade end,
                        set = function(_, value) Questie.db.profile.trackerDisableHoverFade = not value end,
                    },
                },
            },
            group_tracker_window = {
                type = "container",
                order = 4,
                title = "Tracker Window Options",
                enabled = function() return Questie.db.profile.trackerEnabled end,
                items = {
                    hideInPetBattles = {
                        type = "checkbox",
                        order = 5,
                        title = "Hide In Pet Battles",
                        tooltip = "If checked, the DeV’s Quest Tracker will automatically be hidden when entering a pet battle.",
                        width = "half",
                        visible = Expansions.Current >= Expansions.MoP,
                        enabled = function() return Questie.db.profile.trackerEnabled end,
                        get = function() return Questie.db.profile.hideTrackerInPetBattles end,
                        set = function(_, value)
                            Questie.db.profile.hideTrackerInPetBattles = value
                            toggleTrackerVisibility(value, function()
                                return (C_PetBattles and C_PetBattles.IsInBattle and C_PetBattles.IsInBattle()) or false
                            end)
                        end,
                    },
                    fadeMinMaxButtons = {
                        type = "checkbox",
                        order = 6,
                        title = "Fade Min/Max Buttons",
                        tooltip = "If checked, the Minimize and Maximize Buttons will fade and become transparent when not in use.",
                        width = "half",
                        enabled = function() return Questie.db.profile.trackerEnabled end,
                        get = function() return Questie.db.profile.trackerFadeMinMaxButtons end,
                        set = function(_, value)
                            Questie.db.profile.trackerFadeMinMaxButtons = value
                            if value == true then
                                local fadeTicker
                                local fadeTickerValue = 1
                                fadeTicker = C_Timer.NewTicker(0.02, function()
                                    if fadeTickerValue <= 1 then
                                        fadeTickerValue = fadeTickerValue - 0.05

                                        if fadeTickerValue < 0 then
                                            fadeTickerValue = 0
                                            fadeTicker:Cancel()
                                        end

                                        if Questie.db.char.isTrackerExpanded then
                                            TrackerLinePool.SetAllExpandQuestAlpha(fadeTickerValue)
                                        end
                                    else
                                        fadeTickerValue:Cancel()
                                        TrackerLinePool.SetAllExpandQuestAlpha(0)
                                    end
                                end)
                            else
                                TrackerLinePool.SetAllExpandQuestAlpha(1)
                            end
                            QuestieTracker:Update()
                        end,
                    },
                    fadeQuestItemButtons = {
                        type = "checkbox",
                        order = 7,
                        title = "Fade Quest Item Buttons",
                        tooltip = "If checked, the Quest Item Buttons will fade and become transparent when not in use.",
                        width = "half",
                        enabled = function() return Questie.db.profile.trackerEnabled end,
                        get = function() return Questie.db.profile.trackerFadeQuestItemButtons end,
                        set = function(_, value)
                            Questie.db.profile.trackerFadeQuestItemButtons = value
                            if value == true then
                                local fadeTicker
                                local fadeTickerValue = 1
                                fadeTicker = C_Timer.NewTicker(0.02, function()
                                    if fadeTickerValue <= 1 then
                                        fadeTickerValue = fadeTickerValue - 0.05

                                        if fadeTickerValue < 0 then
                                            fadeTickerValue = 0
                                            fadeTicker:Cancel()
                                        end

                                        if Questie.db.char.isTrackerExpanded then
                                            TrackerLinePool.SetAllItemButtonAlpha(fadeTickerValue)
                                        end
                                    else
                                        fadeTickerValue:Cancel()
                                        TrackerLinePool.SetAllItemButtonAlpha(0)
                                    end
                                end)
                            else
                                TrackerLinePool.SetAllItemButtonAlpha(1)
                            end
                            QuestieTracker:Update()
                        end,
                    },
                    showQuestFocusButtons = {
                        type = "checkbox",
                        order = 7.1,
                        width = "half",
                        title = "Show Quest Focus Buttons",
                        tooltip = Questie.IsForever and "Click a quest icon to select or deselect it. Ctrl-click to pin or unpin it. Shift-click to select it and start a route with your preferred navigation addon."
                            or "If checked, a round button in front of each Quest lets you focus or unfocus the Quest on the map.",
                        enabled = function() return Questie.db.profile.trackerEnabled end,
                        get = function() return Questie.db.profile.trackerShowQuestFocusButtons end,
                        set = function(_, value)
                            Questie.db.profile.trackerShowQuestFocusButtons = value
                            QuestieTracker:Update()
                        end
                    },
                    showPlayButtons = {
                        type = "checkbox",
                        order = 7.3,
                        width = "half",
                        title = "Show Play Buttons",
                        tooltip = "If checked, a button in front of each Quest plays its voice-over from VoiceOver or Spoken.",
                        visible = TrackerUtils:IsVoiceOverLoaded() or TrackerUtils:IsSpokenLoaded(),
                        enabled = function() return Questie.db.profile.trackerEnabled end,
                        get = function() return Questie.db.profile.trackerShowPlayButtons end,
                        set = function(_, value)
                            Questie.db.profile.trackerShowPlayButtons = value
                            QuestieTracker:Update()
                        end
                    },
                    fadeQuestFocusButtons = {
                        type = "checkbox",
                        order = 7.2,
                        width = "half",
                        title = "Fade Quest Focus Buttons",
                        tooltip = "If checked, the Quest Focus Buttons will fade and become transparent when not in use.",
                        enabled = function() return (Questie.db.profile.trackerEnabled) and (Questie.db.profile.trackerShowQuestFocusButtons) end,
                        get = function() return Questie.db.profile.trackerFadeQuestFocusButtons end,
                        set = function(_, value)
                            Questie.db.profile.trackerFadeQuestFocusButtons = value
                            TrackerLinePool.SetAllQuestFocusAlpha(value and 0 or 1)
                            QuestieTracker:Update()
                        end
                    },
                    questFocusButtonScale = {
                        type = "slider",
                        order = 7.4,
                        width = "half",
                        title = "Quest Focus Button Size",
                        tooltip = "Changes the size of the round focus buttons beside quest titles.",
                        min = 50,
                        max = 200,
                        step = 5,
                        enabled = function() return Questie.db.profile.trackerEnabled end,
                        get = function() return Questie.db.profile.trackerQuestFocusButtonScale end,
                        set = function(_, value)
                            Questie.db.profile.trackerQuestFocusButtonScale = value
                            QuestieCombatQueue:Queue(function() QuestieTracker:Update() end)
                        end,
                    },
                    hideSizer = {
                        type = "checkbox",
                        order = 9,
                        title = "Hide Tracker Sizer",
                        tooltip = "If checked, the DeV’s Quest Tracker Sizer that appears in the bottom or top right hand corner will be hidden.",
                        width = "half",
                        newline = true,
                        enabled = function() return Questie.db.profile.trackerEnabled end,
                        get = function() return Questie.db.profile.sizerHidden end,
                        set = function(_, value)
                            Questie.db.profile.sizerHidden = value
                            QuestieTracker:UpdateFormatting()
                        end,
                    },
                    lockTracker = {
                        type = "checkbox",
                        order = 10,
                        title = "Lock Tracker",
                        tooltip = "If checked, the DeV’s Quest Tracker is locked and you need to hold CTRL when you want to move it.",
                        width = "half",
                        enabled = function() return Questie.db.profile.trackerEnabled end,
                        get = function() return Questie.db.profile.trackerLocked end,
                        set = function(_, value)
                            Questie.db.profile.trackerLocked = value
                            TrackerBaseFrame:Update()
                        end,
                    },
                    stickyDurabilityFrame = {
                        type = "checkbox",
                        order = 11,
                        title = "Sticky Durability Frame",
                        tooltip = "If checked, the durability frame will be placed on the left or right side of the DeV’s Quest Tracker depending on where the Tracker is placed on your screen.",
                        width = "half",
                        enabled = function() return Questie.db.profile.trackerEnabled end,
                        get = function() return Questie.db.profile.stickyDurabilityFrame end,
                        set = function(_, value)
                            Questie.db.profile.stickyDurabilityFrame = value
                            if value == false then
                                QuestieTracker:ResetDurabilityFrame()
                            end
                            QuestieTracker:Update()
                        end,
                    },
                    stickyVoiceOverFrame = {
                        type = "checkbox",
                        order = 12,
                        title = "Sticky VoiceOver Frame",
                        tooltip = "If checked, the VoiceOver talking head / sound queue frame will be placed on the left or right side of the DeV’s Quest Tracker depending on where the Tracker is placed on your screen.",
                        width = "half",
                        visible = TrackerUtils:IsVoiceOverLoaded(),
                        enabled = function() return Questie.db.profile.trackerEnabled end,
                        get = function() return Questie.db.profile.stickyVoiceOverFrame end,
                        set = function(_, value)
                            Questie.db.profile.stickyVoiceOverFrame = value
                            if value == false then
                                QuestieTracker:ResetVoiceOverFrame()
                            end
                            QuestieTracker:Update()
                        end,
                    },
                    trackerSetpoint = {
                        type = "dropdown",
                        order = 14,
                        title = "Tracker Growth Direction",
                        tooltip = "This determines the direction in which the DeV’s Quest Tracker grows when you add or remove Quests. For example, if you use the \"Up & Right\" option then the ideal place for the Tracker should be in the lower left-hand corner of your screen. This allows the \"Sizer Mode: Auto\" to push the Tracker Height and Width \"Up & Right\" so the Tracker doesn't inadvertently cover up elements of your UI.",
                        width = "half",
                        newline = true,
                        options = _GetGrowthDirections,
                        enabled = function() return Questie.db.profile.trackerEnabled end,
                        get = function() return Questie.db.profile.trackerSetpoint end,
                        set = function(key)
                            Questie.db.profile.trackerSetpoint = key
                            QuestieTracker:ResetLocation()
                            QuestieTracker:Update()
                        end,
                    },
                    questPadding = {
                        type = "slider",
                        order = 14.1,
                        title = "Padding Between Quests",
                        tooltip = "The amount of padding between Quests in the DeV’s Quest Tracker.\n\nNOTE: Changing this setting while in Sizer Manual Mode will reset the Sizer back to Auto Mode",
                        width = "half",
                        min = 2,
                        max = 15,
                        step = 1,
                        enabled = function() return Questie.db.profile.trackerEnabled end,
                        get = function() return Questie.db.profile.trackerQuestPadding end,
                        set = function(_, value)
                            Questie.db.profile.trackerQuestPadding = value
                            local trackerHeightByManual = Questie.db.profile.TrackerHeight
                            if IsMouseButtonDown("LeftButton") and trackerHeightByManual == 0 then
                                QuestieTracker:Update()
                            elseif IsMouseButtonDown("LeftButton") and trackerHeightByManual > 0 then
                                Questie.db.profile.TrackerWidth = 0
                                Questie.db.profile.TrackerHeight = 0
                                QuestieTracker:Update()
                            end
                        end,
                    },
                    trackerHeightRatio = {
                        type = "slider",
                        order = 15,
                        title = "Tracker Height Ratio",
                        tooltip = "The height of the DeV’s Quest Tracker based on percentage of usable screen height. A setting of 100 percent would make the Tracker fill the players entire screen height.\n\nNOTE: This setting only applies while in Sizer Mode: Auto",
                        width = "half",
                        newline = true,
                        min = 20,
                        max = 100,
                        step = 1,
                        enabled = function() return Questie.db.profile.trackerEnabled end,
                        get = function() return Questie.db.profile.trackerHeightRatio * 100 end,
                        set = function(_, value, mouseDown)
                            Questie.db.profile.trackerHeightRatio = value / 100
                            if mouseDown and Questie.db.profile.TrackerHeight == 0 then
                                TrackerBaseFrame.isSizing = true
                                Questie.db.profile.trackerBackdropEnabled = true
                                Questie.db.profile.trackerBorderEnabled = true
                                Questie.db.profile.trackerBackdropFader = false
                                QuestieTracker:UpdateFormatting()
                            else
                                TrackerBaseFrame.isSizing = false
                                Questie.db.profile.trackerBackdropEnabled = Questie.db.profile.currentBackdropEnabled
                                Questie.db.profile.trackerBorderEnabled = Questie.db.profile.currentBorderEnabled
                                Questie.db.profile.trackerBackdropFader = Questie.db.profile.currentBackdropFader
                                QuestieTracker:UpdateFormatting()
                            end
                        end,
                    },
                    trackerWidthRatio = {
                        type = "slider",
                        order = 16,
                        title = "Tracker Width Ratio",
                        tooltip = "The width of the DeV’s Quest Tracker based on percentage of usable screen width. A setting of 100 percent would make the Tracker fill the players entire screen width.\n\nNOTE: This setting only applies while in Sizer Mode: Auto",
                        width = "half",
                        min = 5,
                        max = 100,
                        step = 1,
                        enabled = function() return Questie.db.profile.trackerEnabled end,
                        get = function() return Questie.db.profile.trackerWidthRatio * 100 end,
                        set = function(_, value, mouseDown)
                            Questie.db.profile.trackerWidthRatio = value / 100
                            if mouseDown and Questie.db.profile.TrackerWidth == 0 then
                                TrackerBaseFrame.isSizing = true
                                Questie.db.profile.trackerBackdropEnabled = true
                                Questie.db.profile.trackerBorderEnabled = true
                                Questie.db.profile.trackerBackdropFader = false
                                QuestieTracker:UpdateFormatting()
                            else
                                TrackerBaseFrame.isSizing = false
                                Questie.db.profile.trackerBackdropEnabled = Questie.db.profile.currentBackdropEnabled
                                Questie.db.profile.trackerBorderEnabled = Questie.db.profile.currentBorderEnabled
                                Questie.db.profile.trackerBackdropFader = Questie.db.profile.currentBackdropFader
                                QuestieTracker:UpdateFormatting()
                            end
                        end,
                    },
                    group_header = {
                        type = "container",
                        order = 17,
                        title = "Tracker Header",
                        enabled = function() return Questie.db.profile.trackerEnabled end,
                        items = {
                            enableHeader = {
                                type = "checkbox",
                                order = 1,
                                title = "Enable Tracker Header",
                                tooltip = "If checked, the Tracker Header with the number of active quests and the DeV’s Quest Tracker Icon will be permanently visible.\n\nWhen this is disabled the DeV’s Quest Tracker Icon will fade in while your mouse is over the Tracker.",
                                width = "half",
                                enabled = function() return Questie.db.profile.trackerEnabled end,
                                get = function() return Questie.db.profile.trackerHeaderEnabled end,
                                set = function(_, value)
                                    Questie.db.profile.trackerHeaderEnabled = value
                                    QuestieTracker:UpdateFormatting()
                                end,
                            },
                            moveHeaderToBottom = {
                                type = "checkbox",
                                order = 2,
                                title = "Show Tracker Header At The Bottom",
                                tooltip = "If checked, the Tracker Header and/or the DeV’s Quest Tracker Icon will be moved to the bottom of the DeV’s Quest Tracker and the sizer to the top.",
                                width = "half",
                                enabled = function() return Questie.db.profile.trackerEnabled end,
                                get = function() return Questie.db.profile.moveHeaderToBottom end,
                                set = function(_, value)
                                    Questie.db.profile.moveHeaderToBottom = value
                                    QuestieTracker:UpdateFormatting()
                                end,
                            },
                            classicHeaderTheme = {
                                type = "checkbox",
                                order = 4,
                                title = "Classic Header Theme",
                                tooltip = "Uses the Blizzard objective tracker header artwork and shows a collapse button on the right.",
                                width = "half",
                                enabled = function()
                                    return Questie.db.profile.trackerEnabled and (Questie.db.profile.trackerHeaderEnabled or Questie.db.profile.alwaysShowTracker)
                                end,
                                get = function() return Questie.db.profile.trackerClassicHeaderTheme end,
                                set = function(_, value)
                                    Questie.db.profile.trackerClassicHeaderTheme = value
                                    QuestieTracker:UpdateFormatting()
                                end,
                            },
                            hideClassicHeaderIcon = {
                                type = "checkbox",
                                order = 5,
                                title = "Hide Classic Header Question Mark",
                                tooltip = "Hides the question mark beside the title when using the Classic Header Theme.",
                                width = "half",
                                enabled = function()
                                    local profile = Questie.db.profile
                                    return profile.trackerEnabled and profile.trackerClassicHeaderTheme
                                        and (profile.trackerHeaderEnabled or profile.alwaysShowTracker)
                                end,
                                get = function() return Questie.db.profile.trackerHideClassicHeaderIcon end,
                                set = function(_, value)
                                    Questie.db.profile.trackerHideClassicHeaderIcon = value
                                    QuestieTracker:UpdateFormatting()
                                end,
                            },
                            fadeHeaderOptionsButton = {
                                type = "checkbox",
                                order = 6,
                                title = "Fade DeV’s Quest Tracker Options Button",
                                tooltip = "Fades the question mark until you move the mouse over the tracker header.",
                                width = "half",
                                enabled = function()
                                    local profile = Questie.db.profile
                                    return profile.trackerEnabled and (profile.trackerHeaderEnabled or profile.alwaysShowTracker)
                                        and not (profile.trackerClassicHeaderTheme and profile.trackerHideClassicHeaderIcon)
                                end,
                                get = function() return Questie.db.profile.trackerFadeHeaderOptionsButton end,
                                set = function(_, value)
                                    Questie.db.profile.trackerFadeHeaderOptionsButton = value
                                    QuestieTracker:UpdateFormatting()
                                end,
                            },
                            alwaysShowTracker = {
                                type = "checkbox",
                                order = 3,
                                title = "Show Header For Empty Tracker",
                                tooltip = "If checked, the Tracker Header will be visible even when no quests are being tracked versus the Tracker being hidden completely.",
                                width = "half",
                                enabled = function() return Questie.db.profile.trackerEnabled end,
                                get = function() return Questie.db.profile.alwaysShowTracker end,
                                set = function(_, value)
                                    Questie.db.profile.alwaysShowTracker = value
                                    if (Questie.db.profile.alwaysShowTracker == true) and (Questie.db.char.isTrackerExpanded == false) then
                                        Questie.db.char.isTrackerExpanded = true
                                        QuestieTracker:Update()
                                    end
                                    QuestieTracker:UpdateFormatting()
                                end,
                            },
                        },
                    },
                    group_background = {
                        type = "container",
                        order = 18,
                        title = "Tracker Background",
                        enabled = function() return Questie.db.profile.trackerEnabled end,
                        items = {
                            enableBackground = {
                                type = "checkbox",
                                order = 1,
                                title = "Enable Background",
                                tooltip = "If checked, the DeV’s Quest Tracker Background becomes visible.",
                                width = "half",
                                enabled = function() return Questie.db.profile.trackerEnabled end,
                                get = function() return Questie.db.profile.trackerBackdropEnabled end,
                                set = function(_, value)
                                    Questie.db.profile.trackerBackdropEnabled = value
                                    Questie.db.profile.currentBackdropEnabled = value

                                    if value == true and not Questie.db.profile.trackerBackdropFader then
                                        local c = Questie.db.profile.trackerBackdropColor
                                        TrackerBaseFrame.baseFrame:SetBackdropColor(c.r, c.g, c.b, c.a)
                                    else
                                        TrackerBaseFrame.baseFrame:SetBackdropColor(0, 0, 0, 0)
                                    end
                                    QuestieTracker:UpdateFormatting()
                                end,
                            },
                            enableBorder = {
                                type = "checkbox",
                                order = 2,
                                title = "Enable Border",
                                tooltip = "If checked, the DeV’s Quest Tracker Border becomes visible.",
                                width = "half",
                                enabled = function()
                                    return Questie.db.profile.trackerEnabled and Questie.db.profile.trackerBackdropEnabled
                                end,
                                get = function() return Questie.db.profile.trackerBorderEnabled end,
                                set = function(_, value)
                                    Questie.db.profile.trackerBorderEnabled = value
                                    Questie.db.profile.currentBorderEnabled = value

                                    if value == true and not Questie.db.profile.trackerBackdropFader then
                                        local c = Questie.db.profile.trackerBackdropColor
                                        TrackerBaseFrame.baseFrame:SetBackdropBorderColor(1, 1, 1, c.a)
                                    else
                                        TrackerBaseFrame.baseFrame:SetBackdropBorderColor(1, 1, 1, 0)
                                    end
                                    QuestieTracker:UpdateFormatting()
                                end,
                            },
                            fadeTrackerBackdrop = {
                                type = "checkbox",
                                order = 3,
                                title = "Fade Background",
                                tooltip = "If checked, the DeV’s Quest Tracker background and border (if enabled) will fade and become transparent when not in use.",
                                width = "half",
                                enabled = function()
                                    return Questie.db.profile.trackerEnabled and Questie.db.profile.trackerBackdropEnabled
                                end,
                                get = function() return Questie.db.profile.trackerBackdropFader end,
                                set = function(_, value)
                                    Questie.db.profile.trackerBackdropFader = value
                                    Questie.db.profile.currentBackdropFader = value

                                    if value == true then
                                        startFadeTicker()
                                    end
                                    QuestieTracker:UpdateFormatting()
                                end,
                            },
                            trackerBackdropColor = {
                                type = "colorPicker",
                                order = 4,
                                title = "Background Color",
                                tooltip = "Choose the color for the DeV’s Quest Tracker background.",
                                width = "half",
                                hasOpacity = true,
                                enabled = function()
                                    return Questie.db.profile.trackerEnabled and Questie.db.profile.trackerBackdropEnabled
                                end,
                                get = function()
                                    local c = Questie.db.profile.trackerBackdropColor
                                    return c.r, c.g, c.b, c.a
                                end,
                                set = function(r, g, b, a)
                                    Questie.db.profile.trackerBackdropColor = { r = r, g = g, b = b, a = a }
                                    if Questie.db.profile.trackerBackdropEnabled then
                                        TrackerBaseFrame.baseFrame:SetBackdropColor(r, g, b, a)
                                    end

                                    if Questie.db.profile.trackerBorderEnabled then
                                        TrackerBaseFrame.baseFrame:SetBackdropBorderColor(1, 1, 1, a)
                                    end

                                    if Questie.db.profile.trackerBackdropFader then
                                        debounceFadeTicker()
                                    end
                                end,
                            },
                        },
                    },
                },
            },
            group_fonts = {
                type = "container",
                order = 5,
                title = "Font Options",
                enabled = function() return Questie.db.profile.trackerEnabled end,
                items = {
                    fontSizeHeader = {
                        type = "slider",
                        order = 1,
                        title = "Font Size for Active Quests Header",
                        tooltip = "The font size used for the Active Quests Header.",
                        width = 0.55,
                        min = 8,
                        max = 26,
                        step = 1,
                        enabled = function()
                            return Questie.db.profile.trackerEnabled and Questie.db.profile.trackerHeaderEnabled
                        end,
                        get = function() return Questie.db.profile.trackerFontSizeHeader end,
                        set = function(_, value)
                            Questie.db.profile.trackerFontSizeHeader = value
                            QuestieTracker:Update()
                        end,
                    },
                    fontHeader = {
                        type = "fontDropdown",
                        order = 2,
                        title = "Font for Active Quests Header",
                        tooltip = "The font used for the Active Quests Header.",
                        width = 0.44,
                        fonts = SharedMedia:HashTable("font"),
                        enabled = function()
                            return Questie.db.profile.trackerEnabled and Questie.db.profile.trackerHeaderEnabled
                        end,
                        get = function() return Questie.db.profile.trackerFontHeader or "Friz Quadrata TT" end,
                        set = function(val)
                            Questie.db.profile.trackerFontHeader = val
                            QuestieTracker:Update()
                        end,
                    },
                    fontSizeZone = {
                        type = "slider",
                        order = 3,
                        title = "Font Size for Zone Names",
                        tooltip = "The font size used for zone names.",
                        width = 0.55,
                        min = 8,
                        max = 26,
                        step = 1,
                        enabled = function() return Questie.db.profile.trackerEnabled end,
                        get = function() return Questie.db.profile.trackerFontSizeZone end,
                        set = function(_, value)
                            Questie.db.profile.trackerFontSizeZone = value
                            QuestieTracker:Update()
                        end,
                    },
                    fontZone = {
                        type = "fontDropdown",
                        order = 4,
                        title = "Font for Zone Names",
                        tooltip = "The font used for zone names.",
                        width = 0.44,
                        fonts = SharedMedia:HashTable("font"),
                        enabled = function() return Questie.db.profile.trackerEnabled end,
                        get = function() return Questie.db.profile.trackerFontZone or "Friz Quadrata TT" end,
                        set = function(val)
                            Questie.db.profile.trackerFontZone = val
                            QuestieTracker:Update()
                        end,
                    },
                    fontSizeQuest = {
                        type = "slider",
                        order = 5,
                        title = "Font Size for Quest Titles",
                        tooltip = "The font size used for Quest Titles.\n\nNOTE: Objective font size will auto adjust to less than or equal to Quest font size. This is necessary to avoid any text collisions and formatting abnormalities.",
                        width = 0.55,
                        min = 8,
                        max = 26,
                        step = 1,
                        enabled = function() return Questie.db.profile.trackerEnabled end,
                        get = function() return Questie.db.profile.trackerFontSizeQuest end,
                        set = function(_, value)
                            Questie.db.profile.trackerFontSizeQuest = value
                            QuestieTracker:Update()
                        end,
                    },
                    fontQuest = {
                        type = "fontDropdown",
                        order = 6,
                        title = "Font for Quest Titles",
                        tooltip = "The font used for Quest Titles.",
                        width = 0.44,
                        fonts = SharedMedia:HashTable("font"),
                        enabled = function() return Questie.db.profile.trackerEnabled end,
                        get = function() return Questie.db.profile.trackerFontQuest or "Friz Quadrata TT" end,
                        set = function(val)
                            Questie.db.profile.trackerFontQuest = val
                            QuestieTracker:Update()
                        end,
                    },
                    fontSizeObjective = {
                        type = "slider",
                        order = 7,
                        title = "Font Size for Objectives",
                        tooltip = "The font size used for Objectives.\n\nNOTE: Objective font size will auto adjust to less than or equal to Quest font size. This is necessary to avoid any text collisions and formatting abnormalities.",
                        width = 0.55,
                        min = 8,
                        max = 26,
                        step = 1,
                        enabled = function() return Questie.db.profile.trackerEnabled end,
                        get = function() return Questie.db.profile.trackerFontSizeObjective end,
                        set = function(_, value)
                            Questie.db.profile.trackerFontSizeObjective = value
                            QuestieTracker:Update()
                        end,
                    },
                    fontObjective = {
                        type = "fontDropdown",
                        order = 8,
                        title = "Font for Objectives",
                        tooltip = "The font used for Objectives.",
                        width = 0.44,
                        fonts = SharedMedia:HashTable("font"),
                        enabled = function() return Questie.db.profile.trackerEnabled end,
                        get = function() return Questie.db.profile.trackerFontObjective or "Friz Quadrata TT" end,
                        set = function(val)
                            Questie.db.profile.trackerFontObjective = val
                            QuestieTracker:Update()
                        end,
                    },
                    fontOutline = {
                        type = "dropdown",
                        order = 9,
                        title = "Outline for Zones, Titles, and Objectives",
                        tooltip = "The outline used for Quest Zones, Titles, and Objectives in the DeV’s Quest Tracker.",
                        width = "half",
                        options = {
                            [""] = NONE,
                            ["OUTLINE"] = SELF_HIGHLIGHT_MODE_OUTLINE,
                        },
                        enabled = function() return Questie.db.profile.trackerEnabled end,
                        get = function() return Questie.db.profile.trackerFontOutline end,
                        set = function(val)
                            Questie.db.profile.trackerFontOutline = val
                            QuestieTracker:Update()
                        end,
                    },
                },
            },
        },
    }
    local items = tab.items
    local quests = items.group_quests.items
    local window = items.group_tracker_window.items
    items.group_shortcuts, quests.group_shortcuts = quests.group_shortcuts, nil
    items.group_objectives, quests.group_objectives = quests.group_objectives, nil
    items.group_header, window.group_header = window.group_header, nil
    items.group_background, window.group_background = window.group_background, nil
    items.group_shortcuts.order = 3.1
    items.group_objectives.order = 3.2
    items.group_header.order = 4.1
    items.group_background.order = 4.2
    items.group_tracker_window.title = "Tracker layout and behavior"
    items.group_fonts.title = "Fonts"
    if Questie.IsForever then
        -- Swap active values so all layout paths, including wrapped lines and item buttons,
        -- use the same metrics and the ordinary sliders edit the selected mode.
        window.compact = {
            type = "checkbox", order = 14.01, width = "half", title = "Compact tracker",
            tooltip = "Adjust Padding Between Quests and Fonts separately for each mode. Switching back restores your previous layout.",
            get = function() return Questie.db.profile.trackerCompact == true end,
            set = function(_, value)
                local p = Questie.db.profile
                if (p.trackerCompact == true) == value then return end
                local other = p.trackerAlternateLayout or {
                    trackerQuestPadding = 2,
                    trackerFontSizeZone = math.max(8, (p.trackerFontSizeZone or 12)-1),
                    trackerFontSizeQuest = math.max(8, (p.trackerFontSizeQuest or 10)-1),
                    trackerFontSizeObjective = math.max(8, (p.trackerFontSizeObjective or 10)-1),
                }
                local saved = {}
                for _, key in ipairs({"trackerQuestPadding", "trackerFontSizeZone", "trackerFontSizeQuest", "trackerFontSizeObjective",
                    "trackerFontZone", "trackerFontQuest", "trackerFontObjective", "trackerFontOutline", "trackerFontHeader", "trackerFontSizeHeader"}) do
                    saved[key] = p[key]
                    if other[key] ~= nil then p[key] = other[key] end
                end
                p.trackerAlternateLayout, p.trackerCompact = saved, value
                QuestieTracker:Update()
                QuestieOptionsEngine:QueueRefresh()
            end,
        }
        window.linkHover = {
            type = "checkbox", order = 14.02, width = "half", title = "Link tracker and map hover",
            tooltip = "Hover a tracker quest to light its visible map icons. Hover a map marker to highlight the matching tracker title.",
            get = function() return Questie.db.profile.trackerMapHover ~= false end,
            set = function(_, value) Questie.db.profile.trackerMapHover = value end,
        }
    end
    return tab
end

_GetShortcuts = function()
    return {
        ["left"] = l10n("Left Click"),
        ["right"] = l10n("Right Click"),
        ["shiftleft"] = l10n("Shift") .. " + " .. l10n("Left Click"),
        ["shiftright"] = l10n("Shift") .. " + " .. l10n("Right Click"),
        ["ctrlleft"] = l10n("Control") .. " + " .. l10n("Left Click"),
        ["ctrlright"] = l10n("Control") .. " + " .. l10n("Right Click"),
        ["altleft"] = l10n("Alt") .. " + " .. l10n("Left Click"),
        ["altright"] = l10n("Alt") .. " + " .. l10n("Right Click"),
        ["disabled"] = l10n("Disabled"),
    }
end

_GetObjectiveColors = function()
    return {
        ["white"] = l10n("White"),
        ["whiteToGreen"] = l10n("White to Green"),
        ["whiteAndGreen"] = l10n("White and Green"),
        ["redToGreen"] = l10n("Red to Green"),
        ["minimal"] = l10n("Minimalistic"),
    }
end

_GetGrowthDirections = function()
    return {
        ["TOPLEFT"] = l10n("Down & Right"),
        ["BOTTOMLEFT"] = l10n("Up & Right"),
        ["TOPRIGHT"] = l10n("Down & Left"),
        ["BOTTOMRIGHT"] = l10n("Up & Left"),
    }
end
