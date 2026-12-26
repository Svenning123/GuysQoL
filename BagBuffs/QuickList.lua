-- Bag indicators: the quick use items of the character being played, as a list on the missing buffs page of the
-- options. The top one is used first. Items are added with the star in the consumables menu.

local _, ns = ...
local bags = ns.modules.bags

local ROW_HEIGHT = 28
local HANDS = { main = "Main", off = "Off", both = "Both" }

local list
local rows = {}

local function AddButton(row, text, width, right, onClick)
    local b = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    if right then b:SetPoint("RIGHT", right, "LEFT", -4, 0) else b:SetPoint("RIGHT", -4, 0) end
    b:SetText(text)
    b:SetScript("OnClick", function() onClick(row.itemID) end)
    return b
end

local function CreateRow(i)
    local row = CreateFrame("Frame", "GuysQoLQuickRow" .. i, list.content)
    row:SetHeight(ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
    row:SetPoint("RIGHT")

    row.number = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    row.number:SetPoint("LEFT")
    row.number:SetWidth(24)
    row.number:SetText(i)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(22, 22)
    row.icon:SetPoint("LEFT", 26, 0)

    row.remove = AddButton(row, REMOVE, 80, nil, function(id) bags.SetQuick(id, false) end)
    row.down = AddButton(row, "Down", 60, row.remove, function(id) bags.MoveQuick(id, 1) end)
    row.up = AddButton(row, "Up", 60, row.down, function(id) bags.MoveQuick(id, -1) end)

    -- Only on weapon items. Its place stays empty on the others, so that the names end at the same point.
    row.hand = AddButton(row, "", 60, row.up, bags.CycleHand)
    row.hand:SetScript("OnEnter", bags.ShowHandTooltip)
    row.hand:SetScript("OnLeave", GameTooltip_Hide)

    row.name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
    row.name:SetPoint("RIGHT", row.hand, "LEFT", -10, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    return row
end

-- The item to show for an entry: of a poison the highest rank you carry.
local function ShownItem(id)
    for _, ranks in ipairs(bags.POISONS) do
        if ranks[1] == id then
            for i = #ranks, 1, -1 do
                if C_Item.GetItemCount(ranks[i]) > 0 then return ranks[i] end
            end
        end
    end
    return id
end

function bags.RefreshQuickList()
    if not list.IsOpen() then return end
    local ids = bags.GetQuickList()
    for i, id in ipairs(ids) do
        local row = rows[i] or CreateRow(i)
        rows[i] = row
        row.itemID = id
        local hand = bags.GetHand(id)
        row.hand:SetShown(hand ~= nil)
        row.hand:SetText(HANDS[hand] or "")
        id = ShownItem(id)
        local name, count = C_Item.GetItemNameByID(id), C_Item.GetItemCount(id)
        if not name then Item:CreateFromItemID(id):ContinueOnItemLoad(bags.RefreshQuickList) end
        local carried = count > 0
        row.icon:SetTexture(C_Item.GetItemIconByID(id))
        row.icon:SetDesaturated(not carried)
        row.name:SetText((name or "item " .. id) .. (carried and " x" .. count or " (not in your bags)"))
        local shade = carried and 1 or 0.5
        row.name:SetTextColor(shade, shade, shade)
        row.up:SetEnabled(i > 1)
        row.down:SetEnabled(i < #ids)
        row:Show()
    end
    for i = #ids + 1, #rows do rows[i]:Hide() end
    list.SetSize(#ids, ROW_HEIGHT)
end

list = ns.NewOptionsList("None yet. Hover the potion icon at your bags and click the star of a consumable to add it.",
    bags.RefreshQuickList)
GuysQoLQuickListMixin = list.mixin

function bags.AddQuickList(layout)
    layout:AddInitializer(Settings.CreateElementInitializer("GuysQoLQuickListTemplate", {}))
end
