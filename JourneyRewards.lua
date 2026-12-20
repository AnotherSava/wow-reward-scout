local _, ns = ...
local L = ns.L
local RewardIndex = ns.RewardIndex
local Verdicts = ns.Verdicts

-- Adds a quest's reward items to its page in Questie's Journey window, each with Pawn's verdict.
-- An item's row shows the game's tooltip of the item on hover, with Pawn's lines in it, and opens
-- the item's own Journey page on click. JourneyQuestPage calls it for each page.
local JourneyRewards = {}
ns.JourneyRewards = JourneyRewards

local JourneyNameColors, JourneyWindow, l10n

local GREEN = "|cff00ff00%s|r"

---@param verdict table
---@return string? text The line under an upgrade's name; other items show only their name.
function JourneyRewards.UpgradeText(verdict)
    if verdict.kind ~= Verdicts.UPGRADE then
        return nil
    end
    local text
    if verdict.percent and verdict.scale then
        text = L.JOURNEY_UPGRADE_PERCENT:format(math.floor(verdict.percent * 100 + 0.5), verdict.scale)
    elseif verdict.scale then
        text = L.JOURNEY_UPGRADE_FOR:format(verdict.scale)
    else
        text = L.JOURNEY_UPGRADE
    end
    return PawnUpgradeTexture .. " " .. GREEN:format(text)
end

local function ItemRow(itemId, onChanged)
    local verdict = Verdicts.Get(itemId)
    local name = RewardIndex.GetItemName(itemId) or L.UNKNOWN_ITEM:format(itemId)
    return {
        type = "entity",
        icon = C_Item.GetItemIconByID(itemId),
        title = JourneyNameColors.Item(itemId, name, onChanged),
        text = JourneyRewards.UpgradeText(verdict),
        state = verdict.kind,
        onClick = function() JourneyWindow.OpenLink("item", itemId) end,
        showTooltip = function() GameTooltip:SetItemByID(itemId) end,
    }
end

-- Where the items go: at the end of the page's Rewards section, or, as Questie leaves an empty
-- section out, where it would be, before the quest's facts.
---@return number position
---@return boolean needsCaption
local function FindPosition(rows)
    for i, row in ipairs(rows) do
        if row.type == "caption" and row.text == REWARDS then
            for j = i + 1, #rows do
                if rows[j].type == "caption" or rows[j].type == "footer" then
                    return j, false
                end
            end
            return #rows + 1, false
        end
    end
    local laterCaptions = { [l10n("Quest Information")] = true, [l10n("Your history")] = true }
    for i, row in ipairs(rows) do
        if (row.type == "caption" and laterCaptions[row.text]) or row.type == "footer" then
            return i, true
        end
    end
    return #rows + 1, true
end

---Adds the quest's reward items to the rows of its page.
---@return boolean waiting Whether an item is still loading, so the page is to be shown again once it is.
function JourneyRewards.AddItems(rows, questId, onChanged)
    local itemIds = RewardIndex.Get(questId)
    if not (itemIds and ns.Settings.Get().showRewards) then
        return false
    end
    local section = {}
    local waiting = false
    for _, itemId in ipairs(itemIds) do
        local row = ItemRow(itemId, onChanged)
        section[#section + 1] = row
        waiting = waiting or row.state == Verdicts.PENDING
    end

    local position, needsCaption = FindPosition(rows)
    if needsCaption then
        table.insert(rows, position, { type = "caption", text = REWARDS })
        position = position + 1
    end
    for offset, row in ipairs(section) do
        table.insert(rows, position + offset - 1, row)
    end
    return waiting
end

---Imports what the rows need from Questie. Runs once, when Questie reports it is ready.
---@return string? missing What Questie lacks, so that no items can be added.
function JourneyRewards.Install()
    JourneyNameColors = QuestieLoader:ImportModule("JourneyNameColors")
    JourneyWindow = QuestieLoader:ImportModule("JourneyWindow")
    l10n = QuestieLoader:ImportModule("l10n")
    return ns.FindMissing({
        { JourneyNameColors, "Item", "JourneyNameColors.Item" },
        { JourneyWindow, "OpenLink", "JourneyWindow.OpenLink" },
        { _G, "REWARDS", "REWARDS" },
    })
end
