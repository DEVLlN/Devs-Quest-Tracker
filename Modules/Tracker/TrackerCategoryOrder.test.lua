dofile("setupTests.lua")

describe("TrackerCategoryOrder", function()
    local order
    local pinned = "Questie:PinnedQuests"
    local completed = "Questie:CompletedQuests"

    before_each(function()
        Questie.db = {char = {}, profile = {trackerCategoryPresets = {}}}
        dofile("Modules/Tracker/TrackerCategoryOrder.lua")
        order = QuestieLoader:ImportModule("TrackerCategoryOrder")
        order.SetCategories({
            Westfall = {},
            ["The Deadmines"] = {dungeon = true},
            ["Blackfathom Deeps"] = {dungeon = true},
            ["Dun Morogh"] = {},
        })
    end)

    it("sorts special groups, dungeons, and other categories in order", function()
        assert.are.same({completed, pinned, "Blackfathom Deeps", "The Deadmines", "Dun Morogh", "Westfall"}, order.GetOrder())
    end)

    it("shares the four type priorities with groups visible only in the log", function()
        order.SetTypeOrder({order.Zone, completed, pinned, order.Dungeon})
        order.Move("Westfall", "Dun Morogh")
        local logGroups = {Westfall = {}, ["Wailing Caverns"] = {dungeon = true},
            ["Blackfathom Deeps"] = {dungeon = true}, ["The Deadmines"] = {dungeon = true}, Elwynn = {}}
        assert.are.same({"Westfall", "Elwynn", completed, pinned,
            "Blackfathom Deeps", "The Deadmines", "Wailing Caverns"}, order.GetOrder(logGroups))
    end)

    it("preserves individual ranks while sorting types or temporarily losing groups", function()
        assert.is_true(order.Move("Westfall", "Dun Morogh"))
        order.SetCategories({["Dun Morogh"] = {}, Elwynn = {}})
        order.SetTypeOrder({order.Zone, order.Dungeon, pinned, completed})
        assert.are.same({"Dun Morogh", "Elwynn", pinned, completed}, order.GetOrder())
        assert.is_false(order.Move("Westfall", nil))
        order.SetCategories({Westfall = {}, ["Dun Morogh"] = {}, Elwynn = {}})
        assert.are.same({"Westfall", "Dun Morogh", "Elwynn", pinned, completed}, order.GetOrder())
        order.ResetGroups()
        assert.are.same({"Dun Morogh", "Elwynn", "Westfall", pinned, completed}, order.GetOrder())
        assert.are.same({order.Zone, order.Dungeon, pinned, completed}, order.GetTypeOrder())
    end)

    it("deduplicates saved ranks and keeps tracker drags within a type", function()
        Questie.db.char.trackerCategoryOrder = {"The Deadmines", completed, completed, pinned, "Westfall"}
        assert.are.same({completed, pinned, "The Deadmines", "Blackfathom Deeps", "Westfall", "Dun Morogh"}, order.GetOrder())
        assert.is_false(order.CanMoveBetween("The Deadmines", completed))
        assert.is_false(order.CanMoveBetween("The Deadmines", "Westfall"))
        assert.is_true(order.CanMoveBetween("The Deadmines", "Blackfathom Deeps"))
    end)

    it("loads the shared keys before QuestSection in all supported client manifests", function()
        for _, expansion in ipairs({"Cata", "Forever", "Mists", "TBC", "Vanilla", "Wrath"}) do
            local file = assert(io.open("DevsQuestTracker_" .. expansion .. ".toc"))
            local toc = file:read("*a")
            file:close()
            local keys = assert(toc:find("Modules\\Tracker\\TrackerCategoryOrder.lua", 1, true))
            local section = assert(toc:find("Modules\\Tracker\\Sections\\QuestSection.lua", 1, true))
            assert.is_true(keys < section)
            assert.is_truthy(toc:find("Modules\\Tracker\\LinePool\\ExpandZoneButton.lua", 1, true))
            assert.is_nil(toc:find("Modules\\Tracker\\TrackerCategoryDrag.lua", 1, true))
        end
    end)

    it("reapplies both orders from an independent preset snapshot", function()
        order.SetTypeOrder({order.Dungeon, order.Zone, pinned, completed})
        assert.is_true(order.Move("The Deadmines", "Blackfathom Deeps"))
        order.SavePreset("Dungeons first")
        order.Reset()
        order.LoadPreset("Dungeons first")
        assert.are.equal("The Deadmines", order.GetOrder()[1])
        Questie.db.char.trackerCategoryOrder[1] = "changed"
        Questie.db.char.trackerCategoryTypeOrder[1] = "changed"
        local preset = Questie.db.profile.trackerCategoryPresets["Dungeons first"]
        assert.are.equal("The Deadmines", preset[1])
        assert.are.equal(order.Dungeon, preset.types[1])
    end)

    it("restores an older preset with its original special-group order", function()
        Questie.db.profile.trackerCategoryPresets.Old = {pinned, completed, "Westfall"}
        order.LoadPreset("Old")
        assert.are.same({pinned, completed, order.Dungeon, order.Zone}, order.GetTypeOrder())
    end)
end)
