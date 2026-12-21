describe("Better Map fishing labels", function()
    local mod, ns, profile

    before_each(function()
        local function noop() end
        mod = {defaults = {}}
        ns = {
            Client = "Forever",
            GetModule = function() return mod end,
            Header = function() return {} end,
            MapStitch = {WORLD = 947, viewHooks = {}},
            L = setmetatable({}, {__index = function(_, key) return key end}),
            Safe = {Value = function(value) return value end},
        }
        profile = {}
        local env = setmetatable({
            Questie = {db = {profile = profile}},
            MapUtil = {FindBestAreaNameAtMouse = function() return "Subzone" end},
            CreateFrame = function() return {Hide = noop, SetScript = noop, SetShown = noop} end,
            tinsert = table.insert,
            GetTime = function() return 1 end,
            GetQuestDifficultyColor = function() return {r = 1, g = 1, b = 1} end,
            C_SkillInfo = false, C_Spell = false, GetSpellInfo = false,
            UnitLevel = function() return 40 end,
            C_Map = {GetMapInfo = function(id) return {name = "Zone " .. id} end},
        }, {__index = _G})
        assert(loadfile("BetterMap/Data/Forever/Levels.lua"))("DevsQuestTracker", ns)
        assert(loadfile("BetterMap/Data/Forever/Tones.lua"))("DevsQuestTracker", ns)
        assert(loadfile("BetterMap/Data/Forever/Fishing.lua"))("DevsQuestTracker", ns)
        setfenv(assert(loadfile("BetterMap/Map/Extras.lua")), env)("DevsQuestTracker", ns)
        mod.db = {zoneLevels = mod.defaults.zoneLevels, fishingLevels = mod.defaults.fishingLevels}
    end)

    it("omits the frame cap from map defaults and controls", function()
        local options = {}
        mod:ExtraOptions(options)
        assert.is_nil(mod.defaults.mapFpsCap)
        assert.is_nil(options.mapFpsCap)
    end)

    it("only writes map settings on show, refresh, hide and logout, even with stale saved CVars", function()
        local env = getfenv(mod.SetupExtras)
        local function noop() end
        local function frame()
            return setmetatable({
                GetStringWidth = function() return 20 end, GetFrameLevel = function() return 1 end,
                CreateFontString = frame, GetParent = function(self) return self end,
            }, {__index = function() return noop end})
        end
        local hooks, events, writes = {OnShow = {}, OnHide = {}}, {}, {}
        local map = {ScrollContainer = frame(), SetAlpha = noop, shown = true}
        function map:IsShown() return self.shown end
        function map:HookScript(event, fn) table.insert(hooks[event], fn) end
        ns.RegisterEvent = function(_, event, fn) events[event] = fn end
        ns.Look = {Font = noop}
        env.CreateFrame, env.hooksecurefunc, env.C_Timer = frame, noop, {After = noop}
        env._G, env.LibStub = {}, false
        env.InCombatLockdown = function() return false end
        env.GetCVar = function(name) return name == "maxFPS" and "144" or "1" end
        env.SetCVar = function(name, value) table.insert(writes, name .. "=" .. value) end
        env.C_CVar = {SetCVar = env.SetCVar}
        mod.TimeAfter, mod.TimeClose = noop, noop
        mod.char = {cvars = {maxFPS = "60", maxFPSBk = "30", vsync = "1"}}
        mod.db.mapFpsCap, mod.db.coords = 60, true
        mod:SetupExtras(map)
        for _, event in ipairs({"OnHide", "OnShow", "OnHide"}) do
            map.shown = event == "OnShow"
            for _, callback in ipairs(hooks[event]) do callback() end
            mod.RefreshExtras()
        end
        events.PLAYER_LOGOUT()
        assert.is_nil(mod.db.fpsCap60)
        assert.is_nil(mod.db.fpsCapGame)
        local last = {}
        for _, entry in ipairs(writes) do
            local name, value = entry:match("^([^=]+)=(.*)$")
            last[name] = value
        end
        assert.same({mapFade = "1", worldMapShowCursorCoords = "1", worldMapShowPlayerCoords = "1"}, last)
    end)

    it("preserves native badge priority during zoom for raw and already lifted icons", function()
        local stitch = ns.MapStitch
        stitch.artTop, stitch.iconLevel = 2080, 2100
        stitch.QUEST_PIN_BASE, stitch.QUEST_PIN_LEVELS = 132, 128
        local offset = 7202
        local badge = stitch.iconLevel + stitch.QUEST_PIN_BASE + stitch.QUEST_PIN_LEVELS - 1
        local ordinary = stitch.AddonIconLevel({}, true, 2020)
        local complete = stitch.AddonIconLevel({}, true, 2024)
        assert.is_true(badge < ordinary and ordinary < complete)
        assert.equal(ordinary + offset, stitch.AddonIconLevel({}, true, ordinary, offset))
        assert.equal(complete + offset, stitch.AddonIconLevel({}, true, 2024, offset))
        assert.equal(complete + offset, stitch.AddonIconLevel({}, true, complete, offset))
        assert.is_true(stitch.AddonIconLevel({isManualIcon = true}, true, 2016, offset) < stitch.iconLevel + offset)
    end)

    it("leaves the duplicate bottom coordinate bar off on new Forever profiles", function()
        assert.is_false(mod.defaults.coords)
    end)

    it("uses the shared coordinate precision and preserves missing positions", function()
        assert.are.equal("12.5, 50.0", mod.FormatCoords(0.125, 0.5))
        profile.mapCoordinatePrecision = 0
        assert.are.equal("25, 100", mod.FormatCoords(0.25, 1))
        profile.mapCoordinatePrecision = 5
        assert.are.equal("12.50000, 50.00000", mod.FormatCoords(0.125, 0.5))
        assert.are.equal("|cff808080--|r", mod.FormatCoords(0.25, nil))
    end)

    it("only rewrites changed coordinates and refits for precision or zone changes", function()
        local writes, measures = 0, 0
        local pill = {SetWidth = function() end}
        local label = {
            GetParent = function() return pill end,
            GetStringWidth = function() measures = measures + 1 return 50 end,
            SetText = function(self, text) self.name = text end,
            at = {SetWidth = function() end, SetText = function(self, text) writes = writes + 1 self.text = text end},
        }
        for sample = 1, 200 do mod.UpdateCoordPill(label, 0.25, 0.5, 2521) end
        mod.UpdateCoordPill(label, 0.25001, 0.5, 2521)
        assert.are.equal(1, writes)
        assert.are.equal(1, measures)
        mod.UpdateCoordPill(label, 0.26, 0.5, 2521)
        assert.are.equal(2, writes)
        assert.are.equal(1, measures)
        profile.mapCoordinatePrecision = 2
        mod.UpdateCoordPill(label, 0.26, 0.5, 2521)
        assert.are.equal("26.00, 50.00", label.at.text)
        mod.UpdateCoordPill(label, 0.26, 0.5, 1418)
        assert.are.equal("Zone 1418", label.name)
        assert.are.equal(3, measures)
        mod.UpdateCoordPill(label, nil, nil, nil, true)
        assert.are.equal("", label.at.text)
        mod.UpdateCoordPill(label, nil, nil)
        assert.are.equal("|cff808080--|r", label.at.text)
    end)

    it("keeps the zone range and fishing skill on named subzones", function()
        local name, fish = mod.PlaceLabel(2521, 0.5, 0.5, false)
        assert.matches("^Subzone .*%(1%-12%)", name)
        assert.are.equal("Fishing 25", fish)
        mod.db.zoneLevels = false
        assert.are.equal("Subzone", (mod.PlaceLabel(2521, 0.5, 0.5, false)))
    end)

    it("covers the map's level ranges, stitched outdoor zones, and capitals", function()
        for id in pairs(ns.MapLevels) do assert.is_not_nil(ns.MapFishing[id], "Level map " .. id) end
        for id in pairs(ns.MapTones) do assert.is_not_nil(ns.MapFishing[id], "Outdoor map " .. id) end
        for id = 1453, 1458 do assert.are.equal(75, ns.MapFishing[id]) end
    end)

    it("defaults both labels on and toggles them independently", function()
        local options = {}
        mod:ExtraOptions(options, function(info) return mod.db[info] end,
            function(info, value) mod.db[info] = value end)
        assert.is_true(options.zoneLevels.get("zoneLevels"))
        assert.is_true(options.fishingLevels.get("fishingLevels"))
        local name, fish = mod.PlaceLabel(2521, nil, nil, true)
        assert.is_truthy(name:find("(1-12)", 1, true))
        assert.are.equal("Fishing 25", fish)

        options.zoneLevels.set("zoneLevels", false)
        name, fish = mod.PlaceLabel(2521, nil, nil, true)
        assert.are.equal("Zone 2521", name)
        assert.are.equal("Fishing 25", fish)

        options.zoneLevels.set("zoneLevels", true)
        options.fishingLevels.set("fishingLevels", false)
        name, fish = mod.PlaceLabel(2521, nil, nil, true)
        assert.is_truthy(name:find("(1-12)", 1, true))
        assert.is_nil(fish)
    end)

    it("colors reliable Forever thresholds but leaves catch reports neutral", function()
        local env = getfenv(mod.SetupExtras)
        env.C_SkillInfo = {GetSkillLineInfoByID = function() return {name = "Fishing", rank = 225} end}
        local _, river = mod.PlaceLabel(2548, nil, nil, true)
        local _, hyjal = mod.PlaceLabel(2482, 0.5, 0.5, false)
        local _, shen = mod.PlaceLabel(2652, nil, nil, true)
        assert.are.equal("|cff40ff40Fishing 225|r", river)
        assert.are.equal("|cffff4040Fishing 425|r", hyjal)
        assert.are.equal("Fishing: catch reported at 281", shen)
        mod.db.fishingLevels = false
        local _, hidden = mod.PlaceLabel(2652, nil, nil, true)
        assert.is_nil(hidden)
    end)

    it("distinguishes undocumented waters from reported catches", function()
        local _, badlands = mod.PlaceLabel(1418, nil, nil, true)
        local _, shen = mod.PlaceLabel(2652, 0.5, 0.5, false)
        assert.are.equal("Fishing: no documented waters", badlands)
        assert.are.equal("Fishing: catch reported at 281", shen)
    end)
end)
