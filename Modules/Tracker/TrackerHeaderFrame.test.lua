dofile("setupTests.lua")

local FakeUI = dofile("cli/testData/options/FakeUI.lua")

describe("Tracker header sort button", function()
    local ui, module, base, header, collapse, tracker, order
    local originalDB, originalIcons, originalLockdown, originalQuestLog

    before_each(function()
        originalDB, originalIcons = Questie.db, Questie.icons
        originalLockdown, originalQuestLog = InCombatLockdown, C_QuestLog
        ui = FakeUI.Install()
        Questie.db = {char = {isTrackerExpanded = true}, profile = {
            trackerHeaderEnabled = true, trackerClassicHeaderTheme = true, trackerFontSizeHeader = 13,
        }}
        Questie.icons = {complete = "complete"}
        _G.InCombatLockdown = function() return false end
        _G.C_QuestLog = {GetMaxNumQuestsCanAccept = function() return 40 end}
        QuestieLoader:ImportModule("QuestLogCache").GetQuestCount = function() return 34 end
        QuestieLoader:ImportModule("QuestieCompat").SetResizeBounds = function() end
        QuestieLoader:ImportModule("QuestieCombatQueue").Queue = function(_, func) func() end
        QuestieLoader:ImportModule("QuestieOptionsEngine").QueueRefresh = function() end
        tracker = QuestieLoader:ImportModule("QuestieTracker")
        tracker.Update = spy.new(function() end)
        dofile("Localization/l10n.lua")
        dofile("Modules/Tracker/TrackerCategoryOrder.lua")
        dofile("Modules/Tracker/TrackerHeaderFrame.lua")
        order = QuestieLoader:ImportModule("TrackerCategoryOrder")
        order.SetCategories({Westfall = {}, Badlands = {}})
        module = QuestieLoader:ImportModule("TrackerHeaderFrame")
        base = CreateFrame("Frame", nil, UIParent)
        base:SetWidth(290)
        collapse = spy.new(function() end)
        header = module.Initialize(base, collapse)
        module:Update()
    end)

    after_each(function()
        Questie.db, Questie.icons = originalDB, originalIcons
        _G.InCombatLockdown, _G.C_QuestLog = originalLockdown, originalQuestLog
        ui.Restore()
    end)

    it("centers the classic title over the full banner when A-Z appears and as the width changes", function()
        local label = header.trackedQuests.label
        local point, relative, anchor, x = label:GetPoint(#label.points)
        assert.are.same({"TOP", header, "TOPLEFT", 145}, {point, relative, anchor, x})
        header.trackedQuests.mouseOver = true
        header:GetScript("OnUpdate")(header, 0.016)
        assert.is_true(header.sortButton:IsShown())
        assert.are.equal(145, select(4, label:GetPoint(#label.points)))
        base:SetWidth(330)
        base:GetScript("OnSizeChanged")(base)
        assert.are.equal(165, select(4, label:GetPoint(#label.points)))
    end)

    it("lets the sort button capture a click above the title and preserve expansion and type order", function()
        local title, sort = header.trackedQuests, header.sortButton
        assert.are.equal(title, sort:GetParent())
        assert.is_true(sort:GetFrameLevel() > title:GetFrameLevel())
        assert.is_true(order.Move("Westfall", "Badlands"))
        order.SetTypeOrder({order.Zone, order.Completed, order.Pinned, order.Dungeon})

        title.mouseOver = true
        sort.mouseOver = true
        header:GetScript("OnUpdate")(header, 0.016)
        local hit = sort:IsVisible() and sort:GetFrameLevel() > title:GetFrameLevel() and sort or title
        hit:Click()
        assert.are.same({"Badlands", "Westfall", order.Completed, order.Pinned}, order.GetOrder())
        assert.is_true(Questie.db.char.isTrackerExpanded)
        assert.spy(tracker.Update).was.called(1)
        assert.spy(collapse).was.not_called()

        title:Click()
        assert.is_false(Questie.db.char.isTrackerExpanded)
        assert.spy(collapse).was.called(1)
    end)
end)
