describe("World map Escape", function()
    local keys, map, env, state, after, regen
    before_each(function()
        state = {}
        map = { visible = true, IsVisible = function(self) return self.visible end }
        keys = {
            Hide = function(self) self.hidden = true end,
            Show = function(self) self.hidden = false end,
            EnableKeyboard = function(self, enabled) self.enabled = enabled end,
            SetPropagateKeyboardInput = function(self, pass)
                assert.is_falsy(state.combat)
                self.pass = pass
            end,
            SetScript = function(self, event, fn) self[event] = fn end,
        }
        local mod = {
            defaults = {}, PadUI = function() return state.pad end,
            IsSketching = function() return state.sketch end,
        }
        local ns = {
            GetModule = function() return mod end,
            RegisterEvent = function(_, event, fn)
                assert.equal("PLAYER_REGEN_ENABLED", event)
                regen = fn
            end,
            EscapeFrameShown = function() return state.dialog end,
        }
        env = setmetatable({
            CreateFrame = function(_, _, parent) assert.equal(map, parent) return keys end,
            InCombatLockdown = function() return state.combat end,
            GetCurrentKeyBoardFocus = function() return state.focus end,
            StaticPopup2 = { IsVisible = function() return state.popup end },
            C_Timer = { After = function(_, fn) after = fn end },
            HideUIPanel = function(panel)
                assert.equal(map, panel)
                assert.is_false(keys.pass)
                panel.visible = false
            end,
        }, { __index = _G })
        env._G = env
        setfenv(assert(loadfile("BetterMap/Map/Window.lua")), env)("DevsQuestTracker", ns)
        mod.SetupMapEscape(map)
    end)

    it("consumes Escape before closing and passes other keys after reopening", function()
        for i = 1, 3 do
            map.visible = true
            assert.is_false(keys.hidden)
            assert.is_true(keys.enabled)
            keys:OnKeyDown("W")
            assert.is_true(keys.pass)
            assert.is_true(map.visible)
            keys:OnKeyDown("ESCAPE")
            assert.is_false(map.visible)
            assert.is_false(keys.pass)
            after()
            assert.is_true(keys.pass)
        end
    end)

    it("leaves the keyboard alone if combat starts during the close", function()
        keys:OnKeyDown("ESCAPE")
        state.combat = true
        after()
        assert.is_true(keys.hidden)
        state.combat = false
        regen()
        assert.is_false(keys.hidden)
        assert.is_true(keys.pass)
    end)

    for _, mode in ipairs({"combat", "pad", "focus", "sketch", "dialog", "popup"}) do
        it("defers Escape for " .. mode, function()
            state[mode] = true
            keys:OnKeyDown("ESCAPE")
            assert.is_true(keys.pass)
            assert.is_true(map.visible)
        end)
    end
end)
