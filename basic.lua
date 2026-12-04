-- Luau | example.lua | Roblox client, executor script context | event-driven, no loops
local Library = loadstring(game:HttpGet("https://raw.githubusercontent.com/hash-scripts/HashUI/refs/heads/main/HASH.lua"))()
-- Luau | example.lua (guard) | Roblox client, executor script context | one-shot at load
if Library.Version ~= "2.0.0" then
    warn("[HASH] loaded version " .. tostring(Library.Version) .. ", expected 2.0.0. Push the new HASH.lua to the repo URL.")
end

-- Luau | example.lua (CreateWindow block) | Roblox client, executor script context | one-shot at load
local Window = Library:CreateWindow({
    Title        = "HASH",
    Logo         = "rbxassetid://97458411821528",
    ToggleKey    = Enum.KeyCode.RightShift,
    ConfigFolder = "HASH",
    Theme        = "Violet",
    Status       = "Premium",
    Loader       = true,
    LoaderTime   = 1.4,
})

Window:CreateCategory("Main")
local General = Window:CreateTab("General")

local Left = General:CreateGroup("Controls", "Left")
local amount -- declared first so the toggle callback can reach it

Left:AddToggle({
    Text = "Enabled", Flag = "Enabled", Default = false,
    Tooltip = "Turns the Amount slider on and off",
    Callback = function(v)
        print("Enabled:", v)
        if amount then amount:SetDisabled(not v) end
    end,
})
amount = Left:AddSlider({
    Text = "Amount", Flag = "Amount", Min = 0, Max = 100, Default = 50, Increment = 1, Suffix = "%",
    Tooltip = "Drag it, or click the number and type a value",
    Disabled = true,
})
Left:AddButton({ Text = "Say hi", Callback = function()
    Library:Notify({ Title = "HASH", Content = "Hello from HASH.", Type = "success" })
end })
Left:AddButton({ Text = "Confirm something", Callback = function()
    Library:Dialog({
        Title   = "Are you sure?",
        Content = "Amount is " .. tostring(Library.Flags.Amount) .. "%.",
        Buttons = {
            { Text = "Cancel" },
            { Text = "Do it", Primary = true, Callback = function()
                Library:Notify({ Title = "HASH", Content = "Done.", Type = "info" })
            end },
        },
    })
end })

local Right = General:CreateGroup("Inputs", "Right")
Right:AddTextbox({ Text = "Name", Flag = "Name", Placeholder = "type here" })
Right:AddDropdown({ Text = "Mode", Flag = "Mode", Values = { "One", "Two", "Three" }, Default = "One" })
Right:AddDropdown({ Text = "Multi", Flag = "Multi", Values = { "A", "B", "C" }, Multi = true, Default = { "A" } })
Right:AddDropdown({
    Text = "Long list", Flag = "Long",
    Values = { "Alpha", "Bravo", "Charlie", "Delta", "Echo", "Foxtrot", "Golf", "Hotel", "India", "Juliet" },
    Default = "Alpha", -- more than 8 values turns on the search box by itself
})
local hold = Right:AddKeybind({ Text = "Hold key", Flag = "HoldKey", Default = Enum.KeyCode.E, Mode = "Hold" })
hold:OnChanged(function(down) print("Hold key down:", down) end)
Right:AddColorPicker({ Text = "Color", Flag = "Color", Default = Color3.fromRGB(176, 110, 255) })

-- collapsed group: click its header to open it
local Extra = General:CreateGroup("Advanced", "Left", true)
local secret = Extra:AddButton({ Text = "Hidden until shown", Visible = false, Callback = function()
    Library:Notify({ Title = "HASH", Content = "You found it.", Type = "warning" })
end })
Extra:AddToggle({ Text = "Show hidden button", Flag = "ShowSecret", Callback = function(v) secret:SetVisible(v) end })
Extra:AddLabel("Flags: Library.Flags.Enabled, Library.Flags.Amount, Library.Flags.Color")

-- ready-made Settings tab: menu key, theme, accent, UI scale, watermark, configs, unload
Window:BuildSettingsTab("Settings")

-- call last, after every element exists, so the autoload config can fill them
-- Luau | example.lua (last line) | Roblox client, executor script context | one-shot at load
if Library.LoadAutoload then Library:LoadAutoload() end
