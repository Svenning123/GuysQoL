-- The panel: count on the left, status text on the right, timeline of the last hour underneath.

local _, ns = ...
local nova = ns.modules.nova

nova.defaults = { scale = 1 }

local WIDTH, HEIGHT, COUNT_WIDTH, BAR_HEIGHT = 260, 48, 44, 11
local GAP, MIN_BLOCK = 3, 4 -- timeline spacing, in UI units
local BLUE, LIVE_BLUE = { 0.00, 0.55, 1.00 }, { 0.45, 0.80, 1.00 }

local panel, mover
local blocks = {}

-- Size of one screen pixel in the panel's own units.
local function PixelSize()
    local _, screenHeight = GetPhysicalScreenSize()
    return 768 / screenHeight / panel:GetEffectiveScale()
end

local function PlacePanel()
    local db = nova.db
    panel:SetScale(db.scale)
    panel:ClearAllPoints()
    if db.left then
        -- On a whole pixel, so the timeline gaps all render equally wide.
        local px = PixelSize()
        local left, top = db.left / db.scale, db.top / db.scale
        panel:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT",
            math.floor(left / px + 0.5) * px, math.floor(top / px + 0.5) * px)
    else
        panel:SetPoint("TOP", UIParent, "TOP", 0, -120 / db.scale)
    end
end

local function ShowTooltip()
    local now = GetServerTime()
    local runs = nova.GetRuns(now)
    -- Beside the panel, on the side with more room: the Zul'Farrak splits hang underneath.
    GameTooltip:SetOwner(panel, "ANCHOR_NONE")
    if (panel:GetCenter() or 0) * panel:GetEffectiveScale() > UIParent:GetWidth() * UIParent:GetEffectiveScale() / 2 then
        GameTooltip:SetPoint("TOPRIGHT", panel, "TOPLEFT", -4, 0)
    else
        GameTooltip:SetPoint("TOPLEFT", panel, "TOPRIGHT", 4, 0)
    end
    GameTooltip:AddLine("Instances in the last hour")
    if #runs == 0 then GameTooltip:AddLine("None", 0.6, 0.6, 0.6) end
    for i, r in ipairs(runs) do
        local spent = "(" .. nova.FormatTime(math.max(r.leave - r.enter, 0)) .. ")"
        local status = r.live and "inside now" or "frees in " .. nova.FormatTime(r.leave + nova.WINDOW - now)
        GameTooltip:AddDoubleLine(i .. ". " .. (r.name or "?") .. " " .. spent, status, 1, 1, 1, 0.6, 0.8, 1)
        local entry = ns.modules.splits.GetRunDuring(r.enter, r.leave) -- only Zul'Farrak runs have one
        if entry then
            local loot = ns.modules.splits.GetValue(entry) - entry.coins
            GameTooltip:AddDoubleLine("    Coins " .. ns.modules.splits.FormatMoney(entry.coins), "Loot " .. ns.modules.splits.FormatMoney(loot), 0.8, 0.8, 0.8, 0.8, 0.8, 0.8)
        end
    end
    GameTooltip:AddLine("Click: instance log.  Right-click: Zul'Farrak loot.", 0.5, 0.5, 0.5)
    GameTooltip:AddLine((mover.unlocked and "Drag: move.  Ctrl-click: lock." or "Ctrl-click: unlock to move."), 0.5, 0.5, 0.5)
    GameTooltip:Show()
end

local function Update()
    local now = GetServerTime()
    local runs = nova.GetRuns(now)
    panel:SetShown(nova.IsShown() and #runs > 0) -- nothing to tell without a counted instance
    if not panel:IsShown() then return end
    local limit = NIT.hourlyLimit or 5
    local wait = nova.NextAvailable(runs, limit, now)

    panel.count:SetText(#runs)
    if wait then
        panel.count:SetTextColor(1, 0.35, 0.3)
        panel.text:SetText("next available in " .. nova.FormatTime(wait))
        panel.text:SetTextColor(1, 1, 1)
    else
        panel.count:SetTextColor(1, 1, 1)
        panel.text:SetText((limit - #runs) .. " available")
        panel.text:SetTextColor(0.6, 0.6, 0.6)
    end

    local px = PixelSize()
    local function Pixels(units) return math.floor(units / px + 0.5) end
    local spots = nova.Layout(runs, now, Pixels(WIDTH), math.max(Pixels(GAP), 2), math.max(Pixels(MIN_BLOCK), 2))
    for i, spot in ipairs(spots) do
        local b = blocks[i]
        if not b then
            b = panel.bar:CreateTexture(nil, "ARTWORK")
            blocks[i] = b
        end
        local c = runs[i].live and LIVE_BLUE or BLUE
        b:SetColorTexture(c[1], c[2], c[3], 1)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", panel.bar, "TOPLEFT", spot[1] * px, 0)
        b:SetPoint("BOTTOMLEFT", panel.bar, "BOTTOMLEFT", spot[1] * px, 0)
        b:SetWidth((spot[2] - spot[1]) * px)
        b:Show()
    end
    for i = #spots + 1, #blocks do blocks[i]:Hide() end

    if GameTooltip:IsOwned(panel) then ShowTooltip() end
end

local function CreatePanel()
    panel = CreateFrame("Button", "GuysQoLNovaPanel", UIParent)
    panel:SetSize(WIDTH, HEIGHT)
    panel:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    local bg = panel:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.05, 0.07, 0.8)

    panel.bar = CreateFrame("Frame", nil, panel)
    panel.bar:SetPoint("BOTTOMLEFT")
    panel.bar:SetPoint("BOTTOMRIGHT")
    panel.bar:SetHeight(BAR_HEIGHT)
    local track = panel.bar:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints()
    track:SetColorTexture(0, 0, 0, 0.7)

    local divider = panel:CreateTexture(nil, "ARTWORK")
    divider:SetPoint("TOPLEFT", COUNT_WIDTH, 0)
    divider:SetPoint("BOTTOMLEFT", COUNT_WIDTH, BAR_HEIGHT)
    divider:SetWidth(1)
    divider:SetColorTexture(1, 1, 1, 0.15)

    panel.count = panel:CreateFontString(nil, "OVERLAY")
    panel.count:SetFont(STANDARD_TEXT_FONT, 24, "OUTLINE")
    panel.count:SetPoint("CENTER", panel, "TOPLEFT", COUNT_WIDTH / 2, -(HEIGHT - BAR_HEIGHT) / 2)

    panel.text = panel:CreateFontString(nil, "OVERLAY")
    panel.text:SetFont(STANDARD_TEXT_FONT, 12, "")
    panel.text:SetPoint("CENTER", panel, "TOPLEFT", (COUNT_WIDTH + WIDTH) / 2, -(HEIGHT - BAR_HEIGHT) / 2)

    mover = ns.NewMover(panel, function()
        nova.db.left = panel:GetLeft() * nova.db.scale
        nova.db.top = panel:GetTop() * nova.db.scale
        PlacePanel()
    end)
    mover:AddHandle(panel)
    panel:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            ns.modules.splits.ToggleDrops()
        elseif not mover:HandleClick() then
            NIT:openInstanceLogFrame()
        end
        if GameTooltip:IsOwned(panel) then ShowTooltip() end
    end)
    panel:SetScript("OnEnter", ShowTooltip)
    panel:SetScript("OnLeave", GameTooltip_Hide)

    -- On its own frame: a hidden panel gets no OnUpdate and could never come back.
    local ticker = CreateFrame("Frame")
    local elapsed = 0
    ticker:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed >= 0.25 then
            elapsed = 0
            Update()
        end
    end)
end

-- This module replaces the standalone "Nova Instance Tracker - Panel" addon. When that one is still
-- enabled, take over its position once, hide it, and disable it from the next reload on.
local OLD_ADDON = "NovaInstanceTracker_Panel"
local function ReplaceOldAddon()
    if not C_AddOns.IsAddOnLoaded(OLD_ADDON) then return end
    if NITPanelDB and not nova.db.imported then
        for _, k in ipairs({ "scale", "left", "top", "hidden" }) do
            if NITPanelDB[k] ~= nil then nova.db[k] = NITPanelDB[k] end
        end
        nova.db.imported = true
    end
    if NITPanelFrame then NITPanelFrame:Hide() end
    C_AddOns.DisableAddOn(OLD_ADDON)
    ns.Print("replaced the old Nova Instance Tracker - Panel addon and disabled it.")
end

function nova.IsShown() return not nova.db.hidden end

function nova.SetShown(shown)
    nova.db.hidden = not shown or nil
    if panel then Update() end
end

function nova.OnLogin()
    if not _G.NIT then return end -- Nova Instance Tracker isn't installed or enabled
    ReplaceOldAddon()
    CreatePanel()
    PlacePanel()
    Update()
    local events = CreateFrame("Frame")
    events:RegisterEvent("UI_SCALE_CHANGED")
    events:RegisterEvent("DISPLAY_SIZE_CHANGED")
    events:SetScript("OnEvent", PlacePanel)
end

nova.help = { "/gqol nova (or /nitp): show/hide the instance panel  |  scale 1.2  |  reset" }

function nova.OnSlash(cmd, rest)
    local db = nova.db
    if not panel then
        ns.Print("the instance panel needs the Nova Instance Tracker addon.")
    elseif cmd == "" then
        nova.SetShown(not nova.IsShown())
        if nova.IsShown() and not panel:IsShown() then
            ns.Print("instance panel on. It appears once an instance is logged.")
        end
    elseif cmd == "scale" and tonumber(rest) then
        db.scale = math.min(math.max(tonumber(rest), 0.5), 3)
        PlacePanel()
        Update()
    elseif cmd == "reset" then
        db.left, db.top, db.scale = nil, nil, 1
        PlacePanel()
        nova.SetShown(true)
    else
        ns.Print(nova.help[1])
    end
end

SLASH_NITPANEL1 = "/nitp"
SlashCmdList.NITPANEL = function(input)
    local cmd, rest = input:lower():match("^%s*(%S*)%s*(%S*)")
    nova.OnSlash(cmd, rest)
end
