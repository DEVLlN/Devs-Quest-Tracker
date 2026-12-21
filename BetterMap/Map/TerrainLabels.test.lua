describe("Terrain Detail label coverage", function()
    local ns, update, frames, root, activeMap, hiddenCity, hiddenLand, areaName, missingTexture

    local function NewFrame(parent)
        local frame = { parent = parent }
        local function noop() end
        frame.SetSize, frame.SetAllPoints, frame.SetFrameLevel = noop, noop, noop
        frame.ClearAllPoints = noop
        function frame:SetAlpha(alpha) self.alpha = alpha end
        function frame:SetScale(scale) self.scale = scale end
        function frame:GetEffectiveScale() return (self.scale or 1) * self.parent:GetEffectiveScale() end
        function frame:SetPoint(_, relative, _, x, y)
            self.anchor, self.xOffset, self.yOffset = relative, x, y
            self.placements = (self.placements or 0) + 1
        end
        function frame:Show() self.shown = true end
        function frame:Hide() self.shown = false end
        function frame:SetShown(value) self.shown = value end
        function frame:CreateTexture()
            local image = { loads = 0 }
            image.SetPoint, image.SetSize = noop, noop
            function image:SetShown(value) self.shown = value end
            function image:Hide() self.shown = false end
            function image:SetTexture(path)
                self.loads = self.loads + 1
                self.path = path
                return not missingTexture
            end
            function image:SetTexCoord(x0, _, y0)
                self.x0, self.y0 = x0, y0
            end
            frame.image = image
            return image
        end
        function frame:CreateFontString()
            local line = {}
            line.SetFont, line.SetTextColor, line.SetShadowColor = noop, noop, noop
            line.SetShadowOffset, line.SetPoint = noop, noop
            function line:SetText(value) self.value = value end
            function line:SetShown(value) self.shown = value end
            function line:GetStringWidth() return #self.value * 6 end
            return line
        end
        frames[#frames + 1] = frame
        return frame
    end

    local function Visible(text)
        for _, frame in ipairs(frames) do
            if frame.shown and frame.parent and frame.parent.shown then
                if frame.text and frame.text.shown and frame.text.value == text then return true end
                local atlas = ns.MapTerrainLabelAtlas
                local rect = atlas.labels[text]
                local image = frame.image
                if rect and image and image.shown
                    and image.path == "test/MapTerrainLabels\\Friz-" .. rect[1] .. ".blp"
                    and image.x0 == rect[2] / atlas.size and image.y0 == rect[3] / atlas.size then return true end
            end
        end
        return false
    end

    before_each(function()
        frames, activeMap, hiddenCity, hiddenLand, areaName, missingTexture = {}, nil, false, false, nil, false
        root = { scale = 24, GetEffectiveScale = function(self) return self.scale end }
        local stitch = {
            viewHooks = {}, terrainMix = 1, artTop = 10,
            Root = function() return root end,
            SmoothPinTexture = function() end,
            Size = function() return 1000, 670 end,
            NewFrame = function(_, parent) return NewFrame(parent) end,
            Rect = function(id) if id == activeMap then return 0, 1, 0, 1 end end,
            CityMapHidden = function() return hiddenCity end,
            UndergroundCity = function() end,
            HiddenAt = function() return hiddenLand end,
            FromYards = function(_, x, y)
                if x == -6091.2 and y == -3184.8 then return 0.8, 0.5 end
                return 0.4, 0.4
            end,
        }
        local env = setmetatable({
            STANDARD_TEXT_FONT = "test",
            C_Map = { GetAreaInfo = function(id)
                if areaName then return id == 1517 and areaName or "" end
                return "Area " .. id
            end },
            tinsert = table.insert,
            wipe = function(values) for key in pairs(values) do values[key] = nil end end,
        }, { __index = _G })
        ns = { MapStitch = stitch, Media = { tex = "test/" }, L = setmetatable({}, { __index = function(_, key) return key end }) }
        assert(loadfile("BetterMap/Data/Forever/Explore.lua"))("test", ns)
        assert(loadfile("BetterMap/Data/Forever/TerrainLabels.lua"))("test", ns)
        setfenv(assert(loadfile("BetterMap/Map/TerrainLabels.lua")), env)("test", ns)
        update = function(u, v, hu, hv, steps)
            return stitch.viewHooks[1](u, v, hu, hv, 24, steps or 24)
        end
    end)

    it("shows every painted district in each of the six capitals at full detail", function()
        for mapID = 1453, 1458 do
            activeMap = mapID
            update(0.5, 0.5, 0.5, 0.5)
            for _, entry in ipairs(ns.MapTerrainDistricts[mapID]) do
                assert.is_true(Visible(entry[4] and ("Area " .. entry[4]) or entry[1]))
            end
        end
    end)

    it("has an anchor for every named area in the stitched exploration data", function()
        local covered = {}
        for _, entries in pairs(ns.MapTerrainLandmarks) do
            for area in pairs(entries) do covered[area] = true end
        end
        for _, zone in pairs(ns.MapExplore.achievements) do
            for _, piece in pairs(ns.MapExplore.pieces[zone[2]]) do covered[piece[2][1]] = true end
        end
        for _, zone in pairs(ns.MapExplore.achievements) do
            for _, piece in pairs(ns.MapExplore.pieces[zone[2]]) do
                for _, area in ipairs(piece[2]) do assert.is_true(covered[area]) end
            end
        end
    end)

    it("labels the Ruins of Lordaeron by the north entrance and leaves central Undercity clear", function()
        activeMap = 1420
        update(0.6219, 0.7268, 0.06, 0.06)
        assert.is_false(Visible("Area 153"))

        activeMap = 1458
        update(0.6615, 0.1037, 0.15, 0.10)
        assert.is_true(Visible("The Ruins of Lordaeron"))
        update(0.6615, 0.50, 0.15, 0.10)
        assert.is_false(Visible("The Ruins of Lordaeron"))
    end)

    it("uses city discovery state and hides terrain labels when returning to painted mode", function()
        activeMap = 1454
        update(0.5, 0.5, 0.5, 0.5)
        assert.is_true(Visible("Area 5168"))
        hiddenCity = true
        update(0.5, 0.5, 0.5, 0.5)
        assert.is_false(Visible("Area 5168"))
        hiddenCity = false
        ns.MapStitch.terrainMix = 0
        update(0.5, 0.5, 0.5, 0.5)
        assert.is_false(Visible("Area 5168"))
    end)

    it("uses a cached baked texture for a matching name and live text for different client lettering", function()
        activeMap, areaName = 1418, "Uldaman"
        update(0.8, 0.5, 0.04, 0.04)
        assert.is_true(Visible("Uldaman"))
        local label = frames[2]
        assert.is_nil(label.text)
        assert.are.equal(1, label.image.loads)
        update(0.8, 0.5, 0.04, 0.04)
        assert.are.equal(1, label.image.loads)
        areaName = "Translation"
        update(0.8, 0.5, 0.04, 0.04)
        assert.is_false(label.image.shown)
        assert.is_true(Visible("Translation"))
        areaName = "Uldaman"
        update(0.8, 0.5, 0.04, 0.04)
        assert.is_true(Visible("Uldaman"))
        assert.is_false(label.text.shown)
    end)

    it("scales the label with the terrain root without moving its world anchor", function()
        activeMap, areaName = 1418, "Uldaman"
        update(0.8, 0.5, 0.04, 0.04)
        local layer, label = frames[1], frames[2]
        assert.is_true(Visible("Uldaman"))
        assert.are.equal(layer, label.anchor)
        assert.are.equal(root, layer.parent)
        assert.are.equal(800, label.xOffset * layer.scale)
        assert.are.equal(-335, label.yOffset * layer.scale)
        assert.are.equal(1, label:GetEffectiveScale())
        assert.are.equal(1, label.placements)

        root.scale = 30
        assert.are.equal(1.25, label:GetEffectiveScale())
        update(0.8, 0.5, 0.032, 0.032)
        assert.are.equal(1, label.placements)
        assert.are.equal(1, label.image.loads)
        root.scale = 18
        assert.are.equal(0.75, label:GetEffectiveScale())
    end)

    it("fades names from 30x to 98x and restores them when zooming out", function()
        activeMap, areaName = 1418, "Uldaman"
        update(0.8, 0.5, 0.04, 0.04, 30)
        local layer = frames[1]
        assert.is_true(Visible("Uldaman"))
        assert.are.equal(1, layer.alpha)

        update(0.8, 0.5, 0.04, 0.04, 64)
        assert.is_true(Visible("Uldaman"))
        assert.are.equal(0.5, layer.alpha)

        update(0.8, 0.5, 0.04, 0.04, 98)
        assert.is_false(Visible("Uldaman"))

        update(0.8, 0.5, 0.04, 0.04, 28)
        assert.is_true(Visible("Uldaman"))
        assert.are.equal(1, layer.alpha)
    end)

    it("draws live text when an atlas texture cannot be loaded", function()
        activeMap, areaName, missingTexture = 1418, "Uldaman", true
        update(0.8, 0.5, 0.04, 0.04)
        assert.is_true(Visible("Uldaman"))
        local label = frames[2]
        assert.is_false(label.image.shown)
        assert.is_true(label.text.shown)
        update(0.8, 0.5, 0.04, 0.04)
        assert.are.equal(1, label.image.loads)
    end)

    it("shows a secondary landmark and respects the outdoor exploration cover", function()
        activeMap = 1418
        update(0.8, 0.5, 0.04, 0.04)
        assert.is_true(Visible("Area 1517"))
        hiddenLand = true
        update(0.8, 0.5, 0.04, 0.04)
        assert.is_false(Visible("Area 1517"))
    end)
end)
