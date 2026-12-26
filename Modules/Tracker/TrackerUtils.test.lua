dofile("setupTests.lua")
dofile("Modules/Quest/ActiveQuests.lua")
---@type ActiveQuests
local ActiveQuests = QuestieLoader:ImportModule("ActiveQuests")
local stub = require("luassert.stub")

local _GetMockedLine

describe("TrackerUtils", function()
    ---@type ZoneIDs
    local ZoneIDs
    ---@type QuestieLib
    local QuestieLib
    ---@type TrackerLinePool
    local TrackerLinePool
    ---@type TrackerUtils
    local TrackerUtils
    ---@type Expansions
    local Expansions
    ---@type QuestieTracker
    local QuestieTracker

    local TrackerData, trackerQuests
    local originalSpecialItemInfo
    local originalGlobals, originalExpansion, originalIsCata, originalIsWotlk
    local globalNames = {"C_Map", "GetNumQuestWatches", "GetQuestLogIndexByID",
        "IsQuestWatched", "GetQuestLogCompletionText"}
    local match = require("luassert.match")
    local _ = match._ -- any match

    local getItemSpellMock, isEquippableItemMock, isAddOnLoadedMock
    local getItemCountMock

    before_each(function()
        originalGlobals = {}
        for _, name in ipairs(globalNames) do originalGlobals[name] = _G[name] end
        originalExpansion = QuestieLoader:ImportModule("Expansions").Current
        originalIsCata, originalIsWotlk = Questie.IsCata, Questie.IsWotlk
        Questie.db.profile = {
            trackerShowCompleteQuests = true
        }
        Questie.db.char = {
            collapsedQuests = {},
            collapsedZones = {},
            PinnedQuests = {},
        }
        CreateFrame.resetMockedFrames()
        local compat = QuestieLoader:ImportModule("QuestieCompat")
        getItemSpellMock = stub(compat, "GetItemSpell")
        isEquippableItemMock = stub(compat, "IsEquippableItem", function() return false end)
        isAddOnLoadedMock = stub(compat, "IsAddOnLoaded", function() return false end)
        getItemCountMock = stub(QuestieLoader:ImportModule("QuestieCompat"), "GetItemCount", function() return 0 end)

        Expansions = QuestieLoader:ImportModule("Expansions")
        ZoneIDs = QuestieLoader:ImportModule("ZoneDB").zoneIDs
        dofile("Modules/Libs/QuestieLib.lua")
        QuestieLib = QuestieLoader:ImportModule("QuestieLib")
        ActiveQuests.Reset()
        QuestieTracker = QuestieLoader:ImportModule("QuestieTracker")
        QuestieTracker.GetNumTrackedQuests = function() return 0 end
        QuestieTracker.IsTrackedByQuestie = function() return false end
        dofile("Modules/Tracker/TrackerLayout.lua")
        QuestieLoader:ImportModule("TrackerLayout").GetMargins = function() return {quest = 43, itemButtonSize = 12} end
        trackerQuests = {}
        TrackerData = QuestieLoader:ImportModule("TrackerData")
        TrackerData.Refresh = spy.new(function() return trackerQuests end)
        TrackerData.GetQuests = function() return trackerQuests end
        TrackerData.GetQuest = function(id) return trackerQuests[id] end
        TrackerData.RefreshQuest = spy.new(function(id) return trackerQuests[id] end)
        QuestieLoader:ImportModule("TrackerRecipes").HasShownRecipes = function() return false end
        dofile("Modules/Tracker/TrackerMapEligibility.lua")
        originalSpecialItemInfo = _G.GetQuestLogSpecialItemInfo
        _G.GetQuestLogSpecialItemInfo = nil
        TrackerLinePool = QuestieLoader:ImportModule("TrackerLinePool")
        QuestieLoader:ImportModule("TrackerItemButton")

        dofile("Modules/Tracker/TrackerUtils.lua")
        TrackerUtils = QuestieLoader:ImportModule("TrackerUtils")

    end)

    after_each(function()
        for _, name in ipairs(globalNames) do _G[name] = originalGlobals[name] end
        Expansions.Current = originalExpansion
        Questie.IsCata, Questie.IsWotlk = originalIsCata, originalIsWotlk
        _G.GetQuestLogSpecialItemInfo = originalSpecialItemInfo
        getItemCountMock:revert()
        getItemSpellMock:revert()
        isEquippableItemMock:revert()
        isAddOnLoadedMock:revert()
    end)

    describe("FlashFinisher", function()
        local originalCTimer, tickers, icon, QuestieMap, originalQuestIdFrames, originalManualFrames, QuestieWaypoints, originalSetSolo

        before_each(function()
            originalCTimer = _G.C_Timer
            QuestieMap = QuestieLoader:ImportModule("QuestieMap")
            originalQuestIdFrames = QuestieMap.questIdFrames
            originalManualFrames = QuestieMap.manualFrames
            QuestieMap.manualFrames = {}
            QuestieWaypoints = QuestieLoader:ImportModule("QuestieWaypoints")
            originalSetSolo = QuestieWaypoints.SetSolo
            tickers = {}
            _G.C_Timer = {
                NewTicker = function(interval, callback)
                    local ticker = {Cancel = spy.new(function() end), callback = callback, interval = interval}
                    table.insert(tickers, ticker)
                    return ticker
                end,
                After = function() end,
            }
            QuestieLoader:ImportModule("QuestieWaypoints").SetSolo = spy.new(function() end)
            icon = CreateFrame("Button")
            icon:SetWidth(16)
            icon:SetHeight(16)
            _G.QuestieFlashTestIcon = icon
            QuestieLoader:ImportModule("QuestieMap").questIdFrames = {[54] = {"QuestieFlashTestIcon"}}
        end)

        after_each(function()
            _G.C_Timer = originalCTimer
            _G.QuestieFlashTestIcon = nil
            QuestieMap.questIdFrames = originalQuestIdFrames
            QuestieMap.manualFrames = originalManualFrames
            QuestieWaypoints.SetSolo = originalSetSolo
        end)

        it("folds the previous zone unless the player opened it manually", function()
        local previousZone, previousEnum = _G.GetRealZoneText, _G.Enum
        local zone = "Elwynn Forest"
        _G.GetRealZoneText = function() return zone end
        _G.Enum = {UIMapType = {Continent = 2}}
        _G.C_Map = {
            GetBestMapForUnit = function() return 1 end,
            GetMapInfo = function() return {mapType = 3, name = zone} end,
        }
        Questie.db.profile.trackerSortObjectives = "byZone"
        Questie.db.profile.trackerAutoOpenCurrentZone = true
        TrackerUtils.RefreshAutoQuestZone()
        assert.is_false(TrackerUtils.IsQuestZoneCollapsed("Elwynn Forest"))
        assert.is_true(TrackerUtils.IsQuestZoneCollapsed("Westfall"))

        TrackerUtils.SetQuestZoneCollapsed("Westfall", false, true)
        zone = "Dun Morogh"
        TrackerUtils.RefreshAutoQuestZone()
        assert.is_true(TrackerUtils.IsQuestZoneCollapsed("Elwynn Forest"))
        assert.is_false(TrackerUtils.IsQuestZoneCollapsed("Dun Morogh"))
        assert.is_false(TrackerUtils.IsQuestZoneCollapsed("Westfall"))

        TrackerUtils.SetQuestZoneCollapsed("Westfall", true, true)
        zone = "Westfall"
        TrackerUtils.RefreshAutoQuestZone()
        assert.is_false(TrackerUtils.IsQuestZoneCollapsed("Westfall"))
        Questie.db.profile.trackerAutoOpenCurrentZone = false
        TrackerUtils.RefreshAutoQuestZone()
        assert.is_false(TrackerUtils.IsQuestZoneCollapsed("Elwynn Forest"))
        _G.GetRealZoneText, _G.Enum = previousZone, previousEnum
    end)

    it("should hide townsfolk icons only while the flash runs", function()
            local townsfolkIcon = CreateFrame("Button")
            townsfolkIcon:Show()
            townsfolkIcon.IsShown = function(self) return self:IsVisible() end
            _G.QuestieFlashTestTownsfolk = townsfolkIcon
            QuestieMap.manualFrames = {Vendor = {[1] = {"QuestieFlashTestTownsfolk"}}}

            TrackerUtils:FlashFinisher({Id = 54})
            local hiddenDuringFlash = not townsfolkIcon:IsVisible()
            local afters = {}
            _G.C_Timer.After = function(_, callback) table.insert(afters, callback) end
            for _ = 1, 50 do
                if #afters > 0 then
                    break
                end
                tickers[1].callback()
            end
            for _, callback in ipairs(afters) do
                callback()
            end
            _G.QuestieFlashTestTownsfolk = nil

            assert.is_true(hiddenDuringFlash)
            assert.is_true(townsfolkIcon:IsVisible())
        end)

        it("should animate the flash in steps of 0.065 seconds", function()
            TrackerUtils:FlashFinisher({Id = 54})

            assert.are_same(0.065, tickers[1].interval)
        end)

        it("should stop a running flash and restore icon sizes before flashing again", function()
            TrackerUtils:FlashFinisher({Id = 54})
            tickers[1].callback()

            TrackerUtils:FlashFinisher({Id = 54})

            assert.spy(tickers[1].Cancel).was.called()
            assert.are_same(16, icon._size)
        end)
    end)

    describe("show on map", function()
        local openMock, nearestObjectiveMock, nearestFinisherMock, uiMapIdMock, originalWorldMapFrame, nearestSpawnMock

        before_each(function()
            local DistanceUtils = QuestieLoader:ImportModule("DistanceUtils")
            openMock = stub(QuestieLoader:ImportModule("QuestieCompat"), "OpenWorldMap", function() return true end)
            nearestObjectiveMock = stub(DistanceUtils, "GetNearestObjective", function() return {50, 50}, 12 end)
            nearestFinisherMock = stub(DistanceUtils, "GetNearestFinisherOrStarter", function() return {50, 50}, 12 end)
            uiMapIdMock = stub(QuestieLoader:ImportModule("ZoneDB"), "GetUiMapIdByAreaId", function() return 1429 end)
            originalWorldMapFrame = _G.WorldMapFrame
            _G.WorldMapFrame = {Show = spy.new(function() end), SetMapID = spy.new(function() end)}
            TrackerUtils.FlashObjective = function() end
            TrackerUtils.FlashFinisher = function() end
        end)

        after_each(function()
            openMock:revert()
            nearestObjectiveMock:revert()
            nearestFinisherMock:revert()
            uiMapIdMock:revert()
            if nearestSpawnMock then
                nearestSpawnMock:revert()
                nearestSpawnMock = nil
            end
            _G.WorldMapFrame = originalWorldMapFrame
        end)

        it("should let the client open the map for an objective", function()
            TrackerUtils:ShowObjectiveOnMap({spawnList = {}})

            assert.stub(openMock).was.called_with(1429)
            assert.spy(WorldMapFrame.Show).was_not.called()
            assert.spy(WorldMapFrame.SetMapID).was_not.called()
        end)

        it("should let the client open the map for a finisher", function()
            TrackerUtils:ShowFinisherOnMap({Finisher = {}})

            assert.stub(openMock).was.called_with(1429)
            assert.spy(WorldMapFrame.Show).was_not.called()
            assert.spy(WorldMapFrame.SetMapID).was_not.called()
        end)

        it("should open the map on the zone of the nearest quest spawn and flash the quest", function()
            local original = {Id = 100}
            local quest = {
                Id = 100, enrichment = original, Objectives = {{enrichment = {Index = 3, spawnList = {{}}}}},
                SpecialObjectives = {}, IsComplete = function() return 0 end,
            }
            trackerQuests[100] = quest
            nearestSpawnMock = stub(QuestieLoader:ImportModule("DistanceUtils"), "GetNearestSpawnForQuest", function() return {50, 60}, 40 end)
            TrackerUtils.FlashFinisher = spy.new(function() end)

            assert.is_true(TrackerUtils.ShowQuestOnMap(100, original))

            assert.stub(nearestSpawnMock).was.called_with(quest)
            assert.stub(uiMapIdMock).was.called_with(match.is_ref(QuestieLoader:ImportModule("ZoneDB")), 40)
            assert.stub(openMock).was.called_with(1429)
            assert.spy(TrackerUtils.FlashFinisher).was.called_with(TrackerUtils, original)
        end)

        it("should not flash the quest when the client blocks opening the map", function()
            local original = {Id = 100}
            trackerQuests[100] = {
                Id = 100, enrichment = original, Objectives = {{enrichment = {Index = 3, spawnList = {{}}}}},
                SpecialObjectives = {}, IsComplete = function() return 0 end,
            }
            nearestSpawnMock = stub(QuestieLoader:ImportModule("DistanceUtils"), "GetNearestSpawnForQuest", function() return {50, 60}, 40 end)
            openMock.invokes(function() return false end)
            TrackerUtils.FlashFinisher = spy.new(function() end)

            assert.is_false(TrackerUtils.ShowQuestOnMap(100, original))

            assert.spy(TrackerUtils.FlashFinisher).was.not_called()
        end)

        it("should not flash an objective, quest objectives or a finisher when the client blocks opening the map", function()
            openMock.invokes(function() return false end)
            TrackerUtils.FlashObjective = spy.new(function() end)
            TrackerUtils.FlashObjectives = spy.new(function() end)
            TrackerUtils.FlashFinisher = spy.new(function() end)

            TrackerUtils:ShowObjectiveOnMap({spawnList = {}})
            TrackerUtils:ShowQuestObjectivesOnMap({{spawnList = {}}})
            TrackerUtils:ShowFinisherOnMap({Finisher = {}})

            assert.spy(TrackerUtils.FlashObjective).was.not_called()
            assert.spy(TrackerUtils.FlashObjectives).was.not_called()
            assert.spy(TrackerUtils.FlashFinisher).was.not_called()
        end)

        it("should not open the map for a quest without spawns", function()
            local original = {Id = 100}
            trackerQuests[100] = {
                Id = 100, enrichment = original, Objectives = {{enrichment = {Index = 3, spawnList = {{}}}}},
                SpecialObjectives = {}, IsComplete = function() return 0 end,
            }
            nearestSpawnMock = stub(QuestieLoader:ImportModule("DistanceUtils"), "GetNearestSpawnForQuest", function() end)
            TrackerUtils.FlashFinisher = spy.new(function() end)

            assert.is_false(TrackerUtils.ShowQuestOnMap(100, original))

            assert.stub(openMock).was.not_called()
            assert.spy(TrackerUtils.FlashFinisher).was.not_called()
        end)

        it("should not open the map for a quest that can not be navigated", function()
            trackerQuests[91741] = {Id = 91741, Objectives = {}, SpecialObjectives = {}}
            TrackerUtils.FlashFinisher = spy.new(function() end)

            assert.is_false(TrackerUtils.ShowQuestOnMap(91741))

            assert.stub(openMock).was.not_called()
            assert.spy(TrackerUtils.FlashFinisher).was.not_called()
        end)

        describe("all quest objectives", function()
            local flashed, originalFlashObjectives

            before_each(function()
                originalFlashObjectives = TrackerUtils.FlashObjectives
                -- Each fake spawn list names its own zone and distance.
                QuestieLoader:ImportModule("DistanceUtils").GetNearestObjective = function(spawnList)
                    return spawnList.spawn, spawnList.zone, "Name", spawnList.distance
                end
                QuestieLoader:ImportModule("ZoneDB").GetUiMapIdByAreaId = function(_, zone) return zone + 1000 end
                flashed = nil
                TrackerUtils.FlashObjectives = function(_, objectives) flashed = objectives end
            end)

            after_each(function()
                TrackerUtils.FlashObjectives = originalFlashObjectives
            end)

            it("should open the map at the nearest objective and flash every objective", function()
                local far = {spawnList = {spawn = {2, 2}, zone = 2, distance = 50}}
                local near = {spawnList = {spawn = {3, 3}, zone = 3, distance = 20}}
                local objectives = {far, near}

                TrackerUtils:ShowQuestObjectivesOnMap(objectives)

                assert.stub(openMock).was.called_with(1003)
                assert.are.equal(objectives, flashed)
            end)

            it("does nothing when no objective has a spawn", function()
                TrackerUtils:ShowQuestObjectivesOnMap({{spawnList = {}}})

                assert.stub(openMock).was_not.called()
                assert.is_nil(flashed)
            end)
        end)
    end)

    describe("FlashObjectives", function()
        local originalTimer, originalQuestIdFrames, originalSetSolo, tick, solo

        local function _Frame(width)
            return {
                GetWidth = function() return width end,
                IsShown = function() return true end,
                SetWidth = spy.new(function() end),
                SetHeight = spy.new(function() end),
                Show = spy.new(function() end),
                Hide = spy.new(function() end),
                data = {},
            }
        end

        before_each(function()
            originalTimer = _G.C_Timer
            tick = nil
            _G.C_Timer = {
                NewTicker = function(_, fn) tick = fn return {Cancel = function() end} end,
                After = function() end,
            }
            local QuestieMap = QuestieLoader:ImportModule("QuestieMap")
            originalQuestIdFrames = QuestieMap.questIdFrames
            QuestieMap.questIdFrames = {[200] = {"QuestieTestOtherIcon"}}
            _G.QuestieTestOtherIcon = _Frame(16)
            local QuestieWaypoints = QuestieLoader:ImportModule("QuestieWaypoints")
            originalSetSolo = QuestieWaypoints.SetSolo
            QuestieWaypoints.SetSolo = function(data) solo = data end
            solo = nil
        end)

        after_each(function()
            _G.C_Timer = originalTimer
            QuestieLoader:ImportModule("QuestieMap").questIdFrames = originalQuestIdFrames
            QuestieLoader:ImportModule("QuestieWaypoints").SetSolo = originalSetSolo
            _G.QuestieTestOtherIcon = nil
        end)

        it("pulses the icons of every objective together and hides other icons", function()
            local wolfIcon, bearIcon = _Frame(16), _Frame(12)
            local wolves = {AlreadySpawned = {{mapRefs = {wolfIcon}}}}
            local bears = {AlreadySpawned = {{mapRefs = {bearIcon}}}}

            TrackerUtils:FlashObjectives({wolves, bears})
            tick()

            assert.spy(_G.QuestieTestOtherIcon.Hide).was.called()
            assert.spy(wolfIcon.SetWidth).was.called_with(wolfIcon, 17)
            assert.spy(bearIcon.SetWidth).was.called_with(bearIcon, 13)
            assert.is_true(solo[wolfIcon.data])
            assert.is_true(solo[bearIcon.data])
        end)

        it("still flashes a single objective", function()
            local icon = _Frame(16)

            TrackerUtils:FlashObjective({AlreadySpawned = {{mapRefs = {icon}}}})
            tick()

            assert.spy(icon.SetWidth).was.called_with(icon, 17)
        end)

        it("does nothing when no objective has spawned icons", function()
            TrackerUtils:FlashObjectives({{AlreadySpawned = {}}, {}})

            assert.is_nil(tick)
            assert.spy(_G.QuestieTestOtherIcon.Hide).was_not.called()
        end)
    end)

    describe("ShowQuestLog", function()
        local originals, legacyFrame, scrollBar
        local getIndexMock, selectMock, detailsMock, updateMock, printMock
        local originalIsForever
        local globalNames = {
            "QuestLogFrame", "QuestLogExFrame", "ClassicQuestLog", "QuestLogEx", "QuestLogListScrollFrame",
            "QuestLogListScrollFrameScrollBar", "QuestMapFrame_OpenToQuestDetails", "ShowUIPanel", "InCombatLockdown",
            "InputUtil",
        }

        before_each(function()
            originals = {}
            for _, name in ipairs(globalNames) do
                originals[name] = _G[name]
                _G[name] = nil
            end
            legacyFrame = {IsShown = function() return false end}
            scrollBar = {GetValueStep = function() return 10 end, SetValue = spy.new(function() end)}
            _G.QuestLogFrame = legacyFrame
            _G.QuestLogListScrollFrame = {ScrollBar = scrollBar}
            _G.QuestMapFrame_OpenToQuestDetails = spy.new(function() end)
            _G.ShowUIPanel = spy.new(function() end)
            _G.InCombatLockdown = function() return false end
            local compat = QuestieLoader:ImportModule("QuestieCompat")
            getIndexMock = stub(compat, "GetQuestLogIndexByID", function() return 5 end)
            selectMock = stub(compat, "SelectQuestLogEntry")
            detailsMock = stub(compat, "QuestLog_UpdateQuestDetails")
            updateMock = stub(compat, "QuestLog_Update")
            printMock = stub(Questie, "Print")
            originalIsForever = Questie.IsForever
            dofile("Localization/l10n.lua")
            dofile("Modules/Tracker/TrackerUtils.lua")
        end)

        after_each(function()
            getIndexMock:revert()
            selectMock:revert()
            detailsMock:revert()
            updateMock:revert()
            printMock:revert()
            Questie.IsForever = originalIsForever
            for _, name in ipairs(globalNames) do _G[name] = originals[name] end
        end)

        it("opens and selects the Classic quest log when the map-details helper also exists", function()
            TrackerUtils:ShowQuestLog({Id = 783})

            assert.spy(getIndexMock).was.called_with(783)
            assert.spy(selectMock).was.called_with(5)
            assert.spy(scrollBar.SetValue).was.called_with(scrollBar, 20)
            assert.spy(ShowUIPanel).was.called_with(legacyFrame)
            assert.spy(detailsMock).was.called(1)
            assert.spy(updateMock).was.called(1)
            assert.spy(_G.QuestMapFrame_OpenToQuestDetails).was.not_called()
        end)

        it("uses the modern quest ID route when no standalone quest log exists", function()
            _G.QuestLogFrame = nil
            _G.QuestLogListScrollFrame = nil
            dofile("Modules/Tracker/TrackerUtils.lua")

            TrackerUtils:ShowQuestLog({Id = 783})

            assert.spy(_G.QuestMapFrame_OpenToQuestDetails).was.called_with(783)
            assert.spy(getIndexMock).was.not_called()
            assert.spy(selectMock).was.not_called()
            assert.spy(scrollBar.SetValue).was.not_called()
            assert.spy(ShowUIPanel).was.not_called()
            assert.spy(detailsMock).was.not_called()
            assert.spy(updateMock).was.not_called()
        end)

        it("opens nothing and prints a hint on Forever with the gamepad UI", function()
            Questie.IsForever = true
            _G.InputUtil = {IsGamepadUIEnabled = function() return true end}
            _G.QuestLogFrame = nil
            _G.QuestLogListScrollFrame = nil
            dofile("Modules/Tracker/TrackerUtils.lua")

            TrackerUtils:ShowQuestLog({Id = 783})

            assert.spy(_G.QuestMapFrame_OpenToQuestDetails).was.not_called()
            assert.spy(ShowUIPanel).was.not_called()
            assert.spy(selectMock).was.not_called()
            assert.spy(printMock).was.called(1)
        end)

        it("opens Forever's embedded quest details even with a standalone quest log present", function()
            Questie.IsForever = true
            _G.InputUtil = {IsGamepadUIEnabled = function() return false end}

            TrackerUtils:ShowQuestLog({Id = 783})

            assert.spy(_G.QuestMapFrame_OpenToQuestDetails).was.called_with(783)
            assert.spy(ShowUIPanel).was.not_called()
            assert.spy(selectMock).was.not_called()
            assert.spy(printMock).was.not_called()
        end)

        it("blocks the embedded quest details on Forever during combat lockdown", function()
            Questie.IsForever = true
            _G.InputUtil = {IsGamepadUIEnabled = function() return false end}
            _G.InCombatLockdown = function() return true end

            TrackerUtils:ShowQuestLog({Id = 783})

            assert.spy(_G.QuestMapFrame_OpenToQuestDetails).was.not_called()
            assert.spy(ShowUIPanel).was.not_called()
            assert.spy(printMock).was.called(1)
        end)

        it("ignores the gamepad UI on other flavors", function()
            Questie.IsForever = false
            _G.InputUtil = {IsGamepadUIEnabled = function() return true end}

            TrackerUtils:ShowQuestLog({Id = 783})

            assert.spy(ShowUIPanel).was.called_with(legacyFrame)
            assert.spy(printMock).was.not_called()
        end)
    end)

    describe("IsQuestItemUsable", function()
        it("accepts equippable quest items without an associated spell", function()
            isEquippableItemMock.returns(true)

            assert.is_true(TrackerUtils:IsQuestItemUsable(123))
            assert.spy(getItemSpellMock).was.called_with(123)
            assert.spy(isEquippableItemMock).was.called_with(123)
        end)

        it("rejects items without either a spell or an equipment slot", function()
            assert.is_false(TrackerUtils:IsQuestItemUsable(123))
        end)
    end)

    describe("IsTomTomAvailable", function()
        local originalTomTom

        before_each(function()
            originalTomTom = _G.TomTom
        end)

        after_each(function()
            _G.TomTom = originalTomTom
        end)

        it("requires TomTom's waypoint API, not only its global", function()
            _G.TomTom = nil
            assert.is_false(TrackerUtils.IsTomTomAvailable())

            _G.TomTom = {}
            assert.is_false(TrackerUtils.IsTomTomAvailable())

            _G.TomTom = {AddWaypoint = function() end}
            assert.is_true(TrackerUtils.IsTomTomAvailable())
        end)
    end)

    describe("IsVoiceOverLoaded", function()
        it("requires both the addon and its Vanilla data", function()
            local loaded = {AI_VoiceOver = true}
            isAddOnLoadedMock:revert()
            isAddOnLoadedMock = stub(QuestieLoader:ImportModule("QuestieCompat"), "IsAddOnLoaded", function(addon)
                return loaded[addon] == true
            end)
            dofile("Modules/Tracker/TrackerUtils.lua")

            assert.is_false(TrackerUtils:IsVoiceOverLoaded())
            loaded.AI_VoiceOverData_Vanilla = true
            assert.is_true(TrackerUtils:IsVoiceOverLoaded())
            assert.spy(isAddOnLoadedMock).was.called_with("AI_VoiceOver")
            assert.spy(isAddOnLoadedMock).was.called_with("AI_VoiceOverData_Vanilla")
        end)

        it("should be false when Spoken is loaded as well", function()
            local loaded = {AI_VoiceOver = true, AI_VoiceOverData_Vanilla = true, Spoken = true, Spoken_Quests = true}
            isAddOnLoadedMock:revert()
            isAddOnLoadedMock = stub(QuestieLoader:ImportModule("QuestieCompat"), "IsAddOnLoaded", function(addon)
                return loaded[addon] == true
            end)
            dofile("Modules/Tracker/TrackerUtils.lua")

            assert.is_false(TrackerUtils:IsVoiceOverLoaded())
        end)
    end)

    describe("IsSpokenLoaded", function()
        it("should require Spoken and Spoken_Quests", function()
            local loaded = {Spoken = true}
            isAddOnLoadedMock:revert()
            isAddOnLoadedMock = stub(QuestieLoader:ImportModule("QuestieCompat"), "IsAddOnLoaded", function(addon)
                return loaded[addon] == true
            end)
            dofile("Modules/Tracker/TrackerUtils.lua")

            assert.is_false(TrackerUtils:IsSpokenLoaded())
            loaded.Spoken_Quests = true
            assert.is_true(TrackerUtils:IsSpokenLoaded())
        end)
    end)

    it("uses north-positive Y and west-positive X for all eight quest bearings", function()
        local distance = QuestieLoader:ImportModule("DistanceUtils")
        local hbd = QuestieLoader:ImportModule("HBD")
        local x, y
        local nearest = stub(distance, "GetNearestSpawnForQuest", function() return {50, 50}, 12, "Mob", 10 end)
        local zone = stub(QuestieLoader:ImportModule("ZoneDB"), "GetUiMapIdByAreaId", function() return 1429 end)
        local player = stub(hbd, "GetPlayerWorldPosition", function() return 100, 200, 0 end)
        local target = stub(hbd, "GetWorldCoordinatesFromZone", function() return 100+x, 200+y, 0 end)
        local old = Questie.db.profile.betaDistance
        Questie.db.profile.betaDistance = true
        local bearings = {}
        for i, offset in ipairs({{0,1},{1,1},{1,0},{1,-1},{0,-1},{-1,-1},{-1,0},{-1,1}}) do
            x,y = unpack(offset)
            bearings[i] = TrackerUtils.BetaSuffix({}):match("yd (%u+)")
        end
        Questie.db.profile.betaDistance = old
        nearest:revert()
        zone:revert()
        player:revert()
        target:revert()
        assert.same({"N","NW","W","SW","S","SE","E","NE"}, bearings)
    end)

    describe("Polestar", function()
        local old, path, p, callbacks, previousTimer
        before_each(function()
            old, path, previousTimer = _G.Polestar, _G.ShortestPathForever, _G.C_Timer
            callbacks = {}
            local calls = spy.new(function() return true end)
            p = {
                calls = calls,
                Nav = {API = {version = 1, Navigate = function(...) return calls(...) end}},
                On = function(event, cb) assert.is_nil(callbacks[event]) callbacks[event] = cb end,
                Engine = {GetGuide = function() return {} end},
                RoutePlan = {GetTurnIn = function(id) return {status = "skipped", step = id} end,
                    Describe = function(plan) return "Step " .. plan.step end},
            }
            _G.Polestar = p
            Questie.db.profile.trackerPolestarTurnIns = true
        end)
        after_each(function()
            _G.Polestar, _G.ShortestPathForever, _G.C_Timer = old, path, previousTimer
        end)
        it("follows the active guide and clears captions when hidden or unavailable", function()
            assert.equal("\n|cffffbb55Polestar: Step 42|r", TrackerUtils.PolestarCaption(42))
            p.Hidden = function() return true end
            assert.equal("", TrackerUtils.PolestarCaption(42))
            p.Hidden = nil
            p.Compat = {IsQuestReadyForTurnIn = function() return false end}
            assert.equal("", TrackerUtils.PolestarCaption(42))
            p.Compat = nil
            p.RoutePlan.GetTurnIn = function() error("guide unloading") end
            assert.equal("", TrackerUtils.PolestarCaption(42))
            _G.Polestar = nil
            assert.equal("", TrackerUtils.PolestarCaption(42))
        end)
        it("queues one combat-safe refresh for a burst of guide events", function()
            Questie.db.profile.trackerEnabled = true
            local scheduled, queued
            _G.C_Timer = {After = function(_, f) assert.is_nil(scheduled) scheduled = f end}
            local queue = stub(QuestieLoader:ImportModule("QuestieCombatQueue"), "Queue", function(_, f) queued = f end)
            local redraw = stub(QuestieTracker, "Update", function() end)
            TrackerUtils.PolestarCaption(42)
            callbacks.STEP_CHANGED()
            callbacks.STEP_UPDATED()
            scheduled()
            assert.stub(redraw).was.not_called()
            queued()
            assert.stub(redraw).was.called(1)
            queue:revert()
            redraw:revert()
        end)
        it("follows only logged guide quests without changing focus, pins or the arrow", function()
            local api, id, notify, removed = p.Nav.API, 42
            local oldLog = _G.C_QuestLog
            _G.C_QuestLog = {IsOnQuest = function(q) return q == 42 or q == 43 end}
            api.Target = function() return {quest = id} end
            api.Follow = function(owner, cb, options)
                assert.equal("DevsQuestTracker", owner)
                assert.is_nil(options)
                notify = cb
                return true
            end
            api.Unfollow = function(owner) removed = owner end
            local queue = stub(QuestieLoader:ImportModule("QuestieCombatQueue"), "Queue", function(_, f) f() end)
            local map, log = spy.new(function() end), spy.new(function() end)
            TrackerUtils.refreshGuideMap, TrackerUtils.refreshGuideLog = map, log
            Questie.db.profile.trackerPolestarHighlight = true
            TrackerUtils.WatchPolestar()
            assert.equal(42, TrackerUtils.polestarQuestID)
            notify()
            assert.spy(map).was.called(1)
            id = 43
            notify()
            assert.equal(43, TrackerUtils.polestarQuestID)
            id = 99
            notify()
            assert.is_nil(TrackerUtils.polestarQuestID)
            assert.spy(log).was.called(3)
            id = 42
            notify()
            p.ArrowHidden = function() return true end
            callbacks.POLESTAR_HIDDEN()
            assert.is_nil(TrackerUtils.polestarQuestID)
            assert.equal("DevsQuestTracker", removed)
            p.ArrowHidden = nil
            callbacks.POLESTAR_HIDDEN()
            assert.equal(42, TrackerUtils.polestarQuestID)
            Questie.db.profile.trackerPolestarHighlight = false
            TrackerUtils.WatchPolestar()
            assert.is_nil(TrackerUtils.polestarQuestID)
            assert.is_nil(Questie.db.char.TrackerFocus)
            assert.spy(p.calls).was.not_called()
            TrackerUtils.refreshGuideMap, TrackerUtils.refreshGuideLog = nil, nil
            _G.C_QuestLog = oldLog
            queue:revert()
        end)

        it("retires only our own SPF route after successful navigation", function()
            local stop, cancelled = nil, 0
            _G.ShortestPathForever = {API = {
                CurrentStop = function(owner) if owner == "DevsQuestTracker" then return stop end end,
                Cancel = function(owner) if owner == "DevsQuestTracker" then cancelled = cancelled + 1 end end,
            }}
            TrackerUtils.TryPolestarRoute(12,.3,.6)
            assert.equal(0,cancelled)
            stop = 1
            TrackerUtils.TryPolestarRoute(12,.3,.6)
            assert.equal(1,cancelled)
            p.Nav.API.Navigate = function() return false end
            TrackerUtils.TryPolestarRoute(12,.3,.6)
            assert.equal(1,cancelled)
        end)
        it("leaves active Polestar directions alone when accepting a quest", function()
            local timer, log = _G.C_Timer, _G.C_QuestLog
            local queue = stub(QuestieLoader:ImportModule("QuestieCombatQueue"), "Queue", function(_, f) f() end)
            local compat = QuestieLoader:ImportModule("QuestieCompat")
            local tracked = stub(compat, "GetSuperTrackedQuestID", function() return 0 end)
            local focus = stub(TrackerUtils, "FocusQuest", function() return false end)
            local redraw = stub(QuestieTracker, "Update", function() end)
            p.Nav.API.Active = function() return true end
            _G.C_Timer = {After = function(_, f) f() end}
            _G.C_QuestLog = {IsOnQuest = function() return true end}
            local ok, err = pcall(TrackerUtils.AcceptAndReveal, 42)
            p.Nav.API.Active = function() return false end
            if ok then ok, err = pcall(TrackerUtils.AcceptAndReveal, 43) end
            _G.C_Timer, _G.C_QuestLog = timer, log
            assert.is_true(ok, err)
            assert.stub(focus).was.not_called()
            assert.stub(redraw).was.called(2)
            focus:revert()
            tracked:revert()
            queue:revert()
            redraw:revert()
        end)
        it("automatically prefers an active Polestar arrow and falls back while hidden or unloaded", function()
            dofile("Modules/Options/QuestieOptionsDefaults.lua")
            Questie.db.profile = QuestieLoader:ImportModule("QuestieOptionsDefaults"):Load().profile
            assert.is_true(Questie.db.profile.trackerPolestarTurnIns)
            assert.is_true(Questie.db.profile.trackerPolestarNavigation)
            _G.ShortestPathForever = {API = {Navigate = function() end}}
            assert.is_true(TrackerUtils.TryPolestarRoute(12, .3, .6))
            p.Hidden = function() return true end
            assert.is_false(TrackerUtils.TryPolestarRoute(12, .3, .6))
            p.ArrowHidden = function() return false end
            assert.is_true(TrackerUtils.TryPolestarRoute(12, .3, .6))
            p.ArrowHidden = function() return true end
            assert.is_false(TrackerUtils.TryPolestarRoute(12, .3, .6))
            _G.Polestar = nil
            assert.is_false(TrackerUtils.TryPolestarRoute(12, .3, .6))
        end)
        it("respects navigation preference and fails over without altering coordinates", function()
            _G.ShortestPathForever = {API = {Navigate = function() end}}
            Questie.db.profile.trackerPolestarNavigation = false
            assert.is_false(TrackerUtils.TryPolestarRoute(12, .3, .6, "Turn in"))
            Questie.db.profile.trackerPolestarNavigation = true
            assert.is_true(TrackerUtils.TryPolestarRoute(12, .3, .6, "Turn in"))
            assert.is_false(TrackerUtils.TryPolestarRoute(12, 30, 60))
            assert.spy(p.calls).was.called(1)
            assert.spy(p.calls).was.called_with("DevsQuestTracker", 12, .3, .6, "Turn in")
            p.Nav.API.Navigate = function() error("nav unloaded") end
            assert.is_false(TrackerUtils.TryPolestarRoute(12, .3, .6))
            _G.ShortestPathForever = nil
            Questie.db.profile.trackerPolestarNavigation = false
            p.Nav.API.Navigate = function() return true end
            assert.is_true(TrackerUtils.TryPolestarRoute(12, .3, .6))
        end)
    end)

    describe("GetQuestItemIds", function()
        it("returns owned, usable candidates in button order without touching frames", function()
            getItemSpellMock.returns("Use Quest Item", 111)
            getItemCountMock.invokes(function(itemId) return itemId == 789 and 0 or 1 end)
            TrackerLinePool.GetNextItemButton = spy.new(function() end)
            local quest = {
                Id = 1,
                sourceItemId = 123,
                requiredSourceItems = {456, 789},
                Objectives = {},
                ObjectiveData = {{Type = "item", Id = 123}},
            }

            local itemIds, nativeItemId = TrackerUtils.GetQuestItemIds(quest, 0)

            assert.are.same({123, 456}, itemIds)
            assert.is_nil(nativeItemId)
            assert.spy(TrackerLinePool.GetNextItemButton).was.not_called()
        end)
    end)

    describe("AddQuestItemButtons", function()
        it("draws a dim item icon in combat without accessing secure buttons", function()
            local originalForever, originalCombat = Questie.IsForever, _G.InCombatLockdown
            local originalIcon, originalGetButton = TrackerLinePool.AddCombatItemIcon, TrackerLinePool.GetNextItemButton
            local originalBeta = Questie.db.profile.trackerCombatCategoryToggles
            local getIcon = spy.new(function() return 456 end)
            local originalGetIcon = QuestieLoader:ImportModule("QuestieCompat").GetItemIcon
            local layout = QuestieLoader:ImportModule("TrackerLayout")
            local originalMargins, originalGap, originalExtension =
                layout.GetMargins, layout.ITEM_BUTTON_GAP, layout.ITEM_BUTTON_RIGHT_EXTENSION
            local items = stub(TrackerUtils, "GetQuestItemIds", function() return {123} end)
            local dimIcon = spy.new(function() end)
            local getButton = spy.new(function() end)
            Questie.IsForever = true
            Questie.db.profile.trackerCombatCategoryToggles = true
            _G.InCombatLockdown = function() return true end
            TrackerLinePool.AddCombatItemIcon, TrackerLinePool.GetNextItemButton = dimIcon, getButton
            QuestieLoader:ImportModule("QuestieCompat").GetItemIcon = getIcon
            layout.GetMargins = function() return {itemButtonSize = 16} end
            layout.ITEM_BUTTON_GAP, layout.ITEM_BUTTON_RIGHT_EXTENSION = 4, 12
            local line = {expandQuest = {SetShown = function() end}}
            local quest = {Id = 1, sourceItemId = 123, Objectives = {}, ObjectiveData = {}}

            local shouldContinue, inset = TrackerUtils.AddQuestItemButtons(quest, 0, line, false, false)

            Questie.IsForever, _G.InCombatLockdown = originalForever, originalCombat
            Questie.db.profile.trackerCombatCategoryToggles = originalBeta
            TrackerLinePool.AddCombatItemIcon, TrackerLinePool.GetNextItemButton = originalIcon, originalGetButton
            QuestieLoader:ImportModule("QuestieCompat").GetItemIcon = originalGetIcon
            layout.GetMargins, layout.ITEM_BUTTON_GAP, layout.ITEM_BUTTON_RIGHT_EXTENSION =
                originalMargins, originalGap, originalExtension
            items:revert()
            assert.is_true(shouldContinue)
            assert.equal(8, inset)
            assert.spy(dimIcon).was.called_with(line, 1, 456, 16, 0)
            assert.spy(getButton).was.not_called()
        end)

        it("should add sourceItemId as primary button", function()
            getItemSpellMock.returns("Use Quest Item", 111)
            getItemCountMock.returns(1)
            local button = CreateFrame("Button")
            TrackerLinePool.GetNextItemButton = function()
                button.SetItem = spy.new(function()
                    return true
                end)
                button:Hide() -- initially item buttons are hidden
                return button
            end
            local quest = {
                Id = 1,
                sourceItemId = 123,
                Objectives = {},
                ObjectiveData = {},
            }
            local line = _GetMockedLine()

            local shouldContinue, inset = TrackerUtils.AddQuestItemButtons(quest, 0, line, false, true)

            assert.is_true(shouldContinue)
            assert.spy(button.SetItem).was.called_with(_, 123, 1, 12, false)
            assert.is_true(button:IsVisible())

            assert.is_true(line.expandQuest:IsVisible())

            assert.equal(4, inset)
        end)

        it("should add single requiredSourceItems entry as primary button", function()
            getItemSpellMock.returns("Use Quest Item", 111)
            getItemCountMock.returns(1)
            local button = CreateFrame("Button")
            TrackerLinePool.GetNextItemButton = function()
                button.SetItem = spy.new(function()
                    return true
                end)
                button:Hide() -- initially item buttons are hidden
                return button
            end
            local quest = {
                Id = 1,
                requiredSourceItems = {456},
                Objectives = {},
                ObjectiveData = {},
            }
            local line = _GetMockedLine()

            local shouldContinue, inset = TrackerUtils.AddQuestItemButtons(quest, 0, line, false, true)

            assert.is_true(shouldContinue)
            assert.spy(button.SetItem).was.called_with(_, 456, 1, 12, false)
            assert.is_true(button:IsVisible())

            assert.is_true(line.expandQuest:IsVisible())

            assert.equal(4, inset)
        end)

        it("should add single objective item entry as primary button", function()
            getItemSpellMock.returns("Use Quest Item", 111)
            getItemCountMock.returns(1)
            local button = CreateFrame("Button")
            TrackerLinePool.GetNextItemButton = function()
                button.SetItem = spy.new(function()
                    return true
                end)
                button:Hide() -- initially item buttons are hidden
                return button
            end
            local quest = {
                Id = 1,
                Objectives = {},
                ObjectiveData = {
                    [1] = {
                        Id = 123,
                        Type = "item",
                    },
                },
            }
            local line = _GetMockedLine()

            local shouldContinue, inset = TrackerUtils.AddQuestItemButtons(quest, 0, line, false, true)

            assert.is_true(shouldContinue)
            assert.spy(button.SetItem).was.called_with(_, 123, 1, 12, false)
            assert.is_true(button:IsVisible())

            assert.is_true(line.expandQuest:IsVisible())

            assert.equal(4, inset)
        end)

        it("should add sourceItemId as primary button and single requiredSourceItems as secondary button", function()
            getItemSpellMock.returns("Use Quest Item", 111)
            getItemCountMock.returns(1)
            local primaryButton, secondaryButton = CreateFrame("Button"), CreateFrame("Button")
            local buttonIndex = 0

            TrackerLinePool.GetNextItemButton = function()
                if buttonIndex == 0 then
                    primaryButton.SetItem = spy.new(function()
                        return true
                    end)
                    primaryButton:Hide() -- initially item buttons are hidden
                    buttonIndex = buttonIndex + 1
                    return primaryButton
                else
                    secondaryButton.SetItem = spy.new(function()
                        return true
                    end)
                    secondaryButton:Hide() -- initially item buttons are hidden
                    return secondaryButton
                end
            end
            local quest = {
                Id = 1,
                sourceItemId = 123,
                requiredSourceItems = {456},
                Objectives = {},
                ObjectiveData = {},
            }
            local line = _GetMockedLine()

            local shouldContinue, inset = TrackerUtils.AddQuestItemButtons(quest, 0, line, false, true)

            assert.is_true(shouldContinue)
            assert.spy(primaryButton.SetItem).was.called_with(_, 123, 1, 12, false)
            assert.spy(secondaryButton.SetItem).was.called_with(_, 456, 1, 12, false)
            assert.is_true(primaryButton:IsVisible())
            assert.is_true(secondaryButton:IsVisible())

            assert.is_true(line.expandQuest:IsVisible())

            assert.equal(20, inset)
        end)

        it("should add sourceItemId as primary button and single objective item as secondary button", function()
            getItemSpellMock.returns("Use Quest Item", 111)
            getItemCountMock.returns(1)
            local primaryButton, secondaryButton = CreateFrame("Button"), CreateFrame("Button")
            local buttonIndex = 0

            TrackerLinePool.GetNextItemButton = function()
                if buttonIndex == 0 then
                    primaryButton.SetItem = spy.new(function()
                        return true
                    end)
                    primaryButton:Hide() -- initially item buttons are hidden
                    buttonIndex = buttonIndex + 1
                    return primaryButton
                else
                    secondaryButton.SetItem = spy.new(function()
                        return true
                    end)
                    secondaryButton:Hide() -- initially item buttons are hidden
                    return secondaryButton
                end
            end
            local quest = {
                Id = 1,
                sourceItemId = 123,
                Objectives = {},
                ObjectiveData = {
                    [1] = {
                        Id = 456,
                        Type = "item",
                    },
                },
            }
            local line = _GetMockedLine()
            primaryButton.SetPoint = spy.new(function() end)
            secondaryButton.SetPoint = spy.new(function() end)

            local shouldContinue, inset = TrackerUtils.AddQuestItemButtons(quest, 0, line, false, true)

            assert.is_true(shouldContinue)
            assert.spy(primaryButton.SetPoint).was.called_with(_, "TOPRIGHT", line, "TOPRIGHT", 0, 1)
            assert.spy(secondaryButton.SetPoint).was.called_with(_, "TOPRIGHT", line, "TOPRIGHT", -16, 1)
            assert.spy(primaryButton.SetItem).was.called_with(_, 123, 1, 12, false)
            assert.spy(secondaryButton.SetItem).was.called_with(_, 456, 1, 12, false)
            assert.is_true(primaryButton:IsVisible())
            assert.is_true(secondaryButton:IsVisible())

            assert.is_true(line.expandQuest:IsVisible())

            assert.equal(20, inset)
        end)

        it("should add multiple requiredSourceItems entries as primary and secondary buttons", function()
            getItemSpellMock.returns("Use Quest Item", 111)
            getItemCountMock.returns(1)
            local primaryButton, secondaryButton = CreateFrame("Button"), CreateFrame("Button")
            local buttonIndex = 0

            TrackerLinePool.GetNextItemButton = function()
                if buttonIndex == 0 then
                    primaryButton.SetItem = spy.new(function()
                        return true
                    end)
                    primaryButton:Hide() -- initially item buttons are hidden
                    buttonIndex = buttonIndex + 1
                    return primaryButton
                else
                    secondaryButton.SetItem = spy.new(function()
                        return true
                    end)
                    secondaryButton:Hide() -- initially item buttons are hidden
                    return secondaryButton
                end
            end
            local quest = {
                Id = 1,
                requiredSourceItems = {123,456},
                Objectives = {},
                ObjectiveData = {},
            }
            local line = _GetMockedLine()

            local shouldContinue, inset = TrackerUtils.AddQuestItemButtons(quest, 0, line, false, true)

            assert.is_true(shouldContinue)
            assert.spy(primaryButton.SetItem).was.called_with(_, 123, 1, 12, false)
            assert.spy(secondaryButton.SetItem).was.called_with(_, 456, 1, 12, false)
            assert.is_true(primaryButton:IsVisible())
            assert.is_true(secondaryButton:IsVisible())

            assert.is_true(line.expandQuest:IsVisible())

            assert.equal(20, inset)
        end)

        it("should add second item of requiredSourceItems as primary button if first is not in the inventory", function()
            getItemSpellMock.returns("Use Quest Item", 111)
            getItemCountMock:revert()
            getItemCountMock = stub(QuestieLoader:ImportModule("QuestieCompat"), "GetItemCount", function(itemId)
                return itemId == 456 and 1 or 0
            end)
            dofile("Modules/Tracker/TrackerUtils.lua")
            local primaryButton = CreateFrame("Button")

            TrackerLinePool.GetNextItemButton = function()
                primaryButton.SetItem = spy.new(function()
                    return true
                end)
                primaryButton:Hide() -- initially item buttons are hidden
                return primaryButton
            end
            local quest = {
                Id = 1,
                requiredSourceItems = {123,456},
                Objectives = {},
                ObjectiveData = {},
            }
            local line = _GetMockedLine()

            local shouldContinue, inset = TrackerUtils.AddQuestItemButtons(quest, 0, line, false, true)

            assert.is_true(shouldContinue)
            assert.spy(primaryButton.SetItem).was.called_with(_, 456, 1, 12, false)
            assert.is_true(primaryButton:IsVisible())

            assert.is_true(line.expandQuest:IsVisible())
        end)

        it("should show expandQuest button without quest item", function()
            local quest = {
                Id = 1,
                Objectives = {},
                ObjectiveData = {},
            }
            local line = _GetMockedLine()

            local _, inset = TrackerUtils.AddQuestItemButtons(quest, 0, line, false, true)

            assert.is_true(line.expandQuest:IsVisible())

            assert.equal(0, inset)
        end)

        it("should hide expandQuest button for complete quests without quest item and collapseCompletedQuests is true", function()
            Questie.db.profile.collapseCompletedQuests = true
            local quest = {
                Id = 1,
                Objectives = {},
                ObjectiveData = {},
            }
            local line = _GetMockedLine()

            local _, inset = TrackerUtils.AddQuestItemButtons(quest, 1, line, true, false)

            assert.is_false(line.expandQuest:IsVisible())

            assert.equal(0, inset)
        end)

        it("should show expandQuest button and hide item buttons when quest is collapsed", function()
            Questie.db.char.collapsedQuests[1] = true
            getItemSpellMock.returns("Use Quest Item", 111)
            getItemCountMock.returns(1)
            TrackerLinePool.GetNextItemButton = spy.new(function() end)
            local quest = {
                Id = 1,
                sourceItemId = 123,
                requiredSourceItems = {456},
                Objectives = {},
                ObjectiveData = {},
            }
            local line = _GetMockedLine()

            TrackerUtils.AddQuestItemButtons(quest, 0, line, false, true)

            assert.spy(TrackerLinePool.GetNextItemButton).was.not_called()
            assert.is_true(line.expandQuest:IsVisible())
        end)

        it("should show expandQuest button when no primary button is added", function()
            getItemSpellMock.returns("Use Quest Item", 111)
            getItemCountMock.returns(1)
            local primaryButton = CreateFrame("Button")

            TrackerLinePool.GetNextItemButton = function()
                primaryButton.SetItem = spy.new(function()
                    return false
                end)
                primaryButton:Hide() -- initially item buttons are hidden
                return primaryButton
            end
            local quest = {
                Id = 1,
                sourceItemId = 123,
                requiredSourceItems = {456},
                Objectives = {},
                ObjectiveData = {},
            }
            local line = _GetMockedLine()

            TrackerUtils.AddQuestItemButtons(quest, 0, line, false, true)

            assert.is_false(primaryButton:IsVisible())
            assert.is_true(line.expandQuest:IsVisible())
        end)

        it("should hide expandQuest button and hide item buttons when quest is collapsed and collapseCompletedQuests is true", function()
            Questie.db.char.collapsedQuests[1] = true
            Questie.db.profile.collapseCompletedQuests = true
            getItemSpellMock.returns("Use Quest Item", 111)
            getItemCountMock.returns(1)
            TrackerLinePool.GetNextItemButton = spy.new(function() end)
            local quest = {
                Id = 1,
                sourceItemId = 123,
                requiredSourceItems = {456},
                Objectives = {},
                ObjectiveData = {},
            }
            local line = _GetMockedLine()

            TrackerUtils.AddQuestItemButtons(quest, 0, line, true, false)

            assert.spy(TrackerLinePool.GetNextItemButton).was.not_called()
            assert.is_false(line.expandQuest:IsVisible())
        end)

        describe("native quest items", function()
            local indexMock, button, quest

            before_each(function()
                indexMock = stub(QuestieLoader:ImportModule("QuestieCompat"), "GetQuestLogIndexByID", function() return 2 end)
                button = CreateFrame("Button")
                button.SetItem = spy.new(function() return true end)
                TrackerLinePool.GetNextItemButton = spy.new(function() return button end)
                quest = {Id = 91741, Objectives = {}, ObjectiveData = {}}
                _G.GetQuestLogSpecialItemInfo = spy.new(function() return "|Hitem:90001|h[Book]|h", nil, 1, false end)
                getItemCountMock.returns(1)
            end)

            after_each(function()
                indexMock:revert()
            end)

            it("skips missing bag counts and still offers other owned items", function()
                getItemCountMock.invokes(function(id) if id == 456 then return 1 end end)
                getItemSpellMock.returns("Use Book")
                quest.sourceItemId = 123
                quest.requiredSourceItems = {456}
                local items = TrackerUtils.GetQuestItemIds(quest, 0)
                assert.same({456}, items)
            end)

            it("uses Blizzard's quest item without database metadata", function()
                TrackerUtils.AddQuestItemButtons(quest, 0, _GetMockedLine(), false, true)

                assert.spy(_G.GetQuestLogSpecialItemInfo).was.called_with(2)
                assert.spy(button.SetItem).was.called_with(button, 90001, 91741, 12, true)
                assert.spy(getItemSpellMock).was.not_called()
            end)

            it("falls back to an owned database item when the native item is not in the inventory", function()
                getItemCountMock.invokes(function(itemId) return itemId == 456 and 1 or 0 end)
                getItemSpellMock.returns("Use Item")
                quest.sourceItemId = 456

                TrackerUtils.AddQuestItemButtons(quest, 0, _GetMockedLine(), false, true)

                assert.spy(button.SetItem).was.called(1)
                assert.spy(button.SetItem).was.called_with(button, 456, 91741, 12, false)
            end)

            it("deduplicates a native item also listed as a source and objective item", function()
                getItemSpellMock.returns("Use Book")
                quest.sourceItemId = 90001
                quest.requiredSourceItems = {90001}
                quest.ObjectiveData = {{Type = "item", Id = 90001}}

                TrackerUtils.AddQuestItemButtons(quest, 0, _GetMockedLine(), false, true)

                assert.spy(TrackerLinePool.GetNextItemButton).was.called(1)
                assert.spy(button.SetItem).was.called_with(button, 90001, 91741, 12, true)
            end)

            it("keeps a native action explicitly allowed after completion", function()
                _G.GetQuestLogSpecialItemInfo = function() return "|Hitem:90001|h[Book]|h", nil, 1, true end

                TrackerUtils.AddQuestItemButtons(quest, 1, _GetMockedLine(), true, false)

                assert.spy(button.SetItem).was.called_with(button, 90001, 91741, 12, true)
            end)

            it("hides a native action on additional Questie completion unless Blizzard allows it", function()
                quest.isComplete = true

                TrackerUtils.AddQuestItemButtons(quest, 0, _GetMockedLine(), true, false)

                assert.spy(TrackerLinePool.GetNextItemButton).was.not_called()
            end)
        end)

        _GetMockedLine = function()
            local line = CreateFrame("Frame")
            line:SetPoint("TOPLEFT", 0, 0)
            line:SetSize(1, 1)
            line.label = CreateFrame("Button")
            line.expandQuest = CreateFrame("Button")
            function line.expandQuest:SetShown(shown)
                if shown then self:Show() else self:Hide() end
            end
            line.expandQuest:Hide()
            line.expandZone = {zoneId = "Durotar"}
            return line
        end
    end)

    describe("HasQuest", function()
        local achievementIds, originalGetTrackedIds

        before_each(function()
            Questie.IsCata = false
            Questie.IsWotlk = false
            achievementIds = {}
            local AchievementTracking = QuestieLoader:ImportModule("AchievementTracking")
            originalGetTrackedIds = AchievementTracking.GetTrackedIds
            AchievementTracking.GetTrackedIds = function() return achievementIds end
        end)

        after_each(function()
            QuestieLoader:ImportModule("AchievementTracking").GetTrackedIds = originalGetTrackedIds
        end)

        it("should return true when a quest is tracked", function()
            QuestieTracker.GetNumTrackedQuests = function() return 1 end

            local hasQuest = TrackerUtils.HasQuest()

            assert.is_true(hasQuest)
        end)

        it("should return true when no quest is tracked but an achievement for Cata", function()
            QuestieTracker.GetNumTrackedQuests = function() return 0 end
            achievementIds = {1}
            Questie.IsCata = true
            Expansions.Current = Expansions.Cata

            local hasQuest = TrackerUtils.HasQuest()

            assert.is_true(hasQuest)
        end)

        it("should return true when no quest is tracked but an achievement for WotLK", function()
            QuestieTracker.GetNumTrackedQuests = function() return 0 end
            achievementIds = {1}
            Questie.IsWotlk = true
            Expansions.Current = Expansions.Wotlk

            local hasQuest = TrackerUtils.HasQuest()

            assert.is_true(hasQuest)
        end)

        it("should return false when no quest and achievement is tracked for Cata", function()
            QuestieTracker.GetNumTrackedQuests = function() return 0 end
            achievementIds = {}
            Questie.IsCata = true
            Expansions.Current = Expansions.Cata

            local hasQuest = TrackerUtils.HasQuest()

            assert.is_false(hasQuest)
        end)

        it("should return false when no quest and achievement is tracked for WotLK", function()
            QuestieTracker.GetNumTrackedQuests = function() return 0 end
            achievementIds = {}
            Questie.IsWotlk = true
            Expansions.Current = Expansions.Wotlk

            local hasQuest = TrackerUtils.HasQuest()

            assert.is_false(hasQuest)
        end)

        it("should return false when no quest is tracked", function()
            QuestieTracker.GetNumTrackedQuests = function() return 0 end

            local hasQuest = TrackerUtils.HasQuest()

            assert.is_false(hasQuest)
        end)

        it("should return true when no quest is tracked but a recipe", function()
            QuestieTracker.GetNumTrackedQuests = function() return 0 end
            QuestieLoader:ImportModule("TrackerRecipes").HasShownRecipes = function() return true end

            local hasQuest = TrackerUtils.HasQuest()

            assert.is_true(hasQuest)
        end)

        it("should return false when no quest is tracked and no tracked recipe can be shown yet", function()
            QuestieTracker.GetNumTrackedQuests = function() return 0 end
            local TrackerRecipes = QuestieLoader:ImportModule("TrackerRecipes")
            TrackerRecipes.HasTrackedRecipes = function() return true end
            TrackerRecipes.HasShownRecipes = function() return false end

            local hasQuest = TrackerUtils.HasQuest()

            assert.is_false(hasQuest)
        end)

        it("should return true when a single quest is tracked and it is not complete and complete quests should not show", function()
            QuestieTracker.GetNumTrackedQuests = function() return 1 end
            QuestieTracker.IsTrackedByQuestie = function() return true end
            Questie.db.profile.trackerShowCompleteQuests = false
            trackerQuests = {
                [1] = {
                    IsComplete = function() return 0 end
                }
            }

            local hasQuest = TrackerUtils.HasQuest()

            assert.is_true(hasQuest)
        end)

        it("should return true when a single quest is tracked and it is not complete but another is and complete quests should not show", function()
            QuestieTracker.GetNumTrackedQuests = function() return 1 end
            QuestieTracker.IsTrackedByQuestie = function(questId)
                return questId == 1
            end
            Questie.db.profile.trackerShowCompleteQuests = false
            trackerQuests = {
                [1] = {
                    Id = 1,
                    IsComplete = function() return 0 end
                },
                [2] = {
                    Id = 2,
                    IsComplete = function() return 1 end
                }
            }

            local hasQuest = TrackerUtils.HasQuest()

            assert.is_true(hasQuest)
        end)

        it("should return false when a quest is tracked and it is complete and complete quests should not show", function()
            QuestieTracker.GetNumTrackedQuests = function() return 1 end
            QuestieTracker.IsTrackedByQuestie = function() return true end
            Questie.db.profile.trackerShowCompleteQuests = false
            trackerQuests = {
                [1] = {
                    IsComplete = function() return 1 end
                }
            }

            local hasQuest = TrackerUtils.HasQuest()

            assert.is_false(hasQuest)
        end)
    end)

    describe("focus without verified enrichment", function()
        it("does not change existing focus when an unknown quest is selected", function()
            Questie.db.char.TrackerFocus = 11
            trackerQuests[91741] = {Id = 91741, Objectives = {}, SpecialObjectives = {}}

            assert.is_false(TrackerUtils:FocusQuest(91741))
            assert.are.equal(11, Questie.db.char.TrackerFocus)
        end)

        it("can focus a known finisher even when the completed quest has a new log objective", function()
            local original = {Id = 54, Objectives = {}, Finisher = {NPC = {240}}}
            ActiveQuests.Add(54, original)
            local QuestieDB = QuestieLoader:ImportModule("QuestieDB")
            QuestieDB.GetQuest = function() return original end
            trackerQuests[54] = {
                Id = 54, enrichment = original, Finisher = original.Finisher,
                Objectives = {{Index = 1, Type = "log"}}, IsComplete = function() return 1 end,
            }

            assert.is_true(TrackerUtils:FocusQuest(54))
            assert.are.equal(54, Questie.db.char.TrackerFocus)
            assert.is_nil(original.FadeIcons)
        end)
    end)

    describe("map commands recheck current eligibility", function()

        it("rejects whole-quest focus when only some live objectives are verified", function()
            trackerQuests[100] = {
                Id = 100, enrichment = {Id = 100},
                Objectives = {{enrichment = {Index = 3, spawnList = {{}}}}, {Description = "Unknown step"}},
                SpecialObjectives = {}, IsComplete = function() return 0 end,
            }
            Questie.db.char.TrackerFocus = 11

            assert.is_false(TrackerUtils:FocusQuest(100))
            assert.are.equal(11, Questie.db.char.TrackerFocus)
        end)

        it("navigates using the refreshed display quest and its verified locations", function()
            local original = {Id = 100}
            local quest = {
                Id = 100, enrichment = original, Objectives = {{enrichment = {Index = 3, spawnList = {{}}}}},
                SpecialObjectives = {}, IsComplete = function() return 0 end,
            }
            trackerQuests[100] = quest
            local distance = QuestieLoader:ImportModule("DistanceUtils")
            distance.GetNearestSpawnForQuest = spy.new(function() return {50, 60}, 12, "Wolf" end)
            TrackerUtils.SetTomTomTarget = spy.new(function() end)

            assert.is_true(TrackerUtils.SetQuestTomTomTarget(100, original))
            assert.spy(TrackerData.RefreshQuest).was.called_with(100)
            assert.spy(distance.GetNearestSpawnForQuest).was.called_with(quest)
            assert.spy(TrackerUtils.SetTomTomTarget).was.called_with(TrackerUtils, "Wolf", 12, 50, 60)
        end)

        it("does not navigate a quest whose original enrichment was replaced", function()
            trackerQuests[100] = {
                Id = 100, enrichment = {Id = 100}, Objectives = {{enrichment = {Index = 3, spawnList = {{}}}}},
                SpecialObjectives = {}, IsComplete = function() return 0 end,
            }
            local distance = QuestieLoader:ImportModule("DistanceUtils")
            distance.GetNearestSpawnForQuest = spy.new(function() end)

            assert.is_false(TrackerUtils.SetQuestTomTomTarget(100, {Id = 100}))
            assert.spy(distance.GetNearestSpawnForQuest).was.not_called()
        end)
    end)

    describe("Blizzard super tracking", function()
        local compat
        local superTrackedQuestId
        local original

        before_each(function()
            compat = QuestieLoader:ImportModule("QuestieCompat")
            superTrackedQuestId = nil
            compat.GetSuperTrackedQuestID = function() return superTrackedQuestId end
            compat.SetSuperTrackedQuestID = spy.new(function(questId) superTrackedQuestId = questId end)
            compat.ClearSuperTrackedQuest = spy.new(function() superTrackedQuestId = nil end)

            original = {Id = 54, Objectives = {}, Finisher = {NPC = {240}}}
            ActiveQuests.Add(54, original)
            QuestieLoader:ImportModule("QuestieDB").GetQuest = function() return original end
            trackerQuests[54] = {
                Id = 54, enrichment = original, Finisher = original.Finisher,
                Objectives = {}, IsComplete = function() return 1 end,
            }
        end)

        it("keeps local selection separate from super tracking and routes only on request", function()
            local old = _G.ShortestPathForever
            local navigate = spy.new(function() return true end)
            local distance = stub(QuestieLoader:ImportModule("DistanceUtils"), "GetNearestSpawnForQuest", function() return {25, 60}, 40 end)
            local zone = stub(QuestieLoader:ImportModule("ZoneDB"), "GetUiMapIdByAreaId", function() return 1429 end)
            trackerQuests[54].name = "Turn in"
            _G.ShortestPathForever = nil
            assert.is_true(TrackerUtils:FocusQuest(54, original, true))
            TrackerUtils.RouteSelectedQuest(54)
            _G.ShortestPathForever = {API = {Navigate = navigate}}
            TrackerUtils.RouteSelectedQuest(54)
            TrackerUtils:UnFocus()
            TrackerUtils.RouteSelectedQuest(54)
            _G.ShortestPathForever = old
            distance:revert()
            zone:revert()
            assert.spy(navigate).was.called(1)
            assert.spy(navigate).was.called_with("DevsQuestTracker", 1429, 0.25, 0.6, "Turn in")
            assert.spy(compat.SetSuperTrackedQuestID).was.not_called()
            assert.spy(compat.ClearSuperTrackedQuest).was.not_called()
            assert.is_nil(Questie.db.char.trackerLocalSelection)
        end)

        it("routes a local native quest using normalized Blizzard coordinates", function()
            local old, log = _G.ShortestPathForever, _G.C_QuestLog
            local navigate = spy.new(function() return true end)
            _G.ShortestPathForever = {API = {Navigate = navigate}}
            _G.C_QuestLog = {GetNextWaypoint = function(id) return 1436, 0.6, 0.4 end}
            trackerQuests[55] = {Id = 55, name = "Native", Objectives = {}}
            TrackerUtils:FocusQuest(55, nil, true)
            TrackerUtils.RouteSelectedQuest(55)
            C_QuestLog.GetNextWaypoint = function() return 1436, 2, 0.4 end
            TrackerUtils.RouteSelectedQuest(55)
            _G.ShortestPathForever, _G.C_QuestLog = old, log
            assert.spy(navigate).was.called(1)
            assert.spy(navigate).was.called_with("DevsQuestTracker", 1436, 0.6, 0.4, "Native")
            assert.spy(compat.SetSuperTrackedQuestID).was.not_called()
        end)

        it("should super track a focused quest", function()
            TrackerUtils:FocusQuest(54)

            assert.spy(compat.SetSuperTrackedQuestID).was.called_with(54)
        end)

        it("should not super track a quest that can not be focused", function()
            trackerQuests[91741] = {Id = 91741, Objectives = {}, SpecialObjectives = {}}

            TrackerUtils:FocusQuest(91741)

            assert.spy(compat.SetSuperTrackedQuestID).was.not_called()
        end)

        it("should clear super tracking when unfocusing the super tracked quest", function()
            Questie.db.char.TrackerFocus = 54
            superTrackedQuestId = 54

            TrackerUtils:UnFocus()

            assert.spy(compat.ClearSuperTrackedQuest).was.called()
        end)

        it("should have cleared the focus when super tracking changes notify right away", function()
            Questie.db.char.TrackerFocus = 54
            superTrackedQuestId = 54
            local focusSeenOnClear
            compat.ClearSuperTrackedQuest = function() focusSeenOnClear = Questie.db.char.TrackerFocus or false end

            TrackerUtils:UnFocus()

            assert.is_false(focusSeenOnClear)
        end)

        it("should keep super tracking of another quest when unfocusing", function()
            Questie.db.char.TrackerFocus = 54
            superTrackedQuestId = 99

            TrackerUtils:UnFocus()

            assert.spy(compat.ClearSuperTrackedQuest).was.not_called()
        end)
    end)

    describe("GetCompletionText", function()
        it("should return API completion text", function()
            _G.GetQuestLogCompletionText = function() return "Return to that NPC" end
            _G.GetQuestLogIndexByID = function() return 1 end
            local quest = {Id = 1}

            local text = TrackerUtils:GetCompletionText(quest)

            assert.is_equal("Return to that NPC", text)
        end)

        it("should return quest description when GetQuestLogCompletionText API is not available", function()
            _G.GetQuestLogCompletionText = nil
            local quest = {Id = 1, Description = {"Return to that other NPC"}}

            local text = TrackerUtils:GetCompletionText(quest)

            assert.is_equal("Return to that other NPC", text)
        end)

        it("should return quest description when API does not return a completion text", function()
            _G.GetQuestLogCompletionText = function() return nil end
            _G.GetQuestLogIndexByID = function() return 1 end
            local quest = {Id = 1, Description = {"Return to that other NPC"}}

            local text = TrackerUtils:GetCompletionText(quest)

            assert.is_equal("Return to that other NPC", text)
        end)

        it("should return nil when API does not return a completion text and quest also has no description", function()
            _G.GetQuestLogCompletionText = nil
            local quest = {Id = 1}

            local text = TrackerUtils:GetCompletionText(quest)

            assert.is_equal(nil, text)
        end)
    end)

    describe("ShareQuest", function()
        local originalInCombat, pushMock, printMock

        before_each(function()
            originalInCombat = _G.InCombatLockdown
            pushMock = stub(QuestieLoader:ImportModule("QuestieCompat"), "PushQuest")
            printMock = stub(Questie, "Print")
        end)

        after_each(function()
            _G.InCombatLockdown = originalInCombat
            pushMock:revert()
            printMock:revert()
        end)

        it("should share the quest", function()
            _G.InCombatLockdown = function() return false end

            TrackerUtils.ShareQuest(783)

            assert.stub(pushMock).was.called_with(783)
            assert.stub(printMock).was.not_called()
        end)

        it("should print a message and not share the quest in combat", function()
            _G.InCombatLockdown = function() return true end

            TrackerUtils.ShareQuest(783)

            assert.stub(pushMock).was.not_called()
            assert.stub(printMock).was.called_with(Questie, "Can't share a Quest while in combat.")
        end)
    end)

    describe("CanShareQuest", function()
        local originalIsInGroup, pushableMock

        before_each(function()
            originalIsInGroup = _G.IsInGroup
            pushableMock = stub(QuestieLoader:ImportModule("QuestieCompat"), "IsQuestPushable", function() return true end)
        end)

        after_each(function()
            _G.IsInGroup = originalIsInGroup
            pushableMock:revert()
        end)

        it("should allow sharing a pushable quest in a group", function()
            _G.IsInGroup = function() return true end

            assert.is_true(TrackerUtils.CanShareQuest(783))
            assert.stub(pushableMock).was.called_with(783)
        end)

        it("should not allow sharing outside of a group", function()
            _G.IsInGroup = function() return false end

            assert.is_false(TrackerUtils.CanShareQuest(783))
        end)

        it("should not allow sharing a quest that is not pushable", function()
            _G.IsInGroup = function() return true end
            pushableMock:revert()
            pushableMock = stub(QuestieLoader:ImportModule("QuestieCompat"), "IsQuestPushable", function() return false end)

            assert.is_false(TrackerUtils.CanShareQuest(783))
        end)
    end)

    describe("GetQuestGroupName", function()
        it("uses the native header when sorting by zone", function()
            Questie.db.profile.trackerSortObjectives = "byZone"

            assert.are.equal("Northshire Abbey", TrackerUtils.GetQuestGroupName({Id = 1, zoneName = "Northshire Abbey", zoneOrSort = 12}))
        end)

        it("uses the sort mode's single group instead of the zone in other sort modes", function()
            Questie.db.profile.trackerSortObjectives = "byLevel"

            assert.are.equal("Quests (By Level)", TrackerUtils.GetQuestGroupName({Id = 1, zoneName = "Northshire Abbey", zoneOrSort = 12}))
        end)
    end)

    describe("GetSortedQuestIds", function()
        local focusButton

        before_each(function()
            trackerQuests = {}
            Questie.db.profile.trackerSortObjectives = "byZone"
            QuestieLib.GetQuestTypeSuffix = function() return "" end
            focusButton = QuestieLoader:ImportModule("QuestFocusButton")
            focusButton.GetAutoPinnedQuestId = function() end

            dofile("Modules/Tracker/Sorter/Sorter.lua")
            dofile("Modules/Tracker/Sorter/byComplete.lua")
            dofile("Modules/Tracker/Sorter/byAcceptOrder.lua")
            dofile("Modules/Tracker/Sorter/byLevel.lua")
            dofile("Modules/Tracker/Sorter/byZone.lua")
            dofile("Modules/Tracker/QuestAcceptOrder.lua")

            _G.C_Map = {
                GetAreaInfo = function(zoneId)
                    local zoneNames = {
                        [ZoneIDs.DUN_MOROGH] = "Dun Morogh",
                        [ZoneIDs.DUROTAR] = "Durotar",
                        [ZoneIDs.ELWYNN_FOREST] = "Elwynn Forest",
                        [ZoneIDs.ZUL_DRAK] = "Zul'Drak",
                    }
                    return zoneNames[zoneId]
                end
            }
        end)

        it("uses native headers for quests absent from the database", function()
            trackerQuests = {
                [91741] = {Id = 91741, level = 2, zoneName = "Northshire Abbey", Objectives = {}, IsComplete = function() return 1 end},
            }

            local ids, details = TrackerUtils:GetSortedQuestIds()

            assert.are.same({91741}, ids)
            assert.spy(TrackerData.Refresh).was.not_called()
            assert.are.equal("Northshire Abbey", details[91741].zoneName)
            assert.are.equal(trackerQuests[91741], details[91741].quest)
            assert.is_nil(next(ActiveQuests.GetAll()))
        end)

        it("puts pinned quests in a separate group without losing their details", function()
            Questie.db.char.PinnedQuests[2] = true
            trackerQuests = {
                [1] = {Id = 1, level = 2, zoneName = "Northshire Abbey", Objectives = {}, IsComplete = function() return 0 end},
                [2] = {Id = 2, level = 3, zoneName = "Elwynn Forest", Objectives = {}, IsComplete = function() return 0 end},
            }

            local ids, details, pinnedIds = TrackerUtils:GetSortedQuestIds()

            assert.are.same({1}, ids)
            assert.are.same({2}, pinnedIds)
            assert.are.equal(trackerQuests[2], details[2].quest)
        end)

        it("returns an unfocused quest to its zone and retains separately pinned quests", function()
            Questie.db.char.PinnedQuests[2] = true
            trackerQuests = {
                [1] = {Id = 1, level = 2, zoneName = "Northshire Abbey", Objectives = {}, IsComplete = function() return 0 end},
                [2] = {Id = 2, level = 3, zoneName = "Elwynn Forest", Objectives = {}, IsComplete = function() return 0 end},
            }
            local focusedId = 1
            focusButton.GetAutoPinnedQuestId = function() return focusedId end

            local ids, _, pinnedIds = TrackerUtils:GetSortedQuestIds()
            assert.are.same({}, ids)
            assert.are.same(2, #pinnedIds)

            focusedId = nil
            ids, _, pinnedIds = TrackerUtils:GetSortedQuestIds()
            assert.are.same({1}, ids)
            assert.are.same({2}, pinnedIds)

            -- Focusing the same quest that was manually pinned neither duplicates nor removes its pin.
            focusedId = 2
            ids, _, pinnedIds = TrackerUtils:GetSortedQuestIds()
            assert.are.same({1}, ids)
            assert.are.same({2}, pinnedIds)

            focusedId = nil
            ids, _, pinnedIds = TrackerUtils:GetSortedQuestIds()
            assert.are.same({1}, ids)
            assert.are.same({2}, pinnedIds)
        end)

        it("moves completed manual pins into Completed and respects original grouping", function()
            local profile = Questie.db.profile
            profile.trackerGroupCompletedQuests = true
            Questie.db.char.PinnedQuests[1] = true
            QuestieTracker.IsTrackedByQuestie = function(id) return id ~= 4 end
            trackerQuests = {}
            for id, state in ipairs({1, 1, -1, 1, 0}) do
                trackerQuests[id] = {
                    Id = id, level = id, zoneName = "Northshire Abbey", Objectives = {},
                    IsComplete = function() return state end,
                }
            end
            trackerQuests[3].isComplete = true
            trackerQuests[5].isComplete = true

            local ids, _, pinnedIds, completedIds = TrackerUtils:GetSortedQuestIds()
            assert.are.same({3, 4}, ids)
            assert.are.same({}, pinnedIds)
            assert.are.same({1, 2, 5}, completedIds)
            assert.is_nil(Questie.db.char.PinnedQuests[1])

            profile.trackerGroupCompletedQuests = false
            Questie.db.char.PinnedQuests[1] = true
            ids, _, pinnedIds, completedIds = TrackerUtils:GetSortedQuestIds()
            assert.are.same({2, 3, 4, 5}, ids)
            assert.are.same({1}, pinnedIds)
            assert.are.same({}, completedIds)
        end)

        it("moves focused and manually pinned quests only once when they become ready", function()
            Questie.db.profile.trackerGroupCompletedQuests = true
            QuestieTracker.IsTrackedByQuestie = function() return true end
            focusButton.GetAutoPinnedQuestId = function() return 1 end
            local pins = Questie.db.char.PinnedQuests
            pins[2], pins[3] = true, true
            local states = {0, 0, 0}
            for id = 1, 3 do
                trackerQuests[id] = {Id = id, level = id, zoneName = "Elwynn Forest", Objectives = {},
                    IsComplete = function() return states[id] end}
            end
            local _, _, pinned, completed = TrackerUtils:GetSortedQuestIds()
            assert.are.same({1, 2, 3}, pinned)
            assert.are.same({}, completed)
            states[1], trackerQuests[2].isComplete = 1, true
            for refresh = 1, 2 do
                local ids, _, remaining, ready = TrackerUtils:GetSortedQuestIds()
                assert.are.same({}, ids)
                assert.are.same({3}, remaining)
                assert.are.same({1, 2}, ready)
                assert.are.same({[3] = true}, pins)
            end
        end)

        it("does not treat pending or zero-total objectives as completed", function()
            trackerQuests = {
                [1] = {Id = 1, level = 2, zoneName = "Northshire Abbey", Objectives = {}, objectivesLoaded = false,
                    IsComplete = function() return 0 end},
                [2] = {Id = 2, level = 2, zoneName = "Northshire Abbey", Objectives = {{Collected = 0, Needed = 0, Completed = false}},
                    IsComplete = function() return 0 end},
                [3] = {Id = 3, level = 2, zoneName = "Northshire Abbey", Objectives = {{Collected = 0, Needed = 0, Completed = true}},
                    IsComplete = function() return 0 end},
            }

            local _, details = TrackerUtils:GetSortedQuestIds()

            assert.are.equal(0, details[1].questCompletePercent)
            assert.are.equal(0, details[2].questCompletePercent)
            assert.are.equal(1, details[3].questCompletePercent)
        end)

        it("should return quest IDs correctly sorted for 'byZone' sorting", function()
            Questie.db.profile.trackerSortObjectives = "byZone"
            trackerQuests = {
                [1] = {Id = 1, level = 10, zoneOrSort = ZoneIDs.DUROTAR, IsComplete = function() return 1 end},
                [2] = {Id = 2, level = 5, zoneOrSort = ZoneIDs.ELWYNN_FOREST, IsComplete = function() return 1 end},
                [3] = {Id = 3, level = 80, zoneOrSort = ZoneIDs.ZUL_DRAK, IsComplete = function() return 1 end},
                [4] = {Id = 4, level = 15, zoneOrSort = ZoneIDs.DUROTAR, IsComplete = function() return 1 end},
                [5] = {Id = 5, level = 6, zoneOrSort = ZoneIDs.ELWYNN_FOREST, IsComplete = function() return 1 end},
                [6] = {Id = 6, level = 5, zoneOrSort = ZoneIDs.DUROTAR, IsComplete = function() return 1 end},
                [7] = {Id = 7, level = 79, zoneOrSort = ZoneIDs.ZUL_DRAK, IsComplete = function() return 1 end},
                [8] = {Id = 8, level = 10, zoneOrSort = ZoneIDs.DUN_MOROGH, IsComplete = function() return 1 end},
                [9] = {Id = 9, level = 12, zoneOrSort = ZoneIDs.DUROTAR, IsComplete = function() return 1 end},
                [10] = {Id = 10, level = 12, zoneOrSort = ZoneIDs.DUROTAR, IsComplete = function() return 1 end},
                [11] = {Id = 11, level = 12, zoneOrSort = ZoneIDs.DUROTAR, IsComplete = function() return 1 end},
                [12] = {Id = 12, level = 12, zoneOrSort = ZoneIDs.DUROTAR, IsComplete = function() return 1 end},
                [13] = {Id = 13, level = 12, zoneOrSort = ZoneIDs.DUROTAR, IsComplete = function() return 1 end},
            }

            QuestieLib.GetQuestTypeSuffix = function(_, questId)
                local suffixes = {
                    [11] = "D",
                    [12] = "+", -- Elite has higher prio than dungeon
                }
                return suffixes[questId] or ""
            end

            local sortedIds = TrackerUtils:GetSortedQuestIds()

            assert.are_same({8, 6, 1, 9, 10, 13, 12, 11, 4, 2, 5, 7, 3}, sortedIds)
        end)

        describe("zone proximity", function()
            local DistanceUtils, ZoneDB
            local originalDistanceQuery, originalMapLookup, originalIsInInstance
            local originalQuestLog, originalSecondsToTime, questTimers

            local function _NewQuest(id, zoneName, distance, complete)
                return {
                    Id = id,
                    level = 10,
                    zoneName = zoneName,
                    Objectives = {},
                    distance = distance,
                    IsComplete = function() return complete or 0 end,
                }
            end

            before_each(function()
                DistanceUtils = QuestieLoader:ImportModule("DistanceUtils")
                ZoneDB = QuestieLoader:ImportModule("ZoneDB")
                originalDistanceQuery = DistanceUtils.GetNearestSpawnForQuest
                originalMapLookup = ZoneDB.GetUiMapIdByAreaId
                originalIsInInstance = _G.IsInInstance
                originalQuestLog, originalSecondsToTime = _G.C_QuestLog, _G.SecondsToTime
                questTimers = {}
                _G.C_QuestLog = {GetQuestTimers = function() return questTimers end}
                _G.SecondsToTime = function(seconds) return tostring(seconds) end
                dofile("Modules/Tracker/TrackerQuestTimers.lua")

                Questie.db.profile.trackerSortObjectives = "byZonePlayerProximity"
                QuestieTracker.IsTrackedByQuestie = function() return true end
                _G.IsInInstance = function() return true end
                _G.C_Map.GetBestMapForUnit = function() return 1 end
                _G.C_Map.GetMapInfo = function() return {name = "Kalimdor", mapType = 2} end
                ZoneDB.GetUiMapIdByAreaId = function(_, zoneId) return zoneId end
                DistanceUtils.GetNearestSpawnForQuest = function(quest)
                    if quest.distance then
                        return {50, 50}, 1, "Quest location", quest.distance
                    end
                    return nil, nil, nil, 999999999
                end

                trackerQuests = {
                    [1] = _NewQuest(1, "Zulu", 30),
                    [2] = _NewQuest(2, "Alpha", 100),
                    [3] = _NewQuest(3, "Zulu", 10),
                    [4] = _NewQuest(4, "Alpha", 200),
                }
            end)

            after_each(function()
                DistanceUtils.GetNearestSpawnForQuest = originalDistanceQuery
                ZoneDB.GetUiMapIdByAreaId = originalMapLookup
                _G.IsInInstance = originalIsInInstance
                _G.C_QuestLog, _G.SecondsToTime = originalQuestLog, originalSecondsToTime
            end)

            it("orders groups by their nearest quest and keeps each group's quests together", function()
                local sortedIds = TrackerUtils:GetSortedQuestIds()

                assert.are.same({3, 1, 2, 4}, sortedIds)
            end)

            it("reverses both group proximity and quest proximity within each group", function()
                Questie.db.profile.trackerSortObjectives = "byZonePlayerProximityReversed"

                local sortedIds = TrackerUtils:GetSortedQuestIds()

                assert.are.same({4, 2, 1, 3}, sortedIds)
            end)

            it("places groups without coordinates after groups with known locations", function()
                trackerQuests[5] = _NewQuest(5, "Aardvark")

                local sortedIds = TrackerUtils:GetSortedQuestIds()

                assert.are.same({3, 1, 2, 4, 5}, sortedIds)
            end)

            it("keeps groups without coordinates last when proximity is reversed", function()
                Questie.db.profile.trackerSortObjectives = "byZonePlayerProximityReversed"
                trackerQuests[5] = _NewQuest(5, "Aardvark")

                local sortedIds = TrackerUtils:GetSortedQuestIds()

                assert.are.same({4, 2, 1, 3, 5}, sortedIds)
            end)

            it("breaks equal group distances by the group name", function()
                trackerQuests[2].distance = 10

                local sortedIds = TrackerUtils:GetSortedQuestIds()

                assert.are.same({2, 4, 3, 1}, sortedIds)
            end)

            it("orders groups by name when every group lacks coordinates", function()
                trackerQuests = {
                    [1] = _NewQuest(1, "Zulu"),
                    [2] = _NewQuest(2, "Alpha"),
                }

                local sortedIds = TrackerUtils:GetSortedQuestIds()

                assert.are.same({2, 1}, sortedIds)
            end)

            it("excludes untracked quests from a group's nearest distance", function()
                trackerQuests[5] = _NewQuest(5, "Alpha", 1)
                QuestieTracker.IsTrackedByQuestie = function(questId) return questId ~= 5 end

                local sortedIds = TrackerUtils:GetSortedQuestIds()

                assert.are.same({3, 1, 5, 2, 4}, sortedIds)
            end)

            it("excludes hidden completed quests from a group's nearest distance", function()
                Questie.db.profile.trackerShowCompleteQuests = false
                trackerQuests[5] = _NewQuest(5, "Alpha", 1, 1)

                local sortedIds = TrackerUtils:GetSortedQuestIds()

                assert.are.same({3, 1, 5, 2, 4}, sortedIds)
            end)

            it("excludes hidden quests marked complete by native quest data", function()
                Questie.db.profile.trackerShowCompleteQuests = false
                trackerQuests[5] = _NewQuest(5, "Alpha", 1)
                trackerQuests[5].isComplete = true

                local sortedIds = TrackerUtils:GetSortedQuestIds()

                assert.are.same({3, 1, 5, 2, 4}, sortedIds)
            end)

            it("includes visible completed quests when ranking their group", function()
                trackerQuests[5] = _NewQuest(5, "Alpha", 1, 1)

                local sortedIds = TrackerUtils:GetSortedQuestIds()

                assert.are.same({5, 2, 4, 3, 1}, sortedIds)
            end)

            it("includes an active completed timed quest on its first layout", function()
                Questie.db.profile.trackerShowCompleteQuests = false
                trackerQuests[5] = _NewQuest(5, "Alpha", 1, 1)
                questTimers = {{questID = 5, questTimer = 60}}

                assert.is_nil(trackerQuests[5].trackTimedQuest)

                local sortedIds = TrackerUtils:GetSortedQuestIds()

                assert.is_true(trackerQuests[5].trackTimedQuest)
                assert.are.same({5, 2, 4, 3, 1}, sortedIds)
            end)

            it("clears an expired timer before ranking a hidden completed quest", function()
                Questie.db.profile.trackerShowCompleteQuests = false
                trackerQuests[5] = _NewQuest(5, "Alpha", 1, 1)
                trackerQuests[5].trackTimedQuest = true

                local sortedIds = TrackerUtils:GetSortedQuestIds()

                assert.is_false(trackerQuests[5].trackTimedQuest)
                assert.are.same({3, 1, 5, 2, 4}, sortedIds)
            end)

            it("uses fresh quest distances on each tracker sort", function()
                local sortedIds = TrackerUtils:GetSortedQuestIds()

                assert.are.same({3, 1, 2, 4}, sortedIds)

                trackerQuests[2].distance = 0
                sortedIds = TrackerUtils:GetSortedQuestIds()

                assert.are.same({2, 4, 3, 1}, sortedIds)
            end)
        end)

        it("should return quest IDs correctly sorted for 'byComplete' sorting", function()
            Questie.db.profile.trackerSortObjectives = "byComplete"
            trackerQuests = {
                [1] = {Id = 1, level = 10, IsComplete = function() return 0 end, Objectives = {{Collected = 0, Needed = 1}}},
                [2] = {Id = 2, level = 5, IsComplete = function() return 1 end},
                [3] = {Id = 3, level = 10, IsComplete = function() return 0 end, Objectives = {{Collected = 5, Needed = 10}}},
                [4] = {Id = 4, level = 15, IsComplete = function() return 0 end, Objectives = {{Collected = 5, Needed = 10}}},
                [5] = {Id = 5, level = 10, IsComplete = function() return 0 end, Objectives = {{Collected = 5, Needed = 10}}},
                [6] = {Id = 6, level = 5, IsComplete = function() return 1 end},
                [7] = {Id = 7, level = 10, IsComplete = function() return 1 end},
                [8] = {Id = 8, level = 5, IsComplete = function() return 1 end},
                [9] = {Id = 9, level = 10, IsComplete = function() return 0 end, Objectives = {{Collected = 9, Needed = 10}}},
            }

            QuestieLib.GetQuestTypeSuffix = function(_, questId)
                local suffixes = {
                    [6] = "D",
                    [8] = "+", -- Elite has higher prio than dungeon
                }
                return suffixes[questId] or ""
            end

            local sortedIds = TrackerUtils:GetSortedQuestIds()

            assert.are_same({2, 8, 6, 7, 9, 3, 5, 4, 1}, sortedIds)
        end)

        it("should return quest IDs correctly sorted for 'byCompleteReversed' sorting", function()
            Questie.db.profile.trackerSortObjectives = "byCompleteReversed"
            trackerQuests = {
                [1] = {Id = 1, level = 10, IsComplete = function() return 0 end, Objectives = {{Collected = 0, Needed = 1}}},
                [2] = {Id = 2, level = 5, IsComplete = function() return 1 end},
                [3] = {Id = 3, level = 10, IsComplete = function() return 0 end, Objectives = {{Collected = 5, Needed = 10}}},
                [4] = {Id = 4, level = 15, IsComplete = function() return 0 end, Objectives = {{Collected = 5, Needed = 10}}},
                [5] = {Id = 5, level = 10, IsComplete = function() return 0 end, Objectives = {{Collected = 5, Needed = 10}}},
                [6] = {Id = 6, level = 5, IsComplete = function() return 1 end},
                [7] = {Id = 7, level = 10, IsComplete = function() return 1 end},
                [8] = {Id = 8, level = 5, IsComplete = function() return 1 end},
                [9] = {Id = 9, level = 10, IsComplete = function() return 0 end, Objectives = {{Collected = 9, Needed = 10}}},
            }

            QuestieLib.GetQuestTypeSuffix = function(_, questId)
                local suffixes = {
                    [6] = "D",
                    [8] = "+", -- Elite has higher prio than dungeon
                }
                return suffixes[questId] or ""
            end

            local sortedIds = TrackerUtils:GetSortedQuestIds()

            assert.are_same({1, 3, 5, 4, 9, 2, 8, 6, 7}, sortedIds)
        end)

        it("should return quest IDs correctly sorted for 'byLevel' sorting", function()
            Questie.db.profile.trackerSortObjectives = "byLevel"
            trackerQuests = {
                [1] = {Id = 1, level = 10, IsComplete = function() return 1 end},
                [2] = {Id = 2, level = 5, IsComplete = function() return 1 end},
                [3] = {Id = 3, level = 10, IsComplete = function() return 1 end},
                [4] = {Id = 4, level = 15, IsComplete = function() return 1 end},
                [5] = {Id = 5, level = 10, IsComplete = function() return 1 end},
                [6] = {Id = 6, level = 5, IsComplete = function() return 1 end},
            }

            QuestieLib.GetQuestTypeSuffix = function(_, questId)
                local suffixes = {
                    [3] = "D",
                    [5] = "+", -- Elite has higher prio than dungeon
                }
                return suffixes[questId] or ""
            end

            local sortedIds = TrackerUtils:GetSortedQuestIds()

            assert.are_same({2, 6, 1, 5, 3, 4}, sortedIds)
        end)

        it("should return quest IDs correctly sorted for 'byLevelReversed' sorting", function()
            Questie.db.profile.trackerSortObjectives = "byLevelReversed"
            trackerQuests = {
                [1] = {Id = 1, level = 10, IsComplete = function() return 1 end},
                [2] = {Id = 2, level = 5, IsComplete = function() return 1 end},
                [3] = {Id = 3, level = 10, IsComplete = function() return 1 end},
                [4] = {Id = 4, level = 15, IsComplete = function() return 1 end},
                [5] = {Id = 5, level = 10, IsComplete = function() return 1 end},
                [6] = {Id = 6, level = 5, IsComplete = function() return 1 end},
            }

            QuestieLib.GetQuestTypeSuffix = function(_, questId)
                local suffixes = {
                    [3] = "D",
                    [5] = "+", -- Elite has higher prio than dungeon
                }
                return suffixes[questId] or ""
            end

            local sortedIds = TrackerUtils:GetSortedQuestIds()

            assert.are_same({4, 1, 5, 3, 2, 6}, sortedIds)
        end)

        it("should return quest IDs correctly sorted for 'byLatest' sorting", function()
            Questie.db.profile.trackerSortObjectives = "byLatest"
            trackerQuests = {
                [1] = {Id = 1, level = 10, IsComplete = function() return 1 end},
                [2] = {Id = 2, level = 5, IsComplete = function() return 1 end},
                [3] = {Id = 3, level = 10, IsComplete = function() return 1 end},
                [4] = {Id = 4, level = 15, IsComplete = function() return 1 end},
                [5] = {Id = 5, level = 10, IsComplete = function() return 1 end},
                [6] = {Id = 6, level = 10, IsComplete = function() return 1 end},
                [7] = {Id = 7, level = 10, IsComplete = function() return 1 end},
                [8] = {Id = 8, level = 10, IsComplete = function() return 1 end},
                [9] = {Id = 9, level = 5, IsComplete = function() return 1 end},
            }
            -- Quests 5 to 9 were accepted before the journey recorded them
            Questie.db.char.journey = {
                {Event = "Quest", SubType = "Accept", Quest = 3, Timestamp = 1},
                {Event = "Quest", SubType = "Accept", Quest = 1, Timestamp = 2},
                {Event = "Level", NewLevel = 11, Timestamp = 3},
                {Event = "Quest", SubType = "Accept", Quest = 4, Timestamp = 4},
                {Event = "Quest", SubType = "Abandon", Quest = 3, Timestamp = 5},
                {Event = "Quest", SubType = "Accept", Quest = 2, Timestamp = 5},
                {Event = "Quest", SubType = "Accept", Quest = 3, Timestamp = 6},
            }

            QuestieLib.GetQuestTypeSuffix = function(_, questId)
                local suffixes = {
                    [6] = "D",
                    [7] = "+", -- Elite has higher prio than dungeon
                }
                return suffixes[questId] or ""
            end

            local sortedIds = TrackerUtils:GetSortedQuestIds()

            assert.are_same({3, 2, 4, 1, 9, 5, 8, 7, 6}, sortedIds)
        end)

        it("should return quest IDs correctly sorted for 'byLatestReversed' sorting", function()
            Questie.db.profile.trackerSortObjectives = "byLatestReversed"
            trackerQuests = {
                [1] = {Id = 1, level = 10, IsComplete = function() return 1 end},
                [2] = {Id = 2, level = 5, IsComplete = function() return 1 end},
                [3] = {Id = 3, level = 10, IsComplete = function() return 1 end},
                [4] = {Id = 4, level = 15, IsComplete = function() return 1 end},
                [5] = {Id = 5, level = 10, IsComplete = function() return 1 end},
                [6] = {Id = 6, level = 10, IsComplete = function() return 1 end},
                [7] = {Id = 7, level = 10, IsComplete = function() return 1 end},
                [8] = {Id = 8, level = 10, IsComplete = function() return 1 end},
                [9] = {Id = 9, level = 5, IsComplete = function() return 1 end},
            }
            -- Quests 5 to 9 were accepted before the journey recorded them
            Questie.db.char.journey = {
                {Event = "Quest", SubType = "Accept", Quest = 3, Timestamp = 1},
                {Event = "Quest", SubType = "Accept", Quest = 1, Timestamp = 2},
                {Event = "Level", NewLevel = 11, Timestamp = 3},
                {Event = "Quest", SubType = "Accept", Quest = 4, Timestamp = 4},
                {Event = "Quest", SubType = "Abandon", Quest = 3, Timestamp = 5},
                {Event = "Quest", SubType = "Accept", Quest = 2, Timestamp = 5},
                {Event = "Quest", SubType = "Accept", Quest = 3, Timestamp = 6},
            }

            QuestieLib.GetQuestTypeSuffix = function(_, questId)
                local suffixes = {
                    [6] = "D",
                    [7] = "+", -- Elite has higher prio than dungeon
                }
                return suffixes[questId] or ""
            end

            local sortedIds = TrackerUtils:GetSortedQuestIds()

            assert.are_same({9, 5, 8, 7, 6, 1, 4, 2, 3}, sortedIds)
        end)

        it("should move a newly accepted quest to the top for 'byLatest' sorting", function()
            Questie.db.profile.trackerSortObjectives = "byLatest"
            trackerQuests = {
                [1] = {Id = 1, level = 10, IsComplete = function() return 1 end},
                [2] = {Id = 2, level = 10, IsComplete = function() return 1 end},
                [3] = {Id = 3, level = 10, IsComplete = function() return 1 end},
            }
            Questie.db.char.journey = {
                {Event = "Quest", SubType = "Accept", Quest = 1, Timestamp = 1},
                {Event = "Quest", SubType = "Accept", Quest = 2, Timestamp = 2},
            }
            assert.are_same({2, 1, 3}, TrackerUtils:GetSortedQuestIds())

            table.insert(Questie.db.char.journey, {Event = "Quest", SubType = "Accept", Quest = 3, Timestamp = 3})
            local sortedIds = TrackerUtils:GetSortedQuestIds()

            assert.are_same({3, 2, 1}, sortedIds)
        end)
    end)
    it("separates alternative prerequisites, mandatory quests and cycles", function()
        local db = QuestieLoader:ImportModule("QuestieDB")
        local old = db.QueryQuestSingle
        local data = {
            [81]={preQuestSingle={82,83},preQuestGroup={-84},nextQuestInChain=85},
            [85]={breadcrumbForQuestId=86}, [86]={nextQuestInChain=81},
        }
        db.QueryQuestSingle = function(id, key)
            if key == "name" then return "Test "..id end
            return (data[id] or {})[key]
        end
        local rows = TrackerUtils.ChainRows(81)
        local alone = TrackerUtils.ChainRows(87)
        db.QueryQuestSingle = old
        assert.equal(6, #rows)
        assert.equal("Requires any", rows[2].label)
        assert.equal(84, rows[3].id)
        assert.is_true(rows[4].current)
        assert.equal("Leads to", rows[6].label)
        assert.equal(1, #alone)
    end)

end)
