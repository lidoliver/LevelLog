-- LevelLog: Chains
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

---------------------------------------------------------------------------
-- Folding a quest list: one row per chain.
-- A locked quest whose chain starts (or stands) at a quest that's already in the list is hidden:
-- that earlier row stands for the chain, and clicking it shows the whole chain on the Details tab.
-- Locked quests whose earlier steps aren't in this list (the chain started in another zone) stay,
-- so nothing you could plan for disappears. Parallel quests you can already take all stay.
---------------------------------------------------------------------------

-- How far back to look through earlier steps (in other zones too) for one that's listed.
local FOLD_DEPTH = 12

---The listed quest an unfinished earlier step of `questId` leads back to, or nil.
local function ListedAncestor(questId, listed, seen, depth)
    if depth > FOLD_DEPTH then return nil end
    local Source = ns.Source
    local required, anyOf = ns.Index.Predecessors(questId)
    for _, group in ipairs({ required, anyOf }) do
        for _, id in ipairs(group) do
            if not seen[id] and not Source.IsDone(id) and Source.IsForPlayer(id) then
                seen[id] = true
                if listed[id] then return id end
                local found = ListedAncestor(id, listed, seen, depth + 1)
                if found then return found end
            end
        end
    end
    return nil
end

---Fold chains in a list of quest rows (from Zones.QuestList): later locked steps are hidden
---behind the row that stands for their chain, and that row gets `.chain` = { position, length,
---xpLeft, hidden } for the list. Returns the rows kept and how many were folded away.
---@param rows table[]
---@param level integer
---@return table[] kept
---@return integer folded
function Chains.Fold(rows, level)
    local listed = {}
    for _, q in ipairs(rows) do listed[q.id] = q end

    -- Which rows hide behind an earlier listed step.
    local parentOf = {}
    for _, q in ipairs(rows) do
        if q.status == "locked" then
            parentOf[q.id] = ListedAncestor(q.id, listed, { [q.id] = true }, 1)
        end
    end
    -- Follow hidden parents up to the row that is shown (step 3 -> step 2 -> step 1).
    local function Head(id)
        local seen = {}
        while parentOf[id] and not seen[id] do
            seen[id] = true
            id = parentOf[id]
        end
        return id
    end

    local kept, hiddenBehind, folded = {}, {}, 0
    for _, q in ipairs(rows) do
        if parentOf[q.id] then
            local head = Head(q.id)
            hiddenBehind[head] = (hiddenBehind[head] or 0) + 1
            folded = folded + 1
        else
            kept[#kept + 1] = q
        end
    end

    -- Chain position for every kept quest that is part of a chain at all.
    local Index = ns.Index
    for _, q in ipairs(kept) do
        local required, anyOf = Index.Predecessors(q.id)
        if #Index.Followers(q.id) > 0 or #required > 0 or #anyOf > 0 then
            local chain = Chains.Build(q.id, level)
            if chain.length > 1 then
                q.chain = {
                    position = chain.position, length = chain.length,
                    xpLeft = chain.xpLeft, hidden = hiddenBehind[q.id] or 0,
                }
            end
        end
    end
    return kept, folded
end
