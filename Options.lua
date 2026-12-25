-- The options page (Options > AddOns > Guys QoL, or /gqol).

local _, ns = ...
local nova, splits, bags, loot = ns.modules.nova, ns.modules.splits, ns.modules.bags, ns.modules.loot

local category

function ns.RegisterOptions()
    local layout
    category, layout = Settings.RegisterVerticalLayoutCategory("Guys QoL")

    local function Proxy(key, varType, label, default, get, set)
        return Settings.RegisterProxySetting(category, "GUYSQOL_" .. key, varType, label, default, get, set)
    end
    local function BagProxy(key, varType, label)
        return Proxy("BAGS_" .. key:upper(), varType, label, bags.defaults[key],
            function() return bags.db[key] end,
            function(value) bags.db[key] = value; bags.Refresh() end)
    end
    local function BagCheckbox(key, label, tooltip)
        Settings.CreateCheckbox(category, BagProxy(key, Settings.VarType.Boolean, label), tooltip)
    end

    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("Nova instance panel"))
    Settings.CreateCheckbox(category, Proxy("NOVA_SHOWN", Settings.VarType.Boolean, "Show panel", true, nova.IsShown, nova.SetShown),
        "Instance count and lockout timeline, shown while at least one instance counts towards the limit. Ctrl-click it to unlock and drag it, and again to lock it. Needs the Nova Instance Tracker addon.")
    Settings.CreateCheckbox(category, Proxy("SPLITS_ENABLED", Settings.VarType.Boolean, "Zul'Farrak splits", true,
        function() return splits.db.enabled end, splits.SetEnabled),
        "A speedrun timer under the panel while you're in Zul'Farrak, compared to your best run. It becomes a skip run when Ukorz dies first, a pyramid run when the Executioner does, and a no skip run when you finish the stair event before Ukorz. Click its title to switch by hand. The cage, the boss spawn and Bly can be clicked if they were missed.")
    Settings.CreateCheckbox(category, Proxy("SPLITS_ANNOUNCE", Settings.VarType.Boolean, "Post new best times to guild chat", true,
        function() return splits.db.announce end, function(on) splits.db.announce = on end),
        "Posts one line to guild chat when you beat your best Zul'Farrak time for that kind of run.")
    layout:AddInitializer(CreateSettingsButtonInitializer("Zul'Farrak runs", "Show", splits.ToggleDrops,
        "Your past runs with their time, coins and loot. Also opens by right-clicking the instance panel or the title of the splits.", true))

    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("Bag indicators"))
    BagCheckbox("enabled", "Show missing consumable buffs",
        "Green glow: using it gives you a buff you don't have. Orange glow: your buff is running out. Hidden in combat, when addons can't read buffs.")
    Settings.CreateDropdown(category, BagProxy("role", Settings.VarType.String, "Role"), function()
        local container = Settings.CreateControlTextContainer()
        container:Add("AUTO", "Automatic")
        for _, role in ipairs(bags.ROLES) do container:Add(role, role:sub(1, 1) .. role:sub(2):lower()) end
        return container:GetData()
    end, "Only consumables useful for this role are marked. Automatic uses your group role, then your talents.")
    local slider = Settings.CreateSliderOptions(0, 30, 1)
    slider:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right)
    Settings.CreateSlider(category, BagProxy("soonMinutes", Settings.VarType.Number, "Running out (minutes)"), slider,
        "Orange glow when less than this is left. 0 turns it off.")
    BagCheckbox("showBlocked", "Dim useless consumables",
        "Dim items that do nothing right now because of a class buff, such as Intellect elixirs with Arcane Intellect.")
    BagCheckbox("showList", "Show list icon",
        "A potion icon left of the bag's search box. Hover it for the consumables you carry that aren't active, and click one to use it.")
    BagCheckbox("showIndicator", "Show missing buffs icon",
        "An icon on your screen with the number of buffs you're missing but carry a consumable for. Hidden in combat and when nothing is missing.")
    Settings.CreateCheckbox(category, Proxy("BAGS_MOVE", Settings.VarType.Boolean, "Unlock missing buffs icon", false,
        bags.IsMovingIndicator, bags.SetMovingIndicator),
        "Shows the icon so you can drag it, also when nothing is missing. Ctrl-click the icon to lock it again.")
    local iconSize = Settings.CreateSliderOptions(16, 80, 2)
    iconSize:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right)
    Settings.CreateSlider(category, Proxy("BAGS_ICON_SIZE", Settings.VarType.Number, "Missing buffs icon size", bags.defaults.indicatorSize,
        function() return bags.db.indicatorSize end, bags.SetIndicatorSize), iconSize)
    BagCheckbox("weapons", "Include weapon oils and stones", "Mark oils and stones when a weapon has none.")

    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("Loot rolls"))
    Settings.CreateCheckbox(category, Proxy("LOOT_ENABLED", Settings.VarType.Boolean, "Small loot roll window", true,
        function() return loot.db.enabled end, loot.SetEnabled),
        "Replaces the game's loot roll windows. Left-click a button to roll once, right-click it to always do that on this character. Ctrl-click an item's name to unlock the window and drag it, and again to lock it.")
    local size = Settings.CreateSliderOptions(60, 200, 5)
    size:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right)
    Settings.CreateSlider(category, Proxy("LOOT_SIZE", Settings.VarType.Number, "Size (%)", 100,
        function() return loot.db.size end, function(value) loot.db.size = value; loot.PlaceWindow() end), size)
    layout:AddInitializer(CreateSettingsButtonInitializer("Simulate loot rolls", "Start / clear", loot.ToggleTest,
        "Shows 7 fake items to place and try the window. Nothing is rolled for real.", true))
    loot.RegisterRuleList(category)

    Settings.RegisterAddOnCategory(category)
end

-- Opens the main page, or the given subcategory. Returns false when the options can't be
-- opened, so the caller can print the commands instead.
function ns.OpenOptions(page)
    if not category or InCombatLockdown() then return false end
    Settings.OpenToCategory((page or category):GetID())
    return true
end
