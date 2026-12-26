---@class QuestLogCategoryView
local QuestLogCategoryView = QuestieLoader:CreateModule("QuestLogCategoryView")
---@type TrackerCategoryOrder
local TrackerCategoryOrder = QuestieLoader:ImportModule("TrackerCategoryOrder")
---@type TrackerData
local TrackerData = QuestieLoader:ImportModule("TrackerData")
---@type TrackerUtils
local TrackerUtils = QuestieLoader:ImportModule("TrackerUtils")
---@type QuestSection
local QuestSection = QuestieLoader:ImportModule("QuestSection")
---@type QuestieTracker
local QuestieTracker = QuestieLoader:ImportModule("QuestieTracker")

local scroll, contents
local headers, folded, categoryByQuest = {}, {}, {}
local refreshing, refreshQueued

local function _IsSpecialNativeCategory(info)
    local classification = info and info.questClassification
    return classification == Enum.QuestClassification.Campaign or classification == Enum.QuestClassification.Calling
end

local function _ToggleTracking(category, track)
    -- A watch change can rebuild the list. Snapshot the IDs before changing any watches.
    local questIds = {}
    for _, row in ipairs(category.rows) do
        questIds[#questIds + 1] = row.questID
    end
    for _, questId in ipairs(questIds) do
        local watched = QuestUtils_IsQuestWatched(questId) and true or false
        if watched ~= track then
            QuestMapQuestOptions_TrackQuest(questId)
        end
    end
end

local function _GetHeader(index)
    local header = headers[index]
    if not header then
        header = CreateFrame("Button", nil, contents, "QuestLogHeaderTemplate")
        local divider = header:CreateTexture(nil, "ARTWORK")
        divider:SetPoint("BOTTOMLEFT", 5, 0)
        divider:SetPoint("BOTTOMRIGHT", -5, 0)
        divider:SetHeight(1)
        divider:SetColorTexture(0.75, 0.54, 0.27, 0.55)
        headers[index] = header
        header:SetClickHandler(function(self, button)
            local category = self.questieCategory
            PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
            if button == "RightButton" then
                MenuUtil.CreateContextMenu(self, function(_, menu)
                    menu:SetTag("MENU_QUEST_MAP_FRAME")
                    menu:CreateButton(QUEST_LOG_TRACK_ALL, function() _ToggleTracking(category, true) end)
                    if QuestUtil.CanRemoveQuestWatch() then
                        menu:CreateButton(QUEST_LOG_UNTRACK_ALL, function() _ToggleTracking(category, false) end)
                    end
                end)
            elseif button == "LeftButton" and scroll.SearchBox:GetText() == "" then
                folded[category.key] = not folded[category.key] or nil
                QuestLogQuests_Update()
            end
        end)
    end
    return header
end

---Use the tracker sorter with the native log's visible quest rows, including untracked quests.
function QuestLogCategoryView.GroupRows(rows, ids, details, pinned, completed, dungeonNames)
    local categories, seen = {}, {}
    local function add(questId, special)
        local row = rows[questId]
        if not row or seen[questId] then return end
        seen[questId] = true
        local detail = details[questId]
        local key = special or (detail and detail.zoneName) or (row.info.header and row.info.header.title) or row.info.title
        local category = categories[key]
        if not category then
            category = {key = key, rows = {}, dungeon = dungeonNames[key]}
            categories[key] = category
        end
        category.rows[#category.rows + 1] = row
    end
    for _, id in ipairs(pinned) do add(id, TrackerCategoryOrder.Pinned) end
    for _, id in ipairs(completed) do add(id, TrackerCategoryOrder.Completed) end
    for _, id in ipairs(ids) do add(id) end
    local remaining = {}
    for id, row in pairs(rows) do
        if not seen[id] then remaining[#remaining + 1] = row end
    end
    table.sort(remaining, function(a, b) return a.layoutIndex < b.layoutIndex end)
    for _, row in ipairs(remaining) do add(row.questID) end
    return categories
end

local function _StyleRow(row, selected, complete)
    if not row.betaHoverHook and row.HookScript then
        row.betaHoverHook = true
        row:HookScript("OnEnter", function(self) TrackerUtils.mapHover = self.questID end)
        local function clear(self)
            if TrackerUtils.mapHover == self.questID then TrackerUtils.mapHover = nil end
        end
        row:HookScript("OnLeave", clear)
        row:HookScript("OnHide", clear)
    end
    if not row.questieSelection then
        if not selected and not complete then return end
        local fill = row:CreateTexture(nil, "BACKGROUND")
        fill:SetAllPoints()
        fill:SetColorTexture(0.65, 0.39, 0.13, 0.32)
        local edge = row:CreateTexture(nil, "ARTWORK")
        edge:SetPoint("TOPLEFT", 0, -1)
        edge:SetPoint("BOTTOMLEFT", 0, 1)
        edge:SetWidth(2)
        edge:SetColorTexture(1, 0.74, 0.32, 1)
        local ready = row:CreateTexture(nil, "OVERLAY")
        ready:SetPoint("BOTTOMLEFT", 3, 0)
        ready:SetSize(14, 14)
        ready:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
        ready:SetVertexColor(0.55, 1, 0.45)
        row.questieSelection, row.questieEdge, row.questieReady = fill, edge, ready
    end
    row.questieSelection:SetShown(selected)
    row.questieEdge:SetShown(selected)
    row.questieReady:SetShown(complete)
end

local function _Apply()
    local rows = {}
    local selected = Questie.db.char.TrackerFocus or TrackerUtils.polestarQuestID or C_SuperTrack.GetSuperTrackedQuestID()
    for _, header in ipairs(headers) do header:Hide() end
    categoryByQuest = {}
    for row in scroll.titleFramePool:EnumerateActive() do
        if row.info and not _IsSpecialNativeCategory(row.info) and not _IsSpecialNativeCategory(row.info.header) then
            rows[row.questID] = row
        elseif row.questieSelection then
            _StyleRow(row, false, false)
        end
    end
    if not next(rows) then
        contents:Layout()
        return
    end

    TrackerData.Refresh()
    local ids, details, pinned, completed = TrackerUtils:GetSortedQuestIds()
    local dungeonNames = TrackerUtils.UsesQuestZoneGrouping() and QuestSection.GetDungeonHeaders() or {}
    local categories = QuestLogCategoryView.GroupRows(rows, ids, details, pinned, completed, dungeonNames)
    if TrackerUtils.openLogGroups then
        for key, category in pairs(categories) do
            for _, row in ipairs(category.rows) do
                if TrackerUtils.openLogGroups[row.questID] then
                    folded[key] = nil
                    TrackerUtils.openLogGroups[row.questID] = nil
                end
            end
        end
    end
    local searching = scroll.SearchBox:GetText() ~= ""
    local index, headerIndex = contents.Separator.layoutIndex + 1, 0

    for header in scroll.headerFramePool:EnumerateActive() do
        header:Hide()
    end
    for _, key in ipairs(TrackerCategoryOrder.GetOrder(categories)) do
        local category = categories[key]
        if category then
            headerIndex = headerIndex + 1
            local header = _GetHeader(headerIndex)
            header.questieCategory = category
            -- Fractional indices avoid collisions in Blizzard's intermediate layout before the post-hook runs.
            header.layoutIndex = index - 0.5
            header.topPadding = headerIndex == 1 and 8 or 7
            local title = TrackerCategoryOrder.GetLabel(key)
            if category.dungeon and Questie.db.profile.trackerShowDungeonMarker then
                title = Questie.db.profile.trackerDungeonMarkerPosition == "after" and (title .. " [D]") or ("[D] " .. title)
            end
            local ready = 0
            for _, row in ipairs(category.rows) do
                local complete = C_QuestLog.IsComplete(row.questID)
                if complete then ready = ready + 1 end
                _StyleRow(row, row.questID == selected, complete)
            end
            local count = ready > 0 and ("|cff82dc78" .. ready .. "/" .. #category.rows) or ("|cffc4a771" .. #category.rows)
            header:SetText(title .. " |cffc4a771\194\183 |r" .. count .. "|r")
            category.collapsed = not searching and folded[key] == true
            header:UpdateCollapsedState(nil, {isCollapsed = category.collapsed})
            header:Show()

            for rowIndex, row in ipairs(category.rows) do
                row.layoutIndex = index
                row.topPadding = rowIndex == 1 and 4 or 2
                row:SetShown(not category.collapsed)
                categoryByQuest[row.questID] = category
                index = index + 1
            end
        end
    end
    for objective in scroll.objectiveFramePool:EnumerateActive() do
        local category = categoryByQuest[objective.questID]
        if category then objective:SetShown(not category.collapsed) end
    end
    contents:Layout()
end

local function _Refresh()
    if refreshing or not Questie.started or not scroll:IsVisible() then return end
    refreshing = true
    local wasIgnoring = QuestMapFrame.ignoreQuestLogUpdate
    local expanded
    -- Forever's QuestMapFrame filters rows under collapsed native headers before creating the title frames.
    -- Keep those source headers expanded so rows can move across categories. Fold the displayed categories locally.
    QuestMapFrame.ignoreQuestLogUpdate = true
    for index = 1, C_QuestLog.GetNumQuestLogEntries() do
        local info = C_QuestLog.GetInfo(index)
        if info and info.isHeader and info.isCollapsed and not _IsSpecialNativeCategory(info) then
            ExpandQuestHeader(index, true)
            expanded = true
        end
    end
    QuestMapFrame.ignoreQuestLogUpdate = wasIgnoring
    if expanded then QuestLogQuests_Update() end
    refreshing = nil
    _Apply()
end

local function _QueueRefresh()
    if refreshQueued or not scroll:IsVisible() then return end
    refreshQueued = true
    C_Timer.After(0, function()
        refreshQueued = nil
        if scroll:IsVisible() then QuestLogQuests_Update() end
    end)
end

function QuestLogCategoryView.Initialize()
    if scroll or not (QuestScrollFrame and QuestLogQuests_Update) then return end
    scroll = QuestScrollFrame
    TrackerUtils.refreshGuideLog = _QueueRefresh
    contents = scroll.Contents
    -- Forever's stock ScrollToQuest uses the source header, which may be hidden or in a different category.
    local stockScrollToQuest = scroll.ScrollToQuest
    function scroll:ScrollToQuest(questId)
        local category = categoryByQuest[questId]
        if not category then return stockScrollToQuest(self, questId) end
        if category.collapsed then
            folded[category.key] = nil
            QuestLogQuests_Update()
        end
        local row = QuestLogQuests_GetQuestButton(questId)
        if not row then return end
        local top, bottom = row:GetTop(), row:GetBottom()
        local scrollTop, scrollBottom = self:GetTop(), self:GetBottom()
        if not (top and bottom and scrollTop and scrollBottom) then return end
        local offset = self:GetVerticalScroll()
        if top > scrollTop then
            self:SetVerticalScroll(math.max(0, offset + top - scrollTop))
        elseif bottom < scrollBottom then
            self:SetVerticalScroll(math.min(self:GetVerticalScrollRange(), offset + bottom - scrollBottom))
        end
    end
    hooksecurefunc("QuestLogQuests_Update", _Refresh)
    hooksecurefunc(QuestieTracker, "Update", _QueueRefresh)
    scroll:HookScript("OnShow", _QueueRefresh)
    local events = CreateFrame("Frame")
    events:RegisterEvent("SUPER_TRACKING_CHANGED")
    events:SetScript("OnEvent", function()
        if not scroll:IsVisible() then return end
        local selected = Questie.db.char.TrackerFocus or TrackerUtils.polestarQuestID or C_SuperTrack.GetSuperTrackedQuestID()
        for row in scroll.titleFramePool:EnumerateActive() do
            if categoryByQuest[row.questID] then
                _StyleRow(row, row.questID == selected, C_QuestLog.IsComplete(row.questID))
            end
        end
    end)
    _QueueRefresh()
end

-- This adapter is loaded only by the Forever TOC.
if EventUtil and EventUtil.ContinueOnAddOnLoaded then
    EventUtil.ContinueOnAddOnLoaded("Blizzard_WorldMap", QuestLogCategoryView.Initialize)
end
QuestLogCategoryView.Initialize()
