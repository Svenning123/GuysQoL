-- Reads Nova Instance Tracker's log and turns it into what the panel shows. No frames in here.

local _, ns = ...
local nova = ns.NewModule("nova")

nova.WINDOW = 3600 -- an instance stops counting an hour after you leave it

-- Instances that currently count towards the hourly limit, oldest first.
-- Each is { name, enter, leave, live }; leave is "now" for the instance you are inside.
function nova.GetRuns(now)
    local runs = {}
    local NIT = _G.NIT
    local log = NIT and NIT.data and NIT.data.instances
    if not log then return runs end

    local me = NIT.perCharOnly and NIT.UnitName("player")
    for i, v in ipairs(log) do -- NIT stores newest first
        if v.enteredTime and (not me or me == v.playerName) and NIT:instanceHasLockout(v.instanceID, v) then
            local live = i == 1 and NIT.inInstance ~= nil
            local leave = v.leftTime
            if live then
                leave = now
            elseif not leave or leave == 0 then
                leave = v.enteredTime -- exit was never recorded; NIT falls back to this too
            end
            if leave > now - nova.WINDOW then
                table.insert(runs, 1, { name = v.instanceName, enter = v.enteredTime, leave = leave, live = live })
            end
        end
    end
    return runs
end

-- Seconds until a new instance can be entered, or nil if one is available now.
function nova.NextAvailable(runs, limit, now)
    local over = #runs - limit
    if over < 0 then return nil end
    local expires = {}
    for i, r in ipairs(runs) do expires[i] = r.leave + nova.WINDOW end
    table.sort(expires)
    return expires[over + 1] - now
end

-- Places runs on a bar covering the last hour (right edge = now). Works in whole pixels and always keeps
-- `gap` pixels between neighbours, and at least `minWidth` per run, however short the real gap or run was.
function nova.Layout(runs, now, width, gap, minWidth)
    local start = now - nova.WINDOW
    local function X(t) return math.floor((t - start) / nova.WINDOW * width + 0.5) end

    local out = {}
    local limit = width
    for i = #runs, 1, -1 do
        local x2 = math.min(X(runs[i].leave), limit)
        local x1 = math.min(math.max(X(runs[i].enter), 0), x2 - minWidth)
        out[i] = { x1, x2 }
        limit = x1 - gap
    end
    -- Anything squeezed past the left edge gets pushed back in, so every counted run stays visible.
    local floor = 0
    for i = 1, #runs do
        local b = out[i]
        b[1] = math.max(b[1], floor)
        b[2] = math.max(b[2], b[1] + minWidth)
        floor = b[2] + gap
    end
    return out
end

function nova.FormatTime(s)
    if s >= 60 then return string.format("%d min %02d sec", math.floor(s / 60), s % 60) end
    return string.format("%d sec", s)
end
