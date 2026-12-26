dofile("setupTests.lua")

describe("TrackerLinePool", function()
    local TrackerLinePool
    local TrackerData
    local TrackerQuestTooltip
    local originalObjectiveColor

    before_each(function()
        originalObjectiveColor = Questie.db.profile.trackerColorObjectives
        TrackerData = QuestieLoader:ImportModule("TrackerData")
        TrackerData.GetObjectiveText = spy.new(function() return "Updated objective text" end)
        TrackerQuestTooltip = QuestieLoader:ImportModule("TrackerQuestTooltip")
        TrackerQuestTooltip.Show, TrackerQuestTooltip.Hide = spy.new(function() end), spy.new(function() end)
        QuestieLoader:ImportModule("TrackerCategoryDrag").Cancel = spy.new(function() end)
        dofile("Modules/Tracker/LinePool/TrackerLinePool.lua")
        TrackerLinePool = QuestieLoader:ImportModule("TrackerLinePool")
    end)

    after_each(function()
        Questie.db.profile.trackerColorObjectives = originalObjectiveColor
    end)

    it("cancels the category preview before the line pool resets", function()
        local originalEnabled, originalLockdown = Questie.db.profile.trackerEnabled, InCombatLockdown
        Questie.db.profile.trackerEnabled = true
        _G.InCombatLockdown = function() return false end
        TrackerLinePool.ResetLinesForChange()
        assert.spy(QuestieLoader:ImportModule("TrackerCategoryDrag").Cancel).was.called(1)
        Questie.db.profile.trackerEnabled, _G.InCombatLockdown = originalEnabled, originalLockdown
    end)

    it("targets the clicked enemy and prefers its nearest living nameplate", function()
        local trackerLine = QuestieLoader:ImportModule("TrackerLine")
        local trackerItemButton = QuestieLoader:ImportModule("TrackerItemButton")
        local originalNew, originalSync = trackerLine.New, trackerItemButton.SyncDetachedPosition
        local oldCreateFrame, oldDriver = _G.CreateFrame, _G.RegisterStateDriver
        local oldForever, oldLockdown, oldMaxQuests = Questie.IsForever, _G.InCombatLockdown, C_QuestLog.GetMaxNumQuestsCanAccept
        local frames, inCombat = {}, false
        local unitGlobals = {"C_NamePlate", "UnitPosition", "UnitName", "UnitIsPlayer", "UnitCanAttack",
            "UnitIsDeadOrGhost", "IsModifierKeyDown"}
        local oldUnitGlobals = {}
        for _, name in ipairs(unitGlobals) do
            oldUnitGlobals[name] = _G[name]
        end
        local function noop() end
        local function restore()
            trackerLine.New, trackerItemButton.SyncDetachedPosition = originalNew, originalSync
            _G.CreateFrame, _G.RegisterStateDriver = oldCreateFrame, oldDriver
            Questie.IsForever, _G.InCombatLockdown, C_QuestLog.GetMaxNumQuestsCanAccept = oldForever, oldLockdown, oldMaxQuests
            for _, name in ipairs(unitGlobals) do
                _G[name] = oldUnitGlobals[name]
            end
        end

        local ok, err = pcall(function()
            function _G.CreateFrame()
                local frame = {
                    Show = function(self) self.shown = true end,
                    Hide = function(self) self.shown = false end,
                    SetScript = function(self, script, callback) self[script] = callback end,
                    SetAttribute = function(self, key, value) self[key] = value end,
                    GetAttribute = function(self, key) return self[key] end,
                    RegisterForClicks = noop, RegisterForDrag = noop, SetFrameStrata = noop, SetFrameLevel = noop, HookScript = noop,
                    GetWidth = function() return 120 end, GetHeight = function() return 12 end,
                }
                frames[#frames + 1] = frame
                return frame
            end
            _G.RegisterStateDriver = spy.new(noop)
            _G.InCombatLockdown = function() return inCombat end
            C_QuestLog.GetMaxNumQuestsCanAccept = function() return 0 end
            Questie.IsForever = true
            local positions = {player = 0, nameplate1 = 1, nameplate2 = 10, nameplate3 = 5, nameplate4 = 2}
            _G.C_NamePlate = {GetNamePlates = function()
                return {{namePlateUnitToken = "nameplate1"}, {namePlateUnitToken = "nameplate2"},
                    {namePlateUnitToken = "nameplate3"}, {namePlateUnitToken = "nameplate4"}}
            end}
            _G.UnitPosition = function(unit) return positions[unit], 0, 0, 1 end
            _G.UnitName = function(unit) return unit == "nameplate4" and "Hill Troll" or "Forest Troll" end
            _G.UnitIsPlayer = function() return false end
            _G.UnitCanAttack = function(_, unit) return unit ~= "target" end
            _G.UnitIsDeadOrGhost = function(unit) return unit == "nameplate1" end
            _G.IsModifierKeyDown = function() return false end
            trackerLine.New = function()
                return {
                    label = {GetSize = function() return 120, 12 end},
                    IsVisible = function() return true end,
                    GetFrameStrata = function() return "MEDIUM" end,
                    GetFrameLevel = function() return 1 end,
                }
            end
            trackerItemButton.SyncDetachedPosition = function(button) button:Show() end

            local init = coroutine.create(function() TrackerLinePool.Initialize({}) end)
            while coroutine.status(init) ~= "dead" do
                assert(coroutine.resume(init))
            end

            local root = frames[1]
            assert.spy(_G.RegisterStateDriver).was.called_with(root, "visibility", "[combat] hide; show")
            local line = TrackerLinePool.GetNextLine()
            line.mode, line.targetName = "objective", "Forest Troll"
            local secondLine = TrackerLinePool.GetNextLine()
            secondLine.mode, secondLine.targetName = "objective", "Hill Troll"
            root:OnUpdate()
            local button = frames[2]
            assert.is_true(button.shown)
            button:PreClick("LeftButton", false)
            assert.are.equal(
                "/stopmacro [mod]\n/cleartarget\n/target [@nameplate3,exists,harm,nodead] nameplate3\n"
                    .. "/targetexact [noexists] Forest Troll\n/cleartarget [dead][exists,noharm]\n"
                    .. "/stopmacro [noexists]\n/ping [@target,exists,harm,nodead] 1",
                button.macrotext1)
            assert.is_nil(button.PostClick)
            local secondButton = frames[3]
            secondButton:PreClick("LeftButton", false)
            assert.is_truthy(secondButton.macrotext1:find("[@nameplate4,exists,harm,nodead]", 1, true))
            assert.is_truthy(secondButton.macrotext1:find("/targetexact [noexists] Hill Troll", 1, true))
            assert.is_nil(secondButton.macrotext1:find("Forest Troll", 1, true))

            _G.C_NamePlate.GetNamePlates = function() return {{namePlateUnitToken = "nameplate1"}} end
            button:PreClick("LeftButton", false)
            assert.is_nil(button.macrotext1:find("nameplate1", 1, true))
            assert.is_nil(button.macrotext1:find("/targetlasttarget", 1, true))
            assert.is_truthy(button.macrotext1:find("/cleartarget [dead][exists,noharm]", 1, true))

            assert.are.equal(3, #frames)

            line.targetName = nil
            inCombat = true
            root:OnUpdate()
            assert.is_true(button.shown) -- The secure parent owns combat visibility.
            inCombat = false
            root:OnUpdate()
            assert.is_false(button.shown)
            secondLine.mode = "quest"
            root:OnUpdate()
            assert.is_false(secondButton.shown)
        end)
        restore()
        assert(ok, err)
    end)

    describe("UpdateQuestLines", function()
        it("uses the refreshed objective instead of the row's old snapshot", function()
            local line = {
                label = {SetText = spy.new(function() end)},
                Objective = {Index = 1, Collected = 0, Needed = 10},
            }
            local objective = {Index = 1, Collected = 5, Needed = 10}
            TrackerLinePool.AddQuestLine(123, line)

            TrackerLinePool.UpdateQuestLines(123, {Objectives = {objective}})

            assert.are.equal(objective, line.Objective)
            assert.spy(TrackerData.GetObjectiveText).was.called_with(objective)
            assert.spy(line.label.SetText).was.called_with(line.label, "Updated objective text")
        end)

        it("keeps unfamiliar objective types text-only during incremental updates", function()
            dofile("Modules/Libs/QuestieLib.lua")
            dofile("Modules/Tracker/TrackerData.lua")
            Questie.db.profile.trackerColorObjectives = "minimal"
            local objective = {
                Index = 1, Type = "future-objective", Description = "Read the book.",
                Collected = 1, Needed = 1, Completed = true,
            }
            local line = {label = {SetText = spy.new(function() end)}, Objective = objective}
            TrackerLinePool.AddQuestLine(91741, line)

            TrackerLinePool.UpdateQuestLines(91741, {Objectives = {objective}})

            assert.spy(line.label.SetText).was.called_with(line.label, "|cFFEEEEEERead the book.")
        end)

        it("clears a removed objective's text until the next layout", function()
            local line = {
                label = {SetText = spy.new(function() end)},
                Objective = {Index = 2},
            }
            TrackerLinePool.AddQuestLine(123, line)

            TrackerLinePool.UpdateQuestLines(123, {Objectives = {}})

            assert.spy(line.label.SetText).was.called_with(line.label, "")
            assert.spy(TrackerData.GetObjectiveText).was.not_called()
        end)

        it("does not change title or timer rows without an objective", function()
            local line = {label = {SetText = spy.new(function() end)}}
            TrackerLinePool.AddQuestLine(123, line)

            TrackerLinePool.UpdateQuestLines(123, {Objectives = {}})

            assert.spy(line.label.SetText).was.not_called()
        end)

        it("does nothing when the quest has no rendered rows", function()
            local line = {
                label = {SetText = spy.new(function() end)},
                Objective = {Index = 1},
            }
            TrackerLinePool.AddQuestLine(123, line)

            TrackerLinePool.UpdateQuestLines(456, {Objectives = {}})

            assert.spy(line.label.SetText).was.not_called()
        end)
    end)

    describe("RefreshHighlight", function()
        local lines, originalTrackerLineNew, originalItemButtonNew, originalQuestLog

        local function _Hoverable(object)
            object.mouseOver = false
            object.visible = true
            function object:IsVisible() return self.visible end
            function object:IsMouseOver() return self.mouseOver end
            return object
        end

        local function _Line()
            local line = _Hoverable({alpha = 1})
            function line:SetAlpha(alpha) self.alpha = alpha end
            function line:IsProtected() return self.protected == true end
            line.questFocus = _Hoverable({})
            line.playButton = _Hoverable({})
            line.expandQuest = _Hoverable({})
            -- Only zone headers show their expand zone button
            line.expandZone = _Hoverable({})
            line.expandZone.visible = false
            function line.expandZone:GetParent() return line end
            -- Lines belong to the scroll child, which has no expand zone button
            function line:GetParent() return {} end
            return line
        end

        before_each(function()
            Questie.db.profile.trackerDisableHoverFade = false
            lines = {}
            local TrackerLine = QuestieLoader:ImportModule("TrackerLine")
            local TrackerItemButton = QuestieLoader:ImportModule("TrackerItemButton")
            originalTrackerLineNew, originalItemButtonNew, originalQuestLog = TrackerLine.New, TrackerItemButton.New, _G.C_QuestLog
            TrackerLine.New = function()
                local line = _Line()
                lines[#lines + 1] = line
                return line
            end
            TrackerItemButton.New = function()
                local button = _Hoverable({Hide = function() end, parent = UIParent})
                function button:GetParent() return self.parent end
                function button:GetNumPoints() return self.anchorCount or 0 end
                function button:IsShown() return self.shown == true end
                return button
            end
            _G.C_QuestLog = {GetMaxNumQuestsCanAccept = function() return 1 end}

            dofile("Modules/Tracker/LinePool/TrackerLinePool.lua")
            TrackerLinePool = QuestieLoader:ImportModule("TrackerLinePool")
            local co = coroutine.create(TrackerLinePool.Initialize)
            while coroutine.status(co) ~= "dead" do
                assert(coroutine.resume(co, {}))
            end
            for _ = 1, 3 do
                TrackerLinePool.GetNextLine()
            end
        end)

        it("permits combat redraw only while item buttons are detached and rows are unprotected", function()
            assert.is_true(TrackerLinePool.CanRedrawInCombat())

            local button = TrackerLinePool.GetNextItemButton()
            button.parent = lines[1]
            assert.is_false(TrackerLinePool.CanRedrawInCombat())

            button.parent = UIParent
            button.anchorCount = 1
            assert.is_false(TrackerLinePool.CanRedrawInCombat())

            button.anchorCount = 0
            button.shown = true
            assert.is_false(TrackerLinePool.CanRedrawInCombat())

            button.shown = false
            lines[1].protected = true
            assert.is_false(TrackerLinePool.CanRedrawInCombat())
        end)

        it("dims the inline item icon only during combat", function()
            local icon = {}
            function icon:SetTexture(texture) self.texture = texture end
            function icon:GetTexture() return self.texture end
            function icon:SetAlpha(alpha) self.alpha = alpha end
            function icon:SetShown(shown) self.shown = shown end
            function icon:ClearAllPoints() end
            function icon:SetPoint() end
            function icon:SetSize() end
            local line = lines[1]
            function line:CreateTexture() return icon end

            TrackerLinePool.AddCombatItemIcon(line, 1, 123, 16, 0)
            assert.is_false(icon.shown)

            TrackerLinePool.SetCombatItemIconsShown(true)
            assert.equal(123, icon.texture)
            assert.equal(0.35, icon.alpha)
            assert.is_true(icon.shown)

            TrackerLinePool.SetCombatItemIconsShown(false)
            assert.is_false(icon.shown)
        end)

        after_each(function()
            QuestieLoader:ImportModule("TrackerLine").New = originalTrackerLineNew
            QuestieLoader:ImportModule("TrackerItemButton").New = originalItemButtonNew
            _G.C_QuestLog = originalQuestLog
        end)

        it("keeps row brightness and tooltips steady while dragging a category", function()
            local drag = QuestieLoader:ImportModule("TrackerCategoryDrag")
            local previous = drag.IsActive
            drag.IsActive = function() return true end
            lines[1].alpha, lines[2].alpha = 0.35, 1
            lines[2].mouseOver = true

            TrackerLinePool.OnHighlightEnter(lines[2])
            TrackerLinePool.OnHighlightLeave()
            TrackerLinePool.RefreshHighlight()
            drag.IsActive = previous

            assert.are.same({0.35, 1, 1}, {lines[1].alpha, lines[2].alpha, lines[3].alpha})
            assert.spy(TrackerQuestTooltip.Hide).was.not_called()
            assert.spy(TrackerQuestTooltip.Show).was.not_called()
        end)

        it("should highlight the quest of the line now under the mouse after a redraw", function()
            local quest, otherQuest = {Id = 1}, {Id = 2}
            lines[1].Quest, lines[2].Quest, lines[3].Quest = quest, otherQuest, quest
            lines[2].alpha = 1
            lines[3].alpha = 0.5
            lines[3].mouseOver = true

            TrackerLinePool.RefreshHighlight()

            assert.are_same({1, 0.5, 1}, {lines[1].alpha, lines[2].alpha, lines[3].alpha})
            assert.spy(TrackerQuestTooltip.Hide).was.called(1)
            assert.spy(TrackerQuestTooltip.Show).was.called_with(lines[3])
        end)

        it("should highlight the quest of a line whose button is hovered outside the line frame", function()
            local quest, otherQuest = {Id = 1}, {Id = 2}
            lines[1].Quest, lines[2].Quest, lines[3].Quest = otherQuest, quest, otherQuest
            lines[2].expandQuest.mouseOver = true

            TrackerLinePool.RefreshHighlight()

            assert.are_same({0.5, 1, 0.5}, {lines[1].alpha, lines[2].alpha, lines[3].alpha})
            assert.spy(TrackerQuestTooltip.Show).was.not_called()
        end)

        it("should highlight the quest of a line whose quest item button reaches into the next line", function()
            local quest, otherQuest = {Id = 1}, {Id = 2}
            lines[1].Quest, lines[2].Quest, lines[3].Quest = otherQuest, quest, otherQuest
            local button = TrackerLinePool.GetNextItemButton()
            button.parent = lines[2]
            button.mouseOver = true
            lines[3].mouseOver = true

            TrackerLinePool.RefreshHighlight()

            assert.are_same({0.5, 1, 0.5}, {lines[1].alpha, lines[2].alpha, lines[3].alpha})
            assert.spy(TrackerQuestTooltip.Show).was.not_called()
        end)

        local function _ZoneLines()
            lines[1].expandZone.visible = true
            lines[1].expandZone.zoneId = "Elwynn Forest"
            lines[2].expandZone.zoneId = "Elwynn Forest"
            lines[3].expandZone.zoneId = "Westfall"
        end

        it("should highlight the zone of a hovered zone header after a redraw", function()
            _ZoneLines()
            lines[1].mouseOver = true
            lines[1].expandZone.mouseOver = true

            TrackerLinePool.RefreshHighlight()

            assert.are_same({1, 1, 0.5}, {lines[1].alpha, lines[2].alpha, lines[3].alpha})
        end)

        it("should highlight the zone when only the zone header line below its button is hovered", function()
            _ZoneLines()
            lines[1].mouseOver = true

            TrackerLinePool.RefreshHighlight()

            assert.are_same({1, 1, 0.5}, {lines[1].alpha, lines[2].alpha, lines[3].alpha})
        end)

        it("should remove a stale highlight when the mouse is over no line", function()
            lines[1].alpha, lines[2].alpha, lines[3].alpha = 0.5, 1, 0.5

            TrackerLinePool.RefreshHighlight()

            assert.are_same({1, 1, 1}, {lines[1].alpha, lines[2].alpha, lines[3].alpha})
            assert.spy(TrackerQuestTooltip.Hide).was.called(1)
            assert.spy(TrackerQuestTooltip.Show).was.not_called()
        end)
    end)

    it("dismisses a hover before resetting the line pool", function()
        local enabled = Questie.db.profile.trackerEnabled
        Questie.db.profile.trackerEnabled = true
        TrackerLinePool.ResetLinesForChange()
        Questie.db.profile.trackerEnabled = enabled
        assert.spy(TrackerQuestTooltip.Hide).was.called(1)
    end)

    it("should not expose UpdateQuestTitleLines, which Spoken uses to inject its own tracker play buttons", function()
        assert.is_nil(TrackerLinePool.UpdateQuestTitleLines)
    end)
    it("lights only the linked quest and clears its highlight", function()
        local texture = {SetAllPoints=function() end, SetColorTexture=function() end}
        function texture:Show() self.shown = true end
        function texture:Hide() self.shown = false end
        local line = {Quest={Id=3}, IsVisible=function() return true end, CreateTexture=function() return texture end}
        TrackerLinePool.AddQuestLine(3, line)
        TrackerLinePool.HighlightFromMap(3)
        assert.is_true(texture.shown)
        TrackerLinePool.HighlightFromMap(nil)
        assert.is_false(texture.shown)
        line.Quest.Id = 4
        TrackerLinePool.HighlightFromMap(3)
        assert.is_false(texture.shown)
    end)

end)
