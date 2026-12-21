describe("Shortest Path flight masters on the minimap", function()
    local env, ns, mod, hbd, row, events, player, pins
    local function noop() end
    local function frame()
        return {
            SetScript = function(self, name, fn) self[name] = fn end,
            SetSize = function(self, w, h) self.size = w assert.equal(w, h) end,
            SetPoint = function(self, _, _, _, x, y) self.x, self.y = x, y end,
            ClearAllPoints = noop, SetParent = noop, SetPropagateMouseClicks = noop, EnableMouse = noop,
            CreateTexture = function()
                return {SetAllPoints = noop, SetAtlas = function(self, name) self.atlas = name end}
            end,
            Show = function(self) self.visible = true end,
            Hide = function(self)
                if self.visible and self.OnHide then self:OnHide() end
                self.visible = false
            end,
            IsShown = function(self) return self.visible end,
            RegisterEvent = noop, UnregisterAllEvents = noop,
        }
    end

    local function refresh()
        mod.RefreshFlightMinimap()
        hbd.updateFrame:OnUpdate(0.4)
        pins = {}
        for pin in pairs(hbd.minimapPins) do pins[pin.node] = pin end
    end

    before_each(function()
        player = {faction = "Horde", class = "MAGE", world = 1, north = -1197.2, west = 29.7}
        events, mod, hbd = {}, {defaults = {}, db = {}, char = {}, QuestieModule = function() return hbd end}, {}
        local modules = {
            HBD = {RegisterCallback = noop, GetPlayerZone = noop,
                GetPlayerWorldPosition = function() return player.west, player.north, player.world end},
            QuestieMenu = {
                GetTownsfolkVisibility = function() return player.regular end,
                SetTownsfolkVisibility = function(_, _, v) player.regular = v end,
            },
            QuestieQuest = {RefreshMapIconVisibility = noop}, QuestieMap = {RescaleIcons = noop},
        }
        ns = {
            Client = "Forever", MapStitch = {}, L = setmetatable({}, {__index = function(_, k) return k end}),
            GetModule = function() return mod end,
            RegisterEvent = function(_, name, fn) events[name] = fn end,
            OutOfCombat = function(_, callback) callback() end,
            BindTerrainWorld = function(pin, world, x, y)
                pin.terrain = {world, x, y}
                pin.ReleaseServiceFloor = function(self) self.terrain = nil end
            end,
        }
        env = setmetatable({
            CreateFrame = frame, CreateFramePool = frame, CreateFromMixins = function() return {} end,
            QuestieLoader = {CreateModule = function() return hbd end, ImportModule = function(_, k) return modules[k] end},
            Questie = {db = {profile = {}}}, ShortestPathForever = {}, ShortestPathForeverCharDB = {taxi = {[22] = true}},
            UnitFactionGroup = function() return player.faction end, UnitClass = function() return "", player.class end,
            bit = {band = function(flags, side) return (flags == 3 or flags == side) and side or 0 end},
            C_Timer = {After = function(_, callback) callback() end}, GetCVar = function() return "0" end,
            C_Minimap = {GetViewRadius = function() return 100 end},
            WorldMapFrame = {pinPools = {}, GetCanvas = noop, AddDataProvider = noop, HookScript = function(_, k, f) events[k] = f end},
            Minimap = {
                IsVisible = function() return true end, GetZoom = function() return 0 end, GetScale = function() return 1 end,
                GetWidth = function() return 200 end, GetHeight = function() return 200 end,
            },
            GameTooltip = {
                IsOwned = function(self, pin) return self.owner == pin end,
                SetOwner = function(self, pin) self.owner, self.lines = pin, {} end,
                AddLine = function(self, text) table.insert(self.lines, text) end,
                Show = noop, Hide = function(self) self.owner = nil end,
            },
        }, {__index = _G})
        env._G = env
        for _, path in ipairs({"Libs/HereBeDragons/HereBeDragons-Pins-2.0", "BetterMap/Data/Forever/FlightData",
            "BetterMap/Map/Flights", "BetterMap/Map/MapIcons", "BetterMap/Map/OtherAddonIcons"}) do
            setfenv(assert(loadfile(path .. ".lua")), env)("DevsQuestTracker", ns)
        end
        events.PLAYER_LOGIN()
        events.PLAYER_ENTERING_WORLD()
        row = nil
        for _, entry in ipairs(ns.MapIconEntries({})) do
            if entry.miniSizeKey == "addon:ShortestPathForever:flight" then row = entry end
        end
        assert.is_table(row)
        refresh()
    end)

    it("places Thunder Bluff correctly before opening the map and hides it beyond the rim", function()
        local pin = pins[22]
        assert.is_true(pin.visible)
        assert.same({1, -1197.2, 29.7}, pin.terrain)
        assert.same({0, 0}, {pin.x, pin.y})
        player.north, player.west = player.north + 15, player.west + 30
        hbd.updateFrame:OnUpdate(0.4)
        assert.near(30, pin.x, 0.001)
        assert.near(-15, pin.y, 0.001)
        player.west = player.west + 100
        hbd.updateFrame:OnUpdate(0.4)
        assert.is_false(pin.visible)
    end)

    it("matches faction, neutral and druid-only art, excluding battleground nodes", function()
        assert.equal("taxinode_horde", pins[22].Icon.atlas)
        assert.equal("taxinode_undiscovered", pins[80].Icon.atlas)
        assert.is_nil(pins[2])
        assert.is_nil(pins[60])
        assert.is_nil(pins[63])
        player.faction, player.class = "Alliance", "DRUID"
        env.ShortestPathForeverCharDB.taxi = {[2] = true, [80] = true}
        refresh()
        assert.is_nil(pins[22])
        assert.is_nil(pins[59])
        assert.equal("taxinode_alliance", pins[2].Icon.atlas)
        assert.equal("taxinode_alliance", pins[62].Icon.atlas)
        assert.equal("taxinode_neutral", pins[80].Icon.atlas)
    end)

    it("updates the hovered pin on discovery and honors manually corrected paths", function()
        local pin = pins[22]
        pin:OnEnter()
        assert.same({"Thunder Bluff, Mulgore", "Learned"}, env.GameTooltip.lines)
        env.ShortestPathForeverCharDB.taxi[22] = nil
        events.OnHide()
        assert.equal("taxinode_undiscovered", pin.Icon.atlas)
        assert.equal("Not learned", env.GameTooltip.lines[2])
        mod.db.foundOnly = true
        mod.RefreshFlightsFound()
        assert.is_nil(env.GameTooltip.owner)
        assert.is_nil(pin.terrain)
        env.ShortestPathForeverCharDB.taxi[22] = true
        events.TAXI_NODE_STATUS_CHANGED()
        assert.is_table(hbd.minimapPins[pin])
        assert.equal("taxinode_horde", pin.Icon.atlas)
    end)

    it("keeps world sizing and visibility independent of saved minimap choices", function()
        local pin = pins[22]
        row.control.set(nil, false)
        row.control.setSize(1.75)
        ns.MapIcons.SetSize(true, "addon:ShortestPathForever", 1.5)
        ns.MapIcons.SetSize(true, row.miniSizeKey, 0.5)
        assert.equal(12, pin.size)
        assert.is_true(row.mini.get())
        ns.MapIcons.PrepareRows({row})
        ns.MapIcons.ApplyTool({row}, "Save Custom")
        row.mini.set(nil, false)
        assert.is_nil(next(hbd.minimapPins))
        ns.MapIcons.ApplyTool({row}, "Custom")
        assert.is_table(hbd.minimapPins[pin])
        assert.is_false(row.control.get())
        assert.equal(1.75, row.control.getSize())
        assert.same({taxi = {[22] = true}}, env.ShortestPathForeverCharDB)
    end)

    it("yields to regular tracking without changing either saved choice", function()
        ns.MapIcons.SetMinimapServiceVisible("Flight Master", true)
        assert.is_nil(next(hbd.minimapPins))
        assert.is_false(row.mini.enabled())
        assert.is_true(row.mini.storedVisible())
        ns.MapIcons.SetMinimapServiceVisible("Flight Master", false)
        assert.is_table(hbd.minimapPins[pins[22]])
        row.mini.set(nil, false)
        events.PLAYER_ENTERING_WORLD()
        assert.is_nil(next(hbd.minimapPins))
    end)

    it("tracks changes in Blizzard's live flight filter even when the map is closed", function()
        env.Enum = {MinimapTrackingFilter = {TaxiNode = 8}}
        env.MinimapConstants = {OPTIONAL_FILTERS = {[8] = true}}
        env.C_Minimap.GetNumTrackingTypes = function() return 1 end
        env.C_Minimap.GetTrackingFilter = function() return {filterID = 8} end
        env.C_Minimap.GetTrackingInfo = function() return {active = player.tracking, name = "Flight Master"} end
        player.tracking = true
        events.MINIMAP_UPDATE_TRACKING()
        assert.is_nil(next(hbd.minimapPins))
        assert.matches("Turn off", ns.MapIcons.VisibilityHint(row, true))
        player.tracking = false
        events.MINIMAP_UPDATE_TRACKING()
        assert.is_table(hbd.minimapPins[pins[22]])
    end)

    it("ignores a cached Shortest Path row if the provider is absent at startup", function()
        row.mini.set(nil, false)
        env.ShortestPathForever = nil
        row.mini.set(nil, true)
        events.PLAYER_ENTERING_WORLD()
        assert.is_nil(next(hbd.minimapPins))
        for _, entry in ipairs(ns.MapIconEntries({})) do
            assert.not_equal(row.miniSizeKey, entry.miniSizeKey)
        end
    end)
end)
