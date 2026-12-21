describe("Map townsfolk overlap", function()
    local stitch, module, sets, clock, driver, sorted, foreignVisits
    local visible = {IsVisible = function() return true end}

    local function pin(position)
        return {
            anchor = {}, omCell = {here = true}, shown = true,
            GetCenter = function(self) return position + (self.omDX or 0), 100 + (self.omDY or 0) end,
            GetEffectiveScale = function() return 1 end,
            GetWidth = function() return 12 end, GetHeight = function() return 12 end,
            IsShown = function(self) return self.shown end,
            IsVisible = function(self) return self.shown and self.omCell.here end,
            GetAlpha = function(self) return self.alpha or 1 end,
            SetAlpha = function(self, alpha) self.alpha = alpha end,
            Hide = function(self) self.shown = false end, Show = function(self) self.shown = true end,
            ClearAllPoints = function() end, SetPoint = function() end,
        }
    end

    before_each(function()
        clock, sorted, foreignVisits = 0, 0, 0
        module = {defaults = {}, db = {declutter = "hide"}}
        sets = {quests = {frame = visible, pins = {pin(100)}}, tf_vendor = {frame = visible, pins = {pin(100)}}}
        stitch = {
            PinSets = function() return sets end, Roots = function() return nil, visible end,
            ForeignPins = function() foreignVisits = foreignVisits + 1 end,
        }
        driver = {Hide = function() end, Show = function() end, SetScript = function(self, key, callback) self[key] = callback end}
        local env = setmetatable({
            WorldMapFrame = false, CreateFrame = function() return driver end, GetTime = function() return clock end,
            geterrorhandler = function() return error end,
            table = {sort = function(list, compare) sorted = #list table.sort(list, compare) end},
        }, {__index = _G})
        setfenv(assert(loadfile("BetterMap/Map/Declutter.lua")), env)("DevsQuestTracker", {
            MapStitch = stitch, GetModule = function() return module end,
        })
    end)

    local function settle()
        stitch.Declutter()
        clock = clock + 0.2
        driver:OnUpdate()
        clock = clock + 0.2
        driver:OnUpdate()
    end

    it("fades just the overlapping vendor and resists small boundary changes", function()
        local vendor = sets.tf_vendor.pins[1]
        stitch.Declutter()
        clock = 0.13
        driver:OnUpdate()
        clock = 0.21
        driver:OnUpdate()
        assert.near(0.5, vendor.alpha, 0.001)
        assert.is_nil(sets.quests.pins[1].alpha)
        sets.quests.pins[1] = pin(114)
        settle()
        assert.is_false(vendor.shown)
        sets.quests.pins[1] = pin(116)
        settle()
        assert.is_true(vendor.shown)
        assert.equal(1, vendor.alpha)
    end)

    it("only sorts movable icons after a burst of map changes", function()
        for index = 2, 1000 do sets.quests.pins[index] = pin(index * 20 + 200) end
        sets.tf_innkeeper = {frame = visible, pins = {pin(170)}}
        for index = 1, 10 do
            stitch.Declutter()
            clock = clock + 0.05
            driver:OnUpdate()
        end
        assert.equal(0, foreignVisits)
        settle()
        assert.equal(2, sorted)
        assert.equal(1, foreignVisits)
        assert.is_true(sets.quests.pins[1].shown)
        assert.is_false(sets.tf_vendor.pins[1].shown)
    end)

    it("defers the overlap pass even when zoom frames are slower than the rest interval", function()
        module.Zooming = function() return true end
        for index = 1, 10 do
            stitch.Declutter()
            clock = clock + 0.2
            driver:OnUpdate()
        end
        assert.equal(0, foreignVisits)
        module.Zooming = function() return false end
        driver:OnUpdate()
        assert.equal(1, foreignVisits)
    end)

    it("restores offscreen vendors and skips fixed and foreign geometry without candidates", function()
        local vendor = sets.tf_vendor.pins[1]
        settle()
        vendor.omCell.here = false
        sets.quests.pins[1].GetCenter = function() error("unexpected geometry lookup") end
        settle()
        assert.is_true(vendor.shown)
        assert.equal(1, foreignVisits)
    end)

    it("moves a vendor aside and restores it when overlap handling is disabled", function()
        local vendor = sets.tf_vendor.pins[1]
        module.db.declutter = "move"
        settle()
        assert.is_true(vendor.shown)
        assert.is_not_nil(vendor.omDX)
        module.db.declutter = "off"
        settle()
        assert.is_nil(vendor.omDX)
        assert.is_nil(vendor.omDY)
    end)
    it("finds more spaces around a stack without covering the quest", function()
        module.db.declutter = "move"
        for i=2,16 do sets.tf_vendor.pins[i] = pin(100) end
        settle()
        local count = 0
        for _, v in ipairs(sets.tf_vendor.pins) do
            if v.shown then count = count + 1 end
        end
        assert.is_true(count >= 14)
        assert.is_true(sets.quests.pins[1].shown)
    end)

end)
