-- MarketForces Broker: Razzle's List tab, and Razzle docking beside the
-- profession and vendor windows.
--
--   Profession window  Razzle docks beside it on the Craft tab, showing
--                      that profession, and follows the recipe you pick
--                      there (when the client lets us see it). The Craft
--                      tab's -1 / +1 / +5 buttons put crafts on the list.
--   List tab           the recipes on your list (click one to take a craft
--                      off) and every reagent: what's still short and
--                      where to get it (vendor, AH, make it, or farm it,
--                      baby), ticked off once your bags and bank have
--                      enough. At the AH, clicking a short item opens it in
--                      the buy view (see Broker:ShowDeal); buying is yours.
--   Vendor window      when the vendor sells something still short on your
--                      list, Razzle docks beside it on the List tab and
--                      marks what's sold here.
--   Auction house      when something short is on the AH, Razzle opens on
--                      the List tab.
-- Beside a vendor or the profession window Razzle opens as a small bar
-- first (one line: what this vendor sells from your list, or your best
-- earner); click it to open the full window. /mf startsmall turns that off.
-- /mf shoppopup turns the vendor and AH pop-ups off; /mf craftdock the
-- profession window dock.
--
-- Razzle never buys, crafts or clicks anything for you.
local _, MF = ...

local Util = MF.Util
local Broker = MF.Broker

Broker.LIST_RECIPE_ROWS = 4
Broker.LIST_ITEM_ROWS = 10

local GREY, GREEN = "|cff808080", "|cff33ff33"
local CHECK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:12:12|t"

local function shopping()
    local s = MF.Shopping
    return s and s:IsEnabled() and s or nil
end

-- Text -----------------------------------------------------------------------------

-- One reagent row: left text, right text.
function Broker.ListItemLine(item, sellsHere)
    local name = Broker.ItemLabel(item.itemID) or Broker.ItemName(item.itemID)
    if item.short <= 0 then
        return CHECK .. " " .. name, GREEN .. "got " .. item.need .. "|r"
    end
    local left = item.short .. " x " .. name
    if item.have > 0 then left = left .. GREY .. " (have " .. item.have .. ")|r" end
    local right = MF.Shopping.WhereText(item, sellsHere)
    if sellsHere and item.src and item.src.vendor then right = GREEN .. right .. "|r" end
    return left, right
end

-- What Razzle says about the list.
function Broker.ListSays(needs, where)
    if #needs.recipes == 0 then
        return "Nothing on your shopping list, boss. Pick a recipe on the Craft tab and add some crafts."
    end
    if needs.shortCount == 0 then
        return "You've got everything on the list, boss. Go make something!"
    end
    local farm
    for _, item in ipairs(needs.items) do
        if item.short > 0 and item.src and item.src.best == "farm" then farm = item break end
    end
    local line = string.format("You're short %d %s. About %s buys what can be bought.", needs.shortCount,
        needs.shortCount == 1 and "thing" or "things", Util.FormatMoney(needs.total))
    if where == "vendor" then
        line = "This one sells some of what's on your list, boss. " .. line
    elseif where == "AH" then
        line = "Shopping list's open, boss. " .. line
    end
    if farm then
        line = line .. " No one's selling " .. Broker.ItemName(farm.itemID) .. ", so get out there and farm, baby!"
    end
    return line
end

-- The small bar's line beside a vendor or the profession window, or nil.
function Broker:MiniSays()
    local s = shopping()
    local needs = s and s:Needs()
    if self.dockedTo == "merchant" and needs then
        local here, count = self:MerchantSet(), 0
        for _, item in ipairs(needs.items) do
            if item.short > 0 and here and here[item.itemID] then count = count + 1 end
        end
        if count > 0 then
            return string.format("This vendor sells %d %s on your list, boss. Click me.", count,
                count == 1 and "thing" or "things")
        end
        return "Nothing on your list here, boss. Click me if you need me."
    end
    if self.dockedTo ~= "craft" then return nil end
    if needs and needs.shortCount > 0 then
        return string.format("You're short %d %s for your list. Click me for where to get them.",
            needs.shortCount, needs.shortCount == 1 and "thing" or "things")
    end
    local crafting = MF.Crafting
    local list = crafting and crafting:IsEnabled() and crafting:Evaluations(self.craftProfession) or {}
    -- Outputs whose item data is still loading have no profit yet: when one
    -- arrives, GET_ITEM_INFO_RECEIVED says this line again.
    self.miniWaitingFor = {}
    for _, e in ipairs(list) do
        if e.loading and e.recipe.o then self.miniWaitingFor[e.recipe.o] = true end
    end
    local best = list[1]
    if best and best.profit and best.profit > 0 then
        return "Best earner: " .. (best.recipe.n or "?") .. ", " .. crafting.ProfitText(best.profit)
            .. " a craft. Click me for the numbers."
    end
    return "Click me for costs and profit, boss."
end

-- Frames -----------------------------------------------------------------------------

local function rightCell(row, width)
    local cell = Broker.NewText(row, "GameFontHighlightSmall", width)
    cell:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    cell:SetJustifyH("RIGHT")
    if cell.SetWordWrap then cell:SetWordWrap(false) end
    return cell
end

function Broker:BuildListPage(f, page)
    if not page then return end
    local W = self.WIDTH - 24
    local header = Broker.NewText(page, "GameFontNormal", 200)
    header:SetPoint("TOPLEFT", page, "TOPLEFT", 2, 0)
    header:SetText("Shopping list")
    f.listClear = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
    f.listClear:SetSize(70, 20)
    f.listClear:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, 2)
    f.listClear:SetText("Clear")
    f.listClear:SetScript("OnClick", function()
        local s = shopping()
        if s then s:Clear() end
    end)

    -- Recipes: click one to take a craft off.
    f.listRecipeLines, f.listRecipeRows = {}, {}
    local previous = header
    for i = 1, self.LIST_RECIPE_ROWS do
        local row, line = Broker.NewItemRow(page, "Click to take one craft off the list", W)
        row:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, i == 1 and -6 or -2)
        row:SetScript("OnClick", function(button)
            local s = shopping()
            if s and button.recipeID then s:Remove(button.recipeID, 1) end
        end)
        f.listRecipeLines[i], f.listRecipeRows[i] = line, row
        previous = row
    end

    local itemsHeader = Broker.NewText(page, "GameFontNormal", W)
    itemsHeader:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -8)
    itemsHeader:SetText("What you need")
    f.listItemLines, f.listItemRows, f.listItemWhere = {}, {}, {}
    previous = itemsHeader
    for i = 1, self.LIST_ITEM_ROWS do
        local row, line = Broker.NewItemRow(page, "At the auction house, click to look it up", W)
        row:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, i == 1 and -4 or -2)
        row:SetScript("OnClick", function(button)
            if button.itemID and Broker.ahOpen then
                f.speech:SetText(Broker:ShowDeal(button.itemID))
            end
        end)
        line:SetWidth(W - 132)
        f.listItemLines[i], f.listItemRows[i], f.listItemWhere[i] = line, row, rightCell(row, 130)
        previous = row
    end
    f.listTotal = Broker.NewText(page, "GameFontHighlightSmall", W)
    f.listTotal:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -6)
    local hint = Broker.NewText(page, "GameFontDisableSmall", W)
    hint:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 2, 0)
    hint:SetText("Razzle only keeps the list. Every purchase is your own click.")
end

-- The open vendor's items, while you're at one.
function Broker:MerchantSet()
    if not self.merchantOpen then return nil end
    local crafting = MF.Crafting
    return crafting and crafting.MerchantItems() or nil
end

function Broker:RefreshList()
    local f = self.frame
    if not (f and f.listItemLines) then return end
    local s = shopping()
    self.listWaitingFor = {}
    if not s then
        f.listRecipeLines[1]:SetText("The shopping list is off. Turn it on with /mf enable shopping.")
        for i = 2, #f.listRecipeLines do f.listRecipeLines[i]:SetText("") end
        for i, line in ipairs(f.listItemLines) do
            line:SetText("")
            f.listItemWhere[i]:SetText("")
            f.listItemRows[i].itemID = nil
        end
        f.listTotal:SetText("")
        return
    end
    local needs = s:Needs()
    local here = self:MerchantSet()
    for i, line in ipairs(f.listRecipeLines) do
        local r = needs.recipes[i]
        f.listRecipeRows[i].recipeID = r and r[1]
        f.listRecipeRows[i].itemID = nil
        if r and i == #f.listRecipeLines and #needs.recipes > i then
            line:SetText(GREY .. "...and " .. (#needs.recipes - i + 1) .. " more recipes|r")
            f.listRecipeRows[i].recipeID = nil
        elseif r then
            line:SetText(r[2] .. " x " .. r[3])
        else
            line:SetText(i == 1 and (GREY .. "Nothing yet. Add crafts on the Craft tab.|r") or "")
        end
    end
    local n = #f.listItemLines
    for i, line in ipairs(f.listItemLines) do
        local item = needs.items[i]
        local row = f.listItemRows[i]
        row.itemID = item and item.itemID
        if item and i == n and #needs.items > n then
            line:SetText(GREY .. "...and " .. (#needs.items - n + 1) .. " more (/mf shop lists them all)|r")
            f.listItemWhere[i]:SetText("")
            row.itemID = nil
        elseif item then
            if not Broker.ItemLabel(item.itemID) then self.listWaitingFor[item.itemID] = true end
            local left, right = Broker.ListItemLine(item, here and here[item.itemID])
            line:SetText(left)
            f.listItemWhere[i]:SetText(right)
        else
            line:SetText("")
            f.listItemWhere[i]:SetText("")
        end
    end
    if #needs.recipes == 0 then
        f.listTotal:SetText("")
    elseif needs.shortCount == 0 then
        f.listTotal:SetText(GREEN .. "All set. Go make something, boss.|r")
    else
        f.listTotal:SetText("About " .. Util.FormatMoney(needs.total) .. " to buy what's short"
            .. (needs.unpriced > 0 and (", plus " .. needs.unpriced .. " to make or farm") or "") .. ".")
    end
end

-- Craft tab: the selected recipe's count on the list, and its buttons.
function Broker:BuildCraftListButtons(f, detail)
    local function button(text, width, onClick)
        local b = CreateFrame("Button", nil, detail, "UIPanelButtonTemplate")
        b:SetSize(width, 20)
        b:SetText(text)
        b:SetScript("OnClick", onClick)
        return b
    end
    local function change(delta)
        local s = shopping()
        local recipeID = Broker.craftShown -- only the recipe the breakdown shows
        if not (s and recipeID) then return end
        if delta > 0 then s:Add(recipeID, delta) else s:Remove(recipeID, -delta) end
    end
    -- One row inside the column: label 116 + 3 buttons (116) on the left,
    -- "Shopping list" (100) against the column's right edge.
    f.craftListLabel = Broker.NewText(detail, "GameFontNormalSmall", 116)
    f.craftListLabel:SetPoint("BOTTOMLEFT", detail, "BOTTOMLEFT", 2, 46)
    if f.craftListLabel.SetWordWrap then f.craftListLabel:SetWordWrap(false) end
    f.craftListMinus = button("-1", 36, function() change(-1) end)
    f.craftListMinus:SetPoint("LEFT", f.craftListLabel, "RIGHT", 4, 0)
    f.craftListPlus = button("+1", 36, function() change(1) end)
    f.craftListPlus:SetPoint("LEFT", f.craftListMinus, "RIGHT", 2, 0)
    f.craftListPlus5 = button("+5", 36, function() change(5) end)
    f.craftListPlus5:SetPoint("LEFT", f.craftListPlus, "RIGHT", 2, 0)
    f.craftListShow = button("Shopping list", 100, function() Broker:ShowTab("List") end)
    f.craftListShow:SetPoint("BOTTOMRIGHT", detail, "BOTTOMRIGHT", 0, 44)
end

function Broker:RefreshCraftListButtons()
    local f = self.frame
    if not (f and f.craftListLabel) then return end
    local s = shopping()
    local recipeID = self.craftShown
    local on = s and recipeID and MF.Crafting and MF.Crafting.db.char.recipes[recipeID]
    f.craftListLabel:SetText(on and ("On your list: " .. s:Crafts(recipeID)) or (GREY .. "Pick a recipe to shop for|r"))
    for _, b in ipairs({ f.craftListMinus, f.craftListPlus, f.craftListPlus5 }) do
        if on then b:Enable() else b:Disable() end
    end
    if on and s:Crafts(recipeID) > 0 then f.craftListMinus:Enable() else f.craftListMinus:Disable() end
end

-- Docking beside the profession and vendor windows ------------------------------------

local function professionWindow()
    return _G.ProfessionsFrame or _G.TradeSkillFrame
end

-- Follow the recipe picked in Blizzard's profession window (hooked once;
-- retail-style ProfessionsFrame only, unverified on Forever).
function Broker:HookProfessionSelection()
    if self.schematicHooked or not hooksecurefunc then return end
    local window = _G.ProfessionsFrame
    local form = window and window.CraftingPage and window.CraftingPage.SchematicForm
    if not (form and form.Init) then return end
    self.schematicHooked = true
    hooksecurefunc(form, "Init", function(_, recipeInfo)
        local recipeID = type(recipeInfo) == "table" and recipeInfo.recipeID
        if not (recipeID and Broker:IsEnabled() and Broker.dockedTo == "craft") then return end
        if Broker.frame and Broker.frame:IsShown() and Broker.tab == "Craft" then Broker:PickCraft(recipeID, true) end
    end)
end

function Broker:TRADE_SKILL_SHOW()
    self.craftOpen = true
    if not self.db.global.dockAtCraft then return end
    -- Never pull Razzle away from the AH or a vendor you're using.
    if self.frame and self.frame:IsShown() and self.docked and self.dockedTo ~= "craft" then return end
    self.craftToken = (self.craftToken or 0) + 1
    local token, tries = self.craftToken, 0
    local function dock()
        if token ~= Broker.craftToken or not Broker.craftOpen or not Broker:IsEnabled() then return end
        local window = professionWindow()
        if window then
            local crafting = MF.Crafting
            Broker.craftProfession = crafting and crafting.ProfessionName() or Broker.craftProfession
            Broker:Dock(window, "craft")
            Broker:ShowTab("Craft")
            Broker:HookProfessionSelection()
        elseif tries < 10 then
            tries = tries + 1
            C_Timer.After(0.1, dock)
        end
    end
    dock()
end

function Broker:TRADE_SKILL_CLOSE()
    self.craftOpen = false
    self.craftToken = (self.craftToken or 0) + 1
    self:Undock("craft")
end

function Broker:MERCHANT_SHOW()
    self.merchantOpen = true
    local s = shopping()
    if not (s and s.db.global.popup and _G.MerchantFrame) then return end
    if self.frame and self.frame:IsShown() and self.docked and self.dockedTo ~= "merchant" then return end
    local here = self:MerchantSet()
    if not (here and s:ShortHere(here)) then return end
    self:Dock(_G.MerchantFrame, "merchant")
    self:ShowTab("List")
    self.frame.speech:SetText(Broker.ListSays(s:Needs(), "vendor"))
end

function Broker:MERCHANT_CLOSED()
    self.merchantOpen = false
    self:Undock("merchant")
end

-- At the auction house: switch to the list when something short is listed.
function Broker:ShowListAtAuctionHouse()
    local s = shopping()
    if not (s and s.db.global.popup and s:ShortHere("AH")) then return end
    self:ShowTab("List")
    self.frame.speech:SetText(Broker.ListSays(s:Needs(), "AH"))
end

-- The list, Craft tab or vendor prices changed.
function Broker:MF_SHOPPING_UPDATED()
    if not (self.frame and self.frame:IsShown()) then return end
    if self.tab == "List" then self:RefreshList() end
    if self.tab == "Craft" then self:RefreshCraftListButtons() end
    self:RefreshMini()
end

function Broker:RegisterShopEvents()
    for _, event in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE", "MERCHANT_SHOW", "MERCHANT_CLOSED" }) do
        pcall(self.RegisterEvent, self, event)
    end
    self:RegisterMessage("MF_SHOPPING_UPDATED")
end
