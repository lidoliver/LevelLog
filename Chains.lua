-- LevelingJournal: Chains
-- The quest chain around one quest: what comes before it, what comes after, in order,
-- with your progress through it.
-- Original code.

local _, ns = ...

local Chains = {}
ns.Chains = Chains

-- Some "chains" are big webs (a capital's quest hub). Stop there so the list stays readable.
local MAX_STEPS = 40

---Walk links from `start` breadth-first. Returns { [questId] = distance }.
local function Walk(start, nextOf)
    local Source = ns.Source
    local distance = { [start] = 0 }
    local queue, head, count = { start }, 1, 1
    while queue[head] and count < MAX_STEPS do
        local id = queue[head]
        head = head + 1
        for _, other in ipairs(nextOf(id)) do
            if distance[other] == nil and Source.Quest.Exists(other) and Source.IsForPlayer(other) then
                distance[other] = distance[id] + 1
                queue[#queue + 1] = other
                count = count + 1
            end
        end
    end
    return distance
end

local function Before(questId)
    local required, anyOf = ns.Index.Predecessors(questId)
    local list = {}
    for _, id in ipairs(required) do list[#list + 1] = id end
    for _, id in ipairs(anyOf) do list[#list + 1] = id end
    return list
end

---The chain around a quest, in order.
---@param questId number
---@param level integer level to work out XP and status for
---@return table chain { steps = { info with .step (negative before, 0 this, positive after) },
---  position, length, done, xpLeft }
function Chains.Build(questId, level)
    local before = Walk(questId, Before)
    local after = Walk(questId, ns.Index.Followers)

    local steps = {}
    local function Add(id, step)
        local info = ns.Quests.Info(id, level)
        if info then
            info.step = step
            info.status = ns.Quests.Status(info, level)
            steps[#steps + 1] = info
        end
    end
    for id, d in pairs(before) do if id ~= questId then Add(id, -d) end end
    Add(questId, 0)
    for id, d in pairs(after) do if id ~= questId and not before[id] then Add(id, d) end end

    table.sort(steps, function(a, b)
        if a.step ~= b.step then return a.step < b.step end
        if a.level ~= b.level then return a.level < b.level end
        return a.id < b.id
    end)

    local done, xpLeft, position = 0, 0, 1
    for i, info in ipairs(steps) do
        if info.id == questId then position = i end
        if info.status == "done" then
            done = done + 1
        elseif info.status ~= "skipped" then
            xpLeft = xpLeft + (info.xp or 0)
        end
    end
    return { steps = steps, position = position, length = #steps, done = done, xpLeft = xpLeft }
end
