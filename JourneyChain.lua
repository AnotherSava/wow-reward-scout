local addonName, ns = ...
local L = ns.L
local RewardIndex = ns.RewardIndex
local Verdicts = ns.Verdicts

-- Moves a quest's chain on its Journey page from Questie's Chain section, further down the page,
-- to a column right of the description, so it stays in place while one quest of the chain after
-- another is opened. Two rows of RewardScout's own replace Questie's at the top of the page:
-- - the title, with a chain icon at its right end whose tooltip tells where the quest is in the
--   chain, in place of Questie's "page" row;
-- - the chain column, with the status line, the hidden-from-map note and the description left of
--   it, in place of Questie's "status" row and the rows down to the description. The description
--   continues at full width below the column.
-- Each quest of the chain whose rewards include an upgrade shows Pawn's arrow. The rows copy the
-- look of Questie's "page", "status", "text" and "step" rows in its JourneyDetails.lua, whose
-- sizes are repeated below.
local JourneyChain = {}
ns.JourneyChain = JourneyChain

local JourneyDetails, JourneyIcon, JourneyScrollBox, QuestieJourneyUtils, QuestieOptionsUtils, l10n

local TITLE_ROW = "rewardScoutTitle"
local TOP_ROW = "rewardScoutChain"
-- JourneyRoute finds the column's Show Map by its row's type.
JourneyChain.TOP_ROW = TOP_ROW
local CHAIN_ICON = "Interface\\AddOns\\" .. addonName .. "\\Textures\\ChainLink.png"
local CHAIN_ICON_WIDTH, CHAIN_ICON_HEIGHT = 24, 12
local CHAIN_ICON_SPACE = CHAIN_ICON_WIDTH + 10 -- Kept free for the icon right of the title
-- The chain is as wide as its longest name, within these bounds, and narrower still where the
-- text left of it would otherwise get less than MIN_TEXT_WIDTH; a longer name is cut short then.
-- Questie's details pane starts at half of a 1000 wide window, which leaves rows about 410 wide.
-- A pane too narrow for MIN_CHAIN_WIDTH as well puts the chain above the text.
local MIN_CHAIN_WIDTH, MAX_CHAIN_WIDTH = 150, 260
local CHAIN_GAP = 14 -- Between the text and the chain
local MIN_TEXT_WIDTH = 190
local NARROW_GAP = 8 -- Below the chain, when it is above the text
local MAX_SHOWN_STEPS = 10 -- A longer chain scrolls
-- Around the list, and the room its scroll bar takes, in Questie's JourneyScrollBox.lua
local SCROLL_INSET, SCROLL_BAR_WIDTH = 4, 22

-- Questie's sizes, from its JourneyDetails.lua
local PAGE_FONT, PAGE_TAG_FONT = "GameFontNormalLarge", "GameFontDisableSmall"
local PAGE_HEIGHT, PAGE_TITLE_SPACE, PAGE_TAG_SPACE = 32, 15, 12
local TEXT_FONT = "GameFontHighlight"
local STATUS_HEIGHT = 24
local DESCRIPTION_GAP = 4
local STEP_HEIGHT, STEP_TEXT_X = 21, 26
local MAP_TEXTURE, MAP_WIDTH, MAP_HEIGHT = 316593, 48, 32

local layouts = setmetatable({}, { __mode = "k" }) -- Row -> its layout at the width it was last laid out for
local reportedChange = false

local function ShowMapWidth()
    return math.ceil(ns.TextWidth(SHOW_MAP, "GameFontNormal")) + MAP_WIDTH
end

---@return string code The colour still open at the end of the text, for the text that continues it.
local function OpenColor(text)
    local color
    for position, kind in text:gmatch("()|([cr])") do
        color = kind == "c" and text:sub(position, position + 9) or nil
    end
    return color or ""
end

---Splits a text where it no longer fits beside the chain.
---@return string beside The longest beginning, cut at a space or line break, no higher than maxHeight at width.
---@return string rest What follows it.
local function Split(text, width, maxHeight)
    if text == "" or ns.TextHeight(text, TEXT_FONT, width) <= maxHeight then
        return text, ""
    end
    local breaks = {}
    for position in text:gmatch("()%s+") do
        breaks[#breaks + 1] = position
    end
    local low, high, best = 1, #breaks, nil
    while low <= high do
        local middle = math.floor((low + high) / 2)
        if ns.TextHeight(text:sub(1, breaks[middle] - 1), TEXT_FONT, width) <= maxHeight then
            best, low = middle, middle + 1
        else
            high = middle - 1
        end
    end
    if not best then
        return "", text
    end
    local cut = breaks[best]
    local space = text:match("^%s+", cut)
    local beside = text:sub(1, cut - 1)
    -- The cut already ends a line, so of a paragraph break only its empty line remains.
    local _, lineBreaks = space:gsub("\n", "")
    local rest = string.rep("\n", math.max(0, lineBreaks - 1)) .. text:sub(cut + #space)
    return beside, OpenColor(beside) .. rest
end

-- Title row ------------------------------------------------------------------------------------

local function ShowsTag(data, width)
    return (data.tag or "") ~= ""
        and ns.TextWidth(data.text, PAGE_FONT) + ns.TextWidth(data.tag, PAGE_TAG_FONT) + PAGE_TAG_SPACE
            + CHAIN_ICON_SPACE <= width
end

local function ShowChainTooltip(button)
    local data = button:GetParent().data
    local after = data.chainCount - data.chainIndex
    GameTooltip:SetOwner(button, "ANCHOR_BOTTOMLEFT")
    GameTooltip:SetText(L.CHAIN_TOOLTIP_TITLE, 1, 1, 1)
    GameTooltip:AddLine(L.CHAIN_TOOLTIP_POSITION:format(data.chainIndex, data.chainCount), 1, 1, 1)
    local remaining = after == 0 and L.CHAIN_TOOLTIP_LAST
        or after == 1 and L.CHAIN_TOOLTIP_MORE_ONE
        or L.CHAIN_TOOLTIP_MORE:format(after)
    GameTooltip:AddLine(remaining, 0.5, 0.5, 0.5)
    GameTooltip:Show()
end

local TITLE_TYPE = {
    Create = function(part)
        part.Chain = CreateFrame("Button", nil, part)
        part.Chain:SetSize(CHAIN_ICON_WIDTH, CHAIN_ICON_HEIGHT)
        part.Chain:SetPoint("TOPRIGHT", part, "TOPRIGHT", -2, -9)
        part.Chain:SetNormalTexture(CHAIN_ICON)
        part.Chain:SetScript("OnEnter", ShowChainTooltip)
        part.Chain:SetScript("OnLeave", function() GameTooltip:Hide() end)
        QuestieOptionsUtils.HideTooltipOnHide(part.Chain)

        part.Tag = part:CreateFontString(nil, "ARTWORK", PAGE_TAG_FONT)
        part.Tag:SetPoint("RIGHT", part.Chain, "LEFT", -8, 0)
        part.Title = part:CreateFontString(nil, "ARTWORK", PAGE_FONT)
        part.Title:SetJustifyH("LEFT")
        part.Title:SetJustifyV("TOP")
        part.Title:SetWordWrap(true)
        part.Title:SetPoint("TOPLEFT", part, "TOPLEFT", 0, -6)
        local line = part:CreateTexture(nil, "ARTWORK")
        line:SetAtlas("Options_HorizontalDivider")
        line:SetPoint("BOTTOMLEFT", part, "BOTTOMLEFT", 0, 1)
        line:SetPoint("BOTTOMRIGHT", part, "BOTTOMRIGHT", 0, 1)
        line:SetHeight(1.5)
    end,
    Update = function(part, data, width)
        local showsTag = ShowsTag(data, width)
        part.Tag:SetShown(showsTag)
        part.Tag:SetText(data.tag or "")
        part.Title:SetWidth(width - CHAIN_ICON_SPACE)
        part.Title:SetText(data.text)
    end,
    GetHeight = function(data, width)
        if ShowsTag(data, width) then
            return PAGE_HEIGHT
        end
        return math.max(PAGE_HEIGHT, ns.TextHeight(data.text, PAGE_FONT, width - CHAIN_ICON_SPACE) + PAGE_TITLE_SPACE)
    end,
}

-- Chain row ------------------------------------------------------------------------------------

---@return number width Kept free right of a step's text: its upgrade arrow, when it has one, and the
---space to the edge. Layout sizes the chain by it, and InitializeStep ends the text there.
local function StepTextRight(step)
    local upgradeWidth = step.upgrade and ns.TextWidth(Verdicts.UpgradeMarkup(step.upgrade), TEXT_FONT) + 4 or 0
    return 8 + upgradeWidth
end

---Where everything of a chain row goes at a width. GetHeight and Update both lay the row out
---through it, so that the height fits what is shown.
local function Layout(data, width)
    local layout = layouts[data]
    if layout and layout.width == width then
        return layout
    end
    local shownSteps = math.min(#data.steps, MAX_SHOWN_STEPS)
    local chainHeight = shownSteps * STEP_HEIGHT + 2 * SCROLL_INSET
    local longest = 0
    for _, step in ipairs(data.steps) do
        longest = math.max(longest, ns.TextWidth(step.text, TEXT_FONT) + StepTextRight(step))
    end
    local listInsets = SCROLL_INSET + (#data.steps > MAX_SHOWN_STEPS and SCROLL_BAR_WIDTH or SCROLL_INSET)
    local fitted = math.max(math.ceil(longest) + STEP_TEXT_X + listInsets, MIN_CHAIN_WIDTH)
    local chainWidth = math.min(fitted, MAX_CHAIN_WIDTH, width - CHAIN_GAP - MIN_TEXT_WIDTH)
    local isWide = chainWidth >= MIN_CHAIN_WIDTH
    local leftWidth = isWide and width - chainWidth - CHAIN_GAP or width
    layout = {
        width = width, isWide = isWide, leftWidth = leftWidth, chainWidth = chainWidth, chainHeight = chainHeight,
    }

    local y = isWide and 0 or chainHeight + NARROW_GAP
    -- With room for JourneyRoute's button left of Show Map
    local mapWidth = data.onShowMap and ShowMapWidth() + ns.JourneyRoute.RoomBesideShowMap(data) or 0
    layout.statusY, layout.statusTextWidth = y, leftWidth - mapWidth
    layout.statusHeight = math.max(STATUS_HEIGHT, ns.TextHeight(data.status, TEXT_FONT, layout.statusTextWidth) + 4)
    y = y + layout.statusHeight
    if data.hiddenNote then
        layout.hiddenY = y
        y = y + ns.TextHeight(data.hiddenNote, TEXT_FONT, leftWidth) + 4
    end
    y = y + DESCRIPTION_GAP

    local beside, rest = "", data.text
    if isWide then
        beside, rest = Split(data.text, leftWidth, chainHeight - y)
    end
    local besideHeight = ns.TextHeight(beside, TEXT_FONT, leftWidth)
    layout.besideY, layout.beside = y, beside
    layout.restY = isWide and math.max(y + besideHeight, chainHeight) or y
    layout.rest = rest
    layout.height = math.max(chainHeight, y + besideHeight, layout.restY + ns.TextHeight(rest, TEXT_FONT, width)) + 4
    layouts[data] = layout
    return layout
end

local function CreateShowMap(part)
    local button = CreateFrame("Button", nil, part)
    button:SetSize(ShowMapWidth(), MAP_HEIGHT)
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("RIGHT", button, "RIGHT", 0, 0)
    icon:SetSize(MAP_WIDTH, MAP_HEIGHT)
    icon:SetTexture(MAP_TEXTURE)
    local function SetPushed(isPushed)
        local top = isPushed and 0.5 or 0
        icon:SetTexCoord(0.125, 0.875, top, top + 0.5)
    end
    SetPushed(false)
    local text = button:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    text:SetPoint("RIGHT", icon, "LEFT", 0, 0)
    text:SetText(SHOW_MAP)
    local highlight = button:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
    highlight:SetBlendMode("ADD")
    highlight:SetPoint("CENTER", icon, "CENTER", 0, 0)
    highlight:SetSize(36, 25)
    button:SetScript("OnMouseDown", function() SetPushed(true) end)
    button:SetScript("OnMouseUp", function() SetPushed(false) end)
    button:SetScript("OnClick", function() part.data.onShowMap() end)
    return button
end

local function CreateText(part)
    local text = part:CreateFontString(nil, "ARTWORK", TEXT_FONT)
    text:SetJustifyH("LEFT")
    text:SetJustifyV("TOP")
    text:SetWordWrap(true)
    return text
end

-- A step is read through its row, which Questie's details can fill with the fields of a new row
-- that looks the same (_TakeOver in its JourneyDetails.lua).
local function GetStep(button)
    return button.element.row.steps[button.element.index]
end

local function ShowStepTooltip(button)
    local step = GetStep(button)
    if not step.showTooltip then
        return
    end
    GameTooltip:SetOwner(button, "ANCHOR_CURSOR")
    step.showTooltip()
    if step.upgrade then
        local itemId = step.upgradeItemId
        local _, link = C_Item.GetItemInfo(itemId)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(link or RewardIndex.GetItemName(itemId) or L.UNKNOWN_ITEM:format(itemId))
        GameTooltip:AddLine(ns.JourneyRewards.UpgradeText(step.upgrade))
    end
    GameTooltip:Show()
end

local function InitializeStep(button, element)
    if not button.Text then
        button:SetHighlightAtlas("Options_List_Hover")
        button.Background = button:CreateTexture(nil, "BACKGROUND")
        button.Background:SetAllPoints(button)
        button.Background:SetAtlas("Options_List_Active")
        button.Icon = JourneyIcon.Create(button)
        button.Icon:SetPoint("CENTER", button, "LEFT", 12, 0)
        button.Upgrade = button:CreateFontString(nil, "ARTWORK", TEXT_FONT)
        button.Upgrade:SetPoint("RIGHT", button, "RIGHT", -6, 0)
        button.Text = button:CreateFontString(nil, "ARTWORK", TEXT_FONT)
        button.Text:SetPoint("LEFT", button, "LEFT", STEP_TEXT_X, 0)
        button.Text:SetJustifyH("LEFT")
        button.Text:SetWordWrap(false)
        button:SetScript("OnClick", function(self)
            GameTooltip:Hide()
            local step = GetStep(self)
            if step.onClick then
                step.onClick()
            end
        end)
        button:SetScript("OnEnter", ShowStepTooltip)
        button:SetScript("OnLeave", function() GameTooltip:Hide() end)
        QuestieOptionsUtils.HideTooltipOnHide(button)
    end
    button.element = element
    local step = GetStep(button)
    button.Background:SetShown(step.isCurrent == true)
    JourneyIcon.Set(button.Icon, step.trailingIcon)
    button.Text:SetText(step.text)
    button.Upgrade:SetText(step.upgrade and Verdicts.UpgradeMarkup(step.upgrade) or "")
    button.Text:SetPoint("RIGHT", button, "RIGHT", -StepTextRight(step), 0)
    button:EnableMouse(step.onClick ~= nil)
end

local CHAIN_TYPE = {
    Create = function(part)
        part.Status = CreateText(part)
        part.ShowMap = CreateShowMap(part)
        part.Hidden = CreateText(part)
        part.HiddenIcon = JourneyIcon.Create(part)
        part.Beside = CreateText(part)
        part.Rest = CreateText(part)

        part.Chain = CreateFrame("Frame", nil, part)
        local view = CreateScrollBoxListLinearView(0, 0)
        view:SetElementExtent(STEP_HEIGHT)
        view:SetElementInitializer("Button", InitializeStep)
        part.ChainList = JourneyScrollBox.Create(part.Chain, view, true)
    end,
    Update = function(part, data, width)
        local layout = Layout(data, width)
        local statusMiddle = -(layout.statusY + layout.statusHeight / 2)
        part.Status:SetWidth(layout.statusTextWidth)
        part.Status:SetText(data.status)
        part.Status:ClearAllPoints()
        part.Status:SetPoint("LEFT", part, "TOPLEFT", 0, statusMiddle)
        part.ShowMap:SetShown(data.onShowMap ~= nil)
        part.ShowMap:ClearAllPoints()
        part.ShowMap:SetPoint("RIGHT", part, "TOPLEFT", layout.leftWidth - 2, statusMiddle)

        part.Hidden:SetShown(data.hiddenNote ~= nil)
        part.HiddenIcon:SetShown(data.hiddenNote ~= nil)
        if data.hiddenNote then
            part.Hidden:SetWidth(layout.leftWidth)
            part.Hidden:SetText(data.hiddenNote)
            part.Hidden:ClearAllPoints()
            part.Hidden:SetPoint("TOPLEFT", part, "TOPLEFT", 0, -layout.hiddenY)
            JourneyIcon.Set(part.HiddenIcon, data.hiddenIcon)
            part.HiddenIcon:SetPoint("LEFT", part.Hidden, "LEFT", part.Hidden:GetStringWidth(), 0)
        end

        part.Beside:SetWidth(layout.leftWidth)
        part.Beside:SetText(layout.beside)
        part.Beside:ClearAllPoints()
        part.Beside:SetPoint("TOPLEFT", part, "TOPLEFT", 0, -layout.besideY)
        part.Rest:SetWidth(width)
        part.Rest:SetText(layout.rest)
        part.Rest:ClearAllPoints()
        part.Rest:SetPoint("TOPLEFT", part, "TOPLEFT", 0, -layout.restY)

        part.Chain:ClearAllPoints()
        part.Chain:SetPoint("TOPRIGHT", part, "TOPRIGHT", 0, 0)
        part.Chain:SetSize(layout.isWide and layout.chainWidth or width, layout.chainHeight)
        local list = part.ChainList
        -- A resize lays the same row out again; its steps stay as they are.
        if part.listRow ~= data then
            part.listRow = data
            local elements = {}
            for index in ipairs(data.steps) do
                elements[index] = { row = data, index = index }
            end
            list:SetDataProvider(CreateDataProvider(elements), ScrollBoxConstants.DiscardScrollPosition)
            if #elements > MAX_SHOWN_STEPS then
                -- On the next frame, once the list has its size to centre the quest in.
                C_Timer.After(0, function()
                    local provider = list:GetDataProvider()
                    if provider and provider:Find(data.current) == elements[data.current] then
                        list:ScrollToElementDataIndex(data.current, ScrollBoxConstants.AlignCenter, 0,
                            ScrollBoxConstants.NoScrollInterpolation)
                    end
                end)
            end
        end
        -- While the details pane is resized, Questie lays its rows out from within the size change,
        -- before the list can measure itself, so the list shows no steps. Its size is the same once
        -- measured, so nothing shows them later either, unless it is updated again on its next frame.
        if list:GetView():GetFrameCount() < math.min(#data.steps, MAX_SHOWN_STEPS) then
            list:FullUpdate(ScrollBoxConstants.UpdateQueued)
        end
        -- A chain that fits passes the mouse wheel on, so that it scrolls the page.
        list:EnableMouseWheel(#data.steps > MAX_SHOWN_STEPS)
    end,
    GetHeight = function(data, width)
        return Layout(data, width).height
    end,
}

-- Arranging the page ---------------------------------------------------------------------------

local function ReportChange(what)
    if not reportedChange then
        reportedChange = true
        ns.Print(L.ERROR_JOURNEY_CHAIN_LAYOUT:format(what))
    end
end

---@return number? first The index of the chain's caption.
---@return number? last The index of its last step.
local function FindChain(rows)
    local label = l10n("Chain")
    for index, row in ipairs(rows) do
        if row.type == "caption" and row.text and row.text:sub(1, #label) == label then
            local last = index
            while rows[last + 1] and rows[last + 1].type == "step" do
                last = last + 1
            end
            return index, last
        end
    end
    return nil, nil
end

---@return number? status The index of Questie's status row.
---@return number? description The index of the description; the rows between are a note and gaps.
---@return table? hidden The note that the quest is hidden from the map.
local function FindTop(rows, quest)
    if not (rows[1] and rows[1].type == "page") then
        return nil
    end
    local status
    for index, row in ipairs(rows) do
        if row.type == "status" then
            status = index
            break
        end
    end
    if not status then
        return nil
    end
    local description = strtrim(QuestieJourneyUtils.CreateObjectiveText(quest.Description))
    local hidden
    for index = status + 1, #rows do
        local row = rows[index]
        if row.type == "text" and row.text == description then
            return status, index, hidden
        elseif row.type == "text" and row.trailingIcon and not hidden then
            hidden = row
        elseif row.type ~= "gap" then
            return nil
        end
    end
    return nil
end

---Moves the chain of a quest page beside its description. A quest without a chain keeps its page.
---@return boolean waiting Whether a reward item of the chain is still loading, so the page is to be shown again once it is.
function JourneyChain.Arrange(rows, quest)
    local settings = ns.Settings.Get()
    if not settings.journeyChain then
        return false
    end
    local first, last = FindChain(rows)
    if not first then
        return false
    end
    local status, description, hidden = FindTop(rows, quest)
    if not status then
        ReportChange(L.CHANGED_TOP)
        return false
    end
    -- The chain's rows are removed before the description's, which works while they come after it.
    if last == first or first < description then
        ReportChange(L.CHANGED_CHAIN)
        return false
    end

    local showsUpgrades = settings.showRewards and Verdicts.HasPawn()
    local steps, current, waiting = {}, nil, false
    local state = { rows[status].text or "", hidden and hidden.text or "" }
    for index = first + 1, last do
        local row = rows[index]
        local step = {
            text = row.text,
            trailingIcon = row.trailingIcon,
            isCurrent = row.isCurrent,
            onClick = row.onClick,
            showTooltip = row.showTooltip,
        }
        steps[#steps + 1] = step
        if row.isCurrent then
            current = #steps
        end
        local target = ns.JourneyLinkTargets.Get(row)
        local questId = row.isCurrent and quest.Id or (target and target.kind == "quest" and target.id)
        if showsUpgrades and questId then
            local verdict, itemId = Verdicts.ForQuest(questId)
            if verdict and verdict.kind == Verdicts.UPGRADE then
                step.upgrade, step.upgradeItemId = verdict, itemId
            elseif verdict then
                waiting = true
            end
        end
        state[#state + 1] = table.concat({ row.text or "", tostring(row.trailingIcon), tostring(row.isCurrent),
            step.upgrade and Verdicts.UpgradeMarkup(step.upgrade) or "" }, "|")
    end
    if not current then
        ReportChange(L.CHANGED_CHAIN)
        return false
    end

    for _ = first, last do
        table.remove(rows, first)
    end
    local top = {
        type = TOP_ROW,
        text = rows[description].text,
        status = rows[status].text or "",
        onShowMap = rows[status].onShowMap,
        hiddenNote = hidden and hidden.text,
        hiddenIcon = hidden and hidden.trailingIcon,
        steps = steps,
        current = current,
        state = table.concat(state, "\n"),
    }
    for _ = status, description do
        table.remove(rows, status)
    end
    table.insert(rows, status, top)
    local page = rows[1]
    rows[1] = {
        type = TITLE_ROW,
        text = page.text,
        tag = page.tag,
        chainIndex = current,
        chainCount = #steps,
        state = current .. "/" .. #steps,
    }
    return waiting
end

---Imports what the rows need from Questie and adds the row types. Runs once, when Questie reports it is ready.
---@return string? missing What Questie lacks, so that the chain stays where Questie puts it.
function JourneyChain.Install()
    JourneyDetails = QuestieLoader:ImportModule("JourneyDetails")
    JourneyIcon = QuestieLoader:ImportModule("JourneyIcon")
    JourneyScrollBox = QuestieLoader:ImportModule("JourneyScrollBox")
    QuestieJourneyUtils = QuestieLoader:ImportModule("QuestieJourneyUtils")
    QuestieOptionsUtils = QuestieLoader:ImportModule("QuestieOptionsUtils")
    l10n = QuestieLoader:ImportModule("l10n")
    local missing = ns.FindMissing({
        { JourneyDetails, "AddRowType", "JourneyDetails.AddRowType" },
        { JourneyIcon, "Create", "JourneyIcon.Create" },
        { JourneyIcon, "Set", "JourneyIcon.Set" },
        { JourneyScrollBox, "Create", "JourneyScrollBox.Create" },
        { QuestieJourneyUtils, "CreateObjectiveText", "QuestieJourneyUtils.CreateObjectiveText" },
        { QuestieOptionsUtils, "HideTooltipOnHide", "QuestieOptionsUtils.HideTooltipOnHide" },
        { _G, "SHOW_MAP", "SHOW_MAP" },
    }) or ns.JourneyLinkTargets.Install()
    if missing then
        return missing
    end
    JourneyDetails.AddRowType(TITLE_ROW, TITLE_TYPE)
    JourneyDetails.AddRowType(TOP_ROW, CHAIN_TYPE)
    return nil
end
