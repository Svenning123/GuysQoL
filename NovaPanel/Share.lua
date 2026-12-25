-- Posting runs to guild chat: by hand with the Share buttons, and new best times after asking.
-- The game blocks messages an addon sends by itself, for example from a timer. So everything is sent directly in the
-- OnClick of a button, as one message per click.

local _, ns = ...
local splits = ns.modules.splits

local SETTLE = 15 -- seconds a finish must stand before it counts as a new best time, so a wrong click can be undone

local pending -- { run, best (the total to beat, or nil), at }

local function ChatLocked()
    if not C_ChatInfo.InChatMessagingLockdown then return false end
    local locked = C_ChatInfo.InChatMessagingLockdown()
    return (issecretvalue and issecretvalue(locked)) or locked == true
end

-- Pyramid and no skip kill the same bosses, so the guild sees both as a full run, with one personal best for the two.
local GUILD_ROUTES = { skip = "skip", pyramid = "full", ["no skip"] = "full" }

local function GetGuildBest(route)
    local fastest
    for other, best in pairs(splits.db.best) do
        if GUILD_ROUTES[other] == GUILD_ROUTES[route] then fastest = math.min(best.total, fastest or best.total) end
    end
    return fastest
end

local function Title(route) return "ZF" .. (route and " (" .. GUILD_ROUTES[route] .. ")" or "") end
local function NewBest(route, total) return Title(route) .. ": " .. splits.FormatTime(total) .. " (New PB!)" end

-- The message for a run as kept in the history. With every split it is about 210 characters; the game allows 255.
function splits.GetShareText(entry, withSplits)
    local text
    if entry.total then
        local best = GetGuildBest(entry.route)
        if not best or entry.total <= best then text = NewBest(entry.route, entry.total)
        else text = Title(entry.route) .. ": " .. splits.FormatTime(entry.total) .. " (PB " .. splits.FormatTime(best) .. ")" end
    else
        text = Title(entry.route) .. (entry.current and ", still going" or ", not finished")
    end
    if not withSplits then return text end
    local done = {}
    for _, step in ipairs(splits.STEPS) do
        local at = entry.at and entry.at[step.id]
        if at then done[#done + 1] = { at = at, text = step.short .. " " .. splits.FormatTime(at), order = #done } end
    end
    table.sort(done, function(a, b) if a.at ~= b.at then return a.at < b.at end return a.order < b.order end)
    for i, split in ipairs(done) do text = text .. (i == 1 and " - " or ", ") .. split.text end
    return text:sub(1, 255)
end

-- Only call this from a click. Returns whether it was sent.
local function Send(text)
    if not IsInGuild() then
        ns.Print("you're not in a guild.")
    elseif ChatLocked() then
        ns.Print("the game blocks addon messages right now. Try again in a moment.")
    else
        C_ChatInfo.SendChatMessage(text, "GUILD")
        return true
    end
    return false
end

function splits.Share(entry, withSplits)
    if entry then Send(splits.GetShareText(entry, withSplits)) end
end

local prompt

local function Never()
    splits.db.guildPost = "NEVER"
    ns.Print("you won't be asked to post new best times again. Change it with /guys.")
end

local function CreatePrompt()
    prompt = CreateFrame("Frame", "GuysQoLGuildPrompt", UIParent)
    prompt:Hide()
    prompt:SetSize(360, 120)
    prompt:SetPoint("TOP", 0, -180)
    prompt:SetFrameStrata("DIALOG")
    prompt:EnableMouse(true)
    tinsert(UISpecialFrames, "GuysQoLGuildPrompt") -- Escape closes it: nothing is posted
    local bg = prompt:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.05, 0.07, 0.94)

    local title = prompt:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    title:SetPoint("TOP", 0, -12)
    title:SetText("New personal best! Post it to guild chat?")
    prompt.preview = prompt:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    prompt.preview:SetPoint("TOP", 0, -36)
    prompt.preview:SetWidth(330)

    local function Button(text, x, onClick)
        local button = CreateFrame("Button", nil, prompt, "UIPanelButtonTemplate")
        button:SetSize(105, 24)
        button:SetPoint("BOTTOM", x, 14)
        button:SetText(text)
        button:SetScript("OnClick", onClick)
        return button
    end
    -- Stays open when it couldn't be sent, to try again.
    prompt.yes = Button("Post", -112, function() if Send(prompt.message) then prompt:Hide() end end)
    prompt.no = Button("Not now", 0, function() prompt:Hide() end)
    prompt.never = Button("Never ask", 112, function() Never() prompt:Hide() end)
end

local function Ask(message)
    if not prompt then CreatePrompt() end
    prompt.message = message
    prompt.preview:SetText(message)
    prompt:Show()
end

function splits.OnFinished(run)
    pending = { run = run, best = GetGuildBest(run.route), at = GetServerTime() }
end

-- Called a few times a second.
function splits.UpdateShare()
    if pending and GetServerTime() - pending.at >= SETTLE then
        local run, best = pending.run, pending.best
        pending = nil
        local finished = splits.FinishedAt(run)
        local total = finished and finished - run.start
        if total and splits.db.guildPost ~= "NEVER" and IsInGuild() and (not best or total < best) then
            Ask(NewBest(run.route, total))
        end
    end
end
