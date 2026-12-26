dofile("setupTests.lua")
local stub = require("luassert.stub")

describe("native tracker options", function()
    local originals
    local QuestieOptionsEngine, tracker, compat, visibility, trackerUtils
    local isVoiceOverLoadedStub, isSpokenLoadedStub

    -- Visibility is decided once when the tab is defined, so each case defines the tab after setting up the addons.
    local function LoadTab()
        dofile("Modules/Options/NativeOptions/NativeOptionsTracker.lua")
        return QuestieOptionsEngine.tabs.tracker:Initialize().items
    end

    before_each(function()
        originals = {
            IsForever = Questie.IsForever,
            LibStub = _G.LibStub,
            QuestLogExFrame = _G.QuestLogExFrame,
            ClassicQuestLog = _G.ClassicQuestLog,
            QuestLogFrame = _G.QuestLogFrame,
            QuestMapFrame = _G.QuestMapFrame,
        }
        _G.QuestLogExFrame = nil
        _G.ClassicQuestLog = nil
        _G.QuestLogFrame = nil
        _G.QuestMapFrame = {IsShown = function() return true end}
        _G.LibStub = function() return {HashTable = function() return {} end} end
        Questie.db = {profile = {trackerCategoryPresets = {}}, char = {}}
        QuestieOptionsEngine = QuestieLoader:ImportModule("QuestieOptionsEngine")
        QuestieOptionsEngine.tabs = {}
        tracker = QuestieLoader:ImportModule("QuestieTracker")
        tracker.Update = spy.new(function() end)
        tracker.UpdateFormatting = spy.new(function() end)
        compat = QuestieLoader:ImportModule("QuestieCompat")
        compat.QuestLog_Update = spy.new(function() end)
        visibility = QuestieLoader:ImportModule("CommsVisibility")
        visibility.ScheduleSnapshot = spy.new(function() end)
        trackerUtils = QuestieLoader:ImportModule("TrackerUtils")
        trackerUtils.IsTomTomAvailable = function() return false end
        trackerUtils.IsVoiceOverLoaded = trackerUtils.IsVoiceOverLoaded or function() end
        trackerUtils.IsSpokenLoaded = trackerUtils.IsSpokenLoaded or function() end
        isVoiceOverLoadedStub = stub(trackerUtils, "IsVoiceOverLoaded", function() return false end)
        isSpokenLoadedStub = stub(trackerUtils, "IsSpokenLoaded", function() return false end)
        dofile("Modules/Tracker/TrackerShortcuts.lua")
        dofile("Modules/Tracker/TrackerCategoryOrder.lua")
    end)

    after_each(function()
        Questie.IsForever = originals.IsForever
        isVoiceOverLoadedStub:revert()
        isSpokenLoadedStub:revert()
        _G.LibStub = originals.LibStub
        _G.QuestLogExFrame = originals.QuestLogExFrame
        _G.ClassicQuestLog = originals.ClassicQuestLog
        _G.QuestLogFrame = originals.QuestLogFrame
        _G.QuestMapFrame = originals.QuestMapFrame
    end)

    it("does not duplicate the tracker name in option tooltips", function()
        local function check(items)
            for _, option in pairs(items) do
                if type(option.tooltip) == "string" then
                    assert.is_nil(option.tooltip:find("Tracker Tracker", 1, true))
                end
                if type(option.items) == "table" then check(option.items) end
            end
        end
        check(LoadTab())
    end)

    it("edits, saves, resets, and reapplies the category order", function()
        QuestieOptionsEngine.QueueRefresh = function() end
        QuestieLoader:ImportModule("QuestieCombatQueue").Queue = function(_, callback) callback() end
        local items = LoadTab().group_category_order.items
        local pinned = "Questie:PinnedQuests"
        local completed = "Questie:CompletedQuests"
        assert.are.equal("reorderList", items.category.type)
        assert.are.same({completed, pinned, "dungeon", "zone"}, items.category.get())
        items.category.set({"zone", pinned, completed, "dungeon"})
        assert.are.equal("zone", items.category.get()[1])
        items.savePreset.set("Zones first")
        items.resetOrder.func()
        assert.are.equal(completed, items.category.get()[1])
        assert.are.same({["Zones first"] = "Zones first"}, items.preset.options())
        items.loadPreset.func()
        assert.are.equal("zone", items.category.get()[1])
    end)

    it("keeps the Polestar controls independent and hides them when absent", function()
        local old = _G.Polestar
        Questie.IsForever = true
        _G.Polestar = nil
        local without = LoadTab().group_quests.items
        _G.Polestar = {}
        local with = LoadTab().group_quests.items
        _G.Polestar = old
        assert.is_false(without.polestarTurnIns.visible)
        assert.is_false(without.polestarNavigation.visible)
        assert.is_true(with.polestarTurnIns.visible)
        assert.is_true(with.polestarNavigation.visible)
        assert.is_false(without.polestarHighlight.visible)
        assert.is_true(with.polestarHighlight.visible)
        local watch = stub(trackerUtils, "WatchPolestar", function() end)
        with.polestarHighlight.set(nil, true)
        watch:revert()
        assert.stub(watch).was.called(1)
        assert.is_true(with.polestarHighlight.get())
        with.polestarTurnIns.set(nil, true)
        with.polestarNavigation.set(nil, false)
        assert.is_true(with.polestarTurnIns.get())
        assert.is_false(with.polestarNavigation.get())
        assert.spy(tracker.Update).was.called(1)
    end)

    it("shows TomTom integration options only while TomTom is available", function()
        trackerUtils.IsTomTomAvailable = function() return false end
        assert.is_false(LoadTab().group_shortcuts.items.setTomTom.visible)

        trackerUtils.IsTomTomAvailable = function() return true end

        assert.is_true(LoadTab().group_shortcuts.items.setTomTom.visible)
    end)

    it("should expose both dungeon marker controls on Forever and refresh the tracker when changed", function()
        Questie.IsForever = true
        Questie.db.profile.trackerEnabled = true
        Questie.db.profile.trackerShowDungeonMarker = true
        Questie.db.profile.trackerDungeonMarkerPosition = "before"
        local items = LoadTab().group_quests.items
        local toggle, position = items.showDungeonMarker, items.dungeonMarkerPosition

        assert.is_true(toggle.visible)
        assert.is_true(position.visible)
        assert.is_true(position.enabled())
        assert.are.same("before", position.get())
        position.set("after")
        toggle.set(nil, false)

        assert.are.same("after", position.get())
        assert.is_false(toggle.get())
        assert.is_false(position.enabled())
        assert.spy(tracker.Update).was.called(2)

        Questie.IsForever = false
        items = LoadTab().group_quests.items
        assert.is_false(items.showDungeonMarker.visible)
        assert.is_false(items.dungeonMarkerPosition.visible)
    end)

    it("should show the follow super tracking option only when super tracking is supported", function()
        local isSuperTrackingSupportedStub = stub(compat, "IsSuperTrackingSupported", function() return false end)
        local visibleWithoutSupport = LoadTab().followSuperTracking.visible
        isSuperTrackingSupportedStub.invokes(function() return true end)
        local visibleWithSupport = LoadTab().followSuperTracking.visible
        isSuperTrackingSupportedStub:revert()

        assert.is_false(visibleWithoutSupport)
        assert.is_true(visibleWithSupport)
    end)

    it("should change the follow super tracking setting", function()
        Questie.db.profile.trackerFollowSuperTracking = false
        local followSuperTracking = LoadTab().followSuperTracking

        followSuperTracking.set(nil, true)

        assert.is_true(followSuperTracking.get())
        assert.is_true(Questie.db.profile.trackerFollowSuperTracking)
    end)

    it("should switch the combat category beta on and off on Forever", function()
        Questie.IsForever = true
        Questie.db.profile.trackerCombatCategoryToggles = false
        local toggle = LoadTab().group_objectives.items.combatCategoryToggles

        assert.is_true(toggle.visible)
        assert.is_false(toggle.get())
        toggle.set(nil, true)
        assert.is_true(toggle.get())
        toggle.set(nil, false)
        assert.is_false(toggle.get())
        assert.spy(tracker.Update).was.called(2)

        Questie.IsForever = false
        toggle = LoadTab().group_objectives.items.combatCategoryToggles
        assert.is_false(toggle.visible)
    end)

    it("should keep the follow super tracking option enabled while the tracker is disabled", function()
        Questie.db.profile.trackerEnabled = false

        local followSuperTracking = LoadTab().followSuperTracking

        assert.is_nil(followSuperTracking.enabled)
    end)

    it("should show the sticky VoiceOver frame option only when VoiceOver is used", function()
        assert.is_false(LoadTab().group_tracker_window.items.stickyVoiceOverFrame.visible)

        isVoiceOverLoadedStub.returns(true)

        assert.is_true(LoadTab().group_tracker_window.items.stickyVoiceOverFrame.visible)
    end)

    it("should show the play buttons option only when VoiceOver or Spoken is used", function()
        assert.is_false(LoadTab().group_tracker_window.items.showPlayButtons.visible)

        isSpokenLoadedStub.returns(true)

        assert.is_true(LoadTab().group_tracker_window.items.showPlayButtons.visible)
    end)

    it("should show the play buttons option when only VoiceOver is used", function()
        isVoiceOverLoadedStub.returns(true)

        assert.is_true(LoadTab().group_tracker_window.items.showPlayButtons.visible)
    end)

    it("should change the play buttons setting and update the tracker", function()
        Questie.db.profile.trackerShowPlayButtons = true
        local showPlayButtons = LoadTab().group_tracker_window.items.showPlayButtons

        showPlayButtons.set(nil, false)

        assert.is_false(showPlayButtons.get())
        assert.is_false(Questie.db.profile.trackerShowPlayButtons)
        assert.spy(tracker.Update).was.called_with(tracker)
    end)

    it("should change the share quest shortcut", function()
        local shareQuest = LoadTab().group_shortcuts.items.shareQuest

        shareQuest.set("altleft")

        assert.are_same("altleft", shareQuest.get())
        assert.are_same("altleft", Questie.db.profile.trackerbindShareQuest)
    end)

    it("round trips every saved sort mode and limits zone choices", function()
        local profile = Questie.db.profile
        profile.trackerEnabled = true
        profile.trackerSortObjectives = "byZone"
        local grouping = stub(trackerUtils, "UsesQuestZoneGrouping", function()
            return profile.trackerSortObjectives:match("^byZone") ~= nil
        end)
        local items = LoadTab().group_quest_list.items
        assert.is_false(items.direction.enabled())
        assert.is_true(items.autoOpenCurrentZone.enabled())
        assert.is_nil(items.sortBy.options().progress)
        assert.is_nil(items.sortBy.options().accepted)
        items.direction.set("reverse")
        assert.equals("byZone", profile.trackerSortObjectives)
        for _, mode in ipairs({
            { "zone", "distance", "byZonePlayerProximity", "Nearest first", "Farthest first" },
            { "list", "distance", "byProximity", "Nearest first", "Farthest first" },
            { "list", "level", "byLevel", "Lowest first", "Highest first" },
            { "list", "progress", "byComplete", "Most first", "Least first" },
            { "list", "accepted", "byLatest", "Newest first", "Oldest first" },
        }) do
            items.grouping.set(mode[1])
            items.sortBy.set(mode[2])
            assert.equals(mode[3], profile.trackerSortObjectives)
            assert.equals(mode[4], items.direction.options().forward)
            assert.equals(mode[5], items.direction.options().reverse)
            assert.is_true(items.direction.enabled())
            items.direction.set("reverse")
            assert.equals(mode[3] .. "Reversed", profile.trackerSortObjectives)
            assert.equals(mode[1], items.grouping.get())
            assert.equals(mode[2], items.sortBy.get())
            assert.equals("reverse", items.direction.get())
        end
        assert.is_false(items.autoOpenCurrentZone.enabled())
        items.grouping.set("zone")
        assert.equals("byZonePlayerProximity", profile.trackerSortObjectives)
        items.sortBy.set("level")
        assert.equals("byZone", profile.trackerSortObjectives)
        grouping:revert()
    end)

    it("switches each visibility policy without leaving the previous behavior active", function()
        local items = LoadTab().group_visibility.items
        local profile = Questie.db.profile
        for key, context in pairs({ combat = "Combat", instances = "Instances" }) do
            local calls = {}
            local hide = stub(tracker, "OnHideIn" .. context .. "Changed", function(value)
                table.insert(calls, "hide:" .. tostring(value))
            end)
            local minimize = stub(tracker, "OnMinimizeIn" .. context .. "Changed", function(value)
                table.insert(calls, "minimize:" .. tostring(value))
            end)
            for _, value in ipairs({ "hide", "minimize", "show" }) do
                items[key].set(value)
                assert.equals(value, items[key].get())
                assert.equals(value == "hide", profile["hideTrackerIn" .. context])
                assert.equals(value == "minimize", profile["minimizeTrackerIn" .. context])
            end
            assert.same({ "minimize:false", "hide:true", "hide:false", "minimize:true", "minimize:false", "hide:false" }, calls)
            hide:revert()
            minimize:revert()
        end
    end)

    it("keeps the saved negative hover flag behind a positive checkbox", function()
        Questie.db.profile.trackerDisableHoverFade = true
        local option = LoadTab().group_mouse.items.dimOnHover
        assert.is_false(option.get())
        option.set(nil, true)
        assert.is_false(Questie.db.profile.trackerDisableHoverFade)
        option.set(nil, false)
        assert.is_true(Questie.db.profile.trackerDisableHoverFade)
    end)

    it("preserves the completed grouping preference while hidden", function()
        local option = LoadTab().group_completed.items.display
        option.set("separate")
        assert.equals("separate", option.get())
        option.set("hidden")
        assert.equals("hidden", option.get())
        assert.is_true(Questie.db.profile.trackerGroupCompletedQuests)
        option.set("original")
        assert.equals("original", option.get())
        assert.is_true(Questie.db.profile.trackerShowCompleteQuests)
        assert.is_false(Questie.db.profile.trackerGroupCompletedQuests)
        assert.spy(tracker.Update).was.called(3)
    end)

    it("disables the other action when a shortcut dropdown takes its click", function()
        local shortcutDropdowns = {
            openQuestLog = "trackerbindOpenQuestLog",
            untrackQuest = "trackerbindUntrack",
            shareQuest = "trackerbindShareQuest",
            setTomTom = "trackerbindSetTomTom",
            pinQuest = "trackerbindPinQuest",
        }
        local items = LoadTab().group_shortcuts.items

        for dropdown, setting in pairs(shortcutDropdowns) do
            for _, otherSetting in pairs(shortcutDropdowns) do
                Questie.db.profile[otherSetting] = otherSetting == setting and "disabled" or "altright"
            end

            items[dropdown].set("altright")

            for _, otherSetting in pairs(shortcutDropdowns) do
                assert.are_same(otherSetting == setting and "altright" or "disabled", Questie.db.profile[otherSetting], dropdown)
            end
        end
    end)

    it("updates the tracker and publishes visibility when only the modern log exists", function()
        LoadTab().group_quests.items.autoTrackQuests.set(nil, true)

        assert.is_true(Questie.db.profile.autoTrackQuests)
        assert.are.same({}, Questie.db.char.TrackedQuests)
        assert.spy(tracker.Update).was.called_with(tracker)
        assert.spy(visibility.ScheduleSnapshot).was.called_with(visibility, "AUTO_TRACK_QUESTS")
        assert.spy(compat.QuestLog_Update).was.not_called()
    end)

    -- Quest-log checks skip unchanged quests, so this setting must request the quest lines itself.
    it("lays out the tracker when always showing it expands a minimized tracker", function()
        Questie.db.char.isTrackerExpanded = false

        LoadTab().group_header.items.alwaysShowTracker.set(nil, true)

        assert.is_true(Questie.db.char.isTrackerExpanded)
        assert.spy(tracker.Update).was.called_with(tracker)
        assert.spy(tracker.UpdateFormatting).was.called_with(tracker)
    end)

    -- The sliders call the setter with userInput during a drag, and without it when the drag ended.
    describe("tracker size ratios", function()
        local TrackerBaseFrame

        before_each(function()
            TrackerBaseFrame = QuestieLoader:ImportModule("TrackerBaseFrame")
            Questie.db.profile = {
                TrackerHeight = 0,
                TrackerWidth = 0,
                trackerBackdropEnabled = false,
                currentBackdropEnabled = false,
                trackerBorderEnabled = false,
                currentBorderEnabled = false,
                trackerBackdropFader = true,
                currentBackdropFader = true,
            }
        end)

        for key, profileKey in pairs({trackerHeightRatio = "trackerHeightRatio", trackerWidthRatio = "trackerWidthRatio"}) do
            it("should show the sizing backdrop while dragging " .. key, function()
                LoadTab().group_tracker_window.items[key].set(nil, 50, true)

                assert.are.equal(0.5, Questie.db.profile[profileKey])
                assert.is_true(TrackerBaseFrame.isSizing)
                assert.is_true(Questie.db.profile.trackerBackdropEnabled)
                assert.is_true(Questie.db.profile.trackerBorderEnabled)
                assert.is_false(Questie.db.profile.trackerBackdropFader)
            end)

            it("should restore the user's backdrop when dragging " .. key .. " ended", function()
                local option = LoadTab().group_tracker_window.items[key]
                option.set(nil, 50, true)

                option.set(nil, 50, false)

                assert.is_false(TrackerBaseFrame.isSizing)
                assert.is_false(Questie.db.profile.trackerBackdropEnabled)
                assert.is_false(Questie.db.profile.trackerBorderEnabled)
                assert.is_true(Questie.db.profile.trackerBackdropFader)
            end)
        end
    end)
    it("remembers custom spacing and font sizes for each mode", function()
        Questie.IsForever = true
        local p = Questie.db.profile
        p.trackerQuestPadding, p.trackerFontSizeQuest = 8, 15
        QuestieOptionsEngine.QueueRefresh = function() end
        local layout = LoadTab().group_tracker_window.items
        layout.compact.set(nil, true)
        assert.equal(2, p.trackerQuestPadding)
        p.trackerQuestPadding, p.trackerFontSizeQuest = 3, 12
        layout.compact.set(nil, false)
        assert.equal(8, p.trackerQuestPadding)
        assert.equal(15, p.trackerFontSizeQuest)
        layout.compact.set(nil, true)
        assert.equal(3, p.trackerQuestPadding)
        assert.equal(12, p.trackerFontSizeQuest)
    end)

end)
