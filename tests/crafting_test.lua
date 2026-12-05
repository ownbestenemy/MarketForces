-- Crafting: known recipes, reagent costs (AH or vendor), what the result
-- brings, the tooltip line and Razzle's Craft tab.
local H = dofile("tests/harness.lua")
local check = H.check

-- Fake profession window: H.recipes[recipeID] = { info, schematic }.
H.recipes = {}
H.tradeLinked = false
C_TradeSkillUI = {
    GetAllRecipeIDs = function()
        local ids = {}
        for id in pairs(H.recipes) do ids[#ids + 1] = id end
        table.sort(ids)
        return ids
    end,
    GetRecipeInfo = function(id) return H.recipes[id] and H.recipes[id].info end,
    GetRecipeSchematic = function(id) return H.recipes[id] and H.recipes[id].schematic end,
    GetBaseProfessionInfo = function() return { professionName = H.profession or "Tailoring" } end,
    IsTradeSkillLinked = function() return H.tradeLinked end,
    CraftRecipe = function() error("Razzle must never craft") end,
}

local function slot(itemID, count, required)
    return { required = required ~= false, reagents = { { itemID = itemID } }, quantityRequired = count }
end
local function recipe(id, name, output, reagents, opts)
    opts = opts or {}
    H.recipes[id] = {
        info = { recipeID = id, name = name, learned = opts.learned ~= false },
        schematic = { recipeID = id, name = name, outputItemID = output, quantityMin = opts.min or 1,
            quantityMax = opts.max or opts.min or 1, reagentSlotSchematics = reagents },
    }
end

-- Fake merchant: H.merchant[i] = { itemID, price, units, available, extended }.
H.merchant = {}
function GetMerchantNumItems() return #H.merchant end
function GetMerchantItemID(i) return H.merchant[i] and H.merchant[i][1] end
function GetMerchantItemInfo(i)
    local m = H.merchant[i]
    return "Item", 0, m[2], m[3], m[4] or -1, true, true, m[5] or false
end

local MF = H.startAddon()
local Crafting = MF:GetModule("Crafting")
local Broker = MF:GetModule("Broker")
check(Crafting and Crafting:IsEnabled(), "crafting module loads")

H.itemNames[2320] = "Coarse Thread"
H.itemNames[2568] = "Brown Linen Vest"
H.itemNames[2570] = "Linen Cloak"
H.itemNames[2996] = "Bolt of Linen Cloth"
H.itemNames[4238] = "Linen Bag"
H.itemNames[118] = "Minor Healing Potion"
H.itemNames[3371] = "Empty Vial"
H.itemNames[2447] = "Peacebloom"
H.vendorPrices = { [2568] = 20, [2570] = 30, [2589] = 1 }
H.bindTypes = { [2570] = 1 } -- the cloak binds when picked up

-- Scan: one listing each, so market value is that unit price.
H.auctions = {
    { itemID = 2589, count = 10, buyout = 1000 },  -- linen 1s each
    { itemID = 2320, count = 5, buyout = 250 },    -- thread 50c on the AH
    { itemID = 2568, count = 1, buyout = 2000 },   -- vest 20s
    { itemID = 2570, count = 1, buyout = 5000 },   -- cloak 50s, but it's bound
    { itemID = 4238, count = 1, buyout = 1500 },   -- bag 15s
    { itemID = 2447, count = 1, buyout = 30 },     -- peacebloom 30c
    { itemID = 118, count = 1, buyout = 100 },     -- potion 1s
}
H.openAuctionHouse()
H.slash("scan")
H.fire("REPLICATE_ITEM_LIST_UPDATE")
H.runTimers()
check(MF.Prices:GetPrice(2589).market == 100, "linen market 1s")

-- Recipes in the open profession window.
recipe(100, "Brown Linen Vest", 2568, { slot(2589, 3), slot(2320, 1), slot(9999, 1, false) })
recipe(101, "Linen Cloak", 2570, { slot(2589, 2), slot(2320, 1) })
recipe(102, "Bolt of Linen Cloth", 2996, { slot(2589, 2) })
recipe(103, "Linen Bag", 4238, { slot(2996, 3), slot(2320, 1) })
recipe(104, "Unlearned Shirt", 4000, { slot(2589, 1) }, { learned = false })
recipe(105, "Enchant Bracer", nil, { slot(2589, 1) })
H.fire("TRADE_SKILL_SHOW")
H.fire("TRADE_SKILL_LIST_UPDATE")
check(next(Crafting.db.char.recipes) == nil, "waits a moment after the window's burst of events")
H.advance(1)
local saved = Crafting.db.char.recipes
check(saved[100] and saved[101] and saved[102] and saved[103], "learned recipes saved")
check(not saved[104], "unlearned recipe skipped")
check(not saved[105], "recipe that makes no item skipped")
check(saved[100].p == "Tailoring" and saved[100].o == 2568, "profession and output kept")
check(#saved[100].r == 4, "optional reagent left out")

-- Merchant: thread 10c, vials 10c for 3, a limited and a token item skipped.
H.merchant = {
    { 2320, 10, 1 },
    { 3371, 10, 3 },
    { 2321, 100, 1, 3 },
    { 4500, 500, 1, -1, true },
}
H.fire("MERCHANT_SHOW")
check(Crafting:VendorBuyPrice(2320) == 10, "thread vendor price saved")
check(math.abs(Crafting:VendorBuyPrice(3371) - 10 / 3) < 1e-9, "bundle priced per unit")
check(Crafting:VendorBuyPrice(2321) == nil, "limited stock skipped")
check(Crafting:VendorBuyPrice(4500) == nil, "token purchase skipped")

local price, source = Crafting:ReagentPrice(2320)
check(price == 10 and source == "vendor", "vendor thread beats the AH's 50c")
price, source = Crafting:ReagentPrice(2589)
check(price == 100 and source == "AH", "linen from the AH")

-- Your bags: 20 linen and 4 thread.
H.bags = { [0] = { { itemID = 2589, stackCount = 20 }, { itemID = 2320, stackCount = 4 } } }

local vest = Crafting:Evaluate(100)
check(vest.cost == 310, "vest costs 3 linen + 1 vendor thread = 3s 10c (got " .. tostring(vest.cost) .. ")")
check(vest.value == 1900 and vest.how == "AH", "vest brings 20s less the 5% cut")
check(vest.profit == 1590, "vest profit 15s 90c, copper kept")
check(vest.canMake == 4, "bags hold reagents for 4 vests")
check(vest.ahCost == 350 and vest.vendorSaves == 40, "all from the AH 3s 50c; the vendor thread saves 40c")
check(#vest.vendorItems == 1 and vest.vendorItems[1] == 2320, "thread is the vendor buy")
check(Crafting:Evaluate(102).vendorSaves == nil and #Crafting:Evaluate(102).vendorItems == 0, "no vendor, no saving")

local cloak = Crafting:Evaluate(101)
check(cloak.bound and cloak.value == 30 and cloak.how == "vendor", "bound cloak only sells to a vendor")
check(cloak.profit == 210 * -1 + 30, "cloak loses money")

local bag = Crafting:Evaluate(103)
check(bag.cost == nil and bag.missing == 1 and bag.partial == 10, "bolts have no price: cost unknown")
check(bag.profit == nil, "no profit without a cost")

local bolt = Crafting:Evaluate(102)
check(bolt.cost == 200 and bolt.value == nil and bolt.profit == nil, "bolt has no sale price")

-- A vendor bundle costs a fraction of a copper per unit; the craft rounds up.
-- Makes 1 to 3 potions, so 2 on average.
recipe(106, "Minor Healing Potion", 118, { slot(3371, 1), slot(2447, 1) }, { min = 1, max = 3 })
H.fire("TRADE_SKILL_LIST_UPDATE")
H.advance(1)
local potion = Crafting:Evaluate(106)
check(potion.cost == 34, "3c and a third plus 30c rounds up to 34c (got " .. tostring(potion.cost) .. ")")
check(potion.made == 2 and potion.value == 190, "two potions at 95c after the cut")
check(potion.profit == 156, "potion profit")

-- An output the client hasn't loaded yet: no value until its info (vendor
-- price, binding) is in, even with an AH price saved.
H.auctions[#H.auctions + 1] = { itemID = 7777, count = 1, buyout = 100 }
H.slash("scan force")
H.fire("REPLICATE_ITEM_LIST_UPDATE")
H.runTimers()
recipe(108, "Mystery Gloves", 7777, { slot(2589, 1) })
H.fire("TRADE_SKILL_LIST_UPDATE")
H.advance(1)
local gloves = Crafting:Evaluate(108)
check(gloves.loading and gloves.value == nil and gloves.profit == nil, "unloaded output has no value yet")
check(H.itemRequests and H.itemRequests[7777], "its info is asked for")
H.itemNames[7777] = "Mystery Gloves"
H.vendorPrices[7777] = 500
gloves = Crafting:Evaluate(108)
check(not gloves.loading and gloves.value == 500 and gloves.how == "vendor",
    "once loaded, its vendor price beats the AH's 95c")
-- Off the visible page, a loading output is still waited for on the Craft tab.
H.itemNames[7777], H.vendorPrices[7777] = nil, nil
Broker.craftPage = 99
if Broker.RefreshCraft and Broker.frame then
    Broker:RefreshCraft()
    check(Broker.craftWaitingFor[7777], "loading output tracked even off the page")
end
H.itemNames[7777], H.vendorPrices[7777] = "Mystery Gloves", 500
Broker.craftPage = 1
H.recipes[108] = nil
H.fire("TRADE_SKILL_LIST_UPDATE")
H.advance(1)

local list = Crafting:Evaluations()
check(list[1].recipeID == 100 and list[2].recipeID == 106 and list[3].recipeID == 101,
    "best profit first, losses after")
check(list[4].recipe.n == "Bolt of Linen Cloth" and list[5].recipe.n == "Linen Bag", "unpriced last, by name")

-- Tooltip line.
local lines = H.showItemTooltip(2568)
local found
for _, line in ipairs(lines) do if line:find("^Crafting cost") then found = line end end
check(found == "Crafting cost = 3s 10c (profit +15s 90c)", "tooltip crafting line (got " .. tostring(found) .. ")")
lines = H.showItemTooltip(4238)
found = nil
for _, line in ipairs(lines) do if line:find("^Crafting cost") then found = line end end
check(found == "Crafting cost = no price for 1 reagent", "tooltip says what's missing")
lines = H.showItemTooltip(2589)
found = nil
for _, line in ipairs(lines) do if line:find("^Crafting cost") then found = line end end
check(found == nil, "no crafting line on items you can't make")
H.slash("crafttip")
lines = H.showItemTooltip(2568)
found = nil
for _, line in ipairs(lines) do if line:find("^Crafting cost") then found = line end end
check(found == nil, "crafttip turns the line off")
H.slash("crafttip")

-- Chat.
H.clearChat()
H.slash("craft")
check(H.chatHas("Brown Linen Vest: 3s 10c, %+15s 90c"), "/mf craft lists the best crafts")
H.clearChat()
H.slash("craft linen bag")
check(H.chatHas("3 x Bolt of Linen Cloth: no price"), "/mf craft <name> shows the breakdown")

-- Someone else's (linked) profession window is ignored.
H.tradeLinked = true
recipe(107, "Someone Else's Recipe", 5000, { slot(2589, 1) })
H.fire("TRADE_SKILL_LIST_UPDATE")
H.advance(1)
check(not Crafting.db.char.recipes[107], "linked profession ignored")
H.tradeLinked = false
H.recipes[107] = nil

-- A recipe whose data hasn't loaded yet keeps its saved entry.
local vestData = H.recipes[100]
H.recipes[100] = { info = vestData.info, schematic = nil }
H.fire("TRADE_SKILL_LIST_UPDATE")
H.advance(1)
check(Crafting.db.char.recipes[100] and Crafting.db.char.recipes[101], "vest kept while its schematic loads")
H.recipes[100] = { info = nil, schematic = vestData.schematic }
H.fire("TRADE_SKILL_LIST_UPDATE")
H.advance(1)
check(Crafting.db.char.recipes[100], "vest kept while its info loads")
H.recipes[100] = { info = vestData.info, schematic = { outputItemID = 2568, quantityMin = 1, quantityMax = 1,
    reagentSlotSchematics = { slot(2589, 3), { required = true, reagents = {}, quantityRequired = 1 } } } }
H.fire("TRADE_SKILL_LIST_UPDATE")
H.advance(1)
check(#Crafting.db.char.recipes[100].r == 4, "a half-loaded vest doesn't replace the whole one")
H.recipes[100] = vestData

-- Unlearned recipes drop out of that profession only.
H.recipes[101] = nil
H.fire("TRADE_SKILL_LIST_UPDATE")
H.advance(1)
check(not Crafting.db.char.recipes[101] and Crafting.db.char.recipes[100], "cloak gone once it's no longer listed")
recipe(102, "Bolt of Linen Cloth", 2996, { slot(2589, 2) }, { learned = false })
H.fire("TRADE_SKILL_LIST_UPDATE")
H.advance(1)
check(not Crafting.db.char.recipes[102], "bolt gone once the window says it's unlearned")

-- A profession whose recipes are all confirmed unlearned empties out.
H.profession = "Alchemy"
H.recipes = {}
recipe(300, "Elixir", 3000, { slot(2589, 1) })
H.fire("TRADE_SKILL_SHOW")
H.advance(1)
check(Crafting.db.char.recipes[300], "alchemy recipe saved")
H.recipes[300].info.learned = false
H.fire("TRADE_SKILL_LIST_UPDATE")
H.advance(1)
check(not Crafting.db.char.recipes[300], "dropped once the window says it's unlearned, even with nothing left")
H.recipes[300] = nil
H.profession = "Tailoring"
H.recipes = { [100] = vestData }
H.profession = "Cooking"
H.recipes = {}
recipe(200, "Spiced Wolf Meat", 2680, { slot(2589, 1) })
H.fire("TRADE_SKILL_SHOW")
H.advance(1)
check(Crafting.db.char.recipes[200] and Crafting.db.char.recipes[100], "another profession keeps the first one's")

-- Craft tab.
local frame = MarketForcesRazzleFrame
check(frame and #frame.tabs == 4 and frame.tabs[4].text == "Craft", "Craft tab exists")
frame.tabs[4]:Click()
check(Broker.tab == "Craft" and frame.pages.Craft.shown and not frame.pages.Sell.shown, "Craft tab opens")
check(H.plain(frame.craftLines[1].text) == "Brown Linen Vest", "best craft first")
check(H.plain(frame.craftProfits[1].text) == "+15s 90c", "its profit beside it")
check(H.plain(frame.craftName.text) == "Pick a recipe", "nothing picked yet")
frame.craftRows[1]:Click()
check(Broker.craftRecipe == 100, "vest picked")
check(H.plain(frame.craftLines[1].text) == "> Brown Linen Vest", "picked row marked")
check(H.plain(frame.craftMakes.text) == "Makes 1, Tailoring", "makes line")
check(H.plain(frame.craftPartLines[1].text) == "3 x Linen Cloth"
    and H.plain(frame.craftPartPrices[1].text) == "3s (AH)",
    "linen reagent line (got " .. H.plain(frame.craftPartPrices[1].text) .. ")")
check(H.plain(frame.craftPartPrices[2].text) == "10c (vendor, AH 50c)", "thread from the vendor, AH beside it")
check(H.plain(frame.craftSummary[1].text) == "All from the AH  3s 50c a craft", "all-AH line")
check(H.plain(frame.craftSummary[2].text) == "AH + vendor  3s 10c a craft, saves 40c", "AH + vendor line")
check(H.plain(frame.craftSummary[3].text) == "Sells for  19s on the AH after the 5% cut", "sells line")
check(H.plain(frame.craftSummary[4].text) == "Profit  +15s 90c a craft", "profit line")
check(H.plain(frame.craftSummary[5].text) == "In your bags  reagents for 4 crafts", "bags line")
check(H.plain(frame.speech.text):find("3s 50c from the AH, 3s 10c if you grab the Coarse Thread from a vendor. "
    .. "Gotta get them from here or out there, boss.", 1, true), "Razzle says where to shop")
check(H.plain(frame.speech.text):find("That's +15s 90c a craft", 1, true), "Razzle sums it up")

-- Profession filter cycles All -> Cooking -> Tailoring -> All.
frame.craftProfession:Click()
check(Broker.craftProfession == "Cooking" and frame.craftProfession.text == "Cooking", "filter to Cooking")
check(H.plain(frame.craftLines[1].text) == "Spiced Wolf Meat" and frame.craftLines[2].text == "", "only cooking")
frame.craftProfession:Click()
check(Broker.craftProfession == "Tailoring", "then Tailoring")
frame.craftProfession:Click()
check(Broker.craftProfession == nil and frame.craftProfession.text == "All professions", "back to all")

-- A vendor visit refreshes the tab.
H.merchant = { { 2589, 50, 1 } }
H.fire("MERCHANT_SHOW")
check(H.plain(frame.craftPartPrices[1].text) == "1s 50c (vendor, AH 3s)", "cheaper vendor linen shows at once")

H.finish("crafting")
