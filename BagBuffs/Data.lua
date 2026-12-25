-- Bag indicators: which consumable gives what, and what doesn't stack.
--
-- Rules follow Wowhead's "Consumables for Raiding Overview Guide - Forever" (patch 1.60.1); IDs are from
-- Wowhead's Forever tooltips (item "Use:" spell = the buff). Food and scrolls are not listed here: their
-- effect is read from the item tooltip (Items.lua).

local _, ns = ...
local bags = ns.NewModule("bags")

---------------------------------------------------------------------------------------------------
-- Slots. Only one buff counts per slot.
--   exclusive   any buff in the slot blocks the others, whatever it gives; otherwise the highest wins
--   roles       roles that care about the slot (none = everybody); class exceptions in EXTRA_SLOTS
--   conflict    class buff (CLASS_BUFFS key) that makes this slot useless while it is up
---------------------------------------------------------------------------------------------------
bags.SLOTS = {
    flask   = { label = "Flask", exclusive = true },
    str     = { label = "Strength", roles = "TANK MELEE" },
    agi     = { label = "Agility", roles = "TANK MELEE HUNTER" },
    crit    = { label = "2% crit" },
    ap      = { label = "Attack power", roles = "TANK MELEE HUNTER" },
    sp      = { label = "Spell power", roles = "CASTER" },
    heal    = { label = "Healing", roles = "HEALER" },
    int     = { label = "Intellect", roles = "CASTER HEALER HUNTER", conflict = "int" },
    spi     = { label = "Spirit", roles = "CASTER HEALER", conflict = "spirit" },
    sta     = { label = "Stamina", conflict = "fort" }, -- scrolls
    hp      = { label = "Maximum health" }, -- stacks with Power Word: Fortitude (confirmed in game)
    armor   = { label = "Armor", roles = "TANK MELEE" },
    mp5     = { label = "Mana regeneration", roles = "CASTER HEALER HUNTER" },
    hp5     = { label = "Health regeneration", roles = "TANK" },
    phys    = { label = "Physical damage", roles = "TANK MELEE HUNTER" },
    arthas  = { label = "Gift of Arthas", roles = "TANK" },
    shadow  = { label = "Shadow power", roles = "CASTER", classes = "WARLOCK PRIEST" },
    nature  = { label = "Nature power", roles = "CASTER", classes = "SHAMAN DRUID" },
    fire    = { label = "Fire power", roles = "CASTER" },
    frost   = { label = "Frost power", roles = "CASTER", classes = "MAGE SHAMAN" },
    wellfed = { label = "Well Fed", exclusive = true },
    chili   = { label = "Dragonbreath Chili", exclusive = true },
    alcohol = { label = "Alcohol", exclusive = true },
    blasted = { label = "Blasted Lands buff", exclusive = true },
    zanza   = { label = "Zanza", exclusive = true },
    weapon  = { label = "Weapon oil/stone", exclusive = true },
}

-- Melee and tank classes that also use spell stats.
bags.EXTRA_SLOTS = {
    PALADIN = "sp int mp5 fire",
    SHAMAN  = "sp int mp5 nature",
}

-- Class buffs that cancel a slot, by buff name.
bags.CLASS_BUFFS = {
    ["Arcane Intellect"] = "int", ["Arcane Brilliance"] = "int",
    ["Divine Spirit"] = "spirit", ["Prayer of Spirit"] = "spirit",
    ["Power Word: Fortitude"] = "fort", ["Prayer of Fortitude"] = "fort",
}

-- Stat words in food and scroll tooltips -> the slot that says who wants them.
bags.STAT_SLOT = {
    ["strength"] = "str", ["agility"] = "agi", ["intellect"] = "int", ["spirit"] = "spi", ["stamina"] = "sta",
    ["armor"] = "armor", ["attack power"] = "ap", ["spell damage"] = "sp", ["spell power"] = "sp",
    ["healing"] = "heal",
}

-- Buffs from scrolls are named after the stat.
bags.SCROLL_BUFFS = {
    Strength = "str", Agility = "agi", Intellect = "int", Spirit = "spi", Stamina = "sta", Armor = "armor",
}

---------------------------------------------------------------------------------------------------
-- Consumables. gives = { slot = amount }. roles / classes narrow down who wants this one.
---------------------------------------------------------------------------------------------------
bags.CONSUMABLES = {
    -- Flasks (2 h, survive death)
    { item = 13510, spell = 17626, gives = { flask = 1 }, roles = "TANK MELEE HUNTER" }, -- titans
    { item = 13512, spell = 17628, gives = { flask = 1 }, roles = "CASTER" }, -- supreme
    { item = 13511, spell = 17627, gives = { flask = 1 }, roles = "HEALER CASTER HUNTER" }, -- wisdom
    { item = 13513, spell = 17629, gives = { flask = 1 }, roles = "TANK" }, -- chromatic
    { item = 13506, spell = 17624, gives = { flask = 1 }, roles = "TANK" }, -- petrify
    -- Natural flasks: +30 Stamina, the second stat only in Mount Hyjal, Hyjal Summit and the Barrow Deeps
    { item = 274273, spell = 1293740, gives = { flask = 1 }, roles = "CASTER HUNTER" }, -- natacc
    { item = 274274, spell = 1293741, gives = { flask = 1 }, roles = "HEALER HUNTER" }, -- natagg
    { item = 274275, spell = 1293742, gives = { flask = 1 }, roles = "MELEE TANK" }, -- natprec
    { item = 274276, spell = 1293743, gives = { flask = 1 }, roles = "HEALER CASTER" }, -- natswift
    -- Strength
    { item = 12451, spell = 16323, gives = { str = 30 } }, -- jujupower
    { item = 9206, spell = 11405, gives = { str = 25 } }, -- greaterstr
    { item = 250351, spell = 1250986, gives = { str = 25, crit = 2 } }, -- grizzly
    { item = 13453, spell = 17537, gives = { str = 18 } }, -- bruteforce
    -- Agility
    { item = 13452, spell = 17538, gives = { agi = 25, crit = 2 } }, -- mongoose
    { item = 9187, spell = 11334, gives = { agi = 25 } }, -- greateragi
    { item = 250328, spell = 1250918, gives = { agi = 25, int = 25 } }, -- cunning
    -- Intellect / Spirit (+crit)
    { item = 250337, spell = 1250940, gives = { int = 25, crit = 2 } }, -- owl
    { item = 250338, spell = 1250941, gives = { spi = 25, crit = 2 } }, -- sages
    { item = 250348, spell = 1250981, gives = { spi = 25, crit = 2 } }, -- whale
    { item = 9179, spell = 11396, gives = { int = 25 } }, -- greaterint
    { item = 250354, spell = 1250989, gives = { int = 10 } }, -- intellect
    { item = 250353, spell = 1250988, gives = { int = 6 } }, -- lesserint
    { item = 250347, spell = 1250979, gives = { spi = 18 } }, -- greaterspi
    { item = 13447, spell = 17535, gives = { int = 18, spi = 18 } }, -- thesages
    -- Attack power
    { item = 12460, spell = 16329, gives = { ap = 40 } }, -- jujumight
    { item = 12820, spell = 17038, gives = { ap = 35 }, items = { 246948 } }, -- firewater
    -- Spell power / healing
    { item = 13454, spell = 17539, gives = { sp = 35 } }, -- greaterarcane
    { item = 9155, spell = 11390, gives = { sp = 20 } }, -- arcane
    { item = 250342, spell = 1250971, gives = { sp = 15 } }, -- lesserarcane
    { item = 247754, spell = 1245244, gives = { sp = 5 } }, -- minorarcane
    { item = 250333, spell = 1250926, gives = { heal = 40 } }, -- cleric
    -- Health / armor (Forever has no Stamina elixir; these raise maximum health)
    { item = 250329, spell = 1250920, gives = { hp = 400, armor = 500 } }, -- phalanx
    { item = 250335, spell = 1250931, gives = { hp = 400 } }, -- greaterfort
    { item = 250334, spell = 1250928, gives = { hp = 200 } }, -- fortitude
    { item = 3825, spell = 3593, gives = { hp = 120 } }, -- lesserfort
    { item = 2458, spell = 2378, gives = { hp = 27 } }, -- minorfort
    { item = 13445, spell = 11348, gives = { armor = 450 } }, -- greaterdef
    { item = 8951, spell = 11349, gives = { armor = 250 } }, -- defense
    { item = 3389, spell = 3220, gives = { armor = 150 } }, -- lesserdef
    { item = 5997, spell = 673, gives = { armor = 50 } }, -- minordef
    -- Regeneration
    { item = 250341, spell = 1250948, gives = { mp5 = 20 } }, -- greatermageblood
    { item = 20007, spell = 24363, gives = { mp5 = 12 } }, -- mageblood
    { item = 250340, spell = 1250944, gives = { mp5 = 6 } }, -- lessermageblood
    { item = 250339, spell = 1250942, gives = { mp5 = 3 } }, -- minormageblood
    { item = 250336, spell = 1250932, gives = { mp5 = 10, hp5 = 9 } }, -- wicked
    { item = 3826, spell = 3223, gives = { hp5 = 12 } }, -- trollsblood
    { item = 20004, spell = 24361, gives = { hp5 = 20 } }, -- majortroll
    -- Physical damage / Arthas
    { item = 247755, spell = 1245249, gives = { phys = 1 } }, -- minorforce
    { item = 5206, spell = 5665, gives = { phys = 1 } }, -- bogling
    { item = 9088, spell = 11371, gives = { arthas = 1 } }, -- arthas
    -- School damage (separate from general spell power)
    { item = 9264, spell = 11474, gives = { shadow = 40 } }, -- shadowpower
    { item = 250343, spell = 1250972, gives = { nature = 40 } }, -- naturepower
    { item = 6373, spell = 7844, gives = { fire = 10 }, classes = "MAGE WARLOCK SHAMAN" }, -- firepower
    { item = 21546, spell = 1310077, gives = { fire = 40 }, classes = "PALADIN PRIEST" }, -- holypower
    { item = 17708, spell = 21920, gives = { frost = 15 } }, -- frostpower
    -- Food and drink
    { item = 21023, spell = 25661, gives = { wellfed = 1 } }, -- chimaerok
    { item = 12217, spell = 15852, gives = { chili = 1 }, roles = "TANK MELEE" }, -- chili
    { item = 21151, spell = 25804, gives = { alcohol = 15 } }, -- rumsey
    { item = 18284, spell = 22790, gives = { alcohol = 25 }, roles = "CASTER HEALER" }, -- kreeg
    -- Blasted Lands (one at a time, stacks with everything else)
    { item = 8410, spell = 10667, gives = { blasted = 1 }, roles = "TANK MELEE" }, -- roids
    { item = 8411, spell = 10668, gives = { blasted = 1 } }, -- lungjuice
    { item = 8412, spell = 10669, gives = { blasted = 1 }, roles = "TANK MELEE HUNTER" }, -- scorpok
    { item = 8423, spell = 10692, gives = { blasted = 1 }, roles = "CASTER HEALER HUNTER" }, -- cortex
    { item = 8424, spell = 10693, gives = { blasted = 1 }, roles = "CASTER HEALER" }, -- gizzard
    -- Zanza (one at a time)
    { item = 20079, spell = 24382, gives = { zanza = 1 } }, -- zanzaspirit
    { item = 20081, spell = 24383, gives = { zanza = 1 } }, -- zanzaswift
}

-- Weapon oils and stones. on: which weapons take it (see Status.lua).
bags.WEAPON_ITEMS = {
    [20749] = { on = "main", roles = "CASTER HEALER" }, -- Brilliant Wizard Oil
    [20748] = { on = "main", roles = "HEALER CASTER" }, -- Brilliant Mana Oil
    [20750] = { on = "main", roles = "CASTER HEALER" }, -- Wizard Oil
    [20747] = { on = "main", roles = "HEALER CASTER" }, -- Lesser Mana Oil
    [20746] = { on = "main", roles = "CASTER HEALER" }, -- Lesser Wizard Oil
    [20745] = { on = "main", roles = "HEALER CASTER" }, -- Minor Mana Oil
    [20744] = { on = "main", roles = "CASTER HEALER" }, -- Minor Wizard Oil
    [23123] = { on = "main", roles = "CASTER" },        -- Blessed Wizard Oil
    [3824]  = { on = "main", roles = "TANK MELEE" },    -- Shadow Oil
    [3829]  = { on = "main", roles = "TANK MELEE" },    -- Frost Oil
    [18262] = { on = "melee", roles = "TANK MELEE" },   -- Elemental Sharpening Stone
    [23122] = { on = "melee", roles = "TANK MELEE" },   -- Consecrated Sharpening Stone
    [12404] = { on = "sharp", roles = "TANK MELEE" },   -- Dense Sharpening Stone
    [12643] = { on = "blunt", roles = "TANK MELEE" },   -- Dense Weightstone
}
