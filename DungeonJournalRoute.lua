local _, ns = ...
local L = ns.L

-- Adds a Plan journey button, for Shortest Path Forever, right of the Show on Map and Show Turn-in
-- buttons on a quest's page in Dungeon Journal (ForeverDungeonJournal), which plans a journey to the
-- place that button shows on the map.
--
-- Dungeon Journal has no API, so this reads its frame: the two buttons are fields of its main frame,
-- created at PLAYER_LOGIN (CreateMainFrame in its Core/Journal.lua). Each time it fills a quest page
-- it sets a button's place and calls its Show, and the place is read the way the button's own click
-- reads it (QuestMapButtonOpenMap there).
local DungeonJournalRoute = {}
ns.DungeonJournalRoute = DungeonJournalRoute

-- Dungeon Journal's own button sizes, from UpdateQuestActionButtonSizes in its Core/Journal.lua: the
-- height, the narrowest width, the padding around a label, and the gap between buttons in a row.
local BUTTON_HEIGHT = 24
local MIN_WIDTH = 96
local LABEL_PADDING = 24
local GAP = 8
-- The square button with only the Shortest Path icon, for a row with no room for the label.
local ICON_SIZE = 16

local FDJ

---@return table? place The place a Dungeon Journal map button shows, when it has coordinates
local function GetPlace(mapButton)
    local place = mapButton.prereqLocation
        or (mapButton.quest and FDJ.QUEST_START_MAPS and FDJ.QUEST_START_MAPS[mapButton.quest.id])
    if type(place) == "table" and type(place.mapID) == "number" and type(place.x) == "number"
        and type(place.y) == "number" then
        return place
    end
    return nil
end

local function PlanJourney(mapButton)
    local place = GetPlace(mapButton)
    if not place then
        ns.Print(L.ERROR_DUNGEON_JOURNAL_NO_PLACE:format(tostring(mapButton.fdjQuestTitle or mapButton:GetText())))
        return
    end
    -- Dungeon Journal's labels read "who — where", and its translated copy of a place
    -- (FDJ.LocalizeMapLocation) drops targetName, so the label's first part names the stop then.
    local name = place.targetName or (place.label and place.label:match("^(.-) \226\128\148 "))
        or place.label or mapButton.fdjQuestTitle
    -- The journey shows on the map and the tracker, which Dungeon Journal's window covers.
    if ns.ShortestPath.Navigate(place.mapID, place.x, place.y, tostring(name)) then
        ForeverDungeonJournalFrame:Hide()
    end
end

---@return number? left How far the map button's left edge is from the quest page's, for the two
---places Dungeon Journal puts it: at the page's left, or right of its Show quest chain button.
local function LeftOf(mapButton, page)
    local _, relativeTo, relativePoint, x = mapButton:GetPoint(1)
    if relativeTo == page and relativePoint == "TOPLEFT" then
        return x
    end
    if relativeTo and relativePoint == "RIGHT" and relativeTo:GetParent() == page then
        local chainLeft = LeftOf(relativeTo, page)
        return chainLeft and chainLeft + relativeTo:GetWidth() + x
    end
    return nil
end

---Gives the button the Plan journey label when the row has room for it beside the map button, and
---only the icon otherwise: a quest with a chain has its Show quest chain button in the same row.
local function Layout(button, mapButton)
    button:SetText(L.ROUTE_BUTTON)
    local label = button:GetFontString()
    local width = math.max(MIN_WIDTH, math.ceil((label and label:GetStringWidth() or 0) + LABEL_PADDING))
    local page = mapButton:GetParent()
    local left = LeftOf(mapButton, page)
    if left and left + mapButton:GetWidth() + GAP + width <= page:GetWidth() then
        button:SetWidth(width)
        button.icon:Hide()
    else
        button:SetText("")
        button:SetWidth(BUTTON_HEIGHT)
        button.icon:Show()
    end
end

local function AddButton(mapButton)
    local button = CreateFrame("Button", nil, mapButton, "UIPanelButtonTemplate")
    if FDJ.OwnFonts then
        FDJ.OwnFonts(button)
    end
    button:SetHeight(BUTTON_HEIGHT)
    button:SetPoint("LEFT", mapButton, "RIGHT", GAP, 0)
    button.icon = button:CreateTexture(nil, "OVERLAY")
    button.icon:SetPoint("CENTER")
    button.icon:SetSize(ICON_SIZE, ICON_SIZE)
    button.icon:SetTexture(ns.ShortestPath.ICON)
    button:SetScript("OnClick", function()
        PlanJourney(mapButton)
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L.ROUTE_TOOLTIP, 1, 1, 1)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    -- A child of the map button, so Dungeon Journal hiding that button hides this one too. Dungeon
    -- Journal sizes and places the map button before it calls Show.
    hooksecurefunc(mapButton, "Show", function()
        local shown = ns.Settings.Get().dungeonJournalRoute and ns.ShortestPath.GetAPI() ~= nil
            and GetPlace(mapButton) ~= nil
        if shown then
            Layout(button, mapButton)
        end
        button:SetShown(shown)
    end)
    button:Hide()
end

local function Install()
    FDJ = ForeverDungeonJournal_NS
    local journal = ForeverDungeonJournalFrame
    local missing = ns.FindMissing({
        { FDJ, "QUEST_START_MAPS", "ForeverDungeonJournal_NS.QUEST_START_MAPS" },
        { journal, "questMapButton", "ForeverDungeonJournalFrame.questMapButton" },
        { journal, "questTurninMapButton", "ForeverDungeonJournalFrame.questTurninMapButton" },
    })
    if missing then
        ns.Print(L.ERROR_DUNGEON_JOURNAL_CHANGED:format(missing))
        return
    end
    AddButton(journal.questMapButton)
    AddButton(journal.questTurninMapButton)
end

---Adds the buttons once Dungeon Journal has built its window. Runs once, on the add-on's own
---ADDON_LOADED, when Dungeon Journal is loaded.
function DungeonJournalRoute.Install()
    local waiter = CreateFrame("Frame")
    waiter:RegisterEvent("PLAYER_LOGIN")
    waiter:SetScript("OnEvent", function(self)
        self:UnregisterEvent("PLAYER_LOGIN")
        -- Dungeon Journal builds its window in its own PLAYER_LOGIN handler, and the game does not
        -- promise which add-on's handler runs first; the next frame comes after both.
        C_Timer.After(0, Install)
    end)
end
