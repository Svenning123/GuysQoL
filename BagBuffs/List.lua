-- Bag indicators: the potion icon left of the bag's search box, or at the top of Bagnon's window. Shows
-- how many of the consumables you carry are worth using right now; hovering it opens a menu where clicking one
-- uses it.
--
-- The menu holds secure buttons, and anything they are parented or anchored to becomes protected in combat.
-- So the menu belongs to UIParent and is placed by screen position, never attached to the bag: otherwise
-- the bag itself couldn't be opened or moved during combat.

local _, ns = ...
local bags = ns.modules.bags

local ORDER = { missing = 1, expiring = 2, active = 3, blocked = 4, unfit = 5 }
local REASONS = { blocked = "doesn't stack", unfit = "doesn't fit" }
local ROW_HEIGHT, WIDTH, PADDING, HEADER = 22, 320, 6, 20
local CLOSE_DELAY = 0.4 -- seconds the mouse may be off the icon and the menu

local icon, menu
local rows = {}
local order = {}  -- item IDs in the open menu, top to bottom
local usable = {} -- itemID -> item, as of the last refresh
local items = {}
local active = {} -- itemID -> "active" / "blocked" / "unfit" for carried consumables that would do nothing now

-- Food first, then elixirs and the like, then weapon items. Within those, the ones worth using come first.
local function ListedBefore(a, b)
    if a.group ~= b.group then return a.group < b.group end
    if a.status ~= b.status then return ORDER[a.status] < ORDER[b.status] end
    if a.name and b.name then return a.name < b.name end
    return a.id < b.id
end

-- Every carried consumable that is missing or running out: { id, count, status, reason, name, weapon, slots, group },
-- in the order they are listed.
-- Second return: the others, itemID -> "active", "blocked" or "unfit".
function bags.CollectUsable(ctx)
    local list, byID, covered = {}, {}, {}
    for bag = 0, Constants.InventoryConstants.NumBagSlots do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local id = info and info.itemID
            if id and byID[id] then
                byID[id].count = byID[id].count + info.stackCount
            elseif id then
                local status, reason, weapon, slots = bags.ItemStatus(id, ctx)
                if status == "missing" or status == "expiring" then
                    local item = { id = id, count = info.stackCount, status = status, reason = reason, weapon = weapon, slots = slots,
                        group = bags.GetGroup(id), name = C_Item.GetItemNameByID(id) or "item " .. id }
                    byID[id] = item
                    list[#list + 1] = item
                elseif status then
                    covered[id] = status
                end
            end
        end
    end
    table.sort(list, ListedBefore)
    return list, covered
end

---------------------------------------------------------------------------------------------------
-- Menu
---------------------------------------------------------------------------------------------------
local HAND_WIDTH = 34
local HANDS = { main = "MH", off = "OH", both = "Both" }

local function DrawHand(row)
    local hand = bags.GetHand(row.itemID)
    row.hand:SetShown(hand ~= nil)
    row.hand.text:SetText(HANDS[hand] or "")
    row.reason:SetPoint("RIGHT", hand and -28 - HAND_WIDTH or -24, 0)
end

local function CreateRow(i)
    local row = CreateFrame("Button", "GuysQoLBagMenuRow" .. i, menu, "SecureActionButtonTemplate")
    row:SetSize(WIDTH - 2 * PADDING, ROW_HEIGHT)
    row:SetPoint("TOPLEFT", PADDING, -HEADER - PADDING - (i - 1) * ROW_HEIGHT)
    row:RegisterForClicks("LeftButtonUp", "LeftButtonDown") -- the template acts on one of the two
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(18, 18)
    row.icon:SetPoint("LEFT", 2, 0)
    row.cooldown = CreateFrame("Cooldown", nil, row, "CooldownFrameTemplate")
    row.cooldown:SetAllPoints(row.icon)
    row.cooldown:SetHideCountdownNumbers(true) -- the icon is too small for them
    row.cooldown:SetDrawEdge(false)
    row.reason = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.star = CreateFrame("Button", nil, row)
    row.star:SetSize(18, 18)
    row.star:SetPoint("RIGHT", -2, 0)
    row.star:SetScript("OnClick", function()
        bags.SetQuick(row.itemID, not bags.IsQuick(row.itemID))
        bags.DrawStar(row)
    end)
    row.star:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Quick use", 1, 1, 1)
        GameTooltip:AddLine("Clicking the consumables icon uses starred items whose buff is missing, and never the others. Set their order in the options: /guys, Missing buffs.", nil, nil, nil, true)
        GameTooltip:Show()
    end)
    row.star:SetScript("OnLeave", GameTooltip_Hide)
    -- Weapon items only: the hand they go on. MH, OH or both, as letters that can be read at this size.
    row.hand = CreateFrame("Button", nil, row, "BackdropTemplate")
    row.hand:SetSize(HAND_WIDTH, 16)
    row.hand:SetPoint("RIGHT", row.star, "LEFT", -4, 0)
    row.hand:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    row.hand:SetBackdropColor(0.15, 0.15, 0.2, 1)
    row.hand:SetBackdropBorderColor(0.5, 0.5, 0.5, 1)
    row.hand:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.hand.text = row.hand:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.hand.text:SetPoint("CENTER")
    row.hand:SetScript("OnClick", function()
        bags.CycleHand(row.itemID) -- the refresh that follows points the row at the new hand
        DrawHand(row)
    end)
    row.hand:SetScript("OnEnter", bags.ShowHandTooltip)
    row.hand:SetScript("OnLeave", GameTooltip_Hide)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 5, 0)
    row.name:SetPoint("RIGHT", row.reason, "LEFT", -6, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetItemByID(self.itemID)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
    rows[i] = row
    return row
end

-- What the game reports for this very item: its own cooldown, or the global one for items that are on it.
-- Items off the global cooldown report nothing and stay clear.
function bags.DrawCooldown(row)
    local start, duration, enable = C_Container.GetItemCooldown(row.itemID)
    if not start or issecretvalue(start) or issecretvalue(duration) then start, duration, enable = 0, 0, 0 end
    CooldownFrame_Set(row.cooldown, start, duration, enable)
end

function bags.DrawStar(row)
    row.star:SetNormalAtlas(bags.IsQuick(row.itemID) and "auctionhouse-icon-favorite" or "auctionhouse-icon-favorite-off")
end

-- A used item keeps its row, greyed out, until the menu closes. If the rows below moved up instead, a double
-- click would also use the next item.
local function DrawRow(row, id)
    local item = usable[id]
    row.itemID = id
    row.icon:SetTexture(C_Item.GetItemIconByID(id))
    row.icon:SetDesaturated(item == nil)
    if item then
        local color = bags.COLORS[item.status]
        row.name:SetText(item.name .. (item.count > 1 and " x" .. item.count or ""))
        row.name:SetTextColor(1, 1, 1)
        row.reason:SetText((item.reason:gsub("^Not active: ", ""):gsub(" ha%a+ no .*", ""):gsub(" is running out$", " low")))
        row.reason:SetTextColor(color[1], color[2], color[3])
    else
        row.name:SetText(C_Item.GetItemNameByID(id) or "")
        row.name:SetTextColor(0.5, 0.5, 0.5)
        row.reason:SetText(REASONS[active[id]] or active[id] or "done")
        row.reason:SetTextColor(0.5, 0.5, 0.5)
    end
    bags.SetUse(row, item)
    bags.DrawCooldown(row)
    bags.DrawStar(row)
    DrawHand(row)
    row:Show()
end

-- Only call out of combat lockdown.
local function DrawMenu()
    local listed = {}
    for _, id in ipairs(order) do listed[id] = true end
    local new = {} -- all of them when the menu opens; later ones go below, so that no row moves
    for _, item in ipairs(items) do
        if not listed[item.id] then new[#new + 1] = item end
    end
    -- The ones that would do nothing now are there too, greyed out, so they can get or lose their star.
    for id, status in pairs(active) do
        if not listed[id] then new[#new + 1] = { id = id, status = status, group = bags.GetGroup(id) } end
    end
    table.sort(new, ListedBefore)
    for _, item in ipairs(new) do order[#order + 1] = item.id end
    for i, id in ipairs(order) do DrawRow(rows[i] or CreateRow(i), id) end
    for i = #order + 1, #rows do rows[i]:Hide() end
    menu.title:SetText(#items > 0 and "Click to use.  Star: quick use" or "No buffs missing")
    menu:SetHeight(HEADER + 2 * PADDING + #order * ROW_HEIGHT)
end

local function CloseMenu()
    if menu and menu:IsShown() and not InCombatLockdown() then menu:Hide() end
end

local function CreateMenu()
    menu = CreateFrame("Frame", "GuysQoLBagMenu", UIParent, "BackdropTemplate")
    menu:Hide()
    menu:SetWidth(WIDTH)
    menu:SetFrameStrata("DIALOG")
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    menu:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    menu:SetBackdropColor(0.05, 0.05, 0.07, 0.95)
    menu:SetBackdropBorderColor(0.35, 0.35, 0.35, 1)
    menu.title = menu:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    menu.title:SetPoint("TOPLEFT", PADDING + 2, -PADDING)

    local away = 0
    menu:SetScript("OnShow", function() away = 0 end)
    menu:SetScript("OnUpdate", function(self, dt)
        if self:IsMouseOver() or icon:IsMouseOver() then away = 0 else away = away + dt end
        if away > CLOSE_DELAY or not icon:IsVisible() then CloseMenu() end
    end)
    -- Fires just before combat lockdown, the last moment the menu can still be hidden.
    menu:RegisterEvent("PLAYER_REGEN_DISABLED")
    menu:RegisterEvent("BAG_UPDATE_COOLDOWN")
    menu:RegisterEvent("SPELL_UPDATE_COOLDOWN")
    menu:SetScript("OnEvent", function(self, event)
        if event == "PLAYER_REGEN_DISABLED" then
            CloseMenu()
        elseif self:IsShown() then
            for i = 1, #order do bags.DrawCooldown(rows[i]) end
        end
    end)
end

local function OpenMenu()
    if InCombatLockdown() then return end
    if not menu then CreateMenu() end
    if menu:IsShown() then return end
    wipe(order)
    DrawMenu()
    local scale = icon:GetEffectiveScale() / menu:GetEffectiveScale()
    menu:ClearAllPoints()
    menu:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", icon:GetLeft() * scale - 4, icon:GetTop() * scale)
    menu:Show()
end

---------------------------------------------------------------------------------------------------
-- Icon
---------------------------------------------------------------------------------------------------
local function CreateIcon()
    icon = CreateFrame("Frame", "GuysQoLBagList", BagItemSearchBox)
    icon:SetSize(20, 20)
    icon:EnableMouse(true)
    icon.texture = icon:CreateTexture(nil, "ARTWORK")
    icon.texture:SetAllPoints()
    icon.texture:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    icon.count = icon:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    icon.count:SetPoint("BOTTOMRIGHT", 4, -3)
    bags.AddQuickHost(icon)
    icon:SetScript("OnEnter", function()
        OpenMenu()
        bags.PlaceQuickButton(icon)
    end)
end

function bags.GetListIcon()
    if not icon then CreateIcon() end
    return icon
end

-- Puts the icon in the bag window you're using.
function bags.PlaceListIcon()
    if InCombatLockdown() then return end -- it is hidden then, and gets its place when combat ends
    bags.GetListIcon()
    if bags.PlaceIconInBagnon() then return end
    -- A child of the search box, so it follows that between the combined bag and the separate backpack.
    icon:SetParent(BagItemSearchBox)
    icon:ClearAllPoints()
    icon:SetPoint("RIGHT", BagItemSearchBox, "LEFT", -10, 0)
end

-- carried is nil while buffs can't be read or the indicators are off.
function bags.UpdateList(carried, covered)
    bags.GetListIcon()
    bags.PlaceListIcon()
    local shown = carried ~= nil and bags.db.showList and not bags.IsBagnonOffline()
    icon:SetShown(shown)
    if not shown then CloseMenu() return end
    items, active = carried, covered
    wipe(usable)
    for _, item in ipairs(items) do usable[item.id] = item end
    if not bags.DrawQuick(icon) then
        icon.count:SetText(#items > 0 and #items or "")
        icon.texture:SetDesaturated(#items == 0)
    end
    icon:SetAlpha(#items == 0 and 0.5 or 1)
    if menu and menu:IsShown() and not InCombatLockdown() then DrawMenu() end
end
