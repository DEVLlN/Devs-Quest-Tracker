local addonName, ns = ...
local icons = "Interface\\AddOns\\" .. addonName .. "\\Icons\\"
local style = {
    badge = { atlas = "UI-QuestPoi-QuestNumber", texture = "Interface\\GossipFrame\\ActiveQuestIcon", size = 27 },
    focused = { atlas = "UI-QuestPoi-QuestNumber-SuperTracked", texture = "Interface\\GossipFrame\\ActiveQuestIcon", size = 27 },
    active = { atlas = "Quest-In-Progress-Icon-yellow", texture = "Interface\\GossipFrame\\IncompleteQuestIcon", size = 20 },
    complete = { atlas = "UI-QuestIcon-TurnIn-Normal", texture = "Interface\\GossipFrame\\ActiveQuestIcon", size = 20 },
    -- Match the visible height of the original question mark inside the badge.
    available = { texture = icons .. "available.blp", size = 14 },
}
ns.QuestPinStyle = style

local offerSymbolKeys = {
    itemFromMonster = "questOfferMonsterLoot",
    itemFromObject = "questOfferObjectLoot",
    Object = "questOfferObject",
}
style.offerSymbols = {
    { offerSymbolKeys.itemFromMonster, "Monster loot symbol" },
    { offerSymbolKeys.itemFromObject, "Object loot symbol" },
    { offerSymbolKeys.Object, "Object gear symbol" },
}

local offers = setmetatable({}, { __mode = "k" })

function style.OfferTexture(iconType, fallback)
    return (Questie.usedIcons and Questie.usedIcons[iconType]) or fallback or style.available.texture
end

function style.FixedWorldSize(kind)
    if kind == "available" or kind == "complete" then return style.badge.size end
end

local function ShowOfferTypes(pin, db)
    local shown = not db or db.questOfferTypes ~= false
    -- The starter overlay is optional. The base exclamation mark always
    -- keeps its quest category, including after a level change.
    pin.texture:Show()
    local key = offerSymbolKeys[pin.data and pin.data.StarterType]
    pin.overlayTexture:SetShown(shown and key ~= nil and db ~= nil and db[key] == true
        and pin.overlayTexture:GetTexture() ~= nil)
end

function style.UpdateOffer(pin, isWorldOffer)
    if isWorldOffer then
        offers[pin] = true
        local map = ns:GetModule("worldmap")
        ShowOfferTypes(pin, map.db)
    elseif offers[pin] then
        offers[pin] = nil
        pin.texture:Show()
    end
end

function style.RefreshOffers()
    local db = ns:GetModule("worldmap").db
    for pin in pairs(offers) do ShowOfferTypes(pin, db) end
end

function style.Size(region, look)
    local info = look.atlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(look.atlas)
    local ratio = info and info.width > 0 and info.height > 0 and info.width / info.height or 1
    region:SetSize(look.size * math.min(1, ratio), look.size * math.min(1, 1 / ratio))
end

local function ResizeGlyph(pin, width, height)
    if pin.useQuestPinStyle then
        local look = style[pin.data.Type] or style.active
        local ratio = look.size / style.badge.size
        pin.texture:SetSize(width * ratio, height * ratio)
        pin.overlayTexture:SetSize(width * ratio, height * ratio)
    end
end

function style.ApplyQuestie(pin, enabled)
    if enabled and not pin.questBadge then
        pin.questBadge = pin:CreateTexture(nil, "OVERLAY", nil, -2)
        pin.questBadge:SetAllPoints(pin)
        ns.MapStitch.Look(pin.questBadge, style.badge)
        pin:HookScript("OnSizeChanged", ResizeGlyph)
    end
    if not pin.questBadge then return end

    -- Keep the glyph and overlays in the same draw order as the pin.
    pin.useQuestPinStyle = enabled
    pin.resizeMiniTurnIn = enabled and pin.miniMapIcon and pin.data.Type == "complete" and ResizeGlyph or nil
    if pin.SetFlattensRenderLayers then pin:SetFlattensRenderLayers(enabled) end
    pin.questBadge:SetShown(enabled and pin.data.Type ~= "available")
    pin.texture:ClearAllPoints()
    pin.overlayTexture:ClearAllPoints()
    if enabled then
        pin.texture:SetPoint("CENTER", pin)
        pin.overlayTexture:SetPoint("CENTER", pin)
        ResizeGlyph(pin, pin:GetSize())
    else
        pin.texture:SetAllPoints(pin)
        pin.overlayTexture:SetAllPoints(pin)
    end
end

-- Only match Questie pins eligible for placement on the current view. Different
-- quest states and genuinely different quest-giver locations remain separate.
function style.HasQuestiePin(registered, frames, kind, u, v, toWorld, tolerance)
    for _, pin in pairs(frames) do
        if registered[pin] and not pin.hidden and pin.data and pin.data.Type == kind
            and pin.UiMapID and pin.x and pin.y then
            local x, y = toWorld(pin.UiMapID, pin.x / 100, pin.y / 100)
            if x and y and (x - u)^2 + (y - v)^2 <= tolerance^2 then
                return true
            end
        end
    end
    return false
end
