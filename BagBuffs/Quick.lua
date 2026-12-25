-- Bag indicators: "quick use". While a consumable marked with a star is missing its buff, the bag icon and the
-- screen icon show that consumable, and clicking the icon uses it. Everything else you carry is left alone.
--
-- Using an item takes a secure button, and whatever that is attached to becomes protected in combat. So there is
-- one button, belonging to UIParent, that is laid over an icon by screen position while the mouse is on it.

local _, ns = ...
local bags = ns.modules.bags

bags.ICON = "Interface\\Icons\\INV_Potion_97"

local current       -- what a click uses now: { id, name, weapon, slots, busy }, or nil
local remaining = 0 -- quick use buffs that are missing
local button, owner -- the secure button and the icon it lies on
local hosts = {}

---------------------------------------------------------------------------------------------------
-- Choosing the item
---------------------------------------------------------------------------------------------------
-- Clicked items whose buff isn't there yet: itemID -> { slots, count, at, wait, max, used }. The icon stays on a
-- clicked item until it has really been used (you have one less). After that, until the buff arrives, nothing for
-- the same slot is offered, so clicking fast can't use up a second one.
local pending = {}
local FAILED, FAILED_WEAPON = 1.5, 4 -- seconds after which an unchanged item count means it wasn't used; oils have a cast time
local ARRIVE, ARRIVE_FOOD = 6, 35    -- longest wait for the buff; Well Fed only comes after eating for a while

local function Overlaps(a, b)
    for _, slot in ipairs(a) do
        if tContains(b, slot) then return true end
    end
    return false
end

local function PrunePending(items, active)
    local byID = {}
    for _, item in ipairs(items) do byID[item.id] = item end
    for id, p in pairs(pending) do
        local item, elapsed = byID[id], GetTime() - p.at
        if C_Item.GetItemCount(id) < p.count then p.used = true end
        local arrived = active[id] or (item and (item.status ~= "missing" or not Overlaps(item.slots, p.slots)))
        local failed = elapsed >= p.wait and not p.used
        if arrived or failed or elapsed >= p.max then pending[id] = nil end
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

-- Seconds until you can do the next thing: the cast time or the global cooldown, whichever is longer, as reported
-- by the game. Eating is added by hand, because the food itself is used instantly.
local EATING, GCD, OIL_CAST = 10, 1.5, 3
local NO_GCD = { [9088] = true } -- Gift of Arthas, known from the game

function bags.UseTime(item)
    if tContains(item.slots, "wellfed") then return EATING end
    if NO_GCD[item.id] then return 0 end
    local _, spellID = C_Item.GetItemSpell(item.id)
    local info = spellID and C_Spell.GetSpellInfo(spellID)
    if not info then return item.weapon and OIL_CAST or GCD end -- not loaded yet
    local gcd
    if GetSpellBaseCooldown then gcd = select(2, GetSpellBaseCooldown(spellID)) end
    return math.max(info.castTime / 1000, gcd and gcd / 1000 or GCD)
end

-- items: what CollectUsable found, or nil while buffs can't be read. Call before drawing the icons.
function bags.UpdateQuick(items, active)
    current, remaining = nil, 0
    if not items then return end
    PrunePending(items, active)
    local quick = {}
    for _, item in ipairs(items) do
        if bags.db.quick[item.id] and item.status == "missing" then
            item.useTime = bags.UseTime(item)
            quick[#quick + 1] = item
        end
    end
    table.sort(quick, function(a, b) -- fastest first
        if a.useTime ~= b.useTime then return a.useTime < b.useTime end
        return a.name < b.name
    end)
    remaining = bags.CountMissing(quick)
    for _, item in ipairs(quick) do -- clicked, and not known to be used yet
        if pending[item.id] and not pending[item.id].used then
            current = { id = item.id, name = item.name, busy = true }
            return
        end
    end
    local pick -- an item with a longer cooldown of its own shouldn't hold up the others
    for _, item in ipairs(quick) do
        if not IsWaiting(item) then
            local left, duration = GetCooldown(item.id)
            if left == 0 or duration <= GCD then pick = item break end
            pick = pick or item
        end
    end
    if pick then
        current = { id = pick.id, name = pick.name, weapon = pick.weapon, slots = pick.slots }
    elseif quick[1] then
        current = { id = quick[1].id, name = quick[1].name, busy = true }
    end
end

function bags.HasQuick() return current ~= nil end

function bags.SetQuick(itemID, on)
    bags.db.quick[itemID] = on or nil
    bags.Refresh()
end

---------------------------------------------------------------------------------------------------
-- The button
---------------------------------------------------------------------------------------------------
-- Attributes shared with the menu rows. Only out of combat.
function bags.SetUse(b, item)
    if item then
        b:SetAttribute("item", "item:" .. item.id)
        b:SetAttribute("unit", not item.weapon and "player" or nil) -- scrolls go on you, not your target
        b:SetAttribute("target-slot", item.weapon)                  -- oils go on the weapon that needs one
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
    GameTooltip:AddLine((current.busy and "Waiting for the buff: " or "Click to use: ") .. current.name, 1, 1, 1)
    if remaining > 1 then GameTooltip:AddLine("Quick use buffs missing: " .. remaining, 0.6, 0.6, 0.6) end
    GameTooltip:Show()
end

local function UpdateButton()
    bags.SetUse(button, not current.busy and current or nil)
    button.itemID = current.id
    if GameTooltip:IsOwned(button) then ShowTooltip() end
end

-- A click the game would refuse, during the global cooldown or a cast, is swallowed. The item stays on offer, so
-- clicking on uses it as soon as it's ready.
local swallowed = false

local function BeforeClick()
    if InCombatLockdown() or not current or current.busy or IsReady(current.id) then return end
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
    pending[current.id] = { slots = current.slots, count = C_Item.GetItemCount(current.id), at = GetTime(), wait = wait, max = max }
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
    if current then bags.DrawCooldown(host) else CooldownFrame_Set(host.cooldown, 0, 0, 0) end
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
