describe("Forever map corner buttons", function()
    local function noop() end

    local function frame()
        local f = {shown = true, hooks = {}}
        function f:HookScript(event, fn)
            self.hooks[event] = self.hooks[event] or {}
            table.insert(self.hooks[event], fn)
        end
        function f:Hide() self.shown = false end
        function f:IsShown() return self.shown end
        function f:Show()
            self.shown = true
            for _, fn in ipairs(self.hooks.OnShow or {}) do fn(self) end
        end
        return f
    end

    it("matches only the three launchers, including late registration and redraws", function()
        local map, pin, tracker, rare, other, filter = frame(), frame(), frame(), frame(), frame(), frame()
        local stitched, combat = true, false
        local mod = {IsStitched = function() return stitched end}
        local hooks, events = {}, {}
        map.overlayFrames = {filter, pin}
        pin.OnLoad = function() end
        pin.IsProtected = function() return true end
        tracker.Refresh = function() end
        rare.Refresh = function() end
        other.Refresh = function() end
        local krowi = {Buttons = {other, tracker, pin}}
        local ns = {
            Client = "Forever", MapStitch = {}, GetModule = function() return mod end,
            RegisterEvent = function(_, event, callback) events[event] = callback end,
        }
        local env = {
            _G = {}, InCombatLockdown = function() return combat end,
            WorldMapTrackingPinButtonMixin = {OnLoad = pin.OnLoad},
            QuestieWorldMapButtonMixin = {Refresh = tracker.Refresh},
            C_Timer = {After = noop}, LibStub = function() return krowi end,
            hooksecurefunc = function(_, method, callback) hooks[method] = callback end,
        }
        setfenv(assert(loadfile("BetterMap/Map/Compat.lua")), setmetatable(env, {__index = _G}))("Test", ns)
        mod:SetupCompat(map)
        assert.is_false(pin.shown)
        assert.is_false(tracker.shown)
        assert.is_true(other.shown and filter.shown)
        env.RSWorldMapButtonMixin = {Refresh = rare.Refresh}
        table.insert(krowi.Buttons, rare)
        hooks.Add()
        assert.is_false(rare.shown)
        for _ = 1, 5 do
            map:Show()
            rare:Show()
            tracker:Show()
            pin:Show()
            assert.is_false(rare.shown or tracker.shown or pin.shown)
            assert.is_true(other.shown and filter.shown)
        end
        assert.equal(1, #pin.hooks.OnShow)
        combat = true
        pin:Show()
        assert.is_true(pin.shown)
        combat = false
        events.PLAYER_REGEN_ENABLED()
        assert.is_false(pin.shown)
        combat, stitched = true, false
        mod.OnStitchedChanged(false)
        assert.is_false(pin.shown)
        combat = false
        events.PLAYER_REGEN_ENABLED()
        assert.is_true(rare.shown and tracker.shown and pin.shown)
        tracker:Hide()
        combat, stitched = true, true
        mod.OnStitchedChanged(true)
        combat = false
        events.PLAYER_REGEN_ENABLED()
        assert.is_false(rare.shown or tracker.shown or pin.shown)
        stitched = false
        mod.OnStitchedChanged(false)
        assert.is_false(tracker.shown)
        assert.is_true(rare.shown and pin.shown)
    end)
end)
