-- Luau | HASH.luau | Roblox client, executor script context | event-driven; one Heartbeat hook (watermark, 2 Hz text update) only if CreateWatermark is called; one task.spawn for the loader
--[[
    HASH 2.1.1 - dependency-free Roblox UI library. MIT.

    local Library = loadstring(game:HttpGet("https://raw.githubusercontent.com/hash-scripts/HashUI/refs/heads/main/HASH.lua"))()
    local Window  = Library:CreateWindow({
        Title = "HASH", Logo = "rbxassetid://97458411821528", Theme = "Violet",
        Status = "Premium",   -- label only, nothing checks an entitlement
        Loader = true, LoaderTime = 1.4,
    })
    local Tab     = Window:CreateTab("General")
    local Group   = Tab:CreateGroup("Main", "Left")
    Group:AddToggle({ Text = "Enabled", Flag = "Enabled", Tooltip = "hover text", Callback = print })
    Window:BuildSettingsTab("Settings")
    Library:LoadAutoload()   -- call last, after every element exists
]]

local Players          = game:GetService("Players")
local TweenService     = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local HttpService      = game:GetService("HttpService")
local RunService       = game:GetService("RunService")
local GuiService       = game:GetService("GuiService")

local LocalPlayer = Players.LocalPlayer
local env = (getgenv and getgenv()) or _G

if type(env.__HASH_LIB) == "table" and type(env.__HASH_LIB.Unload) == "function" then
    pcall(env.__HASH_LIB.Unload, env.__HASH_LIB)
end

--// =====================================================================
--//  themes
--// =====================================================================
local function C(r, g, b) return Color3.fromRGB(r, g, b) end
local function preset(bg, sb, gp, el, ol, ac)
    return {
        Background = bg, Sidebar = sb, Group = gp, Element = el, Outline = ol, Accent = ac,
        Text = C(242, 238, 250), SubText = C(156, 148, 178),
        Good = C(74, 222, 128), Bad = C(248, 113, 113), Warn = C(251, 191, 36),
    }
end
local Presets = {
    Violet   = preset(C(11, 9, 16),  C(19, 15, 28), C(22, 18, 31), C(35, 30, 48), C(52, 44, 70), C(176, 110, 255)),
    Midnight = preset(C(8, 11, 18),  C(13, 18, 29), C(16, 22, 35), C(26, 35, 54), C(40, 52, 78), C(88, 166, 255)),
    Rose     = preset(C(16, 9, 12),  C(26, 15, 20), C(30, 18, 24), C(48, 30, 38), C(72, 46, 58), C(255, 110, 160)),
    Emerald  = preset(C(8, 15, 12),  C(13, 24, 19), C(16, 28, 22), C(26, 44, 35), C(40, 66, 54), C(64, 220, 150)),
    Mono     = preset(C(12, 12, 12), C(20, 20, 20), C(24, 24, 24), C(38, 38, 38), C(58, 58, 58), C(235, 235, 235)),
}
local PresetOrder = {"Violet", "Midnight", "Rose", "Emerald", "Mono"}
local Theme = {}
for k, v in pairs(Presets.Violet) do Theme[k] = v end

local Library = {
    Version      = "2.1.1",
    Logo         = nil,
    Flags        = {},
    Elements     = {},
    Windows      = {},
    ConfigFolder = "HASH",
    Theme        = Theme,
    Presets      = Presets,
    TouchInset   = true,  -- INFERRED: touch input.Position excludes the top inset, GUIs here ignore it. If touch lands ~36px off vertically, set false.
    _conns       = {},
    _guis        = {},
    _themeFns    = {},
    _themed      = setmetatable({}, {__mode = "k"}),
}

-- Fonts: BuilderSans if this client has the enum items, Gotham otherwise (pcall keeps the fallback on any missing item)
local Fonts = {
    Regular = Enum.Font.Gotham, Medium = Enum.Font.GothamMedium,
    Bold = Enum.Font.GothamBold, Black = Enum.Font.GothamBlack,
}
pcall(function()
    Fonts = {
        Regular = Enum.Font.BuilderSans, Medium = Enum.Font.BuilderSansMedium,
        Bold = Enum.Font.BuilderSansBold, Black = Enum.Font.BuilderSansExtraBold,
    }
end)

--// =====================================================================
--//  helpers
--// =====================================================================
local function T(key) return {__theme = key} end
local function reg(o, prop, key)
    local t = Library._themed[o]
    if not t then t = {}; Library._themed[o] = t end
    t[prop] = key
end
local function new(class, props, parent)
    local o = Instance.new(class)
    for k, v in pairs(props or {}) do
        if type(v) == "table" and v.__theme then
            o[k] = Theme[v.__theme]; reg(o, k, v.__theme)
        else
            o[k] = v
        end
    end
    if parent then o.Parent = parent end
    return o
end
local function round(o, r) return new("UICorner", {CornerRadius = UDim.new(0, r)}, o) end
local function stroke(o, key, thickness, transparency)
    return new("UIStroke", {
        Color = T(key or "Outline"), Thickness = thickness or 1, Transparency = transparency or 0,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, o)
end
local function pad(o, l, t, r, b)
    return new("UIPadding", {
        PaddingLeft = UDim.new(0, l or 0), PaddingTop = UDim.new(0, t or 0),
        PaddingRight = UDim.new(0, r or 0), PaddingBottom = UDim.new(0, b or 0),
    }, o)
end
local function list(o, padding, horizontal)
    return new("UIListLayout", {
        Padding = UDim.new(0, padding or 0), SortOrder = Enum.SortOrder.LayoutOrder,
        FillDirection = horizontal and Enum.FillDirection.Horizontal or Enum.FillDirection.Vertical,
    }, o)
end
local function tween(o, t, props, style, dir)
    local tw = TweenService:Create(o, TweenInfo.new(t or 0.15, style or Enum.EasingStyle.Quint, dir or Enum.EasingDirection.Out), props)
    tw:Play()
    return tw
end
local function connect(signal, fn)
    local c = signal:Connect(fn)
    table.insert(Library._conns, c)
    return c
end
local function onTheme(fn)
    table.insert(Library._themeFns, fn)
    fn()
end
local function label(parent, text, size, colorKey, font, xAlign)
    return new("TextLabel", {
        BackgroundTransparency = 1, Text = text or "", TextSize = size or 13, TextColor3 = T(colorKey or "Text"),
        Font = font or Fonts.Regular, TextXAlignment = xAlign or Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, parent)
end
local function decimalsOf(n)
    local d = tostring(n):match("%.(%d+)")
    return d and #d or 0
end
local function clamp(v, a, b) return math.max(a, math.min(b, v)) end
local function inside(g, pos)
    local p, s = g.AbsolutePosition, g.AbsoluteSize
    return pos.X >= p.X and pos.X <= p.X + s.X and pos.Y >= p.Y and pos.Y <= p.Y + s.Y
end
local function isPress(input)
    return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
end
local function isMove(input)
    return input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch
end
-- screen-space pointer in the coordinate space of our IgnoreGuiInset ScreenGuis
local function pointer(input)
    if input.UserInputType == Enum.UserInputType.Touch then
        local p = Vector2.new(input.Position.X, input.Position.Y)
        if Library.TouchInset then p = p + GuiService:GetGuiInset() end
        return p
    end
    return UserInputService:GetMouseLocation()
end
local function toHex(c)
    return string.format("%02X%02X%02X", math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5))
end
local function fromHex(s)
    s = tostring(s):gsub("#", "")
    if #s ~= 6 or s:find("%X") then return nil end
    return Color3.fromRGB(tonumber(s:sub(1, 2), 16), tonumber(s:sub(3, 4), 16), tonumber(s:sub(5, 6), 16))
end

local function getContainer()
    if gethui then
        local ok, h = pcall(gethui)
        if ok and h then return h end
    end
    local ok, cg = pcall(function() return game:GetService("CoreGui") end)
    if ok and cg then return cg end
    return LocalPlayer:WaitForChild("PlayerGui")
end
local function makeGui(name, order)
    local container = getContainer()
    pcall(function() local o = container:FindFirstChild(name) if o then o:Destroy() end end)
    pcall(function() local o = LocalPlayer.PlayerGui:FindFirstChild(name) if o then o:Destroy() end end)
    local gui = new("ScreenGui", {
        Name = name, ResetOnSpawn = false, IgnoreGuiInset = true,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = order or 100,
    })
    pcall(function() if syn and syn.protect_gui then syn.protect_gui(gui) end end)
    local ok = pcall(function() gui.Parent = container end)
    if not ok or not gui.Parent then gui.Parent = LocalPlayer:WaitForChild("PlayerGui") end
    table.insert(Library._guis, gui)
    return gui
end

--// =====================================================================
--//  theme api
--// =====================================================================
function Library:_applyTheme()
    for o, props in pairs(self._themed) do
        for prop, key in pairs(props) do pcall(function() o[prop] = Theme[key] end) end
    end
    for _, fn in ipairs(self._themeFns) do pcall(fn) end
end
function Library:SetTheme(t)
    local src = (type(t) == "string" and Presets[t]) or (type(t) == "table" and t) or nil
    if not src then return false end
    for k, v in pairs(src) do Theme[k] = v end
    self:_applyTheme()
    return true
end
function Library:SetAccent(color)
    Theme.Accent = color
    self:_applyTheme()
end

--// =====================================================================
--//  popup manager (one open popup at a time, closes on outside press)
--// =====================================================================
function Library:_closePopup()
    local p = self._pop
    if p then self._pop = nil; pcall(p.close) end
end
function Library:_openPopup(p)
    self:_closePopup()
    self._pop = p
end
connect(UserInputService.InputBegan, function(input)
    local p = Library._pop
    if not p or not isPress(input) then return end
    local pos = pointer(input)
    if inside(p.frame, pos) then return end
    for _, a in ipairs(p.anchors or {}) do if inside(a, pos) then return end end
    Library:_closePopup()
end)

--// =====================================================================
--//  tooltip
--// =====================================================================
function Library:_showTip(text)
    if not self._tipGui or not self._tipGui.Parent then
        self._tipGui = makeGui("HASH_Tip", 300)
        local f = new("Frame", {
            Size = UDim2.fromOffset(0, 0), AutomaticSize = Enum.AutomaticSize.XY, BackgroundColor3 = T"Sidebar", BorderSizePixel = 0, Visible = false,
        }, self._tipGui)
        round(f, 6); stroke(f, "Outline"); pad(f, 8, 5, 8, 5)
        local l = new("TextLabel", {
            BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.fromOffset(0, 0),
            Font = Fonts.Regular, TextSize = 12, TextColor3 = T"Text", Text = "",
        }, f)
        self._tipFrame, self._tipLabel = f, l
    end
    self._tipLabel.Text = text
    local m = UserInputService:GetMouseLocation()
    local vs = self._tipGui.AbsoluteSize
    self._tipFrame.Position = UDim2.fromOffset(clamp(m.X + 14, 4, math.max(4, vs.X - 230)), clamp(m.Y + 18, 4, math.max(4, vs.Y - 40)))
    self._tipFrame.Visible = true
end
function Library:_hideTip()
    if self._tipFrame then self._tipFrame.Visible = false end
end

--// =====================================================================
--//  config
--// =====================================================================
local function fsOk() return (writefile and readfile and isfolder and makefolder) and true or false end
local function safeName(n)
    n = tostring(n or ""):gsub("[^%w _%-]", ""):gsub("^%s+", ""):gsub("%s+$", "")
    return n
end
local function cfgPath(name) return Library.ConfigFolder .. "/" .. safeName(name) .. ".json" end

function Library:GetConfigs()
    local out = {}
    if not (fsOk() and listfiles) then return out end
    pcall(function()
        if not isfolder(self.ConfigFolder) then return end
        for _, f in ipairs(listfiles(self.ConfigFolder)) do
            local n = f:match("([^/\\]+)%.json$")
            if n then table.insert(out, n) end
        end
    end)
    table.sort(out)
    return out
end
function Library:_collect()
    local data = {}
    for flag, el in pairs(self.Elements) do
        if el.Serialize and not el.NoConfig then data[flag] = el:Serialize() end
    end
    return data
end
function Library:_apply(data)
    local keys = {}
    for flag in pairs(data) do if self.Elements[flag] then table.insert(keys, flag) end end
    table.sort(keys, function(a, b)
        local oa, ob = self.Elements[a].Order or 100, self.Elements[b].Order or 100
        if oa ~= ob then return oa < ob end
        return a < b
    end)
    local n = 0
    for _, flag in ipairs(keys) do
        local el = self.Elements[flag]
        if el.Deserialize and pcall(el.Deserialize, el, data[flag]) then n += 1 end
    end
    return n
end
function Library:SaveConfig(name)
    if not fsOk() then return false, "Your executor has no file functions." end
    name = safeName(name)
    if name == "" then return false, "Enter a config name." end
    local ok, err = pcall(function()
        if not isfolder(self.ConfigFolder) then makefolder(self.ConfigFolder) end
        writefile(cfgPath(name), HttpService:JSONEncode(self:_collect()))
    end)
    return ok, err
end
function Library:LoadConfig(name)
    if not fsOk() then return false, "Your executor has no file functions." end
    local ok, raw = pcall(function() return readfile(cfgPath(name)) end)
    if not ok or type(raw) ~= "string" then return false, "Config not found." end
    local dec, data = pcall(function() return HttpService:JSONDecode(raw) end)
    if not dec or type(data) ~= "table" then return false, "Config file is corrupted." end
    return true, self:_apply(data)
end
function Library:DeleteConfig(name)
    if not delfile then return false, "Your executor has no delfile." end
    return pcall(function() delfile(cfgPath(name)) end)
end
function Library:ExportConfig()
    return HttpService:JSONEncode(self:_collect())
end
function Library:ImportConfig(json)
    local dec, data = pcall(function() return HttpService:JSONDecode(json) end)
    if not dec or type(data) ~= "table" then return false, "That is not valid config JSON." end
    return true, self:_apply(data)
end
function Library:SetAutoload(name)
    if not fsOk() then return false, "Your executor has no file functions." end
    return pcall(function()
        if not isfolder(self.ConfigFolder) then makefolder(self.ConfigFolder) end
        writefile(self.ConfigFolder .. "/_autoload.txt", name and safeName(name) or "")
    end)
end
function Library:LoadAutoload()
    if not (fsOk() and isfile) then return false end
    local ok, name = pcall(function()
        local p = self.ConfigFolder .. "/_autoload.txt"
        return isfile(p) and readfile(p) or ""
    end)
    if not ok or type(name) ~= "string" or name == "" then return false end
    return self:LoadConfig(name)
end

--// =====================================================================
--//  notifications / dialog / watermark
--// =====================================================================
function Library:Notify(o)
    o = type(o) == "table" and o or {Content = tostring(o)}
    if not self._notifGui or not self._notifGui.Parent then
        self._notifGui = makeGui("HASH_Notify", 200)
        local holder = new("Frame", {
            Name = "Holder", AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -16, 1, -16),
            Size = UDim2.fromOffset(290, 500), BackgroundTransparency = 1,
        }, self._notifGui)
        local l = list(holder, 8)
        l.VerticalAlignment = Enum.VerticalAlignment.Bottom
        l.HorizontalAlignment = Enum.HorizontalAlignment.Right
        self._notifHolder = holder
    end
    local kids = {}
    for _, c in ipairs(self._notifHolder:GetChildren()) do if c:IsA("CanvasGroup") then table.insert(kids, c) end end
    if #kids >= 5 then kids[1]:Destroy() end

    local kind = o.Type or "info"
    local key = (kind == "success" and "Good") or (kind == "error" and "Bad") or (kind == "warning" and "Warn") or "Accent"
    local card = new("CanvasGroup", {
        Size = UDim2.fromOffset(290, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = T"Sidebar",
        BorderSizePixel = 0, GroupTransparency = 1,
    }, self._notifHolder)
    round(card, 10); stroke(card, key, 1.5); pad(card, 14, 10, 14, 12); list(card, 3)
    local head = label(card, o.Title or "Notification", 14, key, Fonts.Bold)
    head.Size = UDim2.new(1, 0, 0, 18); head.LayoutOrder = 1
    local body = label(card, o.Content or "", 12, "SubText")
    body.Size = UDim2.new(1, 0, 0, 0); body.AutomaticSize = Enum.AutomaticSize.Y
    body.TextWrapped = true; body.TextTruncate = Enum.TextTruncate.None; body.LayoutOrder = 2

    local gone = false
    local function dismiss()
        if gone then return end
        gone = true
        local tw = tween(card, 0.2, {GroupTransparency = 1})
        tw.Completed:Connect(function() card:Destroy() end)
    end
    card.InputBegan:Connect(function(input) if isPress(input) then dismiss() end end)
    tween(card, 0.25, {GroupTransparency = 0})
    task.delay(o.Duration or 4, function() if card.Parent then dismiss() end end)
end

function Library:Dialog(o)
    o = o or {}
    local gui = makeGui("HASH_Dialog", 250)
    local dim = new("TextButton", {
        Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 1, Text = "", AutoButtonColor = false, BorderSizePixel = 0,
    }, gui)
    local card = new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(320, 0),
        AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = T"Sidebar", BorderSizePixel = 0,
    }, dim)
    round(card, 10); stroke(card, "Outline"); pad(card, 18, 16, 18, 16); list(card, 10)
    local cs = new("UIScale", {Scale = 0.92}, card)
    local title = label(card, o.Title or "Confirm", 15, "Text", Fonts.Bold)
    title.Size = UDim2.new(1, 0, 0, 20); title.LayoutOrder = 1
    local body = label(card, o.Content or "", 12, "SubText")
    body.Size = UDim2.new(1, 0, 0, 0); body.AutomaticSize = Enum.AutomaticSize.Y
    body.TextWrapped = true; body.TextTruncate = Enum.TextTruncate.None; body.LayoutOrder = 2
    local row = new("Frame", {Size = UDim2.new(1, 0, 0, 28), BackgroundTransparency = 1, LayoutOrder = 3}, card)
    local rl = list(row, 8, true)
    rl.HorizontalAlignment = Enum.HorizontalAlignment.Right
    tween(dim, 0.2, {BackgroundTransparency = 0.45})
    tween(cs, 0.3, {Scale = 1}, Enum.EasingStyle.Back)
    local function close() gui:Destroy() end
    for i, b in ipairs(o.Buttons or {{Text = "OK"}}) do
        local btn = new("TextButton", {
            Size = UDim2.fromOffset(0, 28), AutomaticSize = Enum.AutomaticSize.X, BackgroundColor3 = b.Primary and T"Accent" or T"Element",
            AutoButtonColor = false, BorderSizePixel = 0, Font = Fonts.Medium, TextSize = 13,
            TextColor3 = b.Primary and Color3.new(1, 1, 1) or T"Text", Text = b.Text or "OK", LayoutOrder = i,
        }, row)
        round(btn, 6); pad(btn, 14, 0, 14, 0)
        btn.MouseButton1Click:Connect(function()
            close()
            if b.Callback then task.spawn(b.Callback) end
        end)
    end
    return {Close = close}
end

function Library:CreateWatermark(text)
    local obj = {Text = text or "HASH"}
    local gui = makeGui("HASH_Watermark", 150)
    local frame = new("Frame", {
        Position = UDim2.fromOffset(14, 14), Size = UDim2.fromOffset(0, 26), AutomaticSize = Enum.AutomaticSize.X,
        BackgroundColor3 = T"Sidebar", BorderSizePixel = 0,
    }, gui)
    round(frame, 7); stroke(frame, "Outline"); pad(frame, 0, 0, 10, 0)
    local dot = new("Frame", {Position = UDim2.fromOffset(7, 5), Size = UDim2.new(0, 3, 1, -10), BackgroundColor3 = T"Accent", BorderSizePixel = 0}, frame)
    round(dot, 2)
    local lbl = new("TextLabel", {
        BackgroundTransparency = 1, Position = UDim2.fromOffset(16, 0), Size = UDim2.fromOffset(0, 26), AutomaticSize = Enum.AutomaticSize.X,
        Font = Fonts.Medium, TextSize = 12, TextColor3 = T"Text", Text = obj.Text, TextXAlignment = Enum.TextXAlignment.Left,
    }, frame)
    local frames, acc = 0, 0
    connect(RunService.Heartbeat, function(dt)
        frames += 1; acc += dt
        if acc < 0.5 then return end
        local fps = math.floor(frames / acc + 0.5)
        frames, acc = 0, 0
        local ping = "--"
        pcall(function()
            ping = string.format("%d ms", math.floor(game:GetService("Stats").Network.ServerStatsItem["Data Ping"]:GetValue() + 0.5))
        end)
        lbl.Text = string.format("%s | %d fps | %s", obj.Text, fps, ping)
    end)
    function obj:SetText(t) self.Text = t end
    function obj:SetVisible(v) frame.Visible = v end
    function obj:Destroy() gui:Destroy() end
    return obj
end

--// =====================================================================
--//  unload
--// =====================================================================
function Library:Unload()
    if self._unloaded then return end
    self._unloaded = true
    self:_closePopup()
    for _, c in ipairs(self._conns) do pcall(function() c:Disconnect() end) end
    for _, g in ipairs(self._guis) do pcall(function() g:Destroy() end) end
    table.clear(self._conns); table.clear(self._guis); table.clear(self._themeFns)
    table.clear(self.Flags); table.clear(self.Elements); table.clear(self.Windows)
    self._notifGui, self._tipGui, self._tipFrame = nil, nil, nil
    if env.__HASH_LIB == self then env.__HASH_LIB = nil end
end

--// =====================================================================
--//  element plumbing
--// =====================================================================
local function setupElement(obj, o, frame)
    obj.Flag, obj.NoConfig, obj.Order, obj.Frame = o.Flag, o.NoConfig, o.Order, frame
    obj._callbacks = {}
    obj._tip = o.Tooltip
    if o.Callback then table.insert(obj._callbacks, o.Callback) end
    function obj:OnChanged(fn) table.insert(self._callbacks, fn) return self end
    function obj:_fire(v)
        if self.Flag then Library.Flags[self.Flag] = v end
        for _, cb in ipairs(self._callbacks) do task.spawn(cb, v) end
    end
    function obj:Get() return self.Value end
    function obj:SetVisible(v) frame.Visible = v == true end
    function obj:SetTooltip(t) self._tip = t end
    function obj:SetDisabled(d)
        if d and not self._blocker then
            self._blocker = new("TextButton", {
                Size = UDim2.fromScale(1, 1), BackgroundColor3 = T"Group", BackgroundTransparency = 0.35, Text = "",
                AutoButtonColor = false, BorderSizePixel = 0, ZIndex = 20,
            }, frame)
        end
        if self._blocker then self._blocker.Visible = d == true end
    end
    function obj:Destroy()
        if self.Flag and Library.Elements[self.Flag] == self then
            Library.Elements[self.Flag] = nil; Library.Flags[self.Flag] = nil
        end
        frame:Destroy()
    end
    if o.Flag then
        if Library.Elements[o.Flag] then warn("[HASH] duplicate flag '" .. o.Flag .. "', the newer element wins") end
        Library.Elements[o.Flag] = obj
    end
    local token = 0
    frame.MouseEnter:Connect(function()
        if not obj._tip then return end
        token += 1
        local mine = token
        task.delay(0.45, function() if mine == token and obj._tip then Library:_showTip(obj._tip) end end)
    end)
    frame.MouseLeave:Connect(function() token += 1; Library:_hideTip() end)
    if o.Disabled then obj:SetDisabled(true) end
    if o.Visible == false then obj:SetVisible(false) end
end

--// =====================================================================
--//  GROUP
--// =====================================================================
local Group = {}
Group.__index = Group

local function newGroup(column, name, collapsed)
    local self = setmetatable({}, Group)
    local box = new("Frame", {
        Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = T"Group", BorderSizePixel = 0,
    }, column)
    round(box, 8); stroke(box, "Outline")
    local head = new("TextButton", {Size = UDim2.new(1, 0, 0, 36), BackgroundTransparency = 1, Text = "", AutoButtonColor = false}, box)
    local t = label(head, name, 14, "Text", Fonts.Bold)
    t.Position = UDim2.fromOffset(14, 0); t.Size = UDim2.new(1, -44, 1, 0)
    local chev = label(head, "-", 14, "SubText", Fonts.Bold, Enum.TextXAlignment.Center)
    chev.AnchorPoint = Vector2.new(1, 0); chev.Position = UDim2.new(1, -10, 0, 0); chev.Size = UDim2.fromOffset(20, 36)
    local holder = new("Frame", {
        Position = UDim2.fromOffset(0, 36), Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
    }, box)
    list(holder, 9); pad(holder, 14, 0, 14, 14)
    self.Box, self.Holder, self.Title, self.Collapsed = box, holder, t, false
    function self:SetCollapsed(c)
        self.Collapsed = c
        chev.Text = c and "+" or "-"
        holder.ClipsDescendants = c
        holder.AutomaticSize = c and Enum.AutomaticSize.None or Enum.AutomaticSize.Y
        if c then holder.Size = UDim2.new(1, 0, 0, 0) end
    end
    head.MouseButton1Click:Connect(function() self:SetCollapsed(not self.Collapsed) end)
    if collapsed then self:SetCollapsed(true) end
    return self
end

function Group:SetTitle(text) self.Title.Text = text end
function Group:_row(height)
    return new("Frame", {Size = UDim2.new(1, 0, 0, height or 22), BackgroundTransparency = 1}, self.Holder)
end
function Group:_lockScroll(on)
    if self._page then self._page.ScrollingEnabled = not on end
end

function Group:AddLabel(text, colorKey)
    local l = label(self.Holder, text, 12, colorKey or "SubText")
    l.Size = UDim2.new(1, 0, 0, 0); l.AutomaticSize = Enum.AutomaticSize.Y
    l.TextWrapped = true; l.TextTruncate = Enum.TextTruncate.None
    local obj = {Frame = l}
    function obj:Set(t) l.Text = t end
    function obj:SetVisible(v) l.Visible = v end
    return obj
end

function Group:AddDivider()
    new("Frame", {Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = T"Outline", BorderSizePixel = 0}, self.Holder)
end

-- --------------------------------------------------------------- Toggle
function Group:AddToggle(o)
    o = o or {}
    local obj = {Type = "Toggle", Value = o.Default == true}
    local r = self:_row(22)
    setupElement(obj, o, r)
    local lbl = label(r, o.Text or "Toggle", 13); lbl.Size = UDim2.new(1, -50, 1, 0)
    local sw = new("Frame", {AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.fromOffset(34, 18), BackgroundColor3 = T"Element", BorderSizePixel = 0}, r)
    round(sw, 9)
    local knob = new("Frame", {Position = UDim2.fromOffset(2, 2), Size = UDim2.fromOffset(14, 14), BackgroundColor3 = C(200, 200, 215), BorderSizePixel = 0}, sw)
    round(knob, 7)
    local hit = new("TextButton", {Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", AutoButtonColor = false}, r)
    local function render(animate)
        local t = animate and 0.18 or 0
        tween(sw, t, {BackgroundColor3 = obj.Value and Theme.Accent or Theme.Element})
        tween(knob, t, {Position = obj.Value and UDim2.fromOffset(18, 2) or UDim2.fromOffset(2, 2), BackgroundColor3 = obj.Value and Color3.new(1, 1, 1) or C(200, 200, 215)})
    end
    onTheme(function() render(false) end)
    function obj:Set(v, silent)
        self.Value = v == true
        render(true)
        if not silent then self:_fire(self.Value) end
    end
    function obj:Serialize() return self.Value end
    function obj:Deserialize(v) self:Set(v == true) end
    hit.MouseButton1Click:Connect(function() obj:Set(not obj.Value) end)
    if o.Flag then Library.Flags[o.Flag] = obj.Value end
    return obj
end

-- --------------------------------------------------------------- Slider
function Group:AddSlider(o)
    o = o or {}
    local min, max = o.Min or 0, o.Max or 100
    local inc = o.Increment or 1
    local decimals = decimalsOf(inc)
    local obj = {Type = "Slider", Value = clamp(o.Default or min, min, max)}
    local r = self:_row(22)
    setupElement(obj, o, r)
    local lbl = label(r, o.Text or "Slider", 13); lbl.Size = UDim2.new(0.38, 0, 1, 0)
    local val = new("TextBox", {
        AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 0), Size = UDim2.fromOffset(52, 22), BackgroundTransparency = 1,
        Font = Fonts.Medium, TextSize = 12, TextColor3 = T"SubText", TextXAlignment = Enum.TextXAlignment.Right,
        ClearTextOnFocus = false, Text = "",
    }, r)
    local hit = new("TextButton", {Position = UDim2.new(0.38, 0, 0, 0), Size = UDim2.new(0.62, -60, 1, 0), BackgroundTransparency = 1, Text = "", AutoButtonColor = false}, r)
    local track = new("Frame", {AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.new(1, 0, 0, 4), BackgroundColor3 = T"Element", BorderSizePixel = 0}, hit)
    round(track, 2)
    local fill = new("Frame", {Size = UDim2.new(0, 0, 1, 0), BackgroundColor3 = T"Accent", BorderSizePixel = 0}, track); round(fill, 2)
    local knob = new("Frame", {AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.fromOffset(12, 12), BackgroundColor3 = T"Accent", BorderSizePixel = 0}, track); round(knob, 6)

    local function render()
        local a = (obj.Value - min) / math.max(max - min, 1e-9)
        fill.Size = UDim2.new(a, 0, 1, 0)
        knob.Position = UDim2.new(a, 0, 0.5, 0)
        val.Text = string.format("%." .. decimals .. "f", obj.Value) .. (o.Suffix or "")
    end
    function obj:Set(v, silent)
        v = clamp(tonumber(v) or min, min, max)
        v = min + math.floor((v - min) / inc + 0.5) * inc
        v = clamp(tonumber(string.format("%." .. decimals .. "f", v)) or min, min, max)
        local changed = v ~= self.Value
        self.Value = v
        render()
        if changed and not silent then self:_fire(v) end
    end
    function obj:Serialize() return self.Value end
    function obj:Deserialize(v) self:Set(v) end

    val.Focused:Connect(function() val.Text = tostring(obj.Value) end)
    val.FocusLost:Connect(function()
        local n = tonumber(val.Text)
        if n then obj:Set(n) else render() end
    end)
    local dragging = false
    local function fromInput(input)
        local a = clamp((pointer(input).X - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
        obj:Set(min + (max - min) * a)
    end
    hit.InputBegan:Connect(function(input)
        if isPress(input) then dragging = true; self:_lockScroll(true); fromInput(input) end
    end)
    connect(UserInputService.InputChanged, function(input) if dragging and isMove(input) then fromInput(input) end end)
    connect(UserInputService.InputEnded, function(input)
        if dragging and isPress(input) then dragging = false; self:_lockScroll(false) end
    end)
    render()
    if o.Flag then Library.Flags[o.Flag] = obj.Value end
    return obj
end

-- --------------------------------------------------------------- Button
function Group:AddButton(o)
    o = o or {}
    local obj = {Type = "Button"}
    local b = new("TextButton", {
        Size = UDim2.new(1, 0, 0, 28), BackgroundColor3 = T"Element", AutoButtonColor = false, BorderSizePixel = 0,
        Font = Fonts.Medium, TextSize = 13, TextColor3 = T"Text", Text = o.Text or "Button",
    }, self.Holder)
    round(b, 6)
    local s = stroke(b, "Outline")
    setupElement(obj, o, b)
    b.MouseEnter:Connect(function() tween(b, 0.12, {BackgroundColor3 = Theme.Outline}) end)
    b.MouseLeave:Connect(function() tween(b, 0.12, {BackgroundColor3 = Theme.Element}) end)
    b.MouseButton1Click:Connect(function()
        tween(s, 0.08, {Color = Theme.Accent})
        task.delay(0.15, function() if s.Parent then tween(s, 0.2, {Color = Theme.Outline}) end end)
        obj:_fire(true)
    end)
    function obj:SetText(t) b.Text = t end
    return obj
end

-- -------------------------------------------------------------- Textbox
function Group:AddTextbox(o)
    o = o or {}
    local obj = {Type = "Textbox", Value = o.Default or ""}
    local r = self:_row(26)
    setupElement(obj, o, r)
    local lbl = label(r, o.Text or "Textbox", 13); lbl.Size = UDim2.new(0.4, 0, 1, 0)
    local box = new("TextBox", {
        AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.new(0.6, -6, 0, 24),
        BackgroundColor3 = T"Element", BorderSizePixel = 0, Font = Fonts.Regular, TextSize = 12, TextColor3 = T"Text",
        PlaceholderText = o.Placeholder or "", PlaceholderColor3 = T"SubText", Text = obj.Value, ClearTextOnFocus = false,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, r)
    round(box, 6); local s = stroke(box, "Outline"); pad(box, 8, 0, 8, 0)
    box.Focused:Connect(function() tween(s, 0.15, {Color = Theme.Accent}) end)
    box.FocusLost:Connect(function(enter)
        tween(s, 0.15, {Color = Theme.Outline})
        local t = box.Text
        if o.Numeric then t = tostring(tonumber(t) or ""); box.Text = t end
        obj.Value = t
        if not o.OnEnterOnly or enter then obj:_fire(t) end
    end)
    function obj:Set(v, silent)
        self.Value = tostring(v or ""); box.Text = self.Value
        if not silent then self:_fire(self.Value) end
    end
    function obj:Serialize() return self.Value end
    function obj:Deserialize(v) self:Set(v) end
    if o.Flag then Library.Flags[o.Flag] = obj.Value end
    return obj
end

-- ------------------------------------------------------------- Dropdown
function Group:AddDropdown(o)
    o = o or {}
    local multi = o.Multi == true
    local obj = {Type = "Dropdown", Values = o.Values or {}, Multi = multi, Value = multi and {} or nil}
    local r = self:_row(26)
    setupElement(obj, o, r)
    local lbl = label(r, o.Text or "Dropdown", 13); lbl.Size = UDim2.new(0.4, 0, 1, 0)
    local btn = new("TextButton", {
        AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.new(0.6, -6, 0, 24),
        BackgroundColor3 = T"Element", AutoButtonColor = false, Text = "", BorderSizePixel = 0,
    }, r)
    round(btn, 6); stroke(btn, "Outline")
    local shown = label(btn, "None", 12); shown.Position = UDim2.fromOffset(8, 0); shown.Size = UDim2.new(1, -26, 1, 0)
    local arrow = label(btn, "v", 11, "SubText", Fonts.Bold, Enum.TextXAlignment.Center)
    arrow.AnchorPoint = Vector2.new(1, 0); arrow.Position = UDim2.new(1, -4, 0, 0); arrow.Size = UDim2.fromOffset(16, 24)

    local overlay = self._overlay
    local pop = new("Frame", {Size = UDim2.fromOffset(100, 0), BackgroundColor3 = T"Element", BorderSizePixel = 0, Visible = false, ZIndex = 70}, overlay)
    round(pop, 6); stroke(pop, "Outline")
    local search = new("TextBox", {
        Position = UDim2.fromOffset(6, 6), Size = UDim2.new(1, -12, 0, 24), BackgroundColor3 = T"Group", BorderSizePixel = 0,
        Font = Fonts.Regular, TextSize = 12, TextColor3 = T"Text", PlaceholderText = "Search...", PlaceholderColor3 = T"SubText",
        Text = "", ClearTextOnFocus = false, ZIndex = 71, Visible = false,
    }, pop)
    round(search, 5); pad(search, 8, 0, 8, 0)
    local scroll = new("ScrollingFrame", {
        Position = UDim2.fromOffset(0, 0), Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1, BorderSizePixel = 0,
        ScrollBarThickness = 2, AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), ScrollBarImageColor3 = T"Accent", ZIndex = 71,
    }, pop)
    list(scroll, 0)
    local optionButtons, popH = {}, 0

    local function place()
        local bp, bs = btn.AbsolutePosition, btn.AbsoluteSize
        local vs = overlay.AbsoluteSize
        local x = clamp(bp.X, 6, math.max(6, vs.X - bs.X - 6))
        local y = bp.Y + bs.Y + 4
        if y + popH > vs.Y - 6 then y = math.max(6, bp.Y - popH - 4) end
        pop.Position = UDim2.fromOffset(x, y)
        pop.Size = UDim2.fromOffset(bs.X, popH)
    end
    local function layout()
        local visible = 0
        local q = search.Text:lower()
        for _, name in ipairs(obj.Values) do
            local b = optionButtons[name]
            if b then
                local show = q == "" or tostring(name):lower():find(q, 1, true) ~= nil
                b.Visible = show
                if show then visible += 1 end
            end
        end
        local searchOn = search.Visible
        local top = searchOn and 36 or 0
        scroll.Position = UDim2.fromOffset(0, top)
        scroll.Size = UDim2.new(1, 0, 1, -top)
        popH = top + math.min(math.max(visible, 1), 7) * 24 + 2
        if pop.Visible then place() end
    end
    local function renderText()
        if multi then
            local names = {}
            for _, v in ipairs(obj.Values) do if obj.Value[v] then table.insert(names, tostring(v)) end end
            shown.Text = #names > 0 and table.concat(names, ", ") or "None"
        else
            shown.Text = obj.Value ~= nil and tostring(obj.Value) or "None"
        end
        for name, b in pairs(optionButtons) do
            local on = multi and obj.Value[name] or (not multi and obj.Value == name)
            b.TextColor3 = on and Theme.Accent or Theme.Text
            b.Font = on and Fonts.Bold or Fonts.Regular
        end
    end
    local function close()
        pop.Visible = false
        arrow.Text = "v"
    end
    local function rebuild()
        for _, b in pairs(optionButtons) do b:Destroy() end
        table.clear(optionButtons)
        search.Visible = o.Search == true or (o.Search ~= false and #obj.Values > 8)
        for i, name in ipairs(obj.Values) do
            local b = new("TextButton", {
                Size = UDim2.new(1, 0, 0, 24), BackgroundTransparency = 1, Text = tostring(name), Font = Fonts.Regular, TextSize = 12,
                TextColor3 = T"Text", AutoButtonColor = false, LayoutOrder = i, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 72,
                BackgroundColor3 = T"Accent",
            }, scroll)
            pad(b, 8, 0, 8, 0)
            b.MouseEnter:Connect(function() tween(b, 0.1, {BackgroundTransparency = 0.85}) end)
            b.MouseLeave:Connect(function() tween(b, 0.1, {BackgroundTransparency = 1}) end)
            b.MouseButton1Click:Connect(function()
                if multi then
                    obj.Value[name] = (not obj.Value[name]) or nil
                else
                    obj.Value = name
                    Library:_closePopup()
                end
                renderText(); obj:_fire(obj.Value)
            end)
            optionButtons[name] = b
        end
        layout(); renderText()
    end
    local function open()
        layout()
        place()
        pop.Visible = true
        arrow.Text = "^"
        Library:_openPopup({frame = pop, anchors = {btn}, close = close})
    end

    function obj:Set(v, silent)
        if multi then
            local map = {}
            if type(v) == "table" then
                for k, val in pairs(v) do
                    if type(k) == "number" then map[val] = true elseif val then map[k] = true end
                end
            end
            self.Value = map
        else
            self.Value = v
        end
        renderText()
        if not silent then self:_fire(self.Value) end
    end
    function obj:SetValues(values)
        self.Values = values or {}
        if multi then
            for k in pairs(self.Value) do if not table.find(self.Values, k) then self.Value[k] = nil end end
        elseif not table.find(self.Values, self.Value) then
            self.Value = nil
        end
        rebuild()
    end
    function obj:Serialize()
        if not multi then return self.Value end
        local out = {}
        for _, v in ipairs(self.Values) do if self.Value[v] then table.insert(out, v) end end
        return out
    end
    function obj:Deserialize(v) self:Set(v) end

    btn.MouseButton1Click:Connect(function()
        if Library._pop and Library._pop.frame == pop then Library:_closePopup() else open() end
    end)
    btn:GetPropertyChangedSignal("AbsolutePosition"):Connect(function() if pop.Visible then place() end end)
    search:GetPropertyChangedSignal("Text"):Connect(layout)

    if o.Default ~= nil then
        if multi then obj:Set(o.Default, true) else obj.Value = o.Default end
    end
    rebuild()
    if o.Flag then Library.Flags[o.Flag] = obj.Value end
    return obj
end

-- -------------------------------------------------------------- Keybind
function Group:AddKeybind(o)
    o = o or {}
    local obj = {Type = "Keybind", Value = o.Default or Enum.KeyCode.Unknown, State = false, Mode = o.Mode or "Toggle"}
    local r = self:_row(22)
    setupElement(obj, o, r)
    local lbl = label(r, o.Text or "Keybind", 13); lbl.Size = UDim2.new(1, -96, 1, 0)
    local btn = new("TextButton", {
        AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.fromOffset(90, 22),
        BackgroundColor3 = T"Element", AutoButtonColor = false, BorderSizePixel = 0, Font = Fonts.Medium, TextSize = 11,
        TextColor3 = T"SubText", Text = "", TextTruncate = Enum.TextTruncate.AtEnd,
    }, r)
    round(btn, 6); stroke(btn, "Outline")
    local listening = false
    obj._keyCbs = {}
    function obj:OnKeyChanged(fn) table.insert(self._keyCbs, fn) return self end
    local function keyName() return obj.Value == Enum.KeyCode.Unknown and "None" or obj.Value.Name end
    local function render() btn.Text = listening and "..." or ("[" .. keyName() .. "]") end
    local function setState(v)
        if obj.State == v then return end
        obj.State = v
        obj:_fire(v)
    end
    function obj:Set(key, silent)
        self.Value = key or Enum.KeyCode.Unknown
        if self.Mode == "Hold" then setState(false) end
        render()
        if not silent then for _, cb in ipairs(self._keyCbs) do task.spawn(cb, self.Value) end end
    end
    function obj:GetState() return self.State end
    function obj:Serialize() return {Key = keyName(), Mode = self.Mode} end
    function obj:Deserialize(v)
        local name = type(v) == "table" and v.Key or v
        if type(v) == "table" and (v.Mode == "Toggle" or v.Mode == "Hold" or v.Mode == "Press") then self.Mode = v.Mode end
        local ok, key = pcall(function() return Enum.KeyCode[name] end)
        self:Set(ok and key or Enum.KeyCode.Unknown)
    end

    btn.MouseButton1Click:Connect(function() listening = true; render() end)
    connect(UserInputService.InputBegan, function(input, processed)
        if listening then
            if input.UserInputType == Enum.UserInputType.Keyboard then
                listening = false
                obj:Set(input.KeyCode == Enum.KeyCode.Escape and Enum.KeyCode.Unknown or input.KeyCode)
            end
            return
        end
        if processed or obj.Value == Enum.KeyCode.Unknown or input.KeyCode ~= obj.Value then return end
        if obj.Mode == "Toggle" then setState(not obj.State)
        elseif obj.Mode == "Hold" then setState(true)
        else obj:_fire(true) end
    end)
    connect(UserInputService.InputEnded, function(input)
        if obj.Mode == "Hold" and input.KeyCode == obj.Value then setState(false) end
    end)
    connect(UserInputService.WindowFocusReleased, function()
        if obj.Mode == "Hold" then setState(false) end
    end)
    render()
    if o.Flag then Library.Flags[o.Flag] = obj.State end
    return obj
end

-- ---------------------------------------------------------- ColorPicker
function Group:AddColorPicker(o)
    o = o or {}
    local obj = {Type = "ColorPicker", Value = o.Default or Color3.new(1, 1, 1)}
    local r = self:_row(22)
    setupElement(obj, o, r)
    local h, s, v = obj.Value:ToHSV()
    local lbl = label(r, o.Text or "Color", 13); lbl.Size = UDim2.new(1, -50, 1, 0)
    local swatch = new("TextButton", {
        AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.fromOffset(34, 18),
        BackgroundColor3 = obj.Value, Text = "", AutoButtonColor = false, BorderSizePixel = 0,
    }, r)
    round(swatch, 5); stroke(swatch, "Outline")

    local overlay = self._overlay
    local pop = new("Frame", {Size = UDim2.fromOffset(188, 186), BackgroundColor3 = T"Group", BorderSizePixel = 0, Visible = false, ZIndex = 60}, overlay)
    round(pop, 8); stroke(pop, "Outline")
    local sv = new("Frame", {Position = UDim2.fromOffset(10, 10), Size = UDim2.fromOffset(168, 110), BorderSizePixel = 0, ZIndex = 61}, pop); round(sv, 6)
    local white = new("Frame", {Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, ZIndex = 62}, sv); round(white, 6)
    new("UIGradient", {Transparency = NumberSequence.new({NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1)})}, white)
    local black = new("Frame", {Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0, ZIndex = 63}, sv); round(black, 6)
    new("UIGradient", {Rotation = 90, Transparency = NumberSequence.new({NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0)})}, black)
    local svCursor = new("Frame", {AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(10, 10), BackgroundTransparency = 1, ZIndex = 65}, sv)
    round(svCursor, 5); new("UIStroke", {Color = Color3.new(1, 1, 1), Thickness = 2}, svCursor)
    local svHit = new("TextButton", {Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", ZIndex = 66}, sv)

    local hue = new("Frame", {Position = UDim2.fromOffset(10, 128), Size = UDim2.fromOffset(168, 12), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, ZIndex = 61}, pop)
    round(hue, 6)
    local keys = {}
    for i = 0, 6 do table.insert(keys, ColorSequenceKeypoint.new(i / 6, Color3.fromHSV(math.min(i / 6, 1), 1, 1))) end
    new("UIGradient", {Color = ColorSequence.new(keys)}, hue)
    local hueCursor = new("Frame", {AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.fromOffset(6, 16), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, ZIndex = 64}, hue)
    round(hueCursor, 3); new("UIStroke", {Color = Color3.new(0, 0, 0), Thickness = 1, Transparency = 0.5}, hueCursor)
    local hueHit = new("TextButton", {Size = UDim2.new(1, 0, 1, 8), Position = UDim2.fromOffset(0, -4), BackgroundTransparency = 1, Text = "", ZIndex = 66}, hue)

    local hex = new("TextBox", {
        Position = UDim2.fromOffset(10, 150), Size = UDim2.fromOffset(168, 26), BackgroundColor3 = T"Element", BorderSizePixel = 0,
        Font = Fonts.Medium, TextSize = 12, TextColor3 = T"Text", Text = "", ClearTextOnFocus = false, ZIndex = 61,
    }, pop)
    round(hex, 6)

    local function apply(silent)
        obj.Value = Color3.fromHSV(h, s, v)
        swatch.BackgroundColor3 = obj.Value
        sv.BackgroundColor3 = Color3.fromHSV(h, 1, 1)
        svCursor.Position = UDim2.fromScale(s, 1 - v)
        hueCursor.Position = UDim2.new(h, 0, 0.5, 0)
        hex.Text = "#" .. toHex(obj.Value)
        if not silent then obj:_fire(obj.Value) end
    end
    function obj:Set(c, silent) h, s, v = c:ToHSV(); apply(silent) end
    function obj:Serialize() return toHex(obj.Value) end
    function obj:Deserialize(x)
        local c = fromHex(x)
        if c then obj:Set(c) end
    end

    local mode
    local function update(input)
        local p = pointer(input)
        if mode == "sv" then
            s = clamp((p.X - sv.AbsolutePosition.X) / math.max(sv.AbsoluteSize.X, 1), 0, 1)
            v = 1 - clamp((p.Y - sv.AbsolutePosition.Y) / math.max(sv.AbsoluteSize.Y, 1), 0, 1)
        elseif mode == "hue" then
            h = clamp((p.X - hue.AbsolutePosition.X) / math.max(hue.AbsoluteSize.X, 1), 0, 0.999)
        end
        apply()
    end
    local function press(m) return function(input) if isPress(input) then mode = m; update(input) end end end
    svHit.InputBegan:Connect(press("sv"))
    hueHit.InputBegan:Connect(press("hue"))
    connect(UserInputService.InputChanged, function(input) if mode and isMove(input) then update(input) end end)
    connect(UserInputService.InputEnded, function(input) if isPress(input) then mode = nil end end)
    hex.FocusLost:Connect(function()
        local c = fromHex(hex.Text)
        if c then obj:Set(c) else apply(true) end
    end)

    local function close() pop.Visible = false; mode = nil end
    swatch.MouseButton1Click:Connect(function()
        if Library._pop and Library._pop.frame == pop then Library:_closePopup() return end
        local sp, vs = swatch.AbsolutePosition, overlay.AbsoluteSize
        pop.Position = UDim2.fromOffset(clamp(sp.X + 34 - 188, 8, math.max(8, vs.X - 196)), clamp(sp.Y + 26, 8, math.max(8, vs.Y - 194)))
        pop.Visible = true
        Library:_openPopup({frame = pop, anchors = {swatch}, close = close})
    end)
    apply(true)
    if o.Flag then Library.Flags[o.Flag] = obj.Value end
    return obj
end

--// =====================================================================
--//  TAB
--// =====================================================================
local Tab = {}
Tab.__index = Tab

function Tab:CreateGroup(name, side, collapsed)
    side = side or ((self._count % 2 == 0) and "Left" or "Right")
    self._count = self._count + 1
    local g = newGroup(side == "Right" and self.Right or self.Left, name, collapsed)
    g._overlay, g._page = self._overlay, self.Page
    return g
end

--// =====================================================================
--//  loader (card with logo pulse, step text, progress bar)
--// =====================================================================
function Library:_runLoader(cfg, logoId, done)
    task.spawn(function()
        local gui = makeGui("HASH_Loader", 400)
        local dim = new("Frame", {Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 1, BorderSizePixel = 0}, gui)
        local card = new("CanvasGroup", {
            AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(300, 168),
            BackgroundColor3 = T"Sidebar", BorderSizePixel = 0, GroupTransparency = 1,
        }, gui)
        round(card, 14); stroke(card, "Outline")
        local sc = new("UIScale", {Scale = 0.88}, card)

        local logo = new("Frame", {AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 20), Size = UDim2.fromOffset(46, 46), BackgroundTransparency = 1}, card)
        local logoScale = new("UIScale", {Scale = 1}, logo)
        if logoId and logoId ~= "" then
            new("ImageLabel", {Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Image = logoId, ScaleType = Enum.ScaleType.Fit}, logo)
        else
            local g = label(logo, "#", 34, "Accent", Fonts.Black, Enum.TextXAlignment.Center)
            g.Size = UDim2.fromScale(1, 1)
        end
        local pulse = TweenService:Create(logoScale, TweenInfo.new(0.7, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {Scale = 1.12})
        pulse:Play()

        local title = label(card, cfg.Title or "HASH", 18, "Text", Fonts.Black, Enum.TextXAlignment.Center)
        title.Position = UDim2.fromOffset(0, 74); title.Size = UDim2.new(1, 0, 0, 22)
        local status = label(card, "Starting", 12, "SubText", Fonts.Medium, Enum.TextXAlignment.Center)
        status.Position = UDim2.fromOffset(0, 100); status.Size = UDim2.new(1, 0, 0, 16)
        local track = new("Frame", {AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 130), Size = UDim2.fromOffset(220, 4), BackgroundColor3 = T"Element", BorderSizePixel = 0}, card)
        round(track, 2)
        local fill = new("Frame", {Size = UDim2.new(0, 0, 1, 0), BackgroundColor3 = T"Accent", BorderSizePixel = 0}, track)
        round(fill, 2)

        tween(dim, 0.25, {BackgroundTransparency = 0.4})
        tween(card, 0.3, {GroupTransparency = 0})
        tween(sc, 0.4, {Scale = 1}, Enum.EasingStyle.Back)

        local step = (cfg.LoaderTime or 1.4) / 4
        for _, s in ipairs({{"Initializing", 0.25}, {"Loading modules", 0.55}, {"Building interface", 0.85}, {"Ready", 1}}) do
            status.Text = s[1]
            tween(fill, step, {Size = UDim2.new(s[2], 0, 1, 0)})
            task.wait(step)
        end
        task.wait(0.15)
        pulse:Cancel()
        tween(card, 0.25, {GroupTransparency = 1})
        tween(sc, 0.25, {Scale = 1.06})
        tween(dim, 0.3, {BackgroundTransparency = 1})
        task.wait(0.32)
        pcall(function() gui:Destroy() end)
        done()
    end)
end

--// =====================================================================
--//  WINDOW
--// =====================================================================
local Window = {}
Window.__index = Window

function Library:CreateWindow(cfg)
    cfg = cfg or {}
    if cfg.Theme then self:SetTheme(cfg.Theme) end
    if cfg.Accent then self:SetAccent(cfg.Accent) end
    if cfg.ConfigFolder then self.ConfigFolder = cfg.ConfigFolder end

    local win = setmetatable({}, Window)
    local gui = makeGui("HASH_" .. (cfg.Title or "Window"), 100)
    local cam = workspace.CurrentCamera
    local viewport = cam and cam.ViewportSize or Vector2.new(1280, 720)
    local size = cfg.Size or Vector2.new(700, 440)
    if typeof(size) == "UDim2" then size = Vector2.new(size.X.Offset, size.Y.Offset) end
    size = Vector2.new(math.min(size.X, viewport.X - 20), math.min(size.Y, viewport.Y - 20))
    local SIDEBAR_W = size.X < 560 and 130 or 164

    win.Gui, win.Tabs, win.Visible, win.Minimized, win._order, win._size = gui, {}, true, false, 0, size
    win.ToggleKey = cfg.ToggleKey or Enum.KeyCode.RightShift
    table.insert(Library.Windows, win)

    local main = new("Frame", {
        Name = "Main", Position = UDim2.fromOffset(math.floor((viewport.X - size.X) / 2), math.floor((viewport.Y - size.Y) / 2)),
        Size = UDim2.fromOffset(size.X, size.Y), BackgroundColor3 = T"Background", BorderSizePixel = 0, ClipsDescendants = true,
    }, gui)
    round(main, 12); stroke(main, "Outline")
    local uiScale = new("UIScale", {Scale = cfg.Scale or 1}, main)
    win.Main = main

    local overlay = new("Frame", {Name = "Overlay", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 50}, gui)
    win._overlay = overlay

    -- sidebar
    -- ClipsDescendants clips to a rectangle and ignores UICorner, so the sidebar rounds its own corners (radius matches main).
    -- SquareEdge covers the right-hand rounded corners so the sidebar still meets the content area with straight edges.
    local side = new("Frame", {Size = UDim2.new(0, SIDEBAR_W, 1, 0), BackgroundColor3 = T"Sidebar", BorderSizePixel = 0}, main)
    round(side, 12)
    new("Frame", {Name = "SquareEdge", Position = UDim2.new(1, -12, 0, 0), Size = UDim2.new(0, 12, 1, 0), BackgroundColor3 = T"Sidebar", BorderSizePixel = 0, ZIndex = 0}, side)
    local titleBar = new("Frame", {Size = UDim2.new(1, 0, 0, 58), BackgroundTransparency = 1}, side)
    local logoId = cfg.Logo or Library.Logo
    local logoBox = new("Frame", {Position = UDim2.fromOffset(14, 14), Size = UDim2.fromOffset(30, 30), BackgroundColor3 = T"Element", BorderSizePixel = 0}, titleBar)
    round(logoBox, 8)
    if logoId and logoId ~= "" then
        logoBox.BackgroundTransparency = 1
        new("ImageLabel", {Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Image = logoId, ScaleType = Enum.ScaleType.Fit}, logoBox)
    else
        local g = label(logoBox, "#", 20, "Accent", Fonts.Black, Enum.TextXAlignment.Center)
        g.Size = UDim2.fromScale(1, 1)
    end
    local title = label(titleBar, cfg.Title or "HASH", 20, "Text", Fonts.Black)
    title.Position = UDim2.fromOffset(54, 0); title.Size = UDim2.new(1, -62, 1, 0)

    local userH = (cfg.ShowUserCard == false) and 0 or 64
    local tabList = new("ScrollingFrame", {
        Position = UDim2.fromOffset(0, 58), Size = UDim2.new(1, 0, 1, -58 - userH), BackgroundTransparency = 1, BorderSizePixel = 0,
        ScrollBarThickness = 0, AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(),
    }, side)
    list(tabList, 2); pad(tabList, 8, 0, 8, 8)

    if userH > 0 then
        local premium = cfg.Premium == true or cfg.Status ~= nil
        local card = new("Frame", {AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, userH), BackgroundColor3 = T"Background", BorderSizePixel = 0}, side)
        round(card, 12)
        new("Frame", {Name = "SquareTop", Size = UDim2.new(1, 0, 0, 12), BackgroundColor3 = T"Background", BorderSizePixel = 0, ZIndex = 0}, card)
        new("Frame", {Name = "SquareEdge", Position = UDim2.new(1, -12, 0, 0), Size = UDim2.new(0, 12, 1, 0), BackgroundColor3 = T"Background", BorderSizePixel = 0, ZIndex = 0}, card)
        new("Frame", {Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = T"Outline", BorderSizePixel = 0}, card)
        local av = new("ImageLabel", {Position = UDim2.fromOffset(14, 14), Size = UDim2.fromOffset(36, 36), BackgroundColor3 = T"Element", BorderSizePixel = 0, Image = ""}, card)
        round(av, 18); stroke(av, premium and "Accent" or "Outline", 2)
        task.spawn(function()
            local ok, img = pcall(function() return Players:GetUserThumbnailAsync(LocalPlayer.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size48x48) end)
            if ok and av.Parent then av.Image = img end
        end)
        local nm = label(card, LocalPlayer.DisplayName, 13, "Text", Fonts.Bold)
        nm.Position = UDim2.fromOffset(58, premium and 12 or 15); nm.Size = UDim2.new(1, -66, 0, 18)
        if premium then
            local pill = new("Frame", {
                Position = UDim2.fromOffset(58, 34), Size = UDim2.fromOffset(0, 16), AutomaticSize = Enum.AutomaticSize.X,
                BackgroundColor3 = T"Accent", BackgroundTransparency = 0.86, BorderSizePixel = 0,
            }, card)
            round(pill, 8); stroke(pill, "Accent", 1, 0.45); pad(pill, 7, 0, 8, 0)
            local pl = list(pill, 5, true); pl.VerticalAlignment = Enum.VerticalAlignment.Center
            local gem = new("Frame", {Size = UDim2.fromOffset(6, 6), Rotation = 45, BackgroundColor3 = T"Accent", BorderSizePixel = 0, LayoutOrder = 1}, pill)
            local pt = label(pill, string.upper(cfg.Status or "Premium"), 9, "Accent", Fonts.Bold)
            pt.Size = UDim2.fromOffset(0, 16); pt.AutomaticSize = Enum.AutomaticSize.X; pt.LayoutOrder = 2
            TweenService:Create(gem, TweenInfo.new(1.1, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {BackgroundTransparency = 0.65}):Play()
        else
            local sub = label(card, cfg.UserText or ("@" .. LocalPlayer.Name), 11, "SubText")
            sub.Position = UDim2.fromOffset(58, 33); sub.Size = UDim2.new(1, -66, 0, 16)
        end
    end

    -- content
    local content = new("Frame", {Position = UDim2.fromOffset(SIDEBAR_W, 0), Size = UDim2.new(1, -SIDEBAR_W, 1, 0), BackgroundTransparency = 1}, main)
    local topBar = new("Frame", {Size = UDim2.new(1, 0, 0, 42), BackgroundTransparency = 1}, content)
    local pageTitle = label(topBar, "", 14, "SubText", Fonts.Medium)
    pageTitle.Position = UDim2.fromOffset(20, 0); pageTitle.Size = UDim2.new(1, -100, 1, 0)
    new("Frame", {Position = UDim2.fromOffset(0, 41), Size = UDim2.new(1, 0, 0, 1), BorderSizePixel = 0, BackgroundTransparency = 0.55, BackgroundColor3 = T"Accent"}, content)

    local function topButton(text, xOff)
        local b = new("TextButton", {
            AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, xOff, 0.5, 0), Size = UDim2.fromOffset(26, 26), BackgroundColor3 = T"Element",
            BackgroundTransparency = 0.4, AutoButtonColor = false, Text = text, Font = Fonts.Bold, TextSize = 12, TextColor3 = T"SubText", BorderSizePixel = 0,
        }, topBar)
        round(b, 7)
        b.MouseEnter:Connect(function() tween(b, 0.12, {BackgroundTransparency = 0, BackgroundColor3 = text == "X" and Theme.Bad or Theme.Outline, TextColor3 = Color3.new(1, 1, 1)}) end)
        b.MouseLeave:Connect(function() tween(b, 0.12, {BackgroundTransparency = 0.4, BackgroundColor3 = Theme.Element, TextColor3 = Theme.SubText}) end)
        return b
    end
    local closeBtn, minBtn = topButton("X", -12), topButton("-", -44)

    local pages = new("Frame", {Position = UDim2.fromOffset(0, 42), Size = UDim2.new(1, 0, 1, -42), BackgroundTransparency = 1, ClipsDescendants = true}, content)

    -- resize grip (two diagonal lines)
    local grip = new("TextButton", {
        AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -3, 1, -3), Size = UDim2.fromOffset(18, 18), BackgroundTransparency = 1,
        Text = "", AutoButtonColor = false, BorderSizePixel = 0, ZIndex = 30, Visible = cfg.Resizable ~= false,
    }, main)
    new("Frame", {AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(11, 11), Size = UDim2.fromOffset(12, 2), Rotation = -45, BackgroundColor3 = T"Accent", BackgroundTransparency = 0.45, BorderSizePixel = 0, ZIndex = 30}, grip)
    new("Frame", {AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(13, 13), Size = UDim2.fromOffset(6, 2), Rotation = -45, BackgroundColor3 = T"Accent", BackgroundTransparency = 0.45, BorderSizePixel = 0, ZIndex = 30}, grip)

    -- visibility / minimize / scale
    local curtain = new("Frame", {Size = UDim2.fromScale(1, 1), BackgroundColor3 = T"Background", BorderSizePixel = 0, ZIndex = 100, Visible = false}, main)
    round(curtain, 12)
    win._vt = 0

    function win:SetVisible(v)
        if self.Visible == v then return end
        self.Visible = v
        self._vt += 1
        local token = self._vt
        Library:_closePopup(); Library:_hideTip()
        overlay.Visible = v
        curtain.Visible = true
        if v then
            if self._sliding then main.Position = self._home end
            self._home, self._sliding = main.Position, true
            main.Visible = true
            curtain.BackgroundTransparency = 0
            main.Position = self._home + UDim2.fromOffset(0, 22)
            tween(curtain, 0.3, {BackgroundTransparency = 1})
            tween(main, 0.4, {Position = self._home}, Enum.EasingStyle.Quint).Completed:Connect(function()
                if self._vt == token then self._sliding = false; curtain.Visible = false end
            end)
        else
            if self._sliding then main.Position = self._home; self._sliding = false end
            tween(curtain, 0.16, {BackgroundTransparency = 0}).Completed:Connect(function()
                if self._vt == token then main.Visible = false end
            end)
        end
    end
    function win:Toggle() if self._ready then self:SetVisible(not self.Visible) end end
    function win:SetScale(sc) uiScale.Scale = clamp(sc, 0.5, 2) end
    function win:SetMinimized(m)
        self.Minimized = m
        grip.Visible = (not m) and cfg.Resizable ~= false
        Library:_closePopup()
        tween(main, 0.32, {Size = UDim2.fromOffset(self._size.X, m and 58 or self._size.Y)}, Enum.EasingStyle.Quint)
    end
    function win:Destroy()
        Library:_closePopup()
        gui:Destroy()
        local i = table.find(Library.Windows, self)
        if i then table.remove(Library.Windows, i) end
    end
    closeBtn.MouseButton1Click:Connect(function() win:SetVisible(false) end)
    minBtn.MouseButton1Click:Connect(function() win:SetMinimized(not win.Minimized) end)
    connect(UserInputService.InputBegan, function(input, processed)
        if not processed and win.ToggleKey ~= Enum.KeyCode.Unknown and input.KeyCode == win.ToggleKey then win:Toggle() end
    end)

    if cfg.MobileButton ~= false and (cfg.MobileButton == true or (UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled)) then
        local mb = new("TextButton", {
            Position = UDim2.new(0, 12, 0.5, -22), Size = UDim2.fromOffset(44, 44), BackgroundColor3 = T"Sidebar", Text = "#",
            Font = Fonts.Black, TextSize = 22, TextColor3 = T"Accent", AutoButtonColor = false, BorderSizePixel = 0,
        }, gui)
        round(mb, 22); stroke(mb, "Accent", 1.5)
        if logoId and logoId ~= "" then
            mb.Text = ""
            new("ImageLabel", {AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(28, 28), BackgroundTransparency = 1, Image = logoId, ScaleType = Enum.ScaleType.Fit}, mb)
        end
        mb.MouseButton1Click:Connect(function() win:Toggle() end)
    end

    -- drag (clamped so at least 60px of the title bar stays reachable) and resize
    do
        local dragging, resizing, startPtr, startPos, startSize
        local function bindDrag(frame)
            frame.InputBegan:Connect(function(input)
                if isPress(input) then
                    dragging = true
                    startPtr = pointer(input)
                    startPos = Vector2.new(main.Position.X.Offset, main.Position.Y.Offset)
                end
            end)
        end
        bindDrag(titleBar); bindDrag(topBar)
        grip.InputBegan:Connect(function(input)
            if isPress(input) then
                resizing = true
                startPtr = pointer(input)
                startSize = win._size
                Library:_closePopup()
            end
        end)
        connect(UserInputService.InputChanged, function(input)
            if not isMove(input) then return end
            if dragging then
                local d = (pointer(input) - startPtr)
                local vs, ms = gui.AbsoluteSize, main.AbsoluteSize
                main.Position = UDim2.fromOffset(clamp(startPos.X + d.X, 60 - ms.X, vs.X - 60), clamp(startPos.Y + d.Y, 0, vs.Y - 40))
            elseif resizing and not win.Minimized then
                local d = (pointer(input) - startPtr) / uiScale.Scale
                local vs = gui.AbsoluteSize / uiScale.Scale
                local ns = Vector2.new(clamp(startSize.X + d.X, 480, math.max(480, vs.X - 20)), clamp(startSize.Y + d.Y, 320, math.max(320, vs.Y - 20)))
                win._size = ns
                main.Size = UDim2.fromOffset(ns.X, ns.Y)
            end
        end)
        connect(UserInputService.InputEnded, function(input)
            if isPress(input) then dragging, resizing = false, false end
        end)
    end

    --// ---------------- sidebar api ----------------
    function win:CreateCategory(name)
        self._order = self._order + 1
        local l = label(tabList, string.upper(name), 10, "SubText", Fonts.Bold)
        l.Size = UDim2.new(1, 0, 0, 26); l.LayoutOrder = self._order
        pad(l, 8, 8, 0, 0)
        return l
    end

    function win:SelectTab(tab)
        Library:_closePopup()
        for _, t in ipairs(self.Tabs) do
            local active = t == tab
            if active and self.Current ~= t then
                t.Page.Position = UDim2.fromOffset(0, 14)
                tween(t.Page, 0.35, {Position = UDim2.fromOffset(0, 0)}, Enum.EasingStyle.Quint)
            end
            t.Page.Visible = active
            tween(t.Button, 0.15, {BackgroundTransparency = active and 0.82 or 1})
            tween(t.Label, 0.15, {TextColor3 = active and Theme.Text or Theme.SubText})
            t.Bar.Visible = active
            if t.Icon then tween(t.Icon, 0.15, {ImageColor3 = active and Theme.Accent or Theme.SubText}) end
        end
        self.Current = tab
        pageTitle.Text = tab.Name
    end
    onTheme(function() if win.Current then win:SelectTab(win.Current) end end)

    function win:CreateTab(name, icon)
        self._order = self._order + 1
        local tab = setmetatable({Name = name, _count = 0, _overlay = overlay}, Tab)
        local b = new("TextButton", {
            Size = UDim2.new(1, 0, 0, 34), BackgroundTransparency = 1, Text = "", AutoButtonColor = false, BorderSizePixel = 0,
            LayoutOrder = self._order, BackgroundColor3 = T"Accent",
        }, tabList)
        round(b, 8)
        local bar = new("Frame", {Position = UDim2.fromOffset(0, 8), Size = UDim2.new(0, 3, 1, -16), BorderSizePixel = 0, Visible = false, BackgroundColor3 = T"Accent"}, b)
        round(bar, 2)
        local textX = 14
        if icon then
            tab.Icon = new("ImageLabel", {Position = UDim2.fromOffset(12, 8), Size = UDim2.fromOffset(18, 18), BackgroundTransparency = 1, Image = icon, ImageColor3 = T"SubText"}, b)
            textX = 40
        end
        local l = label(b, name, 13, "SubText", Fonts.Medium)
        l.Position = UDim2.fromOffset(textX, 0); l.Size = UDim2.new(1, -textX - 6, 1, 0)
        b.MouseEnter:Connect(function() if self.Current ~= tab then tween(b, 0.12, {BackgroundTransparency = 0.92}) end end)
        b.MouseLeave:Connect(function() if self.Current ~= tab then tween(b, 0.12, {BackgroundTransparency = 1}) end end)

        local page = new("ScrollingFrame", {
            Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0, Visible = false, ScrollBarThickness = 3,
            AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), ScrollBarImageColor3 = T"Accent",
        }, pages)
        -- padding lives on a plain Frame wrapper: UIPadding on a ScrollingFrame does not shrink scale-sized children
        local inner = new("Frame", {Size = UDim2.new(1, -3, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1}, page)
        pad(inner, 16, 14, 16, 14)
        local cols = new("Frame", {Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1}, inner)
        list(cols, 12, true)
        local function column()
            local c = new("Frame", {Size = UDim2.new(0.5, -6, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1}, cols)
            list(c, 12)
            return c
        end
        tab.Left, tab.Right = column(), column()
        tab.Button, tab.Label, tab.Bar, tab.Page = b, l, bar, page
        b.MouseButton1Click:Connect(function() self:SelectTab(tab) end)
        table.insert(self.Tabs, tab)
        if #self.Tabs == 1 then self:SelectTab(tab) end
        return tab
    end

    --// ---------------- ready-made settings tab ----------------
    function win:BuildSettingsTab(tabName, icon)
        local tab = self:CreateTab(tabName or "Settings", icon)
        local menu = tab:CreateGroup("Menu", "Left")
        local accentPicker
        local menuKey = menu:AddKeybind({Text = "Menu key", Default = win.ToggleKey, Mode = "Press", NoConfig = true})
        menuKey:OnKeyChanged(function(key) win.ToggleKey = key end)
        menu:AddDropdown({
            Text = "Theme", Values = PresetOrder, Default = "Violet", Flag = "__theme", Order = 1,
            Callback = function(name)
                Library:SetTheme(name)
                if accentPicker then accentPicker:Set(Theme.Accent, true) end
            end,
        })
        accentPicker = menu:AddColorPicker({Text = "Accent color", Default = Theme.Accent, Flag = "__accent", Order = 2, Callback = function(c) Library:SetAccent(c) end})
        menu:AddSlider({Text = "UI scale", Min = 0.7, Max = 1.4, Increment = 0.05, Default = uiScale.Scale, Flag = "__scale", Order = 3, Callback = function(x) win:SetScale(x) end})
        local wm
        menu:AddToggle({Text = "Watermark", Flag = "__watermark", Order = 4, Callback = function(on)
            if on and not wm then wm = Library:CreateWatermark(cfg.Title or "HASH") end
            if wm then wm:SetVisible(on) end
        end})
        menu:AddButton({Text = "Unload UI", Callback = function()
            Library:Dialog({
                Title = "Unload UI?", Content = "This removes the menu and every connection it made.",
                Buttons = {{Text = "Cancel"}, {Text = "Unload", Primary = true, Callback = function() Library:Unload() end}},
            })
        end})

        local cfgGroup = tab:CreateGroup("Configs", "Right")
        local nameBox = cfgGroup:AddTextbox({Text = "Config name", Placeholder = "my config", NoConfig = true})
        local drop = cfgGroup:AddDropdown({Text = "Configs", Values = Library:GetConfigs(), NoConfig = true})
        local function refresh() drop:SetValues(Library:GetConfigs()) end
        local function say(ok, msg, kind) Library:Notify({Title = "Config", Content = msg, Type = ok and (kind or "success") or "error"}) end
        cfgGroup:AddButton({Text = "Save", Callback = function()
            local name = nameBox.Value ~= "" and nameBox.Value or drop.Value
            local ok, err = Library:SaveConfig(name or "")
            say(ok, ok and ("Saved '" .. safeName(name) .. "'") or tostring(err))
            refresh()
        end})
        cfgGroup:AddButton({Text = "Load", Callback = function()
            if not drop.Value then say(false, "Pick a config first.") return end
            local ok, res = Library:LoadConfig(drop.Value)
            say(ok, ok and ("Loaded '" .. drop.Value .. "' (" .. tostring(res) .. " values)") or tostring(res))
        end})
        cfgGroup:AddButton({Text = "Delete", Callback = function()
            local name = drop.Value
            if not name then return end
            Library:Dialog({
                Title = "Delete config?", Content = "'" .. name .. "' will be removed from disk.",
                Buttons = {{Text = "Cancel"}, {Text = "Delete", Primary = true, Callback = function()
                    Library:DeleteConfig(name); drop:Set(nil, true); refresh()
                    say(true, "Deleted '" .. name .. "'", "info")
                end}},
            })
        end})
        cfgGroup:AddButton({Text = "Set as autoload", Callback = function()
            if not drop.Value then say(false, "Pick a config first.") return end
            local ok, err = Library:SetAutoload(drop.Value)
            say(ok, ok and ("Autoload: '" .. drop.Value .. "'") or tostring(err))
        end})
        cfgGroup:AddButton({Text = "Clear autoload", Callback = function()
            local ok, err = Library:SetAutoload(nil)
            say(ok, ok and "Autoload cleared" or tostring(err), "info")
        end})
        cfgGroup:AddButton({Text = "Copy config to clipboard", Callback = function()
            if not setclipboard then say(false, "Your executor has no setclipboard.") return end
            say(pcall(setclipboard, Library:ExportConfig()), "Config copied", "success")
        end})
        local importBox = cfgGroup:AddTextbox({Text = "Paste JSON", Placeholder = "{...}", NoConfig = true, OnEnterOnly = true})
        cfgGroup:AddButton({Text = "Import pasted config", Callback = function()
            local ok, res = Library:ImportConfig(importBox.Value)
            say(ok, ok and ("Imported " .. tostring(res) .. " values") or tostring(res))
        end})
        cfgGroup:AddButton({Text = "Refresh list", Callback = refresh})
        return tab
    end

    -- intro: window stays hidden until the loader finishes (or next frame if Loader = false)
    win.Visible, main.Visible, overlay.Visible = false, false, false
    local function reveal()
        if not main.Parent then return end
        win._ready = true
        win:SetVisible(true)
    end
    if cfg.Loader == false then task.defer(reveal) else Library:_runLoader(cfg, logoId, reveal) end

    return win
end

env.__HASH_LIB = Library
return Library
