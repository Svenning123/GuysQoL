-- Bag indicators: which role you play, to leave out consumables that do nothing for you.
-- Manual setting > assigned tank/healer role > talents > class.

local _, ns = ...
local bags = ns.modules.bags

bags.ROLES = { "TANK", "HEALER", "CASTER", "MELEE", "HUNTER" }

-- Forever has no specs; a tree is a talent node group, and the one with most points decides.
local TREE_ROLE = {
    [11582] = "CASTER", [11594] = "CASTER", [11601] = "CASTER", -- Mage
    [11328] = "CASTER", [11347] = "MELEE",  [11340] = "HEALER", -- Druid
    [11372] = "HUNTER", [11371] = "HUNTER", [11370] = "HUNTER", -- Hunter
    [11486] = "HEALER", [11541] = "TANK",   [11559] = "MELEE",  -- Paladin
    [11608] = "HEALER", [11615] = "HEALER", [11622] = "CASTER", -- Priest
    [11580] = "MELEE",  [11573] = "MELEE",  [11572] = "MELEE",  -- Rogue
    [11326] = "CASTER", [11363] = "MELEE",  [11362] = "HEALER", -- Shaman
    [11629] = "CASTER", [11636] = "CASTER", [11637] = "CASTER", -- Warlock
    [11650] = "MELEE",  [11657] = "MELEE",  [11670] = "TANK",   -- Warrior
}
local FERAL, FERAL_CAT_NODE = 11347, 104945 -- 3/3 Shredding Attacks = cat, otherwise bear

local CLASS_ROLE = {
    WARRIOR = "MELEE", ROGUE = "MELEE", HUNTER = "HUNTER", MAGE = "CASTER", WARLOCK = "CASTER",
    PRIEST = "HEALER", PALADIN = "HEALER", SHAMAN = "HEALER", DRUID = "HEALER",
}

local function ReadTalents()
    local configID = C_ClassTalents.GetActiveConfigID()
    local config = configID and C_Traits.GetConfigInfo(configID)
    local treeID = config and config.treeIDs[1]
    if not treeID then return nil end

    local ids = {}
    for _, group in ipairs(C_Traits.GetGroupDisplayInfoByTreeID(treeID)) do
        if TREE_ROLE[group.groupID] then ids[#ids + 1] = group.groupID end
    end
    if #ids == 0 then return nil end

    local best, most = nil, 0
    for _, info in ipairs(C_Traits.GetGroupCurrencyInfo(configID, ids)) do
        local currency = info.currencyInfos[1]
        if currency and currency.spent > most then best, most = info.traitNodeGroupID, currency.spent end
    end
    if best == FERAL then
        local node = C_Traits.GetNodeInfo(configID, FERAL_CAT_NODE)
        if not node or node.ranksPurchased < 3 then return "TANK" end
    end
    return best and TREE_ROLE[best]
end

local talentRole
function bags.ForgetTalents() talentRole = nil end

function bags.GetRole()
    if bags.db.role ~= "AUTO" then return bags.db.role end
    local assigned = UnitGroupRolesAssigned("player")
    if assigned == "TANK" or assigned == "HEALER" then return assigned end
    if not talentRole then
        -- Talents aren't readable for a moment after login or a respec: fall back to the class until they are.
        local ok, role = pcall(ReadTalents)
        talentRole = ok and role or nil
    end
    return talentRole or CLASS_ROLE[select(2, UnitClass("player"))]
end
