-- Zul'Farrak speedrun splits: works out when each step of a run happened. No frames to look at in here.
--
-- Forever hides the names and IDs of mobs in dungeons and has no combat log for addons, so:
--   bosses   encounter events, which are exact
--   cage     the "Unlocking" cast; looting the Executioner's Key counts until that is seen
--   spawn    the last elite that died before the bosses were noticed: a hostile boss unit in view once every other boss
--            is dead, or else the start of their fight
--   Bly      has no encounter: the last kill of the fight after talking to him, or the last one before his corpse
--            is looted when someone else did the talking
-- Cage, spawn and Bly can also be set by hand in the panel.

local _, ns = ...
local splits = ns.NewModule("splits")

splits.defaults = { enabled = true, guildPost = "ASK", best = {}, history = {} }

local MAP = 209
local UKORZ, NEKRUM, SEZZIZ = 600, 598, 599 -- encounter IDs
local BLY_NPC = 7604
local BLY_LOOT = { [274646] = true, [274647] = true, [274648] = true, [8548] = true }
local KEY_ITEM, UNLOCKING = 8444, 10738
local SPAWN_NPCS = { [7796] = true, [7275] = true }

-- pyramid: not part of skip runs. manual: can be missed, so it can be set by hand.
-- optional: a run without it still counts.
local STEPS = {
    { id = "antusul", name = "Antu'sul", short = "Antu'sul", encounters = { 595 } },
    { id = "theka", name = "Theka the Martyr", short = "Theka", encounters = { 596 } },
    { id = "zumrah", name = "Witch Doctor Zum'rah", short = "Zum'rah", encounters = { 597 } },
    { id = "cage", name = "Bly's cage opened", short = "Cage", pyramid = true, manual = true, optional = true },
    { id = "ukorz", name = "Ruuzlu + Chief Ukorz", short = "Ukorz", encounters = { UKORZ } },
    { id = "velratha", name = "Hydromancer Velratha", short = "Velratha", encounters = { 593 } },
    { id = "gahzrilla", name = "Gahz'rilla", short = "Gahz'rilla", encounters = { 594 } },
    { id = "spawn", name = "Sezz'ziz + Nekrum spawn", short = "Bosses spawn", pyramid = true, manual = true, optional = true },
    { id = "pyramid", name = "Sezz'ziz + Nekrum", short = "Sezz'ziz + Nekrum", pyramid = true, encounters = { NEKRUM, SEZZIZ } },
    { id = "bly", name = "Sergeant Bly", short = "Bly", pyramid = true, manual = true },
}
splits.STEPS = STEPS
-- In a no skip run you stay at the stairs until the event is over, and do the other bosses after it.
local NO_SKIP_ORDER = { "antusul", "theka", "zumrah", "cage", "spawn", "pyramid", "bly", "ukorz", "velratha", "gahzrilla" }
local NEXT_ROUTE = { skip = "pyramid", pyramid = "no skip", ["no skip"] = "skip" }
local stepByID = {}
for _, step in ipairs(STEPS) do stepByID[step.id] = step end
local stepByEncounter = {}
for _, step in ipairs(STEPS) do
    for _, id in ipairs(step.encounters or {}) do stepByEncounter[id] = step end
end

local db
local inside = false
local enteredAt, ghostLeft
local lastKill, blyFight -- blyFight: kills since talking to Bly, or nil
local bossKill -- when another boss died: that kill has nothing to do with the stairs
local NpcID, Note, MarkSpawn

local function Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

-- Notes what was detected and how, so a missed split can be looked up in the saved variables afterwards.
local function Log(text)
    db.log = db.log or {}
    table.insert(db.log, date("%m-%d %H:%M:%S ") .. text)
    while #db.log > 300 do table.remove(db.log, 1) end
end

---------------------------------------------------------------------------------------------------- runs
-- A run is { start, route, at = { [step id] = server time }, dead = { [encounter] = time }, guess = { [step id] = true } }.
-- route is nil until Ukorz (skip) or the Executioner (pyramid) died. It becomes "no skip" when the bosses of the stair
-- event are there before Ukorz died.
-- db.run is the current one. db.held is the one before it, as long as
-- we could still be in its instance.

local function NewRun(start)
    lastKill, blyFight, bossKill = nil, nil, nil
    splits.ForgetPlates()
    return { start = start, at = {}, dead = {}, guess = {} }
end

function splits.GetRun() return db.run end
function splits.IsInside() return inside end

-- The best run to compare with. Before the route is known: the fastest of both for every step, without a total.
function splits.GetBest(run)
    if run.route then return db.best[run.route] end
    local fastest = { at = {} }
    for _, best in pairs(db.best) do
        for id, t in pairs(best.at) do fastest.at[id] = math.min(t, fastest.at[id] or t) end
    end
    return fastest
end

function splits.GetSteps(run)
    local out = {}
    if run.route == "no skip" then
        for i, id in ipairs(NO_SKIP_ORDER) do out[i] = stepByID[id] end
        return out
    end
    for _, step in ipairs(STEPS) do
        if run.route == "pyramid" or not step.pyramid then out[#out + 1] = step end
    end
    return out
end

-- When the run was finished, or nil while steps are missing.
function splits.FinishedAt(run)
    local last = 0
    for _, step in ipairs(splits.GetSteps(run)) do
        local t = run.at[step.id]
        if not t and not step.optional then return nil end
        last = math.max(last, t or 0)
    end
    return last
end

-- Puts a run in the history, and stores it if it is the best one. Only done once the next run has started, because a skip run
-- turns into a pyramid run when the cage is opened after Gahz'rilla.
local function Conclude(run)
    if not run then return end
    splits.Archive(run)
    local finished = splits.FinishedAt(run)
    if not finished or not run.route then return end
    local best = db.best[run.route]
    local total = finished - run.start
    if best and best.total <= total then return end
    local new = { total = total, at = {} }
    for id, t in pairs(run.at) do new.at[id] = t - run.start end
    db.best[run.route] = new
end

local function UpdateRoute(run)
    local ukorz, event = run.at.ukorz, run.at.spawn or run.at.pyramid
    if event then
        run.route = (not ukorz or ukorz > event) and "no skip" or "pyramid"
    elseif ukorz or run.route ~= "no skip" then -- it may have been chosen by hand before the event
        run.route = "pyramid"
    end
end

local DecideHeld

local function Refresh() if splits.UpdateView then splits.UpdateView() end end

-- guess: a later, better signal may replace this time.
local function Mark(id, how, time, guess)
    if id == "cage" and db.held and db.held.dead[597] and not db.held.at.cage and not next(db.run.dead) then
        DecideHeld(true) -- stepped out after Zum'rah, and now opening the cage
    end
    local run = db.run
    if not run or (run.at[id] and not run.guess[id]) then return end
    if run.at[id] and guess then return end
    local wasFinished = splits.FinishedAt(run)
    run.at[id] = time or GetServerTime()
    run.guess[id] = guess or nil
    if stepByID[id].pyramid or (id == "ukorz" and run.route == "no skip") then
        UpdateRoute(run)
    elseif id == "ukorz" and not run.route then
        run.route = "skip"
    end
    Log(id .. ": " .. how)
    if run.at.cage then Note(id .. ": " .. how) end
    local finished = splits.FinishedAt(run)
    if finished and not wasFinished then
        local total, best = finished - run.start, splits.GetBest(run)
        local text = run.route .. " Zul'Farrak run done in " .. splits.FormatTime(total)
        if not best then text = text .. "."
        elseif total < best.total then text = text .. ", a new best by " .. splits.FormatTime(best.total - total) .. "!"
        else text = text .. ", " .. splits.FormatTime(total - best.total) .. " behind your best." end
        ns.Print(text)
        splits.OnFinished(run)
    end
    Refresh()
end

function splits.SetByHand(id)
    if id == "spawn" and db.run then db.run.lateSpawn = nil end
    Mark(id, "by hand")
end

function splits.ClearStep(id)
    local run = db.run
    if not run then return end
    run.at[id], run.guess[id] = nil, nil
    if id == "spawn" and run.route == "no skip" then
        run.route = "pyramid"
        UpdateRoute(run)
    end
    Log(id .. ": cleared by hand")
    Refresh()
end

function splits.ToggleRoute()
    if not db.run then return end
    db.run.route = NEXT_ROUTE[db.run.route] or "pyramid"
    Refresh()
end

function splits.FormatTime(s)
    if s >= 3600 then return string.format("%d:%02d:%02d", math.floor(s / 3600), math.floor(s / 60) % 60, s % 60) end
    return string.format("%d:%02d", math.floor(s / 60), s % 60)
end

---------------------------------------------------------------------------------------- which instance is this
-- The game doesn't tell: the instance IDs in GUIDs are scrambled on Forever, differently for every cast. So entering
-- starts a new run and the run before is held, until the first thing that happens tells which one it is: a boss that
-- was already dead means a new instance, one that wasn't means you had only stepped out, and the held run continues.

local EMPTY_RESET = 1800 -- the game resets an instance that has been empty this long

local function OnEnter(continue)
    local run = db.run
    local expired = run and enteredAt - (db.leftAt or enteredAt) > EMPTY_RESET
    if continue and not expired then return end -- reload, login or corpse run
    if continue and not run then return end -- the addon was installed in the middle of a run
    if run and (next(run.dead) or not db.held) then
        Conclude(db.held)
        db.held = run
    end -- else no boss died since the last time we entered: keep the older run
    if db.held and (expired or db.wasReset) then
        Conclude(db.held)
        db.held = nil
    elseif db.held and splits.FinishedAt(db.held) then
        Conclude(db.held) -- most likely over, so its time already counts as the one to beat
    end
    db.wasReset = nil
    db.run = NewRun(enteredAt)
end

-- Something happened that is only possible once per instance: same tells whether the held run could be its instance.
function DecideHeld(same)
    local run, held = db.run, db.held
    if not held then return end
    if same then
        for id, t in pairs(run.at) do held.at[id] = held.at[id] or t end
        if run.at.cage or run.at.spawn or run.at.pyramid then
            UpdateRoute(held)
        else
            held.route = held.route or run.route
        end
        splits.MergeDrops(held, run)
        db.run = held
        Log("same instance, run continues")
    else
        Conclude(held)
    end
    db.held = nil
end

-- "Zul'Farrak has been reset." Only shown to who did the reset.
local function OnSystemMessage(text)
    text = Plain(text)
    if inside or not db.zoneName or type(text) ~= "string" then return end
    if text == (INSTANCE_RESET_SUCCESS or "%s has been reset."):format(db.zoneName) then db.wasReset = true end
end

------------------------------------------------------------------------------------------------- signals

function NpcID(unit)
    local guid = Plain(UnitGUID(unit))
    return type(guid) == "string" and tonumber((select(6, strsplit("-", guid)))) or nil
end

local function OnEncounter(id, killed)
    id = Plain(id)
    local step = stepByEncounter[id]
    if not step then return end
    if killed and db.held then DecideHeld(next(db.held.dead) ~= nil and not db.held.dead[id]) end
    local run = db.run
    if step.id == "pyramid" then MarkSpawn("encounter " .. id, not killed) end
    if not killed or run.dead[id] then return end
    run.dead[id] = GetServerTime()
    if step.id ~= "pyramid" then bossKill = GetServerTime() end
    for _, other in ipairs(step.encounters) do
        if not run.dead[other] then return end
    end
    Mark(step.id, "encounter " .. id)
end

local function OnCast(unit, _, spellID)
    spellID = Plain(spellID)
    if not spellID or not db.run or (db.run.at.cage and not db.run.guess.cage) then return end
    if spellID == UNLOCKING then
        Mark("cage", "Unlocking cast by " .. unit)
    elseif unit == "player" and C_Item.GetItemCount(KEY_ITEM) > 0 then
        -- In case the cage uses another spell on Forever.
        local name = Plain(C_Spell.GetSpellName(spellID))
        Log("cast with key in bags: " .. spellID .. " " .. tostring(name))
        if name == "Opening" or name == "Unlocking" then Mark("cage", name .. " cast " .. spellID) end
    end
end

local function OnKill()
    lastKill = GetServerTime()
    if blyFight then blyFight = blyFight + 1 end
    if db.run.at.cage and not db.run.at.pyramid then Note("kill") end
end

local function OnCombatEnd()
    if not blyFight or blyFight == 0 or UnitIsDeadOrGhost("player") then return end
    Mark("bly", "end of his fight, " .. blyFight .. " kills", lastKill)
    blyFight = nil
end

local function IsBlyGossip()
    local npc = NpcID("npc")
    if npc then return npc == BLY_NPC end
    for _, option in ipairs(C_GossipInfo.GetOptions() or {}) do
        local text = Plain(option.name)
        if type(text) == "string" and text:find("battlefield", 1, true) then return true end
    end
    return false
end

-- The corpse of Bly was opened.
function splits.OnBlyLooted()
    if db.run.at.pyramid then Mark("bly", "looted", lastKill) end
end

local function OnGossip()
    local run = db.run
    if not run.at.pyramid then return end
    local bly = IsBlyGossip()
    Log("gossip after the pyramid, Bly: " .. tostring(bly))
    if bly and not run.at.bly then blyFight = 0 end
end

local function OnLoot(text)
    text = Plain(text)
    local item = type(text) == "string" and tonumber(text:match("item:(%d+)"))
    if item == KEY_ITEM then
        Mark("cage", "key looted", nil, true)
    elseif item and BLY_LOOT[item] and db.run.at.pyramid then
        Mark("bly", "loot " .. item, lastKill)
    end
end

-- Characters that still get experience have the name in the message.
local function OnExperience(text)
    text = Plain(text)
    if type(text) == "string" and text:find("Sergeant Bly", 1, true) then Mark("bly", "experience") end
end

local function IsSpawnedBoss(unit, allDead)
    if not Plain(UnitExists(unit)) then return false end
    local npc = NpcID(unit)
    if npc then return SPAWN_NPCS[npc] or false end
    if not allDead or Plain(UnitIsBossMob(unit)) ~= true or Plain(UnitCanAttack("player", unit)) ~= true then return false end
    local class = Plain(UnitClassification(unit))
    return class ~= "rare" and class ~= "rareelite" -- Dustwraith walks around up there
end

---------------------------------------------------------------------------------------------- the stair event
-- The bosses spawn when the last Sandfury Cretin (elite) dies, no matter who killed it. "None left" can't be used by itself,
-- because that also happens between waves, so the time is looked up once the bosses are noticed.
-- Everything in view is also kept in db.waves, to find out how the waves are timed.

local LOOK_BACK = 30 -- seconds before noticing the bosses in which the last Cretin can have died
local MAX_WAVE_RUNS, MAX_WAVE_LINES = 10, 3000

local plates = {} -- [unit] = { kind, elite, hostile, dead }
local eliteDeath, lastView

local function Read(f, unit)
    if not f then return "-" end
    local ok, v = pcall(f, unit)
    if not ok then return "error" end
    if issecretvalue and issecretvalue(v) then return "hidden" end
    return tostring(v)
end

local function IsEvent(run) return run.at.cage and not run.at.pyramid end

local function GetWaves(run)
    db.waves = db.waves or {}
    local waves = db.waves[#db.waves]
    if not waves or waves.start ~= run.start then
        waves = { start = run.start, kinds = {}, log = {} }
        table.insert(db.waves, waves)
        while #db.waves > MAX_WAVE_RUNS do table.remove(db.waves, 1) end
    end
    return waves
end

-- Lines start with the seconds since the start of the run.
function Note(text)
    local log = GetWaves(db.run).log
    if #log < MAX_WAVE_LINES then log[#log + 1] = (GetServerTime() - db.run.start) .. " " .. text end
end

local function GetKind(unit)
    local text = "npc " .. tostring(NpcID(unit)) .. ", level " .. Read(UnitLevel, unit) .. ", class " .. Read(UnitClassification, unit)
        .. ", boss " .. Read(UnitIsBossMob, unit) .. ", lieutenant " .. Read(UnitIsLieutenant, unit) .. ", hostile "
        .. Read(function(u) return UnitCanAttack("player", u) end, unit) .. ", power " .. Read(UnitPowerType, unit)
        .. ", max " .. Read(UnitHealthMax, unit) .. "/" .. Read(UnitPowerMax, unit) .. ", sex " .. Read(UnitSex, unit)
    local kinds = GetWaves(db.run).kinds
    for i, kind in ipairs(kinds) do if kind == text then return i end end
    kinds[#kinds + 1] = text
    return #kinds
end

local function AddPlate(unit)
    if not db.run or not IsEvent(db.run) or not Plain(UnitExists(unit)) then return end
    plates[unit] = {
        kind = GetKind(unit),
        elite = Read(UnitClassification, unit) == "elite" and Plain(UnitCanAttack("player", unit)) == true,
    }
end

local function CheckDead(unit, plate, gone)
    if plate.dead then return end
    local dead = Read(UnitIsDead, unit)
    -- When that is hidden: gone from view right after a kill.
    if dead == "true" or (dead ~= "false" and gone and lastKill and GetServerTime() - lastKill <= 1) then
        plate.dead = true
        if plate.elite then
            eliteDeath = GetServerTime()
            Note("elite died" .. (dead == "true" and "" or ", probably"))
        end
    end
end

local function RemovePlate(unit)
    local plate = plates[unit]
    if not plate then return end
    CheckDead(unit, plate, true)
    plates[unit] = nil
end

local function WatchPlates()
    local count, order = {}, {}
    for i = 1, 40 do
        local unit = "nameplate" .. i
        if not Plain(UnitExists(unit)) then
            RemovePlate(unit)
        else
            if not plates[unit] then AddPlate(unit) end
            local plate = plates[unit]
            CheckDead(unit, plate)
            if not plate.dead then
                if not count[plate.kind] then order[#order + 1] = plate.kind end
                count[plate.kind] = (count[plate.kind] or 0) + 1
            end
        end
    end
    table.sort(order)
    for i, kind in ipairs(order) do order[i] = kind .. "x" .. count[kind] end
    local view = "view " .. table.concat(order, " ") .. " | " .. tostring(Plain(GetSubZoneText()) or "hidden")
    if view ~= lastView then
        lastView = view
        Note(view)
    end
end

-- The bosses are there. The split goes to the kill that spawned them.
function MarkSpawn(how, lookBack)
    local run, now = db.run, GetServerTime()
    if run.at.spawn then return end
    local earliest = math.max(run.at.cage or run.start, now - LOOK_BACK, (bossKill or 0) + 1)
    local time
    if lookBack and eliteDeath and eliteDeath >= earliest then
        time, how = eliteDeath, how .. ", back to the last elite"
    elseif lookBack and lastKill and lastKill >= earliest then
        time, how = lastKill, how .. ", back to the last kill"
    end
    run.lateSpawn = not time or nil
    Mark("spawn", how, time)
end

local function OnSpeech(text)
    if IsEvent(db.run) then Note("said: " .. tostring(Plain(text) or "hidden")) end
end

function splits.ForgetPlates()
    wipe(plates)
    eliteDeath, lastView = nil, nil
end

-- Called a few times a second while inside. The spawned bosses are looked for among everything in view.
function splits.LookForSpawn()
    local run = db.run
    if not inside or not run or not IsEvent(run) then return end
    WatchPlates()
    if run.at.spawn then return end
    local allDead = true
    for _, step in ipairs(STEPS) do
        if step.encounters and not step.pyramid and not run.at[step.id] then allDead = false end
    end
    for i = 1, 40 do
        if IsSpawnedBoss("nameplate" .. i, allDead) then return MarkSpawn("nameplate", true) end
    end
    for _, unit in ipairs({ "target", "party1target", "party2target", "party3target", "party4target" }) do
        if IsSpawnedBoss(unit, allDead) then return MarkSpawn(unit, true) end
    end
end

local handlers = {
    ENCOUNTER_START = function(id) OnEncounter(id, false) end,
    ENCOUNTER_END = function(id, _, _, _, success) OnEncounter(id, Plain(success) == 1 or Plain(success) == true) end,
    BOSS_KILL = function(id) OnEncounter(id, true) end,
    PARTY_KILL = OnKill,
    PLAYER_REGEN_ENABLED = OnCombatEnd,
    GOSSIP_SHOW = OnGossip,
    CHAT_MSG_LOOT = OnLoot,
    START_LOOT_ROLL = function(rollID) OnLoot(GetLootRollItemLink(rollID)) end,
    CHAT_MSG_COMBAT_XP_GAIN = OnExperience,
    UNIT_SPELLCAST_SUCCEEDED = OnCast,
    NAME_PLATE_UNIT_ADDED = AddPlate,
    NAME_PLATE_UNIT_REMOVED = RemovePlate,
    CHAT_MSG_MONSTER_YELL = OnSpeech,
    CHAT_MSG_MONSTER_SAY = OnSpeech,
}

function splits.OnLogin()
    db = splits.db
    for _, run in pairs({ db.run or {}, db.held or {} }) do run.uids = nil end -- from before 0.7.1
    if not db.routes then -- before 0.8.0 there were short and long runs
        db.routes = true
        db.best.skip, db.best.pyramid, db.best.short, db.best.long = db.best.short, db.best.long, nil, nil
        for _, run in pairs({ db.run or {}, db.held or {} }) do
            run.route = run.long and "pyramid" or run.at and run.at.ukorz and "skip" or nil
            run.long = nil
        end
        for _, entry in ipairs(db.history) do
            entry.route = entry.long and "pyramid" or entry.total and "skip" or nil
            entry.long = nil
        end
    end
    if db.guildPost == "ALWAYS" then db.guildPost = "ASK" end -- before 0.11.2; the game only allows it from a click
    for i = #(db.log or {}), 1, -1 do
        if db.log[i]:find("instance Cast", 1, true) then table.remove(db.log, i) end
    end
    if not _G.NIT then return end -- part of the Nova panel
    local events = CreateFrame("Frame")
    events:RegisterEvent("PLAYER_ENTERING_WORLD")
    events:RegisterEvent("PLAYER_LEAVING_WORLD")
    events:RegisterEvent("CHAT_MSG_SYSTEM")
    for event in pairs(handlers) do pcall(events.RegisterEvent, events, event) end -- not every client knows every event
    events:SetScript("OnEvent", function(_, event, ...)
        if event == "PLAYER_LEAVING_WORLD" then
            ghostLeft = Plain(UnitIsGhost("player")) == true
            if inside then db.leftAt = GetServerTime() end
        elseif event == "PLAYER_ENTERING_WORLD" then
            local isLogin, isReload = ...
            local zoneName, _, _, _, _, _, _, map = GetInstanceInfo()
            inside = map == MAP
            if inside then
                db.zoneName = Plain(zoneName)
                enteredAt = GetServerTime()
                OnEnter(isLogin or isReload or (ghostLeft and db.run ~= nil))
            end
            Refresh()
        elseif event == "CHAT_MSG_SYSTEM" then
            OnSystemMessage(...)
        elseif inside and db.run then
            handlers[event](...)
        end
    end)
    splits.StartDrops()
    splits.CreateView()
end

splits.help = { "/guys splits: show/hide the Zul'Farrak splits  |  route: switch between skip, pyramid and no skip  |  drops: past runs and their loot  |  reset: forget your best times" }

function splits.SetEnabled(on)
    splits.db.enabled = on
    Refresh()
end

function splits.OnSlash(cmd)
    if not _G.NIT and (cmd == "" or cmd == "route") then
        ns.Print("the Zul'Farrak splits need the Nova Instance Tracker addon.")
    elseif cmd == "" then
        splits.SetEnabled(not splits.db.enabled)
        ns.Print("Zul'Farrak splits " .. (splits.db.enabled and "on." or "off."))
    elseif cmd == "route" then
        splits.ToggleRoute()
    elseif cmd == "drops" then
        splits.ToggleDrops()
    elseif cmd == "reset" then
        splits.db.best = {}
        ns.Print("best Zul'Farrak times forgotten.")
        Refresh()
    else
        ns.Print(splits.help[1])
    end
end
