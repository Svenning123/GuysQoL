-- The splits list, attached under the Nova panel (or above it, when there's no room below).

local _, ns = ...
local splits = ns.modules.splits

local HEADER, ROW, FOOTER, PAD = 20, 16, 20, 6
local TIME_WIDTH, DELTA_WIDTH = 48, 48
local KEEP_AFTER_LEAVING = 300 -- seconds the list stays up outside the instance

local frame
local rows = {}
local ROUTE_NAMES = { skip = "Skip", full = "Full" }
local LOOTED, NOT_LOOTED = "|TInterface\\AddOns\\GuysQoL\\NovaPanel\\Looted:12:12|t ", "|TInterface\\AddOns\\GuysQoL\\NovaPanel\\NotLooted:12:12|t "

local function Text(parent, size, justify)
    local t = parent:CreateFontString(nil, "OVERLAY")
    t:SetFont(STANDARD_TEXT_FONT, size, "")
    t:SetJustifyH(justify)
    t:SetWordWrap(false)
    return t
end

local function AddTooltip(button, lines)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM", 0, -4)
        for _, line in ipairs(lines) do GameTooltip:AddLine(line, 1, 1, 1) end
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)
end

local function GetRow(i)
    if rows[i] then return rows[i] end
    local row = CreateFrame("Button", "GuysQoLSplitRow" .. i, frame)
    row:SetHeight(ROW)
    row:SetPoint("TOPLEFT", 0, -HEADER - (i - 1) * ROW)
    row:SetPoint("TOPRIGHT", 0, -HEADER - (i - 1) * ROW)
    row.current = row:CreateTexture(nil, "BACKGROUND")
    row.current:SetAllPoints()
    row.current:SetColorTexture(0, 0.55, 1, 0.25)
    row.time = Text(row, 11, "RIGHT")
    row.time:SetPoint("RIGHT", -PAD, 0)
    row.time:SetWidth(TIME_WIDTH)
    row.delta = Text(row, 11, "RIGHT")
    row.delta:SetPoint("RIGHT", row.time, "LEFT")
    row.delta:SetWidth(DELTA_WIDTH)
    row.name = Text(row, 11, "LEFT")
    row.name:SetPoint("LEFT", PAD, 0)
    row.name:SetPoint("RIGHT", row.delta, "LEFT")
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(self, button)
        if not self.step.manual then return end
        if button == "RightButton" then splits.ClearStep(self.step.id) else splits.SetByHand(self.step.id) end
    end)
    AddTooltip(row, { "Left-click: split now, if it was missed.", "Right-click: clear this split." })
    rows[i] = row
    return row
end

local function Place()
    local panel = frame:GetParent()
    frame:ClearAllPoints()
    if (panel:GetBottom() or 0) > frame:GetHeight() then
        frame:SetPoint("TOPLEFT", panel, "BOTTOMLEFT", 0, -2)
        frame:SetPoint("TOPRIGHT", panel, "BOTTOMRIGHT", 0, -2)
    else
        frame:SetPoint("BOTTOMLEFT", panel, "TOPLEFT", 0, 2)
        frame:SetPoint("BOTTOMRIGHT", panel, "TOPRIGHT", 0, 2)
    end
end

local function SetDelta(text, delta)
    if not delta then text:SetText("") return end
    text:SetText((delta > 0 and "+" or "-") .. splits.FormatTime(math.abs(delta)))
    if delta > 0 then text:SetTextColor(1, 0.4, 0.35) else text:SetTextColor(0.35, 1, 0.45) end
end

-- Every boss with an eye until it is looted, and then a checkmark.
local function GetRowText(step, run)
    if not step.bosses then return step.name end
    local parts = {}
    for i, boss in ipairs(step.bosses) do
        parts[i] = (run.looted and run.looted[boss[2]] and LOOTED or NOT_LOOTED) .. boss[1]
    end
    return table.concat(parts, " + ")
end

local moneyRun, moneyAt
local function UpdateMoney(run, now)
    if moneyRun == run and now - moneyAt < 2 then return end
    moneyRun, moneyAt = run, now
    local entry = splits.Summarize(run)
    frame.coins:SetText("Coins " .. splits.FormatMoney(entry.coins))
    frame.loot:SetText("Loot " .. splits.FormatMoney(splits.GetValue(entry) - entry.coins))
end

function splits.UpdateView()
    if not frame then return end
    local run, now = splits.GetRun(), GetServerTime()
    local shown = splits.db.enabled and run ~= nil
        and (splits.IsInside() or now - (splits.db.leftAt or 0) < KEEP_AFTER_LEAVING)
    frame:SetShown(shown)
    if not shown then return end

    local best, finished = splits.GetBest(run), splits.FinishedAt(run)
    frame.route:SetText(ROUTE_NAMES[run.route] or "")
    frame.best:SetText(best and best.total and "best " .. splits.FormatTime(best.total) or "")
    frame.total:SetText(splits.FormatTime((finished or now) - run.start))
    if finished then frame.total:SetTextColor(0.35, 1, 0.45) else frame.total:SetTextColor(1, 1, 1) end

    local steps, nextID = splits.GetSteps(run)
    local targets = splits.GetTargets(run)
    for i, step in ipairs(steps) do
        local row = GetRow(i)
        row.step = step
        row:EnableMouse(step.manual or false)
        row.name:SetText(GetRowText(step, run))
        local at, bestAt = run.at[step.id], targets[step.id]
        local isCurrent = not finished and step.id == nextID
        row.current:SetShown(isCurrent)
        if at then
            row.name:SetTextColor(1, 1, 1)
            local late = step.id == "spawn" and run.lateSpawn -- they were there before, but not in view
            row.time:SetText((late and "~" or "") .. splits.FormatTime(at - run.start))
            row.time:SetTextColor(1, 1, 1)
            SetDelta(row.delta, bestAt and at - run.start - bestAt)
        else
            row.name:SetTextColor(isCurrent and 1 or 0.6, isCurrent and 1 or 0.6, isCurrent and 1 or 0.6)
            row.time:SetText(bestAt and splits.FormatTime(bestAt) or "-")
            row.time:SetTextColor(0.45, 0.45, 0.45)
            -- Already behind on the step you're doing: show by how much.
            local late = isCurrent and bestAt and now - run.start - bestAt
            SetDelta(row.delta, late and late > 0 and late or nil)
        end
        row:Show()
    end
    for i = #steps + 1, #rows do rows[i]:Hide() end
    UpdateMoney(run, now)
    frame.share:SetShown(next(run.at) ~= nil)
    frame:SetHeight(HEADER + #steps * ROW + FOOTER)
    Place()
end

-- getEntry returns the run to share when it's clicked.
function splits.NewShareButton(parent, name, getEntry)
    local button = CreateFrame("Button", name, parent)
    button:SetSize(44, 16)
    local back = button:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0, 0.55, 1, 0.35)
    local highlight = button:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 1, 1, 0.15)
    local text = Text(button, 11, "CENTER")
    text:SetPoint("CENTER")
    text:SetText("Share")
    button:SetScript("OnClick", function()
        local entry = getEntry()
        if entry then
            entry.current = entry.current or (not entry.total and splits.IsInside() and entry.start == splits.GetRun().start) or nil
            splits.Share(entry, IsShiftKeyDown())
        end
    end)
    AddTooltip(button, { "Click: post this run to guild chat.", "Shift-click: post it with all its splits." })
    return button
end

function splits.CreateView()
    frame = CreateFrame("Frame", "GuysQoLSplits", GuysQoLNovaPanel)
    local bg = frame:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.05, 0.07, 0.8)

    local header = CreateFrame("Button", "GuysQoLSplitsHeader", frame)
    header:SetPoint("TOPLEFT")
    header:SetPoint("TOPRIGHT")
    header:SetHeight(HEADER)
    header:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    header:SetScript("OnClick", function(_, button)
        if button == "RightButton" then splits.ToggleDrops() else splits.ToggleRoute() end
    end)
    AddTooltip(header, { "Left-click: switch between skip and full.", "Right-click: past runs and their loot.", "A run starts as the same kind as your previous one. It becomes full once the Executioner is dead,",
        "and skip when you leave with everything dead but Nekrum, Sezz'ziz and Bly.",
        "The last bosses can be killed in any order. Splits are compared with when your best run had killed the same bosses.",
        "If it did them in another order, there is nothing to compare until the orders meet again.",
        "An eye by a boss: not looted yet. A checkmark: you took its coins." })
    frame.route = Text(header, 12, "LEFT")
    frame.route:SetPoint("LEFT", PAD, 0)
    frame.total = Text(header, 14, "RIGHT")
    frame.total:SetPoint("RIGHT", -PAD, 0)
    frame.best = Text(header, 11, "RIGHT")
    frame.best:SetPoint("RIGHT", frame.total, "LEFT", -10, 0)
    frame.best:SetTextColor(0.6, 0.6, 0.6)

    frame.coins = Text(frame, 11, "LEFT")
    frame.coins:SetPoint("BOTTOMLEFT", PAD, 5)
    frame.loot = Text(frame, 11, "RIGHT")
    frame.loot:SetPoint("BOTTOMRIGHT", -PAD, 5)
    frame.share = splits.NewShareButton(frame, "GuysQoLSplitsShare", function() return splits.Summarize(splits.GetRun()) end)
    frame.share:SetPoint("BOTTOM", 0, 2)
    local line = frame:CreateTexture(nil, "ARTWORK")
    line:SetPoint("BOTTOMLEFT", 0, FOOTER - 1)
    line:SetPoint("BOTTOMRIGHT", 0, FOOTER - 1)
    line:SetHeight(1)
    line:SetColorTexture(1, 1, 1, 0.15)

    -- On its own frame: a hidden list gets no OnUpdate and could never come back.
    local ticker, elapsed = CreateFrame("Frame"), 0
    ticker:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < 0.25 then return end
        elapsed = 0
        splits.LookForSpawn()
        splits.UpdateShare()
        splits.UpdateView()
    end)
    splits.UpdateView()
end
