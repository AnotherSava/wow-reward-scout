local addonName, ns = ...
local L = ns.L

-- The calls into Shortest Path Forever's public API (its Core/API.lua) that the Journey's and Dungeon
-- Journal's buttons share.
local ShortestPath = {}
ns.ShortestPath = ShortestPath

-- The add-on's icon, which the buttons show.
ShortestPath.ICON = "Interface\\AddOns\\ShortestPathForever\\media\\Icon"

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
