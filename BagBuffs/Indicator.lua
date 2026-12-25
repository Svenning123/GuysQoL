-- Bag indicators: a movable icon with the number of buffs you're missing but carry a consumable for.
-- Clicks go straight through it, except with Ctrl held, while it is unlocked, or while it offers a quick use item.

local _, ns = ...
local bags = ns.modules.bags

local icon, mover

-- Counts buffs, not items: two kinds of food are one missing buff.
function bags.CountMissing(items)
    local missing = {}
    for _, item in ipairs(items) do
        if item.status == "missing" then missing[#missing + 1] = item end
    end
    -- Items that give the most come first, so an elixir covering two stats counts once.
    table.sort(missing, function(a, b)
        if #a.slots ~= #b.slots then return #a.slots > #b.slots end
        return a.id < b.id
    end)
    local covered, count = {}, 0
    for _, item in ipairs(missing) do
        local new = false
        for _, slot in ipairs(item.slots) do
            if not covered[slot] then covered[slot], new = true, true end
        end
        if new then count = count + 1 end
    end
    return count
end

local function Place()
    local db = bags.db
    icon:SetSize(db.indicatorSize, db.indicatorSize)
    icon.count:SetFont(STANDARD_TEXT_FONT, math.floor(db.indicatorSize * 0.5), "OUTLINE")
    icon:ClearAllPoints()
    if db.indicatorLeft then
        icon:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", db.indicatorLeft, db.indicatorTop)
    else
        icon:SetPoint("CENTER", UIParent, "CENTER", 0, 200)
    end
end

local function SavePosition()
    bags.db.indicatorLeft, bags.db.indicatorTop = icon:GetLeft(), icon:GetTop()
    Place()
end

local function UpdateMouse()
    icon:EnableMouse(mover.unlocked or IsControlKeyDown() or bags.HasQuick())
end

local function OnToggle(unlocked)
    UpdateMouse()
    icon:SetFrameStrata(unlocked and "DIALOG" or "MEDIUM") -- above the options while moving
    if unlocked then icon:Show() end
    bags.Refresh()
end

local function CreateIcon()
    icon = CreateFrame("Button", "GuysQoLBuffIndicator", UIParent)
    mover = ns.NewMover(icon, SavePosition, OnToggle)
    mover:AddHandle(icon)
    icon:SetScript("OnClick", function() mover:HandleClick() end)
    icon:RegisterEvent("MODIFIER_STATE_CHANGED")
    icon:SetScript("OnEvent", UpdateMouse)
    UpdateMouse()
    icon.texture = icon:CreateTexture(nil, "ARTWORK")
    icon.texture:SetAllPoints()
    icon.texture:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    icon.count = icon:CreateFontString(nil, "OVERLAY")
    icon.count:SetPoint("BOTTOMRIGHT", 3, -3)
    bags.AddQuickHost(icon)
    icon.IsMoving = bags.IsMovingIndicator
    icon:SetScript("OnEnter", bags.PlaceQuickButton)
    Place()
end

-- items is nil while buffs can't be read or the indicators are off.
function bags.UpdateIndicator(items)
    if not icon then CreateIcon() end
    local count = items and bags.CountMissing(items) or 0
    if not bags.DrawQuick(icon) then
        icon.count:SetText(count)
        icon.texture:SetDesaturated(false)
    end
    UpdateMouse()
    icon:SetShown(mover.unlocked or (bags.db.showIndicator and count > 0))
end

function bags.SetIndicatorSize(size)
    bags.db.indicatorSize = size
    if icon then Place() end
end

-- For the option and the command: with nothing missing the icon is hidden and can't be Ctrl-clicked.
function bags.IsMovingIndicator() return mover ~= nil and mover.unlocked end

function bags.SetMovingIndicator(on)
    if not icon then CreateIcon() end
    mover:SetUnlocked(on)
end
