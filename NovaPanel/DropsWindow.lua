-- The history window: runs on the left, what dropped in the selected one on the right.

local _, ns = ...
local splits = ns.modules.splits

local LEFT, RIGHT, ROW, ROWS, TOP, BOTTOM = 250, 300, 18, 18, 30, 26

local window, mover, runList, dropList
local selected -- start time of the run on the right; nil for the newest

local function Text(parent, size, justify)
    local t = parent:CreateFontString(nil, "OVERLAY")
    t:SetFont(STANDARD_TEXT_FONT, size, "")
    t:SetJustifyH(justify)
    t:SetWordWrap(false)
    return t
end

-- A column of rows that scrolls with the mouse wheel. fill(row, data) draws a row.
local function NewList(name, x, width, setup, fill)
    local list = CreateFrame("Frame", nil, window)
    list.data, list.offset, list.rows = {}, 0, {}
    list:SetPoint("TOPLEFT", x, -TOP)
    list:SetSize(width, ROW * ROWS)
    for i = 1, ROWS do
        local row = CreateFrame("Button", name .. i, list)
        row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW)
        row:SetSize(width, ROW)
        row.back = row:CreateTexture(nil, "BACKGROUND")
        row.back:SetAllPoints()
        row.back:SetColorTexture(0, 0.55, 1, 0.25)
        setup(row)
        list.rows[i] = row
    end
    function list:Draw()
        self.offset = math.max(math.min(self.offset, #self.data - ROWS), 0)
        for i, row in ipairs(self.rows) do
            row.data = self.data[i + self.offset]
            row:SetShown(row.data ~= nil)
            if row.data then fill(row, row.data) end
        end
    end
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(self, delta)
        self.offset = self.offset - delta * 3
        self:Draw()
        GameTooltip:Hide()
    end)
    return list
end

local function SetupRun(row)
    row.value = Text(row, 11, "RIGHT")
    row.value:SetPoint("RIGHT", -6, 0)
    row.value:SetWidth(75)
    row.time = Text(row, 11, "RIGHT")
    row.time:SetPoint("RIGHT", row.value, "LEFT", -4, 0)
    row.time:SetWidth(50)
    row.name = Text(row, 11, "LEFT")
    row.name:SetPoint("LEFT", 6, 0)
    row.name:SetPoint("RIGHT", row.time, "LEFT", -4, 0)
    row:SetScript("OnClick", function(self)
        selected = self.data.start
        dropList.offset = 0
        splits.UpdateDrops()
    end)
end

local function FillRun(row, entry)
    row.name:SetText(date("%d %b %H:%M", entry.start) .. (entry.route and "  " .. entry.route or ""))
    row.time:SetText(entry.total and splits.FormatTime(entry.total) or entry.current and "now" or "-")
    row.value:SetText(splits.FormatMoney(entry.value))
    row.back:SetShown(entry.start == selected)
end

local function SetupDrop(row)
    row.value = Text(row, 11, "RIGHT")
    row.value:SetPoint("RIGHT", -6, 0)
    row.value:SetWidth(75)
    row.name = Text(row, 11, "LEFT")
    row.name:SetPoint("LEFT", 6, 0)
    row.name:SetPoint("RIGHT", row.value, "LEFT", -4, 0)
    row.back:Hide()
    row:SetScript("OnEnter", function(self)
        if not self.data.link then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(self.data.link)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
end

local function FillDrop(row, line)
    if line.link then
        local text = "   " .. line.link .. (line.n > 1 and " x" .. line.n or "")
        local left = line.n - line.taken
        if left > 0 then text = text .. "  |cff808080" .. (line.taken > 0 and left .. " left" or "left") .. "|r" end
        row.name:SetText(text)
    else
        row.name:SetText("|cffffd100" .. line.title .. "|r")
    end
    row.value:SetText(splits.FormatMoney(line.value))
end

-- The lines on the right: a title per source, followed by its items, most valuable first.
local function GetLines(entry)
    local lines = {}
    if not entry then return lines end
    if entry.coins > 0 then lines[1] = { title = "Coins", value = entry.coins } end
    for _, source in ipairs(splits.DROP_SOURCES) do
        local items, total = {}, 0
        for _, drop in ipairs(entry.drops) do
            if drop.source == source.key then
                local value = splits.GetPrice(drop.link) * drop.n
                total = total + value
                items[#items + 1] = { link = drop.link, n = drop.n, taken = drop.taken, value = value }
            end
        end
        if #items > 0 then
            table.sort(items, function(a, b)
                if a.value ~= b.value then return a.value > b.value end
                return a.link < b.link
            end)
            lines[#lines + 1] = { title = source.name, value = total }
            for _, item in ipairs(items) do lines[#lines + 1] = item end
        end
    end
    return lines
end

local retries = 0
function splits.UpdateDrops()
    if not window or not window:IsShown() then return end
    local runs, sum, allLoaded = splits.GetHistory(), 0, true
    local current
    for _, entry in ipairs(runs) do
        local loaded
        entry.value, loaded = splits.GetValue(entry)
        allLoaded = allLoaded and loaded
        sum = sum + entry.value
        if entry.start == selected then current = entry end
    end
    if not current then
        current = runs[1]
        selected = current and current.start
    end
    window.entry = current
    window.share:SetShown(current ~= nil)
    runList.data, dropList.data = runs, GetLines(current)
    runList:Draw()
    dropList:Draw()
    window.empty:SetShown(#runs == 0)
    window.summary:SetText(#runs == 0 and "" or
        #runs .. (#runs == 1 and " run" or " runs") .. ", " .. splits.FormatMoney(sum / #runs) .. " on average")
    -- Items seen for the first time this session load in the background; look again when they have.
    if not allLoaded and retries < 5 then
        retries = retries + 1
        C_Timer.After(1, splits.UpdateDrops)
    end
end

local function Place()
    local db = splits.db
    window:ClearAllPoints()
    if db.windowLeft then
        window:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", db.windowLeft, db.windowTop)
    else
        window:SetPoint("CENTER")
    end
end

local function CreateWindow()
    window = CreateFrame("Frame", "GuysQoLDropsWindow", UIParent)
    window:Hide()
    window:SetSize(LEFT + RIGHT + 10, TOP + ROW * ROWS + BOTTOM)
    window:SetFrameStrata("HIGH")
    window:EnableMouse(true)
    tinsert(UISpecialFrames, "GuysQoLDropsWindow") -- Escape closes it
    local bg = window:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.05, 0.07, 0.94)
    local divider = window:CreateTexture(nil, "ARTWORK")
    divider:SetPoint("TOPLEFT", LEFT + 5, -TOP)
    divider:SetPoint("BOTTOMLEFT", LEFT + 5, BOTTOM)
    divider:SetWidth(1)
    divider:SetColorTexture(1, 1, 1, 0.15)

    mover = ns.NewMover(window, function()
        splits.db.windowLeft, splits.db.windowTop = window:GetLeft(), window:GetTop()
        Place()
    end)
    local title = CreateFrame("Button", "GuysQoLDropsTitle", window)
    title:SetPoint("TOPLEFT")
    title:SetPoint("TOPRIGHT", -TOP, 0)
    title:SetHeight(TOP)
    title:SetScript("OnClick", function() mover:HandleClick() end)
    title:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Ctrl-click: unlock to move, and again to lock.", 1, 1, 1)
        GameTooltip:AddLine("Values are auction prices, or the vendor's price where there is none.", 1, 1, 1)
        GameTooltip:Show()
    end)
    title:SetScript("OnLeave", GameTooltip_Hide)
    mover:AddHandle(title)
    local name = Text(title, 14, "LEFT")
    name:SetPoint("LEFT", 8, 0)
    name:SetText("Zul'Farrak runs")
    local close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function() window:Hide() end)

    runList = NewList("GuysQoLRunRow", 0, LEFT, SetupRun, FillRun)
    dropList = NewList("GuysQoLDropRow", LEFT + 10, RIGHT, SetupDrop, FillDrop)
    window.empty = Text(window, 12, "LEFT")
    window.empty:SetPoint("TOPLEFT", 8, -TOP - 6)
    window.empty:SetText("No runs recorded yet.")
    window.summary = Text(window, 11, "LEFT")
    window.summary:SetPoint("BOTTOMLEFT", 8, 7)
    window.share = splits.NewShareButton(window, "GuysQoLDropsShare", function() return window.entry end)
    window.share:SetPoint("BOTTOMRIGHT", -8, 5)
    Place()
end

function splits.ToggleDrops()
    if not window then CreateWindow() end
    if window:IsShown() then
        window:Hide()
        return
    end
    selected, retries = nil, 0
    runList.offset, dropList.offset = 0, 0
    window:Show()
    splits.UpdateDrops()
end
