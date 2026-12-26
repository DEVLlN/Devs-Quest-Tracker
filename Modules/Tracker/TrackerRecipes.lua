-- Reads profession recipes tracked through Blizzard's recipe tracking (C_TradeSkillUI) for display in the tracker.
---@class TrackerRecipes
local TrackerRecipes = QuestieLoader:CreateModule("TrackerRecipes")
local trackerUtils = QuestieLoader:ImportModule("TrackerUtils")
local l10n = QuestieLoader:ImportModule("l10n")

---@class TrackerRecipeReagent
---@field ItemId number|nil Nil for currency reagents
---@field Name string
---@field Collected number
---@field Needed number

---@class TrackerRecipe
---@field Id number Recipe spell ID
---@field Name string
---@field Reagents TrackerRecipeReagent[]

-- Items whose name was requested from the server. A tracker update is needed once they arrive.
local pendingItemIds = {}

---@return boolean
function TrackerRecipes.IsSupported()
    return C_TradeSkillUI ~= nil and C_TradeSkillUI.GetRecipesTracked ~= nil and C_TradeSkillUI.GetRecipeSchematic ~= nil
        and ItemUtil ~= nil and ItemUtil.GetCraftingReagentCount ~= nil
end

---@return boolean
function TrackerRecipes.HasTrackedRecipes()
    if (not TrackerRecipes.IsSupported()) then
        return false
    end

    return #C_TradeSkillUI.GetRecipesTracked(false) > 0
end

--- Recipes without loaded data are not shown. Cheaper than GetTrackedRecipes, as reagents are not read.
---@return boolean
function TrackerRecipes.HasShownRecipes()
    if (not TrackerRecipes.IsSupported()) then
        return false
    end

    for _, recipeId in ipairs(C_TradeSkillUI.GetRecipesTracked(false)) do
        local schematic = C_TradeSkillUI.GetRecipeSchematic(recipeId, false)
        if schematic and schematic.name then
            return true
        end
    end
    return false
end

---@return boolean
function TrackerRecipes.HasCurrencyReagents()
    if (not TrackerRecipes.IsSupported()) then
        return false
    end

    for _, recipeId in ipairs(C_TradeSkillUI.GetRecipesTracked(false)) do
        local schematic = C_TradeSkillUI.GetRecipeSchematic(recipeId, false)
        for _, slot in ipairs(schematic and schematic.reagentSlotSchematics or {}) do
            local firstReagent = slot.reagents and slot.reagents[1]
            if slot.required and firstReagent and firstReagent.currencyID then
                return true
            end
        end
    end
    return false
end

---@param itemId number
---@return string
local function _GetItemName(itemId)
    local name = C_Item.GetItemNameByID(itemId)
    if name then
        return name
    end

    pendingItemIds[itemId] = true
    C_Item.RequestLoadItemDataByID(itemId)
    return RETRIEVING_ITEM_INFO or ""
end

---@param reagents table CraftingReagent[] of one reagent slot
---@return number
local function _CountReagents(reagents)
    local count = 0
    for _, reagent in ipairs(reagents) do
        if reagent.itemID then
            count = count + ItemUtil.GetCraftingReagentCount(reagent.itemID)
        end
    end
    return count
end

---@param recipeId number
---@return TrackerRecipe|nil
local function _GetRecipe(recipeId)
    local schematic = C_TradeSkillUI.GetRecipeSchematic(recipeId, false)
    if (not schematic) or (not schematic.name) then
        return nil
    end

    local reagents = {}
    for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
        local firstReagent = slot.reagents and slot.reagents[1]
        if slot.required and firstReagent then
            if firstReagent.itemID then
                reagents[#reagents + 1] = {
                    ItemId = firstReagent.itemID,
                    Name = _GetItemName(firstReagent.itemID),
                    Collected = _CountReagents(slot.reagents),
                    Needed = slot.quantityRequired,
                }
            elseif firstReagent.currencyID then
                local currencyInfo = C_CurrencyInfo.GetCurrencyInfo(firstReagent.currencyID)
                if currencyInfo then
                    reagents[#reagents + 1] = {
                        Name = currencyInfo.name,
                        Collected = currencyInfo.quantity,
                        Needed = slot.quantityRequired,
                    }
                end
            end
        end
    end

    return {
        Id = recipeId,
        Name = schematic.name,
        Reagents = reagents,
    }
end

---@return TrackerRecipe[]
function TrackerRecipes.GetTrackedRecipes()
    local recipes = {}
    if (not TrackerRecipes.IsSupported()) then
        return recipes
    end

    for _, recipeId in ipairs(C_TradeSkillUI.GetRecipesTracked(false)) do
        local recipe = _GetRecipe(recipeId)
        if recipe then
            recipes[#recipes + 1] = recipe
        end
    end
    return recipes
end

---@param recipeId number
function TrackerRecipes.Untrack(recipeId)
    C_TradeSkillUI.SetRecipeTracked(recipeId, false, false)
end

---@param recipeId number
function TrackerRecipes.OpenRecipe(recipeId)
    if C_TradeSkillUI.IsRecipeProfessionLearned(recipeId) then
        C_TradeSkillUI.OpenRecipe(recipeId)
    end
end

---@param recipeId number
---@return string|nil
function TrackerRecipes.GetLink(recipeId)
    return C_TradeSkillUI.GetRecipeLink(recipeId)
end

local TrackerCraftData = QuestieLoader:ImportModule("TrackerCraftData")
local DistanceUtils = QuestieLoader:ImportModule("DistanceUtils")
local QuestieDB = QuestieLoader:ImportModule("QuestieDB")
local ZoneDB = QuestieLoader:ImportModule("ZoneDB")

local merchantHighlight, merchantHighlightTimer

local function _HighlightMerchantItem(button)
    if not merchantHighlight then
        merchantHighlight = MerchantFrame:CreateTexture(nil, "OVERLAY", nil, 7)
        merchantHighlight:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
        merchantHighlight:SetBlendMode("ADD")
        merchantHighlight:SetVertexColor(1, 0.82, 0.2)
        hooksecurefunc("MerchantFrame_Update", function() merchantHighlight:Hide() end)
        MerchantFrame:HookScript("OnHide", function() merchantHighlight:Hide() end)
    end
    merchantHighlight:ClearAllPoints()
    merchantHighlight:SetPoint("TOPLEFT", button, -9, 9)
    merchantHighlight:SetPoint("BOTTOMRIGHT", button, 9, -9)
    merchantHighlight:Show()
    if merchantHighlightTimer then merchantHighlightTimer:Cancel() end
    merchantHighlightTimer = C_Timer.NewTimer(2, function()
        merchantHighlight:Hide()
        merchantHighlightTimer = nil
    end)
end

-- Forever's MerchantFrame uses a one-based page and numbered item buttons.
local function _MerchantItemIndex(itemId)
    for index = 1, GetMerchantNumItems() do
        if GetMerchantItemID(index) == itemId then return index end
    end
end

--- Polestar's source rows use map percentages and can carry Era map coordinates.
-- Shortest Path and Blizzard waypoints both take live map fractions.
local function _ClosestSource(compat, best, rows, kind)
    for _, row in ipairs(rows or {}) do
        if row.type == kind and row.available and not row.hostile and row.map and row.x and row.y then
            local map, x, y = row.map, row.x, row.y
            if row.f == "e" then
                x, y = nil, nil
                if compat and compat.MapToWorld and compat.WorldToMap then
                    local continent, wx, wy = compat.MapToWorld(map, row.x, row.y, row.f)
                    x, y = compat.WorldToMap(continent, wx, wy, map)
                end
            end
            local travel = row.travel or math.huge
            if x and y and x >= 0 and x <= 100 and y >= 0 and y <= 100 and (not best or travel < best.travel) then
                best = {map = map, x = x / 100, y = y / 100, label = row.label, travel = travel}
            end
        end
    end
    return best
end

local function _PingSource(source, kind)
    if trackerUtils.TryPolestarRoute and trackerUtils.TryPolestarRoute(source.map, source.x, source.y, source.label) then return true end
    local path = _G.ShortestPathForever and _G.ShortestPathForever.API
    if path and path.Navigate and path.Navigate("DevsQuestTracker", source.map, source.x, source.y, source.label, kind) then
        return true
    end
    if C_Map and C_Map.SetUserWaypoint and UiMapPoint
        and (not C_Map.CanSetUserWaypointOnMap or C_Map.CanSetUserWaypointOnMap(source.map)) then
        C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(source.map, source.x, source.y))
        if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
            C_SuperTrack.SetSuperTrackedUserWaypoint(true)
        end
        return true
    end
    return false
end

local function _ClosestLocalSource(npcs)
    if not npcs or #npcs == 0 then return end
    local spawn, zone, name = DistanceUtils.GetNearestFinisherOrStarter({NPC = npcs})
    local map = zone and ZoneDB:GetUiMapIdByAreaId(zone)
    if map and spawn then
        return {map = map, x = spawn[1] / 100, y = spawn[2] / 100, label = name}
    end
end

local function _ClosestItemVendor(itemId)
    local polestar = _G.Polestar
    local lookup = polestar and polestar.Lookup
    local vendor
    if lookup and lookup.Sources then
        vendor = _ClosestSource(polestar.Compat, nil, lookup.Sources("item", itemId, true), "vendor")
    end
    if not vendor then
        vendor = _ClosestLocalSource(QuestieDB.QueryItemSingle(itemId, "vendors"))
    end
    return vendor
end

local function _MarkItemVendor(itemId, name, vendor)
    if not vendor then return false end

    if InCombatLockdown() then
        Questie:Print(l10n("Find the vendor after combat."))
    elseif not _PingSource(vendor, "vendor") then
        name = C_Item.GetItemNameByID(itemId) or name or tostring(itemId)
        Questie:Print(l10n("Vendor for %s: %s.", name, vendor.label))
    else
        local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(vendor.map)
        local label = vendor.label or l10n("Vendor")
        if info and info.name then label = label .. " · " .. info.name end
        Questie:Print(l10n("Waypoint set for %s.", label))
    end
    return true
end

local function _QuestObjectiveItemId(objective, codex)
    local objectives = (TrackerCraftData.objectives or {})[objective.questId]
    local itemId = objective.Id or (objectives and objectives[objective.NativeIndex])
    if not itemId and objective.questId and codex and codex.Quest then
        local quest = codex.Quest(objective.questId)
        local record = quest and quest.objectives and quest.objectives[objective.NativeIndex]
        if record and record.type == "item" then itemId = record.id end
    end
    return itemId
end

--- Marks a vendor for an item required by a quest, even without profession tracking.
---@param objective QuestObjective
---@return boolean
function TrackerRecipes.FindQuestItemVendor(objective)
    if not Questie.IsForever or objective.Type ~= "item" then return false end
    local polestar = _G.Polestar
    local itemId = _QuestObjectiveItemId(objective, polestar and polestar.Codex)
    return itemId ~= nil and _MarkItemVendor(itemId, objective.Description, _ClosestItemVendor(itemId))
end

local function _ReagentAction(itemId)
    if not Questie.IsForever or not itemId then return end
    if MerchantFrame and MerchantFrame:IsVisible() then
        local index = _MerchantItemIndex(itemId)
        if index then return "merchant", index end
        local vendor = _ClosestItemVendor(itemId)
        if vendor then return "vendor", vendor end
        return "unavailable"
    end
    if AuctionHouseFrame and AuctionHouseFrame:IsVisible() then return "auction", true end
    if AuctionFrame and AuctionFrame:IsVisible() then return "auction", false end
    local vendor = _ClosestItemVendor(itemId)
    if vendor then return "vendor", vendor end
end

local REAGENT_HINTS = {
    merchant = "Highlight in shop",
    vendor = "Mark nearest vendor",
    auction = "Search auction house",
}

function TrackerRecipes.GetReagentClickHint(reagent)
    local action = _ReagentAction(reagent.ItemId)
    if REAGENT_HINTS[action] then return l10n(REAGENT_HINTS[action]) end
end

---@param reagent TrackerRecipeReagent
---@return boolean
function TrackerRecipes.SearchReagent(reagent)
    local action, target = _ReagentAction(reagent.ItemId)
    if not action then return false end
    if action == "merchant" then
        local pageSize = MERCHANT_ITEMS_PER_PAGE
        PanelTemplates_SetTab(MerchantFrame, 1)
        MerchantFrame.page = math.floor((target - 1) / pageSize) + 1
        MerchantFrame_Update()
        _HighlightMerchantItem(_G["MerchantItem" .. ((target - 1) % pageSize + 1) .. "ItemButton"])
        return true
    elseif action == "vendor" then
        return _MarkItemVendor(reagent.ItemId, reagent.Name, target)
    elseif action == "unavailable" then
        Questie:Print(l10n("This vendor does not sell %s.", reagent.Name))
        return true
    end

    local name = C_Item.GetItemNameByID(reagent.ItemId)
    if not name then return true end
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if api and api.MultiSearchExact and AuctionatorTabs_Shopping then
        api.MultiSearchExact("DevsQuestTracker", {name})
    elseif target then
        AuctionHouseFrame.BuyTab:Click()
        AuctionHouseFrame.SearchBar:SetSearchText(name)
        AuctionHouseFrame.SearchBar:StartSearch()
    else
        AuctionFrameTab1:Click()
        if BrowseResetButton then BrowseResetButton:Click() end
        BrowseName:SetText(name)
        AuctionFrameBrowse_Search()
    end
    return true
end

local function _QuestItemRecipes(itemId, item)
    local recipes, seen = {}, {}
    for _, spell in ipairs((TrackerCraftData.items or {})[itemId] or {}) do
        recipes[#recipes + 1] = spell
        seen[spell] = true
    end
    for _, source in ipairs(item and item.sources or {}) do
        if source.type == "craft" and source.spell and not seen[source.spell] then
            recipes[#recipes + 1] = source.spell
            seen[source.spell] = true
        end
    end
    return recipes
end

function TrackerRecipes.GetQuestItemClickHint(objective)
    if not Questie.IsForever or objective.Type ~= "item" then return end
    local polestar = _G.Polestar
    local codex = polestar and polestar.Codex
    local itemId = _QuestObjectiveItemId(objective, codex)
    if not itemId then return end
    if C_TradeSkillUI and C_TradeSkillUI.OpenRecipe then
        local item = codex and codex.Item and codex.Item(itemId)
        if #_QuestItemRecipes(itemId, item) > 0 then
            return l10n("Open recipe or find its source")
        end
    end
    if _ClosestItemVendor(itemId) then return l10n("Mark nearest vendor") end
end

--- Intercepts a plain click only if the quest objective is a crafted item.
---@param objective QuestObjective
---@return boolean
function TrackerRecipes.OpenQuestCraft(objective)
    if not Questie.IsForever or objective.Type ~= "item" then return false end
    local polestar = _G.Polestar
    local codex = polestar and polestar.Codex
    local lookup = polestar and polestar.Lookup
    local trades = C_TradeSkillUI
    if not (trades and trades.OpenRecipe) then return false end

    local itemId = _QuestObjectiveItemId(objective, codex)
    if not itemId then return false end
    local item = codex and codex.Item and codex.Item(itemId)

    local recipes = _QuestItemRecipes(itemId, item)
    if #recipes == 0 then return false end
    if InCombatLockdown() then
        Questie:Print(l10n("Open the recipe or find its source after combat."))
        return true
    end

    local compat = polestar and polestar.Compat
    for _, spell in ipairs(recipes) do
        local info = trades.GetRecipeInfo and trades.GetRecipeInfo(spell)
        if (info and info.learned) or (IsPlayerSpell and IsPlayerSpell(spell))
            or (IsSpellKnown and IsSpellKnown(spell))
            or (compat and compat.IsSpellKnown and compat.IsSpellKnown(spell)) then
            trades.OpenRecipe(spell)
            return true
        end
    end

    local vendor, trainer
    local vendorIds, trainerIds = {}, {}
    local name = C_Item.GetItemNameByID(itemId) or (item and item.name) or objective.Description or tostring(itemId)
    for _, spell in ipairs(recipes) do
        local sources = (TrackerCraftData.sources or {})[spell] or {}
        local plans = {}
        for _, id in ipairs(sources.plans or {}) do plans[id] = true end
        for _, id in ipairs(codex and codex.RecipeItems and codex.RecipeItems(spell) or {}) do plans[id] = true end
        for recipeItem in pairs(plans) do
            if C_Item.GetItemCount(recipeItem) > 0 then
                Questie:Print(l10n("You already have the recipe for %s in your bags.", name))
                return true
            end
            if lookup and lookup.Sources then
                vendor = _ClosestSource(compat, vendor, lookup.Sources("recipe", recipeItem, true), "vendor")
            end
            for _, npc in ipairs((TrackerCraftData.vendors or {})[recipeItem] or {}) do
                vendorIds[#vendorIds + 1] = npc
            end
            for _, npc in ipairs(QuestieDB.QueryItemSingle(recipeItem, "vendors") or {}) do
                vendorIds[#vendorIds + 1] = npc
            end
        end
        for _, npc in ipairs(sources.trainers or {}) do trainerIds[#trainerIds + 1] = npc end
        for _, npc in ipairs(codex and codex.RecipeTrainers and codex.RecipeTrainers(spell) or {}) do
            trainerIds[#trainerIds + 1] = npc
            if lookup and lookup.Sources then
                trainer = _ClosestSource(compat, trainer, lookup.Sources("npc", npc, true), "spawn")
            end
        end
    end
    vendor = vendor or _ClosestLocalSource(vendorIds)
    trainer = trainer or _ClosestLocalSource(trainerIds)
    local source = vendor or trainer
    if not source then
        Questie:Print(l10n("No recipe vendor or trainer was found for %s.", name))
    elseif not _PingSource(source, vendor and "vendor" or "trainer") then
        Questie:Print(l10n("Recipe source for %s: %s.", name, source.label))
    end
    return true
end

--- Call when ITEM_DATA_LOAD_RESULT reports a successful load.
---@param itemId number
---@return boolean @True when the item was requested for a tracked recipe, so the tracker needs an update
function TrackerRecipes.OnItemInfoReceived(itemId)
    if (not pendingItemIds[itemId]) then
        return false
    end

    pendingItemIds[itemId] = nil
    return true
end
