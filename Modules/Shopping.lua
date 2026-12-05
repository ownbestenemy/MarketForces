-- MarketForces Shopping module: Razzle's shopping list for crafting.
--
-- Pick recipes and how many crafts you want (Razzle's Craft tab, or
-- /mf shop add <recipe> [crafts]). Razzle adds up the reagents, takes off
-- what you already have (bags and bank) and says where to get each one
-- that's short:
--   vendor   a vendor you've visited sells it for no more than the AH
--   AH       it's on the auction house (market value, or an Outside price)
--   craft    you know a recipe that makes it
--   farm     it's a gathered material (ore, herbs, cloth, leather, meat,
--            elementals): get out there and farm it, baby. Offered next to
--            the AH price, and on its own when nobody sells it.
-- The list is saved per character and ticks items off as your bags fill.
-- Razzle shows it beside vendors that sell something on it and at the
-- auction house (see BrokerShop.lua). It is only a list: every purchase is
-- your own click in Blizzard's windows.
--
-- Saved: char.list[recipeID] = crafts wanted.
local _, MF = ...

local Util = MF.Util

local Shopping = MF:NewModule("Shopping", {
    global = {
        popup = true, -- show the list at vendors that sell something on it, and at the AH
    },
    char = {
        list = {},
    },
})
MF.Shopping = Shopping

-- Trade goods subclasses you gather or farm (Enum.ItemClass.Tradegoods):
-- cloth, leather, metal & stone, meat, herb, elemental.
local TRADEGOODS = 7
local FARMABLE = { [5] = true, [6] = true, [7] = true, [8] = true, [9] = true, [10] = true }

-- Units you have: bags plus bank (and reagent/warband bank where the
-- client has them).
function Shopping.HaveCount(itemID)
    local count = (C_Item and C_Item.GetItemCount) or GetItemCount
    if not count then return 0 end
    local ok, n = pcall(count, itemID, true, false, true, true)
    if not ok then ok, n = pcall(count, itemID, true) end
    return ok and tonumber(n) or 0
end

-- True for gathered materials (ore, herbs, cloth, leather, meat, elementals).
function Shopping.IsFarmable(itemID)
    local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not instant then return false end
    local ok, _, _, _, _, _, classID, subclassID = pcall(instant, itemID)
    return ok and classID == TRADEGOODS and FARMABLE[subclassID] == true
end

-- What a vendor charges for `units` of an item, in whole bundles (a vendor
-- selling 5 for 1s still takes 1s for one), or nil when no vendor is known.
function Shopping.VendorCost(itemID, units)
    local crafting = MF.Crafting
    local hit = crafting and crafting.db.global.vendor[itemID]
    if not hit then return nil end
    local bundle = math.max(1, hit[2] or 1)
    return math.ceil(units / bundle) * hit[1]
end

-- List edits -------------------------------------------------------------------

function Shopping:Add(recipeID, crafts)
    crafts = math.floor(tonumber(crafts) or 1)
    if crafts < 1 then return end
    local list = self.db.char.list
    list[recipeID] = (list[recipeID] or 0) + crafts
    self:SendMessage("MF_SHOPPING_UPDATED")
end

function Shopping:Remove(recipeID, crafts)
    local list = self.db.char.list
    if not list[recipeID] then return end
    list[recipeID] = crafts and (list[recipeID] - crafts) or 0
    if list[recipeID] <= 0 then list[recipeID] = nil end
    self:SendMessage("MF_SHOPPING_UPDATED")
end

function Shopping:Clear()
    for k in pairs(self.db.char.list) do self.db.char.list[k] = nil end
    self:SendMessage("MF_SHOPPING_UPDATED")
end

function Shopping:Crafts(recipeID)
    return self.db.char.list[recipeID] or 0
end

-- The list worked out ----------------------------------------------------------

-- Where to get `short` units of an item (default 1): a table
--   best   = "vendor", "AH", "craft" or "farm"
--   each   = price per unit for vendor/AH (vendor may be a fraction)
--   vendorName = the vendor you saw it at, if known
--   farm   = true when it's a gathered material (offered beside the AH)
--   ahLabel = "AH" or the outside price's label
function Shopping.Source(itemID, short)
    short = short or 1
    local crafting = MF.Crafting
    local vendor, ah, ahLabel
    if crafting then
        vendor = crafting:VendorBuyPrice(itemID)
        ah, ahLabel = crafting.AuctionPrice(itemID)
    end
    local src = { farm = Shopping.IsFarmable(itemID), ahLabel = ahLabel, ah = ah, vendor = vendor }
    if vendor then
        local hit = crafting.db.global.vendor[itemID]
        src.vendorName = hit and hit[4]
    end
    -- Compare what this many actually cost: a vendor sells whole bundles.
    local vendorCost = vendor and Shopping.VendorCost(itemID, short)
    if vendorCost and (not ah or vendorCost <= ah * short) then
        src.best, src.each = "vendor", vendor
    elseif ah then
        src.best, src.each = "AH", ah
    elseif crafting and crafting:RecipeFor(itemID) then
        src.best = "craft"
    else
        src.best, src.farm = "farm", true
    end
    return src
end

-- Everything the list needs:
--   recipes = { { recipeID, crafts, name }, ... } by name
--   items   = { { itemID, need, have, short, src, cost }, ... }: short
--             items first (by name), then the ones you have enough of
--   total   = copper to buy what's short from vendors and the AH (rounded
--             up), unpriced = short items with no vendor or AH price
--   shortCount = items still short
function Shopping:Needs()
    local crafting = MF.Crafting
    local recipes, items, needs, order = {}, {}, {}, {}
    local saved = crafting and crafting.db.char.recipes or {}
    for recipeID, crafts in pairs(self.db.char.list) do
        local recipe = saved[recipeID]
        if recipe then
            recipes[#recipes + 1] = { recipeID, crafts, recipe.n or ("recipe #" .. recipeID) }
            for i = 1, #recipe.r - 1, 2 do
                local itemID = recipe.r[i]
                if not needs[itemID] then order[#order + 1] = itemID end
                needs[itemID] = (needs[itemID] or 0) + recipe.r[i + 1] * crafts
            end
        end
    end
    table.sort(recipes, function(a, b)
        if a[3] ~= b[3] then return a[3] < b[3] end
        return a[1] < b[1]
    end)
    local total, unpriced, shortCount = 0, 0, 0
    for _, itemID in ipairs(order) do
        local need = needs[itemID]
        local have = Shopping.HaveCount(itemID)
        local short = math.max(0, need - have)
        local item = { itemID = itemID, need = need, have = have, short = short }
        if short > 0 then
            shortCount = shortCount + 1
            item.src = Shopping.Source(itemID, short)
            if item.src.best == "vendor" then
                item.cost = Shopping.VendorCost(itemID, short)
                total = total + item.cost
            elseif item.src.each then
                item.cost = item.src.each * short
                total = total + item.cost
            else
                unpriced = unpriced + 1
            end
        end
        items[#items + 1] = item
    end
    local name = MF.Broker and MF.Broker.ItemName or function(id) return "item #" .. id end
    table.sort(items, function(a, b)
        if (a.short > 0) ~= (b.short > 0) then return a.short > 0 end
        local na, nb = name(a.itemID), name(b.itemID)
        if na ~= nb then return na < nb end
        return a.itemID < b.itemID
    end)
    return {
        recipes = recipes,
        items = items,
        total = math.ceil(total - 1e-9),
        unpriced = unpriced,
        shortCount = shortCount,
    }
end

-- True when something on the list is still short and can be bought where
-- you are: where = "AH", or a set of itemIDs the open vendor sells.
function Shopping:ShortHere(where)
    local needs = self:Needs()
    for _, item in ipairs(needs.items) do
        if item.short > 0 then
            if where == "AH" and item.src.ah then return true end
            if type(where) == "table" and where[item.itemID] then return true end
        end
    end
    return false
end

-- "AH 4s 20c, or farm it" style text for a short item. sellsHere: the open
-- vendor has it.
function Shopping.WhereText(item, sellsHere)
    local src = item.src
    if not src then return "" end
    local text
    if sellsHere and src.vendor then
        text = "here, " .. Util.FormatMoney(Shopping.VendorCost(item.itemID, item.short))
    elseif src.best == "vendor" then
        text = "vendor " .. Util.FormatMoney(item.cost)
            .. (src.vendorName and (" (" .. src.vendorName .. ")") or "")
    elseif src.best == "AH" then
        local label = src.ahLabel == "AH" and "AH" or src.ahLabel
        text = label .. " ~" .. Util.FormatMoney(math.ceil(item.cost - 1e-9))
    elseif src.best == "craft" then
        text = "make it"
    else
        return "farm it, baby!"
    end
    if src.farm then text = text .. ", or farm it" end
    return text
end

-- Chat ------------------------------------------------------------------------------

function Shopping:PrintList()
    local needs = self:Needs()
    if #needs.recipes == 0 then
        MF:Print("Your shopping list is empty. Add recipes on Razzle's Craft tab or with /mf shop add <recipe>.")
        return
    end
    local names = {}
    for _, r in ipairs(needs.recipes) do names[#names + 1] = r[2] .. " x " .. r[3] end
    MF:Print("Shopping for " .. table.concat(names, ", ") .. ":")
    local name = MF.Broker and MF.Broker.ItemName or tostring
    for _, item in ipairs(needs.items) do
        if item.short > 0 then
            MF:Print("  " .. item.short .. " x " .. name(item.itemID) .. ": " .. Shopping.WhereText(item))
        else
            MF:Print("  " .. name(item.itemID) .. ": got " .. item.need)
        end
    end
    if needs.shortCount > 0 then
        MF:Print("  About " .. Util.FormatMoney(needs.total) .. " to buy what's short.")
    else
        MF:Print("  You've got everything, boss. Go make something.")
    end
end

function Shopping:Slash(rest)
    local cmd, args = Util.SplitFirstWord(rest or "")
    cmd = (cmd or ""):lower()
    if cmd == "" or cmd == "list" then return self:PrintList() end
    if cmd == "clear" then
        self:Clear()
        MF:Print("Shopping list cleared.")
        return
    end
    if cmd == "add" or cmd == "remove" then
        local text, n = (args or ""):match("^(.-)%s+(%d+)%s*$")
        text = text or args or ""
        local crafting = MF.Crafting
        local wanted = text:lower():match("^%s*(.-)%s*$")
        if wanted ~= "" and crafting then
            local itemID = MF.Prices and MF.Prices.ParseItemID(text)
            for recipeID, recipe in pairs(crafting.db.char.recipes) do
                if (itemID and recipe.o == itemID) or (recipe.n or ""):lower() == wanted then
                    if cmd == "add" then self:Add(recipeID, n or 1) else self:Remove(recipeID, n and tonumber(n)) end
                    MF:Print((cmd == "add" and "Added " or "Took off ") .. (n or (cmd == "add" and 1 or "all"))
                        .. " x " .. recipe.n .. ".")
                    return
                end
            end
        end
        MF:Print("No known recipe called " .. text .. ". Open its profession window first.")
        return
    end
    MF:Print("Usage: /mf shop [add|remove <recipe> [crafts] | clear]")
end

-- Lifecycle ---------------------------------------------------------------------------

function Shopping:OnInitialize()
    MF:RegisterSlashCommand("shop", "Razzle's shopping list: /mf shop [add|remove <recipe> [crafts] | clear]",
        function(rest)
            if not Shopping:IsEnabled() then
                MF:Print("The shopping list is off. Turn it on with /mf enable shopping.")
                return
            end
            Shopping:Slash(rest)
        end)
    MF:RegisterSlashCommand("shoppopup", "Toggle Razzle showing your shopping list at vendors and the AH", function()
        Shopping.db.global.popup = not Shopping.db.global.popup
        MF:Print("Shopping list pop-up", Shopping.db.global.popup and "on" or "off")
    end)
end
