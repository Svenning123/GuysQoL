-- Bag indicators: reads your current buffs and decides what each consumable would do for you.

local _, ns = ...
local bags = ns.modules.bags

---------------------------------------------------------------------------------------------------
-- Current buffs. Returns nil while they can't be read (combat), otherwise
--   { slots = { slot = { value, left, name, spell } }, class = { int = "Arcane Intellect" }, eatingSince, fedSince }
-- left is seconds remaining, math.huge for a buff without a duration. The last two are the GetTime() at which the
-- meal you're eating began and Well Fed was last gained or renewed, nil without them.
---------------------------------------------------------------------------------------------------
local WELL_FED = "Well Fed"
-- The buff while eating. Food that makes you well fed is cast as Nutritious Food, but its buff is plain Food, the
-- same as for bread.
local EATING = { ["Food"] = true, ["Nutritious Food"] = true }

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
        if issecretvalue(aura.spellId) or issecretvalue(aura.name) or issecretvalue(aura.expirationTime)
            or issecretvalue(aura.duration) then
            return nil
        end
        local left = aura.expirationTime > 0 and aura.expirationTime - now or math.huge
        local since = aura.expirationTime - (aura.duration or 0)
        local entry = bags.BySpell[aura.spellId]
        if EATING[aura.name] then
            state.eatingSince = math.max(state.eatingSince or 0, since)
        elseif aura.name == WELL_FED or (entry and entry.gives.wellfed) then
            state.fedSince = math.max(state.fedSince or 0, since)
        end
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

local LOW_CHARGES = 20 -- hits left on a poison when it counts as running out

-- What is on a weapon: seconds left of the oil or stone, seconds left of the poison, and whether the poison is
-- nearly used up. Nil without one. They are separate types that stack. A poison without charges reports 0.
local function ReadEnchants(weaponSlot)
    local oil, poison, low
    for _, e in ipairs(C_Item.GetWeaponEnchantInfo(weaponSlot) or {}) do
        local left = (e.timeLeft or 0) / 1000
        if e.hasEnchant and e.enchantType == Enum.ItemEnchantType.Temporary then
            oil = oil or left
        elseif e.hasEnchant and e.enchantType == Enum.ItemEnchantType.Imbue then
            poison = poison or left
            low = (e.charges or 0) > 0 and e.charges < LOW_CHARGES
        end
    end
    return oil, poison, low
end

-- { { subclass, main, oil, poison, low } ... } for each equipped weapon
function bags.ReadWeapons()
    local out = {}
    for _, w in ipairs({ { INVSLOT_MAINHAND, Enum.WeaponSlot.MainHand, true }, { INVSLOT_OFFHAND, Enum.WeaponSlot.OffHand } }) do
        local subclass = WeaponSubclass(w[1])
        if subclass then
            local oil, poison, low = ReadEnchants(w[2])
            out[#out + 1] = { subclass = subclass, main = w[3], oil = oil, poison = poison, low = low }
        end
    end
    return out
end

local function Fits(entry, weapon)
    return entry.on == "any" or (entry.on == "sharp" and SHARP[weapon.subclass])
        or (entry.on == "blunt" and BLUNT[weapon.subclass]) or false
end

-- hand: "main", "off" or "both", where the item should go.
local function WeaponStatus(entry, weapons, soon, hand)
    local what = entry.poison and "poison" or "oil or stone"
    local bare, covered, unfit = {}, false, false
    local low
    for _, w in ipairs(weapons) do -- the main hand comes first
        if Fits(entry, w) and (hand == "both" or (hand == "main") == (w.main == true)) then
            local weapon = { slot = w.main and INVSLOT_MAINHAND or INVSLOT_OFFHAND, name = w.main and "Main hand" or "Off hand" }
            weapon.left = w[entry.poison and "poison" or "oil"]
            if not weapon.left then
                bare[#bare + 1] = weapon
            else
                covered = true
                if entry.poison and w.low and soon > 0 then weapon.left = 0 end
                if weapon.left < soon and (not low or weapon.left < low.left) then low = weapon end
            end
        elseif Fits(entry, w) then
            unfit = true
        end
    end
    if bare[1] then
        local where = bare[2] and "Both hands have" or bare[1].name .. " has"
        -- Only the first of two hands: each use covers one.
        return "missing", where .. " no " .. what, bare[1].slot, { (entry.poison and "poison" or "weapon") .. bare[1].slot }
    end
    if low then return "expiring", low.name .. " " .. what .. " is running out", low.slot end
    if covered then return "active", "Weapon already has " .. (entry.poison and "a poison" or "an oil or stone") end
    if unfit then return "unfit", "Doesn't fit the hand you chose" end
end

---------------------------------------------------------------------------------------------------
-- Status of one consumable:
--   "missing"   using it gives you something you don't have
--   "expiring"  you have it, but it runs out soon
--   "blocked"   a class buff makes it useless right now
--   "active"    already covered by this or a better buff
--   "unfit"     a weapon item that only fits the hand you didn't choose
--   nil         a weapon item that fits none of your weapons
-- Second return is the reason, shown in the tooltip; third the weapon slot a weapon item should go on;
-- fourth, for "missing", the list of slots it would fill.
-- ctx = { state, weapons, soon }; hand: for weapon items, see WeaponStatus, both without it.
---------------------------------------------------------------------------------------------------
function bags.GetStatus(entry, ctx, hand)
    if entry.on then return WeaponStatus(entry, ctx.weapons, ctx.soon, hand or entry.hand or "both") end

    local missing, expiring, active, blocked
    local slots = {}
    for slot, value in pairs(entry.gives) do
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
    if missing then return "missing", "Not active: " .. missing, nil, slots end
    if expiring then return "expiring", expiring end
    if active then return "active", active end
    if blocked then return "blocked", blocked end
end
