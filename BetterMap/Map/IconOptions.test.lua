local source = "BetterMap/Map/IconOptions.lua"
local FakeUI = dofile("cli/testData/options/FakeUI.lua")

describe("Map Icons settings", function()
    local popup
    local modules, map, stitch, tab, refreshes, questie, layout, mapIcons, ns

    before_each(function()
        popup = nil
        refreshes = 0
        local function LauncherOption()
            return {get = function() return true end, set = function() end}
        end
        local services = {[false] = {}, [true] = {}}
        modules = {
            QuestFocusButton = {}, HandleSetHyperlink = {}, QuestieTracker = {}, TrackerUtils = {},
            QuestieOptionsEngine = {tabs = {
                general = {Initialize = function()
                    return {items = {
                        interface_options_group = {items = {
                            mapShowHideEnabled = LauncherOption(), minimapButtonEnabled = LauncherOption(),
                        }},
                        level_options_group = {items = {level_options_container = {}}},
                    }}
                end},
                map = {Initialize = function()
                    return {items = {waypoint_header = {}, waypointMapEnabled = {}}}
                end},
            }},
            QuestieOptionsDefaults = {Load = function() return {profile = {}} end},
            Expansions = {Current = 1, Era = 1, Wotlk = 3},
            TaintWatch = {}, QuestieFramePool = {}, QuestieMap = {}, QuestiePartyObjectives = {},
            ActiveQuests = {}, QuestieTooltips = {}, ThreadLib = {},
            Townsfolk = {townsfolk = {["Meeting Stones"] = {1}}, professionTrainers = {[762] = {2}}},
            l10n = function(key, ...) return select("#", ...) > 0 and key:format(...) or key end,
            QuestieOptionsLayout = {},
            QuestieOptionsControls = {},
            QuestieOptionsUtils = {},
            utf8 = {lower = string.lower},
            QuestieMenu = {
                GetTownsfolkIcon = function(key) return key == "Mailbox" and 12345 or 23456 end,
                GetTownsfolkVisibility = function(key, minimap) return services[minimap][key] == true end,
                SetTownsfolkVisibility = function(key, minimap, shown)
                    services[minimap][key] = shown
                    modules.lastTownsfolkChange = {key, minimap, shown}
                end,
            },
            QuestieQuest = {
                RefreshMapIconVisibility = function() refreshes = refreshes + 1 end,
                ToggleNotes = function() end,
                SmoothReset = function() modules.reset = true end,
            },
            QuestieProfessions = {
                professionKeys = {RIDING = 762}, GetProfessionName = function() return "Riding" end,
            },
            MinimapIcon = {},
            ProfessionStations = {stations = {}},
        }
        questie = {db = {
            profile = {enabled = true, enableMapIcons = true, enableMiniMapIcons = true, showAvailableQuests = true},
            char = {vendorList = {Bags = {1}}, townsfolk = {}},
        }}
        local icons = {
            "AVAILABLE", "AVAILABLE_GRAY", "REPEATABLE", "EVENTQUEST", "PVPQUEST", "COMPLETE",
            "REPEATABLE_COMPLETE", "EVENTQUEST_COMPLETE", "PVPQUEST_COMPLETE",
            "SLAY", "LOOT", "OBJECT", "EVENT", "TALK", "INTERACT",
        }
        questie.usedIcons = {[1] = 56789}
        for id, key in ipairs(icons) do questie["ICON_TYPE_" .. key] = id end
        map = {
            WorldIconKey = function(pin) return pin.omIconKey end,
            db = {townsfolk = {mailbox = false}, enabled = true},
            TOWNSFOLK = {{key = "mailbox", name = "Mailboxes", look = {atlas = "Mailbox", texture = 34567}}},
            RefreshQuestIconVisibility = function() end,
            RefreshExplore = function() end,
            AddMenuOptions = function(options, onMap)
                options.routes = {type = "toggle"}
                onMap.routes = {"Routes", icon = 67890}
                options.declutter = {type = "toggle"}
                onMap.declutter = {"Avoid overlap", icon = 67891}
            end,
            Options = function()
                return setmetatable({}, {__index = function()
                    return {get = function() return true end, set = function() end}
                end})
            end,
        }
        stitch = {RefreshIconLayers = function() refreshes = refreshes + 1 end}
        ns = {
            Media = {path = "BetterMap/Media/"},
            QuestPinStyle = {active = {texture = 45678}},
            MapStitch = stitch,
            OutOfCombat = function(_, callback) callback() end,
            MapOptionItem = function(_, option) return {type = option.type == "toggle" and "checkbox"} end,
            GetModule = function() return map end,
            L = setmetatable({}, {__index = function(_, key) return key end}),
        }
        local dialogs = {}
        local env = setmetatable({
            StaticPopupDialogs = dialogs, YES = "Yes", NO = "No",
            StaticPopup_Show = function(key, name, _, choice)
                popup = {dialog = dialogs[key], name = name, choice = choice}
                return popup
            end,
            Questie = questie,
            QuestieLoader = {
                ImportModule = function(_, key) return assert(modules[key], key) end,
                CreateModule = function(_, key) return assert(modules[key], key) end,
            },
            strtrim = function(value) return value:match("^%s*(.-)%s*$") end,
            C_Texture = {GetAtlasInfo = function(atlas) return atlas == "Mailbox" and {} end},
            UnitClassBase = function() return "WARRIOR" end,
        }, {__index = _G})
        setfenv(assert(loadfile("BetterMap/Map/MapIcons.lua")), env)("MapIconTest", ns)
        mapIcons = ns.MapIcons
        setfenv(assert(loadfile("Modules/Options/NativeOptions/NativeOptionsIcons.lua")), env)()
        setfenv(assert(loadfile(source)), env)("MapIconTest", ns)
        setfenv(assert(loadfile("Modules/Options/QuestieOptionsUtils.lua")), env)()
        setfenv(assert(loadfile("Modules/Options/QuestieOptionsControls.lua")), env)()
        setfenv(assert(loadfile("Modules/Options/QuestieOptionsLayout.lua")), env)()
        layout = modules.QuestieOptionsLayout
        tab = modules.QuestieOptionsEngine.tabs.icons:Initialize()
    end)

    it("keeps the full settings size sliders in sync with the two map sliders", function()
        local appearance = tab.items.appearance.items
        modules.QuestieMap.RescaleIcons = function() end
        stitch.PinSets = function() return {} end
        appearance.worldSize.set(nil, 85)
        appearance.miniSize.set(nil, 150, true)
        assert.equal(100, appearance.miniSize.get())
        appearance.miniSize.set(nil, 150, false)
        assert.equal(1.5, mapIcons.Size(true))
        assert.equal(.85, mapIcons.Size(false))
        mapIcons.SetSize(true, nil, .55)
        assert.equal(55, appearance.miniSize.get())
        assert.equal(85, appearance.worldSize.get())
    end)

    it("copies and restores addon sizes without toggling world visibility", function()
        modules.QuestieMap.RescaleIcons = function() end
        local key = "addon:RareScanner:cell:1:0"
        local world = .5
        local row = {section="World map markers", label="Red rare", miniSizeKey=key, control={
            get=function() return false end, set=function() error("Unexpected visibility change") end,
            getSize=function() return world end, setSize=function(v) world=v end,
        }}
        local entries = {row}
        mapIcons.PrepareRows(entries)
        mapIcons.SetSize(true, key, 1.4)
        assert.is_true(mapIcons.Modified(row))
        mapIcons.ApplyTool(entries, "Save Custom")
        mapIcons.ApplyTool(entries, "World to Mini")
        assert.equal(.5, mapIcons.Size(true, key))
        mapIcons.ApplyTool(entries, "Undo")
        assert.equal(1.4, mapIcons.Size(true, key))
        mapIcons.ApplyTool(entries, "Mini to World")
        assert.equal(1.4, world)
        mapIcons.ApplyTool(entries, "Reset", row.section)
        assert.equal(1, mapIcons.Size(true, key))
        assert.is_false(mapIcons.Modified(row))
        mapIcons.ApplyTool(entries, "Custom")
        assert.equal(.5, world)
        assert.equal(1.4, mapIcons.Size(true, key))
    end)

    it("keeps all six objective filters next to their parent with independent size keys", function()
        local rows = mapIcons.PanelRows()
        local parent, count = nil, 0
        for i, row in ipairs(rows) do
            if row.objectiveGroup then parent = i end
            if row.objective then
                count = count + 1
                assert.equal(parent + count, i)
                assert.is_truthy(row.control and row.mini)
                assert.is_truthy(row.sizeKey)
                assert.equal(row.sizeKey, row.miniSizeKey)
            end
        end
        assert.equal(6, count)
    end)

    it("controls four quest groups independently on both surfaces even when linked", function()
        local profile = questie.db.profile
        profile.linkMapIconVisibility=true
        profile.enableObjectives=false
        profile.enableTurnins=true
        modules.QuestiePartyObjectives.ScheduleUpdate=function() end
        modules.QuestieOptionsUtils.DetermineTheme=function() end
        local controls={}
        for _, row in ipairs(mapIcons.PanelRows()) do
            if row.section=="Icon visibility" then controls[row.label]=row end
        end
        assert.is_nil(controls["Quest pins"])
        local active, complete = controls["Active quests"], controls["Show quest turn-ins"]
        local offers, objectives = controls["Available quests"], controls["Objectives"]
        assert.is_false(active.mini.get())
        assert.is_true(active.control.get())
        assert.is_false(objectives.control.get())
        assert.is_false(objectives.mini.get())
        mapIcons.SetOneSurface(active.mini,true)
        mapIcons.SetOneSurface(active.control,false)
        assert.is_true(active.mini.get())
        assert.is_false(active.control.get())
        assert.is_true(complete.control.get())
        assert.is_true(offers.control.get())
        profile.questMapVisibility={[questie.ICON_TYPE_LOOT]=false}
        for _, row in ipairs({offers,objectives,complete,active}) do
            for _, value in ipairs({{false,false},{false,true},{true,true},{true,false},{false,false}}) do
                mapIcons.SetOneSurface(row.control,value[1])
                mapIcons.SetOneSurface(row.mini,value[2])
                assert.equal(value[1], row.control.get())
                assert.equal(value[2], row.mini.get())
                if row==offers then assert.equal(value[1],mapIcons.QuestOffersEnabled()) end
                if row==objectives then
                    assert.equal(value[1],tab.items.objectives.items.SLAYWorld.get())
                    assert.equal(value[2],tab.items.objectives.items.SLAYMini.get())
                    assert.equal(value[1] or value[2],profile.enableObjectives)
                end
            end
        end
        assert.is_false(profile.questMapVisibility[questie.ICON_TYPE_LOOT])
        assert.is_true(mapIcons.Linked())
    end)

    it("pairs surface controls and keeps explicit edits independent with linking on", function()
        questie.db.profile.linkMapIconVisibility=true
        local turnins, quest, count = nil, nil, 0
        for _, entry in ipairs(mapIcons.PanelRows()) do
            if entry.label == "Show quest turn-ins" then turnins=entry end
            if entry.sizeKey == "quest:6" then quest=entry end
            if entry.control == tab.items.turnins.items.COMPLETEMini or entry.mini == tab.items.turnins.items.COMPLETEMini then count=count+1 end
        end
        assert.equal(1,count)
        assert.equal("quest:6",quest.miniSizeKey)
        mapIcons.SetOneSurface(quest.control,false)
        assert.is_false(quest.control.get())
        assert.is_true(quest.mini.get())
        mapIcons.SetOneSurface(quest.mini,false)
        mapIcons.SetOneSurface(quest.control,true)
        assert.is_false(quest.mini.get())
        assert.is_true(quest.control.get())
        assert.is_true(mapIcons.Linked())
        mapIcons.SetOneSurface(turnins.control,false)
        assert.is_false(turnins.control.get())
        assert.is_true(turnins.mini.get())
        mapIcons.SetOneSurface(turnins.mini,false)
        mapIcons.SetOneSurface(turnins.control,true)
        assert.is_false(turnins.mini.get())
        assert.is_true(turnins.control.get())
    end)

    it("keeps separate icon lists and size overrides on the two maps", function()
        local mini, world = {}, {}
        for _, entry in ipairs(mapIcons.MinimapRows()) do
            if entry.sizeKey then mini[entry.sizeKey] = entry.control end
        end
        for _, entry in ipairs(mapIcons.mapList) do
            if entry.sizeKey then world[entry.sizeKey] = entry.control end
        end
        assert.is_nil(mini.boats)
        assert.is_table(world.boats)
        mini["quest:6"].set(nil, false)
        assert.is_false(mini["quest:6"].get())
        assert.is_true(world["quest:6"].get())
        assert.is_table(mini["service:762"])
        local scale
        modules.QuestieMap.RescaleIcons = function() end
        stitch.PinSets = function() return {boats={iconHost={SetScale=function(_,v) scale=v end}}} end
        mapIcons.SetSize(false, nil, 1.5)
        mapIcons.SetSize(false, "boats", 0.5)
        mapIcons.SetSize(true, "quest:6", 1.25)
        assert.equal(0.75, scale)
        assert.equal(1, mapIcons.Size(true))
        assert.equal(1, mapIcons.Size(false, "quest:6"))
        assert.equal(1.25, mapIcons.Size(true, "quest:6"))
    end)

    it("shows the six objective types as off without overwriting preferences or active badges",function()
        questie.db.profile.enableObjectives=false
        local count=0
        for _,e in ipairs(mapIcons.mapList) do
            if e.objective then
                count=count+1
                assert.is_false(e.control.get())
                assert.is_false(e.control.enabled())
            end
        end
        assert.equal(6,count)
        assert.is_true(tab.items.objectives.items.activeWorld.get())
        assert.is_false(tab.items.objectives.items.SLAYMini.get())
        assert.is_true(mapIcons.QuestCategoryVisible(questie.ICON_TYPE_SLAY,false))
        questie.db.profile.enableObjectives=true
        assert.is_true(tab.items.objectives.items.SLAYWorld.get())
    end)
    it("asks before hiding a type and retains the selected type when a pin is recycled", function()
        map.db.townsfolk.mailbox = true
        local pin = {omIconKey = "tf_mailbox"}
        assert.is_true(mapIcons.ConfirmHide(pin))
        assert.equal("Mailboxes", popup.name)
        assert.equal("Yes", popup.dialog.button1)
        assert.equal("No", popup.dialog.button2)
        assert.is_true(popup.dialog.hideOnEscape)
        assert.is_nil(popup.dialog.OnCancel)
        assert.is_true(map.db.townsfolk.mailbox)
        pin.omIconKey = "flight"
        popup.dialog.OnAccept(nil, popup.choice)
        assert.is_false(map.db.townsfolk.mailbox)
        assert.same({"Mailbox", false, false}, modules.lastTownsfolkChange)
        assert.is_nil(map.db.flight)
    end)

    it("hides only the chosen quest type on the world map", function()
        local pin = {UiMapID = 1, data = {Type = "monster", Icon = questie.ICON_TYPE_SLAY}}
        assert.is_true(mapIcons.ConfirmHide(pin))
        assert.equal("Kill objectives", popup.name)
        popup.dialog.OnAccept(nil, popup.choice)
        assert.is_false(mapIcons.QuestCategoryVisible(questie.ICON_TYPE_SLAY, false))
        assert.is_true(mapIcons.QuestCategoryVisible(questie.ICON_TYPE_SLAY, true))
        assert.is_true(mapIcons.QuestCategoryVisible(questie.ICON_TYPE_LOOT, false))
    end)

    it("hides only world riding trainers even when a visible manual pin has no explicit checkmark", function()
        modules.Townsfolk.professionTrainers = {}
        tab = modules.QuestieOptionsEngine.tabs.icons:Initialize()
        assert.is_not_nil(tab.items["Profession trainers"].items["762World"])
        local pin = {UiMapID = 1412, manualType = 762, data = {Type = "manual", Name = "Kar Stormsinger"}}
        assert.is_true(mapIcons.ConfirmHide(pin))
        assert.equal("Riding trainers", popup.name)
        assert.is_nil(modules.lastTownsfolkChange)
        popup.dialog.OnAccept(nil, popup.choice)
        assert.same({762, false, false}, modules.lastTownsfolkChange)
    end)

    it("leaves minimap, party and unsupported markers alone", function()
        assert.is_false(mapIcons.ConfirmHide({miniMapIcon = true, omIconKey = "active"}))
        assert.is_false(mapIcons.ConfirmHide({omIconKey = "group"}))
        assert.is_false(mapIcons.ConfirmHide({omIconKey = "notes"}))
        assert.is_nil(popup)
    end)

    it("offers gathering spells through Blizzard minimap tracking", function()
        local tracked = {id = 1, name = "Find Minerals", spell = 2580, active = true}
        mapIcons.TrackingEntries = function() return {tracked} end
        mapIcons.FindTrackingEntry = function(entry)
            assert.equal(tracked, entry)
            return tracked
        end
        mapIcons.SetTracking = function(entry, shown)
            assert.equal(tracked, entry)
            tracked.active = shown
        end

        assert.is_true(tab.refreshItems())
        assert.is_nil(tab.items.gatheringTracking)
        local rows = tab.items.blizzardTracking.items
        assert.is_nil(rows["1:2580:Find MineralsWorld"])
        local toggle = rows["1:2580:Find MineralsMini"]
        assert.is_true(toggle.get())
        toggle.set(nil, false)
        assert.is_false(toggle.get())
    end)

    it("keeps button visibility controls in settings and leaves shortcuts to the map", function()
        local items = tab.items.mapButtons.items
        assert.is_not_nil(items.mapButtonWorld)
        assert.is_nil(items.choice)
        assert.is_nil(items.favorite)
    end)

    it("shows the marker once and keeps previews for both maps", function()
        local townsfolk = tab.items["Townsfolk and services"].items
        assert.are_equal("|A:Mailbox:18:18|a Mailboxes", townsfolk.mailboxLabel.title[2])
        assert.are_equal("World Map", townsfolk.mailboxWorld.title[2])
        assert.are_equal("Minimap", townsfolk.mailboxMini.title[2])
        assert.is_true(townsfolk.mailboxMini.tooltip[2]:find("|T12345:18:18|t ", 1, true) == 1)
        local quests = tab.items.Quests.items
        assert.are_equal("|T56789:18:18|t Available quests", quests.AVAILABLELabel.title[2])
    end)

    it("searches for a marker and surface without breaking up the row", function()
        local townsfolk = tab.items["Townsfolk and services"].items
        for _, suffix in ipairs({"Label", "World", "Mini"}) do
            local option = townsfolk["mailbox" .. suffix]
            assert.is_true(layout.MatchesSearch(option, "minimap mailboxes"))
            assert.is_false(layout.MatchesSearch(option, "minimap auctioneer"))
        end
        local ping = tab.items["Navigation and players"].items
        assert.is_true(layout.MatchesSearch(ping.pingLabel, "map ping"))
        assert.is_false(layout.MatchesSearch(ping.pingLabel, "minimap ping"))
    end)

    it("places a filtered marker and both checkboxes on one line", function()
        local ui = FakeUI.Install()
        local parent = CreateFrame("Frame", nil, UIParent)
        local controls = {}
        local ok, err = pcall(layout.Build, parent, tab.items["Townsfolk and services"].items, 585, 2, function(control)
            controls[#controls + 1] = control
        end, "mailboxes")
        ui.Restore()
        assert(ok, err)
        assert.are_equal(3, #controls)
        local y = select(5, controls[1]:GetPoint(1))
        for index = 2, 3 do
            assert.are_equal(y, select(5, controls[index]:GetPoint(1)))
        end
        assert.is_false(controls[2].widget:GetChecked())
        assert.is_false(controls[3].widget:GetChecked())
    end)

    it("merges either column without enabling hidden types and keeps the union on unlink", function()
        local general, offers = tab.items.General.items, tab.items.Quests.items
        assert.is_false(general.linkVisibility.get())
        general.questieWorld.set(nil, false)
        offers.AVAILABLEWorld.set(nil, false)
        offers.REPEATABLEMini.set(nil, false)
        offers.EVENTQUESTWorld.set(nil, false)
        offers.EVENTQUESTMini.set(nil, false)
        local before = refreshes
        general.linkVisibility.set(nil, true)
        assert.equal(before + 1, refreshes)
        assert.is_true(general.questieWorld.get() and general.questieMini.get())
        assert.is_true(offers.AVAILABLEWorld.get() and offers.AVAILABLEMini.get())
        assert.is_true(offers.REPEATABLEWorld.get() and offers.REPEATABLEMini.get())
        assert.is_false(offers.EVENTQUESTWorld.get() or offers.EVENTQUESTMini.get())
        offers.AVAILABLEMini.set(nil, false)
        assert.is_false(offers.AVAILABLEWorld.get())
        offers.AVAILABLEWorld.set(nil, true)
        assert.is_true(offers.AVAILABLEMini.get())
        mapIcons.SetProfileVisibility("enableMiniMapIcons", false)
        assert.is_false(general.questieWorld.get())
        general.questieWorld.set(nil, true)
        assert.is_true(general.questieMini.get())
        tab = modules.QuestieOptionsEngine.tabs.icons:Initialize()
        assert.is_true(tab.items.General.items.linkVisibility.get())
        tab.items.General.items.linkVisibility.set(nil, false)
        assert.is_true(offers.REPEATABLEMini.get())
        offers.REPEATABLEWorld.set(nil, false)
        assert.is_true(offers.REPEATABLEMini.get())
    end)

    it("links services, group controls and right-click hiding but leaves world-only markers alone", function()
        local general, services = tab.items.General.items, tab.items["Townsfolk and services"].items
        services.mailboxMini.set(nil, true)
        general.searchPinsWorld.set(nil, true)
        general.linkVisibility.set(nil, true)
        assert.is_true(services.mailboxWorld.get())
        assert.is_true(general.searchPinsMini.get())
        general.vendorsMini.set(nil, true)
        assert.is_true(general.vendorsWorld.get())
        assert.is_true(mapIcons.ConfirmHide({omIconKey = "tf_mailbox"}))
        assert.is_truthy(popup.dialog.text:find("Both maps", 1, true))
        popup.dialog.OnAccept(nil, popup.choice)
        assert.is_false(services.mailboxWorld.get() or services.mailboxMini.get())
        mapIcons.SetWorldServiceVisible("mailbox", "Mailbox", false, true)
        assert.is_true(services.mailboxMini.get())
        services.mailboxMini.set(nil, false)
        assert.is_false(services.mailboxWorld.get())
        assert.is_true(mapIcons.ConfirmHide({omIconKey = "ping"}))
        assert.is_truthy(popup.dialog.text:find("World map only", 1, true))
    end)

    it("preserves native trainer visibility with adjustable individual trainers when linked", function()
        local entry = {service = "Profession trainers", active = true}
        mapIcons.FindTrackingEntry = function(filter) if filter.service == entry.service then return entry end end
        mapIcons.SetTracking = function(filter, shown) filter.active = shown end
        local general = modules.QuestieOptionsEngine.tabs.icons:Initialize().items.General.items
        general.linkVisibility.set(nil, true)
        assert.is_false(entry.active)
        assert.is_true(general.trainersWorld.get() and general.trainersMini.get())
        general.trainersMini.set(nil, false)
        assert.is_false(general.trainersWorld.get() or general.trainersMini.get())
    end)

    it("changes world and minimap quest choices independently", function()
        local items = tab.items.Quests.items
        assert.is_true(items.AVAILABLEWorld.get())
        assert.is_true(items.AVAILABLEMini.get())

        items.AVAILABLEWorld.set(nil, false)
        assert.is_false(items.AVAILABLEWorld.get())
        assert.is_true(items.AVAILABLEMini.get())

        items.AVAILABLEMini.set(nil, false)
        items.AVAILABLEWorld.set(nil, true)
        assert.is_true(items.AVAILABLEWorld.get())
        assert.is_false(items.AVAILABLEMini.get())
        assert.are_equal(3, refreshes)
    end)

    it("combines shared categories and leaves world-only icons on the world map", function()
        local items = tab.items["Townsfolk and services"].items
        items.mailboxMini.set(nil, true)
        assert.are_same({"Mailbox", true, true}, modules.lastTownsfolkChange)
        assert.is_false(map.db.townsfolk.mailbox)
        items.mailboxWorld.set(nil, true)
        assert.are_same({"Mailbox", false, true}, modules.lastTownsfolkChange)
        assert.is_true(map.db.townsfolk.mailbox)

        items = tab.items["Navigation and players"].items
        assert.is_nil(items.pingMini)
        items.pingWorld.set(nil, false)
        assert.is_false(stitch.IconLayerVisible("ping"))
        assert.is_true(stitch.IconLayerVisible("userpins"))
    end)

    it("includes the existing quest controls, waypoints and service categories in the same tab", function()
        assert.are_equal("Map Icons", tab.title)
        local appearance = tab.items.appearance.items
        assert.is_nil(appearance.map_settings_group.items.enableMapToggle)
        assert.is_nil(appearance.minimap_settings_group.items.enableMiniMapToggle)
        assert.is_nil(tab.items.icon_toggles_group.items.townsfolkOptions)
        assert.is_not_nil(appearance.map_settings_group.items.hideUnexploredMapIconsToggle)
        assert.is_not_nil(appearance.minimap_settings_group.items.fadeOverPlayer)
        assert.is_true(appearance.iconThemePicker ~= nil)
        assert.is_not_nil(appearance.icon_scales_group.items.availableScale)
        assert.is_true(appearance.icon_overrides_group.items.iconTypeSlay ~= nil)
        assert.is_true(tab.items.icon_toggles_group.items.showObjectivesToggle ~= nil)
        assert.is_true(tab.items.icon_toggles_group.items.hideMapIconsForUntrackedToggle ~= nil)
        assert.is_not_nil(tab.items.show_icons)
        assert.are_equal(tab.items.icon_toggles_group.items.showObjectivesToggle, mapIcons.objectivesOption)
        assert.is_true(tab.items.turnins.items.COMPLETEWorld ~= nil)
        assert.is_true(tab.items.objectives.items.SLAYMini ~= nil)
        assert.is_true(tab.items.questLevels.items.level_options_container ~= nil)
        assert.is_true(tab.items.questWaypoints.items.waypointMapEnabled ~= nil)
        assert.is_not_nil(tab.items.worldMarkers.items.questAreasWorld)
        assert.is_not_nil(tab.items.worldMarkers.items.battlegroundFlagsWorld)
        assert.is_not_nil(tab.items["Navigation and players"].items.corpseWorld)
        assert.is_nil(modules.QuestieOptionsEngine.tabs.general:Initialize().items.level_options_group)
        assert.is_true(tab.items["Townsfolk and services"].items["Meeting StonesMini"] ~= nil)
        assert.is_true(tab.items["Profession trainers"].items["762World"] ~= nil)
        assert.is_true(tab.items.Vendors.items.BagsMini ~= nil)
        assert.is_nil(tab.items.worldMarkerBehavior.items.routes)
        assert.are_equal("|T67891:18:18|t Avoid overlap", tab.items.worldMarkerBehavior.items.declutter.title[2])
    end)

    it("keeps independent layers usable and preserves the selections behind the master switch", function()
        local general = tab.items.General.items
        tab.items.show_icons.set(nil, false)
        assert.is_false(general.questieWorld.enabled())
        assert.is_false(general.vendorsMini.enabled())
        assert.is_false(general.trainersWorld.enabled())
        assert.is_false(tab.items.Vendors.items.BagsMini.enabled())
        assert.is_true(general.flightMini.enabled())
        assert.is_true(general.searchPinsMini.enabled())
        assert.is_false(mapIcons.objectivesOption.enabled())
        tab.items.show_icons.set(nil, true)
        assert.is_true(general.questieWorld.get())
        assert.is_true(general.questieMini.get())
        assert.is_true(mapIcons.objectivesOption.enabled())
    end)

    it("groups service switches by surface without changing other categories", function()
        local general = tab.items.General.items
        general.vendorsMini.set(nil, true)
        assert.are_same({"Bags", true, true}, modules.lastTownsfolkChange)
        general.trainersWorld.set(nil, true)
        assert.are_same({762, false, true}, modules.lastTownsfolkChange)
    end)

    it("uses a single native trainer filter when the minimap provides one", function()
        local tracked = {id = 2, name = "Trainers", service = "Profession trainers", active = true}
        mapIcons.TrackingEntries = function() return {tracked} end
        mapIcons.FindTrackingEntry = function(entry) if entry.service == tracked.service then return tracked end end
        mapIcons.SetTracking = function(entry, shown) entry.active = shown end
        local items = modules.QuestieOptionsEngine.tabs.icons:Initialize().items
        assert.is_nil(items.blizzardTracking)
        assert.is_nil(items["Profession trainers"].items.allTrainersMini)
        assert.is_true(items.General.items.trainersMini.get())
        items.General.items.trainersMini.set(nil, false)
        assert.is_false(tracked.active)
    end)

    it("keeps map overlays out of icon settings even when they are on the map menu", function()
        for _, key in ipairs({"coords", "zoneLevels", "fishingLevels", "routes", "foundOnly", "dungeonMaps",
            "dungeonInside", "dungeonLevels", "dungeonMinimap", "entranceClick", "questSource", "bgMaps"}) do
            assert.is_false(mapIcons.IsIconOption(key, {[key] = true}))
        end
    end)

    it("pairs native appearance controls and retains surface-specific gates", function()
        local appearance = tab.items.appearance.items
        for _, pair in ipairs({
            {"globalScale", "globalMiniMapScale"}, {"globalTownsfolkScale", "globalMiniMapTownsfolkScale"},
            {"alwaysGlowMap", "alwaysGlowMinimap"}, {"questObjectiveColors", "questMinimapObjectiveColors"},
        }) do
            local world, mini = appearance[pair[1]], appearance[pair[2]]
            assert.is_true(world.newline)
            assert.is_false(mini.newline)
            assert.is_true(world.order < mini.order)
            assert.are_equal("half", world.width)
            assert.are_equal("half", mini.width)
        end
        tab.items.General.items.questieWorld.set(nil, false)
        assert.is_false(appearance.alwaysGlowMap.enabled())
        assert.is_true(appearance.alwaysGlowMinimap.enabled())
    end)

    it("keeps surface master toggles independent and updates the available quest filter", function()
        tab.items.General.items.questieWorld.set(nil, false)
        assert.is_false(questie.db.profile.enableMapIcons)
        assert.is_true(questie.db.profile.enableMiniMapIcons)
        assert.is_true(mapIcons.objectivesOption.enabled())
        tab.items.General.items.questieMini.set(nil, false)
        assert.is_false(mapIcons.objectivesOption.enabled())
        assert.is_false(tab.items.Quests.items.showAvailable.enabled())
        tab.items.General.items.questieWorld.set(nil, true)
        assert.is_true(mapIcons.objectivesOption.enabled())

        tab.items.Quests.items.showAvailable.set(nil, false)
        assert.is_false(questie.db.profile.showAvailableQuests)
        assert.is_true(modules.reset)
    end)

    it("enables exploration pins without turning on exploration counts", function()
        local navigation = tab.items["Navigation and players"].items
        navigation.exploreWorld.set(nil, true)
        assert.is_true(navigation.exploreWorld.get())
        assert.is_false(navigation.exploreCountWorld.get())
    end)
    it("keeps a hidden child preference, copies in both directions and resets one category", function()
        local p = questie.db.profile
        p.enableObjectives, p.linkMapIconVisibility = false, true
        modules.QuestieMap.RescaleIcons = function() end
        stitch.PinSets = function() return {} end
        local rows = {}
        for _, e in ipairs(mapIcons.PanelRows()) do
            if e.objective or e.markerID == "active" then rows[#rows+1] = e end
        end
        local e = rows[2]
        mapIcons.PrepareRows(rows)
        assert.is_false(mapIcons.Modified(e))
        assert.equal("Enable Objectives on this map.",mapIcons.VisibilityHint(e,false))
        mapIcons.Favorite(e)
        mapIcons.PrepareRows(rows)
        assert.is_true(e.star)
        mapIcons.SetOneSurface(e.mini, false)
        mapIcons.SetSize(false,e.sizeKey,1.65)
        assert.is_true(mapIcons.Modified(e))
        mapIcons.ApplyTool(rows,"World to Mini")
        assert.is_true(mapIcons.QuestCategoryVisible(e.mini.category,true))
        assert.equal(1.65,mapIcons.Size(true,e.miniSizeKey))
        mapIcons.ApplyTool(rows,"Undo")
        assert.is_false(mapIcons.QuestCategoryVisible(e.mini.category,true))
        mapIcons.ApplyTool(rows,"Mini to World")
        assert.is_false(mapIcons.QuestCategoryVisible(e.control.category,false))
        mapIcons.ApplyTool(rows,"Reset","Quest objectives")
        assert.is_false(mapIcons.Modified(e))
        assert.is_true(p.linkMapIconVisibility)
        assert.is_false(p.enableObjectives)
    end)

    it("round trips preset choices and sizes through Custom", function()
        local rows = {}
        for _, e in ipairs(mapIcons.PanelRows()) do
            if e.markerID == "active" or e.section == "Vendors" then rows[#rows+1] = e end
        end
        mapIcons.PrepareRows(rows)
        assert.is_true(mapIcons.ApplyTool(rows,"Minimal"))
        assert.is_false(rows[1].control.get())
        assert.is_true(mapIcons.ApplyTool(rows,"Professions"))
        assert.is_true(rows[2].control.get())
        mapIcons.ApplyTool(rows,"Custom")
        assert.is_true(rows[1].control.get())
        assert.is_false(rows[2].control.get())
        mapIcons.ApplyTool(rows,"Save Custom")
        mapIcons.ApplyTool(rows,"Questing")
        assert.is_true(rows[1].mini.get())
        mapIcons.ApplyTool(rows,"Exploration")
        mapIcons.ApplyTool(rows,"Custom")
        assert.is_false(rows[1].mini.get())
    end)

end)
