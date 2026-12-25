-- Options page with the automatic rolls of the character being played.

local _, ns = ...
local loot = ns.modules.loot

local ROW_HEIGHT = 32

local page, content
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
    if not page or not page:IsVisible() then return end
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
    content:SetSize(page.scroll:GetWidth(), math.max(#keys * ROW_HEIGHT, 1))
    page.title:SetText("Automatic rolls for " .. UnitName("player"))
    page.empty:SetShown(#keys == 0)
end

function loot.RegisterRuleList(parentCategory)
    page = CreateFrame("Frame")
    page:Hide()
    page.title = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightHuge")
    page.title:SetPoint("TOPLEFT", 10, -16)
    page.empty = page:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    page.empty:SetPoint("TOPLEFT", 12, -56)
    page.empty:SetText("None yet. Right-click need, greed or pass on an item in the loot roll window to add one.")

    page.scroll = CreateFrame("ScrollFrame", nil, page, "ScrollFrameTemplate")
    page.scroll:SetPoint("TOPLEFT", 12, -50)
    page.scroll:SetPoint("BOTTOMRIGHT", -30, 10)
    content = CreateFrame("Frame", nil, page.scroll)
    content:SetSize(1, 1)
    page.scroll:SetScrollChild(content)

    page:SetScript("OnShow", loot.RefreshRuleList)
    page.scroll:SetScript("OnSizeChanged", function(_, width) content:SetWidth(width) end)
    loot.category = Settings.RegisterCanvasLayoutSubcategory(parentCategory, page, "Automatic loot rolls")
end
