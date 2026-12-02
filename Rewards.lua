-- LevelingJournal: Rewards
-- What a quest gives besides XP: money, items, a choice of items, reputation.
-- Money and items come from the game (Forever's real rewards). The game only knows them once
-- it has the quest's data: for quests outside your log we ask the server first
-- (C_QuestLog.RequestLoadQuestByID) and read again when QUEST_DATA_LOAD_RESULT says it came.
-- Reputation comes from QuestieDB (the game only reports it for the selected quest).
-- Original code.

local _, ns = ...

local Rewards = {}
ns.Rewards = Rewards

local cache = {}     -- [questId] = rewards, once the game has answered
local asked = {}     -- [questId] = true while waiting for the server

local function ReadItems(questId, count, info)
    local list = {}
    for i = 1, count do
        local name, texture, quantity, quality, _, itemID = info(i, questId)
        if itemID or name then
            list[#list + 1] = { itemID = itemID, name = name, texture = texture,
                count = quantity or 1, quality = quality }
        end
    end
    return list
end

local function ReadFromGame(questId)
    return {
        money = GetQuestLogRewardMoney(questId) or 0,
        items = ReadItems(questId, GetNumQuestLogRewards(questId) or 0, GetQuestLogRewardInfo),
        choices = ReadItems(questId, GetNumQuestLogChoices(questId) or 0, GetQuestLogChoiceInfo),
    }
end

local function Reputation(questId)
    local list = {}
    for _, entry in ipairs(ns.Source.Quest.reputationReward(questId) or {}) do
        local factionId, value = entry[1], entry[2]
        if factionId and value and value ~= 0 then
            local data = C_Reputation.GetFactionDataByID(factionId)
            list[#list + 1] = { name = data and data.name or ("Faction " .. factionId), value = value }
        end
    end
    return list
end

---A quest's rewards. `loaded` is false while we're still waiting for the game; then
---LZ_REWARDS_LOADED fires with the quest id.
---@param questId number
---@return table rewards { money, items, choices, reputation, loaded }
function Rewards.Get(questId)
    local cached = cache[questId]
    if cached then return cached end
    local rewards = ReadFromGame(questId)
    rewards.reputation = Reputation(questId)
    local inLog = C_QuestLog.GetLogIndexForQuestID(questId) ~= nil
    if inLog then
        rewards.loaded = true
        cache[questId] = rewards
    else
        -- Not in the log: the game may not have the data yet. Ask, show what we have meanwhile.
        rewards.loaded = false
        if not asked[questId] then
            asked[questId] = true
            C_QuestLog.RequestLoadQuestByID(questId)
        end
    end
    return rewards
end

ns.On("QUEST_DATA_LOAD_RESULT", function(questId, success)
    if not asked[questId] then return end
    asked[questId] = nil
    local rewards = ReadFromGame(questId)
    rewards.reputation = Reputation(questId)
    rewards.loaded = true
    rewards.failed = not success
    cache[questId] = rewards
    ns.Fire("LZ_REWARDS_LOADED", questId)
end)

-- Rewards can differ once you've levelled (some scale); start fresh on level up.
ns.On("PLAYER_LEVEL_UP", function() cache = {} end)
