dofile("setupTests.lua")

describe("TrackerCategoryDrag", function()
    local drag, order, rows, ghost, cursorX, cursorY, inCombat, canRestore, held, tracker

    local function _Frame(parent)
        local f = {scripts = {}, shown = true}
        function f:SetPoint(...) self.anchor = {...} end
        function f:GetPoint() return unpack(self.anchor) end
        function f:GetParent() return parent end
        function f:GetEffectiveScale() return 1 end
        function f:GetTop() return self.top end
        function f:GetLeft() return self.left end
        function f:GetBottom() return self.top - self.height end
        function f:GetHeight() return self.height end
        function f:IsShown() return self.shown end
        f.IsVisible = f.IsShown
        function f:Show() self.shown = true end
        function f:Hide() self.shown = false end
        function f:SetAlpha(alpha) self.alpha = alpha end
        function f:SetScript(name, callback) self.scripts[name] = callback end
        function f:CreateFontString() return _Frame(self) end
        function f:GetFont() return "font", 12, "" end
        function f:SetText(value) self.text = value end
        function f:GetText() return self.text end
        local function noop() end
        f.ClearAllPoints, f.SetFrameStrata, f.EnableMouse, f.SetSize, f.SetColorTexture = noop, noop, noop, noop, noop
        f.SetAllPoints, f.SetWidth, f.SetHeight, f.SetFont = noop, noop, noop, noop
        f.RegisterForDrag, f.RegisterForClicks, f.RegisterEvent, f.UnregisterEvent = noop, noop, noop, noop
        return f
    end

    before_each(function()
        local parent = _Frame()
        parent.top, parent.left = 200, 0
        local viewport = _Frame()
        viewport.GetRect = function() return 0, 0, 300, 200 end
        Questie.db.char = {collapsedZones = {}}
        local fade = QuestieLoader:ImportModule("TrackerFadeTicker")
        fade.Unfade = function() end
        fade.RefreshHover = function() end
        QuestieLoader:ImportModule("TrackerQuestTooltip").Hide = function() end
        QuestieLoader:ImportModule("TrackerUtils").SetQuestZoneCollapsed = spy.new(function() end)
        Questie.db.profile.trackerReorderCategoriesOnDrag = true
        tracker = QuestieLoader:ImportModule("QuestieTracker")
        tracker.Update = spy.new(function() end)
        dofile("Modules/Tracker/TrackerCategoryOrder.lua")
        order = QuestieLoader:ImportModule("TrackerCategoryOrder")
        order.SetCategories({A = {}, B = {}, C = {}})
        rows = {}
        for i, data in ipairs({{"A", 200, 12}, {nil, 188, 18}, {"B", 170, 12}, {nil, 158, 38}, {"C", 120, 20}}) do
            local row = _Frame(parent)
            row.top, row.left, row.height = data[2], 0, data[3]
            row:SetPoint("TOPLEFT", rows[i - 1] or parent, i == 1 and "TOPLEFT" or "BOTTOMLEFT", 0, 0)
            if data[1] then
                row.mode = "zone"
                row.label = _Frame(row)
                row.label:SetText(data[1])
                row.expandZone = _Frame(row)
                row.expandZone.sortable, row.expandZone.zoneId, row.expandZone.height = true, data[1], 10
            end
            rows[i] = row
        end
        local pool = QuestieLoader:ImportModule("TrackerLinePool")
        pool.GetLine = function(i) return rows[i] end
        pool.GetHighestIndex = function() return #rows end
        pool.CanRedrawInCombat = function() return canRestore end
        pool.OnHighlightLeave = function() for _, row in ipairs(rows) do row:SetAlpha(1) end end
        pool.RefreshHighlight = pool.OnHighlightLeave
        QuestieLoader:ImportModule("TrackerQuestFrame").questFrame = {ScrollFrame = viewport}
        cursorX, cursorY, inCombat, canRestore, held = 20, 196, false, true, true
        ghost = nil
        local env = setmetatable({
            UIParent = _Frame(),
            CreateFrame = function(_, name, parentFrame)
                local frame = _Frame(parentFrame)
                if not name then ghost = frame end
                return frame
            end,
            IsShiftKeyDown = function() return true end,
            IsMouseButtonDown = function() return held end,
            GetCursorPosition = function() return cursorX, cursorY end,
            InCombatLockdown = function() return inCombat end,
            SetCursor = function() end,
            ResetCursor = function() end,
        }, {__index = _G})
        setfenv(assert(loadfile("Modules/Tracker/LinePool/ExpandZoneButton.lua")), env)()
        drag = QuestieLoader:ImportModule("TrackerCategoryDrag")
    end)

    it("folds the source immediately and shifts crossed groups by only the header height", function()
        rows[1].expandZone.mode = 1
        rows[1].expandZone.isQuestZone = true
        assert.is_true(drag.Start(rows[1].expandZone))
        assert.is_true(drag.IsActive())
        assert.are.equal("A", ghost.label.text)
        assert.is_false(rows[1].label:IsShown())
        assert.are.same({28, 202}, {ghost.anchor[4], ghost.anchor[5]})
        assert.is_false(rows[2]:IsShown())
        assert.are.equal(-12, rows[3].anchor[5])
        assert.are.equal(-62, rows[5].anchor[5])
        cursorX, cursorY = 50, 160
        ghost.scripts.OnUpdate(ghost, 0.0375)
        assert.are.same({58, 166}, {ghost.anchor[4], ghost.anchor[5]})
        assert.are.equal(-6, rows[3].anchor[5])
        assert.is_false(rows[2]:IsShown())
        ghost.scripts.OnUpdate(ghost, 0.075)
        assert.are.equal(0, rows[3].anchor[5])
        assert.are.equal(-62, rows[5].anchor[5])
        cursorY = 109
        ghost.scripts.OnUpdate(ghost, 0.075)
        assert.are.equal(-50, rows[5].anchor[5])
        assert.is_true(drag.Finish(rows[1].expandZone))
        assert.are.same({order.Completed, order.Pinned, "B", "C", "A"}, order.GetOrder())
        assert.spy(QuestieLoader:ImportModule("TrackerUtils").SetQuestZoneCollapsed).was.called_with("A", true, true)
        assert.is_false(drag.IsActive())
        assert.are.equal(rows[2], rows[3].anchor[2])
        assert.is_false(rows[2]:IsShown())
        assert.is_false(ghost.shown)
        assert.is_true(rows[1].label:IsShown())
    end)

    it("starts tracking on the first pointer movement without waiting for the native drag event", function()
        local row = rows[1]
        local button = QuestieLoader:ImportModule("ExpandZoneButton").New(1, row, function() end, function() end)
        button.sortable, button.zoneId, button.height, button.mode = true, "A", 10, 1
        row.expandZone = button
        button.scripts.OnMouseDown(button, "LeftButton")
        button.scripts.OnUpdate(button)
        assert.is_nil(ghost)

        cursorX = 22
        button.scripts.OnUpdate(button)
        assert.is_true(ghost:IsShown())
        assert.are.equal(30, ghost.anchor[4])
        cursorY = 160
        ghost.scripts.OnUpdate(ghost, 0.075)
        assert.is_true(drag.DeferLayout())
        button.scripts.OnDragStop(button, "LeftButton")
        button.scripts.OnMouseUp(button, "LeftButton")
        assert.is_true(ghost:IsShown())
        assert.spy(tracker.Update).was.not_called()

        held = false
        button.scripts.OnUpdate(button)
        assert.spy(tracker.Update).was.called(1)
        assert.are.same({order.Completed, order.Pinned, "B", "A", "C"}, order.GetOrder())
        assert.is_true(Questie.db.char.collapsedZones.A)
        assert.is_true(row.label:IsShown())
        assert.is_false(ghost:IsShown())
    end)

    it("restores preview positions without committing when released outside the tracker", function()
        rows[3].expandZone.mode = 1
        assert.is_true(drag.Start(rows[3].expandZone))
        cursorY = 196
        ghost.scripts.OnUpdate(ghost, 0.075)
        assert.are.equal(-12, rows[1].anchor[5])
        assert.is_false(rows[4]:IsShown())
        cursorX = 350
        assert.is_false(drag.Finish(rows[3].expandZone))
        assert.is_nil(Questie.db.char.trackerCategoryOrder)
        assert.are.equal(rows[2], rows[3].anchor[2])
        assert.are.equal(1, rows[3].alpha)
        assert.is_nil(Questie.db.char.collapsedZones.B)
        assert.is_true(rows[4]:IsShown())
        assert.is_true(rows[3].label:IsShown())
    end)

    it("requests the deferred layout even if the drop does not reorder a category", function()
        assert.is_false(drag.DeferLayout())
        assert.is_true(drag.Start(rows[1].expandZone))
        assert.is_true(drag.DeferLayout())
        assert.is_true(drag.DeferLayout())
        cursorX = 350
        assert.is_true(drag.Finish(rows[1].expandZone))
        assert.is_nil(Questie.db.char.trackerCategoryOrder)
        assert.is_false(drag.DeferLayout())
        assert.is_false(drag.Finish(rows[1].expandZone))
    end)

    it("defers protected anchor and quest restoration if combat starts during the drag", function()
        rows[1].expandZone.mode = 1
        assert.is_true(drag.Start(rows[1].expandZone))
        cursorY = 160
        ghost.scripts.OnUpdate(ghost, 0.075)
        inCombat, canRestore = true, false
        ghost.scripts.OnUpdate(ghost, 0.01)
        assert.is_false(ghost.shown)
        assert.is_nil(Questie.db.char.trackerCategoryOrder)
        assert.is_true(rows[1].label:IsShown())
        assert.are.equal(0, rows[3].anchor[5])
        assert.is_false(rows[2]:IsShown())
        inCombat = false
        ghost.scripts.OnEvent()
        assert.are.equal(rows[2], rows[3].anchor[2])
        assert.is_true(rows[2]:IsShown())
    end)
end)
