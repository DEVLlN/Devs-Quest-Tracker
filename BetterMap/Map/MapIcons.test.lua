describe("Shared map icon activation", function()
    local icons, queued, tracked, zoom, route, accepted, stitched
    local selected, preview, shift, modules

    before_each(function()
        queued, tracked, zoom, route = nil, nil, nil, nil
        accepted, stitched = true, true
        selected, preview, shift = nil, nil, false
        modules = {
            TrackerUtils = {},
            QuestFocusButton = {SelectQuest = function(id) selected = id return true end},
            QuestieTracker = {Update = function() end},
            HandleSetHyperlink = {TryShowQuestTooltip = function(link) preview = link end},
        }
        local map = {
            IsStitched = function() return stitched end,
            ToWorld = function(_, x, y) return x / 2, y / 2 end,
        }
        local ns = {
            GetModule = function() return map end,
            MapStitch = {
                Rect = function(id) return id == 12 end,
                GlideToWorld = function(...) zoom = {...} end,
            },
            OutOfCombat = function(_, callback) queued = callback end,
        }
        local env = setmetatable({
            QuestieLoader = {ImportModule = function(_, key) return modules[key] or {} end},
            IsShiftKeyDown = function() return shift end,
            IsControlKeyDown = function() return modules.ctrl end, IsAltKeyDown = function() return false end,
            C_QuestLog = {IsOnQuest = function(id) return accepted and id == 42 end},
            C_SuperTrack = {
                SetSuperTrackedQuestID = function(id) tracked = id end,
                GetSuperTrackedQuestID = function() return tracked end,
            },
            _G = {ShortestPathForever = {API = {
                Navigate = function(...) route = {...} end,
                RouteToFocusedMapQuest = function(...) route = {...} end,
            }}},
        }, {__index = _G})
        setfenv(assert(loadfile("BetterMap/Map/MapIcons.lua")), env)("TestMapIcons", ns)
        icons = ns.MapIcons
    end)

    it("respects the Polestar map planning switch on stitched clicks", function()
        local env = getfenv(icons.RouteStitchedPoint)
        env._G.ShortestPathForever = nil
        local enabled = false
        env._G.Polestar = {Get = function(key) return key == "nav.mapPlan" and enabled end}
        modules.TrackerUtils.TryPolestarRoute = function(...) route = {...} return true end
        assert.is_false(icons.RouteStitchedPoint(4, .5, .25))
        assert.is_nil(route)
        enabled = true
        assert.is_true(icons.RouteStitchedPoint(4, .5, .25))
        assert.same({4, .5, .25}, route)
    end)

    it("keeps world map inspection local until Shift is pressed with Polestar", function()
        modules.TrackerUtils.PolestarNavigation = function() return {} end
        modules.TrackerUtils.TryPolestarRoute = function(...) route = {...} return true end
        icons.ActivateQuest(42, 12, .2, .5, .1, .25, true, true)
        queued()
        assert.equal(42, selected)
        assert.is_nil(route)
        assert.is_nil(tracked)
        shift = true
        icons.ActivateQuest(42, 12, .25, .75, .1, .25, true, false)
        shift = false
        queued()
        assert.same({12,.25,.75}, route)
    end)

    it("sends exact map and minimap destinations to Polestar without a second route", function()
        local calls = {}
        modules.TrackerUtils.TryPolestarRoute = function(...) calls[#calls+1] = {...} return true end
        icons.FocusQuest(42, 12, .1, .4, true)
        queued()
        assert.equal(42, selected)
        assert.is_nil(tracked)
        icons.ActivateMinimapQuest(42, 12, .2, .3)
        queued()
        shift = true
        icons.ActivateMinimapQuest(42, 12, .25, .55, false, "Boars")
        queued()
        assert.same({{12,.1,.4}, {12,.25,.55,"Boars"}}, calls)
        assert.is_nil(route)
    end)

    it("Ctrl-click pins only accepted quests and skips selection and routing", function()
        local count = 0
        modules.ctrl = true
        modules.QuestieTracker.ToggleQuestPin = function(id)
            assert.equal(42, id)
            count = count + 1
        end
        icons.ActivateMinimapQuest(42, 12, .32, .61)
        accepted = false
        icons.ActivateMinimapQuest(42, 12, .32, .61, true)
        assert.equal(1, count)
        assert.is_nil(queued)
        assert.is_nil(selected)
        assert.is_nil(route)
    end)

    it("selects locally without zoom or routing and Shift-click uses the clicked spot", function()
        icons.ActivateMinimapQuest(42, 12, .32, .61)
        queued()
        assert.equal(42, selected)
        assert.is_nil(tracked)
        assert.is_nil(zoom)
        assert.is_nil(route)
        shift = true
        icons.ActivateMinimapQuest(42, 12, .15, .91, false, "Boars")
        shift = false
        queued()
        assert.same({"DevsQuestTracker",12,.15,.91,"Boars"}, route)
    end)

    it("still selects when Shortest Path Forever is absent", function()
        getfenv(icons.ActivateMinimapQuest)._G.ShortestPathForever = nil
        shift = true
        icons.ActivateMinimapQuest(42, 12, .4, .5)
        queued()
        assert.equal(42, selected)
        assert.is_nil(route)
    end)

    it("drops abandoned quests and previews or routes to offers without selecting them", function()
        shift = true
        icons.ActivateMinimapQuest(42, 12, .1, .9)
        accepted = false
        queued()
        assert.is_nil(route)
        shift = false
        icons.ActivateMinimapQuest(22, 12, .5, .6, true)
        queued()
        assert.equal("questie:22:0", preview)
        shift = true
        icons.ActivateMinimapQuest(22, 12, .5, .6, true, "Giver")
        queued()
        assert.same({"DevsQuestTracker",12,.5,.6,"Giver"}, route)
        assert.is_nil(selected)
    end)

    it("keeps favorites and custom settings separate for identically labeled marker crops across sessions", function()
        local env = getfenv(icons.PrepareRows)
        local previous = "World map markers/ RSEntity # 123  |cffe0b965RareScanner|r"
        local tools = {stars={[previous]=true}, original={}, custom={rows={[previous]={world={size=.65,on=false}}}}}
        local profile = {iconTools=tools}
        env.Questie = {db={profile=profile}}
        env.InCombatLockdown = function() return false end
        local function marker(column, size)
            return {section="World map markers",label="Shared label",source="RareScanner",control={
                catalogKey="RareScanner:cell:"..column..":0", oldLabels={"RSEntity # 123"},
                get=function() return false end, storedVisible=function() return true end,
                getSize=function() return size end, setSize=function(v) size=v end,
                set=function() error("A disabled parent should not overwrite the child setting") end,
            }}
        end
        local rows = {marker(1,.5),marker(7,1.35)}
        icons.PrepareRows(rows)
        assert.is_true(rows[1].star)
        assert.equal(.65,tools.custom.rows[rows[1].prefKey].world.size)
        icons.Favorite(rows[1])
        icons.ApplyTool(rows,"Save Custom")
        assert.is_true(tools.custom.rows[rows[1].prefKey].world.on)
        local fresh = {marker(7,1),marker(1,1)}
        icons.PrepareRows(fresh)
        assert.is_true(fresh[1].star)
        assert.is_nil(fresh[2].star)
        icons.ApplyTool(fresh,"Custom")
        assert.equal(1.35,fresh[1].control.getSize())
        assert.equal(.5,fresh[2].control.getSize())
    end)

    it("points service visibility help to the remaining overlap settings", function()
        getfenv(icons.VisibilityHint).Questie = {db={profile={}}}
        assert.matches("World map marker behavior", icons.VisibilityHint({section="Town services"}, false))
    end)

    it("measures a live marker relative to panel and slider scale", function()
        local pin = {IsVisible=function() return true end, GetWidth=function() return 24 end, GetEffectiveScale=function() return 1 end}
        local panel = {GetEffectiveScale=function() return 0.8 end}
        local stitch = {GetPinSet=function() return {pins={pin}} end}
        local ns = {GetModule=function() return {} end, MapStitch=stitch}
        setfenv(assert(loadfile("BetterMap/Map/MapIcons.lua")),getfenv(icons.Measure))("Test",ns)
        assert.equal(20,math.floor(ns.MapIcons.Measure({sizeKey="tf_inn",control={}},false,panel,1.5)+0.5))
    end)

    it("centers a Questie objective and routes once the quest is focused", function()
        local pin = {UiMapID = 12, x = 25, y = 75, data = {Id = 42, Type = "monster", QuestData = {}}}
        assert.is_true(icons.ActivateQuestie(pin))
        assert.are_same({0.125, 0.375, 6}, zoom)
        assert.is_nil(tracked)
        queued()
        assert.are_equal(42, tracked)
        assert.are_same({42, 12, 0.25, 0.75}, route)
    end)

    it("centers an available quest at its controller coordinates without focusing it", function()
        stitched = false
        local pin = {UiMapID = 12, x = 25, y = 75, data = {Id = 42, Type = "available", QuestData = {}}}
        assert.is_true(icons.ActivateQuestie(pin, 0.2, 0.4))
        assert.are_same({0.2, 0.4, 6}, zoom)
        assert.is_nil(queued)
    end)

    it("keeps the zone map fallback and rechecks accepted quests deferred during combat", function()
        stitched = false
        local pin = {UiMapID = 12, x = 25, y = 75, data = {Id = 42, Type = "complete", QuestData = {}}}
        assert.is_false(icons.ActivateQuestie(pin))
        assert.is_nil(zoom)
        accepted = false
        queued()
        assert.is_nil(tracked)
        assert.is_nil(route)
    end)

    it("passes non-quest icon clicks to the owning handler", function()
        local pin = {OnClick = function(self) return self end}
        assert.are_equal(pin, icons.Activate(pin))
    end)
end)

describe("Shared minimap tracking", function()
    it("uses one flight marker and resolves the current filter index when applying a choice", function()
        local native, manual, index, changed = true, true, 1
        local events = {}
        local map = {ShouldShowManualIcon = function() return manual end}
        local modules = {
            QuestieMap = map,
            Townsfolk = {professionTrainers = {}},
            QuestieMenu = {
                GetTownsfolkVisibility = function() return manual end,
                SetTownsfolkVisibility = function(_, _, shown) manual = shown end,
            },
            QuestieQuest = {RefreshMapIconVisibility = function() end},
        }
        local env = setmetatable({
            Questie = {db = {}},
            QuestieLoader = {ImportModule = function(_, key) return modules[key] end},
            Enum = {MinimapTrackingFilter = {TaxiNode = 8}},
            MinimapConstants = {OPTIONAL_FILTERS = {[8] = true}},
            C_Minimap = {
                GetNumTrackingTypes = function() return 2 end,
                GetTrackingFilter = function(i) if i == index then return {filterID = 8} end end,
                GetTrackingInfo = function() return {name = "Flight Master", active = native} end,
            },
            MinimapUtil = {SetTrackingFilterByFilterIndex = function(i, shown)
                changed, native = i, shown
                events.MINIMAP_UPDATE_TRACKING()
            end},
        }, {__index = _G})
        local ns = {
            GetModule = function() return {} end,
            MapStitch = {},
            RegisterEvent = function(_, name, callback) events[name] = callback end,
            OutOfCombat = function(_, callback) callback() end,
        }
        setfenv(assert(loadfile("BetterMap/Map/MapIcons.lua")), env)("TestMapIcons", ns)
        env.QuestieLoader.ImportModule = function() error("unexpected runtime import") end
        events.PLAYER_LOGIN()
        env.Questie.db.profile = {}
        local rescaled = false
        function map:RescaleIcons() rescaled = true end
        ns.MapIcons.SetSize(true, "active", 1.5)
        assert.is_true(rescaled)
        assert.equal(1.5, ns.MapIcons.Size(true, "active"))
        local pin = {manualType = "Flight Master", miniMapIcon = true}
        assert.is_false(map.ShouldShowManualIcon(pin))
        assert.is_true(ns.MapIcons.MinimapServiceVisible("Flight Master"))
        index = 2
        ns.MapIcons.SetMinimapServiceVisible("Flight Master", false)
        assert.are_equal(2, changed)
        assert.is_false(native)
        assert.is_false(manual)
        ns.MapIcons.SetMinimapServiceVisible("Flight Master", true)
        assert.is_true(native)
        assert.is_false(manual)
    end)
end)
