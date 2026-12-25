-- Bag indicators: the list icon and the highlights in Bagnon's inventory window, for those who use Bagnon.
--
-- This leans on Bagnon's own classes, which an update may change. So every step runs through Try: the first
-- error is reported once, and after that everything works as if Bagnon wasn't there.

local _, ns = ...
local bags = ns.modules.bags

local window -- Bagnon's inventory, once it has been laid out
local broken = false

local function Try(fn, ...)
    if broken then return nil end
    local ok, result = pcall(fn, ...)
    if ok then return result end
    broken = true
    geterrorhandler()("Guys QoL: Bagnon support turned off. " .. tostring(result))
end

local function IsOpen() return window ~= nil and window:IsShown() end
function bags.IsBagnonOpen() return Try(IsOpen) == true end

-- Bagnon can show the bags of your other characters. Nothing in there can be used.
local function IsOffline() return IsOpen() and window:IsCached() and true or false end
function bags.IsBagnonOffline() return Try(IsOffline) == true end

---------------------------------------------------------------------------------------------------
-- The list icon: left of the options button, or of the close button when that is turned off
---------------------------------------------------------------------------------------------------
local function PlaceIcon()
    local icon = bags.GetListIcon()
    local options = window.OptionsToggle
    local right = options and options:IsShown() and options or window.CloseButton
    icon:SetParent(window)
    icon:ClearAllPoints()
    icon:SetPoint("RIGHT", right, "LEFT", -4, 0)
    -- The title and the search bar normally reach all the way to that button.
    local edge = bags.db.enabled and bags.db.showList and not window:IsCached() and icon or right
    window.Title:SetPoint("RIGHT", edge, "LEFT", -4, 0)
    window.SearchBar:SetPoint("RIGHT", edge, "LEFT", -2, 0)
end

-- Returns whether the icon is in Bagnon's window.
function bags.PlaceIconInBagnon()
    if not bags.IsBagnonOpen() then return false end
    Try(PlaceIcon)
    return not broken
end

---------------------------------------------------------------------------------------------------
-- Highlights
---------------------------------------------------------------------------------------------------
local function UpdateButtons(ctx)
    if window:IsCached() then ctx = nil end
    for _, button in ipairs(window.ItemGroup.buttons) do
        bags.UpdateButton(button, button:GetBag(), button:GetID(), ctx)
    end
end

function bags.UpdateBagnon(ctx)
    if bags.IsBagnonOpen() then Try(UpdateButtons, ctx) end
end

---------------------------------------------------------------------------------------------------
-- Hooks
---------------------------------------------------------------------------------------------------
-- Set on the classes, before Bagnon makes its window (when you enter the world).
local function Hook()
    -- Runs when the window opens and after every change to its settings, and puts the title and search bar back.
    hooksecurefunc(Bagnon.Frame, "Layout", function(self)
        if broken or self.id ~= "inventory" then return end
        window = self
        bags.PlaceListIcon()
        bags.Refresh()
    end)
    -- Runs when items are shown, hidden or rearranged, and when another character is picked.
    hooksecurefunc(Bagnon.ItemGroup, "Layout", function(self)
        if not broken and self.frame.id == "inventory" then bags.Refresh() end
    end)
end

function bags.HookBagnon()
    if Bagnon then Try(Hook) end
end
