local _, ns = ...

-- Closes the world map, and with it the quest log inside it (QuestMapFrame), once Shortest Path
-- Forever starts a journey from the quest log's right-click menu: its own Plan journey entry, or
-- an adventure suggestion beside it, which its JourneyInput.lua adds through ns.AddQuestMenuEntry.
-- The map covers the arrow and tracker that show the journey. When Shortest Path refuses the
-- journey, the map stays open so the reason it gives in chat can be acted on. It also stays open
-- after a pick in combat, where the map's panel calls are protected and Shortest Path queues the
-- journey until combat ends, and after a pick of the place already being guided to, which
-- Shortest Path reports as neither a start nor a change.
--
-- Shortest Path keeps its entry to itself, so this watches the whole menu: whatever pick in it
-- is followed by a journey starting or changing is taken as Shortest Path's.
local QuestLogRoute = {}
ns.QuestLogRoute = QuestLogRoute

-- How long after the menu closes a journey that starts still counts as its pick. Shortest
-- Path's API.Subscribe reports a change the frame after it happens.
local PICK_WINDOW = 1

-- Shortest Path withdraws its quest menu entries under the gamepad interface, which takes every
-- menu an add-on wrote to into its focus tainted (its UI/MenuModifier.lua), so this writes to
-- the menu only when they are there.
local function GamepadUI()
    local styles, api = Enum.InputDeviceInterfaceType, C_InputInterfaceStyle
    return styles ~= nil and api ~= nil and api.GetCurrentStyle ~= nil and api.GetCurrentStyle() == styles.Gamepad
end

-- Until when a journey that starts counts as a pick in the quest log's menu: open-ended from the
-- pick until the menu closes, then PICK_WINDOW past that.
local pickedUntil = 0
local subscribed = false

-- One subscription for the session: APIKit's Subscribe makes a frame per call, which the game
-- never frees, so subscribing at each menu build would leave one behind per right-click.
local function Subscribe()
    if subscribed then
        return true
    end
    local api = ns.ShortestPath.GetAPI()
    if not (api and type(api.Subscribe) == "function") then
        return false
    end
    api.Subscribe(function(changes)
        if not ((changes.started or changes.changed) and GetTime() <= pickedUntil) then
            return
        end
        -- The map's panel calls are protected in combat, as Shortest Path's ns.ShowMap also allows for.
        if WorldMapFrame:IsShown() and not InCombatLockdown() then
            HideUIPanel(WorldMapFrame)
        end
    end)
    subscribed = true
    return true
end

local function Watch(root)
    if not Subscribe() then
        return
    end
    local picked, released = false, false
    local function CloseWindow()
        if picked and released then
            pickedUntil = GetTime() + PICK_WINDOW
        end
    end
    -- The menu runs its response callbacks last, after the responder has run and as the menu
    -- closes (MenuManagerMixin:AttributeRespond in Blizzard_Menu/Menu.lua); the window from the
    -- close covers them in either order.
    root:AddMenuResponseCallback(function()
        picked = true
        pickedUntil = math.huge
        CloseWindow()
    end)
    root:AddMenuReleasedCallback(function()
        released = true
        CloseWindow()
    end)
end

---Watches the quest log's quest menu. Runs once, on the add-on's own ADDON_LOADED.
function QuestLogRoute.Install()
    if not (Menu and Menu.ModifyMenu) then
        return
    end
    -- The client runs a new modifier at once when it has already built that menu, inside this
    -- add-on's call rather than its own secure one, which Shortest Path found taints the menu
    -- (its UI/MenuModifier.lua, #645). The builds before each open are the ones to watch.
    local registering = true
    Menu.ModifyMenu("MENU_QUEST_MAP_LOG_TITLE", function(owner, root)
        -- Waypoint menus share the tag but carry no quest; the client also spells it questId.
        if registering or type(root) ~= "table" or not (owner and (owner.questID or owner.questId))
            or not ns.Settings.Get().questLogRouteClosesMap or GamepadUI() then
            return
        end
        Watch(root)
    end)
    registering = false
end
