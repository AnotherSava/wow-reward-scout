local addonName, ns = ...
local L = ns.L

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self, _, loadedName)
    if loadedName ~= addonName then
        return
    end
    self:UnregisterEvent("ADDON_LOADED")

    ns.Settings.Initialize()
    ns.MapFit.Install()
    ns.QuestLogRoute.Install()
    if C_AddOns.IsAddOnLoaded("ForeverDungeonJournal") then
        ns.DungeonJournalRoute.Install()
    end
    ns.RecipeProfit.Install()

    -- The quest features build on Questie; without it, the rest still works.
    if not C_AddOns.IsAddOnLoaded("Questie") then
        return
    end
    if not ns.Verdicts.HasPawn() then
        ns.Print(L.WARNING_NO_PAWN)
    end
    if not (type(Questie) == "table" and type(Questie.API) == "table"
        and type(Questie.API.RegisterOnReady) == "function") then
        ns.Print(L.ERROR_NO_QUESTIE_API)
        return
    end
    Questie.API.RegisterOnReady(function()
        if type(QuestieLoader) ~= "table" or type(QuestieLoader.ImportModule) ~= "function" then
            ns.Print(L.ERROR_QUESTIE_CHANGED:format("QuestieLoader"))
            return
        end
        ns.QuestieTooltip.Install()
        ns.JourneyQuestPage.Install()
        ns.JourneyClick.Install()
        ns.JourneyMapSwap.Install()
        ns.JourneyRoute.Install()
        ns.TrackerRoute.Install()
        ns.RewardIndex.Build()
    end)
end)
