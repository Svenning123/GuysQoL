-- Bag indicators: draws the status on the bag buttons. Bagnon's window is handled in Bagnon.lua.

local _, ns = ...
local bags = ns.modules.bags

bags.defaults = {
    enabled = true,
    role = "AUTO",
    soonMinutes = 5,     -- 0 turns "running out" off
    showGlow = true,     -- the green and orange highlight
    showBlocked = true,
    showList = true,
    showIndicator = true,
    indicatorSize = 36,
    weapons = true,
    quick = {},          -- itemID -> true: the icon may use it
    items = {},          -- itemID -> "always" / "never"
}

local COLORS = { missing = { 0.2, 1, 0.3 }, expiring = { 1, 0.75, 0.1 } }
bags.COLORS = COLORS
local MAX_LEVEL = 60

local overlays = setmetatable({}, { __mode = "k" }) -- item button -> overlay; nothing is stored on the button

local function GetOverlay(button)
    local o = overlays[button]
    if o then return o end
    o = CreateFrame("Frame", nil, button)
    o:SetAllPoints()
    o:SetFrameLevel(button:GetFrameLevel() + 5)

    o.glow = o:CreateTexture(nil, "OVERLAY")
    o.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    o.glow:SetBlendMode("ADD")
    o.glow:SetPoint("CENTER")
    local w, h = button:GetSize()
    o.glow:SetSize(w * 1.75, h * 1.75) -- the texture has a wide empty margin
    o.pulse = o.glow:CreateAnimationGroup()
    o.pulse:SetLooping("BOUNCE")
    local fade = o.pulse:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0.35)
    fade:SetDuration(0.8)
    fade:SetSmoothing("IN_OUT")

    o.dim = o:CreateTexture(nil, "ARTWORK")
    o.dim:SetAllPoints()
    o.dim:SetColorTexture(0, 0, 0, 0.55)
    o.warning = o:CreateTexture(nil, "OVERLAY")
    o.warning:SetTexture("Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew")
    o.warning:SetSize(w * 0.45, h * 0.45)
    o.warning:SetPoint("TOPLEFT", 1, -1)

    overlays[button] = o
    return o
end

local function Draw(button, status, reason)
    local color = bags.db.showGlow and COLORS[status] or nil
    local blocked = status == "blocked" and bags.db.showBlocked
    if not color and not blocked then
        if overlays[button] then
            overlays[button]:Hide()
            overlays[button].reason = reason
        end
        return
    end
    local o = GetOverlay(button)
    o.reason = reason
    o.glow:SetShown(color ~= nil)
    o.dim:SetShown(blocked)
    o.warning:SetShown(blocked)
    if color then
        o.glow:SetVertexColor(color[1], color[2], color[3])
        if not o.pulse:IsPlaying() then o.pulse:Play() end
    else
        o.pulse:Stop()
    end
    o:Show()
end

---------------------------------------------------------------------------------------------------
-- Refreshing
---------------------------------------------------------------------------------------------------
-- What the statuses are judged against, or nil while there is nothing to show.
local function GetContext()
    local db = bags.db
    if not db.enabled then return nil end
    local state = bags.ReadBuffs()
    if not state then return nil end
    return {
        state = state,
        weapons = db.weapons and bags.ReadWeapons() or {},
        role = bags.GetRole(),
        class = select(2, UnitClass("player")),
        level = UnitLevel("player"),
        leveling = UnitLevel("player") < MAX_LEVEL,
        soon = db.soonMinutes * 60,
    }
end

function bags.ItemStatus(itemID, ctx)
    local override = bags.db.items[itemID]
    if override == "never" then return nil end
    local entry = bags.GetEntry(itemID)
    if not entry then return nil end
    local minLevel = select(5, C_Item.GetItemInfo(itemID))
    if minLevel and minLevel > ctx.level then return nil end
    return bags.GetStatus(entry, ctx, override == "always")
end

-- Draws one bag button. Without ctx it is cleared.
function bags.UpdateButton(button, bag, slot, ctx)
    local itemID = ctx and C_Container.GetContainerItemID(bag, slot)
    if itemID then
        Draw(button, bags.ItemStatus(itemID, ctx))
    else
        Draw(button, nil)
    end
end

local function UpdateFrame(frame, ctx)
    for _, button in frame:EnumerateValidItems() do
        bags.UpdateButton(button, button:GetBagID(), button:GetID(), ctx)
    end
end

-- Blizzard's own enumerator is avoided on purpose: it leaves out the combined bag when that option is off at
-- login, and it builds its list on first use, which must not happen from addon code.
local function BagFrames()
    local frames = { ContainerFrameCombinedBags }
    for _, frame in ipairs(ContainerFrameContainer.ContainerFrames) do frames[#frames + 1] = frame end
    return frames
end

local context -- shared by the bags redrawn in the same refresh

local function RefreshAll()
    context = GetContext()
    for _, frame in ipairs(BagFrames()) do
        if frame:IsShown() then UpdateFrame(frame, context) end
    end
    bags.UpdateBagnon(context)
    local items, active
    if context then items, active = bags.CollectUsable(context) end
    bags.UpdateQuick(items, active)
    bags.UpdateList(items, active)
    bags.UpdateIndicator(items)
    bags.RefreshQuickButton()
end

local function AnyBagShown()
    for _, frame in ipairs(BagFrames()) do
        if frame:IsShown() then return true end
    end
    return bags.IsBagnonOpen()
end

local queued = false
function bags.Refresh()
    if queued then return end
    queued = true
    -- With the bags closed only the indicator is visible, so there is no hurry.
    C_Timer.After(AnyBagShown() and 0.1 or 0.5, function()
        queued = false
        RefreshAll()
    end)
end

local function AnythingToShow()
    return bags.db.showIndicator or AnyBagShown()
end

function bags.OnLogin()
    bags.db.fortBlocksHealth = nil -- setting removed in 0.7.3
    for _, frame in ipairs(BagFrames()) do
        -- Blizzard redraws a bag when it opens or its contents change; buttons are reused for other items then.
        hooksecurefunc(frame, "UpdateItems", function(self)
            UpdateFrame(self, context)
            bags.Refresh()
        end)
    end
    bags.HookBagnon()

    local events = CreateFrame("Frame")
    events:RegisterUnitEvent("UNIT_AURA", "player")
    events:RegisterUnitEvent("UNIT_INVENTORY_CHANGED", "player")
    for _, event in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "ENCOUNTER_START", "ENCOUNTER_END",
        "ADDON_RESTRICTION_STATE_CHANGED", "ITEM_DATA_LOAD_RESULT", "PLAYER_LEVEL_UP", "PLAYER_ROLES_ASSIGNED",
        "TRAIT_CONFIG_UPDATED", "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED" }) do
        events:RegisterEvent(event)
    end
    events:SetScript("OnEvent", function(_, event)
        if event == "TRAIT_CONFIG_UPDATED" then bags.ForgetTalents() end
        if AnythingToShow() then bags.Refresh() end
    end)
    -- Nothing fires when a buff merely gets close to running out.
    C_Timer.NewTicker(10, function() if AnythingToShow() then bags.Refresh() end end)

    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip)
        if tooltip ~= GameTooltip then return end
        local o = overlays[tooltip:GetOwner()]
        if o and o.reason and context then tooltip:AddLine(o.reason, 0.6, 0.8, 1, true) end
    end)
end

---------------------------------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------------------------------
bags.help = {
    "/guys bags: turn the bag indicators on/off",
    "/guys bags always|never|auto <shift-click an item>: override one item",
    "/guys bags move: unlock the missing buffs icon while it's hidden, again to lock it",
    "/guys bags role auto|tank|healer|caster|melee|hunter",
    "/guys bags quick <shift-click an item>: add or remove its quick use star",
}

function bags.OnSlash(cmd, rest)
    local db = bags.db
    if cmd == "" then
        db.enabled = not db.enabled
        ns.Print("bag indicators " .. (db.enabled and "on." or "off."))
    elseif cmd == "always" or cmd == "never" or cmd == "auto" then
        local itemID = tonumber(rest:match("item:(%d+)") or rest)
        if not itemID then ns.Print(bags.help[2]) return end
        db.items[itemID] = cmd ~= "auto" and cmd or nil
        if cmd == "always" and not bags.GetEntry(itemID) then
            ns.Print("I don't know which buff that item gives, so it can't be marked.")
        else
            ns.Print((C_Item.GetItemNameByID(itemID) or "item " .. itemID) .. ": " .. cmd)
        end
    elseif cmd == "quick" then
        local itemID = tonumber(rest:match("item:(%d+)") or rest)
        if not itemID then ns.Print(bags.help[5]) return end
        bags.SetQuick(itemID, not db.quick[itemID])
        ns.Print((C_Item.GetItemNameByID(itemID) or "item " .. itemID) .. ": quick use " .. (db.quick[itemID] and "on" or "off"))
    elseif cmd == "move" then
        bags.SetMovingIndicator(not bags.IsMovingIndicator())
        ns.Print(bags.IsMovingIndicator() and "drag the potion icon, then Ctrl-click it to lock it."
            or "missing buffs icon locked.")
    elseif cmd == "role" then
        local role = rest:upper()
        if role ~= "AUTO" and not tContains(bags.ROLES, role) then ns.Print(bags.help[4]) return end
        db.role = role
        ns.Print("role: " .. rest:lower() .. (role == "AUTO" and " (" .. bags.GetRole():lower() .. ")" or ""))
    else
        for _, line in ipairs(bags.help) do ns.Print(line) end
    end
    bags.Refresh()
end
