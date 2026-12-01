--[[
    SAP ENGINE v2 — MOBILE, SELF-DIAGNOSING
    Place: 133151378618377

    v2 changes:
      * Everything wrapped so a failure shows on screen instead of dying quiet
      * Packs located via candidate containers (Packs / SpawnedPacks / PackStorage
        / Workspace scan), prompts found recursively, not as direct children
      * 4th steal tier: VirtualInputManager key E (mobile executors without
        fireproximityprompt)
      * Live readout: index size, container used, last step, last error
      * "PROBE" button prints the full structure so we stop guessing

    Run it, then press PROBE and screenshot the readout if STEAL still fails.
]]

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace         = game:GetService("Workspace")
local RunService        = game:GetService("RunService")
local VirtualUser       = game:GetService("VirtualUser")
local UserInput         = game:GetService("UserInputService")
local VIM               = game:GetService("VirtualInputManager")

local LP = Players.LocalPlayer

local CFG = {
    Stage = 0, Speed = 60, Jump = 70,
    SpeedOn = false, AutoSteal = false, Snipe = false,
    AutoSell = false, AutoRebirth = false, AutoUpgrade = false,
    AutoCollect = false, AntiAfk = true,
    TeleportHold = 0.3, StealCooldown = 0.1,
}

--------------------------------------------------------------------
-- GUI first, so errors have somewhere to land
--------------------------------------------------------------------
local guiParent = (gethui and gethui()) or LP:WaitForChild("PlayerGui")

local gui = Instance.new("ScreenGui")
gui.Name = "SAPv2"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.Parent = guiParent

local main = Instance.new("Frame")
main.Size = UDim2.fromOffset(250, 400)
main.Position = UDim2.new(0, 14, 0, 80)
main.BackgroundColor3 = Color3.fromRGB(16, 16, 20)
main.BorderSizePixel = 0
main.Parent = gui
Instance.new("UICorner", main).CornerRadius = UDim.new(0, 10)

local dbg = Instance.new("TextLabel")
dbg.Size = UDim2.new(1, -16, 0, 60)
dbg.Position = UDim2.fromOffset(8, 8)
dbg.BackgroundTransparency = 1
dbg.Font = Enum.Font.Code
dbg.TextSize = 10
dbg.TextWrapped = true
dbg.TextXAlignment = Enum.TextXAlignment.Left
dbg.TextYAlignment = Enum.TextYAlignment.Top
dbg.TextColor3 = Color3.fromRGB(140, 220, 160)
dbg.Text = "booting..."
dbg.Parent = main

local function report(msg)
    print("[SAP]", msg)
    dbg.Text = tostring(msg)
end

local function reportErr(msg)
    print("[SAP][ERR]", msg)
    dbg.TextColor3 = Color3.fromRGB(255, 130, 130)
    dbg.Text = "ERR: " .. tostring(msg)
    task.delay(3, function() dbg.TextColor3 = Color3.fromRGB(140, 220, 160) end)
end

--------------------------------------------------------------------
-- CHAR
--------------------------------------------------------------------
local function getChar()
    local c = LP.Character
    if c and c:FindFirstChild("HumanoidRootPart") and c:FindFirstChildOfClass("Humanoid") then return c end
end
local function hum() local c = getChar(); return c and c:FindFirstChildOfClass("Humanoid") end
local function root() local c = getChar(); return c and c:FindFirstChild("HumanoidRootPart") end

local function teleportTo(pos, range)
    local char, hrp, h = getChar(), root(), hum()
    if not char or not hrp then return false end
    hrp.AssemblyLinearVelocity  = Vector3.zero
    hrp.AssemblyAngularVelocity = Vector3.zero
    if h then h:ChangeState(Enum.HumanoidStateType.Physics) end
    local target = CFrame.new(pos + Vector3.new(0, 3, 0))
    local t0 = os.clock()
    task.spawn(function()
        while true do
            if not hrp.Parent then return end
            hrp.CFrame = target
            if range and (hrp.Position - pos).Magnitude <= range and os.clock() - t0 > 0.05 then break end
            if os.clock() - t0 > CFG.TeleportHold * 3 then break end
            RunService.RenderStepped:Wait()
        end
        if h and h.Parent then h:ChangeState(Enum.HumanoidStateType.Running) end
    end)
    return true
end

--------------------------------------------------------------------
-- REMOTES
--------------------------------------------------------------------
local function remoteFolder()
    for _, n in ipairs({"Remotes","RemoteEvents","RemoteFunctions","Net"}) do
        local f = ReplicatedStorage:FindFirstChild(n, true)
        if f then return f end
    end
end

local function callRemote(keyword, ...)
    local folder = remoteFolder()
    if not folder then return false end
    local args = {...}
    for _, inst in ipairs(folder:GetDescendants()) do
        if (inst:IsA("RemoteEvent") or inst:IsA("RemoteFunction")) and inst.Name:lower():find(keyword, 1, true) then
            return pcall(function()
                if inst:IsA("RemoteFunction") then inst:InvokeServer(unpack(args)) else inst:FireServer(unpack(args)) end
            end)
        end
    end
    return false
end

--------------------------------------------------------------------
-- PACK LOCATION
--------------------------------------------------------------------
local CONTAINER_NAMES = {"Packs","SpawnedPacks","PackStorage","ActivePacks","PackFolder","PacksFolder"}
local Packs = {}
local containerUsed = "none"

local function candidateContainers()
    local out = {}
    for _, name in ipairs(CONTAINER_NAMES) do
        local a = Workspace:FindFirstChild(name, true)
        if a then table.insert(out, a) end
        local b = ReplicatedStorage:FindFirstChild(name, true)
        if b then table.insert(out, b) end
    end
    return out
end

local function promptOf(model)
    local p = model:FindFirstChildWhichIsA("ProximityPrompt", true)
    if p then return p end
    local desc = model:GetDescendants()
    for _, d in ipairs(desc) do
        if d:IsA("ProximityPrompt") then return d end
    end
end

local function stageOf(model)
    local a = model:GetAttribute("Stage")
    if type(a) == "number" then return a end
    for _, d in ipairs(model:GetDescendants()) do
        if d:IsA("ValueBase") and d.Name:lower():find("stage") then
            local n = tonumber(d.Value) or tonumber(tostring(d.Value):match("%d+"))
            if n then return n end
        end
    end
    return tonumber(model.Name:match("%d+")) or 1
end

local function indexModel(model)
    if not model:IsA("Model") then return end
    local p = promptOf(model)
    if not p then return end
    for _, e in ipairs(Packs) do if e.model == model then return end end
    local ok, pos = pcall(function() return model:GetPivot().Position end)
    if not ok or not pos then return end
    table.insert(Packs, {prompt = p, model = model, pos = pos, stage = stageOf(model)})
end

local function rebuild()
    Packs = {}
    local containers = candidateContainers()
    if #containers > 0 then
        containerUsed = containers[1]:GetFullName()
        for _, c in ipairs(containers) do
            for _, d in ipairs(c:GetDescendants()) do
                if d:IsA("Model") and promptOf(d) then indexModel(d) end
            end
        end
    end
    if #Packs == 0 then
        containerUsed = "workspace scan"
        for _, d in ipairs(Workspace:GetDescendants()) do
            if d:IsA("ProximityPrompt") then
                local m = d.Parent
                while m and not m:IsA("Model") do m = m.Parent end
                if m then indexModel(m) end
            end
        end
    end
end

--------------------------------------------------------------------
-- STEAL
--------------------------------------------------------------------
local Stealing = false

local function firePrompt(prompt)
    if fireproximityprompt and pcall(fireproximityprompt, prompt) then
        return "fireproximityprompt"
    end
    local old = prompt.HoldDuration
    prompt.HoldDuration = 0
    if pcall(function() prompt:InputHoldBegin(); task.wait(0.03); prompt:InputHoldEnd() end) then
        task.delay(0.3, function() prompt.HoldDuration = old end)
        return "inputhold"
    end
    task.delay(0.3, function() prompt.HoldDuration = old end)
    if pcall(function()
        VIM:SendKeyEvent(true, Enum.KeyCode.E, false, game)
        task.wait(0.06)
        VIM:SendKeyEvent(false, Enum.KeyCode.E, false, game)
    end) then
        return "keyE"
    end
    if callRemote("steal") then return "remote" end
    return nil
end

local function nearest()
    local hrp = root(); if not hrp then return end
    local o = hrp.Position
    local best, bd
    for _, e in ipairs(Packs) do
        if e.prompt and e.prompt.Parent and e.prompt.Enabled then
            if CFG.Stage == 0 or e.stage == CFG.Stage then
                local d = (e.pos - o).Magnitude
                if not bd or d < bd then best, bd = e, d end
            end
        end
    end
    return best, bd
end

local function steal()
    if Stealing then return end
    Stealing = true

    if #Packs == 0 then rebuild() end
    if #Packs == 0 then
        Stealing = false
        report("index empty — press PROBE, nothing to steal")
        return
    end

    local e, d = nearest()
    if not e then
        Stealing = false
        report(("no match (stage %d of %d packs)"):format(CFG.Stage, #Packs))
        return
    end

    report(("target %.0f studs, stage %d"):format(d or 0, e.stage))
    local range = e.prompt.MaxActivationDistance or 10
    teleportTo(e.pos, range)

    local t0 = os.clock()
    while os.clock() - t0 < 1.4 do
        local hrp = root()
        if hrp and (hrp.Position - e.pos).Magnitude <= range then break end
        RunService.RenderStepped:Wait()
    end

    local hrp = root()
    local dist = hrp and (hrp.Position - e.pos).Magnitude or -1
    if dist > range then
        report(("too far (%.1f > %.1f) — raise TeleportHold"):format(dist, range))
        Stealing = false
        return
    end

    local used = firePrompt(e.prompt)
    task.wait(CFG.StealCooldown)
    local gone = not (e.prompt.Parent and e.prompt.Enabled)
    report(gone and ("OK via " .. tostring(used)) or ("prompt still enabled (tried " .. tostring(used) .. ")"))
    Stealing = false
end

--------------------------------------------------------------------
-- PROBE
--------------------------------------------------------------------
local function probe()
    rebuild()
    local lines = {}
    table.insert(lines, "char: " .. (getChar() and "ok" or "MISSING"))
    table.insert(lines, "prompts in workspace: " .. tostring(#Workspace:GetDescendants()))
    table.insert(lines, "containers: " .. (#candidateContainers() > 0 and table.concat((function()
        local t = {}
        for _, c in ipairs(candidateContainers()) do table.insert(t, c:GetFullName()) end
        return t
    end)(), ", ") or "NONE"))
    table.insert(lines, "indexed: " .. #Packs .. " via " .. containerUsed)
    for i, e in ipairs(Packs) do
        if i > 4 then break end
        table.insert(lines, ("  [%d] %s stage=%d"):format(i, e.model:GetFullName(), e.stage))
    end
    local rf = remoteFolder()
    table.insert(lines, "remotes: " .. (rf and rf:GetFullName() or "none"))
    if rf then
        local names = {}
        for _, d in ipairs(rf:GetChildren()) do
            if #names < 8 then table.insert(names, d.Name) end
        end
        table.insert(lines, "  " .. table.concat(names, ", "))
    end
    table.insert(lines, "fireproximityprompt: " .. tostring(fireproximityprompt ~= nil))
    table.insert(lines, "firetouchinterest: " .. tostring(firetouchinterest ~= nil))
    report(table.concat(lines, "\n"))
end

--------------------------------------------------------------------
-- INIT (guarded)
--------------------------------------------------------------------
local okInit, initErr = pcall(function()
    rebuild()
    report(("ready — %d packs via %s"):format(#Packs, containerUsed))

    task.spawn(function()
        while gui.Parent do
            task.wait(0.4)
            if CFG.AutoSteal then steal() else task.wait(0.2) end
        end
    end)

    task.spawn(function()
        while gui.Parent do
            task.wait(3)
            rebuild()
            if CFG.AutoSell then callRemote("sell") end
            if CFG.AutoRebirth then callRemote("rebirth") end
            if CFG.AutoUpgrade then callRemote("luck") end
        end
    end)

    Workspace.DescendantAdded:Connect(function(d)
        if d:IsA("ProximityPrompt") then
            local m = d.Parent
            while m and not m:IsA("Model") do m = m.Parent end
            if m then indexModel(m) end
            if CFG.Snipe then task.delay(0.15, steal) end
        end
    end)

    LP.CharacterAdded:Connect(function(c)
        local h = c:WaitForChild("Humanoid", 10)
        if h and CFG.SpeedOn then
            h.WalkSpeed = CFG.Speed
            h.UseJumpPower = true
            h.JumpPower = CFG.Jump
        end
    end)

    local h0 = hum()
    if h0 then
        h0:GetPropertyChangedSignal("WalkSpeed"):Connect(function()
            if CFG.SpeedOn and math.abs(h0.WalkSpeed - CFG.Speed) > 0.05 then h0.WalkSpeed = CFG.Speed end
        end)
    end

    LP.Idled:Connect(function()
        if CFG.AntiAfk then VirtualUser:CaptureController(); VirtualUser:ClickButton2(Vector2.new()) end
    end)
end)

if not okInit then reportErr(initErr) end

--------------------------------------------------------------------
-- CONTROLS
--------------------------------------------------------------------
local function btn(label, y, h, color, fn)
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(0.5, -9, 0, h)
    b.Position = UDim2.new(y, 0, 1, -8 - (h * 2) - 8)
    b.BackgroundColor3 = color
    b.BorderSizePixel = 0
    b.Font = Enum.Font.GothamBold
    b.TextSize = 12
    b.TextColor3 = Color3.fromRGB(235, 235, 245)
    b.Text = label
    b.Parent = main
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 7)
    b.MouseButton1Click:Connect(function() pcall(fn) end)
    return b
end

btn("STEAL", 0, 40, Color3.fromRGB(52, 108, 70), function() steal() end)
btn("AUTO", 0.5, 40, Color3.fromRGB(44, 46, 60), function()
    CFG.AutoSteal = not CFG.AutoSteal
    report("auto steal " .. (CFG.AutoSteal and "ON" or "OFF"))
end)
btn("PROBE", 0, 34, Color3.fromRGB(40, 42, 54), function() probe() end)
btn("SELL", 0.5, 34, Color3.fromRGB(40, 42, 54), function()
    report(callRemote("sell") and "sell sent" or "no sell remote")
end)
