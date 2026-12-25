-- What dropped in each Zul'Farrak run, and the history of runs. No frames to look at in here.
--
-- Everything in a loot window counts, also what is left behind: bosses' loot is mailed after the run.
--   run.loot    { [corpse] = { [item] = { link, n, taken } } }, so opening a corpse twice counts once
--   run.rolls, run.chat    { [item] = { link, n } }, from group rolls and "receives loot" messages. These only
--                          matter for what was never seen in a window, such as corpses someone else looted.
--   run.coins   copper
-- Finished and abandoned runs are kept in db.history as { start, total, route, at, coins, drops }.

local _, ns = ...
local splits = ns.modules.splits

local MAX_HISTORY = 200

-- In the order they are listed.
local SOURCES = {
    { key = "8127", name = "Antu'sul" }, { key = "7272", name = "Theka the Martyr" },
    { key = "7271", name = "Witch Doctor Zum'rah" }, { key = "7797", name = "Ruuzlu" },
    { key = "7267", name = "Chief Ukorz Sandscalp" }, { key = "7795", name = "Hydromancer Velratha" },
    { key = "7273", name = "Gahz'rilla" }, { key = "7275", name = "Shadowpriest Sezz'ziz" },
    { key = "7796", name = "Nekrum Gutchewer" }, { key = "7604", name = "Sergeant Bly" },
    { key = "10082", name = "Zerillis" }, { key = "10080", name = "Sandarr Dunereaver" },
    { key = "10081", name = "Dustwraith" }, { key = "chests", name = "Chests" },
    { key = "mobs", name = "Other mobs" }, { key = "group", name = "Looted by your group" },
}
local sourceIndex = {}
for i, source in ipairs(SOURCES) do sourceIndex[source.key] = i end
splits.DROP_SOURCES = SOURCES

local function Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

-- Same item with another random suffix ("of the Bear") counts as another item.
local function ItemKey(link)
    link = Plain(link)
    if type(link) ~= "string" then return nil end
    local id, rest = link:match("item:(%d+)([^|]*)")
    if not id then return nil end
    local suffix = select(7, strsplit(":", rest)) -- rest starts with ":", so the first field is empty
    if suffix and suffix ~= "" and suffix ~= "0" then return id .. ":" .. suffix end
    return id
end

------------------------------------------------------------------------------------------------ recording

local slots, windowClosed = {}, true -- slot -> records, for the open loot window

local function ReadWindow()
    local run = splits.GetRun()
    if windowClosed then slots, windowClosed = {}, false end
    local seen, unknown = {}, {}
    local count = Plain(GetNumLootItems()) or 0
    for slot = 1, count do
        local link = Plain(GetLootSlotLink(slot))
        local key = ItemKey(link)
        if key then
            local quantity = Plain((select(3, GetLootSlotInfo(slot)))) or 1
            local sources = { GetLootSourceInfo(slot) } -- corpse, quantity, corpse, quantity ...
            local records = {}
            for i = 1, math.max(#sources, 1), 2 do
                local corpse = Plain(sources[i])
                local n = #sources > 2 and Plain(sources[i + 1]) or quantity
                local npc = type(corpse) == "string" and select(6, strsplit("-", corpse))
                if npc == "7604" then splits.OnBlyLooted() end
                if npc and sourceIndex[npc] then
                    corpse = "Creature-0-0-0-0-" .. npc -- there's only one of each boss
                elseif type(corpse) ~= "string" then
                    corpse = "unknown"
                    unknown[#unknown + 1] = key
                end
                seen[corpse] = seen[corpse] or {}
                local record = seen[corpse][key]
                if record then
                    record.n = record.n + n
                else
                    record = { link = link, n = n }
                    seen[corpse][key] = record
                end
                records[#records + 1] = { corpse = corpse, key = key }
            end
            slots[slot] = records
        end
    end
    -- Without a corpse ID, the same contents are taken to be the same corpse.
    if seen.unknown then
        local id = "unknown-" .. table.concat(unknown, ",")
        seen[id], seen.unknown = seen.unknown, nil
        for _, records in pairs(slots) do
            for _, r in ipairs(records) do if r.corpse == "unknown" then r.corpse = id end end
        end
    end
    run.loot = run.loot or {}
    for corpse, items in pairs(seen) do
        run.loot[corpse] = run.loot[corpse] or {}
        for key, record in pairs(items) do
            local known = run.loot[corpse][key]
            if known then known.n = math.max(known.n, record.n) else run.loot[corpse][key] = record end
        end
    end
end

local function OnSlotCleared(slot)
    local run = splits.GetRun()
    for _, r in ipairs(slots[slot] or {}) do
        local record = run.loot and run.loot[r.corpse] and run.loot[r.corpse][r.key]
        if record then record.taken = true end
    end
    slots[slot] = nil
end

local function AddTo(run, list, link, n)
    local key = ItemKey(link)
    if not key then return end
    run[list] = run[list] or {}
    local record = run[list][key]
    if record then record.n = record.n + n else run[list][key] = { link = link, n = n } end
end

-- "You receive loot: %s." -> "You receive loot: ", "%s receives loot: %s." -> " receives loot: "
local lootTexts = {}
for _, format in ipairs({ LOOT_ITEM_SELF or "You receive loot: %s.", (LOOT_ITEM or "%s receives loot: %s."):gsub("^%%s", "") }) do
    if type(format) == "string" then lootTexts[#lootTexts + 1] = format:match("^(.-)%%") end
end

local function OnLootMessage(text)
    text = Plain(text)
    if type(text) ~= "string" then return end
    for _, loot in ipairs(lootTexts) do
        if text:find(loot, 1, true) then
            local link = text:match("|c[^|]*|Hitem:.-|h.-|h|r") or text:match("|Hitem:.-|h.-|h")
            if link then AddTo(splits.GetRun(), "chat", link, tonumber(text:match("|h|?r?x(%d+)")) or 1) end
            return
        end
    end
end

local lastMoney, atMerchant
local function OnMoney()
    local now, before = Plain(GetMoney()), lastMoney
    lastMoney = now or lastMoney
    local run = splits.GetRun()
    if now and before and now > before and not atMerchant and splits.IsInside() and run then
        run.coins = (run.coins or 0) + now - before
    end
end

local handlers = {
    LOOT_READY = function() ReadWindow() splits.OnLootWindow(false) end,
    LOOT_OPENED = function() ReadWindow() splits.OnLootWindow(true) end,
    LOOT_SLOT_CLEARED = function(slot) OnSlotCleared(slot) splits.OnLootSlotCleared(slot) end,
    CHAT_MSG_LOOT = OnLootMessage,
    START_LOOT_ROLL = function(rollID)
        AddTo(splits.GetRun(), "rolls", GetLootRollItemLink(rollID), Plain((select(3, GetLootRollItemInfo(rollID)))) or 1)
    end,
}

function splits.StartDrops()
    lastMoney = Plain(GetMoney())
    local events = CreateFrame("Frame")
    for event in pairs(handlers) do pcall(events.RegisterEvent, events, event) end
    for _, event in ipairs({ "LOOT_CLOSED", "PLAYER_MONEY", "MERCHANT_SHOW", "MERCHANT_CLOSED" }) do events:RegisterEvent(event) end
    events:SetScript("OnEvent", function(_, event, ...)
        if event == "PLAYER_MONEY" then OnMoney()
        elseif event == "MERCHANT_SHOW" then atMerchant = true
        elseif event == "MERCHANT_CLOSED" then atMerchant = false
        elseif event == "LOOT_CLOSED" then
            windowClosed = true
            splits.OnLootClosed()
        elseif splits.IsInside() and splits.GetRun() then handlers[event](...)
        end
    end)
end

-- When two parts turn out to be the same run.
function splits.MergeDrops(into, from)
    for corpse, items in pairs(from.loot or {}) do
        into.loot = into.loot or {}
        into.loot[corpse] = into.loot[corpse] or {}
        for key, record in pairs(items) do
            local known = into.loot[corpse][key]
            if known then
                known.n = math.max(known.n, record.n)
                known.taken = known.taken or record.taken
            else
                into.loot[corpse][key] = record
            end
        end
    end
    for _, list in ipairs({ "rolls", "chat" }) do
        for _, record in pairs(from[list] or {}) do AddTo(into, list, record.link, record.n) end
    end
    for npc in pairs(from.looted or {}) do
        into.looted = into.looted or {}
        into.looted[npc] = true
    end
    if from.coins then into.coins = (into.coins or 0) + from.coins end
end

------------------------------------------------------------------------------------------------ history

local function SourceOf(corpse)
    local kind, _, _, _, _, npc = strsplit("-", corpse)
    if kind == "GameObject" then return "chests" end
    return npc and sourceIndex[npc] and npc or "mobs"
end

-- The run as it is kept: drops is a list of { source, link, n, taken }, where taken is how many you took.
function splits.Summarize(run)
    local drops, byKey, inWindows = {}, {}, {}
    for corpse, items in pairs(run.loot or {}) do
        local source = SourceOf(corpse)
        for key, record in pairs(items) do
            local id = source .. "/" .. key
            local drop = byKey[id]
            if not drop then
                drop = { source = source, link = record.link, n = 0, taken = 0 }
                byKey[id] = drop
                drops[#drops + 1] = drop
            end
            drop.n = drop.n + record.n
            if record.taken then drop.taken = drop.taken + record.n end
            inWindows[key] = (inWindows[key] or 0) + record.n
        end
    end
    -- What rolls and chat know about that no window showed.
    local elsewhere = {}
    for _, list in ipairs({ "rolls", "chat" }) do
        for key, record in pairs(run[list] or {}) do
            if not elsewhere[key] or elsewhere[key].n < record.n then elsewhere[key] = record end
        end
    end
    for key, record in pairs(elsewhere) do
        local n = record.n - (inWindows[key] or 0)
        if n > 0 then drops[#drops + 1] = { source = "group", link = record.link, n = n, taken = n } end
    end
    local finished = splits.FinishedAt(run)
    local at = {}
    for id, t in pairs(run.at) do at[id] = t - run.start end
    return { start = run.start, total = finished and finished - run.start, route = run.route, at = at, coins = run.coins or 0, drops = drops }
end

-- Keeps a run in the history. The same run may come by again with more in it, and then replaces itself.
function splits.Archive(run)
    if not (next(run.at) or next(run.loot or {}) or run.coins) then return end
    local history = splits.db.history
    local entry = splits.Summarize(run)
    for i, old in ipairs(history) do
        if old.start == run.start then
            history[i] = entry
            return
        end
    end
    history[#history + 1] = entry
    while #history > MAX_HISTORY do table.remove(history, 1) end
end

-- All runs, newest first, with the current one on top.
function splits.GetHistory()
    local byStart, out = {}, {}
    for _, entry in ipairs(splits.db.history) do byStart[entry.start] = entry end
    for _, run in ipairs({ splits.db.held or {}, splits.db.run or {} }) do
        if run.start and (next(run.at) or next(run.loot or {}) or run.coins) then
            byStart[run.start] = splits.Summarize(run)
            byStart[run.start].current = run == splits.db.run and splits.IsInside() or nil
        end
    end
    for _, entry in pairs(byStart) do out[#out + 1] = entry end
    table.sort(out, function(a, b) return a.start > b.start end)
    return out
end

-------------------------------------------------------------------------------------------------- prices

-- Value of one of this item in copper: the auction price, or the vendor's if that is higher or all there is.
-- Second result: false while the game hasn't loaded the item yet.
local prices = {} -- link -> { price, when }; the panel asks several times a second
function splits.GetPrice(link)
    local cached = prices[link]
    if cached and GetTime() - cached[2] < 60 then return cached[1], true end
    local auction
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if api and api.GetAuctionPriceByItemLink then
        local ok, price = pcall(api.GetAuctionPriceByItemLink, "Guys QoL", link)
        auction = ok and price or nil
    end
    local vendor = select(11, C_Item.GetItemInfo(link))
    local price = math.max(auction or 0, vendor or 0)
    if vendor then prices[link] = { price, GetTime() } end
    return price, vendor ~= nil
end

function splits.GetValue(entry)
    local value, loaded = entry.coins, true
    for _, drop in ipairs(entry.drops) do
        local price, known = splits.GetPrice(drop.link)
        value = value + price * drop.n
        loaded = loaded and known
    end
    return value, loaded
end

-- The recorded run that started during this visit to the instance, if any.
function splits.GetRunDuring(enter, leave)
    for _, entry in ipairs(splits.GetHistory()) do
        if entry.start >= enter - 5 and entry.start <= leave then return entry end
    end
end

function splits.FormatMoney(copper)
    copper = math.floor(copper + 0.5)
    local gold, silver = math.floor(copper / 10000), math.floor(copper / 100) % 100
    if gold > 0 then return string.format("%d|cffffd700g|r %02d|cffc7c7cfs|r", gold, silver) end
    if silver > 0 then return string.format("%d|cffc7c7cfs|r", silver) end
    return string.format("%d|cffeda55fc|r", copper)
end
