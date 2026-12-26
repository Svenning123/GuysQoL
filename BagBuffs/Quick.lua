-- Bag indicators: "quick use". While a consumable marked with a star is missing its buff, the bag icon and the
-- screen icon show that consumable, and clicking the icon uses it. Everything else you carry is left alone.
-- The order is the player's own: the list in the options (QuickList.lua), from the top down. The one exception is
-- a meal: until it has made you well fed, items that would end it are skipped.
--
-- Using an item takes a secure button, and whatever that is attached to becomes protected in combat. So there is
-- one button, belonging to UIParent, that is laid over an icon by screen position while the mouse is on it.

local _, ns = ...
local bags = ns.modules.bags

bags.ICON = "Interface\\Icons\\INV_Potion_97"

local current       -- what a click uses now: { id, name, weapon, slots, busy, meal }, or nil
local remaining = 0 -- quick use buffs that are missing
local button, owner -- the secure button and the icon it lies on
local hosts = {}

---------------------------------------------------------------------------------------------------
-- The list of the character being played: item IDs, the first one is used first
---------------------------------------------------------------------------------------------------
function bags.GetQuickList()
    local guid = UnitGUID("player")
    local list = bags.db.quickLists[guid]
    if not list then
        list = {}
        -- Until 0.12.0 all characters shared their stars, without an order.
        local groups, loaded = {}, true
        for id in pairs(bags.db.quick) do
            list[#list + 1] = id
            groups[id] = bags.GetGroup(id)
            if not groups[id] then groups[id], loaded = math.huge, false end
        end
        table.sort(list, function(a, b)
            if groups[a] ~= groups[b] then return groups[a] < groups[b] end
            return a < b
        end)
        -- Food is only known once its data has loaded. Until then the order isn't final.
        if loaded then bags.db.quickLists[guid] = list end
    end
    return list
end

-- The same list, about to be changed by the player: from now on it is theirs.
local function EditQuickList()
    local list = bags.GetQuickList()
    bags.db.quickLists[UnitGUID("player")] = list
    return list
end

function bags.IsQuick(itemID) return tContains(bags.GetQuickList(), bags.GetQuickID(itemID)) == true end

local function ListChanged()
    bags.RefreshQuickList()
    bags.Refresh()
end

-- The hand a weapon item goes on: "main", "off" or "both", nil for everything else. Chosen in the menu or the
-- options; until then it is the item's own default.
function bags.GetHand(itemID)
    local entry = bags.GetEntry(itemID)
    if not entry or not entry.on then return nil end
    local hands = bags.db.quickHands[UnitGUID("player")]
    return hands and hands[bags.GetQuickID(itemID)] or entry.hand or "both"
end

function bags.SetHand(itemID, hand)
    local guid = UnitGUID("player")
    local hands = bags.db.quickHands[guid] or {}
    bags.db.quickHands[guid] = hands
    hands[bags.GetQuickID(itemID)] = hand
    ListChanged()
end

local NEXT_HAND = { main = "off", off = "both", both = "main" }
function bags.CycleHand(itemID) bags.SetHand(itemID, NEXT_HAND[bags.GetHand(itemID)]) end

function bags.ShowHandTooltip(owner)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Weapon hand", 1, 1, 1)
    GameTooltip:AddLine("Which weapon this goes on: the main hand, the off hand, or both, main hand first. Click to change.", nil, nil, nil, true)
    GameTooltip:Show()
end

-- New ones go to the bottom.
function bags.SetQuick(itemID, on)
    itemID = bags.GetQuickID(itemID)
    local list = EditQuickList()
    for i = #list, 1, -1 do
        if list[i] == itemID then
            if on then return end
            table.remove(list, i)
        end
    end
    if on then list[#list + 1] = itemID end
    ListChanged()
end

-- by: -1 moves it up one place, 1 down.
function bags.MoveQuick(itemID, by)
    local list = EditQuickList()
    for i, id in ipairs(list) do
        if id == itemID then
            if list[i + by] then list[i], list[i + by] = list[i + by], id end
            break
        end
    end
    ListChanged()
end

---------------------------------------------------------------------------------------------------
-- Choosing the item
---------------------------------------------------------------------------------------------------
-- Clicked items whose buff isn't there yet: itemID -> { slots, count, at, wait, max, used, food, eaten }. The icon
-- stays on a clicked item until it has really been used (you have one less). After that, until the buff arrives,
-- nothing for the same slot is offered, so clicking fast can't use up a second one.
local pending = {}
local GCD = 1.5
local FAILED, FAILED_WEAPON = 1.5, 4 -- seconds after which an unchanged item count means it wasn't used; oils have a cast time
local ARRIVE, ARRIVE_FOOD = 6, 35    -- longest wait for the buff; Well Fed only comes after eating for a while
local MEAL, MEAL_LIMIT = 10, 15      -- seconds of eating until Well Fed; past the limit it was food without a buff

local function Overlaps(a, b)
    for _, slot in ipairs(a) do
        if tContains(b, slot) then return true end
    end
    return false
end

-- When the meal began that is about to make you well fed, or nil. Well Fed from before the meal doesn't count.
-- Right after a click on food its buff isn't there yet, so the click counts until then.
local function GetMeal(state)
    local since = state and state.eatingSince
    if since and GetTime() - since < MEAL_LIMIT and (state.fedSince or 0) <= since then return since end
    for _, p in pairs(pending) do
        if p.food and not p.eaten and GetTime() - p.at < p.wait then return p.at end
    end
end

local function PrunePending(items, active, state)
    local byID = {}
    for _, item in ipairs(items) do byID[item.id] = item end
    for id, p in pairs(pending) do
        local item, elapsed = byID[id], GetTime() - p.at
        if C_Item.GetItemCount(id) < p.count then p.used = true end
        local arrived = active[id] or (item and (item.status ~= "missing" or not Overlaps(item.slots, p.slots)))
        local failed = elapsed >= p.wait and not p.used
        -- A second of slack: the meal's time comes from the server.
        if p.food and state.eatingSince and state.eatingSince > p.at - 1 then p.eaten = true end
        local stopped = p.eaten and not state.eatingSince -- stood up too early
        if arrived or failed or stopped or elapsed >= p.max then pending[id] = nil end
    end
end

local function IsWaiting(item)
    for _, p in pairs(pending) do
        if Overlaps(item.slots, p.slots) then return true end
    end
    return false
end

-- The item's cooldown (its own or the global one): seconds left and full length, 0 when it's ready.
local function GetCooldown(itemID)
    local start, duration = C_Container.GetItemCooldown(itemID)
    if not start or issecretvalue(start) or issecretvalue(duration) or duration == 0 then return 0, 0 end
    return math.max(start + duration - GetTime(), 0), duration
end

-- Whether the game would accept a click right now.
local function IsReady(itemID)
    return GetCooldown(itemID) == 0 and not UnitCastingInfo("player")
end

local mealTimer -- the meal whose limit has a refresh waiting; nothing else happens at that moment

-- items: what CollectUsable found, or nil while buffs can't be read. state: from ReadBuffs. Call before drawing the
-- icons.
function bags.UpdateQuick(items, active, state)
    current, remaining = nil, 0
    if not items then return end
    PrunePending(items, active, state)
    local meal = GetMeal(state)
    if meal and meal ~= mealTimer then
        mealTimer = meal
        C_Timer.After(meal + MEAL_LIMIT - GetTime() + 0.1, bags.Refresh)
    end
    local byID, quick = {}, {}
    for _, item in ipairs(items) do -- of a poison the highest rank
        local id = bags.GetQuickID(item.id)
        if not byID[id] or bags.GetEntry(item.id).rank > bags.GetEntry(byID[id].id).rank then byID[id] = item end
    end
    for _, id in ipairs(bags.GetQuickList()) do
        local item = byID[id]
        if item and item.status == "missing" then quick[#quick + 1] = item end
    end
    remaining = bags.CountMissing(quick)
    for _, item in ipairs(quick) do -- clicked, and not known to be used yet
        if pending[item.id] and not pending[item.id].used then
            current = { id = item.id, name = item.name, busy = true }
            return
        end
    end
    local pick -- an item with a longer cooldown of its own shouldn't hold up the others
    local held -- the first one that has to wait for the meal
    for _, item in ipairs(quick) do
        if meal and bags.BreaksEating(item.id) then
            held = held or item
        elseif not IsWaiting(item) then
            local left, duration = GetCooldown(item.id)
            if left == 0 or duration <= GCD then pick = item break end
            pick = pick or item
        end
    end
    if pick then
        current = { id = pick.id, name = pick.name, weapon = pick.weapon, slots = pick.slots }
    elseif held then
        current = { id = held.id, name = held.name, weapon = held.weapon, busy = true, meal = meal }
    elseif quick[1] then
        current = { id = quick[1].id, name = quick[1].name, busy = true }
    end
end

function bags.HasQuick() return current ~= nil end

---------------------------------------------------------------------------------------------------
-- The button
---------------------------------------------------------------------------------------------------
-- Attributes shared with the menu rows. Only out of combat.
function bags.SetUse(b, item)
    if item then
        b:SetAttribute("item", "item:" .. item.id)
        b:SetAttribute("unit", not item.weapon and "player" or nil) -- scrolls go on you, not your target
        b:SetAttribute("target-slot", item.weapon)                  -- weapon items go on the weapon that needs one
    end
    b:SetAttribute("type", item and "item" or nil)
end

local function HideButton()
    if button and button:IsShown() and not InCombatLockdown() then
        button:Hide()
        owner = nil
    end
end

local function ShowTooltip()
    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    local what = current.meal and current.weapon and "After eating: " or current.busy and "Waiting for the buff: " or "Click to use: "
    local hand = current.weapon and (current.weapon == INVSLOT_MAINHAND and " (main hand)" or " (off hand)") or ""
    GameTooltip:AddLine(what .. current.name .. hand, 1, 1, 1)
    if remaining > 1 then GameTooltip:AddLine("Quick use buffs missing: " .. remaining, 0.6, 0.6, 0.6) end
    GameTooltip:Show()
end

local function UpdateButton()
    bags.SetUse(button, not current.busy and current or nil)
    button.itemID = current.id
    if GameTooltip:IsOwned(button) then ShowTooltip() end
end

-- A click the game would refuse, during the global cooldown or a cast, is swallowed. The item stays on offer, so
-- clicking on uses it as soon as it's ready. So is one that would end a meal begun since the last refresh.
local swallowed = false

local function BeforeClick()
    if InCombatLockdown() or not current or current.busy then return end
    local endsMeal = bags.BreaksEating(current.id) and GetMeal(bags.ReadBuffs())
    if IsReady(current.id) and not endsMeal then return end
    swallowed = true
    bags.SetUse(button, nil)
end

local function OnClicked()
    if swallowed then
        swallowed = false
        if current and not InCombatLockdown() then UpdateButton() end
        return
    end
    if not current or current.busy or InCombatLockdown() then return end
    local food = tContains(current.slots, "wellfed")
    local wait = current.weapon and FAILED_WEAPON or FAILED
    local max = food and ARRIVE_FOOD or ARRIVE
    pending[current.id] = { slots = current.slots, count = C_Item.GetItemCount(current.id), at = GetTime(), wait = wait, max = max,
        food = food }
    current.busy = true
    UpdateButton() -- at once: the next click must not use the same item again
    bags.Refresh()
    C_Timer.After(wait + 0.1, bags.Refresh)
    C_Timer.After(max + 0.1, bags.Refresh)
end

local function CreateButton()
    button = CreateFrame("Button", "GuysQoLQuickUse", UIParent, "SecureActionButtonTemplate")
    button:Hide()
    button:SetFrameStrata("DIALOG")
    button:RegisterForClicks("LeftButtonUp")
    button:SetAttribute("useOnKeyDown", false) -- one click, one use, whatever the action bar setting is
    button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    button:SetScript("PreClick", BeforeClick)
    button:SetScript("PostClick", OnClicked)
    button:SetScript("OnEnter", ShowTooltip)
    button:SetScript("OnLeave", GameTooltip_Hide)
    button:SetScript("OnUpdate", function()
        if not owner or not owner:IsVisible() or not owner:IsMouseOver() then HideButton() end
    end)
end

-- Lays the button over the icon under the mouse, or takes it away when there is nothing to use.
local function PlaceButton(host)
    if InCombatLockdown() then return end
    if not current or IsControlKeyDown() or (host.IsMoving and host.IsMoving()) then
        if owner == host then HideButton() end
        return
    end
    if not button then CreateButton() end
    owner = host
    local scale = host:GetEffectiveScale() / UIParent:GetEffectiveScale()
    local width, height = host:GetSize()
    button:SetSize(width * scale, height * scale)
    button:ClearAllPoints()
    button:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", host:GetLeft() * scale, host:GetTop() * scale)
    UpdateButton()
    button:Show()
end
bags.PlaceQuickButton = PlaceButton -- for an icon's OnEnter

function bags.RefreshQuickButton()
    for _, host in ipairs(hosts) do
        if host:IsVisible() and host:IsMouseOver() then PlaceButton(host) return end
    end
    HideButton()
end

---------------------------------------------------------------------------------------------------
-- The icons
---------------------------------------------------------------------------------------------------
function bags.AddQuickHost(host)
    hosts[#hosts + 1] = host
    host.cooldown = CreateFrame("Cooldown", nil, host, "CooldownFrameTemplate")
    host.cooldown:SetAllPoints()
    host.cooldown:SetHideCountdownNumbers(true)
    host.cooldown:SetDrawEdge(false)
    -- Keeps the number above the cooldown.
    local front = CreateFrame("Frame", nil, host)
    front:SetAllPoints()
    front:SetFrameLevel(host.cooldown:GetFrameLevel() + 1)
    host.count:SetParent(front)
    host.border = CreateFrame("Frame", nil, host, "BackdropTemplate")
    host.border:SetPoint("TOPLEFT", -1, 1)
    host.border:SetPoint("BOTTOMRIGHT", 1, -1)
    host.border:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    host.border:SetBackdropBorderColor(1, 0.8, 0.2, 1)
    host.border:Hide()
end

local function DrawHostCooldown(host)
    host.itemID = current and current.id
    if current and current.meal then
        CooldownFrame_Set(host.cooldown, current.meal, MEAL, 1)
    elseif current then
        bags.DrawCooldown(host)
    else
        CooldownFrame_Set(host.cooldown, 0, 0, 0)
    end
end

-- Draws an icon as the item to use. Returns false when there is none, and the icon should look normal.
function bags.DrawQuick(host)
    host.border:SetShown(current ~= nil)
    DrawHostCooldown(host)
    host.texture:SetTexture(current and C_Item.GetItemIconByID(current.id) or bags.ICON)
    if not current then return false end
    host.texture:SetDesaturated(current.busy == true)
    host.count:SetText(remaining)
    return true
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "PLAYER_REGEN_DISABLED", "MODIFIER_STATE_CHANGED", "BAG_UPDATE_COOLDOWN", "SPELL_UPDATE_COOLDOWN" }) do
    events:RegisterEvent(event)
end
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then -- just before lockdown, the last moment the button can be hidden
        HideButton()
    elseif event == "MODIFIER_STATE_CHANGED" then -- Ctrl-click belongs to the icon underneath
        bags.RefreshQuickButton()
    else
        for _, host in ipairs(hosts) do
            if host:IsVisible() then DrawHostCooldown(host) end
        end
    end
end)
