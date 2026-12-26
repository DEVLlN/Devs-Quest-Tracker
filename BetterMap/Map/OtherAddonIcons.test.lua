describe("Other addon icon controls", function()
    local build, libraries, namespace, state

    before_each(function()
        state = { showWorldMap = true, showMinimap = true }
        libraries = {}
        local mod = { defaults = {}, db = {} }
        namespace = {
            L = setmetatable({}, { __index = function(_, label) return label end }),
            GetModule = function() return mod end,
            RegisterEvent = function() end,
            OutOfCombat = function(_, apply) apply() end,
        }
        local env = setmetatable({ LibStub = { GetLibrary = function(_, name) return libraries[name] end } }, { __index = _G })
        setfenv(assert(loadfile("BetterMap/Map/OtherAddonIcons.lua")), env)("DevsQuestTracker", namespace)
        build = namespace.BuildOtherAddonIcons
    end)

    it("finds RareScanner's nested minimap switch and exposes independent source and artwork sizes", function()
        local mod, env = namespace:GetModule("worldmap"), getfenv(build)
        namespace.Client = "Forever"
        local sizes = {}
        namespace.MapIcons = {
            Size = function(mini, key) assert.is_true(mini) return sizes[key] or 1 end,
            SetSize = function(mini, key, v) assert.is_true(mini) sizes[key] = v end,
        }
        env.C_AddOns = {IsAddOnLoaded=function(name) return name == "RareScanner" end}
        libraries["AceConfigRegistry-3.0"] = {GetOptionsTable=function(_, name)
            if name ~= "RareScanner Map" then return end
            return {args={icons={args={minimap={type="toggle", get=function() return state.showMinimap end,
                set=function(_,v) state.showMinimap=v end}}}}}
        end}
        local key = "RareScanner:cell:1:0"
        mod.db.markerCatalog = {[key]={source="RareScanner",label="Red rare",size=.5,hidden=true}}
        local options = build().items["source:RareScanner"].items
        options.miniSize.set(nil, 135)
        assert.equal(135, options.miniSize.get())
        assert.equal(100, options.size.get())
        local mini = namespace.MinimapIconEntries({})
        assert.equal(1, #mini)
        mini[1].control.set(nil, false)
        assert.is_false(state.showMinimap)
        local byKey = {}
        for _, row in ipairs(namespace.MapIconEntries({})) do
            if row.miniSizeKey then byKey[row.miniSizeKey] = row end
        end
        assert.is_table(byKey["addon:RareScanner"])
        local row = byKey["addon:"..key]
        assert.is_true(row.mini.get())
        row.mini.set(nil, false)
        assert.is_false(row.mini.get())
        row.mini.set(nil, true)
        assert.is_false(state.showMinimap)
        assert.equal(.5, row.control.getSize())
        assert.is_false(row.control.get())
        options.reset.func()
        assert.equal(100, options.miniSize.get())
    end)

    it("rescales registered, newly drawn and recycled RareScanner minimap artwork exactly once", function()
        local mod, env = namespace:GetModule("worldmap"), getfenv(build)
        local sizes = {all=1.25, ["addon:RareScanner"]=.8, ["addon:RareScanner:cell:1:0"]=.5}
        namespace.MapIcons = {Size=function(_, key) return sizes[key or "all"] or 1 end}
        env.Questie = {db={profile={}}}
        env.InCombatLockdown = function() return false end
        local noop = function() end
        local owner = {RefreshEntityState=noop, RemoveAllOverlays=noop, AddGuide=noop}
        local tex = {w=32, h=32, column=1}
        function tex:GetSize() return self.w, self.h end
        function tex:SetSize(w,h) self.w, self.h = w,h end
        function tex:GetTexCoord() return self.column/16, 0, self.column/16, 1/16, (self.column+1)/16 end
        local pin = {POI={}, Texture=tex, alpha=.7, mouse=true}
        function pin:GetAlpha() return self.alpha end
        function pin:SetAlpha(a) self.alpha=a end
        function pin:IsMouseEnabled() return self.mouse end
        function pin:EnableMouse(m) self.mouse=m end
        local pins = {minimapPinRegistry={[owner]={[pin]=true}}, AddMinimapIconWorld=noop}
        libraries["HereBeDragons-Pins-2.0"] = pins
        local hook
        env.hooksecurefunc = function(_, key, fn)
            assert.is_nil(hook)
            assert.equal("AddMinimapIconWorld", key)
            hook = fn
        end
        mod.RefreshMinimapMarkers()
        mod.RefreshMinimapMarkers()
        assert.equal(16, tex.w)
        sizes["addon:RareScanner:group:creatures"]=1.5
        mod.RefreshMinimapMarkers()
        assert.equal(24,tex.w)
        sizes["addon:RareScanner:group:creatures"]=nil
        mod.RefreshMinimapMarkers()
        local marker = mod.db.markerCatalog["RareScanner:cell:1:0"]
        marker.miniHidden = true
        mod.RefreshMinimapMarkers()
        assert.equal(0,pin.alpha)
        assert.is_false(pin.mouse)
        assert.is_falsy(marker.hidden)
        tex.column = 7
        hook(pins, {}, pin)
        assert.equal(16, tex.w)
        hook(pins, owner, pin)
        assert.equal(.7,pin.alpha)
        assert.is_true(pin.mouse)
        assert.equal(32, tex.w)
        sizes["addon:RareScanner:cell:7:0"] = 1.5
        hook(pins, owner, pin)
        assert.equal(48, tex.w)
        assert.equal(48, tex.h)
        sizes = {}
        mod.RefreshMinimapMarkers()
        assert.equal(32, tex.w)
    end)

    it("restores Shortest Path art and its hover highlight as transport pins are reused", function()
        local mod, env = namespace:GetModule("worldmap"), getfenv(build)
        local sizes = {["addon:ShortestPathForever:boat"]=.5}
        namespace.MapIcons = {Size=function(_, key) return sizes[key or "all"] or 1 end}
        local function texture()
            return {scale=1,GetScale=function(t) return t.scale end,SetScale=function(t,v) t.scale=v end}
        end
        local pin = {entry={kind="boat"},Texture=texture(),HighlightTexture=texture()}
        local host = {GetChildren=function() return pin end, IsVisible=function() return true end,
            GetNumChildren=function() return 1 end}
        env._G = {ShortestPathForeverMinimapPins=host}
        env.Questie = {db={profile={}}}
        env.InCombatLockdown = function() return false end
        local tick
        env.C_Timer = {NewTicker=function(_, callback)
            tick = callback
            return {Cancel=function() tick=nil end}
        end}
        mod.RefreshMinimapMarkers()
        assert.equal(.5, pin.Texture.scale)
        assert.equal(.5, pin.HighlightTexture.scale)
        function pin:GetAlpha() return self.alpha or 1 end
        function pin:SetAlpha(a) self.alpha=a end
        mod.db.markerCatalog["ShortestPathForever:boat"] = {miniHidden=true}
        tick()
        assert.equal(0,pin.alpha)
        pin.entry = {kind="service"}
        tick()
        assert.equal(1,pin.alpha)
        assert.equal(1, pin.Texture.scale)
        pin.entry = {kind="boat"}
        tick()
        assert.equal(.5, pin.Texture.scale)
        sizes = {}
        mod.RefreshMinimapMarkers()
        assert.equal(0,pin.alpha)
        mod.db.markerCatalog["ShortestPathForever:boat"].miniHidden = false
        mod.RefreshMinimapMarkers()
        assert.equal(1,pin.alpha)
        assert.equal(1, pin.Texture.scale)
        assert.equal(1, pin.HighlightTexture.scale)
        assert.is_nil(tick)
    end)

    it("consolidates old RareScanner handles without dropping hidden flags or custom sizes", function()
        local mod = namespace:GetModule("worldmap")
        local suffix = ":0.0625,0.1250,0.0000,0.0625"
        mod.db.markerCatalog = {
            ["RareScanner:file:-134"..suffix] = {size=.5,hidden=false,label="RSEntity # 134"},
            ["RareScanner:file:-506"..suffix] = {size=1,hidden=true,crop={.0625,.125,0,.0625},label="RSEntity # 506"},
            ["RareScanner:file:-134:0.4375,0.5000,0.0000,0.0625"] = {size=.75},
        }
        local items = namespace.MapIconEntries({})
        assert.equal(2,#items)
        local rare = mod.db.markerCatalog["RareScanner:cell:1:0"]
        assert.equal(.5,rare.size)
        assert.is_true(rare.hidden)
        assert.equal(.75,mod.db.markerCatalog["RareScanner:cell:7:0"].size)
        assert.is_nil(mod.db.markerCatalog["RareScanner:file:-134"..suffix])
        rare.size, rare.hidden = 1, false
        setfenv(assert(loadfile("BetterMap/Map/OtherAddonIcons.lua")),getfenv(build))("DevsQuestTracker",namespace)
        assert.equal(2,#namespace.MapIconEntries({}))
        assert.equal(1,rare.size)
        assert.is_false(rare.hidden)
    end)

    it("keeps numbered and future route stops at the same target", function()
        local mod = namespace:GetModule("worldmap")
        getfenv(build)._G = {Polestar={}}
        namespace.MapStitch = {Rect=function() return true end}
        mod.ToWorld = function(_,x,y) return x,y end
        mod.PolestarTargetAt = function(x,y) return x==.2 and y==.3 end
        local pin = {marker="stop",current=true,view={mapID=1},mapX=.2,mapY=.3}
        assert.is_true(mod.DuplicateRouteStop(pin))
        pin.stopNumbers={1}
        assert.is_false(mod.DuplicateRouteStop(pin))
        pin.stopNumbers, pin.current = nil, false
        assert.is_false(mod.DuplicateRouteStop(pin))
    end)

    it("restores distinct artwork after restarting with changed or reused file handles", function()
        local mod, env = namespace:GetModule("worldmap"), getfenv(build)
        env.InCombatLockdown = function() return false end
        namespace.MapStitch = {}
        local function draw(source, file, column, stop)
            local pin = {addonName=source, pinTemplate="ExamplePinTemplate", marker=stop and "stop",
                stopNumbers=stop and {stop}, scale=1,
                GetScale=function(self) return self.scale end, SetScale=function(self,v) self.scale=v end,
                GetNumPoints=function() return 1 end, GetPoint=function() return "CENTER",nil,"CENTER",0,0 end,
                Texture={
                    GetTexture=function() return file end,
                    GetTexCoord=function()
                        if column then return column/16,0,column/16,1/16,(column+1)/16,0,(column+1)/16,1/16 end
                    end,
                }}
            mod.StyleMovingMarker(pin)
            return pin.scale
        end
        draw("RareScanner",-15,1)
        draw("RareScanner",-15,7)
        draw("ShortestPathForever",-123,nil,2)
        draw("Example",-223)
        local saved = mod.db.markerCatalog
        saved["RareScanner:cell:1:0"].size = .5
        saved["RareScanner:cell:7:0"].size = 1.35
        saved["ShortestPathForever:stop:2"].size = .8
        saved["Example:art:ExamplePinTemplate"].size = .6
        setfenv(assert(loadfile("BetterMap/Map/OtherAddonIcons.lua")),env)("DevsQuestTracker",namespace)
        assert.equal(.5,draw("RareScanner",-123,1))
        assert.equal(1.35,draw("RareScanner",-123,7))
        assert.equal(.8,draw("ShortestPathForever",-15,nil,2))
        assert.equal(1,draw("ShortestPathForever",-123,nil,3))
        assert.equal(.6,draw("Example",-888))
        for k,v in pairs(saved) do
            assert.is_nil(k:find("file:-",1,true))
            assert.is_false(type(v.file)=="number" and v.file < 0)
        end
    end)

    it("discovers native controls when an addon loads and leaves other surfaces alone", function()
        local empty, before = build()
        assert.is_not_nil(empty.items.empty)
        libraries["AceConfigRegistry-3.0"] = {
            GetOptionsTable = function(_, name)
                if name ~= "GM2/Minimap" then return end
                return {
                    get = function(info) return state[info.arg] end,
                    set = function(info, shown) state[info.arg] = shown end,
                    args = {
                        showWorldMapIcons = { type = "toggle", arg = "showWorldMap" },
                        showMinimapIcons = { type = "toggle", arg = "showMinimap" },
                    },
                }
            end,
        }
        local discovered, after = build()
        assert.is_true(before ~= after)
        local rows = namespace.MapIconEntries({})
        assert.equal(1, #rows)
        assert.equal("Gathering",rows[1].section)
        assert.equal("GatherMate2",rows[1].source)
        rows[1].control.set(nil,false)
        assert.is_false(state.showWorldMap)
        assert.is_true(state.showMinimap)
        local mini = namespace.MinimapIconEntries({})
        assert.equal(1, #mini)
        assert.equal("GatherMate2", mini[1].source)
        assert.is_true(mini[1].control.get())
        local controls = discovered.items.gather.items
        controls.showWorldMapIcons.set(nil, false)
        assert.is_false(controls.showWorldMapIcons.get())
        assert.is_true(controls.showMinimapIcons.get())
    end)

    it("groups external switches and preserves source names on refresh",function()
        local toggle={get=function()return true end,set=function()end}
        local groups={["source:ForeverDungeonJournal"]={items={visible=toggle}},
            ["source:ForeverFishing"]={items={visible=toggle}},
            ["source:Other"]={items={visible=toggle}},
            rare={items={displayNpcIcons=toggle,minimap=toggle}},
            registered={items={["ext.Travel.Boats"]={sourceAddon="Travel",sourceSection="Places and travel",
                title={"%s","Boats"},get=toggle.get,set=toggle.set}}}}
        namespace.BuildOtherAddonIcons=function()return {items=groups} end
        local native={{section="Places and travel",label="Dungeons"},{section="World map markers",label="Events"}}
        local result=namespace.MapIconEntries(native)
        assert.equal(7,#result)
        assert.equal("ForeverDungeonJournal",result[2].source)
        assert.equal("Travel",result[3].source)
        assert.equal("RareScanner",result[5].source)
        assert.equal("Other",result[6].source)
        assert.equal("Gathering",result[7].section)
        groups["source:Other"]=nil
        assert.equal(6,#namespace.MapIconEntries(native))
        assert.equal(2,#native)
    end)

    it("keeps addon launchers out of the full settings and minimap menu", function()
        libraries["LibDBIcon-1.0"] = {
            GetButtonList = function() error("Icon settings must not enumerate minimap buttons") end,
            GetMinimapButton = function() end,
            Show = function() end,
            Hide = function() end,
        }
        assert.is_nil(build().items.launchers)
        local native = { { section = "Quests", label = "Active quests" } }
        assert.same(native, namespace.MinimapIconEntries(native))
    end)
    it("shares artwork identity across addon maps while isolating sizes and visibility", function()
        local mod,env = namespace:GetModule("worldmap"),getfenv(build)
        local sizes = {["addon:Survey:file:400"]=1.5}
        namespace.MapIcons = {Size=function(_,k) return sizes[k] or 1 end}
        namespace.Client="Forever"
        env.Questie={db={profile={}}}
        env.InCombatLockdown=function() return false end
        local pin={w=20,h=12,alpha=.8,mouse=true,file=400}
        function pin:GetTexture() return self.file end
        function pin:GetSize() return self.w,self.h end
        function pin:SetSize(w,h) self.w,self.h=w,h end
        function pin:GetAlpha() return self.alpha end
        function pin:SetAlpha(a) self.alpha=a end
        function pin:IsMouseEnabled() return self.mouse end
        function pin:EnableMouse(m) self.mouse=m end
        local lib={minimapPinRegistry={Survey={[pin]=true}}}
        mod.OwnPinLibs=function() return {custom=lib} end
        local row
        for _,e in ipairs(namespace.MapIconEntries({})) do
            if e.miniSizeKey=="addon:Survey:file:400" then row=e end
        end
        assert.equal(30,pin.w)
        assert.equal(18,pin.h)
        row.control.setSize(.55)
        row.mini.set(nil,false)
        assert.is_true(row.control.get())
        assert.equal(0,pin.alpha)
        assert.is_false(pin.mouse)
        row.control.set(nil,false)
        row.mini.set(nil,true)
        assert.is_false(row.control.get())
        assert.equal(.55,row.control.getSize())
        assert.equal(.8,pin.alpha)
        for i=1,50 do mod.RefreshMinimapMarkers() end
        assert.equal(30,pin.w)
        row.mini.set(nil,false)
        pin.file=401
        mod.RefreshMinimapMarkers()
        assert.equal(.8,pin.alpha)
        assert.is_true(pin.mouse)
        assert.equal(20,pin.w)
        pin.file=400
        pin.IsProtected=function() return true end
        mod.RefreshMinimapMarkers()
        assert.equal(20,pin.w)
        assert.equal(.8,pin.alpha)
    end)

    it("reapplies a size after the provider redraws at its base dimensions",function()
        local mod=namespace:GetModule("worldmap")
        local pin={w=20,h=10}
        function pin:GetSize() return self.w,self.h end
        function pin:SetSize(w,h) self.w,self.h=w,h end
        mod.SizeMarkerFrame(pin,1.5)
        pin:SetSize(20,10)
        mod.SizeMarkerFrame(pin,1.5)
        assert.same({30,15},{pin:GetSize()})
        mod.SizeMarkerFrame(pin,1)
        assert.same({20,10},{pin:GetSize()})
    end)

    it("restores hover-only minimap pins without enabling clicks",function()
        local mod,env=namespace:GetModule("worldmap"),getfenv(build)
        env.Questie={db={profile={}}}
        env.InCombatLockdown=function() return false end
        namespace.MapIcons={Size=function() return 1 end}
        local pin={click=false,motion=true,GetTexture=function() return 400 end}
        function pin:IsMouseClickEnabled() return self.click end
        function pin:IsMouseMotionEnabled() return self.motion end
        function pin:SetMouseClickEnabled(v) self.click=v end
        function pin:SetMouseMotionEnabled(v) self.motion=v end
        function pin:IsMouseEnabled() return self.click or self.motion end
        function pin:EnableMouse(v) self.click,self.motion=v,v end
        libraries["HereBeDragons-Pins-2.0"]={minimapPinRegistry={Survey={[pin]=true}}}
        local row=namespace.MapIconEntries({})[1]
        row.mini.set(nil,false)
        assert.is_false(pin.motion)
        row.mini.set(nil,true)
        assert.is_true(pin.motion)
        assert.is_false(pin.click)
    end)

    it("discovers direct minimap pins without altering launcher buttons",function()
        local mod,env = namespace:GetModule("worldmap"),getfenv(build)
        env.Questie={db={profile={}}}
        env.InCombatLockdown=function() return false end
        local function marker(file)
            return {addonName="Survey",w=20,GetWidth=function(p) return p.w end,
                IsShown=function() return true end,GetTexture=function() return file end,
                GetSize=function(p) return p.w,p.w end,SetSize=function(p,w) p.w=w end}
        end
        local pin,button=marker(101),marker(102)
        pin.mapX,pin.mapY=.5,.6
        env._G={Minimap={GetChildren=function() return pin,button end}}
        namespace.MapIcons={Size=function(_,k) return k=="addon:Survey" and 1.5 or 1 end}
        mod.RefreshMinimapMarkers()
        assert.equal(30,pin.w)
        assert.equal(20,button.w)
        assert.is_nil(mod.db.markerCatalog["Survey:file:102"])
        pin.w=120
        mod.RefreshMinimapMarkers()
        assert.equal(180,pin.w)
        namespace.MapIcons.Size=function() return 1 end
        mod.RefreshMinimapMarkers()
        assert.equal(120,pin.w)
    end)

    it("adds and releases opt-in world copies of minimap-only addon locations",function()
        local mod,env = namespace:GetModule("worldmap"),getfenv(build)
        local function noop() end
        local function yes() return true end
        local map={IsShown=yes,HookScript=noop,GetMapID=function() return 1 end}
        local canvas={GetNumRegions=function() return 0 end,GetChildren=noop}
        env.CreateFrame=function() return {SetScript=noop} end
        env.InCombatLockdown=function() return false end
        env.Questie={db={profile={}}}
        namespace.MapIcons={Size=function() return 1 end}
        local original={GetTexture=function() return 1234 end}
        local lib={minimapPinRegistry={Survey={[original]=true}},minimapPins={[original]={instanceID=1,x=30,y=70}}}
        libraries["HereBeDragons-Pins-2.0"]=lib
        local drawn
        namespace.MapStitch={Roots=noop,FromYards=function(_,x,y) return x,y end,
            PinSet=function() return {} end,AddPin=function(_,u,v,look,data)
                drawn={u=u,v=v,data=data,EnableMouse=noop,SetAlpha=noop,SetSize=function(p,w) p.w=w end}
                return drawn
            end,MovePin=noop,RemovePin=function() drawn=nil end}
        mod.IsStitched,mod.OwnViewOn=yes,noop
        mod.WatchExternalMarkers(map,canvas,noop)
        local row=namespace.MapIconEntries({})[1]
        assert.is_false(row.control.get())
        row.control.set(nil,true)
        assert.equal(70,drawn.u)
        assert.equal(30,drawn.v)
        row.control.setSize(1.5)
        assert.equal(24,drawn.w)
        row.mini.set(nil,false)
        assert.is_true(row.control.get())
        mod.IsStitched=function() return false end
        mod.RefreshWorldCopies()
        assert.is_nil(drawn)
        mod.IsStitched=yes
        mod.RefreshWorldCopies()
        assert.is_not_nil(drawn)
        lib.minimapPins[original]=nil
        mod.RefreshWorldCopies()
        assert.is_nil(drawn)
    end)

    it("projects nearby stitched and native icons independently and clears copies", function()
        local mod,env = namespace:GetModule("worldmap"),getfenv(build)
        local sizes={["addon:BetterMap:boats"]=1.5,areaPOIs=.5}
        namespace.MapIcons={Size=function(_,k) return sizes[k] or 1 end,WorldMarkerRows={{"areaPOIs"}}}
        local pins, tick = {},nil
        local hbd={}
        function hbd:AddMinimapIconWorld(_,pin,cont,x,y) pins[pin]={cont,x,y} end
        function hbd:RemoveMinimapIcon(_,pin) pins[pin]=nil end
        mod.QuestieModule=function() return hbd end
        env.UnitPosition=function() return 100,200,0,1 end
        env.InCombatLockdown=function() return false end
        env.C_Timer={NewTicker=function(_,fn) tick=fn return {Cancel=function() tick=nil end} end}
        env.CreateFrame=function()
            return {CreateTexture=function() return {SetAllPoints=function() end} end,
                SetSize=function(p,w) p.width=w end}
        end
        local set={pins={{u=100,v=201,look={atlas="ship"}},{u=3000,v=200,look={atlas="far"}}}}
        namespace.MapStitch={GetPinSet=function(k) if k=="boats" then return set end end,
            Look=function() end,ToYards=function(_,u,v) return u,v end}
        local native={markerID="areaPOIs",section="World"}
        local rows=namespace.MapIconEntries({{markerID="boats",section="World"},native})
        assert.is_nil(native.mini)
        assert.is_false(rows[1].mini.get())
        rows[1].mini.set(nil,true)
        local pin,coords=next(pins)
        assert.same({1,201,100},coords)
        assert.equal(24,pin.width)
        assert.is_nil(next(pins,pin))
        local poi={w=20,GetAtlas=function() return "poi" end,
            GetSize=function(p) return p.w,p.w end,SetSize=function(p,w) p.w=w end}
        mod.NativeMarkerStyle(poi,"areaPOIs",110,210)
        assert.equal(10,poi.w)
        rows[2].mini.set(nil,true)
        rows[1].mini.set(nil,false)
        assert.same({1,210,110},pins[pin])
        assert.equal(16,pin.width)
        assert.equal(10,poi.w)
        env.UnitPosition=function() return nil end
        tick()
        assert.is_nil(next(pins))
        rows[2].mini.set(nil,false)
        assert.is_nil(tick)
        env.UnitPosition=function() return 100,200,0,1 end
        env.Questie={db={profile={}}}
        mod.ExternalPinWorld=function() return 105,220 end
        namespace.MapStitch.Roots=function() end
        local ext={addonName="Journal",GetTexture=function() return 555 end,
            GetWidth=function() return 18 end,GetHeight=function() return 18 end,IsShown=function() return true end}
        local canvas={GetChildren=function() return ext end,GetNumRegions=function() return 0 end}
        mod.ScanExternalMarkers(canvas)
        local row=namespace.MapIconEntries({})[1]
        assert.equal("addon:Journal:file:555",row.miniSizeKey)
        assert.is_false(row.mini.get())
        row.mini.set(nil,true)
        assert.same({1,220,105},pins[next(pins)])
        row.mini.set(nil,false)
        assert.is_nil(next(pins))
        assert.is_nil(tick)
    end)

    it("keeps custom provider sizes and centers on redraw, reuse, combat and release", function()
        local mod = namespace:GetModule("worldmap")
        local env = getfenv(build)
        local function noop() end
        local function yes() return true end
        local map = {scale = 1, IsShown = yes, HookScript = noop}
        function map:GetCanvasScale() return self.scale end
        local canvas = {GetNumRegions = function() return 0 end}
        local pin = {
            pinTemplate = "RSEntityPinTemplate", startScale = .75, endScale = 1, scale = 1, x = 300, y = -150,
            GetParent = function(self) return self.parent end, parent = canvas, IsShown = yes,
            GetScale = function(self) return self.scale end, SetScale = function(self,v) self.scale = v end,
            GetWidth = function() return 24 end, GetHeight = function() return 24 end,
            GetNumPoints = function() return 1 end, GetPoint = function(self) return "CENTER", canvas, "TOPLEFT", self.x, self.y end,
            SetPoint = function(self, _, _, _, x, y) self.x, self.y = x, y end,
            ApplyCurrentPosition = noop, HookScript = function(self, k, fn) self[k] = fn end,
        }
        function canvas:GetChildren() return pin end
        local combat = false
        env.InCombatLockdown = function() return combat end
        env.CreateFrame = function() return {SetScript = noop} end
        env.hooksecurefunc = function(f, key, fn)
            local original = f[key]
            f[key] = function(self, ...) original(self, ...) fn(self, ...) end
        end
        namespace.MapStitch = {Roots = noop}
        mod.IsStitched, mod.OwnViewOn = yes, noop
        mod.db.scalePins = false
        mod.db.externalMarkers = {RareScanner = {size = 50}, ShortestPathForever = {size = 150}}
        mod.WatchExternalMarkers(map, canvas, noop)
        local function scan() mod.ScanExternalMarkers(canvas) end
        scan()
        assert.near(.5, pin.scale, .000001)
        for _, z in ipairs({1.5, 1.6, 2, 4, 2, 1.6, 1, 4}) do
            map.scale = z
            pin:SetScale(.75 / z)
            pin.x, pin.y = 300 / pin.scale, -150 / pin.scale
            assert.near(.5, pin.scale * z, .000001)
            scan()
            assert.near(.5, pin.scale * z, .000001)
            assert.near(300, pin.scale * pin.x, .000001)
            assert.near(-150, pin.scale * pin.y, .000001)
        end
        combat = true
        pin:SetScale(.3)
        assert.equal(.3, pin.scale)
        combat = false
        pin.parent = nil
        pin:SetScale(.4)
        assert.equal(.4, pin.scale)
        pin.parent = canvas
        pin.view = {scale = 2, pinScale = 1.2, marks = {}}
        pin.pool, pin.marker = {view = pin.view}, "flight"
        pin.startScale, pin.endScale = 1, 1.2
        pin:OnShow()
        pin:SetScale(.72)
        assert.near(.9, pin.scale, .000001)
        mod.ScanExternalMarkers(nil)
        assert.near(.72, pin.scale, .000001)
        pin:SetScale(.8)
        assert.equal(.8, pin.scale)
    end)

    local function exerciseRareScanner(island)
        local env, mod = getfenv(build), namespace:GetModule("worldmap")
        local function noop() end
        local function yes() return true end
        local function hook(f, key, fn)
            local original = f[key] or noop
            f[key] = function(self, ...)
                local result = original(self, ...)
                fn(self, ...)
                return result
            end
        end
        local driver = {HookScript = hook, SetScript = function(self, k, fn) self[k] = fn end}
        local canvas = {GetNumRegions = function() return 0 end, GetChildren = noop}
        local host, center, filtered = island and 2521 or 1412, .5, false
        local map = {GetMapID = function() return host end, HookScript = hook, IsShown = yes}
        local rs = {GetMapID = map.GetMapID, pins = {}}
        local dp = {GetMap = function() return rs end}
        rs.dataProviders = {[dp] = true}
        function rs:RemovePin(pin) self.pins[pin] = nil end
        function rs:RemoveAllPinsByTemplate() self.pins = {} end
        function rs:EnumeratePinsByTemplate(template)
            local pin
            return function()
                repeat pin = next(self.pins, pin) until not pin or pin.pinTemplate == template
                return pin
            end
        end
        function rs:AcquirePin(template, poi)
            local pin = {pinTemplate = template, POI = poi, x = poi.x, y = poi.y, IsShown = yes, ApplyCurrentPosition = noop}
            if island then
                pin.alpha, pin.scale = 1, 1
                pin.GetAlpha = function() return pin.alpha end
                pin.SetAlpha = function(_,v) pin.alpha=v end
                pin.GetScale = function() return pin.scale end
                pin.SetScale = function(_,v) pin.scale=v end
                pin.GetNumPoints = function() return 1 end
                pin.GetPoint = function() return "CENTER",nil,"CENTER",0,0 end
                pin.Texture = {GetTexture=function() return -15 end,
                    GetTexCoord=function() return 0,0,0,1/16,1/16,0,1/16,1/16 end}
            end
            self.pins[pin] = true
            return pin
        end
        function dp:RemoveAllData() self:GetMap():RemoveAllPinsByTemplate() end
        local queries = 0
        function dp:RefreshAllData()
            queries = queries + 1
            self:RemoveAllData()
            local m = self:GetMap()
            local id = m:GetMapID()
            if id == 2521 or id == 1412 or (id == 1413 and not filtered) then
                m:AcquirePin("RSEntityPinTemplate", {mapID = id, x = .25, y = .6})
            end
        end
        local function left(id) return id == 1412 and 0 or .5 end
        namespace.Client = "Forever"
        namespace.MapStitch = {viewHooks = {}, Roots = noop, Stitched = yes, WORLD = 947,
            Rect = function(id) return left(id), left(id) + .5, 0, 1 end}
        mod.IsStitched, mod.OwnViewOn, mod.Zooming = yes, noop, noop
        mod.PinView = function() return center, .5, .24, .4 end
        mod.ToWorld = function(id, x, y) return left(id) + .5*x, y end
        mod.FromWorld = function(id, u, v) return (u-left(id))*2, v end
        env._G = {RareScannerDataProviderMixin = dp}
        env.C_Map = {GetMapChildrenInfo = function() return {{mapID = 1412}, {mapID = 1413}} end}
        env.Enum = {UIMapType = {Zone = 3}}
        env.hooksecurefunc, env.InCombatLockdown, env.CreateFrame = hook, noop, function() return driver end
        local entry = {source="RareScanner",hidden=true,size=.5}
        if island then
            namespace.MapStitch.AWAY_MAP = {[2991]=2521}
            mod.IsStitched = function() return false end
            mod.db.markerCatalog = {["RareScanner:cell:0:0"]=entry}
        end
        local function verify(both)
            local seen = {}
            for pin in pairs(rs.pins) do
                local id = pin.POI.mapID
                assert.is_nil(seen[id])
                seen[id] = true
                assert.equal(.25, pin.POI.x)
                assert.equal(left(id) + .125, left(host) + .5*pin.x)
            end
            assert.is_true(seen[1412])
            assert.equal(both, seen[1413] == true)
        end
        dp:RefreshAllData()
        mod.WatchExternalMarkers(map, canvas, noop)
        driver:OnUpdate(.1)
        if island then
            local function check(alpha)
                local pin = assert(next(rs.pins))
                assert.is_nil(next(rs.pins,pin))
                assert.equal(alpha,pin.alpha)
                assert.equal(.5,pin.scale)
                assert.equal(.25,pin.x)
            end
            check(0)
            dp:RefreshAllData()
            driver:OnUpdate(2)
            check(0)
            entry.hidden=false
            mod.RefreshExternalMarkers()
            check(1)
            assert.equal(2,queries)
            return
        end
        verify(true)
        host = 1413
        dp:RefreshAllData()
        verify(true)
        host = 1412
        dp:RefreshAllData()
        verify(true)
        for _ = 1, 10 do driver:OnUpdate(.1) end
        assert.equal(4, queries)
        center = .1
        namespace.MapStitch.viewHooks[1]()
        driver:OnUpdate(.1)
        verify(false)
        center = .5
        filtered = true
        dp:RefreshAllData()
        verify(false)
        filtered = false
        dp:RefreshAllData()
        verify(true)
    end
    it("keeps RareScanner pins from both visible zones through a host change without moving waypoint data", function()
        exerciseRareScanner(false)
    end)
    it("filters native Zephras Isle rares on first open, redraw and settings changes without projecting mainland pins", function()
        exerciseRareScanner(true)
    end)
end)
