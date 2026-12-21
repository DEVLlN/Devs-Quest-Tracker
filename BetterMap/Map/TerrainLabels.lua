local _, ns = ...
local S = ns.MapStitch

local districts = ns.MapTerrainDistricts
local interiors = ns.MapTerrainInteriorLabels
local landmarks = ns.MapTerrainLandmarks
local atlas = ns.MapTerrainLabelAtlas
local atlasPath = atlas and ns.Media.tex .. "MapTerrainLabels\\Friz-"
local missingPages = {}
local zones = {}
local explore = ns.MapExplore
if explore then
    for _, zone in pairs(explore.achievements) do
        local entries = {}
        for _, piece in pairs(explore.pieces[zone[2]] or {}) do
            entries[#entries + 1] = { piece[2][1], piece[3], piece[4] }
        end
        table.sort(entries, function(a, b) return a[1] < b[1] end)
        zones[zone[1]] = entries
    end
end

local LABEL_SCALE = 1 / 24 -- Keep the base lettering size near the usual full-detail zoom.
local FADE_FROM, HIDE_AT = 30, 98 -- Multiples of whole-world zoom.
local layer
local pool, widths, drawnNames = {}, {}, {}
local used = 0
local view = {}
local layerShown, layerAlpha

local function Acquire(slot)
    local label = pool[slot]
    if not label then
        label = S.NewFrame("Frame", layer)
        label:SetSize(1, 1)
        pool[slot] = label
    end
    return label
end

local function FontString(label)
    if not label.text then
        local text = label:CreateFontString(nil, "OVERLAY")
        text:SetFont(STANDARD_TEXT_FONT, 14, "OUTLINE")
        text:SetTextColor(1, 0.91, 0.70)
        text:SetShadowColor(0, 0, 0, 0.8)
        text:SetShadowOffset(1, -1)
        text:SetPoint("CENTER")
        text:SetShown(not label.baked)
        label.text = text
    end
    return label.text
end

local function UseSprite(label, sprite)
    local image = label.image
    if not image then
        image = label:CreateTexture(nil, "OVERLAY")
        image:SetPoint("CENTER")
        image:Hide()
        label.image = image
    end
    local page, x, y, w, h = unpack(sprite)
    if label.page ~= page then
        if image:SetTexture(atlasPath .. page .. ".blp", "CLAMP", "CLAMP", "LINEAR") == false then
            missingPages[page] = true
            label.page, label.sprite = nil, nil
            return false
        end
        label.page = page
        S.SmoothPinTexture(image)
    end
    if label.sprite ~= sprite then
        local size = atlas.size
        image:SetTexCoord(x / size, (x + w) / size, y / size, (y + h) / size)
        image:SetSize(w / atlas.scale, h / atlas.scale)
        label.sprite = sprite
    end
    return true
end

local function Place(text, u, v, view)
    if not text or text == "" or drawnNames[text] or not u or not v then return end

    local x, y = (u - view.u) * view.px, (v - view.v) * view.py
    if math.abs(x) >= view.hw or math.abs(y) >= view.hh then return end

    local sprite = atlas and atlas.labels[text]
    if sprite and missingPages[sprite[1]] then sprite = nil end
    local w = sprite and sprite[4] / atlas.scale / 2 + 3 or widths[text]
    if not w then
        local label = Acquire(used + 1)
        local line = FontString(label)
        line:SetText(text)
        label.value = text
        w = line:GetStringWidth() / 2 + 6
        widths[text] = w
    end
    if math.abs(x) + w > view.hw or math.abs(y) + 11 > view.hh then return end
    for i = 1, used do
        local other = pool[i]
        if math.abs(x - other.x) < w + other.w and math.abs(y - other.y) < 22 then return end
    end

    used = used + 1
    drawnNames[text] = true
    local label = Acquire(used)
    label.x, label.y, label.w = x, y, w
    local baked = sprite and UseSprite(label, sprite) or false
    if not baked then
        local line = FontString(label)
        if label.value ~= text then
            line:SetText(text)
            label.value = text
        end
    end
    if label.baked ~= baked then
        if label.image then label.image:SetShown(baked) end
        if label.text then label.text:SetShown(not baked) end
        label.baked = baked
    end
    if label.u ~= u or label.v ~= v then
        label:ClearAllPoints()
        label:SetPoint("CENTER", layer, "TOPLEFT", u * view.px, -v * view.py)
        label.u, label.v = u, v
    end
    if used > view.previous then label:Show() end
end

local function PlaceLandmark(area, x, y, view, fallback)
    if x and y and math.abs(x - view.u) < view.hu and math.abs(y - view.v) < view.hv and not S.HiddenAt(x, y) then
        Place(C_Map.GetAreaInfo(area) or fallback, x, y, view)
    end
end

local function Intersects(l, r, t, b, u, v, hu, hv)
    return l and r > u - hu and l < u + hu and b > v - hv and t < v + hv
end

local function Update(u, v, hu, hv, _, steps)
    local mix = S.terrainMix or 0
    local currentRoot = S.Root()
    if mix <= 0.75 or steps >= HIDE_AT or not currentRoot then
        if layerShown then
            layer:Hide()
            layerShown = false
        end
        return
    end

    if not layer then
        layer = S.NewFrame("Frame", currentRoot)
        -- Inherit each canvas zoom step directly from the same root as the terrain tiles.
        layer:SetScale(LABEL_SCALE)
        layer:SetAllPoints(currentRoot)
        layer:SetFrameLevel(S.artTop - 1)
        layer:Hide()
    end
    local width, height = S.Size()
    view.u, view.v, view.hu, view.hv = u, v, hu, hv
    view.px, view.py = width / LABEL_SCALE, height / LABEL_SCALE
    view.hw, view.hh = hu * view.px, hv * view.py

    view.previous = used
    used = 0
    wipe(drawnNames)
    for mapID, entries in pairs(districts) do
        local l, r, t, b = S.Rect(mapID)
        if Intersects(l, r, t, b, u, v, hu, hv) and not S.CityMapHidden(mapID) then
            local city = S.UndergroundCity(mapID)
            if not city or city:IsShown() then
                for _, entry in ipairs(entries) do
                    local name = entry[4] and C_Map.GetAreaInfo(entry[4])
                    Place(name or ns.L[entry[1]], l + entry[2] * (r - l), t + entry[3] * (b - t), view)
                end
                for _, entry in ipairs(interiors[mapID] or {}) do
                    local x, y = S.FromYards(0, entry[2], entry[3])
                    Place(ns.L[entry[1]], x, y, view)
                end
            end
        end
    end
    for mapID, entries in pairs(zones) do
        local l, r, t, b = S.Rect(mapID)
        if Intersects(l, r, t, b, u, v, hu, hv) then
            for _, entry in ipairs(entries) do
                PlaceLandmark(entry[1], l + entry[2] * (r - l), t + entry[3] * (b - t), view)
            end
            for area, point in pairs(landmarks[mapID] or {}) do
                local x, y
                if point[3] then
                    x, y = S.FromYards(point[1], point[2], point[3])
                else
                    x, y = l + point[1] * (r - l), t + point[2] * (b - t)
                end
                PlaceLandmark(area, x, y, view)
            end
        end
    end
    for _, entry in ipairs(ns.MapGapPlaces or {}) do
        PlaceLandmark(entry[1], entry[4][1], entry[4][2], view, entry[2])
    end
    for i = used + 1, view.previous do pool[i]:Hide() end
    local fade = math.max(0, (steps - FADE_FROM) / (HIDE_AT - FADE_FROM))
    local opacity = 1 - fade * fade * (3 - 2 * fade)
    local alpha, shown = math.min(1, (mix - 0.75) / 0.25) * opacity, used > 0
    if layerAlpha ~= alpha then
        layer:SetAlpha(alpha)
        layerAlpha = alpha
    end
    if layerShown ~= shown then
        layer:SetShown(shown)
        layerShown = shown
    end
end

tinsert(S.viewHooks, Update)
