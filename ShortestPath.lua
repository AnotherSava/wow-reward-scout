local addonName, ns = ...
local L = ns.L

-- What the Journey's and Dungeon Journal's buttons and the tracker's Plan journey entry share: the
-- calls into Shortest Path Forever's public API (its Core/API.lua), and the buttons' icon and tooltip.
-- QuestLogRoute reads GetAPI too, to hear when a journey starts or changes.
local ShortestPath = {}
ns.ShortestPath = ShortestPath

-- The add-on's icon, which the buttons show.
ShortestPath.ICON = "Interface\\AddOns\\ShortestPathForever\\media\\Icon"

local ZoneDB

---Gives a button the tooltip that says what a click on it does.
function ShortestPath.AddTooltip(button)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L.ROUTE_TOOLTIP, 1, 1, 1)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
end

---@return table? api Shortest Path Forever's API, when it is loaded and of a version this knows
function ShortestPath.GetAPI()
    local api = ShortestPathForever and ShortestPathForever.API
    if type(api) == "table" and (api.version == 1 or api.version == 2) and type(api.Navigate) == "function" then
        return api
    end
    return nil
end

---Plans a journey to a place, as Shift+clicking the world map does, and says in chat when Shortest
---Path Forever refuses it.
---@param uiMapId number
---@param x number 0 to 1
---@param y number 0 to 1
---@param name string What the journey's stop is called
---@return boolean planned Whether Shortest Path Forever took the journey
function ShortestPath.Navigate(uiMapId, x, y, name)
    local api = ShortestPath.GetAPI()
    if not api then
        return false
    end
    -- Shortest Path Forever refuses its public calls in combat without saying why.
    if InCombatLockdown() then
        ns.Print(L.ERROR_ROUTE_REFUSED:format(name, L.ROUTE_IN_COMBAT))
        return false
    end
    -- Navigate returns only a boolean, so the message names the refusals the player can act on.
    if not api.Navigate(addonName, uiMapId, x, y, name) then
        ns.Print(L.ERROR_ROUTE_REFUSED:format(name, L.ROUTE_REFUSED_CAUSES))
        return false
    end
    return true
end

---Readies NavigateToSpawn, which reads Questie's ZoneDB. Runs from the Install of each Questie feature
---that calls it, once Questie reports it is ready.
---@return string? missing What of Questie's this needs and did not find
function ShortestPath.InstallSpawns()
    ZoneDB = QuestieLoader:ImportModule("ZoneDB")
    return ns.FindMissing({ { ZoneDB, "GetUiMapIdByAreaId", "ZoneDB.GetUiMapIdByAreaId" } })
end

---Plans a journey to a Questie spawn, and says in chat when the spawn has no place on a map.
---@param spawn table? Questie's { x, y }, each 0 to 100
---@param zoneId number? The spawn's area, as Questie's spawns are keyed
---@param name string What the journey's stop is called
---@return boolean planned Whether Shortest Path Forever took the journey
function ShortestPath.NavigateToSpawn(spawn, zoneId, name)
    local uiMapId = spawn and ZoneDB:GetUiMapIdByAreaId(zoneId)
    if not uiMapId then
        ns.Print(L.ERROR_ROUTE_NO_PLACE:format(name))
        return false
    end
    return ShortestPath.Navigate(uiMapId, spawn[1] / 100, spawn[2] / 100, name)
end
