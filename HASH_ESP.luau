-- Luau | HASH_ESP.luau | Roblox client, executor script context (needs Drawing for 2D ESP; chams use Highlight) | one BindToRenderStep at RenderPriority.Last (per render frame); visibility raycasts 10 Hz per entity; no other loops
--[[
    HASH ESP 1.0.0 - standalone ESP library.

    local ESP = loadstring(readfile("https://raw.githubusercontent.com/hash-scripts/HashUI/refs/heads/main/HASH_ESP.luau"))()
    ESP:Configure({
        MaxDistance = 2000, ColorMode = "Visibility",
        Box = {Style = "Corner"}, Skeleton = {Enabled = true}, Health = {Side = "Right", Text = true},
    })
    ESP:AddFlag("armor", function(plr, char)                    -- extra text line under a player
        local a = char:GetAttribute("Armor")
        if a then return "armor " .. a, Color3.fromRGB(120, 180, 255) end
    end)
    ESP:AddObject(workspace.Chest, {Text = "Chest", Color = Color3.fromRGB(255, 220, 90), MaxDistance = 600})
    ESP.Settings.Enabled = true                                 -- starts false
    ESP:Start()

    API
      ESP.Settings                 live settings table, read every frame (shape: see Settings below)
      ESP:Configure(tbl)           deep merge with type and enum validation; bad keys are warned and ignored; returns applied, ignored
      ESP:Start() / ESP:Stop()     bind or unbind the render step; Stop hides everything, entities are kept
      ESP:Unload()                 full release, idempotent; a re-run of this file unloads the previous instance
      ESP:AddObject(inst, opts)    ESP for any Model or BasePart; returns {Remove, Set, Instance}
      ESP:RemoveObject(inst)
      ESP:Override(plr, tbl)       per-player {Hide = bool, Color = Color3, Name = string, Label = string}
      ESP:ClearOverride(plr)
      ESP:AddFlag(id, fn) / ESP:RemoveFlag(id)    fn(plr, char) -> string?, Color3?
      ESP:Refresh()                clears the error back-off of every entity
      ESP.Adapter                  replace any field to support custom characters (see Adapter below)
      ESP.Rigs                     add rigs: ESP.Rigs.MyRig = {Head = "Head", Parts = {...}, Bones = {{"A", "B"}, ...}}
      ESP.Capabilities.Drawing     false means only chams work

    Object opts: Text, Color, MaxDistance, Part (root override), GetText(inst) -> string?, Hidden,
                 ShowBox, ShowName, ShowDistance, ShowTracer, ShowArrow, ShowChams (each falls back to Settings.Objects).
    Do not call Add/Remove from inside Adapter, flag or GetText callbacks of the entity being drawn; use task.defer.

    Class: scripted surface. No native memory access. Client-side reads only; nothing is written to the server.
    Coordinates: Roblox world is Y-up, right-handed, studs. Screen coordinates are viewport pixels, origin top-left,
    the same space as Drawing, Camera:WorldToViewportPoint and UserInputService:GetMouseLocation.
    Drawing.Transparency follows the common executor convention: 1 opaque, 0 invisible. Drawing.Fonts names are executor-defined.
    Roblox limits how many Highlights render at once (number not verified here). Lower Settings.MaxDistance if some chams are missing.
]]

local Players          = game:GetService("Players")
local RunService       = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace        = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer
local env = (getgenv and getgenv()) or _G

if type(env.__HASH_ESP) == "table" and type(env.__HASH_ESP.Unload) == "function" then
    pcall(env.__HASH_ESP.Unload, env.__HASH_ESP)
end

local HAS_DRAWING = pcall(function()
    local d = Drawing.new("Line")
    d.Visible = false
    d:Remove()
end)

local RENDER_NAME = "HASH_ESP_Step"
local POOL_CAP = 64
local Z_FILL, Z_OUT, Z_MAIN, Z_TEXT = 1, 2, 3, 4

--// =====================================================================
--//  settings
--// =====================================================================
local function rgb(r, g, b) return Color3.fromRGB(r, g, b) end

local Settings = {
    Enabled = false,              -- master switch, starts off
    MaxDistance = 1500,           -- studs
    DetailDistance = 400,         -- tool, flags, skeleton and head dot only inside this
    TeamMode = "Enemies",         -- Enemies | All | Team
    UseDisplayName = true,
    ColorMode = "Static",         -- Static | Team | Visibility | Health
    TextSize = 13,
    Font = "UI",                  -- UI | System | Plex | Monospace
    TextOutline = true,
    TextUsesEntityColor = true,
    VisibilityInterval = 0.1,     -- seconds between visibility raycasts per entity
    MaxFlags = 4,
    Colors = {
        Enemy = rgb(255, 70, 70), Team = rgb(80, 200, 255), Visible = rgb(80, 255, 120), Hidden = rgb(255, 80, 80),
        HealthHigh = rgb(80, 255, 120), HealthLow = rgb(255, 60, 60), Outline = Color3.new(0, 0, 0), Text = rgb(255, 255, 255),
    },
    Box      = {Enabled = true, Style = "Full", Outline = true, Thickness = 1, Fill = false, FillOpacity = 0.15, CornerLength = 0.25},  -- Style: Full | Corner | 3D
    Name     = {Enabled = true},
    Distance = {Enabled = true},
    Health   = {Enabled = true, Side = "Left", Text = false, Gradient = true},  -- Side: Left | Right | Bottom
    Tool     = {Enabled = false},
    Flags    = {Enabled = true},
    Tracer   = {Enabled = false, Origin = "Bottom", Thickness = 1},  -- Origin: Bottom | Center | Top | Mouse
    Skeleton = {Enabled = false, Thickness = 1},
    HeadDot  = {Enabled = false, Filled = false},
    Arrow    = {Enabled = false, Radius = 250, Size = 14, Filled = true},
    Chams    = {Enabled = false, FillTransparency = 0.5, OutlineTransparency = 0, DepthMode = "AlwaysOnTop", OutlineFollowsFill = false, OutlineColor = rgb(255, 255, 255), InWorkspace = false},
    -- INFERRED: Highlights parented to gethui/CoreGui render through Adornee. If chams do not show, set Chams.InWorkspace = true.
    Objects  = {Enabled = true, MaxDistance = 1000, Color = rgb(255, 220, 90), Box = true, Name = true, Distance = true, Tracer = false, Arrow = false, Chams = false},
}

local ENUMS = {
    TeamMode = {Enemies = true, All = true, Team = true},
    ColorMode = {Static = true, Team = true, Visibility = true, Health = true},
    Font = {UI = true, System = true, Plex = true, Monospace = true},
    ["Box.Style"] = {Full = true, Corner = true, ["3D"] = true},
    ["Health.Side"] = {Left = true, Right = true, Bottom = true},
    ["Tracer.Origin"] = {Bottom = true, Center = true, Top = true, Mouse = true},
    ["Chams.DepthMode"] = {AlwaysOnTop = true, Occluded = true},
}

--// =====================================================================
--//  rigs and adapter (override these for custom characters)
--// =====================================================================
local Rigs = {
    R15 = {
        Head = "Head",
        Parts = {"Head", "UpperTorso", "LowerTorso", "LeftUpperArm", "RightUpperArm", "LeftLowerArm", "RightLowerArm", "LeftHand", "RightHand", "LeftUpperLeg", "RightUpperLeg", "LeftLowerLeg", "RightLowerLeg", "LeftFoot", "RightFoot"},
        Bones = {
            {"Head", "UpperTorso"}, {"UpperTorso", "LowerTorso"},
            {"UpperTorso", "LeftUpperArm"}, {"LeftUpperArm", "LeftLowerArm"}, {"LeftLowerArm", "LeftHand"},
            {"UpperTorso", "RightUpperArm"}, {"RightUpperArm", "RightLowerArm"}, {"RightLowerArm", "RightHand"},
            {"LowerTorso", "LeftUpperLeg"}, {"LeftUpperLeg", "LeftLowerLeg"}, {"LeftLowerLeg", "LeftFoot"},
            {"LowerTorso", "RightUpperLeg"}, {"RightUpperLeg", "RightLowerLeg"}, {"RightLowerLeg", "RightFoot"},
        },
    },
    R6 = {
        Head = "Head",
        Parts = {"Head", "Torso", "Left Arm", "Right Arm", "Left Leg", "Right Leg"},
        Bones = {{"Head", "Torso"}, {"Torso", "Left Arm"}, {"Torso", "Right Arm"}, {"Torso", "Left Leg"}, {"Torso", "Right Leg"}},
    },
}

-- Inspect(char) -> alive, root, health, maxHealth, rigName. health and rigName may be nil (no bar / generic bounds).
local Adapter = {}
function Adapter.GetCharacter(plr) return plr.Character end
function Adapter.Inspect(char)
    local hum = char:FindFirstChildOfClass("Humanoid")
    if not hum then return false end
    local root = char:FindFirstChild("HumanoidRootPart")
    if not root or not root:IsA("BasePart") then root = char.PrimaryPart end
    if not root then return false end
    local rig = hum.RigType == Enum.HumanoidRigType.R15 and "R15" or "R6"
    return hum.Health > 0, root, hum.Health, hum.MaxHealth, rig
end
function Adapter.GetTool(char)
    local t = char:FindFirstChildOfClass("Tool")
    return t and t.Name or nil
end
function Adapter.GetTeam(plr) return plr.Team end
function Adapter.GetLocalTeam() return LocalPlayer.Team end
function Adapter.GetTeamColor(plr) return plr.TeamColor.Color end
function Adapter.GetName(plr, useDisplay) return useDisplay and plr.DisplayName or plr.Name end

--// =====================================================================
--//  state, registry, pool
--// =====================================================================
local ESP = {Version = "1.0.0", Settings = Settings, Rigs = Rigs, Adapter = Adapter, Capabilities = {Drawing = HAS_DRAWING}}

local State = {dead = false, bound = false, drawn = false, dirty = true, tracking = false, conns = {}, folder = nil, fontName = nil, fontValue = nil, warnedNoDrawing = false}
local players, objects, overrides, flags = {}, {}, {}, {}
local list = {}
local All, ClassOf, Pool = {}, {}, {}
local frameId = 0
local ctx = {}
local G = {x0 = 0, y0 = 0, x1 = 0, y1 = 0, w = 0, h = 0, cx = 0}
local CX, CY = {}, {}

local function clamp(v, a, b) return math.max(a, math.min(b, v)) end

local function killDrawing(d)
    All[d] = nil
    ClassOf[d] = nil
    if not pcall(function() d:Remove() end) then pcall(function() d:Destroy() end) end
end
local function acquire(class, z, filled)
    local l = Pool[class]
    local d = l and table.remove(l)
    if not d then
        d = Drawing.new(class)
        All[d] = true
        ClassOf[d] = class
    end
    d.Visible = false
    d.ZIndex = z
    if class == "Text" then d.Center = true
    elseif filled ~= nil then d.Filled = filled end
    return d
end
local function releaseDrawing(d)
    local class = ClassOf[d]
    if not class then return end
    d.Visible = false
    local l = Pool[class]
    if not l then l = {}; Pool[class] = l end
    if #l < POOL_CAP then l[#l + 1] = d else killDrawing(d) end
end

local function track(conn)
    State.conns[#State.conns + 1] = conn
    return conn
end

local function newEntity(kind, key)
    return {
        kind = kind, key = key, dead = false,
        o = {}, v = {}, u = {}, cn = {}, cs = {},
        visible = false, visT = os.clock() - math.random() * 0.1,
        root = nil, opts = nil, conn = nil,
        cham = nil, cc = {}, chamOn = false,
        errUntil = 0, warned = false,
    }
end
local function destroyEntity(e)
    e.dead = true
    for _, d in pairs(e.o) do releaseDrawing(d) end
    table.clear(e.o); table.clear(e.v); table.clear(e.u)
    if e.cham then pcall(function() e.cham:Destroy() end); e.cham = nil end
    if e.conn then pcall(function() e.conn:Disconnect() end); e.conn = nil end
    State.dirty = true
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
local function getFolder()
    if State.folder and State.folder.Parent then return State.folder end
    local f = Instance.new("Folder")
    f.Name = "HASH_ESP_Chams"
    f.Parent = Settings.Chams.InWorkspace and Workspace or getContainer()
    State.folder = f
    return f
end

--// =====================================================================
--//  drawing primitives (per entity; objects used this frame are shown, the rest swept)
--// =====================================================================
local function use(e, key, class, z, filled)
    local d = e.o[key]
    if not d then
        d = acquire(class, z, filled)
        e.o[key] = d
        e.v[key] = false
    end
    e.u[key] = frameId
    if not e.v[key] then d.Visible = true; e.v[key] = true end
    return d
end
local function sweep(e)
    for key, d in pairs(e.o) do
        if e.u[key] ~= frameId and e.v[key] then d.Visible = false; e.v[key] = false end
    end
end
local function line(e, key, ax, ay, bx, by, color, thickness, z)
    local l = use(e, key, "Line", z)
    l.From = Vector2.new(ax, ay)
    l.To = Vector2.new(bx, by)
    l.Color = color
    l.Thickness = thickness
end
local function textAt(e, key, str, x, y, color, size)
    local t = use(e, key, "Text", Z_TEXT)
    t.Text = str
    t.Size = size or Settings.TextSize
    t.Position = Vector2.new(x, y)
    t.Color = color
    t.Outline = Settings.TextOutline
    if State.fontValue ~= nil then t.Font = State.fontValue end
end
local function numStr(e, key, n, fmt)
    if e.cn[key] ~= n then e.cn[key] = n; e.cs[key] = string.format(fmt, n) end
    return e.cs[key]
end

local function hideCham(e)
    if e.chamOn then
        e.chamOn = false
        if e.cham then e.cham.Enabled = false end
    end
end
local function hideEntity(e)
    sweep(e)
    hideCham(e)
end

--// =====================================================================
--//  visibility
--// =====================================================================
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.IgnoreWater = true
pcall(function() rayParams.RespectCanCollide = true end)
local lastLocalChar
local function syncRayFilter()
    local c = LocalPlayer.Character
    if c ~= lastLocalChar then
        lastLocalChar = c
        rayParams.FilterDescendantsInstances = c and {c} or {}
    end
end
local function isVisible(camPos, part, model)
    local hit = Workspace:Raycast(camPos, part.Position - camPos, rayParams)
    return hit == nil or hit.Instance:IsDescendantOf(model)
end

--// =====================================================================
--//  geometry: local-space bounds, eight corners projected
--//  rig present: AABB of the rig's body parts in root space (accessories ignored); otherwise Model bounding box
--// =====================================================================
local function boundsFor(model, root, rigDef)
    if rigDef then
        local cf = root.CFrame
        local minV = Vector3.new(math.huge, math.huge, math.huge)
        local maxV = Vector3.new(-math.huge, -math.huge, -math.huge)
        local any = false
        for _, name in ipairs(rigDef.Parts) do
            local p = model:FindFirstChild(name)
            if p and p:IsA("BasePart") then
                local lp = cf:PointToObjectSpace(p.Position)
                local h = p.Size * 0.5
                minV = minV:Min(lp - h)
                maxV = maxV:Max(lp + h)
                any = true
            end
        end
        if any then return cf, minV, maxV end
    end
    if model:IsA("Model") then
        local ok, cf, size = pcall(model.GetBoundingBox, model)
        if ok then return cf, size * -0.5, size * 0.5 end
    elseif model:IsA("BasePart") then
        return model.CFrame, model.Size * -0.5, model.Size * 0.5
    end
    return root.CFrame, Vector3.new(-1, -1, -1), Vector3.new(1, 1, 1)
end

-- fills CX, CY (8 corners, index = bits x,y,z + 1) and G; false when any corner is at or behind the camera plane
local function projectBox(cam, cf, minV, maxV)
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
    for i = 0, 7 do
        local px = (i % 2 == 0) and minV.X or maxV.X
        local py = (math.floor(i / 2) % 2 == 0) and minV.Y or maxV.Y
        local pz = (i < 4) and minV.Z or maxV.Z
        local v = cam:WorldToViewportPoint(cf:PointToWorldSpace(Vector3.new(px, py, pz)))
        if v.Z <= 0.05 then return false end
        CX[i + 1], CY[i + 1] = v.X, v.Y
        if v.X < x0 then x0 = v.X end
        if v.X > x1 then x1 = v.X end
        if v.Y < y0 then y0 = v.Y end
        if v.Y > y1 then y1 = v.Y end
    end
    x0, y0, x1, y1 = math.floor(x0), math.floor(y0), math.floor(x1), math.floor(y1)
    G.x0, G.y0, G.x1, G.y1 = x0, y0, x1, y1
    G.w, G.h, G.cx = x1 - x0, y1 - y0, (x0 + x1) * 0.5
    return true
end

local EDGES, EDGE_KEYS = {}, {}
for i = 0, 7 do
    for _, bit in ipairs({1, 2, 4}) do
        if math.floor(i / bit) % 2 == 0 then EDGES[#EDGES + 1] = {i + 1, i + bit + 1} end
    end
end
for i = 1, #EDGES do EDGE_KEYS[i] = "e3d" .. i end
local BONE_KEYS, FLAG_KEYS = {}, {}
for i = 1, 40 do BONE_KEYS[i] = "bone" .. i end
for i = 1, 12 do FLAG_KEYS[i] = "flag" .. i end

--// =====================================================================
--//  components
--// =====================================================================
local function entityColor(e, friendly, frac)
    local S = Settings
    local C = S.Colors
    local m = S.ColorMode
    if m == "Team" and e.kind == "player" then return ESP.Adapter.GetTeamColor(e.key) end
    if m == "Visibility" then return e.visible and C.Visible or C.Hidden end
    if m == "Health" and frac then return C.HealthLow:Lerp(C.HealthHigh, frac) end
    return friendly and C.Team or C.Enemy
end

local function drawBox(e, color)
    local B, C = Settings.Box, Settings.Colors
    local th = math.max(1, B.Thickness)
    local x0, y0, x1, y1, w, h = G.x0, G.y0, G.x1, G.y1, G.w, G.h
    local style = B.Style
    if style == "3D" then
        for i = 1, #EDGES do
            local a, b = EDGES[i][1], EDGES[i][2]
            line(e, EDGE_KEYS[i], CX[a], CY[a], CX[b], CY[b], color, th, Z_MAIN)
        end
        return
    end
    if B.Fill then
        local f = use(e, "fill", "Square", Z_FILL, true)
        f.Position = Vector2.new(x0, y0); f.Size = Vector2.new(w, h)
        f.Color = color; f.Transparency = B.FillOpacity
    end
    if style == "Corner" then
        local L = math.max(3, math.min(w, h) * B.CornerLength)
        if B.Outline then
            local o = th + 2
            line(e, "o1", x0, y0, x0 + L, y0, C.Outline, o, Z_OUT); line(e, "o2", x0, y0, x0, y0 + L, C.Outline, o, Z_OUT)
            line(e, "o3", x1, y0, x1 - L, y0, C.Outline, o, Z_OUT); line(e, "o4", x1, y0, x1, y0 + L, C.Outline, o, Z_OUT)
            line(e, "o5", x0, y1, x0 + L, y1, C.Outline, o, Z_OUT); line(e, "o6", x0, y1, x0, y1 - L, C.Outline, o, Z_OUT)
            line(e, "o7", x1, y1, x1 - L, y1, C.Outline, o, Z_OUT); line(e, "o8", x1, y1, x1, y1 - L, C.Outline, o, Z_OUT)
        end
        line(e, "c1", x0, y0, x0 + L, y0, color, th, Z_MAIN); line(e, "c2", x0, y0, x0, y0 + L, color, th, Z_MAIN)
        line(e, "c3", x1, y0, x1 - L, y0, color, th, Z_MAIN); line(e, "c4", x1, y0, x1, y0 + L, color, th, Z_MAIN)
        line(e, "c5", x0, y1, x0 + L, y1, color, th, Z_MAIN); line(e, "c6", x0, y1, x0, y1 - L, color, th, Z_MAIN)
        line(e, "c7", x1, y1, x1 - L, y1, color, th, Z_MAIN); line(e, "c8", x1, y1, x1, y1 - L, color, th, Z_MAIN)
    else
        if B.Outline then
            local o = use(e, "boxO", "Square", Z_OUT, false)
            o.Position = Vector2.new(x0, y0); o.Size = Vector2.new(w, h)
            o.Color = C.Outline; o.Thickness = th + 2
        end
        local b = use(e, "box", "Square", Z_MAIN, false)
        b.Position = Vector2.new(x0, y0); b.Size = Vector2.new(w, h)
        b.Color = color; b.Thickness = th
    end
end

local function drawHealth(e, frac, hp, color)
    local S = Settings
    local H, C = S.Health, S.Colors
    local fg = H.Gradient and C.HealthLow:Lerp(C.HealthHigh, frac) or color
    local ts = S.TextSize
    local x0, y0, x1, y1, w, h = G.x0, G.y0, G.x1, G.y1, G.w, G.h
    local hpStr = H.Text and numStr(e, "hp", math.floor(hp + 0.5), "%d") or nil
    if H.Side == "Bottom" then
        local by = y1 + 4
        line(e, "hpBg", x0 - 1, by, x1 + 1, by, C.Outline, 4, Z_OUT)
        line(e, "hpFg", x0, by, x0 + w * frac, by, fg, 2, Z_MAIN)
        if hpStr then textAt(e, "hpTx", hpStr, x1 + 12, by - ts * 0.5, fg, ts - 2) end
    else
        local right = H.Side == "Right"
        local bx = right and (x1 + 5) or (x0 - 5)
        line(e, "hpBg", bx, y1 + 1, bx, y0 - 1, C.Outline, 4, Z_OUT)
        line(e, "hpFg", bx, y1, bx, y1 - h * frac, fg, 2, Z_MAIN)
        if hpStr then textAt(e, "hpTx", hpStr, right and (bx + 12) or (bx - 12), y1 - h * frac - ts * 0.5, fg, ts - 2) end
    end
end

local function drawTracer(e, color)
    local T = Settings.Tracer
    local vp = ctx.vp
    local ox, oy = vp.X * 0.5, vp.Y
    if T.Origin == "Center" then oy = vp.Y * 0.5
    elseif T.Origin == "Top" then oy = 0
    elseif T.Origin == "Mouse" then ox, oy = ctx.mouse.X, ctx.mouse.Y end
    line(e, "tracer", ox, oy, G.cx, G.y1, color, math.max(1, T.Thickness), Z_FILL)
end

local function drawArrow(e, worldPos, color)
    local A = Settings.Arrow
    local rel = ctx.camCF:PointToObjectSpace(worldPos)
    local dx, dy = rel.X, -rel.Y
    local m = math.sqrt(dx * dx + dy * dy)
    if m < 1e-4 then dx, dy, m = 0, 1, 1 end
    dx, dy = dx / m, dy / m
    local r, s = A.Radius, A.Size
    local px, py = ctx.vp.X * 0.5 + dx * r, ctx.vp.Y * 0.5 + dy * r
    local nx, ny = -dy, dx
    local t = use(e, "arrow", "Triangle", Z_TEXT, A.Filled)
    t.Filled = A.Filled
    t.PointA = Vector2.new(px + dx * s, py + dy * s)
    t.PointB = Vector2.new(px - dx * s * 0.5 + nx * s * 0.6, py - dy * s * 0.5 + ny * s * 0.6)
    t.PointC = Vector2.new(px - dx * s * 0.5 - nx * s * 0.6, py - dy * s * 0.5 - ny * s * 0.6)
    t.Color = color
end

local function drawCham(e, adornee, color, force)
    local C = Settings.Chams
    local h = e.cham
    if not h or not h.Parent then
        h = Instance.new("Highlight")
        h.Name = "HASH_Cham"
        h.Enabled = false
        h.Parent = getFolder()
        e.cham, e.cc, e.chamOn = h, {}, false
    end
    local cc = e.cc
    local function set(name, v) if cc[name] ~= v then h[name] = v; cc[name] = v end end
    set("Adornee", adornee)
    set("FillColor", color)
    set("OutlineColor", C.OutlineFollowsFill and color or C.OutlineColor)
    set("FillTransparency", C.FillTransparency)
    set("OutlineTransparency", C.OutlineTransparency)
    set("DepthMode", Enum.HighlightDepthMode[C.DepthMode] or Enum.HighlightDepthMode.AlwaysOnTop)
    if not e.chamOn then h.Enabled = true; e.chamOn = true end
end

--// =====================================================================
--//  players
--// =====================================================================
local function drawPlayerVisuals(e, plr, char, root, rigDef, hp, frac, dist, color, ov)
    local S = Settings
    local A = ESP.Adapter
    local cam = ctx.cam
    local _, rootOn = cam:WorldToViewportPoint(root.Position)
    if not rootOn then
        if S.Arrow.Enabled then drawArrow(e, root.Position, color) end
        return
    end
    local cf, minV, maxV = boundsFor(char, root, rigDef)
    if not projectBox(cam, cf, minV, maxV) then return end

    local textColor = S.TextUsesEntityColor and color or S.Colors.Text
    local ts = S.TextSize
    local detail = dist <= S.DetailDistance

    if S.Box.Enabled then drawBox(e, color) end
    if S.Name.Enabled then
        textAt(e, "name", (ov and ov.Name) or A.GetName(plr, S.UseDisplayName), G.cx, G.y0 - ts - 2, textColor)
    end
    local hasBar = S.Health.Enabled and frac ~= nil
    if hasBar then drawHealth(e, frac, hp, color) end

    local ty = G.y1 + 2 + ((hasBar and S.Health.Side == "Bottom") and 6 or 0)
    if S.Distance.Enabled then
        textAt(e, "dist", numStr(e, "dist", math.floor(dist + 0.5), "%d studs"), G.cx, ty, textColor)
        ty += ts
    end
    if detail then
        if S.Tool.Enabled then
            local tool = A.GetTool(char)
            if tool then textAt(e, "tool", tool, G.cx, ty, textColor); ty += ts end
        end
        if ov and ov.Label then textAt(e, "label", ov.Label, G.cx, ty, textColor); ty += ts end
        if S.Flags.Enabled then
            local shown = 0
            for i = 1, #flags do
                local f = flags[i]
                if not f.bad and shown < S.MaxFlags and shown < #FLAG_KEYS then
                    local ok, str, col = pcall(f.fn, plr, char)
                    if not ok then
                        f.bad = true
                        warn("[HASH ESP] flag '" .. tostring(f.id) .. "' errored and was disabled: " .. tostring(str))
                    elseif str ~= nil then
                        shown += 1
                        textAt(e, FLAG_KEYS[shown], tostring(str), G.cx, ty, col or textColor)
                        ty += ts
                    end
                end
            end
        end
    end

    if S.Tracer.Enabled then drawTracer(e, color) end

    if detail and rigDef then
        if S.Skeleton.Enabled then
            local th = math.max(1, S.Skeleton.Thickness)
            for i, pair in ipairs(rigDef.Bones) do
                local a, b = char:FindFirstChild(pair[1]), char:FindFirstChild(pair[2])
                if a and b and BONE_KEYS[i] then
                    local pa = cam:WorldToViewportPoint(a.Position)
                    local pb = cam:WorldToViewportPoint(b.Position)
                    if pa.Z > 0 and pb.Z > 0 then line(e, BONE_KEYS[i], pa.X, pa.Y, pb.X, pb.Y, color, th, Z_MAIN) end
                end
            end
        end
        if S.HeadDot.Enabled then
            local head = char:FindFirstChild(rigDef.Head)
            if head and head:IsA("BasePart") then
                local hp2, hon = cam:WorldToViewportPoint(head.Position)
                if hon then
                    local c = use(e, "head", "Circle", Z_MAIN, S.HeadDot.Filled)
                    c.Filled = S.HeadDot.Filled
                    c.NumSides = 16
                    c.Position = Vector2.new(hp2.X, hp2.Y)
                    c.Radius = math.max(2, G.h * 0.07)
                    c.Color = color
                    c.Thickness = 1
                end
            end
        end
    end
end

local function processPlayer(e)
    local S = Settings
    local plr = e.key
    local ov = overrides[plr]
    if ov and ov.Hide then return hideEntity(e) end
    local A = ESP.Adapter
    local char = A.GetCharacter(plr)
    if not char then return hideEntity(e) end
    local alive, root, hp, maxHp, rig = A.Inspect(char)
    if not alive or not root then return hideEntity(e) end

    local lt = A.GetLocalTeam()
    local friendly = lt ~= nil and A.GetTeam(plr) == lt
    local tm = S.TeamMode
    if (tm == "Enemies" and friendly) or (tm == "Team" and not friendly) then return hideEntity(e) end

    local dist = (ctx.camPos - root.Position).Magnitude
    if dist > S.MaxDistance then return hideEntity(e) end

    local rigDef = rig and Rigs[rig] or nil
    if ctx.needVis and ctx.now - e.visT >= S.VisibilityInterval then
        e.visT = ctx.now
        local head = rigDef and char:FindFirstChild(rigDef.Head) or nil
        e.visible = isVisible(ctx.camPos, (head and head:IsA("BasePart")) and head or root, char)
    end
    local frac = (hp and maxHp) and clamp(hp / math.max(maxHp, 1), 0, 1) or nil
    local color = (ov and ov.Color) or entityColor(e, friendly, frac)

    if HAS_DRAWING then drawPlayerVisuals(e, plr, char, root, rigDef, hp, frac, dist, color, ov) end
    sweep(e)
    if S.Chams.Enabled then drawCham(e, char, color) else hideCham(e) end
end

--// =====================================================================
--//  objects
--// =====================================================================
local function objectRoot(inst, o)
    if o.Part and typeof(o.Part) == "Instance" and o.Part:IsA("BasePart") then return o.Part end
    if inst:IsA("BasePart") then return inst end
    if inst:IsA("Model") then return inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart", true) end
    return nil
end
local function pick(o, key, default)
    local v = o[key]
    if v == nil then return default end
    return v
end

local function processObject(e)
    local S = Settings
    local OB = S.Objects
    local inst, o = e.key, e.opts
    if o.Hidden or not OB.Enabled or inst.Parent == nil then return hideEntity(e) end
    local root = e.root
    if not root or root.Parent == nil then
        root = objectRoot(inst, o)
        e.root = root
    end
    if not root then return hideEntity(e) end
    local dist = (ctx.camPos - root.Position).Magnitude
    if dist > (o.MaxDistance or OB.MaxDistance) then return hideEntity(e) end

    if ctx.needVis and ctx.now - e.visT >= S.VisibilityInterval then
        e.visT = ctx.now
        e.visible = isVisible(ctx.camPos, root, inst)
    end
    local color = o.Color
    if not color then
        color = (S.ColorMode == "Visibility") and (e.visible and S.Colors.Visible or S.Colors.Hidden) or OB.Color
    end

    if HAS_DRAWING then
        local cam = ctx.cam
        local _, rootOn = cam:WorldToViewportPoint(root.Position)
        if not rootOn then
            if pick(o, "ShowArrow", OB.Arrow) then drawArrow(e, root.Position, color) end
        else
            local cf, minV, maxV = boundsFor(inst, root, nil)
            if projectBox(cam, cf, minV, maxV) then
                local textColor = S.TextUsesEntityColor and color or S.Colors.Text
                local ts = S.TextSize
                if pick(o, "ShowBox", OB.Box) then drawBox(e, color) end
                if pick(o, "ShowName", OB.Name) then textAt(e, "name", o.Text or inst.Name, G.cx, G.y0 - ts - 2, textColor) end
                local ty = G.y1 + 2
                if pick(o, "ShowDistance", OB.Distance) then
                    textAt(e, "dist", numStr(e, "dist", math.floor(dist + 0.5), "%d studs"), G.cx, ty, textColor)
                    ty += ts
                end
                if o.GetText then
                    local ok, str = pcall(o.GetText, inst)
                    if ok and str ~= nil then textAt(e, "extra", tostring(str), G.cx, ty, textColor) end
                end
                if pick(o, "ShowTracer", OB.Tracer) then drawTracer(e, color) end
            end
        end
    end
    sweep(e)
    if pick(o, "ShowChams", OB.Chams) and (inst:IsA("Model") or inst:IsA("BasePart")) then drawCham(e, inst, color) else hideCham(e) end
end

--// =====================================================================
--//  render step
--// =====================================================================
local function rebuild()
    table.clear(list)
    for _, e in pairs(players) do list[#list + 1] = e end
    for _, e in pairs(objects) do list[#list + 1] = e end
    State.dirty = false
end

local function hideAll()
    frameId += 1
    for i = 1, #list do hideEntity(list[i]) end
end

local function step()
    if State.dead then return end
    local S = Settings
    if not S.Enabled then
        if State.drawn then hideAll(); State.drawn = false end
        return
    end
    local cam = Workspace.CurrentCamera
    if not cam then return end
    frameId += 1
    if State.dirty then rebuild() end
    syncRayFilter()

    if not HAS_DRAWING and not State.warnedNoDrawing then
        State.warnedNoDrawing = true
        warn("[HASH ESP] no Drawing API on this executor: only chams are available")
    end
    if State.fontName ~= S.Font then
        State.fontName = S.Font
        local ok, f = pcall(function() return Drawing.Fonts[S.Font] end)
        State.fontValue = ok and f or nil
    end

    ctx.cam, ctx.camCF, ctx.vp = cam, cam.CFrame, cam.ViewportSize
    ctx.camPos = ctx.camCF.Position
    ctx.mouse = UserInputService:GetMouseLocation()
    ctx.now = os.clock()
    ctx.needVis = S.ColorMode == "Visibility"

    for i = 1, #list do
        local e = list[i]
        if not e.dead then
            if ctx.now < e.errUntil then
                hideEntity(e)
            else
                local ok, err
                if e.kind == "player" then ok, err = pcall(processPlayer, e) else ok, err = pcall(processObject, e) end
                if not ok then
                    e.errUntil = ctx.now + 2
                    hideEntity(e)
                    if not e.warned then
                        e.warned = true
                        warn("[HASH ESP] " .. e.kind .. " '" .. tostring(e.key) .. "' errored, retrying in 2s: " .. tostring(err))
                    end
                end
            end
        end
    end
    State.drawn = true
end

--// =====================================================================
--//  public api
--// =====================================================================
local function addPlayer(plr)
    if plr == LocalPlayer or players[plr] or State.dead then return end
    players[plr] = newEntity("player", plr)
    State.dirty = true
end
local function removePlayer(plr)
    local e = players[plr]
    if e then players[plr] = nil; destroyEntity(e) end
    overrides[plr] = nil
end

local function merge(dst, src, path, counts)
    for k, v in pairs(src) do
        local p = path == "" and tostring(k) or (path .. "." .. tostring(k))
        local cur = dst[k]
        if cur == nil then
            warn("[HASH ESP] Configure: unknown key '" .. p .. "'")
            counts.ignored += 1
        elseif type(cur) == "table" and type(v) == "table" then
            merge(cur, v, p, counts)
        elseif typeof(cur) ~= typeof(v) then
            warn("[HASH ESP] Configure: '" .. p .. "' expects " .. typeof(cur) .. ", got " .. typeof(v))
            counts.ignored += 1
        elseif ENUMS[p] and not ENUMS[p][v] then
            warn("[HASH ESP] Configure: '" .. p .. "' has no option '" .. tostring(v) .. "'")
            counts.ignored += 1
        else
            dst[k] = v
            counts.applied += 1
        end
    end
end
function ESP:Configure(tbl)
    local counts = {applied = 0, ignored = 0}
    if type(tbl) ~= "table" then return 0, 0 end
    merge(Settings, tbl, "", counts)
    return counts.applied, counts.ignored
end

function ESP:Start()
    if State.dead then return false end
    if State.bound then return true end
    if not State.tracking then
        State.tracking = true
        for _, p in ipairs(Players:GetPlayers()) do addPlayer(p) end
        track(Players.PlayerAdded:Connect(addPlayer))
        track(Players.PlayerRemoving:Connect(removePlayer))
    end
    local ok, err = pcall(RunService.BindToRenderStep, RunService, RENDER_NAME, Enum.RenderPriority.Last.Value, step)
    if not ok then warn("[HASH ESP] could not bind render step: " .. tostring(err)); return false end
    State.bound = true
    return true
end

function ESP:Stop()
    if State.bound then
        pcall(RunService.UnbindFromRenderStep, RunService, RENDER_NAME)
        State.bound = false
    end
    if State.dirty then rebuild() end
    hideAll()
    State.drawn = false
end

function ESP:Unload()
    if State.dead then return end
    State.dead = true
    if State.bound then
        pcall(RunService.UnbindFromRenderStep, RunService, RENDER_NAME)
        State.bound = false
    end
    for _, c in ipairs(State.conns) do pcall(function() c:Disconnect() end) end
    table.clear(State.conns)
    for _, e in pairs(players) do destroyEntity(e) end
    for _, e in pairs(objects) do destroyEntity(e) end
    for d in pairs(All) do killDrawing(d) end
    table.clear(players); table.clear(objects); table.clear(overrides); table.clear(flags); table.clear(list); table.clear(Pool)
    if State.folder then pcall(function() State.folder:Destroy() end); State.folder = nil end
    if env.__HASH_ESP == ESP then env.__HASH_ESP = nil end
end

local function makeHandle(inst)
    local h = {Instance = inst}
    function h:Remove() ESP:RemoveObject(inst) end
    function h:Set(opts)
        local e = objects[inst]
        if e and type(opts) == "table" then
            for k, v in pairs(opts) do e.opts[k] = v end
            if opts.Part ~= nil then e.root = nil end
        end
    end
    return h
end
function ESP:AddObject(inst, opts)
    if State.dead or typeof(inst) ~= "Instance" or not (inst:IsA("Model") or inst:IsA("BasePart")) then return nil end
    opts = type(opts) == "table" and opts or {}
    local e = objects[inst]
    if e then
        for k, v in pairs(opts) do e.opts[k] = v end
        e.root = nil
        return makeHandle(inst)
    end
    e = newEntity("object", inst)
    e.opts = {}
    for k, v in pairs(opts) do e.opts[k] = v end
    e.conn = inst.Destroying:Connect(function() ESP:RemoveObject(inst) end)
    objects[inst] = e
    State.dirty = true
    return makeHandle(inst)
end
function ESP:RemoveObject(inst)
    local e = objects[inst]
    if e then objects[inst] = nil; destroyEntity(e) end
end

function ESP:Override(plr, tbl)
    if typeof(plr) ~= "Instance" or type(tbl) ~= "table" then return end
    local o = {}
    for k, v in pairs(tbl) do o[k] = v end
    overrides[plr] = o
end
function ESP:ClearOverride(plr) overrides[plr] = nil end

function ESP:AddFlag(id, fn)
    if type(fn) ~= "function" then return end
    for i = 1, #flags do
        if flags[i].id == id then flags[i] = {id = id, fn = fn}; return end
    end
    flags[#flags + 1] = {id = id, fn = fn}
end
function ESP:RemoveFlag(id)
    for i = #flags, 1, -1 do
        if flags[i].id == id then table.remove(flags, i) end
    end
end

function ESP:Refresh()
    for _, e in pairs(players) do e.errUntil = 0; e.warned = false end
    for _, e in pairs(objects) do e.errUntil = 0; e.warned = false end
    for i = 1, #flags do flags[i].bad = nil end
end

env.__HASH_ESP = ESP
return ESP
