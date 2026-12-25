-- Keeps track of the open loot rolls and of the per-character "always do this" rules.
--
-- A roll is only dropped when the game says it is over (CANCEL_LOOT_ROLL), never on the click itself. So when
-- the game refuses a choice, or asks to confirm a bind on pickup item, the item stays available.

local _, ns = ...
local loot = ns.NewModule("loot")

loot.defaults = { enabled = true, size = 100, rules = {} }
loot.CHOICES = { "need", "greed", "pass" }
loot.LABELS = { need = "Need", greed = "Greed", pass = "Pass" }
loot.MAX_ROWS = 4

local ROLL_TYPE = { pass = 0, need = 1, greed = 2 }
local TRANSMOG = 4        -- takes the place of greed on items that offer it
local ANSWER_TIME = 2     -- seconds the game gets to accept a choice before the item can be clicked again
local TEST_KEY = "^test:" -- rules made on test items; they never match real loot and are dropped at login

local rolls = {} -- by rollID: every open roll
local queue = {} -- the rolls to show, in order; the window draws the first MAX_ROWS
loot.queue = queue

---------------------------------------------------------------------------------------------------
-- Rules
---------------------------------------------------------------------------------------------------
-- The rules of the character being played.
function loot.GetRules()
    local guid = UnitGUID("player")
    local rules = loot.db.rules[guid]
    if not rules then
        rules = {}
        loot.db.rules[guid] = rules
    end
    return rules
end

function loot.SetRule(roll, choice)
    loot.GetRules()[roll.key] = { roll = choice, name = roll.name, quality = roll.quality, icon = roll.icon }
    loot.RefreshRuleList()
end

function loot.RemoveRule(key)
    loot.GetRules()[key] = nil
    loot.RefreshRuleList()
end

---------------------------------------------------------------------------------------------------
-- Rolls
---------------------------------------------------------------------------------------------------
function loot.ColorName(item)
    local _, _, _, hex = C_Item.GetItemQualityColor(item.quality or 1)
    return "|c" .. hex .. item.name .. "|r"
end

-- Share of the time that is left, 0 to 1.
function loot.TimeLeft(roll)
    return math.min(math.max((roll.expires - GetTime()) / roll.duration, 0), 1)
end

-- New rolls never move the ones already on screen; the waiting ones are ordered by who runs out first.
local function Enqueue(roll)
    if tContains(queue, roll) then return end
    local at = #queue + 1
    while at > loot.MAX_ROWS + 1 and queue[at - 1].expires > roll.expires do at = at - 1 end
    table.insert(queue, at, roll)
    loot.UpdateWindow()
end

local function Remove(id)
    local roll = rolls[id]
    if not roll then return end
    if roll.pending and roll.auto then
        ns.Print("automatic " .. roll.auto .. " on " .. (roll.link or loot.ColorName(roll)))
    end
    rolls[id] = nil
    for i, queued in ipairs(queue) do
        if queued == roll then table.remove(queue, i) break end
    end
    loot.UpdateWindow()
end

-- The game didn't take the choice (yet): let the player choose.
local function Reopen(roll)
    if rolls[roll.id] ~= roll then return end
    roll.pending, roll.auto = nil, nil
    Enqueue(roll)
    loot.UpdateWindow()
end

function loot.Roll(roll, choice)
    if rolls[roll.id] ~= roll or roll.pending or roll.blocked[choice] then return end
    local attempt = {}
    roll.pending = attempt
    C_Timer.After(ANSWER_TIME, function()
        if roll.pending == attempt then Reopen(roll) end
    end)
    loot.UpdateWindow()
    if roll.test then
        loot.AnswerTest(roll, choice, attempt)
        return
    end
    RollOnLoot(roll.id, choice == "greed" and roll.canTransmog and TRANSMOG or ROLL_TYPE[choice])
end

local function Start(roll)
    rolls[roll.id] = roll
    local rule = loot.db.enabled and loot.GetRules()[roll.key]
    if rule and not roll.blocked[rule.roll] then
        roll.auto = rule.roll
        loot.Roll(roll, rule.roll)
    else
        Enqueue(roll)
    end
end

local function Add(id, duration, attempt)
    if rolls[id] then return end
    local icon, name, count, quality, _, canNeed, canGreed, _, reasonNeed, reasonGreed, _, _, canTransmog = GetLootRollItemInfo(id)
    if not name then
        -- Not loaded yet, or already over. Blizzard's window is hidden, so don't give up right away.
        attempt = attempt or 1
        if attempt < 10 then C_Timer.After(0.3, function() Add(id, duration, attempt + 1) end) end
        return
    end
    local link = GetLootRollItemLink(id)
    local left = GetLootRollTimeLeft(id) or 0
    if not duration or duration <= 0 then duration = math.max(left, 1) end
    if left <= 0 or left > duration then left = duration end
    Start({
        id = id, name = name, icon = icon, count = count, quality = quality, link = link, canTransmog = canTransmog,
        -- With the name, because items like "... of the Bear" and "... of the Eagle" share their ID.
        key = (link and link:match("item:(%d+)") or "?") .. ":" .. name,
        duration = duration / 1000, expires = GetTime() + left / 1000,
        -- What the game itself doesn't allow on this item, and why.
        blocked = { need = not canNeed, greed = not canGreed and not canTransmog },
        reasons = {
            need = not canNeed and reasonNeed and _G["LOOT_ROLL_INELIGIBLE_REASON" .. reasonNeed] or nil,
            greed = not canGreed and not canTransmog and reasonGreed and _G["LOOT_ROLL_INELIGIBLE_REASON" .. reasonGreed] or nil,
        },
    })
end

-- Rolls that were already open, after a reload or a loading screen.
local function AddOpenRolls()
    for _, id in ipairs(GetActiveLootRollIDs() or {}) do
        Add(id, C_Loot.GetLootRollDuration(id))
    end
end

-- In case the game never told us that a roll ended.
local function RemoveStale()
    for id, roll in pairs(rolls) do
        if roll.test then
            if GetTime() >= roll.expires then Remove(id) end
        elseif not select(2, GetLootRollItemInfo(id)) then
            Remove(id)
        end
    end
end

---------------------------------------------------------------------------------------------------
-- Blizzard's own roll windows
---------------------------------------------------------------------------------------------------
-- They keep running, only invisible and click-through: hiding them for real confuses their bookkeeping, and
-- this way they can come back in the middle of a roll.
local mouse = {}

local function SetMouse(frame, on)
    if mouse[frame] == nil then mouse[frame] = frame:IsMouseEnabled() end
    frame:EnableMouse(on and mouse[frame])
    for _, child in ipairs({ frame:GetChildren() }) do SetMouse(child, on) end
end

local function ShowBlizzardWindows(on)
    for i = 1, 4 do
        local frame = _G["GroupLootFrame" .. i]
        if frame then
            frame:SetAlpha(on and 1 or 0)
            SetMouse(frame, on)
        end
    end
end

---------------------------------------------------------------------------------------------------
-- Test items
---------------------------------------------------------------------------------------------------
local TEST_ITEMS = {
    { 20725, "Nexus Crystal", 4 }, { 12811, "Righteous Orb", 2 }, { 13468, "Black Lotus", 2 },
    { 12363, "Arcane Crystal", 2 }, { 7076, "Essence of Earth", 2 }, { 7078, "Essence of Fire", 2 },
    { 14344, "Large Brilliant Shard", 3 },
}

local NO_NEED = 12363  -- one item plays "you can't need this", to see what that looks like
local TEST_DELAY = 0.4 -- roughly how long the game takes to answer

function loot.AnswerTest(roll, choice, attempt)
    C_Timer.After(TEST_DELAY, function()
        if rolls[roll.id] ~= roll or roll.pending ~= attempt then return end
        if not roll.auto then ns.Print("test: " .. choice .. " on " .. loot.ColorName(roll)) end
        Remove(roll.id)
    end)
end

local function ClearTest()
    local found = false
    for id, roll in pairs(rolls) do
        if roll.test then
            roll.pending = nil
            Remove(id)
            found = true
        end
    end
    return found
end

function loot.ToggleTest()
    if not loot.db.enabled then loot.SetEnabled(true) end
    if ClearTest() then return end
    local automatic = 0
    for i, item in ipairs(TEST_ITEMS) do
        local id, name, quality = item[1], item[2], item[3]
        local roll = {
            id = "test" .. i, test = true, key = "test:" .. id, itemID = id, name = name, quality = quality, count = 1,
            icon = C_Item.GetItemIconByID(id), duration = 60, expires = GetTime() + 60 + i,
            blocked = { need = id == NO_NEED }, reasons = { need = id == NO_NEED and "Test: you can't need this one" or nil },
        }
        if loot.GetRules()[roll.key] then automatic = automatic + 1 end
        Start(roll)
    end
    ns.Print(#TEST_ITEMS .. " test items" .. (automatic > 0 and ", " .. automatic .. " rolled automatically" or "")
        .. ". Ctrl-click an item's name to unlock the window, drag it, and Ctrl-click again to lock. Do the same again to clear them.")
end

---------------------------------------------------------------------------------------------------
-- Module
---------------------------------------------------------------------------------------------------
local handlers = {
    START_LOOT_ROLL = function(id, duration) Add(id, duration) end,
    PLAYER_ENTERING_WORLD = AddOpenRolls,
    CANCEL_LOOT_ROLL = Remove,
    MAIN_SPEC_NEED_ROLL = Remove, -- our need was accepted; the game sends the result right away
    CANCEL_ALL_LOOT_ROLLS = function()
        for id, roll in pairs(rolls) do
            if not roll.test then
                roll.auto = nil
                Remove(id)
            end
        end
    end,
    CONFIRM_LOOT_ROLL = function(id) -- the game shows its own question; keep the item until it is answered
        if rolls[id] then Reopen(rolls[id]) end
    end,
}

-- If this client ever stops addons from rolling, give Blizzard's windows back.
local function OnBlocked(addon, func)
    if addon ~= "GuysQoL" or not tostring(func):find("RollOnLoot") then return end
    ShowBlizzardWindows(true)
    ns.Print("the game doesn't let addons roll here, so its own loot windows are back.")
end
handlers.ADDON_ACTION_BLOCKED, handlers.ADDON_ACTION_FORBIDDEN = OnBlocked, OnBlocked

function loot.SetEnabled(on)
    loot.db.enabled = on
    ShowBlizzardWindows(not on)
    loot.UpdateWindow()
end

function loot.OnLogin()
    local rules = loot.GetRules()
    for key in pairs(rules) do
        if key:find(TEST_KEY) then rules[key] = nil end
    end
    loot.CreateWindow()
    loot.SetEnabled(loot.db.enabled)

    local events = CreateFrame("Frame")
    for event in pairs(handlers) do events:RegisterEvent(event) end
    events:SetScript("OnEvent", function(_, event, ...) handlers[event](...) end)
    C_Timer.NewTicker(1, RemoveStale)

    if loot.db.enabled and C_AddOns.IsAddOnLoaded("HolyRollForever") then
        ns.Print("HolyRollForever is also on, so you'll see two loot roll windows. Turn one of them off.")
    end
end

loot.help = {
    "/guys loot: turn the loot roll window on/off",
    "/guys loot test: show or clear test items  |  reset its place and size",
    "/guys loot list: this character's automatic rolls",
}

function loot.OnSlash(cmd)
    local db = loot.db
    if cmd == "" then
        loot.SetEnabled(not db.enabled)
        ns.Print("loot roll window " .. (db.enabled and "on." or "off."))
    elseif cmd == "test" then
        loot.ToggleTest()
    elseif cmd == "reset" then
        db.left, db.top, db.size = nil, nil, 100
        loot.PlaceWindow()
    elseif cmd == "list" then
        if not ns.OpenOptions(loot.category) then ns.Print("the options can't be opened in combat.") end
    else
        for _, line in ipairs(loot.help) do ns.Print(line) end
    end
end
