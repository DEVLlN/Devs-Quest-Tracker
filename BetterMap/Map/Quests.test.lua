describe("Better Map quest pin visibility", function()
    local miniIcons, art, pinStyle, world, mod, profile, sets, frames, questieQuests, pins, stitched, questMap, zoneQuests, tracked

    local function newPin(shown, id)
        return {
            shown = shown,
            questID = id,
            IsShown = function(self) return self.shown end,
            IsVisible = function(self) return self.shown end,
            Show = function(self) self.shown = true end,
            Hide = function(self) self.shown = false end,
        }
    end

    local function nextFrame()
        for _, frame in ipairs(frames) do
            local run = frame.OnUpdate
            if run and frame.shown then run(frame) end
        end
    end

    before_each(function()
        art = {}
        profile = {enabled = true, enableMapIcons = true, enableMiniMapIcons = true}
        frames, sets, stitched, zoneQuests, tracked = {}, {}, true, {}, nil
        pins = {
            QuestPinTemplate = {newPin(true, 1), newPin(true, 2)},
            QuestOfferPinTemplate = {newPin(true, 3), newPin(false, 4)},
            QuestHubPinTemplate = {newPin(true)},
            QuestBlobPinTemplate = {newPin(true)},
            FlightPointPinTemplate = {newPin(true), newPin(true)},
            AreaPOIPinTemplate = {newPin(true)},
            CorpsePinTemplate = {newPin(true)},
            BattlefieldFlagPinTemplate = {newPin(true)},
        }
        world = {
            IsShown = function() return true end,
            GetMapID = function() return 1 end,
            OnMapChanged = function() end,
            HookScript = function(self, key, fn) self[key] = fn end,
            AcquirePin = function(_, template, pin) table.insert(pins[template], pin) end,
            EnumeratePinsByTemplate = function(_, template)
                local index = 0
                return function()
                    index = index + 1
                    return (pins[template] or {})[index]
                end
            end,
        }
        mod = {
            defaults = {},
            db = {allQuests = true},
            IsStitched = function() return stitched end,
            QuestieModule = function() end,
            ToWorld = function(_, x, y) return x, y end,
        }
        local stitch = {
            QUEST_PIN_LEVELS = 20,
            IsBuilt = function() return true end,
            Rect = function() return true end,
            GetPinSet = function(key) return sets[key] end,
            PinSet = function(key)
                sets[key] = {pins = {}, frame = {GetFrameLevel = function() return 1 end}}
                return sets[key]
            end,
            SetPinSetOn = function(set, on) set.on = not not on end,
            Look = function(region, look) region.look = look end,
            MovePin = function() end,
            AddPin = function(set, u, v, look, data)
                local pin = newPin(true)
                pin.u, pin.v, pin.data = u, v, data
                pin.SetScale = function(self, scale) self.scale = scale end
                pin.SetShown = function(self, shown) self.shown = shown end
                pin.SetScript = function() end
                pin.GetFrameLevel = function(self) return self.level or 1 end
                pin.SetFrameLevel = function(self, level) self.level = level end
                pin.Icon = {SetVertexColor = function() end}
                pin.look = look
                pin.Icon.SetPoint, pin.Icon.ClearAllPoints = function()end, function()end
                pin.Highlight = {SetPoint=function()end, ClearAllPoints=function()end}
                pin.CreateTexture = function() return {SetPoint = function() end, Show = function() end} end
                table.insert(set.pins, pin)
                return pin
            end,
        }
        questieQuests = {ToggleNotes = function() end}
        questMap = {
            RescaleIcons = function() end,
            utils = {GetQuestBadgeScale = function(questScale)
                return (profile.globalScale or 1) * (questScale or 1)
            end},
        }
        local modules = {
            HBD = {},
            QuestieMenu = {}, QuestFocusButton = {}, HandleSetHyperlink = {}, QuestieTracker = {}, TrackerUtils = {},
            QuestieQuest = questieQuests,
            QuestieMap = questMap,
            QuestieDB = {
                GetQuest = function() end,
                IsPvPQuest = function() return false end,
                IsRepeatable = function() return false end,
            },
            QuestieLib = {},
            QuestieEvent = {IsEventQuest = function() return false end},
        }
        local env = setmetatable({
            Questie = {usedIcons=art, db = {profile = profile}, ICON_TYPE_AVAILABLE = 6, ICON_TYPE_COMPLETE = 8},
            QuestieLoader = {ImportModule = function(_, key) return assert(modules[key], key) end},
            CreateFrame = function()
                local frame = newPin(true)
                frame.SetScript = function(self, name, run) self[name] = run end
                frame.RegisterEvent = function() end
                frames[#frames + 1] = frame
                return frame
            end,
            hooksecurefunc = function(owner, key, callback)
                local original = owner[key]
                owner[key] = function(...)
                    original(...)
                    callback(...)
                end
            end,
            C_SuperTrack = {GetSuperTrackedQuestID = function() return tracked end},
            C_Texture = {GetAtlasInfo = function() return true end},
            C_QuestLog = {
                GetQuestsOnMap = function() return zoneQuests end,
                IsComplete = function(id) return id == 2 end,
            },
            C_QuestLine = {GetAvailableQuestLines = function() return {} end},
            C_Map = {GetMapChildrenInfo = function() return {{mapID = 1}} end},
            Enum = {UIMapType = {Zone = 3}},
            wipe = function(t) for key in pairs(t) do t[key] = nil end end,
            geterrorhandler = function() return error end,
        }, {__index = _G})
        local run = setfenv(assert(loadfile("BetterMap/Map/Quests.lua")), env)
        local ns = {GetModule = function() return mod end, MapStitch = stitch, QuestPinStyle = {
            offerSymbols = {},
            complete = {size = 20}, badge = {size = 27}, focused = {size = 27, atlas = "test"}, Size = function() end,
        }}
        setfenv(assert(loadfile("BetterMap/Map/MapIcons.lua")), env)("TestQuestPins", ns)
        miniIcons = ns.MapIcons
        pinStyle = ns.QuestPinStyle
        run("TestQuestPins", ns)
        mod:SetupQuests(world)
    end)

    it("recolors retained fallback offers and their highlights after a category change", function()
        local env=getfenv(mod.RefreshQuestIconVisibility)
        local db=env.QuestieLoader:ImportModule("QuestieDB")
        local lib=env.QuestieLoader:ImportModule("QuestieLib")
        local category=10
        db.GetQuest=function()return {} end
        lib.GetQuestIcon=function()return category end
        pinStyle.OfferTexture=function(id)return art[id]end
        pinStyle.available={size=14}
        art[10],art[13]="blue","green"
        env.C_QuestLine.GetAvailableQuestLines=function()return {{questID=3,x=.2,y=.3}} end
        mod:RefreshQuests()
        nextFrame()
        local pin=sets.questoffers.pins[1]
        assert.equal("blue",pin.look.texture)
        category=13
        mod:RefreshQuests()
        nextFrame()
        assert.equal(pin,sets.questoffers.pins[1])
        assert.equal("green",pin.Icon.look.texture)
        assert.equal("green",pin.Highlight.look.texture)
    end)

    it("tracks local active badges with the world map closed and releases them on completion", function()
        local env=getfenv(mod.RefreshActiveMinimap)
        local zone, current, adds, removes=1,nil,0,0
        world.IsShown=function() return false end
        env.C_Map.GetBestMapForUnit=function() return zone end
        pinStyle.active={size=20}
        env.CreateFrame=function()
            local pin=newPin(false)
            local function noop()end
            pin.SetScript=function(self, key, callback) self[key]=callback end
            pin.RegisterForClicks=function(self, key) self.click=key end
            pin.EnableMouse=noop
            pin.SetSize=function(self,x) self.size=x end
            pin.CreateTexture=function()return {SetPoint=noop,SetAllPoints=noop,SetSize=noop}end
            return pin
        end
        local provider={}
        function provider:AddMinimapIconMap(_,pin,id,x,y)
            assert.equal(zone,id)
            assert.equal(1,pin.questID)
            current=pin
            adds=adds+1
        end
        function provider:RemoveMinimapIcon(_,pin)
            assert.equal(current,pin)
            current=nil
            removes=removes+1
        end
        mod.QuestieModule=function() return provider end
        zoneQuests={{questID=1,x=.2,y=.2},{questID=2,x=.5,y=.5}}
        profile.enableObjectives=false
        profile.enableMapIcons=false
        profile.showActiveMinimap=true
        mod.RefreshActiveMinimap()
        assert.equal(1,adds)
        local clicks = {}
        miniIcons.ActivateMinimapQuest = function(...) clicks[#clicks+1] = {...} end
        assert.equal("LeftButtonUp", current.click)
        assert.equal(pinStyle.badge, current.badge.look)
        env.Questie.db.char = {trackerLocalSelection = 1}
        mod.RefreshQuestFocus()
        assert.equal(pinStyle.focused, current.badge.look)
        env.Questie.db.char.trackerLocalSelection = nil
        mod.RefreshQuestFocus()
        assert.equal(pinStyle.badge, current.badge.look)
        current:OnClick("LeftButton")
        current:OnClick("RightButton")
        assert.same({{1,1,.2,.2}}, clicks)
        profile.miniMarkerSizes={active=1.5}
        mod.RefreshActiveMinimap()
        assert.equal(27,current.size)
        assert.equal(1,adds)
        zone=2
        mod.RefreshActiveMinimap()
        assert.equal(2,adds)
        current:OnClick("LeftButton")
        assert.same({1,2,.2,.2}, clicks[2])
        env.C_QuestLog.IsComplete=function()return true end
        mod.RefreshActiveMinimap()
        assert.is_nil(current)
        assert.equal(1,removes)
    end)

    it("uses the original badge artwork and yields to the restored matching Questie pin", function()
        art[8] = "chosen-question-mark"
        zoneQuests = {{questID=2,x=0.5,y=0.5}}
        mod:RefreshQuests()
        nextFrame()
        local done = sets.quests.pins[1]
        assert.equal(pinStyle.complete, done.questMark.look)
        assert.is_true(done.shown)
        mod.QuestieModule = function() return {worldmapPins={}} end
        questMap.GetFramesForQuest = function() return {} end
        pinStyle.HasQuestiePin = function(_,_,kind) return kind == "complete" end
        mod.RefreshQuestIconVisibility()
        assert.is_false(done.shown)
        pinStyle.HasQuestiePin = function() return false end
        mod.RefreshQuestIconVisibility()
        assert.is_true(done.shown)
    end)

    it("hides fallback and native turn-ins through redraws without hiding active quests", function()
        zoneQuests = {{questID=1,x=0.2,y=0.2},{questID=2,x=0.5,y=0.5}}
        profile.enableTurnins=false
        profile.enableMinimapTurnins=true
        mod:RefreshQuests()
        nextFrame()
        local active, done = unpack(sets.quests.pins)
        assert.is_true(active.shown)
        assert.is_false(done.shown)
        assert.is_false(pins.QuestPinTemplate[2].shown)
        profile.enableTurnins=true
        mod.RefreshQuestIconVisibility()
        nextFrame()
        assert.is_true(done.shown)
        profile.questMapVisibility={[8]=false}
        mod.RefreshQuestIconVisibility()
        assert.is_false(done.shown)
        profile.questMapVisibility[8]=true
        profile.enableTurnins=false
        mod.RefreshQuestIconVisibility()
        nextFrame()
        assert.is_false(done.shown)
        assert.is_false(pins.QuestPinTemplate[2].shown)
        assert.is_true(active.shown)
        assert.is_true(profile.enableMinimapTurnins)
    end)

    it("resolves matching native and stitched quest categories for the hide prompt", function()
        assert.equal("active", mod.WorldIconKey({pinTemplate = "QuestPinTemplate", questID = 1}))
        assert.equal("active", mod.WorldIconKey({omIconKey = "quests", data = {id = 1, complete = false}}))
        assert.equal(8, select(2, mod.WorldIconKey({pinTemplate = "QuestPinTemplate", questID = 2})))
        assert.equal(8, select(2, mod.WorldIconKey({omIconKey = "quests", data = {id = 2, complete = true}})))
        assert.equal(6, select(2, mod.WorldIconKey({omIconKey = "questoffers", data = {id = 3}})))
        assert.equal("flight", mod.WorldIconKey({pinTemplate = "FlightPointPinTemplate"}))
        assert.is_nil((mod.WorldIconKey({pinTemplate = "QuestBlobPinTemplate"})))
    end)

    it("previews the distant quest badge without changing focus or stealing a tooltip", function()
        local env = getfenv(mod.RefreshQuestIconVisibility)
        local tip = {}
        function tip:SetOwner(pin, anchor) self.owner, self.anchor = pin, anchor end
        function tip:GetOwner() return self.owner end
        function tip:IsOwned(pin) return self.owner == pin end
        function tip:IsShown() return self.owner ~= nil end
        function tip:Hide() self.owner = nil end
        function tip:SetText(text) self.title = text end
        function tip:Show() end
        env.GameTooltip = tip
        env.C_QuestLog.GetTitleForQuestID = function() return "Distant quest" end
        env.IsMouseButtonDown = function() return false end
        env.InCombatLockdown = function() return false end
        world.ScrollContainer = {IsMouseOver = function() return true end}
        env.GetMouseFoci = function() return {world.ScrollContainer} end
        zoneQuests = {{questID=1, x=0.1, y=0.1}}
        mod:RefreshQuests()
        nextFrame()
        local pin = sets.quests.pins[1]
        pin.GetEffectiveAlpha = function() return 1 end
        pin.LockHighlight = function(self) self.lit = true end
        pin.UnlockHighlight = function(self) self.lit = false end
        local hits = 0
        mod.CursorWorld = function() return 0.9, 0.9 end
        mod.QuestAreaAt = function() hits = hits + 1 return 1, 1 end
        mod.WatchQuestAreas(true)
        world:OnUpdate(0.1)
        world:OnUpdate(0.1)
        assert.equal(1, hits)
        assert.is_true(pin.lit)
        assert.equal(1, mod.hoverAreaQuest)
        assert.equal(pin, tip.owner)
        assert.equal("ANCHOR_TOP", tip.anchor)
        assert.equal("Distant quest", tip.title)
        assert.is_nil(tracked)
        local other = {}
        tip.owner = other
        world:OnUpdate(0.1)
        assert.is_false(pin.lit)
        assert.is_nil(mod.hoverAreaQuest)
        assert.equal(other, tip.owner)
    end)

    it("resizes existing stitched badges without rereading quests", function()
        zoneQuests = {{questID = 1, x = 0.2, y = 0.2}, {questID = 2, x = 0.5, y = 0.5}}
        mod:RefreshQuests()
        nextFrame()
        local active, complete = unpack(sets.quests.pins)
        assert.are.equal(1, active.scale)
        assert.are.equal(1, complete.scale)
        profile.globalScale, profile.availableScale = 2, 0.75
        questMap:RescaleIcons()
        assert.are.equal(2, active.scale)
        assert.are.equal(1.5, complete.scale)
    end)

    it("yields only matching world shapes and restores them when Polestar stops drawing", function()
        local env = getfenv(mod.RefreshQuestFocus)
        local updates, hull = 0, {}
        mod.RefreshQuestAreas = function() updates = updates + 1 end
        local function shape(layer, pin)
            return {data = {layer = {name = layer}, pin = pin}}
        end
        local goal = {quest=7, map=1, spots={}}
        env.Polestar = {
            Engine = {GetStepIndex=function() return 1 end,
                GetGuide=function() return {steps={{goals={goal}}}} end},
            Nav = {API={Target=function() return {quest=9} end},
                layers={Regions=function() return {{hull=hull}} end}},
            Pins = {GetWorldFrames=function(kind)
                if kind == "areas" then return {shape("nav.target", {})} end
                return {shape("quests.objectives", {refs={{q=1},3}}),
                    shape("nav.goalAreas", {hull=hull}), shape("nav.hereAreas", {hull={}}),
                    shape("other", {refs={4}})}
            end},
        }
        world:OnUpdate(.3)
        assert.same({[1]=true,[3]=true,[7]=true,[9]=true}, mod.polestarWorldAreas)
        world:OnUpdate(.3)
        assert.equal(1, updates)
        env.Polestar.Pins.GetWorldFrames = function() return {} end
        world:OnUpdate(.3)
        assert.same({}, mod.polestarWorldAreas)
        assert.equal(2, updates)
    end)

    it("follows guide areas, gives manual clicks priority and clears stale shapes", function()
        local env = getfenv(mod.RefreshQuestFocus)
        local utils = env.QuestieLoader:ImportModule("TrackerUtils")
        local id
        mod.PadQuestFocus = function(q) id = q end
        env.Questie.db.char = {}
        env.GetQuestUiMapID = function(q) return q + 10 end
        zoneQuests = {{questID = 1, x = .2, y = .2}}
        mod:RefreshQuests()
        nextFrame()
        utils.polestarQuestID = 3
        utils.refreshGuideMap()
        assert.equal(3, id)
        env.Questie.db.char.trackerLocalSelection = 1
        mod.RefreshQuestFocus()
        assert.equal(1, id)
        env.Questie.db.char.trackerLocalSelection = nil
        mod.RefreshQuestFocus()
        assert.equal(3, id)
        utils.polestarQuestID = nil
        mod.RefreshQuestFocus()
        assert.is_not.equal(3, id)
    end)

    it("switches local quest areas with hidden badges and prefers the quest zone", function()
        local env = getfenv(mod.RefreshQuestFocus)
        local id, zone
        mod.PadQuestFocus = function(q, z) id, zone = q, z end
        env.Questie.db.char = {trackerLocalSelection = 1}
        env.GetQuestUiMapID = function(q) return q + 10 end
        zoneQuests = {{questID = 1, x = .2, y = .2}}
        mod:RefreshQuests()
        nextFrame()
        sets.quests.pins[1]:SetShown(false)
        mod.RefreshQuestFocus()
        assert.same({1,11}, {id,zone})
        env.Questie.db.char.trackerLocalSelection = 3
        mod.RefreshQuestFocus()
        assert.same({3,13}, {id,zone})
        env.Questie.db.char.trackerLocalSelection = 2
        mod.RefreshQuestFocus()
        assert.is_nil(id)
    end)

    it("replaces the minimap shape without super tracking and clears it on deselection", function()
        local env = getfenv(mod.RefreshQuestFocus)
        local clip, blob, radius, rotating, draws = nil, nil, 100, false, 0
        local function noop() end
        env.Minimap = {GetSize = noop}
        env.Questie.db.char = {trackerLocalSelection = 1}
        local hbd = env.QuestieLoader:ImportModule("HBD")
        hbd.GetZoneSize = function() return 1000, 800 end
        hbd.GetPlayerZonePosition = function() return .5, .25, 12 end
        env.QuestieLoader.ImportModule = function() error("unexpected runtime import") end
        mod.QuestieModule = function() return {GetMinimapView = function() return radius, rotating end} end
        env.CreateFrame = function(kind)
            local f = newPin(false)
            f.EnableMouse, f.SetAllPoints, f.SetClipsChildren = noop, noop, noop
            if kind == "Frame" then
                clip = f
                f.GetSize = function() return 200, 200 end
                f.SetScript = function(self, key, fn) self[key] = fn end
            else
                blob = f
                f.SetBorderTexture, f.SetFillTexture, f.SetBorderAlpha = noop, noop, noop
                f.SetBorderScalar, f.SetFillAlpha, f.GetRect, f.ClearAllPoints = noop, noop, noop, noop
                f.SetPoint = function(self, _, _, _, x, y) self.pos = {x,y} end
                f.SetSize = function(self, w, h) self.size = {w,h} end
                f.DrawNone = function(self) self.id = nil end
                f.DrawBlob = function(self, id)
                    assert.is_nil(self.id)
                    self.id, draws = id, draws + 1
                    return id ~= 4
                end
            end
            return f
        end
        mod.RefreshQuestFocus()
        assert.equal(1, blob.id)
        assert.same({-500,200}, blob.pos)
        assert.same({1000,800}, blob.size)
        clip:OnUpdate(.1)
        assert.equal(1, draws)
        env.Questie.db.char.trackerLocalSelection = 3
        mod.RefreshQuestFocus()
        assert.equal(3, blob.id)
        assert.is_nil(tracked)
        radius = 50
        clip:OnUpdate(.1)
        assert.same({2000,1600}, blob.size)
        env.Polestar = {Pins = {GetMinimapHulls=function(layer)
            if layer == "quests.objectives" then return {{pin={refs={{q=3}}}}} end
        end}}
        clip:OnUpdate(.25)
        assert.is_false(blob.shown)
        assert.is_true(clip.shown)
        env.Polestar.Pins.GetMinimapHulls = function() return {{pin={refs={1}}}} end
        clip:OnUpdate(.25)
        assert.is_true(blob.shown)
        assert.equal(3, blob.id)
        env.Polestar = nil
        rotating = true
        clip:OnUpdate(.1)
        assert.is_false(blob.shown)
        rotating = false
        clip:OnUpdate(.1)
        assert.is_true(blob.shown)
        env.Questie.db.char.trackerLocalSelection = 4
        mod.RefreshQuestFocus()
        assert.is_false(blob.shown)
        env.Questie.db.char.trackerLocalSelection = nil
        mod.RefreshQuestFocus()
        assert.is_false(clip.shown)
    end)

    it("keeps combat focus during parent visibility changes but respects a hidden pin", function()
        zoneQuests = {{questID = 1, x = 0.2, y = 0.2}}
        mod:RefreshQuests()
        nextFrame()
        local badge = sets.quests.pins[1]
        local areaQuest
        mod.PadQuestFocus = function(id) areaQuest = id end
        mod.OwnViewOn = function() return true end
        badge.IsVisible = function() return false end
        tracked = 1
        mod.RefreshQuestFocus()
        assert.equal(1, areaQuest)
        badge:SetShown(false)
        mod.RefreshQuestFocus()
        assert.is_nil(areaQuest)
    end)

    it("raises the focused quest above other tracked quests and restores its level on unfocus", function()
        zoneQuests = {{questID = 1, x = 0.2, y = 0.2}, {questID = 2, x = 0.5, y = 0.5}}
        mod:RefreshQuests()
        nextFrame()
        local first, second = unpack(sets.quests.pins)
        local usual = first:GetFrameLevel()
        assert.is_true(usual < second:GetFrameLevel())
        tracked = 1
        mod.RefreshQuestFocus()
        assert.is_true(first:GetFrameLevel() > second:GetFrameLevel())
        tracked = nil
        mod.RefreshQuestFocus()
        assert.equal(usual, first:GetFrameLevel())
    end)

    it("suppresses both native waypoint templates only for a matching stitched marker", function()
        local location, trackedPin = newPin(true), newPin(true)
        pins.WaypointLocationPinTemplate = {location}
        pins.SuperTrackWaypointPinTemplate = {trackedPin}
        location.GetPosition = function() return 0.2, 0.3 end
        trackedPin.GetPosition = location.GetPosition
        mod.WaypointMarkerAt = function(posX, posY) return posX == 0.2 and posY == 0.3 end
        mod.RefreshNativeMapIcons()
        nextFrame()
        assert.is_false(location.shown)
        assert.is_false(trackedPin.shown)
        trackedPin.GetPosition = function() return 0.3, 0.3 end
        mod.RefreshNativeMapIcons()
        nextFrame()
        assert.is_true(trackedPin.shown)
        stitched = false
        mod.RefreshNativeMapIcons()
        nextFrame()
        assert.is_true(location.shown)
    end)

    it("hands flight markers between the addon and native map", function()
        local flight, unpaired = unpack(pins.FlightPointPinTemplate)
        flight.GetPosition = function() return 0.2, 0.2 end
        unpaired.GetPosition = function() return 0.8, 0.8 end
        sets.flight = {on = true, shownNow = true, pins = {
            {u = 0.2, v = 0.2, IsVisible = function() return true end},
        }}
        mod.db.flight = true
        sets.flight.nativeReady = false
        mod.RefreshNativeMapIcons()
        nextFrame()
        assert.is_true(flight.shown)
        sets.flight.nativeReady = true
        mod.RefreshNativeMapIcons()
        nextFrame()
        assert.is_false(flight.shown)
        assert.is_true(unpaired.shown)
        stitched = false
        mod.RefreshNativeMapIcons()
        nextFrame()
        assert.is_true(flight.shown)
        mod.db.flight = false
        mod.RefreshNativeMapIcons()
        nextFrame()
        assert.is_false(flight.shown)
        assert.is_false(unpaired.shown)
    end)

    it("filters native world layers independently and keeps the preference on redraw", function()
        local poi = pins.AreaPOIPinTemplate[1]
        local corpse = pins.CorpsePinTemplate[1]
        local flag = pins.BattlefieldFlagPinTemplate[1]
        mod.db.iconLayers = {corpse = false, battlegroundFlags = false}
        mod.RefreshNativeMapIcons()
        nextFrame()
        assert.is_true(poi.shown)
        assert.is_false(corpse.shown)
        assert.is_false(flag.shown)
        local replacement = newPin(true)
        world:AcquirePin("CorpsePinTemplate", replacement)
        nextFrame()
        assert.is_false(replacement.shown)
        mod.db.iconLayers.corpse = true
        mod.RefreshNativeMapIcons()
        nextFrame()
        assert.is_true(replacement.shown)
        assert.is_false(flag.shown)
    end)

    it("only hides the native quest marker that has an addon marker at the same location", function()
        local matched = pins.QuestPinTemplate[1]
        matched.GetPosition = function() return 0.2, 0.2 end
        local unmatched = newPin(true, matched.questID)
        unmatched.GetPosition = function() return 0.8, 0.8 end
        world:AcquirePin("QuestPinTemplate", unmatched)
        zoneQuests = {{questID = matched.questID, x = 0.2, y = 0.2}}
        mod:RefreshQuests()
        nextFrame()
        nextFrame()
        assert.is_false(matched.shown)
        assert.is_true(unmatched.shown)
    end)

    it("switches off both stitched layers and the native pins without changing minimap settings", function()
        mod:RefreshQuests()
        assert.is_true(sets.quests.on)
        assert.is_true(sets.questoffers.on)
        profile.enableMapIcons = false
        questieQuests:ToggleNotes(false)
        nextFrame()

        assert.is_false(sets.quests.on)
        assert.is_false(sets.questoffers.on)
        assert.is_false(pins.QuestHubPinTemplate[1].shown)
        assert.is_false(pins.QuestBlobPinTemplate[1].shown)
        assert.is_true(profile.enableMiniMapIcons)

        local refreshed = newPin(true, 5)
        world:AcquirePin("QuestOfferPinTemplate", refreshed)
        nextFrame()
        assert.is_false(refreshed.shown)

        profile.enableMapIcons = true
        questieQuests:ToggleNotes(true)
        assert.is_true(sets.quests.on)
        assert.is_true(sets.questoffers.on)
    end)

    it("filters zone-only native pins by category and restores only those it hid", function()
        mod.db.allQuests = false
        mod.db.iconActiveQuests = false
        profile.questMapVisibility = {[6] = false}
        mod:RefreshQuests()
        nextFrame()

        assert.is_false(pins.QuestPinTemplate[1].shown)
        assert.is_true(pins.QuestPinTemplate[2].shown)
        assert.is_false(pins.QuestOfferPinTemplate[1].shown)

        mod.db.iconActiveQuests = true
        profile.questMapVisibility[6] = true
        mod.RefreshQuestIconVisibility()
        nextFrame()

        assert.is_true(pins.QuestPinTemplate[1].shown)
        assert.is_true(pins.QuestOfferPinTemplate[1].shown)
        assert.is_false(pins.QuestOfferPinTemplate[2].shown)
    end)
end)
