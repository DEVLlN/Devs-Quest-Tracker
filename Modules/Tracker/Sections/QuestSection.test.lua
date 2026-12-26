dofile("setupTests.lua")
local match = require("luassert.match")

describe("QuestSection", function()
    ---@type QuestSection
    local QuestSection
    local TrackerLinePool, TrackerLayout, TrackerUtils, TrackerData, TrackerQuestTimers
    local previousIsForever, previousMap, previousLFGList
    local previousIcons

    local texts, availableLines, drawnLines

    local function _FakeLine()
        local label = {
            SetText = function(_, text) texts[#texts + 1] = text end,
            GetUnboundedStringWidth = function() return 10 end,
            GetWidth = function() return 300 end,
            GetHeight = function() return 10 end,
        }
        setmetatable(label, {__index = function() return function() end end})
        local button = {SetMode = function(self, mode) self.mode = mode end}
        setmetatable(button, {__index = function() return function() end end})
        local line = {label = label, expandZone = button, expandQuest = button, playButton = button, questFocus = button, criteriaMark = button}
        setmetatable(line, {__index = function() return function() end end})
        return line
    end

    local function _GetLine()
        if availableLines == 0 then
            return nil
        end
        availableLines = availableLines - 1
        local line = _FakeLine()
        drawnLines[#drawnLines + 1] = line
        return line
    end

    local function _Quest(id, complete, objectives)
        return {
            Id = id,
            Objectives = objectives or {},
            IsComplete = function() return complete end,
        }
    end

    local function _Details(quests)
        local sortedQuestIds, questDetails = {}, {}
        for _, entry in ipairs(quests) do
            sortedQuestIds[#sortedQuestIds + 1] = entry.quest.Id
            questDetails[entry.quest.Id] = {quest = entry.quest, zoneName = entry.zoneName}
        end
        return sortedQuestIds, questDetails
    end

    before_each(function()
        previousIsForever, previousMap, previousLFGList = Questie.IsForever, _G.C_Map, _G.C_LFGList
        previousIcons = Questie.icons
        Questie.icons = {complete = "CompleteIcon"}
        texts = {}
        drawnLines = {}
        availableLines = 100

        Questie.db.char.collapsedZones = {}
        Questie.db.char.collapsedQuests = {}
        Questie.db.char.minAllQuestsInZone = {}
        Questie.db.char.AutoUntrackedQuests = {}
        Questie.db.char.TrackedQuests = {}
        Questie.db.profile.autoTrackQuests = true
        Questie.db.profile.trackerShowCompleteQuests = true
        Questie.db.profile.hideCompletedQuestObjectives = false
        Questie.db.profile.collapseCompletedQuests = false
        Questie.db.profile.hideBlizzardCompletionText = false
        Questie.db.profile.trackerColorObjectives = "white"
        Questie.db.profile.trackerQuestPadding = 2

        Questie.Colorize = function(_, text) return text end

        TrackerLayout = QuestieLoader:ImportModule("TrackerLayout")
        TrackerLayout.GetMargins = function()
            return {
                left = 14, right = 30, quest = 20, objective = 30, itemButtonSize = 24, buttonSize = 15,
                playButtonRight = 13, playButtonSize = 17, focusButtonRight = 13, focusButtonSize = 15,
            }
        end
        TrackerLayout.UpdateWidth = function() end
        TrackerLayout.GetBaseFrame = function() return {} end
        TrackerLayout.GetBaseFrameWidth = function() return 400 end
        TrackerLayout.TrackLineWidth = function() end
        TrackerLayout.UpdateLineWidth = spy.new(function() end)

        TrackerLinePool = QuestieLoader:ImportModule("TrackerLinePool")
        TrackerLinePool.GetNextLine = spy.new(_GetLine)
        TrackerLinePool.GetLastLine = _FakeLine

        TrackerUtils = QuestieLoader:ImportModule("TrackerUtils")
        TrackerUtils.IsQuestZoneCollapsed = function(key) return Questie.db.char.collapsedZones[key] == true end
        TrackerUtils.GetCompletionText = function() return nil end
        TrackerUtils.AddQuestItemButtons = spy.new(function() return true, 0 end)

        TrackerData = QuestieLoader:ImportModule("TrackerData")
        TrackerData.GetColoredQuestName = function(quest) return "Quest " .. quest.Id end
        TrackerData.GetObjectiveText = function(objective) return objective.Description end

        TrackerQuestTimers = QuestieLoader:ImportModule("TrackerQuestTimers")
        TrackerQuestTimers.UpdateAndGetRemainingTime = function() end

        QuestieLoader:ImportModule("QuestieCombatQueue").Queue = function(_, callback) callback() end
        QuestieLoader:ImportModule("QuestieTracker").Update = function() end

        dofile("Localization/l10n.lua")
        dofile("Modules/Tracker/LinePool/LineBuilder.lua")
        dofile("Modules/Tracker/TrackerCategoryOrder.lua")
        Questie.db.char.trackerCategoryOrder = nil
        dofile("Modules/Tracker/Sections/QuestSection.lua")
        QuestSection = QuestieLoader:ImportModule("QuestSection")
    end)

    after_each(function()
        Questie.IsForever, _G.C_Map, _G.C_LFGList = previousIsForever, previousMap, previousLFGList
        Questie.icons = previousIcons
    end)

    it("should draw the zone header, the quest and its objectives", function()
        local quest = _Quest(1, 0, {{Description = "Wolf slain: 1/5", Completed = false}})

        QuestSection.Draw(_Details({{quest = quest, zoneName = "Elwynn Forest"}}))

        assert.are_same({"|cFFC0C0C0Elwynn Forest|r", "Quest 1", "Wolf slain: 1/5"}, texts)
        assert.spy(TrackerUtils.AddQuestItemButtons).was.called(1)
    end)

    it("adds Polestar guide details only to ready quest titles", function()
        Questie.IsForever = true
        Questie.db.profile.trackerPolestarTurnIns = true
        local caption = stub(TrackerUtils, "PolestarCaption", function(id) return "\nPolestar: " .. id end)
        QuestSection.Draw(_Details({
            {quest = _Quest(1, 1), zoneName = "Elwynn Forest"},
            {quest = _Quest(2, 0), zoneName = "Elwynn Forest"},
        }))
        assert.stub(caption).was.called(1)
        assert.equal("Quest 1\nPolestar: 1", texts[2])
        caption:revert()
        Questie.db.profile.trackerPolestarTurnIns = nil
    end)

    it("makes completed kill rows and individual loot sources independently targetable", function()
        Questie.IsForever = true
        local quest = _Quest(1, 0, {
            {Description = "7/7 Wolf slain", Completed = true, enemyNames = {"Wolf"}},
            {Description = "0/3 Troll Charm", enemyNames = {"Forest Troll", "Hill Troll"}},
        })

        local function draw()
            texts, drawnLines, availableLines = {}, {}, 100
            QuestSection.Draw(_Details({{quest = quest, zoneName = "Elwynn Forest"}}))
        end

        draw()
        assert.are.equal("Wolf", drawnLines[3].targetName)
        assert.are.equal("0/3 Troll Charm", texts[4])
        assert.are.equal(4, #drawnLines)
        assert.are.equal(0, drawnLines[4].expandQuest.mode)

        drawnLines[4].expandQuest.onToggleSources()
        draw()
        assert.are.equal(1, drawnLines[4].expandQuest.mode)
        assert.are.equal("Forest Troll", drawnLines[5].targetName)
        assert.are.equal("Hill Troll", drawnLines[6].targetName)

        drawnLines[4].expandQuest.onToggleSources()
        draw()
        assert.are.equal("0/3 Troll Charm", texts[4])
        assert.are.equal(4, #drawnLines)
    end)

    it("pages a long drop list without using up the tracker rows", function()
        Questie.IsForever = true
        local names = {}
        for i = 1, 401 do
            names[i] = "Mob " .. i
        end
        local first = _Quest(1, 0, {{Description = "0/1 Sharp Claw", enemyNames = names}})
        local second = _Quest(2, 0, {{Description = "Another objective"}})
        local function draw()
            texts, drawnLines, availableLines = {}, {}, 27
            QuestSection.Draw(_Details({
                {quest = first, zoneName = "Elwynn Forest"},
                {quest = second, zoneName = "Elwynn Forest"},
            }))
        end

        draw()
        assert.are.equal(5, #drawnLines)
        drawnLines[3].expandQuest.onToggleSources()
        draw()
        assert.are.equal("0/1 Sharp Claw", texts[3])
        assert.are.equal("Mob 1", drawnLines[5].targetName)
        assert.are.equal("Mob 20", drawnLines[24].targetName)
        assert.are.equal("Another objective", texts[26])

        for _ = 1, 20 do
            drawnLines[4].onNextSources()
            draw()
        end
        assert.are.equal("Mob 401", drawnLines[5].targetName)
        assert.are.equal("Another objective", texts[7])
        drawnLines[4].onNextSources()
        draw()
        assert.are.equal("Mob 1", drawnLines[5].targetName)
        drawnLines[3].expandQuest.onToggleSources()
    end)

    it("should mark only dungeon category labels and use the original collapse keys", function()
        Questie.IsForever = true
        Questie.db.profile.trackerShowDungeonMarker = true
        Questie.db.profile.trackerDungeonMarkerPosition = "before"
        TrackerUtils.UsesQuestZoneGrouping = function() return true end
        Questie.db.char.collapsedZones["Scarlet Monastery"] = true
        _G.C_Map = {GetAreaInfo = function(id) return id == 796 and "Scarlet Monastery" or nil end}
        _G.C_LFGList = {
            GetAvailableActivities = function(category)
                assert.are.equal(2, category)
                return {799}
            end,
            GetActivityInfoTable = function(id)
                if id == 799 then
                    return {fullName = "The Deadmines", shortName = "Deadmines"}
                end
            end,
        }

        local ids, details = _Details({
            {quest = _Quest(1, 0), zoneName = "The Deadmines"},
            {quest = _Quest(2, 0), zoneName = "Scarlet Monastery"},
            {quest = _Quest(3, 0), zoneName = "Molten Core"},
            {quest = _Quest(4, 0), zoneName = "Westfall"},
        })
        QuestSection.Draw(ids, details)

        assert.are_same({
            "|cFFC0C0C0[D] The Deadmines|r", "Quest 1",
            "|cFFC0C0C0[D] Scarlet Monastery +|r",
            "|cFFC0C0C0Molten Core|r", "Quest 3",
            "|cFFC0C0C0Westfall|r", "Quest 4",
        }, texts)

        texts = {}
        Questie.db.profile.trackerDungeonMarkerPosition = "after"
        QuestSection.Draw(ids, details)
        assert.are.same("|cFFC0C0C0The Deadmines [D]|r", texts[1])
        assert.are.same("|cFFC0C0C0Scarlet Monastery [D] +|r", texts[3])

        texts = {}
        Questie.db.profile.trackerShowDungeonMarker = false
        QuestSection.Draw(ids, details)
        assert.are.same("|cFFC0C0C0The Deadmines|r", texts[1])
        assert.are.same("|cFFC0C0C0Scarlet Monastery +|r", texts[3])
    end)

    it("should reserve space on the right of the objectives of a quest with a secondary item button", function()
        local withButtons = _Quest(1, 0, {{Description = "Wolf slain: 1/5", Completed = false}})
        local withoutButtons = _Quest(2, 0, {{Description = "Bear slain: 1/5", Completed = false}})
        TrackerUtils.AddQuestItemButtons = spy.new(function(quest)
            return true, quest.Id == 1 and 44 or 0
        end)

        QuestSection.Draw(_Details({
            {quest = withButtons, zoneName = "Elwynn Forest"},
            {quest = withoutButtons, zoneName = "Elwynn Forest"},
        }))

        assert.spy(TrackerLayout.UpdateLineWidth).was.called_with(drawnLines[3], 30)
        assert.spy(TrackerLayout.UpdateLineWidth).was.called_with(drawnLines[5], 30)
        assert.equal(44, drawnLines[3].questItemInset)
        assert.equal(0, drawnLines[5].questItemInset)
    end)

    it("should draw the quest title with its own color", function()
        TrackerData.GetColoredQuestName = spy.new(function(quest) return "|cFFFFFF00Quest " .. quest.Id .. "|r" end)

        QuestSection.Draw(_Details({{quest = _Quest(1, 0), zoneName = "Elwynn Forest"}}))

        assert.are_same("|cFFFFFF00Quest 1|r", texts[2])
        assert.spy(TrackerData.GetColoredQuestName).was.called_with(match._, match._, false)
    end)

    it("should auto collapse a complete quest when configured", function()
        Questie.db.profile.collapseCompletedQuests = true

        QuestSection.Draw(_Details({{quest = _Quest(1, 1), zoneName = "Elwynn Forest"}}))

        assert.is_true(Questie.db.char.collapsedQuests[1])
        assert.are_same({"|cFFC0C0C0Elwynn Forest|r", "Quest 1"}, texts)
    end)

    it("should not indent the title of a collapsed quest for a secondary item button", function()
        Questie.db.char.collapsedQuests = {[1] = true}
        QuestSection.Draw(_Details({{quest = _Quest(1, 0), zoneName = "Elwynn Forest"}}))

        assert.equal(0, drawnLines[2].questItemInset)
    end)

    it("should draw the remaining time of a timed quest", function()
        local quest = _Quest(1, 0, {{Description = "Escort: 0/1", Completed = false}})
        quest.trackTimedQuest = true
        TrackerQuestTimers.GetRemainingTimeByQuestId = function() return "14 Minutes", 840 end
        TrackerQuestTimers.UpdateAndGetRemainingTime = spy.new(function() end)

        QuestSection.Draw(_Details({{quest = quest, zoneName = "Elwynn Forest"}}))

        assert.are_same({"|cFFC0C0C0Elwynn Forest|r", "Quest 1", "14 Minutes", "Escort: 0/1"}, texts)
        assert.is_true(drawnLines[3].label.activeTimer)
        assert.spy(TrackerQuestTimers.UpdateAndGetRemainingTime).was.called_with(match._, quest, drawnLines[3], false)
    end)

    it("should draw an inactive timer when the time is up", function()
        local quest = _Quest(1, 0)
        quest.trackTimedQuest = true
        TrackerQuestTimers.GetRemainingTimeByQuestId = function() return "0 Seconds", 0 end

        QuestSection.Draw(_Details({{quest = quest, zoneName = "Elwynn Forest"}}))

        assert.are_same("Time's up!", texts[3])
        assert.is_false(drawnLines[3].label.activeTimer)
    end)

    it("should draw one zone header per zone", function()
        local first = _Quest(1, 0)
        local second = _Quest(2, 0)
        local third = _Quest(3, 0)

        QuestSection.Draw(_Details({
            {quest = first, zoneName = "Elwynn Forest"},
            {quest = second, zoneName = "Elwynn Forest"},
            {quest = third, zoneName = "Westfall"},
        }))

        local headers = {}
        for _, text in ipairs(texts) do
            if text:find("|cFFC0C0C0", 1, true) then
                headers[#headers + 1] = text
            end
        end
        assert.are_same({"|cFFC0C0C0Elwynn Forest|r", "|cFFC0C0C0Westfall|r"}, headers)
    end)

    it("should skip quests that are not tracked", function()
        Questie.db.char.AutoUntrackedQuests = {[1] = true}

        QuestSection.Draw(_Details({{quest = _Quest(1, 0), zoneName = "Elwynn Forest"}}))

        assert.are_same({}, texts)
    end)

    it("should only draw the zone header when the zone is collapsed", function()
        Questie.db.char.collapsedZones = {["Elwynn Forest"] = true}

        QuestSection.Draw(_Details({{quest = _Quest(1, 0), zoneName = "Elwynn Forest"}}))

        assert.are_same({"|cFFC0C0C0Elwynn Forest +|r"}, texts)
        assert.spy(TrackerUtils.AddQuestItemButtons).was.not_called()
    end)

    it("should mark a collapsed category when a shown quest in it is complete", function()
        Questie.db.char.collapsedZones = {Westfall = true, ["Dun Morogh"] = true}
        Questie.db.char.AutoUntrackedQuests[4] = true
        local failed = _Quest(3, -1)
        failed.isComplete = true
        local ids, details = _Details({
            {quest = _Quest(1, 0), zoneName = "Westfall"},
            {quest = _Quest(2, 1), zoneName = "Westfall"},
            {quest = failed, zoneName = "Dun Morogh"},
            {quest = _Quest(4, 1), zoneName = "Dun Morogh"},
            {quest = _Quest(5, 1), zoneName = "Elwynn Forest"},
        })
        QuestSection.Draw(ids, details)

        assert.are.equal("|cFFC0C0C0Westfall |TCompleteIcon:0|t +|r", texts[1])
        assert.are.equal("|cFFC0C0C0Dun Morogh +|r", texts[2])
        assert.are.equal("|cFFC0C0C0Elwynn Forest|r", texts[3])

        texts = {}
        Questie.db.profile.trackerShowCompleteQuests = false
        QuestSection.Draw(ids, details)
        assert.are_same({"|cFFC0C0C0Westfall +|r"}, texts)
    end)

    it("should mark collapsed pinned quests that are ready to turn in", function()
        Questie.db.char.collapsedZones["Questie:PinnedQuests"] = true
        local quest = _Quest(1, 0)
        quest.isComplete = true
        local ids, details = _Details({{quest = quest, zoneName = "Westfall"}})

        QuestSection.Draw(ids, details, "pinned")

        assert.are_same({"|cFFC0C0C0Pinned Quests |TCompleteIcon:0|t +|r"}, texts)
    end)

    it("draws one Completed Quests header for multiple zones and keeps unfinished quests in their own zones", function()
        TrackerUtils.UsesQuestZoneGrouping = function() return true end
        _G.C_Map = {GetAreaInfo = function() return "The Deadmines" end}
        _G.C_LFGList = nil
        assert.is_true(QuestSection.GetDungeonHeaders()["The Deadmines"])
        local _, details = _Details({
            {quest = _Quest(1, 0), zoneName = "Elwynn Forest"},
            {quest = _Quest(2, 0), zoneName = "The Deadmines"},
            {quest = _Quest(3, 0), zoneName = "Westfall"},
            {quest = _Quest(4, 1), zoneName = "Elwynn Forest"},
            {quest = _Quest(5, 1), zoneName = "Westfall"},
            {quest = _Quest(6, 0), zoneName = "Westfall"},
        })
        Questie.db.char.collapsedZones = {
            ["Elwynn Forest"] = true, ["The Deadmines"] = true, Westfall = true,
            ["Questie:PinnedQuests"] = true, ["Questie:CompletedQuests"] = true,
        }
        QuestSection.DrawOrdered({1, 2, 6}, details, {3}, {4, 5})
        assert.are.same({
            "|cFFC0C0C0Completed Quests |cffd9be75(2 ready)|r |TCompleteIcon:0|t +|r", "|cFFC0C0C0Pinned Quests +|r",
            "|cFFC0C0C0The Deadmines +|r", "|cFFC0C0C0Elwynn Forest +|r", "|cFFC0C0C0Westfall +|r",
        }, texts)
    end)

    it("draws a Completed Quests header only for visible completed entries", function()
        local ids, details = _Details({{quest = _Quest(1, 1), zoneName = "Westfall"}})
        Questie.db.char.collapsedZones["Questie:CompletedQuests"] = true
        QuestSection.Draw(ids, details, "completed")
        assert.are_same({"|cFFC0C0C0Completed Quests |cffd9be75(1 ready)|r |TCompleteIcon:0|t +|r"}, texts)

        texts = {}
        QuestSection.Draw({}, details, "completed")
        Questie.db.profile.trackerShowCompleteQuests = false
        QuestSection.Draw(ids, details, "completed")
        assert.are.same({}, texts)
    end)

    it("should hide completed objectives when configured", function()
        Questie.db.profile.hideCompletedQuestObjectives = true
        local quest = _Quest(1, 0, {
            {Description = "Wolf slain: 5/5", Completed = true},
            {Description = "Bear slain: 0/5", Completed = false},
        })

        QuestSection.Draw(_Details({{quest = quest, zoneName = "Elwynn Forest"}}))

        assert.are_same({"|cFFC0C0C0Elwynn Forest|r", "Quest 1", "Bear slain: 0/5"}, texts)
    end)

    it("should show complete quests as complete", function()
        QuestSection.Draw(_Details({{quest = _Quest(1, 1), zoneName = "Elwynn Forest"}}))

        assert.is_truthy(texts[3]:find("Quest Complete!", 1, true))
    end)

    it("should size the complete line like an objective", function()
        QuestSection.Draw(_Details({{quest = _Quest(1, 1), zoneName = "Elwynn Forest"}}))

        assert.spy(TrackerLayout.UpdateLineWidth).was.called(1)
        assert.spy(TrackerLayout.UpdateLineWidth).was.called_with(drawnLines[3], 30)
    end)

    it("should size the failed line behind a secondary item button", function()
        TrackerUtils.AddQuestItemButtons = function()
            return true, 44
        end

        QuestSection.Draw(_Details({{quest = _Quest(1, -1), zoneName = "Elwynn Forest"}}))

        assert.equal(44, drawnLines[3].questItemInset)
        assert.spy(TrackerLayout.UpdateLineWidth).was.called_with(drawnLines[3], 30)
    end)

    it("should show failed quests as failed", function()
        QuestSection.Draw(_Details({{quest = _Quest(1, -1), zoneName = "Elwynn Forest"}}))

        assert.is_truthy(texts[3]:find("Quest Failed!", 1, true))
    end)

    it("should show the completion text of a complete quest", function()
        _G.strfind = string.find
        TrackerUtils.GetCompletionText = function() return "Return to Marshal Dughan" end

        QuestSection.Draw(_Details({{quest = _Quest(1, 1), zoneName = "Elwynn Forest"}}))

        assert.is_truthy(texts[3]:find("Return to Marshal Dughan", 1, true))
    end)

    it("should stop drawing when the line pool is exhausted", function()
        availableLines = 0

        QuestSection.Draw(_Details({{quest = _Quest(1, 0), zoneName = "Elwynn Forest"}}))

        assert.are_same({}, texts)
    end)

    it("should stop drawing when the item button pool is exhausted", function()
        TrackerUtils.AddQuestItemButtons = spy.new(function() return false, 0 end)

        QuestSection.Draw(_Details({
            {quest = _Quest(1, 0), zoneName = "Elwynn Forest"},
            {quest = _Quest(2, 0), zoneName = "Elwynn Forest"},
        }))

        assert.spy(TrackerUtils.AddQuestItemButtons).was.called(1)
        assert.are_same({"|cFFC0C0C0Elwynn Forest|r", "Quest 1"}, texts)
    end)

    describe("HasVisibleQuestItems", function()
        before_each(function()
            TrackerUtils.GetQuestItemIds = function(quest) return quest.Id == 1 and {5} or {} end
        end)

        it("should return true when a shown quest has a quest item", function()
            assert.is_true(QuestSection.HasVisibleQuestItems(_Details({
                {quest = _Quest(2, 0), zoneName = "Elwynn Forest"},
                {quest = _Quest(1, 0), zoneName = "Elwynn Forest"},
            })))
        end)

        it("should return false when no quest has a quest item", function()
            assert.is_false(QuestSection.HasVisibleQuestItems(_Details({{quest = _Quest(2, 0), zoneName = "Elwynn Forest"}})))
        end)

        it("should return false when the quest with a quest item is in a collapsed zone", function()
            Questie.db.char.collapsedZones["Elwynn Forest"] = true

            assert.is_false(QuestSection.HasVisibleQuestItems(_Details({{quest = _Quest(1, 0), zoneName = "Elwynn Forest"}})))
        end)

        it("should return false when the quest with a quest item is collapsed", function()
            Questie.db.char.collapsedQuests[1] = true

            assert.is_false(QuestSection.HasVisibleQuestItems(_Details({{quest = _Quest(1, 0), zoneName = "Elwynn Forest"}})))
        end)

        it("should return false when the quest with a quest item gets collapsed as completed", function()
            Questie.db.profile.collapseCompletedQuests = true

            assert.is_false(QuestSection.HasVisibleQuestItems(_Details({{quest = _Quest(1, 1), zoneName = "Elwynn Forest"}})))
        end)

        it("should return false when the quest with a quest item is untracked", function()
            Questie.db.char.AutoUntrackedQuests[1] = true

            assert.is_false(QuestSection.HasVisibleQuestItems(_Details({{quest = _Quest(1, 0), zoneName = "Elwynn Forest"}})))
        end)

        it("should check the pinned group collapse state instead of the quest zone", function()
            local ids, details = _Details({{quest = _Quest(1, 0), zoneName = "Elwynn Forest"}})
            Questie.db.char.collapsedZones["Elwynn Forest"] = true
            assert.is_true(QuestSection.HasVisibleQuestItems(ids, details, "pinned"))

            Questie.db.char.collapsedZones["Questie:PinnedQuests"] = true
            assert.is_false(QuestSection.HasVisibleQuestItems(ids, details, "pinned"))
        end)
    end)
end)
