describe("Stitched map zoom transitions", function()
    local stitch, clock, cost

    local function upvalue(callback, key, replacement)
        for index = 1, 60 do
            local name, value = debug.getupvalue(callback, index)
            if name == key then
                if replacement ~= nil then debug.setupvalue(callback, index, replacement) end
                return value
            end
        end
        error("Missing upvalue " .. key)
    end

    local function frame()
        return {
            Hide = function(self) self.shown = false end,
            Show = function(self) self.shown = true end,
            SetAllPoints = function() end,
            SetShown = function(self, shown) self.shown = shown end,
            SetScript = function(self, key, handler) self[key] = handler end,
            SetAlpha = function(self, alpha) self.alpha = alpha end,
        }
    end

    before_each(function()
        clock, cost = 0, 0
        local env = setmetatable({
            CreateFrame = frame, GetTime = function() return clock end,
            debugprofilestop = function() return cost end,
            wipe = function(list) for key in pairs(list) do list[key] = nil end end,
        }, {__index = _G})
        local namespace = {Media = {tex = ""}, GetModule = function() return {defaults = {}} end}
        for _, name in ipairs({"Stitch", "Close"}) do
            setfenv(assert(loadfile("BetterMap/Map/" .. name .. ".lua")), env)("DevsQuestTracker", namespace)
        end
        stitch = namespace.MapStitch
    end)

    it("uses one unsnapped texture per painted title across zoom changes", function()
        local names = upvalue(stitch.BuildNames, "names")
        local letter = upvalue(stitch.BuildNames, "Letter")
        upvalue(letter, "Place", function() return {left = 0, top = 0, sx = 1, sy = 1} end)
        local regions, parent = {}, {omFade = 1}
        local function noop() end
        function parent:CreateTexture()
            local region = {
                SetTexture = function(self, path) self.path = path end,
                SetTexCoord = function(self, ...) self.coords = {...} end,
                SetSize = function(self, width) self.width = width end,
                SetSnapToPixelGrid = function(self, snap) self.snap = snap end,
                SetPoint = function(self, point, anchor) self.point, self.anchor = point, anchor end,
            }
            table.insert(regions, region)
            return region
        end
        for index, text in ipairs({"Kalimdor", "Eastern Kingdoms", "The Veiled Sea", "The Great Sea", "The Forbidding Sea"}) do
            names[index] = {parent, {name = {text = text}}}
        end
        stitch.BuildNames()
        parent.omFade = 0.4
        stitch.BuildNames()
        assert.equal(5, #regions)
        assert.equal("MapTitles.blp", regions[1].path)
        assert.same({0, 944/1024, 0, 128/1024}, regions[1].coords)
        assert.equal("TOPLEFT", regions[1].point)
        assert.is_true(regions[1].anchor == parent)
        assert.is_false(regions[1].snap)
        assert.equal(944, regions[1].width)
    end)

    it("crossfades counts and detailed markers without a gap on reversal", function()
        local counts = stitch.PinSet("exploreCount", 1)
        counts.maxZoom = 3
        local detail = stitch.PinSet("explore1", 3)
        local show = upvalue(upvalue(stitch.RefreshIconLayers, "ShowSets"), "ShowSet")
        for _, zoom in ipairs({3, 3.1, 3.5, 3.825, 4.2, 4.65, 4.2, 3.825, 3.5, 3.1, 3}) do
            upvalue(show, "zoomNow", zoom)
            stitch.RefreshIconLayers()
            local low = counts.shownNow and counts.zoomAlpha or 0
            local high = detail.shownNow and detail.zoomAlpha or 0
            assert.near(1, low + high, 0.005)
            if zoom == 3.5 then assert.near(0.22, high, 0.02) end
            if zoom == 3.825 then assert.near(0.5, high, 0.005) end
            if zoom == 4.65 then assert.equal(1, high) end
        end
    end)

    it("keeps native handoffs steady near the middle of the fade", function()
        local flight = stitch.PinSet("flight", 2.5)
        assert.equal("flight", flight.key)
        local show = upvalue(upvalue(stitch.RefreshIconLayers, "ShowSets"), "ShowSet")
        for _, zoom in ipairs({3.4, 3.19, 3.14, 3.21}) do
            upvalue(show, "zoomNow", zoom)
            stitch.RefreshIconLayers()
            assert.is_true(flight.nativeReady)
        end
        assert.equal(2, stitch.nativeIconRevision)
    end)

    it("starts fading on file arrival and follows the current blend", function()
        local tile = frame()
        tile.omTerrainFile = 1
        tile.IsObjectLoaded = function(self) return self.loaded end
        stitch.FadeIn(tile, 1)
        clock = 0.45
        stitch.softIn.frame:OnUpdate()
        assert.equal(0, tile.alpha)
        tile.loaded = true
        stitch.softIn.frame:OnUpdate()
        stitch.SetAlphaSoft(tile, 0.6)
        clock = 0.6
        stitch.softIn.frame:OnUpdate()
        assert.near(0.3, tile.alpha, 0.001)
        clock = 0.8
        stitch.softIn.frame:OnUpdate()
        assert.equal(0.6, tile.alpha)
        assert.is_false(stitch.softIn.frame.shown)
    end)

    it("yields slow uploads after a batch and drains the queue", function()
        local loader = upvalue(stitch.QueueLoad, "loader")
        local calls = 0
        for index = 1, 100 do
            local texture = frame()
            texture.omFile = index
            texture.SetTexture = function() calls, cost = calls + 1, cost + 0.5 end
            stitch.QueueLoad(texture)
        end
        loader:OnUpdate()
        assert.equal(4, calls)
        for index = 1, 26 do
            clock = clock + 0.4
            loader:OnUpdate()
        end
        assert.equal(100, calls)
        assert.is_false(loader.shown)
    end)

    it("holds outgoing terrain for a large batch until its last fade finishes", function()
        local settle = upvalue(upvalue(stitch.SetView, "UpdateMinimap"), "SettleMinimap")
        local waiting = upvalue(settle, "MinimapWaiting")
        local fresh = upvalue(waiting, "fresh")
        for index = 1, 90 do
            local tile = frame()
            fresh[index] = {tile, 0}
            if index == 70 then stitch.FadeIn(tile, 1) end
        end
        assert.is_true(waiting(0.1))
        assert.equal(1, #fresh)
        clock = 0.4
        stitch.softIn.frame:OnUpdate()
        assert.is_false(waiting(clock))
        assert.equal(0, #fresh)
    end)
end)
