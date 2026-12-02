if getgenv().AutoCult and getgenv().AutoCult.stop then
    pcall(getgenv().AutoCult.stop)
end
if not game:IsLoaded() then game.Loaded:Wait() end

local Players = game:GetService("Players")
local RS = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local VIM = game:GetService("VirtualInputManager")
local inset = game:GetService("GuiService"):GetGuiInset()
local lp = Players.LocalPlayer
local pg = lp:WaitForChild("PlayerGui")

local KATA = {"breakthrough"} -- tambah teks tombol lain kalau perlu (huruf kecil)

local S = {alive = true, bt = false, orb = false, mote = false, trial = false}
getgenv().AutoCult = S

-- ===== PANEL =====
local gui = Instance.new("ScreenGui")
gui.Name = "AutoCultUI"
gui.ResetOnSpawn = false
pcall(function()
    gui.Parent = (gethui and gethui()) or game:GetService("CoreGui")
end)
if not gui.Parent then gui.Parent = pg end

local frame = Instance.new("Frame")
frame.Size = UDim2.fromOffset(170, 215)
frame.Position = UDim2.new(0, 20, 0.3, 0)
frame.BackgroundColor3 = Color3.fromRGB(25, 25, 30)
frame.BorderSizePixel = 0
frame.ClipsDescendants = true
frame.Parent = gui
Instance.new("UICorner", frame)

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -64, 0, 30)
title.BackgroundTransparency = 1
title.Text = "  Auto Kultivasi"
title.TextXAlignment = Enum.TextXAlignment.Left
title.Font = Enum.Font.GothamBold
title.TextSize = 14
title.TextColor3 = Color3.new(1, 1, 1)
title.Active = true
title.Parent = frame

local body = Instance.new("Frame")
body.Size = UDim2.new(1, 0, 1, -30)
body.Position = UDim2.fromOffset(0, 30)
body.BackgroundTransparency = 1
body.Parent = frame

local function kecil(teks, x, fn)
    local b = Instance.new("TextButton")
    b.Size = UDim2.fromOffset(26, 22)
    b.Position = UDim2.new(1, x, 0, 4)
    b.Text = teks
    b.Font = Enum.Font.GothamBold
    b.TextSize = 14
    b.TextColor3 = Color3.new(1, 1, 1)
    b.BackgroundColor3 = Color3.fromRGB(60, 60, 70)
    b.Parent = frame
    Instance.new("UICorner", b)
    b.MouseButton1Click:Connect(fn)
end

local refs = {}
local function tombol(teks, key, y)
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(1, -16, 0, 32)
    b.Position = UDim2.fromOffset(8, y)
    b.Font = Enum.Font.GothamBold
    b.TextSize = 14
    b.TextColor3 = Color3.new(1, 1, 1)
    b.Parent = body
    Instance.new("UICorner", b)
    local function ref()
        b.Text = teks .. ": " .. (S[key] and "ON" or "OFF")
        b.BackgroundColor3 = S[key] and Color3.fromRGB(46, 160, 67) or Color3.fromRGB(170, 50, 50)
    end
    ref()
    refs[#refs + 1] = ref
    b.MouseButton1Click:Connect(function() S[key] = not S[key]; ref() end)
end

tombol("Breakthrough", "bt", 4)
tombol("Orb", "orb", 40)
tombol("Qi Mote", "mote", 76)
tombol("Minigame", "trial", 112)

local semua = Instance.new("TextButton")
semua.Size = UDim2.new(1, -16, 0, 28)
semua.Position = UDim2.fromOffset(8, 150)
semua.Text = "Semua ON / OFF"
semua.Font = Enum.Font.Gotham
semua.TextSize = 13
semua.TextColor3 = Color3.new(1, 1, 1)
semua.BackgroundColor3 = Color3.fromRGB(60, 60, 70)
semua.Parent = body
Instance.new("UICorner", semua)
semua.MouseButton1Click:Connect(function()
    local nyala = not (S.bt and S.orb and S.mote and S.trial)
    S.bt, S.orb, S.mote, S.trial = nyala, nyala, nyala, nyala
    for _, r in ipairs(refs) do r() end
end)

local kecilin = false
kecil("-", -62, function()
    kecilin = not kecilin
    frame.Size = kecilin and UDim2.fromOffset(170, 30) or UDim2.fromOffset(170, 215)
end)
kecil("X", -32, function() S.stop() end)

-- geser panel
local drag, dStart, fStart
title.InputBegan:Connect(function(i)
    if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
        drag, dStart, fStart = true, i.Position, frame.Position
        i.Changed:Connect(function()
            if i.UserInputState == Enum.UserInputState.End then drag = false end
        end)
    end
end)
local dragConn = UIS.InputChanged:Connect(function(i)
    if drag and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
        local d = i.Position - dStart
        frame.Position = UDim2.new(fStart.X.Scale, fStart.X.Offset + d.X, fStart.Y.Scale, fStart.Y.Offset + d.Y)
    end
end)

-- ===== UTIL =====
local function nampak(o)
    while o and o ~= pg do
        if o:IsA("GuiObject") and not o.Visible then return false end
        if o:IsA("ScreenGui") and not o.Enabled then return false end
        o = o.Parent
    end
    return true
end

local function klik(b)
    pcall(function() firesignal(b.MouseButton1Click) end)
    pcall(function() firesignal(b.Activated) end)
end

local function klikPosisi(o)
    local p = o.AbsolutePosition + o.AbsoluteSize / 2
    local x, y = p.X + inset.X, p.Y + inset.Y
    VIM:SendMouseButtonEvent(x, y, 0, true, game, 0)
    VIM:SendMouseButtonEvent(x, y, 0, false, game, 0)
end

local function cocok(t)
    t = t:lower()
    for _, k in ipairs(KATA) do
        if t:find(k, 1, true) then return true end
    end
end

-- anti kick AFK
S.idle = lp.Idled:Connect(function()
    local vu = game:GetService("VirtualUser")
    vu:CaptureController()
    vu:ClickButton2(Vector2.new())
end)

S.stop = function()
    S.alive = false
    if S.idle then S.idle:Disconnect() end
    dragConn:Disconnect()
    pcall(function() gui:Destroy() end)
end

-- ===== FITUR =====
-- Breakthrough
task.spawn(function()
    while S.alive do
        task.wait(0.5)
        if S.bt then
            for _, o in ipairs(pg:GetDescendants()) do
                if o:IsA("TextButton") and cocok(o.Text) and nampak(o) and not o:IsDescendantOf(gui) then
                    klik(o)
                end
            end
        end
    end
end)

-- Orb
task.spawn(function()
    while S.alive do
        task.wait(0.2)
        if S.orb then
            local g = pg:FindFirstChild("CultivationOrbGui")
            if g then
                for _, o in ipairs(g:GetDescendants()) do
                    if o.Name == "OrbBtn" and o:IsA("GuiButton") and nampak(o) then
                        klik(o)
                    end
                end
            end
        end
    end
end)

-- Qi Mote
task.spawn(function()
    while S.alive do
        task.wait(0.3)
        if S.mote then
            for _, o in ipairs(pg:GetDescendants()) do
                if o.Name == "Core" and o:IsA("ImageLabel") and nampak(o)
                    and o:GetFullName():find("Mote") then
                    if o.Parent:IsA("GuiButton") then
                        klik(o.Parent)
                    else
                        klikPosisi(o)
                    end
                end
            end
        end
    end
end)

-- Minigame timing (realm + body)
local sudah = setmetatable({}, {__mode = "k"})
local conn
conn = RS.RenderStepped:Connect(function()
    if not S.alive then conn:Disconnect() return end
    if not S.trial then return end
    for _, mg in ipairs(pg:GetChildren()) do
        if mg:IsA("ScreenGui") and mg:FindFirstChild("TrialHeader") then
            for _, p in ipairs(mg:GetChildren()) do
                if p.Name:sub(1, 6) == "Prompt" and not sudah[p] then
                    local ring = p:FindFirstChild("Ring")
                    local seal = p:FindFirstChild("Seal")
                    local tap = seal and seal:FindFirstChild("Tap")
                    if ring and tap then
                        local skala = math.max(p.AbsoluteSize.X / 260, 0.01)
                        if ring.AbsoluteSize.X / skala <= 100 then
                            sudah[p] = true
                            pcall(function() firesignal(tap.MouseButton1Click) end)
                        end
                    end
                end
            end
        end
    end
end)