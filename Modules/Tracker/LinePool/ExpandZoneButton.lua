---@class ExpandZoneButton
local ExpandZoneButton = QuestieLoader:CreateModule("ExpandZoneButton")

---@type QuestieTracker
local QuestieTracker = QuestieLoader:ImportModule("QuestieTracker") -- TODO: Remove this explicit dependency
---@type TrackerFadeTicker
local TrackerFadeTicker = QuestieLoader:ImportModule("TrackerFadeTicker")
---@type QuestieCombatQueue
local QuestieCombatQueue = QuestieLoader:ImportModule("QuestieCombatQueue")
---@type TrackerBaseFrame
local TrackerBaseFrame = QuestieLoader:ImportModule("TrackerBaseFrame")
---@type TrackerUtils
local TrackerUtils = QuestieLoader:ImportModule("TrackerUtils")
---@type TrackerQuestTooltip
local TrackerQuestTooltip = QuestieLoader:ImportModule("TrackerQuestTooltip")

---@class TrackerCategoryDrag
local TrackerCategoryDrag = QuestieLoader:CreateModule("TrackerCategoryDrag")

-- Keep drag initialization in the header-button file that the running client already knows.
do
    ---@type TrackerCategoryOrder
    local TrackerCategoryOrder = QuestieLoader:ImportModule("TrackerCategoryOrder")
    ---@type TrackerLinePool
    local TrackerLinePool = QuestieLoader:ImportModule("TrackerLinePool")
    ---@type TrackerQuestFrame
    local TrackerQuestFrame = QuestieLoader:ImportModule("TrackerQuestFrame")

    local ghost, drag, pendingRestore

    function TrackerCategoryDrag.IsActive()
        return drag ~= nil
    end

    local function _Position(group, parent, offset)
        group.header:ClearAllPoints()
        group.header:SetPoint("TOPLEFT", parent, "TOPLEFT", group.left, group.top + offset)
    end

    local function _CursorInScrollFrame(state, x, y)
        local frame = state.viewport
        local left, bottom, width, height = frame:GetRect()
        if not left then return false end
        local scale = frame:GetEffectiveScale()
        x, y = x / scale, y / scale
        return x >= left and x <= left + width and y >= bottom and y <= bottom + height
    end

    -- Use the compact preview's initial positions so animation cannot change the hit test.
    local function _Target(state, x, y)
        if not _CursorInScrollFrame(state, x, y) then return end
        local parent = state.parent
        local cursorY = y / parent:GetEffectiveScale() - parent:GetTop()
        local from, target = state.from, state.from
        for i = state.first, state.last do
            local group = state.groups[i]
            if i < from and cursorY > group.center then
                target = i
                break
            elseif i > from and cursorY < group.center then
                target = i
            end
        end
        return target
    end

    -- Preview a move by swapping the source past each crossed group in the stack.
    function TrackerCategoryDrag.GetOffset(index, from, to, groups)
        local source = groups[from]
        if to > from then
            if index == from then return groups[to].top - groups[to].height + source.height - source.top end
            if index > from and index <= to then return source.height end
        elseif to < from then
            if index == from then return groups[to].top - source.top end
            if index >= to and index < from then return -source.height end
        end
        return 0
    end

    local function _RestoreAnchors()
        if not pendingRestore or (InCombatLockdown() and not TrackerLinePool.CanRedrawInCombat()) then return end
        for _, group in ipairs(pendingRestore.groups) do
            group.header:ClearAllPoints()
            group.header:SetPoint(unpack(group.anchor))
        end
        for _, row in ipairs(pendingRestore.hiddenRows) do
            row:Show()
        end
        pendingRestore = nil
        ghost:UnregisterEvent("PLAYER_REGEN_ENABLED")
        TrackerLinePool.RefreshHighlight()
    end

    local function _End(keepCollapsed)
        local state = drag
        if state then
            if keepCollapsed then state.hiddenRows = {} end
            pendingRestore, drag = state, nil
            ghost:Hide()
            if state.sourceLabel then state.sourceLabel:Show() end
            ResetCursor()
            -- A secure quest item can protect its row anchors when combat starts mid-drag.
            ghost:RegisterEvent("PLAYER_REGEN_ENABLED")
            TrackerLinePool.OnHighlightLeave()
            TrackerFadeTicker.RefreshHover()
        end
        _RestoreAnchors()
        return state and state.refreshPending
    end

    function TrackerCategoryDrag.DeferLayout()
        if not drag then return false end
        drag.refreshPending = true
        return true
    end

    function TrackerCategoryDrag.Cancel()
        if _End() then
            -- Cancellation can happen during another layout or while entering combat.
            C_Timer.After(0, function()
                QuestieCombatQueue:Queue(function() QuestieTracker:Update() end)
            end)
        end
    end

    local function _Update(_, elapsed)
        local state = drag
        if InCombatLockdown() or not state.parent:IsVisible() then
            TrackerCategoryDrag.Cancel()
            return
        end
        local x, y = GetCursorPosition()
        local scale = UIParent:GetEffectiveScale()
        ghost:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale + 8, y / scale + 6)
        local target = _Target(state, x, y)
        local fraction = math.min(elapsed / 0.075, 1)
        for i, group in ipairs(state.groups) do
            local offset = TrackerCategoryDrag.GetOffset(i, state.from, target or state.from, state.groups)
            local delta = offset - group.offset
            if delta ~= 0 then
                group.offset = math.abs(delta) < 0.25 and offset or group.offset + delta * fraction
                _Position(group, state.parent, group.offset)
            end
        end
    end

    local function _CreateGhost()
        if ghost then return end
        ghost = CreateFrame("Frame", nil, UIParent)
        ghost:SetFrameStrata("TOOLTIP")
        ghost:EnableMouse(false)
        ghost:SetSize(1, 1)
        ghost.label = ghost:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        ghost.label:SetPoint("TOPLEFT")
        ghost:SetScript("OnUpdate", _Update)
        ghost:SetScript("OnEvent", _RestoreAnchors)
    end

    function TrackerCategoryDrag.Start(handle)
        if drag or InCombatLockdown() then return false end
        _RestoreAnchors()
        local line = handle:GetParent()
        local parent = line:GetParent()
        local viewport = TrackerQuestFrame.questFrame.ScrollFrame
        local parentTop, parentLeft = parent:GetTop(), parent:GetLeft()
        if not parentTop or not parentLeft then return false end
        local groups, from, lastLine = {}
        for i = 1, TrackerLinePool.GetHighestIndex() do
            local row = TrackerLinePool.GetLine(i)
            if row:IsShown() then
                lastLine = row
                if row.mode == "zone" then
                    local rowTop, rowLeft = row:GetTop(), row:GetLeft()
                    if not rowTop or not rowLeft then return false end
                    local top = rowTop - parentTop
                    local button = row.expandZone
                    groups[#groups + 1] = {
                        header = row, firstLine = i, top = top, left = rowLeft - parentLeft,
                        center = top - button:GetHeight() / 2, anchor = {row:GetPoint()}, offset = 0,
                        key = button.sortable and button.zoneId or nil,
                    }
                    if button == handle then from = #groups end
                end
            end
        end
        local bottom = lastLine and lastLine:GetBottom()
        if not from or not bottom then return false end

        for i, group in ipairs(groups) do
            local nextGroup = groups[i + 1]
            group.height = group.top - (nextGroup and nextGroup.top or bottom - parentTop)
            group.lastLine = nextGroup and nextGroup.firstLine - 1 or TrackerLinePool.GetHighestIndex()
        end
        local first, last = from, from
        while groups[first - 1] and groups[first - 1].key
            and TrackerCategoryOrder.CanMoveBetween(handle.zoneId, groups[first - 1].key) do
            first = first - 1
        end
        while groups[last + 1] and groups[last + 1].key
            and TrackerCategoryOrder.CanMoveBetween(handle.zoneId, groups[last + 1].key) do
            last = last + 1
        end

        _CreateGhost()
        local lineScale, uiScale = line:GetEffectiveScale(), UIParent:GetEffectiveScale()
        local font, size, flags = line.label:GetFont()
        ghost.label:SetFont(font, size * lineScale / uiScale, flags)
        ghost.label:SetText(line.label:GetText())

        TrackerLinePool.OnHighlightLeave()
        TrackerQuestTooltip.Hide()
        TrackerFadeTicker.Unfade()
        local sourceLabel = line.label:IsShown() and line.label
        local hiddenRows = {}
        drag = {handle = handle, parent = parent, viewport = viewport, groups = groups, from = from, first = first, last = last,
            sourceLabel = sourceLabel, hiddenRows = hiddenRows}
        if sourceLabel then sourceLabel:Hide() end
        local source = groups[from]
        if handle.mode == 1 then
            for i = source.firstLine + 1, source.lastLine do
                local row = TrackerLinePool.GetLine(i)
                if row:IsShown() then
                    hiddenRows[#hiddenRows + 1] = row
                    row:Hide()
                end
            end
            if #hiddenRows > 0 then
                local headerHeight = line:GetHeight()
                local removedHeight = source.height - headerHeight
                source.height = headerHeight
                for i = from + 1, #groups do
                    local group = groups[i]
                    group.top = group.top + removedHeight
                    group.center = group.center + removedHeight
                end
            end
        end
        -- Anchor each header independently so adjacent groups close the gap from the hidden rows.
        for _, group in ipairs(groups) do _Position(group, parent, 0) end
        SetCursor("UI_MOVE_CURSOR")
        _Update(nil, 0)
        ghost:Show()
        return true
    end

    function TrackerCategoryDrag.Finish(handle)
        local state = drag
        if not state or state.handle ~= handle then return false end
        local x, y = GetCursorPosition()
        local target = not InCombatLockdown() and state.parent:IsVisible() and _Target(state, x, y)
        local moved = target and TrackerCategoryOrder.Move(state.groups[state.from].key, state.groups[target].key)
        if moved and handle.mode == 1 then
            if handle.isQuestZone then
                TrackerUtils.SetQuestZoneCollapsed(handle.zoneId, true, true)
            else
                Questie.db.char.collapsedZones[handle.zoneId] = true
            end
        end
        local refreshPending = _End(moved)
        return moved or refreshPending or false
    end
end

local function _ToggleQuestDetails(zoneId)
    local minimized = Questie.db.char.minAllQuestsInZone
    if not minimized[zoneId] then
        minimized[zoneId] = {isTrue = true}
        QuestieCombatQueue:Queue(function() QuestieTracker:Update() end)
    end

    C_Timer.After(0.1, function()
        local quests = minimized[zoneId]
        if not quests then return end
        for questId in pairs(quests) do
            if type(questId) == "number" then
                Questie.db.char.collapsedQuests[questId] = quests.isTrue or nil
            end
        end
        if quests.isTrue then
            quests.isTrue = nil
        else
            minimized[zoneId] = nil
        end
        QuestieCombatQueue:Queue(function() QuestieTracker:Update() end)
    end)
end

---@param index number
---@param parent TrackerLineFrame
---@param OnEnter function @Callback function for OnEnter
---@param OnLeave function @Callback function for OnLeave
---@return Button
function ExpandZoneButton.New(index, parent, OnEnter, OnLeave)
    local expandZone = CreateFrame("Button", "linePool.expandZone" .. index, parent)
    expandZone:SetWidth(1)
    expandZone:SetHeight(1)
    expandZone:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)

    function expandZone:SetMode(mode)
        if mode ~= self.mode then
            self.mode = mode
        end
    end

    expandZone:SetMode(1) -- maximized
    expandZone:EnableMouse(true)
    expandZone:RegisterForDrag("LeftButton")
    expandZone:RegisterForClicks("LeftButtonUp", "LeftButtonDown", "RightButtonUp", "RightButtonDown")

    local pressX, pressY

    local function canDragCategory(self)
        return self.sortable and IsShiftKeyDown() and Questie.db.profile.trackerReorderCategoriesOnDrag and not InCombatLockdown()
    end

    local function finishCategoryDrag(self)
        self:SetScript("OnUpdate", nil)
        if not self.draggingCategory then return end
        self.draggingCategory = nil
        if TrackerCategoryDrag.Finish(self) then
            QuestieTracker:Update()
        end
    end

    local function watchCategoryRelease(self)
        if not IsMouseButtonDown("LeftButton") then
            finishCategoryDrag(self)
        end
    end

    local function startCategoryDrag(self)
        if not self.draggingCategory and TrackerCategoryDrag.Start(self) then
            self.draggingCategory = true
            self.ignoreNextMouseUp = true
            self:SetScript("OnUpdate", watchCategoryRelease)
        end
    end

    local function trackCategoryPress(self)
        if not IsMouseButtonDown("LeftButton") then
            self:SetScript("OnUpdate", nil)
        elseif canDragCategory(self) then
            local x, y = GetCursorPosition()
            -- Start on the first real movement while preserving a stationary Shift-click.
            local distance = 2 * self:GetEffectiveScale()
            if (x - pressX) ^ 2 + (y - pressY) ^ 2 >= distance ^ 2 then
                startCategoryDrag(self)
            end
        end
    end

    expandZone:SetScript("OnMouseDown", function(self, button)
        if button ~= "LeftButton" then return end
        self.ignoreNextMouseUp = nil
        if canDragCategory(self) then
            pressX, pressY = GetCursorPosition()
            self:SetScript("OnUpdate", trackCategoryPress)
        end
    end)

    expandZone:SetScript("OnMouseUp", function(self, button)
        if button == "LeftButton" then
            if self.draggingCategory and IsMouseButtonDown("LeftButton") then return end
            finishCategoryDrag(self)
            if self.ignoreNextMouseUp or TrackerBaseFrame.isMoving then
                self.ignoreNextMouseUp = nil
                return
            end

            if IsShiftKeyDown() then
                if self.mode == 1 then
                    _ToggleQuestDetails(self.zoneId)
                end
            else
                if self.mode == 1 then
                    self:SetMode(0)
                    Questie.Debug(Questie.DEBUG_DEVELOP, "[TrackerLine:expandZone] - Minimize")
                else
                    self:SetMode(1)
                    Questie.Debug(Questie.DEBUG_DEVELOP, "[TrackerLine:expandZone] - Maximize")
                end

                local collapsed = self.mode == 0
                if self.isQuestZone then
                    TrackerUtils.SetQuestZoneCollapsed(self.zoneId, collapsed, true)
                else
                    Questie.db.char.collapsedZones[self.zoneId] = collapsed or nil
                end

                QuestieCombatQueue:Queue(function()
                    QuestieTracker:Update()
                end)
                if Questie.IsForever and Questie.db.profile.trackerCombatCategoryToggles and InCombatLockdown() then
                    QuestieTracker.TryRedrawCombatCategories()
                end
            end
        end
    end)

    expandZone:SetScript("OnDragStart", function(self, button)
        if self.draggingCategory or (button == "LeftButton" and canDragCategory(self)) then
            startCategoryDrag(self)
        elseif TrackerBaseFrame.OnDragStart(self, button) then
            self.ignoreNextMouseUp = true
        end
    end)

    expandZone:SetScript("OnDragStop", function(self, button)
        if self.draggingCategory then
            -- Repositioning the source row can end Blizzard's drag before the mouse is released.
            if IsMouseButtonDown("LeftButton") then return end
            finishCategoryDrag(self)
        else
            TrackerBaseFrame.OnDragStop(self, button)
        end
        C_Timer.After(0, function()
            self.ignoreNextMouseUp = nil
        end)
    end)

    expandZone:SetScript("OnEnter", function(self)
        OnEnter(self)
        TrackerFadeTicker.Unfade()
    end)

    expandZone:SetScript("OnLeave", function(self)
        OnLeave(self)
        TrackerFadeTicker.Fade()
    end)

    expandZone:Hide()

    return expandZone
end
