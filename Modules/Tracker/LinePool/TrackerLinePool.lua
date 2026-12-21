---@class TrackerLinePool
local TrackerLinePool = QuestieLoader:CreateModule("TrackerLinePool")
---@type TrackerCategoryDrag
local TrackerCategoryDrag = QuestieLoader:ImportModule("TrackerCategoryDrag")
-------------------------
--Import QuestieTracker modules.
-------------------------
---@type TrackerBaseFrame
local TrackerBaseFrame = QuestieLoader:ImportModule("TrackerBaseFrame")
---@type TrackerItemButton
local TrackerItemButton = QuestieLoader:ImportModule("TrackerItemButton")
---@type TrackerLine
local TrackerLine = QuestieLoader:ImportModule("TrackerLine")
---@type TrackerLayout
local TrackerLayout = QuestieLoader:ImportModule("TrackerLayout")
---@type QuestieLib
local QuestieLib = QuestieLoader:ImportModule("QuestieLib")
---@type TrackerData
local TrackerData = QuestieLoader:ImportModule("TrackerData")
---@type TrackerQuestTooltip
local TrackerQuestTooltip = QuestieLoader:ImportModule("TrackerQuestTooltip")
local coYield = coroutine.yield

local TICKS_PER_YIELD = 50

if Questie.IsHardcore then
    TICKS_PER_YIELD = 25
end

local linePoolSize = 250
local lineIndex = 0
local buttonIndex = 0
---@type table<number, TrackerLineFrame>
local linePool = {}
local buttonPool = {}
local objectiveButtons = {}
local detachedButtonRoot, trackerScrollFrame
local detachedLayoutDirty = false
local function _IsLivingEnemy(unit, name)
    local unitName = UnitName(unit)
    return (not issecretvalue or not issecretvalue(unitName)) and unitName == name
        and not UnitIsPlayer(unit) and UnitCanAttack("player", unit) and not UnitIsDeadOrGhost(unit)
end

local function _FindLivingNameplate(name)
    if not C_NamePlate or not C_NamePlate.GetNamePlates then
        return
    end
    local playerX, playerY, playerZ, playerMap = UnitPosition("player")
    local closest, closestDistance
    for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
        local unit = plate.namePlateUnitToken
        if type(unit) == "string" and unit:match("^nameplate%d+$") and _IsLivingEnemy(unit, name) then
            local x, y, z, map = UnitPosition(unit)
            local distance = playerX and x and playerMap == map
                and ((x - playerX)^2 + (y - playerY)^2 + (z - playerZ)^2) or math.huge
            if not closest or distance < closestDistance then
                closest, closestDistance = unit, distance
            end
        end
    end
    return closest
end

local function _GetTargetMacro(name)
    local macro = "/stopmacro [mod]\n/cleartarget\n"
    -- Some Forever maps restrict nameplate identities. Exact-name targeting still works there.
    local ok, unit = pcall(_FindLivingNameplate, name)
    if ok and unit then
        macro = macro .. "/target [@" .. unit .. ",exists,harm,nodead] " .. unit .. "\n"
    end

    -- Finish targeting before entering the ping command. Forever's native
    -- /targetexact selects a hard target, and the explicit stop guards /ping.
    return macro .. "/targetexact [noexists] " .. name .. "\n/cleartarget [dead][exists,noharm]\n"
        .. "/stopmacro [noexists]\n/ping [@target,exists,harm,nodead] 1"
end

local function _NewObjectiveButton(line)
    local button = CreateFrame("Button", nil, detachedButtonRoot, "SecureActionButtonTemplate")
    button:Hide()
    button:SetAttribute("type1", "macro")
    button:SetAttribute("useOnKeyDown", false)
    button:RegisterForClicks("LeftButtonDown", "LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetFrameStrata(line:GetFrameStrata())
    button:SetFrameLevel(line:GetFrameLevel() + 1)
    button.detachedLine, button.detachedRegion, button.detachedOffset = line, line.label, 0

    for _, script in ipairs({"OnEnter", "OnLeave", "OnDragStart", "OnDragStop"}) do
        button:SetScript(script, function(_, ...)
            line:GetScript(script)(line, ...)
        end)
    end
    button:SetScript("PreClick", function(self, mouseButton, down)
        if mouseButton == "LeftButton" and not down and not InCombatLockdown() then
            local macro = not IsModifierKeyDown() and line.mode == "objective" and line.targetName
                and _GetTargetMacro(line.targetName)
            self:SetAttribute("macrotext1", macro and #macro <= 255 and macro or nil)
        end
    end)
    button:HookScript("OnClick", function(_, mouseButton, down)
        if not down and (mouseButton == "RightButton" or IsModifierKeyDown()) then
            line:GetScript("OnClick")(line, mouseButton)
        end
    end)
    return button
end

local function _SyncObjectiveButtons()
    local lastLine = math.min(lineIndex, #linePool)
    for i, button in pairs(objectiveButtons) do
        if i > lastLine then
            button:Hide()
        end
    end
    for i = 1, lastLine do
        local line = linePool[i]
        local button = objectiveButtons[i]
        if not detachedLayoutDirty and line.mode == "objective" and line.targetName and line:IsVisible() then
            if not button then
                button = _NewObjectiveButton(line)
                objectiveButtons[i] = button
            end
            local width, height = line.label:GetSize()
            if button:GetWidth() ~= width or button:GetHeight() ~= height then
                button:SetSize(width, height)
            end
            TrackerItemButton.SyncDetachedPosition(button, trackerScrollFrame, false)
        elseif button then
            button:Hide()
        end
    end
end

---@type table<QuestId, table<TrackerLineFrame>>
local linesByQuest = {}
local linkedId, linkedLine
-- Use a dedicated background. Map hover never modifies tracker fading or focus.
function TrackerLinePool.HighlightFromMap(id)
    if linkedId == id then return end
    if linkedLine then linkedLine.mapLight:Hide() end
    linkedLine, linkedId = nil, id
    if not id or not linesByQuest[id] then return end
    for _, line in ipairs(linesByQuest[id]) do
        if line.Quest and line.Quest.Id == id and not line.Objective and line:IsVisible() then
            if not line.mapLight then
                line.mapLight = line:CreateTexture(nil, "BACKGROUND")
                line.mapLight:SetAllPoints()
                line.mapLight:SetColorTexture(0.68, 0.37, 0.03, 0.45)
            end
            linkedLine = line
            line.mapLight:Show()
            return
        end
    end
end

---@type table<number, table<TrackerLineFrame>>
local linesByScenarioIndex = {}

local _EnsureDetachedButtonRoot

---@param questFrame Frame
function TrackerLinePool.Initialize(questFrame)
    local trackerQuestFrame = questFrame
    trackerScrollFrame = questFrame.ScrollFrame

    -- create linePool for quests/achievements
    local previousLine
    local yieldCount = 0
    for i = 1, linePoolSize do
        local line = TrackerLine.New(i, trackerQuestFrame.ScrollChildFrame, previousLine, TrackerLinePool.OnHighlightEnter, TrackerLinePool.OnHighlightLeave, TrackerLinePool.AddQuestLine, TrackerLinePool.AddScenarioLine)
        linePool[i] = line
        previousLine = line

        yieldCount = yieldCount + 1
        if yieldCount >= TICKS_PER_YIELD then
            yieldCount = 0
            coYield()
        end
    end

    -- create buttonPool for quest items
    for i = 1, C_QuestLog.GetMaxNumQuestsCanAccept() do
        local btn = TrackerItemButton.New("Questie_ItemButton" .. i, TrackerLinePool.OnHighlightEnter, TrackerLinePool.OnHighlightLeave)

        buttonPool[i] = btn
        buttonPool[i]:Hide()
    end
    if Questie.IsForever then
        _EnsureDetachedButtonRoot()
    end
end

-- The secure buttons follow their rows in screen coordinates. Parenting or
-- anchoring them to the tracker would protect the whole layout during combat.
local function _SyncDetachedButtons()
    if InCombatLockdown() then
        return
    end

    for i = 1, math.min(buttonIndex, #buttonPool) do
        local button = buttonPool[i]
        if button.detachedLine then
            TrackerItemButton.SyncDetachedPosition(button, trackerScrollFrame, detachedLayoutDirty)
        end
    end
    if Questie.IsForever then
        _SyncObjectiveButtons()
    end
end

_EnsureDetachedButtonRoot = function()
    if not detachedButtonRoot then
        detachedButtonRoot = CreateFrame("Frame", nil, UIParent, "SecureHandlerStateTemplate")
        detachedButtonRoot:SetScript("OnShow", _SyncDetachedButtons)
        detachedButtonRoot:SetScript("OnUpdate", _SyncDetachedButtons)
        _G.RegisterStateDriver(detachedButtonRoot, "visibility", "[combat] hide; show")
    end
end

function TrackerLinePool.PlaceDetachedItemButton(button, line, xOffset)
    _EnsureDetachedButtonRoot()
    if button:GetParent() ~= detachedButtonRoot then
        button:ClearAllPoints()
        button:SetParent(detachedButtonRoot)
    end
    button:SetFrameStrata(line:GetFrameStrata())
    button:SetFrameLevel(line:GetFrameLevel() + 1)
    button.detachedLine, button.detachedOffset = line, xOffset
    TrackerItemButton.SyncDetachedPosition(button, trackerScrollFrame, detachedLayoutDirty)
end

function TrackerLinePool.AddCombatItemIcon(line, index, texture, size, xOffset)
    local icons = line.combatItemIcons or {}
    line.combatItemIcons = icons
    local icon = icons[index]
    if not icon then
        icon = line:CreateTexture(nil, "ARTWORK")
        icon:SetAlpha(0.35)
        icons[index] = icon
    end
    icon:SetTexture(texture)
    icon:SetSize(size, size)
    icon:ClearAllPoints()
    icon:SetPoint("TOPRIGHT", line, "TOPRIGHT", xOffset, 1)
    icon:SetShown(InCombatLockdown())
end

function TrackerLinePool.SetCombatItemIconsShown(shown)
    for i = 1, TrackerLinePool.GetHighestIndex() do
        local icons = linePool[i].combatItemIcons
        if icons then
            for _, icon in ipairs(icons) do
                icon:SetShown(shown and icon:GetTexture() ~= nil)
            end
        end
    end
end

---A pooled item button can protect its parent and anchor chain even while hidden.
function TrackerLinePool.CanRedrawInCombat()
    for _, button in pairs(buttonPool) do
        local parent = button:GetParent()
        if not (detachedButtonRoot and parent == detachedButtonRoot)
            and (button:IsShown() or parent ~= UIParent or button:GetNumPoints() > 0) then
            return false
        end
    end
    for _, line in pairs(linePool) do
        if line:IsProtected() then
            return false
        end
    end
    return true
end

function TrackerLinePool.ResetLinesForChange(combatCategoryRedraw)
    if TrackerBaseFrame.isSizing == true or TrackerBaseFrame.isMoving == true then
        Questie.Debug(Questie.DEBUG_SPAM, "[TrackerLinePool:ResetLinesForChange]")
    else
        Questie.Debug(Questie.DEBUG_INFO, "[TrackerLinePool:ResetLinesForChange]")
    end

    if (InCombatLockdown() and not combatCategoryRedraw) or not Questie.db.profile.trackerEnabled then
        return
    end

    -- Restore the original anchors before the pool reuses these rows.
    if TrackerCategoryDrag.Cancel then TrackerCategoryDrag.Cancel() end
    TrackerQuestTooltip.Hide()
    if combatCategoryRedraw then
        detachedLayoutDirty = true
    end
    TrackerLinePool.HighlightFromMap(nil)
    TrackerLinePool.hoverLine = nil
    linesByQuest = {} -- Reset to keep correct questId <-> line mapping

    for _, line in pairs(linePool) do
        if line.combatItemIcons then
            for _, icon in ipairs(line.combatItemIcons) do
                icon:SetTexture(nil)
                icon:Hide()
            end
        end
        line.mode = nil
        line.targetName = nil
        line.onNextSources = nil
        line.Recipe = nil
        line.trackTimedQuest = nil
        line.label.activeTimer = nil
        line.endsQuestEntry = nil
        line.questItemInset = 0
        if line.expandQuest then
            line.expandQuest.mode = nil
            line.expandQuest.questId = nil
            line.expandQuest.onToggleSources = nil
        end
        if line.expandZone then
            line.expandZone.mode = nil
            line.expandZone.zoneId = nil
        end
        if line.criteriaMark then
            line.criteriaMark.mode = nil
            line.criteriaMark:SetCriteria(false)
            line.criteriaMark:Hide()
        end
        if line.playButton then
            line.playButton.mode = nil
            line.playButton:Hide()
        end
        if line.questFocus then
            line.questFocus:Hide()
        end
    end

    lineIndex = 0
end

function TrackerLinePool.ResetButtonsForChange()
    if TrackerBaseFrame.isSizing == true or TrackerBaseFrame.isMoving == true then
        Questie.Debug(Questie.DEBUG_SPAM, "[TrackerLinePool:ResetButtonsForChange]")
    else
        Questie.Debug(Questie.DEBUG_INFO, "[TrackerLinePool:ResetButtonsForChange]")
    end

    if InCombatLockdown() or not Questie.db.profile.trackerEnabled then
        return
    end

    buttonIndex = 0
    for _, button in ipairs(buttonPool) do
        if button.detachedLine then
            button:Hide()
            TrackerItemButton.ClearDetachedPosition(button)
        end
    end
    detachedLayoutDirty = false
end

---@param callback function
function TrackerLinePool.UpdateObjectiveLines(callback)
    for _, line in pairs(linePool) do
        if line.mode == "objective" then
            callback(line)
        end
    end
end

-- Not named UpdateQuestTitleLines: Spoken_Quests looks up that name to inject its own play buttons into the tracker.
---@param callback function
function TrackerLinePool.ForEachQuestTitleLine(callback)
    for _, line in pairs(linePool) do
        if line.mode == "quest" then
            callback(line)
        end
    end
end

function TrackerLinePool.UpdateWrappedLineWidths(trackerLineWidth)
    local margins = TrackerLayout.GetMargins()
    local objectiveMarginLeft = margins.objective

    -- Updates all the line.label widths in the linePool for wrapped text only
    for _, line in pairs(linePool) do
        if Questie.db.profile.TrackerWidth == 0 then
            if line.mode == "objective" then
                if line.label:GetNumLines() > 1 and line:GetHeight() > Questie.db.profile.trackerFontSizeObjective then
                    line.label:SetText(line.label:GetText())

                    local textWidth = trackerLineWidth - objectiveMarginLeft - (line.questItemInset or 0)
                    line.label:SetWidth(math.max(1, textWidth))
                    line:SetWidth(line.label:GetWidth() + objectiveMarginLeft)

                    line:SetHeight(line.label:GetStringHeight() + 2 + Questie.db.profile.trackerQuestPadding)
                    line.label:SetHeight(line:GetHeight() - 2 - Questie.db.profile.trackerQuestPadding)
                end
            end
        end
    end
end

---@return TrackerLineFrame|nil
function TrackerLinePool.GetNextLine()
    lineIndex = lineIndex + 1
    if not linePool[lineIndex] then
        return nil -- past the line limit
    end

    return linePool[lineIndex]
end

---@return table|nil buttonIndex buttonPool[buttonIndex]
function TrackerLinePool.GetNextItemButton()
    buttonIndex = buttonIndex + 1
    if not buttonPool[buttonIndex] then
        return nil -- past the line limit
    end

    return buttonPool[buttonIndex]
end

---@param index number
---@return TrackerLineFrame
function TrackerLinePool.GetLine(index)
    return linePool[index]
end

---@return TrackerLineFrame
function TrackerLinePool.GetCurrentLine()
    return linePool[lineIndex]
end

---@return table buttonIndex buttonPool[buttonIndex]
function TrackerLinePool.GetCurrentButton()
    return buttonPool[buttonIndex]
end

---@return TrackerLineFrame
function TrackerLinePool.GetFirstLine()
    return linePool[1]
end

---@return TrackerLineFrame
function TrackerLinePool.GetLastLine()
    return linePool[linePoolSize]
end

function TrackerLinePool.HideUnusedLines()
    if TrackerBaseFrame.isSizing == true or TrackerBaseFrame.isMoving == true then
        Questie.Debug(Questie.DEBUG_SPAM, "[TrackerLinePool:HideUnusedLines]")
    else
        Questie.Debug(Questie.DEBUG_INFO, "[TrackerLinePool:HideUnusedLines]")
    end
    local startUnusedLines = 0

    if Questie.db.char.isTrackerExpanded then
        startUnusedLines = lineIndex + 1
    end

    for i = startUnusedLines, linePoolSize do
        local line = linePool[i]
        if line then -- Safe Guard to really concurrent triggers
            line:Hide()
            line.mode = nil
            line.ZoneId = nil
            line.Quest = nil
            line.Recipe = nil
            line.Objective = nil
            line.onNextSources = nil
            line.Button = nil
            line.questItemInset = 0
            line.trackTimedQuest = nil
            line.label.activeTimer = nil
            line.expandQuest.mode = nil
            line.expandQuest.questId = nil
            line.expandQuest.onToggleSources = nil
            line.expandZone.mode = nil
            line.expandZone.zoneId = nil
            line.criteriaMark.mode = nil
            line.playButton.mode = nil
        end
    end
end

function TrackerLinePool.HideUnusedButtons()
    if TrackerBaseFrame.isSizing == true or TrackerBaseFrame.isMoving == true then
        Questie.Debug(Questie.DEBUG_SPAM, "[TrackerLinePool:HideUnusedButtons]")
    else
        Questie.Debug(Questie.DEBUG_INFO, "[TrackerLinePool:HideUnusedButtons]")
    end
    local startUnusedButtons = 0

    if Questie.db.char.isTrackerExpanded then
        startUnusedButtons = buttonIndex + 1
    end

    for i = math.max(startUnusedButtons, 1), #buttonPool do
        local button = buttonPool[i]
        if button then
            button:FakeHide()
            button.itemId = nil
            button.lineID = nil
            button.fontSize = nil
            if button.detachedLine then
                TrackerItemButton.ClearDetachedPosition(button)
            end
            button:ClearAllPoints()
            button:SetParent(UIParent)
            button:Hide()
        end
    end
end

---@return number lineIndex
function TrackerLinePool.GetHighestIndex()
    return lineIndex > linePoolSize and linePoolSize or lineIndex
end

---@param alpha number
function TrackerLinePool.SetAllExpandQuestAlpha(alpha)
    local highestIndex = TrackerLinePool.GetHighestIndex()
    for i = 1, highestIndex do
        linePool[i].expandQuest:SetAlpha(alpha)
    end
end

---@param alpha number
function TrackerLinePool.SetAllQuestFocusAlpha(alpha)
    local highestIndex = TrackerLinePool.GetHighestIndex()
    for i = 1, highestIndex do
        linePool[i].questFocus:SetAlpha(alpha)
    end
end

---@param alpha number
function TrackerLinePool.SetAllItemButtonAlpha(alpha)
    local inCombat = InCombatLockdown()
    for i = 1, buttonIndex do
        local button = buttonPool[i]
        if (not button) then
            -- This should not happen as we keep track of the buttonIndex
            break
        end

        if not (inCombat and button.detachedLine) then
            button:SetAlpha(alpha)
        end
    end
end

TrackerLinePool.OnHighlightEnter = function(self)
    if Questie.IsForever and not (TrackerCategoryDrag.IsActive and TrackerCategoryDrag.IsActive()) then
        TrackerLinePool.hoverLine = self.Quest and self or nil
    end
    if (TrackerCategoryDrag.IsActive and TrackerCategoryDrag.IsActive()) or Questie.db.profile.trackerDisableHoverFade then
        return
    end

    local highestIndex = TrackerLinePool.GetHighestIndex()
    for i = 1, highestIndex do
        local line = linePool[i]
        line:SetAlpha(0.5)

        if (line.Quest ~= nil and line.Quest == self.Quest) or (line.Recipe ~= nil and line.Recipe == self.Recipe)
            or (line.expandZone ~= nil and self:GetParent().expandZone ~= nil and line.expandZone.zoneId == self:GetParent().expandZone.zoneId) then
            line:SetAlpha(1)
        end
    end
end

TrackerLinePool.OnHighlightLeave = function()
    TrackerLinePool.hoverLine = nil
    if TrackerCategoryDrag.IsActive and TrackerCategoryDrag.IsActive() then return end
    local highestIndex = TrackerLinePool.GetHighestIndex()
    for i = 1, highestIndex do
        linePool[i]:SetAlpha(1)
    end
end

---The buttons in front of a title can reach beyond the line frame.
---@param line TrackerLineFrame
---@return boolean
local function _IsButtonHovered(line)
    for _, button in ipairs({line.questFocus, line.playButton, line.expandQuest}) do
        if button:IsVisible() and button:IsMouseOver() then
            return true
        end
    end
    -- Quest item buttons are taller than a line, so they reach into the next line
    for i = 1, math.min(buttonIndex, #buttonPool) do
        local button = buttonPool[i]
        if button and (button.detachedLine or button:GetParent()) == line and button:IsVisible() and button:IsMouseOver() then
            return true
        end
    end
    return false
end

---Lines are reused for other quests on a redraw, so the highlight must follow the line now under the mouse.
function TrackerLinePool.RefreshHighlight()
    if TrackerCategoryDrag.IsActive and TrackerCategoryDrag.IsActive() then return end
    TrackerLinePool.OnHighlightLeave()
    TrackerQuestTooltip.Hide()

    local highestIndex = TrackerLinePool.GetHighestIndex()
    for i = 1, highestIndex do
        local line = linePool[i]
        if line:IsVisible() and (line:IsMouseOver() or _IsButtonHovered(line)) then
            -- A zone header highlights its zone, like hovering its expand zone button does.
            -- The header line is taller than the button, so the bottom strip only hits the line.
            local expandZone = line.expandZone
            if expandZone and expandZone:IsVisible() then
                TrackerLinePool.OnHighlightEnter(expandZone)
            else
                TrackerLinePool.OnHighlightEnter(line)
            end
            if not _IsButtonHovered(line) then
                TrackerQuestTooltip.Show(line)
            end
            return
        end
    end
end

---@param questId QuestId
---@param line TrackerLineFrame
function TrackerLinePool.AddQuestLine(questId, line)
    if (not linesByQuest[questId]) then
        linesByQuest[questId] = {}
    end

    if (not tContains(linesByQuest[questId], line)) then
        table.insert(linesByQuest[questId], line)
    end
end

---@param questId QuestId
---@param quest TrackerQuest
function TrackerLinePool.UpdateQuestLines(questId, quest)
    if not linesByQuest[questId] then
        return
    end

    for _, line in pairs(linesByQuest[questId]) do
        if line.Objective then
            -- A changed objective list can leave an old row until the next out-of-combat layout.
            local objective = quest.Objectives[line.Objective.Index]
            if objective then
                line.Objective = objective
                local enemyNames = objective.enemyNames
                line.targetName = enemyNames and #enemyNames == 1 and enemyNames[1] or nil
                line.label:SetText(TrackerData.GetObjectiveText(objective))
            else
                line.targetName = nil
                line.label:SetText("")
            end
        end
    end
end

---@param criteriaIndex number
---@param line TrackerLineFrame
function TrackerLinePool.AddScenarioLine(criteriaIndex, line)
    if (not linesByScenarioIndex[criteriaIndex]) then
        linesByScenarioIndex[criteriaIndex] = {}
    end

    if (not tContains(linesByScenarioIndex[criteriaIndex], line)) then
        linesByScenarioIndex[criteriaIndex] = line
    end
end

---@param criteriaIndex number
function TrackerLinePool.UpdateScenarioLines(criteriaIndex)
    if not linesByScenarioIndex[criteriaIndex] then
        return
    end

    local line = linesByScenarioIndex[criteriaIndex]
    if line.Objective then
        ---@type QuestObjective
        local objective = line.Objective
        local criteriaInfo = C_ScenarioInfo.GetCriteriaInfo(objective.Index)
        if (not criteriaInfo) then
            return
        end

        local lineEnding = tostring(criteriaInfo.quantity) .. "/" .. tostring(criteriaInfo.totalQuantity)
        line.label:SetText(QuestieLib:GetRGBForObjective(objective) .. objective.Description .. ": " .. lineEnding)
    end
end
