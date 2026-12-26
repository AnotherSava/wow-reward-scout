-- luacheck configuration for Reward Scout for Questie. Run `luacheck .` from this folder.
--
-- Every global the add-on reads is listed below, so a misspelt or unlisted name fails the check.
-- A name the game has removed still passes: wow_lua_lint from the hated-wow tools checks the API itself.

std = "lua51"

-- Code lines stay within 120 characters, the width the code is written to.
max_code_line_length = 120
-- Off: the ---@param and ---@return descriptions here run on one line.
max_comment_line_length = false
-- Off for the locale: it holds each player-facing string on one line.
files["Locales/"] = { max_code_line_length = false }

-- The SavedVariables table named in RewardScout_Forever.toc.
globals = {
    "RewardScoutSettings",
}

read_globals = {
    -- The game's API and FrameXML.
    "C_AddOns",
    "C_InputInterfaceStyle",
    "C_Item",
    "C_Timer",
    "C_TradeSkillUI",
    "CallErrorHandler",
    "ChatFrameUtil",
    "CreateDataProvider",
    "CreateFont",
    "CreateFrame",
    "CreateScrollBoxListLinearView",
    "Enum",
    "EventRegistry",
    "EventUtil",
    "GameTooltip",
    "GameTooltipText",
    "GetRealmName",
    "GetTime",
    "HideUIPanel",
    "hooksecurefunc",
    "InCombatLockdown",
    "IsAltKeyDown",
    "IsControlKeyDown",
    "IsShiftKeyDown",
    "Menu",
    "NORMAL_FONT_COLOR",
    "REWARDS",
    "ScrollBoxConstants",
    "ScrollUtil",
    "Settings",
    "SHOW_MAP",
    "strsplit",
    "strtrim",
    "TooltipDataProcessor",
    "TRANSMOGRIFY_TOOLTIP_APPEARANCE_KNOWN",
    "TRANSMOGRIFY_TOOLTIP_APPEARANCE_UNKNOWN",
    "UIParent",
    "wipe",
    "WorldMapFrame",

    -- Questie and QuestieDB.
    "GetLibQuestieDB",
    "Questie",
    "QuestieLoader",

    -- Pawn.
    "PawnBigUpgradeThreshold",
    "PawnCanItemHaveStats",
    "PawnCommon",
    "PawnGetItemData",
    "PawnIsItemAnUpgrade",
    "PawnIsReady",
    "PawnUpgradeTexture",

    -- Dungeon Journal.
    "ForeverDungeonJournal_NS",
    "ForeverDungeonJournalFrame",

    -- Shortest Path Forever.
    "ShortestPathForever",

    -- TradeSkillMaster: its public API, and its saved variables for the tooltip settings TSM_API lacks.
    "TradeSkillMasterDB",
    "TSM_API",
}
