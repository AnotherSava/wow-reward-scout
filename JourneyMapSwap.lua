local _, ns = ...
local L = ns.L

-- Closes Questie's Journey window when Questie opens the world map. Questie keeps the Journey above
-- the map (strata FULLSCREEN_DIALOG, so that it shows over the maximized map), so Show on Map and
-- the tracker's map links open the map behind it. With MapFit the map is then hidden entirely.
local JourneyMapSwap = {}
ns.JourneyMapSwap = JourneyMapSwap

local JourneyWindow

local function CloseForMap()
    if ns.Settings.Get().closeJourneyForMap and WorldMapFrame:IsShown() and JourneyWindow.IsShown() then
        JourneyWindow.Hide()
    end
end

---Hooks Questie's way of opening the map. Runs once, when Questie reports it is ready.
function JourneyMapSwap.Install()
    local QuestieCompat = QuestieLoader:ImportModule("QuestieCompat")
    JourneyWindow = QuestieLoader:ImportModule("JourneyWindow")
    local missing = ns.FindMissing({
        { QuestieCompat, "OpenWorldMap", "QuestieCompat.OpenWorldMap" },
        { JourneyWindow, "Hide", "JourneyWindow.Hide" },
        { JourneyWindow, "IsShown", "JourneyWindow.IsShown" },
    })
    if missing then
        ns.Print(L.ERROR_JOURNEY_MAP_CHANGED:format(missing))
        return
    end

    -- Every map Questie opens goes through OpenWorldMap. Whether the map is shown is checked on the
    -- next frame: C_Map.OpenWorldMap opens it through the WORLD_MAP_OPEN event.
    hooksecurefunc(QuestieCompat, "OpenWorldMap", function()
        C_Timer.After(0, CloseForMap)
    end)
end
