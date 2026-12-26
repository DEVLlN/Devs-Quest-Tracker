dofile("setupTests.lua")

describe("QuestieFrame", function()
    ---@type QuestieDB
    local QuestieDB
    ---@type QuestieMap
    local QuestieMap
    ---@type QuestieQuest
    local QuestieQuest
    ---@type QuestieFrame
    local QuestieFrame
    ---@type QuestieWaypoints
    local QuestieWaypoints

    ---@type IconFrame
    local QuestieFrameInstance

    before_each(function()
        Questie.db.profile = {
            enabled = true,
            enableMapIcons = true,
            enableMiniMapIcons = true,
            enableTurnins = true,
            enableObjectives = true,
            enableAvailable = true,
            showAvailableQuests = true,
            showRepeatableQuests = true,
            showEventQuests = true,
            showDungeonQuests = true,
            showRaidQuests = true,
            showPvPQuests = true,
            enableAvailableItems = true,
            hideUnexploredMapIcons = false,
            hideUntrackedQuestsMapIcons = false,
        }

        QuestieDB = QuestieLoader:ImportModule("QuestieDB")
        QuestieDB.IsRepeatable = function() return false end
        QuestieDB.IsActiveEventQuest = function() return false end
        QuestieDB.IsDungeonQuest = function() return false end
        QuestieDB.IsRaidQuest = function() return false end
        QuestieDB.IsPvPQuest = function() return false end
        QuestieDB.IsRuneAndShouldBeHidden = function() return false end

        QuestieMap = QuestieLoader:ImportModule("QuestieMap")
        QuestieMap.utils = {IsExplored = function() return true end}
        dofile("Modules/Options/QuestieOptionsDefaults.lua")
        dofile("Modules/Map/QuestieMapUtils.lua")

        QuestieQuest = QuestieLoader:ImportModule("QuestieQuest")
        QuestieQuest.ShouldShowQuestNotes = function() return true end

        QuestieLoader:ImportModule("DailyQuests")

        QuestieWaypoints = QuestieLoader:ImportModule("QuestieWaypoints")
        QuestieWaypoints.SetHighlighted = spy.new(function() end)

        dofile("Localization/l10n.lua")
        dofile("Modules/FramePool/QuestieFrame.lua")
        QuestieFrame = QuestieLoader:ImportModule("QuestieFrame")
        QuestieFrameInstance = {
            data = {
                Type = "monster",
                Id = 123,
            }
        }
    end)

    it("fades a trainer arrow with its minimap texture", function()
        local arrow = {SetAlpha = spy.new(function() end)}
        local texture = {OLDSetVertexColor = function() end, serviceArrow = arrow}
        QuestieFrame.private.SetVertexColor(texture, 1, 1, 1, 0)
        assert.spy(arrow.SetAlpha).was.called_with(arrow, 0)
    end)

    it("filters actual offer and objective pins per surface without hiding turn-ins", function()
        local pin = QuestieFrameInstance
        local profile = Questie.db.profile
        for _, surface in ipairs({"mini","world"}) do
            profile.showAvailableQuestsHiddenOn=surface
            profile.enableObjectivesHiddenOn=surface
            for _, mini in ipairs({true,false}) do
                pin.miniMapIcon=mini
                for _, kind in ipairs({"available","monster","item","object","event","talk","interact"}) do
                    pin.data.Type=kind
                    assert.equal((surface=="mini")==mini,QuestieFrame.private.ShouldBeHidden(pin))
                end
                pin.data.Type="complete"
                assert.is_false(QuestieFrame.private.ShouldBeHidden(pin))
            end
        end
    end)

    it("uses the shared badge on quest world pins and keeps the minimap scale", function()
        local glyph, restored
        local addon = {MapStitch={Look=function(region,look) glyph=look end}}
        assert(loadfile("BetterMap/Map/QuestPinStyle.lua"))("DevsQuestTracker", addon)
        local style = addon.QuestPinStyle
        local applied
        style.ApplyQuestie = function(pin, shown) applied = shown and pin or nil end
        style.UpdateOffer = spy.new(function() end)
        assert(loadfile("Modules/FramePool/QuestieFrame.lua"))("DevsQuestTracker", addon)
        Questie.db.profile.globalScale = 1.2
        Questie.db.profile.globalMiniMapScale = 1
        local frame = {
            data = {Type = "available", IconScale = 1.2, GetIconScale = function() return 1.2 end},
            texture = {SetTexture = function(_,value) glyph=value end, SetVertexColor = function() end,
                SetTexCoord = function(_,...) restored={...} end},
            overlayTexture = {Hide = function() end, SetTexture = function() end},
            SetSize = spy.new(function() end),
            SetAlpha = function() end,
        }
        local update = QuestieLoader:ImportModule("QuestieFrame").private.UpdateTexture
        update(frame, "quest icon")
        assert.are.equal(frame, applied)
        assert.spy(frame.SetSize).was.called_with(frame, 54, 54)

        frame.data.Type = "complete"
        update(frame, "turn-in icon")
        assert.equal(style.complete, glyph)
        assert.equal("UI-QuestIcon-TurnIn-Normal", glyph.atlas)
        assert.spy(frame.SetSize).was.called_with(frame, 54, 54)

        frame.miniMapIcon = true
        update(frame, "quest icon")
        assert.equal("quest icon", glyph)
        assert.same({0,1,0,1}, restored)
        assert.are.equal(frame, applied)
        frame.data.Type = "monster"
        update(frame, "objective")
        assert.is_nil(applied)
        assert.spy(frame.SetSize).was.called_with(frame, 19.2, 19.2)
    end)

    it("keeps all five available quest colors on both maps without loot symbols", function()
        local addon={GetModule=function() return {db={questOfferTypes=false}} end}
        assert(loadfile("BetterMap/Map/QuestPinStyle.lua"))("DevsQuestTracker",addon)
        assert(loadfile("Modules/FramePool/QuestieFrame.lua"))("DevsQuestTracker",addon)
        local impl=QuestieLoader:ImportModule("QuestieFrame").private
        local old=Questie.usedIcons
        Questie.usedIcons={[6]="yellow",[7]="gray",[10]="blue",[13]="green",[15]="red"}
        local function noop() end
        local function region()
            return {SetTexture=function(t,v)t.file=v end, SetAllPoints=noop, SetSize=noop, SetPoint=noop,
                ClearAllPoints=noop, Show=function(t)t.shown=true end, SetShown=function(t,v)t.shown=v end,
                Hide=noop, SetVertexColor=function(t,r,g,b,a)t.color={r,g,b,a}end, SetAlpha=noop}
        end
        addon.MapStitch={Look=noop}
        local pin={texture=region(),overlayTexture=region(),CreateTexture=region,HookScript=noop,
            GetSize=function()return 18,18 end,SetAlpha=noop,SetSize=noop,
            data={Type="available",IconScale=1,IconColor={1,0,0}}}
        Questie.db.profile.questMinimapObjectiveColors=true
        Questie.db.profile.questObjectiveColors=true
        for id,texture in pairs(Questie.usedIcons) do
            pin.data.Icon=id
            for _,mini in ipairs({false,true}) do
                pin.miniMapIcon=mini
                impl.UpdateTexture(pin,"yellow")
                assert.equal(texture,pin.texture.file)
                assert.same({1,1,1,mini and 0 or 1},pin.texture.color)
                assert.is_true(pin.texture.shown)
            end
        end
        Questie.usedIcons=old
    end)

    it("normalizes recycled turn-ins even before a hidden frame reports a size change", function()
        local addon = {MapStitch = {Look = function() end}}
        assert(loadfile("BetterMap/Map/QuestPinStyle.lua"))("DevsQuestTracker", addon)
        assert(loadfile("Modules/FramePool/QuestieFrame.lua"))("DevsQuestTracker", addon)
        local impl = QuestieLoader:ImportModule("QuestieFrame").private
        local function noop() end
        local function region()
            return {SetAllPoints=noop, SetPoint=noop, ClearAllPoints=noop, SetShown=noop, SetTexture=noop,
                SetVertexColor=noop, SetAlpha=noop, Hide=noop, SetTexCoord=noop,
                SetSize=function(self,w,h) self.w,self.h=w,h end}
        end
        local profile = Questie.db.profile
        profile.globalMiniMapScale, profile.availableScale = .8, 1.37
        profile.miniMarkerSizes = {all=1, ["quest:8"]=1}
        local pin = {texture=region(), overlayTexture=region(), CreateTexture=region,
            SetAlpha=noop, SetSize=region().SetSize, GetSize=function(self) return self.w,self.h end,
            GetScale=function(self) return self.scale end, SetScale=function(self,s) self.scale=s end,
            HookScript=function(self,key,callback) self[key]=callback end, GlowUpdate=noop,
            data={Type="complete", Icon=8, GetIconScale=function() return profile.availableScale end}}
        for i = 1, 100 do
            pin.miniMapIcon, pin.scale, pin.w, pin.h = true, 1.6, 27, 27
            impl.UpdateTexture(pin,"turn-in")
            local size = 16 * profile.availableScale * profile.globalMiniMapScale
            assert.near(size, pin.w * pin.scale, .0001)
            assert.near(size * 20/27, pin.texture.h, .0001)
            pin.fixedMapBadgeSize, pin.mapBadgeSize, pin.scale = 27, 27, 1.5
            profile.miniMarkerSizes["quest:8"] = 1.5
            QuestieMap.utils.RescaleIcon(pin, 3)
            assert.near(size * 1.5, pin.w * pin.scale, .0001)
            assert.near(size * 1.5 * 20/27, pin.texture.w, .0001)
            profile.miniMarkerSizes["quest:8"] = 1
        end
    end)

    it("fades a minimap badge with its glyph and clears it on reuse", function()
        local addon = {MapStitch = {Look = function(region, look) region.look = look end}}
        assert(loadfile("BetterMap/Map/QuestPinStyle.lua"))("DevsQuestTracker", addon)
        assert(loadfile("Modules/FramePool/QuestieFrame.lua"))("DevsQuestTracker", addon)
        local impl = QuestieLoader:ImportModule("QuestieFrame").private
        local function noop() end
        local function region()
            return {SetAllPoints=noop, SetSize=noop, SetPoint=noop, ClearAllPoints=noop,
                SetTexture=noop, Show=noop, Hide=noop, OLDSetVertexColor=noop, SetVertexColor=impl.SetVertexColor,
                SetAlpha=function(t,a) t.alpha=a end, SetShown=function(t,v) t.shown=v end}
        end
        local pin = {texture=region(), overlayTexture=region(), CreateTexture=region,
            SetSize=noop, SetAlpha=noop, GetSize=function() return 18,18 end, HookScript=noop,
            miniMapIcon=true, data={Type="complete", IconScale=1}}
        impl.UpdateTexture(pin,"turn-in")
        assert.is_true(pin.questBadge.shown)
        assert.equal(addon.QuestPinStyle.badge,pin.questBadge.look)
        assert.equal(0,pin.questBadge.alpha)
        pin.texture:SetVertexColor(1,1,1,0.45)
        assert.equal(0.45,pin.questBadge.alpha)
        pin.data.Type="monster"
        impl.UpdateTexture(pin,"objective")
        assert.is_false(pin.questBadge.shown)
        assert.is_nil(pin.texture.minimapBadge)
        assert.equal(1,pin.questBadge.alpha)
        pin.data.Type, pin.data.StarterType = "available", "Object"
        impl.UpdateTexture(pin,"offer")
        pin.texture:SetVertexColor(1,1,1,0.25)
        assert.equal(0.25,pin.overlayTexture.alpha)
        pin.data.StarterType = nil
        impl.UpdateTexture(pin,"objective")
        assert.equal(1,pin.overlayTexture.alpha)
        assert.is_nil(pin.texture.minimapOverlay)
    end)

    it("passes the clicked quest name and ID to the hide confirmation", function()
        local Popup = QuestieLoader:ImportModule("QuestiePopup")
        Popup.Show = spy.new(function() end)
        local QuestieLib = QuestieLoader:ImportModule("QuestieLib")
        QuestieLib.GetColoredQuestName = function(_, id)
            return "Quest " .. id
        end
        _G.WorldMapFrame = {IsShown = function() return false end}
        _G.ChatEdit_GetActiveWindow = function() return nil end
        _G.IsShiftKeyDown = function() return true end
        _G.IsControlKeyDown = function() return false end
        QuestieFrameInstance.UiMapID = 1
        QuestieFrameInstance.data.Type = "available"

        QuestieFrame.private.OnClick(QuestieFrameInstance, "LeftButton")

        assert.spy(Popup.Show).was.called_with("QUESTIE_CONFIRMHIDE",
            "Are you sure you want to hide the quest 'Quest 123'?\nIf this quest isn't actually available, please report it to us!", nil, 123)
    end)

    it("should not change the world map on right click", function()
        local originalWorldMapFrame, originalIsModifierKeyDown, originalIsControlKeyDown = _G.WorldMapFrame, _G.IsModifierKeyDown, _G.IsControlKeyDown
        _G.WorldMapFrame = {
            IsShown = function() return true end,
            GetMapID = function() return 2 end,
            SetMapID = spy.new(function() end),
        }
        _G.IsModifierKeyDown = function() return false end
        _G.IsControlKeyDown = function() return false end
        QuestieFrameInstance.UiMapID = 1

        QuestieFrame.private.OnClick(QuestieFrameInstance, "RightButton")

        assert.spy(WorldMapFrame.SetMapID).was_not.called()
        _G.WorldMapFrame, _G.IsModifierKeyDown, _G.IsControlKeyDown = originalWorldMapFrame, originalIsModifierKeyDown, originalIsControlKeyDown
    end)

    it("should let the client switch the world map to the icon's zone on left click", function()
        local originalWorldMapFrame, originalIsModifierKeyDown, originalIsControlKeyDown = _G.WorldMapFrame, _G.IsModifierKeyDown, _G.IsControlKeyDown
        local QuestieCompat = QuestieLoader:ImportModule("QuestieCompat")
        local originalOpenWorldMap = QuestieCompat.OpenWorldMap
        QuestieCompat.OpenWorldMap = spy.new(function() end)
        _G.WorldMapFrame = {
            IsShown = function() return true end,
            GetMapID = function() return 2 end,
            SetMapID = spy.new(function() end),
        }
        _G.IsModifierKeyDown = function() return false end
        _G.IsControlKeyDown = function() return false end
        QuestieFrameInstance.UiMapID = 1

        QuestieFrame.private.OnClick(QuestieFrameInstance, "LeftButton")

        assert.spy(QuestieCompat.OpenWorldMap).was.called_with(1)
        assert.spy(WorldMapFrame.SetMapID).was_not.called()
        QuestieCompat.OpenWorldMap = originalOpenWorldMap
        _G.WorldMapFrame, _G.IsModifierKeyDown, _G.IsControlKeyDown = originalWorldMapFrame, originalIsModifierKeyDown, originalIsControlKeyDown
    end)

    it("sends plain world map clicks to the shared handler even when the zone is already open", function()
        local focusedTypes = {}
        local function focus(pin) focusedTypes[#focusedTypes + 1] = pin.data.Type end
        local world = {IsShown = function() return true end, GetMapID = function() return 1 end}
        local run = setfenv(assert(loadfile("Modules/FramePool/QuestieFrame.lua")), setmetatable({
            WorldMapFrame = world,
            IsModifierKeyDown = function() return false end,
            IsControlKeyDown = function() return false end,
            IsShiftKeyDown = function() return false end,
            ChatEdit_GetActiveWindow = function() end,
        }, {__index = _G}))
        local destination
        run("DevsQuestTracker", {MapIcons = {ActivateQuestie = focus, UsesPolestar = function() return true end,
            ActivateMinimapQuest = function(...) destination = {...} end}})
        local click = QuestieLoader:ImportModule("QuestieFrame").private.OnClick
        local pin = {UiMapID = 1, x = 30, y = 55, data = {Id = 123, Type = "monster", QuestData = {}}}

        click(pin, "LeftButton")
        pin.data.Type = "complete"
        click(pin, "LeftButton")
        pin.data.Type = "available"
        click(pin, "LeftButton")
        pin.data.Type = "complete"
        click(pin, "RightButton")
        pin.miniMapIcon = true
        click(pin, "LeftButton")

        assert.are.same({"monster", "complete", "available"}, focusedTypes)
        pin.miniMapIcon = false
        local env = getfenv(click)
        env.IsModifierKeyDown = function() return true end
        env.IsShiftKeyDown = env.IsModifierKeyDown
        destination = nil
        click(pin, "LeftButton")
        assert.same({123, 1, .30, .55, false}, destination)
    end)

    it("passes the current minimap quest and exact spawn to the minimap handler", function()
        local hits, ctrl = {}, false
        local run = setfenv(assert(loadfile("Modules/FramePool/QuestieFrame.lua")), setmetatable({
            WorldMapFrame = false, IsControlKeyDown = function() return ctrl end,
            IsAltKeyDown = function() return false end, IsShiftKeyDown = function() return true end,
            ChatEdit_GetActiveWindow = function() end,
        }, {__index = _G}))
        run("DevsQuestTracker", {MapIcons = {ActivateMinimapQuest = function(...) hits[#hits+1] = {...} end}})
        local click = QuestieLoader:ImportModule("QuestieFrame").private.OnClick
        local pin = {miniMapIcon=true, UiMapID=12, x=30, y=55, data={Id=123, Type="monster", QuestData={}}}
        click(pin, "LeftButton")
        pin.data = {Id=321, Type="complete", QuestData={}}
        pin.x = 48
        ctrl = true
        click(pin, "LeftButton")
        ctrl = false
        pin.data.Type = "available"
        click(pin, "LeftButton")
        click(pin, "RightButton")
        assert.same({{123,12,.3,.55,false},{321,12,.48,.55,false},{321,12,.48,.55,true}}, hits)
    end)

    describe("EnsureRightClickPassThrough", function()
        local match = require("luassert.match")
        local stub = require("luassert.stub")
        local originalInCombatLockdown, queueMock, queued

        before_each(function()
            originalInCombatLockdown = _G.InCombatLockdown
            local passThroughButtons = {}
            QuestieFrameInstance.SetPassThroughButtons = spy.new(function(_, ...)
                passThroughButtons = {}
                for _, button in ipairs({...}) do
                    passThroughButtons[button] = true
                end
            end)
            QuestieFrameInstance.ShouldButtonPassThrough = function(_, button)
                return passThroughButtons[button] == true
            end
            queued = {}
            queueMock = stub(QuestieLoader:ImportModule("QuestieCombatQueue"), "Queue", function(_, func, ...)
                queued[#queued + 1] = {func = func, args = {...}}
                return true
            end)
        end)

        after_each(function()
            _G.InCombatLockdown = originalInCombatLockdown
            queueMock:revert()
        end)

        local function runQueued()
            local entries = queued
            queued = {}
            for _, entry in ipairs(entries) do
                entry.func(unpack(entry.args))
            end
        end

        it("should pass right clicks through out of combat only once", function()
            _G.InCombatLockdown = function() return false end

            QuestieFrame.EnsureRightClickPassThrough(QuestieFrameInstance)
            QuestieFrame.EnsureRightClickPassThrough(QuestieFrameInstance)

            assert.spy(QuestieFrameInstance.SetPassThroughButtons).was.called(1)
            assert.spy(QuestieFrameInstance.SetPassThroughButtons).was.called_with(match.is_ref(QuestieFrameInstance), "RightButton")
            assert.are.equal(0, #queued)
        end)

        it("should defer passing right clicks through while in combat and queue a retry once", function()
            _G.InCombatLockdown = function() return true end

            QuestieFrame.EnsureRightClickPassThrough(QuestieFrameInstance)
            QuestieFrame.EnsureRightClickPassThrough(QuestieFrameInstance)

            assert.spy(QuestieFrameInstance.SetPassThroughButtons).was_not.called()
            assert.are.equal(1, #queued)
        end)

        it("should pass right clicks through when the queued retry runs after combat", function()
            _G.InCombatLockdown = function() return true end
            QuestieFrame.EnsureRightClickPassThrough(QuestieFrameInstance)
            _G.InCombatLockdown = function() return false end

            runQueued()

            assert.spy(QuestieFrameInstance.SetPassThroughButtons).was.called_with(match.is_ref(QuestieFrameInstance), "RightButton")
        end)

        it("should queue again when combat starts before the retry runs", function()
            _G.InCombatLockdown = function() return true end
            QuestieFrame.EnsureRightClickPassThrough(QuestieFrameInstance)

            runQueued()

            assert.spy(QuestieFrameInstance.SetPassThroughButtons).was_not.called()
            assert.are.equal(1, #queued)
        end)

        it("should queue a retry on a later call when the queue was not started yet", function()
            _G.InCombatLockdown = function() return true end
            local QuestieCombatQueue = QuestieLoader:ImportModule("QuestieCombatQueue")
            queueMock:revert()
            queueMock = stub(QuestieCombatQueue, "Queue", function() return false end)
            QuestieFrame.EnsureRightClickPassThrough(QuestieFrameInstance)
            queueMock:revert()
            queueMock = stub(QuestieCombatQueue, "Queue", function() return true end)

            QuestieFrame.EnsureRightClickPassThrough(QuestieFrameInstance)

            assert.stub(queueMock).was.called(1)
        end)
    end)

    describe("ResetHoverHighlights", function()
        it("should end the highlight of the NPC's waypoint paths", function()
            QuestieFrame.ResetHoverHighlights(QuestieFrameInstance)

            assert.spy(QuestieWaypoints.SetHighlighted).was.called_with(QuestieFrameInstance.data, false)
        end)

        it("should restore touched pins in reverse order and clear them", function()
            local restored = {}
            local function CreateTouchedPin(name, color)
                return {
                    icon = {texture = {SetVertexColor = function() table.insert(restored, name) end}},
                    color = color,
                }
            end
            QuestieFrameInstance.data.touchedPins = {CreateTouchedPin("first", {1, 1, 1, 1}), CreateTouchedPin("second", {1, 1, 1, 1})}

            QuestieFrame.ResetHoverHighlights(QuestieFrameInstance)

            assert.are_same({"second", "first"}, restored)
            assert.is_nil(QuestieFrameInstance.data.touchedPins)
        end)

        it("should leave pins alone that were recycled for another occupant, and restore the others", function()
            local restored = {}
            local function CreateTouchedPin(name, occupant, currentOccupant)
                return {
                    icon = {data = currentOccupant, texture = {SetVertexColor = function() table.insert(restored, name) end}},
                    data = occupant,
                    color = {1, 1, 1, 1},
                }
            end
            local sameOccupant, otherOccupant = {}, {}
            QuestieFrameInstance.data.touchedPins = {
                CreateTouchedPin("recycled", sameOccupant, otherOccupant),
                CreateTouchedPin("unloaded", sameOccupant, nil),
                CreateTouchedPin("kept", sameOccupant, sameOccupant),
            }

            QuestieFrame.ResetHoverHighlights(QuestieFrameInstance)

            assert.are_same({"kept"}, restored)
            assert.is_nil(QuestieFrameInstance.data.touchedPins)
        end)

        it("should do nothing without highlights", function()
            QuestieFrame.ResetHoverHighlights(QuestieFrameInstance)

            assert.is_nil(QuestieFrameInstance.data.touchedPins)
        end)
    end)

    describe("waypoint paths", function()
        before_each(function()
            QuestieWaypoints.OwnerChanged = spy.new(function() end)
        end)

        it("should refresh the icon's paths and starter grouping when it is fake hidden or shown", function()
            local HBDPins = QuestieLoader:ImportModule("HBDPins")
            HBDPins.QueueStarterRefresh = spy.new(function() end)
            local shown = true
            QuestieFrameInstance.IsShown = function() return shown end
            QuestieFrameInstance.Hide = function() shown = false end
            QuestieFrameInstance.Show = function() shown = true end

            QuestieFrame.private.FakeHide(QuestieFrameInstance)
            assert.spy(QuestieWaypoints.OwnerChanged).was.called_with(QuestieFrameInstance)
            assert.spy(HBDPins.QueueStarterRefresh).was.called_with(QuestieFrameInstance)
            assert.is_true(QuestieFrameInstance.hidden)

            QuestieFrame.private.FakeShow(QuestieFrameInstance)
            assert.spy(QuestieWaypoints.OwnerChanged).was.called(2)
            assert.spy(HBDPins.QueueStarterRefresh).was.called(2)
            assert.is_false(QuestieFrameInstance.hidden)
        end)

        it("should release the icon's paths and minimap twin when it unloads", function()
            local HBDPins = QuestieLoader:ImportModule("HBDPins")
            HBDPins.RemoveMinimapIcon = function() end
            HBDPins.RemoveWorldMapIcon = function() end
            dofile("Modules/FramePool/QuestieFrame.lua")
            QuestieLoader:ImportModule("QuestieDBMIntegration").UnregisterHudQuestIcon = function() end
            QuestieMap.questIdFrames = {}
            QuestieWaypoints.RemoveOwner = spy.new(function() end)
            local function Region() return {Hide = function() end, SetVertexColor = function() end} end
            local icon = {_loaded = true, data = {Id = 123}, minimapTwin = {}, texture = Region(), glowTexture = Region(),
                overlayTexture = Region(), SetScript = function() end, GetName = function() return "QuestieFrame1" end,
                Hide = function() end}

            icon.ReleaseServiceFloor = spy.new(function() end)
            icon.insetInventoryArt = true
            icon.texture.SetTexCoord = spy.new(function() end)
            QuestieFrame.private.Unload(icon)
            assert.spy(icon.texture.SetTexCoord).was.called_with(icon.texture,0,1,0,1)
            assert.is_nil(icon.insetInventoryArt)
            assert.spy(icon.ReleaseServiceFloor).was.called(1)

            -- Spies copy their arguments, and Unload clears the icon afterwards; compare the reference.
            assert.spy(QuestieWaypoints.RemoveOwner).was.called(1)
            assert.are.equal(icon, QuestieWaypoints.RemoveOwner.calls[1].refs[1])
            assert.is_nil(icon.minimapTwin)
        end)

        it("should forget that a flash hid the icon when it unloads", function()
            local HBDPins = QuestieLoader:ImportModule("HBDPins")
            HBDPins.RemoveMinimapIcon = function() end
            HBDPins.RemoveWorldMapIcon = function() end
            dofile("Modules/FramePool/QuestieFrame.lua")
            QuestieLoader:ImportModule("QuestieDBMIntegration").UnregisterHudQuestIcon = function() end
            QuestieMap.questIdFrames = {}
            QuestieWaypoints.RemoveOwner = function() end
            local function Region() return {Hide = function() end, SetVertexColor = function() end} end
            local icon = {_loaded = true, _hidden_by_flash = true, data = {Id = 123}, texture = Region(), glowTexture = Region(),
                overlayTexture = Region(), SetScript = function() end, GetName = function() return "QuestieFrame1" end,
                Hide = function() end}

            QuestieFrame.private.Unload(icon)

            assert.is_nil(icon._hidden_by_flash)
        end)

        it("should release the icon's paths when it unloads while still waiting in the draw queue", function()
            QuestieWaypoints.RemoveOwner = spy.new(function() end)
            local icon = {data = {Id = 123}}

            QuestieFrame.private.Unload(icon)

            assert.spy(QuestieWaypoints.RemoveOwner).was.called(1)
            assert.are.equal(icon, QuestieWaypoints.RemoveOwner.calls[1].refs[1])
            assert.is_true(icon._needsUnload)
        end)

        it("should redraw the icon's paths when it fades", function()
            local function Texture()
                return {GetVertexColor = function() return 1, 1, 1, 1 end, SetVertexColor = function() end}
            end
            QuestieFrameInstance.texture, QuestieFrameInstance.glowTexture = Texture(), Texture()

            QuestieFrame.private.FadeOut(QuestieFrameInstance)
            QuestieFrame.private.FadeIn(QuestieFrameInstance)

            assert.spy(QuestieWaypoints.OwnerChanged).was.called(2)
        end)
    end)

    describe("ShouldBeHidden", function()
        it("should return true when all icons are disabled", function()
            Questie.db.profile.enabled = false

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_true(result)
        end)

        it("should return true when frame is map icon and map icons are disabled", function()
            Questie.db.profile.enableMapIcons = false
            QuestieFrameInstance.miniMapIcon = false

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_true(result)
        end)

        it("should return true when frame is minimap icon and minimap icons are disabled", function()
            Questie.db.profile.enableMiniMapIcons = false
            QuestieFrameInstance.miniMapIcon = true

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_true(result)
        end)

        it("should return true when icon type is complete and turn in icons are disabled", function()
            Questie.db.profile.enableTurnins = false
            QuestieFrameInstance.data.Type = "complete"

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_true(result)
        end)

        it("filters minimap turn-ins independently of world turn-ins", function()
            local pin = QuestieFrameInstance
            pin.miniMapIcon = true
            pin.data.Type = "complete"
            Questie.db.profile.enableTurnins = false
            assert.is_false(QuestieFrame.private.ShouldBeHidden(pin))
            Questie.db.profile.enableMinimapTurnins = false
            assert.is_true(QuestieFrame.private.ShouldBeHidden(pin))
            Questie.db.profile.enableTurnins = true
            pin.miniMapIcon = false
            assert.is_false(QuestieFrame.private.ShouldBeHidden(pin))
        end)

        it("should return true when icon type is monster and objective icons are disabled", function()
            Questie.db.profile.enableObjectives = false
            QuestieFrameInstance.data.Type = "monster"

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_true(result)
        end)

        it("should return true when icon type is object and objective icons are disabled", function()
            Questie.db.profile.enableObjectives = false
            QuestieFrameInstance.data.Type = "object"

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_true(result)
        end)

        it("should return true when icon type is event and objective icons are disabled", function()
            Questie.db.profile.enableObjectives = false
            QuestieFrameInstance.data.Type = "event"

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_true(result)
        end)

        it("should return true when icon type is item and objective icons are disabled", function()
            Questie.db.profile.enableObjectives = false
            QuestieFrameInstance.data.Type = "item"

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_true(result)
        end)

        it("keeps the same quest icon type independent between the two maps", function()
            QuestieFrameInstance.data.Icon = 6
            Questie.db.profile.questMapVisibility = {[6] = false}

            assert.is_true(QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance))
            QuestieFrameInstance.miniMapIcon = true
            assert.is_false(QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance))

            Questie.db.profile.questMinimapVisibility = {[6] = false}
            assert.is_true(QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance))
        end)

        it("should return true when frame coords are unexplored and unexplored icons should be hidden", function()
            QuestieMap.utils.IsExplored = spy.new(function() return false end)
            Questie.db.profile.hideUnexploredMapIcons = true
            QuestieFrameInstance.UiMapID = 1
            QuestieFrameInstance.x = 50
            QuestieFrameInstance.y = 60

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_true(result)
            assert.spy(QuestieMap.utils.IsExplored).was.called_with(1, 50, 60)
        end)

        it("should return false when frame coords are explored and unexplored icons should be hidden", function()
            QuestieMap.utils.IsExplored = spy.new(function() return true end)
            Questie.db.profile.hideUnexploredMapIcons = true
            QuestieFrameInstance.UiMapID = 1
            QuestieFrameInstance.x = 50
            QuestieFrameInstance.y = 60

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_false(result)
            assert.spy(QuestieMap.utils.IsExplored).was.called_with(1, 50, 60)
        end)

        it("should return true when quest notes should not be shown and untracked icons should be hidden", function()
            QuestieQuest.ShouldShowQuestNotes = spy.new(function() return false end)
            Questie.db.profile.hideUntrackedQuestsMapIcons = true
            QuestieFrameInstance.data.Id = 123

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_true(result)
            assert.spy(QuestieQuest.ShouldShowQuestNotes).was.called_with(QuestieQuest, 123)
        end)

        it("should return false when quest notes should be shown and untracked icons should be hidden", function()
            QuestieQuest.ShouldShowQuestNotes = spy.new(function() return true end)
            Questie.db.profile.hideUntrackedQuestsMapIcons = true
            QuestieFrameInstance.data.Id = 123

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_false(result)
            assert.spy(QuestieQuest.ShouldShowQuestNotes).was.called_with(QuestieQuest, 123)
        end)

        it("should return false for available icons when untracked icons should be hidden", function()
            QuestieQuest.ShouldShowQuestNotes = spy.new(function() return false end)
            Questie.db.profile.hideUntrackedQuestsMapIcons = true
            QuestieFrameInstance.data.Type = "available"

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_false(result)
            assert.spy(QuestieQuest.ShouldShowQuestNotes).was.not_called()
        end)

        it("should return true when ObjectiveData is set and icons should be hidden", function()
            QuestieFrameInstance.data.ObjectiveData = {HideIcons = true}

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_true(result)
        end)

        it("should return true when QuestData is set and icons should be hidden for icons that are not complete", function()
            QuestieFrameInstance.data.Type = "monster"
            QuestieFrameInstance.data.QuestData = {HideIcons = true}

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_true(result)
        end)

        it("should return false when QuestData is set and icons should be hidden for complete icons", function()
            QuestieFrameInstance.data.Type = "complete"
            QuestieFrameInstance.data.QuestData = {HideIcons = true}

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_false(result)
        end)

        it("should return true for available repeatable icons when all available quests are hidden", function()
            QuestieDB.IsRepeatable = function() return true end
            Questie.db.profile.showAvailableQuests = false
            QuestieFrameInstance.data.Type = "available"

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_true(result)
        end)

        it("should return true for available icons when available icons should be hidden", function()
            Questie.db.profile.enableAvailable = false
            QuestieFrameInstance.data.Type = "available"

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_true(result)
        end)

        it("should return false for available icons when available icons should be hidden but quest is repeatable", function()
            QuestieDB.IsRepeatable = function() return true end
            Questie.db.profile.enableAvailable = false
            QuestieFrameInstance.data.Type = "available"

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_false(result)
        end)

        it("should return true for available icons when repeatable icons should be hidden", function()
            QuestieDB.IsRepeatable = function() return true end
            Questie.db.profile.showRepeatableQuests = false
            QuestieFrameInstance.data.Type = "available"

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_true(result)
        end)

        it("should return false for available icons when repeatable icons should be hidden but quest is normal", function()
            Questie.db.profile.showRepeatableQuests = false
            QuestieFrameInstance.data.Type = "available"

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_false(result)
        end)

        it("should return true for available icons when event icons should be hidden", function()
            QuestieDB.IsActiveEventQuest = function() return true end
            Questie.db.profile.showEventQuests = false
            QuestieFrameInstance.data.Type = "available"

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_true(result)
        end)

        it("should return false for available icons when event icons should be hidden but quest is normal", function()
            Questie.db.profile.showEventQuests = false
            QuestieFrameInstance.data.Type = "available"

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_false(result)
        end)

        it("should return true for available icons when dungeon icons should be hidden", function()
            QuestieDB.IsDungeonQuest = function() return true end
            Questie.db.profile.showDungeonQuests = false
            QuestieFrameInstance.data.Type = "available"

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_true(result)
        end)

        it("should return false for available icons when dungeon icons should be hidden but quest is normal", function()
            Questie.db.profile.showDungeonQuests = false
            QuestieFrameInstance.data.Type = "available"

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_false(result)
        end)

        it("should return true for available icons when raid icons should be hidden", function()
            QuestieDB.IsRaidQuest = function() return true end
            Questie.db.profile.showRaidQuests = false
            QuestieFrameInstance.data.Type = "available"

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_true(result)
        end)

        it("should return false for available icons when raid icons should be hidden but quest is normal", function()
            Questie.db.profile.showRaidQuests = false
            QuestieFrameInstance.data.Type = "available"

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_false(result)
        end)

        it("should return true for available icons when PvP icons should be hidden", function()
            QuestieDB.IsPvPQuest = function() return true end
            Questie.db.profile.showPvPQuests = false
            QuestieFrameInstance.data.Type = "available"

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_true(result)
        end)

        it("should return false for available icons when PvP icons should be hidden but quest is normal", function()
            Questie.db.profile.showPvPQuests = false
            QuestieFrameInstance.data.Type = "available"

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_false(result)
        end)

        it("should return true for available icons when item drop icons should be hidden", function()
            Questie.db.profile.enableAvailableItems = false
            QuestieFrameInstance.data.Type = "available"
            QuestieFrameInstance.data.StarterType = "itemFromMonster"

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_true(result)
        end)

        it("should return false for available icons when item drop icons should be hidden but quest is not started by a drop", function()
            Questie.db.profile.enableAvailableItems = false
            QuestieFrameInstance.data.Type = "available"

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_false(result)
        end)

        it("should return true for available icons when quest is rune quest and should be hidden", function()
            Questie.IsSoD = true
            QuestieDB.IsRuneAndShouldBeHidden = function() return true end
            QuestieFrameInstance.data.Type = "available"

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_true(result)
        end)

        it("should return false for available icons when not SoD", function()
            Questie.IsSoD = false
            QuestieFrameInstance.data.Type = "available"

            local result = QuestieFrame.private.ShouldBeHidden(QuestieFrameInstance)

            assert.is_false(result)
        end)
    end)
end)
