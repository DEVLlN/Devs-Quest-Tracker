describe("Forever trainer floors", function()
    local map, mod, events, after, env, pins, lines
    local function Frame(_, _, parent)
        return {
            parent = parent, texture = {a = 0.7},
            SetSize = function(self, w, h) self.size = {w, h} end,
            EnableMouse = function(self, enabled) self.mouse = enabled end,
            ClearAllPoints = function() end,
            SetPoint = function(self, _, _, point, x, y) self.point, self.offset = point, {x, y} end,
            SetAlpha = function(self, alpha) self.alpha = alpha end,
            Hide = function(self) self.shown = false end, Show = function(self) self.shown = true end,
            SetScript = function(self, key, fn) self[key] = fn end,
            CreateTexture = function(_, _, layer)
                return {
                    layer = layer,
                    SetAllPoints = function(self, owner) self.owner = owner end,
                    SetTexture = function(self, path, _, _, filter) self.path, self.filter = path, filter end,
                    SetTexCoord = function(self, ...) self.uv = {...} end,
                }
            end,
        }
    end

    before_each(function()
        map, events, pins, lines = {}, {}, {}, {}
        mod = {defaults = {}, db = {townsfolk = {prof_firstaid = true, classTrainer = true}}}
        local modules = {
            QuestieMap = map, QuestieMenu = {GetTownsfolkIcon = function() return 1 end},
            QuestieProfessions = {professionKeys = {}},
        }
        env = setmetatable({
            QuestieLoader = {ImportModule = function(_, name) return modules[name] end},
            CreateFrame = Frame,
            C_Timer = {After = function(_, fn) after = fn end},
            C_Map = {GetBestMapForUnit = function() return 1456 end, GetAreaInfo = function() end},
            GetSubZoneText = function() return "The Pools of Vision" end,
            GetMinimapZoneText = function() return "Thunder Bluff" end,
            UnitClass = function() return "Paladin", "PALADIN" end,
            UnitFactionGroup = function() return "Horde" end,
            bit = {band = function(a) return a end},
            wipe = function(t) for k in pairs(t) do t[k] = nil end end,
            GameTooltip = {
                AddLine = function(_, label) lines[#lines + 1] = label end,
                SetOwner = function() end, Show = function() end,
            },
            geterrorhandler = function() return error end,
        }, {__index = _G})
        local ns = {
            Client = "Forever", GetModule = function() return mod end,
            RegisterEvent = function(_, event, fn) events[event] = fn end,
            Safe = {Call = function(fn, ...) return fn(...) end},
            L = setmetatable({}, {__index = function(_, k) return k end}),
            Media = {tex = "BetterMap/Media/Textures/Forever/"},
            MapStitch = {
                AlignTile = function() end,
                IsBuilt = function() return true end, PinSet = function() return {} end,
                GetPinSet = function() end, Rect = function() return 0, 1, 0, 1 end,
                AddPin = function(_, x, y, _, data)
                    local pin = Frame()
                    pin.data, pin.x, pin.y = data, x, y
                    pins[data.npcID] = pin
                    return pin
                end,
            },
        }
        setfenv(assert(loadfile("BetterMap/Map/Townsfolk.lua")), env)("Test", ns)
        events.PLAYER_ENTERING_WORLD()
    end)

    it("points up from the cave, then down from the rise, without moving either icon", function()
        local firstAid, paladin = Frame(), Frame()
        firstAid.miniMapIcon = true
        map.BindServiceFloor(firstAid, 1456, 2798)
        map.BindServiceFloor(paladin, 1456, 246344)
        local arrow = firstAid.serviceArrow
        assert.equal(firstAid, arrow.parent)
        assert.equal("TOP", arrow.point)
        assert.same({0, 1, 0, 0.5}, arrow.icon.uv)
        assert.same({0, 4}, arrow.offset)
        assert.same({16, 16}, arrow.size)
        assert.is_false(arrow.mouse)
        assert.equal(arrow, arrow.icon.owner)
        assert.equal("OVERLAY", arrow.icon.layer)
        assert.equal("LINEAR", arrow.icon.filter)
        assert.equal("BetterMap/Media/Textures/Forever/Elevation.tga", arrow.icon.path)
        assert.equal(0.7, arrow.alpha)
        assert.equal(arrow, firstAid.texture.serviceArrow)
        assert.equal("Above you  -  Spirit Rise", firstAid.serviceFloorHint)
        assert.is_nil(paladin.serviceArrow)
        env.GetSubZoneText = function() return "Spirit Rise" end
        events.ZONE_CHANGED_INDOORS()
        assert.is_false(arrow.shown)
        assert.is_nil(firstAid.texture.serviceArrow)
        assert.equal("BOTTOM", paladin.serviceArrow.point)
        assert.equal("Below you  -  The Pools of Vision", paladin.serviceFloorHint)
        assert.same({0, 1, 0.5, 1}, paladin.serviceArrow.icon.uv)
        assert.same({0, -4}, paladin.serviceArrow.offset)
    end)

    it("reuses the same texture when a pooled pin changes direction", function()
        local pin = Frame()
        map.BindServiceFloor(pin, 1456, 2798)
        local icon = pin.serviceArrow.icon
        pin:ReleaseServiceFloor()
        env.GetSubZoneText = function() return "Spirit Rise" end
        map.BindServiceFloor(pin, 1456, 246344)
        assert.equal(icon, pin.serviceArrow.icon)
        assert.is_true(pin.serviceArrow.shown)
        assert.same({0, 1, 0.5, 1}, icon.uv)
        assert.equal("BOTTOM", pin.serviceArrow.point)
    end)

    it("ignores other maps, unrelated NPCs, and ambiguous or missing player locations", function()
        local pin = Frame()
        map.BindServiceFloor(pin, 1412, 2798)
        assert.is_nil(pin.serviceFloorHint)
        map.BindServiceFloor(pin, 1456, 999)
        assert.is_nil(pin.serviceFloorHint)
        map.BindServiceFloor(pin, 1456, 2798)
        env.GetMinimapZoneText = function() return "Spirit Rise" end
        events.ZONE_CHANGED()
        assert.is_false(pin.serviceArrow.shown)
        env.GetMinimapZoneText = function() end
        env.C_Map.GetBestMapForUnit = function() end
        events.ZONE_CHANGED_NEW_AREA()
        assert.is_false(pin.serviceArrow.shown)
        env.C_Map.GetBestMapForUnit = function() return 1412 end
        after()
        assert.is_false(pin.serviceArrow.shown)
        assert.equal("Spirit Rise", pin.serviceFloorHint)
    end)

    it("uses localized area names and picks up delayed minimap changes", function()
        env.C_Map.GetAreaInfo = function(id) return ({[1640]="Upper", [2197]="Lower"})[id] end
        env.GetSubZoneText = function() return "" end
        local pin = Frame()
        map.BindServiceFloor(pin, 1456, 3044)
        events.ZONE_CHANGED()
        assert.is_nil(pin.serviceArrow)
        env.GetMinimapZoneText = function() return "Upper" end
        after()
        assert.equal("Below you  -  Lower", pin.serviceFloorHint)
    end)

    it("clears pooled icons even when a delayed refresh is pending", function()
        local pin = Frame()
        pin.miniMapIcon = true
        map.BindServiceFloor(pin, 1456, 2798)
        events.ZONE_CHANGED()
        pin:ReleaseServiceFloor()
        after()
        assert.is_false(pin.serviceArrow.shown)
        assert.is_nil(pin.texture.serviceArrow)
        assert.is_nil(pin.serviceFloorHint)
        map.BindServiceFloor(pin, 1456, 2798)
        map.BindServiceFloor(pin, 1456, 999)
        assert.is_false(pin.serviceArrow.shown)
    end)

    it("uses the actual world service builder and adds the destination to the hovered pin", function()
        local db = {NPCPointers = {[2798]=true, [246344]=true}, npcFlags = {TRAINER=1}}
        function db.QueryNPCSingle(id, key)
            local first = id == 2798
            return ({
                npcFlags=1, friendlyToFaction="H", name=first and "Pand" or "Alodan",
                subName=first and "First Aid Trainer" or "Paladin Trainer",
                spawns={[1638]={first and {29.7,21.2} or {25.4,14.7}}},
            })[key]
        end
        mod.SetTownsfolkProvider({db=db, zones={GetUiMapIdByAreaId=function() return 1456 end}})
        local pin = pins[2798]
        assert.equal(29.7/100, pin.x)
        assert.equal(21.2/100, pin.y)
        assert.is_true(pin.serviceArrow.shown)
        assert.is_nil(pins[246344].serviceArrow)
        pin:OnEnter()
        assert.same({"Pand", "First Aid Trainer", "Above you  -  Spirit Rise"}, lines)
    end)

    describe("outdoor heights", function()
        local tick, player, ns, archive, reads
        local function word(n) return string.char(n % 256, math.floor(n / 256) % 256) end
        local function tile()
            -- North 0..8, west 0..8 is the low road. The next cell has a
            -- bridge above that road. The third cell is high ground.
            return word(10)..word(10)..word(40)..word(13)..word(-32768):rep(4485)
                ..word(1)..word(1)..word(40)..word(2)..word(10)..word(40)
        end
        before_each(function()
            player, archive, reads = {2, 3, 0, 0}, {west=tile(), east=tile()}, 0
            env.UnitPosition = function() return unpack(player) end
            env.IsFalling, env.IsSwimming, env.UnitOnTaxi = function() end, function() end, function() end
            env.GetSubZoneText = function() end
            env.CreateVector2D = function(x,y) return {x=x,y=y} end
            env.C_Map.GetWorldPosFromMapPos = function(_,v) return 0, {x=v.x*100,y=v.y*100} end
            env.C_Timer.NewTicker = function(_,fn) tick = fn end
            env.Enum = {CompressionMethod={Zlib=1}}
            env.C_EncodingUtil = {
                DecodeBase64 = function(packed) return packed end,
                DecompressString = function(key) reads=reads+1 return archive[key] end,
            }
            ns = {
                Client="Forever", GetModule=function() return mod end,
                Media = {tex = "BetterMap/Media/Textures/Forever/"},
                MapStitch={AlignTile=function() end}, L=setmetatable({}, {__index=function(_,k) return k end}),
                RegisterEvent=function() end,
                Safe={
                    Call=function(fn,...) if fn then return fn(...) end end,
                    Finite=function(...) for i=1, select("#",...) do if type(select(i,...))~="number" then return false end end return true end,
                    XY=function(pos) if pos then return pos.x,pos.y end end,
                },
                FloorTiles={[0]={[0]="west"}, [1]={[0]="east"}},
            }
            setfenv(assert(loadfile("BetterMap/Map/Townsfolk.lua")), env)("Test", ns)
        end)

        it("leaves minimap quest punctuation to Blizzard and keeps hints and world arrows", function()
            local mini, world = Frame(), Frame()
            mini.miniMapIcon = true
            for _, kind in ipairs({"monster", "available", "complete", "item"}) do
                mini.data = {Type = kind}
                world.data = mini.data
                local target = kind == "complete" and 3 or 18
                player[2] = target == 3 and 18 or 3
                ns.BindTerrainWorld(mini, 0, 2, target, true)
                ns.BindTerrainWorld(world, 0, 2, target, true)
                tick()
                assert.is_true(world.serviceArrow.shown)
                assert.equal(target == 3 and "Below you" or "Above you", mini.serviceFloorHint)
                if kind == "available" or kind == "complete" then
                    assert.is_false(mini.serviceArrow.shown)
                    assert.is_nil(mini.texture.serviceArrow)
                else
                    assert.is_true(mini.serviceArrow.shown)
                end
            end
        end)

        it("compares both layers and clears arrows on a teleport, taxi or unavailable position", function()
            local pin, mini = Frame(), Frame()
            mini.miniMapIcon = true
            map.BindTerrainPin(pin, 1429, .02, .18, true)
            map.BindTerrainPin(mini, 1429, .02, .18, true)
            tick()
            assert.equal("Above you",pin.serviceFloorHint)
            assert.equal("TOP",mini.serviceArrow.point)
            assert.equal(1,reads)
            player[2]=18
            tick()
            assert.is_false(pin.serviceArrow.shown)
            assert.is_nil(mini.texture.serviceArrow)
            player[2]=3
            tick()
            env.UnitOnTaxi=function() return true end
            tick()
            assert.is_nil(pin.serviceFloorHint)
            env.UnitOnTaxi=function() end
            tick()
            assert.is_true(pin.serviceArrow.shown)
            player={}
            tick()
            assert.is_false(pin.serviceArrow.shown)
        end)

        it("uses the matched spawn on a bridge, leaving an ambiguous waypoint alone", function()
            local npc, generic, low = Frame(), Frame(), Frame()
            ns.BindTerrainWorld(npc,0,2,10,true)
            ns.BindTerrainWorld(generic,0,2,10)
            ns.BindTerrainWorld(low,0,2,3)
            tick()
            assert.equal("Above you",npc.serviceFloorHint)
            assert.is_nil(generic.serviceFloorHint)
            player[2]=18
            tick()
            assert.equal("Below you",low.serviceFloorHint)
            assert.equal("BOTTOM",low.serviceArrow.point)
            assert.is_nil(npc.serviceFloorHint)
        end)

        it("does not infer a starting floor from a stacked cell or trust the API z placeholder", function()
            local target=Frame()
            player[2],player[3]=10,900
            ns.BindTerrainWorld(target,0,2,18)
            tick()
            assert.is_nil(target.serviceFloorHint)
            player[2]=3
            tick()
            player[2]=10
            tick()
            assert.equal("Above you",target.serviceFloorHint)
            env.IsFalling=function() return true end
            tick()
            assert.is_nil(target.serviceFloorHint)
            env.IsFalling=function() end
            tick()
            assert.is_nil(target.serviceFloorHint)
        end)

        it("ignores small rises, distant markers, unloaded tiles and other continents", function()
            local small,far,other=Frame(),Frame(),Frame()
            ns.BindTerrainWorld(small,0,2,26)
            ns.BindTerrainWorld(far,0,900,900)
            ns.BindTerrainWorld(other,1,2,18)
            tick()
            assert.is_nil(small.serviceFloorHint)
            assert.is_nil(far.terrainTarget.checked)
            assert.is_nil(other.serviceFloorHint)
            assert.equal(1,reads)
            player[4]=1
            tick()
            assert.equal("Above you",other.serviceFloorHint)
            player[1],player[2]=900,900
            tick()
            assert.is_nil(other.serviceFloorHint)
        end)

        it("removes the old direction from recycled frames and conflicting spawns", function()
            local pin=Frame()
            archive.west=archive.west..word(2)..word(10)..word(10)
            ns.BindTerrainWorld(pin,0,2,18,true)
            tick()
            assert.is_true(pin.serviceArrow.shown)
            ns.BindTerrainWorld(pin,0,2,10,true)
            tick()
            assert.is_nil(pin.serviceFloorHint)
            assert.is_false(pin.serviceArrow.shown)
            pin:ReleaseServiceFloor()
            tick()
            assert.is_nil(pin.terrainTarget)
            assert.is_nil(pin.ReleaseServiceFloor)
        end)
    end)
end)
