describe("QuestPinStyle", function()
    local style, db

    before_each(function()
        db = {questOfferTypes = true}
        local addon = {
            GetModule = function() return {db = db} end,
            MapStitch = {Look = function(region, look) region.look = look end},
        }
        assert(loadfile("BetterMap/Map/QuestPinStyle.lua"))("DevsQuestTracker", addon)
        style = addon.QuestPinStyle
    end)

    it("keeps the original turn-in art and size as the reference for offers", function()
        assert.equal("UI-QuestIcon-TurnIn-Normal", style.complete.atlas)
        assert.equal("Interface\\GossipFrame\\ActiveQuestIcon", style.complete.texture)
        assert.equal(20, style.complete.size)
        assert.equal(14, style.available.size)
        assert.matches("available%.blp$", style.available.texture)
    end)

    it("keeps category colors when starter symbols are off and releases pooled frames", function()
        local function Region()
            return {
                shown = true,
                SetShown = function(self, shown) self.shown = shown end,
                Show = function(self) self.shown = true end,
                Hide = function(self) self.shown = false end,
                SetAllPoints = function() end,
                SetAlpha = function() end,
            }
        end

        local pin = {data = {StarterType = "Object"}, texture = Region(), overlayTexture = Region(), CreateTexture = Region}
        pin.overlayTexture.GetTexture = function() return "gear" end
        style.UpdateOffer(pin, true)
        assert.is_false(pin.overlayTexture.shown)
        assert.is_true(pin.texture.shown)
        db.questOfferMonsterLoot = true
        style.RefreshOffers()
        assert.is_false(pin.overlayTexture.shown)
        db.questOfferObject = true
        style.RefreshOffers()
        assert.is_true(pin.overlayTexture.shown)
        db.questOfferTypes = false
        style.RefreshOffers()
        assert.is_true(pin.texture.shown)
        assert.is_false(pin.overlayTexture.shown)
        assert.is_nil(pin.plainQuestOffer)
        db.questOfferTypes = true
        style.RefreshOffers()
        assert.is_true(pin.texture.shown)
        assert.is_true(pin.overlayTexture.shown)
        assert.is_nil(pin.plainQuestOffer)
        db.questOfferTypes = false
        style.RefreshOffers()
        style.UpdateOffer(pin, false)
        db.questOfferTypes = false
        style.RefreshOffers()
        assert.is_true(pin.texture.shown)
        assert.is_nil(pin.plainQuestOffer)
    end)

    it("draws world offers without a badge and restores badges when a frame is reused", function()
        local function Region()
            return {
                SetAllPoints = function() end,
                SetPoint = function() end,
                ClearAllPoints = function() end,
                SetSize = function(self, width) self.width = width end,
                SetShown = function(self, shown) self.shown = shown end,
                IsShown = function(self) return self.shown end,
            }
        end

        local pin = {
            data = {Type = "available"},
            texture = Region(),
            overlayTexture = Region(),
            CreateTexture = Region,
            HookScript = function(self, event, callback) self[event] = callback end,
            GetSize = function() return 27, 27 end,
            SetFlattensRenderLayers = function(self, flatten) self.flatten = flatten end,
        }
        style.ApplyQuestie(pin, true)
        assert.is_true(pin.flatten)
        assert.is_false(pin.questBadge.shown)
        assert.equal(14, pin.texture.width)
        pin:OnSizeChanged(54, 54)
        assert.equal(28, pin.texture.width)
        assert.equal(28, pin.overlayTexture.width)
        pin.data.Type = "complete"
        style.ApplyQuestie(pin, true)
        assert.is_true(pin.questBadge.shown)
        assert.equal(20, pin.texture.width)
        style.ApplyQuestie(pin, false)
        assert.is_false(pin.flatten)
        assert.is_false(pin.questBadge.shown)
    end)

    it("matches only a registered visible pin of the same kind near the same world point", function()
        local pin = {data = {Type = "available"}, UiMapID = 10, x = 50, y = 25}
        local registered, frames = {[pin] = true}, {pin}
        local function ToWorld(map, x, y)
            if map == 10 then return x, y end
        end

        assert.is_true(style.HasQuestiePin(registered, frames, "available", 0.501, 0.25, ToWorld, 0.002))
        assert.is_false(style.HasQuestiePin(registered, frames, "available", 0.6, 0.25, ToWorld, 0.002))
        assert.is_false(style.HasQuestiePin(registered, frames, "complete", 0.5, 0.25, ToWorld, 0.002))
        assert.is_false(style.HasQuestiePin({}, frames, "available", 0.5, 0.25, ToWorld, 0.002))
        pin.hidden = true
        assert.is_false(style.HasQuestiePin(registered, frames, "available", 0.5, 0.25, ToWorld, 0.002))
        pin.hidden, pin.UiMapID = false, 11
        assert.is_false(style.HasQuestiePin(registered, frames, "available", 0.5, 0.25, ToWorld, 0.002))
    end)
end)
