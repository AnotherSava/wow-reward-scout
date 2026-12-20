local addonName, ns = ...

-- The add-on's title from its TOC, for the names a player sees. The folder name stays internal: it
-- keys the saved settings.
ns.TITLE = C_AddOns.GetAddOnMetadata(addonName, "Title")

---Prints a message to the chat window, prefixed with the add-on's title.
---@param message string
function ns.Print(message)
    print(("|cff33ff99%s|r: %s"):format(ns.TITLE, message))
end

---@param required table[] Entries of { table, key, name }: the table that must hold key, and the name to report.
---@return string? missing The name of the first entry whose table lacks its key.
function ns.FindMissing(required)
    for _, entry in ipairs(required) do
        if type(entry[1]) ~= "table" or entry[1][entry[2]] == nil then
            return entry[3]
        end
    end
    return nil
end

local measuringText

---@param font string The name of a font object
---@return FontString text A hidden font string in that font, for measuring a text.
local function MeasuringText(font)
    measuringText = measuringText or UIParent:CreateFontString(nil, "ARTWORK")
    measuringText:Hide()
    measuringText:SetFontObject(font)
    return measuringText
end

---@param text string
---@param font string The name of a font object
---@return number width The text's width on one line
function ns.TextWidth(text, font)
    if text == "" then
        return 0
    end
    local measuring = MeasuringText(font)
    -- The unbounded width ignores the width and word wrap TextHeight leaves set.
    measuring:SetText(text)
    return measuring:GetUnboundedStringWidth()
end

---@param text string
---@param font string The name of a font object
---@param width number
---@return number height The text's height wrapped at width, rounded up
function ns.TextHeight(text, font, width)
    if text == "" then
        return 0
    end
    local measuring = MeasuringText(font)
    measuring:SetWidth(width)
    measuring:SetWordWrap(true)
    measuring:SetText(text)
    return math.ceil(measuring:GetStringHeight())
end
