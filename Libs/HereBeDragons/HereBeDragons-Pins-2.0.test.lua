dofile("setupTests.lua")

describe("HereBeDragons-Pins world-map icon removal", function()
    local globalNames = {"CreateFrame", "CreateFromMixins", "MapCanvasDataProviderMixin", "MapCanvasPinMixin",
        "CreateUnsecuredRegionPoolInstance", "CreateFramePool", "Minimap", "GetCVar", "WorldMapFrame", "C_Minimap", "C_Timer"}
    local savedGlobals
    local pins
    local map
    local pendingRefresh

    local function CreateIcon()
        return {
            SetParent = function() end,
            ClearAllPoints = function() end,
            SetPoint = function() end,
            Show = function(self) self.shown = true end,
            Hide = function(self) self.shown = false end,
            IsShown = function(self) return self.shown end,
        }
    end

    before_each(function()
        savedGlobals = {}
        for _, name in ipairs(globalNames) do
            savedGlobals[name] = _G[name]
        end

        map = {
            activePins = {},
            enumerateCount = 0,
        }
        pendingRefresh = nil
        function map:AcquirePin(_, icon, x, y, frameLevelType)
            local pin = setmetatable({
                UseFrameLevelType = function() end,
                SetScalingLimits = function() end,
                SetPosition = function(self, x, y) self.x, self.y = x, y end,
                shown = true,
                SetShown = function(self, shown) self.shown = shown end,
            }, {__index = pins.worldmapProviderPin})
            pin:OnAcquired(icon, x, y, frameLevelType)
            self.activePins[pin] = true
            return pin
        end
        function map:RemovePin(pin)
            self.activePins[pin] = nil
            pin:OnReleased()
        end
        function map:EnumeratePinsByTemplate()
            self.enumerateCount = self.enumerateCount + 1
            return pairs(self.activePins)
        end

        local frame = {SetScript = function(self,k,f) self[k] = f end, UnregisterAllEvents = function() end, RegisterEvent = function() end}
        QuestieLoader:ImportModule("HBD").RegisterCallback = function() end
        _G.CreateFrame = function() return frame end
        _G.CreateFromMixins = function(mixin)
            local copy = {}
            for k, v in pairs(mixin) do
                copy[k] = v
            end
            return copy
        end
        _G.MapCanvasDataProviderMixin = {GetMap = function() return map end}
        _G.MapCanvasPinMixin = {}
        _G.CreateUnsecuredRegionPoolInstance = nil
        _G.CreateFramePool = function() return {} end
        _G.C_Minimap = nil
        _G.C_Timer = {After = function(_, callback) pendingRefresh = callback end}
        _G.Minimap = {GetZoom = function() return 0 end}
        _G.GetCVar = function() return "0" end
        _G.WorldMapFrame = {
            GetCanvas = function() return {} end,
            pinPools = {},
            AddDataProvider = function() end,
        }

        dofile("Libs/HereBeDragons/HereBeDragons-Pins-2.0.lua")
        pins = QuestieLoader:ImportModule("HBDPins")
    end)

    it("fixes both badge and ordinary quest marker scale on Forever", function()
        local env = getfenv(pins.worldmapProviderPin.OnAcquired)
        local before = env.Questie
        local pin = setmetatable({
            UseFrameLevelType = function() end,
            SetScalingLimits = function(self, _, low, high) self.low, self.high = low, high end,
            SetPosition = function() end,
        }, {__index = pins.worldmapProviderPin})
        local icon = CreateIcon()
        env.Questie = {IsForever = true}
        pin:OnAcquired(icon, .25, .5)
        env.Questie = before
        assert.equal(1, pin.low)
        assert.equal(1, pin.high)
    end)

    it("should share one marker for starts of different quests within the same area and distance", function()
        local function Starter(id, area, x, y)
            local icon = CreateIcon()
            icon.data, icon.AreaID, icon.x, icon.y = {Type = "available", Id = id}, area, x, y
            local pin = map:AcquirePin(pins.worldmapPinTemplate, icon, x / 100, y / 100)
            return pin, icon
        end

        local board, boardIcon = Starter(566, 267, 62.57, 20.66)
        local nearby, nearbyIcon = Starter(567, 267, 62.63, 20.75)
        local farther = Starter(568, 267, 62.72, 20.66)
        local otherArea = Starter(569, 268, 62.57, 20.66)
        pendingRefresh()
        assert.is_true(board.shown)
        assert.is_false(nearby.shown)
        assert.is_true(farther.shown)
        assert.is_true(otherArea.shown)
        assert.are.equal(nearbyIcon, nearby.icon)

        boardIcon:Hide()
        pins.QueueStarterRefresh(boardIcon)
        pendingRefresh()
        assert.is_true(nearby.shown)

        boardIcon:Show()
        pins.QueueStarterRefresh(boardIcon)
        pendingRefresh()
        assert.is_false(nearby.shown)

        map:RemovePin(board)
        pendingRefresh()
        assert.is_true(nearby.shown)
    end)

    after_each(function()
        for _, name in ipairs(globalNames) do
            _G[name] = savedGlobals[name]
        end
    end)

    -- Another addon that copied this file kept Questie's template name, so both shared one pool and
    -- Questie's tooltip walked the other addon's pins.
    it("should name its world map pin pool after the addon that loads it", function()
        loadfile("Libs/HereBeDragons/HereBeDragons-Pins-2.0.lua")("OtherAddon")

        assert.are.equal("HereBeDragonsPins-OtherAddon-WorldMapPin", pins.worldmapPinTemplate)
        assert.are.equal(pins.worldmapPinsPool, WorldMapFrame.pinPools["HereBeDragonsPins-OtherAddon-WorldMapPin"])
    end)

    it("should remove only the pin of the given icon without scanning all pins", function()
        local ref = {}
        local removedIcon = CreateIcon()
        local keptIcon = CreateIcon()
        pins.worldmapPinRegistry[ref] = {[removedIcon] = true, [keptIcon] = true}
        local removedPin = map:AcquirePin(pins.worldmapPinTemplate, removedIcon, 0.1, 0.1)
        local keptPin = map:AcquirePin(pins.worldmapPinTemplate, keptIcon, 0.2, 0.2)

        pins:RemoveWorldMapIcon(ref, removedIcon)

        assert.is_nil(map.activePins[removedPin])
        assert.is_true(map.activePins[keptPin])
        assert.are.equal(keptIcon, keptPin.icon)
        assert.are.equal(0, map.enumerateCount)
    end)

    it("should not remove a reused pin when its former icon is removed", function()
        local ref = {}
        local oldIcon = CreateIcon()
        local newIcon = CreateIcon()
        pins.worldmapPinRegistry[ref] = {[oldIcon] = true, [newIcon] = true}
        local pin = map:AcquirePin(pins.worldmapPinTemplate, oldIcon, 0.1, 0.1)
        map:RemovePin(pin)
        map.activePins[pin] = true
        pin:OnAcquired(newIcon, 0.2, 0.2)

        pins:RemoveWorldMapIcon(ref, oldIcon)

        assert.is_true(map.activePins[pin])
        assert.are.equal(newIcon, pin.icon)
    end)

    it("should keep badges and other stitched world icons on their original frames", function()
        local mapId = 1
        map.GetMapID = function() return mapId end
        local provider = pins.worldmapProvider
        local handled = {}
        provider.HandlePin = function(_, icon) handled[icon] = true end
        provider.GetStitchedPinPosition = function(_, _, data, id)
            if data.stitched then return id / 100, 0.5 end
        end
        local badge = CreateIcon()
        badge.fixedMapBadgeSize = 27
        local localIcon = CreateIcon()
        local objective = CreateIcon()
        pins.worldmapPins[badge] = { stitched = true }
        pins.worldmapPins[objective] = { stitched = true }
        pins.worldmapPins[localIcon] = {}
        local badgePin = map:AcquirePin(pins.worldmapPinTemplate, badge, 0.01, 0.5)
        local objectivePin = map:AcquirePin(pins.worldmapPinTemplate, objective, 0.01, 0.5)
        local localPin = map:AcquirePin(pins.worldmapPinTemplate, localIcon, 0.1, 0.1)

        mapId = 20
        provider:RefreshAllData()

        assert.is_true(map.activePins[badgePin])
        assert.are.equal(0.2, badgePin.x)
        assert.is_nil(handled[badge])
        assert.is_true(map.activePins[objectivePin])
        assert.are.equal(0.2, objectivePin.x)
        assert.is_nil(handled[objective])
        assert.is_nil(map.activePins[localPin])
        assert.is_true(handled[localIcon])

        pins.worldmapPins[badge].stitched = false
        provider.forceUpdate = true
        provider:RefreshAllData()
        assert.is_nil(map.activePins[badgePin])
        assert.is_true(handled[badge])
    end)

    it("should release the previous pin when an icon is handled again", function()
        local icon = CreateIcon()
        local oldPin = map:AcquirePin(pins.worldmapPinTemplate, icon, 0.1, 0.1)
        map.GetMapID = function() return nil end
        pins.worldmapProvider.GetMap = function() return map end

        pins.worldmapProvider:HandlePin(icon, {})

        assert.is_nil(map.activePins[oldPin])
    end)
    it("keeps pins through a position gap, restores them after a longer outage and finds newly nearby pins", function()
        local hbd = QuestieLoader:ImportModule("HBD")
        local oldTime, oldPosition, oldZone = _G.GetTime, hbd.GetPlayerWorldPosition, hbd.GetPlayerZone
        local now, x = 0, 0
        _G.GetTime = function() return now end
        hbd.GetPlayerWorldPosition = function() return x, 0, 1 end
        hbd.GetPlayerZone = function() return 1 end
        local m = pins.Minimap
        m.IsVisible = function() return true end
        m.GetScale = function() return 1 end
        m.GetWidth = function() return 160 end
        m.GetHeight = m.GetWidth
        local icon, other = CreateIcon(), CreateIcon()
        pins.minimapPins[icon] = {instanceID=1,x=0,y=0}
        pins.minimapPins[other] = {instanceID=1,x=210,y=0}
        local function tick(dt)
            now = now + dt
            pins.updateFrame:OnUpdate(dt)
        end
        tick(1.1)
        assert.is_true(icon.shown)
        x = nil
        tick(0.04)
        assert.is_true(icon.shown)
        tick(0.2)
        assert.is_false(icon.shown)
        x = 0
        tick(0.04)
        assert.is_true(icon.shown)
        x = 110
        tick(0.04)
        tick(0.4)
        assert.is_true(other.shown)
        _G.GetTime, hbd.GetPlayerWorldPosition, hbd.GetPlayerZone = oldTime, oldPosition, oldZone
    end)

end)
