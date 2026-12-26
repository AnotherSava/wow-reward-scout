local _, ns = ...
local L = ns.L

local Settings_ = {}
ns.Settings = Settings_

-- The order the options appear in the game's settings menu, each with its default. onChanged
-- applies a change at once, for an option whose effect stays on screen until undone: MapFit
-- scales the map only as Blizzard lays the panels out or the screen changes, and with the option
-- off never scales it back.
local OPTIONS = {
    { key = "showRewards", default = true, variable = "REWARDSCOUT_SHOW_REWARDS", label = "SETTINGS_SHOW_REWARDS" },
    { key = "upgradesOnly", default = false, variable = "REWARDSCOUT_UPGRADES_ONLY", label = "SETTINGS_UPGRADES_ONLY" },
    { key = "showPercent", default = true, variable = "REWARDSCOUT_SHOW_PERCENT", label = "SETTINGS_SHOW_PERCENT" },
    { key = "chainMarker", default = true, variable = "REWARDSCOUT_CHAIN_MARKER", label = "SETTINGS_CHAIN_MARKER" },
    { key = "journeyChain", default = true, variable = "REWARDSCOUT_JOURNEY_CHAIN", label = "SETTINGS_JOURNEY_CHAIN" },
    { key = "altClickJourney", default = true, variable = "REWARDSCOUT_ALT_CLICK_JOURNEY",
        label = "SETTINGS_ALT_CLICK_JOURNEY" },
    { key = "closeJourneyForMap", default = true, variable = "REWARDSCOUT_CLOSE_JOURNEY_FOR_MAP",
        label = "SETTINGS_CLOSE_JOURNEY_FOR_MAP" },
    { key = "journeyRoute", default = true, variable = "REWARDSCOUT_JOURNEY_ROUTE", label = "SETTINGS_JOURNEY_ROUTE" },
    { key = "journeyPageMapButton", default = true, variable = "REWARDSCOUT_JOURNEY_PAGE_MAP_BUTTON",
        label = "SETTINGS_JOURNEY_PAGE_MAP_BUTTON" },
    { key = "trackerRoute", default = true, variable = "REWARDSCOUT_TRACKER_ROUTE", label = "SETTINGS_TRACKER_ROUTE" },
    { key = "questLogRouteClosesMap", default = true, variable = "REWARDSCOUT_QUEST_LOG_ROUTE_CLOSES_MAP",
        label = "SETTINGS_QUEST_LOG_ROUTE_CLOSES_MAP" },
    { key = "dungeonJournalRoute", default = true, variable = "REWARDSCOUT_DUNGEON_JOURNAL_ROUTE",
        label = "SETTINGS_DUNGEON_JOURNAL_ROUTE" },
    { key = "recipeProfit", default = true, variable = "REWARDSCOUT_RECIPE_PROFIT",
        label = "SETTINGS_RECIPE_PROFIT" },
    { key = "tidyRecipes", default = true, variable = "REWARDSCOUT_TIDY_RECIPES", label = "SETTINGS_TIDY_RECIPES" },
    { key = "fitMap", default = true, variable = "REWARDSCOUT_FIT_MAP", label = "SETTINGS_FIT_MAP",
        onChanged = function() ns.MapFit.OnSettingChanged() end },
}

---The saved settings table. The game's settings menu writes into this same table, so a change
---applies the next time the add-on reads the option: as it builds a tooltip, a Journey page, a
---Dungeon Journal quest page, a tracker menu, the quest log's quest menu or a recipe's tooltip, or handles a click or
---the opening of the map.
---@return table
function Settings_.Get()
    return RewardScoutSettings
end

---Loads the saved settings, defaulting missing or invalid values, and adds the options to the
---game's settings menu. Runs once, on the add-on's own ADDON_LOADED.
function Settings_.Initialize()
    if type(RewardScoutSettings) ~= "table" then
        RewardScoutSettings = {}
    end
    for _, option in ipairs(OPTIONS) do
        if type(RewardScoutSettings[option.key]) ~= type(option.default) then
            RewardScoutSettings[option.key] = option.default
        end
    end

    if not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterAddOnSetting
        and Settings.CreateCheckbox and Settings.RegisterAddOnCategory) then
        ns.Print(L.ERROR_NO_SETTINGS)
        return
    end
    local category = Settings.RegisterVerticalLayoutCategory(ns.TITLE)
    for _, option in ipairs(OPTIONS) do
        local setting = Settings.RegisterAddOnSetting(category, option.variable, option.key, RewardScoutSettings,
            Settings.VarType.Boolean, L[option.label], option.default)
        Settings.CreateCheckbox(category, setting, L[option.label .. "_TOOLTIP"])
        if option.onChanged then
            setting:SetValueChangedCallback(option.onChanged)
        end
    end
    Settings.RegisterAddOnCategory(category)
end
