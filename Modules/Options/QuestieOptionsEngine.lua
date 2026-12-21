---Build the addon's categories inside Blizzard's Settings panel.
---@class QuestieOptionsEngine
local QuestieOptionsEngine = QuestieLoader:CreateModule("QuestieOptionsEngine");

---@type QuestieOptionsControls
local QuestieOptionsControls = QuestieLoader:ImportModule("QuestieOptionsControls")
---@type QuestieOptionsLayout
local QuestieOptionsLayout = QuestieLoader:ImportModule("QuestieOptionsLayout")
---@type QuestieOptionsUtils
local QuestieOptionsUtils = QuestieLoader:ImportModule("QuestieOptionsUtils")
---@type QuestieJourney
local QuestieJourney = QuestieLoader:ImportModule("QuestieJourney")
---@type ThreadLib
local ThreadLib = QuestieLoader:ImportModule("ThreadLib")
---@type l10n
local l10n = QuestieLoader:ImportModule("l10n")

local coYield = coroutine.yield

---- How the settings fit together
--
-- Control - An element the user interacts with to adjust settings, like a checkbox or a slider.
-- Element - Any object placed on a canvas. All controls are elements, but there are also
--           non-control elements like containers, dividers, and text.
-- Canvas  - A page hosted by Blizzard's AddOns settings or an addon window.
--
-- There are four parts:
-- - The tab files in NativeOptions/ hold the data: which settings exist and how they read and write.
-- - QuestieOptionsLayout decides where each element goes. It fills rows of elements until a row is
--   horizontally full, then starts a new one. Elements specify their width as a fraction of the canvas, and
--   never their height or coordinates.
-- - QuestieOptionsControls draws each element and keeps it showing the current setting.
-- - This file owns the tabs and their canvases, and decides when they are built and refreshed.
--
-- As long as there isn't a bug or you don't need new functionality, you should only need to modify
-- the tab files in order to tweak, remove, or add settings.
--
-- A tab file registers on QuestieOptionsEngine.tabs, and its Initialize function returns:
--   title     Tab name. Also the name of its category in Blizzard's settings panel.
--   subtitle  Shown next to the title at the top of the tab.
--   order     Tabs are sorted by this before registration in Blizzard's settings panel.
--   visible   False skips the whole tab, for example when an addon it integrates with is missing.
--   items     The elements of the tab, by key. Their fields are listed in QuestieOptionsLayout.
--
-- title, description, label, and tooltip values go through l10n() later, so tab files don't call it for those.
--
-- Supported element types:
--   "checkbox"      Typical checkbox.
--   "slider"        Slider between numeric values.
--   "dropdown"      Lets you pick a single value from a preset list.
--   "fontDropdown"  Nearly identical to a dropdown, except it assumes the values are fonts, and renders each entry with that font.
--   "divider"       Simple horizontal divider. Title optional.
--   "container"     Container to group and nest other controls together.
--   "text"          Simple text label.
--   "button"        A button. The 'btnLabel' field is what appears on the button; 'title' is only used for the tooltip.
--   "soundButton"   A button, but instead of using a label field, it's square and shows a play symbol.
--   "colorPicker"   Opens a dialog allowing users to pick an RGB(A) color.
--   "radioButton"   Similar to a checkbox in function, but used in conjunction and exclusive with other radio buttons.
--   "textbox"       Text input with a confirmation button.
--   "spacer"        Empty space, useful for aligning controls relative to other controls.

---Tab files register here while they load.
QuestieOptionsEngine.tabs = {}
QuestieOptionsEngine.title = "DeV's Quest Tracker"

local CANVAS_WIDTH = 625

-- How long canvas builds can run per frame, together. Keeps a slow client far from the script time limit, which
-- is much stricter in Hardcore, however long a single control takes to create and however many tabs are building.
local BUILD_BUDGET_SECONDS = 0.004

---@class QuestieOptionsTab
---@field key string
---@field data table What the tab file's Initialize returned

local categories = {}
local categoryCanvases = {}
local tabsByKey = {}
local mainCategory
local _NativePages

---@type Frame[] Every canvas, built or not
local canvases = {}

local _BuildCanvas, _CreateCanvasHeader

-------------------------
-- Canvases
-------------------------

---@param controls QuestieOptionsControl[]
local function _RefreshControls(controls)
    for _, control in ipairs(controls) do
        QuestieOptionsControls.Refresh(control)
    end
end

---@param canvas Frame
local function _RefreshCanvas(canvas)
    _RefreshControls(canvas.controls)
    if canvas.sectionControl then QuestieOptionsControls.Refresh(canvas.sectionControl) end
    if canvas.pendingControls and canvas.pendingControls ~= canvas.controls then
        _RefreshControls(canvas.pendingControls)
    end
end

---Throws away what a failed or superseded build created, so the tab is built from scratch the next time it is shown.
---The finished content is kept while a replacement is being built, so a search update cannot blank the active tab.
---@param canvas Frame
---@param keepContent boolean? Keep the currently displayed content while discarding a replacement.
local function _DiscardFailedBuild(canvas, keepContent)
    if canvas.buildTimer then
        canvas.buildTimer:Cancel()
        canvas.buildTimer = nil
    end
    canvas.buildGeneration = (canvas.buildGeneration or 0) + 1

    if canvas.pendingContent then
        canvas.pendingContent:Hide()
        canvas.pendingContent:SetParent(nil)
        canvas.pendingContent = nil
    end
    canvas.pendingControls = nil

    if not keepContent and canvas.content then
        canvas.content:Hide()
        canvas.content:SetParent(nil)
        canvas.content = nil
    end
    if not keepContent then
        canvas.controls = {}
        canvas.UpdateScrollLayout = nil
    end
    canvas.isBuildStarted = false
end

---A canvas is built the first time it is shown. After that, each time it is shown it catches up on
---settings that changed while it was hidden, because RefreshStates skips hidden canvases.
---@param canvas Frame
local function _OnCanvasShown(canvas)
    local tab = canvas.tab
    local refreshItems = tab.data.refreshItems
    if refreshItems and refreshItems() then
        tab.revision = tab.revision + 1
    end
    if canvas.tabRevision ~= tab.revision then
        canvas.tabRevision = tab.revision
        _DiscardFailedBuild(canvas, canvas.content ~= nil)
    end
    if not canvas.header then canvas.header = _CreateCanvasHeader(canvas) end
    if not canvas.isBuildStarted then
        canvas.isBuildStarted = true
        canvas.buildGeneration = (canvas.buildGeneration or 0) + 1
        local buildGeneration = canvas.buildGeneration
        local buildTimer
        local function IsCurrentBuild()
            return canvas.buildGeneration == buildGeneration and canvas.buildTimer == buildTimer
        end
        buildTimer = ThreadLib.Thread(
            function() _BuildCanvas(canvas, buildGeneration) end, 0, "Error while building a Questie settings tab:", nil,
            function()
                if IsCurrentBuild() then
                    _DiscardFailedBuild(canvas, canvas.content ~= nil)
                end
            end, "QuestieOptionsEngine.BuildCanvas"
        )
        canvas.buildTimer = buildTimer
        return
    end

    _RefreshCanvas(canvas)

    -- While the build is still running this is not set yet, and the build lays itself out when it finishes
    if canvas.UpdateScrollLayout then
        canvas.UpdateScrollLayout()
    end
end

local function _OptionLabel(value)
    if type(value) == "table" then return l10n(unpack(value)) end
    return l10n(value)
end

-- Build jump destinations from the headings shown in the page itself.
local function _SectionLinks(items)
    local choices, order = { _top = l10n("Top of page") }, {}
    for key, item in pairs(items) do
        if item.visible ~= false and (item.type == "divider" or item.type == "container")
            and item.title and item.title ~= "" then
            choices[key] = _OptionLabel(item.title)
            order[#order + 1] = key
        end
    end
    table.sort(order, function(a, b)
        local left, right = items[a].order or 999, items[b].order or 999
        if left == right then return a < b end
        return left < right
    end)
    table.insert(order, 1, "_top")
    return choices, order
end

local function _RebuildCanvas(canvas)
    _DiscardFailedBuild(canvas, canvas.content ~= nil)
    if canvas:IsVisible() then _OnCanvasShown(canvas) end
end

_CreateCanvasHeader = function(canvas)
    local header = CreateFrame("Frame", nil, canvas)
    header:SetPoint("TOPLEFT", canvas, "TOPLEFT", 0, -6)
    header:SetPoint("TOPRIGHT", canvas, "TOPRIGHT", -24, -6)
    local tab = canvas.tab
    local fieldWidth = canvas.embedded and math.min(226, (canvas:GetWidth() - 64) / 2)
    local title = header:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 14, -6)
    title:SetText(l10n(tab.data.pageTitle or tab.data.title))

    local choices, order = _SectionLinks(tab.data.items)
    if tab.key ~= "overview" and #order > 1 then
        local section = QuestieOptionsControls.Create(header, {
            title = l10n(canvas.embedded and "Section" or "Jump to section"),
            type = "dropdown",
            options = choices,
            sortOrder = order,
            get = function() return canvas.selectedSection or "_top" end,
            set = function(key)
                canvas.selectedSection = key
                canvas.pendingSection = key
                if canvas.searchText ~= "" then
                    canvas.searchBox:SetText("")
                elseif canvas.ScrollToSection and not canvas.buildTimer then
                    canvas.ScrollToSection()
                end
            end,
        }, fieldWidth or 295, 1)
        section:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
        canvas.sectionControl = section
    end

    if tab.key ~= "overview" or tab.data.searchPages then
        local search = CreateFrame("EditBox", nil, header, "SearchBoxTemplate")
        search:SetSize(fieldWidth or 200, 22)
        search:SetPoint("TOPRIGHT", -14, canvas.sectionControl and -54 or -4)
        search:SetAutoFocus(false)
        search:SetScript("OnTextChanged", function(self)
            if SearchBoxTemplate_OnTextChanged then SearchBoxTemplate_OnTextChanged(self) end
            local query = strtrim(self:GetText() or "")
            if query == canvas.searchText then return end
            canvas.searchText = query
            _RebuildCanvas(canvas)
        end)
        search:SetScript("OnEnterPressed", search.ClearFocus)
        search:SetScript("OnEscapePressed", search.ClearFocus)
        canvas.searchBox = search
        canvas:HookScript("OnHide", function() search:ClearFocus() end)
    end
    header:SetHeight(canvas.sectionControl and 83 or 32)
    return header
end

local function _CreateCanvas(tab, name, parent)
    local canvas = CreateFrame("Frame", name, parent or UIParent)
    canvas:Hide()
    canvas.tab = tab
    canvas.tabRevision = tab.revision
    canvas.embedded = parent ~= nil
    canvas.controls = {}
    canvas.searchText = ""
    canvas:HookScript("OnShow", _OnCanvasShown)
    table.insert(canvases, canvas)
    return canvas
end

local function _GetTab(key, tabFile)
    local tab = tabsByKey[key]
    if not tab and tabFile then
        tab = {key = key, data = tabFile:Initialize(), revision = 0}
        tabsByKey[key] = tab
    end
    return tab
end

function QuestieOptionsEngine:CreateEmbeddedCanvas(tabKey, name, parent)
    local tab = _GetTab(tabKey, self.tabs[tabKey])
    if not tab or tab.data.visible == false then return end
    local canvas = _CreateCanvas(tab, name, parent)
    canvas:HookScript("OnHide", function(self)
        if self.buildTimer then _DiscardFailedBuild(self, self.content ~= nil) end
    end)
    return canvas
end

---@param parent Frame
---@param name string
---@param header Frame
---@return Frame scrollBox
---@return Frame scrollChild Expanding area inside the scroll box that controls are placed on
local function _CreateScrollFrames(parent, name, header, canvasWidth)
    local BAR_PADDING = 12

    local scrollBox = CreateFrame("Frame", name, parent, "WowScrollBox")
    local scrollBar = CreateFrame("EventFrame", name .. "ScrollBar", parent, "MinimalScrollBar")
    scrollBar:SetPoint("RIGHT", parent, "RIGHT", -BAR_PADDING, 0)
    scrollBar:SetPoint("BOTTOM", parent, "BOTTOM", 0, 5)
    scrollBar:SetPoint("TOP", header, "BOTTOM", 0, -10)
    scrollBox:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -10)
    scrollBox:SetPoint("BOTTOM", parent, 0, -1)
    scrollBox:SetPoint("RIGHT", scrollBar, "LEFT", -BAR_PADDING, 0)

    local scrollChild = CreateFrame("Frame", name .. "ScrollChild", scrollBox, "ResizeLayoutFrame")
    scrollChild.scrollable = true
    scrollChild:SetFixedWidth(canvasWidth - scrollBar:GetWidth())
    scrollChild:SetHeight(100)
    scrollChild.ScrollBox = scrollBox
    scrollChild.ScrollBar = scrollBar

    local scrollView = CreateScrollBoxLinearView()
    scrollView:SetPadding(10, 25) -- Pad the bottom of the view
    scrollView:SetPanExtent(50) -- Scroll step
    ScrollUtil.InitScrollBoxWithScrollBar(scrollBox, scrollBar, scrollView)
    ScrollUtil.AddManagedScrollBarVisibilityBehavior(scrollBox, scrollBar) -- Hides the bar when everything fits

    return scrollBox, scrollChild
end

local budgetFrameTime, budgetStartedAt

---Starts the budget of this frame, unless another build already did earlier in the frame.
local function _StartFrameBudget()
    -- GetTime only changes between frames, which tells this apart from other builds earlier in the same frame
    local frameTime = GetTime()
    if frameTime ~= budgetFrameTime then
        budgetFrameTime = frameTime
        budgetStartedAt = GetTimePreciseSec()
    end
end

---Continues in a later frame once this frame's budget is spent. A resumed build starts the budget before it does
---anything, so its first control counts as well, and it waits for another frame if other builds already spent it.
---@async
local function _YieldIfFrameBudgetSpent()
    _StartFrameBudget()
    while GetTimePreciseSec() - budgetStartedAt >= BUILD_BUDGET_SECONDS do
        coYield()
        _StartFrameBudget()
    end
end

---Continues in a later frame that no other build has used yet, and keeps the other builds out of the rest of it.
---@async
local function _YieldForFrameOfItsOwn()
    repeat
        coYield()
    until GetTime() ~= budgetFrameTime
    budgetFrameTime = GetTime()
    budgetStartedAt = GetTimePreciseSec() - BUILD_BUDGET_SECONDS
end

---Creates everything on a canvas, pausing whenever the frame's budget is used up.
---Each control shows the current setting from the moment it exists, so settings changing mid-build are no problem.
---@async
---@param canvas Frame
---@param buildGeneration number
_BuildCanvas = function(canvas, buildGeneration)
    local items = canvas.tab.data.items
    local searchText = canvas.searchText
    local pageSearch = canvas.tab.data.searchPages
    if pageSearch and searchText ~= "" then items = pageSearch(searchText) end
    local linkKeys, linkControls = {}, {}
    if canvas.sectionControl and searchText == "" then
        for key, rawItem in pairs(items) do linkKeys[rawItem] = key end
    end

    local controls = {}
    if not canvas.content then
        -- During the first build there is no committed content to refresh yet, so expose the
        -- controls as they are created. Replacement builds keep the old controls until commit.
        canvas.controls = controls
    end
    canvas.pendingControls = controls
    local function AddControl(control, rawItem)
        local key = linkKeys[rawItem]
        if key then linkControls[key] = control end
        table.insert(controls, control)
        _YieldIfFrameBudgetSpent()
    end

    _YieldIfFrameBudgetSpent()

    -- Everything the build creates goes on here, so a failed or superseded build can be thrown away.
    -- Keep the previously committed content visible until this replacement is complete.
    local content = CreateFrame("Frame", nil, canvas)
    content:SetAllPoints(canvas)
    content:Hide()
    canvas.pendingContent = content

    local canvasWidth = canvas.embedded and canvas:GetWidth() or SettingsPanel.Container.SettingsCanvas:GetWidth()
    local scrollBox, scrollChild = _CreateScrollFrames(content, canvas:GetName() .. "_Scroll", canvas.header, canvasWidth)

    -- Controls are created out of sight. Otherwise the tab visibly assembles itself on a slow client,
    -- and an edit box can take the keyboard focus before it is told not to.
    scrollBox:Hide()

    local divider = content:CreateTexture(nil, "BORDER")
    divider:SetPoint("TOPLEFT", scrollBox, "TOPLEFT", 0, 2)
    divider:SetPoint("BOTTOMRIGHT", scrollBox, "TOPRIGHT", 0, 0.5)
    divider:SetAtlas("Options_HorizontalDivider", true)
    QuestieOptionsUtils.DisableSnapping(divider)

    local contentWidth = (canvas.embedded and math.min(CANVAS_WIDTH, canvasWidth - 48) or CANVAS_WIDTH)
        - QuestieOptionsControls.ROOT_INDENT * 2
    local contentHeight, visibleCount = QuestieOptionsLayout.Build(
        scrollChild, items, contentWidth, 1, AddControl, pageSearch and "" or searchText
    )
    scrollChild:SetHeight(contentHeight + 20)

    local noResults
    if searchText ~= "" and visibleCount == 0 then
        noResults = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        noResults:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 10, 0)
        noResults:SetText(l10n("No matching options"))
    end

    -- Laying out a finished tab is a lot of work at once, so it gets a frame of its own
    _YieldForFrameOfItsOwn()

    if canvas.buildGeneration ~= buildGeneration then
        content:Hide()
        if canvas.pendingContent == content then
            canvas.pendingContent = nil
        end
        if canvas.pendingControls == controls then
            canvas.pendingControls = nil
        end
        return
    end

    if canvas.content then
        canvas.content:Hide()
        canvas.content:SetParent(nil)
    end
    canvas.content = content
    canvas.pendingContent = nil
    canvas.pendingControls = nil
    canvas.controls = controls
    canvas.noResults = noResults

    scrollBox:Show()

    -- Updates the scroll child's resizable layout height, and then the scroll box to match
    canvas.UpdateScrollLayout = function()
        scrollChild:Layout()
        scrollBox:FullUpdate(true)
    end
    -- ScrollToOffset uses UI units in Blizzard's ScrollBox on Forever, Classic Era,
    -- Anniversary, Titan, Mists, and Cataclysm.
    canvas.ScrollToSection = function()
        local key = canvas.pendingSection
        canvas.pendingSection = nil
        local control = linkControls[key]
        if control then
            local _, _, _, _, y = control:GetPoint(1)
            -- A group's title sits above its frame. Leave enough room for it at the top.
            local titleSpace = items[key].type == "container" and 28 or 4
            scrollBox:ScrollToOffset(math.max(0, -y - titleSpace), true)
        elseif key == "_top" then
            scrollBox:ScrollToOffset(0, true)
        end
    end
    canvas.UpdateScrollLayout()
    content:Show()
    if searchText == "" and canvas.pendingSection then canvas.ScrollToSection() end
    canvas.buildTimer = nil
end

local function _Overview(tabs)
    local items, shortcuts, quests, display = {}, {}, {}, {}
    local function Open(key)
        QuestieOptionsEngine:ShowFrame(key)
    end
    local function SearchPages(query)
        local results = {}
        for index, tab in ipairs(tabs) do
            if tab.key ~= "overview" and QuestieOptionsLayout.MatchesSearch(tab.data, query) then
                local key = tab.key
                results[key] = { type = "button", order = index, width = "half", btnLabel = tab.data.title,
                    func = function() Open(key) end }
            end
        end
        return results
    end
    if QuestieOptionsEngine.groupedPages then
        items.intro = { type = "text", order = 1, width = "full", title = "Quick settings",
            description = "Search all pages above or select a category in the AddOns sidebar." }
    end
    local function Quick(group, key, source, order, title, width, description)
        if not source or source.visible == false then return end
        local item = {}
        for field, value in pairs(source) do item[field] = value end
        item.order, item.title, item.width = order, title, width
        item.description, item.newline = description, false
        group[key] = item
    end
    local links = { map = 1, icons = 2, tracker = 3 }
    for _, tab in ipairs(tabs) do
        local order, key = links[tab.key], tab.key
        if order then
            shortcuts[key] = {
                type = "button", order = order, width = 0.24, align = "CENTER", btnLabel = tab.data.title,
                func = function() Open(key) end,
            }
        end
        local source = tab.data.items
        if key == "map" then
            Quick(display, "terrainView", source.terrainView, 1, "Terrain detail", "half")
            Quick(display, "unexplored", source.unexplored, 2, "Unexplored areas", "half")
        elseif key == "icons" and source.General then
            Quick(quests, "questieWorld", source.General.items.questieWorld, 2, "World map quest pins", "half")
            Quick(quests, "questieMini", source.General.items.questieMini, 3, "Minimap quest pins", "half")
        elseif key == "tracker" and source.group_quests then
            Quick(quests, "autoTrackQuests", source.group_quests.items.autoTrackQuests, 1, "Automatically track quests", "full",
                "Turning this off clears tracked quests so you can choose them manually.")
        end
    end
    shortcuts.journey = {
        type = "button", order = 4, width = 0.24, align = "CENTER", btnLabel = "My Journey",
        func = function()
            QuestieOptionsEngine:HideFrame()
            QuestieJourney:ToggleJourneyWindow()
        end,
    }
    if next(quests) then items.quests = { type = "container", title = "Quest tracking & pins", order = 3, items = quests } end
    if next(display) then items.display = { type = "container", title = "World map display", order = 4, items = display } end
    items.shortcuts = { type = "container", title = "Shortcuts", order = 5, items = shortcuts }
    return { key = "overview", data = { title = "Overview", pageTitle = QuestieOptionsEngine.title, items = items,
        searchPages = QuestieOptionsEngine.groupedPages and SearchPages or nil } }
end

---Defines every tab and registers them with Blizzard's settings panel, with empty canvases.
---Runs in the startup coroutine, because all the tab definitions together are too much for one frame in Hardcore.
---@async
function QuestieOptionsEngine:Initialize()
    local tabs = {}
    for key, tabFile in pairs(self.tabs) do
        local tab = _GetTab(key, tabFile)
        if tab.data.visible ~= false then
            table.insert(tabs, tab)
        end
        coYield()
    end

    -- Tabs without an order go last, and tabs with the same order alphabetically by their English title
    table.sort(tabs, function(a, b)
        local aOrder = a.data.order or 100
        local bOrder = b.data.order or 100
        if aOrder == bOrder then
            return (a.data.title or "") < (b.data.title or "")
        end
        return aOrder < bOrder
    end)

    if self.PrepareWorkspace then self.PrepareWorkspace(tabsByKey) end
    if self.groupedPages then tabs = _NativePages(tabs) end
    if self.overview then
        table.insert(tabs, 1, _Overview(tabs))
    end
    for _, tab in ipairs(tabs) do
        local canvas = _CreateCanvas(tab, "QuestieOptionsTab_Blizz_" .. tab.key)
        local category
        if mainCategory then
            category = Settings.RegisterCanvasLayoutSubcategory(mainCategory, canvas, l10n(tab.data.title))
        else
            category = Settings.RegisterCanvasLayoutCategory(canvas, self.title)
            mainCategory = category
        end
        categories[tab.key], categoryCanvases[category] = category, canvas
        Settings.RegisterAddOnCategory(category)
        coYield()
    end
end

---Updates the controls on every visible canvas to show the current settings.
---Hidden canvases catch up when they are next shown. Must stay synchronous, because clicks and timers call this
---outside of a coroutine, where yielding throws.
function QuestieOptionsEngine:RefreshStates()
    for _, canvas in ipairs(canvases) do
        if canvas:IsVisible() then
            _RefreshCanvas(canvas)
        end
    end
end

local isRefreshQueued = false

local function _FlushQueuedRefresh()
    isRefreshQueued = false
    QuestieOptionsEngine:RefreshStates()
end

---Combines all the calls of a frame into one refresh, for controls that change continuously.
function QuestieOptionsEngine:QueueRefresh()
    if not isRefreshQueued then
        isRefreshQueued = true
        C_Timer.After(0, _FlushQueuedRefresh)
    end
end

local pageOrder = {
    { "map", "World map" }, { "icons", "Icon settings" }, { "addons", "Addon icons" },
    { "filters", "Quest filters" }, { "appearance", "Icon appearance" },
    { "travel", "Travel & dungeons" }, { "minimap", "Minimap" },
    { "order", "Quest order" }, { "tracker", "Tracker behavior" },
    { "style", "Tracker appearance" }, { "auto", "Automation" },
    { "general", "General" }, { "profiles", "Profiles" },
    { "nameplate", "Nameplates" }, { "dbm", "DBM HUD" }, { "advanced", "Advanced" },
}
local iconTabs = { "icons", "filters", "appearance", "addons" }
local iconFilters = { icon_toggles_group = true, Quests = true, turnins = true, objectives = true, questLevels = true }
local trackerPages = { group_quest_list = "order", group_category_order = "order", group_fonts = "style",
    group_header = "style", group_background = "style" }

local function _PageKey(tab, key)
    if tab == "tracker" then return trackerPages[key] or tab end
    if tab == "icons" then
        if key == "otherAddons" then return "addons" end
        if iconFilters[key] then return "filters" end
        if key == "appearance" then return "appearance" end
    elseif tab == "map" and (key == "dungeons" or key == "travel") then
        return "travel"
    end
    return tab
end

local function _PageData()
    local pages = {}
    local function Add(key, title, name, item)
        if not pages[key] then pages[key] = { key = key, revision = 0, data = { title = title, items = {} } } end
        pages[key].data.items[name] = item
    end
    local titles = {}
    for _, entry in ipairs(pageOrder) do titles[entry[1]] = entry[2] end
    for key, tab in pairs(tabsByKey) do
        if titles[key] and tab.data.visible ~= false then
            for name, item in pairs(tab.data.items) do
                local page = _PageKey(key, name)
                if key == "map" and name == "coordinates" then
                    local fields = item.items
                    Add("minimap", titles.minimap, "coordinates", fields.minimap)
                    item = { type = item.type, title = item.title, order = item.order,
                        items = { location = fields.location, precision = fields.precision } }
                end
                Add(page, titles[page] or titles.icons, name, item)
            end
        end
    end
    for _, key in ipairs(iconTabs) do
        if key ~= "addons" and pages[key] then pages[key].data.items.show_icons = tabsByKey.icons.data.items.show_icons end
    end
    local function Shortcut(page, name, label, target, order)
        if pages[page] and pages[target] then
            Add(page, titles[page], name, { type = "button", order = order, width = "half", btnLabel = label,
                func = function() QuestieOptionsEngine:ShowFrame(target) end })
        end
    end
    Shortcut("icons", "filterLink", titles.filters, "filters", 2.1)
    Shortcut("icons", "appearanceLink", titles.appearance, "appearance", 2.2)
    Shortcut("icons", "addonLink", titles.addons, "addons", 2.3)
    Shortcut("minimap", "visibility", "Icon visibility", "icons", 4)
    Shortcut("minimap", "scale", "Icon size and fading", "appearance", 5)
    Shortcut("travel", "travelPins", "Travel icons", "icons", 35)
    Shortcut("tracker", "orderLink", "Quest order and presets", "order", 2.9)
    return pages
end

_NativePages = function(tabs)
    local pages, ordered, known = _PageData(), {}, {}
    for _, entry in ipairs(pageOrder) do
        local key = entry[1]
        known[key] = true
        if pages[key] then table.insert(ordered, pages[key]) end
    end
    for _, tab in ipairs(tabs) do
        if not known[tab.key] then table.insert(ordered, tab) end
    end
    local icons = tabsByKey.icons
    if icons and icons.data.refreshItems then
        local function RefreshIcons()
            if not icons.data.refreshItems() then return end
            local updated = _PageData()
            for _, key in ipairs(iconTabs) do
                if pages[key] and updated[key] then
                    pages[key].data.items = updated[key].data.items
                    pages[key].revision = pages[key].revision + 1
                end
            end
        end
        for _, key in ipairs(iconTabs) do
            if pages[key] then pages[key].data.refreshItems = RefreshIcons end
        end
    end
    return ordered
end

function QuestieOptionsEngine:IsShown()
    for _, canvas in ipairs(canvases) do
        if not canvas.embedded and canvas:IsVisible() then return true end
    end
    return false
end

function QuestieOptionsEngine:HideFrame()
    if self:IsShown() then HideUIPanel(SettingsPanel) end
end

---@param tabKey string? AddOn category to open. Defaults to the main category.
function QuestieOptionsEngine:ShowFrame(tabKey)
    local category = categories[tabKey] or mainCategory
    if not category then
        print(Questie:Colorize(l10n("Please wait a moment for DeV’s Quest Tracker to finish loading")))
        return
    end
    local canvas = categoryCanvases[category]
    if canvas:IsVisible() then _OnCanvasShown(canvas) end
    Settings.OpenToCategory(category:GetID())
end

function QuestieOptionsEngine:ToggleConfigWindow()
    if self:IsShown() then
        self:HideFrame()
    else
        self:ShowFrame()
    end
end
