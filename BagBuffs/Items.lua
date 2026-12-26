-- Bag indicators: turns an item ID into what the item gives.
-- Entry: { gives = { slot = amount }, spell, on, hand, poison, rank, family }

local _, ns = ...
local bags = ns.modules.bags

local byItem = {}
bags.BySpell = {}

for _, e in ipairs(bags.CONSUMABLES) do
    byItem[e.item] = e
    bags.BySpell[e.spell] = e
    for _, id in ipairs(e.items or {}) do byItem[id] = e end
end
for id, e in pairs(bags.WEAPON_ITEMS) do
    e.gives = { weapon = 1 }
    byItem[id] = e
end
for _, ranks in ipairs(bags.POISONS) do
    for rank, id in ipairs(ranks) do
        byItem[id] = { gives = { weapon = 1 }, on = "any", poison = true, rank = rank, family = ranks[1] }
    end
end

-- The ID an item has in the quick use list: all ranks of a poison are one entry there, under the lowest rank.
function bags.GetQuickID(itemID)
    local entry = byItem[itemID]
    return entry and entry.family or itemID
end

-- Reads food and scrolls from their "Use:" text. Exposed for testing.
--   "... you will become well fed and gain 20 Strength for 15 min."
--   "Increases the target's Strength by 17 for 30 min."
function bags.ParseUseText(text)
    text = text:lower()
    if text:find("become well fed", 1, true) then return { gives = { wellfed = 1 } } end
    local scrollStat, amount = text:match("increases the target's (%a+) by (%d+) for 30 min")
    local slot = scrollStat and bags.STAT_SLOT[scrollStat]
    if slot then return { gives = { [slot] = tonumber(amount) }, scroll = true } end
end

local USE = ITEM_SPELL_TRIGGER_ONUSE or "Use:"
local CONSUMABLE = Enum.ItemClass.Consumable

-- Returns the entry, or nil when the item gives no buff we track (or its data isn't loaded yet).
function bags.GetEntry(itemID)
    local known = byItem[itemID]
    if known ~= nil then return known or nil end
    if select(6, C_Item.GetItemInfoInstant(itemID)) ~= CONSUMABLE then
        byItem[itemID] = false
        return nil
    end
    if not C_Item.IsItemDataCachedByID(itemID) then
        C_Item.RequestLoadItemDataByID(itemID) -- ITEM_DATA_LOAD_RESULT refreshes the bags
        return nil
    end
    local data = C_TooltipInfo.GetItemByID(itemID)
    for _, line in ipairs(data and data.lines or {}) do
        local text = line.leftText
        if text and not issecretvalue(text) and text:find(USE, 1, true) then
            -- A bare "Use:" means the spell text is still loading, so don't remember that answer.
            local entry = bags.ParseUseText(text)
            if entry or #text > #USE + 5 then byItem[itemID] = entry or false end
            return entry
        end
    end
end

---------------------------------------------------------------------------------------------------
-- Groups, in the order the consumables are listed in: food, then everything you drink or use on yourself
-- (elixirs, flasks, scrolls ...), then what goes on a weapon.
---------------------------------------------------------------------------------------------------
local FOOD, ELIXIR, WEAPON = 1, 2, 3

-- Returns nil while the item's data isn't loaded yet.
function bags.GetGroup(itemID)
    local entry = bags.GetEntry(itemID)
    if not entry then return byItem[itemID] == false and ELIXIR or nil end
    return entry.gives.wellfed and FOOD or entry.gives.weapon and WEAPON or ELIXIR
end

-- Whether using the item ends the meal you're eating: applying something to a weapon stands you up, and other
-- food starts over.
function bags.BreaksEating(itemID)
    local group = bags.GetGroup(itemID)
    return group == WEAPON or group == FOOD
end
