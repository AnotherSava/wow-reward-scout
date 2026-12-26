local _, ns = ...
local L = ns.L

-- Adds a Shortest Path Forever button next to each Show on Map of a place on the Journey's pages.
-- It plans a journey to the nearest spawn, as Shift+clicking the world map does, and closes the
-- Journey once Shortest Path takes it. These of Questie's rows get it:
-- - an entity row with a small map, such as who starts and ends a quest under its Where: left of the
--   map, or below it where the row's name and text leave no room;
-- - a step row with a small map, such as who drops an item on the item's page, and a zone under
--   Where on the page of an NPC or object that spawns in several: left of the map, or at the right
--   edge of the zone, with the row's name and tag moved left to make room;
-- - the entity row at the top of an NPC's or object's own page, whose Show Map becomes the small map
--   of the rows above (the option journeyPageMapButton): beside it as there. With the option off it
--   keeps Blizzard's Show Map, and the button goes left of it, or below its map where the text
--   leaves no room;
-- - a quest page's status line, with Show Map, only when nobody under the page's Where has the button:
--   left of it, where the status leaves room, and always in JourneyChain's column, which keeps the
--   room free.
-- The footer of the pages of NPCs, objects, items and quests gets a Plan journey button as well,
-- after Questie's own: to the nearest spawn of the NPC or object, of any source of the item, or of
-- whom the quest's TomTom leads to.
--
-- Questie has no hook for its rows, so this reads which NPC or object a linked row stands for from
-- JourneyLinkTargets, and what a page is about from the functions that list its rows, and adds the
-- button to the row's frame as the scroll box of each details pane fills it (JourneyDetails.Create).
local JourneyRoute = {}
ns.JourneyRoute = JourneyRoute

-- Questie's sizes, from its JourneyDetails.lua: the small map's icon and the button around it
-- (_CreateAction), how far that is from the row's right edge, and the room left of the row's edge
-- that the row's text keeps clear of (_GetRightWidth, and the step row's Update); where a step's
-- name starts (STEP_TEXT_X), and the map image at the right end of Show Map (MAP_WIDTH).
local ACTION_SIZE = 20
local BUTTON_WIDTH, BUTTON_HEIGHT = ACTION_SIZE + 8, ACTION_SIZE + 4
local EDGE = 2
local ACTION_ROOM = ACTION_SIZE + 14
local STEP_TEXT_X = 26
local MAP_WIDTH = 48
local SHOW_MAP_GAP = 2 -- Between this button and the text of Show Map
local TEXT_GAP = 4 -- Kept between the row's text and this button
-- How far this button reaches into the text, past the room Questie keeps for its own button: left
-- of the small map, and left of Show Map.
local INTO_TEXT_BESIDE_ACTION = EDGE + 2 * BUTTON_WIDTH - ACTION_ROOM + TEXT_GAP
local INTO_TEXT_BESIDE_SHOW_MAP = EDGE + SHOW_MAP_GAP + BUTTON_WIDTH + TEXT_GAP
local TITLE_FONT, TEXT_FONT = "GameFontNormal", "GameFontHighlight"

local QuestieDB, DistanceUtils, JourneyWindow, JourneyQuestCategories, ZoneDB, l10n
local installed = false

-- What the rows that are no link lead to, noted as their page's rows are listed: Row -> target. A
-- target is `kind` "npc" or "object" with `id`, and `zoneId` for a zone under Where; or `kind`
-- "quest" with `quest`.
local pageTargets = setmetatable({}, { __mode = "k" })

---@return boolean on Whether the Journey gets the buttons now.
local function IsOn()
    return ns.Settings.Get().journeyRoute and ns.ShortestPath.GetAPI() ~= nil
end

-- Go plans the journey and closes the Journey once Shortest Path takes it: the journey shows on the
-- map and the tracker, which the Journey window covers.
local function Go(spawn, zoneId, name)
    if ns.ShortestPath.NavigateToSpawn(spawn, zoneId, name) then
        JourneyWindow.Hide()
    end
end

local function GetEntity(kind, id)
    if kind == "npc" then
        return QuestieDB:GetNPC(id)
    end
    return QuestieDB:GetObject(id)
end

---@return table? spawn
---@return number? zoneId
---@return string name
---@return number? distance
local function NearestSpawn(target)
    local entity = GetEntity(target.kind, target.id)
    local spawns = entity and entity.spawns
    if spawns and target.zoneId then
        spawns = { [target.zoneId] = spawns[target.zoneId] }
    end
    local spawn, zoneId, distance
    if spawns then
        spawn, zoneId, distance = DistanceUtils.GetNearestSpawn(spawns)
    end
    return spawn, zoneId, entity and entity.name or tostring(target.id), distance
end

---The nearest spawn of any of the NPCs and objects, or the first one's name when none has one.
local function NearestOf(targets)
    local best, firstName
    for _, target in ipairs(targets) do
        local spawn, zoneId, name, distance = NearestSpawn(target)
        firstName = firstName or name
        if spawn and (best == nil or distance < best.distance) then
            best = { spawn = spawn, zoneId = zoneId, name = name, distance = distance }
        end
    end
    if best then
        return best.spawn, best.zoneId, best.name
    end
    return nil, nil, firstName
end

---Whom the quest page's TomTom leads to (_GetWayToTarget in Questie's JourneyQuestDetails.lua): who
---ends the quest while it is in the log, else who starts it, or the other when nobody of those has a
---place. Of several, the nearest.
local function PersonPlace(quest)
    local first, second = quest.Starts, quest.Finisher
    if JourneyQuestCategories.Get(quest.Id) == "log" then
        first, second = second, first
    end
    local spawn, zoneId, name
    if first then
        spawn, zoneId, name = DistanceUtils.GetNearestFinisherOrStarter(first)
    end
    if not spawn and second then
        spawn, zoneId, name = DistanceUtils.GetNearestFinisherOrStarter(second)
    end
    return spawn, zoneId, name or quest.name or tostring(quest.Id)
end

---Where the status line's Show Map leads (_GetQuestMap there): while the quest is in the log, its
---nearest unfinished objective, or who ends it once it is done; before, who starts it.
local function QuestPlace(quest)
    if JourneyQuestCategories.Get(quest.Id) == "log" then
        local spawn, zoneId, name = DistanceUtils.GetNearestSpawnForQuest(quest)
        if spawn then
            return spawn, zoneId, name or quest.name or tostring(quest.Id)
        end
    end
    return PersonPlace(quest)
end

local function PlanJourney(target)
    if target.kind == "quest" then
        Go(QuestPlace(target.quest))
    else
        local spawn, zoneId, name = NearestSpawn(target)
        Go(spawn, zoneId, name)
    end
end

local function CreateButton(part)
    local button = CreateFrame("Button", nil, part)
    button:SetSize(BUTTON_WIDTH, BUTTON_HEIGHT)
    button:SetFrameLevel(part:GetFrameLevel() + 2)
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("CENTER")
    icon:SetSize(ACTION_SIZE, ACTION_SIZE)
    icon:SetTexture(ns.ShortestPath.ICON)
    button:SetHighlightAtlas("Options_List_Hover")
    button:SetScript("OnClick", function(self)
        PlanJourney(self.target)
    end)
    ns.ShortestPath.AddTooltip(button)
    part.RewardScoutRoute = button
    return button
end

---@return boolean fits Whether the lines beside the buttons leave room for this one, which reaches
---`into` the row's text: the name and the first line of text, or the first two lines without a name.
local function FitsLeft(part, data, into)
    local room = part.Text:GetWidth() - into
    local lines = { strsplit("\n", data.text or "") }
    if data.title then
        return ns.TextWidth(data.title, TITLE_FONT) <= room and ns.TextWidth(lines[1], TEXT_FONT) <= room
    end
    return ns.TextWidth(lines[1], TEXT_FONT) <= room and ns.TextWidth(lines[2] or "", TEXT_FONT) <= room
end

-- Each Place function puts the button into a row whose parts Questie has placed, and returns false
-- when the row has no room for it.

-- An entity row's small map is at its top right corner. Only a row as tall as its picture gets this
-- button, which leaves room for it below the map when the text leaves none beside it.
local function PlaceBesideAction(button, part, data)
    if FitsLeft(part, data, INTO_TEXT_BESIDE_ACTION) then
        button:SetPoint("TOPRIGHT", part, "TOPRIGHT", -(EDGE + BUTTON_WIDTH), -EDGE)
    else
        button:SetPoint("TOPRIGHT", part, "TOPRIGHT", -EDGE, -(EDGE + BUTTON_HEIGHT + EDGE))
    end
    return true
end

-- Show Map is at the top right corner of the entity row of an NPC's or object's page, its text left
-- of its map. Below, the button is centered under the map.
local function PlaceBesideShowMap(button, part, data)
    if FitsLeft(part, data, INTO_TEXT_BESIDE_SHOW_MAP) then
        button:SetPoint("RIGHT", part.ShowMap, "LEFT", -SHOW_MAP_GAP, 0)
    else
        button:SetPoint("TOP", part.ShowMap, "BOTTOMRIGHT", -MAP_WIDTH / 2, 0)
    end
    return true
end

-- Questie's status line is one row as high as Show Map, so the button goes left of it only while the
-- status is one line that leaves the room.
local function PlaceBesideStatus(button, part, data)
    local text = data.text or ""
    if text:find("\n") or ns.TextWidth(text, TEXT_FONT) > part.Text:GetWidth() - INTO_TEXT_BESIDE_SHOW_MAP then
        return false
    end
    button:SetPoint("RIGHT", part.ShowMap, "LEFT", -SHOW_MAP_GAP, 0)
    return true
end

-- JourneyChain's column keeps the room free left of Show Map (RoomBesideShowMap).
local function PlaceBesideChainStatus(button, part)
    button:SetPoint("RIGHT", part.ShowMap, "LEFT", -SHOW_MAP_GAP, 0)
    return true
end

-- A step row is one line, with its small map at its right edge, if it has one. The button goes left
-- of the map, or at the right edge, and the name and tag move left of it, as the step's own Update in
-- Questie's JourneyDetails.lua places them left of the map: the tag shows only while all of the name
-- fits next to it.
local function PlaceInStep(button, part, data)
    local actionWidth = data.action and BUTTON_WIDTH or 0
    button:SetPoint("RIGHT", part.Button, "RIGHT", -(EDGE + actionWidth), 0)
    local right = ACTION_ROOM + actionWidth
    local tagSpace = data.tag and part.Note:GetUnboundedStringWidth() + 8 or 0
    local showsTag = tagSpace > 0
        and part.Text:GetUnboundedStringWidth() + tagSpace <= part:GetWidth() - STEP_TEXT_X - right
    part.Note:SetShown(showsTag)
    part.Note:SetPoint("RIGHT", part.Button, "RIGHT", 2 - right, 0)
    part.Text:SetPoint("RIGHT", part.Button, "RIGHT", -right - (showsTag and tagSpace or 0), 0)
    return true
end

local function IsPlace(target)
    return target ~= nil and (target.kind == "npc" or target.kind == "object")
end

---@return table? target What a row's Show on Map shows, when it is a place, or a quest's.
---@return function? place How the button goes into the row.
local function Find(data)
    local target, place
    if data.action and data.type == "entity" and (data.npcId or data.icon or data.badges) then
        target, place = ns.JourneyLinkTargets.Get(data) or pageTargets[data], PlaceBesideAction
        target = IsPlace(target) and target or nil
    elseif data.action and data.type == "step" then
        target, place = ns.JourneyLinkTargets.Get(data), PlaceInStep
        target = IsPlace(target) and target or nil
    elseif data.onShowMap and data.type == "entity" then
        target, place = pageTargets[data], PlaceBesideShowMap
    elseif data.onShowMap and data.type == "status" then
        target, place = pageTargets[data], PlaceBesideStatus
    elseif data.onShowMap and data.type == ns.JourneyChain.TOP_ROW then
        target, place = pageTargets[data], PlaceBesideChainStatus
    elseif data.onClick and data.type == "step" then
        target, place = pageTargets[data], PlaceInStep
    end
    if target then
        return target, place
    end
    return nil, nil
end

-- Runs after Questie has filled the row and the scroll box has laid it out, so the row's own parts
-- have their places and sizes (ScrollUtil.AddInitializedFrameCallback).
local function OnRowInitialized(_, row, data)
    local part = row.parts and row.parts[data.type]
    if not part then
        return
    end
    local button = part.RewardScoutRoute
    local target, place = Find(data)
    if not (target and IsOn()) then
        if button then
            button:Hide()
        end
        return
    end
    button = button or CreateButton(part)
    button.target = target
    button:ClearAllPoints()
    button:SetShown(place(button, part, data))
end

-- Adds Plan journey to a page's footer, after Questie's own buttons.
local function AddFooterButton(rows, onClick)
    for _, row in ipairs(rows) do
        if row.type == "footer" and type(row.buttons) == "table" then
            table.insert(row.buttons, { text = L.ROUTE_BUTTON, icon = ns.ShortestPath.ICON, onClick = onClick })
            return
        end
    end
end

-- Notes each zone under Where on an NPC's or object's page, which lists every zone it spawns in when
-- there are several (_AddZones in Questie's JourneyEntityDetails.lua), by its name.
local function NoteZones(rows, kind, id)
    local entity = GetEntity(kind, id)
    local spawns = entity and entity.spawns
    if not spawns then
        return
    end
    local where, inWhere, taken = l10n("Where"), false, {}
    for _, row in ipairs(rows) do
        if row.type == "caption" then
            inWhere = row.text == where
        elseif inWhere and row.type == "step" then
            for zoneId in pairs(spawns) do
                if not taken[zoneId] and ZoneDB.GetZoneName(zoneId) == row.text then
                    taken[zoneId] = true
                    pageTargets[row] = { kind = kind, id = id, zoneId = zoneId }
                    break
                end
            end
        end
    end
end

-- The page of an NPC or object (JourneyEntityDetails.GetRows): its entity row at the top, with its
-- Show Map made small, the zones under Where, and the footer, which Questie adds once it spawns
-- somewhere.
local function AddToEntityPage(rows, kind, id)
    for _, row in ipairs(rows) do
        if row.type == "entity" then
            pageTargets[row] = { kind = kind, id = id }
            if row.onShowMap and ns.Settings.Get().journeyPageMapButton then
                -- The small map a quest page shows right of who starts and ends the quest (_AddPerson in
                -- Questie's JourneyQuestDetails.lua), which leaves the text more room than Show Map.
                row.action = { tooltip = l10n("Show on Map"), isOn = true, onClick = row.onShowMap }
                row.onShowMap = nil
            end
            break
        end
    end
    NoteZones(rows, kind, id)
    if IsOn() then
        AddFooterButton(rows, function()
            PlanJourney({ kind = kind, id = id })
        end)
    end
end

-- The page of an item (JourneyItemDetails.GetRows): its footer shows every NPC and object it lists
-- as a source on the map, so the button goes to the nearest of them.
local function AddToItemPage(rows)
    if not IsOn() then
        return
    end
    local targets = {}
    for _, row in ipairs(rows) do
        local target = row.type == "step" and row.action and ns.JourneyLinkTargets.Get(row)
        if IsPlace(target) then
            table.insert(targets, target)
        end
    end
    if #targets > 0 then
        AddFooterButton(rows, function()
            Go(NearestOf(targets))
        end)
    end
end

-- Wraps a function that lists a page's rows, adding this page's buttons after Questie listed them,
-- with what the page is about: the first two arguments. A failure here is reported and leaves the
-- page as Questie made it.
local function AfterRows(getRows, add)
    return function(...)
        local rows = getRows(...)
        local first, second = ...
        if type(rows) == "table" then
            xpcall(function()
                add(rows, first, second)
            end, CallErrorHandler)
        end
        return rows
    end
end

---Notes a quest page's status line and adds Plan journey to its footer. JourneyQuestPage calls it
---once JourneyChain has arranged the page, which can move the status line into the chain's column.
---@param rows table The page's rows
---@param quest table Questie's quest
function JourneyRoute.AddToQuestPage(rows, quest)
    if not installed then
        return
    end
    -- Who starts and ends the quest under its Where get the button by their small maps; a second one
    -- on the status line would only repeat it.
    local whereHasButton = false
    for _, row in ipairs(rows) do
        if row.type == "entity" and Find(row) then
            whereHasButton = true
            break
        end
    end
    if not whereHasButton then
        for _, row in ipairs(rows) do
            if row.onShowMap and (row.type == "status" or row.type == ns.JourneyChain.TOP_ROW) then
                pageTargets[row] = { kind = "quest", quest = quest }
                break
            end
        end
    end
    if IsOn() and PersonPlace(quest) then
        AddFooterButton(rows, function()
            Go(PersonPlace(quest))
        end)
    end
end

---@return number room What JourneyChain's column keeps free left of its Show Map for this button.
function JourneyRoute.RoomBesideShowMap(data)
    if pageTargets[data] and IsOn() then
        return SHOW_MAP_GAP + BUTTON_WIDTH
    end
    return 0
end

---Hooks the Journey's rows. Runs once, when Questie reports it is ready, before the Journey window is
---first opened.
function JourneyRoute.Install()
    local JourneyDetails = QuestieLoader:ImportModule("JourneyDetails")
    local JourneyEntityDetails = QuestieLoader:ImportModule("JourneyEntityDetails")
    local JourneyItemDetails = QuestieLoader:ImportModule("JourneyItemDetails")
    QuestieDB = QuestieLoader:ImportModule("QuestieDB")
    DistanceUtils = QuestieLoader:ImportModule("DistanceUtils")
    JourneyWindow = QuestieLoader:ImportModule("JourneyWindow")
    JourneyQuestCategories = QuestieLoader:ImportModule("JourneyQuestCategories")
    ZoneDB = QuestieLoader:ImportModule("ZoneDB")
    l10n = QuestieLoader:ImportModule("l10n")
    local missing = ns.FindMissing({
        { JourneyDetails, "Create", "JourneyDetails.Create" },
        { QuestieDB, "GetNPC", "QuestieDB.GetNPC" },
        { QuestieDB, "GetObject", "QuestieDB.GetObject" },
        { DistanceUtils, "GetNearestSpawn", "DistanceUtils.GetNearestSpawn" },
        { JourneyWindow, "Hide", "JourneyWindow.Hide" },
    }) or ns.ShortestPath.InstallSpawns() or ns.JourneyLinkTargets.Install()
    if missing then
        ns.Print(L.ERROR_JOURNEY_ROUTE_CHANGED:format(missing))
        return
    end

    local pageMissing = ns.FindMissing({
        { JourneyEntityDetails, "GetRows", "JourneyEntityDetails.GetRows" },
        { JourneyItemDetails, "GetRows", "JourneyItemDetails.GetRows" },
        { JourneyQuestCategories, "Get", "JourneyQuestCategories.Get" },
        { DistanceUtils, "GetNearestFinisherOrStarter", "DistanceUtils.GetNearestFinisherOrStarter" },
        { DistanceUtils, "GetNearestSpawnForQuest", "DistanceUtils.GetNearestSpawnForQuest" },
        { ZoneDB, "GetZoneName", "ZoneDB.GetZoneName" },
    }) or (type(l10n) ~= "table" and "l10n" or nil)
    if pageMissing then
        ns.Print(L.ERROR_JOURNEY_PAGE_ROUTE_CHANGED:format(pageMissing))
    else
        JourneyEntityDetails.GetRows = AfterRows(JourneyEntityDetails.GetRows, AddToEntityPage)
        JourneyItemDetails.GetRows = AfterRows(JourneyItemDetails.GetRows, AddToItemPage)
        installed = true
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
