local _, ns = ...
local L = ns.L
local RewardIndex = ns.RewardIndex
local Verdicts = ns.Verdicts

-- Adds reward items, and the mark of a chain that leads to an upgrade, to the quest titles in
-- Questie's map tooltips. Questie has no public hook for these tooltips, so this wraps two of its
-- internal functions:
-- - MapIconTooltip.ShowOnTooltip collects a tooltip's quests and builds it, and leaves a _Rebuild
--   function on the tooltip that Questie calls again when Shift is pressed or released.
-- - QuestieLib:GetColoredQuestName makes every quest title those two build, including the
--   "Next in chain" and breadcrumb lines. Only titles made while a map tooltip is being built get
--   the rewards; Questie's tracker, quest log and Journey keep theirs unchanged.
local QuestieTooltip = {}
ns.QuestieTooltip = QuestieTooltip

local QuestieDB, QuestieLib, QuestieCorrections, QuestieFrame, MapIconTooltip

local GRAY = "|cff808080%s|r"
local GREEN = "|cff00ff00%s|r"
local MISSING_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
-- While Pawn is not ready for an item, the tooltip is built again after this many seconds, up to
-- this many times. An item the game loads, or the reward index once built, needs no retry: the
-- tooltip is built again as Verdicts' load listeners hear of it.
local REFRESH_DELAY = 0.3
local MAX_REFRESHES = 5

local building = false
local refreshing = false
-- Tooltip -> { count, queued } for the hover being shown; a new hover starts a new record.
local refreshes = setmetatable({}, { __mode = "k" })
local wrappedRebuilds = setmetatable({}, { __mode = "k" })
local shiftAtShow = setmetatable({}, { __mode = "k" }) -- Tooltip -> whether Shift was down when it was shown

-- Rewards of each quest, and of the rest of its chain, judged once per build.
local questVerdicts = {}
local chainVerdicts = {}

---@return string kind The best of its reward items' verdicts: an upgrade, then pending, then the rest.
local function QuestVerdict(questId)
    local kind = questVerdicts[questId]
    if kind then
        return kind
    end
    local best = Verdicts.ForQuest(questId)
    kind = best and best.kind or Verdicts.NOT_UPGRADE
    questVerdicts[questId] = kind
    return kind
end

-- The quests Questie lists under "Next in chain" for a quest (_AddNextInChainRows in Questie's
-- MapIconTooltip.lua): it follows the chain, then the quest a breadcrumb leads to, up to a quest
-- Questie hides or the character's race, class or professions rule out.
local function NextInChain(questId)
    local nextId = QuestieDB.GetNextQuestInChain(questId)
    if (not nextId) or nextId == 0 then
        nextId = QuestieDB.QueryQuestSingle(questId, "breadcrumbForQuestId") or 0
    end
    if nextId == 0 or QuestieCorrections.hiddenQuests[nextId] then
        return nil
    end
    local states = QuestieDB.DoableStates
    local _, _, reason = QuestieDB.IsDoableVerbose(nextId, true, true)
    if reason == states.WRONG_RACE or reason == states.WRONG_CLASS or reason == states.PROFESSION_MISSING
        or reason == states.PROFESSION_SPECIALIZATION then
        return nil
    end
    return nextId
end

---@return string kind The best verdict among the rewards of the quests after this one in its chain.
local function ChainVerdict(questId)
    local kind = chainVerdicts[questId]
    if kind then
        return kind
    end
    kind = Verdicts.NOT_UPGRADE
    local visited = { [questId] = true }
    local nextId = NextInChain(questId)
    while nextId and not visited[nextId] do
        visited[nextId] = true
        local verdict = QuestVerdict(nextId)
        if verdict == Verdicts.UPGRADE then
            kind = verdict
            break
        elseif verdict == Verdicts.PENDING then
            kind = verdict
        end
        nextId = NextInChain(nextId)
    end
    chainVerdicts[questId] = kind
    return kind
end

local function ItemMarkup(itemId, verdict)
    local markup = ("|T%s:0|t"):format(C_Item.GetItemIconByID(itemId) or MISSING_ICON)
    if verdict.kind == Verdicts.UPGRADE then
        markup = markup .. Verdicts.UpgradeMarkup(verdict)
    elseif verdict.kind == Verdicts.PENDING then
        markup = markup .. GRAY:format("...")
    elseif verdict.kind == Verdicts.UNAVAILABLE then
        markup = markup .. GRAY:format("?")
    end
    return markup
end

-- Holding Shift lists the quests after a quest under "Next in chain", where their own items show
-- the upgrade. Under a title that shows its quest's state, the one above the quest's objectives,
-- whatever icon is hovered, Questie lists them only with its enableTooltipsNextInChainOnActiveQuests
-- option.
local function ChainIsListed(showState)
    local profile = Questie.db.profile
    return IsShiftKeyDown() and profile.enableTooltipsNextInChain
        and ((not showState) or profile.enableTooltipsNextInChainOnActiveQuests)
end

---@return string? suffix What follows the quest's title: its reward items, then the chain marker.
local function TitleSuffix(questId, showState)
    local settings = ns.Settings.Get()
    if not RewardIndex.IsReady() then
        return "  " .. GRAY:format(L.INDEX_LOADING)
    end

    local parts = {}
    if settings.showRewards then
        local items = {}
        for _, itemId in ipairs(RewardIndex.Get(questId) or {}) do
            local verdict = Verdicts.Get(itemId)
            if (not settings.upgradesOnly) or verdict.kind == Verdicts.UPGRADE then
                items[#items + 1] = ItemMarkup(itemId, verdict)
            end
        end
        if #items > 0 then
            parts[#parts + 1] = table.concat(items, " ")
        end
    end
    if settings.chainMarker and Verdicts.HasPawn() and not ChainIsListed(showState) then
        local chain = ChainVerdict(questId)
        if chain == Verdicts.UPGRADE then
            parts[#parts + 1] = GREEN:format(L.CHAIN_UPGRADE:format(PawnUpgradeTexture))
        elseif chain == Verdicts.PENDING then
            parts[#parts + 1] = GRAY:format(L.CHAIN_PENDING)
        end
    end
    if #parts == 0 then
        return nil
    end
    return "  " .. table.concat(parts, "  ")
end

local function StartBuild()
    Verdicts.StartBuild()
    wipe(questVerdicts)
    wipe(chainVerdicts)
    building = true
end

-- Shows a map tooltip again the way Questie's own refresh does (_RefreshTooltip in its
-- MapIconTooltip.lua), for the hover it shows.
local function Reshow(tooltip, icon, owner)
    local icons
    if tooltip._showIcons then
        -- Icons are pooled: one unloaded or reused since lists something else now
        icons = {}
        for _, listed in ipairs(tooltip._showIcons) do
            if listed.data and listed.data == tooltip._showIconData[listed] then
                icons[#icons + 1] = listed
            end
        end
    end
    QuestieFrame.ResetHoverHighlights(icon)
    refreshing = true
    MapIconTooltip.ShowOnTooltip(icon, tooltip, owner, icons)
    refreshing = false
end

-- Shows a map tooltip again if it is still open for the same hover.
local function Refresh(tooltip)
    local icon = tooltip._owner
    local owner = tooltip._showOwner
    if (not tooltip.ShownAsMapIcon) or (not tooltip:IsShown()) or (not icon) or (not icon.data)
        or icon.data ~= tooltip._showData or tooltip:GetOwner() ~= (owner or icon) then
        return
    end
    local _, _, _, alpha = icon.texture:GetVertexColor()
    if alpha == 0 and not owner then
        return
    end
    Reshow(tooltip, icon, owner)
end

local function QueueRefresh(tooltip)
    local record = refreshes[tooltip]
    if (not record) or record.queued or record.count >= MAX_REFRESHES then
        return
    end
    record.queued = true
    record.count = record.count + 1
    C_Timer.After(REFRESH_DELAY, function()
        record.queued = false
        if refreshes[tooltip] == record then
            Refresh(tooltip)
        end
    end)
end

local function RefreshAll()
    for tooltip in pairs(refreshes) do
        Refresh(tooltip)
    end
end

local function FinishBuild(tooltip)
    building = false
    if Verdicts.SawPawnNotReady() then
        QueueRefresh(tooltip)
    end
end

local function WrapRebuild(tooltip)
    local rebuild = tooltip._Rebuild
    if type(rebuild) ~= "function" or wrappedRebuilds[rebuild] then
        return
    end
    local function Rebuild(self)
        -- The titles of a giver's quests are made when the tooltip is shown, not when it is rebuilt,
        -- and the chain marker on them depends on Shift, so a Shift change shows the tooltip again.
        -- Questie has hidden the tooltip for the rebuild, which Refresh would take for a closed one.
        local icon = self._owner
        if IsShiftKeyDown() ~= shiftAtShow[self] and icon and icon.data and icon.data == self._showData then
            Reshow(self, icon, self._showOwner)
            return
        end
        StartBuild()
        xpcall(function() rebuild(self) end, CallErrorHandler)
        FinishBuild(self)
    end
    wrappedRebuilds[Rebuild] = true
    tooltip._Rebuild = Rebuild
end

---Wraps Questie's map tooltip functions. Runs once, when Questie reports it is ready.
function QuestieTooltip.Install()
    QuestieDB = QuestieLoader:ImportModule("QuestieDB")
    QuestieLib = QuestieLoader:ImportModule("QuestieLib")
    QuestieCorrections = QuestieLoader:ImportModule("QuestieCorrections")
    QuestieFrame = QuestieLoader:ImportModule("QuestieFrame")
    MapIconTooltip = QuestieLoader:ImportModule("MapIconTooltip")
    local missing = ns.FindMissing({
        { MapIconTooltip, "ShowOnTooltip", "MapIconTooltip.ShowOnTooltip" },
        { QuestieLib, "GetColoredQuestName", "QuestieLib.GetColoredQuestName" },
        { QuestieDB, "GetNextQuestInChain", "QuestieDB.GetNextQuestInChain" },
        { QuestieDB, "QueryQuestSingle", "QuestieDB.QueryQuestSingle" },
        { QuestieDB, "IsDoableVerbose", "QuestieDB.IsDoableVerbose" },
        { QuestieDB, "DoableStates", "QuestieDB.DoableStates" },
        { QuestieCorrections, "hiddenQuests", "QuestieCorrections.hiddenQuests" },
        { QuestieFrame, "ResetHoverHighlights", "QuestieFrame.ResetHoverHighlights" },
        { Questie.db, "profile", "Questie.db.profile" },
    })
    if missing then
        ns.Print(L.ERROR_MAP_TOOLTIP_CHANGED:format(missing))
        return
    end

    local showOnTooltip = MapIconTooltip.ShowOnTooltip
    MapIconTooltip.ShowOnTooltip = function(icon, tooltip, owner, icons)
        if not refreshing then
            refreshes[tooltip] = { count = 0, queued = false }
        end
        shiftAtShow[tooltip] = IsShiftKeyDown()
        StartBuild()
        xpcall(function() showOnTooltip(icon, tooltip, owner, icons) end, CallErrorHandler)
        FinishBuild(tooltip)
        WrapRebuild(tooltip)
    end

    local getColoredQuestName = QuestieLib.GetColoredQuestName
    QuestieLib.GetColoredQuestName = function(self, questId, showLevel, showState, showId)
        local name = getColoredQuestName(self, questId, showLevel, showState, showId)
        if not building then
            return name
        end
        local suffix
        xpcall(function() suffix = TitleSuffix(questId, showState) end, CallErrorHandler)
        return suffix and (name .. suffix) or name
    end

    Verdicts.AddLoadListener(RefreshAll)
end
