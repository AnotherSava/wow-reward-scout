local _, ns = ...

-- Pawn's verdict on one item for the current character: is it an upgrade over what is equipped,
-- for any of the character's Pawn scales, and by how much.
local Verdicts = {}
ns.Verdicts = Verdicts

Verdicts.UPGRADE = "upgrade"
Verdicts.NOT_UPGRADE = "notUpgrade" -- Gear that is not an upgrade
Verdicts.NOT_GEAR = "notGear" -- An item without stats, such as a potion or a bag
Verdicts.PENDING = "pending" -- The game or Pawn has not loaded the item yet
Verdicts.UNAVAILABLE = "unavailable" -- The server answered that it has no such item
Verdicts.NO_PAWN = "noPawn"

local NOT_UPGRADE = { kind = Verdicts.NOT_UPGRADE }
local NOT_GEAR = { kind = Verdicts.NOT_GEAR }
local UNAVAILABLE = { kind = Verdicts.UNAVAILABLE }
local NO_PAWN = { kind = Verdicts.NO_PAWN }
-- Two pending verdicts, because they end differently: the game reports a loaded item with an
-- event, while Pawn says nothing when it becomes ready, so that one is only retried.
local LOADING = { kind = Verdicts.PENDING }
local PAWN_NOT_READY = { kind = Verdicts.PENDING }

-- Verdicts of the tooltip or page being built. Cleared for each build, so equipment, spec or Pawn
-- scale changes need no invalidation of their own.
local cache = {}
local sawPawnNotReady = false
local requested = {} -- ItemId -> true while the game loads it for a verdict
local unavailable = {} -- ItemId -> true once the server answered it has no such item
local loadListeners = {}
local LOAD_NOTIFY_DELAY = 0.2
local loadNotifyQueued = false

---@return boolean
function Verdicts.HasPawn()
    return type(PawnIsReady) == "function" and type(PawnIsItemAnUpgrade) == "function"
        and type(PawnGetItemData) == "function" and type(PawnCanItemHaveStats) == "function"
end

function Verdicts.StartBuild()
    wipe(cache)
    sawPawnNotReady = false
end

---@return boolean sawPawnNotReady Whether the build since StartBuild judged an item Pawn was not ready for.
function Verdicts.SawPawnNotReady()
    return sawPawnNotReady
end

---Calls the listener once what a tooltip or page was built without has arrived: an item the game
---loaded for a pending verdict, or the reward index. A burst of them calls it once, LOAD_NOTIFY_DELAY
---seconds after the first.
---@param listener fun()
function Verdicts.AddLoadListener(listener)
    loadListeners[#loadListeners + 1] = listener
end

local function NotifyLoaded()
    if loadNotifyQueued then
        return
    end
    loadNotifyQueued = true
    C_Timer.After(LOAD_NOTIFY_DELAY, function()
        loadNotifyQueued = false
        for _, listener in ipairs(loadListeners) do
            listener()
        end
    end)
end

---Tells the load listeners that the reward index is built. RewardIndex.Build calls it.
function Verdicts.OnIndexBuilt()
    NotifyLoaded()
end

local function OnItemLoaded(_, _, itemId, success)
    if not requested[itemId] then
        return
    end
    requested[itemId] = nil
    if not success then
        unavailable[itemId] = true
    end
    NotifyLoaded()
end

local events = CreateFrame("Frame")
events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
events:RegisterEvent("ITEM_DATA_LOAD_RESULT")
events:SetScript("OnEvent", OnItemLoaded)

-- Pawn's own bag arrows judge an item the same way (PawnShouldItemLinkHaveUpgradeArrowUnbudgeted),
-- except for its level check: a reward several quests ahead is judged before the character can wear it.
local function Judge(itemId)
    if not Verdicts.HasPawn() then
        return NO_PAWN
    end
    if unavailable[itemId] then
        return UNAVAILABLE
    end
    local _, link = C_Item.GetItemInfo(itemId)
    if not link then
        requested[itemId] = true
        C_Item.RequestLoadItemDataByID(itemId)
        return LOADING
    end
    if not PawnIsReady() then
        return PAWN_NOT_READY
    end
    if not PawnCanItemHaveStats(link) then
        return NOT_GEAR
    end
    local item = PawnGetItemData(link)
    if not item then
        return NOT_GEAR
    end
    if not item.Link then
        -- Pawn reads stats from the item's tooltip, which can lag the item's own data.
        return PAWN_NOT_READY
    end
    local upgrades, itemLevelIncrease = PawnIsItemAnUpgrade(item)
    if upgrades then
        local best
        for _, upgrade in ipairs(upgrades) do
            if (not best) or (upgrade.PercentUpgrade or 0) > (best.PercentUpgrade or 0) then
                best = upgrade
            end
        end
        local percent = best.PercentUpgrade
        return {
            kind = Verdicts.UPGRADE,
            -- Pawn shows no figure for an upgrade this large, such as an item for an empty slot.
            percent = percent and percent < PawnBigUpgradeThreshold and percent or nil,
            scale = best.LocalizedScaleName or best.ScaleName,
        }
    end
    if itemLevelIncrease and PawnCommon and PawnCommon.ShowItemLevelUpgrades then
        return { kind = Verdicts.UPGRADE }
    end
    return NOT_UPGRADE
end

---@param itemId number
---@return table verdict `kind` is one of the Verdicts constants. An upgrade may carry `percent`, a fraction (0.08 for 8%), and `scale`, the name of the Pawn scale it is best for.
function Verdicts.Get(itemId)
    local verdict = cache[itemId]
    if not verdict then
        verdict = Judge(itemId)
        cache[itemId] = verdict
    end
    if verdict == PAWN_NOT_READY then
        sawPawnNotReady = true
    end
    return verdict
end

-- An upgrade Pawn shows no figure for is larger than any it does.
local function UpgradeSize(verdict)
    return verdict.percent or math.huge
end

---@param questId number
---@return table? verdict The quest's best reward item: its largest upgrade, else a pending verdict when any item is still loading, else nil.
---@return number? itemId The item of that upgrade.
function Verdicts.ForQuest(questId)
    local best, bestItemId, pending
    for _, itemId in ipairs(ns.RewardIndex.Get(questId) or {}) do
        local verdict = Verdicts.Get(itemId)
        if verdict.kind == Verdicts.UPGRADE then
            if (not best) or UpgradeSize(verdict) > UpgradeSize(best) then
                best, bestItemId = verdict, itemId
            end
        elseif verdict.kind == Verdicts.PENDING then
            pending = verdict
        end
    end
    if best then
        return best, bestItemId
    end
    return pending, nil
end

---@param verdict table An upgrade verdict.
---@return string markup Pawn's upgrade arrow, followed by the percentage while the settings show it.
function Verdicts.UpgradeMarkup(verdict)
    local markup = PawnUpgradeTexture
    if ns.Settings.Get().showPercent and verdict.percent then
        markup = markup .. ("|cff00ff00+%d%%|r"):format(math.floor(verdict.percent * 100 + 0.5))
    end
    return markup
end
