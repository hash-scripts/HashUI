-- HASH basic example
local Library = loadstring(game:HttpGet("https://raw.githubusercontent.com/hash-scripts/HashUI/refs/heads/main/HASH.lua"))()

local Window = Library:CreateWindow({
    Title        = "HASH",
    Logo         = "rbxassetid://97458411821528", -- FILL: upload assets/hash-logo.png to Creator Hub, paste the asset id
    ToggleKey    = Enum.KeyCode.RightShift,
    ConfigFolder = "HASH",
})

Window:CreateCategory("Main")
local General = Window:CreateTab("General")

local Left = General:CreateGroup("Controls", "Left")
Left:AddToggle({ Text = "Enabled", Flag = "Enabled", Default = false, Callback = function(v) print("Enabled:", v) end })
Left:AddSlider({ Text = "Amount", Flag = "Amount", Min = 0, Max = 100, Default = 50, Increment = 1, Suffix = "%" })
Left:AddButton({ Text = "Say hi", Callback = function()
    Library:Notify({ Title = "HASH", Content = "Hello from HASH.", Type = "success" })
end })

local Right = General:CreateGroup("Inputs", "Right")
Right:AddTextbox({ Text = "Name", Flag = "Name", Placeholder = "type here" })
Right:AddDropdown({ Text = "Mode", Flag = "Mode", Values = { "One", "Two", "Three" }, Default = "One" })
Right:AddDropdown({ Text = "Multi", Flag = "Multi", Values = { "A", "B", "C" }, Multi = true })
Right:AddKeybind({ Text = "Action key", Flag = "ActionKey", Default = Enum.KeyCode.E, Mode = "Toggle" })
Right:AddColorPicker({ Text = "Color", Flag = "Color", Default = Color3.fromRGB(176, 110, 255) })

-- ready-made Settings tab (menu key, accent color, config save/load, unload)
Window:BuildSettingsTab("Settings")

-- read values anywhere
-- print(Library.Flags.Enabled, Library.Flags.Amount)
