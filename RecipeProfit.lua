local _, ns = ...
local L = ns.L

-- Two changes to a recipe item's tooltip, each behind an option of its own:
--
-- * recipeProfit adds what TradeSkillMaster's own tooltip leaves out of it: a table of the materials
--   with their prices in place of the game's one-line list of them, then the vendor price and AuctionDB
--   lines of the item the recipe makes, each price with what crafting the item and selling it at that
--   price earns, for a recipe no character knows too. It also renames TSM's own AuctionDB section of
--   the recipe item "TSM: Recipe (10 lots)", and drops its vendor price of the recipe item, with its
--   General Info heading when nothing else is left under it. TSM shows
--   a crafting cost only for an item one of your characters' profession scans makes, and never on
--   the recipe item that teaches it.
-- * tidyRecipes joins the profession and specialization requirements into one line, moves the level
--   requirement to "lvl 52+" at the right of the line under the crafted item's equip slot, leaves out
--   the crafted item's appearance line and the "Use: Teaches you how to ..." line of a recipe that
--   makes an item, and narrows the tooltip's gaps to the price table's. An enchanting formula keeps its
--   Use line, the only text that says what its enchant does.
--
-- The game answers everything with no profession window open: the recipe item's "Use: Teaches you
-- how to ..." line carries the taught recipe's spell, and C_TradeSkillUI.GetRecipeSchematic gives
-- that recipe's materials and the item it makes. Prices come through TSM_API. Which AuctionDB lines
-- show follows TSM's own tooltip settings, read from its saved variables, since TSM_API has no call
-- for them.
--
-- The tooltip is built in four steps of the game's TooltipDataProcessor: the tooltip pre-call
-- recognizes a recipe, each line's pre-call drops or replaces the game's lines, each line's post-call
-- marks the equip slot line for the level, and the tooltip post-call narrows the gaps, edits TSM's
-- lines and adds the price lines at the end. TSM's own tooltip post-call runs before that one, so its lines are already
-- there to edit. Measured on the Forever client on 2026-12-25: the
-- materials line is the line of type None right after the Use line, and the profession and
-- specialization requirements are two UsageRequirement lines of requirementType Skill, the
-- profession's ending in its skill level, such as "Requires Leatherworking (260)" then "Requires
-- Elemental Leatherworking".
local RecipeProfit = {}
ns.RecipeProfit = RecipeProfit

-- The auction house's cut of a sale at a faction auction house. The neutral ones take 15%.
local AUCTION_CUT = 0.05

-- TSM's saved-variable keys, in its "<scope>@<scope key>@<namespace>@<setting>" layout (its
-- LibTSMTypes Settings): the global tooltip settings of each module, and a realm's alt realm.
local TSM_MODULE_TOOLTIPS_KEY = "g@ @tooltipOptions@moduleTooltips"
local TSM_ALT_REALM_KEY = "r@%s@coreOptions@auctionDBAltRealm"

-- TSM's AuctionDB tooltip lines in the order it shows them (LibTSMApp's Tooltip/Internal/AuctionDB.lua),
-- each with the setting that turns it on. A setting holds true or false, or for a line with a trend
-- "none", "noTrend" or "withTrend". A sale rate and a daily count are not money: TSM's price strings
-- round to whole numbers, so they are read a thousand times over. TSM's price strings also answer
-- nothing for a value of 0, which a daily count of under 0.0005 is, so they are read 1 higher, and
-- only for an item that has region sale data at all.
local AUCTIONDB_LINES = {
    { setting = "minBuyout", label = "TSM_MIN_BUYOUT", price = "DBMinBuyout" },
    { setting = "marketValueRecent", label = "TSM_RECENT_VALUE", price = "DBRecent" },
    { setting = "marketValue", label = "TSM_MARKET_VALUE", price = "DBMarket", trend = "DBHistorical" },
    { setting = "historical", label = "TSM_HISTORICAL_PRICE", price = "DBHistorical" },
    { setting = "altMinBuyout", label = "TSM_MIN_BUYOUT", price = "DBAltMinBuyout", altRealm = true },
    { setting = "altMarketValueRecent", label = "TSM_RECENT_VALUE", price = "DBAltRecent", altRealm = true },
    { setting = "altMarketValue", label = "TSM_MARKET_VALUE", price = "DBAltMarket", trend = "DBAltHistorical",
        altRealm = true },
    { setting = "altHistorical", label = "TSM_HISTORICAL_PRICE", price = "DBAltHistorical", altRealm = true },
    { setting = "regionMarketValue", label = "TSM_REGION_MARKET_VALUE", price = "DBRegionMarketAvg",
        trend = "DBRegionHistorical" },
    { setting = "regionHistorical", label = "TSM_REGION_HISTORICAL_PRICE", price = "DBRegionHistorical" },
    { setting = "regionSale", label = "TSM_REGION_SALE_AVG", price = "DBRegionSaleAvg" },
    { setting = "regionSalePercent", label = "TSM_REGION_SALE_RATE", decimal = "DBRegionSaleRate * 1000 + 1" },
    { setting = "regionSoldPerDay", label = "TSM_REGION_DAILY_SOLD", decimal = "DBRegionSoldPerDay * 1000 + 1" },
}
local REGION_SALE_DATA = "DBRegionSaleAvg"

-- The tooltips a player sees. Other add-ons fill hidden tooltips of their own to read an item's
-- lines, Pawn among them, and must get the game's lines unchanged.
local TOOLTIPS = { "GameTooltip", "ItemRefTooltip" }

local HEADING_COLOR = { 1, 0.82, 0 }
local LABEL_COLOR = { 1, 1, 1 }
local PROFIT_COLOR = "|cff33ff33%s|r"
local LOSS_COLOR = "|cffff3333%s|r"
-- The profit beside each of the crafted item's prices, dimmer than the prices themselves.
local DIM_PROFIT_COLOR = "|cff73b373(%s)|r"
local DIM_LOSS_COLOR = "|cffb37373(%s)|r"
local DIM_UNKNOWN = "|cff9d9d9d(?)|r"
local LOTS_COLOR = "|cffffffff%s|r"
local INDENT = "  "
-- The caret of TSM's own trend, its "iconPack.12x12/Caret/Down" (LibTSMApp's Config/TexturePacks.lua),
-- pointing up when drawn upside down, in the colours of PROFIT_COLOR and LOSS_COLOR.
local CARET = "|TInterface\\Addons\\TradeSkillMaster\\Media\\IconPack.tga:12:12:0:0:256:256:134:146:%s|t"
local CARET_DOWN = CARET:format("92:104:255:51:51")
local CARET_UP = CARET:format("104:92:51:255:51")
-- The space between two columns of the materials table, and the tooltip's border and padding left
-- and right of its lines, which a minimum width has to make room for.
local COLUMN_GAP = 12
local TOOLTIP_PADDING = 24
-- A blank line adds its font's height and one more line spacing. In a 1-point font it leaves about half
-- again the space between two lines: 24px against 16px, measured on 2026-12-25.
local GAP_FONT_SIZE = 1

-- Per shown tooltip: the recipe it shows while the game builds it, and the extra cells of its tables
-- with the minimum width they set.
local recipes = {}
local cellPools = {}
-- Per shown tooltip: lines TSM's edited section freed, which the price lines fill before adding lines,
-- and the lines drawn in the small gap font with the font each had.
local freeLines = {}
local gapLines = {}
local gapFont
-- Per shown tooltip: the lines moved down for a gap in place of their leading line break, with their
-- anchors as they were.
local movedLines = {}

local reportedSettingsChange = false
-- Whether the game's texts of the appearance line are known, which leaving that line out needs.
local knowsAppearanceLines = false
-- Whether TradeSkillMaster's prices can be read, which the profit lines and the materials table need.
local hasPrices = false

---@return number? value The price in copper, or the number, TSM gives an item for a price string
local function Price(priceString, itemID)
    return TSM_API.GetCustomPriceValue(priceString, "i:" .. itemID)
end

---@return string text A money value as TSM writes it, a loss with a minus sign
local function Money(value)
    local text = TSM_API.FormatMoneyString(math.floor(math.abs(value) + 0.5))
    return value < 0 and "-" .. text or text
end

---@return string text A profit in dim green or a loss in dim red, in brackets, or a question mark
---when the materials' cost is unknown
local function ProfitCell(value)
    if not value then
        return DIM_UNKNOWN
    end
    return (value < 0 and DIM_LOSS_COLOR or DIM_PROFIT_COLOR):format(Money(value))
end

---@return string text "(10 lots)", the number of auctions of an item TSM's last scan saw
local function Lots(count)
    return LOTS_COLOR:format((count == 1 and L.RECIPE_LOT or L.RECIPE_LOTS):format(count))
end

---@return string name An item's name, or its ID while the game has not loaded it
local function ItemName(itemID)
    return C_Item.GetItemNameByID(itemID) or L.RECIPE_ITEM_ID:format(itemID)
end

---@return table? settings TSM's AuctionDB tooltip settings, or nil when its saved variables lack them
local function AuctionDBSettings()
    local modules = type(TradeSkillMasterDB) == "table" and TradeSkillMasterDB[TSM_MODULE_TOOLTIPS_KEY]
    local settings = type(modules) == "table" and modules.AuctionDB
    if type(settings) ~= "table" then
        if not reportedSettingsChange then
            reportedSettingsChange = true
            ns.Print(L.ERROR_TSM_SETTINGS_CHANGED:format(TSM_MODULE_TOOLTIPS_KEY))
        end
        return nil
    end
    return settings
end

---@return string? realm The alt realm set in TSM for this realm, when one is set
local function AltRealm()
    local realm = type(TradeSkillMasterDB) == "table"
        and TradeSkillMasterDB[TSM_ALT_REALM_KEY:format(GetRealmName())]
    return type(realm) == "string" and realm ~= "" and realm or nil
end

---@return string text A change from a reference price as TSM's market value trend shows it, a caret
---pointing up in green or down in red before the percentage
local function Trend(value, reference)
    if not reference or reference == 0 then
        return "[---]"
    end
    local percent = math.floor((value - reference) * 100 / reference + 0.5)
    local caret = percent < 0 and CARET_DOWN or CARET_UP
    local color = percent < 0 and LOSS_COLOR or PROFIT_COLOR
    return "[" .. caret .. color:format(math.abs(percent) .. "%") .. "]"
end

---@return string? text What an AuctionDB line shows for an item, or nil when TSM has no value for it
---@return number? price The price in copper the line shows, for a line of money
local function AuctionDBText(line, setting, itemID)
    if line.decimal then
        local value = Price(REGION_SALE_DATA, itemID) and Price(line.decimal, itemID)
        return value and ("%0.3f"):format((value - 1) / 1000), nil
    end
    local value = Price(line.price, itemID)
    if not value then
        return nil, nil
    end
    if setting == "withTrend" and line.trend then
        return Trend(value, Price(line.trend, itemID)) .. " " .. Money(value), value
    end
    return Money(value), value
end

---@return table[] rows The crafted item's vendor price and the AuctionDB lines TSM's tooltip settings
---turn on, each price with the profit of selling at it what one craft makes: to a vendor as it is, at
---the auction house less its cut
local function ItemRows(itemID, made, cost)
    local rows = {}
    local vendor = Price("VendorSell", itemID)
    if vendor then
        table.insert(rows, { texts = { INDENT .. L.TSM_VENDOR_SELL, ProfitCell(cost and vendor * made - cost),
            Money(vendor) }, color = LABEL_COLOR })
    end
    local settings = AuctionDBSettings()
    if not settings then
        return rows
    end
    local altRealm = AltRealm()
    for _, line in ipairs(AUCTIONDB_LINES) do
        local setting = settings[line.setting]
        local label = L[line.label]
        if line.altRealm then
            label = altRealm and L.TSM_ALT_REALM:format(altRealm, label)
        end
        if label and (setting == true or setting == "noTrend" or setting == "withTrend") then
            local text, price = AuctionDBText(line, setting, itemID)
            if text then
                local profit = price and ProfitCell(cost and price * (1 - AUCTION_CUT) * made - cost) or ""
                table.insert(rows, { texts = { INDENT .. label, profit, text }, color = LABEL_COLOR })
            end
        end
    end
    return rows
end

---@return table materials Each required material's name, count and price: at its min buyout, else
---its market value, else what a vendor sells it for, nil with none of those
---@return number? cost What the materials cost together, nil when one has no price
local function Materials(schematic)
    local materials, cost = {}, 0
    for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
        local reagent = slot.required and slot.reagents and slot.reagents[1]
        if reagent and reagent.itemID then
            local each = Price("DBMinBuyout", reagent.itemID) or Price("DBMarket", reagent.itemID)
                or Price("VendorBuy", reagent.itemID)
            table.insert(materials, { name = ItemName(reagent.itemID), count = slot.quantityRequired, each = each })
            cost = cost and each and cost + each * slot.quantityRequired
        end
    end
    return materials, cost or nil
end

---@return FontString cell A text of the materials table drawn over the tooltip, in the font of its right column
local function AcquireCell(tooltip, font)
    local pool = cellPools[tooltip]
    pool.used = pool.used + 1
    local cell = pool.cells[pool.used]
    if not cell then
        cell = tooltip:CreateFontString(nil, "ARTWORK")
        pool.cells[pool.used] = cell
    end
    cell:SetFontObject(font)
    cell:SetJustifyH("RIGHT")
    cell:Show()
    return cell
end

local function ReleaseCells(tooltip)
    local pool = cellPools[tooltip]
    for i = 1, pool.used do
        pool.cells[i]:Hide()
    end
    pool.used = 0
    freeLines[tooltip] = nil
    for text, font in pairs(gapLines[tooltip]) do
        text:SetFontObject(font)
    end
    wipe(gapLines[tooltip])
    for text, anchor in pairs(movedLines[tooltip]) do
        text:SetPoint(unpack(anchor))
    end
    wipe(movedLines[tooltip])
    if pool.minimumWidth then
        tooltip:SetMinimumWidth(pool.minimumWidth)
        pool.minimumWidth = nil
    end
end

---Writes a line into the first line TSM's edited section freed, else adds one.
---@return number index The line's index
local function PutLine(tooltip, leftText, rightText, leftColor, rightColor)
    local free = freeLines[tooltip]
    if not (free and #free > 0) then
        if rightText then
            tooltip:AddDoubleLine(leftText, rightText, leftColor[1], leftColor[2], leftColor[3], rightColor[1],
                rightColor[2], rightColor[3])
        else
            tooltip:AddLine(leftText, leftColor[1], leftColor[2], leftColor[3])
        end
        return tooltip:NumLines()
    end
    local index = table.remove(free, 1)
    local left, right = tooltip:GetLeftLine(index), tooltip:GetRightLine(index)
    left:SetText(leftText)
    left:SetTextColor(leftColor[1], leftColor[2], leftColor[3])
    right:SetText(rightText or "")
    if rightText then
        right:SetTextColor(rightColor[1], rightColor[2], rightColor[3])
        right:Show()
    else
        right:Hide()
    end
    return index
end

---Draws a blank line in a 1-point font, for a small gap: a line is as tall as its left text, and an
---empty text has no height at all.
local function MakeGapLine(tooltip, index)
    local text = tooltip:GetLeftLine(index)
    if gapLines[tooltip][text] == nil then
        gapLines[tooltip][text] = text:GetFontObject()
    end
    text:SetText(" ")
    text:SetFontObject(gapFont)
end

---@return number index A new blank line in the small gap font
local function PutGapLine(tooltip)
    local index = PutLine(tooltip, " ", nil, LABEL_COLOR)
    MakeGapLine(tooltip, index)
    return index
end

---Adds lines laid out as a table. The tooltip has a left and a right column only, so each row's first
---text is its line's left text and its last the right text, and the texts between are placed in
---columns left of the right one, with the tooltip made wide enough for all of them.
---@param rows table[] Each { texts = { ... }, color = { r, g, b } }, every row with as many texts
local function AddTableLines(tooltip, rows)
    local columns = #rows[1].texts
    local lines = {}
    for index, row in ipairs(rows) do
        lines[index] = PutLine(tooltip, row.texts[1], row.texts[columns], row.color, row.color)
        if row.gap then
            MakeGapLine(tooltip, lines[index])
        end
    end
    local leftFont = tooltip:GetLeftLine(lines[1]):GetFontObject()
    local rightFont = tooltip:GetRightLine(lines[1]):GetFontObject()
    local widths = {}
    for column = 1, columns do
        widths[column] = 0
        for _, row in ipairs(rows) do
            if not row.gap then
                local font = column == 1 and leftFont or rightFont
                widths[column] = math.max(widths[column], ns.TextWidth(row.texts[column], font))
            end
        end
    end
    for index, row in ipairs(rows) do
        local right = tooltip:GetRightLine(lines[index])
        local offset = widths[columns]
        for column = columns - 1, 2, -1 do
            offset = offset + COLUMN_GAP
            local cell = AcquireCell(tooltip, rightFont)
            cell:SetText(row.texts[column])
            cell:SetTextColor(row.color[1], row.color[2], row.color[3])
            cell:ClearAllPoints()
            cell:SetPoint("RIGHT", right, "RIGHT", -offset, 0)
            offset = offset + widths[column]
        end
    end

    local width = TOOLTIP_PADDING + (columns - 1) * COLUMN_GAP
    for column = 1, columns do
        width = width + widths[column]
    end
    local pool = cellPools[tooltip]
    pool.minimumWidth = pool.minimumWidth or tooltip:GetMinimumWidth() or 0
    tooltip:SetMinimumWidth(math.max(tooltip:GetMinimumWidth() or 0, math.ceil(width)))
end

---Adds the materials as a table of name, count, price and sum, with their total under the sums.
local function AddMaterialTable(tooltip, recipe)
    local rows = { { texts = { L.RECIPE_COL_MATERIAL, L.RECIPE_COL_COUNT, L.RECIPE_COL_PRICE, L.RECIPE_COL_SUM },
        color = HEADING_COLOR } }
    for _, material in ipairs(recipe.materials) do
        table.insert(rows, { texts = {
            INDENT .. material.name,
            tostring(material.count),
            material.each and Money(material.each) or L.RECIPE_NO_PRICE_MARK,
            material.each and Money(material.each * material.count) or L.RECIPE_NO_PRICE_MARK,
        }, color = LABEL_COLOR })
    end
    -- The total's left text is a space: a line with no left text has no height.
    table.insert(rows, { texts = { " ", "", "", "" }, color = LABEL_COLOR, gap = true })
    table.insert(rows, { texts = { " ", "", L.RECIPE_TOTAL, recipe.cost and Money(recipe.cost) or L.RECIPE_UNKNOWN },
        color = LABEL_COLOR })
    AddTableLines(tooltip, rows)
    recipe.tableAdded = true
end

---@return number? spellID The recipe a recipe item's "Use: Teaches you how to ..." line teaches
local function TaughtSpell(data)
    for _, line in ipairs(data.lines or {}) do
        if line.type == Enum.TooltipDataLineType.ItemSpellTriggerLearn and line.spellID then
            return line.spellID
        end
    end
    return nil
end

---@return boolean skill Whether a line is a requirement of a profession or of its specialization
local function IsSkillRequirement(line)
    return line.type == Enum.TooltipDataLineType.UsageRequirement
        and line.requirementType == Enum.TooltipDataUsageRequirementType.Skill
end

---@return table requirements The recipe's profession and specialization requirements, each a text and
---colour. Joined, they make one, "Requires Elemental Leatherworking (260)", with the unmet one's colour.
local function SkillRequirements(data, join)
    local lines, profession, specialization = {}, nil, nil
    for _, line in ipairs(data.lines or {}) do
        if IsSkillRequirement(line) and line.leftText then
            table.insert(lines, { text = line.leftText, color = line.leftColor })
            if line.leftText:match("%(%d+%)$") then
                profession = line
            else
                specialization = line
            end
        end
    end
    if not (join and profession and specialization) then
        return lines
    end
    local level = profession.leftText:match("(%(%d+%))$")
    local unmet = not profession.usable and profession or specialization
    return { { text = specialization.leftText .. " " .. level, color = unmet.leftColor } }
end

---@return boolean level Whether a line is a level requirement
local function IsLevelRequirement(line)
    return line.type == Enum.TooltipDataLineType.UsageRequirement
        and line.requirementType == Enum.TooltipDataUsageRequirementType.Level
end

---@return number? itemID The item a recipe makes, nil for an enchanting formula, which enchants an item
---instead of making one
local function OutputItem(schematic)
    local output = schematic.outputItemID
    return output ~= 0 and output or nil
end

---@return table? line A recipe's level requirement, when its crafted item has an equip slot line to show it on
local function LevelRequirement(data)
    local hasSlot, level = false, nil
    for _, line in ipairs(data.lines or {}) do
        if line.type == Enum.TooltipDataLineType.EquipSlot then
            hasSlot = true
        elseif IsLevelRequirement(line) and line.level then
            level = line
        end
    end
    return hasSlot and level or nil
end

---Adds the requirement lines that moved, once, in the place of the first of them or above the
---materials table, whichever comes first.
local function AddRequirements(tooltip, recipe)
    if not recipe.requirements or recipe.requirementsAdded then
        return
    end
    recipe.requirementsAdded = true
    for _, requirement in ipairs(recipe.requirements) do
        local color = requirement.color
        tooltip:AddLine(requirement.text, color.r, color.g, color.b, true)
    end
end

---@return boolean appearance Whether a line is the crafted item's appearance line
local function IsAppearanceLine(line)
    local text = line.leftText
    -- The collected form can carry a checkmark before its text, as DressUpFrames.lua adds one.
    return text ~= nil and (text == TRANSMOGRIFY_TOOLTIP_APPEARANCE_UNKNOWN
        or text:find(TRANSMOGRIFY_TOOLTIP_APPEARANCE_KNOWN, 1, true) ~= nil)
end

---Recognizes a recipe item as the game starts building a shown tooltip for it.
local function OnTooltipPreCall(tooltip, data)
    recipes[tooltip] = nil
    if not cellPools[tooltip] then
        return
    end
    local settings = ns.Settings.Get()
    if not (settings.recipeProfit and hasPrices or settings.tidyRecipes) then
        return
    end
    local spellID = TaughtSpell(data)
    if not spellID then
        return
    end
    -- An item that teaches a spell that is no profession recipe, such as a companion, has no schematic.
    local ok, schematic = pcall(C_TradeSkillUI.GetRecipeSchematic, spellID, false)
    if not ok or type(schematic) ~= "table" then
        return
    end
    local recipe = { spellID = spellID, schematic = schematic, output = OutputItem(schematic),
        profit = settings.recipeProfit and hasPrices, tidy = settings.tidyRecipes }
    if recipe.profit then
        recipe.materials, recipe.cost = Materials(schematic)
    end
    -- The requirements are joined when tidying, and move above the materials table when there is one.
    if recipe.tidy or recipe.profit and #recipe.materials > 0 then
        recipe.requirements = SkillRequirements(data, recipe.tidy)
    end
    if recipe.tidy then
        recipe.level = LevelRequirement(data)
    end
    recipes[tooltip] = recipe
end

---Adds a recipe's level requirement at the right of a line, or on a line of its own at the right.
local function AddLevel(tooltip, recipe, leftText, leftColor)
    recipe.levelAdded = true
    local color = recipe.level.leftColor
    tooltip:AddDoubleLine(leftText, L.RECIPE_LEVEL:format(recipe.level.level), leftColor.r, leftColor.g,
        leftColor.b, color.r, color.g, color.b)
end

---Drops or replaces the game's lines of a recipe's tooltip. Returning true keeps the line out.
local function OnLinePreCall(tooltip, line)
    local recipe = recipes[tooltip]
    if not recipe then
        return false
    end
    local afterUse, afterSlot = recipe.sawUse, recipe.afterSlot
    recipe.sawUse, recipe.afterSlot = false, false
    if afterSlot and not recipe.levelAdded then
        if line.leftText and not line.rightText then
            AddLevel(tooltip, recipe, line.leftText, line.leftColor or NORMAL_FONT_COLOR)
            return true
        end
        AddLevel(tooltip, recipe, " ", NORMAL_FONT_COLOR)
    end
    if line.type == Enum.TooltipDataLineType.ItemSpellTriggerLearn and line.spellID == recipe.spellID then
        recipe.sawUse = true
        -- A formula's Use line is the only text that says what its enchant does.
        return recipe.tidy and recipe.output ~= nil
    end
    if recipe.profit and afterUse and line.type == Enum.TooltipDataLineType.None and #recipe.materials > 0 then
        AddRequirements(tooltip, recipe)
        AddMaterialTable(tooltip, recipe)
        return true
    end
    if recipe.level and IsLevelRequirement(line) then
        return true
    end
    if recipe.tidy and knowsAppearanceLines and line.type == Enum.TooltipDataLineType.None
        and IsAppearanceLine(line) then
        return true
    end
    if recipe.requirements and IsSkillRequirement(line) then
        AddRequirements(tooltip, recipe)
        return true
    end
    return false
end

---Marks the crafted item's equip slot line, whose next line takes the level requirement at its right.
local function OnLinePostCall(tooltip, line)
    local recipe = recipes[tooltip]
    if recipe and recipe.level and line.type == Enum.TooltipDataLineType.EquipSlot then
        recipe.afterSlot = true
    end
end

---@return string text A tooltip line's text without its colour codes
local function Uncolored(text)
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

---Renames TSM's AuctionDB heading "TSM: Recipe (10 lots)" and keeps at its right only the time since
---TSM's last scan, and that only when TSM shows it as old. TSM writes the right text as "10 auctions
---(36 Min 14 Sec ago)", the time green when recent and red when old (PopulateRightText in its
---LibTSMApp Tooltip/Internal/AuctionDB.lua), or "Not Scanned".
local function EditAuctionDBHeading(tooltip, index)
    local left, right = tooltip:GetLeftLine(index), tooltip:GetRightLine(index)
    local text, rightText = left:GetText(), right:GetText() or ""
    local count = tonumber(Uncolored(rightText):match("(%d+) " .. L.TSM_AUCTIONS))
    local heading = L.TSM_RECIPE_HEADING .. (count and " " .. Lots(count) or "")
    left:SetText((text:gsub(L.TSM_AUCTIONDB, heading, 1)))
    local age = rightText:match("%((|c%x%x%x%x%x%x%x%x[^|]*|r)%)")
    if age then
        local red, green = age:match("^|c%x%x(%x%x)(%x%x)")
        right:SetText(tonumber(red, 16) > tonumber(green, 16) and "(" .. age .. ")" or "")
    end
end

local function BlankLine(tooltip, index)
    tooltip:GetLeftLine(index):SetText("")
    tooltip:GetRightLine(index):SetText("")
end

---Moves the lines after the dropped ones up over them, leaving the freed lines at the end for the
---price lines: a line emptied in place keeps its height.
local function CompactLines(tooltip, dropped)
    local target = dropped[1]
    local skip = {}
    for _, index in ipairs(dropped) do
        skip[index] = true
    end
    for index = target, tooltip:NumLines() do
        if not skip[index] then
            local fromLeft, fromRight = tooltip:GetLeftLine(index), tooltip:GetRightLine(index)
            local toLeft, toRight = tooltip:GetLeftLine(target), tooltip:GetRightLine(target)
            toLeft:SetText(fromLeft:GetText())
            toLeft:SetTextColor(fromLeft:GetTextColor())
            toRight:SetText(fromRight:GetText())
            toRight:SetTextColor(fromRight:GetTextColor())
            toRight:SetShown(fromRight:IsShown())
            target = target + 1
        end
    end
    local free = {}
    for index = target, tooltip:NumLines() do
        table.insert(free, index)
    end
    freeLines[tooltip] = free
end

---Edits TSM's own lines of a recipe's tooltip: drops the vendor price from its General Info section,
---and that section's heading when nothing else is left in it, renames its AuctionDB heading "TSM:
---Recipe", and shortens Region Market Value Avg as the crafted item's lines do. TSM's headings are its
---lines without indentation (its LibTSMService TooltipBuilder), its other lines indented by two spaces
---a level. The dropped lines are removed, and the blank line TSM puts above its first heading is halved.
local function EditTSMLines(tooltip)
    local generalHeading, generalKept = nil, 0
    local dropped, separator = {}, nil
    for index = 1, tooltip:NumLines() do
        local left = tooltip:GetLeftLine(index)
        local text = left:GetText()
        if text and text ~= "" then
            local plain = Uncolored(text)
            local trimmed = strtrim(plain)
            if plain:sub(1, 1) ~= " " then
                if generalHeading and generalKept == 0 then
                    table.insert(dropped, generalHeading)
                end
                generalHeading, generalKept = nil, 0
                local isTSM = trimmed == L.TSM_GENERAL_INFO or trimmed == L.TSM_AUCTIONDB
                if isTSM and not separator and index > 1 and tooltip:GetLeftLine(index - 1):GetText() == " " then
                    separator = index - 1
                end
                if trimmed == L.TSM_GENERAL_INFO then
                    generalHeading = index
                elseif trimmed == L.TSM_AUCTIONDB then
                    EditAuctionDBHeading(tooltip, index)
                end
            elseif generalHeading and trimmed == L.TSM_VENDOR_SELL then
                table.insert(dropped, index)
            elseif generalHeading then
                generalKept = generalKept + 1
            elseif trimmed == L.TSM_REGION_MARKET_VALUE_OLD then
                left:SetText((text:gsub(L.TSM_REGION_MARKET_VALUE_OLD, L.TSM_REGION_MARKET_VALUE, 1)))
            end
        end
    end
    if generalHeading and generalKept == 0 then
        table.insert(dropped, generalHeading)
    end
    table.sort(dropped)
    if #dropped > 0 then
        CompactLines(tooltip, dropped)
    end
    if separator then
        MakeGapLine(tooltip, separator)
    end
end

---Narrows the tooltip's gaps to the price table's: halves its blank lines, and for a line whose text
---opens with a line break, as the game puts a gap above the crafted item's name and its set, drops the
---break and moves the line down by as much as a blank line in the small font adds.
local function NarrowGaps(tooltip)
    for index = 2, tooltip:NumLines() do
        local left, right = tooltip:GetLeftLine(index), tooltip:GetRightLine(index)
        local text = left:GetText()
        local rightText = right:IsShown() and right:GetText() or ""
        if text == " " and rightText == "" then
            MakeGapLine(tooltip, index)
        elseif text and text:sub(1, 1) == "\n" and left:GetNumPoints() == 1 then
            local anchor = { left:GetPoint(1) }
            local spacing = -anchor[5]
            movedLines[tooltip][left] = anchor
            left:SetText(text:sub(2))
            left:SetPoint(anchor[1], anchor[2], anchor[3], anchor[4], -(2 * spacing + GAP_FONT_SIZE))
        end
    end
end

---Adds the crafted item's section: its vendor price and AuctionDB lines with the profit at each.
local function AddItemSection(tooltip, recipe)
    local schematic, output = recipe.schematic, recipe.output
    local made = (schematic.quantityMin + schematic.quantityMax) / 2
    local makes = schematic.quantityMin == schematic.quantityMax and tostring(schematic.quantityMin)
        or ("%d-%d"):format(schematic.quantityMin, schematic.quantityMax)
    local heading = L.RECIPE_HEADING .. " " .. Lots(Price("DBNumAuctions", output) or 0)
    local rows = { { texts = { heading, "", made ~= 1 and L.RECIPE_MAKES:format(makes) or "" },
        color = HEADING_COLOR } }
    for _, row in ipairs(ItemRows(output, made, recipe.cost)) do
        table.insert(rows, row)
    end
    PutGapLine(tooltip)
    AddTableLines(tooltip, rows)
end

---Edits TSM's lines and adds the price lines at the end of a recipe's tooltip.
local function OnTooltipPostCall(tooltip)
    local recipe = recipes[tooltip]
    recipes[tooltip] = nil
    if recipe and recipe.tidy then
        NarrowGaps(tooltip)
    end
    if not (recipe and recipe.profit) then
        return
    end
    -- TSM's post-call comes first, its add-on loading before this one, so its lines are there to edit.
    -- They are compacted before any line is added below them: a line's cells, gap font and anchor stay
    -- on its font strings, which compacting would move its text away from.
    EditTSMLines(tooltip)
    if not recipe.tableAdded and #recipe.materials > 0 then
        -- A recipe whose tooltip had no materials line after its Use line.
        PutGapLine(tooltip)
        AddMaterialTable(tooltip, recipe)
    end
    -- An enchanting formula makes no item, so its materials are all there is.
    if recipe.output then
        AddItemSection(tooltip, recipe)
    end
    for _, index in ipairs(freeLines[tooltip] or {}) do
        BlankLine(tooltip, index)
    end
    freeLines[tooltip] = nil
end

---Hooks the game's tooltip building for recipe items. Runs once, on the add-on's own ADDON_LOADED.
---Without TradeSkillMaster the profit lines are left out and the tidying still applies.
function RecipeProfit.Install()
    local missing = ns.FindMissing({
        { _G, "TooltipDataProcessor", "TooltipDataProcessor" },
        { TooltipDataProcessor or {}, "AddLinePreCall", "TooltipDataProcessor.AddLinePreCall" },
        { Enum.TooltipDataLineType or {}, "ItemSpellTriggerLearn", "Enum.TooltipDataLineType.ItemSpellTriggerLearn" },
        { Enum.TooltipDataLineType or {}, "UsageRequirement", "Enum.TooltipDataLineType.UsageRequirement" },
        { Enum.TooltipDataLineType or {}, "None", "Enum.TooltipDataLineType.None" },
        { Enum.TooltipDataUsageRequirementType or {}, "Skill", "Enum.TooltipDataUsageRequirementType.Skill" },
        { Enum.TooltipDataUsageRequirementType or {}, "Level", "Enum.TooltipDataUsageRequirementType.Level" },
        { Enum.TooltipDataLineType or {}, "EquipSlot", "Enum.TooltipDataLineType.EquipSlot" },
        { TooltipDataProcessor or {}, "AddLinePostCall", "TooltipDataProcessor.AddLinePostCall" },
        { _G, "C_TradeSkillUI", "C_TradeSkillUI" },
        { C_TradeSkillUI or {}, "GetRecipeSchematic", "C_TradeSkillUI.GetRecipeSchematic" },
        { GameTooltip, "GetRightLine", "GameTooltip.GetRightLine" },
        { GameTooltip, "GetMinimumWidth", "GameTooltip.GetMinimumWidth" },
    })
    if missing then
        ns.Print(L.ERROR_RECIPE_TOOLTIP_CHANGED:format(missing))
        return
    end
    -- Not confirmed on Forever, whose Blizzard code uses them only in a file it loads for retail.
    local missingAppearance = ns.FindMissing({
        { _G, "TRANSMOGRIFY_TOOLTIP_APPEARANCE_UNKNOWN", "TRANSMOGRIFY_TOOLTIP_APPEARANCE_UNKNOWN" },
        { _G, "TRANSMOGRIFY_TOOLTIP_APPEARANCE_KNOWN", "TRANSMOGRIFY_TOOLTIP_APPEARANCE_KNOWN" },
    })
    if missingAppearance then
        ns.Print(L.ERROR_RECIPE_APPEARANCE_CHANGED:format(missingAppearance))
    else
        knowsAppearanceLines = true
    end
    if C_AddOns.IsAddOnLoaded("TradeSkillMaster") then
        local missingTSM = ns.FindMissing({
            { _G, "TSM_API", "TSM_API" },
            { TSM_API or {}, "GetCustomPriceValue", "TSM_API.GetCustomPriceValue" },
            { TSM_API or {}, "FormatMoneyString", "TSM_API.FormatMoneyString" },
        })
        if missingTSM then
            ns.Print(L.ERROR_RECIPE_PROFIT_CHANGED:format(missingTSM))
        else
            hasPrices = true
        end
    end
    gapFont = CreateFont("RewardScoutGapFont")
    local fontPath, _, fontFlags = GameTooltipText:GetFont()
    gapFont:SetFont(fontPath, GAP_FONT_SIZE, fontFlags)
    for _, name in ipairs(TOOLTIPS) do
        local tooltip = _G[name]
        if tooltip then
            cellPools[tooltip] = { cells = {}, used = 0 }
            gapLines[tooltip] = {}
            movedLines[tooltip] = {}
            tooltip:HookScript("OnTooltipCleared", ReleaseCells)
        end
    end
    TooltipDataProcessor.AddTooltipPreCall(Enum.TooltipDataType.Item, OnTooltipPreCall)
    TooltipDataProcessor.AddLinePreCall(TooltipDataProcessor.AllTypes, OnLinePreCall)
    TooltipDataProcessor.AddLinePostCall(TooltipDataProcessor.AllTypes, OnLinePostCall)
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, OnTooltipPostCall)
end
