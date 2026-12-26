describe("Stitched world map zone highlight", function()
    local mod, pin, scripts, texture, zoom, viewX, mouse, pad, ownHover, lookups

    local function Noop() end

    -- Bind the test map without starting unrelated world-map providers.
    local function FindUpvalue(fn, key)
        local i = 1
        while true do
            local name, value = debug.getupvalue(fn, i)
            if name == key then return i, value end
            assert(name, "Missing upvalue " .. key)
            i = i + 1
        end
    end

    local function SetUpvalue(fn, key, value)
        debug.setupvalue(fn, FindUpvalue(fn, key), value)
    end

    before_each(function()
        zoom, viewX, mouse, pad, ownHover = 2, 0.25, true, false, false
        lookups, scripts = {}, {}
        texture = {
            SetBlendMode = Noop, SetTexture = Noop, SetTexCoord = Noop, ClearAllPoints = Noop, SetSize = Noop,
            SetPoint = Noop,
            SetShown = function(self, value) self.shown = value end,
            Hide = function(self) self.shown = false end,
        }
        pin = {
            HookScript = function(_, event, handler) scripts[event] = handler end,
            CreateTexture = function() return texture end,
            GetWidth = function() return 1000 end, GetHeight = function() return 500 end,
            IsDrawLayerEnabled = function() return false end,
        }
        local map = {
            GetMapID = function() return 1 end,
            IsCanvasMouseFocus = function() return mouse end,
            IsCanvasGamepadFocus = function() return pad end,
            EnumeratePinsByTemplate = function(_, template)
                assert.equal("MapHighlightPinTemplate", template)
                local onlyPin = pin
                return function()
                    local nextPin = onlyPin
                    onlyPin = nil
                    return nextPin
                end
            end,
        }
        local scroll = {
            GetWidth = function() return 1000 end, GetHeight = function() return 500 end,
            GetCurrentScrollX = function() return viewX end, GetCurrentScrollY = function() return 0.5 end,
            GetCanvasScale = function() return zoom end, GetEffectiveScale = function() return 1 end,
            GetLeft = function() return 0 end, GetTop = function() return 500 end,
        }
        local stitch = {
            WORLD = 1,
            Size = function() return 1000, 500 end,
            ArtSize = function() return 1000 end,
            Rect = function(id)
                if id <= 2 then return 0, 1, 0, 1 end
                -- Each zone fits the viewport at 4x.
                if id == 3 then return 0.125, 0.375, 0.375, 0.625 end
                return 0.625, 0.875, 0.375, 0.625
            end,
            ChainAt = function(u) return {1, 2, u < 0.5 and 3 or 4} end,
        }
        local ns = {
            Client = "Forever",
            NewModule = function(_, _, m) mod = m return m end,
            MapStitch = stitch,
            Safe = {Call = function(f, ...) return f(...) end, Finite = function(n) return type(n) == "number" end},
        }
        local env = setmetatable({
            CreateFrame = function() return {Hide = Noop, Show = Noop, SetScript = Noop} end,
            GetCursorPosition = function() return 500, 250 end,
            InputUtil = {IsGamepadUIEnabled = function() return pad end},
            _G = {SoftCursor = {
                IsShown = function() return pad end, IsMoving = function() return true end,
                GetRect = function() return 490, 240, 20, 20 end,
                GetEffectiveScale = function() return 1 end,
            }},
            Enum = {UIMapType = {Continent = 2, Zone = 3}},
            C_Map = {
                GetMapInfo = function(id) return {mapType = math.min(id, 3)} end,
                GetMapHighlightInfoAtPosition = function(id, x)
                    lookups[#lookups + 1] = id
                    return x < 0.5 and 300 or 400, nil, 1, 1, 0.2, 0.2, x, 0
                end,
            },
        }, {__index = _G})
        texture.SetTexture = function(self, id) self.art = id end
        setfenv(assert(loadfile("BetterMap/Map/WorldMap.lua")), env)("ZoneHighlightTest", ns)
        mod.db, mod.enabled = {hoverHighlight = true, scalePins = true}, true
        mod.OwnViewHover = function() return ownHover end
        local refresh = mod.RefreshZoneHighlight
        SetUpvalue(refresh, "map", map)
        SetUpvalue(refresh, "active", true)
        local _, update = FindUpvalue(refresh, "UpdateZoneHighlight")
        local _, view = FindUpvalue(update, "View")
        SetUpvalue(view, "sc", scroll)
        mod.RefreshZoneHighlight()
    end)

    local function MotionCanvas()
        local _, setView = FindUpvalue(mod.SetViewNow, "SetView")
        local _, canvas = FindUpvalue(setView, "map")
        local _, scroll = FindUpvalue(setView, "sc")
        local env = getfenv(setView)
        local state = {time = 0, updates = 0, artwork = 0, blobs = 0, host = 1}
        env.GetTime = function() return state.time end
        env.InCombatLockdown = function() return state.combat end
        env.Clamp = function(value, low, high) return low and math.max(low, math.min(value, high)) or value end
        scroll.NormalizeHorizontalSize = function(_, width) return width / 1000 end
        scroll.NormalizeVerticalSize = function(_, height) return height / 500 end
        scroll.Child = {GetScale = function() return zoom end, SetScale = function(_, value) zoom = value end, GetRect = Noop}
        scroll.CalculateScrollExtents, scroll.SetNormalizedHorizontalScroll, scroll.SetNormalizedVerticalScroll = Noop, Noop, Noop
        scroll.MarkAreaTriggersDirty, scroll.MarkViewRectDirty = Noop, Noop
        canvas.GetMapID = function() return state.host end
        canvas.OnCanvasScaleChanged = function() state.updates = state.updates + 1 end
        pin.IsShown, pin.GetRect = function() return true end, Noop
        pin.Refresh = function() state.blobs = state.blobs + 1 end
        canvas.EnumeratePinsByTemplate = function(_, template)
            local blob = template == "QuestBlobPinTemplate" and pin or nil
            return function() local current = blob blob = nil return current end
        end
        SetUpvalue(setView, "ApplyZoom", function() state.artwork = state.artwork + 1 end)
        return state, function(scale, moving) setView(scale, 0.25, 0.5, moving) end
    end

    it("removes the duplicate coordinates and only the quest log shortcut once", function()
        local saved = {coords=true, questTabAdded=true, favorites={"pin", "questlog", "explore", "quill"}, tabRail=true}
        mod.Migrate(saved)
        assert.is_false(saved.coords)
        assert.is_true(saved.tabRail)
        assert.same({"pin", "explore", "quill"}, saved.favorites)
        saved.coords = true
        table.insert(saved.favorites, "questlog")
        mod.Migrate(saved)
        assert.is_true(saved.coords)
        assert.same({"pin", "explore", "quill", "questlog"}, saved.favorites)
    end)

    it("preserves first-session map effects on the first reload and still upgrades legacy defaults", function()
        local saved = {mapControlsUpdated=mod.defaults.mapControlsUpdated, zoomHidePins=true, soften=true}
        mod.Migrate(saved)
        assert.is_true(saved.zoomHidePins)
        assert.is_true(saved.soften)
        local legacy = {zoomHidePins=true, soften=true}
        mod.Migrate(legacy)
        assert.is_false(legacy.zoomHidePins)
        assert.is_false(legacy.soften)
        legacy.zoomHidePins, legacy.soften = true, true
        mod.Migrate(legacy)
        assert.is_true(legacy.zoomHidePins)
        assert.is_true(legacy.soften)
    end)

    it("defaults to exact pin sizing without replacing an explicit automatic choice", function()
        local saved = {}
        mod.Migrate(saved)
        assert.is_false(saved.scalePins)
        saved.scalePins = true
        mod.Migrate(saved)
        assert.is_true(saved.scalePins)
        local state, step = MotionCanvas()
        mod.db.scalePins = false
        for i, scale in ipairs({2.1, 2.12, 2.14, 2.11, 2.12, 2.1}) do
            step(scale, true)
            assert.equal(i, state.updates)
        end
        step(2.1, false)
        assert.equal(6, state.updates)
        mod.ToggleIconScaling()
        assert.is_true(mod.db.scalePins)
        step(2.2, true)
        step(2.22, true)
        assert.equal(7, state.updates)
        state.combat = true
        mod.ToggleIconScaling()
        assert.is_true(mod.db.scalePins)
    end)

    it("keeps the centered zone through wheel reversals and releases it for overviews", function()
        local _, start = FindUpvalue(mod.OnEnable, "Start")
        local _, setup = FindUpvalue(start, "Setup")
        local _, pick = FindUpvalue(setup, "PickMap")
        local _, stitch = FindUpvalue(pick, "S")
        stitch.Stitched = function() return true end
        assert.equal(3, pick(0.25, 0.5, 2.6, 3))
        assert.equal(2, pick(0.25, 0.5, 2.6, 2))
        assert.equal(3, pick(0.25, 0.5, 3, 2))
        assert.equal(4, pick(0.75, 0.5, 3, 3))
        assert.equal(2, pick(0.25, 0.5, 2, 3))
        assert.equal(1, pick(0.25, 0.5, 0.6, 2))
        local _, ns = FindUpvalue(pick, "ns")
        ns.MapCityZones = {[3] = 2}
        assert.equal(2, pick(0.25, 0.5, 3, 2))
    end)

    it("batches small zoom steps but moves artwork and blobs and flushes an unchanged final scale", function()
        local state, step = MotionCanvas()
        step(2.1, true)
        step(2.12, true)
        step(2.14, true)
        assert.equal(1, state.updates)
        assert.equal(2, state.artwork)
        assert.equal(2.14, zoom)
        step(2.14, false)
        assert.equal(2, state.updates)
        assert.equal(4, state.blobs)
    end)

    it("coalesces expensive provider updates but flushes the exact final scale",function()
        local state,step = MotionCanvas()
        local _, setView = FindUpvalue(mod.SetViewNow, "SetView")
        local env = getfenv(setView)
        local timer = 0
        env.debugprofilestop = function() timer = timer+9 return timer end
        step(2.1,true)
        state.time = .06
        step(2.3,true)
        assert.equal(1,state.updates)
        assert.equal(2.3,zoom)
        step(2.3,false)
        assert.equal(2,state.updates)
        state.host = 2
        step(2.31,true)
        assert.equal(3,state.updates)
    end)

    it("refreshes for large jumps, elapsed time and map switches, never broadcasting in combat", function()
        local state, step = MotionCanvas()
        step(2.1, true)
        step(2.5, true)
        step(2.1, true)
        state.time = 0.051
        step(2.11, true)
        state.host = 2
        step(2.12, true)
        assert.equal(5, state.updates)
        state.combat = true
        step(3, true)
        assert.equal(5, state.updates)
        assert.equal(2.12, zoom)
    end)

    it("keeps native pins live and flushes the independent renderer at rest", function()
        local state, step = MotionCanvas()
        local _, motion = FindUpvalue(mod.ToggleSmoothZoom, "pinMotion")
        motion.independent = true
        step(2.1, true)
        state.time = 0.06
        step(2.31, true)
        assert.equal(1, state.updates)
        assert.equal(2.31, zoom)
        state.time = 0.11
        step(2.32, true)
        step(2.8, true)
        step(2.84, true)
        assert.equal(3, state.updates)
        step(2.84, false)
        assert.equal(4, state.updates)
        assert.equal(6, state.blobs)
    end)

    it("holds native zoom broadcasts until the cached wheel trial ends, including a combat transition", function()
        local state, step = MotionCanvas()
        mod.mirrorZoom = true
        mod.OwnViewStart = function(preview) assert.is_true(preview) mod.own.on = true end
        mod.OwnViewStop = function(sync) assert.is_false(sync) mod.own.on = false end
        step(2.2, true)
        step(2.4, true)
        assert.equal(0, state.updates)
        assert.equal(2.4, mod.own.scale)
        step(2.5, false)
        assert.equal(1, state.updates)
        assert.equal(2.5, mod.own.scale)
        assert.is_true(mod.own.FinishZoom())
        assert.is_true(mod.Zooming())
        state.time = 0.11
        mod.own.FinishZoom()
        assert.is_false(mod.own.on)
        step(2.7, true)
        state.combat = true
        step(3, false)
        assert.is_true(mod.own.on)
        assert.equal(1, state.updates)
    end)

    it("keeps cached pins across reversals and never reveals a pending handoff in combat", function()
        local state, step = MotionCanvas()
        mod.mirrorZoom = true
        mod.OwnViewStart = function() mod.own.on = true end
        mod.OwnViewStop = function() error("early reveal") end
        step(4, true)
        step(5, false)
        state.time = 0.04
        step(3, true)
        assert.is_nil(mod.own.revealAt)
        step(2, false)
        state.time = 0.12
        assert.is_true(mod.own.FinishZoom())
        state.combat, state.time = true, 1
        mod.own.FinishZoom()
        assert.is_nil(mod.own.revealAt)
        assert.is_true(mod.own.on)
        assert.equal(2, state.updates)
    end)

    it("centers progressively at the world limit and preserves the same center through handoff", function()
        local state, step = MotionCanvas()
        mod.mirrorZoom, mod.own.on = true, true
        step(2, true)
        assert.equal(0.25, mod.own.x)
        step(1.1, true)
        assert.is_true(mod.own.x > 0.4 and mod.own.x < 0.5)
        step(1, false)
        assert.equal(0.5, mod.own.x)
        local _, setView = FindUpvalue(mod.SetViewNow, "SetView")
        local _, scroll = FindUpvalue(setView, "sc")
        assert.equal(mod.own.x, scroll.currentScrollX)
        assert.equal(1, state.updates)
    end)

    it("uses the actual sea chart center even when it is offset from the world in combat", function()
        local state, step = MotionCanvas()
        local _, namespace = FindUpvalue(mod.ToggleSmoothZoom, "ns")
        namespace.MapStitch.Chart = {on = true, Rect = function() return -0.4, -0.6, 1.6, 1.4 end}
        state.combat, mod.own.on = true, true
        step(0.5, true)
        assert.near(0.6, mod.own.x, 0.00001)
        assert.near(0.4, mod.own.y, 0.00001)
        assert.equal(0, state.updates)
    end)

    local function MirrorCanvas()
        local _, namespace = FindUpvalue(mod.ToggleSmoothZoom, "ns")
        local env = setmetatable({debugprofilestop = function() return os.clock() * 1000 end}, {__index = _G})
        namespace.GetModule, namespace.Client, namespace.Print = function() return mod end, "Forever", Noop
        namespace.Safe.IsSecret, namespace.MapStitch.Roots = Noop, Noop
        local function Yes() return true end
        local function Unit() return 1 end
        local function Frame(children, regions)
            return {
                IsShown = Yes, IsForbidden = Noop, GetAlpha = Unit,
                GetWidth = function() return 1000 end, GetHeight = function() return 500 end,
                GetChildren = function() return unpack(children or {}) end,
                GetNumChildren = function() return children and #children or 0 end, GetRegions = function() return unpack(regions or {}) end,
            }
        end
        local function Marker(center, file, template)
            local region = {
                IsObjectType = Yes, IsShown = Yes, GetDrawLayer = Noop, GetEffectiveScale = Unit, GetAlpha = Unit,
                GetTexture = function() return file end, GetAtlas = function() if not file then return "Flight" end end,
                GetWidth = function() return 20 end, GetHeight = function() return 16 end,
                GetCenter = function() return center, 500 end, GetVertexColor = function() return 1, 0.5, 0.25 end,
                GetTexCoord = function() return 0, 0, 0, 1, 1, 0, 1, 1 end, GetBlendMode = function() return "BLEND" end,
            }
            local frame = Frame(nil, {region})
            frame.pinTemplate, frame.GetPosition, frame.poiInfo = template, Noop, {name = "Travel"}
            return frame
        end
        local children, textures = {}, {}
        local source, scroll, host = Frame(children), Frame(), Frame()
        source.GetEffectiveScale = function() return 2 end
        source.GetLeft, source.GetTop = function() return 0 end, function() return 500 end
        scroll.Child, scroll.GetEffectiveScale = source, Unit
        host.ScrollContainer, host.GetMapID = scroll, Unit
        local layer = {CreateTexture = function()
            local copy = {
                SetTexture = function(self, value) self.file = value end, SetAtlas = function(self, value) self.atlas = value end,
                SetTexCoord = Noop, SetVertexColor = Noop, SetBlendMode = Noop, SetSize = Noop,
                SetPoint = function(self, _, _, _, left, top) self.left, self.top = left, top end,
                Show = function(self) self.shown = true end, Hide = function(self) self.shown = false end,
            }
            textures[#textures + 1] = copy
            return copy
        end}
        env._G = setmetatable({}, {__index = _G})
        env.CreateFrame = function(_, _, parent)
            return {SetAllPoints = Noop, SetFrameLevel = function(self, level) self.level = level end,
                CreateTexture = function(self)
                    local copy = parent:CreateTexture()
                    copy.frame = self
                    copy.SetDrawLayer = function(_, name, sub) copy.layer, copy.sub = name, sub end
                    return copy
                end}
        end
        setfenv(assert(loadfile("BetterMap/Map/OwnView.lua")), env)("Test", namespace)
        mod.IsStitched = Yes
        mod:SetupOwnView(host)
        mod.own.on, mod.own.x, mod.own.y, mod.own.scale = true, 0.5, 0.5, 2
        local _, capture = FindUpvalue(mod.TogglePinMirror, "_Capture")
        local _, place = FindUpvalue(mod.TogglePinMirror, "_PlaceCopies")
        local _, mirror = FindUpvalue(place, "mirror")
        local _, ownInput = FindUpvalue(place, "input")
        ownInput.NativeZoom = function() return zoom end
        SetUpvalue(place, "canvas", source)
        SetUpvalue(place, "view", scroll)
        SetUpvalue(place, "iconLayer", layer)
        return children, textures, Marker, Frame, capture, place, mirror, host
    end

    it("keeps the live canvas through wheel reversals and settling by default", function()
        local state, step = MotionCanvas()
        MirrorCanvas()
        mod.own.on = false
        local settled = 0
        mod.RefreshView = function() settled = settled + 1 end
        assert.is_false(mod.mirrorZoom)
        mod.OwnViewStart = function() error("unexpected switch to cached markers") end
        mod.OwnViewStop = function() error("unexpected return from cached markers") end
        for _, scale in ipairs({2.1, 2.5, 2.6, 2.4, 1.9, 2.1}) do
            step(scale, true)
            assert.equal(scale, zoom)
            assert.is_false(mod.own.on)
        end
        step(2.1,false)
        assert.is_true(state.updates > 0)
        assert.equal(1, settled)
        assert.is_nil(mod.own.revealAt)
    end)

    it("pans without zoom or provider work and syncs once on release", function()
        local state = MotionCanvas()
        MirrorCanvas()
        mod:TogglePinMirror("zoom")
        local held, cursor, placements, syncs = true, 0, 0, 0
        local function Held() return held end
        getfenv(mod.own.FinishZoom).IsMouseButtonDown = Held
        getfenv(mod.OwnDragTrack).IsMouseButtonDown = Held
        local _, input = FindUpvalue(mod.OwnDragStart, "input")
        input.CursorOffset = function() return cursor, 0 end
        mod.own.zoom, mod.own.u, mod.own.v = 2, 0.5, 0.5
        mod.OwnViewPlace = function() placements = placements + 1 end
        mod.RefreshView = Noop
        mod.OwnViewStop = function(sync)
            assert.is_true(sync)
            syncs = syncs + 1
            mod.own.on = false
        end
        mod.OwnDragStart("LeftButton", true)
        for step = 1, 100 do
            cursor = step
            mod.OwnDragTrack()
            mod.OwnDragTrack()
            assert.is_true(mod.own.FinishZoom())
        end
        assert.near(0.45, mod.own.x, 0.00001)
        assert.equal(100, placements)
        assert.equal(0, state.artwork + state.updates + state.blobs)
        held = false
        mod.own.FinishZoom()
        mod.own.FinishZoom()
        assert.equal(1, syncs)
        assert.is_false(mod.Zooming())
    end)

    it("takes over a running wheel zoom on the first drag beyond click distance", function()
        local state = MotionCanvas()
        MirrorCanvas()
        mod:TogglePinMirror("zoom")
        local cursor = 0
        getfenv(mod.OwnDragTrack).IsMouseButtonDown = function() return true end
        local _, input = FindUpvalue(mod.OwnDragStart, "input")
        input.CursorOffset = function() return cursor, 0 end
        mod.own.zoom, mod.own.u, mod.own.v = 2, 0.5, 0.5
        mod.OwnViewPlace, mod.RefreshView = Noop, Noop
        SetUpvalue(mod.PanOwn, "anim", {mode = "anchor"})
        mod.OwnDragStart("LeftButton")
        cursor = 3
        mod.OwnDragTrack()
        assert.is_true(mod.Animating())
        mod.own.scale, mod.own.zoom = 2.5, 2.5
        cursor = 10
        mod.OwnDragTrack()
        assert.is_false(mod.Animating())
        assert.near(0.496, mod.own.x, 0.00001)
        assert.is_true(mod.OwnDragStop())
        assert.equal(0, state.updates)
    end)

    it("captures newly loaded world icons once while the wheel is still moving", function()
        local children, textures, marker, _, _, _, mirror = MirrorCanvas()
        local env = getfenv(mod.RefreshOverviewPins)
        local now = 0
        env.GetTime, env.InCombatLockdown, env.wipe = function() return now end, Noop, Noop
        mod.own.zoom, mod.own.u, mod.own.v, mod.own.overviewRefresh = 1.2, 0.5, 0.5, 0.05
        mod.db.autoSwitch = true
        SetUpvalue(mod.PanOwn, "anim", {mode = "anchor"})
        mod.RefreshOverviewPins()
        assert.equal(0, mirror.visible)
        children[1] = marker(1100, 123)
        now = 0.06
        mod.RefreshOverviewPins()
        assert.equal(123, textures[1].file)
        assert.is_true(mod.Animating())
        children[1] = marker(1100, 456)
        mod.RefreshOverviewPins()
        assert.equal(123, mirror.pins[1].file)
    end)

    it("primes a clipped Azeroth canvas once without snapping the visible zoom to world scale", function()
        local state = MotionCanvas()
        local _, show = FindUpvalue(mod.ShowNow, "ShowWorld")
        mod.own.on, mod.own.scale, mod.own.x, mod.own.y = true, 3, 0.5, 0.5
        mod.db.autoSwitch, mod.mirrorZoom = true, true
        mod.OwnViewPlace, mod.RefreshView = Noop, Noop
        show(0.5, 0.5, 2.3, true, 1)
        assert.equal(1, zoom)
        assert.equal(2.3, mod.own.zoom)
        assert.equal(0.05, mod.own.overviewRefresh)
        state.time = 0.08
        mod.own.overviewRefresh = nil
        show(0.5, 0.5, 1.2, true, 1)
        assert.is_nil(mod.own.overviewRefresh)
        assert.equal(1.2, mod.own.zoom)
        local releases = 0
        mod.OwnViewStop = function(sync)
            assert.is_false(sync)
            releases = releases + 1
            mod.own.on = false
        end
        mod.OwnViewStart = function() error("reopened preview during a reversal") end
        show(0.5, 0.5, 1.11, true, 1)
        show(0.5, 0.5, 1.06, true, 2)
        show(0.5, 0.5, 1.14, true, 1)
        show(0.5, 0.5, 1, false, 1)
        assert.equal(0, releases)
        assert.equal(1, zoom)
        assert.equal(1, state.updates)
        state.time = 0.2
        mod.own.FinishZoom()
        assert.equal(1, releases)
    end)

    it("keeps the cached overview in combat and on a wheel reversal", function()
        local state = MotionCanvas()
        local _, show = FindUpvalue(mod.ShowNow, "ShowWorld")
        mod.own.on, mod.own.overviewPrepared = true, true
        mod.db.autoSwitch, mod.mirrorZoom = true, true
        mod.OwnViewPlace, mod.RefreshView = Noop, Noop
        mod.OwnViewStop = function() error("unexpected native overview") end
        show(0.5, 0.5, 1.08, true, 2)
        state.combat = true
        show(0.5, 0.5, 1.04, true, 1)
        show(0.5, 0.5, 1, false, 1)
        assert.equal(0, state.updates)
        assert.equal(1, mod.own.zoom)
    end)

    it("loads the overview host only once, never in combat or with switching disabled", function()
        local state = MotionCanvas()
        local _, canvas = FindUpvalue(mod.own.PrepareOverview, "map")
        local switches = 0
        canvas.SetMapID = function(_, target) switches, state.host = switches + 1, target end
        state.host, mod.mirrorZoom = 3, true
        mod.own.PrepareOverview()
        mod.db.autoSwitch, state.combat = true, true
        mod.own.PrepareOverview()
        assert.equal(0, switches)
        state.combat = false
        mod.own.PrepareOverview()
        mod.own.PrepareOverview()
        assert.equal(1, switches)
        assert.equal(1, state.host)
    end)

    it("projects remembered world icons over the zone before the overview handoff", function()
        local children, textures, marker, _, capture, place, mirror, host = MirrorCanvas()
        zoom = 1
        children[1] = marker(1100, 101)
        capture()
        zoom = 4
        children[1] = marker(900, 303)
        capture()
        assert.equal(101, mirror.overview[1].file)
        assert.equal(303, mirror.pins[1].file)
        host.GetMapID = function() return 3 end
        children[1] = marker(900, 202)
        capture()
        mod.db.autoSwitch = true
        mod.own.zoom, mod.own.u, mod.own.v = 1, 0.5, 0.5
        place()
        assert.equal(1, mirror.visible)
        assert.equal(101, textures[1].file)
        assert.near(50, textures[1].left, 0.001)
        mod.own.zoom = 3
        place()
        assert.equal(202, textures[1].file)
    end)

    it("retains offscreen world pins across reversals without resurrecting removed visible icons", function()
        local children, textures, marker, _, capture, place, mirror, host = MirrorCanvas()
        mod.db.autoSwitch = true
        local sc = host.ScrollContainer
        sc.GetCurrentScrollX = function() return 0.5 end
        sc.GetCurrentScrollY = sc.GetCurrentScrollX
        zoom = 1
        children[1], children[2] = marker(1000, 101), marker(1600, 202)
        children[3] = marker(1700, 303)
        capture()
        zoom = 2
        children[1], children[2], children[3] = marker(1000, 404), children[3], nil
        capture()
        assert.equal(3, #mirror.pins)
        assert.equal(404, mirror.pins[1].file)
        assert.equal(202, mirror.pins[3].file)
        mod.own.u, mod.own.v = 0.5, 0.5
        for _, z in ipairs({1.4, 1.34, 1.1, 1.36, 1.25}) do
            mod.own.zoom, mod.own.scale = z, z
            place()
            assert.equal(3, mirror.visible)
            assert.equal(404, textures[1].file)
            assert.equal(202, textures[3].file)
        end
    end)

    it("keeps world Questie icons through both old cutoffs and excludes zone-only icons", function()
        MirrorCanvas()
        local env = getfenv(mod.OwnPlaceIcons)
        env.InCombatLockdown = Noop
        local _, at = FindUpvalue(mod.OwnPlaceIcons, "at")
        local _, layer = FindUpvalue(mod.OwnPlaceIcons, "iconLayer")
        local function Icon(flag)
            local icon = {GetParent = function() return layer end, ClearAllPoints = Noop, SetPoint = Noop,
                Show = function(self) self.count = (self.count or 0) + 1 end}
            at[icon] = {0.5, 0.5, true, flag, 3}
            return icon
        end
        local world, zone = Icon(3), Icon(1)
        mod.own.u, mod.own.v = 0.5, 0.5
        for _, z in ipairs({1, 1.4, 2.6, 2.4, 1.2}) do
            mod.own.zoom = z
            mod.OwnPlaceIcons()
        end
        assert.equal(5, world.count)
        assert.is_nil(zone.count)
        env.InCombatLockdown = function() return true end
        mod.own.zoom = 3
        mod.OwnPlaceIcons()
        assert.equal(1, zone.count)
    end)

    it("copies nested atlas and native file pins, ignores hidden, forbidden, library and duplicate art", function()
        local children, textures, marker, frame, capture, place, mirror, host = MirrorCanvas()
        children[1] = frame({frame({frame({frame({marker(1100)})})})})
        children[2] = marker(900, 123, "ThirdPartyTemplate")
        children[3] = marker(1100)
        children[4] = marker(1150, 456, "HereBeDragonsPinsTemplate")
        children[5] = marker(1170, 789)
        children[5].IsShown = Noop
        children[6] = {IsForbidden = function() return true end}
        children[7] = marker(1700, 321)
        capture()
        place()
        assert.equal(3, #mirror.pins)
        assert.equal(2, #textures)
        assert.equal("Flight", textures[1].atlas)
        assert.equal("Travel", mirror.pins[1].label)
        assert.equal(123, textures[2].file)
        assert.near(100, textures[1].left, 0.001)
        mod.own.scale = 4
        place()
        assert.near(-200, textures[2].left, 0.001)
        assert.equal(2, #textures)
        host.GetMapID = function() return 2 end
        place()
        assert.is_false(textures[1].shown)
        assert.is_false(textures[2].shown)
    end)

    it("keeps unchanged direct canvas artwork and recycles a released slot for a new marker", function()
        local children, textures, marker, _, capture, place, mirror, host = MirrorCanvas()
        local source = host.ScrollContainer.Child
        assert.is_false(mod.mirrorZoom)
        source.GetRegions = marker(1000, 101).GetRegions
        children[1] = marker(1200, 202)
        capture()
        place()
        local first = mirror.pins[1]
        children[1] = marker(1300, 303)
        capture()
        place()
        assert.equal(first, mirror.pins[1])
        assert.equal(2, #textures)
        assert.equal(303, textures[2].file)
        mod:TogglePinMirror()
        assert.equal(0, mirror.visible)
        mod:TogglePinMirror()
        assert.equal(2, mirror.visible)
        mod:TogglePinMirror("zoom")
        assert.is_true(mod.mirrorZoom)
        mod:TogglePinMirror("zoom")
        assert.is_false(mod.mirrorZoom)
    end)

    it("keeps a Questie redraw above the same badges during movement and on return", function()
        MirrorCanvas()
        local order = mod.OwnQuestieOrder
        local _, layers = FindUpvalue(order, "levelOf")
        local _, parent = FindUpvalue(order, "iconLayer")
        local _, stitch = FindUpvalue(order, "S")
        stitch.AddonIconLevel = function(_, _, level) return level + 350 end
        SetUpvalue(order, "liftStep", 7200)
        local icon = {GetFrameLevel = function() return 2024 end,
            SetFrameLevel = function(self, level) self.level = level end, SetFixedFrameLevel = Noop}
        layers[icon] = {level = 2370}
        order(icon, {})
        assert.is_nil(icon.level)
        order(icon, parent)
        assert.equal(9574, icon.level)
        assert.equal(2374, layers[icon].level)
    end)

    it("keeps SPF nodes outside the starting viewport, deduplicates live pins and projects across hosts", function()
        local children, textures, marker, _, capture, place, mirror, host = MirrorCanvas()
        local calls = 0
        getfenv(capture)._G.ShortestPathForever = {API = {StitchedFlightMarkers = function(id)
            calls = calls + 1
            assert.equal(1, id)
            return {
                {id = 10, x = 0.5, y = 0.5, atlas = "known", width = 18, height = 16, level = 200},
                {id = 20, x = 0.9, y = 0.5, atlas = "unknown", width = 18, height = 16, level = 200},
            }
        end}}
        local live = marker(1000)
        live.marker, live.Texture, live.poiInfo.nodeID = "flight", live:GetRegions(), 10
        children[1] = live
        capture()
        assert.equal(2, #mirror.pins)
        place()
        assert.equal(1, mirror.visible)
        assert.equal("known", textures[1].atlas)
        mod.own.x = 0.9
        place()
        assert.equal("unknown", textures[1].atlas)
        host.GetMapID = function() return 3 end
        mod.own.u, mod.own.v = 0.9, 0.5
        for _, z in ipairs({4, 1.3, 1, 2, 4}) do
            mod.own.zoom = z
            place()
            assert.equal("unknown", mirror.pool[mirror.visible].pin.atlas)
            assert.near(0, mirror.pool[mirror.visible].offsetX, 0.001)
        end
        assert.equal(1, calls)
    end)

    it("preserves native levels and texture sublayers through clipping, reuse and a new capture", function()
        local children, textures, marker, _, capture, place, mirror = MirrorCanvas()
        local function add(x, id, level, sub)
            local f = marker(x, id)
            f.GetFrameLevel = function() return level end
            f:GetRegions().GetDrawLayer = function() return "OVERLAY", sub end
            return f
        end
        children[1], children[2], children[3] = add(1000, 1, 201, 0), add(1000, 2, 190, 7), add(1700, 3, 190, 0)
        capture()
        local _, layer = FindUpvalue(place, "_Layer")
        SetUpvalue(layer, "liftStep", 8000)
        for _, x in ipairs({0.5, 0.85, 0.5}) do
            mod.own.x = x
            place()
        end
        assert.equal(2, #textures)
        assert.equal(8201, textures[1].frame.level)
        assert.equal(8190, textures[2].frame.level)
        assert.equal(2, textures[2].file)
        assert.equal("OVERLAY", textures[2].layer)
        assert.equal(7, textures[2].sub)
        children[1], children[2] = children[2], children[1]
        capture()
        place()
        assert.equal(8201, textures[1].frame.level)
        assert.equal(1, textures[1].file)
        assert.equal(2, textures[2].file)
    end)

    it("reuses copies during a dense zoom without reading source frames and clears released pins", function()
        local children, textures, marker, _, capture, place, mirror = MirrorCanvas()
        for index = 1, 500 do children[index] = marker(index * 4, index) end
        capture()
        for index = 1, 500 do children[index] = nil end
        for index = 1, 120 do mod.own.scale = 2 + index / 60 place() end
        assert.equal(500, #mirror.pins)
        assert.equal(120, mirror.samples)
        assert.is_true(#textures < 260 and mirror.visible > 120)
        assert.is_true(mirror.visible < #textures)
        capture()
        place()
        assert.equal(0, mirror.visible)
        for _, copy in ipairs(textures) do assert.is_false(copy.shown) end
    end)

    it("aligns independent terrain with native pins across pan, resize and combat", function()
        local _, namespace = FindUpvalue(mod.ToggleSmoothZoom, "ns")
        local _, setView = FindUpvalue(mod.SetViewNow, "SetView")
        local _, scroll = FindUpvalue(setView, "sc")
        local _, canvas = FindUpvalue(setView, "map")
        namespace.GetModule = function() return mod end
        namespace.Client = "Forever"
        local native = {GetWidth = scroll.GetWidth, GetHeight = scroll.GetHeight}
        scroll.Child, canvas.ScrollContainer = native, scroll
        local width = 1000
        namespace.MapStitch.NewFrame = function(_, parent)
            return {
                parent = parent, SetAllPoints = Noop, SetClipsChildren = Noop, ClearAllPoints = Noop,
                GetWidth = function() return width end, GetHeight = scroll.GetHeight,
                SetScript = function(self, _, callback) self.resize = callback end,
                SetSize = Noop, GetScale = function(self) return self.scale end,
                SetScale = function(self, value) self.scale = value end,
                SetPoint = function(self, _, _, _, left, top) self.left, self.top = left, top end,
            }
        end
        assert(loadfile("BetterMap/Map/OwnView.lua"))("Test", namespace)
        mod:SetupOwnView(canvas)
        namespace.Print = Noop
        assert.equal(native, mod.MapArtHost(native))
        mod.db.nativeRenderer = false
        assert.equal(native, mod.MapArtHost(native))
        mod:ToggleRenderer()
        mod:ToggleRenderer()
        assert.equal(native, mod.MapArtHost(native))
        mod:ToggleRenderer()
        local art = mod.MapArtHost(native)
        assert.equal(scroll, art.parent.parent)
        assert.equal(2, art.scale)
        assert.equal(0, art.left)
        assert.equal(125, art.top)
        viewX, zoom = 0.75, 4
        mod.PlaceMapArt()
        assert.equal(-625, art.left)
        mod.own.on = true
        width = 800
        art.parent.resize()
        assert.equal(-625, art.left)
        mod.own.on = false
        mod.PlaceMapArt()
        assert.equal(-650, art.left)
        assert.equal(native, scroll.Child)
    end)

    it("restores every scale notification when batching is disabled", function()
        local state, step = MotionCanvas()
        local _, namespace = FindUpvalue(mod.ToggleSmoothZoom, "ns")
        namespace.Print = Noop
        mod:ToggleSmoothZoom()
        step(2.1, true)
        step(2.11, true)
        step(2.12, true)
        assert.equal(3, state.updates)
    end)

    it("routes world map icons but preserves modified clicks and combat behavior", function()
        local _, namespace = FindUpvalue(mod.TryHideMapIcon, "ns")
        local env = getfenv(mod.TryHideMapIcon)
        local selected, combat, modified
        env.InCombatLockdown = function() return combat end
        env.IsModifierKeyDown = function() return modified end
        namespace.MapIcons = {ConfirmHide = function(target) selected = target return true end}
        local objective = {UiMapID = 1}
        env.GetMouseFoci = function() return {{icon = objective}} end
        assert.is_true(mod.TryHideMapIcon())
        assert.equal(objective, selected)
        modified = true
        assert.is_false(mod.TryHideMapIcon({}))
        modified, combat = false, true
        assert.is_false(mod.TryHideMapIcon({}))
        assert.equal(objective, selected)
    end)

    it("routes a stitched world click using coordinates of the zone under the cursor", function()
        local _, namespace = FindUpvalue(mod.RouteAcrossZones, "ns")
        local map = {GetMapID = function() return 1 end}
        SetUpvalue(mod.RouteAcrossZones, "map", map)
        local destination
        namespace.MapIcons = {RouteStitchedPoint = function(...) destination = {...} return true end}
        mod.CursorWorld = function() return .75, .4375 end
        assert.is_true(mod.RouteAcrossZones())
        assert.same({4, .5, .25}, destination)
        map.GetMapID = function() return 4 end
        destination = nil
        assert.is_false(mod.RouteAcrossZones())
        assert.is_nil(destination)
    end)

    it("identifies a pass-through riding instructor from the live tooltip but rejects stale owners", function()
        local _, namespace = FindUpvalue(mod.TryHideMapIcon, "ns")
        local env = getfenv(mod.TryHideMapIcon)
        env.InCombatLockdown = function() return false end
        env.IsModifierKeyDown = function() return false end
        local instructor = {
            UiMapID = 1412, manualType = 762, data = {Type = "manual", Name = "Kar Stormsinger"},
            IsVisible = function() return true end, IsMouseOver = function() return true end,
        }
        env.GameTooltip = {
            ShownAsMapIcon = true, _owner = instructor, _showData = instructor.data,
            IsShown = function() return true end, GetOwner = function() return instructor end,
        }
        env.GetMouseFoci = function() return {{}} end
        namespace.MapIcons = {ConfirmHide = function(target) return target == instructor end}
        assert.is_true(mod.TryHideMapIcon())
        instructor.data = {Type = "manual"}
        assert.is_false(mod.TryHideMapIcon())
        env.GetMouseFoci = function() return {{}, instructor} end
        assert.is_true(mod.TryHideMapIcon())
        instructor.miniMapIcon = true
        assert.is_false(mod.TryHideMapIcon())
    end)

    it("coalesces zoom refreshes until a native replacement or visible cell changes", function()
        local _, stitch = FindUpvalue(mod.RefreshZoomIcons, "S")
        local scans = 0
        mod.RefreshNativeMapIcons = function() scans = scans + 1 end
        for frame = 1, 120 do mod.RefreshZoomIcons() end
        assert.equal(1, scans)
        stitch.nativeIconRevision = 1
        mod.RefreshZoomIcons()
        assert.equal(2, scans)
    end)

    it("clears at zone fit and returns as the wheel zooms out under a stationary mouse", function()
        scripts.OnUpdate(pin)
        assert.is_true(texture.shown)
        zoom = 4
        scripts.OnUpdate(pin)
        assert.is_false(texture.shown)
        zoom = 3
        scripts.OnUpdate(pin)
        assert.is_true(texture.shown)
        assert.same({2, 2}, lookups)
    end)

    it("recomputes the hovered zone when dragging the map under the mouse", function()
        scripts.OnUpdate(pin)
        assert.equal(300, texture.art)
        viewX = 0.75
        scripts.OnUpdate(pin)
        assert.equal(400, texture.art)
    end)

    it("clears on close and repaints on reopen even at the same view and cursor", function()
        scripts.OnUpdate(pin)
        scripts.OnHide(pin)
        assert.is_false(texture.shown)
        mod.RefreshZoneHighlight()
        scripts.OnUpdate(pin)
        assert.is_true(texture.shown)
        assert.same({2, 2}, lookups)
    end)

    it("accepts controller and separate combat view focus and clears when focus leaves", function()
        mouse, pad = false, true
        scripts.OnUpdate(pin)
        assert.is_true(texture.shown)
        zoom = 4
        scripts.OnUpdate(pin)
        assert.is_false(texture.shown)
        zoom = 2
        scripts.OnUpdate(pin)
        assert.is_true(texture.shown)
        pad = false
        scripts.OnUpdate(pin)
        assert.is_false(texture.shown)
        ownHover = true
        scripts.OnUpdate(pin)
        assert.is_true(texture.shown)
    end)

    it("updates under the controller cursor while panning and repaints after reopening", function()
        mouse, pad = false, true
        scripts.OnUpdate(pin)
        assert.equal(300, texture.art)
        viewX = 0.75
        scripts.OnUpdate(pin)
        assert.equal(400, texture.art)
        scripts.OnHide(pin)
        assert.is_false(texture.shown)
        mod.RefreshZoneHighlight()
        scripts.OnUpdate(pin)
        assert.is_true(texture.shown)
        assert.equal(400, texture.art)
    end)
end)
