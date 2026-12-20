local _, ns = ...

-- What each of the Journey's rows leads to. Questie links a row to the quest, NPC or object it
-- stands for (JourneyLinks.Link in its JourneyLinks.lua) and keeps no note of which on the row, so
-- this wraps Link to note it. JourneyChain reads the quests of a chain's steps, and JourneyRoute the
-- NPCs and objects of entity rows.
local JourneyLinkTargets = {}
ns.JourneyLinkTargets = JourneyLinkTargets

local targets = setmetatable({}, { __mode = "k" }) -- Row -> { kind, id } of its last link
local installed = false

---@param row table A row's data
---@return table? target `kind` and `id` of what Questie last linked the row to.
function JourneyLinkTargets.Get(row)
    return targets[row]
end

---Wraps JourneyLinks.Link, once for every feature that calls this. Runs when Questie reports it is ready.
---@return string? missing What Questie lacks, so that no row's target is known.
function JourneyLinkTargets.Install()
    if installed then
        return nil
    end
    local JourneyLinks = QuestieLoader:ImportModule("JourneyLinks")
    local missing = ns.FindMissing({ { JourneyLinks, "Link", "JourneyLinks.Link" } })
    if missing then
        return missing
    end
    installed = true
    local link = JourneyLinks.Link
    JourneyLinks.Link = function(row, kind, id)
        targets[row] = { kind = kind, id = id }
        return link(row, kind, id)
    end
    return nil
end
