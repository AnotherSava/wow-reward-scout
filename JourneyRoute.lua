local addonName, ns = ...
local L = ns.L

-- Adds a Shortest Path Forever button next to the Show on Map button of the NPCs and objects on the
-- Journey's pages, such as who starts and ends a quest under its Where: left of it, or below it where
-- the row's name and text leave no room. It plans a journey to the nearest spawn, as Shift+clicking
-- the world map does.
--
-- Questie has no hook for its rows, so this reads which NPC or object a row stands for from
-- JourneyLinkTargets, and adds the button to the row's frame as the scroll box of each details pane
-- fills it (JourneyDetails.Create).
local JourneyRoute = {}
ns.JourneyRoute = JourneyRoute

local SPF_ICON = "Interface\\AddOns\\ShortestPathForever\\media\\Icon"
-- Questie's Show on Map button of an entity row, from _CreateAction in its JourneyDetails.lua: its
-- icon size, the button around it, and how far it is from the row's top right corner.
local ACTION_SIZE = 20
local BUTTON_WIDTH, BUTTON_HEIGHT = ACTION_SIZE + 8, ACTION_SIZE + 4
local EDGE = 2
-- How far the button left of Questie's reaches into the text, which Questie keeps clear of only its
-- own button (_GetRightWidth in its JourneyDetails.lua), with a gap before the text.
local INTO_TEXT = EDGE + 2 * BUTTON_WIDTH - (ACTION_SIZE + 14) + 4
local TITLE_FONT, TEXT_FONT = "GameFontNormal", "GameFontHighlight"

local QuestieDB, ZoneDB, DistanceUtils

---@return table? api Shortest Path Forever's API, when it is loaded and of a version this knows
local function GetRouteAPI()
    local api = ShortestPathForever and ShortestPathForever.API
    if type(api) == "table" and (api.version == 1 or api.version == 2) and type(api.Navigate) == "function" then
        return api
    end
    return nil
end

local function PlanJourney(target)
    local api = GetRouteAPI()
    local entity
    if target.kind == "npc" then
        entity = QuestieDB:GetNPC(target.id)
    else
        entity = QuestieDB:GetObject(target.id)
    end
    local spawn, zoneId
    if entity and entity.spawns then
        spawn, zoneId = DistanceUtils.GetNearestSpawn(entity.spawns)
    end
    local uiMapId = spawn and ZoneDB:GetUiMapIdByAreaId(zoneId)
    local name = entity and entity.name or tostring(target.id)
    if not (api and uiMapId) then
        ns.Print(L.ERROR_ROUTE_NO_PLACE:format(name))
        return
    end
    local planned, reason = api.Navigate(addonName, uiMapId, spawn[1] / 100, spawn[2] / 100, name)
    if not planned then
        ns.Print(L.ERROR_ROUTE_REFUSED:format(name, tostring(reason or L.ROUTE_NO_REASON)))
    end
end

local function CreateButton(part)
    local button = CreateFrame("Button", nil, part)
    button:SetSize(BUTTON_WIDTH, BUTTON_HEIGHT)
    button:SetFrameLevel(part:GetFrameLevel() + 2)
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("CENTER")
    icon:SetSize(ACTION_SIZE, ACTION_SIZE)
    icon:SetTexture(SPF_ICON)
    button:SetHighlightAtlas("Options_List_Hover")
    button:SetScript("OnClick", function(self)
        PlanJourney(self.target)
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L.ROUTE_TOOLTIP, 1, 1, 1)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    part.RewardScoutRoute = button
    return button
end

---@return boolean fits Whether the lines beside the buttons leave room for this one left of Questie's:
---the name and the first line of text, or the first two lines without a name. Otherwise it goes below.
local function FitsLeft(part, data)
    local room = part.Text:GetWidth() - INTO_TEXT
    local lines = { strsplit("\n", data.text or "") }
    if data.title then
        return ns.TextWidth(data.title, TITLE_FONT) <= room and ns.TextWidth(lines[1], TEXT_FONT) <= room
    end
    return ns.TextWidth(lines[1], TEXT_FONT) <= room and ns.TextWidth(lines[2] or "", TEXT_FONT) <= room
end

local function OnRowInitialized(_, row, data)
    local part = row.parts and row.parts.entity
    local button = part and part.RewardScoutRoute
    -- Only a row with Questie's own button gets this one, and only one as tall as its picture, which
    -- leaves room for it below Questie's button when the text leaves none beside it.
    local target = part and data.type == "entity" and data.action and (data.npcId or data.icon or data.badges)
        and ns.JourneyLinkTargets.Get(data)
    local isPlace = target and (target.kind == "npc" or target.kind == "object")
    if not (isPlace and ns.Settings.Get().journeyRoute and GetRouteAPI()) then
        if button then
            button:Hide()
        end
        return
    end
    button = button or CreateButton(part)
    button.target = target
    button:ClearAllPoints()
    if FitsLeft(part, data) then
        button:SetPoint("TOPRIGHT", part, "TOPRIGHT", -(EDGE + BUTTON_WIDTH), -EDGE)
    else
        button:SetPoint("TOPRIGHT", part, "TOPRIGHT", -EDGE, -(EDGE + BUTTON_HEIGHT + EDGE))
    end
    button:Show()
end

---Hooks the Journey's rows. Runs once, when Questie reports it is ready, before the Journey window is
---first opened.
function JourneyRoute.Install()
    local JourneyDetails = QuestieLoader:ImportModule("JourneyDetails")
    QuestieDB = QuestieLoader:ImportModule("QuestieDB")
    ZoneDB = QuestieLoader:ImportModule("ZoneDB")
    DistanceUtils = QuestieLoader:ImportModule("DistanceUtils")
    local missing = ns.FindMissing({
        { JourneyDetails, "Create", "JourneyDetails.Create" },
        { QuestieDB, "GetNPC", "QuestieDB.GetNPC" },
        { QuestieDB, "GetObject", "QuestieDB.GetObject" },
        { ZoneDB, "GetUiMapIdByAreaId", "ZoneDB.GetUiMapIdByAreaId" },
        { DistanceUtils, "GetNearestSpawn", "DistanceUtils.GetNearestSpawn" },
    }) or ns.JourneyLinkTargets.Install()
    if missing then
        ns.Print(L.ERROR_JOURNEY_ROUTE_CHANGED:format(missing))
        return
    end

    local create = JourneyDetails.Create
    JourneyDetails.Create = function(...)
        local details = create(...)
        if details and details.scrollBox then
            ScrollUtil.AddInitializedFrameCallback(details.scrollBox, OnRowInitialized, JourneyRoute)
        else
            ns.Print(L.ERROR_JOURNEY_ROUTE_CHANGED:format("JourneyDetails scrollBox"))
        end
        return details
    end
end
