local _, ns = ...
local L = ns.L

-- Adds Plan journey, for Shortest Path Forever, to the menu a right-click on a quest in Questie's
-- tracker opens, after its Show on Map. It plans a journey to the place Questie's own Set TomTom
-- Target picks: the nearest spawn of an unfinished objective, or the finisher once the quest is done.
--
-- Questie has no hook for the menu, so this wraps TrackerMenu.GetMenuForQuest (its
-- Modules/Tracker/LinePool/TrackerMenu.lua), which builds the menu each time it opens.
local TrackerRoute = {}
ns.TrackerRoute = TrackerRoute

local TrackerMapEligibility, DistanceUtils, l10n

---Plans the journey from the quest as it is at the click: a menu can stay open while the quest
---changes, as SetQuestTomTomTarget in Questie's TrackerUtils.lua also allows for.
local function PlanJourney(questId, expectedQuest)
    local quest, capabilities = TrackerMapEligibility.RefreshAndGetCapabilities(questId, expectedQuest)
    local spawn, zoneId, name
    if capabilities and capabilities.canNavigateQuest then
        spawn, zoneId, name = DistanceUtils.GetNearestSpawnForQuest(quest)
    end
    ns.ShortestPath.NavigateToSpawn(spawn, zoneId, tostring(name or questId))
end

---@return number? index Where Questie's quest-wide Show on Map is in the menu. Objectives' own Show on
---Map entries are in submenus, so the top level has only this one.
local function FindShowOnMap(menu)
    local text = l10n("Show on Map")
    for index, entry in ipairs(menu) do
        if entry.text == text then
            return index
        end
    end
    return nil
end

---Wraps Questie's quest menu. Runs once, when Questie reports it is ready.
function TrackerRoute.Install()
    local TrackerMenu = QuestieLoader:ImportModule("TrackerMenu")
    TrackerMapEligibility = QuestieLoader:ImportModule("TrackerMapEligibility")
    DistanceUtils = QuestieLoader:ImportModule("DistanceUtils")
    l10n = QuestieLoader:ImportModule("l10n")
    local missing = ns.FindMissing({
        { TrackerMenu, "GetMenuForQuest", "TrackerMenu.GetMenuForQuest" },
        { TrackerMapEligibility, "GetCapabilities", "TrackerMapEligibility.GetCapabilities" },
        { TrackerMapEligibility, "RefreshAndGetCapabilities", "TrackerMapEligibility.RefreshAndGetCapabilities" },
        { DistanceUtils, "GetNearestSpawnForQuest", "DistanceUtils.GetNearestSpawnForQuest" },
    }) or ns.ShortestPath.InstallSpawns()
    if missing or type(l10n) ~= "table" then
        ns.Print(L.ERROR_TRACKER_ROUTE_CHANGED:format(missing or "l10n"))
        return
    end

    local getMenu = TrackerMenu.GetMenuForQuest
    TrackerMenu.GetMenuForQuest = function(self, quest, ...)
        local menu = getMenu(self, quest, ...)
        if type(menu) ~= "table" or not quest or not (ns.Settings.Get().trackerRoute and ns.ShortestPath.GetAPI()) then
            return menu
        end
        -- The same test Questie gives Set TomTom Target, so the entry is there when a place is.
        local capabilities = TrackerMapEligibility.GetCapabilities(quest)
        local index = capabilities and capabilities.canNavigateQuest and FindShowOnMap(menu)
        if index then
            local questId, expectedQuest = quest.Id, quest.enrichment
            table.insert(menu, index + 1, {
                text = L.ROUTE_BUTTON,
                func = function()
                    PlanJourney(questId, expectedQuest)
                end,
            })
        end
        return menu
    end
end
