local _, ns = ...
local L = ns.L
local RewardIndex = ns.RewardIndex
local Verdicts = ns.Verdicts

-- Changes the quest pages of Questie's Journey window: JourneyChain moves the quest's chain beside
-- its description, JourneyRewards adds its reward items, and JourneyRoute its Shortest Path buttons
-- to the status line and the footer, once the chain has moved the status line. Questie has no public
-- hook for the page, so this wraps JourneyQuestDetails.GetRows, which lists the page's rows, and shows
-- the page again once the items it shows as loading have loaded, or the reward index it was built
-- before is.
local JourneyQuestPage = {}
ns.JourneyQuestPage = JourneyQuestPage

local pendingPage -- Shows the page again, for a page still waiting for an item or the reward index

local function ShowPendingPage()
    local showAgain = pendingPage
    pendingPage = nil
    if showAgain then
        showAgain()
    end
end

---Wraps the Journey's quest page. Runs once, when Questie reports it is ready.
function JourneyQuestPage.Install()
    local JourneyQuestDetails = QuestieLoader:ImportModule("JourneyQuestDetails")
    local JourneyWindow = QuestieLoader:ImportModule("JourneyWindow")
    local missing = ns.FindMissing({
        { JourneyQuestDetails, "GetRows", "JourneyQuestDetails.GetRows" },
        { JourneyWindow, "ShowDetailsAgain", "JourneyWindow.ShowDetailsAgain" },
    }) or ns.JourneyRewards.Install()
    if missing then
        ns.Print(L.ERROR_JOURNEY_CHANGED:format(missing))
        return
    end
    local chainMissing = ns.JourneyChain.Install()
    if chainMissing then
        ns.Print(L.ERROR_JOURNEY_CHAIN_MISSING:format(chainMissing))
    end

    local getRows = JourneyQuestDetails.GetRows
    JourneyQuestDetails.GetRows = function(quest, onChanged)
        local rows = getRows(quest, onChanged)
        if quest and quest.Id then
            xpcall(function()
                local showAgain = onChanged or JourneyWindow.ShowDetailsAgain
                Verdicts.StartBuild()
                local waiting = (not chainMissing) and ns.JourneyChain.Arrange(rows, quest)
                waiting = ns.JourneyRewards.AddItems(rows, quest.Id, showAgain) or waiting
                ns.JourneyRoute.AddToQuestPage(rows, quest)
                -- Before the reward index is built, the page has neither its items nor the chain's arrows.
                pendingPage = (waiting or not RewardIndex.IsReady()) and showAgain or nil
            end, CallErrorHandler)
        end
        return rows
    end
    Verdicts.AddLoadListener(ShowPendingPage)
end
