dofile("setupTests.lua")
dofile("Localization/l10n.lua")

describe("TrackerRecipes", function()
    ---@type TrackerRecipes
    local TrackerRecipes

    local trackedRecipes, schematics, itemNames, itemCounts

    before_each(function()
        trackedRecipes = {}
        schematics = {}
        itemNames = {}
        itemCounts = {}

        _G.C_TradeSkillUI = {
            GetRecipesTracked = spy.new(function() return trackedRecipes end),
            GetRecipeSchematic = function(recipeId) return schematics[recipeId] end,
            SetRecipeTracked = spy.new(function() end),
            IsRecipeProfessionLearned = function() return true end,
            OpenRecipe = spy.new(function() end),
            GetRecipeLink = function(recipeId) return "link:" .. recipeId end,
        }
        _G.C_Item.GetItemNameByID = function(itemId) return itemNames[itemId] end
        _G.C_Item.RequestLoadItemDataByID = spy.new(function() end)
        _G.ItemUtil = {
            GetCraftingReagentCount = function(itemId) return itemCounts[itemId] or 0 end,
        }
        _G.RETRIEVING_ITEM_INFO = "Retrieving item information"

        dofile("Modules/Tracker/TrackerCraftData.lua")
        dofile("Modules/Tracker/TrackerRecipes.lua")
        TrackerRecipes = QuestieLoader:ImportModule("TrackerRecipes")
    end)

    after_each(function()
        _G.C_TradeSkillUI = nil
        _G.ItemUtil = nil
        _G.C_Item.GetItemNameByID = nil
        _G.C_Item.RequestLoadItemDataByID = nil
    end)

    describe("IsSupported", function()
        it("should return true when recipe tracking API exists", function()
            assert.is_true(TrackerRecipes.IsSupported())
        end)

        it("should return false when recipe tracking API is missing", function()
            _G.C_TradeSkillUI = nil

            assert.is_false(TrackerRecipes.IsSupported())
        end)

        it("should return false when only parts of the recipe tracking API exist", function()
            C_TradeSkillUI.GetRecipeSchematic = nil

            assert.is_false(TrackerRecipes.IsSupported())
        end)

        it("should return false when reagent counting is missing", function()
            _G.ItemUtil = nil

            assert.is_false(TrackerRecipes.IsSupported())
        end)
    end)

    describe("SearchReagent", function()
        local saved, wasForever, questDB, originalVendorQuery
        local globals = {
            "AuctionFrame", "AuctionHouseFrame", "Auctionator", "AuctionatorTabs_Shopping",
            "AuctionFrameTab1", "BrowseResetButton", "BrowseName", "AuctionFrameBrowse_Search",
            "MerchantFrame", "GetMerchantNumItems", "GetMerchantItemID", "PanelTemplates_SetTab",
            "MerchantFrame_Update", "MERCHANT_ITEMS_PER_PAGE", "MerchantItem2ItemButton", "C_Timer",
        }
        local function _Visible() return true end

        before_each(function()
            saved = {}
            for _, key in ipairs(globals) do
                saved[key] = _G[key]
                _G[key] = nil
            end
            wasForever = Questie.IsForever
            Questie.IsForever = true
            questDB = QuestieLoader:ImportModule("QuestieDB")
            originalVendorQuery = questDB.QueryItemSingle
            questDB.QueryItemSingle = function() end
        end)

        after_each(function()
            for _, key in ipairs(globals) do _G[key] = saved[key] end
            Questie.IsForever = wasForever
            questDB.QueryItemSingle = originalVendorQuery
        end)

        it("should send the localized item name to Auctionator for an exact search", function()
            _G.AuctionFrame = {IsVisible = _Visible}
            _G.AuctionatorTabs_Shopping = {}
            local search = spy.new(function() end)
            _G.Auctionator = {API = {v1 = {MultiSearchExact = search}}}
            itemNames[2672] = "Stringy Wolf Meat"

            assert.is_true(TrackerRecipes.SearchReagent({ItemId = 2672}))
            assert.spy(search).was.called_with("DevsQuestTracker", {"Stringy Wolf Meat"})
            assert.equal("Search auction house", TrackerRecipes.GetReagentClickHint({ItemId = 2672}))
        end)

        it("should submit a search in the native browse tab when Auctionator is absent", function()
            _G.AuctionFrame = {IsVisible = _Visible}
            _G.AuctionFrameTab1 = {Click = spy.new(function() end)}
            _G.BrowseName = {SetText = spy.new(function() end)}
            _G.AuctionFrameBrowse_Search = spy.new(function() end)
            itemNames[2672] = "Stringy Wolf Meat"

            assert.is_true(TrackerRecipes.SearchReagent({ItemId = 2672}))
            assert.spy(AuctionFrameTab1.Click).was.called(1)
            assert.spy(BrowseName.SetText).was.called_with(BrowseName, "Stringy Wolf Meat")
            assert.spy(AuctionFrameBrowse_Search).was.called(1)
        end)

        it("should switch to the merchant page and highlight the reagent's slot", function()
            local highlight = {
                SetTexture = function() end, SetBlendMode = function() end, SetVertexColor = function() end,
                ClearAllPoints = function() end, SetPoint = spy.new(function() end), Show = spy.new(function() end),
            }
            _G.MerchantFrame = {
                IsVisible = _Visible, HookScript = function() end, CreateTexture = function() return highlight end,
            }
            _G.MERCHANT_ITEMS_PER_PAGE = 10
            _G.MerchantItem2ItemButton = {}
            _G.GetMerchantNumItems = function() return 12 end
            _G.GetMerchantItemID = function(index) return index == 12 and 2672 or 10 end
            _G.PanelTemplates_SetTab = spy.new(function() end)
            _G.MerchantFrame_Update = spy.new(function() end)
            _G.C_Timer = {NewTimer = function() return {} end}

            assert.is_true(TrackerRecipes.SearchReagent({ItemId = 2672}))
            assert.are.equal(2, MerchantFrame.page)
            assert.equal("Highlight in shop", TrackerRecipes.GetReagentClickHint({ItemId = 2672}))
            assert.spy(PanelTemplates_SetTab).was.called_with(match.ref(MerchantFrame), 1)
            assert.spy(MerchantFrame_Update).was.called(1)
            assert.spy(highlight.SetPoint).was.called_with(highlight, "TOPLEFT", MerchantItem2ItemButton, -9, 9)
            assert.spy(highlight.Show).was.called(1)
        end)

        it("should leave the click to the tracker when there is no shop or known vendor", function()
            assert.is_false(TrackerRecipes.SearchReagent({ItemId = 2672}))
        end)
    end)

    describe("Quest item and ingredient sources", function()
        local polestar, route, wasForever, originalPolestar, originalPath, originalItemCount
        local questDB, distance, zones, originalVendorQuery, originalNearest, originalMap
        local originalCMap, originalMapPoint, originalSuperTrack, originalPrint

        before_each(function()
            originalPrint = Questie.Print
            Questie.Print = spy.new(function() end)
            wasForever, originalPolestar, originalPath = Questie.IsForever, _G.Polestar, _G.ShortestPathForever
            originalItemCount = C_Item.GetItemCount
            originalCMap, originalMapPoint, originalSuperTrack = _G.C_Map, _G.UiMapPoint, _G.C_SuperTrack
            questDB = QuestieLoader:ImportModule("QuestieDB")
            distance = QuestieLoader:ImportModule("DistanceUtils")
            zones = QuestieLoader:ImportModule("ZoneDB")
            originalVendorQuery, originalNearest, originalMap = questDB.QueryItemSingle,
                distance.GetNearestFinisherOrStarter, zones.GetUiMapIdByAreaId
            questDB.QueryItemSingle = function() end
            distance.GetNearestFinisherOrStarter = function() end
            Questie.IsForever = true
            C_Item.GetItemCount = function() return 0 end
            route = spy.new(function() return true end)
            _G.ShortestPathForever = {API = {Navigate = route}}
            polestar = {
                Codex = {
                    Item = function(id)
                        if id == 7958 then return {name = "Bronze Battle Axe", sources = {{type = "craft", spell = 9987}}} end
                    end,
                    Quest = function()
                        return {objectives = {{type = "kill"}, {type = "item", id = 7958}}}
                    end,
                },
                Compat = {},
                Lookup = {Sources = function() return {} end},
            }
            _G.Polestar = polestar
        end)

        after_each(function()
            Questie.IsForever, _G.Polestar, _G.ShortestPathForever = wasForever, originalPolestar, originalPath
            Questie.Print = originalPrint
            C_Item.GetItemCount = originalItemCount
            _G.C_Map, _G.UiMapPoint, _G.C_SuperTrack = originalCMap, originalMapPoint, originalSuperTrack
            questDB.QueryItemSingle, distance.GetNearestFinisherOrStarter, zones.GetUiMapIdByAreaId =
                originalVendorQuery, originalNearest, originalMap
        end)

        it("pings the nearest available vendor for a native quest objective", function()
            polestar.Codex.Quest = function(questId)
                assert.equal(1218, questId)
                return {objectives = {{type = "item", id = 3713}}}
            end
            polestar.Lookup.Sources = function(kind, itemId, direct)
                assert.equal("item", kind)
                assert.equal(3713, itemId)
                assert.is_true(direct)
                return {
                    {type = "vendor", available = true, map = 1411, x = 50, y = 45, travel = 30},
                    {type = "vendor", available = true, hostile = true, map = 1458, x = 63, y = 40, travel = 1},
                    {type = "drop", available = true, map = 1458, x = 63, y = 41, travel = 2},
                    {type = "vendor", available = true, map = 1458, x = 62, y = 43, travel = 3, label = "Ronald Burch"},
                }
            end

            _G.C_Map = {GetMapInfo = function() return {name = "Undercity"} end}
            local objective = {Type = "item", questId = 1218, NativeIndex = 1}
            assert.equal("Mark nearest vendor", TrackerRecipes.GetQuestItemClickHint(objective))
            assert.spy(route).was.not_called()
            assert.is_true(TrackerRecipes.FindQuestItemVendor(objective))
            assert.spy(Questie.Print).was.called_with(Questie, "Waypoint set for Ronald Burch · Undercity.")
            assert.spy(route).was.called_with("DevsQuestTracker", 1458, 0.62, 0.43, "Ronald Burch", "vendor")
        end)

        it("passes vendor coordinates to Polestar without also starting another route", function()
            local utils = QuestieLoader:ImportModule("TrackerUtils")
            local old = utils.TryPolestarRoute
            local start = spy.new(function() return true end)
            utils.TryPolestarRoute = start
            polestar.Codex.Quest = function() return {objectives = {{type = "item", id = 3713}}} end
            polestar.Lookup.Sources = function()
                return {{type = "vendor", available = true, map = 1458, x = 62, y = 43, travel = 3, label = "Vendor"}}
            end
            _G.C_Map = {GetMapInfo = function() return {name = "Undercity"} end}
            local found = TrackerRecipes.FindQuestItemVendor({Type = "item", questId = 1218, NativeIndex = 1})
            utils.TryPolestarRoute = old
            assert.is_true(found)
            assert.spy(start).was.called_with(1458, .62, .43, "Vendor")
            assert.spy(route).was.not_called()
        end)

        it("falls back to QuestieDB vendors for any tracked ingredient", function()
            _G.Polestar = nil
            questDB.QueryItemSingle = function(itemId, field)
                assert.equal(2692, itemId)
                assert.equal("vendors", field)
                return {4553, 4561}
            end
            distance.GetNearestFinisherOrStarter = function(sources)
                assert.same({4553, 4561}, sources.NPC)
                return {62, 43}, 1497, "Ronald Burch"
            end
            zones.GetUiMapIdByAreaId = function(_, zone)
                assert.equal(1497, zone)
                return 1458
            end

            assert.is_true(TrackerRecipes.SearchReagent({ItemId = 2692}))
            assert.spy(route).was.called_with("DevsQuestTracker", 1458, 0.62, 0.43, "Ronald Burch", "vendor")
        end)

        it("opens all three Trampled Under Foot recipes by native objective index without Polestar", function()
            _G.Polestar = nil
            C_TradeSkillUI.GetRecipeInfo = function() return {learned = true} end
            for index, recipe in ipairs({3502, 3501, 3506}) do
                assert.is_true(TrackerRecipes.OpenQuestCraft({Type = "item", questId = 2753, NativeIndex = index}))
                assert.spy(C_TradeSkillUI.OpenRecipe).was.called_with(recipe)
            end
            assert.spy(route).was.not_called()
        end)

        it("routes to a trainer for the exact unlearned Green Iron recipe without Polestar", function()
            _G.Polestar = nil
            distance.GetNearestFinisherOrStarter = function(sources)
                assert.are.same({3355, 4258}, sources.NPC)
                return {80, 23}, 1637, "Saru Steelfury"
            end
            zones.GetUiMapIdByAreaId = function() return 85 end
            assert.is_true(TrackerRecipes.OpenQuestCraft({Type = "item", questId = 2753, NativeIndex = 1}))
            assert.spy(route).was.called_with("DevsQuestTracker", 85, 0.8, 0.23, "Saru Steelfury", "trainer")
        end)

        it("opens the learned recipe using the native quest objective index if the item ID is missing", function()
            C_TradeSkillUI.GetRecipeInfo = function(id) return {learned = id == 9987} end
            assert.is_true(TrackerRecipes.OpenQuestCraft({Type = "item", questId = 99999, NativeIndex = 2}))
            assert.spy(C_TradeSkillUI.OpenRecipe).was.called_with(9987)
            assert.spy(route).was.not_called()
        end)

        it("sets a native waypoint to the bundled Moonsteel Broadsword plans vendor without other addons", function()
            _G.Polestar, _G.ShortestPathForever = nil, nil
            distance.GetNearestFinisherOrStarter = function(sources)
                assert.are.same({2482}, sources.NPC)
                return {28, 75}, 33, "Zarena Cromwind"
            end
            zones.GetUiMapIdByAreaId = function(_, zone)
                assert.are.equal(33, zone)
                return 210
            end
            local point = {}
            _G.UiMapPoint = {CreateFromCoordinates = spy.new(function() return point end)}
            _G.C_Map = {SetUserWaypoint = spy.new(function() end)}
            _G.C_SuperTrack = {SetSuperTrackedUserWaypoint = spy.new(function() end)}

            assert.is_true(TrackerRecipes.OpenQuestCraft({Type = "item", questId = 1203, NativeIndex = 1}))
            assert.spy(UiMapPoint.CreateFromCoordinates).was.called_with(210, 0.28, 0.75)
            assert.spy(C_Map.SetUserWaypoint).was.called_with(point)
            assert.spy(C_SuperTrack.SetSuperTrackedUserWaypoint).was.called_with(true)
        end)

        it("routes to the nearest available vendor selling the recipe, not the crafted item", function()
            polestar.Codex.RecipeItems = function() return {100, 101} end
            polestar.Lookup.Sources = function(kind, id)
                assert.are.equal("recipe", kind)
                if id == 100 then
                    return {{type = "vendor", available = true, travel = 70, map = 1, x = 20, y = 30, label = "Far"}}
                end
                return {
                    {type = "vendor", available = false, travel = 5, map = 1, x = 40, y = 50, label = "Unavailable"},
                    {type = "vendor", available = true, travel = 15, map = 1, x = 60, y = 70, label = "Near"},
                }
            end
            assert.is_true(TrackerRecipes.OpenQuestCraft({Type = "item", Id = 7958}))
            assert.spy(route).was.called_with("DevsQuestTracker", 1, 0.6, 0.7, "Near", "vendor")
            assert.spy(C_TradeSkillUI.OpenRecipe).was.not_called()
        end)

        it("converts Era coordinates for a trainer who teaches the exact recipe", function()
            polestar.Codex.RecipeTrainers = function(id)
                assert.are.equal(9987, id)
                return {3355}
            end
            polestar.Lookup.Sources = function(kind, id)
                assert.are.equal("npc", kind)
                assert.are.equal(3355, id)
                return {{type = "spawn", available = true, travel = 20, map = 85, x = 5, y = 6, f = "e", label = "Saru"}}
            end
            polestar.Compat.MapToWorld = function(map, x, y, frame)
                assert.are.same({85, 5, 6, "e"}, {map, x, y, frame})
                return 1, 20, 30
            end
            polestar.Compat.WorldToMap = function() return 70, 40 end
            assert.is_true(TrackerRecipes.OpenQuestCraft({Type = "item", Id = 7958}))
            assert.spy(route).was.called_with("DevsQuestTracker", 85, 0.7, 0.4, "Saru", "trainer")
        end)

        it("leaves ordinary collection objectives to the existing tracker shortcuts", function()
            assert.is_false(TrackerRecipes.OpenQuestCraft({Type = "item", Id = 2}))
            assert.spy(route).was.not_called()
        end)
    end)

    describe("HasTrackedRecipes", function()
        it("should return true when a recipe is tracked", function()
            trackedRecipes = {2538}

            assert.is_true(TrackerRecipes.HasTrackedRecipes())
            assert.spy(C_TradeSkillUI.GetRecipesTracked).was.called_with(false)
        end)

        it("should return false when no recipe is tracked", function()
            assert.is_false(TrackerRecipes.HasTrackedRecipes())
        end)

        it("should return false when recipe tracking is not supported", function()
            _G.C_TradeSkillUI = nil

            assert.is_false(TrackerRecipes.HasTrackedRecipes())
        end)
    end)

    describe("HasShownRecipes", function()
        it("should return true when a tracked recipe has a schematic", function()
            trackedRecipes = {1, 2}
            schematics[2] = {name = "Recipe"}

            assert.is_true(TrackerRecipes.HasShownRecipes())
        end)

        it("should return false when no tracked recipe has a schematic", function()
            trackedRecipes = {1}

            assert.is_false(TrackerRecipes.HasShownRecipes())
        end)

        it("should return false when recipe tracking is not supported", function()
            _G.C_TradeSkillUI = nil

            assert.is_false(TrackerRecipes.HasShownRecipes())
        end)
    end)

    describe("HasCurrencyReagents", function()
        it("should return true when a tracked recipe needs a currency", function()
            trackedRecipes = {1}
            schematics[1] = {name = "Recipe", reagentSlotSchematics = {
                {required = true, quantityRequired = 1, reagents = {{itemID = 10}}},
                {required = true, quantityRequired = 1, reagents = {{currencyID = 5}}},
            }}

            assert.is_true(TrackerRecipes.HasCurrencyReagents())
        end)

        it("should return false when tracked recipes need only items", function()
            trackedRecipes = {1, 2}
            schematics[1] = {name = "Recipe", reagentSlotSchematics = {
                {required = true, quantityRequired = 1, reagents = {{itemID = 10}}},
                {required = false, quantityRequired = 1, reagents = {{currencyID = 5}}},
            }}

            assert.is_false(TrackerRecipes.HasCurrencyReagents())
        end)

        it("should return false when recipe tracking is not supported", function()
            _G.C_TradeSkillUI = nil

            assert.is_false(TrackerRecipes.HasCurrencyReagents())
        end)
    end)

    describe("GetTrackedRecipes", function()
        it("should return tracked recipes with their required reagents", function()
            trackedRecipes = {2538}
            schematics[2538] = {
                name = "Charred Wolf Meat",
                reagentSlotSchematics = {
                    {required = true, quantityRequired = 2, reagents = {{itemID = 2672}}},
                    {required = false, quantityRequired = 1, reagents = {{itemID = 3}}},
                },
            }
            itemNames[2672] = "Stringy Wolf Meat"
            itemCounts[2672] = 1

            local recipes = TrackerRecipes.GetTrackedRecipes()

            assert.are_same({{
                Id = 2538,
                Name = "Charred Wolf Meat",
                Reagents = {{ItemId = 2672, Name = "Stringy Wolf Meat", Collected = 1, Needed = 2}},
            }}, recipes)
        end)

        it("should sum the counts of all reagents in a slot", function()
            trackedRecipes = {1}
            schematics[1] = {
                name = "Recipe",
                reagentSlotSchematics = {
                    {required = true, quantityRequired = 5, reagents = {{itemID = 10}, {itemID = 11}}},
                },
            }
            itemNames[10] = "Item"
            itemCounts[10] = 2
            itemCounts[11] = 3

            local recipes = TrackerRecipes.GetTrackedRecipes()

            assert.are_same(5, recipes[1].Reagents[1].Collected)
        end)

        it("should show currency reagents with name and quantity", function()
            trackedRecipes = {1}
            schematics[1] = {
                name = "Recipe",
                reagentSlotSchematics = {
                    {required = true, quantityRequired = 3, reagents = {{currencyID = 5}}},
                },
            }
            _G.C_CurrencyInfo = {GetCurrencyInfo = function() return {name = "Coin", quantity = 7} end}

            local recipes = TrackerRecipes.GetTrackedRecipes()

            _G.C_CurrencyInfo = nil
            assert.are_same({{Name = "Coin", Collected = 7, Needed = 3}}, recipes[1].Reagents)
        end)

        it("should skip recipes without a schematic", function()
            trackedRecipes = {1}

            assert.are_same({}, TrackerRecipes.GetTrackedRecipes())
        end)

        it("should return an empty list when recipe tracking is not supported", function()
            _G.C_TradeSkillUI = nil

            assert.are_same({}, TrackerRecipes.GetTrackedRecipes())
        end)

        it("should request item data and use a placeholder when the item name is not cached", function()
            trackedRecipes = {1}
            schematics[1] = {
                name = "Recipe",
                reagentSlotSchematics = {
                    {required = true, quantityRequired = 1, reagents = {{itemID = 10}}},
                },
            }

            local recipes = TrackerRecipes.GetTrackedRecipes()

            assert.are_same("Retrieving item information", recipes[1].Reagents[1].Name)
            assert.spy(C_Item.RequestLoadItemDataByID).was.called_with(10)
        end)
    end)

    describe("OnItemInfoReceived", function()
        it("should return true once for an item requested for a recipe", function()
            trackedRecipes = {1}
            schematics[1] = {
                name = "Recipe",
                reagentSlotSchematics = {
                    {required = true, quantityRequired = 1, reagents = {{itemID = 10}}},
                },
            }
            TrackerRecipes.GetTrackedRecipes()

            assert.is_true(TrackerRecipes.OnItemInfoReceived(10))
            assert.is_false(TrackerRecipes.OnItemInfoReceived(10))
        end)

        it("should return false for an item not requested for a recipe", function()
            assert.is_false(TrackerRecipes.OnItemInfoReceived(10))
        end)
    end)

    describe("Untrack", function()
        it("should untrack the recipe", function()
            TrackerRecipes.Untrack(2538)

            assert.spy(C_TradeSkillUI.SetRecipeTracked).was.called_with(2538, false, false)
        end)
    end)

    describe("OpenRecipe", function()
        it("should open the recipe when the profession is learned", function()
            TrackerRecipes.OpenRecipe(2538)

            assert.spy(C_TradeSkillUI.OpenRecipe).was.called_with(2538)
        end)

        it("should not open the recipe when the profession is not learned", function()
            C_TradeSkillUI.IsRecipeProfessionLearned = function() return false end

            TrackerRecipes.OpenRecipe(2538)

            assert.spy(C_TradeSkillUI.OpenRecipe).was.not_called()
        end)
    end)

    describe("GetLink", function()
        it("should return the recipe link", function()
            assert.are_same("link:2538", TrackerRecipes.GetLink(2538))
        end)
    end)
end)
