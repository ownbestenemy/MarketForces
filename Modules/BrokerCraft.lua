-- MarketForces Broker: Razzle's Craft tab.
--
-- Two columns, using the numbers from Crafting.lua:
--   Your recipes   every recipe this character knows that makes an item,
--                  best profit first (then the ones missing a price), with
--                  the profit or loss per craft. A button cycles through
--                  your professions. Hover a row for the item's tooltip,
--                  click it for the breakdown.
--   Breakdown      each reagent, how many, and its price per craft with
--                  where it's from (AH market value, a vendor's price, or
--                  an outside addon), the cost per craft (when a vendor sells
--                  a reagent cheaper: all from the AH vs AH + vendor, and
--                  what the vendor saves), what the result
--                  sells for (after the 5% AH cut, or to a vendor, whichever
--                  pays more; bind on pickup items only to a vendor), the
--                  profit or loss, and how many crafts your bags hold the
--                  reagents for.
--
-- Razzle only does the sums: crafting, buying and selling stay your own
-- clicks in Blizzard's windows.
local _, MF = ...

local Util = MF.Util
local Broker = MF.Broker

Broker.CRAFT_ROWS = 20
Broker.CRAFT_PART_ROWS = 8
Broker.CRAFT_LIST_WIDTH, Broker.CRAFT_DETAIL_WIDTH = 380, 372

local GOLD, GREY = "|cffffd100", "|cff808080"

local function crafting()
    local c = MF.Crafting
    return c and c:IsEnabled() and c or nil
end

-- One list row: label text and profit text.
function Broker.CraftRow(e, label)
    local name = label or e.recipe.n or ("item #" .. e.recipe.o)
    local right
    if e.profit then
        right = MF.Crafting.ProfitText(e.profit)
    elseif not e.cost then
        right = GREY .. "no reagent price|r"
    elseif e.loading then
        right = GREY .. "looking it up...|r"
    else
        right = GREY .. "no sale price|r"
    end
    return name, right
end

-- One reagent row of the breakdown.
function Broker.CraftPartLine(part)
    local name = Broker.ItemLabel(part[1]) or Broker.ItemName(part[1])
    local left = part[2] .. " x " .. name
    if not part[3] then return left, GREY .. "no price|r" end
    local right = Util.FormatMoney(math.ceil(part[5] - 1e-9)) .. " " .. GREY .. "(" .. part[4]
    -- Bought from a vendor: what the AH would charge for the same.
    if part[4] == "vendor" and part[6] then right = right .. ", AH " .. Util.FormatMoney(part[6] * part[2]) end
    return left, right .. ")|r"
end

-- The breakdown's summary lines for an evaluation.
function Broker.CraftSummary(e)
    local lines = {}
    if e.cost and #e.vendorItems > 0 then
        -- Some reagents are cheaper from a vendor: both totals side by side.
        if e.ahCost then
            lines[#lines + 1] = GOLD .. "All from the AH|r  " .. Util.FormatMoney(e.ahCost) .. " a craft"
        else
            lines[#lines + 1] = GOLD .. "All from the AH|r  " .. GREY .. "can't, "
                .. Broker.ItemName(e.ahOnlyMissing[1]) .. " isn't listed|r"
        end
        lines[#lines + 1] = GOLD .. "AH + vendor|r  " .. Util.FormatMoney(e.cost) .. " a craft"
            .. (e.vendorSaves and (", saves " .. Util.FormatMoney(e.vendorSaves)) or "")
    elseif e.cost then
        lines[#lines + 1] = GOLD .. "Reagents|r  " .. Util.FormatMoney(e.cost) .. " a craft"
    else
        lines[#lines + 1] = GOLD .. "Reagents|r  at least " .. Util.FormatMoney(e.partial) .. ", "
            .. e.missing .. (e.missing == 1 and " reagent has" or " reagents have") .. " no price yet"
    end
    if e.value then
        local how = e.how == "vendor" and "to a vendor"
            or (e.how == "AH" and "on the AH after the 5% cut" or ("from " .. e.how .. " after the cut"))
        local made = e.made ~= 1 and (" for " .. e.made) or ""
        lines[#lines + 1] = GOLD .. "Sells for|r  " .. Util.FormatMoney(e.value) .. made .. " " .. how
    elseif e.loading then
        lines[#lines + 1] = GOLD .. "Sells for|r  looking the item up..."
    else
        lines[#lines + 1] = GOLD .. "Sells for|r  no price yet; scan the AH"
    end
    if e.bound then lines[#lines + 1] = GREY .. "Binds when picked up, so only a vendor will take it.|r" end
    if e.profit then
        lines[#lines + 1] = GOLD .. (e.profit >= 0 and "Profit|r  " or "Loss|r  ") .. MF.Crafting.ProfitText(e.profit)
            .. " a craft"
    end
    if e.canMake then
        lines[#lines + 1] = GOLD .. "In your bags|r  reagents for " .. e.canMake
            .. (e.canMake == 1 and " craft" or " crafts")
    end
    return lines
end

-- Razzle's word on buying from a vendor, or "" when it saves nothing.
function Broker.CraftVendorTip(e)
    if not (e.vendorSaves and #e.vendorItems > 0) then return "" end
    local names = {}
    for i, itemID in ipairs(e.vendorItems) do
        if i > 2 then
            names[#names] = names[#names] .. " and the rest"
            break
        end
        names[#names + 1] = Broker.ItemName(itemID)
    end
    return string.format(" %s from the AH, %s if you grab the %s from a vendor. Gotta get them from here"
        .. " or out there, boss.", Util.FormatMoney(e.ahCost), Util.FormatMoney(e.cost), table.concat(names, " and "))
end

-- What Razzle says when you pick a recipe.
function Broker.CraftSays(e)
    local name = e.recipe.n or "That"
    if not e.cost then
        return name .. "? I'm missing prices for some reagents. Scan the AH, or visit the vendor that sells them."
    end
    if e.loading then
        return string.format("%s costs %s to make. Give me a moment to look up what it sells for.", name,
            Util.FormatMoney(e.cost))
    end
    if not e.profit then
        return string.format("%s costs %s to make. Nobody's priced the result yet, boss.", name,
            Util.FormatMoney(e.cost))
    end
    local line
    if e.profit >= 0 then
        line = string.format("%s costs %s to make and brings %s. That's %s a craft, boss.", name,
            Util.FormatMoney(e.cost), Util.FormatMoney(e.value), MF.Crafting.ProfitText(e.profit))
    else
        line = string.format("%s costs %s to make but only brings %s. You'd lose %s a craft.", name,
            Util.FormatMoney(e.cost), Util.FormatMoney(e.value), Util.FormatMoney(-e.profit))
    end
    return line .. Broker.CraftVendorTip(e)
end

-- Frames -----------------------------------------------------------------------

local function rightCell(row, width)
    local cell = Broker.NewText(row, "GameFontHighlightSmall", width)
    cell:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    cell:SetJustifyH("RIGHT")
    if cell.SetWordWrap then cell:SetWordWrap(false) end
    return cell
end

function Broker:BuildCraftPage(f, page)
    if not page then return end
    local W, W2 = self.CRAFT_LIST_WIDTH, self.CRAFT_DETAIL_WIDTH

    -- Your recipes.
    local list = CreateFrame("Frame", nil, page)
    list:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
    list:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 0, 0)
    list:SetWidth(W)
    local header = Broker.NewText(list, "GameFontNormal", 200)
    header:SetPoint("TOPLEFT", list, "TOPLEFT", 2, 0)
    header:SetText("Your recipes")
    f.craftProfession = CreateFrame("Button", nil, list, "UIPanelButtonTemplate")
    f.craftProfession:SetSize(150, 20)
    f.craftProfession:SetPoint("TOPRIGHT", list, "TOPRIGHT", 0, 2)
    f.craftProfession:SetText("All professions")
    f.craftProfession:SetScript("OnClick", function() Broker:NextCraftProfession() end)

    f.craftLines, f.craftRows, f.craftProfits = {}, {}, {}
    local previous = header
    for i = 1, self.CRAFT_ROWS do
        local row, line = Broker.NewItemRow(list, "Click for Razzle's breakdown", W)
        row:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, i == 1 and -8 or -3)
        row:SetScript("OnClick", function(button)
            if button.recipeID then Broker:PickCraft(button.recipeID) end
        end)
        line:SetWidth(W - 100)
        f.craftLines[i], f.craftRows[i], f.craftProfits[i] = line, row, rightCell(row, 96)
        previous = row
    end
    f.craftNext = CreateFrame("Button", nil, list, "UIPanelButtonTemplate")
    f.craftNext:SetSize(24, 20)
    f.craftNext:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", 0, 0)
    f.craftNext:SetText(">")
    f.craftNext:SetScript("OnClick", function() Broker:TurnCraftPage(1) end)
    f.craftPrev = CreateFrame("Button", nil, list, "UIPanelButtonTemplate")
    f.craftPrev:SetSize(24, 20)
    f.craftPrev:SetPoint("RIGHT", f.craftNext, "LEFT", -2, 0)
    f.craftPrev:SetText("<")
    f.craftPrev:SetScript("OnClick", function() Broker:TurnCraftPage(-1) end)

    -- Breakdown.
    local detail = CreateFrame("Frame", nil, page)
    detail:SetPoint("TOPLEFT", page, "TOPLEFT", W + 16, 0)
    detail:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", W + 16, 0)
    detail:SetWidth(W2)
    local detailHeader = Broker.NewText(detail, "GameFontNormal", W2)
    detailHeader:SetPoint("TOPLEFT", detail, "TOPLEFT", 2, 0)
    detailHeader:SetText("Breakdown")
    f.craftName = Broker.NewText(detail, "GameFontHighlight", W2)
    f.craftName:SetPoint("TOPLEFT", detailHeader, "BOTTOMLEFT", 0, -8)
    if f.craftName.SetWordWrap then f.craftName:SetWordWrap(false) end
    f.craftMakes = Broker.NewText(detail, "GameFontDisableSmall", W2)
    f.craftMakes:SetPoint("TOPLEFT", f.craftName, "BOTTOMLEFT", 0, -2)

    f.craftPartLines, f.craftPartRows, f.craftPartPrices = {}, {}, {}
    previous = f.craftMakes
    for i = 1, self.CRAFT_PART_ROWS do
        local row, line = Broker.NewItemRow(detail, "Reagent", W2)
        row:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, i == 1 and -8 or -3)
        line:SetWidth(W2 - 174)
        f.craftPartLines[i], f.craftPartRows[i], f.craftPartPrices[i] = line, row, rightCell(row, 170)
        previous = row
    end
    f.craftSummary = {}
    for i = 1, 7 do
        local line = Broker.NewText(detail, "GameFontHighlightSmall", W2)
        line:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, i == 1 and -10 or -4)
        f.craftSummary[i], previous = line, line
    end

    local hint = Broker.NewText(detail, "GameFontDisableSmall", W2)
    hint:SetPoint("BOTTOMLEFT", detail, "BOTTOMLEFT", 2, 0)
    hint:SetText("Open each profession once so Razzle knows your recipes, and visit reagent vendors so he "
        .. "knows their prices. Crafting is always your own click.")
    if self.BuildCraftListButtons then self:BuildCraftListButtons(f, detail) end
end

function Broker:TurnCraftPage(delta)
    self.craftPage = (self.craftPage or 1) + delta
    self:RefreshCraft()
end

-- Cycles All -> each profession -> All.
function Broker:NextCraftProfession()
    local c = crafting()
    local list = c and c:Professions() or {}
    local current, nextOne = self.craftProfession, nil
    if not current then
        nextOne = list[1]
    else
        for i, name in ipairs(list) do
            if name == current then nextOne = list[i + 1] end
        end
    end
    self.craftProfession = nextOne
    self.craftPage = 1
    self:RefreshCraft()
end

function Broker:PickCraft(recipeID)
    self.craftRecipe = recipeID
    local c = crafting()
    local e = c and c:Evaluate(recipeID)
    if e and self.frame then self.frame.speech:SetText(Broker.CraftSays(e)) end
    self:RefreshCraft()
end

local function fill(lines, texts)
    for i, line in ipairs(lines) do line:SetText(texts[i] or "") end
end

function Broker:RefreshCraft()
    local f = self.frame
    if not (f and f.craftLines) then return end
    local c = crafting()
    self.craftWaitingFor = {}

    -- A profession you no longer have recipes for shows everything.
    if self.craftProfession and c then
        local known = false
        for _, name in ipairs(c:Professions()) do
            if name == self.craftProfession then known = true end
        end
        if not known then self.craftProfession = nil end
    end
    f.craftProfession:SetText(self.craftProfession or "All professions")

    local list = c and c:Evaluations(self.craftProfession) or {}
    local rows = #f.craftLines
    local pages = math.max(1, math.ceil(#list / rows))
    local page = math.min(math.max(self.craftPage or 1, 1), pages)
    self.craftPage = page
    if pages > 1 then
        f.craftPrev:Show()
        f.craftNext:Show()
        if page > 1 then f.craftPrev:Enable() else f.craftPrev:Disable() end
        if page < pages then f.craftNext:Enable() else f.craftNext:Disable() end
    else
        f.craftPrev:Hide()
        f.craftNext:Hide()
    end
    local first = (page - 1) * rows
    -- Every output still loading counts, not just this page's: its value
    -- decides where it sorts, so its arrival can reorder the page.
    local selected
    for _, e in ipairs(list) do
        if e.recipeID == self.craftRecipe then selected = e end
        if e.loading then self.craftWaitingFor[e.recipe.o] = true end
    end
    for i, line in ipairs(f.craftLines) do
        local e = list[first + i]
        local row = f.craftRows[i]
        row.itemID, row.recipeID = e and e.recipe.o, e and e.recipeID
        if e then
            local label = Broker.ItemLabel(e.recipe.o)
            if not label then self.craftWaitingFor[e.recipe.o] = true end
            local left, right = Broker.CraftRow(e, label)
            if e == selected then left = GOLD .. ">|r " .. left end
            line:SetText(left)
            f.craftProfits[i]:SetText(right)
        else
            line:SetText(i == 1 and first == 0 and (c and "Open a profession window so I can see your recipes, boss."
                or "Crafting is off. Turn it on with /mf enable crafting.") or "")
            f.craftProfits[i]:SetText("")
        end
    end

    -- Breakdown of the picked recipe.
    for _, row in ipairs(f.craftPartRows) do row.itemID = nil end
    -- The recipe the breakdown shows: nil when the pick is filtered out.
    self.craftShown = selected and selected.recipeID or nil
    if self.RefreshCraftListButtons then self:RefreshCraftListButtons() end
    if not selected then
        f.craftName:SetText(GREY .. "Pick a recipe|r")
        f.craftMakes:SetText("")
        fill(f.craftPartLines, {})
        fill(f.craftPartPrices, {})
        fill(f.craftSummary, {})
        return
    end
    local r = selected.recipe
    f.craftName:SetText(Broker.ItemLabel(r.o) or r.n or Broker.ItemName(r.o))
    local makes = r.mn == r.mx and tostring(r.mn) or (r.mn .. " to " .. r.mx)
    f.craftMakes:SetText("Makes " .. makes .. (r.p and (", " .. r.p) or ""))
    local n = #f.craftPartLines
    for i, line in ipairs(f.craftPartLines) do
        local part = selected.parts[i]
        if part and i == n and #selected.parts > n then
            line:SetText(GREY .. "...and " .. (#selected.parts - n + 1) .. " more|r")
            f.craftPartPrices[i]:SetText("")
        elseif part then
            local left, right = Broker.CraftPartLine(part)
            f.craftPartRows[i].itemID = part[1]
            line:SetText(left)
            f.craftPartPrices[i]:SetText(right)
        else
            line:SetText("")
            f.craftPartPrices[i]:SetText("")
        end
    end
    fill(f.craftSummary, Broker.CraftSummary(selected))
end

-- Messages ---------------------------------------------------------------------

local function refreshIfShown()
    if not (Broker.frame and Broker.frame:IsShown()) then return end
    if Broker.tab == "Craft" then Broker:RefreshCraft() end
    if Broker.tab == "List" and Broker.RefreshList then Broker:RefreshList() end
    Broker:RefreshMini()
end
Broker.MF_VENDOR_PRICES_UPDATED = refreshIfShown

-- Docked at a profession window: show the recipes Razzle just read from it.
function Broker:MF_RECIPES_UPDATED(_, profession)
    if self.dockedTo == "craft" and profession then self.craftProfession = profession end
    refreshIfShown()
end

function Broker:RegisterCraftMessages()
    self:RegisterMessage("MF_RECIPES_UPDATED")
    self:RegisterMessage("MF_VENDOR_PRICES_UPDATED")
end
