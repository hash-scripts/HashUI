<p align="center">
  <img src="assets/hash-logo.png" width="140" alt="HASH logo">
</p>

<h1 align="center">HASH</h1>
<p align="center">A clean, dependency-free Roblox UI library. Tabs, groups, toggles, sliders, dropdowns, keybinds, color pickers, notifications, and config save/load. Single file, MIT licensed.</p>

---

## Features

- Single file, no dependencies
- Sidebar tabs, categories, two-column groups
- Toggle, Slider, Button, Textbox, Dropdown (single and multi), Keybind (Toggle / Hold / Press), ColorPicker, Label, Divider
- Notifications (`info`, `success`, `warning`, `error`)
- Config save / load / delete (JSON, needs file functions in your environment)
- Live accent color switching
- Draggable window, mouse and touch support, mobile toggle button
- Custom logo support (title bar and mobile button)

## Install

```lua
local Library = loadstring(game:HttpGet("https://raw.githubusercontent.com/YOU/HASH/main/HASH.lua"))()
```

Replace `YOU` with your GitHub username.

## Logo setup

Roblox can't load a local PNG. Upload `assets/hash-logo.png` to Roblox Creator Hub, copy the asset id, then pass it in:

```lua
local Window = Library:CreateWindow({ Title = "HASH", Logo = "rbxassetid://YOUR_ASSET_ID" })
```

Without `Logo`, HASH falls back to a `#` glyph.

## Quick start

```lua
local Window = Library:CreateWindow({ Title = "HASH", Logo = "rbxassetid://YOUR_ASSET_ID" })

local Tab   = Window:CreateTab("General")
local Group = Tab:CreateGroup("Main", "Left")

Group:AddToggle({ Text = "Enabled", Flag = "Enabled", Callback = function(v) print(v) end })
Group:AddSlider({ Text = "Amount", Flag = "Amount", Min = 0, Max = 100, Default = 50, Increment = 1 })

Window:BuildSettingsTab("Settings")
```

More in [`examples/basic.lua`](examples/basic.lua).

## API

### Library

| Member | Description |
|---|---|
| `Library:CreateWindow(cfg)` | Create a window |
| `Library:Notify({ Title, Content, Type, Duration })` | Show a notification. `Type`: `info` / `success` / `warning` / `error`. Default duration 4s |
| `Library:SetAccent(Color3)` | Change accent color everywhere |
| `Library:SaveConfig(name)` | Save all flagged elements. Returns `ok, err` |
| `Library:LoadConfig(name)` | Load a config. Returns `ok, err` |
| `Library:DeleteConfig(name)` | Delete a config |
| `Library:GetConfigs()` | List saved config names |
| `Library:Unload()` | Disconnect everything and destroy all GUIs |
| `Library.Flags` | `Flags["MyFlag"]` is the current value |
| `Library.Elements` | `Elements["MyFlag"]` is the element object |
| `Library.Theme` | Color table (Background, Sidebar, Group, Element, Outline, Accent, Text, SubText, Good, Bad, Warn) |
| `Library.Logo` | Default logo asset id |

### CreateWindow(cfg)

| Option | Type | Default |
|---|---|---|
| `Title` | string | `"HASH"` |
| `Logo` | string (asset id) | `Library.Logo` |
| `Size` | Vector2 / UDim2 | `Vector2.new(700, 440)` |
| `ToggleKey` | Enum.KeyCode | `RightShift` |
| `ConfigFolder` | string | `"HASH"` |
| `Accent` | Color3 | theme accent |
| `ShowUserCard` | boolean | `true` |
| `UserText` | string | `"@" .. LocalPlayer.Name` |
| `MobileButton` | boolean | auto (touch without keyboard) |

### Window

| Method | Description |
|---|---|
| `Window:CreateCategory(name)` | Sidebar section label |
| `Window:CreateTab(name, icon?)` | New tab. `icon` is an optional image id |
| `Window:SelectTab(tab)` | Switch tab |
| `Window:BuildSettingsTab(name?, icon?)` | Menu key, accent picker, config manager, unload |
| `Window:SetVisible(bool)` / `Window:Toggle()` | Show or hide |

### Tab / Group

```lua
local Group = Tab:CreateGroup("Title", "Left")   -- or "Right"
```

| Method | Options |
|---|---|
| `AddToggle` | `Text, Default, Flag, Callback, NoConfig` |
| `AddSlider` | `Text, Min, Max, Default, Increment, Suffix, Flag, Callback` |
| `AddButton` | `Text, Callback` |
| `AddTextbox` | `Text, Default, Placeholder, Numeric, OnEnterOnly, Flag, Callback` |
| `AddDropdown` | `Text, Values, Default, Multi, Flag, Callback` |
| `AddKeybind` | `Text, Default, Mode ("Toggle"/"Hold"/"Press"), Flag, Callback` |
| `AddColorPicker` | `Text, Default, Flag, Callback` |
| `AddLabel(text, color?)` | static text |
| `AddDivider()` | separator line |

Every element returns an object with `:Set(value, silent?)`, `:Get()`, and `:OnChanged(fn)`. Elements with a `Flag` are saved in configs unless `NoConfig = true`.

## Repo layout

```
HASH/
├─ HASH.lua
├─ README.md
├─ LICENSE
├─ assets/hash-logo.png
└─ examples/basic.lua
```

## License

MIT. See [LICENSE](LICENSE).
