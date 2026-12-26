local addonName, ns = ...
local mod = ns:GetModule("worldmap")
local L = ns.L

mod.defaults.hideShortestPathMarks = false

local function ShortestPathAPI()
    local api = _G.ShortestPathForever and _G.ShortestPathForever.API
    if api and api.SuspendMapPins and api.ResumeMapPins then return api end
end

local function ApplyShortestPath()
    local api = ShortestPathAPI()
    if not api or not mod.db then return end
    local apply = mod.db.hideShortestPathMarks and api.SuspendMapPins or api.ResumeMapPins
    ns.OutOfCombat("ShortestPathMarks", function() apply(addonName) end)
end

local events = {}
ns.RegisterEvent(events, "PLAYER_LOGIN", function() C_Timer.After(0, ApplyShortestPath) end)
ns.RegisterEvent(events, "ADDON_LOADED", function(_, _, name)
    if name == "ShortestPathForever" then C_Timer.After(0, ApplyShortestPath) end
end)

local function Library(name)
    return LibStub and LibStub:GetLibrary(name, true)
end

local function Options(name)
    local registry = Library("AceConfigRegistry-3.0")
    local ok, options
    if registry then ok, options = pcall(registry.GetOptionsTable, registry, name, "dialog", "DevsBetterMap-1.0") end
    if ok then return options end
end

-- Use the addon setters so their profile, settings and map refreshes agree.
local function AddToggle(items, group, key, label)
    local option = group and group.args and group.args[key]
    local get = option and (option.get or group.get)
    local set = option and (option.set or group.set)
    if not option or option.type ~= "toggle" or type(get) ~= "function" or type(set) ~= "function" then return end
    local info = { key, arg = option.arg, option = option, handler = option.handler or group.handler, type = option.type }
    items[key] = {
        type = "checkbox", title = { "%s", label or option.name }, order = option.order,
        width = "half",
        get = function() return get(info) end,
        set = function(_, shown) set(info, shown) end,
    }
end

local function AddGroup(groups, key, name, order, items)
    if next(items) then
        groups[key] = { type = "container", title = { "%s", name }, order = order, items = items }
    end
end

-- Source controls are local to Better Map. Never toggle the provider's own settings here.
local sources, adjusted = {}, {}
local generic = "Unidentified markers"
local function record(name)
    if type(name) == "string" and sources[name] then return name end
    if type(name) ~= "string" or name == "" or #name > 80 or name:find("[|%c]") then name = generic end
    if name == addonName or name == "Questie" or name:match("^Blizzard_") then return end
    sources[name] = true
    return name
end

local prefixes
local function providerPrefix(label)
    if not prefixes then
        prefixes = {}
        if C_AddOns and C_AddOns.GetNumAddOns and C_AddOns.GetAddOnInfo then
            for i=1,C_AddOns.GetNumAddOns() do
                local name = C_AddOns.GetAddOnInfo(i)
                if type(name) == "string" and #name >= 3 and not name:match("^Blizzard_") and name ~= addonName then
                    prefixes[#prefixes+1] = name
                end
            end
        end
        table.sort(prefixes,function(a,b) return #a > #b end)
    end
    for _, name in ipairs(prefixes) do
        if label:sub(1,#name) == name then return name end
    end
end
local originKeys = {"OnAcquired","OnReleased","OnMouseEnter","pinTemplate","icon","marker","data","texture","ring","medal","skull","Icon","Texture","pool","target","info","pin","node","atlas","OnLoad","RefreshAllData","mapX","mapY"}
local function providerName(provider)
    if type(provider) ~= "table" then return end
    local name = provider.addonName or provider.addOnName or provider.owner
    if type(name) == "table" then name = name.addonName or name.name end
    if type(name) == "string" and name ~= "" then return name end
end
local function owner(f)
    if f._fdjKey then return "ForeverDungeonJournal" end
    if f.treasureData or f.glyphData then return "SKTools" end
    if f.pool and f.view and f.marker and type(f.pool) == "table" and f.pool.view == f.view and f.view.marks then
        return "ShortestPathForever"
    end
    local source = providerName(f.dataProvider) or providerName(f.pool) or f.addonName or f.addOnName
    if type(source) == "string" then return source end
    local template = f.pinTemplate
    if type(template) == "string" then
        if template:find("^RS.*Template$") then return "RareScanner" end
        if template:find("^ForeverFishing") then return "ForeverFishing" end
    end
    if issecurevariable then
        for _, key in ipairs(originKeys) do
            if f[key] ~= nil then
                local ok, _, name = pcall(issecurevariable,f,key)
                if ok and type(name) == "string" and name ~= addonName and not name:match("^Blizzard_") and not name:find("*",1,true) then return name end
            end
        end
    end
    local name = f.GetName and f:GetName()
    if type(template) == "string" then
        local prefix = providerPrefix(template)
        if prefix then return prefix end
    end
    if type(name) == "string" then return providerPrefix(name) end
end

local function asset(region)
    local file = region.GetTexture and region:GetTexture()
    if type(file) == "string" then return file:match("^[Ii]nterface[\\/][Aa]dd[Oo]ns[\\/]([^\\/]+)") end
end

local empty = {}
local function prefs(name)
    local db = mod.db
    local p = db.externalMarkers and db.externalMarkers[name] or empty
    return (db.hideExternalMarkers or p.hidden) and 0 or (p.opacity or 100)/100,
        (p.size or 100)/100, p.priority or 0
end
mod.ExternalMarkerStyle = prefs

-- Restore only properties still carrying our last value. A pooled or redrawn icon
-- may already have been assigned a new size, level, alpha or input state.
local function change(f,t,key,get,set,value)
    if not get or not set then return end
    local old = t[key]
    if not old and value == nil then return end
    local now = get(f)
    if old and now ~= old.applied then old,t[key] = nil,nil end
    if value == nil then
        if old then set(f,old.base) t[key] = nil end
        return
    end
    local base = old and old.base
    if not old then base = now end
    local target = value
    if key == "alpha" or key == "scale" then target = base * value end
    if now ~= target and not (old and old.target == target) then
        set(f,target)
        t[key] = {base=base, applied=get(f), target=target}
    end
end

local function changeMouse(f,t,mouse)
    if f.IsMouseClickEnabled and f.SetMouseClickEnabled and f.IsMouseMotionEnabled and f.SetMouseMotionEnabled then
        change(f,t,"click",f.IsMouseClickEnabled,f.SetMouseClickEnabled,mouse)
        change(f,t,"motion",f.IsMouseMotionEnabled,f.SetMouseMotionEnabled,mouse)
    else
        change(f,t,"mouse",f.IsMouseEnabled,f.EnableMouse,mouse)
    end
end

local watchedMap, watchedCanvas
local spf = "ShortestPathForever"
-- RareScanner and ForeverCore both reset the frame scale before computing
-- CENTER offsets from GetScale(). Use their non-zoomed scale at that point,
-- retaining the addon setting as well as our per-source and per-icon factors.
local function zoomBase(f, name)
    if mod.db.scalePins ~= false then return end
    if name == "RareScanner" and f.startScale and f.endScale and watchedMap and watchedMap.GetCanvasScale then
        local scale = watchedMap:GetCanvasScale()
        if scale and scale > 0 then return f.endScale / scale end
    elseif name == spf and f.startScale and f.endScale and f.view and f.view.scale and f.view.scale > 0 then
        return f.startScale * (f.ignoreGlobalPinScale and 1 or f.view.pinScale or 1) / f.view.scale
    end
end

local function styleSize(f,t,size)
    local base = t.name and zoomBase(f,t.name)
    if base then
        local old = t.scale
        local now = f:GetScale()
        local native = old and old.applied == now and old.base or now
        if native > 0 then size = size * base / native end
    end
    change(f,t,"scale",f.GetScale,f.SetScale,size ~= 1 and size or nil)
end

local function scaleAtCenter(f,t,size)
    if not f.GetScale or not f.SetScale or not f.GetNumPoints then return end
    if size == 1 and not t.scale and not (t.name and zoomBase(f,t.name)) then return end
    if f:GetNumPoints() ~= 1 then
        change(f,t,"scale",f.GetScale,f.SetScale,nil)
        return
    end
    local point, relative, anchor, x, y = f:GetPoint(1)
    if point ~= "CENTER" or not x or not y then
        change(f,t,"scale",f.GetScale,f.SetScale,nil)
        return
    end
    local before = f:GetScale()
    if before <= 0 then return end
    styleSize(f,t,size)
    local after = f:GetScale()
    if after > 0 and after ~= before and (x ~= 0 or y ~= 0) then
        f:SetPoint(point,relative,anchor,x*before/after,y*before/after)
    end
end

local function editable(f)
    return not (f.IsForbidden and f:IsForbidden()) and not (f.IsProtected and f:IsProtected())
end

local scanId = 0
local watched = setmetatable({}, {__mode="k"})
local function flightPin(f)
    return f.marker == "flight" or f.levelType == "PIN_FRAME_LEVEL_FLIGHT_POINT"
        or f.frameLevelType == "PIN_FRAME_LEVEL_FLIGHT_POINT"
end


-- Persist artwork, never frame references, tooltip text or coordinates of a location.
local travel = {boat="boats", zeppelin="boats", flight="flight", airship="boats"}
local titles = {boat="Boats", zeppelin="Zeppelins", flight="Flight masters", lift="Lifts", tram="Deeprun Tram",
    portal="Portals", airship="Airships"}
-- RareScanner's MapIcons.blp is a 16 by 16 sheet. Its negative file handle
-- changes between client sessions, but the column and style identify the art.
local rareSheet = "Interface\\AddOns\\RareScanner\\Media\\Icons\\MapIcons.blp"
local rareNames = {"Rare", "Red rare", "Pink rare", "Blue rare", "Light blue rare", "Purple rare",
    "Treasure", "Red treasure", "Pink treasure", "Blue treasure", "Green treasure",
    "Event", "Red event", "Pink event", "Blue event"}
local function rareCell(c)
    if type(c) ~= "table" or type(c[1]) ~= "number" or type(c[2]) ~= "number"
        or type(c[3]) ~= "number" or type(c[4]) ~= "number" then return end
    local col, row = c[1]*16, c[3]*16
    if col%1 ~= 0 or row%1 ~= 0 or col < 0 or row < 0 or col >= 16 or row >= 16
        or c[2]*16 ~= col+1 or c[4]*16 ~= row+1 then return end
    return ("cell:%d:%d"):format(col, row), (rareNames[col+1] or "Marker "..col) .. " (style "..(row+1)..")"
end

local function rareGroup(id)
    local col = id and tonumber(id:match("^RareScanner:cell:(%d+):"))
    if not col or col > 14 then return end
    return col < 6 and "creatures" or col < 11 and "treasures" or "events"
end

local catalogIDs = setmetatable({}, {__mode="k"})
local function worldGroupSize(entry)
    local group = entry and rareGroup(catalogIDs[entry])
    return group and (mod.db.rareWorldSizes or {})[group] or 1
end

local function migrateCatalog(list)
    local keys = {}
    for key in pairs(list) do
        if key:match("^RareScanner:file:") then keys[#keys+1] = key end
    end
    table.sort(keys)
    for _, key in ipairs(keys) do
        local old = list[key]
        local crop = old.crop
        if not crop then
            local a,b,c,d = key:match(":([%d.%-]+),([%d.%-]+),([%d.%-]+),([%d.%-]+)$")
            crop = {tonumber(a),tonumber(b),tonumber(c),tonumber(d)}
        end
        local id, label = rareCell(crop)
        if id then
            local target = "RareScanner:" .. id
            local e = list[target] or {source="RareScanner", label=label, file=rareSheet, crop=crop}
            -- A newly discovered duplicate has no preferences. Keep explicit
            -- hides and non-default sizes even when they came from different sessions.
            if e.size == nil or e.size == 1 then e.size = old.size or e.size end
            if e.hidden == nil or old.hidden then e.hidden = old.hidden end
            if old.label then
                e.oldLabels = e.oldLabels or {}
                e.oldLabels[#e.oldLabels+1] = old.label
            end
            list[target], list[key] = e, nil
        end
    end
end

local currentCatalog
local function catalog()
    if not currentCatalog or currentCatalog ~= mod.db.markerCatalog then
        currentCatalog = mod.db.markerCatalog or {}
        migrateCatalog(currentCatalog)
        mod.db.markerCatalog = currentCatalog
    end
    return currentCatalog
end
local previews = setmetatable({}, {__mode="k"})
local function remember(name,id,label,layer,atlas,file,crop)
    local list = catalog()
    local key = name .. ":" .. id
    local entry = list[key]
    local preview
    if type(file) == "number" and file < 0 then preview, file = file, nil end
    if not entry then
        entry = {source=name,label=label,layer=layer,atlas=atlas,file=file,crop=crop,
            hidden=layer and mod.db.externalLayers and mod.db.externalLayers[layer]==false}
        list[key] = entry
    elseif not (entry.atlas or entry.file) and (atlas or file) then
        entry.atlas,entry.file,entry.crop = atlas,file,crop
    end
    catalogIDs[entry] = key
    if preview then previews[entry] = preview end
    return entry
end
local function art(r)
    if type(r) ~= "table" and type(r) ~= "userdata" then return end
    if r.IsShown and not r:IsShown() then return end
    local atlas = r.GetAtlas and r:GetAtlas()
    if type(atlas) == "string" and atlas ~= "" and not atlas:find("[|%c]") then return atlas end
    local file = r.GetTexture and r:GetTexture()
    if type(file)=="number" and r.GetTextureFilePath then
        local path = r:GetTextureFilePath()
        if type(path)=="string" and path~="" then file=path end
    end
    if type(file) ~= "number" and (type(file) ~= "string" or file == "" or file:find("[|%c]")) then return end
    local crop
    if r.GetTexCoord then
        local a,b,_,d,e = r:GetTexCoord()
        if e and d and a and b and (a~=0 or b~=0 or e~=1 or d~=1) then
            crop = {a,e,b,d}
        end
    end
    return nil,file,crop
end
local function identify(f,name)
    local kind = f.marker
    if kind == "dock" and type(f.cluster)=="table" then kind=f.cluster.kind end
    if flightPin(f) then kind="flight" end
    local atlas,file,crop = art(f.Texture or f.Icon or f.icon or f.texture or f)
    if not (atlas or file) and f.GetRegions then
        for _,r in ipairs({f:GetRegions()}) do
            if r.GetTexture and (not r.GetDrawLayer or r:GetDrawLayer() ~= "HIGHLIGHT") then
                atlas,file,crop = art(r)
                if atlas or file then break end
            end
        end
    end
    if name == spf and titles[kind] then
        return remember(name,kind,titles[kind],travel[kind],atlas,file,crop)
    end
    local template = type(f.pinTemplate)=="string" and f.pinTemplate or nil
    if not (atlas or file or template or kind) and f.GetName then
        local nameHint=f:GetName()
        if type(nameHint)=="string" then template=nameHint:gsub("%d+$","") end
    end
    if name == "RareScanner" and crop then
        local cell, label = rareCell(crop)
        if cell then return remember(name,cell,label,nil,nil,rareSheet,crop) end
    end
    if name == "RareScanner" and template == "RSGuideTemplate" and f.POI and type(f.POI.texture) == "string" then
        file = f.POI.texture
    end
    if name == spf and kind == "stop" and not atlas then
        local number = f.stopNumbers and f.stopNumbers[1]
        if type(number) == "number" and number >= 1 and number <= 25 then
            return remember(name,"stop:"..number,"Route stop "..number,nil,nil,file,crop)
        end
        return remember(name,"goal","Destination",nil,nil,file,crop)
    end
    if type(file) == "number" and file < 0 then
        -- Only use the handle for this session's preview. Other providers
        -- can identify their art by template, marker kind or a named region.
        local hint = (type(kind) == "string" and kind) or template
        if not hint and f.GetName then
            local region = f:GetName()
            if type(region) == "string" then hint = region:gsub("%d+$", "") end
        end
        if not hint and not crop then return end
        hint = hint or "Icon"
        if hint == "" or hint:find("[|%c]") then return end
        local suffix = crop and (":%0.4f,%0.4f,%0.4f,%0.4f"):format(unpack(crop)) or ""
        return remember(name,"art:"..hint..suffix,hint,nil,nil,file,crop)
    end
    local raw = atlas or file or template or (type(kind)=="string" and kind)
    if not raw or tostring(raw):find("[|%c]") then return end
    local id = (atlas and "atlas:" or file and "file:" or "pin:") .. raw
    if crop then id=id..(":%0.4f,%0.4f,%0.4f,%0.4f"):format(unpack(crop)) end
    local entry = catalog()[name..":"..id]
    if entry then catalogIDs[entry] = name..":"..id return entry end
    local label = tostring(raw):match("([^/\\]+)$") or tostring(raw)
    if type(raw)=="number" then label = (template or "Icon") .. " #" .. raw end
    label = label:gsub("PinTemplate",""):gsub("%.blp$",""):gsub("[_%-]"," "):gsub("(%l)(%u)","%1 %2")
    local lower = label:lower()
    local layer = travel[kind]
    if not layer and (lower:find("zeppelin") or lower:find("ferry") or lower:find("boat")) then layer="boats"
    elseif not layer and (lower:find("taxi node") or lower:find("taxinode") or lower:find("flight master")) then layer="flight" end
    return remember(name,id,label,layer,atlas,file,crop)
end
local function markerType(f,name)
    local ok,entry = pcall(identify,f,name)
    if ok then return entry end
end
function mod.ExternalLayerState(layer,any,all)
    for _,e in pairs(mod.db.markerCatalog or empty) do
        if e.layer==layer then
            any = any or not e.hidden
            all = all and not e.hidden
        end
    end
    return all, any and not all
end
function mod.SetExternalLayer(layer,shown)
    mod.db.externalLayers = mod.db.externalLayers or {}
    mod.db.externalLayers[layer] = shown
    for _,e in pairs(mod.db.markerCatalog or empty) do
        if e.layer==layer then e.hidden = not shown end
    end
    if mod.RefreshExternalMarkers then mod.RefreshExternalMarkers() end
end
function mod.ExternalFlightHidden()
    local e = mod.db.markerCatalog and mod.db.markerCatalog[spf..":flight"]
    if e then return e.hidden end
    return mod.db.externalLayers and mod.db.externalLayers.flight==false
end

local function order(f,t,name,priority)
    local s = ns.MapStitch
    local level
    if name and s and s.artTop and f.GetFrameLevel then
        local now = f:GetFrameLevel()
        local base = t.level and t.level.applied == now and t.level.base or now
        local entry=t.entry
        if priority==0 and entry and entry.layer and s.BetaLevel then level=s.BetaLevel(entry.layer,nil,15,base)
        elseif priority > 0 then level = math.min(8950,(s.iconLevel or s.artTop)+300+priority*25)
        elseif flightPin(f) and s.BetaLevel then level = s.BetaLevel("flight",nil,15,base)
        elseif base <= s.artTop then level = s.artTop+1 end
    end
    t.writing = true
    change(f,t,"level",f.GetFrameLevel,f.SetFrameLevel,level)
    t.writing = nil
end

-- A provider can reassign a level immediately after showing a pooled pin.
-- Only revisit that frame. Never run a canvas sweep from a redraw hook.
local function onCanvas(f)
    local parent = f:GetParent()
    local alt = parent ~= watchedCanvas and watchedMap.GetCanvas and watchedMap:GetCanvas()
    for _ = 1, 14 do
        if not parent or parent == watchedMap then return false end
        if parent == watchedCanvas or parent == alt then return true end
        parent = parent:GetParent()
    end
    return false
end

-- Standalone outdoor maps use native pins. Never project stitched zones onto them.
local function markerMap()
    if mod.IsStitched() then return true end
    local id = watchedMap and watchedMap:GetMapID()
    if id then
        for _, away in pairs(ns.MapStitch.AWAY_MAP or {}) do
            if id == away then return true end
        end
    end
    return false
end
local styleAwayRares

local function redraw(f)
    local t = adjusted[f]
    if (t and t.writing) or not watchedMap or InCombatLockdown() or not watchedMap:IsShown()
        or mod.OwnViewOn() or not markerMap() or not editable(f) or not f:IsShown() then return end
    if not onCanvas(f) then return end
    local name = record(providerName(f.dataProvider) or f.addonName or f.addOnName or watched[f])
    if not name then return end
    local _,_,priority = prefs(name)
    t = t or {}
    adjusted[f], t.name, t.redrawn = t,name,scanId
    order(f,t,name,priority)
end
local function onRedraw(f)
    local t = adjusted[f]
    if t and t.writing then return end
    if not pcall(redraw,f) and adjusted[f] then adjusted[f].writing = nil end
end
local function watch(f,name)
    if not hooksecurefunc or not f.GetParent or not f.SetFrameLevel then return end
    if not watched[f] then
        if not pcall(hooksecurefunc,f,"SetFrameLevel",onRedraw) then return end
        if f.HookScript then pcall(f.HookScript,f,"OnShow",onRedraw) end
    end
    watched[f] = name
end

local apply
local sizeHooks = setmetatable({}, {__mode="k"})
local function canResize(f)
    return watchedMap and watchedMap:IsShown() and not InCombatLockdown() and editable(f)
        and not mod.OwnViewOn() and markerMap() and f:IsShown() and onCanvas(f)
end

local function sizeShown(f)
    -- OnAcquired may change the artwork while the pooled frame is hidden.
    -- Read its new per-icon selection before it is drawn again.
    if not canResize(f) then return end
    local name = record(owner(f) or sizeHooks[f])
    if name and pcall(apply,f,name) and adjusted[f] then adjusted[f].redrawn = scanId end
end

local function sizeChanged(f)
    local t = adjusted[f]
    if not t or t.sizing or not t.size then return end
    -- A fresh provider write may equal the last adjusted value exactly.
    t.scale = nil
    if not canResize(f) then return end
    -- The provider positions the pin immediately after this write. Only set
    -- scale here, so its own positioning function can use the corrected value.
    local native = f:GetScale()
    if not native or native <= 0 then return end
    local target = (zoomBase(f,t.name) or native) * t.size
    if math.abs(target - native) < native * 1e-6 then return end
    t.sizing = true
    local ok = pcall(f.SetScale,f,target)
    t.sizing = nil
    if ok then
        local scale = t.lastSize or {}
        scale.base,scale.applied,scale.target = native,f:GetScale(),target
        t.lastSize,t.scale = scale,scale
    end
end

local function watchSize(f,t,size)
    if not hooksecurefunc or not f.SetScale or not f.GetScale or not f.GetParent then return end
    if not (f.ApplyCurrentPosition or f.ApplyPosition) then return end
    if not sizeHooks[f] then
        if not pcall(hooksecurefunc,f,"SetScale",sizeChanged) then return end
        if f.HookScript then pcall(f.HookScript,f,"OnShow",sizeShown) end
    end
    sizeHooks[f] = t.name
    t.size = size
end

function mod.DuplicateRouteStop(f)
    if f.marker ~= "stop" or not f.current or f.stopNumbers or not mod.PolestarTargetAt or not _G.Polestar then return false end
    local host = f.view and f.view.mapID
    if not (host and f.mapX and f.mapY and ns.MapStitch.Rect(host)) then return false end
    return mod.PolestarTargetAt(mod.ToWorld(host, f.mapX, f.mapY))
end

apply = function(f,name)
    local opacity,size,priority,entry = 1,1,0
    if name then
        opacity,size,priority = prefs(name)
        entry = markerType(f,name)
        if entry then
            entry.onWorld = true
            if mod.ObserveWorldMarker then mod.ObserveWorldMarker(f,entry) end
        end
        size = size * worldGroupSize(entry) * (entry and entry.size or 1) * (ns.MapStitch.MarkerFactor and ns.MapStitch.MarkerFactor("external") or 1)
        if entry and entry.hidden then opacity=0 end
        local s = ns.MapStitch
        if name == spf and mod.DuplicateRouteStop(f) then opacity = 0 end
        local needsOrder = priority > 0 or flightPin(f) or (entry and entry.layer)
            or (s and s.artTop and f.GetFrameLevel and f:GetFrameLevel() <= s.artTop)
        if needsOrder or watched[f] then watch(f,name) end
        if not needsOrder and not adjusted[f] and opacity == 1 and size == 1 and not zoomBase(f,name) then return end
    end
    local t = adjusted[f] or {}
    adjusted[f] = t
    t.name,t.entry = name,entry
    change(f,t,"alpha",f.GetAlpha,f.SetAlpha,opacity ~= 1 and opacity or nil)
    local mouse
    if opacity == 0 then mouse = false end
    changeMouse(f,t,mouse)
    t.size = nil
    if name and (size ~= 1 or zoomBase(f,name)) then watchSize(f,t,size) end
    t.sizing = true
    scaleAtCenter(f,t,size)
    -- Some providers use single corner anchors instead of center offsets.
    -- Resize those frames in place without scaling the anchor displacement.
    if mod.SizeMarkerFrame and f.GetNumPoints then
        local corner = f:GetNumPoints()==1 and f:GetPoint(1)~="CENTER"
        mod.SizeMarkerFrame(f,corner and size or 1)
    end
    t.sizing = nil
    order(f,t,name,priority)
    if not name then adjusted[f] = nil end
end

local function release(f)
    if editable(f) then apply(f,nil) end
end
local function manage(f,name,seen)
    if not name or not editable(f) then return end
    name = record(name)
    if not name then return end
    seen[f] = true
    apply(f,name)
end

local skip = {GroupMembersPinTemplate=true,QuestBlobPinTemplate=true,MapHighlightPinTemplate=true,
    MapExplorationPinTemplate=true,MapCanvasDetailTilePinTemplate=true,MapCanvasBackgroundPinTemplate=true}
-- Shared ForeverCore views store ownership on the pool, not the pin.
local function poolSource(f,ctx)
    local view = f.view
    if type(view) ~= "table" or type(view.pools) ~= "table" then return end
    if not ctx.views[view] then
        ctx.views[view] = true
        for _,pool in pairs(view.pools) do
            local name = providerName(pool)
            if name and type(pool.active) == "table" then
                for key,value in pairs(pool.active) do
                    local pin = type(value) == "table" and value or key
                    if type(pin) == "table" then ctx.poolOwners[pin]=name end
                end
            end
        end
    end
    return ctx.poolOwners[f]
end
local function enqueue(ctx,parent,depth,source)
    if depth > 12 then return end
    local children = {parent:GetChildren()}
    if #children > 0 then
        local queue = ctx.queue
        queue[#queue+1] = {items=children,at=1,depth=depth,source=source}
    end
end
local function inspectArt(tex,ctx,source)
    if not editable(tex) or not tex:IsShown() then return end
    local image = tex:IsObjectType("Texture")
    if not image and not tex:IsObjectType("FontString") then return end
    local w,h = tex:GetWidth(),tex:GetHeight()
    if w <= 0 or h <= 0 or w > 128 or h > 128 then return end
    local name = asset(tex) or owner(tex) or source
    if name then manage(tex,name,ctx.seen) end
end
local function regions(ctx,parent,source)
    if parent.GetNumRegions and parent:GetNumRegions() == 0 then return end
    local items = {parent:GetRegions()}
    if #items > 0 then
        local queue = ctx.queue
        queue[#queue+1] = {items=items,at=1,art=true,source=source}
    end
end
-- The tracked taxi node has its own small gold badge. A journey to
-- that same node also draws a destination pin with its tip at the node.
-- Keep the destination and the clickable flight master. Only dim the
-- redundant texture, never changing the provider's selection or route.
local routeView, mutedBadge, savedAlpha
local function setBadge(badge)
    if mutedBadge and mutedBadge ~= badge then
        if editable(mutedBadge) and mutedBadge:GetAlpha() == 0 then mutedBadge:SetAlpha(savedAlpha) end
        mutedBadge,savedAlpha = nil,nil
    end
    if badge and badge:GetAlpha() ~= 0 then
        mutedBadge,savedAlpha = badge,badge:GetAlpha()
        badge:SetAlpha(0)
    end
end

local function matchingBadge(f,goal,id)
    if not editable(f) or not f.poiInfo or f.poiInfo.nodeID ~= id or not f:IsVisible() then return end
    local badge = f.SuperTrackMarker
    if not badge or not editable(badge) or not badge:IsShown() then return end
    local x,y = f:GetPosition()
    if x and y and math.abs(goal.mapX-x) < 0.00001 and math.abs(goal.mapY-y) < 0.00001 then return badge end
end

local function duplicateBadge()
    if not routeView or not C_SuperTrack or not C_SuperTrack.GetSuperTrackedMapPin then return end
    local kind,id = C_SuperTrack.GetSuperTrackedMapPin()
    if not id or kind ~= Enum.SuperTrackingMapPinType.TaxiNode then return end
    local pools = routeView.pools
    local stops = pools.ShortestPathForeverGoalPinTemplate
    if not stops then return end
    for _,goal in ipairs(stops.active) do
        if goal.current and goal.mapX and goal.mapY and goal:IsVisible() and goal:GetEffectiveAlpha() > 0
            and goal.Texture and goal.Texture:IsShown() then
            local flights = pools.ShortestPathForeverFlightPinTemplate
            if flights then
                for _,f in ipairs(flights.active) do
                    local badge = matchingBadge(f,goal,id)
                    if badge then return badge end
                end
            end
            if watchedMap and watchedMap.EnumeratePinsByTemplate then
                for f in watchedMap:EnumeratePinsByTemplate("FlightPointPinTemplate") do
                    local badge = matchingBadge(f,goal,id)
                    if badge then return badge end
                end
            end
        end
    end
end
local function syncBadge()
    local ok,badge = pcall(duplicateBadge)
    setBadge(ok and badge or nil)
end

-- Match only visible replacements on the current host. An incomplete
-- sweep must not temporarily restore the whole native layer.
local function collectTravel(f,ctx)
    if not f:IsVisible() or f:GetAlpha()<=0 or (f.GetEffectiveAlpha and f:GetEffectiveAlpha()<=0) then return end
    if ns.BindTerrainPin and f.view and f.view.mapID and f.mapX and f.mapY
        and (f.marker=="flight" or f.marker=="dock" or f.marker=="stop" or f.marker=="portal" or f.marker=="service") then
        local t = f.terrainTarget
        if not t or t.map ~= f.view.mapID or t.px ~= f.mapX or t.py ~= f.mapY then
            ns.BindTerrainPin(f, f.view.mapID, f.mapX, f.mapY, f.marker=="flight" or f.marker=="service")
            t = f.terrainTarget
            if t then t.map, t.px, t.py = f.view.mapID, f.mapX, f.mapY end
        end
    end
    if f.marker=="flight" and f.poiInfo and f.poiInfo.nodeID then
        ctx.flights[f.poiInfo.nodeID]=true
    elseif f.marker=="dock" and f.cluster and travel[f.cluster.kind]=="boats" and mod.ExternalPinWorld then
        local x,y=mod.ExternalPinWorld(f)
        if x then ctx.docks[#ctx.docks+1]={x,y,f.cluster.kind} end
    end
end
local function syncTravel(ctx)
    local s=ns.MapStitch
    if not s or not s.GetPinSet then return end
    local previous=mod.externalFlights or empty
    local flightsChanged,docksChanged=false,false
    for id in pairs(previous) do if not ctx.flights[id] then flightsChanged=true break end end
    for id in pairs(ctx.flights) do if not previous[id] then flightsChanged=true break end end
    mod.externalFlights=ctx.flights
    for _,key in ipairs({"flight","boats","zeppelins"}) do
        local set=s.GetPinSet(key)
        for _,pin in ipairs(set and set.pins or empty) do
            local twin
            if key=="flight" then twin=ctx.flights[pin.node]
            elseif pin.u and pin.v then
                for _,dock in ipairs(ctx.docks) do
                    if dock[3]==pin.kind and (dock[1]-pin.u)^2+(dock[2]-pin.v)^2<=0.002^2 then twin=true break end
                end
            end
            if pin.externalTwin~=twin then
                pin.externalTwin=twin
                if key=="flight" then flightsChanged=true else docksChanged=true end
            end
        end
    end
    if docksChanged and s.RefreshFound then s.RefreshFound() end
    if flightsChanged then
        if mod.RefreshFlightsFound then mod.RefreshFlightsFound() end
        if mod.RefreshNativeMapIcons then mod.RefreshNativeMapIcons() end
    end
end

local function inspect(f,ctx,depth,source)
    if ctx.exclude[f] or not editable(f) or not f:IsShown() then return end
    local template = f.pinTemplate
    if skip[template] or (type(template) == "string" and template:find("HereBeDragons",1,true)) then return end
    local w,h = f:GetWidth(),f:GetHeight()
    if (f.marker == "flight" or f.marker == "stop") and f.view and f.view.pools
        and f.view.pools.ShortestPathForeverGoalPinTemplate then routeView = f.view end
    local name = poolSource(f,ctx) or owner(f) or source
    if f.pool and f.view and f.marker and type(f.pool)=="table" and f.pool.view==f.view and f.view.marks then name=spf end
    if name == addonName or name == "Questie" then return end
    if w > 0 and h > 0 and w <= 160 and h <= 160 then
        if not name and (not f.GetNumRegions or f:GetNumRegions() > 0) then
            for _,tex in ipairs({f:GetRegions()}) do
                if tex:IsObjectType("Texture") and tex:IsShown() then
                    name = asset(tex) or owner(tex)
                    if name then break end
                    if not template and (not f.GetName or not f:GetName()) then name = generic end
                end
            end
        end
        if name then
            manage(f,name,ctx.seen)
            if name==spf then collectTravel(f,ctx) end
            return
        end
    else
        -- Large and zero-size containers can carry small, individually drawn textures.
        regions(ctx,f,name)
    end
    if f:GetNumChildren() > 0 then enqueue(ctx,f,depth+1,name) end
end

local libraryPositions = setmetatable({}, {__mode="k"})
local hbdSources = setmetatable({},{__mode="k"})
-- An offscreen library pin can first enter view mid-pan, before a native
-- holder exists. Reuse the registry owner without rescanning on each frame.
function mod.StyleMovingMarker(icon)
    if InCombatLockdown() or not editable(icon) then return end
    local name = record(hbdSources[icon] or owner(icon) or "HereBeDragons")
    if not name then return end
    local opacity, size = prefs(name)
    local entry = markerType(icon,name)
    size = size * worldGroupSize(entry) * (entry and entry.size or 1) * (ns.MapStitch.MarkerFactor and ns.MapStitch.MarkerFactor("external") or 1)
    if entry and entry.hidden then opacity=0 end
    if opacity == 1 and size == 1 and not adjusted[icon] then return end
    local t = adjusted[icon] or {}
    adjusted[icon] = t
    change(icon,t,"alpha",icon.GetAlpha,icon.SetAlpha,opacity ~= 1 and opacity or nil)
    t.sizing = true
    scaleAtCenter(icon,t,size)
    t.sizing = nil
    local mouse
    if opacity == 0 then mouse=false end
    change(icon,t,"mouse",icon.IsMouseEnabled,icon.EnableMouse,mouse)
end

local function inspectLibrary(icon,ctx,refs)
    if editable(icon) and icon.IsVisible and icon:IsVisible() then
        manage(icon,refs[icon] or owner(icon) or "HereBeDragons",ctx.seen)
    end
end
local function hbd(ctx)
    for key,lib in pairs(mod.OwnPinLibs and mod.OwnPinLibs() or {}) do
        if key ~= mod.QUESTIE_MODULE and key ~= "HereBeDragonsQuestie-Pins-2.0" then
            local refs = {}
            for ref, icons in pairs(lib.worldmapPinRegistry or {}) do
                local label = type(ref) == "string" and ref or type(ref) == "table" and (ref.addonName or ref.name)
                if type(icons) == "table" and type(label) == "string" then
                    for icon in pairs(icons) do refs[icon] = label end
                end
            end
            local icons = {}
            for icon,data in pairs(lib.worldmapPins or {}) do
                libraryPositions[icon] = data
                ctx.exclude[icon] = true
                hbdSources[icon] = refs[icon]
                icons[#icons+1] = icon
            end
            if #icons > 0 then ctx.queue[#ctx.queue+1]={items=icons,at=1,refs=refs} end
        end
    end
end

local function beginScan(canvas)
    scanId = scanId + 1
    local ctx = {canvas=canvas,id=scanId,flights={},docks={},seen={},exclude={},views={},poolOwners={},queue={},index=1}
    if canvas then
        local root,pins,chart = ns.MapStitch.Roots()
        ctx.exclude[root or false],ctx.exclude[pins or false],ctx.exclude[chart or false] = true,true,true
        pcall(hbd,ctx)
        -- Some canvas implementations expose a different content root via
        -- GetCanvas. Do not walk the surrounding map window or its toolbar.
        if watchedMap and watchedMap.GetCanvas then
            local ok,alt = pcall(watchedMap.GetCanvas,watchedMap)
            if ok and alt and alt ~= canvas and alt ~= watchedMap and alt ~= watchedMap.ScrollContainer
                and not ctx.exclude[alt] and editable(alt) then
                ctx.exclude[alt],ctx.exclude[canvas] = true,true
                pcall(enqueue,ctx,alt,1)
                pcall(regions,ctx,alt)
            end
        end
        enqueue(ctx,canvas,1)
        regions(ctx,canvas)
    end
    return ctx
end
local function advance(ctx,limit,ms)
    local start = ms and debugprofilestop and debugprofilestop()
    local count = 0
    while ctx.index <= #ctx.queue do
        local q = ctx.queue[ctx.index]
        local f = q.items[q.at]
        if q.refs then pcall(inspectLibrary,f,ctx,q.refs)
        elseif q.art then pcall(inspectArt,f,ctx,q.source)
        else pcall(inspect,f,ctx,q.depth,q.source) end
        q.at = q.at+1
        if q.at > #q.items then
            ctx.queue[ctx.index] = false
            ctx.index = ctx.index+1
        end
        count = count+1
        if limit and (count >= limit or (start and count%8 == 0 and debugprofilestop()-start >= ms)) then return false end
    end
    if ctx.canvas and styleAwayRares then pcall(styleAwayRares) end
    syncTravel(ctx)
    -- Do not release unseen pins until a complete sweep has finished.
    -- A pooled frame can reappear after this sweep already passed its slot.
    if mod.RefreshWorldCopies then mod.RefreshWorldCopies() end
    for f,t in pairs(adjusted) do
        if not ctx.seen[f] and (t.redrawn or 0) < ctx.id then pcall(release,f) end
    end
    return true
end
function mod.ScanExternalMarkers(canvas)
    if InCombatLockdown() then return end
    advance(beginScan(canvas))
    if canvas then syncBadge() else setBadge(nil) routeView = nil end
end

-- RareScanner 1.60.1.23 uses a private canvas and clears its entire pool on
-- MapSet. Keep the filtered records for visible zones across those switches.
-- Only the display frame is projected. The POI is still in its original zone
-- for RareScanner's tooltip, waypoint, search, group and filter handlers.
local function BindRareFloor(pin)
    if not ns.BindTerrainPin then return end
    local p = pin.POI
    if pin.terrainTarget and pin.terrainTarget.poi == p and p
        and p.x == pin.terrainTarget.px and p.y == pin.terrainTarget.py and p.mapID == pin.terrainTarget.map then return end
    if pin.terrainTarget then pin:ReleaseServiceFloor() end
    if not p or not p.mapID or not p.entityID then return end
    local x, y = tonumber(p.x), tonumber(p.y)
    if not x or not y then return end
    ns.BindTerrainPin(pin, p.mapID, x > 1 and x / 10000 or x, y > 1 and y / 10000 or y, true, p)
    local t = pin.terrainTarget
    if t then t.px, t.py, t.map = p.x, p.y, p.mapID end
end

local function watchRareScanner(map, driver)
    local S = ns.MapStitch
    if ns.Client ~= "Forever" or not S or not S.viewHooks or not mod.PinView or not hooksecurefunc then return end
    local entity, group = "RSEntityPinTemplate", "RSGroupPinTemplate"
    local overlay, guide = "RSOverlayTemplate", "RSGuideTemplate"
    local provider, rs, query, zones, host
    local cache, active, owners, children = {}, {}, {}, {}
    local dirty, pending, childDirty, delay = true, false, false, 0
    local function noop() end

    -- Collect the provider's filtered, grouped POIs without clearing its live
    -- pins, changing its map ID, or running its search and overlay animations.
    local sink = {ShowSearchAnim = {Play = noop}, ShowOverlay = noop}
    local request = {RemoveAllData = noop, ShowGuideLayer = noop, IsShown = function() return false end}
    function request:GetMap() return self end
    function request:GetMapFrame() return self end
    function request:GetMapID() return self.zone end
    function request:AcquirePin(template, poi)
        if template == entity or template == group then
            self.rows[#self.rows + 1] = {template, poi}
        end
        return sink
    end

    local function style(pin)
        if not editable(pin) then return end
        BindRareFloor(pin)
        apply(pin, "RareScanner")
        if adjusted[pin] then adjusted[pin].redrawn = scanId end
    end
    local function project(pin, zone)
        -- OnAcquired has already normalized RareScanner's 0..10000 coordinates.
        -- Project afterwards since valid host offsets can lie outside [0, 1].
        if type(pin.x) ~= "number" or type(pin.y) ~= "number" then return end
        pin.x, pin.y = mod.FromWorld(host, mod.ToWorld(zone, pin.x, pin.y))
        pin:ApplyCurrentPosition()
        style(pin)
    end

    local function drop(zone)
        for pin, parent in pairs(children) do
            if owners[parent] == zone then
                children[pin] = nil
                if pin.pin == parent and pin:IsShown() then rs:RemovePin(pin) end
            end
        end
        for pin, poi in pairs(active[zone]) do
            owners[pin] = nil
            if pin.POI == poi and pin:IsShown() then rs:RemovePin(pin) end
        end
        active[zone] = nil
    end
    local function clear()
        for zone in pairs(active) do drop(zone) end
        cache, host, dirty, pending = {}, nil, true, false
    end

    local function draw(zone, rows)
        local pins = {}
        active[zone] = pins
        for _, row in ipairs(rows) do
            local pin = rs:AcquirePin(row[1], row[2], provider)
            pins[pin], owners[pin] = row[2], zone
            project(pin, zone)
        end
    end

    -- RareScanner owns a separate canvas that a normal sweep can miss.
    styleAwayRares = function()
        if not rs or not rs.dataProviders[provider] or mod.IsStitched() or not markerMap()
            or rs:GetMapID() ~= map:GetMapID() or mod.OwnViewOn() or InCombatLockdown() then return end
        for _, template in ipairs({entity, group}) do
            for pin in rs:EnumeratePinsByTemplate(template) do
                if pin.POI then style(pin) end
            end
        end
    end

    local function native()
        -- RefreshAllData releases all four templates before it draws. Never
        -- release a second time, as those frames may now belong to a new POI.
        active, owners, children = {}, {}, {}
        local id = rs:GetMapID()
        if host == id then cache = {} end -- same zone refresh means new data or filters
        host, dirty, delay = id, true, 0
        if not map:IsShown() or not mod.IsStitched() or mod.OwnViewOn() or InCombatLockdown() then
            cache, host = {}, nil
            if map:IsShown() then styleAwayRares() end
            return
        end
        local rows = {}
        for _, template in ipairs({entity, group}) do
            for pin in rs:EnumeratePinsByTemplate(template) do
                if pin.POI then
                    rows[#rows + 1] = {template, pin.POI}
                    style(pin)
                end
            end
        end
        if zones[id] then cache[id] = rows end
    end

    local update
    local function bind()
        local dp = _G.RareScannerDataProviderMixin
        if not dp or not dp.GetMap or not dp.RefreshAllData then return end
        local world = dp:GetMap()
        if not world or not world.dataProviders or not world.dataProviders[dp] or not world.AcquirePin
            or not world.RemoveAllPinsByTemplate or not world.RemovePin
            or not world.EnumeratePinsByTemplate or not world.GetMapID then return end
        provider, rs, query = dp, world, dp.RefreshAllData
        hooksecurefunc(dp, "RefreshAllData", function(self)
            if self == provider then
                if pcall(native) and map:IsShown() then pcall(update, 0) end
            end
        end)
        hooksecurefunc(rs, "AcquirePin", function(_, template)
            if template == overlay or template == guide then childDirty = true end
        end)
        hooksecurefunc(rs, "RemovePin", function(_, pin)
            children[pin] = nil
            if pin.terrainTarget then pin:ReleaseServiceFloor() end
        end)
        hooksecurefunc(rs, "RemoveAllPinsByTemplate", function(_, template)
            if template == overlay or template == guide then
                for pin in pairs(children) do
                    if pin.pinTemplate == template then children[pin] = nil end
                end
            end
        end)
        zones = {}
        for _, info in ipairs(C_Map.GetMapChildrenInfo(S.WORLD, Enum.UIMapType.Zone, true) or {}) do
            local id = info.mapID
            local l, r, t, b = S.Rect(id)
            if l and S.Stitched(id) and not (ns.MapCityZones and ns.MapCityZones[id]) then
                zones[id] = {l, r, t, b}
            end
        end
        native()
    end

    update = function(dt)
        if InCombatLockdown() or mod.OwnViewOn() then dirty = true return end
        delay = delay - dt
        if not provider then
            if delay > 0 or not markerMap() then return end
            delay = 1
            bind()
            if not provider then return end
        end
        if not mod.IsStitched() or not rs.dataProviders[provider] then
            if host then clear() end
            return
        end
        if not host then native() end
        if not pending and not childDirty and (not dirty or delay > 0) then return end
        if host ~= map:GetMapID() or not S.Rect(host) then return end
        if childDirty then
            childDirty = false
            for _, template in ipairs({overlay, guide}) do
                for pin in rs:EnumeratePinsByTemplate(template) do
                    local zone = owners[pin.pin]
                    if zone and not children[pin] then
                        children[pin] = pin.pin
                        project(pin, zone)
                    end
                end
            end
        end
        if not pending and (not dirty or delay > 0) then return end
        local u, v, hu, hv = mod.PinView()
        if not u or hu <= 0 or hv <= 0 then return end
        dirty, pending, delay = false, false, .08
        -- A small margin preloads the next zone while panning. Reuse all
        -- visible cached rows immediately, query at most one new zone per tick.
        local nextZone, best
        for id, rect in pairs(zones) do
            local l, r, t, b = unpack(rect)
            if id ~= host and l < u + hu*1.08 and r > u - hu*1.08 and t < v + hv*1.08 and b > v - hv*1.08 then
                if not active[id] then
                    if cache[id] then
                        draw(id, cache[id])
                    else
                        local distance = ((l+r)*.5-u)^2 + ((t+b)*.5-v)^2
                        if not best or distance < best then nextZone, best = id, distance end
                    end
                end
            elseif id ~= host then
                if active[id] then drop(id) end
                cache[id] = nil
            end
        end
        if nextZone then
            request.zone, request.rows = nextZone, {}
            local ok = pcall(query, request)
            cache[nextZone] = ok and request.rows or {}
            request.rows = nil
            draw(nextZone, cache[nextZone])
            pending = true
        end
    end
    S.viewHooks[#S.viewHooks+1] = function() dirty = true end
    map:HookScript("OnHide", function()
        cache, active, owners, children, host = {}, {}, {}, {}, nil
    end)
    driver:HookScript("OnUpdate", function(_, dt)
        local ok = pcall(update, dt)
        if not ok then delay, pending, dirty = 1, false, true end
    end)
end

function mod.WatchExternalMarkers(map,canvas,refresh)
    watchedMap, watchedCanvas = map, canvas
    local driver = CreateFrame("Frame",nil,map)
    local elapsed, job, dirty, lastMap = 0, nil, true
    local badgeTime = 0
    local function invalidate() dirty = true end
    local function reset() job,dirty,elapsed = nil,true,10 end
    if hooksecurefunc then
        for _,key in ipairs({"AcquirePin","RemovePin","RemoveAllPinsByTemplate","AddDataProvider"}) do
            if map[key] then hooksecurefunc(map,key,invalidate) end
        end
    end
    driver:SetScript("OnUpdate",function(_,dt)
        if InCombatLockdown() or mod.OwnViewOn() then reset() return end
        if not markerMap() then
            if routeView or next(adjusted) then mod.ScanExternalMarkers(nil) end
            reset()
            return
        end
        if routeView then
            badgeTime = badgeTime+dt
            if badgeTime >= .08 then badgeTime = 0 syncBadge() end
        end
        local id = map:GetMapID()
        if lastMap ~= id then lastMap = id reset() end
        elapsed = elapsed+dt
        -- Neither movement state can start a sweep before this point.
        if not job and elapsed < (dirty and .12 or 1.5) then return end
        local moving = mod.Zooming() or (mod.LivePanning and mod.LivePanning())
        if not job then
            -- Cool down from the END of a sweep. Acquiring hundreds of
            -- pooled pins in one zoom must not keep the scanner running.
            -- Active markers already have redraw hooks. Don't enumerate the
            -- entire canvas during ordinary wheel motion just to poll for changes.
            if moving and not dirty and elapsed < 4 then return end
            local delay = dirty and (moving and .75 or .12) or 1.5
            if elapsed < delay then return end
            dirty,elapsed = false,0
            job = beginScan(canvas)
        end
        if advance(job,moving and 40 or 80,moving and .22 or .5) then
            job,elapsed = nil,0
        end
    end)
    watchRareScanner(map, driver)
    map:HookScript("OnShow",reset)
    map:HookScript("OnHide",function()
        reset()
        ns.OutOfCombat("ExternalMarkerCleanup",function() if not map:IsShown() then mod.ScanExternalMarkers(nil) end end)
    end)
    mod.DiscoverMapIcons = function()
        if map:IsShown() and markerMap() and not InCombatLockdown() and not mod.OwnViewOn() then
            reset()
            mod.ScanExternalMarkers(canvas)
            dirty,elapsed,lastMap = false,0,map:GetMapID()
        end
    end
    mod.RefreshExternalMarkers = function()
        ns.OutOfCombat("ExternalMarkerRefresh",function()
            reset()
            if not mod.OwnViewOn() then
                mod.ScanExternalMarkers(map:IsShown() and markerMap() and canvas or nil)
                dirty,elapsed,lastMap = false,0,map:GetMapID()
            end
            refresh()
        end)
    end
end

local function changed()
    if mod.RefreshExternalMarkers then mod.RefreshExternalMarkers() end
end

-- Minimap pins do not use the world canvas. Keep their artwork multipliers in
-- the same profile as quest pins, independent of both world size and visibility.
local rare = "RareScanner"
local transport = {boat=true, zeppelin=true, tram=true, portal=true, lift=true, airship=true}
local function miniKey(name, id)
    return "addon:" .. (id or name)
end

local function miniFactor(name, key)
    local icons = ns.MapIcons
    return icons.Size(true) * icons.Size(true, miniKey(name)) * (key and icons.Size(true, key) or 1)
end

local function sourceHidden(name)
    local settings = mod.db.externalMarkers and mod.db.externalMarkers[name]
    return settings and settings.miniHidden
end

local function sourceControl(name)
    local function visible() return not sourceHidden(name) end
    return {get=visible, storedVisible=visible, set=function(_, shown)
        local db = mod.db
        db.externalMarkers = db.externalMarkers or {}
        local settings = db.externalMarkers[name] or {}
        db.externalMarkers[name] = settings
        settings.miniHidden = not shown
        mod.RefreshMinimapMarkers(miniKey(name))
    end}
end

local flightKey = spf .. ":flight"
local flightSizeKey = miniKey(spf, flightKey)
local function flightAvailable()
    return ns.Client == "Forever" and _G.ShortestPathForever and mod.DrawFlightMinimap ~= nil
end

local function flightUnblocked()
    return not ns.MapIcons.MinimapServiceVisible("Flight Master")
end

function mod.RefreshFlightMinimap()
    if not (flightAvailable() and mod.db and mod.char and Questie and Questie.db and Questie.db.profile) then return end
    ns.OutOfCombat(flightSizeKey, function()
        local e = catalog()[flightKey]
        local shown = not sourceHidden(spf) and not (e and e.miniHidden) and flightUnblocked()
        mod.DrawFlightMinimap(mod.QuestieModule(), shown and 16 * miniFactor(spf, flightSizeKey))
    end)
end

local function flightControl(e)
    return {
        preview = {atlas = UnitFactionGroup("player") == "Horde" and "taxinode_horde" or "taxinode_alliance"},
        enabled = flightUnblocked,
        get = function() return not e.miniHidden and flightUnblocked() end,
        storedVisible = function() return not e.miniHidden end,
        set = function(_, shown)
            e.miniHidden = not shown
            mod.RefreshFlightMinimap()
        end,
    }
end

-- Leave placement and Show/Hide to the owner. Restore the original alpha
-- and mouse state when a pooled frame changes to a visible style.
local mutedMini = setmetatable({}, {__mode="k"})
local function minimapVisibility(pin, hidden)
    local state = mutedMini[pin]
    if not hidden and not state then return end
    state = state or {}
    local mouse
    if hidden then mouse = false end
    change(pin,state,"alpha",pin.GetAlpha,pin.SetAlpha,hidden and 0 or nil)
    changeMouse(pin,state,mouse)
    mutedMini[pin] = hidden and state or nil
end

local function markerControl(e, key)
    local function visible() return not e.miniHidden end
    return {get=visible, storedVisible=visible, set=function(_, shown)
        e.miniHidden = not shown
        mod.RefreshMinimapMarkers(key)
    end}
end

local rareSizes = setmetatable({}, {__mode="k"})
local function rareOwner(ref)
    return type(ref) == "table" and ref.RefreshEntityState and ref.RemoveAllOverlays and ref.AddGuide
end

local function styleRare(pin)
    if not pin or not editable(pin) or not pin.POI then return end
    BindRareFloor(pin)
    local tex = pin.Texture
    if not tex or not tex.GetSize or not tex.SetSize then return end
    -- Read the current crop, even on hidden pooled pins. RefreshEntityState
    -- can repaint the texture without replacing pin.POI.
    local key, entry
    if tex.GetTexCoord then
        local left, top, _, bottom, right = tex:GetTexCoord()
        local cell, label = rareCell({left, right, top, bottom})
        if cell then
            entry = remember(rare, cell, label, nil, nil, rareSheet, {left, right, top, bottom})
            key = miniKey(rare, rare .. ":" .. cell)
        end
    end
    local group = entry and rareGroup(catalogIDs[entry])
    local hidden = group and (mod.db.rareMiniHidden or {})[group]
    minimapVisibility(pin, sourceHidden(rare) or hidden or (entry and entry.miniHidden))
    local factor = miniFactor(rare, key)
    if group then factor = factor * ns.MapIcons.Size(true,"addon:RareScanner:group:"..group) end
    -- RareScanner sets its own Texture scale on every acquisition. Change
    -- dimensions instead, preserving that scale, the hit frame and its anchor.
    local width, height = tex:GetSize()
    local base = rareSizes[tex]
    if base and (width ~= base.appliedW or height ~= base.appliedH) then base = nil end
    if not base and (factor == 1 or width <= 0 or height <= 0) then return end
    base = base or {width=width, height=height}
    local w, h = base.width * factor, base.height * factor
    if not base.factor or base.factor ~= factor then
        tex:SetSize(w, h)
        base.appliedW, base.appliedH = tex:GetSize()
        base.factor = factor
    end
    rareSizes[tex] = factor ~= 1 and base or nil
end

-- Use the same artwork identity on both surfaces. Keep dimensions separate
-- from scale so HereBeDragons can continue to position the frame by its center.
local dimensions = setmetatable({}, {__mode="k"})
function mod.SizeMarkerFrame(pin, factor)
    if not pin.GetSize or not pin.SetSize then return end
    local saved = dimensions[pin]
    if factor == 1 and not saved then return end
    local w,h = pin:GetSize()
    if not w or not h or w <= 0 or h <= 0 then return end
    -- Providers can reset a recycled frame to the same base size between scans.
    if saved and saved.w == w and saved.h == h then
        if saved.factor == factor then return end
        w,h = saved.x,saved.y
    end
    pin:SetSize(w*factor,h*factor)
    local a,b = pin:GetSize()
    dimensions[pin] = factor ~= 1 and {x=w,y=h,w=a,h=b,factor=factor} or nil
end

local miniRecords = setmetatable({}, {__mode="k"})
local worldCopies, copySet = {},nil
function mod.RefreshWorldCopies()
    if not watchedMap or not watchedMap:IsShown() or InCombatLockdown() then return end
    if not mod.IsStitched() then
        for original,pin in pairs(worldCopies) do
            ns.MapStitch.RemovePin(copySet,pin)
            worldCopies[original]=nil
        end
        return
    end
    if not next(worldCopies) and not next(miniRecords) then return end
    local S = ns.MapStitch
    local keep = {}
    for original,rec in pairs(miniRecords) do
        local entry = rec.entry
        local pos = rec.lib.minimapPins and rec.lib.minimapPins[original]
        if pos and entry.projectWorld and not entry.onWorld and not entry.hidden and pos.instanceID and pos.x and pos.y then
            local opacity,size = prefs(entry.source)
            local u,v = S.FromYards(pos.instanceID,pos.y,pos.x)
            local file = entry.file or previews[entry]
            if u and v and opacity>0 and (entry.atlas or file) then
                copySet = copySet or S.PinSet("addonCopies",0,2)
                local pin = worldCopies[original]
                if pin and pin.data ~= entry then S.RemovePin(copySet,pin) pin=nil end
                if not pin then
                    pin=S.AddPin(copySet,u,v,{atlas=entry.atlas,texture=file,coords=entry.crop,size=16},entry)
                    pin:EnableMouse(false)
                    worldCopies[original]=pin
                else S.MovePin(copySet,pin,u,v) end
                pin:SetAlpha(opacity)
                pin:SetSize(16*size*(entry.size or 1),16*size*(entry.size or 1))
                keep[original]=true
            end
        end
    end
    for original,pin in pairs(worldCopies) do
        if not keep[original] then S.RemovePin(copySet,pin) worldCopies[original]=nil end
    end
end

local function styleRegistered(lib,ref, pin)
    if not pin or not editable(pin) then return end
    miniRecords[pin]=nil
    if rareOwner(ref) then return styleRare(pin) end
    local name = type(ref) == "string" and ref or type(ref) == "table" and (ref.addonName or ref.name)
    name = record(name or owner(pin) or "HereBeDragons")
    if not name then return end
    local entry = markerType(pin,name)
    local id = entry and catalogIDs[entry]
    if entry then
        entry.onMinimap = true
        if lib.minimapPins and lib.minimapPins[pin] then
            miniRecords[pin]={entry=entry,lib=lib}
            entry.canProjectWorld=true
        end
    end
    minimapVisibility(pin, sourceHidden(name) or (entry and entry.miniHidden))
    mod.SizeMarkerFrame(pin, miniFactor(name, id and miniKey(name,id)))
end

-- Direct minimap providers sometimes bypass the pins library. Only accept
-- small positioned markers with a known owner, never toolbar/launcher buttons.
local registered = setmetatable({}, {__mode="k"})
local function inspectMinimapPin(pin)
    if registered[pin] or pin.POI or pin.omIconKey or pin.questId or pin.questID or not editable(pin) then return end
    if not ((pin.mapX and pin.mapY) or (pin.uiMapID and pin.x and pin.y)) then return end
    if not pin.GetWidth or not pin:IsShown() then return end
    local width, saved = pin:GetWidth(), dimensions[pin]
    if width > 160 and (not saved or saved.w ~= width) then return end
    local name = owner(pin)
    if not name or name == spf or name == rare then return end
    styleRegistered(empty,name,pin)
end

local function scanDirectPins()
    local host = _G.Minimap
    if host and host.GetChildren then
        for _,pin in ipairs({host:GetChildren()}) do pcall(inspectMinimapPin,pin) end
    end
end

local hookedPins = setmetatable({}, {__mode="k"})
local function refreshRegistered()
    local function scan(pins)
        if not pins or not pins.minimapPinRegistry then return end
        if not hookedPins[pins] and hooksecurefunc and pins.AddMinimapIconWorld then
            hookedPins[pins] = true
            hooksecurefunc(pins, "AddMinimapIconWorld", function(_, ref, pin)
                registered[pin]=true
                if InCombatLockdown() then ns.OutOfCombat("registeredMinimapPins", refreshRegistered)
                else pcall(styleRegistered,pins,ref,pin) end
            end)
        end
        for ref, entries in pairs(pins.minimapPinRegistry) do
            if type(entries) == "table" then
                for pin in pairs(entries) do registered[pin]=true pcall(styleRegistered,pins,ref,pin) end
            end
        end
    end
    local primary = Library("HereBeDragons-Pins-2.0")
    scan(primary)
    for key,lib in pairs(mod.OwnPinLibs and mod.OwnPinLibs() or {}) do
        if lib ~= primary and key ~= mod.QUESTIE_MODULE and key ~= "HereBeDragonsQuestie-Pins-2.0" then scan(lib) end
    end
    scanDirectPins()
end

-- Shortest Path pools transport and town pins together. Its renderer sizes
-- textures directly, so scaling just their art also preserves map offsets.
local spfStyles = setmetatable({}, {__mode="k"})
local ticker
local function adjustTransport(tex, factor)
    local state = spfStyles[tex]
    if factor == 1 and not state then return end
    state = state or {}
    change(tex, state, "scale", tex.GetScale, tex.SetScale, factor ~= 1 and factor or nil)
    spfStyles[tex] = state.scale and state or nil
end

local function refreshTransport()
    local host = _G.ShortestPathForeverMinimapPins
    if not host or not editable(host) or InCombatLockdown() then return end
    local base = miniFactor(spf)
    for _, pin in ipairs({host:GetChildren()}) do
        if editable(pin) and pin.Texture and pin.HighlightTexture then
            local entry = pin.entry
            if ns.BindTerrainWorld and (pin.terrainTarget and pin.terrainTarget.entry) ~= entry then
                if pin.terrainTarget then pin:ReleaseServiceFloor() end
                if entry then
                    ns.BindTerrainWorld(pin, entry.map, entry.x, entry.y, entry.service ~= nil)
                    if pin.terrainTarget then pin.terrainTarget.entry = entry end
                end
            end
            local kind = entry and entry.kind
            local key = transport[kind] and miniKey(spf, spf .. ":" .. kind)
            local marker = key and catalog()[spf .. ":" .. kind]
            if not key and entry and entry.service then
                marker = markerType(pin,spf)
                if marker and catalogIDs[marker] then
                    marker.onMinimap = true
                    key = miniKey(spf,catalogIDs[marker])
                end
            end
            minimapVisibility(pin, sourceHidden(spf) or (marker and marker.miniHidden))
            local factor = key and base * ns.MapIcons.Size(true, key) or base
            adjustTransport(pin.Texture, factor)
            adjustTransport(pin.HighlightTexture, factor)
        end
    end
end

-- Only project markers that have actual world coordinates. These copies are
-- opt-in, and disappear when an addon starts supplying its own minimap art.
local observed = setmetatable({}, {__mode="k"})
local nativeKeys = {}
local projected, projectionTimer = {}, nil
local stitched = {dungeons=true,boats=true,zeppelins=true,userpins=true,waypoint=true,
    corpse=true,ping=true,friends=true,group=true,explore=true,exploreCount=true}

local function projectable(pin, key, entry, u, v)
    observed[pin] = nil
    if not u or not v or (ns.Safe and not ns.Safe.Finite(u,v)) then return end
    local atlas,file,crop = art(pin.Texture or pin.Icon or pin.icon or pin.texture or pin)
    if not atlas and not file and entry then atlas,file,crop = entry.atlas,entry.file or previews[entry],entry.crop end
    if not atlas and not file and pin.GetRegions then
        for _,r in ipairs({pin:GetRegions()}) do
            if r.GetTexture and (not r.GetDrawLayer or r:GetDrawLayer() ~= "HIGHLIGHT") then
                atlas,file,crop = art(r)
                if atlas or file then break end
            end
        end
    end
    if not atlas and not file then return end
    observed[pin] = {key=key, entry=entry, u=u,v=v, look={atlas=atlas,texture=file,coords=crop}}
    if entry then entry.canProject = true end
end

local function markerPosition(pin)
    local pos = libraryPositions[pin]
    if type(pos)=="table" and pos.instanceID and pos.x and pos.y then
        return ns.MapStitch.FromYards(pos.instanceID,pos.y,pos.x)
    end
    if pin.view and pin.view.mapID and pin.mapX and pin.mapY then
        return mod.ToWorld(pin.view.mapID,pin.mapX,pin.mapY)
    end
    if mod.ExternalPinWorld then
        local u,v = mod.ExternalPinWorld(pin)
        if u and v then return u,v end
    end
    -- Anonymous texture regions can still be located on the map canvas.
    local c = watchedCanvas
    if not c or not watchedMap or not pin.GetCenter or not c.GetLeft then return end
    local x,y = pin:GetCenter()
    if not x or not y or not c:GetLeft() or not c:GetTop() or c:GetWidth()<=0 or c:GetHeight()<=0 then return end
    local scale = pin:GetEffectiveScale()/c:GetEffectiveScale()
    local a,b = (x*scale-c:GetLeft())/c:GetWidth(),(c:GetTop()-y*scale)/c:GetHeight()
    if a>=0 and a<=1 and b>=0 and b<=1 then return mod.ToWorld(watchedMap:GetMapID(),a,b) end
end

function mod.ObserveWorldMarker(pin,entry)
    observed[pin] = nil
    local id = catalogIDs[entry]
    if not id or entry.onMinimap or id == flightKey or id:match("^RareScanner:cell:")
        or transport[id:match("^ShortestPathForever:(.+)$")] then return end
    local ok,u,v = pcall(markerPosition,pin)
    if ok and u and v then projectable(pin,miniKey(entry.source,id),entry,u,v) end
end

function mod.NativeMarkerStyle(pin,kind,u,v)
    if not editable(pin) then return end
    observed[pin] = nil
    local key = kind == "icons" and "dungeons" or kind
    if kind == "questAreas" or kind == "active" or kind == "offer" then return end
    if pin.pinTemplate and pin.pinTemplate:find("Blob") then return end
    mod.SizeMarkerFrame(pin,ns.MapIcons.Size(false,key))
    if not stitched[key] and kind ~= "flight" then
        projectable(pin,key,nil,u,v)
    end
end

local function drawProjected()
    if InCombatLockdown() then return end
    local S = ns.MapStitch
    local hbd = mod.QuestieModule and mod.QuestieModule()
    if not hbd or not hbd.AddMinimapIconWorld or not S or not S.ToYards then return end
    local px,py,_,cont = UnitPosition("player")
    if ns.Safe and not ns.Safe.Finite(px,py) then px,py=nil,nil end
    local used = 0
    local function place(u,v,look,factor,count)
        if not px or not py or not cont or not look or not u or not v then return end
        local x,y = S.ToYards(cont,u,v)
        if not x or not y or math.abs(x-px)>600 or math.abs(y-py)>600 then return end
        used = used+1
        local pin = projected[used]
        if not pin then
            pin = CreateFrame("Frame",nil,hbd.Minimap)
            pin.Icon = pin:CreateTexture(nil,"ARTWORK")
            pin.Icon:SetAllPoints()
            projected[used] = pin
        end
        if pin.look ~= look then
            S.Look(pin.Icon,look)
            pin.look = look
        end
        if count and not pin.count then
            pin.count = pin:CreateFontString(nil,"OVERLAY","GameFontNormalSmall")
            pin.count:SetPoint("CENTER")
        end
        if pin.count then pin.count:SetText(count or "") pin.count:SetScale(factor) end
        local size = 16*factor
        pin:SetSize(size,size)
        if pin.x ~= x or pin.y ~= y or pin.cont ~= cont then
            hbd:AddMinimapIconWorld(projected,pin,cont,y,x,false)
            pin.x,pin.y,pin.cont = x,y,cont
        end
    end
    local enabled = mod.db.projectedMinimap or {}
    for key,on in pairs(enabled) do
        if on and S.GetPinSet then
            local factor = ns.MapIcons.Size(true)*ns.MapIcons.Size(true,"addon:BetterMap:"..key)
            local function drawSet(set)
                if not set then return end
                for _,pin in ipairs(set.pins) do
                    place(pin.u,pin.v,pin.look,factor,pin.omCount and pin.omCount:GetText())
                end
            end
            if key == "explore" then
                for id,set in pairs(S.PinSets()) do
                    if id:match("^explore%d+$") then drawSet(set) end
                end
            else drawSet(S.GetPinSet(key)) end
        end
    end
    for pin,data in pairs(observed) do
        local e = data.entry
        if e and e.projectMini and not e.onMinimap and not sourceHidden(e.source) then
            place(data.u,data.v,data.look,miniFactor(e.source,data.key))
        elseif not e and enabled[data.key] then
            place(data.u,data.v,data.look,ns.MapIcons.Size(true)*ns.MapIcons.Size(true,"addon:BetterMap:"..data.key))
        end
    end
    for i=used+1,#projected do
        local pin = projected[i]
        if pin.cont then hbd:RemoveMinimapIcon(projected,pin) pin.cont=nil end
    end
end

function mod.RefreshProjectedMarkers()
    local active = next(mod.db.projectedMinimap or {})
    if not active then
        for _,e in pairs(mod.db.markerCatalog or {}) do
            if e.projectMini and not e.onMinimap then active=true break end
        end
    end
    if active and not projectionTimer then projectionTimer=C_Timer.NewTicker(1,drawProjected)
    elseif not active and projectionTimer then projectionTimer:Cancel() projectionTimer=nil end
    if active or #projected>0 then drawProjected() end
end

local function projectionControl(key,entry)
    local function visible()
        if entry then return not not entry.projectMini end
        return not not (mod.db.projectedMinimap or {})[key]
    end
    return {get=visible, storedVisible=visible, projected=true, set=function(_,shown)
        if entry then entry.projectMini=shown entry.miniHidden=not shown
        else
            mod.db.projectedMinimap = mod.db.projectedMinimap or {}
            mod.db.projectedMinimap[key] = shown or nil
        end
        mod.RefreshProjectedMarkers()
    end}
end

function mod.RefreshMinimapMarkers(key)
    if not (ns.MapIcons and Questie and Questie.db and Questie.db.profile and mod.db) then return end
    ns.OutOfCombat(key or "addonMinimapSizes", function()
        local source = type(key) == "string" and key:match("^addon:([^:]+)")
        if source ~= spf then refreshRegistered() end
        mod.RefreshProjectedMarkers()
        if source == rare then return end
        if not key or key == miniKey(spf) or key == flightSizeKey then mod.RefreshFlightMinimap() end
        local custom = sourceHidden(spf) or miniFactor(spf) ~= 1
        for kind in pairs(transport) do
            local id = spf .. ":" .. kind
            local marker = catalog()[id]
            if (marker and marker.miniHidden) or ns.MapIcons.Size(true, miniKey(spf, id)) ~= 1 then custom = true break end
        end
        local host = _G.ShortestPathForeverMinimapPins
        if host and not custom then
            for id,e in pairs(catalog()) do
                if e.source == spf and e.onMinimap and (e.miniHidden or ns.MapIcons.Size(true,miniKey(spf,id)) ~= 1) then
                    custom = true break
                end
            end
        end
        local monitor = host and (custom or ns.BindTerrainWorld)
        if monitor or (host and (ticker or next(spfStyles))) then refreshTransport() end
        -- This pool reuses a marker for different destinations without a callback.
        if monitor and not ticker then
            ticker = C_Timer.NewTicker(0.25, function()
                if host:IsVisible() and host:GetNumChildren() > 0 then refreshTransport() end
            end)
        elseif ticker and not monitor then
            ticker:Cancel()
            ticker = nil
        end
    end)
end

local miniEvents = {}
ns.RegisterEvent(miniEvents, "PLAYER_ENTERING_WORLD", function() mod.RefreshMinimapMarkers() end)
ns.RegisterEvent(miniEvents, "ZONE_CHANGED_NEW_AREA", function()
    if mod.db and Questie and Questie.db and Questie.db.profile then ns.OutOfCombat("directMinimapMarkers",scanDirectPins) end
end)
-- Wait for Shortest Path's taxi scan. Closing the world map also picks up
-- discoveries the player changed there by hand.
local function afterFlightChange()
    if flightAvailable() then C_Timer.After(0, mod.RefreshFlightMinimap) end
end
ns.RegisterEvent(miniEvents, "TAXIMAP_OPENED", afterFlightChange)
ns.RegisterEvent(miniEvents, "TAXI_NODE_STATUS_CHANGED", afterFlightChange)
ns.RegisterEvent(miniEvents, "PLAYER_LOGIN", function()
    if WorldMapFrame then WorldMapFrame:HookScript("OnHide", afterFlightChange) end
end)
ns.RegisterEvent(miniEvents, "ADDON_LOADED", function(_, _, name)
    if name == spf or name == rare then C_Timer.After(0, mod.RefreshMinimapMarkers) end
end)

function mod.MinimapMarkerBase(key)
    local name = key:match("^addon:([^:]+)")
    if name ~= spf and name ~= rare then return end
    local factor = key == miniKey(name) and 1 or ns.MapIcons.Size(true, miniKey(name))
    if name == rare then
        local options = Options("RareScanner Map")
        local group = options and options.args and options.args.icons
        local scale = group and group.args and group.args.minimapscale
        return 32 * (scale and scale.get and scale.get() or 0.7) * factor
    end
    return 16 * factor
end

local function sourceControls(name)
    local function read() return mod.db.externalMarkers and mod.db.externalMarkers[name] or {} end
    local function write(key,value)
        local db = mod.db
        db.externalMarkers = db.externalMarkers or {}
        local p = read()
        db.externalMarkers[name] = p
        p[key] = value
        changed()
    end
    local key = miniKey(name)
    local function resetMini()
        if key and ns.MapIcons then ns.MapIcons.SetSize(true, key, 1) end
    end
    local function slider(key,title,order,min,max,step,default)
        return {type="slider",title=title,order=order,width="half",min=min,max=max,step=step,showValue=true,
            get=function() return read()[key] or default end,
            set=function(_,v,drag) if not drag then write(key,v) end end}
    end
    return {
        visible={type="checkbox",title="Show on world map",order=1,width="half",
            get=function() return not read().hidden end,set=function(_,v) write("hidden",not v) end},
        reset={type="button",btnLabel="Reset",order=2,width="half",func=function()
            if mod.db.externalMarkers then mod.db.externalMarkers[name]=nil end
            resetMini()
            changed()
        end},
        size=slider("size","World map size (%)",3,50,200,5,100),
        miniSize=key and {type="slider", title="Minimap size (%)", order=3.5, width="half",
            min=50, max=200, step=5, showValue=true,
            get=function() return math.floor(ns.MapIcons.Size(true, key)*100+0.5) end,
            set=function(_,v,drag)
                if not drag then ns.OutOfCombat(key, function() ns.MapIcons.SetSize(true, key, v/100) end) end
            end},
        opacity=slider("opacity","Opacity (percent)",4,10,100,5,100),
        priority=slider("priority","Draw priority (0 = automatic)",5,0,10,1,0),
    }
end
local function addSources(groups)
    if ns.Client ~= "Forever" then return end
    for _, name in ipairs({"RareScanner","ForeverFishing","ForeverDungeonJournal","SKTools","ShortestPathForever"}) do
        if C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(name) then record(name) end
    end
    for name in pairs(mod.db and mod.db.externalMarkers or {}) do record(name) end
    local names = {}
    for name in pairs(sources) do names[#names+1]=name end
    table.sort(names)
    groups.external = {type="container",order=-1000,title="World map markers",items={
        master={type="checkbox",order=1,width="half",title="Show addon markers",
            get=function() return not mod.db.hideExternalMarkers end,
            set=function(_,v) mod.db.hideExternalMarkers=not v changed() end},
        reset={type="button",order=2,width="half",btnLabel="Reset world map styles",
            func=function()
                for name,settings in pairs(mod.db.externalMarkers or {}) do
                    mod.db.externalMarkers[name] = settings.miniHidden and {miniHidden=true} or nil
                end
                mod.db.hideExternalMarkers=nil
                changed()
            end},
        hint={type="text",order=3,width="full",description="Open the map to discover sources, then return here. Higher priority draws above lower priority. Fixed artwork may ignore size or priority. Protected pins stay under their addon's control."}
    }}
    for index,name in ipairs(names) do
        AddGroup(groups,"source:"..name,name,-900+index,sourceControls(name))
    end
end


function ns.BuildOtherAddonIcons()
    local groups, gather, rare, registered = {}, {}, {}, {}
    local gatherOptions = Options("GM2/Minimap")
    AddToggle(gather, gatherOptions, "showWorldMapIcons", L["Gathering nodes (World Map)"])
    AddToggle(gather, gatherOptions, "showMinimapIcons", L["Gathering nodes (Minimap)"])
    AddGroup(groups, "gather", "GatherMate2", 1, gather)

    local rareOptions = Options("RareScanner Map")
    local rareTypes = rareOptions and rareOptions.args and rareOptions.args.icons
    local miniGroup = rareTypes and rareTypes.args and rareTypes.args.minimap and rareTypes or rareOptions
    AddToggle(rare, miniGroup, "minimap", L["RareScanner icons (Minimap)"])
    AddToggle(rare, rareTypes, "displayNpcIcons")
    AddToggle(rare, rareTypes, "displayContainerIcons")
    AddToggle(rare, rareTypes, "displayEventIcons")
    AddGroup(groups, "rare", "RareScanner", 2, rare)

    if ShortestPathAPI() then
        AddGroup(groups, "shortestPath", "Shortest Path", 3, {
            mapMarks = {
                type = "checkbox", title = L["Shortest Path map marks"], order = 1, width = "full",
                get = function() return not mod.db.hideShortestPathMarks end,
                set = function(_, shown)
                    mod.db.hideShortestPathMarks = not shown
                    ApplyShortestPath()
                end,
            },
        })
    end

    for order, row in ipairs(mod.ExtraMenuRows and mod.ExtraMenuRows(function(label, id, icon, get, set)
        return { label = label, id = id, icon = icon.texture, get = get, set = set }
    end) or {}) do
        if row.id then
            registered[row.id] = {
                type = "checkbox", title = { "%s", ("|T%s:18:18|t %s"):format(row.icon, row.label) },
                order = order, width = "half", get = row.get,
                sourceAddon = row.sourceAddon, sourceSection = row.sourceSection,
                set = function(_, shown) row.set(shown) end,
            }
        end
    end
    AddGroup(groups, "registered", L["Controls provided by addons"], 4, registered)
    addSources(groups)
    if not next(groups) then
        groups.empty = { type = "text", width = "full", description = L["No compatible addon icon controls detected."] }
    end

    local keys = { tostring(mod.MenuToggleRevision and mod.MenuToggleRevision() or 0) }
    for group, spec in pairs(groups) do
        keys[#keys + 1] = group
        for key in pairs(spec.items or {}) do keys[#keys + 1] = group .. "." .. key end
    end
    table.sort(keys)
    return { type = "container", title = L["Other addons"], order = 17.5, items = groups }, table.concat(keys, "\n")
end

-- Build this view on open so newly discovered providers appear without a reload.
-- A provider-wide switch stays a single row, even when the addon draws several kinds.
function ns.MinimapIconEntries(native)
    local rows = {}
    for _, row in ipairs(native) do rows[#rows+1] = row end
    local groups = ns.BuildOtherAddonIcons().items
    for _, spec in ipairs({{"gather","showMinimapIcons","GatherMate2"},{"rare","minimap","RareScanner"}}) do
        local group = groups[spec[1]]
        local option = group and group.items[spec[2]]
        if option then
            rows[#rows+1] = {section="Addon markers",gathering=spec[1]=="gather",label=option.title[2] .. "  |cffe0b965" .. spec[3] .. "|r",source=spec[3],control=option}
        end
    end
    return rows
end

function ns.MapIconEntries(native)
    if mod.DiscoverMapIcons then mod.DiscoverMapIcons() end
    if mod.db and ns.MapIcons and Questie and Questie.db and Questie.db.profile and InCombatLockdown and not InCombatLockdown() then refreshRegistered() end
    if mod.db and (sources[spf] or _G.ShortestPathForever or (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(spf))) then
        remember(spf,"zeppelin",titles.zeppelin,"boats",nil,"Interface\\AddOns\\ShortestPathForever\\media\\Zeppelin")
        remember(spf,"boat",titles.boat,"boats","flightmasterferry")
        remember(spf,"flight",titles.flight,"flight")
    end
    local list = mod.db and catalog() or {}
    for _,e in pairs(list) do record(e.source) end
    local groups = ns.BuildOtherAddonIcons().items
    local sections, order = {}, {}
    local function put(e)
        if not sections[e.section] then
            sections[e.section] = {}
            order[#order + 1] = e.section
        end
        local list = sections[e.section]
        list[#list + 1] = e
    end
    for _,spec in ipairs(ns.MapIcons and ns.MapIcons.WorldMarkerRows or {}) do
        if spec[1] ~= "questAreas" then nativeKeys[spec[1]]=true end
    end
    for _, e in ipairs(native) do
        local id = e.markerID
        local key = e.sizeKey or id
        if not e.mini and (stitched[key] or nativeKeys[key]) then
            local copy = {}
            for k,v in pairs(e) do copy[k]=v end
            e = copy
            e.sizeKey = key
            e.mini = projectionControl(key)
            e.miniSizeKey = "addon:BetterMap:"..key
        end
        if e.betterFlight then
            local control = e.control
            -- A partial selection is checked so one click always hides remaining pins.
            put({section=e.section, label="All flight masters", flightGroup=true, control={
                get=function()
                    local on=control.get()
                    local all,partial=mod.ExternalLayerState("flight",on,on)
                    return all or partial,partial
                end,
                set=function(_,v)
                    control.set(nil,v)
                    mod.SetExternalLayer("flight",v)
                end,
            }})
        end
        put(e)
    end
    local function add(section, label, source, option, miniSizeKey, mini)
        if not option or not option.get or not option.set then return end
        put({section=section, label=label .. "  |cffe0b965" .. source .. "|r", source=source,
            gathering=option.gathering, control=option, miniSizeKey=miniSizeKey, mini=mini, miniSource=mini and source})
    end
    local function item(group, key)
        return groups[group] and groups[group].items[key]
    end
    local gathering = item("gather","showWorldMapIcons")
    if gathering then gathering.gathering = true end
    add("Gathering", "Gathering nodes", "GatherMate2", gathering)
    local function rareCategory(label,group,field)
        local option = item("rare",field)
        if not option then return end
        local key = "addon:RareScanner:group:"..group
        option.getSize = function() return (mod.db.rareWorldSizes or {})[group] or 1 end
        option.setSize = function(value)
            mod.db.rareWorldSizes = mod.db.rareWorldSizes or {}
            mod.db.rareWorldSizes[group] = value
            changed()
        end
        add("World map markers",label,rare,option,key,{
            get=function() return not (mod.db.rareMiniHidden or {})[group] end,
            set=function(_,shown)
                mod.db.rareMiniHidden = mod.db.rareMiniHidden or {}
                mod.db.rareMiniHidden[group] = not shown
                mod.RefreshMinimapMarkers(key)
            end,
        })
    end
    rareCategory("Rare creatures","creatures","displayNpcIcons")
    rareCategory("Treasures","treasures","displayContainerIcons")
    rareCategory("Events","events","displayEventIcons")
    add("Navigation and players", "Route markers", "ShortestPathForever", item("shortestPath","mapMarks"))
    local categories = {
        ForeverFishing = {"Gathering", "Fishing markers"},
        ForeverDungeonJournal = {"Places and travel", "Dungeon markers"},
        ShortestPathForever = {"Navigation and players", "All markers"},
        RareScanner = {"World map markers", "All markers"},
        GatherMate2 = {"Gathering", "All markers"},
        HopHopQuest = {"Navigation and players", "Guide markers"},
    }
    local keys = {}
    for key in pairs(groups) do
        if key:sub(1,7) == "source:" then keys[#keys+1] = key end
    end
    table.sort(keys)
    for _, key in ipairs(keys) do
        local name = key:sub(8)
        local category = categories[name] or {"World map markers","All markers"}
        local visible = item(key, "visible")
        local size = item(key, "size")
        if visible and size and miniKey(name) then
            visible.getSize = function() return size.get() / 100 end
            visible.setSize = function(v) size.set(nil, math.floor(v * 100 + 0.5)) end
        end
        add(category[1],category[2],name,visible,miniKey(name),sourceControl(name))
    end
    local found = {}
    for key in pairs(list) do
        -- Old anonymous handles cannot safely be assigned to a new pin.
        if not key:match(":file:%-%d+") then found[#found+1]=key end
    end
    table.sort(found,function(a,b)
        local x,y=list[a],list[b]
        if x.source~=y.source then return x.source<y.source end
        if x.label~=y.label then return x.label<y.label end
        return a<b
    end)
    for _,key in ipairs(found) do
        local e=list[key]
        local category=categories[e.source]
        local mini, toggle
        if key == flightKey and flightAvailable() then
            mini, toggle = flightSizeKey, flightControl(e)
        elseif e.onMinimap or key:match("^RareScanner:cell:") or transport[key:match("^ShortestPathForever:(.+)$")] then
            mini = miniKey(e.source, key)
            toggle = markerControl(e, mini)
        elseif key ~= flightKey and (e.canProject or e.atlas or e.file or previews[e]) then
            mini = miniKey(e.source,key)
            toggle = projectionControl(key,e)
        end
        local copy = e.canProjectWorld and not e.onWorld
        local function worldVisible() return not e.hidden and (not copy or not not e.projectWorld) end
        local preview=""
        local file = e.file or previews[e]
        if e.atlas then preview="|A:"..e.atlas..":18:18|a "
        elseif file then
            local crop=""
            if e.crop then
                local c=e.crop
                crop=(":0:0:1024:1024:%d:%d:%d:%d"):format(c[1]*1024,c[2]*1024,c[3]*1024,c[4]*1024)
            end
            preview="|T"..file..":18:18"..crop.."|t "
        end
        add(e.layer=="flight" and "Flight masters" or e.layer and "Places and travel" or (category and category[1]) or "World map markers",
            preview..e.label,e.source,{
                get=function() return worldVisible() and prefs(e.source)>0 and not (e.source==spf and mod.db.hideShortestPathMarks) end,
                enabled=function() return prefs(e.source)>0 and not (e.source==spf and mod.db.hideShortestPathMarks) end,
                set=function(_,v)
                    if copy then e.projectWorld=v end
                    e.hidden=not v
                    changed()
                end, projected=copy,
                catalogKey=key, oldLabels=e.oldLabels,
                storedVisible=worldVisible,
                getSize=function() return e.size or 1 end,
                setSize=function(v) e.size=v changed() end,
            }, mini, toggle)
    end
    local registered = groups.registered and groups.registered.items or {}
    local ids = {}
    for id in pairs(registered) do ids[#ids+1]=id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local option = registered[id]
        local source = option.sourceAddon or id:match("^ext%.([^.]+)%.")
        if source then
            add(option.sourceSection or (categories[source] and categories[source][1]) or "World map markers",
                option.title[2],source,option)
        end
    end
    local result = {}
    for _, key in ipairs(order) do
        for _, entry in ipairs(sections[key]) do result[#result+1] = entry end
    end
    return result
end
