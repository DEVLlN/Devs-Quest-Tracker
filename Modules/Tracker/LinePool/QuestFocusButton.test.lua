dofile("setupTests.lua")

describe("QuestFocusButton", function()
    ---@type QuestFocusButton
    local QuestFocusButton
    ---@type TrackerUtils
    local TrackerUtils
    ---@type TrackerMapEligibility
    local TrackerMapEligibility
    ---@type QuestieQuest
    local QuestieQuest
    ---@type QuestieTracker
    local QuestieTracker
    ---@type QuestieCombatQueue
    local QuestieCombatQueue

    local addon
    local canFocusQuest
    local enrichedQuest
    local quest
    local QuestieCompat
    local superTrackingSupported
    local superTrackedQuestId

    before_each(function()
        Questie.db.profile.trackerShowQuestFocusButtons = true
        Questie.db.profile.trackerFontSizeQuest = 12
        Questie.db.profile.trackerFollowSuperTracking = true
        Questie.db.profile.trackerAutoPinTrackedQuests = false
        Questie.db.char.TrackerFocus = nil

        canFocusQuest = true
        enrichedQuest = {Id = 123}
        quest = {Id = 123, enrichment = enrichedQuest}

        TrackerUtils = QuestieLoader:ImportModule("TrackerUtils")
        TrackerUtils.FocusQuest = spy.new(function() return true end)
        TrackerUtils.UnFocus = spy.new(function() end)
        TrackerUtils.ShowQuestOnMap = spy.new(function() end)
        _G.WorldMapFrame = nil
        TrackerMapEligibility = QuestieLoader:ImportModule("TrackerMapEligibility")
        TrackerMapEligibility.GetCapabilities = function() return {canFocusQuest = canFocusQuest} end
        QuestieQuest = QuestieLoader:ImportModule("QuestieQuest")
        QuestieQuest.ToggleQuestNotes = spy.new(function() end)
        QuestieTracker = QuestieLoader:ImportModule("QuestieTracker")
        QuestieTracker.Update = spy.new(function() end)
        QuestieCombatQueue = QuestieLoader:ImportModule("QuestieCombatQueue")
        QuestieCombatQueue.Queue = function(_, callback) callback() end
        superTrackingSupported = false
        superTrackedQuestId = nil
        QuestieCompat = QuestieLoader:ImportModule("QuestieCompat")
        QuestieCompat.IsSuperTrackingSupported = function() return superTrackingSupported end
        QuestieCompat.GetSuperTrackedQuestID = function() return superTrackedQuestId end
        QuestieCompat.GetQuestUiMapID = function() return 1436 end
        QuestieCompat.OpenWorldMap = spy.new(function() end)
        QuestieCompat.SetSuperTrackedQuestID = spy.new(function() end)
        QuestieCompat.ClearSuperTrackedQuest = spy.new(function() end)

        addon = {}
        assert(loadfile("Modules/Tracker/LinePool/QuestFocusButton.lua"))("DevsQuestTracker", addon)
        QuestFocusButton = QuestieLoader:ImportModule("QuestFocusButton")
    end)

    describe("New", function()
        it("should start faded when the fade setting is enabled", function()
            Questie.db.profile.trackerFadeQuestFocusButtons = true

            local button = QuestFocusButton.New(1, CreateFrame("Button"))

            assert.are_same(0, button:GetAlpha())
        end)

        it("should start visible when the fade setting is disabled", function()
            Questie.db.profile.trackerFadeQuestFocusButtons = false

            local button = QuestFocusButton.New(1, CreateFrame("Button"))

            assert.are_same(1, button:GetAlpha())
        end)
    end)

    describe("SetQuest", function()
        it("should show the incomplete icon for an unfocused quest in progress", function()
            local button = QuestFocusButton.New(1, CreateFrame("Button"))

            button:SetQuest(quest, false)

            assert.is_true(button:IsVisible())
            assert.are_same(QuestFocusButton.TEXTURES.incomplete, button:GetNormalTexture():GetTexture())
        end)

        it("should highlight the icon itself on hover", function()
            Questie.db.char.TrackerFocus = 123
            local button = QuestFocusButton.New(1, CreateFrame("Button"))

            button:SetQuest(quest, false)

            assert.are_same(QuestFocusButton.TEXTURES.incompleteFocused, button:GetHighlightTexture():GetTexture())
        end)

        it("should be as big as the quest focus button slot", function()
            local button = QuestFocusButton.New(1, CreateFrame("Button"))

            button:SetQuest(quest, false)

            assert.are_same(15, button:GetWidth())
            assert.are_same(15, button:GetHeight())
        end)

        it("uses the map turn-in glyph and clears it when the row is reused", function()
            local glyph
            addon.MapStitch = {Look = function(region, look)
                if look == addon.QuestPinStyle.complete then glyph = region end
                region.look = look
            end}
            assert(loadfile("BetterMap/Map/QuestPinStyle.lua"))("DevsQuestTracker", addon)
            local button = QuestFocusButton.New(1, CreateFrame("Button"))
            local normal, highlight = {}, {}
            function normal:SetTexCoord(...) self.coords = {...} end
            highlight.SetTexCoord = normal.SetTexCoord
            function button:GetNormalTexture() return normal end
            function button:GetHighlightTexture() return highlight end
            function button:CreateTexture()
                return {
                    SetPoint = function() end,
                    Show = function(self) self.shown = true end,
                    Hide = function(self) self.shown = false end,
                    SetSize = function(self, width) self.width = width end,
                }
            end
            button:SetSize(27, 27)
            button:SetQuest(quest, true)
            assert.equal(addon.QuestPinStyle.badge, button:GetNormalTexture().look)
            assert.equal(20, glyph.width)
            assert.is_true(glyph.shown)
            Questie.db.char.TrackerFocus = quest.Id
            button:SetQuest(quest, true)
            assert.equal(addon.QuestPinStyle.focused, button:GetNormalTexture().look)
            button:SetQuest(quest, false)
            assert.is_false(glyph.shown)
            assert.same({0, 1, 0, 1}, normal.coords)
            assert.same(normal.coords, highlight.coords)
        end)

        it("should show the complete icon for a completed quest", function()
            local button = QuestFocusButton.New(1, CreateFrame("Button"))

            button:SetQuest(quest, true)

            assert.are_same(QuestFocusButton.TEXTURES.complete, button:GetNormalTexture():GetTexture())
        end)

        it("shows guide focus only while there is no manual selection", function()
            local button = QuestFocusButton.New(1, CreateFrame("Button"))
            TrackerUtils.polestarQuestID = 123
            button:SetQuest(quest, false)
            assert.equal(QuestFocusButton.TEXTURES.incompleteFocused, button:GetNormalTexture():GetTexture())
            Questie.db.char.TrackerFocus = 999
            button:SetQuest(quest, false)
            TrackerUtils.polestarQuestID = nil
            assert.equal(QuestFocusButton.TEXTURES.incomplete, button:GetNormalTexture():GetTexture())
        end)

        it("should show the focused icon when the quest is focused", function()
            Questie.db.char.TrackerFocus = 123
            local button = QuestFocusButton.New(1, CreateFrame("Button"))

            button:SetQuest(quest, true)

            assert.are_same(QuestFocusButton.TEXTURES.completeFocused, button:GetNormalTexture():GetTexture())
        end)

        it("should hide when the setting is disabled", function()
            Questie.db.profile.trackerShowQuestFocusButtons = false
            local button = QuestFocusButton.New(1, CreateFrame("Button"))

            button:SetQuest(quest, false)

            assert.is_false(button:IsVisible())
        end)

        it("should hide when the quest can not be focused", function()
            canFocusQuest = false
            local button = QuestFocusButton.New(1, CreateFrame("Button"))

            button:SetQuest(quest, false)

            assert.is_false(button:IsVisible())
        end)

        it("should stay visible for a focused quest that can no longer be focused, so it can be unfocused", function()
            canFocusQuest = false
            Questie.db.char.TrackerFocus = 123
            local button = QuestFocusButton.New(1, CreateFrame("Button"))

            button:SetQuest(quest, false)

            assert.is_true(button:IsVisible())
        end)

        it("should show for a quest Questie can not focus when the client supports super tracking", function()
            canFocusQuest = false
            superTrackingSupported = true
            local button = QuestFocusButton.New(1, CreateFrame("Button"))

            button:SetQuest(quest, false)

            assert.is_true(button:IsVisible())
            assert.are_same(QuestFocusButton.TEXTURES.incomplete, button:GetNormalTexture():GetTexture())
        end)

        it("should show the focused icon for the super tracked quest", function()
            canFocusQuest = false
            superTrackingSupported = true
            superTrackedQuestId = 123
            local button = QuestFocusButton.New(1, CreateFrame("Button"))

            button:SetQuest(quest, false)

            assert.are_same(QuestFocusButton.TEXTURES.incompleteFocused, button:GetNormalTexture():GetTexture())
        end)

        it("should not show the focused icon for the super tracked quest when following is disabled", function()
            Questie.db.profile.trackerFollowSuperTracking = false
            canFocusQuest = false
            superTrackingSupported = true
            superTrackedQuestId = 123
            local button = QuestFocusButton.New(1, CreateFrame("Button"))

            button:SetQuest(quest, false)

            assert.are_same(QuestFocusButton.TEXTURES.incomplete, button:GetNormalTexture():GetTexture())
        end)
    end)

    describe("OnEnter", function()
        it("should unfade the tracker without showing a tooltip", function()
            local TrackerFadeTicker = QuestieLoader:ImportModule("TrackerFadeTicker")
            local originalUnfade, originalTooltip = TrackerFadeTicker.Unfade, _G.GameTooltip
            local unfade = spy.new(function() end)
            local setOwner = spy.new(function() end)
            TrackerFadeTicker.Unfade = unfade
            _G.GameTooltip = {SetOwner = setOwner}
            local button = QuestFocusButton.New(1, CreateFrame("Button"))
            button:SetQuest(quest, false)

            button.scripts.OnEnter(button)
            TrackerFadeTicker.Unfade, _G.GameTooltip = originalUnfade, originalTooltip

            assert.spy(unfade).was.called()
            assert.spy(setOwner).was.not_called()
        end)
    end)

    describe("Forever icon selection", function()
        local forever, shift, route
        before_each(function()
            forever, shift, route = Questie.IsForever, _G.IsShiftKeyDown, TrackerUtils.RouteSelectedQuest
            Questie.IsForever = true
            TrackerUtils.FocusQuest = spy.new(function(_, id, _, localOnly)
                assert.is_true(localOnly)
                Questie.db.char.TrackerFocus = id
                return true
            end)
            TrackerUtils.RouteSelectedQuest = spy.new(function() end)
        end)
        after_each(function()
            Questie.IsForever, _G.IsShiftKeyDown, TrackerUtils.RouteSelectedQuest = forever, shift, route
        end)
        it("separates selection pins from manual watch pins", function()
            Questie.db.profile.trackerAutoPinTrackedQuests = true
            Questie.db.profile.trackerAutoPinSelectedQuests = false
            QuestFocusButton.SelectQuest(123)
            assert.is_nil(QuestFocusButton.GetAutoPinnedQuestId())
            Questie.db.profile.trackerAutoPinSelectedQuests = true
            assert.equal(123, QuestFocusButton.GetAutoPinnedQuestId())
            Questie.db.profile.trackerAutoPinSelectedQuests = false
        end)
        it("Ctrl-click toggles the pin without selecting or routing", function()
            local button = QuestFocusButton.New(1, CreateFrame("Button"))
            button:SetQuest(quest, false)
            local ctrl, toggle = _G.IsControlKeyDown, QuestieTracker.ToggleQuestPin
            local pin = spy.new(function() end)
            _G.IsControlKeyDown = function() return true end
            QuestieTracker.ToggleQuestPin = pin
            button.scripts.OnClick(button)
            _G.IsControlKeyDown, QuestieTracker.ToggleQuestPin = ctrl, toggle
            assert.spy(pin).was.called_with(123)
            assert.spy(TrackerUtils.FocusQuest).was.not_called()
            assert.spy(TrackerUtils.RouteSelectedQuest).was.not_called()
        end)
        it("selects without routing and Shift-click routes the same selection", function()
            local button = QuestFocusButton.New(1, CreateFrame("Button"))
            button:SetQuest(quest, false)
            _G.IsShiftKeyDown = function() return false end
            button.scripts.OnClick(button)
            assert.equal(123, Questie.db.char.TrackerFocus)
            assert.spy(TrackerUtils.RouteSelectedQuest).was.not_called()
            _G.IsShiftKeyDown = function() return true end
            button.scripts.OnClick(button)
            assert.spy(TrackerUtils.RouteSelectedQuest).was.called_with(123)
            assert.spy(TrackerUtils.UnFocus).was.not_called()
            assert.spy(QuestieCompat.SetSuperTrackedQuestID).was.not_called()
        end)
        it("selects and routes an unselected quest in one Shift-click", function()
            local button = QuestFocusButton.New(1, CreateFrame("Button"))
            button:SetQuest(quest, true)
            _G.IsShiftKeyDown = function() return true end
            button.scripts.OnClick(button)
            assert.equal(123, Questie.db.char.TrackerFocus)
            assert.spy(TrackerUtils.RouteSelectedQuest).was.called(1)
        end)
    end)

    describe("OnClick", function()
        after_each(function()
            _G.WorldMapFrame = nil
        end)

        it("pins the quest while the yellow focus button is selected", function()
            Questie.db.profile.trackerAutoPinTrackedQuests = true
            TrackerUtils.FocusQuest = function(_, id)
                Questie.db.char.TrackerFocus = id
                return true
            end
            TrackerUtils.UnFocus = function() Questie.db.char.TrackerFocus = nil end
            local button = QuestFocusButton.New(1, CreateFrame("Button"))
            button:SetQuest(quest, false)

            button.scripts.OnClick(button)
            assert.are.equal(123, QuestFocusButton.GetAutoPinnedQuestId())
            button:SetQuest(quest, false)
            assert.are.equal(QuestFocusButton.TEXTURES.incompleteFocused, button:GetNormalTexture():GetTexture())

            button.scripts.OnClick(button)
            assert.is_nil(QuestFocusButton.GetAutoPinnedQuestId())
        end)

        it("refreshes the combat layout after changing the focused pin with the beta on", function()
            local originalForever, originalCombat = Questie.IsForever, _G.InCombatLockdown
            local originalBeta = Questie.db.profile.trackerCombatCategoryToggles
            local originalRedraw = QuestieTracker.TryRedrawCombatCategories
            local redraw = spy.new(function() end)
            Questie.IsForever = true
            Questie.db.profile.trackerCombatCategoryToggles = true
            _G.InCombatLockdown = function() return true end
            QuestieTracker.TryRedrawCombatCategories = redraw

            local button = QuestFocusButton.New(1, CreateFrame("Button"))
            button:SetQuest(quest, false)
            button.scripts.OnClick(button)

            Questie.IsForever, _G.InCombatLockdown = originalForever, originalCombat
            Questie.db.profile.trackerCombatCategoryToggles = originalBeta
            QuestieTracker.TryRedrawCombatCategories = originalRedraw
            assert.spy(redraw).was.called_with(true)
        end)

        it("should not show the quest on the map when focusing fails while the world map is open", function()
            _G.WorldMapFrame = {IsShown = function() return true end}
            TrackerUtils.FocusQuest = spy.new(function() return false end)
            local button = QuestFocusButton.New(1, CreateFrame("Button"))
            button:SetQuest(quest, false)

            button.scripts.OnClick(button)

            assert.spy(TrackerUtils.ShowQuestOnMap).was.not_called()
        end)
        it("should super track a quest Questie can not focus", function()
            canFocusQuest = false
            superTrackingSupported = true
            TrackerUtils.FocusQuest = spy.new(function() return false end)
            local button = QuestFocusButton.New(1, CreateFrame("Button"))
            button:SetQuest(quest, false)

            button.scripts.OnClick(button)

            assert.spy(QuestieCompat.SetSuperTrackedQuestID).was.called_with(123)
            assert.spy(QuestieQuest.ToggleQuestNotes).was.not_called()
            assert.spy(QuestieTracker.Update).was.called()
        end)

        it("should open the world map on Blizzard's map of a quest Questie can not focus", function()
            canFocusQuest = false
            superTrackingSupported = true
            TrackerUtils.FocusQuest = spy.new(function() return false end)
            _G.WorldMapFrame = {IsShown = function() return true end}
            local button = QuestFocusButton.New(1, CreateFrame("Button"))
            button:SetQuest(quest, false)

            button.scripts.OnClick(button)

            assert.spy(QuestieCompat.SetSuperTrackedQuestID).was.called_with(123)
            assert.spy(QuestieCompat.OpenWorldMap).was.called_with(1436)
            assert.spy(TrackerUtils.ShowQuestOnMap).was.not_called()
        end)

        it("should not open the world map for a quest Questie can not focus when the map is closed", function()
            canFocusQuest = false
            superTrackingSupported = true
            TrackerUtils.FocusQuest = spy.new(function() return false end)
            _G.WorldMapFrame = {IsShown = function() return false end}
            local button = QuestFocusButton.New(1, CreateFrame("Button"))
            button:SetQuest(quest, false)

            button.scripts.OnClick(button)

            assert.spy(QuestieCompat.OpenWorldMap).was.not_called()
        end)

        it("should keep the world map when Blizzard knows no map for a quest Questie can not focus", function()
            canFocusQuest = false
            superTrackingSupported = true
            TrackerUtils.FocusQuest = spy.new(function() return false end)
            QuestieCompat.GetQuestUiMapID = function() return nil end
            _G.WorldMapFrame = {IsShown = function() return true end}
            local button = QuestFocusButton.New(1, CreateFrame("Button"))
            button:SetQuest(quest, false)

            button.scripts.OnClick(button)

            assert.spy(QuestieCompat.SetSuperTrackedQuestID).was.called_with(123)
            assert.spy(QuestieCompat.OpenWorldMap).was.not_called()
        end)

        it("should clear super tracking of a super tracked quest Questie has not focused", function()
            canFocusQuest = false
            superTrackingSupported = true
            superTrackedQuestId = 123
            local button = QuestFocusButton.New(1, CreateFrame("Button"))
            button:SetQuest(quest, false)

            button.scripts.OnClick(button)

            assert.spy(QuestieCompat.ClearSuperTrackedQuest).was.called()
            assert.spy(TrackerUtils.UnFocus).was.not_called()
            assert.spy(TrackerUtils.FocusQuest).was.not_called()
            assert.spy(QuestieTracker.Update).was.called()
        end)

        it("should not clear super tracking of a super tracked quest when following is disabled", function()
            Questie.db.profile.trackerFollowSuperTracking = false
            superTrackingSupported = true
            superTrackedQuestId = 123
            local button = QuestFocusButton.New(1, CreateFrame("Button"))
            button:SetQuest(quest, false)

            button.scripts.OnClick(button)

            assert.spy(QuestieCompat.ClearSuperTrackedQuest).was.not_called()
            assert.spy(TrackerUtils.FocusQuest).was.called_with(TrackerUtils, 123, enrichedQuest)
        end)

        it("should keep a quest selected by the button focused and clear it on the next click when following is disabled", function()
            Questie.db.profile.trackerFollowSuperTracking = false
            canFocusQuest = false
            superTrackingSupported = true
            TrackerUtils.FocusQuest = spy.new(function() return false end)
            QuestieCompat.SetSuperTrackedQuestID = spy.new(function(questId) superTrackedQuestId = questId end)
            local button = QuestFocusButton.New(1, CreateFrame("Button"))
            button:SetQuest(quest, false)

            button.scripts.OnClick(button)
            button:SetQuest(quest, false)

            assert.are_same(QuestFocusButton.TEXTURES.incompleteFocused, button:GetNormalTexture():GetTexture())

            button.scripts.OnClick(button)

            assert.spy(QuestieCompat.ClearSuperTrackedQuest).was.called()
        end)

        it("should not treat an external super tracking change as a button selection when following is disabled", function()
            Questie.db.profile.trackerFollowSuperTracking = false
            canFocusQuest = false
            superTrackingSupported = true
            TrackerUtils.FocusQuest = spy.new(function() return false end)
            QuestieCompat.SetSuperTrackedQuestID = spy.new(function(questId) superTrackedQuestId = questId end)
            local button = QuestFocusButton.New(1, CreateFrame("Button"))
            button:SetQuest(quest, false)
            button.scripts.OnClick(button)

            superTrackedQuestId = 456
            button:SetQuest(quest, false)

            assert.are_same(QuestFocusButton.TEXTURES.incomplete, button:GetNormalTexture():GetTexture())

            superTrackedQuestId = 123
            button:SetQuest(quest, false)

            assert.are_same(QuestFocusButton.TEXTURES.incomplete, button:GetNormalTexture():GetTexture())
        end)

        it("should focus an unfocused quest", function()
            local button = QuestFocusButton.New(1, CreateFrame("Button"))
            button:SetQuest(quest, false)

            button.scripts.OnClick(button)

            assert.spy(TrackerUtils.FocusQuest).was.called_with(TrackerUtils, 123, enrichedQuest)
            assert.spy(QuestieQuest.ToggleQuestNotes).was.called_with(false)
            assert.spy(QuestieTracker.Update).was.called()
        end)

        it("should show the focused quest on the open world map", function()
            _G.WorldMapFrame = {IsShown = function() return true end}
            local button = QuestFocusButton.New(1, CreateFrame("Button"))
            button:SetQuest(quest, false)

            button.scripts.OnClick(button)

            assert.spy(TrackerUtils.ShowQuestOnMap).was.called_with(123, enrichedQuest)
        end)

        it("should not open the world map when it is closed", function()
            _G.WorldMapFrame = {IsShown = function() return false end}
            local button = QuestFocusButton.New(1, CreateFrame("Button"))
            button:SetQuest(quest, false)

            button.scripts.OnClick(button)

            assert.spy(TrackerUtils.ShowQuestOnMap).was.not_called()
        end)

        it("should not hide other quests when focusing fails", function()
            TrackerUtils.FocusQuest = spy.new(function() return false end)
            local button = QuestFocusButton.New(1, CreateFrame("Button"))
            button:SetQuest(quest, false)

            button.scripts.OnClick(button)

            assert.spy(QuestieQuest.ToggleQuestNotes).was.not_called()
        end)

        it("should unfocus a focused quest", function()
            Questie.db.char.TrackerFocus = 123
            local button = QuestFocusButton.New(1, CreateFrame("Button"))
            button:SetQuest(quest, false)

            button.scripts.OnClick(button)

            assert.spy(TrackerUtils.UnFocus).was.called()
            assert.spy(TrackerUtils.FocusQuest).was.not_called()
            assert.spy(QuestieQuest.ToggleQuestNotes).was.called_with(true)
            assert.spy(QuestieTracker.Update).was.called()
        end)
    end)
end)
