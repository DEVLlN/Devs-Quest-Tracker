---@class TrackerCategoryOrder
local TrackerCategoryOrder = QuestieLoader:CreateModule("TrackerCategoryOrder")
---@type l10n
local l10n = QuestieLoader:ImportModule("l10n")

TrackerCategoryOrder.Pinned = "Questie:PinnedQuests"
TrackerCategoryOrder.Completed = "Questie:CompletedQuests"
TrackerCategoryOrder.Dungeon = "dungeon"
TrackerCategoryOrder.Zone = "zone"

local defaultTypes = {
    TrackerCategoryOrder.Completed, TrackerCategoryOrder.Pinned, TrackerCategoryOrder.Dungeon, TrackerCategoryOrder.Zone,
}
local typeNames = {
    [TrackerCategoryOrder.Completed] = "Completed",
    [TrackerCategoryOrder.Pinned] = "Pinned",
    [TrackerCategoryOrder.Dungeon] = "Dungeon",
    [TrackerCategoryOrder.Zone] = "Zone",
}
local categories = {}

local function _IsSpecial(key)
    return key == TrackerCategoryOrder.Completed or key == TrackerCategoryOrder.Pinned
end

local function _CategoryType(key, groups)
    if _IsSpecial(key) then return key end
    local category = groups[key] or categories[key]
    return category and category.dungeon and TrackerCategoryOrder.Dungeon or TrackerCategoryOrder.Zone
end

local function _Alphabetical(a, b)
    local aName, bName = a:lower(), b:lower()
    if aName ~= bName then return aName < bName end
    return a < b
end

local function _NormalizeTypes(saved, legacyGroups)
    local order, seen = {}, {}
    local function add(key)
        if not seen[key] and typeNames[key] then
            order[#order + 1] = key
            seen[key] = true
        end
    end
    for _, key in ipairs(saved or legacyGroups or {}) do
        if saved or _IsSpecial(key) then add(key) end
    end
    for _, key in ipairs(defaultTypes) do add(key) end
    return order
end

-- Keep cached ranks for groups that are temporarily missing from the log.
local function _GroupRanks(groups)
    local order, seen, remaining = {}, {}, {}
    for _, key in ipairs(Questie.db.char.trackerCategoryOrder or {}) do
        if not seen[key] and not _IsSpecial(key) then
            order[#order + 1] = key
            seen[key] = true
        end
    end
    for key in pairs(groups) do
        if not seen[key] and not _IsSpecial(key) then
            remaining[#remaining + 1] = key
        end
    end
    table.sort(remaining, _Alphabetical)
    for _, key in ipairs(remaining) do order[#order + 1] = key end
    return order
end

function TrackerCategoryOrder.SetCategories(currentCategories)
    categories = currentCategories
end

function TrackerCategoryOrder.GetLabel(key)
    if key == TrackerCategoryOrder.Pinned then return l10n("Pinned Quests") end
    if key == TrackerCategoryOrder.Completed then return l10n("Completed Quests") end
    return key
end

function TrackerCategoryOrder.GetTypeLabels()
    local labels = {}
    for key, name in pairs(typeNames) do labels[key] = l10n(name) end
    return labels
end

function TrackerCategoryOrder.GetTypeOrder()
    local char = Questie.db.char
    return _NormalizeTypes(char.trackerCategoryTypeOrder, char.trackerCategoryOrder)
end

function TrackerCategoryOrder.SetTypeOrder(order)
    Questie.db.char.trackerCategoryTypeOrder = _NormalizeTypes(order)
end

---Apply the same type order to the tracker and map quest log.
function TrackerCategoryOrder.GetOrder(groups)
    groups = groups or categories
    local buckets = {
        [TrackerCategoryOrder.Dungeon] = {},
        [TrackerCategoryOrder.Zone] = {},
        [TrackerCategoryOrder.Completed] = {TrackerCategoryOrder.Completed},
        [TrackerCategoryOrder.Pinned] = {TrackerCategoryOrder.Pinned},
    }
    for _, key in ipairs(_GroupRanks(groups)) do
        if groups[key] then
            local bucket = buckets[_CategoryType(key, groups)]
            bucket[#bucket + 1] = key
        end
    end
    local order = {}
    for _, categoryType in ipairs(TrackerCategoryOrder.GetTypeOrder()) do
        for _, key in ipairs(buckets[categoryType]) do order[#order + 1] = key end
    end
    return order
end

function TrackerCategoryOrder.ResetGroups()
    local char = Questie.db.char
    char.trackerCategoryTypeOrder = TrackerCategoryOrder.GetTypeOrder()
    char.trackerCategoryOrder = nil
end

function TrackerCategoryOrder.Reset()
    Questie.db.char.trackerCategoryTypeOrder = nil
    Questie.db.char.trackerCategoryOrder = nil
end

function TrackerCategoryOrder.CanMoveBetween(key, targetKey)
    return key ~= targetKey and not _IsSpecial(key) and not _IsSpecial(targetKey)
        and _CategoryType(key, categories) == _CategoryType(targetKey, categories)
end

function TrackerCategoryOrder.Move(key, targetKey)
    if not TrackerCategoryOrder.CanMoveBetween(key, targetKey) then return false end
    local order = _GroupRanks(categories)
    local from, to
    for index, category in ipairs(order) do
        if category == key then from = index end
        if category == targetKey then to = index end
    end
    if not from or not to then return false end
    table.remove(order, from)
    table.insert(order, to, key)
    -- Capture the type order before overwriting any old list with special groups in it.
    TrackerCategoryOrder.SetTypeOrder(TrackerCategoryOrder.GetTypeOrder())
    Questie.db.char.trackerCategoryOrder = order
    return true
end

function TrackerCategoryOrder.SavePreset(name)
    local preset = _GroupRanks(categories)
    preset.types = TrackerCategoryOrder.GetTypeOrder()
    Questie.db.profile.trackerCategoryPresets[name] = preset
end

function TrackerCategoryOrder.LoadPreset(name)
    local preset = Questie.db.profile.trackerCategoryPresets[name]
    if not preset then return end
    local order = {}
    for index, key in ipairs(preset) do order[index] = key end
    TrackerCategoryOrder.SetTypeOrder(_NormalizeTypes(preset.types, order))
    Questie.db.char.trackerCategoryOrder = order
end
