--------------------------------------------------------------------------------
-- The closest zoom levels: where Blizzard's art runs out of pixels.
--   minimap    the game's minimap tiles over the painted map (ns.MapMinimap): their own
--              colours, softened and warmed toward the parchment with a hint of the zone's
--              own (ns.MapTones), adding real tree cover, rocks and buildings.
--              A plain blend: it can't brighten past white (an additive one blew out pale
--              zones like Tanaris), and it leaves the map opaque (a multiply, in game,
--              also multiplies the map's opacity and the world shows through).
--              Over the underground cities (Ironforge, Undercity), whose minimap is the surface
--              over them, the game's minimap of the city inside (ns.MapCityMinimap) instead.
--   soft       the zone art blurred a little (S.SetBlur: a five-tap blur of the zones
--              in view) and parchment grain + paper tooth laid over, so stretched art
--              reads as close-up paper, not pixels
--   underground caves and pre-instance areas: Blizzard's own micro maps (ns.MapCaves,
--              frameless: MapCave masks), and every other one as the game's minimap draws
--              it inside (ns.MapCaveMinimap). Zoom right in on one and the surface dims as
--              its map surfaces in at its real place; zoom back out and it sinks. Open the map
--              standing in one and it opens where its map is up (S.CaveZoomAt, Nav.lua).
-- Everything here follows the view: S.SetView from WorldMap.lua on every pan / zoom.
--------------------------------------------------------------------------------

local _, ns = ...
local S = ns.MapStitch
local mod = ns:GetModule("worldmap")

local d = mod.defaults
d.nativeTerrainOpacity = 1      -- share of the original tiles when blended with lower-resolution terrain
d.minimap = true                -- the minimap's detail up close at all (off: the painted map alone, everywhere)
d.terrainView = true            -- the game's terrain imagery up close, instead of the painted map (menu, Options)
d.terrainFrom = 9               -- whole-world zoom multiplier where natural terrain starts to appear
d.terrainZoomUpdated = true     -- new profiles already use this zoom default
d.terrainFadeStartUpdated = true
d.terrainAll = false            -- ... from the whole-world view too, not only up close (with terrainView on)
d.minimapMix = 0.45             -- how strong the minimap's detail is up close (0 = none)
d.minimapDeep = 0.85            -- the most it shows at any zoom (reached at the deepest, where the painted map has nothing left)
d.minimapFrom = 20              -- the zoom where it starts to mix in (MINI_FROM: what it can be set to)
d.cityMinimap = true            -- ... over the six major cities' own maps too (off: their own maps alone)
d.soften = false                -- soften + paper grain zoomed in (its blur rests while the map moves)
d.underground = true            -- caves and pre-instance areas
d.gapMinimap = false            -- the minimap in land no zone map covers (experimental: off, that land is left as
                                --  the zone maps' blank parchment, an unfinished map)

local MINI_FADE = { 20, 34 }    -- zoom where the minimap mixes in (at minimapFrom 20: both move with it)
local DEEP_FADE = { 30, 48 }    -- ... and where it takes over, toward minimapDeep
local TERRAIN_FADE_RATIO = 3    -- the zoom multiplier from first terrain detail to full coverage
local MINI_FROM = { 1, 60, 1 }  -- minimapFrom's least (the whole world), most, step
mod.MINI_FROM = MINI_FROM
local miniFade, deepFade = { 20, 34 }, { 30, 48 }   -- (the fades as set: kept, not made each view)
local CITY_MINI = 0.5           -- the most the minimap shows over a city's own map
-- Terrain detail uses the normal zoom fade in cities. The city toggle controls the painted-map blend.
local function CityMost(terrainOn)
    if terrainOn then return 1 end
    return mod.db.cityMinimap == false and 0 or CITY_MINI
end
local GAP_FADE, GAP_MIX = { 4, 8 }, 0.6   -- ... and in the gaps between zones: where, and how strongly
local GAP_MAX = 220             -- tiles at most (it starts further out, so more are in view)
local SOFT_FADE = { 8, 18 }    -- ... the softening and grain
local UNDER_START, UNDER_FULL = 4, 1.8      -- view width / cave width where a cave starts / finishes surfacing
local UNDER_ZOOM = { 28, 40 }   -- ... and the zoom it waits for (a big one would rise over its whole zone)
-- (not waiting: a landmark you look at from further out, Blackrock Mountain's inside)
local UNDER_ZOOM_OF = { [33] = false }
-- (and a mountain's deeper floors never surface by themselves: they lie under its main one,
-- Blackrock Caverns and the way down to the Depths under Blackrock Mountain)
local UNDER_SKIP = { [34] = true, [35] = true }
local TILE = 1600 / 3           -- yards per minimap tile
-- the overlay: painted * (1 - mix) + mix * tint * mini. The minimap keeps its own colours,
-- softened (MINI_DESAT) and warmed toward the map's parchment (PAPER), with only a hint of
-- the zone's own colour (TONE_SHARE), so it sits in the painted map's palette without
-- being recoloured
local MINI_DESAT = 0.35
local PAPER = { 1, 0.93, 0.80 }
local TONE_SHARE = 0.25
local NATURAL_TONE = { 1, 1, 1 }
local DEFAULT_TONE = { 0.56, 0.45, 0.17 }    -- (the zone art's average, where a zone has no tone)

-- a tile's tint from a zone colour: the parchment warmth, a quarter of the way to the zone's
-- colour brought up to full brightness
local function Tint(tone)
	local top = math.max(tone[1], tone[2], tone[3], 1e-3)
	local r, g, b = tone[1] / top, tone[2] / top, tone[3] / top
	return PAPER[1] + (r - PAPER[1]) * TONE_SHARE, PAPER[2] + (g - PAPER[2]) * TONE_SHARE, PAPER[3] + (b - PAPER[3]) * TONE_SHARE
end

-- a battleground's minimap tiles look as the world's do (Battlegrounds.lua): the parchment's warmth, no
-- zone's colour (their maps have no tone)
function S.MiniTileLook(tex)
	tex:SetDesaturation(MINI_DESAT)
	tex:SetVertexColor(Tint(DEFAULT_TONE))
end

local function TileTone(u, v)
	local chain = S.ChainAt(u, v)
	return Tint(ns.MapTones and ns.MapTones[chain[#chain]] or DEFAULT_TONE)
end
local GRAIN = ns.Media.tex .. "MapGrain"
local TOOTH = ns.Media.tex .. "MapTooth"
-- each continent's game maps (its minimap tiles and caves) and each game map's continent (whose land its
-- minimap is drawn through): WoW Forever's two, or a client's own (ns.MapWorld.minimap, world.py)
local CONT_OF, CONT_MAP = { [1415] = { 0 }, [1414] = { 1 } }, { [0] = 1415, [1] = 1414 }
if ns.MapWorld and ns.MapWorld.minimap then
	CONT_OF, CONT_MAP = ns.MapWorld.minimap, {}
	local ids = {}
	for c in pairs(CONT_OF) do ids[#ids + 1] = c end
	table.sort(ids)                 -- (a game map two continents share: the first's land, the Eastern Kingdoms')
	for _, c in ipairs(ids) do
		for _, g in ipairs(CONT_OF[c]) do CONT_MAP[g] = CONT_MAP[g] or c end
	end
end

local function Smooth(x, r)
	local t = math.max(0, math.min(1, (x - r[1]) / (r[2] - r[1])))
	return t * t * (3 - 2 * t)
end

-- Both the slope and acceleration reach zero at the ends of the fade.
local function SmootherStep(t)
	return t * t * t * (t * (6 * t - 15) + 10)
end

-- the game maps (continent 0 / 1 ...) of the continent the view's centre is on: looked up again only once
-- the centre has moved a little (the game's lookup makes tables, and this runs every frame of a pan or zoom)
local lastCU, lastCV, lastCont
local function ContinentAt(u, v)
	if lastCU and math.abs(u - lastCU) < 0.002 and math.abs(v - lastCV) < 0.002 then return lastCont end
	lastCU, lastCV, lastCont = u, v, nil
	for _, id in ipairs(S.ChainAt(u, v)) do
		if CONT_OF[id] then lastCont = CONT_OF[id] break end
	end
	return lastCont
end

-- every game map (continent 0 / 1 ...) whose continent's map the view overlaps (one list, reused)
local contsInView = {}
local function ContinentsInView(u, v, hu, hv)
	local out = contsInView
	wipe(out)
	for mapID, conts in pairs(CONT_OF) do
		local l, r, t, b = S.Rect(mapID)
		if l and r > u - hu and l < u + hu and b > v - hv and t < v + hv then
			for _, cont in ipairs(conts) do
				if not tContains(out, cont) then out[#out + 1] = cont end
			end
		end
	end
	return out
end

--------------------------------------------------------------------------------
-- Minimap tiles
--------------------------------------------------------------------------------

local tiles, pool = {}, {}      -- cont * 4096 + index -> { texture }
local tileCount = 0
local fresh, spareLoads = {}, {}                -- { texture, when it was set }: set lately, not yet loaded (or given up on)
local function TrackLoad(texture)
	local entry = tremove(spareLoads) or {}
	entry[1], entry[2] = texture, GetTime()
	fresh[#fresh + 1] = entry
end

local TileKey = function(cont, tx, ty) return cont * 4096 + tx * 64 + ty end   -- (a number: no string a tile a frame)
local wantedTiles, wantedGap = {}, {}   -- (reused each update)

local function PlaceTerrainTile(tex, u0, v0, u1, v1)
	local w, h = S.Size()
	S.PlaceTerrainTile(tex, math.min(u0, u1) * w, math.min(v0, v1) * h, math.max(u0, u1) * w, math.max(v0, v1) * h)
end

-- a tile, through its continent's land (S.LandMask): the minimap's sea is left out
local function Tile(layer, fid, cont)
	local t = tremove(pool)
	if not t then
		t = { layer:CreateTexture(nil, "ARTWORK") }
	end
	local mask = CONT_MAP[cont] and S.LandMask and S.LandMask(layer, CONT_MAP[cont])
	if t.mask ~= mask then
		if t.mask then t[1]:RemoveMaskTexture(t.mask) end
		if mask then t[1]:AddMaskTexture(mask) end
		t.mask = mask
	end
	t.omCont = cont
	t[1].omTerrainFile, t[1].omTerrainMap, t[1].omTerrainLayer = fid, CONT_MAP[cont], 0
	t[1]:SetTexture(fid, nil, nil, "LINEAR")
	S.FadeIn(t[1], 0)                   -- (in toward its mix, not popping in: UpdateMinimap says where, S.SetAlphaSoft)
	t.omA = nil                 -- (its alpha set again: UpdateMinimap skips an unchanged one)
	return t
end

local function DropTile(key)
	local t = tiles[key]
	S.TerrainTilesChanged()
	t.omGone = nil
	for _, tex in ipairs(t) do tex:Hide(); S.UnplaceWorld(tex) end
	tiles[key] = nil
	tileCount = tileCount - 1
	pool[#pool + 1] = t
end

-- The smaller copies of the minimap (ns.MapMinimapLOD, tools/map-preview/minimaplod.py): its detail
-- from further out than its own tiles can be drawn (at most NATIVE_MAX of them per continent in view; over a
-- thousand). Each copy is cut into pieces of `per` tiles a side, tinted as the tiles are. Drawn
-- coarse under fine under the game's own tiles, their strengths set so the three add up to `mix`:
-- the finer takes over as fewer tiles are in view
local LOD = ns.Media.tex .. "MapMiniLOD\\"
local NATIVE_FROM = { 100, 34 }  -- upper bound on overlapping tiles as the game's own tiles take over
local NATIVE_MAX = NATIVE_FROM[1]
local NATIVE_ONLY_MAX = 64
local FINE_FROM = { 40, 24 }    -- tiles across the view where the finer copy starts / finishes taking over
local lodPieces, lodPool, wantedLOD = {}, {}, {}   -- key -> texture; free textures; (reused each update)
local lodSets = {}              -- (continent * 2 + level) -> { [col * 64 + row] = true }

local function LODSet(cont, level, keys)
	local k = cont * 2 + level
	if not lodSets[k] then
		local set = {}
		for _, key in ipairs(keys) do set[key] = true end
		lodSets[k] = set
	end
	return lodSets[k]
end

local function LODPiece(layer, cont, sub)
	local t = tremove(lodPool) or layer:CreateTexture(nil, "ARTWORK")
	t:SetDrawLayer("ARTWORK", sub)
	t.omNatural = nil
	t.omA = nil                 -- (see Tile)
	local mask = CONT_MAP[cont] and S.LandMask and S.LandMask(layer, CONT_MAP[cont])
	if t.omMask ~= mask then
		if t.omMask then t:RemoveMaskTexture(t.omMask) end
		if mask then t:AddMaskTexture(mask) end
		t.omMask = mask
	end
	return t
end

-- one copy's pieces over the tiles tx0 .. tx1, ty0 .. ty1, at `alpha`
local function ShowLOD(layer, cont, level, per, keys, tx0, tx1, ty0, ty1, alpha, natural)
	local set = LODSet(cont, level, keys)
	for col = math.max(0, math.floor(tx0 / per)), math.min(math.floor(63 / per), math.floor(tx1 / per)) do
		for row = math.max(0, math.floor(ty0 / per)), math.min(math.floor(63 / per), math.floor(ty1 / per)) do
			if set[col * 64 + row] then
				local key = ((cont * 2 + level) * 64 + col) * 64 + row
				wantedLOD[key] = true
				local t = lodPieces[key]
				if not t then
					local u0, v0 = S.FromYards(cont, (32 - row * per) * TILE, (32 - col * per) * TILE)
					local u1, v1 = S.FromYards(cont, (32 - (row + 1) * per) * TILE, (32 - (col + 1) * per) * TILE)
					if u0 and u1 then           -- (none for a piece off the stitched world: Outland's, on 530)
						t = LODPiece(layer, cont, -level)
                        t.omTerrainFile = LOD .. cont .. "_" .. per .. "_" .. col .. "_" .. row
                        t.omCont, t.omTerrainMap, t.omTerrainLayer = cont, CONT_MAP[cont], -level
                        t:SetTexture(t.omTerrainFile, nil, nil, "LINEAR")
						S.FadeIn(t, 0)
						t.omA = nil             -- (a pooled one's: set again below)
						lodPieces[key] = t
						S.TerrainTilesChanged()
						TrackLoad(t)
						PlaceTerrainTile(t, u0, v0, u1, v1)
						t:Show()
					end
				end
				if t then
					t.omGone = nil
					if t.omNatural ~= natural then
						t.omNatural = natural
						t:SetDesaturation(natural and 0 or MINI_DESAT)
					end
				end
				if t and t.omA ~= alpha then t.omA = alpha S.SetAlphaSoft(t, alpha) end
			end
		end
	end
end

-- The minimap's detail going out of a view is held a moment, at the current zoom weight, while what comes in loads: the
-- game draws nothing of a texture until its file is in, and the parchment showed through at each hand-over between
-- the game's tiles and the smaller copies, and each new piece coming into view (with Always, from the whole world, at
-- every zoom step). Held at least HOLD, longer while something new hasn't loaded (IsObjectLoaded), never past
-- HOLD_MOST; then let go, the view looked at again for it (a timer, once)
local HOLD, HOLD_MOST = 0.3, 1.2
local function Loaded(tex) return not tex.IsObjectLoaded or tex:IsObjectLoaded() end
local function Held(t, now, waiting)
	if not t.omGone then t.omGone = now end
	local age = now - t.omGone
	return age < HOLD or (waiting and age < HOLD_MOST)
end
S.MinimapHeld = Held            -- (tools/offline-test/caves.py)
local againSoon = false
local function LookAgain()
	if againSoon then return end
	againSoon = true
	C_Timer.After(0.1, function()
		againSoon = false
		local a = S.closeView.args
		if a and S.SetView then S.SetView(a[1], a[2], a[3], a[4], a[5], a[6]) end
	end)
end

S.exploredHooks[#S.exploredHooks + 1] = LookAgain

local function MinimapWaiting(now, shownOnly)
	for i = #fresh, 1, -1 do
		local f = fresh[i]
		-- A file that never arrives stops holding other tiles after HOLD_MOST.
        local texture = f[1]
        local fading = S.softIn and S.softIn.list[texture]
        if (shownOnly and not texture:IsShown()) or (not fading and Loaded(texture)) or now - f[2] >= HOLD_MOST then
            fresh[i] = fresh[#fresh]
            fresh[#fresh] = nil
            f[1], f[2] = nil, nil
            spareLoads[#spareLoads + 1] = f
		end
	end
	return #fresh > 0
end

-- The actual tile count changes when a view edge crosses a grid line, even during a
-- pan at fixed zoom. Blend by fractional size so those crossings cannot change opacity.
local function TerrainWeights(width, height, count, hasLOD, nativeOpacity)
	local across = math.max(width, height) + 1
	-- A span of w tile widths can overlap at most w + 2 tiles. Start the native
	-- fade only where it can run without ever hitting the native tile limit.
	local native = count <= NATIVE_ONLY_MAX and 1 or 0
	if hasLOD then
		local t = math.max(0, math.min(1, (NATIVE_FROM[1] - (width + 2) * (height + 2)) / (NATIVE_FROM[1] - NATIVE_FROM[2])))
		native = nativeOpacity * SmootherStep(t)
	end
	return native, Smooth(across, FINE_FROM)
end

-- The textures are anchored in world coordinates. Moving within the same tile
-- bounds only needs reconciliation if the blend changes or tiles are still loading.
local minimapPlan = { count = 0, byCont = {} }

-- A native tile edge can move within the same larger terrain piece.
-- Compare only the grids actually drawn at this zoom.
local function SameCoverage(p, x0, x1, y0, y1, count, a1, a2, a3)
	local moved = p.tx0 ~= x0 or p.tx1 ~= x1 or p.ty0 ~= y0 or p.ty1 ~= y1
	local native = count <= NATIVE_MAX and a3 > 0.005
	if native ~= (p.count <= NATIVE_MAX and p.a3 > 0.005) or (native and moved) then return false end
	if p.lods then
		for level, lv in ipairs(p.lods) do
			local active = (level == 1 and a2 or a1) > 0.005
			if active ~= ((level == 1 and p.a2 or p.a1) > 0.005) then return false end
			if active and moved then
				local per = lv[1]
				if math.floor(p.tx0 / per) ~= math.floor(x0 / per) or math.floor(p.tx1 / per) ~= math.floor(x1 / per)
					or math.floor(p.ty0 / per) ~= math.floor(y0 / per) or math.floor(p.ty1 / per) ~= math.floor(y1 / per) then return false end
			end
		end
	end
	return true
end

local function PlanMinimap(conts, u, v, hu, hv, mix)
    wipe(minimapPlan.byCont)
	local n = 0
	local changed, reselect, blend = false, false, false
	local nativeOpacity = math.max(0, math.min(1, tonumber(mod.db.nativeTerrainOpacity) or d.nativeTerrainOpacity))
	for _, cont in ipairs(conts) do
		local list = ns.MapMinimap and ns.MapMinimap[cont]
		local xa, ya, xb, yb
		if list and mix > 0.01 then
			xa, ya = S.ToYards(cont, u - hu, v - hv)
			xb, yb = S.ToYards(cont, u + hu, v + hv)
		end
		if xa and xb then
			local tx0, tx1 = math.floor(32 - math.max(ya, yb) / TILE), math.floor(32 - math.min(ya, yb) / TILE)
			local ty0, ty1 = math.floor(32 - math.max(xa, xb) / TILE), math.floor(32 - math.min(xa, xb) / TILE)
			local count = (tx1 - tx0 + 1) * (ty1 - ty0 + 1)
			local lods = ns.MapMinimapLOD and ns.MapMinimapLOD[cont]
			local wn, fine = TerrainWeights(math.abs(yb - ya) / TILE, math.abs(xb - xa) / TILE, count, lods ~= nil, nativeOpacity)
			local a3 = mix * wn
			local a2 = a3 < 1 and mix * (1 - wn) * fine / (1 - a3) or 0
			local a1 = mix * (1 - wn) * (1 - fine) / math.max(1e-3, (1 - a2) * (1 - a3))
			-- At full terrain opacity the coarse layer is completely covered
            -- by loaded detail. Leave it beneath missing or loading files.
            -- It uses the same land and exploration masks as the sharp layer.
            if mix == 1 and lods and lods[2] then a1 = 1 end
            -- Stable opacity at fixed zoom, despite roundoff in the projected viewport size.
			a1 = math.floor(a1 * 1024 + 0.5) / 1024
			a2 = math.floor(a2 * 1024 + 0.5) / 1024
			a3 = math.floor(a3 * 1024 + 0.5) / 1024
			n = n + 1
			local p = minimapPlan[n]
			if not p or p.cont ~= cont or p.list ~= list or p.lods ~= lods
				or p.tx0 ~= tx0 or p.tx1 ~= tx1 or p.ty0 ~= ty0 or p.ty1 ~= ty1
				or p.a1 ~= a1 or p.a2 ~= a2 or p.a3 ~= a3 then
				changed = true
				if not reselect then
					if not p or p.cont ~= cont or p.list ~= list or p.lods ~= lods
						or not SameCoverage(p, tx0, tx1, ty0, ty1, count, a1, a2, a3) then
						reselect = true
					elseif p.a1 ~= a1 or p.a2 ~= a2 or p.a3 ~= a3 then
						blend = true
					end
				end
				p = p or {}
				minimapPlan[n] = p
				p.cont, p.list, p.lods, p.count = cont, list, lods, count
				p.tx0, p.tx1, p.ty0, p.ty1 = tx0, tx1, ty0, ty1
				p.a1, p.a2, p.a3 = a1, a2, a3
			end
            minimapPlan.byCont[cont] = p
		end
	end
	reselect = reselect or minimapPlan.count ~= n
	minimapPlan.count = n
	return changed or reselect, reselect, blend
end

-- Only touch active tiles. SettleMinimap separately handles retiring tiles and outstanding loads.
local function BlendMinimap()
	for key in pairs(wantedTiles) do
		local t = tiles[key]
		local a = minimapPlan.byCont[t.omCont].a3
		if t.omA ~= a then t.omA = a S.SetAlphaSoft(t[1], a) end
	end
	for key in pairs(wantedLOD) do
		local t = lodPieces[key]
		if t then
			local p = minimapPlan.byCont[t.omCont]
			local a = math.min(1, t.omTerrainLayer == -1 and p.a2 or p.a1)
			if t.omA ~= a then t.omA = a S.SetAlphaSoft(t, a) end
		end
	end
end

local function SelectMinimapTiles(layer, natural)
	wipe(wantedTiles)
	wipe(wantedLOD)
	for i = 1, minimapPlan.count do
		local p = minimapPlan[i]
		local cont, list, lods, count = p.cont, p.list, p.lods, p.count
		local tx0, tx1, ty0, ty1 = p.tx0, p.tx1, p.ty0, p.ty1
		local a1, a2, a3 = p.a1, p.a2, p.a3
		if lods then
			for level, lv in ipairs(lods) do               -- (finest first)
				local a = level == 1 and a2 or a1
				if a > 0.005 then ShowLOD(layer, cont, level, lv[1], lv[2], tx0, tx1, ty0, ty1, math.min(1, a), natural) end
			end
		end
		if count <= NATIVE_MAX and a3 > 0.005 then
			for tx = math.max(0, tx0), math.min(63, tx1) do
				for ty = math.max(0, ty0), math.min(63, ty1) do
					local fid = list[tx * 64 + ty]
					local key = TileKey(cont, tx, ty)
					local t = fid and tiles[key]
					local u0, v0, u1, v1
					if fid and not t then
						u0, v0 = S.FromYards(cont, (32 - ty) * TILE, (32 - tx) * TILE)
						u1, v1 = S.FromYards(cont, (31 - ty) * TILE, (31 - tx) * TILE)
						if not (u0 and u1) then fid = nil end     -- (a tile off the stitched world)
					end
					if fid then
						wantedTiles[key] = true
						if not t then
							t = Tile(layer, fid, cont)
							tiles[key] = t
							S.TerrainTilesChanged()
							tileCount = tileCount + 1
							TrackLoad(t[1])
							t.u, t.v = (u0 + u1) / 2, (v0 + v1) / 2
							t.r, t.g, t.b = nil, nil, nil
							t.natural = nil
							for _, tex in ipairs(t) do
								PlaceTerrainTile(tex, u0, v0, u1, v1)
								tex:Show()
							end
						end
						if t.natural ~= natural then
							t.natural = natural
							t[1]:SetDesaturation(natural and 0 or MINI_DESAT)
							if natural then
								t[1]:SetVertexColor(1, 1, 1)
							else
								if not t.r then t.r, t.g, t.b = TileTone(t.u, t.v) end
								t[1]:SetVertexColor(t.r, t.g, t.b)
							end
						end
						t.omGone = nil
						if t.omA ~= a3 then t.omA = a3 S.SetAlphaSoft(t[1], a3) end
					end
				end
			end
		end
	end
end

-- Cache a departing tile for reversals, but never paint it more strongly
-- than its layer at the current zoom. No animation or extra frame callback.
local function RetainTile(t, tex, now, waiting)
    if not Held(t, now, waiting) then return false end
    local p = minimapPlan.byCont[t.omCont]
    local level = tex.omTerrainLayer
    local alpha = p and (level == 0 and p.a3 or level == -1 and p.a2 or p.a1) or 0
    if alpha <= 0.005 then alpha = 0 end
    if t.omA and t.omA > alpha then
        t.omA = alpha
        S.SetAlphaSoft(tex, alpha)
    end
    return true
end

-- A loading retry only needs to retire outgoing textures and update exploration copies.
local function SettleMinimap(desaturation, discardOutgoing)
	-- (what's gone from the view: held while what came in loads, then let go)
	local now = GetTime()
	local waiting = not discardOutgoing and MinimapWaiting(now)
	local held = false
	for key, t in pairs(tiles) do
		if not wantedTiles[key] then
			if not discardOutgoing and RetainTile(t, t[1], now, waiting) then held = true else DropTile(key) end
		end
	end
	for key, t in pairs(lodPieces) do
		if not wantedLOD[key] then
			if not discardOutgoing and RetainTile(t, t, now, waiting) then
				held = true
			else
				t.omGone = nil
				t:Hide(); S.UnplaceWorld(t)
				lodPieces[key] = nil
				S.TerrainTilesChanged()
				lodPool[#lodPool + 1] = t
			end
		end
	end
	if S.RevealTerrain then S.RevealTerrain(tiles, lodPieces, desaturation) end
	-- A wider reopen can drop textures while their files are still loading.
	if discardOutgoing then waiting = MinimapWaiting(now, true) end
    if minimapPlan.coverPending and not waiting then
        minimapPlan.coverPending = nil
        LookAgain()
    end
	minimapPlan.ready = not held and not waiting
	if not minimapPlan.ready and not minimapPlan.timer then
		minimapPlan.timer = true
		C_Timer.After(0.1, function()
			minimapPlan.timer = nil
			if minimapPlan.reconciled and not minimapPlan.ready then
				SettleMinimap(minimapPlan.natural and 0 or MINI_DESAT, false)
			end
		end)
	end
end

local function UpdateMinimap(layer, conts, u, v, hu, hv, mix, discardOutgoing, natural)
	local _, reselect, blend = PlanMinimap(conts, u, v, hu, hv, mix)
	local desaturation = natural and 0 or MINI_DESAT
	if reselect or not minimapPlan.reconciled
		or minimapPlan.layer ~= layer or minimapPlan.natural ~= natural then
		minimapPlan.reconciled = false
		SelectMinimapTiles(layer, natural)
		minimapPlan.layer, minimapPlan.natural = layer, natural
		minimapPlan.ready = false
		minimapPlan.reconciled = true
	elseif blend then
		minimapPlan.reconciled = false
		BlendMinimap()
		minimapPlan.reconciled = true
	end
	if not minimapPlan.ready then
		SettleMinimap(desaturation, discardOutgoing)
	elseif S.RevealTerrain then
		-- Exploration can change independently of the source tiles.
		S.RevealTerrain(tiles, lodPieces, desaturation)
	end
end

--------------------------------------------------------------------------------
-- The minimap in the gaps (experimental): land no zone map covers (west of Searing Gorge,
-- Mount Hyjal ...) gets the game's minimap of it, from further out than the close-up
-- overlay. Drawn under every zone, through a soft mask of the gaps (MapGapMask), so it
-- fades out at their edges; void tiles past the world's edge are left out (gapfill.py);
-- tinted with the nearest zone's colour.
--------------------------------------------------------------------------------

local gapTiles, gapPools = {}, {}   -- key -> texture; continent -> its free textures (each masked by its land)
local gapKeys = {}              -- sorted tile indices by continent map ID

local function GapKeys(mapID)
	local keys = gapKeys[mapID]
	if not keys then
		keys = {}
		local seen = {}
		for _, key in ipairs(ns.MapGaps.minimap and ns.MapGaps.minimap[mapID] or {}) do
			if not seen[key] then
				seen[key] = true
				keys[#keys + 1] = key
			end
		end
		table.sort(keys)
		gapKeys[mapID] = keys
	end
	return keys
end

local function FirstGapAtOrAfter(keys, index)
	local first, last = 1, #keys + 1
	while first < last do
		local middle = math.floor((first + last) / 2)
		if keys[middle] < index then first = middle + 1 else last = middle end
	end
	return first
end

-- the nearest zone's colour, looking a little way round a point in a gap
local GAP_REACH = { 0, 0.004, 0.009, 0.016 }
local function GapTone(u, v)
	for _, reach in ipairs(GAP_REACH) do
		for k = 0, reach > 0 and 7 or 0 do
			local a = k * math.pi / 4
			local chain = S.ChainAt(u + math.cos(a) * reach, v + math.sin(a) * reach * 1.5)
			local tone = ns.MapTones and ns.MapTones[chain[#chain]]
			if tone then return tone end
		end
	end
	return DEFAULT_TONE
end

local function UpdateGapMinimap(conts, u, v, hu, hv, alpha)
	local wanted, n = wantedGap, 0
	wipe(wanted)
	local layer = alpha > 0.01 and ns.MapGaps and S.GapLayer and S.GapLayer()
	for i = 1, layer and #conts or 0 do
		if n == GAP_MAX then break end
		local cont = conts[i]
		local list = ns.MapMinimap and ns.MapMinimap[cont]
		local mapID = CONT_MAP[cont]
		local landMask = list and mapID and S.GapMask and S.GapMask(mapID)
		local xa, ya, xb, yb
		if landMask then
			xa, ya = S.ToYards(cont, u - hu, v - hv)
			xb, yb = S.ToYards(cont, u + hu, v + hv)
		end
		if xa and xb then
			local keys = GapKeys(mapID)
			local pool = gapPools[cont] or {}
			gapPools[cont] = pool
			local tx0, tx1 = math.floor(32 - math.max(ya, yb) / TILE), math.floor(32 - math.min(ya, yb) / TILE)
			local ty0, ty1 = math.floor(32 - math.max(xa, xb) / TILE), math.floor(32 - math.min(xa, xb) / TILE)
			-- Visit only gap tiles, in the same row and column order as the full rectangle.
			if #keys > 0 then
				tx0 = math.max(tx0, math.ceil((keys[1] - ty1) / 64))
				tx1 = math.min(tx1, math.floor((keys[#keys] - ty0) / 64))
			else
				tx1 = tx0 - 1
			end
			for tx = tx0, tx1 do
				local row = tx * 64
				for k = FirstGapAtOrAfter(keys, row + ty0), #keys do
					local index = keys[k]
					if index > row + ty1 then break end
					local fid = list[index]
					if fid then
						n = n + 1
						local ty = index - row
						local key = TileKey(cont, tx, ty)
						wanted[key] = true
						local tex = gapTiles[key]
						if not tex then
							local u0, v0 = S.FromYards(cont, (32 - ty) * TILE, (32 - tx) * TILE)
							local u1, v1 = S.FromYards(cont, (31 - ty) * TILE, (31 - tx) * TILE)
							tex = tremove(pool)
							if not tex then
								tex = layer:CreateTexture(nil, "ARTWORK", nil, 5)
								tex:SetDesaturation(MINI_DESAT)
								tex:AddMaskTexture(landMask)
								tex.cont = cont
							end
							tex:SetTexture(fid, nil, nil, "LINEAR")
							S.FadeIn(tex, 0)
							tex:SetVertexColor(Tint(GapTone((u0 + u1) / 2, (v0 + v1) / 2)))
							PlaceTerrainTile(tex, u0, v0, u1, v1)
							tex:Show()
							tex.omA = nil
							gapTiles[key] = tex
						end
						if tex.omA ~= alpha then
							tex.omA = alpha
							S.SetAlphaSoft(tex, alpha)
						end
						if n == GAP_MAX then break end
					end
				end
				if n == GAP_MAX then break end
			end
		end
	end
	for key, tex in pairs(gapTiles) do
		if not wanted[key] then
			tex:Hide()
			S.UnplaceWorld(tex)
			gapTiles[key] = nil
			local pool = gapPools[tex.cont] or {}
			gapPools[tex.cont] = pool
			pool[#pool + 1] = tex
		end
	end
	return n
end

--------------------------------------------------------------------------------
-- Paper grain: two octaves each of mottling and tooth, laid on the map (they move
-- with it) and crossfaded so the grain always looks the same size on screen
--------------------------------------------------------------------------------

local grain
-- (laid over a box well past the view, as the sea's: the grain is fixed on the world, so a pan
-- lays it again only near the box's edge; a zoom or a change of strength, every time)
local GRAIN_BOX = 1.8           -- the box's half extents, of the view's
local grainBox = {}             -- { u0, v0, u1, v1, hu =, amount = } as last laid

local function UpdateGrain(layer, u, v, hu, hv, amount)
	if not grain then
		grain = {}
		for i, spec in ipairs({ { GRAIN, 1 }, { GRAIN, 2 }, { TOOTH, 1 }, { TOOTH, 2 } }) do
			local tex = layer:CreateTexture(nil, "OVERLAY", nil, i)
			tex:SetTexture(spec[1], "REPEAT", "REPEAT")
			grain[i] = { tex = tex, octave = spec[2], tooth = spec[1] == TOOTH }
		end
	end
	local gb = grainBox
	if amount <= 0.01 then
		if gb.amount ~= 0 then
			for _, g in ipairs(grain) do g.tex:Hide() end
			gb.amount = 0
		end
		return
	end
	if gb.hu == hu and gb.amount == amount and u - hu * 1.2 > gb[1] and u + hu * 1.2 < gb[3]
		and v - hv * 1.2 > gb[2] and v + hv * 1.2 < gb[4] then return end
	local W, H = S.Size()
	local u0, u1, v0, v1 = u - hu * GRAIN_BOX, u + hu * GRAIN_BOX, v - hv * GRAIN_BOX, v + hv * GRAIN_BOX
	gb[1], gb[2], gb[3], gb[4], gb.hu, gb.amount = u0, v0, u1, v1, hu, amount
	local want = math.log(hu * 2 * W * 0.35) / math.log(2)      -- a mottle tile ~ a third of the view
	local n = math.floor(want)
	local f = want - n
	for _, g in ipairs(grain) do
		local size = 2 ^ (n + g.octave - 1) / (g.tooth and 6 or 1)          -- world units
		local a = (g.octave == 1 and (1 - f) or f) * amount * (g.tooth and 0.9 or 0.7)
		g.tex:SetTexCoord(u0 * W / size, u1 * W / size, v0 * H / size, v1 * H / size)
		S.PlaceWorld(g.tex, u0, v0, u1, v1)
		g.tex:SetAlpha(a)
		g.tex:SetShown(a > 0.004)   -- (an octave crossfaded out still costs the whole view: hidden)
	end
end

--------------------------------------------------------------------------------
-- Underground: caves and pre-instance areas. Blizzard's own cave maps (ns.MapCaves: its micro maps,
-- frameless through MapCave masks), and every other cave and underground area as the game's minimap
-- draws it inside (ns.MapCaveMinimap, tools/map-caves/minimap.py: its WMOs' minimap pictures, each a
-- square turned as the cave lies). Blizzard's are keyed by their map ID, the minimap's by minus
-- their place in its list.
--------------------------------------------------------------------------------

local caves = {}                -- key -> { frame }, or false
local rects = {}                -- key -> { u0, v0, u1, v1 } (normalized)
local EMPTY = {}
local dim

local function CaveRect(c)
	-- the art covers its world box (UiMin / UiMax are almost always 0..1)
	local u0, v0 = S.FromYards(c[2], c[5], c[6])       -- north-west: max X, max Y
	local u1, v1 = S.FromYards(c[2], c[3], c[4])
	if not u0 or not u1 then return end
	return math.min(u0, u1), math.min(v0, v1), math.max(u0, u1), math.max(v0, v1)
end

-- a minimap cave's box: { continent, minX, minY, maxX, maxY (yards), pictures }
local function MiniRect(c)
	local u0, v0 = S.FromYards(c[1], c[4], c[5])
	local u1, v1 = S.FromYards(c[1], c[2], c[3])
	if not u0 or not u1 then return end
	return math.min(u0, u1), math.min(v0, v1), math.max(u0, u1), math.max(v0, v1)
end

-- any cave's box on the world, worked out once
local function RectOf(key)
	local r = rects[key]
	if r then return r end
	local u0, v0, u1, v1
	if key > 0 then
		u0, v0, u1, v1 = CaveRect(ns.MapCaves[key])
	else
		u0, v0, u1, v1 = MiniRect(ns.MapCaveMinimap[-key])
	end
	if not u0 then return end
	r = { u0, v0, u1, v1 }
	rects[key] = r
	return r
end

local function Cave(layer, id, c)
	local u0, v0, u1, v1 = CaveRect(c)
	if not u0 then return false end
	local frame = CreateFrame("Frame", nil, layer)
	frame:SetAllPoints(layer)
	frame:SetFrameLevel(layer:GetFrameLevel() + 1)
	local mask = frame:CreateMaskTexture()
	mask:SetTexture(S.CaveMasks .. id, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	S.PlaceWorld(mask, u0, v0, u1, v1)
	local tw, th = (u1 - u0) / (1002 / 256), (v1 - v0) / (668 / 256)   -- one 256 px tile in world units
	for n, fid in ipairs(c[11]) do
		local col, row = (n - 1) % 4, math.floor((n - 1) / 4)
		local pw, ph = math.min(256, 1002 - col * 256), math.min(256, 668 - row * 256)
		local tex = frame:CreateTexture(nil, "ARTWORK")
		tex:SetTexture(fid, nil, nil, "TRILINEAR")
		S.FadeIn(tex)
		tex:SetTexCoord(0, pw / 256, 0, ph / 256)
		local x0, y0 = u0 + col * tw, v0 + row * th
		local x1 = math.min(u1, u0 + (col + 1) * tw)
        local y1 = math.min(v1, v0 + (row + 1) * th)
        PlaceTerrainTile(tex, x0, y0, x1, y1)
		tex:AddMaskTexture(mask)
	end
	return { frame = frame }
end

-- normalized world units a yard on a continent: east-west (u), north-south (v)
local perYard = {}
local function PerYard(cont)
	local k = perYard[cont]
	if not k then
		local u0, v0 = S.FromYards(cont, 0, 0)
		local u1 = S.FromYards(cont, 0, 1000)
		local _, v1 = S.FromYards(cont, 1000, 0)
		if not (u0 and u1 and v1) then return end
		k = { math.abs(u1 - u0) / 1000, math.abs(v1 - v0) / 1000 }
		perYard[cont] = k
	end
	return k[1], k[2]
end

-- the game's minimap of a place inside (a cave, an underground city): its pictures (file, centre X, Y,
-- side in yards, rotation, u1, v0), each a square around the block's picture (its texcoords past the
-- picture: clamped to nothing) turned about its centre; lowest floor first, under the ones above it.
-- On `frame`, in its draw layer `layer`, toned r, g, b; returns the textures
local function Pictures(frame, c, layer, r, g, b)
	local ku, kv = PerYard(c[1])
	local out = {}
	if not ku then return out end
	local p = c[6]
	local n = #p / 7
	for i = 1, n do
		local j = (i - 1) * 7
		local u, v = S.FromYards(c[1], p[j + 2], p[j + 3])
		if u then
			local hu, hv = p[j + 4] / 2 * ku, p[j + 4] / 2 * kv
			local tex = frame:CreateTexture(nil, layer, nil, math.min(7, math.floor((i - 1) * 16 / n) - 8))
			tex:SetTexture(p[j + 1], "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", "TRILINEAR")
			tex:SetTexCoord(0, p[j + 6], p[j + 7], 1)
			tex:SetRotation(p[j + 5])
			tex:SetDesaturation(MINI_DESAT)
			tex:SetVertexColor(r, g, b)
			tex.omWorld = { u - hu, v - hv, u + hu, v + hv }
			S.PlaceWorld(tex, u - hu, v - hv, u + hu, v + hv)
			out[#out + 1] = tex
		end
	end
	return out
end

-- a cave from the game's minimap, toned as the minimap is up close
local function MiniCave(layer, c)
	if not PerYard(c[1]) then return false end
	local frame = CreateFrame("Frame", nil, layer)
	frame:SetAllPoints(layer)
	frame:SetFrameLevel(layer:GetFrameLevel() + 1)
	Pictures(frame, c, "ARTWORK", PAPER[1], PAPER[2], PAPER[3])
	return { frame = frame }
end

local function CaveFrame(layer, key)
	local cave = caves[key]
	if cave == nil then
		if key > 0 then cave = Cave(layer, key, ns.MapCaves[key]) else cave = MiniCave(layer, ns.MapCaveMinimap[-key]) end
		caves[key] = cave
	end
	return cave
end

-- one floor per place: a cave or dungeon entrance with several floors in one spot (Tiragarde
-- Keep ...) shows its first
local primary
local function PrimaryOf(c)
	if not primary then
		primary = {}
		for k, cc in pairs(ns.MapCaves or EMPTY) do
			if not UNDER_SKIP[k] and (not primary[cc[1]] or k < primary[cc[1]]) then primary[cc[1]] = k end
		end
	end
	return primary[c[1]]
end
local function Primary(id, c) return PrimaryOf(c) == id end

-- Every cave in view surfaces by how much of the view it fills (UNDER_START .. UNDER_FULL of its
-- longer side) once the zoom is deep enough (UNDER_ZOOM), and stays while it's on screen. The surface
-- above dims and softens for the one you're centred on only, so panning about doesn't darken the
-- whole map.
local underShown, underNext = {}, {}
local underCandidates, underBox, underConts = {}, {}, {}
local UNDER_RANGE = { UNDER_FULL, UNDER_START }
local FOCUS_RANGE = { 0.35, 0.8 }
local function NearbyCaves(conts, u, v, hu, hv, deep)
	local l, r, t, b = u - hu, u + hu, v - hv, v + hv
	local box = underBox
	if box.ready and box.deep == deep and l >= box[1] and r <= box[2] and t >= box[3] and b <= box[4]
		and hu >= box.hu / 2 and hv >= box.hv / 2 and #conts == #underConts then
		local same = true
		for i, cont in ipairs(conts) do
			if cont ~= underConts[i] then same = false break end
		end
		if same then return underCandidates end
	end
	-- Keep a margin so small pans reuse the shortlist. Surface still clips to the exact viewport.
	l, r, t, b = l - hu / 2, r + hu / 2, t - hv / 2, b + hv / 2
	wipe(underCandidates)
	wipe(underConts)
	for i, cont in ipairs(conts) do underConts[i] = cont end
	local function Keep(key)
		local rect = RectOf(key)
		-- Retry unprojected caves on use in case the map projection becomes available later.
		if not rect or (rect[3] > l and rect[1] < r and rect[4] > t and rect[2] < b) then
			underCandidates[#underCandidates + 1] = key
		end
	end
	local maps = ns.MapCaves or EMPTY
	for id in pairs(deep and maps or UNDER_ZOOM_OF) do
		local c = maps[id]
		if c and tContains(conts, c[2]) and not UNDER_SKIP[id] and Primary(id, c) then Keep(id) end
	end
	if deep then
		for i, c in ipairs(ns.MapCaveMinimap or EMPTY) do
			if tContains(conts, c[1]) then Keep(-i) end
		end
	end
	box[1], box[2], box[3], box[4], box.hu, box.hv = l, r, t, b, hu, hv
	box.deep, box.ready = deep, true
	return underCandidates
end

local function Surface(shown, key, r, u, v, hu, hv, steps, focus)
	if not (r[3] > u - hu and r[1] < u + hu and r[4] > v - hv and r[2] < v + hv) then return focus end
	local fill = math.min((2 * hu) / (r[3] - r[1]), (2 * hv) / (r[4] - r[2]))   -- view / cave, its longer way
	local tz = 1 - Smooth(fill, UNDER_RANGE)
	local wait = UNDER_ZOOM_OF[key]
	if wait == nil then wait = UNDER_ZOOM end
	if wait then tz = tz * Smooth(steps, wait) end
	if tz <= 0.01 then return focus end
	-- (not one under land still unexplored, while that's hidden)
	if S.HiddenAt and S.HiddenAt((r[1] + r[3]) / 2, (r[2] + r[4]) / 2) then return focus end
	shown[key] = tz
	local off = math.max(math.abs((r[1] + r[3]) / 2 - u) / hu, math.abs((r[2] + r[4]) / 2 - v) / hv)
	return math.max(focus, tz * (1 - Smooth(off, FOCUS_RANGE)))
end

local function UpdateUnderground(layer, conts, u, v, hu, hv, steps)
	local shown, focus = underNext, 0
	wipe(shown)
	if mod.db.underground and conts and #conts > 0 then
		local candidates = NearbyCaves(conts, u, v, hu, hv, steps > UNDER_ZOOM[1])
		for _, key in ipairs(candidates) do
			local r = rects[key] or RectOf(key)
			if r then focus = Surface(shown, key, r, u, v, hu, hv, steps, focus) end
		end
	end
	for key in pairs(underShown) do
		local cave = caves[key]
		if cave and not shown[key] then cave.frame:Hide() end
	end
	for key, t in pairs(shown) do
		local cave = CaveFrame(layer, key)
		if cave then
			local previous = underShown[key]
			if not previous then cave.frame:Show() end
			if t ~= previous then cave.frame:SetAlpha(t) end
		end
	end
	underShown, underNext = shown, underShown
	if focus > 0.01 then
		if not dim then
			dim = layer:CreateTexture(nil, "BACKGROUND")
			dim:SetColorTexture(0.05, 0.035, 0.02, 1)
		end
		S.PlaceWorld(dim, u - hu * 1.5, v - hv * 1.5, u + hu * 1.5, v + hv * 1.5)
		dim:SetAlpha(0.45 * focus)
		if not dim:IsShown() then dim:Show() end
	elseif dim and dim:IsShown() then
		dim:Hide()
		dim:ClearAllPoints()
		S.UnplaceWorld(dim)
	end
	S.SetUnderground(focus)
	return focus
end

-- the cave holding a world position (yards), for the entrance icons: Blizzard's map of it, else the
-- minimap's
function S.CaveAt(cont, x, y)
	for id, c in pairs(ns.MapCaves or EMPTY) do
		if c[2] == cont and x >= c[3] and x <= c[5] and y >= c[4] and y <= c[6] then
			local r = RectOf(id)
			if r then return id, r[1], r[2], r[3], r[4] end
		end
	end
	for i, c in ipairs(ns.MapCaveMinimap or EMPTY) do
		if c[1] == cont and x >= c[2] and x <= c[4] and y >= c[3] and y <= c[5] then
			local r = RectOf(-i)
			if r then return -i, r[1], r[2], r[3], r[4] end
		end
	end
end

-- the smallest cave round a world point (normalized), with a margin: WorldMap.lua lets the zoom go on
-- in over one, until its map fills the view
local CAVE_MARGIN = 0.25         -- (of its size, each side)
local function Nearest(r, u, v, best, area)
	local mu, mv = (r[3] - r[1]) * CAVE_MARGIN, (r[4] - r[2]) * CAVE_MARGIN
	if u < r[1] - mu or u > r[3] + mu or v < r[2] - mv or v > r[4] + mv then return best, area end
	local a = (r[3] - r[1]) * (r[4] - r[2])
	if not area or a < area then return r, a end
	return best, area
end
function S.CaveRectAt(u, v)
	if not mod.db.underground then return end
	local best, area
	for id in pairs(ns.MapCaves or EMPTY) do
		local r = not UNDER_SKIP[id] and RectOf(id)
		if r then best, area = Nearest(r, u, v, best, area) end
	end
	for i in ipairs(ns.MapCaveMinimap or EMPTY) do
		local r = RectOf(-i)
		if r then best, area = Nearest(r, u, v, best, area) end
	end
	if best then return best[1], best[2], best[3], best[4] end
end

-- the zoom the map opens at on you in a cave (Nav.lua's SavedView): where the cave holding a world point
-- (normalized) has come all the way up (UNDER_FULL of the view, past the zoom it waits for), for a view of
-- half extents hu, hv (normalized) at zoom 1. Of the boxes holding the point the smallest; a floor that doesn't
-- surface by itself stands for its place's first (Primary). nil: no cave there, or none that would come up
local function Holding(r, u, v)
	if r and u >= r[1] and u <= r[3] and v >= r[2] and v <= r[4] then return (r[3] - r[1]) * (r[4] - r[2]) end
end
function S.CaveZoomAt(u, v, hu, hv)
	if not mod.db.underground then return end
	local key, area
	for id, c in pairs(ns.MapCaves or EMPTY) do
		local a, k = Holding(RectOf(id), u, v), PrimaryOf(c)
		if a and k and (not area or a < area) then key, area = k, a end
	end
	for i in ipairs(ns.MapCaveMinimap or EMPTY) do
		local a = Holding(RectOf(-i), u, v)
		if a and (not area or a < area) then key, area = -i, a end
	end
	local r = key and RectOf(key)
	-- (not one under land still unexplored, while that's hidden: it stays down, Surface)
	if not r or (S.HiddenAt and S.HiddenAt((r[1] + r[3]) / 2, (r[2] + r[4]) / 2)) then return end
	local wait = UNDER_ZOOM_OF[key]
	if wait == nil then wait = UNDER_ZOOM end
	local fits = math.min(2 * hu / (r[3] - r[1]), 2 * hv / (r[4] - r[2]))   -- (the zoom it just fills the view at)
	-- (the wait is in the layers' steps: the zoom over ns.ClientMaps.zoom, as WorldMap.lua feeds S.SetView)
	return math.max(fits / UNDER_FULL, wait and wait[2] * (ns.ClientMaps and ns.ClientMaps.zoom or 1) or 0)
end

--------------------------------------------------------------------------------
-- The underground cities (Ironforge, Undercity): the minimap over them is the surface's (Ironforge's
-- mountain, the ruins over the Undercity), kept off them (S.CityCover). Inside, the game's minimap draws
-- the city's own WMO (ns.MapCityMinimap, tools/map-caves/minimap.py): its pictures go over the city's own
-- map, on its frame (S.UndergroundCity: shown, culled and faded in with it), as the minimap goes over a
-- city in the open, with the same opacity rules as a surface city. Not a cave:
-- nothing dims round it
--------------------------------------------------------------------------------

local cityPics = {}             -- city mapID -> { its textures, tone =, alpha =, dark = }, or false

local function CityPictures(mapID, c)
	local frame = S.UndergroundCity and S.UndergroundCity(mapID)
	local l, r, t, b = S.Rect(mapID)
	if not frame or not l then return false end
	local tone = { TileTone((l + r) / 2, (t + b) / 2) }    -- (the minimap's own tint there)
	local pics = Pictures(frame, c, "OVERLAY", tone[1], tone[2], tone[3])
	pics.tone = tone
	for _, tex in ipairs(pics) do                -- (shown, and anchored, once there's some of it)
		tex:Hide()
		tex:ClearAllPoints()
		S.UnplaceWorld(tex)
	end
	pics.shown = false
	return pics
end

local function UpdateCityMinimap(u, v, hu, hv, mix, natural)
	for mapID, c in pairs(ns.MapCityMinimap or EMPTY) do
		local pics = cityPics[mapID]
		local frame, hidden, dark = S.UndergroundCity(mapID)
		local l, r, t, b = S.Rect(mapID)
		-- (in view, and its map come in: at alpha 0 they'd still cost their size to draw)
        local frameAlpha = frame and frame:GetAlpha() or 0
        local near = frameAlpha > 0.004 and not hidden and l and r > u - hu and l < u + hu and b > v - hv and t < v + hv
		if pics == nil and near and mix > 0.004 then
			pics = CityPictures(mapID, c)
			cityPics[mapID] = pics
		end
		if pics then
            local a = 0
            if near then
                -- In terrain mode the parent frame already contributes part of the shared zoom fade.
                a = natural and math.min(1, mix / frameAlpha) or math.min(mix, CityMost(false))
            end
			if pics.alpha ~= a then
				pics.alpha = a
				-- (hidden, they let go of their anchors: the game lays out again on every frame of a pan
				-- whatever hangs from the map, shown or not)
				local show = a > 0
				for _, tex in ipairs(pics) do
					tex:SetAlpha(a)
					if show ~= pics.shown then
						if show then
							S.PlaceWorld(tex, tex.omWorld[1], tex.omWorld[2], tex.omWorld[3], tex.omWorld[4])
						else
							tex:ClearAllPoints()
							S.UnplaceWorld(tex)
						end
						tex:SetShown(show)
					end
				end
				pics.shown = show
			end
			if pics.dark ~= dark or pics.natural ~= natural then
				pics.dark, pics.natural = dark, natural
				local tone = natural and NATURAL_TONE or pics.tone
				local desaturation = natural and 0 or MINI_DESAT
				for _, tex in ipairs(pics) do
					tex:SetVertexColor(tone[1] * (dark and dark[1] or 1), tone[2] * (dark and dark[2] or 1), tone[3] * (dark and dark[3] or 1))
					tex:SetDesaturation(dark and math.max(desaturation, dark[4]) or desaturation)
				end
			end
		end
	end
end

--------------------------------------------------------------------------------

-- each part runs on its own: one failing (a client difference) mustn't take the others
-- with it. Its error is reported once, and /devsmap status lists it.
local failed = {}
S.closeFailed = failed
local stepMs = {}               -- each step's time (ms, smoothed) and its worst, for /devsmap status
S.closeSteps = stepMs
local function Try(name, fn, ...)
	local start = debugprofilestop and debugprofilestop()
	local ok, a, b = pcall(fn, ...)
	if start then
		local ms = debugprofilestop() - start
		local s = stepMs[name] or { ms = ms, worst = 0 }
		s.ms, s.worst = s.ms * 0.9 + ms * 0.1, math.max(s.worst, ms)
		stepMs[name] = s
	end
	if ok then return a, b end
	if not failed[name] then
		failed[name] = tostring(a)
		geterrorhandler()(("DeV’s World Map %s: %s"):format(name, tostring(a)))
	end
end

-- the view: centre (normalized), half extents (normalized), zoom (by the area in view: WorldMap.lua's
-- DetailK), and `steps`: the plain zoom, from the whole world fitting, as far as the wheel has gone.
-- The minimap's fades go by that: the same wheel turns in a small window or full screen (by the
-- area, the full screen's wide view took it in later)
-- the blur rests while the map moves: its four copies of every zone in view are laid out again
-- on every frame of a zoom or pan (about 60 ms a zoom frame and 8 ms a pan frame at 16x,
-- /devsmap bench); back `after` seconds once it stops. A lone view update (the map opening, a
-- setting changed) applies it at once: it rests from the second update in a row (`gap` apart at most).
-- It comes back `step` zones a frame: all at once, it was one long frame each time the map stopped,
-- which the next wheel notch, a moment later, landed on. `after` is longer than a pause between
-- notches, so zooming in notch by notch keeps it resting; a zoom starting again stops the return
local BlurRest = { frame = CreateFrame("Frame"), args = {}, at = -10, after = 0.35, gap = 0.1, step = 2 }
BlurRest.frame:Hide()
BlurRest.frame:SetScript("OnUpdate", function(self)
	if mod.Zooming and mod.Zooming() then BlurRest.at = GetTime() return end
	if GetTime() - BlurRest.at < BlurRest.after then return end
	local a = BlurRest.args
	local done = Try("blur", S.SetBlur, a[1], a[2], a[3], a[4], a[5], BlurRest.step)
	if done ~= false then self:Hide() end
end)

S.closeView = {}
function S.SetView(u, v, hu, hv, zoom, steps, reopening)
	steps = steps or zoom
	local L = S.closeLayers
	if not L then return end
	if not ns.Safe.Finite(u, v, hu, hv, zoom) then return end   -- (not a view: #261's NaN)
	local cv = S.closeView
	-- A wider opening shouldn't briefly show the close-up tiles from the last view.
	local discardOutgoing = reopening and cv.args and steps < cv.args[6] - 1e-3
	local start = debugprofilestop and debugprofilestop()
	cv.zoom, cv.time, cv.updates = zoom, GetTime(), (cv.updates or 0) + 1
	cv.args = cv.args or {}
	cv.args[1], cv.args[2], cv.args[3], cv.args[4], cv.args[5], cv.args[6] = u, v, hu, hv, zoom, steps   -- (LookAgain)
	local cont = Try("continent", ContinentAt, u, v)
	Try("sea", S.SetSea, u, v, hu, hv)
	Try("culling", S.Cull, u - hu, v - hv, u + hu, v + hv)
	local soft = mod.db.soften and Smooth(zoom, SOFT_FADE) or 0
	cv.soft = soft
	local now = GetTime()
	local moving = (mod.Zooming and mod.Zooming()) or now - BlurRest.at < BlurRest.gap
	BlurRest.at = now
	local blur = soft               -- (the grain still goes by soft: only the blur rests)
	if soft > 0 and moving then
		local a = BlurRest.args
		a[1], a[2], a[3], a[4], a[5] = soft, u - hu, v - hv, u + hu, v + hv
		BlurRest.frame:Show()
		blur = 0
	else
		BlurRest.frame:Hide()       -- (applied now: an older one waiting would undo it)
	end
	local terrain = ns.MapMinimapLOD ~= nil and mod.db.terrainView == true   -- (no smaller copies: only offered where they exist)
	local all = terrain and mod.db.terrainAll                  -- (the whole-world view too, not only up close)
	Try("blur", S.SetBlur, blur, u - hu, v - hv, u + hu, v + hv)
	local mix = 0
	if terrain then
		local from = mod.db.terrainFrom or d.terrainFrom
		if all or from <= MINI_FROM[1] then
			mix = 1
		else
			local limit = mod.db.maxZoom / (ns.ClientMaps and ns.ClientMaps.zoom or 1)
			-- Fit the longer fade under low zoom limits where possible, preserving at least the previous span.
			local full = math.min(from * TERRAIN_FADE_RATIO, math.max(from * 2, limit))
			-- The wheel changes zoom by a ratio, so use log zoom for consistent progress per notch.
			local t = math.max(0, math.min(1, math.log(steps / from) / math.log(full / from)))
			mix = SmootherStep(t)
		end
	elseif not ns.MapMinimapLOD then
		local base = mod.db.minimap and mod.db.minimapMix or 0
		local from = mod.db.minimapFrom or MINI_FADE[1]
		local k = from / MINI_FADE[1]
		local deep = math.max(1, k) -- the take-over toward minimapDeep can move later, never sooner
		miniFade[1], miniFade[2] = from, MINI_FADE[2] * k
		deepFade[1], deepFade[2] = DEEP_FADE[1] * deep, DEEP_FADE[2] * deep
		local most = mod.db.minimapDeep or 1
		mix = math.min(base, most) * (from <= MINI_FROM[1] and 1 or Smooth(steps, miniFade))
		if base > 0 then mix = mix + (most - mix) * Smooth(steps, deepFade) end
	end
	-- (the painted map goes only where the imagery is at full strength: up close, or from the whole
	-- world with terrainAll. Further out the painted map leads, the imagery mixing in over it as the
	-- minimap does: hiding the zones from the whole world up left the continent art alone at 20x)
    local restrictTerrain = terrain and mod.Unexplored() == "hide"
    local cover = terrain and mix >= 0.999 and not restrictTerrain
    minimapPlan.coverPending = nil
    -- The source tiles supply coordinates and fades for the explored copies.
    -- Hide the raw layer so unmapped ground cannot show through at any zoom.
    L.minimap:SetShown(not restrictTerrain)
    local inside = mix
    -- Underground city art covers the surface locally in terrain mode.
    if not terrain and mix > 0 then mix = mix * (1 - (Try("cities", S.CityCover, u, v) or 0)) end
    -- In painted-map mode, ease down to the city limit as its plan takes over.
    local cityMost = CityMost(terrain)
    if mix > cityMost then
        local city = Try("surface cities", S.SurfaceCityCover, u, v) or 0
        mix = mix + (cityMost - mix) * city
    end
	cv.mix = mix
	if S.MinimapShown then S.MinimapShown(mix > 0.004, terrain) end   -- (unexplored land hidden over it: Stitch.lua)
	local gapAlpha = not terrain and (ns.MapMinimapLOD or mod.db.minimap) and mod.db.gapMinimap and GAP_MIX * Smooth(steps, GAP_FADE) or 0
	local conts = (mix > 0.01 or gapAlpha > 0.01) and Try("continents", ContinentsInView, u, v, hu, hv)
	if not conts then
		wipe(contsInView)
		conts = contsInView
	end
    Try("minimap", UpdateMinimap, L.minimap, conts, u, v, hu, hv, mix,
        discardOutgoing or cv.natural ~= terrain or mix <= 0.004, terrain)
    minimapPlan.coverPending = cover and not S.terrainView and #fresh > 0
    if S.SetTerrainView then S.SetTerrainView(cover and not minimapPlan.coverPending, terrain and mix or 0) end
	cv.natural = terrain
	Try("underground cities' minimap", UpdateCityMinimap, u, v, hu, hv, inside, terrain)
	cv.gapTiles = Try("minimap in the gaps", UpdateGapMinimap, conts, u, v, hu, hv, gapAlpha)
	local under = Try("underground", UpdateUnderground, L.under, cont, u, v, hu, hv, steps) or 0
	-- the out-of-focus world above a cave gets heavier grain
	Try("grain", UpdateGrain, L.grain, u, v, hu, hv, math.max(soft, math.min(1.4, under * 1.4)))
	-- the hooks' names made once, not a new string each a frame
	S.viewHookNames = S.viewHookNames or {}
	local names = S.viewHookNames
	for i, fn in ipairs(S.viewHooks) do
		local step = names[i]
		if not step then step = "view hook " .. i names[i] = step end
		Try(step, fn, u, v, hu, hv, zoom, steps)
	end
	cv.tiles = tileCount
	if start then
		local ms = debugprofilestop() - start
		cv.ms = (cv.ms or ms) * 0.9 + ms * 0.1
		cv.worst = math.max(cv.worst or 0, ms)
	end
	return true
end

function mod:CloseOptions(opts, get, set, off)
	local function noMinimap() return off() or (not ns.MapMinimapLOD and not mod.db.minimap) end
	opts.closeHeader = ns.Header(ns.L["Up close"], 50)
	opts.terrainView = { type = "toggle", name = ns.L["Terrain detail"], order = 50.4, width = "full", get = get,
		set = function(info, v) mod.db.terrainView = v if not v then mod.db.terrainAll = false end mod:Refresh() end,
		disabled = off, hidden = function() return not ns.MapMinimapLOD end,
		desc = ns.L["Show natural terrain detail as you zoom in. Turn it off to keep the painted map at close zoom."] }
	opts.terrainAll = { type = "toggle", name = ns.L["Show terrain when zoomed out"], order = 50.42, width = "full", get = get,
		set = function(info, v) mod.db.terrainAll = v if v then mod.db.terrainView = true end mod:Refresh() end,
		disabled = off, hidden = function() return not ns.MapMinimapLOD end,
		desc = ns.L["Show natural terrain detail at every zoom level."] }
	opts.terrainFrom = { type = "range", name = ns.L["Terrain detail starts at zoom"], order = 50.45, min = 2, max = MINI_FROM[2], step = 1,
		get = get, set = set, disabled = function() return off() or not mod.db.terrainView or mod.db.terrainAll end,
		hidden = function() return not ns.MapMinimapLOD end,
		desc = ns.L["Terrain starts fading in at this multiple of the whole-world zoom. Lower values show detail sooner."] }
    if ns.MapMinimapLOD then
        opts.nativeTerrainOpacity = { type = "range", name = ns.L["Highest detail opacity"], order = 50.46,
            min = 0, max = 1, step = 0.05, isPercent = true, get = get,
            set = function(_, v)
                mod.db.nativeTerrainOpacity = v
                if mod.RefreshView then mod.RefreshView() end
            end,
            disabled = function()
                return off() or not mod.db.terrainView
            end,
            desc = ns.L["Blend the sharpest terrain tiles with the previous zoom layer. 0% keeps the previous layer, and 100% gives the sharpest tiles full strength at close zoom."] }
    end
	if not ns.MapMinimapLOD then
		opts.minimap = { type = "toggle", name = ns.L["Minimap detail"], order = 50.5, width = "full", get = get, set = set, disabled = off,
			desc = ns.L["At the closest zoom, mix in the game's minimap for detail (tree cover, rocks, buildings). Off, the painted map is all you see, unless Terrain view is on."] }
		-- (up to 100%: never more than Minimap opacity, the most it shows at any zoom, which the painted map's look is kept
		-- by: Close.lua's mix is min(strength, most), and its hand-overs hold at 100% too)
		opts.minimapMix = { type = "range", name = ns.L["Minimap strength"], order = 51, min = 0, max = 1, step = 0.05, isPercent = true,
			get = get, set = set, disabled = noMinimap,
			desc = ns.L["At the closest zoom, how much of the game's minimap is mixed in for detail, never more than Minimap opacity (the most it shows at any zoom)."] }
		opts.minimapFrom = { type = "range", name = ns.L["Minimap detail from zoom"], order = 51.1, min = MINI_FROM[1], max = MINI_FROM[2], step = MINI_FROM[3],
			get = get, set = set, disabled = function() return noMinimap() or (mod.db.minimapMix or 0) == 0 end,
			desc = ns.L["How far in (in times the whole-world view) the minimap's detail starts to mix in: lower comes in sooner, higher later; at 1x it's there from the whole world. Further out than its own tiles can be drawn, smaller copies of it show."] }
		opts.minimapDeep = { type = "range", name = ns.L["Minimap detail, most opacity"], order = 51.2, min = 0, max = 1, step = 0.05, isPercent = true,
			get = get, set = set, disabled = function() return noMinimap() or (mod.db.minimapMix or 0) == 0 end,
			desc = ns.L["The most the minimap's detail ever shows, at any zoom: zooming in past where the painted map has any detail left, it takes over toward this."] }
		opts.cityMinimap = { type = "toggle", name = ns.L["Minimap detail in major cities"], order = 51.4, get = get, set = set,
			disabled = noMinimap,
			desc = ns.L["The minimap's detail over the six major cities' own maps, at half strength at most so the city's plan leads. Off: their own maps alone."] }
	end
	opts.gapMinimap = { type = "toggle", name = ns.L["Minimap in the gaps (experimental)"], order = 51.5, get = get, set = set, disabled = noMinimap,
		hidden = function() return not ns.MapGaps end,   -- (a client with no gaps between its zones)
		desc = ns.L["Land no zone map covers (west of Searing Gorge, Mount Hyjal ...) shows the game's minimap of it, tinted like the zones around it, instead of blank paper."] }
	opts.soften = { type = "toggle", name = ns.L["Soften and add paper grain"], order = 52, get = get, set = set, disabled = off,
		desc = ns.L["Zoomed in, the painted map runs out of pixels: this softens it and lays paper grain over it. The softening rests while the map moves, so the map is sharp while you zoom or pan and softens a moment after it stops. Off (the default): always sharp."] }
	opts.underground = { type = "toggle", name = ns.L["Caves and dungeon entrances"], order = 53, get = get, set = set, disabled = off,
		desc = ns.L["Zoom right in on a cave, mine or crypt, or a dungeon's entrance area, and its map surfaces from underground: Blizzard's own where it drew one, else the game's minimap of it. Over one, the zoom goes on past the deepest zoom."] }
end
