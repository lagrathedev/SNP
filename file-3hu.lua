--[[  SAP ENGINE v7 — SETTLE-BEFORE-FIRE + AUTO-LEARN
      Place: 133151378618377

      v7:
        * Fires only AFTER the teleport pin finishes and Running state is
          restored (v6 fired mid-pin in Physics state -> server rejected)
        * Lands on the PackHomeCFrame attribute
        * Stage parsed from the StageN ancestor folder (was reading garbage)
        * Auto-learn: if the prompt fails twice, it brute-forces Request
          namespaces with model and PackId, caches the winner, uses it after
        * Reports whether the prompt even triggers client-side
]]

local Players, ReplicatedStorage, Workspace = game:GetService("Players"), game:GetService("ReplicatedStorage"), game:GetService("Workspace")
local RunService, VirtualUser, VIM, UserInput = game:GetService("RunService"), game:GetService("VirtualUser"), game:GetService("VirtualInputManager"), game:GetService("UserInputService")
local PPS = game:GetService("ProximityPromptService")
local LP = Players.LocalPlayer

local CFG = {
    MinStage = 0, Mode = "HIGH", AutoSteal = false, AntiAfk = true,
    Speed = 60, SpeedOn = false, TeleportHold = 0.3, Settle = 0.2, Cooldown = 0.2,
    AutoLearn = true, RehitSecs = 15,
}
local Learned = nil   -- {remote, ns, argKind}

--------------------------------------------------------------------
-- UI
--------------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "SAPv7"; gui.ResetOnSpawn = false; gui.IgnoreGuiInset = true
gui.Parent = (gethui and gethui()) or LP:WaitForChild("PlayerGui")

local main = Instance.new("Frame")
main.Size = UDim2.fromOffset(252, 356); main.Position = UDim2.new(0, 12, 0, 50)
main.BackgroundColor3 = Color3.fromRGB(16, 16, 20); main.BorderSizePixel = 0
main.Parent = gui
Instance.new("UICorner", main).CornerRadius = UDim.new(0, 10)

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -34, 0, 20); title.Position = UDim2.fromOffset(10, 4)
title.BackgroundTransparency = 1; title.Font = Enum.Font.GothamBold
title.TextSize = 12; title.TextXAlignment = Enum.TextXAlignment.Left
title.TextColor3 = Color3.fromRGB(235, 235, 245); title.Text = "SAP v7"
title.Parent = main

local close = Instance.new("TextButton")
close.Size = UDim2.fromOffset(22, 18); close.Position = UDim2.new(1, -28, 0, 4)
close.BackgroundColor3 = Color3.fromRGB(34, 34, 42); close.BorderSizePixel = 0
close.Font = Enum.Font.GothamBold; close.TextSize = 11
close.TextColor3 = Color3.fromRGB(220, 220, 230); close.Text = "x"
close.Parent = main
Instance.new("UICorner", close).CornerRadius = UDim.new(0, 5)
close.MouseButton1Click:Connect(function() main.Visible = false end)

local dbg = Instance.new("TextLabel")
dbg.Size = UDim2.new(1, -16, 0, 126); dbg.Position = UDim2.fromOffset(8, 26)
dbg.BackgroundTransparency = 1; dbg.Font = Enum.Font.Code
dbg.TextSize = 9; dbg.TextWrapped = true
dbg.TextXAlignment = Enum.TextXAlignment.Left; dbg.TextYAlignment = Enum.TextYAlignment.Top
dbg.TextColor3 = Color3.fromRGB(140, 220, 160); dbg.Text = "booting..."
dbg.Parent = main

local function report(m) print("[SAP]", m); dbg.TextColor3 = Color3.fromRGB(140, 220, 160); dbg.Text = tostring(m) end
local function fail(m) print("[SAP][ERR]", m); dbg.TextColor3 = Color3.fromRGB(255, 130, 130); dbg.Text = "ERR: " .. tostring(m) end

local function mkBtn(label, x, y, w, h, color, fn)
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(w, -4, 0, h); b.Position = UDim2.new(x, 4, 0, y)
    b.BackgroundColor3 = color; b.BorderSizePixel = 0
    b.Font = Enum.Font.GothamBold; b.TextSize = 10
    b.TextColor3 = Color3.fromRGB(235, 235, 245); b.Text = label
    b.Parent = main
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 6)
    b.MouseButton1Click:Connect(function() local ok, e = pcall(fn); if not ok then fail(e) end end)
    return b
end

local autoBtn = mkBtn("AUTO OFF", 0.5, 156, 0.5, 38, Color3.fromRGB(44, 46, 60), function()
    CFG.AutoSteal = not CFG.AutoSteal
    autoBtn.Text = CFG.AutoSteal and "AUTO ON" or "AUTO OFF"
    autoBtn.BackgroundColor3 = CFG.AutoSteal and Color3.fromRGB(38, 90, 58) or Color3.fromRGB(44, 46, 60)
end)
mkBtn("STEAL", 0, 156, 0.5, 38, Color3.fromRGB(52, 108, 70), function() steal() end)
mkBtn("PROBE", 0, 198, 0.34, 26, Color3.fromRGB(40, 42, 54), function() probe() end)
mkBtn("LEARN", 0.34, 198, 0.33, 26, Color3.fromRGB(60, 52, 90), function() learn() end)
mkBtn("PLACE", 0.67, 198, 0.33, 26, Color3.fromRGB(40, 42, 54), function() placeCarried() end)
mkBtn("SELL", 0, 228, 0.5, 26, Color3.fromRGB(40, 42, 54), function()
    report(callRemote("sell") and "sell sent" or "no sell remote")
end)
mkBtn("SPEED", 0.5, 228, 0.5, 26, Color3.fromRGB(40, 42, 54), function()
    CFG.SpeedOn = not CFG.SpeedOn
    local h = hum(); if h then h.WalkSpeed = CFG.SpeedOn and CFG.Speed or 16 end
end)
mkBtn("ANTI-AFK", 0, 258, 1, 24, Color3.fromRGB(40, 42, 54), function()
    CFG.AntiAfk = not CFG.AntiAfk; report("anti-afk " .. (CFG.AntiAfk and "on" or "off"))
end)

local infoLbl = Instance.new("TextLabel")
infoLbl.Size = UDim2.new(1, -16, 0, 40); infoLbl.Position = UDim2.fromOffset(8, 288)
infoLbl.BackgroundTransparency = 1; infoLbl.Font = Enum.Font.Code
infoLbl.TextSize = 9; infoLbl.TextXAlignment = Enum.TextXAlignment.Left
infoLbl.TextYAlignment = Enum.TextYAlignment.Top; infoLbl.TextWrapped = true
infoLbl.TextColor3 = Color3.fromRGB(150, 150, 165); infoLbl.Text = "carry: ?  learned: none"
infoLbl.Parent = main

--------------------------------------------------------------------
-- CHAR
--------------------------------------------------------------------
local function getChar()
    local c = LP.Character
    if c and c:FindFirstChild("HumanoidRootPart") and c:FindFirstChildOfClass("Humanoid") then return c end
end
local function root() local c = getChar(); return c and c:FindFirstChild("HumanoidRootPart") end
local function hum() local c = getChar(); return c and c:FindFirstChildOfClass("Humanoid") end

local function carrying()
    local c = getChar(); if not c then return false end
    for _, d in ipairs(c:GetDescendants()) do
        local n = d.Name:lower()
        if n:find("pack") or n:find("carry") or n:find("hold") then return true end
    end
    for _, k in ipairs({"Carrying","HasPack","Holding"}) do
        if c:GetAttribute(k) then return true end
    end
    return false
end

-- blocking teleport: returns only after pin ends + state restored
local function teleportBlocking(pos)
    local hrp, h = root(), hum()
    if not hrp then return false end
    hrp.AssemblyLinearVelocity = Vector3.zero
    hrp.AssemblyAngularVelocity = Vector3.zero
    if h then h:ChangeState(Enum.HumanoidStateType.Physics) end
    local target = CFrame.new(pos + Vector3.new(0, 2.5, 0))
    local t0 = os.clock()
    while os.clock() - t0 < CFG.TeleportHold do
        if not hrp.Parent then return false end
        hrp.CFrame = target
        RunService.RenderStepped:Wait()
    end
    if h and h.Parent then h:ChangeState(Enum.HumanoidStateType.Running) end
    task.wait(CFG.Settle)
    return true
end

--------------------------------------------------------------------
-- REMOTES
--------------------------------------------------------------------
local function remoteFolder()
    for _, n in ipairs({"Remotes","RemoteEvents","RemoteFunctions","Net"}) do
        local f = ReplicatedStorage:FindFirstChild(n, true); if f then return f end
    end
end
local function invoke(inst, args)
    return pcall(function()
        if inst:IsA("RemoteFunction") then return inst:InvokeServer(unpack(args))
        else inst:FireServer(unpack(args)) end
    end)
end
local function callRemote(kw, ...)
    local f = remoteFolder(); if not f then return false end
    local a = {...}
    for _, i in ipairs(f:GetDescendants()) do
        if (i:IsA("RemoteEvent") or i:IsA("RemoteFunction")) and i.Name:lower():find(kw, 1, true) then
            return invoke(i, a)
        end
    end
    return false
end

--------------------------------------------------------------------
-- INDEX
--------------------------------------------------------------------
local Packs, Recent = {}, {}

local function stageOf(model)
    local m = model
    for _ = 1, 6 do
        if not m or m == Workspace then break end
        local n = tonumber(m.Name:match("^[Ss]tage%s*(%d+)$"))
        if n then return n end
        m = m.Parent
    end
    local a = model:GetAttribute("Stage")
    if type(a) == "number" then return a end
    return 0
end

local function ownerOf(model)
    local m = model
    for _ = 1, 6 do
        if not m or m == Workspace then break end
        for _, k in ipairs({"Owner","OwnerName","Player","PlayerName","UserId","OwnerId"}) do
            local v = m:GetAttribute(k); if v ~= nil then return tostring(v) end
            local c = m:FindFirstChild(k); if c and c:IsA("ValueBase") then return tostring(c.Value) end
        end
        m = m.Parent
    end
end
local function isMine(model)
    local o = ownerOf(model); if not o then return false end
    o = o:lower()
    return o == LP.Name:lower() or o == tostring(LP.UserId)
end
local function promptOf(m) return m:FindFirstChildWhichIsA("ProximityPrompt", true) end

local function indexModel(model)
    if not model:IsA("Model") then return end
    local p = promptOf(model); if not p then return end
    for _, e in ipairs(Packs) do if e.model == model then return end end
    local ok, cf = pcall(function() return model:GetPivot() end)
    if not ok or not cf then return end
    local home = model:GetAttribute("PackHomeCFrame")
    table.insert(Packs, {
        prompt = p, model = model, cf = cf, home = home,
        packId = model:GetAttribute("PackId"),
        action = (p.ActionText or ""):lower(), mine = isMine(model), stage = stageOf(model),
    })
end

local function rebuild()
    Packs = {}
    local g = Workspace:FindFirstChild("Game")
    local folder = g and g:FindFirstChild("Packs")
    if folder then
        for _, d in ipairs(folder:GetDescendants()) do
            if d:IsA("Model") and promptOf(d) then indexModel(d) end
        end
    else
        for _, d in ipairs(Workspace:GetDescendants()) do
            if d:IsA("ProximityPrompt") then
                local m = d.Parent
                while m and not m:IsA("Model") do m = m.Parent end
                if m then indexModel(m) end
            end
        end
    end
end

local function maxStage()
    local mx = 0
    for _, e in ipairs(Packs) do if e.stage > mx then mx = e.stage end end
    return mx
end

local function ranked()
    local hrp = root(); if not hrp then return {} end
    local here = hrp.Position
    local out = {}
    for _, e in ipairs(Packs) do
        local wanted = e.action:find("steal") or (not e.mine and #Packs < 3)
        if wanted and e.stage >= CFG.MinStage and e.prompt and e.prompt.Parent then
            local r = Recent[e.model]
            table.insert(out, {e = e, d = (here - e.cf.Position).Magnitude, fresh = not r or (os.clock() - r) > CFG.RehitSecs})
        end
    end
    table.sort(out, function(a, b)
        if a.fresh ~= b.fresh then return a.fresh end
        if CFG.Mode == "HIGH" and a.e.stage ~= b.e.stage then return a.e.stage > b.e.stage end
        return a.d < b.d
    end)
    return out
end

--------------------------------------------------------------------
-- FIRE
--------------------------------------------------------------------
local firedFlag = false
PPS.PromptTriggered:Connect(function() firedFlag = true end)

local function prep(p)
    pcall(function()
        p.RequiresLineOfSight = false
        p.HoldDuration = 0
        p.Exclusivity = Enum.ProximityPromptExclusivity.AlwaysShow
        p.ClickablePrompt = true
    end)
end

local function firePrompt(p)
    firedFlag = false
    if pcall(function() p:InputHoldBegin(); task.wait(0.08); p:InputHoldEnd() end) then end
    task.wait(0.12)
    if firedFlag then return "promptTriggered" end
    if fireproximityprompt and pcall(fireproximityprompt, p) then
        task.wait(0.12)
        if firedFlag then return "fpp" end
    end
    pcall(function()
        VIM:SendKeyEvent(true, Enum.KeyCode.E, false, game); task.wait(0.1)
        VIM:SendKeyEvent(false, Enum.KeyCode.E, false, game)
    end)
    task.wait(0.12)
    if firedFlag then return "keyE" end
    return "noTrigger"
end

local function useLearned(e)
    if not (Learned and Learned.remote and Learned.remote.Parent) then return false end
    local args
    if Learned.argKind == "model" then args = {Learned.ns, e.model}
    elseif Learned.argKind == "packId" then args = {Learned.ns, e.packId}
    elseif Learned.argKind == "modelOnly" then args = {e.model}
    else args = {e.packId} end
    invoke(Learned.remote, args)
    task.wait(0.3)
    return true
end

--------------------------------------------------------------------
-- STEAL
--------------------------------------------------------------------
local busy = false

local function attempt(e)
    local beforeParent = e.model.Parent
    local landing = e.home and Vector3.new(e.home.X, e.home.Y, e.home.Z) or e.cf.Position
    local look = e.cf.LookVector
    if look.Magnitude < 0.1 then look = Vector3.new(0, 0, 1) end
    landing = landing + look.Unit * 3

    teleportBlocking(landing)
    prep(e.prompt)
    RunService.RenderStepped:Wait()

    if Learned then
        useLearned(e)
        if e.model.Parent ~= beforeParent or isMine(e.model) then return true, "learned" end
    end

    for _ = 1, 2 do
        local tier = firePrompt(e.prompt)
        task.wait(CFG.Cooldown)
        if e.model.Parent ~= beforeParent or isMine(e.model) then return true, tier end
    end
    return false, "noTrigger"
end

function steal()
    if busy then return end
    busy = true
    if carrying() then busy = false; return report("carrying — PLACE first") end
    if #Packs == 0 then rebuild() end
    local list = ranked()
    if #list == 0 then busy = false; return report("no stealable target") end

    report(("target st%d %.0f studs"):format(list[1].e.stage, list[1].d))
    local n = 0
    for _, entry in ipairs(list) do
        n = n + 1
        local ok, tier = attempt(entry.e)
        if ok then
            Recent[entry.e.model] = os.clock()
            busy = false
            return report("STOLEN via " .. tostring(tier))
        end
        if n >= 2 then break end
    end
    busy = false
    if CFG.AutoLearn and not Learned then learn() else report("failed — prompt not triggering") end
end

--------------------------------------------------------------------
-- LEARN (Request namespace brute)
--------------------------------------------------------------------
local NS = {"StealPack","Steal","PackSteal","TakePack","GrabPack","OpenPack","Open","Pack","RequestSteal"}
local ARGKINDS = {"model","packId","modelOnly","packIdOnly"}

function learn()
    if busy then return end
    busy = true
    local list = ranked()
    if #list == 0 then busy = false; return report("no target to learn on") end
    local e = list[1].e

    local landing = e.home and Vector3.new(e.home.X, e.home.Y, e.home.Z) or e.cf.Position
    teleportBlocking(landing)
    prep(e.prompt)

    local f = remoteFolder()
    local req = f and (f:FindFirstChild("Request") or f:FindFirstChild("Invoke"))
    if not req then
        busy = false
        return report("no Request/Invoke remote — names: " .. table.concat((function()
            local t = {} for _, c in ipairs(f and f:GetChildren() or {}) do if #t < 12 then table.insert(t, c.Name) end end
            return t
        end)(), ","))
    end

    local before = e.model.Parent
    local tried = {}
    for _, ns in ipairs(NS) do
        for _, kind in ipairs(ARGKINDS) do
            local args
            if kind == "model" then args = {ns, e.model}
            elseif kind == "packId" then args = {ns, e.packId}
            elseif kind == "modelOnly" then args = {e.model}
            else args = {e.packId} end
            invoke(req, args)
            task.wait(0.22)
            if e.model.Parent ~= before or isMine(e.model) then
                Learned = {remote = req, ns = ns, argKind = kind}
                busy = false
                return report(("LEARNED %s/%s/%s"):format(req.Name, ns, kind))
            end
            table.insert(tried, ns .. "/" .. kind)
        end
    end
    busy = false
    report(("learn failed %d combos"):format(#tried))
end

--------------------------------------------------------------------
-- PLACE
--------------------------------------------------------------------
function placeCarried()
    if not carrying() then return report("not carrying") end
    local hrp = root(); if not hrp then return end
    local best, bd
    for _, e in ipairs(Packs) do
        if e.mine then
            local d = (hrp.Position - e.cf.Position).Magnitude
            if not bd or d < bd then best, bd = e, d end
        end
    end
    if not best then return report("no own-base prompt found") end
    teleportBlocking(best.cf.Position + best.cf.LookVector * 3)
    prep(best.prompt)
    firePrompt(best.prompt)
    report("place attempted")
end

--------------------------------------------------------------------
-- PROBE
--------------------------------------------------------------------
function probe()
    rebuild()
    local lines = {
        "carry: " .. tostring(carrying()),
        "indexed: " .. #Packs .. " max st " .. maxStage(),
        "learned: " .. (Learned and (Learned.ns .. "/" .. Learned.argKind) or "none"),
    }
    for i, entry in ipairs(ranked()) do
        if i > 5 then break end
        table.insert(lines, (" [%d] st%d %.0fs %s"):format(i, entry.e.stage, entry.d, entry.e.model.Name))
    end
    report(table.concat(lines, "\n"))
end

--------------------------------------------------------------------
-- INIT
--------------------------------------------------------------------
pcall(function()
    rebuild()
    report(("ready — %d packs, max st %d"):format(#Packs, maxStage()))
    task.spawn(function()
        while gui.Parent do
            task.wait(0.3)
            if CFG.AutoSteal then steal() else task.wait(0.2) end
        end
    end)
    task.spawn(function()
        while gui.Parent do
            task.wait(1)
            infoLbl.Text = ("carry: %s  learned: %s"):format(
                tostring(carrying()), Learned and (Learned.ns .. "/" .. Learned.argKind) or "none")
        end
    end)
    LP.Idled:Connect(function()
        if CFG.AntiAfk then VirtualUser:CaptureController(); VirtualUser:ClickButton2(Vector2.new()) end
    end)
end)

local function drag(frame, handle)
    local on, s0, p0
    handle.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
            on, s0, p0 = true, i.Position, frame.Position
        end
    end)
    UserInput.InputChanged:Connect(function(i)
        if on and (i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseMovement) then
            local d = i.Position - s0
            frame.Position = UDim2.new(p0.X.Scale, p0.X.Offset + d.X, p0.Y.Scale, p0.Y.Offset + d.Y)
        end
    end)
    UserInput.InputEnded:Connect(function() on = false end)
end
drag(main, title)
