local _, ns = ...
local L = ns.L

-- Scales Blizzard's windowed world map, quest log included, up to the edges of the screen and
-- centres it there. The maximized map has no quest log, so this gives a map almost as large with
-- the log beside it. The maximized map keeps its own size.
--
-- Forever blocks Blizzard code that runs with an add-on's taint, so this only scales and anchors
-- the map's frame: it never calls code that changes the map or writes any of its fields.
-- Resizing the frame would make the canvas fill the screen's height as well, but the canvas only
-- fits itself to a new size when the map's own code (WorldMapMixin.OnFrameSizeChanged) is run.
--
-- Blizzard's panel manager anchors the map at the top left of the screen whenever it lays the
-- open panels out, so the map is anchored again after each of the functions that make it do so.
-- The manager itself is hidden from add-ons.
local MapFit = {}
ns.MapFit = MapFit

local LAYOUT_FUNCTIONS = {
    "ShowUIPanel", "HideUIPanel", "UpdateUIPanelPositions", "RestoreUIPanelArea", "UpdateScaleForFitForOpenPanels",
}
local SCREEN_MARGIN = 10 -- Kept free at the edges of the screen, in UIParent's units

local installed = false

---@return number width Of what sticks out right of the frame: the quest log's tabs, when it shows them.
local function ExtraWidth(map)
    -- Forever hides the tabs, while the panel manager is still told their width. That width is read
    -- from the attribute, as Blizzard's GetUIPanelWidthUnscaled can set attributes.
    for _, tab in ipairs(map.QuestLog and map.QuestLog.TabButtons or {}) do
        if tab:IsShown() then
            return map:GetAttribute("UIPanelLayout-extraWidth") or 0
        end
    end
    return 0
end

local function Fit()
    local map = WorldMapFrame
    if not (ns.Settings.Get().fitMap and map:IsShown()) or map:IsMaximized() then
        return
    end
    local extraWidth = ExtraWidth(map)
    local extraHeight = map:GetAttribute("UIPanelLayout-extraHeight") or 0
    local width, height = map:GetWidth() + extraWidth, map:GetHeight() + extraHeight
    local scale = math.min((UIParent:GetWidth() - 2 * SCREEN_MARGIN) / width,
        (UIParent:GetHeight() - 2 * SCREEN_MARGIN) / height)
    map:SetScale(scale)
    map:ClearAllPoints()
    map:SetPoint("CENTER", UIParent, "CENTER", -extraWidth / 2, 0)
end

---Applies the fitMap setting straight away.
function MapFit.OnSettingChanged()
    if not installed then
        return
    end
    if ns.Settings.Get().fitMap then
        Fit()
    else
        -- An open map stays where it is until Blizzard next lays the panels out; asking it to do
        -- so from here would run its layout with this add-on's taint.
        WorldMapFrame:SetScale(1)
    end
end

---Hooks the map's layout. Runs once, on the add-on's own ADDON_LOADED.
function MapFit.Install()
    EventUtil.ContinueOnAddOnLoaded("Blizzard_WorldMap", function()
        local required = {}
        for _, name in ipairs(LAYOUT_FUNCTIONS) do
            required[#required + 1] = { _G, name, name }
        end
        required[#required + 1] = { WorldMapFrame, "IsMaximized", "WorldMapFrame.IsMaximized" }
        local missing = ns.FindMissing(required)
        if missing then
            ns.Print(L.ERROR_MAP_CHANGED:format(missing))
            return
        end

        for _, name in ipairs(LAYOUT_FUNCTIONS) do
            hooksecurefunc(name, Fit)
        end
        -- Fired as the map starts to maximize, before it measures the screen for its maximized size
        EventRegistry:RegisterCallback("WorldMapMaximized", function()
            WorldMapFrame:SetScale(1)
        end, MapFit)
        local events = CreateFrame("Frame")
        events:RegisterEvent("DISPLAY_SIZE_CHANGED")
        events:RegisterEvent("UI_SCALE_CHANGED")
        events:SetScript("OnEvent", Fit)
        installed = true
        Fit()
    end)
end
