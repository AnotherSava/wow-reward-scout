local addonName, ns = ...
local L = ns.L

-- QuestieDB lists, for each item, the quests that reward it. The map tooltips and the Journey's
-- quest pages need the other direction, so this builds quest -> reward items once, over every item
-- QuestieDB knows.
local RewardIndex = {}
ns.RewardIndex = RewardIndex

local QUESTIEDB_CONTRACT = 6
-- Items read per frame; a single pass over every item would stall the game for a moment.
local ITEMS_PER_FRAME = 500

local lib -- QuestieDB's public API, once Build has it
local itemsByQuest -- QuestId -> ItemId[]; nil until the index is built

---@return boolean
function RewardIndex.IsReady()
    return itemsByQuest ~= nil
end

---@param itemId number
---@return string? name QuestieDB's name of the item, in the game's language where QuestieDB has it.
function RewardIndex.GetItemName(itemId)
    return lib and lib.Item.Get(itemId, "name")
end

---@param questId number
---@return number[]? itemIds The quest's reward items, nil when it has none. Choice and fixed rewards are not told apart: QuestieDB does not record which is which.
function RewardIndex.Get(questId)
    return itemsByQuest and itemsByQuest[questId]
end

function RewardIndex.Build()
    if type(GetLibQuestieDB) ~= "function" then
        ns.Print(L.ERROR_NO_QUESTIEDB)
        return
    end
    local message
    lib, message = GetLibQuestieDB(QUESTIEDB_CONTRACT, addonName)
    if not lib then
        ns.Print(L.ERROR_QUESTIEDB_CONTRACT:format(QUESTIEDB_CONTRACT, tostring(message)))
        return
    end

    local itemIds = lib.Item.GetAllIds()
    local index = {}
    local position = 1

    local function ReadBatch()
        local last = math.min(position + ITEMS_PER_FRAME - 1, #itemIds)
        for i = position, last do
            local itemId = itemIds[i]
            -- Get would decode and keep every item's whole row in QuestieDB's cache to read one
            -- field. GetRaw skips Corrections, which is right only while no Correction, in
            -- QuestieDB or Questie, changes questRewards; one that does needs Get here.
            local questIds = lib.Item.GetRaw(itemId, "questRewards")
            if questIds then
                for _, questId in pairs(questIds) do
                    local items = index[questId]
                    if not items then
                        items = {}
                        index[questId] = items
                    end
                    items[#items + 1] = itemId
                end
            end
        end
        position = last + 1
    end

    local reader = CreateFrame("Frame")
    reader:SetScript("OnUpdate", function(self)
        local ok = xpcall(ReadBatch, CallErrorHandler)
        if not ok then
            self:SetScript("OnUpdate", nil)
            ns.Print(L.ERROR_INDEX_BUILD)
        elseif position > #itemIds then
            self:SetScript("OnUpdate", nil)
            itemsByQuest = index
            ns.Verdicts.OnIndexBuilt()
        end
    end)
end
