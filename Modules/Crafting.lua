-- MarketForces Crafting module.
--
-- What your crafts cost and what they'd bring. For every recipe this
-- character knows, Razzle adds up the reagents at the cheaper of two
-- prices, the auction house's market value (Prices; an Outside price when
-- Razzle has none) or a vendor's price, and compares the total with what
-- the crafted item sells for: its market value after the 5% AH cut, or its
-- vendor sell price, whichever pays more. Bind on pickup items can't be
-- auctioned, so they're only worth their vendor price.
--
-- Where the numbers come from (all read only, nothing is crafted, bought or
-- sold for you):
--   Recipes   read from Blizzard's profession window when you open it
--             (C_TradeSkillUI: GetAllRecipeIDs, GetRecipeInfo,
--             GetRecipeSchematic), learned recipes only, and saved per
--             character. Open each profession once to teach Razzle. Linked,
--             guild and NPC profession windows are ignored.
--   Vendor    read from a merchant's window when you open it (unlimited
--             stock, plain gold prices only), saved for the account. Visit
--             the reagent vendor once to teach Razzle thread, vials and so
--             on.
--
-- Saved:
--   char.recipes[recipeID] = { n = recipe name, p = profession, o = output
--       itemID, mn/mx = units made per craft (min/max), r = { itemID,
--       count, itemID, count, ... } reagents per craft }
--   global.vendor[itemID] = { price, units it buys, time seen, vendor's name }
local _, MF = ...

local Util = MF.Util

local Crafting = MF:NewModule("Crafting", {
    global = {
        tooltip = true, -- the "Crafting cost" line on tooltips of items you can make
        vendor = {},
    },
    char = {
        recipes = {},
    },
})
MF.Crafting = Crafting

Crafting.AH_CUT = 0.05
local BIND_ON_PICKUP = 1 -- GetItemInfo's bindType for bind on pickup

local function getItemInfo(itemID)
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not getInfo then return nil end
    return getInfo(itemID)
end

local function itemCount(itemID)
    local count = (C_Item and C_Item.GetItemCount) or GetItemCount
    if not count then return nil end
    local ok, n = pcall(count, itemID)
    return ok and tonumber(n) or nil
end

-- Reading the profession window --------------------------------------------------

-- True when the open profession window shows this character's own recipes.
function Crafting.IsOwnTradeSkill()
    local T = C_TradeSkillUI
    if not (T and T.GetAllRecipeIDs and T.GetRecipeInfo and T.GetRecipeSchematic) then return false end
    for _, name in ipairs({ "IsTradeSkillLinked", "IsTradeSkillGuild", "IsNPCCrafting" }) do
        if T[name] then
            local ok, yes = pcall(T[name])
            if ok and yes then return false end
        end
    end
    if T.IsTradeSkillReady then
        local ok, ready = pcall(T.IsTradeSkillReady)
        if ok and ready == false then return false end
    end
    return true
end

-- The open profession's name, or nil.
function Crafting.ProfessionName()
    local T = C_TradeSkillUI
    for _, name in ipairs({ "GetChildProfessionInfo", "GetBaseProfessionInfo" }) do
        if T and T[name] then
            local ok, info = pcall(T[name])
            if ok and type(info) == "table" then
                local prof = info.parentProfessionName or info.professionName
                if type(prof) == "string" and prof ~= "" then return prof end
            end
        end
    end
    return nil
end

-- One recipe as saved, plus what the window said about it:
--   recipe, "ok"      a learned recipe that makes an item
--   nil, "skip"       confirmed not one of ours: unlearned, or it makes no
--                     item (enchants)
--   nil, "unavailable" the client hasn't loaded its info or reagents yet
function Crafting.ReadRecipe(recipeID, profession)
    local T = C_TradeSkillUI
    local okInfo, info = pcall(T.GetRecipeInfo, recipeID)
    if not (okInfo and type(info) == "table") then return nil, "unavailable" end
    if info.learned == false then return nil, "skip" end
    if not info.learned then return nil, "unavailable" end
    local ok, schematic = pcall(T.GetRecipeSchematic, recipeID, false)
    if not (ok and type(schematic) == "table" and schematic.reagentSlotSchematics) then
        return nil, "unavailable"
    end
    local output = schematic.outputItemID
    if (not output or output == 0) and T.GetRecipeOutputItemData then
        local okOut, data = pcall(T.GetRecipeOutputItemData, recipeID)
        if okOut and type(data) == "table" then
            output = data.itemID or (data.hyperlink and tonumber(data.hyperlink:match("item:(%d+)")))
        end
    end
    if not output or output == 0 then return nil, "skip" end
    local basic = Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic
    local reagents = {}
    for _, slot in ipairs(schematic.reagentSlotSchematics) do
        local required = slot.required
        if required == nil then required = basic ~= nil and slot.reagentType == basic end
        local first = slot.reagents and slot.reagents[1]
        if required then
            -- A required slot that hasn't loaded would understate the cost:
            -- wait for the whole recipe rather than save part of it.
            local count = tonumber(slot.quantityRequired)
            if not (first and first.itemID and count and count > 0) then return nil, "unavailable" end
            reagents[#reagents + 1] = first.itemID
            reagents[#reagents + 1] = count
        end
    end
    if #reagents == 0 then return nil, "unavailable" end
    local made = tonumber(schematic.quantityMin) or 1
    return {
        n = info.name or schematic.name,
        p = profession,
        o = output,
        mn = made,
        mx = math.max(made, tonumber(schematic.quantityMax) or made),
        r = reagents,
    }, "ok"
end

-- Reads every learned recipe in the open profession window. A saved
-- recipe of this profession is dropped only when the window confirms it's
-- gone (no longer listed, unlearned, or makes no item); one whose data
-- simply hasn't loaded yet is kept. Returns how many recipes were saved.
function Crafting:LearnRecipes()
    if not self.IsOwnTradeSkill() then return 0 end
    local ok, ids = pcall(C_TradeSkillUI.GetAllRecipeIDs)
    if not (ok and type(ids) == "table") or #ids == 0 then return 0 end
    local profession = self.ProfessionName() or "Unknown"
    local found, status, confirmed = {}, {}, 0
    for _, recipeID in ipairs(ids) do
        found[recipeID], status[recipeID] = self.ReadRecipe(recipeID, profession)
        if status[recipeID] ~= "unavailable" then confirmed = confirmed + 1 end
    end
    if confirmed == 0 then return 0 end -- nothing loaded yet: keep what we had
    local recipes, count = self.db.char.recipes, 0
    for recipeID, recipe in pairs(recipes) do
        if recipe.p == profession and (status[recipeID] == nil or status[recipeID] == "skip") then
            recipes[recipeID] = nil
        end
    end
    for recipeID, recipe in pairs(found) do
        recipes[recipeID] = recipe
        count = count + 1
    end
    self.byOutput = nil
    self:SendMessage("MF_RECIPES_UPDATED", profession, count)
    return count
end

-- The window sends these in bursts: read once, a moment after the last.
function Crafting:ScheduleLearn()
    self.learnToken = (self.learnToken or 0) + 1
    local token = self.learnToken
    C_Timer.After(0.5, function()
        if token == Crafting.learnToken and Crafting:IsEnabled() then Crafting:LearnRecipes() end
    end)
end

Crafting.TRADE_SKILL_SHOW = Crafting.ScheduleLearn
Crafting.TRADE_SKILL_LIST_UPDATE = Crafting.ScheduleLearn
Crafting.TRADE_SKILL_DATA_SOURCE_CHANGED = Crafting.ScheduleLearn

-- Reading a merchant ---------------------------------------------------------------

-- One merchant slot: itemID, price, units, or nil when it isn't a plain
-- gold purchase in unlimited stock.
function Crafting.ReadMerchantItem(index)
    local itemID = GetMerchantItemID and GetMerchantItemID(index)
    if not itemID and GetMerchantItemLink then
        local link = GetMerchantItemLink(index)
        itemID = link and tonumber(link:match("item:(%d+)"))
    end
    if not itemID then return nil end
    local price, units, available, extended
    if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
        local ok, info = pcall(C_MerchantFrame.GetItemInfo, index)
        if ok and type(info) == "table" then
            price, units, available, extended = info.price, info.stackCount, info.numAvailable, info.hasExtendedCost
        end
    end
    if price == nil and GetMerchantItemInfo then
        local _, _, p, q, n, _, _, e = GetMerchantItemInfo(index)
        price, units, available, extended = p, q, n, e
    end
    price, units = tonumber(price), tonumber(units) or 1
    if not price or price <= 0 or units < 1 or extended then return nil end
    if available and available ~= -1 then return nil end -- limited stock
    return itemID, price, units
end

-- Saves the open merchant's prices. Returns how many were saved.
function Crafting:LearnMerchant()
    local count = 0
    local slots = GetMerchantNumItems and GetMerchantNumItems() or 0
    local vendor = self.db.global.vendor
    local npc = UnitName and UnitName("npc")
    for i = 1, slots do
        local itemID, price, units = self.ReadMerchantItem(i)
        if itemID then
            vendor[itemID] = { price, units, time(), npc }
            count = count + 1
        end
    end
    if count > 0 then self:SendMessage("MF_VENDOR_PRICES_UPDATED", count) end
    return count
end

-- The open merchant's items as a set { [itemID] = true }.
function Crafting.MerchantItems()
    local set = {}
    local slots = GetMerchantNumItems and GetMerchantNumItems() or 0
    for i = 1, slots do
        local itemID = Crafting.ReadMerchantItem(i)
        if itemID then set[itemID] = true end
    end
    return set
end

function Crafting:MERCHANT_SHOW() self:LearnMerchant() end
function Crafting:MERCHANT_UPDATE() self:LearnMerchant() end

-- Prices -------------------------------------------------------------------------------

-- What a vendor charges for one unit (may be a fraction of a copper when
-- the vendor sells a bundle), or nil.
function Crafting:VendorBuyPrice(itemID)
    local hit = self.db.global.vendor[itemID]
    if not hit then return nil end
    return hit[1] / math.max(1, hit[2] or 1)
end

-- Auction value of one unit: price, label ("market" or the outside
-- source), or nil.
local function auctionPrice(itemID)
    local prices = MF.Prices
    local p = prices and prices:IsEnabled() and prices:GetPrice(itemID)
    if p and p.market then return p.market, "AH" end
    local outside = MF.Outside
    if outside and outside:IsEnabled() then
        local price, label = outside:GetPrice(itemID)
        if price then return price, label end
    end
    return nil
end
Crafting.AuctionPrice = auctionPrice

-- One unit of a reagent at its cheapest: price, source ("AH", "vendor" or
-- an outside label), or nil when Razzle knows no price.
function Crafting:ReagentPrice(itemID)
    local ah, label = auctionPrice(itemID)
    local vendor = self:VendorBuyPrice(itemID)
    if vendor and (not ah or vendor <= ah) then return vendor, "vendor" end
    if ah then return ah, label end
    return nil
end

-- What one crafted unit brings: each, how ("AH" after the cut, "vendor"
-- or an outside label), bound, loading. Until the client has the item's
-- info (vendor price, binding) the value is unknown: each is nil and
-- loading is true, and the item is asked for (GET_ITEM_INFO_RECEIVED
-- follows). nil each with loading false means there's no price at all.
function Crafting.OutputPrice(itemID)
    local info = { getItemInfo(itemID) }
    if not info[1] then
        if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
        return nil, nil, false, true
    end
    local vendor = tonumber(info[11]) or 0
    local bound = info[14] == BIND_ON_PICKUP
    local ah, label
    if not bound then ah, label = auctionPrice(itemID) end
    local net = ah and math.floor(ah * (1 - Crafting.AH_CUT))
    if net and net >= vendor then return net, label, bound, false end
    if vendor > 0 then return vendor, "vendor", bound, false end
    return nil, nil, bound, false
end

-- Recipes ---------------------------------------------------------------------------------

-- The numbers for one saved recipe:
--   parts = { { itemID, count, each, source, total }, ... }
--   cost  = reagents per craft at the cheaper of AH and vendor (nil when a
--           reagent has no price; partial holds what is known), missing =
--           reagents without a price
--   ahCost = the same reagents all bought on the AH (nil when one has no
--           AH price; ahOnlyMissing lists those), vendorItems = reagents a
--           vendor sells cheaper, vendorSaves = ahCost - cost when positive
--   made  = average units made, value = what they bring, how = where that
--           price is from, bound = bind on pickup, loading = the result's
--           item info isn't in yet (value unknown until it is)
--   profit = value - cost (nil unless both are known)
--   canMake = crafts your bags hold reagents for (nil if unknown)
function Crafting:Evaluate(recipeID, recipe)
    recipe = recipe or self.db.char.recipes[recipeID]
    if not recipe then return nil end
    local parts, partial, missing, canMake = {}, 0, 0, nil
    local ahTotal, ahOnlyMissing, vendorItems = 0, {}, {}
    for i = 1, #recipe.r - 1, 2 do
        local itemID, count = recipe.r[i], recipe.r[i + 1]
        local each, source = self:ReagentPrice(itemID)
        local total = each and each * count
        local ah = auctionPrice(itemID)
        local vendor = self:VendorBuyPrice(itemID)
        parts[#parts + 1] = { itemID, count, each, source, total, ah, vendor }
        if total then partial = partial + total else missing = missing + 1 end
        if ah then ahTotal = ahTotal + ah * count else ahOnlyMissing[#ahOnlyMissing + 1] = itemID end
        if source == "vendor" then vendorItems[#vendorItems + 1] = itemID end
        local have = itemCount(itemID)
        if have then
            local crafts = math.floor(have / count)
            canMake = canMake and math.min(canMake, crafts) or crafts
        end
    end
    -- A vendor bundle can cost a fraction of a copper per unit; you still
    -- pay whole coppers, so the total rounds up.
    partial = math.ceil(partial - 1e-9)
    local cost = missing == 0 and partial or nil
    -- The same reagents bought only on the AH, for comparison: nil when a
    -- reagent has no AH price (vendor only, or never scanned).
    local ahCost = #ahOnlyMissing == 0 and ahTotal or nil
    local made = (recipe.mn + recipe.mx) / 2
    local each, how, bound, loading = Crafting.OutputPrice(recipe.o)
    local value = each and math.floor(each * made)
    return {
        recipeID = recipeID,
        recipe = recipe,
        parts = parts,
        cost = cost,
        partial = partial,
        missing = missing,
        ahCost = ahCost,
        ahOnlyMissing = ahOnlyMissing,
        vendorItems = vendorItems,
        vendorSaves = (cost and ahCost and ahCost > cost) and (ahCost - cost) or nil,
        made = made,
        each = each,
        value = value,
        how = how,
        bound = bound,
        loading = loading,
        profit = (cost and value) and (value - cost) or nil,
        canMake = canMake,
    }
end

-- Every saved recipe's numbers, best profit first, then those missing a
-- price (by name). profession: only that profession's (nil = all).
function Crafting:Evaluations(profession)
    local list = {}
    for recipeID, recipe in pairs(self.db.char.recipes) do
        if not profession or recipe.p == profession then
            list[#list + 1] = self:Evaluate(recipeID, recipe)
        end
    end
    table.sort(list, function(a, b)
        if (a.profit ~= nil) ~= (b.profit ~= nil) then return a.profit ~= nil end
        if a.profit and a.profit ~= b.profit then return a.profit > b.profit end
        local na, nb = a.recipe.n or "", b.recipe.n or ""
        if na ~= nb then return na < nb end
        return a.recipeID < b.recipeID
    end)
    return list
end

-- Professions with saved recipes, sorted.
function Crafting:Professions()
    local seen, list = {}, {}
    for _, recipe in pairs(self.db.char.recipes) do
        if recipe.p and not seen[recipe.p] then
            seen[recipe.p] = true
            list[#list + 1] = recipe.p
        end
    end
    table.sort(list)
    return list
end

-- The recipe that makes an item, or nil.
function Crafting:RecipeFor(itemID)
    if not self.byOutput then
        self.byOutput = {}
        for recipeID, recipe in pairs(self.db.char.recipes) do
            local have = self.byOutput[recipe.o]
            if not have or recipeID < have then self.byOutput[recipe.o] = recipeID end
        end
    end
    return self.byOutput[itemID]
end

-- "+12s 40c" in green or "-3s" in red.
function Crafting.ProfitText(profit)
    if profit >= 0 then return "|cff33ff33+" .. Util.FormatMoney(profit) .. "|r" end
    return "|cffff4444" .. Util.FormatMoney(profit) .. "|r"
end

-- Tooltip line for an item you can craft, or nil.
function Crafting:TooltipLine(itemID)
    if not self.db.global.tooltip then return nil end
    local recipeID = self:RecipeFor(itemID)
    local e = recipeID and self:Evaluate(recipeID)
    if not e then return nil end
    if not e.cost then
        return "no price for " .. e.missing .. (e.missing == 1 and " reagent" or " reagents")
    end
    local text = Util.FormatMoney(e.cost)
    if e.made ~= 1 then text = text .. " for " .. e.made end
    if e.profit then
        text = text .. " (" .. (e.profit >= 0 and "profit " or "loss ") .. Crafting.ProfitText(e.profit) .. ")"
    end
    return text
end

-- Chat ------------------------------------------------------------------------------------

local function nameOf(itemID)
    return getItemInfo(itemID) or ("item #" .. itemID)
end

function Crafting:PrintRecipe(e)
    local r = e.recipe
    MF:Print(r.n .. (e.made ~= 1 and (" (makes " .. e.made .. ")") or "") .. ":")
    for _, part in ipairs(e.parts) do
        local each = part[3] and (Util.FormatMoney(math.ceil(part[5] - 1e-9)) .. " (" .. part[4] .. ")") or "no price"
        MF:Print("  " .. part[2] .. " x " .. nameOf(part[1]) .. ": " .. each)
    end
    if #e.vendorItems > 0 then
        MF:Print("  All from the AH: " .. (e.ahCost and Util.FormatMoney(e.ahCost) or "can't, some are vendor only")
            .. (e.vendorSaves and (", vendor saves " .. Util.FormatMoney(e.vendorSaves)) or ""))
    end
    MF:Print("  Cost " .. (e.cost and Util.FormatMoney(e.cost) or "unknown") .. ", sells for "
        .. (e.value and (Util.FormatMoney(e.value) .. " (" .. e.how .. ")") or "unknown")
        .. (e.profit and (", " .. Crafting.ProfitText(e.profit)) or ""))
end

function Crafting:Slash(rest)
    rest = rest and rest:match("^%s*(.-)%s*$") or ""
    if not next(self.db.char.recipes) then
        MF:Print("Razzle doesn't know your recipes yet. Open each profession window once.")
        return
    end
    if rest == "" then
        local list = self:Evaluations()
        MF:Print("Your best crafts (cost, then profit):")
        for i = 1, math.min(10, #list) do
            local e = list[i]
            MF:Print(string.format("  %s: %s, %s", e.recipe.n,
                e.cost and Util.FormatMoney(e.cost) or "no price",
                e.profit and Crafting.ProfitText(e.profit) or "no sale price"))
        end
        return
    end
    local wanted = rest:lower()
    local itemID = MF.Prices and MF.Prices.ParseItemID(rest)
    for _, e in ipairs(self:Evaluations()) do
        if (itemID and e.recipe.o == itemID) or (e.recipe.n or ""):lower():find(wanted, 1, true) then
            self:PrintRecipe(e)
            return
        end
    end
    MF:Print("No known recipe matches " .. rest .. ".")
end

-- Lifecycle -------------------------------------------------------------------------------

function Crafting:OnInitialize()
    MF:RegisterSlashCommand("craft", "Razzle's crafting costs and profit (add a name for one recipe)", function(rest)
        if not Crafting:IsEnabled() then
            MF:Print("Crafting is off. Turn it on with /mf enable crafting.")
            return
        end
        Crafting:Slash(rest)
    end)
    MF:RegisterSlashCommand("crafttip", "Turn the crafting cost line on tooltips on or off", function()
        Crafting.db.global.tooltip = not Crafting.db.global.tooltip
        MF:Print("Crafting cost on tooltips", Crafting.db.global.tooltip and "on" or "off")
    end)
end

function Crafting:OnEnable()
    -- Older clients may not know some of these; registering an unknown event
    -- is an error, so each is tried on its own.
    for _, event in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED",
        "MERCHANT_SHOW", "MERCHANT_UPDATE" }) do
        pcall(self.RegisterEvent, self, event)
    end
end
