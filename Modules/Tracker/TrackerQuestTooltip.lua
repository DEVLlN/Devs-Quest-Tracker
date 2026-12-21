---@class TrackerQuestTooltip
local TrackerQuestTooltip = QuestieLoader:CreateModule("TrackerQuestTooltip")

---@type TrackerData
local TrackerData = QuestieLoader:ImportModule("TrackerData")
---@type QuestieTooltips
local QuestieTooltips = QuestieLoader:ImportModule("QuestieTooltips")
---@type TrackerLinePool
local TrackerLinePool = QuestieLoader:ImportModule("TrackerLinePool")
---@type TrackerCategoryDrag
local TrackerCategoryDrag = QuestieLoader:ImportModule("TrackerCategoryDrag")
---@type TrackerUtils
local TrackerUtils = QuestieLoader:ImportModule("TrackerUtils")
---@type TrackerRecipes
local TrackerRecipes = QuestieLoader:ImportModule("TrackerRecipes")
---@type l10n
local l10n = QuestieLoader:ImportModule("l10n")

local REFRESH_INTERVAL = 0.5

---@type GameTooltip?
local tooltip
---@type TrackerLineFrame?
local hoveredLine
local refreshTicker
local clickHint

---@param line TrackerLineFrame
---@return QuestId?
local function _GetQuestId(line)
    if not line:IsVisible() or (line.mode ~= "quest" and line.mode ~= "objective") then
        return nil
    end
    local quest = line.Quest
    -- Achievement objectives also use SetQuest and can have the same ID as a quest.
    if quest and TrackerData.GetQuest(quest.Id) == quest then
        return quest.Id
    end
end

---@param line TrackerLineFrame? Only dismiss this line's tooltip when given.
function TrackerQuestTooltip.Hide(line)
    if line and hoveredLine ~= line then
        return
    end
    hoveredLine = nil
    clickHint = nil
    if refreshTicker then
        refreshTicker:Cancel()
        refreshTicker = nil
    end
    if tooltip then
        tooltip:Hide()
    end
end

---@param line TrackerLineFrame
---@return TrackerLineFrame
local function _GetTitleLine(line)
    if line.mode == "quest" then
        return line
    end
    for i = 1, TrackerLinePool.GetHighestIndex() do
        local candidate = TrackerLinePool.GetLine(i)
        if candidate and candidate.mode == "quest" and candidate.Quest == line.Quest and candidate:IsVisible() then
            return candidate
        end
    end
    return line
end

local SHORTCUT_MODIFIERS = {shift = "Shift", ctrl = "Control", alt = "Alt"}

---@param bind string e.g. "shiftleft"
---@return string shortcut e.g. "Shift + Left Click"
local function _GetShortcutText(bind)
    local modifier, button = bind:match("^(%a-)(left)$")
    if (not modifier) then
        modifier, button = bind:match("^(%a-)(right)$")
    end
    local click = l10n(button == "left" and "Left Click" or "Right Click")
    if SHORTCUT_MODIFIERS[modifier] then
        return l10n(SHORTCUT_MODIFIERS[modifier]) .. " + " .. click
    end
    return click
end

---@param questId QuestId
---@return boolean
local function _CanShare(questId)
    local bind = Questie.db.profile.trackerbindShareQuest
    return bind ~= nil and bind ~= "disabled" and TrackerUtils.CanShareQuest(questId)
end

local function _HasPartyProgress()
    return C_TooltipInfo and type(C_TooltipInfo.GetQuestPartyProgress) == "function"
        and ((not tooltip) or type(tooltip.SetQuestPartyProgress) == "function")
end

---@param canShare boolean
local function _CanShow(canShare)
    return IsInGroup() and Questie.db.profile.enableTooltips and Questie.db.profile.trackerEnabled
        and (_HasPartyProgress() or canShare)
end

local function _Refresh()
    local line = hoveredLine
    local questId = line and _GetQuestId(line)
    if not line or not line:IsVisible() or not line:IsMouseOver() then
        TrackerQuestTooltip.Hide()
        return
    end
    -- Checking the quest on Classic selects it in the quest log, so do it once per refresh
    local canShare = questId and _CanShare(questId)
    local party = questId and _CanShow(canShare)
    if not (party or clickHint) then
        TrackerQuestTooltip.Hide()
        return
    end

    local titleLine = _GetTitleLine(line)
    tooltip:SetOwner(titleLine, "ANCHOR_NONE")
    tooltip:SetPoint("BOTTOMLEFT", titleLine, "TOPLEFT")
    if party and _HasPartyProgress() then
        -- Keep native rendering in its secure accessor path.
        if not tooltip:SetQuestPartyProgress(questId, false, false) then
            if not clickHint then
                tooltip:Hide()
                return
            end
            tooltip:SetText(line.Objective.Description or titleLine.Quest.Name)
        end
    elseif party then
        tooltip:SetText(TrackerData.GetColoredQuestName(TrackerData.GetQuest(questId), Questie.db.profile.enableTooltipsQuestLevel, true))
    else
        tooltip:SetText(line.RecipeReagent and line.RecipeReagent.Name or line.Objective.Description or titleLine.Quest.Name)
    end
    if clickHint then
        tooltip:AddLine(Questie:Colorize(l10n("Left Click") .. l10n(": ") .. clickHint, "gray"))
        tooltip:Show()
    end

    if canShare then
        local hint = l10n("(") .. _GetShortcutText(Questie.db.profile.trackerbindShareQuest) .. l10n(": ") .. l10n("Share Quest") .. l10n(")")
        tooltip:AddLine(Questie:Colorize(hint, "gray"))
        tooltip:Show()
    end
end

---@param line TrackerLineFrame
function TrackerQuestTooltip.Show(line)
    if TrackerCategoryDrag.IsActive and TrackerCategoryDrag.IsActive() then return end
    TrackerQuestTooltip.Hide()
    local questId = _GetQuestId(line)
    if not line:IsVisible() or not Questie.db.profile.enableTooltips or not Questie.db.profile.trackerEnabled then return end
    local canShare = questId and _CanShare(questId)
    if Questie.IsForever and not line.onNextSources then
        if line.RecipeReagent then
            clickHint = TrackerRecipes.GetReagentClickHint(line.RecipeReagent)
        elseif questId and line.Objective then
            clickHint = TrackerRecipes.GetQuestItemClickHint(line.Objective)
        end
    end
    if not (clickHint or (questId and _CanShow(canShare))) then return end

    if not tooltip then
        tooltip = CreateFrame("GameTooltip", "QuestieTrackerQuestTooltip", UIParent, "GameTooltipTemplate")
        tooltip:Hide()
        QuestieTooltips.RegisterNativeQuestTooltip(tooltip)
    end
    -- Only the created tooltip tells if its template has the party progress accessor
    local party = questId and _CanShow(canShare)
    if not (party or clickHint) then return end

    hoveredLine = line
    _Refresh()
    if party and hoveredLine then
        refreshTicker = C_Timer.NewTicker(REFRESH_INTERVAL, _Refresh)
    end
end
