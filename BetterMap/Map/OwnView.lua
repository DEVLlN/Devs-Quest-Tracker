--------------------------------------------------------------------------------
-- The own view: the map in a fight on frames of OpenMap's own (drafts: own-frame-map).
--
-- Out of combat OpenMap's art is on Blizzard's map canvas, and OpenMap scrolls and scales that canvas
-- (WorldMap.lua's SetView). In a fight nothing of Blizzard's map may be set from OpenMap's code: its
-- canvas holds a protected pin, and a field OpenMap writes there is read by the game's own code, which
-- then blocks the quest log's protected calls (#345 #347 #368). So in a fight the art (Stitch.lua's root),
-- the sea chart and OpenMap's icons (pinRoot) are moved onto a view of OpenMap's own, over Blizzard's
-- canvas, which OpenMap scrolls and scales itself, as a scroll frame would: the host map's point (x, y)
-- at the view's centre at canvas scale `scale` (WorldMap.lua's own: View, SetView, ApplyZoom read it).
-- The view takes the wheel, drags and clicks; HereBeDragons' icons (Questie's, other addons') are put on
-- it at their world point; your quests are OpenMap's own icons (Quests.lua, as on the controller view).
-- Blizzard's canvas, left as it is under it, is only made see-through meanwhile (its alpha).
-- As combat ends (mod.CombatOver) the view is put on Blizzard's canvas and everything goes back.
--------------------------------------------------------------------------------

local _, ns = ...
local S = ns.MapStitch
local mod = ns:GetModule("worldmap")

local LEVEL = 9200              -- the view's frame level: over Blizzard's canvas and its icons (OpenMap lifts
                                --  its own arrow to 9500, a dungeon's map is up to 9840)
local ICONS_OVER = 12           -- HereBeDragons' icons, this many levels over OpenMap's (#393)
local QUESTIE_FROM = 2.5        -- the zoom Questie's icons come in at (a continent's worth of quests is too many)
local SCAN_EVERY = 0.25         -- seconds between looks at which icons the addons have
local QUESTIE_LIB = "HereBeDragonsQuestie-Pins-2.0"

local map, sc, view, canvas, iconLayer, input
local own                       -- WorldMap.lua's mod.own: { on, scale, x, y, u, v, zoom }
local levels = {}               -- OpenMap's frame -> its level on Blizzard's canvas (given back as the view ends)
local moved = {}                -- an addon's icon -> its parent before (given back as the view ends)
local strataOf = {}             -- OpenMap's icon layers -> their strata before (given back as the view ends)
local ICON_STRATA = "HIGH"      -- the icons' strata on the view: over the art's (the map's own), whatever the levels
local levelOf = {}              -- an addon's icon -> { level, fixed }: its own before (given back too)
local drag                      -- { sx, sy, u, v, zoom, moved }: a drag under way
local scanAt = 0
local placedScale             -- the view's scale your group's dots were last sized for

-- every copy of the pins library loaded: name -> library (as the controller view's, PadView.lua)
local function PinLibs()
	local out = {}
	local q = mod.QuestieModule and mod.QuestieModule()   -- (Questie 12.8 and later: Extras.lua)
	if q then out[mod.QUESTIE_MODULE] = q end
	if not LibStub then return out end
	if LibStub.IterateLibraries then
		for name, lib in LibStub:IterateLibraries() do
			if type(name) == "string" and type(lib) == "table"
				and (name:match("^HereBeDragons.*%-Pins%-2%.0$") or name == "HereBeDragons-Pins-ZGV") then
				out[name] = lib
			end
		end
	else
		out[QUESTIE_LIB] = LibStub(QUESTIE_LIB, true)
	end
	return out
end
mod.OwnPinLibs = PinLibs

-- an icon's place in the world (normalized), from the library's data
local function IconWorld(icon, data)
	local uiMapID = data.uiMapID
	if uiMapID and icon.UiMapID == uiMapID and type(icon.x) == "number" and type(icon.y) == "number" then
		local l, r, t, b = S.Rect(uiMapID)
		if l then return l + icon.x / 100 * (r - l), t + icon.y / 100 * (b - t) end
	end
	-- (the library's x, y are the game's world Y, X: Extras.lua)
	if type(data.instanceID) == "number" and type(data.x) == "number" and type(data.y) == "number" and S.FromYards then
		return S.FromYards(data.instanceID, data.y, data.x)
	end
end

-- which icons the addons have, and where: icon -> { u, v, Questie's, its show flag } (looked at every
-- SCAN_EVERY: placing them, every frame of a zoom, reads only this)
local at = {}
local function MotionPoint(icon, data, project, host)
    if project then
        -- A provider can accept extra pins via its own fallback. Keep those at
        -- their live position, including on the first frame of a reverse zoom.
        local holder = moved[icon] or icon:GetParent()
        if holder and holder.icon == icon and holder.owningMap == map and holder.GetPosition
            and holder:IsShown() and S.Rect(host) then
            local x,y = holder:GetPosition()
            if x and y then
                local u,v = mod.ToWorld(host,x,y)
                return u,v,true
            end
        end
        local u,v = project(icon,data,host)
        return u,v,true
    end
    return IconWorld(icon,data)
end
local function ScanIcons()
	wipe(at)
	for name, lib in pairs(PinLibs()) do
		local pins = lib.worldmapPins
        local host = map and map:GetMapID()
        local project = host and mod.MotionProviders and mod.MotionProviders[lib]
        if project and InCombatLockdown() then project = nil end
		local questie = name == QUESTIE_LIB or name == mod.QUESTIE_MODULE
		if type(pins) == "table" then
			for icon, data in pairs(pins) do
				if type(icon) == "table" and type(data) == "table" and icon.SetPoint and not (questie and icon.type == "line") then
					local ok, wu, wv, live = pcall(MotionPoint, icon, data, project, host)
					if ok and wu and wv then at[icon] = { wu, wv, questie, tonumber(data.worldMapShowFlag) or 0, data.uiMapID, live } end
				end
			end
		end
	end
end
mod.OwnScanIcons = ScanIcons

-- During wheel zoom Questie frames are reparented away from the native holders.
function mod.EachMovingQuestMarker(fn)
    for icon, info in pairs(at) do
        if info[3] and icon:GetParent() == iconLayer then fn(icon) end
    end
end

local liftStep, liftTops
local mirror = { enabled = ns.Client == "Forever", pins = {}, pool = {}, layers = {}, visible = 0, samples = 0, total = 0, scan = 0 }
-- Keep the original pin frames, strata and hit targets during normal movement.
-- The cached renderer is still needed in combat and can be tested via /dbm mirror zoom.
mod.mirrorZoom = false
local ignoredTemplates = {
    GroupMembersPinTemplate = true, QuestBlobPinTemplate = true, MapHighlightPinTemplate = true,
    MapExplorationPinTemplate = true, MapCanvasDetailTilePinTemplate = true, MapCanvasBackgroundPinTemplate = true,
}

local function _Label(frame)
    local info = frame.poiInfo or frame.POI or frame.info
    local label = frame.name or frame.title
    if type(info) == "table" then label = info.name or info.title or label end
    if type(label) == "string" and not ns.Safe.IsSecret(label) and label ~= "" then return label end
end

local function _ReadArt(region, context, alpha, label, frame)
    if not region:IsObjectType("Texture") or not region:IsShown() then return end
    local layer, sub = region:GetDrawLayer()
    if layer == "HIGHLIGHT" then return end
    local level = frame and frame.GetFrameLevel and frame:GetFrameLevel()
    local atlas, file = region:GetAtlas(), region:GetTexture()
    if ns.Safe.IsSecret(atlas) or ns.Safe.IsSecret(file) or not (atlas or file) then return end
    local scale = region:GetEffectiveScale() / context.scale
    local width, height = region:GetWidth() * scale, region:GetHeight() * scale
    if not ns.Safe.Finite(width, height) or width < 3 or height < 3 or width > 128 or height > 128 then return end
    local centerX, centerY = region:GetCenter()
    if not ns.Safe.Finite(centerX, centerY) then return end
    local posX = (centerX * scale - context.left) / context.width
    local posY = (context.top - centerY * scale) / context.height
    local red, green, blue, opacity = region:GetVertexColor()
    local fade = alpha * region:GetAlpha() * (opacity or 1)
    if not ns.Safe.Finite(posX, posY, fade, red, green, blue) or fade <= 0.01 then return end
    local coords = { region:GetTexCoord() }
    if not ns.Safe.Finite(unpack(coords)) then return end
    local rotation = region.GetRotation and region:GetRotation() or 0
    local mask = region.GetNumMaskTextures and region:GetNumMaskTextures() == 1 and region:GetMaskTexture(1)
    local maskFile = mask and mask.GetTexture and mask:GetTexture() or nil
    local key = ("%s:%.6f:%.6f:%s:%s:%s:%s"):format(atlas or file, posX, posY, red, green, blue, table.concat(coords, ","))
    if maskFile or rotation ~= 0 then key = key .. ":" .. tostring(maskFile) .. ":" .. rotation end
    if context.seen[key] then return end
    context.seen[key] = true
    context.pins[#context.pins + 1] = {
        spfFlight = frame.marker == "flight" and frame.view and type(frame.pool) == "table" and frame.pool.view == frame.view or false,
        nativeFlight = frame.pinTemplate == "FlightPointPinTemplate",
        maskFile = maskFile, rotation = rotation, level = level, layer = layer or "ARTWORK", sub = sub or 0,
        key = key, posX = posX, posY = posY, width = width, height = height, atlas = atlas, file = file, coords = coords,
        red = red, green = green, blue = blue, fade = fade, label = label, blend = region:GetBlendMode(),
    }
end

local function _Visit(frame, context, depth, alpha, label, marker)
    if frame == context.root or frame == context.chart or frame == context.pinRoot or frame:IsForbidden() then return end
    if not frame:IsShown() or at[frame] or at[frame.icon] then return end
    local template = frame.pinTemplate
    if ignoredTemplates[template] or (type(template) == "string" and template:find("HereBeDragons", 1, true)) then return end
    alpha = alpha * frame:GetAlpha()
    if alpha <= 0.01 then return end
    marker = marker or template or frame.GetPosition or (frame:GetWidth() <= 128 and frame:GetHeight() <= 128)
    if marker then
        label = _Label(frame) or label
        for _, region in ipairs({ frame:GetRegions() }) do
            if not (context.flights and frame.marker == "flight" and frame.Texture == region and frame.poiInfo
                and context.flights[frame.poiInfo.nodeID]) then
                pcall(_ReadArt, region, context, alpha, label, frame)
            end
        end
    end
    if depth < 10 and frame:GetNumChildren() > 0 then
        for _, child in ipairs({ frame:GetChildren() }) do
            pcall(_Visit, child, context, depth + 1, alpha, label, marker)
        end
    end
end

local function _FlightSnapshot(context)
    local api = _G.ShortestPathForever and _G.ShortestPathForever.API
    if mod.db.hideShortestPathMarks or (mod.ExternalFlightHidden and mod.ExternalFlightHidden()) or not api or type(api.StitchedFlightMarkers) ~= "function" then return end
    local opacity, size, priority = 1, 1, 0
    if mod.ExternalMarkerStyle then opacity, size, priority = mod.ExternalMarkerStyle("ShortestPathForever") end
    local records = api.StitchedFlightMarkers(map:GetMapID())
    if not records or #records == 0 then return end
    context.flights = {}
    for _, f in ipairs(records) do
        if f.atlas and f.id and ns.Safe.Finite(f.x, f.y, f.width, f.height, f.level) and not context.flights[f.id] then
            context.flights[f.id] = true
            if opacity > 0 then
                context.pins[#context.pins + 1] = {
                    key = "spf:" .. f.id .. ":" .. f.atlas, flight = true, label = f.name,
                    posX = f.x, posY = f.y, width = f.width*size, height = f.height*size, atlas = f.atlas,
                    level = priority > 0 and math.min(8950,(S.iconLevel or S.artTop or 0)+300+priority*25)
                        or (S.BetaLevel and S.BetaLevel("flight",nil,15,f.level) or f.level),
                    layer = "ARTWORK", sub = 0, red = 1, green = 1, blue = 1, fade = opacity, blend = "BLEND",
                }
            end
        end
    end
end

local function _Snapshot()
    local source = sc.Child
    local root, pinRoot, chart = S.Roots()
    local scale = sc:GetEffectiveScale()
    local ratio = source:GetEffectiveScale() / scale
    local context = {
        root = root, pinRoot = pinRoot, chart = chart, scale = scale, pins = {}, seen = {},
        left = source:GetLeft() * ratio, top = source:GetTop() * ratio,
        width = source:GetWidth() * ratio, height = source:GetHeight() * ratio,
    }
    if not ns.Safe.Finite(context.left, context.top, context.width, context.height) or context.width <= 0 or context.height <= 0 then return end
    pcall(_FlightSnapshot, context)
    for _, region in ipairs({ source:GetRegions() }) do
        pcall(_ReadArt, region, context, 1, nil, source)
    end
    for _, child in ipairs({ source:GetChildren() }) do
        pcall(_Visit, child, context, 1, 1)
    end
    return context.pins, context.flights
end

local function _Capture(keepPrevious)
    if not mirror.enabled or not map:IsShown() or not mod.IsStitched() then return end
    local started = debugprofilestop()
    local ok, pins, flights = pcall(_Snapshot)
    if ok and pins and (not keepPrevious or #pins > 0 or mirror.host ~= map:GetMapID()) then
        local previous = {}
        for _, pin in ipairs(mirror.pins) do previous[pin.key] = pin end
        for index, pin in ipairs(pins) do
            local old = previous[pin.key]
            if old and old.level == pin.level and old.layer == pin.layer and old.sub == pin.sub
                and old.posX == pin.posX and old.posY == pin.posY and old.width == pin.width and old.height == pin.height and old.fade == pin.fade and old.blend == pin.blend then
                old.label, old.spfFlight, old.nativeFlight = pin.label, pin.spfFlight, pin.nativeFlight
                pins[index] = old
            end
        end
        mirror.pins, mirror.host, mirror.flights = pins, map:GetMapID(), flights
        -- A viewport-limited provider drops pins outside the current rectangle.
        -- Fill only that missing area, once per capture. Live removals inside it win.
        if mirror.host == S.WORLD then
            if input.NativeZoom() <= 1.001 then
                mirror.overview = pins
            elseif mirror.overview and mod.db.autoSwitch and sc.GetCurrentScrollX and sc.GetCurrentScrollY then
                local x, y = sc:GetCurrentScrollX(), sc:GetCurrentScrollY()
                local child = sc.Child
                local ratio = child:GetEffectiveScale() / sc:GetEffectiveScale()
                local w, h = child:GetWidth() * ratio, child:GetHeight() * ratio
                if x and y and w > 0 and h > 0 then
                    local seen = {}
                    for _, pin in ipairs(pins) do seen[pin.key] = true end
                    for _, pin in ipairs(mirror.overview) do
                        if not pin.flight and not seen[pin.key] and (math.abs(pin.posX - x) * w > sc:GetWidth() / 2
                            or math.abs(pin.posY - y) * h > sc:GetHeight() / 2) then
                            pins[#pins + 1] = pin
                        end
                    end
                end
            end
        end
    end
    mirror.scan = debugprofilestop() - started
end

local function _ClearTip()
    if mirror.tip and GameTooltip:IsOwned(iconLayer) then GameTooltip:Hide() end
    mirror.tip = nil
end

-- Preserve the native frame level relative to the lifted map, then draw
-- equal-level regions in capture order, independent of which slots were freed.
local function _Layer(level)
    local key = level or false
    local bucket = mirror.layers[key]
    if not bucket then
        local frame = iconLayer
        if level then
            frame = CreateFrame("Frame", nil, iconLayer)
            frame:SetAllPoints(iconLayer)
        end
        bucket = { frame = frame, slots = {}, count = 0 }
        mirror.layers[key] = bucket
    end
    if level and bucket.step ~= (liftStep or 0) then
        bucket.step = liftStep or 0
        bucket.frame:SetFrameLevel(math.min(9950, level + bucket.step))
    end
    return bucket
end

local function _TrimCopies(count)
    for _, bucket in pairs(mirror.layers) do
        local used = bucket.used or 0
        for index = used + 1, bucket.count do
            local slot = bucket.slots[index]
            slot.art:Hide()
            slot.pin = nil
        end
        bucket.count, bucket.used = used, 0
    end
    for i = count + 1, mirror.visible do mirror.pool[i] = nil end
    mirror.visible = count
end

local function _HideCopies()
    _ClearTip()
    _TrimCopies(0)
end

local function _PaintCopy(slot, pin)
    local art = slot.art
    if pin.atlas then art:SetAtlas(pin.atlas, false) else art:SetTexture(pin.file) end
    if art.SetDrawLayer then art:SetDrawLayer(pin.layer, pin.sub) end
    if pin.coords then art:SetTexCoord(unpack(pin.coords)) end
    art:SetVertexColor(pin.red, pin.green, pin.blue, pin.fade)
    art:SetBlendMode(pin.blend)
    if art.SetRotation then art:SetRotation(pin.rotation or 0) end
    if slot.masked then art:RemoveMaskTexture(slot.mask) slot.masked = nil end
    if pin.maskFile and art.GetParent and art:GetParent().CreateMaskTexture then
        slot.mask = slot.mask or art:GetParent():CreateMaskTexture()
        slot.mask:SetTexture(pin.maskFile, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        slot.mask:SetAllPoints(art)
        art:AddMaskTexture(slot.mask)
        slot.masked = true
    end
    art:SetSize(pin.width, pin.height)
    slot.pin = pin
    art:Show()
end

local function _PlaceCopies()
    if not mirror.enabled or not own.on then return _HideCopies() end
    local pins, source = mirror.pins, mirror.host
    local overview = own.zoom and own.zoom <= 1.35 and own.u and own.v and mod.db.autoSwitch
    if overview and not mirror.flights and source ~= S.WORLD and mirror.overview and not mod.db.hideShortestPathMarks then
        pins, source = mirror.overview, S.WORLD
    end
    local project = source ~= map:GetMapID()
    if project and not (source and own.u and own.v and own.zoom) then return _HideCopies() end
    local started = debugprofilestop()
    local width, height = canvas:GetWidth() * own.scale, canvas:GetHeight() * own.scale
    local centerX, centerY = own.x, own.y
    if project then
        local left, right, top, bottom = S.Rect(source)
        if not left or right == left or bottom == top then return _HideCopies() end
        local perX, perY = input.PerPx(own.zoom)
        width, height = (right - left) / perX, (bottom - top) / perY
        centerX, centerY = input.FromWorld(source, own.u, own.v)
    end
    local halfWidth, halfHeight = view:GetWidth() / 2, view:GetHeight() / 2
    local count = 0
    for _, pin in ipairs(pins) do
        local x, y = (pin.posX - centerX) * width, (pin.posY - centerY) * height
        if not pin.failed and not (pin.nativeFlight and mod.db.flight == false) and not ((pin.flight or pin.spfFlight) and mod.ExternalFlightHidden and mod.ExternalFlightHidden()) and math.abs(x) < halfWidth + pin.width / 2 and math.abs(y) < halfHeight + pin.height / 2 then
            local bucket = _Layer(pin.level)
            local index = (bucket.used or 0) + 1
            local slot = bucket.slots[index]
            if not slot then
                slot = { art = bucket.frame:CreateTexture(nil, "ARTWORK") }
                bucket.slots[index] = slot
            end
            if slot.pin == pin or pcall(_PaintCopy, slot, pin) then
                bucket.used = index
                count = count + 1
                mirror.pool[count] = slot
                slot.offsetX, slot.offsetY = x, y
                slot.art:SetPoint("CENTER", iconLayer, "CENTER", x, -y)
            else
                pin.failed, slot.pin = true, nil
                slot.art:Hide()
            end
        end
    end
    _TrimCopies(count)
    mirror.samples, mirror.total = mirror.samples + 1, mirror.total + debugprofilestop() - started
end

local function _HoverCopy()
    if mirror.visible == 0 or drag or not view:IsMouseOver() or (mod.Zooming and mod.Zooming()) then return _ClearTip() end
    local cursorX, cursorY = input.CursorOffset()
    local best
    for index = 1, mirror.visible do
        local slot = mirror.pool[index]
        local pin = slot.pin
        if pin.label and math.abs(cursorX - slot.offsetX) <= pin.width / 2 and math.abs(cursorY - slot.offsetY) <= pin.height / 2 then
            if not best or (pin.level or 0) >= (best.level or 0) then best = pin end
        end
    end
    if not best or (GameTooltip:IsShown() and not GameTooltip:IsOwned(iconLayer)) then return _ClearTip() end
    if mirror.tip ~= best.label then
        GameTooltip:SetOwner(iconLayer, "ANCHOR_CURSOR")
        GameTooltip:SetText(best.label)
        GameTooltip:Show()
        mirror.tip = best.label
    end
end

local function _QueueCapture()
    if mirror.queued or not mirror.enabled or not map:IsShown() then return end
    mirror.queued = true
    C_Timer.After(0.3, function()
        mirror.queued = nil
        if not mirror.enabled or not map:IsShown() or not mod.IsStitched() then return end
        if drag or mod.Zooming() or (mod.LivePanning and mod.LivePanning()) then return _QueueCapture() end
        _Capture(own.on and InCombatLockdown() and mirror.opening)
        mirror.opening = nil
        if own.on then _PlaceCopies() end
    end)
end

function mod:TogglePinMirror(option)
    if ns.Client ~= "Forever" then return end
    if option == "zoom" then
        self.mirrorZoom = not self.mirrorZoom
        if self.mirrorZoom then mirror.enabled = true end
        ns:Print("Cached wheel zoom outside combat: " .. (self.mirrorZoom and "on" or "off"))
        return
    end
    mirror.enabled = not mirror.enabled
    if not mirror.enabled then self.mirrorZoom = false end
    local visible = mirror.visible
    if own.on and mirror.enabled then _Capture() _PlaceCopies() else _HideCopies() end
    ns:Print(("Combat copies %s: %d cached, %d drawn last. Scan %.2f ms, placement %.3f ms average (%d updates).")
        :format(mirror.enabled and "on" or "off", #mirror.pins, mirror.enabled and mirror.visible or visible, mirror.scan,
            mirror.total / math.max(1, mirror.samples), mirror.samples))
    mirror.total, mirror.samples = 0, 0
end

-- Questie can reset a moved icon to its base level while the native
-- canvas rebuilds. Carry the new priority through both sides of the handoff.
function mod.OwnQuestieOrder(icon, parent)
    local was = levelOf[icon]
    if not was or parent ~= iconLayer or not liftStep then return end
    local native = S.AddonIconLevel(icon, true, icon:GetFrameLevel())
    if not native then return end
    was.level = native
    icon:SetFixedFrameLevel(false)
    icon:SetFrameLevel(math.min(9950, native + liftStep))
    icon:SetFixedFrameLevel(true)
end

-- the addons' icons in view put on the view, at their world point; the rest hidden there
local function PlaceIcons()
	if not iconLayer or not own.on then return end
	local u, v, zoom = own.u, own.v, own.zoom
	if not (u and zoom) then return end
	local pu, pv = input.PerPx(zoom)
	local hw, hh = view:GetWidth() / 2 + 80, view:GetHeight() / 2 + 80
	local profile = _G.Questie and Questie.db and Questie.db.profile
    local questieOn = not (profile and profile.enabled == false)
    -- In combat the host can stay on Azeroth even at street level.
    local world = map:GetMapID() == S.WORLD and (zoom < QUESTIE_FROM or not InCombatLockdown())
	local seen = {}
	for icon, a in pairs(at) do
		local x, y = (a[1] - u) / pu, (a[2] - v) / pv
		local on
        if a[6] then
            on = not a[3] or questieOn
        elseif a[3] then
            -- Match Extras.StitchedPosition throughout the Azeroth view, including reversals.
            if world then
                on = questieOn and (a[4] == 3 or a[5] == S.WORLD) and not (profile and profile.hideIconsOnContinents)
            else
                on = questieOn and zoom >= QUESTIE_FROM
            end
        else
            on = zoom >= QUESTIE_FROM or a[4] >= 2
        end
		if on and x > -hw and x < hw and y > -hh and y < hh then
			-- (its pin as it is now: the library may have put it on another since, in the fight)
			local entering = icon:GetParent() ~= iconLayer
			if entering then
				local holder = icon:GetParent()
                local was = levelOf[icon] or { level = icon:GetFrameLevel(),
					fixed = icon.HasFixedFrameLevel and icon:HasFixedFrameLevel() or false }
				levelOf[icon] = was
                if a[6] and holder and holder.icon == icon and icon.GetEffectiveScale and icon.SetScale then
                    was.homeScale = icon:GetScale()
                    was.previewScale = icon:GetEffectiveScale()/iconLayer:GetEffectiveScale()
                end
				moved[icon] = icon:GetParent() or false
				-- (read before it's given the layer: a frame given another parent takes its strata, and the
				-- layer's HIGH was given back with the icon to its pin)
				was.strata = was.strata or icon:GetFrameStrata()
				icon:SetParent(iconLayer)
                if was.previewScale and was.previewScale > 0 then icon:SetScale(was.previewScale) end
				icon:SetFrameStrata(ICON_STRATA)
				-- (Questie fixes its icons' levels, from 2015 up: a fixed level stays put whatever the parent's,
				-- under the view's art. Over the layer here, in Questie's own order; given back as the view ends)
				if icon.SetFixedFrameLevel then icon:SetFixedFrameLevel(false) end
                local target = S.AddonIconLevel(icon, a[3], was.level, liftStep)
                icon:SetFrameLevel(math.min(9950, target or iconLayer:GetFrameLevel() + 1))
				if was.fixed and icon.SetFixedFrameLevel then icon:SetFixedFrameLevel(true) end
			end
			icon:ClearAllPoints()
			local k = icon.GetScale and icon:GetScale() or 1
            if k <= 0 then k = 1 end
            icon:SetPoint("CENTER", iconLayer, "CENTER", x/k, -y/k)
            if entering and not a[3] and not levelOf[icon].homeScale and mod.StyleMovingMarker then pcall(mod.StyleMovingMarker,icon) end
			icon:Show()
			seen[icon] = true
		end
	end
	for icon in pairs(moved) do
		if not seen[icon] and icon:GetParent() == iconLayer then icon:Hide() end
	end
end
mod.OwnPlaceIcons = PlaceIcons

-- the icons given back: to the pin they were on, centred on it as the library has them, if it holds them
-- still (pin.icon); else hidden, unanchored, on UIParent, as the library keeps an icon its pin let go
-- (HereBeDragons' OnReleased). One taken from UIParent was given back to the middle of the screen, shown, as
-- the map closed (#448 #510); one given to a pin let go since sat in the library's pool under whichever icon
-- took that pin next; one left hidden on the view wasn't noted by the next fight's, its level never given back
local function GiveBackIcons()
	for icon, parent in pairs(moved) do
		if icon:GetParent() == iconLayer then
			icon:ClearAllPoints()
			local was = levelOf[icon]
			local holder = parent and parent.icon == icon and parent or nil
			icon:SetParent(holder or UIParent)
            if was and was.homeScale and math.abs(icon:GetScale()-was.previewScale) < 0.0001 then
                icon:SetScale(was.homeScale)
            end
			if was then
				if icon.SetFixedFrameLevel then icon:SetFixedFrameLevel(false) end
				if was.strata then icon:SetFrameStrata(was.strata) end
				icon:SetFrameLevel(was.level)
				if was.fixed and icon.SetFixedFrameLevel then icon:SetFixedFrameLevel(true) end
			end
			if holder then
				icon:SetPoint("CENTER", holder, "CENTER")
				if holder:IsShown() then icon:Show() else icon:Hide() end
			else
				icon:Hide()
			end
		end
	end
	wipe(moved)
	wipe(at)
	wipe(levelOf)
end

-- the canvas where the view is: the host map's (x, y) at the view's centre at `scale`, as a scroll frame does
local function PlaceCanvas(target, viewport, scale, centerX, centerY)
    local width, height = sc.Child:GetWidth(), sc.Child:GetHeight()
    if not (width and height and width > 0 and height > 0 and scale and scale > 0 and centerX and centerY) then return end
    local left = viewport:GetWidth() / 2 / scale - centerX * width
    local top = centerY * height - viewport:GetHeight() / 2 / scale
    if not ns.Safe.Finite(left, top, scale) then return end
    if target:GetWidth() ~= width or target:GetHeight() ~= height then target:SetSize(width, height) end
    if target:GetScale() ~= scale then target:SetScale(scale) end
    if target.lastLeft ~= left or target.lastTop ~= top then
        target:ClearAllPoints()
        target:SetPoint("TOPLEFT", viewport, "TOPLEFT", left, top)
        target.lastLeft, target.lastTop = left, top
    end
end

local artCanvas, artViewport

function mod.PlaceMapArt()
    if not artCanvas or own.on then return end
    PlaceCanvas(artCanvas, artViewport, sc:GetCanvasScale(), sc:GetCurrentScrollX(), sc:GetCurrentScrollY())
end

function mod.MapArtHost(native)
    if artCanvas then return artCanvas end
    if ns.Client ~= "Forever" or not mod.db.experimentalArt or not sc or not own or native ~= sc.Child then return native end
    artViewport = S.NewFrame("Frame", sc)
    artViewport:SetAllPoints(sc)
    artViewport:SetClipsChildren(true)
    artCanvas = S.NewFrame("Frame", artViewport)
    artViewport:SetScript("OnSizeChanged", mod.PlaceMapArt)
    mod.PlaceMapArt()
    return artCanvas
end

function mod:ToggleRenderer()
    self.db.experimentalArt = not self.db.experimentalArt
    ns:Print("After /reload: " .. (self.db.experimentalArt and "experimental artwork (may hide addon pins)." or "shared map canvas."))
end

function mod.OwnViewPlace()
    if not own.on or not canvas then return end
    PlaceCanvas(canvas, view, own.scale, own.x, own.y)
    _PlaceCopies()
	PlaceIcons()
	if mod.OwnQuestAreaMoved then mod.OwnQuestAreaMoved() end     -- (a quest's area: PadView.lua)
	-- (your group's dots are sized for the view's scale: Nav.lua's)
	if own.scale ~= placedScale then
		placedScale = own.scale
		if mod.RefreshGroup then pcall(mod.RefreshGroup) end
	end
end

-- OpenMap's frames moved up to the view's levels (and given their own back), keeping their order. Every
-- frame's level is read first, then each set from it, parents before children: the game moves a frame's
-- children with it when its level changes, so a level read after its parent moved was counted twice (every
-- frame ended at the top, the art over the icons: no icons in a fight)
local lifted = {}               -- the frames in the order they were lifted (parents first)
local LiftNew                   -- (below)
local function Collect(frame, list)
	if not frame then return end
	list[#list + 1] = frame
	for _, child in ipairs({ frame:GetChildren() }) do Collect(child, list) end
end
-- (read before the frames are moved onto the view: the game resets a frame's level, and its children's with
-- it, when it's given another parent, so levels read after S.Rehost were already moved: the art and the icons
-- both ended at the top, the art over the icons)
local function Note(tops)
	local list = {}
	for _, top in ipairs(tops) do Collect(top, list) end
	for _, f in ipairs(list) do if levels[f] == nil then levels[f] = f:GetFrameLevel() end end
	return list
end
local function Lift(list, step)
	for _, f in ipairs(list) do
		f:SetFrameLevel(math.min(9900, levels[f] + step))
		lifted[#lifted + 1] = f
	end
end
-- frames OpenMap made since the view came up, at the art's own levels (the close-up's, a shade's ...): under
-- the view, unseen: lifted as the rest were (one made at its parent's level already is over the view)
LiftNew = function()
	if not liftStep then return end
	local list = {}
	for _, top in ipairs(liftTops) do Collect(top, list) end
	for _, f in ipairs(list) do
		if levels[f] == nil and f:GetFrameLevel() < LEVEL then
			levels[f] = f:GetFrameLevel()
			f:SetFrameLevel(math.min(9900, levels[f] + liftStep))
			lifted[#lifted + 1] = f
		end
	end
end
local function Lower()
	for _, f in ipairs(lifted) do
		if levels[f] then f:SetFrameLevel(levels[f]) end
	end
	wipe(lifted)
	wipe(levels)
	liftStep, liftTops = nil, nil
end

function mod.RefreshOverviewPins()
    if not own.overviewRefresh or GetTime() < own.overviewRefresh then return end
    own.overviewRefresh = nil
    if not own.on or drag or InCombatLockdown() or map:GetMapID() ~= S.WORLD then return end
    ScanIcons()
    _Capture(true)
    _PlaceCopies()
    PlaceIcons()
    scanAt = 0
end

local function Build()
	if view then return true end
	view = CreateFrame("Frame", nil, sc)
	view:SetAllPoints(sc)
	view:SetFrameLevel(LEVEL)
	if view.SetClipsChildren then view:SetClipsChildren(true) end
	view:Hide()
	canvas = CreateFrame("Frame", nil, view)
	canvas:SetFrameLevel(LEVEL + 1)
	iconLayer = CreateFrame("Frame", nil, view)
	iconLayer:SetAllPoints(view)
	-- the mouse: the map's own zoom, drag and clicks, on this view (Blizzard's canvas handlers not called)
	view:EnableMouse(true)
	view:EnableMouseWheel(true)
	view:SetScript("OnMouseWheel", function(_, delta) input.Wheel(nil, delta) end)
	view:SetScript("OnMouseDown", function(_, button)
		input.PressDown(nil, button)
		mod.OwnDragStart(button)
		input.Grab()
	end)
	view:SetScript("OnMouseUp", function(_, button)
		local dragged = mod.OwnDragStop()
		if button == "MiddleButton" then if mod.FindMe then mod:FindMe(true) end return end
		if not dragged then input.Click(button) end
	end)
	-- (the window resized in a fight: the art, OpenMap's icons and your arrow laid out for it, not only the
	-- addons' icons, which PlaceIcons puts by the view's size)
	view:SetScript("OnSizeChanged", function() if mod.OwnViewResized then mod.OwnViewResized() end end)
	view:SetScript("OnUpdate", function(_, elapsed)
        mod.OwnDragTrack()
        if own.overviewRefresh then mod.RefreshOverviewPins() end
        if mirror.enabled then
            mirror.hoverAt = (mirror.hoverAt or 0) + elapsed
            if mirror.hoverAt >= 0.05 then mirror.hoverAt = 0 _HoverCopy() end
        end
		scanAt = scanAt + elapsed
        if scanAt >= SCAN_EVERY and not own.panning then scanAt = 0 ScanIcons() PlaceIcons() LiftNew() end
	end)
	return true
end

-- a drag on the view (or on one of OpenMap's icons in a fight): the view carried with the cursor
function mod.OwnDragStart(button, movedAlready)
	if not own.on or button ~= "LeftButton" then return end
	local u, v, zoom = input.View()
	local sx, sy = input.CursorOffset()
    drag = { sx = sx, sy = sy, u = u, v = v, zoom = zoom, moved = movedAlready or false }
    own.panning = true
end
function mod.OwnDragTrack()
	if not drag then return end
	if not IsMouseButtonDown("LeftButton") or not own.on then return end
	local sx, sy = input.CursorOffset()
    if sx == drag.lastX and sy == drag.lastY then return end
    if drag.zoom ~= own.zoom then
        if drag.moved then drag.sx, drag.sy = drag.lastX or drag.sx, drag.lastY or drag.sy end
        drag.u, drag.v, drag.zoom = own.u, own.v, own.zoom
    end
    drag.lastX, drag.lastY = sx, sy
	local dx, dy = sx - drag.sx, sy - drag.sy
	if not drag.moved and dx * dx + dy * dy <= 20 then return end   -- (Blizzard's click distance, squared)
	drag.moved = true
	local pu, pv = input.PerPx(drag.zoom)
    mod.PanOwn(drag.u - dx * pu, drag.v - dy * pv)
end
-- the drag over: whether it moved (a press that didn't is a click)
function mod.OwnDragStop()
	local d = drag
    own.panning = nil
	drag = nil
	return d and d.moved or false
end

function mod.OwnViewOn() return own and own.on or false end
-- for what draws on the view itself (your party's dots, Nav.lua; a quest's area, PadView.lua): its canvas, its
-- scale, and the level and strata of OpenMap's icons on it; nil while it's down
function mod.OwnCanvas()
	if not (own and own.on and canvas) then return end
	local _, pinRoot = S.Roots()
	return canvas, own.scale, pinRoot:GetFrameLevel(), pinRoot:GetFrameStrata()
end
-- for Extras.lua's place name: the cursor over the view (Blizzard's canvas, under it, never has the mouse then)
function mod.OwnViewHover() return own and own.on and view and view:IsMouseOver() or false end

-- up, at the view Blizzard's canvas has now (nothing moves on screen): true if it's up
function mod.OwnViewStart(preview)
	if not (map and sc and S.IsBuilt and S.IsBuilt()) then return false end
	if own.on then
        if own.motionPreview and InCombatLockdown() then
            own.motionPreview = nil
            if mod.RefreshQuests then pcall(mod.RefreshQuests,mod) end
        end
        return true
    end
    if not (mod.IsStitched and mod.IsStitched()) or not map:IsShown() then return false end
    if not InCombatLockdown() and not (preview and mod.mirrorZoom and mirror.enabled) then return false end
	if mod.PadViewOn and mod.PadViewOn() then return false end
	if not Build() then return false end
	local mapID = map:GetMapID()
	local scale = sc:GetCanvasScale()
	local x, y = sc:GetCurrentScrollX(), sc:GetCurrentScrollY()
	if not (mapID and scale and scale > 0 and ns.Safe.Finite(scale, x, y)) then return false end
	if mod.ScanExternalMarkers and not InCombatLockdown() then mod.ScanExternalMarkers(sc.Child) end
    own.motionPreview = preview and true or nil
    own.on, own.scale, own.x, own.y = true, scale, x, y
	own.u, own.v = input.View()
	local _, _, zoom = input.View()
	own.zoom = zoom
	local root, pinRoot, chart = S.Roots()
	local tops = { root, pinRoot }
	if chart then table.insert(tops, 1, chart) end
	local list = Note(tops)
	local step = LEVEL + 2 - levels[root]
	liftStep, liftTops = step, tops
	S.Rehost(canvas)
	Lift(list, step)
	iconLayer:SetFrameLevel(pinRoot:GetFrameLevel() + ICONS_OVER)
	-- (and a strata over the art's, so no level of the art's, or one an addon sets on its icons, can cover them)
	for _, f in ipairs({ pinRoot, iconLayer }) do
		strataOf[f] = strataOf[f] or f:GetFrameStrata()
		f:SetFrameStrata(ICON_STRATA)
	end
	-- OpenMap's own frames on the map's view that sit over the art (the coordinates, the brightness shade):
	-- over this view too, in their order (they're under it otherwise: the coordinates went in a fight)
	local over = {}
	local bar = mod.CoordsBar and mod.CoordsBar()
	if mod.brightnessShade then over[#over + 1] = mod.brightnessShade end
	if bar then over[#over + 1] = bar end
	for i, f in ipairs(over) do
		if levels[f] == nil then levels[f] = f:GetFrameLevel() lifted[#lifted + 1] = f end
		f:SetFrameLevel(math.min(9900, iconLayer:GetFrameLevel() + (f == bar and 20 or -ICONS_OVER - 1)))
	end
    _Capture(not preview)
    sc.Child:SetAlpha(0)
	view:Show()
	ScanIcons()
	mod.OwnViewPlace()
	if not preview and mod.RefreshQuests then pcall(mod.RefreshQuests, mod) end
	if mod.RefreshGroup then pcall(mod.RefreshGroup) end     -- (your group on the view: Nav.lua)
	return true
end

-- down: `sync` (combat over) has WorldMap.lua put the view on Blizzard's canvas before the art goes back
function mod.OwnViewStop(sync)
	if not own or not own.on then return end
	local scale, x, y = own.scale, own.x, own.y
    own.on, own.revealAt, own.panning = false, nil, nil
    own.overviewRefresh, own.overviewPrepared = nil, nil
	drag = nil
	-- (combat over: the view on Blizzard's canvas, then the art back on it, in the same frame: nothing jumps)
	if sync and not InCombatLockdown() and mod.SetViewNow then mod.SetViewNow(scale, x, y) end
	GiveBackIcons()
    _HideCopies()
    for _, bucket in pairs(mirror.layers) do bucket.step = nil end
    mod.PlaceMapArt()
    S.Rehost(nil)
	for f, strata in pairs(strataOf) do f:SetFrameStrata(strata) end
	wipe(strataOf)
	Lower()                       -- (after the move back: the game resets the levels of a frame given another parent)
	if view then view:Hide() end
	sc.Child:SetAlpha(1)
	if not own.motionPreview and mod.RefreshQuests then pcall(mod.RefreshQuests, mod) end
    own.motionPreview = nil
    if mod.ScanExternalMarkers and map:IsShown() and not InCombatLockdown() then mod.ScanExternalMarkers(sc.Child) end
    if mod.RefreshGroup then pcall(mod.RefreshGroup) end
end

-- /devsmap combatcheck: where the own view's frames are, printed and saved (DevsBetterMapDB: worldmap, combatcheck)
-- for a report: each one's parents, shown and visible, its alpha on screen, strata and level, place and scale
local function Describe(label, f)
	if not f then return label .. ": none" end
	local chain, p = {}, f
	for _ = 1, 6 do
		if not p then break end
		chain[#chain + 1] = (p.GetDebugName and p:GetDebugName()) or (p.GetName and p:GetName()) or tostring(p)
		p = p.GetParent and p:GetParent() or nil
	end
	local x, y
	if f.GetCenter then x, y = f:GetCenter() end
	local w, h = f.GetWidth and f:GetWidth() or 0, f.GetHeight and f:GetHeight() or 0
	local frame = f.GetFrameLevel and f or (f.GetParent and f:GetParent())
	return ("%s: shown %s visible %s alpha %.2f eff %.2f strata %s level %s at %s,%s size %.0fx%.0f scale %.3f eff %.3f | %s"):format(
		label, tostring(f:IsShown()), tostring(f:IsVisible()), f:GetAlpha() or -1,
		f.GetEffectiveAlpha and f:GetEffectiveAlpha() or -1,
		frame and frame.GetFrameStrata and frame:GetFrameStrata() or "?", frame and frame.GetFrameLevel and frame:GetFrameLevel() or "?",
		x and ("%.0f"):format(x) or "nil", y and ("%.0f"):format(y) or "nil", w, h,
		f.GetScale and f:GetScale() or -1, f.GetEffectiveScale and f:GetEffectiveScale() or -1, table.concat(chain, " < "))
end
function mod:CombatCheck()
	local lines = {}
	local function add(line) lines[#lines + 1] = line end
	add(("combat %s, own view %s, map shown %s, stitched %s"):format(tostring(InCombatLockdown()), tostring(own and own.on),
		tostring(map and map:IsShown()), tostring(mod.IsStitched and mod.IsStitched())))
	if own then
		add(("own: scale %s x %s y %s u %s v %s zoom %s"):format(tostring(own.scale), tostring(own.x), tostring(own.y),
			tostring(own.u), tostring(own.v), tostring(own.zoom)))
	end
	local root, pinRoot, chart = S.Roots()
	add(Describe("view", view))
	add(Describe("canvas", canvas))
	add(Describe("Blizzard canvas", sc and sc.Child))
	add(Describe("art (root)", root))
	add(Describe("icons (pinRoot)", pinRoot))
	add(Describe("chart", chart))
	add(Describe("addons' icons layer", iconLayer))
	local arrowFrame, pins, arrowTex
	if S.DiagFrames then arrowFrame, pins, arrowTex = S.DiagFrames(6) end
	add(Describe("arrow frame", arrowFrame))
	add(Describe("arrow", arrowTex))
	for i, e in ipairs(pins or {}) do add(Describe("pin " .. i .. " (" .. tostring(e[1]) .. ")", e[2])) end
	local n = 0
	for icon in pairs(moved) do
		n = n + 1
		if n <= 4 then add(Describe("addon icon " .. n, icon)) end
	end
	add(("addons' icons moved: %d, known: %d"):format(n, (function() local c = 0 for _ in pairs(at) do c = c + 1 end return c end)()))
	mod.db.combatcheck = { at = date and date("%Y-%m-%d %H:%M:%S") or "", lines = lines }
	for _, line in ipairs(lines) do ns:Print(line) end
	ns:Print("Saved for a report: /reload, then it's in DevsBetterMapDB (worldmap, combatcheck).")
end

function mod:SetupOwnView(worldMap)
	map, sc = worldMap, worldMap.ScrollContainer
	own = mod.own
	input = mod.OwnInput()
    if ns.Client == "Forever" and map.HookScript and not mirror.watching then
        mirror.watching = true
        if mod.WatchExternalMarkers then
            mod.WatchExternalMarkers(map,sc.Child,function()
                mirror.overview = nil
                _QueueCapture()
            end)
        end
        map:HookScript("OnShow", function()
            mirror.opening = InCombatLockdown()
            _QueueCapture()
        end)
        for _, method in ipairs({ "AcquirePin", "RemovePin", "RemoveAllPinsByTemplate" }) do
            if map[method] then
                hooksecurefunc(map, method, function()
                    -- Live pins need no duplicate texture snapshot. Combat entry
                    -- takes its own current snapshot before hiding the canvas.
                    if own.on or mod.mirrorZoom then _QueueCapture() end
                end)
            end
        end
    end
end
