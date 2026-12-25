-- Posting runs to guild chat: by hand with the Share buttons, and new best times by themselves.

local _, ns = ...
local splits = ns.modules.splits

local SETTLE = 15 -- seconds a finish must stand before it is announced, so a wrong click can be undone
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
        if total and splits.db.announce and IsInGuild() and (not best or total < best.total) then
            local text = Title(run.route) .. ": " .. splits.FormatTime(total) .. ", a new personal best"
            Send({ text .. (best and " by " .. splits.FormatTime(best.total - total) .. "!" or "!") })
        end
    end
    if #outbox > 0 and not ChatLocked() then
        C_ChatInfo.SendChatMessage(table.remove(outbox, 1), "GUILD")
    end
end
