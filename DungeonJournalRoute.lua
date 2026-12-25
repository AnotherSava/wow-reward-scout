local _, ns = ...
local L = ns.L

-- Adds a Plan journey button, for Shortest Path Forever, right of the Show on Map and Show Turn-in
-- buttons on a quest's page in Dungeon Journal (ForeverDungeonJournal), which plans a journey to the
-- place that button shows on the map, and closes Dungeon Journal once Shortest Path takes it. A
-- dungeon page's header gets one too, after its Route button, that plans a journey to the entrance.
--
-- Dungeon Journal has no API, so this reads its frame: the two quest-page map buttons are fields of
-- its main frame, created at PLAYER_LOGIN (CreateMainFrame in its Core/Journal.lua). Each time it
-- fills a quest page it sets a button's place and calls its Show, and the place is read the way the
-- button's own click reads it (QuestMapButtonOpenMap there). The header button reads the selected
-- dungeon's entrance from FDJ.DB and FDJ.GetSelectedDungeon, and is laid out from hooks on the
-- header's location, LFG and Route buttons and its Map, Bosses and Quests tabs, which every page
-- shows or hides in turn (RefreshAll and UpdateDungeonHeaderTabs there).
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

---@return boolean enabled Whether the setting is on and Shortest Path is loaded
local function IsEnabled()
    return ns.Settings.Get().dungeonJournalRoute and ns.ShortestPath.GetAPI() ~= nil
end

---@return table? place The place, when it is a table with coordinates
local function AsPlace(place)
    if type(place) == "table" and type(place.mapID) == "number" and type(place.x) == "number"
        and type(place.y) == "number" then
        return place
    end
    return nil
end

---@return table? place The place a Dungeon Journal map button shows, when it has coordinates
local function GetPlace(mapButton)
    return AsPlace(mapButton.prereqLocation
        or (mapButton.quest and FDJ.QUEST_START_MAPS and FDJ.QUEST_START_MAPS[mapButton.quest.id]))
end

---Plans a journey to the place, named for the journey and for the error when there is no place.
local function PlanJourneyTo(place, name)
    if not place then
        ns.Print(L.ERROR_DUNGEON_JOURNAL_NO_PLACE:format(tostring(name)))
        return
    end
    -- The journey shows on the map and the tracker, which Dungeon Journal's window covers.
    if ns.ShortestPath.Navigate(place.mapID, place.x, place.y, tostring(name)) then
        ForeverDungeonJournalFrame:Hide()
    end
end

local function PlanJourney(mapButton)
    local place = GetPlace(mapButton)
    -- Dungeon Journal's labels read "who — where", and its translated copy of a place
    -- (FDJ.LocalizeMapLocation) drops targetName, so the label's first part names the stop then.
    local name = place and (place.targetName or (place.label and place.label:match("^(.-) \226\128\148 "))
        or place.label)
    PlanJourneyTo(place, name or mapButton.fdjQuestTitle or mapButton:GetText())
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
    ns.ShortestPath.AddTooltip(button)
    -- A child of the map button, so Dungeon Journal hiding that button hides this one too. Dungeon
    -- Journal sizes and places the map button before it calls Show.
    hooksecurefunc(mapButton, "Show", function()
        local shown = IsEnabled() and GetPlace(mapButton) ~= nil
        if shown then
            Layout(button, mapButton)
        end
        button:SetShown(shown)
    end)
    button:Hide()
end

-- The dungeon page's header row, from CreateMainFrame and UpdateDungeonHeaderTabs in Dungeon
-- Journal's Core/Journal.lua: its Route button's height and narrowest width, the gap it leaves
-- after the button it follows, and its icon's size and inset.
local HEADER_BUTTON_HEIGHT = 30
local HEADER_MIN_WIDTH = 96
local HEADER_GAP = 3
local HEADER_ICON_SIZE = 23
local HEADER_ICON_INSET = 5

---@return table? entrance Where the dungeon on the page is entered, when Dungeon Journal knows it
local function GetEntrance()
    local dungeon = FDJ.DB[FDJ.GetSelectedDungeon()]
    return AsPlace(dungeon and dungeon.entrance)
end

---@return Frame follows The header button the Plan journey button goes right of: Route, else the
---LFG button when it sits beside the location button rather than under it, else the location button.
local function HeaderButtonBefore(journal)
    if journal.dungeonRouteButton:IsShown() then
        return journal.dungeonRouteButton
    end
    local lfg = journal.lfgButton
    if lfg and lfg:IsShown() and lfg:GetPoint(1) == "LEFT" then
        return lfg
    end
    return journal.dungeonLocationButton
end

---@return Frame[] tabs The header's tabs at its right, leftmost first
local function HeaderTabs(journal)
    return { journal.mapTab, journal.bossesTab, journal.questsTab }
end

---@return number? left The left edge of the leftmost tab at the header's right, when it is on screen
local function TabsLeft(journal)
    for _, tab in ipairs(HeaderTabs(journal)) do
        if tab and tab:IsShown() and tab:GetLeft() then
            return tab:GetLeft()
        end
    end
    return nil
end

---Shows the header's Plan journey button where the page has an entrance to plan to, with its label
---when the row has room for it before the tabs and only the icon otherwise.
local function UpdateHeaderButton(button, journal)
    local shown = IsEnabled() and journal.dungeonLocationButton:IsShown() and GetEntrance() ~= nil
    button:SetShown(shown)
    if not shown then
        return
    end
    local before = HeaderButtonBefore(journal)
    button:ClearAllPoints()
    button:SetPoint("LEFT", before, "RIGHT", HEADER_GAP, 0)
    button:SetText(L.ROUTE_BUTTON)
    local label = button:GetFontString()
    local textWidth = label and label:GetStringWidth() or 0
    local width = math.max(HEADER_MIN_WIDTH, math.ceil(textWidth + 2 * (HEADER_ICON_SIZE + HEADER_ICON_INSET)))
    local left, tabsLeft = before:GetRight(), TabsLeft(journal)
    if left and tabsLeft and left + HEADER_GAP + width > tabsLeft then
        button:SetText("")
        button:SetWidth(HEADER_BUTTON_HEIGHT)
        button.icon:ClearAllPoints()
        button.icon:SetPoint("CENTER")
    else
        button:SetWidth(width)
        button.icon:ClearAllPoints()
        button.icon:SetPoint("LEFT", HEADER_ICON_INSET, 0)
    end
end

local function PlanJourneyToEntrance(journal)
    local entrance = GetEntrance()
    PlanJourneyTo(entrance, journal.dungeonTitle:GetText() or entrance and entrance.label)
end

---Adds a Plan journey button to a dungeon page's header, after Dungeon Journal's Route button, that
---plans a journey to the dungeon's entrance, the place its location button shows on the map.
local function AddHeaderButton(journal)
    local button = CreateFrame("Button", nil, journal.dungeonLocationButton:GetParent(), "UIPanelButtonTemplate")
    if FDJ.OwnFonts then
        FDJ.OwnFonts(button)
    end
    button:SetHeight(HEADER_BUTTON_HEIGHT)
    button:SetFrameLevel(journal.dungeonRouteButton:GetFrameLevel())
    local label = button:GetFontString()
    if label then
        -- Dungeon Journal's Route button colours its label this way.
        label:SetTextColor(1.00, 0.82, 0.27)
    end
    button.icon = button:CreateTexture(nil, "OVERLAY")
    button.icon:SetSize(HEADER_ICON_SIZE, HEADER_ICON_SIZE)
    button.icon:SetTexture(ns.ShortestPath.ICON)
    button:SetScript("OnClick", function()
        PlanJourneyToEntrance(journal)
    end)
    ns.ShortestPath.AddTooltip(button)
    button:Hide()
    local function Update()
        UpdateHeaderButton(button, journal)
    end
    -- Each dungeon page sets the location, LFG and Route buttons' visibility in turn, then the tabs'
    -- (UpdateDungeonHeaderTabs), which can hide Route again and decide whether the Map tab, the
    -- leftmost the label must fit before, is shown, so each change lays the button out anew. The
    -- header showing covers a page filled while the window was hidden, when nothing had a width.
    -- The LFG button exists only when Dungeon Journal's LFG module is loaded.
    local follows = HeaderTabs(journal)
    table.insert(follows, journal.dungeonLocationButton)
    table.insert(follows, journal.dungeonRouteButton)
    table.insert(follows, journal.lfgButton)
    for _, follow in pairs(follows) do
        for _, method in ipairs({ "Show", "Hide", "SetShown" }) do
            hooksecurefunc(follow, method, Update)
        end
    end
    journal.dungeonLocationButton:GetParent():HookScript("OnShow", Update)
end

local function Install()
    FDJ = ForeverDungeonJournal_NS
    local journal = ForeverDungeonJournalFrame
    local missing = ns.FindMissing({
        { FDJ, "QUEST_START_MAPS", "ForeverDungeonJournal_NS.QUEST_START_MAPS" },
        { FDJ, "DB", "ForeverDungeonJournal_NS.DB" },
        { FDJ, "GetSelectedDungeon", "ForeverDungeonJournal_NS.GetSelectedDungeon" },
        { journal, "questMapButton", "ForeverDungeonJournalFrame.questMapButton" },
        { journal, "questTurninMapButton", "ForeverDungeonJournalFrame.questTurninMapButton" },
        { journal, "dungeonTitle", "ForeverDungeonJournalFrame.dungeonTitle" },
        { journal, "dungeonLocationButton", "ForeverDungeonJournalFrame.dungeonLocationButton" },
        { journal, "dungeonRouteButton", "ForeverDungeonJournalFrame.dungeonRouteButton" },
    })
    if missing then
        ns.Print(L.ERROR_DUNGEON_JOURNAL_CHANGED:format(missing))
        return
    end
    AddButton(journal.questMapButton)
    AddButton(journal.questTurninMapButton)
    AddHeaderButton(journal)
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
