dofile("setupTests.lua")

describe("QuestLogCategoryView", function()
    local view, order, created, log, rows, objectives, originalHeader, update, searchText
    local originals
    local globals = {"CreateFrame", "Enum", "C_QuestLog", "C_SuperTrack", "ExpandQuestHeader", "QuestMapFrame", "QuestScrollFrame",
        "QuestLogQuests_Update", "hooksecurefunc", "SOUNDKIT", "PlaySound", "EventUtil"}

    local function _Pool(frames)
        return {
            EnumerateActive = function()
                local index = 0
                return function()
                    index = index + 1
                    return frames[index]
                end
            end,
        }
    end

    local function _Frame(fields)
        fields.CreateTexture = function() return setmetatable({SetShown = function(self, shown) self.shown = shown end},
            {__index = function() return function() end end}) end
        fields.shown = true
        fields.Hide = function(self) self.shown = false end
        fields.Show = function(self) self.shown = true end
        fields.SetShown = function(self, shown) self.shown = shown end
        fields.SetText = function(self, text) self.text = text end
        fields.SetClickHandler = function(self, fn) self.click = fn end
        fields.UpdateCollapsedState = function(self, _, info) self.collapsed = info.isCollapsed end
        return fields
    end

    before_each(function()
        originals = {db = Questie.db, started = Questie.started}
        for _, name in ipairs(globals) do originals[name] = _G[name] end
        Questie.db = {char = {}, profile = {}}
        Questie.started = true
        created = {}
        _G.EventUtil = nil
        _G.CreateFrame = function(kind)
            if kind == "Frame" then return {RegisterEvent = function() end, SetScript = function() end} end
            local frame = _Frame({})
            created[#created + 1] = frame
            return frame
        end
        _G.Enum = {QuestClassification = {Campaign = 1, Calling = 2}}
        _G.SOUNDKIT = {}
        _G.PlaySound = function() end
        _G.QuestMapFrame = {}
        _G.hooksecurefunc = function(target, _, fn)
            if type(target) == "string" then update = _ end
        end
        originalHeader = _Frame({})
        log = {
            {isHeader = true, title = "Elwynn Forest", isCollapsed = true},
            {questID = 10, title = "A quest"},
        }
        _G.C_SuperTrack = {GetSuperTrackedQuestID = function() return 30 end}
        _G.C_QuestLog = {
            IsComplete = function(id) return id == 40 end,
            GetNumQuestLogEntries = function() return #log end,
            GetInfo = function(index) return log[index] end,
        }
        _G.ExpandQuestHeader = spy.new(function(index) log[index].isCollapsed = false end)
        rows = {
            _Frame({questID = 10, info = {title = "A quest"}, layoutIndex = 1}),
            _Frame({questID = 20, info = {title = "A dungeon quest"}, layoutIndex = 2}),
            _Frame({questID = 30, info = {title = "A pinned quest"}, layoutIndex = 3}),
            _Frame({questID = 40, info = {title = "A completed quest"}, layoutIndex = 4}),
        }
        objectives = {_Frame({questID = 30})}
        searchText = ""
        _G.QuestScrollFrame = {
            Contents = {Layout = function() end, Separator = {layoutIndex = 1}},
            titleFramePool = _Pool(rows), objectiveFramePool = _Pool(objectives),
            headerFramePool = _Pool({originalHeader}),
            HookScript = function() end,
            IsVisible = function() return true end,
            SearchBox = {GetText = function() return searchText end},
        }
        _G.QuestLogQuests_Update = function() if update then update() end end
        local sorter = QuestieLoader:ImportModule("TrackerUtils")
        sorter.UsesQuestZoneGrouping = function() return true end
        sorter.GetSortedQuestIds = function()
            return {10, 20}, {[10] = {zoneName = "Elwynn Forest"}, [20] = {zoneName = "The Deadmines"}}, {30}, {40}
        end
        QuestieLoader:ImportModule("TrackerData").Refresh = function() end
        QuestieLoader:ImportModule("QuestSection").GetDungeonHeaders = function() return {["The Deadmines"] = true} end
        QuestieLoader:ImportModule("l10n")
        dofile("Localization/l10n.lua")
        dofile("Modules/Tracker/TrackerCategoryOrder.lua")
        order = QuestieLoader:ImportModule("TrackerCategoryOrder")
        local timer = _G.C_Timer
        _G.C_Timer = {After = function() end}
        dofile("Modules/Tracker/QuestLogCategoryView.lua")
        _G.C_Timer = timer
        view = QuestieLoader:ImportModule("QuestLogCategoryView")
    end)

    after_each(function()
        for _, name in ipairs(globals) do _G[name] = originals[name] end
        Questie.db, Questie.started = originals.db, originals.started
        update = nil
    end)

    it("highlights the guide quest until the player selects a different quest", function()
        local utils = QuestieLoader:ImportModule("TrackerUtils")
        utils.polestarQuestID = 20
        update()
        assert.is_true(rows[2].questieSelection.shown)
        Questie.db.char.TrackerFocus = 10
        update()
        assert.is_true(rows[1].questieSelection.shown)
        assert.is_false(rows[2].questieSelection.shown)
        utils.polestarQuestID = nil
    end)

    it("reuses native rows and lays out completed, pinned, dungeons, then other zones", function()
        update()
        assert.spy(_G.ExpandQuestHeader).was.called_with(1, true)
        local count = " |cffc4a771\194\183 |r|cffc4a7711|r"
        local ready = " |cffc4a771\194\183 |r|cff82dc781/1|r"
        assert.are.same({"Completed Quests" .. ready, "Pinned Quests" .. count, "The Deadmines" .. count, "Elwynn Forest" .. count},
            {created[1].text, created[2].text, created[3].text, created[4].text})
        assert.is_false(originalHeader.shown)
        assert.are.same({5, 4, 3, 2}, {rows[1].layoutIndex, rows[2].layoutIndex, rows[3].layoutIndex, rows[4].layoutIndex})
        assert.is_true(objectives[1].shown)
    end)

    it("keeps completion progress visible on folded groups and clears stale counts", function()
        update()
        created[1].click(created[1], "LeftButton")
        assert.is_false(rows[4].shown)
        assert.matches("1/1", created[1].text)
        C_QuestLog.IsComplete = function() return false end
        update()
        assert.is_nil(created[1].text:find("1/1"))
    end)

    it("clears selection and completion on recycled native buttons", function()
        update()
        assert.is_true(rows[3].questieSelection.shown)
        assert.is_true(rows[4].questieReady.shown)
        C_SuperTrack.GetSuperTrackedQuestID = function() return 10 end
        rows[4].info.questClassification = Enum.QuestClassification.Campaign
        update()
        assert.is_true(rows[1].questieEdge.shown)
        assert.is_false(rows[3].questieSelection.shown)
        assert.is_false(rows[4].questieReady.shown)
    end)

    it("reflects saved order while preserving native search results and local folds", function()
        order.SetTypeOrder({order.Pinned, order.Zone, order.Completed, order.Dungeon})
        update()
        assert.matches("^Elwynn Forest ", created[2].text)
        assert.matches("^Pinned Quests ", created[1].text)
        created[1].click(created[1], "LeftButton")
        assert.is_false(rows[3].shown)
        assert.is_false(objectives[1].shown)
        searchText = "pinned"
        update()
        assert.is_true(rows[3].shown)
        assert.is_true(objectives[1].shown)
    end)

    it("keeps native fallback rows when the tracker snapshot omits them", function()
        rows[1].info.header = {title = "Elwynn Forest"}
        local categories = view.GroupRows({[10] = rows[1]}, {}, {}, {}, {}, {})
        assert.are.same({rows[1]}, categories["Elwynn Forest"].rows)
    end)
end)
