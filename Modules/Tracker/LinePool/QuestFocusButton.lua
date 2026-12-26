local _, addon = ...

---@class QuestFocusButton
local QuestFocusButton = QuestieLoader:CreateModule("QuestFocusButton")

---@type QuestieTracker
local QuestieTracker = QuestieLoader:ImportModule("QuestieTracker")
---@type TrackerUtils
local TrackerUtils = QuestieLoader:ImportModule("TrackerUtils")
---@type TrackerMapEligibility
local TrackerMapEligibility = QuestieLoader:ImportModule("TrackerMapEligibility")
---@type TrackerFadeTicker
local TrackerFadeTicker = QuestieLoader:ImportModule("TrackerFadeTicker")
---@type QuestieQuest
local QuestieQuest = QuestieLoader:ImportModule("QuestieQuest")
---@type QuestieCombatQueue
local QuestieCombatQueue = QuestieLoader:ImportModule("QuestieCombatQueue")
---@type QuestieCompat
local QuestieCompat = QuestieLoader:ImportModule("QuestieCompat")

local ICON_PATH = "Interface\\AddOns\\DevsQuestTracker\\Icons\\"

QuestFocusButton.TEXTURES = {
    incomplete = ICON_PATH .. "poi_incomplete.png",
    incompleteFocused = ICON_PATH .. "poi_incomplete_focused.png",
    complete = ICON_PATH .. "poi_complete.png",
    completeFocused = ICON_PATH .. "poi_complete_focused.png",
}

---The quest this button super tracked itself, so it stays focused while following Blizzard is disabled.
---@type QuestId?
local buttonSuperTrackedQuestId
local buttonFocusedQuestId

---Super tracked by Blizzard, but only counts when following is enabled or this button selected it.
---@param questId QuestId
---@return boolean
local function _IsSuperTracked(questId)
    local superTrackedQuestId = QuestieCompat.GetSuperTrackedQuestID()
    if buttonSuperTrackedQuestId and buttonSuperTrackedQuestId ~= superTrackedQuestId then
        -- Something else replaced the selection of this button.
        buttonSuperTrackedQuestId = nil
    end
    if superTrackedQuestId ~= questId then
        return false
    end
    return Questie.db.profile.trackerFollowSuperTracking or buttonSuperTrackedQuestId == questId
end

---Focused in Questie, or super tracked by Blizzard, which also covers quests missing from the Questie database.
---@param questId QuestId
---@return boolean
local function _IsFocused(questId)
    local char = Questie.db.char
    if char.TrackerFocus and char.trackerLocalSelection == char.TrackerFocus then
        return char.TrackerFocus == questId
    end
    return char.TrackerFocus == questId or _IsSuperTracked(questId)
end

---The button's selected quest belongs in the pinned group while it stays focused.
---@return QuestId?
function QuestFocusButton.GetAutoPinnedQuestId()
    if buttonFocusedQuestId and not _IsFocused(buttonFocusedQuestId) then
        buttonFocusedQuestId = nil
    end
    local profile = Questie.db.profile
    if (Questie.IsForever and profile.trackerAutoPinSelectedQuests)
        or (not Questie.IsForever and profile.trackerAutoPinTrackedQuests) then
        return buttonFocusedQuestId
    end
end

-- Minimap clicks select even when the same quest is already focused.
function QuestFocusButton.SelectQuest(id, expected)
    if not TrackerUtils:FocusQuest(id, expected, true) then return false end
    buttonFocusedQuestId = id
    QuestieQuest.ToggleQuestNotes(false)
    return true
end

local function SelectForeverQuest(self)
    -- SPF follows Blizzard super tracking. Keep icon selection local, even on reload.
    local id, expected = self.questId, self.expectedQuest
    local route = IsShiftKeyDown and IsShiftKeyDown()
    if Questie.db.char.TrackerFocus == id and not route then
        TrackerUtils:UnFocus(true)
        QuestieQuest.ToggleQuestNotes(true)
        buttonFocusedQuestId = nil
    elseif QuestFocusButton.SelectQuest(id, expected) then
        if route then
            QuestieCombatQueue:Queue(function() TrackerUtils.RouteSelectedQuest(id) end)
        end
        if WorldMapFrame and WorldMapFrame:IsShown() then
            TrackerUtils.ShowQuestOnMap(id, expected)
        end
    end
end

local function SelectSuperTrackedQuest(self)
    local wasFocused = _IsFocused(self.questId)
    if Questie.db.char.TrackerFocus == self.questId then
        TrackerUtils:UnFocus()
        QuestieQuest.ToggleQuestNotes(true)
    elseif _IsSuperTracked(self.questId) then
        buttonSuperTrackedQuestId = nil
        if TrackerUtils.questToReveal == self.questId then
            TrackerUtils.questToReveal = nil
        end
        QuestieCompat.ClearSuperTrackedQuest()
    elseif TrackerUtils:FocusQuest(self.questId, self.expectedQuest) then
        QuestieQuest.ToggleQuestNotes(false)
        if WorldMapFrame and WorldMapFrame:IsShown() then
            TrackerUtils.ShowQuestOnMap(self.questId, self.expectedQuest)
        end
    else
        -- Questie can not focus the quest, e.g. it is missing from the database; Blizzard super tracking still can.
        buttonSuperTrackedQuestId = self.questId
        QuestieCompat.SetSuperTrackedQuestID(self.questId)
        if _IsSuperTracked(self.questId) then
            TrackerUtils.questToReveal = self.questId
        end
        if WorldMapFrame and WorldMapFrame:IsShown() then
            -- Without Questie's map data, Blizzard's map of the quest is the best target. There are no Questie icons to flash.
            local uiMapId = QuestieCompat.GetQuestUiMapID(self.questId)
            if uiMapId then
                QuestieCompat.OpenWorldMap(uiMapId)
            end
        end
    end
    if not wasFocused and _IsFocused(self.questId) then
        buttonFocusedQuestId = self.questId
    elseif buttonFocusedQuestId == self.questId then
        buttonFocusedQuestId = nil
    end
end

local function _OnClick(self)
    if Questie.IsForever then
        if IsControlKeyDown and IsControlKeyDown() then
            QuestieTracker.ToggleQuestPin(self.questId)
            return
        end
        SelectForeverQuest(self)
        if addon and addon.RefreshQuestFocus then addon.RefreshQuestFocus() end
    else
        SelectSuperTrackedQuest(self)
    end
    QuestieCombatQueue:Queue(function()
        QuestieTracker:Update()
    end)
    if Questie.IsForever and Questie.db.profile.trackerCombatCategoryToggles and InCombatLockdown() then
        QuestieTracker.TryRedrawCombatCategories(true)
    end
end

local function _OnEnter()
    TrackerFadeTicker.Unfade()
end

local function _OnLeave()
    TrackerFadeTicker.Fade()
end

---@param index number
---@param parent TrackerLineFrame
---@return Button
function QuestFocusButton.New(index, parent)
    local button = CreateFrame("Button", "linePool.questFocus" .. index, parent)
    button:SetSize(15, 15) -- LineBuilder applies the profile scale during layout.
    button:SetFrameLevel(100)
    button:EnableMouse(true)
    button:RegisterForClicks("LeftButtonUp")

    local turnIn
    ---@param quest TrackerQuest
    ---@param isComplete boolean
    function button:SetQuest(quest, isComplete)
        self.questId = quest.Id
        self.expectedQuest = quest.enrichment

        local guide = not Questie.db.char.TrackerFocus and TrackerUtils.polestarQuestID
        local isFocused = guide and guide == quest.Id or (not guide and _IsFocused(quest.Id))
        local canFocus = QuestieCompat.IsSuperTrackingSupported() or TrackerMapEligibility.GetCapabilities(quest).canFocusQuest
        -- A focused quest keeps its button even when it lost eligibility, so it can still be unfocused.
        if (not Questie.db.profile.trackerShowQuestFocusButtons) or (not (canFocus or isFocused)) then
            self:Hide()
            return
        end

        local texture
        if isComplete then
            texture = isFocused and QuestFocusButton.TEXTURES.completeFocused or QuestFocusButton.TEXTURES.complete
        else
            texture = isFocused and QuestFocusButton.TEXTURES.incompleteFocused or QuestFocusButton.TEXTURES.incomplete
        end
        self:SetNormalTexture(texture)
        -- The icon itself added on top brightens it while hovered
        self:SetHighlightTexture(texture, "ADD")
        local style = addon and addon.QuestPinStyle
        if isComplete and style then
            local badge = isFocused and style.focused or style.badge
            addon.MapStitch.Look(self:GetNormalTexture(), badge)
            addon.MapStitch.Look(self:GetHighlightTexture(), badge)
            if not turnIn then
                turnIn = self:CreateTexture(nil, "OVERLAY")
                turnIn:SetPoint("CENTER", self)
                addon.MapStitch.Look(turnIn, style.complete)
            end
            local size = self:GetWidth() * style.complete.size / style.badge.size
            turnIn:SetSize(size, size)
            turnIn:Show()
        elseif turnIn then
            turnIn:Hide()
            self:GetNormalTexture():SetTexCoord(0, 1, 0, 1)
            self:GetHighlightTexture():SetTexCoord(0, 1, 0, 1)
        end
        self:Show()
    end

    button:SetScript("OnClick", _OnClick)
    button:SetScript("OnEnter", _OnEnter)
    button:SetScript("OnLeave", _OnLeave)

    if Questie.db.profile.trackerFadeQuestFocusButtons then
        button:SetAlpha(0)
    end

    button:Hide()

    return button
end
