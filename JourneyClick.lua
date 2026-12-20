local _, ns = ...
local L = ns.L

-- Alt+clicking a quest's icon on the map or minimap opens the quest's page in Questie's Journey
-- window. Questie's own click handler (_QuestieFrame.OnClick in its QuestieFrame.lua) does nothing
-- on Alt: a plain click switches the map, Shift hides an available quest, Ctrl sets a TomTom
-- waypoint, and a click while typing in chat links the quest.
local JourneyClick = {}
ns.JourneyClick = JourneyClick

local QuestieJourney, JourneyWindow

local hooked = setmetatable({}, { __mode = "k" })

local function OnIconClick(icon, button)
    if button ~= "LeftButton" or not ns.Settings.Get().altClickJourney then
        return
    end
    if not IsAltKeyDown() or IsShiftKeyDown() or IsControlKeyDown() or ChatFrameUtil.GetActiveWindow() then
        return
    end
    local data = icon.data
    -- Icons of quests carry QuestData, and Id is then the quest's; others, like an NPC the Journey
    -- put on the map, have no quest to open.
    if not (data and data.QuestData and data.Id) then
        return
    end
    -- OpenLink only changes what the window shows, so the window is opened first. OpenTab refuses in
    -- combat and while Questie loads, and prints why itself.
    if QuestieJourney.OpenTab() then
        JourneyWindow.OpenLink("quest", data.Id)
    end
end

local function Hook(icon)
    if not hooked[icon] then
        hooked[icon] = true
        icon:HookScript("OnClick", OnIconClick)
    end
end

---Hooks the clicks of Questie's map icons. Runs once, when Questie reports it is ready.
function JourneyClick.Install()
    local QuestieFrame = QuestieLoader:ImportModule("QuestieFrame")
    QuestieJourney = QuestieLoader:ImportModule("QuestieJourney")
    JourneyWindow = QuestieLoader:ImportModule("JourneyWindow")
    local missing = ns.FindMissing({
        { QuestieFrame, "CreateIconFrame", "QuestieFrame.CreateIconFrame" },
        { QuestieJourney, "OpenTab", "QuestieJourney.OpenTab" },
        { JourneyWindow, "OpenLink", "JourneyWindow.OpenLink" },
    })
    if missing then
        ns.Print(L.ERROR_JOURNEY_CLICK_CHANGED:format(missing))
        return
    end

    -- Questie names its icons QuestieFrame1 onward, without gaps, as it creates them.
    local index = 1
    while _G["QuestieFrame" .. index] do
        Hook(_G["QuestieFrame" .. index])
        index = index + 1
    end
    local createIconFrame = QuestieFrame.CreateIconFrame
    QuestieFrame.CreateIconFrame = function(...)
        local icon = createIconFrame(...)
        Hook(icon)
        return icon
    end
end
