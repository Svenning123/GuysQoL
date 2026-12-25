-- Posting runs to guild chat: by hand with the Share buttons, and new best times after asking.

local _, ns = ...
local splits = ns.modules.splits

local SETTLE = 15 -- seconds a finish must stand before it counts as a new best time, so a wrong click can be undone
local MAX_LENGTH = 250

local outbox = {}
local pending -- { run, best (the time to beat), at }

local function ChatLocked()
    if not C_ChatInfo.InChatMessagingLockdown then return false end
    local locked = C_ChatInfo.InChatMessagingLockdown()
    return (issecretvalue and issecretvalue(locked)) or locked == true
end

local function Title(route) return "Zul'Farrak " .. (route and route .. " " or "") .. "run" end

-- The messages for a run as kept in the history.
function splits.GetShareLines(entry)
    local lines = {}
    local best = entry.route and splits.db.best[entry.route]
    if entry.total then
        local text = Title(entry.route) .. ": " .. splits.FormatTime(entry.total)
        if not best or entry.total <= best.total then text = text .. " (personal best)"
        else text = text .. " (best " .. splits.FormatTime(best.total) .. ")" end
        lines[1] = text
    else
        lines[1] = Title(entry.route) .. (entry.current and ", still going" or ", not finished")
    end
    local done = {}
    for _, step in ipairs(splits.STEPS) do
        local at = entry.at and entry.at[step.id]
        if at then done[#done + 1] = { at = at, text = step.short .. " " .. splits.FormatTime(at), order = #done } end
    end
    table.sort(done, function(a, b) if a.at ~= b.at then return a.at < b.at end return a.order < b.order end)
    local line
    for _, split in ipairs(done) do
        if line and #line + #split.text + 2 > MAX_LENGTH then
            lines[#lines + 1] = line
            line = nil
        end
        line = line and line .. ", " .. split.text or split.text
    end
    lines[#lines + 1] = line
    return lines
end

local function Send(lines)
    for _, line in ipairs(lines) do outbox[#outbox + 1] = line end
    if ChatLocked() then ns.Print("the game blocks addon messages right now. Your run is posted as soon as it can be.") end
end

function splits.Share(entry)
    if not entry then return end
    if not IsInGuild() then
        ns.Print("you're not in a guild.")
    elseif #outbox == 0 then -- a second click while the first is waiting does nothing
        Send(splits.GetShareLines(entry))
    end
end

local prompt

local function Answer(yes)
    local message = prompt.message
    prompt:Hide()
    if prompt.remember:GetChecked() then
        splits.db.guildPost = yes and "ALWAYS" or "NEVER"
        ns.Print("new best times are " .. (yes and "always" or "never") .. " posted to guild chat from now on. Change it with /gqol.")
    end
    if yes then Send({ message }) end
end

local function CreatePrompt()
    prompt = CreateFrame("Frame", "GuysQoLGuildPrompt", UIParent)
    prompt:Hide()
    prompt:SetSize(360, 150)
    prompt:SetPoint("TOP", 0, -180)
    prompt:SetFrameStrata("DIALOG")
    prompt:EnableMouse(true)
    tinsert(UISpecialFrames, "GuysQoLGuildPrompt") -- Escape closes it: nothing is posted or remembered
    local bg = prompt:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.05, 0.07, 0.94)

    local title = prompt:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    title:SetPoint("TOP", 0, -12)
    title:SetText("New personal best! Post it to guild chat?")
    prompt.preview = prompt:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    prompt.preview:SetPoint("TOP", 0, -36)
    prompt.preview:SetWidth(330)

    prompt.remember = CreateFrame("CheckButton", nil, prompt, "UICheckButtonTemplate")
    prompt.remember:SetSize(24, 24)
    prompt.remember:SetPoint("BOTTOMLEFT", 105, 44)
    local label = prompt:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    label:SetPoint("LEFT", prompt.remember, "RIGHT", 2, 0)
    label:SetText("Remember my choice")
    prompt.remember:SetHitRectInsets(0, -140, 0, 0) -- the label can be clicked too

    local function Button(text, x, yes)
        local button = CreateFrame("Button", nil, prompt, "UIPanelButtonTemplate")
        button:SetSize(110, 24)
        button:SetPoint("BOTTOM", x, 14)
        button:SetText(text)
        button:SetScript("OnClick", function() Answer(yes) end)
        return button
    end
    prompt.yes = Button("Yes", -60, true)
    prompt.no = Button("No", 60, false)
end

local function Ask(message)
    if not prompt then CreatePrompt() end
    prompt.message = message
    prompt.preview:SetText(message)
    prompt.remember:SetChecked(false)
    prompt:Show()
end

-- Called when a run is finished, with the best time before it.
function splits.OnFinished(run, best)
    pending = { run = run, best = best, at = GetServerTime() }
end

-- Called a few times a second.
function splits.UpdateShare()
    if pending and GetServerTime() - pending.at >= SETTLE then
        local run, best = pending.run, pending.best
        pending = nil
        local finished = splits.FinishedAt(run)
        local total = finished and finished - run.start
        if total and splits.db.guildPost ~= "NEVER" and IsInGuild() and (not best or total < best.total) then
            local text = Title(run.route) .. ": " .. splits.FormatTime(total) .. ", a new personal best"
            text = text .. (best and " by " .. splits.FormatTime(best.total - total) .. "!" or "!")
            if splits.db.guildPost == "ALWAYS" then Send({ text }) else Ask(text) end
        end
    end
    if #outbox > 0 and not ChatLocked() then
        C_ChatInfo.SendChatMessage(table.remove(outbox, 1), "GUILD")
    end
end
