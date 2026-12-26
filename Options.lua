-- The options (Options > AddOns > Guys QoL, or /guys): an overview with an on/off switch per tool, and a page for each tool.

local _, ns = ...
local nova, splits, bags, loot = ns.modules.nova, ns.modules.splits, ns.modules.bags, ns.modules.loot

local main, mainLayout

-- The helpers take the page (category) that a setting belongs to.
local function Proxy(page, key, varType, label, default, get, set)
    return Settings.RegisterProxySetting(page, "GUYSQOL_" .. key, varType, label, default, get, set)
end

local function BagProxy(page, key, varType, label)
    return Proxy(page, "BAGS_" .. key:upper(), varType, label, bags.defaults[key],
        function() return bags.db[key] end,
        function(value) bags.db[key] = value; bags.Refresh() end)
end

local function BagCheckbox(page, key, label, tooltip)
    Settings.CreateCheckbox(page, BagProxy(page, key, Settings.VarType.Boolean, label), tooltip)
end

-- choices: { { value, label }, ... }
local function Dropdown(page, setting, choices, tooltip)
    Settings.CreateDropdown(page, setting, function()
        local container = Settings.CreateControlTextContainer()
        for _, choice in ipairs(choices) do container:Add(choice[1], choice[2]) end
        return container:GetData()
    end, tooltip)
end

local function Slider(page, setting, min, max, step, tooltip)
    local options = Settings.CreateSliderOptions(min, max, step)
    options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right)
    Settings.CreateSlider(page, setting, options, tooltip)
end

local function Header(layout, text) layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(text)) end

-- Fills the row from Options.xml.
GuysQoLUnavailableMixin = {}

function GuysQoLUnavailableMixin:Init(initializer)
    self.Name:SetText(initializer.data.name)
    self.Reason:SetText(initializer.data.reason)
end

-- Why the tools that build on Nova Instance Tracker can't work, or nil when they can.
local function NovaProblem()
    if _G.NIT then return nil end
    if C_AddOns.DoesAddOnExist("NovaInstanceTracker") then
        return "Needs the Nova Instance Tracker addon, which is turned off in your addon list."
    end
    return "Needs the Nova Instance Tracker addon, which isn't installed."
end

-- A page for a tool that can't work: a greyed out switch with the reason, there and on the overview.
local function AddUnavailablePage(name, reason)
    local _, layout = Settings.RegisterVerticalLayoutSubcategory(main, name)
    for _, place in ipairs({ mainLayout, layout }) do
        place:AddInitializer(Settings.CreateElementInitializer("GuysQoLUnavailableTemplate", { name = name, reason = reason }))
    end
end

-- Adds a tool's page. Its on/off switch is at the top, and on the overview as well.
local function NewPage(name, setting, tooltip)
    local page, layout = Settings.RegisterVerticalLayoutSubcategory(main, name)
    local switch = setting(page)
    Settings.CreateCheckbox(main, switch, tooltip)
    Settings.CreateCheckbox(page, switch, tooltip)
    return page, layout
end

local function AddNovaPage()
    local problem = NovaProblem()
    if problem then return AddUnavailablePage("Instance panel", problem) end
    NewPage("Instance panel", function(page)
        return Proxy(page, "NOVA_SHOWN", Settings.VarType.Boolean, "Instance panel", true, nova.IsShown, nova.SetShown)
    end, "Instance count and lockout timeline, shown while at least one instance counts towards the limit. Ctrl-click it to unlock and drag it, and again to lock it.")
end

StaticPopupDialogs.GUYSQOL_RESET_BEST = {
    text = "Forget your best Zul'Farrak times, for both skip and full runs?|n|nYour past runs and their loot are kept.",
    button1 = YES,
    button2 = NO,
    OnAccept = function() splits.ResetBest() end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
}

local function AddSplitsPage()
    local problem = NovaProblem()
    if problem then return AddUnavailablePage("Zul'Farrak splits", problem) end
    local page, layout = NewPage("Zul'Farrak splits", function(page)
        return Proxy(page, "SPLITS_ENABLED", Settings.VarType.Boolean, "Zul'Farrak splits", true,
            function() return splits.db.enabled end, splits.SetEnabled)
    end, "A speedrun timer under the panel while you're in Zul'Farrak, compared to your best run. A run starts as the same kind (skip or full) as your previous one. It becomes full once the Executioner is dead, and skip when you leave with everything dead but Nekrum, Sezz'ziz and Bly. The last bosses can be killed in any order. Click its title to switch by hand. The cage, the boss spawn, Sezz'ziz + Nekrum and Bly can be clicked if they were missed.")
    Settings.CreateCheckbox(page, Proxy(page, "SPLITS_AUTO_LOOT", Settings.VarType.Boolean, "Auto loot, only coins from bosses", splits.defaults.autoLoot,
        function() return splits.db.autoLoot end, splits.SetAutoLoot),
        "Only in Zul'Farrak: loots everything from normal mobs and chests, but only the coins from bosses, and closes their window. Works whether or not the game's own auto loot is on. Hold your auto loot key to take everything from a boss.")
    Dropdown(page, Proxy(page, "SPLITS_GUILD_POST", Settings.VarType.String, "New best times in guild chat", splits.defaults.guildPost,
        function() return splits.db.guildPost end, function(value) splits.db.guildPost = value end),
        { { "ASK", "Ask to post" }, { "NEVER", "Never" } },
        "Asks to post one line to guild chat when you beat your best Zul'Farrak time for that kind of run. The game doesn't let addons post without a click.")
    layout:AddInitializer(CreateSettingsButtonInitializer("Past runs", "Show", splits.ToggleDrops,
        "Your past runs with their time, coins and loot. Also opens by right-clicking the instance panel or the title of the splits.", true))
    layout:AddInitializer(CreateSettingsButtonInitializer("Best times", "Reset", function() StaticPopup_Show("GUYSQOL_RESET_BEST") end,
        "Forgets your best times for both skip and full runs, after asking. Your past runs and their loot are kept.", true))
end

local function AddBagsPage()
    local page, layout = NewPage("Missing buffs", function(page)
        return BagProxy(page, "enabled", Settings.VarType.Boolean, "Missing consumable buffs")
    end, "Green glow: using it gives you a buff you don't have. Orange glow: your buff is running out. Hidden in combat, when addons can't read buffs.")

    Slider(page, BagProxy(page, "soonMinutes", Settings.VarType.Number, "Running out (minutes)"), 0, 30, 1,
        "Orange glow when less than this is left. 0 turns it off.")
    BagCheckbox(page, "weapons", "Include weapon oils, stones and poisons",
        "Mark oils, stones and rogue poisons when a weapon has none. A weapon can have an oil or stone and a poison at once.")

    Header(layout, "In your bags")
    BagCheckbox(page, "showGlow", "Highlight consumables",
        "The green and orange glow on items in your bags. The icons and the list keep working without it.")
    BagCheckbox(page, "showBlocked", "Dim useless consumables",
        "Dim items that do nothing right now because of a class buff, such as Intellect elixirs with Arcane Intellect.")
    BagCheckbox(page, "showList", "Show list icon",
        "A potion icon left of the bag's search box, or left of the options button in Bagnon. Hover it for all the consumables you carry, and click one to use it.")

    Header(layout, "On your screen")
    BagCheckbox(page, "showIndicator", "Show missing buffs icon",
        "An icon on your screen with the number of buffs you're missing but carry a consumable for. Hidden in combat and when nothing is missing.")
    Settings.CreateCheckbox(page, Proxy(page, "BAGS_MOVE", Settings.VarType.Boolean, "Unlock missing buffs icon", false,
        bags.IsMovingIndicator, bags.SetMovingIndicator),
        "Shows the icon so you can drag it, also when nothing is missing. Ctrl-click the icon to lock it again.")
    Slider(page, Proxy(page, "BAGS_ICON_SIZE", Settings.VarType.Number, "Missing buffs icon size", bags.defaults.indicatorSize,
        function() return bags.db.indicatorSize end, bags.SetIndicatorSize), 16, 80, 2)

    Header(layout, "Quick use order for " .. UnitName("player") .. " (top first)")
    bags.AddQuickList(layout)
end

local function AddLootPage()
    local page, layout = NewPage("Loot rolls", function(page)
        return Proxy(page, "LOOT_ENABLED", Settings.VarType.Boolean, "Small loot roll window", true,
            function() return loot.db.enabled end, loot.SetEnabled)
    end, "Replaces the game's loot roll windows. Left-click a button to roll once, right-click it to always do that on this character. Ctrl-click an item's name to unlock the window and drag it, and again to lock it.")
    Slider(page, Proxy(page, "LOOT_SIZE", Settings.VarType.Number, "Size (%)", 100,
        function() return loot.db.size end, function(value) loot.db.size = value; loot.PlaceWindow() end), 60, 200, 5)
    layout:AddInitializer(CreateSettingsButtonInitializer("Simulate loot rolls", "Start / clear", loot.ToggleTest,
        "Shows 7 fake items to place and try the window. Nothing is rolled for real.", true))
    Header(layout, "Automatic rolls for " .. UnitName("player"))
    loot.AddRuleList(layout)
    loot.category = page
end

function ns.RegisterOptions()
    main, mainLayout = Settings.RegisterVerticalLayoutCategory("Guys QoL")
    Header(mainLayout, "Turn tools on or off")
    AddNovaPage()
    AddSplitsPage()
    AddBagsPage()
    AddLootPage()
    Settings.RegisterAddOnCategory(main)
end

-- Opens the overview, or the given page. Returns false when the options can't be opened, so the
-- caller can print the commands instead.
function ns.OpenOptions(page)
    if not main or InCombatLockdown() then return false end
    Settings.OpenToCategory((page or main):GetID())
    return true
end
