describe("Better Map benchmark", function()
    it("leaves display settings alone on setup, start, cancellation and combat interruption", function()
        local function noop() end
        local writes, tick = {}, nil
        local function record(name) table.insert(writes, name) end
        local mod = {
            db = {benchCapped = {maxFPS = "60", vsync = "1"}},
            IsStitched = function() return true end,
            ViewNow = function() return 1, 2, 3 end,
            ShowNow = noop,
        }
        local ns = {
            GetModule = function() return mod end, Print = noop, MapStitch = {ResetShown = noop},
            L = setmetatable({}, {__index = function(_, key) return key end}),
        }
        local env = setmetatable({
            CreateFrame = function()
                return {Show = noop, Hide = noop, SetScript = function(_, _, fn) tick = fn end}
            end,
            GetCVar = function(name) return name == "vsync" and "1" or "144" end,
            SetCVar = record, C_CVar = {SetCVar = record}, InCombatLockdown = function() return false end,
        }, {__index = _G})
        setfenv(assert(loadfile("BetterMap/Map/Bench.lua")), env)("DevsQuestTracker", ns)
        mod:SetupBench({IsShown = function() return true end})
        mod:Bench()
        assert.is_true(mod.benching)
        mod:Bench()
        assert.is_false(mod.benching)
        mod:Bench()
        env.InCombatLockdown = function() return true end
        tick(nil, 0.016)
        assert.is_false(mod.benching)
        assert.same({}, writes)
    end)
end)
