-- The loot roll window: one slim row per item, at most four, then a line counting the rest.

local _, ns = ...
local loot = ns.modules.loot

local WIDTH, ROW_HEIGHT, GAP, BUTTON = 210, 24, 2, 21
local CLICK_GUARD = 0.3 -- seconds a row ignores clicks after its item changed, so a click can't hit the wrong item

local window, more, mover
local rows = {}

function loot.PlaceWindow()
    local db = loot.db
    local scale = db.size / 100
    window:SetScale(scale)
    window:ClearAllPoints()
    if db.left then
        window:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", db.left / scale, db.top / scale)
    else
        window:SetPoint("TOPLEFT", UIParent, "CENTER", 250 / scale, 50 / scale)
    end
end

local function SavePosition()
    local scale = loot.db.size / 100
    loot.db.left, loot.db.top = window:GetLeft() * scale, window:GetTop() * scale
    loot.PlaceWindow()
end

---------------------------------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------------------------------
local function ShowItemTooltip(row)
    local roll = row.roll
    if not roll then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    if roll.test then
        GameTooltip:SetHyperlink("item:" .. roll.itemID)
    else
        GameTooltip:SetLootRollItem(roll.id)
    end
    GameTooltip:AddLine(mover.unlocked and "Drag: move.  Ctrl-click: lock." or "Ctrl-click: unlock to move.", 0.5, 0.5, 0.5)
    GameTooltip:Show()
end

local function ShowButtonTooltip(button)
    local roll = button:GetParent().roll
    if not roll then return end
    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    GameTooltip:AddLine(loot.LABELS[button.choice], 1, 1, 1)
    if roll.reasons[button.choice] then GameTooltip:AddLine(roll.reasons[button.choice], 1, 0.3, 0.3, true) end
    if not roll.blocked[button.choice] then
        GameTooltip:AddLine("Right-click: always " .. button.choice .. " on this item", 0.6, 0.6, 0.6)
    end
    GameTooltip:Show()
end

local function OpenMenu(button, roll)
    local choice = button.choice
    MenuUtil.CreateContextMenu(button, function(_, root)
        root:CreateTitle(loot.ColorName(roll))
        root:CreateButton("Always " .. choice .. " on this item", function()
            loot.SetRule(roll, choice)
            ns.Print("from now on always " .. choice .. " on " .. loot.ColorName(roll) .. ". Change it with /gqol loot list.")
            loot.Roll(roll, choice)
        end)
        root:CreateButton(CANCEL, function() end)
    end)
end

local function OnButtonClick(button, mouseButton)
    if mover:HandleClick() then return end -- never a roll by accident
    local row = button:GetParent()
    if not row.roll or GetTime() - row.since < CLICK_GUARD or row.roll.blocked[button.choice] then return end
    if mouseButton == "RightButton" then
        OpenMenu(button, row.roll)
    else
        loot.Roll(row.roll, button.choice)
    end
end

local function CreateRow(i)
    local row = CreateFrame("Button", "GuysQoLLootRow" .. i, window)
    row:SetSize(WIDTH, ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * (ROW_HEIGHT + GAP))
    mover:AddHandle(row)
    row:SetScript("OnEnter", ShowItemTooltip)
    row:SetScript("OnLeave", GameTooltip_Hide)
    row:SetScript("OnClick", function(self)
        if mover:HandleClick() then
            ShowItemTooltip(self)
        elseif self.roll and self.roll.link and IsModifiedClick() then
            HandleModifiedItemClick(self.roll.link) -- shift-click links the item in chat
        end
    end)

    local bg = row:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.05, 0.07, 0.85)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetPoint("TOPLEFT")
    row.icon:SetSize(ROW_HEIGHT - 2, ROW_HEIGHT - 2)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    row.count = row:CreateFontString(nil, "OVERLAY")
    row.count:SetFont(STANDARD_TEXT_FONT, 10, "OUTLINE")
    row.count:SetPoint("BOTTOMRIGHT", row.icon, "BOTTOMRIGHT", 1, 0)

    row.timer = row:CreateTexture(nil, "ARTWORK")
    row.timer:SetPoint("BOTTOMLEFT")
    row.timer:SetHeight(2)

    row.buttons = {}
    for n, choice in ipairs(loot.CHOICES) do
        local b = CreateFrame("Button", nil, row)
        b.choice = choice
        b:SetSize(BUTTON, BUTTON)
        b:SetPoint("TOPRIGHT", -2 - (#loot.CHOICES - n) * (BUTTON + 2), 0)
        b:SetNormalAtlas("lootroll-toast-icon-" .. choice .. "-up")
        b:SetPushedAtlas("lootroll-toast-icon-" .. choice .. "-down")
        b:SetHighlightAtlas("lootroll-toast-icon-" .. choice .. "-highlight", "ADD")
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b:SetScript("OnClick", OnButtonClick)
        b:SetScript("OnEnter", ShowButtonTooltip)
        b:SetScript("OnLeave", GameTooltip_Hide)
        row.buttons[n] = b
    end

    row.name = row:CreateFontString(nil, "OVERLAY")
    row.name:SetFont(STANDARD_TEXT_FONT, 11, "")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
    row.name:SetPoint("RIGHT", row.buttons[1], "LEFT", -3, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    return row
end

local function FillRow(row, roll)
    if row.roll ~= roll then
        row.roll, row.since = roll, GetTime()
        local r, g, b = C_Item.GetItemQualityColor(roll.quality or 1)
        row.icon:SetTexture(roll.icon)
        row.count:SetText((roll.count or 1) > 1 and roll.count or "")
        row.name:SetText(roll.name)
        row.name:SetTextColor(r, g, b)
        row.timer:SetColorTexture(r, g, b, 1)
        for _, button in ipairs(row.buttons) do -- greyed out, but still showing its tooltip with the reason
            local blocked = roll.blocked[button.choice] or false
            button:SetAlpha(blocked and 0.35 or 1)
            button:GetNormalTexture():SetDesaturated(blocked)
        end
        if GameTooltip:IsOwned(row) then ShowItemTooltip(row) end
    end
    row:SetAlpha(roll.pending and 0.4 or 1) -- waiting for the game to take the choice
    row:Show()
end

---------------------------------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------------------------------
local function UpdateTimers()
    for _, row in ipairs(rows) do
        if row.roll then row.timer:SetWidth(math.max(WIDTH * loot.TimeLeft(row.roll), 0.1)) end
    end
end

function loot.UpdateWindow()
    if not window then return end
    local queue = loot.queue
    window:SetShown(loot.db.enabled and #queue > 0)
    for i, row in ipairs(rows) do
        if queue[i] then
            FillRow(row, queue[i])
        else
            row.roll = nil
            row:Hide()
        end
    end
    local waiting = #queue - loot.MAX_ROWS
    more:SetShown(waiting > 0)
    more.text:SetText(waiting > 0 and waiting .. (waiting == 1 and " more item" or " more items") or "")
    -- Only as tall as what is visible, for the outline.
    window:SetHeight(math.max(math.min(#queue, loot.MAX_ROWS), 1) * (ROW_HEIGHT + GAP) + (waiting > 0 and 14 or -GAP))
    UpdateTimers()
end

local function ShowMoreTooltip()
    GameTooltip:SetOwner(more, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Waiting", 1, 1, 1)
    for i = loot.MAX_ROWS + 1, #loot.queue do GameTooltip:AddLine(loot.ColorName(loot.queue[i])) end
    GameTooltip:Show()
end

function loot.CreateWindow()
    window = CreateFrame("Frame", "GuysQoLLootWindow", UIParent)
    window:SetSize(WIDTH, ROW_HEIGHT)
    window:SetFrameStrata("DIALOG") -- like Blizzard's; also above the options, for the test items
    mover = ns.NewMover(window, SavePosition)
    window:SetScript("OnUpdate", UpdateTimers)
    for i = 1, loot.MAX_ROWS do rows[i] = CreateRow(i) end

    more = CreateFrame("Frame", "GuysQoLLootMore", window)
    more:SetSize(WIDTH, 14)
    more:SetPoint("TOPLEFT", 0, -loot.MAX_ROWS * (ROW_HEIGHT + GAP))
    more:EnableMouse(true)
    more:SetScript("OnEnter", ShowMoreTooltip)
    more:SetScript("OnLeave", GameTooltip_Hide)
    local bg = more:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.05, 0.07, 0.85)
    more.text = more:CreateFontString(nil, "OVERLAY")
    more.text:SetFont(STANDARD_TEXT_FONT, 10, "")
    more.text:SetPoint("CENTER")
    more.text:SetTextColor(0.7, 0.7, 0.7)

    loot.PlaceWindow()
end
