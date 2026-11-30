--[[
    HASH  -  a clean, dependency-free Roblox UI library
    Version : 1.0.0
    License : MIT

    Quick start (see README.md for the full documentation):

        local Library = loadstring(game:HttpGet("https://raw.githubusercontent.com/hash-scripts/HashUI/refs/heads/main/HASH.lua"))()
        local Window  = Library:CreateWindow({ Title = "HASH", Logo = "rbxassetid://97458411821528" })
        local Tab     = Window:CreateTab("General")
        local Group   = Tab:CreateGroup("Main", "Left")
        Group:AddToggle({ Text = "Enabled", Flag = "Enabled", Callback = function(v) print(v) end })
]]

local Players          = game:GetService("Players")
local TweenService     = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local HttpService      = game:GetService("HttpService")
local RunService       = game:GetService("RunService")

local LocalPlayer = Players.LocalPlayer

local Library = {
    Version      = "1.0.0",
    Logo         = nil,    -- default logo, e.g. "rbxassetid://97458411821528"
    Flags        = {},     -- Library.Flags["MyFlag"] = current value of that element
    Elements     = {},     -- Library.Elements["MyFlag"] = the element object
    Windows      = {},
    ConfigFolder = "HASH",
    Theme = {
        Background = Color3.fromRGB(11, 9, 16),
        Sidebar    = Color3.fromRGB(19, 15, 28),
        Group      = Color3.fromRGB(22, 18, 31),
        Element    = Color3.fromRGB(35, 30, 48),
        Outline    = Color3.fromRGB(52, 44, 70),
        Accent     = Color3.fromRGB(176, 110, 255),
        Text       = Color3.fromRGB(242, 238, 250),
        SubText    = Color3.fromRGB(156, 148, 178),
        Good       = Color3.fromRGB(74, 222, 128),
        Bad        = Color3.fromRGB(248, 113, 113),
        Warn       = Color3.fromRGB(251, 191, 36),
    },
    _conns      = {},
    _accentFns  = {},
    _guis       = {},
}
local Theme = Library.Theme

--// =====================================================================
--//  helpers
--// =====================================================================
local function new(class, props, parent)
    local o = Instance.new(class)
    for k, v in pairs(props or {}) do o[k] = v end
    if parent then o.Parent = parent end
    return o
end
local function round(o, r) return new("UICorner", {CornerRadius = UDim.new(0, r)}, o) end
local function stroke(o, color, thickness, transparency)
    return new("UIStroke", {
        Color = color or Theme.Outline, Thickness = thickness or 1, Transparency = transparency or 0,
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
    local tw = TweenService:Create(o, TweenInfo.new(t or 0.15, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props)
    tw:Play()
    return tw
end
local function connect(signal, fn)
    local c = signal:Connect(fn)
    table.insert(Library._conns, c)
    return c
end
local function onAccent(fn)
    table.insert(Library._accentFns, fn)
    fn(Theme.Accent)
end
local function bindAccent(obj, prop)
    onAccent(function(c) obj[prop] = c end)
end
local function label(parent, text, size, color, font, xAlign)
    return new("TextLabel", {
        BackgroundTransparency = 1, Text = text or "", TextSize = size or 13, TextColor3 = color or Theme.Text,
        Font = font or Enum.Font.Gotham, TextXAlignment = xAlign or Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, parent)
end
local function decimalsOf(n)
    local d = tostring(n):match("%.(%d+)")
    return d and #d or 0
end
local function clamp(v, a, b) return math.max(a, math.min(b, v)) end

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
--//  config (save / load) helpers
--// =====================================================================
local function fsOk() return writefile and readfile and isfolder and makefolder end
local function cfgPath(name) return Library.ConfigFolder .. "/" .. name .. ".json" end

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
function Library:SaveConfig(name)
    if not fsOk() then return false, "Your executor has no file functions." end
    if not name or name:gsub("%s", "") == "" then return false, "Enter a config name." end
    local data = {}
    for flag, el in pairs(self.Elements) do
        if el.Serialize and not el.NoConfig then data[flag] = el:Serialize() end
    end
    local ok, err = pcall(function()
        if not isfolder(self.ConfigFolder) then makefolder(self.ConfigFolder) end
        writefile(cfgPath(name), HttpService:JSONEncode(data))
    end)
    return ok, err
end
function Library:LoadConfig(name)
    if not fsOk() then return false, "Your executor has no file functions." end
    local ok, raw = pcall(function() return readfile(cfgPath(name)) end)
    if not ok or type(raw) ~= "string" then return false, "Config not found." end
    local dec, data = pcall(function() return HttpService:JSONDecode(raw) end)
    if not dec or type(data) ~= "table" then return false, "Config file is corrupted." end
    for flag, v in pairs(data) do
        local el = self.Elements[flag]
        if el and el.Deserialize then pcall(function() el:Deserialize(v) end) end
    end
    return true
end
function Library:DeleteConfig(name)
    if not delfile then return false, "Your executor has no delfile." end
    return pcall(function() delfile(cfgPath(name)) end)
end

--// =====================================================================
--//  theme
--// =====================================================================
function Library:SetAccent(color)
    Theme.Accent = color
    for _, fn in ipairs(self._accentFns) do pcall(fn, color) end
end

--// =====================================================================
--//  notifications
--// =====================================================================
function Library:Notify(o)
    o = type(o) == "table" and o or {Content = tostring(o)}
    if not self._notifGui or not self._notifGui.Parent then
        self._notifGui = makeGui("HASH_Notify", 200)
        local holder = new("Frame", {
            Name = "Holder", AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -16, 1, -16),
            Size = UDim2.fromOffset(290, 400), BackgroundTransparency = 1,
        }, self._notifGui)
        local l = list(holder, 8)
        l.VerticalAlignment = Enum.VerticalAlignment.Bottom
        l.HorizontalAlignment = Enum.HorizontalAlignment.Right
        self._notifHolder = holder
    end
    local kind = o.Type or "info"
    local color = (kind == "success" and Theme.Good) or (kind == "error" and Theme.Bad) or (kind == "warning" and Theme.Warn) or Theme.Accent

    local card = new("CanvasGroup", {
        Size = UDim2.fromOffset(290, 0), BackgroundColor3 = Theme.Sidebar, BorderSizePixel = 0, GroupTransparency = 1, ClipsDescendants = true,
    }, self._notifHolder)
    round(card, 10); stroke(card, Theme.Outline, 1)
    local bar = new("Frame", {Size = UDim2.new(0, 3, 1, -20), Position = UDim2.fromOffset(10, 10), BackgroundColor3 = color, BorderSizePixel = 0}, card)
    round(bar, 2)
    local head = label(card, o.Title or "Notification", 14, Theme.Text, Enum.Font.GothamBold)
    head.Position = UDim2.fromOffset(24, 10); head.Size = UDim2.new(1, -36, 0, 18)
    local body = label(card, o.Content or "", 12, Theme.SubText)
    body.Position = UDim2.fromOffset(24, 30); body.Size = UDim2.new(1, -36, 0, 30)
    body.TextWrapped = true; body.TextYAlignment = Enum.TextYAlignment.Top; body.TextTruncate = Enum.TextTruncate.None

    tween(card, 0.25, {Size = UDim2.fromOffset(290, 68), GroupTransparency = 0})
    task.delay(o.Duration or 4, function()
        if not card.Parent then return end
        tween(card, 0.25, {GroupTransparency = 1, Size = UDim2.fromOffset(290, 0)})
        task.wait(0.3)
        card:Destroy()
    end)
end

--// =====================================================================
--//  unload
--// =====================================================================
function Library:Unload()
    for _, c in ipairs(self._conns) do pcall(function() c:Disconnect() end) end
    for _, g in ipairs(self._guis) do pcall(function() g:Destroy() end) end
    table.clear(self._conns); table.clear(self._guis); table.clear(self._accentFns)
    table.clear(self.Flags); table.clear(self.Elements); table.clear(self.Windows)
    self._notifGui = nil
end

--// =====================================================================
--//  element plumbing shared by every control
--// =====================================================================
local function setupElement(obj, o)
    obj.Flag = o.Flag
    obj.NoConfig = o.NoConfig
    obj._callbacks = {}
    if o.Callback then table.insert(obj._callbacks, o.Callback) end
    function obj:OnChanged(fn) table.insert(self._callbacks, fn) return self end
    function obj:_fire(v)
        if self.Flag then Library.Flags[self.Flag] = v end
        for _, cb in ipairs(self._callbacks) do task.spawn(cb, v) end
    end
    function obj:Get() return self.Value end
    if o.Flag then
        Library.Elements[o.Flag] = obj
    end
end

--// =====================================================================
--//  GROUP  (a box with a title that holds the controls)
--// =====================================================================
local Group = {}
Group.__index = Group

local function newGroup(column, name)
    local self = setmetatable({}, Group)
    local box = new("Frame", {
        Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = Theme.Group, BorderSizePixel = 0,
    }, column)
    round(box, 8); stroke(box, Theme.Outline, 1)
    local t = label(box, name, 14, Theme.Text, Enum.Font.GothamBold)
    t.Position = UDim2.fromOffset(14, 0); t.Size = UDim2.new(1, -28, 0, 36)
    local holder = new("Frame", {
        Position = UDim2.fromOffset(0, 36), Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
    }, box)
    list(holder, 9)
    pad(holder, 14, 0, 14, 14)
    self.Box, self.Holder, self.Title = box, holder, t
    return self
end

function Group:SetTitle(text) self.Title.Text = text end

local function row(group, height)
    return new("Frame", {Size = UDim2.new(1, 0, 0, height or 22), BackgroundTransparency = 1}, group.Holder)
end

-- ---------------------------------------------------------------- Label
function Group:AddLabel(text, color)
    local l = label(self.Holder, text, 12, color or Theme.SubText)
    l.Size = UDim2.new(1, 0, 0, 0); l.AutomaticSize = Enum.AutomaticSize.Y
    l.TextWrapped = true; l.TextTruncate = Enum.TextTruncate.None
    local obj = {}
    function obj:Set(t) l.Text = t end
    return obj
end

-- -------------------------------------------------------------- Divider
function Group:AddDivider()
    new("Frame", {Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = Theme.Outline, BorderSizePixel = 0}, self.Holder)
end

-- --------------------------------------------------------------- Toggle
function Group:AddToggle(o)
    o = o or {}
    local obj = {Type = "Toggle", Value = o.Default == true}
    setupElement(obj, o)
    local r = new("TextButton", {Size = UDim2.new(1, 0, 0, 22), BackgroundTransparency = 1, Text = "", AutoButtonColor = false}, self.Holder)
    local lbl = label(r, o.Text or "Toggle", 13, Theme.Text)
    lbl.Size = UDim2.new(1, -50, 1, 0)
    local sw = new("Frame", {AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.fromOffset(34, 18), BackgroundColor3 = Theme.Element, BorderSizePixel = 0}, r)
    round(sw, 9)
    local knob = new("Frame", {Position = UDim2.fromOffset(2, 2), Size = UDim2.fromOffset(14, 14), BackgroundColor3 = Color3.fromRGB(200, 200, 215), BorderSizePixel = 0}, sw)
    round(knob, 7)
    local function render(animate)
        local t = animate and 0.15 or 0
        tween(sw, t, {BackgroundColor3 = obj.Value and Theme.Accent or Theme.Element})
        tween(knob, t, {Position = obj.Value and UDim2.fromOffset(18, 2) or UDim2.fromOffset(2, 2), BackgroundColor3 = obj.Value and Color3.new(1, 1, 1) or Color3.fromRGB(200, 200, 215)})
    end
    onAccent(function() render(false) end)
    function obj:Set(v, silent)
        self.Value = v == true
        render(true)
        if not silent then self:_fire(self.Value) end
    end
    function obj:Serialize() return self.Value end
    function obj:Deserialize(v) self:Set(v == true) end
    r.MouseButton1Click:Connect(function() obj:Set(not obj.Value) end)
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
    setupElement(obj, o)
    local r = row(self, 22)
    local lbl = label(r, o.Text or "Slider", 13, Theme.Text)
    lbl.Size = UDim2.new(0.38, 0, 1, 0)
    local val = label(r, "", 12, Theme.SubText, Enum.Font.GothamMedium, Enum.TextXAlignment.Right)
    val.AnchorPoint = Vector2.new(1, 0); val.Position = UDim2.new(1, 0, 0, 0); val.Size = UDim2.fromOffset(46, 22)
    local hit = new("TextButton", {Position = UDim2.new(0.38, 0, 0, 0), Size = UDim2.new(0.62, -54, 1, 0), BackgroundTransparency = 1, Text = "", AutoButtonColor = false}, r)
    local track = new("Frame", {AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.new(1, 0, 0, 4), BackgroundColor3 = Theme.Element, BorderSizePixel = 0}, hit)
    round(track, 2)
    local fill = new("Frame", {Size = UDim2.new(0, 0, 1, 0), BorderSizePixel = 0}, track)
    round(fill, 2); bindAccent(fill, "BackgroundColor3")
    local knob = new("Frame", {AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.fromOffset(12, 12), BorderSizePixel = 0}, track)
    round(knob, 6); bindAccent(knob, "BackgroundColor3")

    local function render()
        local a = (obj.Value - min) / math.max(max - min, 1e-9)
        fill.Size = UDim2.new(a, 0, 1, 0)
        knob.Position = UDim2.new(a, 0, 0.5, 0)
        val.Text = string.format("%." .. decimals .. "f", obj.Value) .. (o.Suffix or "")
    end
    function obj:Set(v, silent)
        v = clamp(tonumber(v) or min, min, max)
        v = math.floor(v / inc + 0.5) * inc
        v = tonumber(string.format("%." .. decimals .. "f", v))
        local changed = v ~= self.Value
        self.Value = v
        render()
        if changed and not silent then self:_fire(v) end
    end
    function obj:Serialize() return self.Value end
    function obj:Deserialize(v) self:Set(v) end

    local dragging = false
    local function fromInput(input)
        local a = clamp((input.Position.X - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
        obj:Set(min + (max - min) * a)
    end
    hit.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true; fromInput(input)
        end
    end)
    connect(UserInputService.InputChanged, function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then fromInput(input) end
    end)
    connect(UserInputService.InputEnded, function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then dragging = false end
    end)
    render()
    if o.Flag then Library.Flags[o.Flag] = obj.Value end
    return obj
end

-- --------------------------------------------------------------- Button
function Group:AddButton(o)
    o = o or {}
    local obj = {Type = "Button"}
    setupElement(obj, o)
    local b = new("TextButton", {
        Size = UDim2.new(1, 0, 0, 28), BackgroundColor3 = Theme.Element, AutoButtonColor = false, BorderSizePixel = 0,
        Font = Enum.Font.GothamMedium, TextSize = 13, TextColor3 = Theme.Text, Text = o.Text or "Button",
    }, self.Holder)
    round(b, 6); local s = stroke(b, Theme.Outline, 1)
    b.MouseEnter:Connect(function() tween(b, 0.12, {BackgroundColor3 = Theme.Outline}) end)
    b.MouseLeave:Connect(function() tween(b, 0.12, {BackgroundColor3 = Theme.Element}) end)
    b.MouseButton1Click:Connect(function()
        tween(s, 0.08, {Color = Theme.Accent})
        task.delay(0.15, function() tween(s, 0.2, {Color = Theme.Outline}) end)
        obj:_fire(true)
    end)
    function obj:SetText(t) b.Text = t end
    return obj
end

-- -------------------------------------------------------------- Textbox
function Group:AddTextbox(o)
    o = o or {}
    local obj = {Type = "Textbox", Value = o.Default or ""}
    setupElement(obj, o)
    local r = row(self, 26)
    local lbl = label(r, o.Text or "Textbox", 13, Theme.Text)
    lbl.Size = UDim2.new(0.4, 0, 1, 0)
    local box = new("TextBox", {
        AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.new(0.6, -6, 0, 24),
        BackgroundColor3 = Theme.Element, BorderSizePixel = 0, Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = Theme.Text,
        PlaceholderText = o.Placeholder or "", PlaceholderColor3 = Theme.SubText, Text = obj.Value, ClearTextOnFocus = false,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, r)
    round(box, 6); local s = stroke(box, Theme.Outline, 1); pad(box, 8, 0, 8, 0)
    box.Focused:Connect(function() tween(s, 0.15, {Color = Theme.Accent}) end)
    box.FocusLost:Connect(function(enter)
        tween(s, 0.15, {Color = Theme.Outline})
        local t = box.Text
        if o.Numeric then t = tostring(tonumber(t) or "") ; box.Text = t end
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
    setupElement(obj, o)

    local wrap = new("Frame", {Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1}, self.Holder)
    list(wrap, 4)
    local r = new("Frame", {Size = UDim2.new(1, 0, 0, 26), BackgroundTransparency = 1, LayoutOrder = 1}, wrap)
    local lbl = label(r, o.Text or "Dropdown", 13, Theme.Text)
    lbl.Size = UDim2.new(0.4, 0, 1, 0)
    local btn = new("TextButton", {
        AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.new(0.6, -6, 0, 24),
        BackgroundColor3 = Theme.Element, AutoButtonColor = false, Text = "", BorderSizePixel = 0,
    }, r)
    round(btn, 6); stroke(btn, Theme.Outline, 1)
    local shown = label(btn, "None", 12, Theme.Text)
    shown.Position = UDim2.fromOffset(8, 0); shown.Size = UDim2.new(1, -26, 1, 0)
    local arrow = label(btn, "v", 11, Theme.SubText, Enum.Font.GothamBold, Enum.TextXAlignment.Center)
    arrow.AnchorPoint = Vector2.new(1, 0); arrow.Position = UDim2.new(1, -4, 0, 0); arrow.Size = UDim2.fromOffset(16, 24)

    local listFrame = new("ScrollingFrame", {
        Size = UDim2.new(1, 0, 0, 0), BackgroundColor3 = Theme.Element, BorderSizePixel = 0, Visible = false, LayoutOrder = 2,
        ScrollBarThickness = 2, AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), ScrollBarImageColor3 = Theme.Accent,
    }, wrap)
    round(listFrame, 6); stroke(listFrame, Theme.Outline, 1)
    list(listFrame, 0)
    local optionButtons = {}

    local function renderText()
        if multi then
            local names = {}
            for _, v in ipairs(obj.Values) do if obj.Value[v] then table.insert(names, v) end end
            shown.Text = #names > 0 and table.concat(names, ", ") or "None"
        else
            shown.Text = obj.Value ~= nil and tostring(obj.Value) or "None"
        end
        for name, b in pairs(optionButtons) do
            local on = multi and obj.Value[name] or (not multi and obj.Value == name)
            b.TextColor3 = on and Theme.Accent or Theme.Text
            b.Font = on and Enum.Font.GothamBold or Enum.Font.Gotham
        end
    end
    local function rebuild()
        for _, b in pairs(optionButtons) do b:Destroy() end
        table.clear(optionButtons)
        for i, name in ipairs(obj.Values) do
            local b = new("TextButton", {
                Size = UDim2.new(1, 0, 0, 24), BackgroundTransparency = 1, Text = tostring(name), Font = Enum.Font.Gotham, TextSize = 12,
                TextColor3 = Theme.Text, AutoButtonColor = false, LayoutOrder = i, TextXAlignment = Enum.TextXAlignment.Left,
            }, listFrame)
            pad(b, 8, 0, 8, 0)
            b.MouseEnter:Connect(function() b.BackgroundTransparency = 0.85 b.BackgroundColor3 = Theme.Accent end)
            b.MouseLeave:Connect(function() b.BackgroundTransparency = 1 end)
            b.MouseButton1Click:Connect(function()
                if multi then
                    obj.Value[name] = (not obj.Value[name]) or nil
                else
                    obj.Value = name
                    listFrame.Visible = false
                end
                renderText(); obj:_fire(obj.Value)
            end)
            optionButtons[name] = b
        end
        listFrame.Size = UDim2.new(1, 0, 0, math.min(#obj.Values, 6) * 24)
        renderText()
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
            for k in pairs(self.Value) do
                if not table.find(self.Values, k) then self.Value[k] = nil end
            end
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
        listFrame.Visible = not listFrame.Visible
        arrow.Text = listFrame.Visible and "^" or "v"
    end)
    listFrame:GetPropertyChangedSignal("Visible"):Connect(function() arrow.Text = listFrame.Visible and "^" or "v" end)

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
    local mode = o.Mode or "Toggle"          -- "Toggle", "Hold" or "Press"
    local obj = {Type = "Keybind", Value = o.Default or Enum.KeyCode.Unknown, State = false, Mode = mode}
    setupElement(obj, o)
    local r = row(self, 22)
    local lbl = label(r, o.Text or "Keybind", 13, Theme.Text)
    lbl.Size = UDim2.new(1, -90, 1, 0)
    local btn = new("TextButton", {
        AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.fromOffset(84, 22),
        BackgroundColor3 = Theme.Element, AutoButtonColor = false, BorderSizePixel = 0, Font = Enum.Font.GothamMedium, TextSize = 11,
        TextColor3 = Theme.SubText, Text = "",
    }, r)
    round(btn, 6); stroke(btn, Theme.Outline, 1)
    local listening = false
    obj._keyCbs = {}
    function obj:OnKeyChanged(fn) table.insert(self._keyCbs, fn) return self end
    local function keyName() return obj.Value == Enum.KeyCode.Unknown and "None" or obj.Value.Name end
    local function render() btn.Text = listening and "..." or ("[" .. keyName() .. "]") end

    function obj:Set(key, silent)
        self.Value = key or Enum.KeyCode.Unknown
        render()
    end
    function obj:Serialize() return keyName() end
    function obj:Deserialize(v)
        local ok, key = pcall(function() return Enum.KeyCode[v] end)
        self:Set(ok and key or Enum.KeyCode.Unknown)
    end
    function obj:GetState() return self.State end

    local function setState(v)
        obj.State = v
        obj:_fire(v)
    end
    btn.MouseButton1Click:Connect(function() listening = true; render() end)
    connect(UserInputService.InputBegan, function(input, processed)
        if listening then
            if input.UserInputType == Enum.UserInputType.Keyboard then
                obj.Value = (input.KeyCode == Enum.KeyCode.Escape) and Enum.KeyCode.Unknown or input.KeyCode
                listening = false; render()
                for _, cb in ipairs(obj._keyCbs) do task.spawn(cb, obj.Value) end
            end
            return
        end
        if processed or obj.Value == Enum.KeyCode.Unknown then return end
        if input.KeyCode == obj.Value then
            if mode == "Toggle" then setState(not obj.State)
            elseif mode == "Hold" then setState(true)
            else obj:_fire(true) end
        end
    end)
    connect(UserInputService.InputEnded, function(input)
        if mode == "Hold" and input.KeyCode == obj.Value and obj.State then setState(false) end
    end)
    render()
    if o.Flag then Library.Flags[o.Flag] = obj.State end
    return obj
end

-- ---------------------------------------------------------- ColorPicker
function Group:AddColorPicker(o)
    o = o or {}
    local obj = {Type = "ColorPicker", Value = o.Default or Color3.fromRGB(255, 255, 255)}
    setupElement(obj, o)
    local h, s, v = obj.Value:ToHSV()
    local r = row(self, 22)
    local lbl = label(r, o.Text or "Color", 13, Theme.Text)
    lbl.Size = UDim2.new(1, -50, 1, 0)
    local swatch = new("TextButton", {
        AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.fromOffset(34, 18),
        BackgroundColor3 = obj.Value, Text = "", AutoButtonColor = false, BorderSizePixel = 0,
    }, r)
    round(swatch, 5); stroke(swatch, Theme.Outline, 1)

    -- the popup lives in the window's overlay so it is never clipped
    local overlay = self._overlay
    local pop = new("Frame", {Size = UDim2.fromOffset(188, 186), BackgroundColor3 = Theme.Group, BorderSizePixel = 0, Visible = false, ZIndex = 60}, overlay)
    round(pop, 8); stroke(pop, Theme.Outline, 1)
    local sv = new("Frame", {Position = UDim2.fromOffset(10, 10), Size = UDim2.fromOffset(168, 110), BorderSizePixel = 0, ZIndex = 61}, pop)
    round(sv, 6)
    local white = new("Frame", {Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, ZIndex = 62}, sv)
    round(white, 6)
    new("UIGradient", {Transparency = NumberSequence.new({NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1)})}, white)
    local black = new("Frame", {Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0, ZIndex = 63}, sv)
    round(black, 6)
    new("UIGradient", {Rotation = 90, Transparency = NumberSequence.new({NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0)})}, black)
    local svCursor = new("Frame", {AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(10, 10), BackgroundTransparency = 1, ZIndex = 65}, sv)
    round(svCursor, 5); stroke(svCursor, Color3.new(1, 1, 1), 2)
    local svHit = new("TextButton", {Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", ZIndex = 66}, sv)

    local hue = new("Frame", {Position = UDim2.fromOffset(10, 128), Size = UDim2.fromOffset(168, 12), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, ZIndex = 61}, pop)
    round(hue, 6)
    new("UIGradient", {Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, Color3.fromHSV(0, 1, 1)), ColorSequenceKeypoint.new(1 / 6, Color3.fromHSV(1 / 6, 1, 1)),
        ColorSequenceKeypoint.new(2 / 6, Color3.fromHSV(2 / 6, 1, 1)), ColorSequenceKeypoint.new(3 / 6, Color3.fromHSV(3 / 6, 1, 1)),
        ColorSequenceKeypoint.new(4 / 6, Color3.fromHSV(4 / 6, 1, 1)), ColorSequenceKeypoint.new(5 / 6, Color3.fromHSV(5 / 6, 1, 1)),
        ColorSequenceKeypoint.new(1, Color3.fromHSV(1, 1, 1)),
    })}, hue)
    local hueCursor = new("Frame", {AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.fromOffset(6, 16), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, ZIndex = 64}, hue)
    round(hueCursor, 3); stroke(hueCursor, Color3.new(0, 0, 0), 1, 0.5)
    local hueHit = new("TextButton", {Size = UDim2.new(1, 0, 1, 8), Position = UDim2.fromOffset(0, -4), BackgroundTransparency = 1, Text = "", ZIndex = 66}, hue)

    local hex = new("TextBox", {
        Position = UDim2.fromOffset(10, 150), Size = UDim2.fromOffset(168, 26), BackgroundColor3 = Theme.Element, BorderSizePixel = 0,
        Font = Enum.Font.GothamMedium, TextSize = 12, TextColor3 = Theme.Text, Text = "", ClearTextOnFocus = false, ZIndex = 61,
    }, pop)
    round(hex, 6)

    local function apply(silent)
        obj.Value = Color3.fromHSV(h, s, v)
        swatch.BackgroundColor3 = obj.Value
        sv.BackgroundColor3 = Color3.fromHSV(h, 1, 1)
        svCursor.Position = UDim2.fromScale(s, 1 - v)
        hueCursor.Position = UDim2.new(h, 0, 0.5, 0)
        hex.Text = "#" .. obj.Value:ToHex():upper()
        if not silent then obj:_fire(obj.Value) end
    end
    function obj:Set(c, silent)
        h, s, v = c:ToHSV()
        apply(silent)
    end
    function obj:Serialize() return obj.Value:ToHex() end
    function obj:Deserialize(x) pcall(function() obj:Set(Color3.fromHex(x)) end) end

    local mode
    local function update(input)
        if mode == "sv" then
            s = clamp((input.Position.X - sv.AbsolutePosition.X) / sv.AbsoluteSize.X, 0, 1)
            v = 1 - clamp((input.Position.Y - sv.AbsolutePosition.Y) / sv.AbsoluteSize.Y, 0, 1)
        elseif mode == "hue" then
            h = clamp((input.Position.X - hue.AbsolutePosition.X) / hue.AbsoluteSize.X, 0, 0.999)
        end
        apply()
    end
    local function press(m) return function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then mode = m; update(input) end
    end end
    svHit.InputBegan:Connect(press("sv"))
    hueHit.InputBegan:Connect(press("hue"))
    connect(UserInputService.InputChanged, function(input)
        if mode and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then update(input) end
    end)
    connect(UserInputService.InputEnded, function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then mode = nil end
    end)
    hex.FocusLost:Connect(function()
        local ok, c = pcall(Color3.fromHex, hex.Text)
        if ok and c then obj:Set(c) else apply(true) end
    end)

    local function close() pop.Visible = false end
    swatch.MouseButton1Click:Connect(function()
        if pop.Visible then close() return end
        local sp, vs = swatch.AbsolutePosition, overlay.AbsoluteSize
        local x = clamp(sp.X + 34 - 188, 8, math.max(8, vs.X - 196))
        local y = clamp(sp.Y + 26, 8, math.max(8, vs.Y - 194))
        pop.Position = UDim2.fromOffset(x, y)
        pop.Visible = true
    end)
    connect(UserInputService.InputBegan, function(input)
        if pop.Visible and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
            local p, sz = pop.AbsolutePosition, pop.AbsoluteSize
            local m = input.Position
            local inPop = m.X >= p.X and m.X <= p.X + sz.X and m.Y >= p.Y and m.Y <= p.Y + sz.Y
            local sp, ss = swatch.AbsolutePosition, swatch.AbsoluteSize
            local inSwatch = m.X >= sp.X and m.X <= sp.X + ss.X and m.Y >= sp.Y and m.Y <= sp.Y + ss.Y
            if not inPop and not inSwatch then close() end
        end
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

function Tab:CreateGroup(name, side)
    side = side or ((self._count % 2 == 0) and "Left" or "Right")
    self._count = self._count + 1
    local g = newGroup(side == "Right" and self.Right or self.Left, name)
    g._overlay = self._overlay
    return g
end

--// =====================================================================
--//  WINDOW
--// =====================================================================
local Window = {}
Window.__index = Window

function Library:CreateWindow(cfg)
    cfg = cfg or {}
    local self = setmetatable({}, Window)
    local gui = makeGui("HASH_" .. (cfg.Title or "Window"), 100)
    local viewport = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
    local size = cfg.Size or Vector2.new(700, 440)
    if typeof(size) == "UDim2" then size = Vector2.new(size.X.Offset, size.Y.Offset) end
    size = Vector2.new(math.min(size.X, viewport.X - 20), math.min(size.Y, viewport.Y - 20))
    local SIDEBAR_W = size.X < 560 and 130 or 164

    self.Gui, self.Tabs, self.Visible, self._order = gui, {}, true, 0
    self.ToggleKey = cfg.ToggleKey or Enum.KeyCode.RightShift
    if cfg.ConfigFolder then Library.ConfigFolder = cfg.ConfigFolder end
    if cfg.Accent then Library:SetAccent(cfg.Accent) end
    table.insert(Library.Windows, self)

    local main = new("Frame", {
        Name = "Main", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(size.X, size.Y),
        BackgroundColor3 = Theme.Background, BorderSizePixel = 0, ClipsDescendants = true,
    }, gui)
    round(main, 12); stroke(main, Theme.Outline, 1)
    self.Main = main

    local overlay = new("Frame", {Name = "Overlay", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 50}, gui)
    self._overlay = overlay

    -- sidebar
    local side = new("Frame", {Size = UDim2.new(0, SIDEBAR_W, 1, 0), BackgroundColor3 = Theme.Sidebar, BorderSizePixel = 0}, main)
    local titleBar = new("Frame", {Size = UDim2.new(1, 0, 0, 58), BackgroundTransparency = 1}, side)
    local logoId = cfg.Logo or Library.Logo
    local logoBox = new("Frame", {
        Position = UDim2.fromOffset(14, 14), Size = UDim2.fromOffset(30, 30), BackgroundColor3 = Theme.Element, BorderSizePixel = 0,
    }, titleBar)
    round(logoBox, 8)
    if logoId and logoId ~= "" then
        logoBox.BackgroundTransparency = 1
        new("ImageLabel", {Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Image = logoId, ScaleType = Enum.ScaleType.Fit}, logoBox)
    else
        local g = label(logoBox, "#", 20, Theme.Accent, Enum.Font.GothamBlack, Enum.TextXAlignment.Center)
        g.Size = UDim2.fromScale(1, 1); bindAccent(g, "TextColor3")
    end
    local title = label(titleBar, cfg.Title or "HASH", 20, Theme.Text, Enum.Font.GothamBlack)
    title.Position = UDim2.fromOffset(54, 0); title.Size = UDim2.new(1, -62, 1, 0)

    local userH = (cfg.ShowUserCard == false) and 0 or 58
    local tabList = new("ScrollingFrame", {
        Position = UDim2.fromOffset(0, 58), Size = UDim2.new(1, 0, 1, -58 - userH), BackgroundTransparency = 1, BorderSizePixel = 0,
        ScrollBarThickness = 0, AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(),
    }, side)
    list(tabList, 2); pad(tabList, 8, 0, 8, 8)
    self._tabList = tabList

    if userH > 0 then
        local card = new("Frame", {AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, userH), BackgroundColor3 = Theme.Background, BorderSizePixel = 0}, side)
        local av = new("ImageLabel", {Position = UDim2.fromOffset(14, 13), Size = UDim2.fromOffset(32, 32), BackgroundColor3 = Theme.Element, BorderSizePixel = 0, Image = ""}, card)
        round(av, 16)
        task.spawn(function()
            local ok, img = pcall(function() return Players:GetUserThumbnailAsync(LocalPlayer.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size48x48) end)
            if ok and av.Parent then av.Image = img end
        end)
        local nm = label(card, LocalPlayer.DisplayName, 13, Theme.Text, Enum.Font.GothamBold)
        nm.Position = UDim2.fromOffset(54, 9); nm.Size = UDim2.new(1, -62, 0, 20)
        local sub = label(card, cfg.UserText or ("@" .. LocalPlayer.Name), 11, Theme.SubText)
        sub.Position = UDim2.fromOffset(54, 28); sub.Size = UDim2.new(1, -62, 0, 16)
    end

    -- content area
    local content = new("Frame", {Position = UDim2.fromOffset(SIDEBAR_W, 0), Size = UDim2.new(1, -SIDEBAR_W, 1, 0), BackgroundTransparency = 1}, main)
    local topBar = new("Frame", {Size = UDim2.new(1, 0, 0, 42), BackgroundTransparency = 1}, content)
    local pageTitle = label(topBar, "", 14, Theme.SubText, Enum.Font.GothamMedium)
    pageTitle.Position = UDim2.fromOffset(20, 0); pageTitle.Size = UDim2.new(1, -70, 1, 0)
    local line = new("Frame", {Position = UDim2.fromOffset(0, 41), Size = UDim2.new(1, 0, 0, 1), BorderSizePixel = 0, BackgroundTransparency = 0.55}, content)
    bindAccent(line, "BackgroundColor3")
    local closeBtn = new("TextButton", {
        AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -12, 0.5, 0), Size = UDim2.fromOffset(26, 26), BackgroundColor3 = Theme.Element,
        BackgroundTransparency = 0.4, AutoButtonColor = false, Text = "X", Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = Theme.SubText, BorderSizePixel = 0,
    }, topBar)
    round(closeBtn, 7)
    closeBtn.MouseEnter:Connect(function() tween(closeBtn, 0.12, {BackgroundColor3 = Theme.Bad, TextColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 0}) end)
    closeBtn.MouseLeave:Connect(function() tween(closeBtn, 0.12, {BackgroundColor3 = Theme.Element, TextColor3 = Theme.SubText, BackgroundTransparency = 0.4}) end)

    local pages = new("Frame", {Position = UDim2.fromOffset(0, 42), Size = UDim2.new(1, 0, 1, -42), BackgroundTransparency = 1, ClipsDescendants = true}, content)
    self._pages, self._pageTitle = pages, pageTitle

    -- visibility ------------------------------------------------------------
    function self:SetVisible(v)
        self.Visible = v
        main.Visible = v
        if not v then overlay.Visible = false else overlay.Visible = true end
    end
    function self:Toggle() self:SetVisible(not self.Visible) end
    closeBtn.MouseButton1Click:Connect(function() self:SetVisible(false) end)
    connect(UserInputService.InputBegan, function(input, processed)
        if not processed and self.ToggleKey ~= Enum.KeyCode.Unknown and input.KeyCode == self.ToggleKey then self:Toggle() end
    end)

    if cfg.MobileButton ~= false and (cfg.MobileButton == true or (UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled)) then
        local mb = new("TextButton", {
            Position = UDim2.new(0, 12, 0.5, -22), Size = UDim2.fromOffset(44, 44), BackgroundColor3 = Theme.Sidebar, Text = "#",
            Font = Enum.Font.GothamBlack, TextSize = 22, TextColor3 = Theme.Accent, AutoButtonColor = false, BorderSizePixel = 0,
        }, gui)
        round(mb, 22); stroke(mb, Theme.Accent, 1.5)
        bindAccent(mb, "TextColor3")
        if logoId and logoId ~= "" then
            mb.Text = ""
            new("ImageLabel", {
                AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(28, 28),
                BackgroundTransparency = 1, Image = logoId, ScaleType = Enum.ScaleType.Fit,
            }, mb)
        end
        mb.MouseButton1Click:Connect(function() self:Toggle() end)
    end

    -- dragging --------------------------------------------------------------
    do
        local dragging, startInput, startPos
        local function bindDrag(frame)
            frame.InputBegan:Connect(function(input)
                if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                    dragging, startInput, startPos = true, input.Position, main.Position
                    input.Changed:Connect(function() if input.UserInputState == Enum.UserInputState.End then dragging = false end end)
                end
            end)
        end
        bindDrag(titleBar); bindDrag(topBar)
        connect(UserInputService.InputChanged, function(input)
            if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
                local d = input.Position - startInput
                main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
            end
        end)
    end

    -- intro
    main.BackgroundTransparency = 1
    tween(main, 0.3, {BackgroundTransparency = 0})

    --// ---------------- sidebar API ----------------
    function self:CreateCategory(name)
        self._order = self._order + 1
        local l = label(tabList, string.upper(name), 10, Theme.SubText, Enum.Font.GothamBold)
        l.Size = UDim2.new(1, 0, 0, 26); l.LayoutOrder = self._order
        pad(l, 8, 8, 0, 0)
        return l
    end

    function self:SelectTab(tab)
        for _, t in ipairs(self.Tabs) do
            local active = t == tab
            t.Page.Visible = active
            tween(t.Button, 0.15, {BackgroundTransparency = active and 0.82 or 1})
            tween(t.Label, 0.15, {TextColor3 = active and Theme.Text or Theme.SubText})
            t.Bar.Visible = active
            if t.Icon then tween(t.Icon, 0.15, {ImageColor3 = active and Theme.Accent or Theme.SubText}) end
        end
        self.Current = tab
        pageTitle.Text = tab.Name
    end

    function self:CreateTab(name, icon)
        self._order = self._order + 1
        local tab = setmetatable({Name = name, _count = 0, _overlay = overlay}, Tab)

        local b = new("TextButton", {
            Size = UDim2.new(1, 0, 0, 34), BackgroundTransparency = 1, Text = "", AutoButtonColor = false, BorderSizePixel = 0, LayoutOrder = self._order,
        }, tabList)
        round(b, 8); bindAccent(b, "BackgroundColor3")
        local bar = new("Frame", {Position = UDim2.fromOffset(0, 8), Size = UDim2.new(0, 3, 1, -16), BorderSizePixel = 0, Visible = false}, b)
        round(bar, 2); bindAccent(bar, "BackgroundColor3")
        local textX = 14
        if icon then
            local ic = new("ImageLabel", {
                Position = UDim2.fromOffset(12, 8), Size = UDim2.fromOffset(18, 18), BackgroundTransparency = 1, Image = icon, ImageColor3 = Theme.SubText,
            }, b)
            tab.Icon = ic
            textX = 40
        end
        local l = label(b, name, 13, Theme.SubText, Enum.Font.GothamMedium)
        l.Position = UDim2.fromOffset(textX, 0); l.Size = UDim2.new(1, -textX - 6, 1, 0)
        b.MouseEnter:Connect(function() if self.Current ~= tab then tween(b, 0.12, {BackgroundTransparency = 0.92}) end end)
        b.MouseLeave:Connect(function() if self.Current ~= tab then tween(b, 0.12, {BackgroundTransparency = 1}) end end)

        local page = new("ScrollingFrame", {
            Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0, Visible = false, ScrollBarThickness = 3,
            AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), ScrollBarImageColor3 = Theme.Accent,
        }, pages)
        bindAccent(page, "ScrollBarImageColor3")
        pad(page, 16, 14, 16, 14)
        local cols = new("Frame", {Size = UDim2.new(1, -4, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1}, page)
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
    function self:BuildSettingsTab(tabName, icon)
        local tab = self:CreateTab(tabName or "Settings", icon)
        local win = self

        local menu = tab:CreateGroup("Menu", "Left")
        local menuKey = menu:AddKeybind({Text = "Menu key", Default = win.ToggleKey, Mode = "Press", NoConfig = true})
        menuKey:OnKeyChanged(function(key) win.ToggleKey = key end)
        menu:AddColorPicker({Text = "Accent color", Default = Theme.Accent, Flag = "__accent", Callback = function(c) Library:SetAccent(c) end})
        menu:AddButton({Text = "Unload UI", Callback = function() Library:Unload() end})

        local cfgGroup = tab:CreateGroup("Configs", "Right")
        local nameBox = cfgGroup:AddTextbox({Text = "Config name", Placeholder = "my config", NoConfig = true})
        local drop = cfgGroup:AddDropdown({Text = "Configs", Values = Library:GetConfigs(), NoConfig = true})
        local function refresh() drop:SetValues(Library:GetConfigs()) end
        cfgGroup:AddButton({Text = "Save", Callback = function()
            local name = nameBox.Value ~= "" and nameBox.Value or drop.Value
            local ok, err = Library:SaveConfig(name or "")
            Library:Notify({Title = "Config", Content = ok and ("Saved '" .. name .. "'") or tostring(err), Type = ok and "success" or "error"})
            refresh()
        end})
        cfgGroup:AddButton({Text = "Load", Callback = function()
            local name = drop.Value
            if not name then Library:Notify({Title = "Config", Content = "Pick a config first.", Type = "warning"}) return end
            local ok, err = Library:LoadConfig(name)
            Library:Notify({Title = "Config", Content = ok and ("Loaded '" .. name .. "'") or tostring(err), Type = ok and "success" or "error"})
        end})
        cfgGroup:AddButton({Text = "Delete", Callback = function()
            local name = drop.Value
            if not name then return end
            Library:DeleteConfig(name)
            drop:Set(nil, true)
            refresh()
            Library:Notify({Title = "Config", Content = "Deleted '" .. name .. "'", Type = "info"})
        end})
        cfgGroup:AddButton({Text = "Refresh list", Callback = refresh})
        return tab
    end

    return self
end

return Library
