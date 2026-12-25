-- The automatic rolls of the character being played, as a list on the loot rolls page of the options.

local _, ns = ...
local loot = ns.modules.loot

local ROW_HEIGHT = 32

local list, content
local host -- the frame on the options page that holds the list, while that page is open
local rows = {}

local function CreateRow(i)
    local row = CreateFrame("Frame", "GuysQoLRuleRow" .. i, content)
    row:SetHeight(ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
    row:SetPoint("RIGHT")

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(24, 24)
    row.icon:SetPoint("LEFT")

    row.remove = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.remove:SetSize(80, 22)
    row.remove:SetPoint("RIGHT", -4, 0)
    row.remove:SetText(REMOVE)
    row.remove:SetScript("OnClick", function() loot.RemoveRule(row.key) end)

    row.choice = CreateFrame("DropdownButton", nil, row, "WowStyle1DropdownTemplate")
    row.choice:SetWidth(130)
    row.choice:SetPoint("RIGHT", row.remove, "LEFT", -10, 0)
    row.choice:SetupMenu(function(_, root)
        for _, choice in ipairs(loot.CHOICES) do
            root:CreateRadio("Always " .. choice, function(value)
                local rule = loot.GetRules()[row.key]
                return rule ~= nil and rule.roll == value
            end, function(value)
                local rule = loot.GetRules()[row.key]
                if rule then rule.roll = value end
            end, choice)
        end
    end)

    row.name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
    row.name:SetPoint("RIGHT", row.choice, "LEFT", -10, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    return row
end

function loot.RefreshRuleList()
    if not host then return end
    local rules, keys = loot.GetRules(), {}
    for key in pairs(rules) do keys[#keys + 1] = key end
    table.sort(keys, function(a, b)
        if rules[a].name ~= rules[b].name then return rules[a].name < rules[b].name end
        return a < b
    end)
    for i, key in ipairs(keys) do
        local row = rows[i] or CreateRow(i)
        rows[i] = row
        row.key = key
        row.icon:SetTexture(rules[key].icon)
        row.name:SetText(loot.ColorName(rules[key]) .. (key:find("^test:") and " (test)" or ""))
        row.choice:GenerateMenu() -- shows this row's own choice on the button
        row:Show()
    end
    for i = #keys + 1, #rows do rows[i]:Hide() end
    content:SetSize(list.scroll:GetWidth(), math.max(#keys * ROW_HEIGHT, 1))
    list.empty:SetShown(#keys == 0)
end

local function CreateList()
    list = CreateFrame("Frame")
    list.empty = list:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    list.empty:SetPoint("TOPLEFT", 37, -6)
    list.empty:SetPoint("RIGHT", -30, 0)
    list.empty:SetJustifyH("LEFT")
    list.empty:SetText("None yet. Right-click need, greed or pass on an item in the loot roll window to add one.")

    list.scroll = CreateFrame("ScrollFrame", nil, list, "ScrollFrameTemplate")
    list.scroll:SetPoint("TOPLEFT", 37, 0)
    list.scroll:SetPoint("BOTTOMRIGHT", -30, 0)
    content = CreateFrame("Frame", nil, list.scroll)
    content:SetSize(1, 1)
    list.scroll:SetScrollChild(content)
    list.scroll:SetScript("OnSizeChanged", function(_, width) content:SetWidth(width) end)
end

-- The settings list calls these on the frame it makes from RuleList.xml, when the page opens and closes.
-- It may make a new frame each time, so the list itself is kept and moved into the current one.
GuysQoLRuleListMixin = {}

function GuysQoLRuleListMixin:Init()
    if not list then CreateList() end
    host = self
    list:SetParent(self)
    list:ClearAllPoints()
    list:SetAllPoints(self)
    list:Show()
    loot.RefreshRuleList()
end

function GuysQoLRuleListMixin:Release()
    if host ~= self then return end
    host = nil
    list:Hide()
end

function loot.AddRuleList(layout)
    layout:AddInitializer(Settings.CreateElementInitializer("GuysQoLRuleListTemplate", {}))
end
