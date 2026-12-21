-- Overworld fishing by UI map ID. A number is the reliable-catch skill.
-- Classic values: CMaNGOS classic-db skill_fishing_base_level + 95.
-- false means no fishing waters are documented, while "unknown" means the reliable skill is unverified.
-- Per-water exceptions can differ from the zone's baseline.
-- Zephras Isle: https://www.wowhead.com/forever/guide/professions/fishing/overview-leveling
-- Catch reports for the three unverified zones: https://wowgoldscout.com/fishing/2482, /2548, and /2652.
-- New-zone threshold gaps: https://endgametools.com/en/wow-forever/leveling/fishing

local _, ns = ...

ns.MapFishing = {
	-- Eastern Kingdoms
	[1416] = 225,       -- Alterac Mountains
	[1417] = 225,       -- Arathi Highlands
	[1418] = false,     -- Badlands
	[1419] = false,     -- Blasted Lands
	[1420] = 25,        -- Tirisfal Glades
	[1421] = 75,        -- Silverpine Forest
	[1422] = 300,       -- Western Plaguelands
	[1423] = 425,       -- Eastern Plaguelands
	[1424] = 150,       -- Hillsbrad Foothills
	[1425] = 300,       -- The Hinterlands
	[1426] = 25,        -- Dun Morogh
	[1427] = false,     -- Searing Gorge
	[1428] = 425,       -- Burning Steppes
	[1429] = 25,        -- Elwynn Forest
	[1430] = 425,       -- Deadwind Pass
	[1431] = 150,       -- Duskwood
	[1432] = 75,        -- Loch Modan
	[1433] = 150,       -- Redridge Mountains
	[1434] = 225,       -- Stranglethorn Vale
	[1435] = 225,       -- Swamp of Sorrows
	[1436] = 75,        -- Westfall
	[1437] = 150,       -- Wetlands
	-- Kalimdor
	[1411] = 25,        -- Durotar
	[1412] = 25,        -- Mulgore
	[1413] = 75,        -- The Barrens
	[1438] = 25,        -- Teldrassil
	[1439] = 75,        -- Darkshore
	[1440] = 150,       -- Ashenvale
	[1441] = 225,       -- Thousand Needles
	[1442] = 150,       -- Stonetalon Mountains
	[1443] = 225,       -- Desolace
	[1444] = 300,       -- Feralas
	[1445] = 225,       -- Dustwallow Marsh
	[1446] = 300,       -- Tanaris
	[1447] = 300,       -- Azshara
	[1448] = 300,       -- Felwood
	[1449] = 300,       -- Un'Goro Crater
	[1450] = 300,       -- Moonglade
	[1451] = 425,       -- Silithus
	[1452] = 425,       -- Winterspring
	-- WoW Forever's new zones
	[2482] = "unknown", -- Mount Hyjal
	[2521] = 25,        -- Zephras Isle
	[2548] = "unknown", -- Riverglades
	[2652] = "unknown", -- Shen'dralas
	-- Cities
	[1453] = 75,        -- Stormwind City
	[1454] = 75,        -- Orgrimmar
	[1455] = 75,        -- Ironforge
	[1456] = 75,        -- Thunder Bluff
	[1457] = 75,        -- Darnassus
	[1458] = 75,        -- Undercity
}
