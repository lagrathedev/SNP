--[[  SAP ENGINE v4 — HIGHEST-TIER TARGETING
      Place: 133151378618377

      v4:
        * MODE = HIGHEST: ranks by stage desc, then distance. Teleports to the
          top-tier pack anywhere on the map instead of the nearest one.
        * MIN STAGE floor — ignore everything below X.
        * Ranked sweep: tries top 6 candidates, skips the ones that fail,
          so one stuck prompt doesn't stall the farm.
        * Recent-hit list stops it re-clearing the same base for 20s.
        * Readout shows the highest stage currently reachable.
]]

local Players, ReplicatedStorage, Workspace = game:GetService("Players"), game:GetService("ReplicatedStorage"), game:GetService("Workspace")
local RunService, VirtualUser, VIM, UserInput = game:GetService("RunService"), game:GetService("VirtualUser"), game:GetService("VirtualInputManager"), game:GetService("UserInputService")
local LP = Players.LocalPlayer

local CFG = {
    MinStage = 0, Mode = "HIGH", SpeedOn = false, AutoSteal = false,
    OpenMode = false, AntiAfk = true, Speed = 60,
    TeleportHold = 0.3, Cooldown = 0.12, FrontOffset = 6, RehitSecs = 20,
}

--------------------------------------------------------------------
-- UI
--------------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "SAPv4"; gui.ResetOnSpawn = false; gui.IgnoreGuiInset = true
gui.Parent = (gethui and gethui()) or LP:WaitForChild("PlayerGui")

local main = Instance.new("Frame")
main.Size = UDim2.fromOffset(252, 336)
main.Position = UDim2.new(0, 12, 0, 60)
main.BackgroundColor3 = Color3.fromRGB(16, 16, 20)
main.BorderSizePixel = 0
main.Parent = gui
Instance.new("UICorner", main).CornerRadius = UDim.new(0, 10)

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -34, 0, 20); title.Position = UDim2.fromOffset(10, 4)
title.BackgroundTransparency = 1; title.Font = Enum.Font.GothamBold
title.TextSize = 12; title.TextXAlignment = Enum.TextXAlignment.Left
title.TextColor3 = Color3.fromRGB(235, 235, 245); title.Text = "SAP v4"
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
dbg.Size = UDim2.new(1, -16, 0, 106); dbg.Position = UDim2.fromOffset(8, 26)
dbg.BackgroundTransparency = 1; dbg.Font = Enum.Font.Code
dbg.TextSize = 10; dbg.TextWrapped = true
dbg.TextXAlignment = Enum.TextXAlignment.Left; dbg.TextYAlignment = Enum.TextYAlignment.Top
dbg.TextColor3 = Color3.fromRGB(140, 220, 160); dbg.Text = "booting..."
dbg.Parent = main

local function report(m)
    print("[SAP]", m); dbg.TextColor3 = Color3.fromRGB(140, 220, 160); dbg.Text = tostring(m)
end
local function fail(m)
    print("[SAP][ERR]", m); dbg.TextColor3 = Color3.fromRGB(255, 130, 130); dbg.Text = "ERR: " .. tostring(m)
end

local function mkBtn(label, x, y, w, h, color, fn)
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(w, -4, 0, h); b.Position = UDim2.new(x, 4, 0, y)
    b.BackgroundColor3 = color; b.BorderSizePixel = 0
    b.Font = Enum.Font.GothamBold; b.TextSize = 11
    b.TextColor3 = Color3.fromRGB(235, 235, 245); b.Text = label
    b.Parent = main
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 6)
    b.MouseButton1Click:Connect(function() local ok, e = pcall(fn); if not ok then fail(e) end end)
    return b
end

local stealBtn = mkBtn("STEAL", 0, 136, 0.5, 38, Color3.fromRGB(52, 108, 70), function() steal() end)
local autoBtn = mkBtn("AUTO OFF", 0.5, 136, 0.5, 38, Color3.fromRGB(44, 46, 60), function()
    CFG.AutoSteal = not CFG.AutoSteal
    autoBtn.Text = CFG.AutoSteal and "AUTO ON" or "AUTO OFF"
    autoBtn.BackgroundColor3 = CFG.AutoSteal and Color3.fromRGB(38, 90, 58) or Color3.fromRGB(44, 46, 60)
end)

local modeBtn = mkBtn("MODE: HIGHEST", 0, 178, 1, 28, Color3.fromRGB(38, 60, 90), function()
    CFG.Mode = CFG.Mode == "HIGH" and "NEAR" or "HIGH"
    modeBtn.Text = "MODE: " .. (CFG.Mode == "HIGH" and "HIGHEST" or "NEAREST")
    modeBtn.BackgroundColor3 = CFG.Mode == "HIGH" and Color3.fromRGB(38, 60, 90) or Color3.fromRGB(44, 46, 60)
end)

local stageRow = Instance.new("Frame")
stageRow.Size = UDim2.new(1, -16, 0, 30); stageRow.Position = UDim2.fromOffset(8, 212)
stageRow.BackgroundColor3 = Color3.fromRGB(30, 30, 36); stageRow.Parent = main
Instance.new("UICorner", stageRow).CornerRadius = UDim.new(0, 6)

local stageLbl = Instance.new("TextLabel")
stageLbl.Size = UDim2.new(1, -84, 1, 0); stageLbl.Position = UDim2.fromOffset(8, 0)
stageLbl.BackgroundTransparency = 1; stageLbl.Font = Enum.Font.Gotham
stageLbl.TextSize = 11; stageLbl.TextXAlignment = Enum.TextXAlignment.Left
stageLbl.TextColor3 = Color3.fromRGB(210, 210, 220); stageLbl.Text = "Min stage: any"
stageLbl.Parent = stageRow

local function stepBtn(lbl, x, d)
    local b = Instance.new("TextButton")
    b.Size = UDim2.fromOffset(30, 24); b.Position = UDim2.new(1, x, 0.5, -12)
    b.BackgroundColor3 = Color3.fromRGB(44, 46, 60); b.BorderSizePixel = 0
    b.Font = Enum.Font.GothamBold; b.TextSize = 13
    b.TextColor3 = Color3.fromRGB(225, 225, 240); b.Text = lbl
    b.Parent = stageRow
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 4)
    b.MouseButton1Click:Connect(function()
        CFG.MinStage = math.clamp(CFG.MinStage + d, 0, 10)
        stageLbl.Text = CFG.MinStage == 0 and "Min stage: any" or ("Min stage: " .. CFG.MinStage)
    end)
end
stepBtn("-", -68, -1); stepBtn("+", -36, 1)

mkBtn("PROBE", 0, 248, 0.5, 26, Color3.fromRGB(40, 42, 54), function() probe() end)
mkBtn("SELL", 0.5, 248, 0.5, 26, Color3.fromRGB(40, 42, 54), function()
    report(callRemote("sell") and "sell sent" or "no sell remote")
end)
mkBtn("SPEED OFF", 0, 278, 1, 26, Color3.fromRGB(40, 42, 54), function()
    CFG.SpeedOn = not CFG.SpeedOn
    local h = hum(); if h then h.WalkSpeed = CFG.SpeedOn and CFG.Speed or 16 end
end)
mkBtn("ANTI-AFK ON", 0, 308, 1, 24, Color3.fromRGB(40, 42, 54), function()
    CFG.AntiAfk = not CFG.AntiAfk
    report("anti-afk " .. (CFG.AntiAfk and "on" or "off"))
end)

--------------------------------------------------------------------
-- CHAR
--------------------------------------------------------------------
local function getChar()
    local c = LP.Character
    if c and c:FindFirstChild("HumanoidRootPart") and c:FindFirstChildOfClass("Humanoid") then return c end
end
local function root() local c = getChar(); return c and c:FindFirstChild("HumanoidRootPart") end
local function hum() local c = getChar(); return c and c:FindFirstChildOfClass("Humanoid") end

local function teleportTo(pos, range)
    local hrp, h = root(), hum()
    if not hrp then return false end
    hrp.AssemblyLinearVelocity = Vector3.zero
    hrp.AssemblyAngularVelocity = Vector3.zero
    if h then h:ChangeState(Enum.HumanoidStateType.Physics) end
    local target = CFrame.new(pos + Vector3.new(0, 2.5, 0))
    local t0 = os.clock()
    task.spawn(function()
        while true do
            if not hrp.Parent then return end
            hrp.CFrame = target
            if range and (hrp.Position - pos).Magnitude <= range * 0.6 and os.clock() - t0 > 0.05 then break end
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
        local f = ReplicatedStorage:FindFirstChild(n, true); if f then return f end
    end
end
local function callRemote(kw, ...)
    local f = remoteFolder(); if not f then return false end
    local a = {...}
    for _, i in ipairs(f:GetDescendants()) do
        if (i:IsA("RemoteEvent") or i:IsA("RemoteFunction")) and i.Name:lower():find(kw, 1, true) then
            return pcall(function()
                if i:IsA("RemoteFunction") then i:InvokeServer(unpack(a)) else i:FireServer(unpack(a)) end
            end)
        end
    end
    return false
end

--------------------------------------------------------------------
-- INDEX
--------------------------------------------------------------------
local Packs, Recent = {}, {}

local function ownerOf(model)
    local m = model
    for _ = 1, 5 do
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
local function stageOf(model)
    local a = model:GetAttribute("Stage"); if type(a) == "number" then return a end
    for _, d in ipairs(model:GetDescendants()) do
        if d:IsA("ValueBase") and d.Name:lower():find("stage") then
            local n = tonumber(d.Value) or tonumber(tostring(d.Value):match("%d+"))
            if n then return n end
        end
    end
    return tonumber(model.Name:match("%d+")) or 1
end
local function promptOf(m) return m:FindFirstChildWhichIsA("ProximityPrompt", true) end

local function indexModel(model)
    if not model:IsA("Model") then return end
    local p = promptOf(model); if not p then return end
    for _, e in ipairs(Packs) do if e.model == model then return end end
    local ok, cf = pcall(function() return model:GetPivot() end)
    if not ok or not cf then return end
    table.insert(Packs, {
        prompt = p, model = model, cf = cf,
        action = (p.ActionText or ""):lower(), mine = isMine(model), stage = stageOf(model),
    })
end

local function rebuild()
    Packs = {}
    local folder = Workspace:FindFirstChild("Game")
    folder = folder and folder:FindFirstChild("Packs")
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

-- ranked candidate list, best first
local function ranked()
    local hrp = root(); if not hrp then return {} end
    local here = hrp.Position
    local out = {}
    for _, e in ipairs(Packs) do
        local okPrompt = e.prompt and e.prompt.Parent and e.prompt.Enabled
        local wanted = CFG.OpenMode or e.action:find("steal") or (not e.mine and #Packs < 3)
        if okPrompt and wanted and e.stage >= CFG.MinStage then
            local recentAt = Recent[e.model]
            local fresh = not recentAt or (os.clock() - recentAt) > CFG.RehitSecs
            table.insert(out, {e = e, d = (here - e.cf.Position).Magnitude, fresh = fresh})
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
-- STEAL
--------------------------------------------------------------------
local busy = false

local function fire(prompt)
    if fireproximityprompt and pcall(fireproximityprompt, prompt) then return "fireproximityprompt" end
    local old = prompt.HoldDuration
    prompt.HoldDuration = 0
    if pcall(function() prompt:InputHoldBegin(); task.wait(0.05); prompt:InputHoldEnd() end) then
        task.delay(0.4, function() prompt.HoldDuration = old end)
        return "inputhold"
    end
    task.delay(0.4, function() prompt.HoldDuration = old end)
    if pcall(function()
        VIM:SendKeyEvent(true, Enum.KeyCode.E, false, game)
        task.wait(0.08)
        VIM:SendKeyEvent(false, Enum.KeyCode.E, false, game)
    end) then return "keyE" end
    return nil
end

local function attempt(entry)
    local e = entry.e
    if not (e.prompt and e.prompt.Parent and e.prompt.Enabled) then return false end

    local dir = e.cf.LookVector
    if dir.Magnitude < 0.1 then dir = Vector3.new(0, 0, 1) end
    local stand = e.cf.Position + dir.Unit * CFG.FrontOffset
    stand = Vector3.new(stand.X, e.cf.Position.Y, stand.Z)

    local range = e.prompt.MaxActivationDistance or 10
    teleportTo(stand, range)

    local t0 = os.clock()
    while os.clock() - t0 < 1.5 do
        local hrp = root()
        if hrp and (hrp.Position - e.cf.Position).Magnitude <= range then break end
        RunService.RenderStepped:Wait()
    end

    local hrp = root()
    if not hrp or (hrp.Position - e.cf.Position).Magnitude > range then return false end

    for _ = 1, 3 do
        fire(e.prompt)
        task.wait(CFG.Cooldown)
        if not (e.prompt.Parent and e.prompt.Enabled) then
            Recent[e.model] = os.clock()
            return true
        end
    end
    Recent[e.model] = os.clock()
    return false
end

function steal()
    if busy then return end
    busy = true
    if #Packs == 0 then rebuild() end
    if #Packs == 0 then busy = false; return report("index empty — press PROBE") end

    local list = ranked()
    if #list == 0 then
        busy = false
        return report(("nothing >= stage %d — highest is %d"):format(CFG.MinStage, maxStage()))
    end

    local top = list[1]
    report(("%s stage %d | %.0f studs | %d candidates")
        :format(top.e.action ~= "" and top.e.action or "?", top.e.stage, top.d, #list))

    local tries = 0
    for _, entry in ipairs(list) do
        tries = tries + 1
        if attempt(entry) then
            busy = false
            return report(("STOLEN stage %d (%d/%d)"):format(entry.e.stage, tries, #list))
        end
        if tries >= 6 then break end
    end
    busy = false
    report(("failed %d candidates — highest available %d"):format(tries, maxStage()))
end

--------------------------------------------------------------------
-- PROBE
--------------------------------------------------------------------
function probe()
    rebuild()
    local mx = maxStage()
    local lines = {
        "char: " .. (getChar() and "ok" or "MISSING"),
        "indexed: " .. #Packs .. " | max stage: " .. mx,
        "fpp: " .. tostring(fireproximityprompt ~= nil),
        "remotes: " .. tostring(remoteFolder()),
    }
    local list = ranked()
    for i, entry in ipairs(list) do
        if i > 6 then break end
        table.insert(lines, ("  [%d] st%d %.0fs %s"):format(i, entry.e.stage, entry.d, entry.e.model.Name))
    end
    report(table.concat(lines, "\n"))
end

--------------------------------------------------------------------
-- INIT
--------------------------------------------------------------------
pcall(function()
    rebuild()
    report(("ready — %d packs, max stage %d"):format(#Packs, maxStage()))

    task.spawn(function()
        while gui.Parent do
            task.wait(0.3)
            if CFG.AutoSteal then steal() else task.wait(0.15) end
        end
    end)

    task.spawn(function()
        while gui.Parent do
            task.wait(4)
            rebuild()
            if CFG.AutoSell then callRemote("sell") end
        end
    end)

    Workspace.DescendantAdded:Connect(function(d)
        if d:IsA("ProximityPrompt") then
            local m = d.Parent
            while m and not m:IsA("Model") do m = m.Parent end
            if m then indexModel(m) end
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
