describe("World map waypoint ownership", function()
    local module, waypoint, stops, queued, globals, reads

    before_each(function()
        stops, reads = {}, 0
        local map = {IsShown = function() return true end, HookScript = function() end}
        globals = {ForeverMapMarkers = {ShortestPathForever = function(target)
            assert.equal(map, target)
            reads = reads + 1
            return stops
        end}}
        local stitch = {
            QUEST_PIN_BASE = 10, QUEST_PIN_LEVELS = 20,
            Rect = function() return true end,
            PinSet = function() return {pins = {}, shownNow = true} end,
            ClearPinSet = function(set) set.pins = {} end,
            AddPin = function(set, worldX, worldY)
                waypoint = {
                    u = worldX, v = worldY, shown = true,
                    SetScript = function() end,
                    SetShown = function(self, value) self.shown = value end,
                    IsShown = function(self) return self.shown end,
                }
                set.pins[1] = waypoint
                return waypoint
            end,
        }
        module = {
            defaults = {}, db = {}, HostMap = function() return 1 end,
            IsStitched = function() return true end,
            ToWorld = function(id, posX, posY)
                if id == 1 then return 0.1 + posX / 4, posY / 4 end
                return posX, posY
            end,
        }
        local namespace = {
            MapStitch = stitch, GetModule = function() return module end, RegisterEvent = function() end,
            Safe = {Finite = function(posX, posY) return type(posX) == "number" and type(posY) == "number" end},
        }
        local env = setmetatable({
            _G = globals, CreateFrame = function() return {SetScript = function() end} end,
            C_Timer = {After = function(_, callback) queued = callback end},
        }, {__index = _G})
        setfenv(assert(loadfile("BetterMap/Map/Nav.lua")), env)("DevsQuestTracker", namespace)
        module.WaypointPoint = function() return 2, 0.25, 0.2, true end
        module.SetupWaypointMeters = function() return true end
        module.SetupTitleSearch = function() end
        module:SetupNav(map)
        module:BuildNav()
    end)

    it("defers to a visible route stop across map coordinates and restores the waypoint when it disappears", function()
        stops[1] = {kind = "stop", x = 0.60001, y = 0.8}
        queued()
        assert.is_false(waypoint.shown)
        assert.is_true(module.WaypointMarkerAt(0.25, 0.2))
        assert.is_false(module.WaypointMarkerAt(0.251, 0.2))
        stops = {}
        module.RefreshWaypointOverlap()
        assert.is_true(waypoint.shown)
    end)

    it("hides only the waypoint at a visible Polestar destination without SPF", function()
        globals.ForeverMapMarkers = nil
        local point = {map=1, x=60, y=80}
        local frame = {data={layer={name="nav.target"},pin=point},
            IsVisible=function() return true end, GetEffectiveAlpha=function() return 1 end}
        globals.Polestar = {Pins={GetWorldFrames=function() return {frame} end}}
        queued()
        assert.is_false(waypoint.shown)
        point.x = 61
        module.RefreshWaypointOverlap()
        assert.is_true(waypoint.shown)
        point.x = 60
        frame.IsVisible = function() return false end
        module.RefreshWaypointOverlap()
        assert.is_true(waypoint.shown)
    end)

    it("suppresses a guide-owned turn only while its route stop is displayed", function()
        local active, opacity = true, 1
        globals.ShortestPathForever = {API = {Active = function() return active end}}
        local point = {uiMapID=2, x=0.25, y=0.2}
        globals.ShortestPathForeverCharDB = {guideWaypoint=point}
        module.ExternalMarkerStyle = function() return opacity end
        stops[1] = {kind="stop", x=0.604, y=0.8}
        module.WaypointPoint = function() return 2,0.25,0.2,false end
        module.RefreshWaypoint()
        queued()
        assert.is_false(waypoint.shown)
        assert.is_true(module.WaypointMarkerAt(0.25,0.2))
        opacity=0
        module.RefreshWaypointOverlap()
        assert.is_true(waypoint.shown)
        opacity,active=1,false
        module.RefreshWaypointOverlap()
        assert.is_true(waypoint.shown)
        active,point.x=true,0.2501
        module.RefreshWaypointOverlap()
        assert.is_true(waypoint.shown)
        point.x=0.25
        module.RefreshWaypointOverlap()
        assert.is_false(waypoint.shown)
        stops={}
        module.RefreshWaypointOverlap()
        assert.is_true(waypoint.shown)
    end)

    it("keeps separate guidance turns and ignores other route artwork", function()
        stops = {{kind = "stop", x = 0.604, y = 0.8}, {kind = "flight", x = 0.6, y = 0.8}}
        queued()
        assert.is_true(waypoint.shown)
        stops[1].x = 0.6
        module.RefreshWaypointOverlap()
        assert.is_false(waypoint.shown)
        module.db.hideShortestPathMarks = true
        module.RefreshWaypointOverlap()
        assert.is_true(waypoint.shown)
        assert.equal(2, reads)
    end)

    it("leaves a marker when the provider is unavailable and skips checks without a waypoint", function()
        globals.ForeverMapMarkers.ShortestPathForever = function() error("provider unavailable") end
        queued()
        assert.is_true(waypoint.shown)
        globals.ForeverMapMarkers = nil
        module.RefreshWaypointOverlap()
        assert.is_true(waypoint.shown)
        module.WaypointPoint = function() end
        module.RefreshWaypoint()
        module.RefreshWaypointOverlap()
        assert.is_nil((module.WaypointMarkerAt(0.25, 0.2)))
    end)
end)
