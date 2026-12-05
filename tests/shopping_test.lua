-- Shopping list: missing reagents, where to get them, and Razzle docking
-- beside the profession and vendor windows.
local H = dofile("tests/harness.lua")
local check = H.check

function UnitName(unit) return unit == "npc" and H.npcName or "Mark" end

-- Fake profession window (see crafting_test.lua).
H.recipes = {}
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
    CraftRecipe = function() error("Razzle must never craft") end,
}
local function slot(itemID, count)
    return { required = true, reagents = { { itemID = itemID } }, quantityRequired = count }
end
local function recipe(id, name, output, reagents)
    H.recipes[id] = {
        info = { recipeID = id, name = name, learned = true },
        schematic = { recipeID = id, name = name, outputItemID = output, quantityMin = 1, quantityMax = 1,
            reagentSlotSchematics = reagents },
    }
end

-- Fake merchant.
H.merchant = {}
function GetMerchantNumItems() return #H.merchant end
function GetMerchantItemID(i) return H.merchant[i] and H.merchant[i][1] end
function GetMerchantItemInfo(i)
    local m = H.merchant[i]
    return "Item", 0, m[2], m[3] or 1, -1, true, true, false
end
function BuyMerchantItem() error("Razzle must never buy") end

local MF = H.startAddon()
local Shopping = MF:GetModule("Shopping")
local Broker = MF:GetModule("Broker")
check(Shopping and Shopping:IsEnabled(), "shopping module loads")

-- Item kinds: cloth and ore are farmed; thread and the dust are not.
local kinds = { [2589] = { 7, 5 }, [2770] = { 7, 7 }, [2320] = { 7, 11 }, [3000] = { 7, 12 } }
C_Item.GetItemInfoInstant = function(itemID)
    local k = kinds[itemID]
    return itemID, "", "", "", 0, k and k[1] or 15, k and k[2] or 0
end
check(Shopping.IsFarmable(2770) and Shopping.IsFarmable(2589), "ore and cloth are farmed")
check(not Shopping.IsFarmable(2320), "thread is not")

H.itemNames[2320] = "Coarse Thread"
H.itemNames[2568] = "Brown Linen Vest"
H.itemNames[2840] = "Copper Bar"
H.itemNames[2851] = "Copper Chain Belt"
H.itemNames[3000] = "Strange Dust"

-- Scan: linen 1s, thread 50c, ore 1s.
H.auctions = {
    { itemID = 2589, count = 10, buyout = 1000 },
    { itemID = 2320, count = 5, buyout = 250 },
    { itemID = 2770, count = 1, buyout = 100 },
}
H.openAuctionHouse()
H.slash("scan")
H.fire("REPLICATE_ITEM_LIST_UPDATE")
H.runTimers()
H.closeAuctionHouse()

-- The profession window opens: Razzle docks beside it on the Craft tab.
recipe(100, "Brown Linen Vest", 2568, { slot(2589, 3), slot(2320, 1) })
recipe(400, "Copper Chain Belt", 2851, { slot(2840, 6), slot(3000, 1) })
recipe(401, "Copper Bar", 2840, { slot(2770, 1) })
ProfessionsFrame = CreateFrame("Frame", "ProfessionsFrame")
ProfessionsFrame.CraftingPage = { SchematicForm = { Init = function() end } }
H.itemNames[2568] = nil -- the vest's item data hasn't loaded yet
H.fire("TRADE_SKILL_SHOW")
H.advance(1)
local frame = MarketForcesRazzleFrame
check(frame and frame.shown and Broker.docked and Broker.dockedTo == "craft",
    "Razzle docks beside the profession window")
check(Broker.tab == "Craft", "on the Craft tab")
check(Broker.craftProfession == "Tailoring", "showing the open profession")
check(#frame.tabs == 5 and frame.tabs[5].text == "List", "List tab exists")
check(Broker.minimized and frame.mini.shown and not frame.pages.Craft.shown and not frame.tabs[1].shown
    and not frame.speech.shown, "opens as the small bar first")
check(H.plain(frame.miniText.text) == "Click me for costs and profit, boss.", "small bar line (got "
    .. tostring(frame.miniText.text) .. ")")
check(Broker.miniWaitingFor[2568], "the bar waits for the vest's data")
-- It loads (vendor price 10s): the bar names the best earner.
H.vendorPrices = H.vendorPrices or {}
H.itemNames[2568], H.vendorPrices[2568] = "Brown Linen Vest", 1000
H.fire("GET_ITEM_INFO_RECEIVED", 2568)
H.advance(1)
check(H.plain(frame.miniText.text) == "Best earner: Brown Linen Vest, +6s 50c a craft. Click me for the numbers.",
    "bar updates when the data arrives (got " .. tostring(H.plain(frame.miniText.text)) .. ")")
H.vendorPrices[2568] = nil
frame.mini:Click()
check(not Broker.minimized and not frame.mini.shown and frame.pages.Craft.shown and frame.tabs[1].shown
    and frame.speech.shown and Broker.tab == "Craft", "clicking the bar opens the Craft tab")
frame.sizeButton:Click()
check(Broker.minimized and frame.mini.shown and not frame.pages.Craft.shown, "the - button shrinks it again")
frame.sizeButton:Click()
check(not Broker.minimized and frame.pages.Craft.shown, "and + opens it")
H.fire("TRADE_SKILL_SHOW")
H.advance(1)
check(not Broker.minimized and frame.pages.Craft.shown, "already open beside it: stays open")

-- Picking a recipe in Blizzard's window picks it in Razzle's.
ProfessionsFrame.CraftingPage.SchematicForm:Init({ recipeID = 100 })
check(Broker.craftRecipe == 100, "Razzle follows the profession window's recipe")
check(H.plain(frame.craftListLabel.text) == "On your list: 0", "not on the list yet")
check(not frame.craftListMinus.enabled and frame.craftListPlus.enabled, "-1 off, +1 on")
frame.craftListPlus:Click()
frame.craftListPlus:Click()
check(Shopping:Crafts(100) == 2 and H.plain(frame.craftListLabel.text) == "On your list: 2", "two vests on the list")
frame.craftListMinus:Click()
frame.craftListPlus5:Click()
check(Shopping:Crafts(100) == 6, "-1 and +5")
frame.craftListMinus:Click()
frame.craftListMinus:Click()
frame.craftListMinus:Click()
frame.craftListMinus:Click()
check(Shopping:Crafts(100) == 2, "back to two")

-- Another profession's window: the vest isn't shown, so the buttons can't add it.
local tailoring = H.recipes
H.profession, H.recipes = "Mining", {}
recipe(500, "Smelt Copper", 2840, { slot(2770, 1) })
H.fire("TRADE_SKILL_LIST_UPDATE")
H.advance(1)
H.profession, H.recipes = "Tailoring", tailoring
check(Broker.craftProfession == "Mining" and Broker.craftRecipe == 100, "showing Mining, vest still picked")
check(Broker.craftShown == nil and not frame.craftListPlus.enabled and not frame.craftListPlus5.enabled,
    "buttons off while the picked recipe is filtered out")
frame.craftListPlus:Click()
check(Shopping:Crafts(100) == 2, "a hidden recipe can't be added")
Broker.craftProfession = "Tailoring"
Broker:RefreshCraft()

H.slash("shop add Copper Chain Belt")
check(Shopping:Crafts(400) == 1, "/mf shop add")
H.slash("shop add nonsense 3")
check(H.chatHas("No known recipe called nonsense"), "unknown recipe")

-- Bags: 4 linen. The list: 2 vests (6 linen, 2 thread), 1 belt (6 bars, 1 dust).
H.bags = { [0] = { { itemID = 2589, stackCount = 4 } } }
local needs = Shopping:Needs()
check(#needs.recipes == 2 and needs.recipes[1][3] == "Brown Linen Vest", "two recipes, by name")
local byID = {}
for _, item in ipairs(needs.items) do byID[item.itemID] = item end
check(byID[2589].need == 6 and byID[2589].have == 4 and byID[2589].short == 2, "linen: need 6, have 4")
check(byID[2589].src.best == "AH" and byID[2589].src.farm, "linen from the AH, or farm it")
check(byID[2320].src.best == "AH" and byID[2320].cost == 100, "thread from the AH until a vendor is known")
check(byID[2840].short == 6 and byID[2840].src.best == "craft", "bars: you can make them")
check(byID[3000].src.best == "farm", "dust: nobody sells it")
check(needs.total == 300 and needs.unpriced == 2 and needs.shortCount == 4, "about 3s, plus 2 to make or farm")
check(H.plain(Shopping.WhereText(byID[2589])) == "AH ~2s, or farm it", "linen where text")
check(Shopping.WhereText(byID[3000]) == "farm it, baby!", "farm it, baby!")
check(Shopping.WhereText(byID[2840]) == "make it", "make it")

-- The List tab.
frame.tabs[5]:Click()
check(Broker.tab == "List", "List tab opens")
check(frame.listRecipeLines[1].text == "2 x Brown Linen Vest"
    and frame.listRecipeLines[2].text == "1 x Copper Chain Belt",
    "recipes listed")
local function listRow(itemID)
    for i, row in ipairs(frame.listItemRows) do
        if row.itemID == itemID then
            return H.plain(frame.listItemLines[i].text), H.plain(frame.listItemWhere[i].text)
        end
    end
end
local left, right = listRow(2589)
check(left == "2 x Linen Cloth (have 4)" and right == "AH ~2s, or farm it", "linen row (got " .. tostring(left)
    .. " | " .. tostring(right) .. ")")
left, right = listRow(3000)
check(left == "1 x Strange Dust" and right == "farm it, baby!", "dust row")
check(H.plain(frame.listTotal.text) == "About 3s to buy what's short, plus 2 to make or farm.", "total line")

-- Close the profession window: Razzle goes with it.
H.fire("TRADE_SKILL_CLOSE")
check(not frame.shown and not Broker.docked, "Razzle leaves with the profession window")

-- A vendor that sells nothing on the list: no pop-up.
MerchantFrame = CreateFrame("Frame", "MerchantFrame")
H.npcName = "Smith"
H.merchant = { { 5956, 18 } }
H.fire("MERCHANT_SHOW")
check(not frame.shown, "no pop-up at a vendor with nothing you need")
H.fire("MERCHANT_CLOSED")

-- Krakk sells thread: Razzle pops up beside the vendor on the List tab.
H.npcName = "Krakk"
H.merchant = { { 2320, 10 } }
H.fire("MERCHANT_SHOW")
check(frame.shown and Broker.dockedTo == "merchant" and Broker.tab == "List", "pops up beside the vendor")
check(Broker.minimized and not frame.pages.List.shown, "as the small bar")
check(H.plain(frame.miniText.text) == "This vendor sells 1 thing on your list, boss. Click me.",
    "bar says what this vendor has (got " .. tostring(frame.miniText.text) .. ")")
frame.mini:Click()
check(not Broker.minimized and frame.pages.List.shown, "click opens the list")
left, right = listRow(2320)
check(left == "2 x Coarse Thread" and right == "here, 20c",
    "thread marked as sold here (got " .. tostring(right) .. ")")
check(H.plain(frame.speech.text):find("^This one sells some of what's on your list, boss."), "Razzle says so")
check(H.plain(frame.speech.text):find("get out there and farm, baby!", 1, true), "and to farm the dust")
H.fire("MERCHANT_CLOSED")
check(not frame.shown, "leaves with the vendor")
check(Shopping:Needs().total == 220, "thread now priced at the vendor: 2s linen + 20c thread")
needs = Shopping:Needs()
for _, item in ipairs(needs.items) do byID[item.itemID] = item end
check(byID[2320].src.best == "vendor" and H.plain(Shopping.WhereText(byID[2320])) == "vendor 20c (Krakk)",
    "away from the vendor it names Krakk")

-- A vendor bundle: 5 dust for 1s. One short still costs the whole bundle.
MF.Crafting.db.global.vendor[3000] = { 100, 5, H.now, "Krakk" }
needs = Shopping:Needs()
for _, item in ipairs(needs.items) do byID[item.itemID] = item end
check(byID[3000].src.best == "vendor" and byID[3000].cost == 100, "one dust from a 5-for-1s bundle costs 1s")
check(H.plain(Shopping.WhereText(byID[3000])) == "vendor 1s (Krakk)", "bundle price shown")
check(Shopping.VendorCost(3000, 6) == 200, "six need two bundles")
-- With the AH selling dust at 30c, one is cheaper there than a 1s bundle;
-- five are cheaper from the vendor.
H.auctions = { { itemID = 3000, count = 10, buyout = 300 } }
H.openAuctionHouse()
H.slash("scan force")
H.fire("REPLICATE_ITEM_LIST_UPDATE")
H.runTimers()
H.closeAuctionHouse()
check(MF.Prices:GetPrice(3000) and MF.Prices:GetPrice(3000).market == 30, "dust 30c on the AH")
check(Shopping.Source(3000, 1).best == "AH", "one dust: the AH's 30c beats a 1s bundle")
check(Shopping.Source(3000, 5).best == "vendor", "five dust: the 1s bundle beats 1s 50c on the AH")
MF.Crafting.db.global.vendor[3000] = nil

-- Bought the thread (by hand): it ticks off.
H.bags = { [0] = { { itemID = 2589, stackCount = 4 }, { itemID = 2320, stackCount = 2 } } }
Broker:OpenFree()
Broker:ShowTab("List")
H.fire("BAG_UPDATE_DELAYED")
left, right = listRow(2320)
check(left == "Coarse Thread" and right == "got 2", "thread ticked off (got " .. tostring(left) .. ")")
frame:Hide()

-- At the AH: the list opens when something short is listed there.
H.openAuctionHouse()
check(frame.shown and Broker.dockedTo == "ah" and Broker.tab == "List", "list opens at the AH")
check(not Broker.minimized and frame.pages.List.shown, "in full at the AH")
check(H.plain(frame.speech.text):find("^Shopping list's open, boss."), "Razzle mentions it")
for i, row in ipairs(frame.listItemRows) do
    if row.itemID == 2589 then frame.listItemRows[i]:Click() end
end
check(H.searchedFor == "Linen Cloth" or H.selected, "clicking linen looks it up on the AH")
H.closeAuctionHouse()
check(not frame.shown, "closes with the AH")

-- The pop-up can be turned off.
H.slash("shoppopup")
Broker:ShowTab("Bargains")
H.openAuctionHouse()
check(frame.shown, "Razzle still docks at the AH")
check(Broker.tab == "Bargains", "no List switch with the pop-up off")
H.closeAuctionHouse()
H.slash("shoppopup")

-- Click a recipe on the list: one craft off. Clear empties it.
Broker:OpenFree()
Broker:ShowTab("List")
frame.listRecipeRows[1]:Click()
check(Shopping:Crafts(100) == 1, "one vest off")
H.clearChat()
H.slash("shop")
check(H.chatHas("Shopping for 1 x Brown Linen Vest, 1 x Copper Chain Belt"), "/mf shop prints the list")
check(H.chatHas("1 x Strange Dust: AH ~30c"), "with where to get things")
frame.listClear:Click()
check(next(Shopping.db.char.list) == nil, "clear empties the list")
check(H.plain(frame.listRecipeLines[1].text) == "Nothing yet. Add crafts on the Craft tab.", "empty list")
frame:Hide()

-- /mf startsmall off: the profession window dock opens in full.
H.slash("startsmall")
H.fire("TRADE_SKILL_SHOW")
H.advance(1)
check(frame.shown and Broker.dockedTo == "craft" and not Broker.minimized and frame.pages.Craft.shown,
    "startsmall off opens in full")
H.fire("TRADE_SKILL_CLOSE")
H.slash("startsmall")

H.finish("shopping")
