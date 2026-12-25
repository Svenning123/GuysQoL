-- Looting in Zul'Farrak: which bosses have been looted, and (optional) automatic looting that takes only the coins from bosses.
-- Their items are mailed after the run, and leaving them saves time and bag space.
--
-- The game's own auto loot would take everything, so it is switched off while you're inside and put back when you leave.
-- Holding the game's auto loot key still takes everything, also from bosses.

local _, ns = ...
local splits = ns.modules.splits

local EMPTY, COINS = 0, 2 -- Enum.LootSlotType
local bosses = {} -- [npc ID as text] = true
for _, step in ipairs(splits.STEPS) do
    for _, boss in ipairs(step.bosses or {}) do bosses[boss[2]] = true end
end

local window -- the open loot window: { opened, bosses = {}, coins = {}, waiting = {}, keepOpen }
local gameAutoLoot -- what the game's setting was, while we have it switched off

local function Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

-- Whether a slot's contents come from a boss, or nil when that can't be read.
local function IsFromBoss(slot)
    local sources, known = { GetLootSourceInfo(slot) }, nil
    for i = 1, #sources, 2 do
        local corpse = Plain(sources[i])
        if type(corpse) ~= "string" then return nil end
        local npc = select(6, strsplit("-", corpse))
        known = known or false
        if npc and bosses[npc] then
            window.bosses[npc] = true
            known = true
        end
    end
    return known
end

-- A boss counts as looted once its coins are gone.
local function UpdateLooted()
    if next(window.coins) then return end
    local run = splits.GetRun()
    for npc in pairs(window.bosses) do
        run.looted = run.looted or {}
        run.looted[npc] = true
    end
end

-- Closes a boss's window once we have what we want from it. Other windows close by themselves when they're empty.
local function CloseWhenDone()
    if window.opened and window.leave and not window.keepOpen and not next(window.waiting) then CloseLoot() end
end

function splits.OnLootWindow(opened)
    window = window or { bosses = {}, coins = {}, waiting = {} }
    window.opened = window.opened or opened
    window.keepOpen, window.leave = false, false
    local take = {}
    local auto = splits.db.autoLoot and not IsModifiedClick("AUTOLOOTTOGGLE")
    for slot = 1, Plain(GetNumLootItems()) or 0 do
        local kind = Plain(GetLootSlotType(slot))
        if kind ~= EMPTY then
            local fromBoss = IsFromBoss(slot)
            if kind == COINS then window.coins[slot] = true end
            if kind == COINS or fromBoss == false then take[#take + 1] = slot
            elseif fromBoss then window.leave = true
            else window.keepOpen = true end -- can't tell whose it is: up to you
        end
    end
    UpdateLooted()
    if not auto then return end
    for _, slot in ipairs(take) do
        if not window.waiting[slot] then
            window.waiting[slot] = true
            LootSlot(slot)
            if not window then return end -- closed meanwhile
        end
    end
    CloseWhenDone()
end

function splits.OnLootSlotCleared(slot)
    if not window then return end
    local wasCoins = window.coins[slot]
    window.coins[slot], window.waiting[slot] = nil, nil
    if wasCoins then UpdateLooted() end
    if splits.db.autoLoot and not IsModifiedClick("AUTOLOOTTOGGLE") then CloseWhenDone() end
end

function splits.OnLootClosed() window = nil end

-- Called when entering, when leaving (also by logging out or reloading) and when the option changes.
function splits.UpdateAutoLoot(inside)
    if inside and splits.db.autoLoot then
        if gameAutoLoot == nil and GetCVar("autoLootDefault") == "1" then
            gameAutoLoot = "1"
            SetCVar("autoLootDefault", "0")
        end
    elseif gameAutoLoot then
        SetCVar("autoLootDefault", gameAutoLoot)
        gameAutoLoot = nil
    end
end

function splits.SetAutoLoot(on)
    splits.db.autoLoot = on
    splits.UpdateAutoLoot(splits.IsInside())
end
