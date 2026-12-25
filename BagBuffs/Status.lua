-- Bag indicators: reads your current buffs and decides what each consumable would do for you.

local _, ns = ...
local bags = ns.modules.bags

local function Has(list, word)
    return not list or (" " .. list .. " "):find(" " .. word .. " ", 1, true) ~= nil
end

---------------------------------------------------------------------------------------------------
-- Current buffs. Returns nil while they can't be read (combat), otherwise
--   { slots = { slot = { value, left, name, spell } }, class = { int = "Arcane Intellect" } }
-- left is seconds remaining, math.huge for a buff without a duration.
---------------------------------------------------------------------------------------------------
local WELL_FED = "Well Fed"

local function AddBuff(state, slot, value, left, name)
    local cur = state.slots[slot]
    if not cur or value > cur.value or (value == cur.value and left > cur.left) then
        state.slots[slot] = { value = value, left = left, name = name }
    end
end

function bags.ReadBuffs()
    if C_Secrets.ShouldAurasBeSecret() then return nil end
    local state = { slots = {}, class = {} }
    local now = GetTime()
    for i = 1, 255 do
        local aura = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
        if not aura then break end
        if issecretvalue(aura.spellId) or issecretvalue(aura.name) or issecretvalue(aura.expirationTime) then
            return nil
        end
        local left = aura.expirationTime > 0 and aura.expirationTime - now or math.huge
        local entry = bags.BySpell[aura.spellId]
        if entry then
            for slot, value in pairs(entry.gives) do AddBuff(state, slot, value, left, aura.name) end
        elseif aura.name == WELL_FED then
            AddBuff(state, "wellfed", 1, left, aura.name)
        elseif bags.CLASS_BUFFS[aura.name] then
            state.class[bags.CLASS_BUFFS[aura.name]] = aura.name
        elseif bags.SCROLL_BUFFS[aura.name] then
            local amount = aura.points and aura.points[1]
            if not amount or issecretvalue(amount) then amount = math.huge end
            AddBuff(state, bags.SCROLL_BUFFS[aura.name], amount, left, aura.name .. " scroll")
        end
    end
    return state
end

---------------------------------------------------------------------------------------------------
-- Weapons
---------------------------------------------------------------------------------------------------
local W = Enum.ItemWeaponSubclass
local SHARP = { [W.Axe1H] = true, [W.Axe2H] = true, [W.Sword1H] = true, [W.Sword2H] = true,
    [W.Polearm] = true, [W.Dagger] = true, [W.Unarmed] = true }
local BLUNT = { [W.Mace1H] = true, [W.Mace2H] = true, [W.Staff] = true, [W.Unarmed] = true }

local function WeaponSubclass(invSlot)
    local itemID = GetInventoryItemID("player", invSlot)
    if not itemID then return nil end
    local _, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(itemID)
    return classID == Enum.ItemClass.Weapon and subclassID or nil
end

-- Seconds left of the oil/stone on a weapon, nil without one. Imbues and poisons are a separate type
-- that stacks with oils and stones, so they are ignored.
local function OilTimeLeft(weaponSlot)
    for _, e in ipairs(C_Item.GetWeaponEnchantInfo(weaponSlot) or {}) do
        if e.hasEnchant and e.enchantType == Enum.ItemEnchantType.Temporary then
            return (e.timeLeft or 0) / 1000
        end
    end
end

-- { { subclass, main, left } ... } for each equipped weapon
function bags.ReadWeapons()
    local out = {}
    for _, w in ipairs({ { INVSLOT_MAINHAND, Enum.WeaponSlot.MainHand, true }, { INVSLOT_OFFHAND, Enum.WeaponSlot.OffHand } }) do
        local subclass = WeaponSubclass(w[1])
        if subclass then out[#out + 1] = { subclass = subclass, main = w[3], left = OilTimeLeft(w[2]) } end
    end
    return out
end

local function WeaponStatus(entry, weapons, soon)
    local left, slot = math.huge, nil
    for _, w in ipairs(weapons) do
        local fits = entry.on == "melee" or (entry.on == "main" and w.main)
            or (entry.on == "sharp" and SHARP[w.subclass]) or (entry.on == "blunt" and BLUNT[w.subclass])
        if fits then
            local invSlot = w.main and INVSLOT_MAINHAND or INVSLOT_OFFHAND
            if not w.left then
                return "missing", w.main and "Main hand has no oil or stone" or "Off hand has no stone", invSlot,
                    { "weapon" .. invSlot }
            end
            if not slot or w.left < left then left, slot = w.left, invSlot end
        end
    end
    if not slot then return nil end
    if left < soon then return "expiring", "Weapon oil/stone is running out", slot end
    return "active", "Weapon already has an oil or stone"
end

---------------------------------------------------------------------------------------------------
-- Status of one consumable:
--   "missing"   using it gives you something you don't have
--   "expiring"  you have it, but it runs out soon
--   "blocked"   a class buff makes it useless right now
--   "active"    already covered by this or a better buff
--   nil         not something for you
-- Second return is the reason, shown in the tooltip; third the weapon slot an oil or stone should go on;
-- fourth, for "missing", the list of slots it would fill.
-- ctx = { state, weapons, role, class, leveling, soon }
---------------------------------------------------------------------------------------------------
local function WantsSlot(slot, ctx)
    local def = bags.SLOTS[slot]
    if ctx.role ~= "CASTER" and ctx.role ~= "HEALER" and bags.EXTRA_SLOTS[ctx.class]
        and Has(bags.EXTRA_SLOTS[ctx.class], slot) then
        return true
    end
    return Has(def.roles, ctx.role) and Has(def.classes, ctx.class)
end

function bags.GetStatus(entry, ctx, always)
    if not always then
        if not Has(entry.roles, ctx.role) or not Has(entry.classes, ctx.class) then return nil end
        -- Any food is worth eating while leveling (+5% experience).
        if entry.statSlot and not ctx.leveling and not WantsSlot(entry.statSlot, ctx) then return nil end
    end
    if entry.on then return WeaponStatus(entry, ctx.weapons, ctx.soon) end

    local missing, expiring, active, blocked
    local slots = {}
    for slot, value in pairs(entry.gives) do
        if always or WantsSlot(slot, ctx) then
            local def = bags.SLOTS[slot]
            local classBuff = def.conflict and ctx.state.class[def.conflict]
            local have = ctx.state.slots[slot]
            if classBuff then
                blocked = def.label .. " doesn't stack with " .. classBuff
            elseif not have or (not def.exclusive and have.value < value) then
                missing = (missing and missing .. ", " or "") .. def.label
                slots[#slots + 1] = slot
            elseif have.left < ctx.soon and (def.exclusive or have.value == value) then
                expiring = have.name .. " is running out"
            else
                active = "Covered by " .. have.name
            end
        end
    end
    if missing then return "missing", "Not active: " .. missing, nil, slots end
    if expiring then return "expiring", expiring end
    if active then return "active", active end
    if blocked then return "blocked", blocked end
end
