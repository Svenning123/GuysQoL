-- Guys QoL: shared plumbing. Each tool is a module with its own folder, its own table (ns.modules.<key>)
-- and its own saved settings (GuysQoLDB.<key>, reachable as module.db).
--
-- A module may define:
--   defaults    settings filled in when missing
--   OnLogin()   called once at PLAYER_LOGIN, when module.db is ready
--   OnSlash(cmd, rest)  handles "/guys <key> <cmd> <rest>"
--   help        lines printed by "/guys help"

local ADDON, ns = ...

ns.modules = {}
local order = {}

function ns.NewModule(key)
    local m = { key = key, defaults = {}, help = {} }
    ns.modules[key] = m
    order[#order + 1] = m
    return m
end

function ns.Print(msg) print("|cff3399ffGuys QoL:|r " .. msg) end

-- Every movable frame works the same: Ctrl-click unlocks it, then it drags with the left button, and another
-- Ctrl-click locks it again. A green outline shows that it is unlocked. Everything starts locked.
--   save      called after a drag, to store and apply the position
--   onToggle  optional, called with true/false when the lock changes
-- Handles are the parts to drag by. Their OnClick must call mover:HandleClick() first and stop if it returns true.
function ns.NewMover(frame, save, onToggle)
    local mover = { unlocked = false }
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)

    local outline = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    outline:SetPoint("TOPLEFT", -2, 2)
    outline:SetPoint("BOTTOMRIGHT", 2, -2)
    outline:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    outline:SetBackdropBorderColor(0.2, 1, 0.3, 1)
    outline:Hide()

    function mover:SetUnlocked(on)
        self.unlocked = on
        outline:SetShown(on)
        if onToggle then onToggle(on) end
    end

    function mover:HandleClick()
        if not IsControlKeyDown() then return false end
        self:SetUnlocked(not self.unlocked)
        return true
    end

    function mover:AddHandle(handle)
        handle:RegisterForDrag("LeftButton")
        handle:SetScript("OnDragStart", function()
            if self.unlocked then
                self.dragging = true
                frame:StartMoving()
            end
        end)
        handle:SetScript("OnDragStop", function()
            if not self.dragging then return end
            self.dragging = false
            frame:StopMovingOrSizing()
            frame:SetUserPlaced(false) -- the modules store the position themselves
            save()
        end)
    end
    return mover
end

-- A scrolling list on an options page. The settings list makes a frame from an XML template with list.mixin when the
-- page opens, maybe a new one each time, so the list itself is kept and moved into the current one.
--   refresh        called when the page opens; fills list.content with rows, then calls list.SetSize(rows, height)
--   list.IsOpen()  whether the page is open
function ns.NewOptionsList(emptyText, refresh)
    local list = { mixin = {} }
    local frame, empty, scroll
    local host -- the frame on the options page that holds the list, while that page is open

    local function Create()
        frame = CreateFrame("Frame")
        empty = frame:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        empty:SetPoint("TOPLEFT", 37, -6)
        empty:SetPoint("RIGHT", -30, 0)
        empty:SetJustifyH("LEFT")
        empty:SetText(emptyText)

        scroll = CreateFrame("ScrollFrame", nil, frame, "ScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", 37, 0)
        scroll:SetPoint("BOTTOMRIGHT", -30, 0)
        list.content = CreateFrame("Frame", nil, scroll)
        list.content:SetSize(1, 1)
        scroll:SetScrollChild(list.content)
        scroll:SetScript("OnSizeChanged", function(_, width) list.content:SetWidth(width) end)
    end

    function list.IsOpen() return host ~= nil end

    function list.SetSize(count, rowHeight)
        list.content:SetSize(scroll:GetWidth(), math.max(count * rowHeight, 1))
        empty:SetShown(count == 0)
    end

    function list.mixin:Init()
        if not frame then Create() end
        host = self
        frame:SetParent(self)
        frame:ClearAllPoints()
        frame:SetAllPoints(self)
        frame:Show()
        refresh()
    end

    function list.mixin:Release()
        if host ~= self then return end
        host = nil
        frame:Hide()
    end
    return list
end

-- Runs a function so that an error in one module is reported but doesn't stop the others.
local function Guard(fn, ...)
    if fn then xpcall(fn, geterrorhandler(), ...) end
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(self, event, name)
    if event == "ADDON_LOADED" and name == ADDON then
        self:UnregisterEvent("ADDON_LOADED")
        GuysQoLDB = GuysQoLDB or {}
        for _, m in ipairs(order) do
            local db = GuysQoLDB[m.key] or {}
            GuysQoLDB[m.key] = db
            for k, v in pairs(m.defaults) do
                if db[k] == nil then db[k] = type(v) == "table" and CopyTable(v) or v end
            end
            m.db = db
        end
    elseif event == "PLAYER_LOGIN" then
        for _, m in ipairs(order) do Guard(m.OnLogin) end
        Guard(ns.RegisterOptions)
    end
end)

SLASH_GUYSQOL1 = "/guys"
SLASH_GUYSQOL2 = "/gqol" -- the command until 0.11.1
SLASH_GUYSQOL3 = "/tqol" -- the old name of the addon
SlashCmdList.GUYSQOL = function(input)
    local key, cmd, rest = input:match("^%s*(%S*)%s*(%S*)%s*(.-)%s*$")
    local m = ns.modules[key:lower()]
    if m and m.OnSlash then
        m.OnSlash(cmd:lower(), rest)
    elseif key == "" and ns.OpenOptions() then
        return
    else
        ns.Print("/guys opens the options.")
        for _, mod in ipairs(order) do
            for _, line in ipairs(mod.help) do print("  " .. line) end
        end
    end
end
