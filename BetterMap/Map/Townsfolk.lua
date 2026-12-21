--------------------------------------------------------------------------------
-- Townsfolk and rare mobs on the world map, from Questie's NPC database
-- (npcFlags, rank, spawns), or another addon's database of the same shape
-- (OpenMapAPI.RegisterTownsfolkProvider). Each kind is a pin set, built the first time it's
-- turned on (a few hundred NPCs a frame, so nothing stalls).
--------------------------------------------------------------------------------

local _, ns = ...
local S = ns.MapStitch
local mod = ns:GetModule("worldmap")
local Safe = ns.Safe

-- the game's own icon for a kind: the first of `atlases` this client has, else the first of
-- `textures` it has (an Interface\Icons one cropped of its dark edge), else the trainer bubble
local function Pick(atlases, textures, size)
	for _, a in ipairs(atlases) do
		if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(a) then return { atlas = a, size = size } end
	end
	for i, t in ipairs(textures) do
		if not GetFileIDFromPath or GetFileIDFromPath(t) then
			-- (without GetFileIDFromPath the first is taken unchecked: the next one if it's missing, S.Look)
			local look = { texture = t, size = size, fallback = textures[i + 1] or "Interface\\GossipFrame\\TrainerGossipIcon" }
			if t:find("\\Icons\\", 1, true) then look.coords = { 0.08, 0.92, 0.08, 0.92 } end
			return look
		end
	end
	return { texture = "Interface\\GossipFrame\\TrainerGossipIcon", size = size }
end

-- Use the same texture as Questie's manual pins, minimap and menu.
local menu = QuestieLoader:ImportModule("QuestieMenu")
local professionKeys = QuestieLoader:ImportModule("QuestieProfessions").professionKeys
local function ServiceLook(key, size, fallback)
    return { texture = menu.GetTownsfolkIcon(key), size = size, fallback = fallback }
end

-- kind -> look, the zoom it shows from, and what picks its NPCs
local KINDS = {
	{ key = "vendor", name = ns.L["Vendors"], flag = "VENDOR", zoom = 8,
		look = { texture = "Interface\\GossipFrame\\VendorGossipIcon", size = 14 } },
	-- ammo: the NPCs who sell arrows or bullets (the items' vendors in Questie's database, every
	-- level of ammo, Questie's own list of them)
	{ key = "ammo", name = ns.L["Ammo"], items = { 2512, 2515, 3030, 11285, 19316, 28053, 28056,
		2516, 2519, 3033, 11284, 19317, 28060, 28061 }, zoom = 6,
		look = ServiceLook("Ammo", 20, "Interface\\Icons\\INV_Ammo_Arrow_02") },
	{ key = "repair", name = ns.L["Repair"], flag = "REPAIR", zoom = 6,
		look = ServiceLook("Repair", 16, "Interface\\GossipFrame\\VendorGossipIcon") },
	{ key = "innkeeper", name = ns.L["Innkeepers"], flag = "INNKEEPER", zoom = 4,
		look = ServiceLook("Innkeeper", 16, "Interface\\GossipFrame\\BinderGossipIcon") },
	{ key = "banker", name = ns.L["Bankers"], flag = "BANKER", zoom = 6,
		look = ServiceLook("Banker", 16, "Interface\\GossipFrame\\BankerGossipIcon") },
	-- mailboxes: objects, not NPCs (Questie's list of them, Townsfolk.GetMailboxes)
	{ key = "mailbox", name = ns.L["Mailboxes"], mailbox = true, zoom = 6,
		look = ServiceLook("Mailbox", 16, "Interface\\Icons\\INV_Letter_15") },
	{ key = "auctioneer", name = ns.L["Auctioneers"], flag = "AUCTIONEER", zoom = 6,
		look = ServiceLook("Auctioneer", 16, "Interface\\GossipFrame\\VendorGossipIcon") },
	{ key = "stable", name = ns.L["Stable masters"], flag = "STABLEMASTER", zoom = 6,
		look = ServiceLook("Stable Master", 16, "Interface\\GossipFrame\\PetitionGossipIcon") },
	{ key = "classTrainer", name = ns.L["Class trainers"], flag = "TRAINER", class = true, zoom = 6,
		look = ServiceLook("Class Trainer", 18, "Interface\\GossipFrame\\TrainerGossipIcon") },
	-- hunters' pet trainers, out of the other trainers
	{ key = "petTrainer", name = ns.L["Pet trainers"], flag = "TRAINER", pet = true, zoom = 6,
		look = Pick({}, { "Interface\\Icons\\Ability_Hunter_BeastTraining", "Interface\\Icons\\Ability_Hunter_BeastCall" }, 18) },
	-- profession trainers, one kind per profession (picked by subname, PROF_WORDS below); the
	-- trainers that are neither a class's nor a profession's (riding, weapons, pets ...) after them
	{ key = "prof_alchemy", name = ns.L["Alchemy"], flag = "TRAINER", prof = "alchemy", zoom = 6,
		look = ServiceLook(professionKeys.ALCHEMY, 20, "Interface\\GossipFrame\\TrainerGossipIcon") },
	{ key = "prof_blacksmithing", name = ns.L["Blacksmithing"], flag = "TRAINER", prof = "blacksmithing", zoom = 6,
		look = ServiceLook(professionKeys.BLACKSMITHING, 20, "Interface\\GossipFrame\\TrainerGossipIcon") },
	{ key = "prof_enchanting", name = ns.L["Enchanting"], flag = "TRAINER", prof = "enchanting", zoom = 6,
		look = ServiceLook(professionKeys.ENCHANTING, 20, "Interface\\GossipFrame\\TrainerGossipIcon") },
	{ key = "prof_engineering", name = ns.L["Engineering"], flag = "TRAINER", prof = "engineering", zoom = 6,
		look = ServiceLook(professionKeys.ENGINEERING, 20, "Interface\\GossipFrame\\TrainerGossipIcon") },
	{ key = "prof_herbalism", name = ns.L["Herbalism"], flag = "TRAINER", prof = "herbalism", zoom = 6,
		look = ServiceLook(professionKeys.HERBALISM, 20, "Interface\\GossipFrame\\TrainerGossipIcon") },
	{ key = "prof_leatherworking", name = ns.L["Leatherworking"], flag = "TRAINER", prof = "leatherworking", zoom = 6,
		look = ServiceLook(professionKeys.LEATHERWORKING, 20, "Interface\\GossipFrame\\TrainerGossipIcon") },
	{ key = "prof_mining", name = ns.L["Mining"], flag = "TRAINER", prof = "mining", zoom = 6,
		look = ServiceLook(professionKeys.MINING, 20, "Interface\\GossipFrame\\TrainerGossipIcon") },
	{ key = "prof_skinning", name = ns.L["Skinning"], flag = "TRAINER", prof = "skinning", zoom = 6,
		look = ServiceLook(professionKeys.SKINNING, 20, "Interface\\GossipFrame\\TrainerGossipIcon") },
	{ key = "prof_tailoring", name = ns.L["Tailoring"], flag = "TRAINER", prof = "tailoring", zoom = 6,
		look = ServiceLook(professionKeys.TAILORING, 20, "Interface\\GossipFrame\\TrainerGossipIcon") },
	{ key = "prof_cooking", name = ns.L["Cooking"], flag = "TRAINER", prof = "cooking", zoom = 6,
		look = ServiceLook(professionKeys.COOKING, 20, "Interface\\GossipFrame\\TrainerGossipIcon") },
	{ key = "prof_fishing", name = ns.L["Fishing"], flag = "TRAINER", prof = "fishing", zoom = 6,
		look = ServiceLook(professionKeys.FISHING, 20, "Interface\\GossipFrame\\TrainerGossipIcon") },
	{ key = "prof_firstaid", name = ns.L["First Aid"], flag = "TRAINER", prof = "firstaid", zoom = 6,
		look = ServiceLook(professionKeys.FIRST_AID, 20, "Interface\\GossipFrame\\TrainerGossipIcon") },
	{ key = "profTrainer", name = ns.L["Other trainers"], flag = "TRAINER", profession = true, zoom = 8,
		look = { texture = "Interface\\Minimap\\Tracking\\Profession", fallback = "Interface\\GossipFrame\\TrainerGossipIcon", size = 14 } },
	-- spirit healers: the game ships no graveyard table for this client, so they come from
	-- Questie's NPC spawns too (the Spirit Healer NPC; both factions use the same ones)
	{ key = "spirit", name = ns.L["Spirit healers"], ids = { [6491] = true }, zoom = 3, hostile = true,
		look = ServiceLook("Spirit Healer", 16, "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8") },
	{ key = "rare", name = ns.L["Rare mobs"], rare = true, zoom = 3, hostile = true,
		look = { atlas = "VignetteKillElite", texture = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8", size = 18 } },
}
mod.TOWNSFOLK = KINDS
-- ammo's icon lit, brighter than at mouseover, all the time (Stitch.lua look.glow)
for _, k in ipairs(KINDS) do if k.key == "ammo" then k.look.glow = 0.7 end end

local d = mod.defaults
d.townsfolk = {}
for _, k in ipairs(KINDS) do d.townsfolk[k.key] = false end

local built = {}                -- kind key -> true once its pins exist
local building = false
local tries = 0                 -- retries while Questie's database loads
local RANK = { [2] = ns.L["Rare Elite"], [4] = ns.L["Rare"] }
-- the classes' English names, as Questie's subnames have them on every client
local ENGLISH_CLASS_NAMES = {
	WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter", ROGUE = "Rogue", PRIEST = "Priest",
	SHAMAN = "Shaman", MAGE = "Mage", WARLOCK = "Warlock", DRUID = "Druid", DEATHKNIGHT = "Death Knight",
	MONK = "Monk", DEMONHUNTER = "Demon Hunter", EVOKER = "Evoker",
}
-- a profession trainer's profession from its (English, lower-case) subname: "Expert Alchemist",
-- "Journeyman Blacksmith", "Weaponsmith Trainer", "Gnome Engineer", "Master Leatherworker" ...
local PROF_WORDS = {
	{ "alchem", "alchemy" },
	{ "blacksmith", "blacksmithing" }, { "armorsmith", "blacksmithing" }, { "weaponsmith", "blacksmithing" },
	{ "swordsmith", "blacksmithing" }, { "axesmith", "blacksmithing" }, { "hammersmith", "blacksmithing" },
	{ "enchant", "enchanting" },
	{ "engineer", "engineering" },
	{ "herbal", "herbalism" },
	{ "leatherwork", "leatherworking" },
	{ "mining", "mining" }, { "miner", "mining" },
	{ "skinn", "skinning" },
	{ "tailor", "tailoring" },
	{ "cook", "cooking" }, { "chef", "cooking" },
	{ "fishing", "fishing" }, { "fisherman", "fishing" },
	{ "first aid", "firstaid" }, { "physician", "firstaid" },
}
local function ProfOf(sub)
	for _, w in ipairs(PROF_WORDS) do
		if sub:find(w[1], 1, true) then return w[2] end
	end
end
local told = false              -- said once this session that Questie isn't installed

local function ClearServices(set)
    for _, pin in ipairs(set.pins) do
        if pin.ReleaseServiceFloor then pin:ReleaseServiceFloor() end
    end
    S.ClearPinSet(set)
end

-- another addon's NPC database in Questie's shape (OpenMapAPI.RegisterTownsfolkProvider): { db, zones,
-- mailboxes = fn(faction "A" / "H") -> object IDs (optional) }
local provider
function mod.SetTownsfolkProvider(p)
	provider = p
	for k in pairs(built) do
		built[k] = nil
		local set = S.GetPinSet("tf_" .. k)
		if set then ClearServices(set) end
	end
	tries = 0
	if mod.RefreshPanel then mod:RefreshPanel() end
	mod:RefreshTownsfolk()
end

function mod.TownsfolkProvider()
	return provider
end

-- whether there's a database to read: Questie's, or one given (a player's own: Questie's database
-- without Questie)
function mod.HasTownsfolk()
	local loaded = C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
	-- (the standalone QuestieDB: its provider may come a little after login, QuestieDB.lua)
	return provider ~= nil or _G.QuestieLoader ~= nil or _G.LibQuestieDB ~= nil
		or (loaded and loaded("Questie")) and true or false
end

local function Questie()
	if provider then return provider.db, provider.zones end
	local loader = _G.QuestieLoader
	if not loader then return end
	local ok, db = pcall(loader.ImportModule, loader, "QuestieDB")
	local ok2, zones = pcall(loader.ImportModule, loader, "ZoneDB")
	if ok and ok2 and db and db.NPCPointers and db.QueryNPCSingle and zones then return db, zones end
end

-- An NPC that walks about (Girl with Puppies round Orgrimmar) has every point of its path among its
-- spawns: past WANDER of them in one zone, one pin, at the spawn nearest the middle of them all
local WANDER = 6
local function Middle(coords)
	local sx, sy, n = 0, 0, 0
	for _, c in ipairs(coords) do
		if c[1] and c[1] >= 0 then sx, sy, n = sx + c[1], sy + c[2], n + 1 end
	end
	if n == 0 then return coords end
	sx, sy = sx / n, sy / n
	local best, bestD
	for _, c in ipairs(coords) do
		if c[1] and c[1] >= 0 then
			local d = (c[1] - sx) ^ 2 + (c[2] - sy) ^ 2
			if not bestD or d < bestD then best, bestD = c, d end
		end
	end
	return { best }
end

-- Named floors take precedence over terrain estimates at known landmarks.
local BindServiceFloor

if ns.Client == "Forever" then
    -- Area IDs in ascending order. The Forever paladin joins the classic
    -- priest, mage and portal trainers in the Pools of Vision.
    local spiritRise = {
        mapID = 1456,
        levels = { {2197, "The Pools of Vision"}, {1640, "Spirit Rise"} },
        trainers = {
            [246344] = 1, [3044] = 1, [3045] = 1, [3046] = 1,
            [3047] = 1, [3048] = 1, [3049] = 1, [5957] = 1,
            [2798] = 2, [3030] = 2, [3031] = 2, [3032] = 2,
        },
    }
    local sites = { [spiritRise.mapID] = spiritRise }
    local tracked = {}

    local function AreaName(level)
        local name = Safe.Call(C_Map.GetAreaInfo, level[1])
        return name and name ~= "" and name or level[2]
    end

    local function FindLevel(site)
        local sub, mini = Safe.Call(GetSubZoneText), Safe.Call(GetMinimapZoneText)
        local found
        for index, level in ipairs(site.levels) do
            local name = AreaName(level)
            if sub == name or mini == name then
                if found then return nil end -- zone texts disagree during a transition
                found = index
            end
        end
        return found
    end

    -- Keep the overlay separate from the pin textures inspected by addon icon sizing.
    -- The atlas has two padded halves, with the highlight on top in both directions.
    local ELEVATION = ns.Media.tex .. "Elevation.tga"
    local function Arrow(pin, up)
        local arrow = pin.serviceArrow
        if not arrow then
            arrow = CreateFrame("Frame", nil, pin)
            pin.serviceArrow = arrow
            arrow:SetSize(16, 16)
            arrow:EnableMouse(false)
            local icon = arrow:CreateTexture(nil, "OVERLAY")
            icon:SetAllPoints(arrow)
            icon:SetTexture(ELEVATION, "CLAMP", "CLAMP", "LINEAR")
            S.AlignTile(icon)
            arrow.icon = icon
        end
        arrow:ClearAllPoints()
        arrow:SetPoint("CENTER", pin, up and "TOP" or "BOTTOM", 0, up and 4 or -4)
        arrow.icon:SetTexCoord(0, 1, up and 0 or 0.5, up and 0.5 or 1)
        if pin.miniMapIcon then pin.texture.serviceArrow = arrow end
        arrow:SetAlpha(pin.miniMapIcon and pin.texture.a or 1)
        arrow:Show()
    end

    local function ClearArrow(pin)
        if pin.serviceArrow then pin.serviceArrow:Hide() end
        if pin.miniMapIcon then pin.texture.serviceArrow = nil end
    end

    local function Release(pin)
        tracked[pin] = nil
        pin.ReleaseServiceFloor, pin.serviceFloorHint = nil, nil
        ClearArrow(pin)
    end

    -- Terrain is baked into the existing Forever cave data file so /reload can
    -- pick it up. Register by location, then decode only the player's vicinity.
    local tiles, buckets, nearby = ns.FloorTiles, {}, {}
    local floor, min, max, byte = math.floor, math.min, math.max, string.byte
    local cache, cacheKeys, slot = {}, {}, 0
    local COUNT = 67 * 67 * 2 + 1 -- after the base height array
    local EXTRA = COUNT + 2
    local function Tile(world, x, y)
        local key = floor(x * 3 / 1600) * 128 + floor(y * 3 / 1600)
        local packed = tiles[world] and tiles[world][key]
        if not packed then return end
        local raw = cache[packed]
        if raw == nil then
            local ok, data = pcall(function()
                return C_EncodingUtil.DecompressString(C_EncodingUtil.DecodeBase64(packed), Enum.CompressionMethod.Zlib)
            end)
            raw = ok and type(data) == "string" and #data >= (EXTRA - 1) and data or false
            if raw then
                local a, b = byte(raw, COUNT, COUNT + 1)
                local remaining = #raw - (EXTRA - 1) - 4 * (a + b * 256)
                if remaining < 0 or remaining % 6 ~= 0 then raw = false end
            end
            slot = slot % 9 + 1
            if cacheKeys[slot] then cache[cacheKeys[slot]] = nil end
            cacheKeys[slot], cache[packed] = packed, raw
        end
        return raw
    end

    local function Word(raw, i)
        local a, b = byte(raw, i, i + 1)
        return a + 256 * b
    end
    local function Signed(raw, i)
        local v = Word(raw, i)
        return v >= 32768 and v - 65536 or v
    end

    -- A 533 1/3 yard tile has 67x67 base cells. Additional surfaces are
    -- sorted by cell index. Keep the entire possible interval on a cold start.
    local function Surfaces(raw, x, y, previous)
        local cell = floor(x * 201 / 1600) % 67 * 67 + floor(y * 201 / 1600) % 67
        local z = Signed(raw, 1 + cell * 2)
        if z == -32768 then return end
        local lo, hi, nearLo, nearHi = z, z
        if previous and math.abs(z - previous) <= 8 then nearLo, nearHi = z, z end
        local n = Word(raw, COUNT)
        local left, right = 0, n
        while left < right do
            local mid = floor((left + right) / 2)
            if Word(raw, EXTRA + mid * 4) < cell then left = mid + 1 else right = mid end
        end
        for i = EXTRA + left * 4, (EXTRA - 1) + n * 4, 4 do
            if Word(raw, i) ~= cell then break end
            z = Signed(raw, i + 2)
            lo, hi = min(lo, z), max(hi, z)
            if previous and math.abs(z - previous) <= 8 then
                nearLo, nearHi = min(nearLo or z, z), max(nearHi or z, z)
            end
        end
        if nearLo then return nearLo, nearHi end
        return lo, hi
    end

    -- Use nearby spawn heights only for entity pins. Keep the range of all
    -- matches so conflicting stacked spawns cannot force a direction.
    local function Destination(t)
        local x, y = t.x, t.y
        local raw = Tile(t.world, x, y)
        if not raw then return end
        local lo, hi
        if t.spawn then
            -- Spawn triples are sorted by increasing world x. Skip
            -- the rest of a city's records when many pins appear together.
            local start = EXTRA + Word(raw, COUNT) * 4
            local left, right = 0, floor((#raw - start + 1) / 6)
            while left < right do
                local mid = floor((left + right) / 2)
                if Signed(raw, start + mid * 6) < x - 4 then left = mid + 1 else right = mid end
            end
            for i = start + left * 6, #raw - 5, 6 do
                local dx = Signed(raw, i) - x
                if dx > 4 then break end
                local dy = Signed(raw, i + 2) - y
                if dx * dx + dy * dy <= 16 then
                    local z = Signed(raw, i + 4)
                    lo, hi = min(lo or z, z), max(hi or z, z)
                end
            end
        end
        if lo then return lo, hi end
        return Surfaces(raw, x, y)
    end

    local function Detach(pin)
        local t = pin.terrainTarget
        if not t then return end
        nearby[pin], t.bucket[pin] = nil, nil
        if not next(t.bucket) then buckets[t.key] = nil end
        pin.terrainTarget, pin.ReleaseServiceFloor, pin.serviceFloorHint = nil, nil, nil
        ClearArrow(pin)
    end

    local function ShowDirection(pin, t, direction)
        if direction == t.direction then return end
        t.direction = direction
        if direction == nil then
            pin.serviceFloorHint = nil
            ClearArrow(pin)
        else
            pin.serviceFloorHint = direction and ns.L["Above you"] or ns.L["Below you"]
            -- Blizzard can already draw white arrows on minimap quest givers and turn-ins.
            local kind = pin.miniMapIcon and pin.data and pin.data.Type
            if kind == "available" or kind == "complete" then
                ClearArrow(pin)
            else
                Arrow(pin, direction)
            end
        end
    end

    local function Bucket(world, x, y)
        return world * 1048576 + x * 1024 + y
    end
    local lastWorld, lastX, lastY, lastHeight, dirty
    local function Player()
        if Safe.Call(UnitOnTaxi, "player") or Safe.Call(IsFalling) or Safe.Call(IsSwimming) then return end
        local ok, x, y, _, world = pcall(UnitPosition, "player")
        if not ok or not Safe.Finite(x, y, world) or not tiles[world] or (x == 0 and y == 0) then return end
        return world, x, y
    end

    local generation = 0
    local function Tick()
        if not next(buckets) then lastWorld, lastHeight = nil, nil return end
        local world, x, y = Player()
        if not dirty and world == lastWorld and x == lastX and y == lastY then
            for pin, t in pairs(nearby) do
                if t.poi and pin.POI ~= t.poi then Detach(pin) end
            end
            return
        end
        generation = generation + 1
        local lo, hi
        if world then
            local prev = lastWorld == world and (x-lastX)^2 + (y-lastY)^2 < 64 and lastHeight
            local raw = Tile(world, x, y)
            if raw then lo, hi = Surfaces(raw, x, y, prev) end
            -- A named area also resolves an ambiguous initial login on Spirit Rise.
            if world == 1 and spiritRise.current and (x+980)^2 + (y-255)^2 < 100^2 then
                if spiritRise.current == 1 then lo, hi = 96, 114 else lo, hi = 134, 142 end
            end
        end
        lastWorld, lastX, lastY, dirty = world, x, y, nil
        lastHeight = lo and hi - lo <= 4 and (lo + hi) / 2 or nil
        if lo then
            for row = floor((x-120)/128), floor((x+120)/128) do
                for col = floor((y-120)/128), floor((y+120)/128) do
                    local bucket = buckets[Bucket(world, row, col)]
                    if bucket then
                        for pin, t in pairs(bucket) do
                            local d2 = (t.x-x)^2 + (t.y-y)^2
                            if d2 <= 120^2 and (not t.poi or t.poi == pin.POI) then
                                if not t.checked then
                                    t.lo, t.hi = Destination(t)
                                    t.checked = true
                                end
                                local direction
                                -- Ignore small steps and gentle slopes.
                                local gap = max(12, math.sqrt(d2) * 0.22)
                                if t.lo and t.lo - hi >= gap then direction = true
                                elseif t.hi and lo - t.hi >= gap then direction = false end
                                if direction ~= nil then
                                    nearby[pin], t.seen = t, generation
                                    ShowDirection(pin, t, direction)
                                end
                            end
                        end
                    end
                end
            end
        end
        for pin, t in pairs(nearby) do
            if t.seen ~= generation then
                nearby[pin] = nil
                ShowDirection(pin, t, nil)
            end
        end
    end

    local function BindWorld(pin, world, x, y, spawn, poi)
        if pin.ReleaseServiceFloor then pin:ReleaseServiceFloor() end
        if not Safe.Finite(world, x, y) or not tiles[world] then return end
        local key = Bucket(world, floor(x/128), floor(y/128))
        local bucket = buckets[key] or {}
        buckets[key] = bucket
        local t = {world=world, x=x, y=y, spawn=spawn, poi=poi, key=key, bucket=bucket}
        bucket[pin], pin.terrainTarget, pin.ReleaseServiceFloor, dirty = t, t, Detach, true
    end

    local function BindMap(pin, mapID, u, v, spawn, poi)
        if pin.ReleaseServiceFloor then pin:ReleaseServiceFloor() end
        if not Safe.Finite(mapID, u, v) then return end
        local ok, world, pos = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(u, v))
        if not ok then return end
        local x, y = Safe.XY(pos)
        BindWorld(pin, world, x, y, spawn, poi)
    end

    if tiles and C_EncodingUtil and C_Timer.NewTicker then
        ns.BindTerrainPin, ns.BindTerrainWorld = BindMap, BindWorld
        QuestieLoader:ImportModule("QuestieMap").BindTerrainPin = BindMap
        C_Timer.NewTicker(0.25, Tick)
        ns.RegisterEvent(buckets, "PLAYER_ENTERING_WORLD", function()
            lastWorld, lastHeight, dirty = nil, nil, true
            Tick()
        end)
    end


    local function Update(pin, target)
        local here = target.site.current
        local name = AreaName(target.site.levels[target.level])
        if not here or here == target.level then
            ClearArrow(pin)
            pin.serviceFloorHint = name
            return
        end
        local up = target.level > here
        pin.serviceFloorHint = (up and ns.L["Above you"] or ns.L["Below you"]) .. "  -  " .. name
        Arrow(pin, up)
    end

    local function Refresh()
        local mapID = Safe.Call(C_Map.GetBestMapForUnit, "player")
        for id, site in pairs(sites) do
            local level = id == mapID and FindLevel(site) or nil
            if site.current ~= level then
                site.current, dirty, lastHeight = level, true, nil
                for pin, target in pairs(tracked) do
                    if target.site == site then Update(pin, target) end
                end
            end
        end
    end

    -- On a zone boundary the two names can settle just after the event.
    local pending
    local function Changed()
        Refresh()
        if pending then return end
        pending = true
        C_Timer.After(0.25, function()
            pending = nil
            Refresh()
        end)
    end
    for _, event in ipairs({"PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS"}) do
        ns.RegisterEvent(tracked, event, Changed)
    end

    BindServiceFloor = function(pin, mapID, npcID)
        if pin.ReleaseServiceFloor then pin:ReleaseServiceFloor() end
        local site = sites[mapID]
        local level = site and site.trainers[npcID]
        if not level then return end
        -- A pin may first be enabled long after the last zone event.
        if not next(tracked) then Changed() end
        local target = {site = site, level = level}
        tracked[pin] = target
        pin.ReleaseServiceFloor = Release
        Update(pin, target)
    end
    QuestieLoader:ImportModule("QuestieMap").BindServiceFloor = BindServiceFloor
end

local function PinEnter(pin)
	local n = pin.data
	GameTooltip:SetOwner(pin, "ANCHOR_RIGHT")
	GameTooltip:AddLine(n.name, 1, 0.82, 0)
	if n.sub then GameTooltip:AddLine(n.sub, 1, 1, 1) end
    if pin.serviceFloorHint then GameTooltip:AddLine(pin.serviceFloorHint, 1, 0.85, 0.5) end
	local lv = n.min and (n.min == n.max and tostring(n.min) or (n.min .. "-" .. (n.max or n.min)))
	if lv or n.rank then
		GameTooltip:AddLine(((lv and (LEVEL .. " " .. lv)) or "") .. (n.rank and ("  " .. n.rank) or ""), 0.8, 0.8, 0.8)
	end
	GameTooltip:Show()
end

local function FoundOnly()
	return ns.Client == "Forever" and mod.db.foundOnly and true or false
end

local function ShowService(pin, onlyFound)
	-- Ask at the spawn itself: a neighbouring explored area doesn't reveal this service.
	-- Confirmed discoveries last for the character's session, even if the API is briefly unavailable.
	if onlyFound and not pin.serviceFound then
		local at = C_MapExplorationInfo and C_MapExplorationInfo.GetExploredAreaIDsAtPosition
		local x, y = pin.serviceX, pin.serviceY
		if at and CreateVector2D and Safe.Finite(x, y) and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
			local areas = Safe.Call(at, pin.serviceMap, CreateVector2D(x, y))
			pin.serviceFound = type(areas) == "table" and #areas > 0
		end
	end
	pin:SetShown(not onlyFound or pin.serviceFound == true)
end

local function RefreshServices(set, onlyFound)
	for _, pin in ipairs(set.pins) do
		if not onlyFound or not pin.serviceFound then ShowService(pin, onlyFound) end
	end
end

local explorationMap
function mod:SetupTownsfolk(worldMap)
	if ns.Client ~= "Forever" or explorationMap then return end
	explorationMap = worldMap
	local owner, dirty, queued = {}, true, false
	local function Refresh()
		if not dirty or queued or not worldMap:IsShown() or not S.IsBuilt() or not FoundOnly() then return end
		queued = true
		C_Timer.After(0, function()
			queued = false
			if not worldMap:IsShown() or not FoundOnly() then return end
			dirty = false
			for _, k in ipairs(KINDS) do
				local set = not k.rare and mod.db.townsfolk[k.key] and S.GetPinSet("tf_" .. k.key)
				if set then RefreshServices(set, true) end
			end
		end)
	end
	-- Reveals can arrive with a zone change and no MAP_EXPLORATION_UPDATED (#422).
	for _, event in ipairs({ "MAP_EXPLORATION_UPDATED", "ZONE_CHANGED", "ZONE_CHANGED_NEW_AREA" }) do
		ns.RegisterEvent(owner, event, function() dirty = true Refresh() end)
	end
	worldMap:HookScript("OnShow", Refresh)
end

-- every wanted NPC, sorted into kinds; then pins for the kinds that are on
local function Build(kinds, done)
	local QDB, ZoneDB = Questie()
	if not QDB then return done(false) end
	local flags = QDB.npcFlags or {}
	local faction = UnitFactionGroup("player") == "Horde" and "H" or "A"
	local myClass = select(2, UnitClass("player"))
	-- a trainer's class from its subname, by class token: Questie's subnames are English ("Warrior
	-- Trainer") whatever the client's language, or translated by Questie, so both are looked for, in
	-- lower case ("Maître des guerriers"); longest first (Demon Hunter before Hunter)
	local classNames = {}
	local function AddNames(t)
		for token, n in pairs(t or {}) do
			if type(n) == "string" and n ~= "" then classNames[#classNames + 1] = { n:lower(), token } end
		end
	end
	AddNames(ENGLISH_CLASS_NAMES)
	AddNames(LOCALIZED_CLASS_NAMES_MALE)
	AddNames(LOCALIZED_CLASS_NAMES_FEMALE)
	table.sort(classNames, function(a, b) return #a[1] > #b[1] end)

	-- a kind's pins at each of its spawns ({ [areaID] = { { x, y }, ... } }, as Questie keeps them);
	-- `walker`: one NPC's, a path walked taken as one place (Middle)
	local function Pins(k, spawns, info, walker)
		-- (the lowest of OpenMap's icons, with the route lines: under quests' icons, OpenMap's and Questie's, a pin
		-- of yours, a dungeon, a flight master, your group's dots and your arrow)
		local set = S.PinSet("tf_" .. k.key, k.zoom, 1)
		local service = ns.Client == "Forever" and not k.rare
		local onlyFound = service and FoundOnly()
		for areaID, coords in pairs(spawns) do
			if walker and #coords > WANDER then coords = Middle(coords) end
			local uiMapID = ZoneDB:GetUiMapIdByAreaId(areaID)
			local l, r, t, b
			if uiMapID then l, r, t, b = S.Rect(uiMapID) end
			if l then
				for _, c in ipairs(coords) do
					if c[1] and c[1] >= 0 then
						local x, y = c[1] / 100, c[2] / 100
						local pin = S.AddPin(set, l + x * (r - l), t + y * (b - t), k.look, info)
                        if BindServiceFloor then BindServiceFloor(pin, uiMapID, info.npcID) end
                        if ns.BindTerrainPin and not pin.ReleaseServiceFloor then
                            ns.BindTerrainPin(pin, uiMapID, x, y, true)
                        end
						if service then
							pin.serviceMap, pin.serviceX, pin.serviceY, pin.serviceFound = uiMapID, x, y, nil
							if onlyFound then ShowService(pin, true) end
						end
						pin:SetScript("OnEnter", PinEnter)
						pin:SetScript("OnLeave", GameTooltip_Hide)
					end
				end
			end
		end
	end
	-- the mailboxes, all at once (a few dozen objects): your faction's, as Questie sorts them, or
	-- every one where it can't
	local function Mailboxes(k)
		if provider then
			if not (provider.mailboxes and QDB.QueryObjectSingle) then return end
			local info = { name = MINIMAP_TRACKING_MAILBOX or "Mailbox" }
			for _, id in ipairs(provider.mailboxes(faction) or {}) do
				local spawns = QDB.QueryObjectSingle(id, "spawns")
				if spawns then Pins(k, spawns, info) end
			end
			return
		end
		local folk = _G.QuestieLoader and select(2, pcall(_G.QuestieLoader.ImportModule, _G.QuestieLoader, "Townsfolk"))
		if type(folk) ~= "table" or not folk.GetMailboxes or not QDB.QueryObjectSingle then return end
		local list
		if folk.GetFactionSpecificMailboxes then
			local ok, alliance, horde = pcall(folk.GetFactionSpecificMailboxes)
			if ok then list = faction == "H" and horde or alliance end
		end
		list = (type(list) == "table" and #list > 0) and list or folk.GetMailboxes() or {}
		local info = { name = MINIMAP_TRACKING_MAILBOX or "Mailbox" }
		for _, id in ipairs(list) do
			local spawns = QDB.QueryObjectSingle(id, "spawns")
			if spawns then Pins(k, spawns, info) end
		end
	end

	-- the kinds picked by what they sell: their items' vendors, once
	local sells = {}
	for _, k in ipairs(kinds) do
		if k.items and QDB.QueryItemSingle then
			local set = {}
			for _, item in ipairs(k.items) do
				local ok, vendors = pcall(QDB.QueryItemSingle, item, "vendors")
				if ok and type(vendors) == "table" then
					for _, v in ipairs(vendors) do set[v] = true end
				end
			end
			sells[k] = set
		end
	end

	local ids = {}
	for id in pairs(QDB.NPCPointers) do ids[#ids + 1] = id end
	local i = 0
	local Step
	-- (what's asked of every NPC, once: the rank only when rare mobs are wanted; a trainer's kind
	-- from its subname once per NPC, not once per trainer kind)
	local needRank = false
	for _, k in ipairs(kinds) do if k.rare then needRank = true end end
	local function TrainerOf(id)
		local sub = (QDB.QueryNPCSingle(id, "subName") or ""):lower()
		for _, c in ipairs(classNames) do
			if sub:find(c[1], 1, true) then return "class", c[2] end
		end
		if sub:find("pet trainer", 1, true) then return "pet" end
		local prof = ProfOf(sub)
		if prof then return "prof", prof end
		return "other"
	end
	local want = {}
	local function Chunk()
		for _ = 1, 400 do
			i = i + 1
			local id = ids[i]
			if not id then return true end
			local f = QDB.QueryNPCSingle(id, "npcFlags") or 0
			local rank = needRank and QDB.QueryNPCSingle(id, "rank") or 0
			local tKind, tWhat           -- (the trainer's kind, read the first time a trainer kind asks)
			wipe(want)
			for _, k in ipairs(kinds) do
				local hit
				if k.items then
					hit = sells[k] and sells[k][id] or false
				elseif k.ids then
					hit = k.ids[id] or false
				elseif k.rare then
					hit = RANK[rank] ~= nil
				elseif flags[k.flag] and bit.band(f, flags[k.flag]) ~= 0 then
					hit = true
					if k.class or k.profession or k.prof or k.pet then
						if not tKind then tKind, tWhat = TrainerOf(id) end
						if k.class then hit = tKind == "class" and tWhat == myClass
						elseif k.pet then hit = tKind == "pet"
						elseif k.prof then hit = tKind == "prof" and tWhat == k.prof
						else hit = tKind == "other" end
					end
				end
				if hit then want[#want + 1] = k end
			end
			if #want > 0 then
				local friendly = QDB.QueryNPCSingle(id, "friendlyToFaction") or ""
				local spawns = QDB.QueryNPCSingle(id, "spawns")
				local info = {
                    npcID = id,
					name = QDB.QueryNPCSingle(id, "name") or "?", sub = QDB.QueryNPCSingle(id, "subName"),
					min = QDB.QueryNPCSingle(id, "minLevel"), max = QDB.QueryNPCSingle(id, "maxLevel"),
					rank = RANK[needRank and rank or QDB.QueryNPCSingle(id, "rank") or 0],
				}
				for _, k in ipairs(want) do
					-- (not spirit healers or rare mobs: one NPC at many places, each a place of its own)
					if (k.hostile or friendly:find(faction, 1, true)) and spawns then Pins(k, spawns, info, not (k.ids or k.rare)) end
				end
			end
		end
	end
	local npcs = false              -- (any kind picked from the NPCs: else no NPC to go through)
	for _, k in ipairs(kinds) do
		if k.mailbox then
			local ok, err = pcall(Mailboxes, k)
			if not ok then geterrorhandler()(err) end
		else
			npcs = true
		end
	end
	if not npcs then return done(true) end
	function Step()
		local ok, finished = pcall(Chunk)
		if not ok then
			geterrorhandler()(finished)
			return done(false)
		end
		if finished then return done(true) end
		C_Timer.After(0, Step)
	end
	Step()
end

-- shows / hides each kind; builds the ones turned on for the first time
local filtered = false
function mod:RefreshTownsfolk()
	if not S.IsBuilt() then return end
	-- (once: "Profession trainers" on, from before they were split by profession -> every profession on)
	local tf = self.db.townsfolk
	if tf.profTrainer and not tf.profSplit then
		for _, k in ipairs(KINDS) do if k.prof then tf[k.key] = true end end
	end
	tf.profSplit = true
	local todo = {}
	local onlyFound = FoundOnly()
	for _, k in ipairs(KINDS) do
		local on = self.db.townsfolk[k.key]
		if on and not built[k.key] then todo[#todo + 1] = k end
		local set = S.GetPinSet("tf_" .. k.key)
		if set then
			if not k.rare and (onlyFound ~= filtered or onlyFound and on and not set.on) then
				RefreshServices(set, onlyFound)
			end
			S.SetPinSetOn(set, on)
		end
	end
	filtered = onlyFound
	if #todo == 0 or building then return end
	-- no Questie at all (not just its database still loading): nothing to wait for
	if not mod.HasTownsfolk() then
		if not told then
			told = true
			ns:Print(ns.L["World map: townsfolk and rare mobs come from DeV’s Quest Tracker's database. Install and enable DeV’s Quest Tracker to see them."])
		end
		return
	end
	building = true
	for _, k in ipairs(todo) do built[k.key] = true end
	Build(todo, function(ok)
		building = false
		if not ok then
			-- Questie's database isn't ready yet (it loads after login), or a build failed: try again shortly
			for _, k in ipairs(todo) do
				built[k.key] = nil
				local set = S.GetPinSet("tf_" .. k.key)
				if set then ClearServices(set) end
			end
			tries = tries + 1
			if tries <= 30 then C_Timer.After(2, function() self:RefreshTownsfolk() end)
			else ns:Print(ns.L["World map: townsfolk and rares need DeV’s Quest Tracker's database, which isn't available."]) end
			return
		end
		tries = 0
		self:RefreshTownsfolk()
	end)
end
