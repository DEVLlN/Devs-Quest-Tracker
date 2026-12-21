dofile("setupTests.lua")

local FakeUI = dofile("cli/testData/options/FakeUI.lua")

local CHECKBOX_TEMPLATE = "SettingsCheckboxTemplate"

describe("QuestieOptionsEngine", function()
    ---@type QuestieOptionsEngine
    local QuestieOptionsEngine
    ---@type ThreadLib
    local ThreadLib
    local ui
    local originalQuestie
    local settings, reads, threadErrors
    -- How long reading a setting takes, which a control does once when it is created
    local settingReadSeconds

    local function LoadEngineModules()
        dofile("Modules/Libs/QuestieLoader.lua")
        dofile("Localization/l10n.lua")
        dofile("Modules/Libs/ThreadLib.lua")
        ThreadLib = QuestieLoader:ImportModule("ThreadLib")
        dofile("Modules/Options/QuestieOptionsUtils.lua")
        dofile("Modules/Options/QuestieOptionsControls.lua")
        dofile("Modules/Libs/utf8.lua")
        dofile("Modules/Options/QuestieOptionsLayout.lua")
        dofile("Modules/Options/QuestieOptionsEngine.lua")
        QuestieOptionsEngine = QuestieLoader:ImportModule("QuestieOptionsEngine")
    end

    local function CreateCheckbox(order, key, enabled)
        return {
            type = "checkbox",
            title = key,
            order = order,
            width = "full",
            enabled = enabled,
            get = function()
                reads[key] = (reads[key] or 0) + 1
                ui.clock = ui.clock + settingReadSeconds
                return settings[key]
            end,
            set = function(_, value) settings[key] = value end,
        }
    end

    local function RegisterTestTabs()
        QuestieOptionsEngine.tabs = {
            general = {Initialize = function()
                return {
                    title = "General",
                    order = 0,
                    items = {
                        parent = CreateCheckbox(1, "parent"),
                        dependent = CreateCheckbox(2, "dependent", function() return settings.parent end),
                    },
                }
            end},
            map = {Initialize = function()
                return {
                    title = "Map",
                    subtitle = "Map Options",
                    order = 1,
                    items = {
                        mapOption = CreateCheckbox(1, "mapOption"),
                    },
                }
            end},
            hidden = {Initialize = function()
                return {title = "Hidden", order = 2, visible = false, items = {}}
            end},
        }
    end

    local function RegisterLargeTab(controlCount)
        local items = {}
        for i = 1, controlCount do
            items["option" .. i] = CreateCheckbox(i, "option" .. i)
        end
        QuestieOptionsEngine.tabs = {
            large = {Initialize = function() return {title = "Large", order = 0, items = items} end},
            other = {Initialize = function() return {title = "Other", order = 1, items = {
                otherOption = CreateCheckbox(1, "otherOption"),
            }} end},
        }
    end

    local function Initialize()
        ThreadLib.Thread(function() QuestieOptionsEngine:Initialize() end, 0)
        ui.RunUntilIdle()
    end

    local function OpenBlizzardCategory(index)
        local canvas = ui.categories[index].canvas
        ui.DisplayCanvas(canvas)
        ui.RunUntilIdle()
        return canvas
    end

    local function OpenSettings()
        QuestieOptionsEngine:ShowFrame()
        ui.RunUntilIdle()
        return ui.categories[1].canvas
    end

    local function CheckboxesIn(frame)
        return ui.FindByTemplate(frame, CHECKBOX_TEMPLATE)
    end

    local function ControlsIn(frame)
        return ui.FindAll(frame, function(candidate) return candidate.itemData ~= nil end)
    end

    local function SelectCategory(key)
        QuestieOptionsEngine:ShowFrame(key)
        ui.RunUntilIdle()
    end

    ---Runs the timers out.
    ---@return number most The largest number of checkboxes that appeared in a single frame
    ---@return number frames How many frames it took
    local function MostCheckboxesPerFrame(root)
        local most, frames, previous = 0, 0, #CheckboxesIn(root)
        while #ui.tickers > 0 do
            ui.RunFrame()
            frames = frames + 1
            local count = #CheckboxesIn(root)
            most = math.max(most, count - previous)
            previous = count
        end
        return most, frames
    end

    before_each(function()
        ui = FakeUI.Install()
        settings = {parent = false, dependent = false, mapOption = false}
        reads = {}
        threadErrors = {}
        settingReadSeconds = 0

        originalQuestie = {Colorize = Questie.Colorize, Error = Questie.Error, IsForever = Questie.IsForever}
        Questie.Colorize = function(_, text) return text end
        Questie.Error = function(...)
            table.insert(threadErrors, table.concat({...}, " "))
        end
        Questie.IsForever = true

        LoadEngineModules()
        RegisterTestTabs()
    end)

    after_each(function()
        local errors = threadErrors
        Questie.Colorize = originalQuestie.Colorize
        Questie.Error = originalQuestie.Error
        Questie.IsForever = originalQuestie.IsForever
        ui.Restore()
        assert.are_same({}, errors)
    end)

    local function ActivePage()
        assert.is_true(SettingsPanel:IsShown())
        for _, category in ipairs(ui.categories) do
            if category.canvas:IsVisible() then return category.canvas end
        end
        error("No visible settings page")
    end

    it("finds grouped pages from the overview without creating a separate window", function()
        QuestieOptionsEngine.groupedPages = true
        QuestieOptionsEngine.overview = true
        QuestieOptionsEngine.tabs.tracker = { Initialize = function()
            return { title = "Tracker", items = { group_category_order = CreateCheckbox(1, "order"),
                group_visibility = CreateCheckbox(2, "combat"), group_quests = { type = "container", items = {} } } }
        end }
        QuestieOptionsEngine.tabs.icons = { Initialize = function()
            return { title = "Icons", items = { show_icons = CreateCheckbox(1, "enable"),
                appearance = CreateCheckbox(2, "glow"), Quests = CreateCheckbox(3, "quests") } }
        end }
        Initialize()
        SettingsPanel:Hide()
        SelectCategory("order")
        assert.is_true(QuestieOptionsEngine:IsShown())
        assert.equal("order", ActivePage().tab.key)
        assert.is_nil(ActivePage().tab.data.items.group_visibility)
        SelectCategory("overview")
        ActivePage().searchBox:SetText("glow")
        ActivePage().searchBox.scripts.OnTextChanged(ActivePage().searchBox)
        ui.RunUntilIdle()
        local results = ControlsIn(ActivePage())
        assert.equal(1, #results)
        assert.equal("Icon appearance", results[1].itemData.btnLabel)
        results[1].itemData.func()
        ui.RunUntilIdle()
        assert.equal("appearance", ActivePage().tab.key)
        assert.is_not_nil(ActivePage().tab.data.items.show_icons)
        assert.is_nil(ActivePage().tab.data.items.Quests)
        SelectCategory("icons")
        local links = ActivePage().tab.data.items
        links.appearanceLink.func()
        ui.RunUntilIdle()
        assert.equal("appearance", ActivePage().tab.key)
        links.filterLink.func()
        ui.RunUntilIdle()
        assert.equal("filters", ActivePage().tab.key)
        assert.is_not_nil(ActivePage().tab.data.items.Quests)
        assert.equal("", ActivePage().searchText)
        assert.are.same({}, UISpecialFrames)
        QuestieOptionsEngine:HideFrame()
        assert.is_false(QuestieOptionsEngine:IsShown())
    end)

    it("keeps travel and dungeon controls together without copying them onto the world map", function()
        QuestieOptionsEngine.groupedPages = true
        QuestieOptionsEngine.tabs.map.Initialize = function()
            return { title = "World map", items = {
                travel = {type = "container", title = "Travel routes", items = {routes = CreateCheckbox(1, "routes")}},
                dungeons = {type = "container", title = "Dungeon maps", items = {dungeonMaps = CreateCheckbox(1, "dungeonMaps")}},
                tools = {type = "container", title = "Tools", items = {paint = CreateCheckbox(1, "notes")}},
            } }
        end
        Initialize()
        SettingsPanel:Hide()
        SelectCategory("travel")
        assert.equal("travel", ActivePage().tab.key)
        assert.equal(2, #CheckboxesIn(ActivePage()))
        SelectCategory("map")
        assert.is_nil(ActivePage().tab.data.items.travel)
        assert.is_nil(ActivePage().tab.data.items.dungeons)
        assert.is_not_nil(ActivePage().tab.data.items.tools.items.paint)
    end)

    it("rebuilds a previously opened tab when addon options are discovered", function()
        local discovered
        QuestieOptionsEngine.tabs.map.Initialize = function()
            local items = { mapOption = CreateCheckbox(1, "mapOption") }
            return { title = "Map", items = items, refreshItems = function()
                if discovered and not items.extra then
                    items.extra = CreateCheckbox(2, "extra")
                    return true
                end
            end }
        end
        Initialize()
        QuestieOptionsEngine:ShowFrame("map")
        ui.RunUntilIdle()
        assert.is_nil(reads.extra)
        QuestieOptionsEngine:HideFrame()

        discovered = true
        QuestieOptionsEngine:ShowFrame("map")
        ui.RunUntilIdle()
        assert.is_not_nil(reads.extra)
    end)

    it("opens the requested category in Blizzard Settings", function()
        Initialize()
        QuestieOptionsEngine:ShowFrame("map")
        ui.RunUntilIdle()
        assert.is_true(SettingsPanel:IsShown())
        assert.is_true(ui.categories[2].canvas:IsVisible())
        assert.is_false(ui.categories[1].canvas:IsVisible())
        assert.are_same({}, UISpecialFrames)
        QuestieOptionsEngine:HideFrame()
        assert.is_false(SettingsPanel:IsShown())
    end)

    it("uses the same options in an embedded page without opening Blizzard Settings", function()
        SettingsPanel:Hide()
        local init = spy.on(QuestieOptionsEngine.tabs.map, "Initialize")
        local host = CreateFrame("Frame", nil, UIParent)
        local canvas = QuestieOptionsEngine:CreateEmbeddedCanvas("map", "TestEmbeddedMapOptions", host)
        canvas:SetSize(520, 400)
        canvas:Show()
        ui.RunUntilIdle()
        assert.is_true(host:IsShown())
        assert.is_false(SettingsPanel:IsShown())
        assert.is_false(QuestieOptionsEngine:IsShown())
        assert.are.equal(host, canvas:GetParent())
        assert.are.equal(226, canvas.searchBox:GetWidth())
        local checkboxes = CheckboxesIn(canvas)
        checkboxes[1]:SetChecked(true)
        checkboxes[1]:Click()
        assert.is_true(settings.mapOption)
        assert.is_true(host:IsShown())

        host:Hide()
        assert.is_false(canvas:IsVisible())
        Initialize()
        QuestieOptionsEngine:ShowFrame("map")
        ui.RunUntilIdle()
        assert.spy(init).was.called(1)
        assert.is_true(CheckboxesIn(ui.categories[2].canvas)[1]:GetChecked())
    end)

    it("keeps overview shortcuts and independent pin controls inside Blizzard Settings", function()
        QuestieOptionsEngine.overview = true
        QuestieOptionsEngine.groupedPages = true
        local world = CreateCheckbox(10, "world")
        QuestieOptionsEngine.tabs.icons = {Initialize = function()
            return {title = "Icons", items = {General = {type = "container", items = {
                questieWorld = world, questieMini = CreateCheckbox(11, "mini"),
            }}}}
        end}
        Initialize()
        local canvas = OpenSettings()
        local items = canvas.tab.data.items
        assert.is_nil(items.display)
        local pins = items.quests.items
        assert.equal("World map quest pins", pins.questieWorld.title)
        assert.equal("Minimap quest pins", pins.questieMini.title)
        assert.equal("world", world.title)
        pins.questieWorld.set(nil, true)
        pins.questieMini.set(nil, false)
        assert.is_true(settings.world)
        assert.is_false(settings.mini)
        for _, key in ipairs({"map", "icons"}) do
            items.shortcuts.items[key].func()
            ui.RunUntilIdle()
            assert.equal(key, ActivePage().tab.key)
        end
        assert.are.same({}, UISpecialFrames)
    end)

    it("refreshes discovered icons on the registered visibility page", function()
        QuestieOptionsEngine.groupedPages = true
        local items = {show_icons = CreateCheckbox(1, "enable"), appearance = CreateCheckbox(2, "glow")}
        local discovered = false
        QuestieOptionsEngine.tabs.icons = {Initialize = function()
            return {title = "Icons", items = items, refreshItems = function()
                if discovered and not items.extra then
                    items.extra = CreateCheckbox(3, "extra")
                    return true
                end
            end}
        end}
        Initialize()
        SelectCategory("icons")
        assert.is_nil(reads.extra)
        discovered = true
        SelectCategory("appearance")
        SelectCategory("icons")
        assert.is_not_nil(reads.extra)
    end)

    it("opens the overview while keeping its navigation and common settings together", function()
        QuestieOptionsEngine.overview = true
        Initialize()
        QuestieOptionsEngine:ShowFrame()
        ui.RunUntilIdle()
        local canvas = ui.categories[1].canvas
        assert.is_true(canvas:IsVisible())
        assert.is_nil(canvas.sectionControl)
        for _, control in ipairs(ControlsIn(canvas)) do
            if control.itemData.btnLabel == "Map" then
                control.itemData.func()
                ui.RunUntilIdle()
                assert.is_true(ui.categories[3].canvas:IsVisible())
                return
            end
        end
        error("Map link missing from overview")
    end)

    it("shows every section and scrolls to a heading without rebuilding", function()
        QuestieOptionsEngine.tabs.map.Initialize = function()
            return { title = "Map", items = {
                mapOption = CreateCheckbox(1, "mapOption"),
                terrain = CreateCheckbox(2, "Terrain detail"),
                marker = { type = "container", title = "Markers", order = 3,
                    items = { rare = CreateCheckbox(1, "Rare scanner") } },
            } }
        end
        Initialize()
        QuestieOptionsEngine:ShowFrame("map")
        ui.RunUntilIdle()
        local canvas = ui.categories[2].canvas
        local scrollBox = ui.FindByTemplate(canvas, "WowScrollBox")[1]
        assert.are.equal(3, #CheckboxesIn(canvas))

        canvas.sectionControl.itemData.set("marker")
        assert.is_true(scrollBox.scrollOffset > 0)
        assert.are.equal(scrollBox, ui.FindByTemplate(canvas, "WowScrollBox")[1])
        assert.are.equal(3, #CheckboxesIn(canvas))

        canvas.searchBox:SetText("Rare scanner")
        canvas.searchBox.scripts.OnTextChanged(canvas.searchBox)
        ui.RunUntilIdle()
        assert.are.equal(1, #CheckboxesIn(canvas))

        canvas.sectionControl.itemData.set("marker")
        -- The fake EditBox does not fire OnTextChanged for programmatic SetText.
        canvas.searchBox.scripts.OnTextChanged(canvas.searchBox)
        ui.RunUntilIdle()
        assert.are.equal("", canvas.searchBox:GetText())
        assert.are.equal(3, #CheckboxesIn(canvas))
        scrollBox = ui.FindByTemplate(canvas, "WowScrollBox")[1]
        assert.is_true(scrollBox.scrollOffset > 0)

        canvas.sectionControl.itemData.set("_top")
        assert.are.equal(0, scrollBox.scrollOffset)
    end)

    describe("Initialize", function()
        it("should register visible tabs in order, the first as the main category", function()
            Initialize()

            assert.are.equal(2, #ui.categories)
            assert.are.equal(QuestieOptionsEngine.title, ui.categories[1].name)
            assert.is_nil(ui.categories[1].parent)
            assert.are.equal("Map", ui.categories[2].name)
            assert.are.equal(ui.categories[1], ui.categories[2].parent)
        end)

        it("should add every category to the AddOns list of the settings panel", function()
            Initialize()

            assert.are_same(ui.categories, ui.addOnCategories)
        end)

        it("should sort tabs without an order last, and equal orders by title", function()
            QuestieOptionsEngine.tabs = {
                noOrder = {Initialize = function() return {title = "A last", items = {}} end},
                betaTab = {Initialize = function() return {title = "Beta", order = 1, items = {}} end},
                alphaTab = {Initialize = function() return {title = "Alpha", order = 1, items = {}} end},
            }

            Initialize()

            assert.are.equal(QuestieOptionsEngine.title, ui.categories[1].name)
            assert.are.equal("Beta", ui.categories[2].name)
            assert.are.equal("A last", ui.categories[3].name)
        end)

        it("should not build any controls until a tab is opened", function()
            Initialize()

            assert.are_same({}, ControlsIn(UIParent))
            assert.are_same({}, reads)
        end)

        -- All of this together is too much for one frame in Hardcore.
        it("should define or register at most one tab per resume", function()
            local definitions = 0
            for _, tab in pairs(QuestieOptionsEngine.tabs) do
                local initialize = tab.Initialize
                tab.Initialize = function(...)
                    definitions = definitions + 1
                    return initialize(...)
                end
            end
            local thread = coroutine.create(function() QuestieOptionsEngine:Initialize() end)

            local mostInOneResume = 0
            while coroutine.status(thread) ~= "dead" do
                local before = definitions + #ui.categories
                assert(coroutine.resume(thread))
                mostInOneResume = math.max(mostInOneResume, definitions + #ui.categories - before)
            end

            assert.are.equal(3, definitions)
            assert.are.equal(2, #ui.categories)
            assert.are.equal(1, mostInOneResume)
        end)
    end)

    describe("building tabs", function()
        before_each(function()
            Initialize()
        end)

        it("should only build the Blizzard tab that was opened", function()
            local canvas = OpenBlizzardCategory(2)

            assert.are.equal(1, #CheckboxesIn(canvas))
            assert.are.equal(1, #CheckboxesIn(UIParent))
        end)

        it("should only build the first tab when the window opens", function()
            local window = OpenSettings()

            assert.are.equal(2, #CheckboxesIn(window))
        end)

        it("should show current settings on controls as they are built", function()
            settings.parent = true

            local window = OpenSettings()

            local checkboxes = CheckboxesIn(window)
            assert.is_true(checkboxes[1]:GetChecked())
            assert.is_true(checkboxes[2]:IsEnabled())
        end)

        it("should show the tab's controls when it is finished", function()
            local window = OpenSettings()

            assert.is_true(CheckboxesIn(window)[1]:IsVisible())
        end)

        it("should size the scroll area to the tab's content and lay it out", function()
            local canvas = OpenBlizzardCategory(2)

            local scrollChild = ui.FindByTemplate(canvas, "ResizeLayoutFrame")[1]
            local scrollBox = ui.FindByTemplate(canvas, "WowScrollBox")[1]
            -- One control of 30, the gap of 10, and 20 at the bottom
            assert.are.equal(60, scrollChild:GetHeight())
            assert.are.equal(1, scrollChild.layouts)
            assert.are.equal(1, scrollBox.fullUpdates)
        end)

        it("should lay out again each time the tab is shown", function()
            local canvas = OpenBlizzardCategory(2)
            local scrollChild = ui.FindByTemplate(canvas, "ResizeLayoutFrame")[1]

            ui.ClearCanvas(canvas)
            OpenBlizzardCategory(2)

            assert.are.equal(2, scrollChild.layouts)
        end)

        describe("failing", function()
            local function InitializeWithTabs(tabs)
                ui.Restore()
                ui = FakeUI.Install()
                LoadEngineModules()
                QuestieOptionsEngine.tabs = tabs
                Initialize()
            end

            it("should report the error instead of losing it", function()
                InitializeWithTabs({
                    broken = {Initialize = function()
                        return {title = "Broken", items = {bad = {type = "not a real type", title = "Bad"}}}
                    end},
                })

                OpenSettings()

                assert.are.equal(1, #threadErrors)
                assert.is_truthy(threadErrors[1]:find("Unknown settings control type: not a real type", 1, true))
                threadErrors = {}
            end)

            -- Trying again right away would repeat the error every frame
            it("should build the tab again from scratch the next time it is shown", function()
                local isReady = false
                InitializeWithTabs({
                    flaky = {Initialize = function()
                        return {title = "Flaky", items = {
                            option = {type = "checkbox", title = "Option", width = "full", get = function()
                                if not isReady then error("not ready yet") end
                                return true
                            end},
                        }}
                    end},
                })
                local window = OpenSettings()
                assert.are.equal(1, #threadErrors)
                threadErrors = {}

                isReady = true
                QuestieOptionsEngine:HideFrame()
                OpenSettings()

                local checkboxes = CheckboxesIn(window)
                assert.are.equal(1, #checkboxes)
                assert.is_true(checkboxes[1]:IsVisible())
                assert.is_true(checkboxes[1]:GetChecked())
                assert.are.equal(1, #ui.FindAll(window, function(frame) return frame.text == "Flaky" end))
            end)
        end)
    end)

    describe("pacing a build", function()
        local LARGE_TAB_SIZE = 40

        -- Each control reads the clock once, so at this rate the 4 ms budget lasts about four controls.
        local SLOW_CLIENT_SECONDS_PER_CLOCK_READ = 0.001

        local SLOW_CONTROL_SECONDS = 0.003
        -- The budget, and the control that used up the rest of it
        local MOST_SECONDS_PER_FRAME = 0.004 + SLOW_CONTROL_SECONDS

        ---Runs the timers out.
        ---@return number longest The most time the timers took in a single frame
        local function LongestFrame()
            local longest = 0
            while #ui.tickers > 0 do
                local startedAt = ui.clock
                ui.RunFrame()
                longest = math.max(longest, ui.clock - startedAt)
            end
            return longest
        end

        -- Starts building on a slow client and runs it partway, but not to the end.
        local function StartSlowBuild()
            ui.clockStep = SLOW_CLIENT_SECONDS_PER_CLOCK_READ
            QuestieOptionsEngine:ToggleConfigWindow()
            ui.RunFrame()
            ui.RunFrame()
            local built = #CheckboxesIn(ui.categories[1].canvas)
            assert.is_true(built > 0 and built < LARGE_TAB_SIZE, "built " .. built .. " controls")
        end

        before_each(function()
            RegisterLargeTab(LARGE_TAB_SIZE)
            Initialize()
        end)

        it("should create everything in one frame on a fast client", function()
            ui.clockStep = 0

            QuestieOptionsEngine:ToggleConfigWindow()
            ui.RunFrame()

            assert.are.equal(LARGE_TAB_SIZE, #CheckboxesIn(ui.categories[1].canvas))
        end)

        -- The script time limit is much stricter in Hardcore.
        it("should spread out over frames when controls take long to create", function()
            ui.clockStep = SLOW_CLIENT_SECONDS_PER_CLOCK_READ

            QuestieOptionsEngine:ToggleConfigWindow()
            local mostInOneFrame, frames = MostCheckboxesPerFrame(ui.categories[1].canvas)

            assert.are.equal(LARGE_TAB_SIZE, #CheckboxesIn(ui.categories[1].canvas))
            assert.is_true(mostInOneFrame <= 5, "built " .. mostInOneFrame .. " controls in one frame")
            -- Each frame gets the whole budget again, so this doesn't degrade to a control per frame
            assert.is_true(frames <= LARGE_TAB_SIZE / 2, "took " .. frames .. " frames")
        end)

        -- Otherwise a control that takes long to create comes on top of the budget of the frame it resumes in
        it("should count the first control after resuming against the frame's budget", function()
            settingReadSeconds = SLOW_CONTROL_SECONDS

            QuestieOptionsEngine:ToggleConfigWindow()
            local longest = LongestFrame()

            assert.are.equal(LARGE_TAB_SIZE, #CheckboxesIn(ui.categories[1].canvas))
            assert.is_true(longest <= MOST_SECONDS_PER_FRAME + 1e-9, "took " .. longest .. " seconds in one frame")
        end)

        -- An edit box created visible can take the keyboard focus, and a half-built tab looks broken.
        it("should build out of sight, and only show the tab once it is complete", function()
            StartSlowBuild()
            local window = ui.categories[1].canvas

            assert.is_false(CheckboxesIn(window)[1]:IsVisible())

            ui.RunUntilIdle()

            assert.is_true(CheckboxesIn(window)[1]:IsVisible())
        end)

        it("should lay out in a frame of its own after creating the controls", function()
            ui.clockStep = 0
            QuestieOptionsEngine:ToggleConfigWindow()
            ui.RunFrame()
            local scrollChild = ui.FindByTemplate(ui.categories[1].canvas, "ResizeLayoutFrame")[1]
            assert.is_nil(scrollChild.layouts)

            ui.RunFrame()

            assert.are.equal(1, scrollChild.layouts)
        end)

        it("should keep building a tab that was closed in the meantime", function()
            StartSlowBuild()

            QuestieOptionsEngine:HideFrame()
            ui.RunUntilIdle()

            assert.are.equal(LARGE_TAB_SIZE, #CheckboxesIn(ui.categories[1].canvas))
        end)

        it("should refresh the controls that exist so far during a build", function()
            StartSlowBuild()
            local built = CheckboxesIn(ui.categories[1].canvas)
            for key in pairs(settings) do settings[key] = nil end
            for i = 1, LARGE_TAB_SIZE do settings["option" .. i] = true end

            QuestieOptionsEngine:RefreshStates()

            for _, checkbox in ipairs(built) do
                assert.is_true(checkbox:GetChecked())
            end
            ui.RunUntilIdle()
            for _, checkbox in ipairs(CheckboxesIn(ui.categories[1].canvas)) do
                assert.is_true(checkbox:GetChecked())
            end
        end)

        it("should survive the window being reopened during a build", function()
            StartSlowBuild()

            QuestieOptionsEngine:HideFrame()
            QuestieOptionsEngine:ShowFrame()
            ui.RunUntilIdle()

            assert.are.equal(LARGE_TAB_SIZE, #CheckboxesIn(ui.categories[1].canvas))
        end)
    end)

    describe("RefreshStates", function()
        before_each(function()
            Initialize()
        end)

        it("should update dependent controls when a checkbox is clicked, outside of a coroutine", function()
            local window = OpenSettings()
            local checkboxes = CheckboxesIn(window)
            assert.is_false(checkboxes[2]:IsEnabled())

            checkboxes[1]:SetChecked(true)
            checkboxes[1]:Click()

            assert.is_true(settings.parent)
            assert.is_true(checkboxes[2]:IsEnabled())
        end)

        it("should not read settings for a closed window", function()
            OpenSettings()
            QuestieOptionsEngine:HideFrame()
            reads = {}

            QuestieOptionsEngine:RefreshStates()

            assert.are_same({}, reads)
        end)

        it("should skip tabs that aren't showing", function()
            OpenSettings()
            SelectCategory("map")
            reads = {}

            QuestieOptionsEngine:RefreshStates()

            assert.is_nil(reads.parent)
            assert.is_true(reads.mapOption > 0)
        end)

        it("should catch a hidden tab up on changes when it is shown again", function()
            local window = OpenSettings()
            local generalBoxes = CheckboxesIn(window)
            SelectCategory("map")

            settings.parent = true
            settings.dependent = true
            QuestieOptionsEngine:RefreshStates()
            assert.is_false(generalBoxes[1]:GetChecked())

            SelectCategory("general")

            assert.is_true(generalBoxes[1]:GetChecked())
            assert.is_true(generalBoxes[2]:IsEnabled())
        end)

        it("should catch up when the whole window is reopened", function()
            local window = OpenSettings()
            local checkboxes = CheckboxesIn(window)
            QuestieOptionsEngine:HideFrame()

            settings.parent = true
            QuestieOptionsEngine:ShowFrame()

            assert.is_true(checkboxes[1]:GetChecked())
        end)

        describe("with Blizzard's settings panel", function()
            it("should skip a category that was left, and catch up when coming back", function()
                local canvas = OpenBlizzardCategory(1)
                local checkboxes = CheckboxesIn(canvas)
                ui.ClearCanvas(canvas)
                reads = {}

                settings.parent = true
                QuestieOptionsEngine:RefreshStates()
                assert.are_same({}, reads)

                OpenBlizzardCategory(1)
                assert.is_true(checkboxes[1]:GetChecked())
            end)

            it("should skip the open category while the panel itself is closed, and catch up when it opens", function()
                local canvas = OpenBlizzardCategory(1)
                local checkboxes = CheckboxesIn(canvas)
                SettingsPanel:Hide()
                reads = {}

                settings.parent = true
                QuestieOptionsEngine:RefreshStates()
                assert.are_same({}, reads)

                SettingsPanel:Show()
                assert.is_true(checkboxes[1]:GetChecked())
            end)
        end)
    end)

    describe("QueueRefresh", function()
        it("should combine all calls of a frame into one refresh", function()
            local refreshes = 0
            local refreshStates = QuestieOptionsEngine.RefreshStates
            QuestieOptionsEngine.RefreshStates = function(...)
                refreshes = refreshes + 1
                return refreshStates(...)
            end
            Initialize()
            OpenSettings()

            QuestieOptionsEngine:QueueRefresh()
            QuestieOptionsEngine:QueueRefresh()
            assert.are.equal(0, refreshes)

            ui.RunFrame()
            assert.are.equal(1, refreshes)

            QuestieOptionsEngine:QueueRefresh()
            ui.RunFrame()
            assert.are.equal(2, refreshes)
        end)
    end)

    describe("with the real tabs", function()
        local TAB_FILES = {"Advanced", "Auto", "DBM", "General", "Icons", "Map", "Nameplate", "Profiles", "Tracker"}

        local originalDb, originalGlobals

        local function LoadRealTabs()
            QuestieOptionsEngine.tabs = {}
            dofile("Modules/Options/QuestieOptionsDefaults.lua")
            local defaults = QuestieLoader:ImportModule("QuestieOptionsDefaults"):Load()
            Questie.db = {
                profile = defaults.profile,
                char = defaults.char,
                global = defaults.global or {},
                keys = {},
                GetProfiles = function() return {"Default", "Other"} end,
                GetCurrentProfile = function() return "Default" end,
            }

            QuestieLoader:ImportModule("IsleOfQuelDanas").localizedPhaseNames = {"Phase 1", "Phase 2"}
            dofile("Database/Corrections/ContentPhases/ContentPhases.lua")
            local compat = QuestieLoader:ImportModule("QuestieCompat")
            compat.IsAddOnLoaded = function() return false end
            compat.IsSuperTrackingSupported = function() return true end
            local trackerUtils = QuestieLoader:ImportModule("TrackerUtils")
            trackerUtils.IsVoiceOverLoaded = function() return false end
            trackerUtils.IsSpokenLoaded = function() return false end
            trackerUtils.IsTomTomAvailable = function() return false end
            trackerUtils.UsesQuestZoneGrouping = function() return false end
            QuestieLoader:ImportModule("QuestiePopup").Dialogs = {}
            dofile("Modules/Expansions.lua")
            dofile("Modules/Tracker/TrackerCategoryOrder.lua")
            Questie.db.profile.trackerCategoryPresets = { Default = {} }

            for _, tabFile in ipairs(TAB_FILES) do
                dofile("Modules/Options/NativeOptions/NativeOptions" .. tabFile .. ".lua")
            end
        end

        before_each(function()
            originalDb = Questie.db
            originalQuestie.GetIconNameFromPath = Questie.GetIconNameFromPath
            originalQuestie.icons = Questie.icons
            Questie.GetIconNameFromPath = function() return "slay" end
            Questie.icons = setmetatable({}, {__index = function(_, name) return "Icons\\" .. name end})

            local tabGlobals = {
                UnitClass = function() return "Druid" end,
                GetMaxPlayerLevel = function() return 60 end,
                GetLocale = function() return "enUS" end,
                GetCVar = function() return "1" end,
                DBM = {HudMap = {}},
                YES = "Yes", NO = "No", CLOSE = "Close", NONE = "None", DEFAULT = "Default", SETTINGS = "Settings",
                MASTER_VOLUME = "Master", MUSIC_VOLUME = "Music", AMBIENCE_VOLUME = "Ambience", DIALOG_VOLUME = "Dialog",
                FX_VOLUME = "Effects", SELF_HIGHLIGHT_MODE_OUTLINE = "Outline",
            }
            originalGlobals = {}
            for name, value in pairs(tabGlobals) do
                originalGlobals[name] = {_G[name]}
                _G[name] = value
            end
        end)

        after_each(function()
            Questie.db = originalDb
            Questie.GetIconNameFromPath = originalQuestie.GetIconNameFromPath
            Questie.icons = originalQuestie.icons
            for name, original in pairs(originalGlobals) do
                _G[name] = original[1]
            end
        end)

        local function ExpectEveryTabToBuild()
            LoadRealTabs()
            Initialize()
            assert.are.equal(#TAB_FILES, #ui.categories)

            for index, category in ipairs(ui.categories) do
                local canvas = OpenBlizzardCategory(index)
                assert.is_true(#ControlsIn(canvas) > 0)
                for _, control in ipairs(ControlsIn(canvas)) do
                    if control.itemData.type == "dropdown" or control.itemData.type == "fontDropdown" then
                        control.widget.enabled = true
                        control.widget:OpenMenu()
                        assert.is_true(control.widget:IsMenuOpen(), control.itemData.title)
                        control.widget:CloseMenu()
                    end
                end
                ui.ClearCanvas(category.canvas)
            end
        end

        it("builds the draggable quest order and behavior pages with native controls", function()
            LoadRealTabs()
            QuestieOptionsEngine.groupedPages = true
            Initialize()
            SettingsPanel:Hide()
            SelectCategory("order")
            local reorder = ui.FindAll(ActivePage(), function(item) return item.itemData and item.itemData.type == "reorderList" end)
            assert.equal(4, #reorder[1].widget.rows)
            for _, key in ipairs({ "tracker", "style", "auto", "general", "profiles", "advanced" }) do
                SelectCategory(key)
                assert.equal(key, ActivePage().tab.key)
                assert.is_true(#ControlsIn(ActivePage()) > 0)
            end
        end)

        it("should build every tab on the Forever client art", function()
            Questie.IsForever = true

            ExpectEveryTabToBuild()
        end)

        it("should build every tab on the Classic client art", function()
            Questie.IsForever = false

            ExpectEveryTabToBuild()
        end)

        it("should use the General tab as the main category", function()
            LoadRealTabs()

            Initialize()

            assert.are.equal(QuestieOptionsEngine.title, ui.categories[1].name)
            assert.is_nil(ui.categories[1].parent)
            assert.is_truthy(ui.categories[1].canvas:GetName():find("general", 1, true))
        end)

        it("should skip the DBM tab when DBM isn't loaded", function()
            _G.DBM = nil
            LoadRealTabs()

            Initialize()

            assert.are.equal(#TAB_FILES - 1, #ui.categories)
        end)

        it("should show the Season of Discovery rune options on Season of Discovery only", function()
            local originalIsSoD = Questie.IsSoD
            LoadRealTabs()

            Questie.IsSoD = true
            local itemsOnSoD = QuestieOptionsEngine.tabs.icons:Initialize().items.icon_toggles_group.items
            Questie.IsSoD = false
            local itemsElsewhere = QuestieOptionsEngine.tabs.icons:Initialize().items.icon_toggles_group.items
            Questie.IsSoD = originalIsSoD

            for _, key in ipairs({"sod_rune_options", "showSoDRunes", "sodRuneSelection"}) do
                assert.is_true(itemsOnSoD[key].visible, key)
                assert.is_false(itemsElsewhere[key].visible, key)
            end
        end)

        it("should only define and register the tabs at startup", function()
            LoadRealTabs()

            Initialize()

            assert.are.equal(#TAB_FILES, #ui.categories)
            assert.are_same({}, ControlsIn(UIParent))
        end)
    end)
end)
