--[[  SAP ENGINE v6 — REMOTE DISCOVERY
      Place: 133151378618377

      v6:
        * PROBE dumps real remote names, pack attributes, pack children,
          and whether you're already carrying something
        * BRUTE learns the steal remote by trying candidates with the pack
          as arg; reports the winner and reuses it
        * Carry-state detection + auto place at your own base
        * Stage reads from attributes/children properly; default NEAREST
]]

local Players, ReplicatedStorage, Workspace = game:GetService("Players"), game:GetService("ReplicatedStorage"), game:GetService("Workspace")
local RunService, VirtualUser, VIM, UserInput = game:GetService("RunService"), game:GetService("VirtualUser"), game:GetService("VirtualInputManager"), game:GetService("UserInputService")
local LP = Players.LocalPlayer

local CFG = {
    MinStage = 0, Mode = "NEAR", AutoSteal = false, AntiAfk = true,
    Speed = 60, SpeedOn = false, TeleportHold = 0.3, Cooldown = 0.15, RehitSecs = 15,
}
local LearnedRemote = nil

--------------------------------------------------------------------
-- UI
--------------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "SAPv6"; gui.ResetOnSpawn = false; gui.IgnoreGuiInset = true
gui.Parent = (gethui and gethui()) or LP:WaitForChild("PlayerGui")

local main = Instance.new("Frame")
main.Size = UDim2.fromOffset(252, 360); main.Position = UDim2.new(0, 12, 0, 52)
main.BackgroundColor3 = Color3.fromRGB(16, 16, 20); main.BorderSizePixel = 0
main.Parent = gui
Instance.new("UICorner", main).CornerRadius = UDim.new(0, 10)

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -34, 0, 20); title.Position = UDim2.fromOffset(10, 4)
title.BackgroundTransparency = 1; title.Font = Enum.Font.GothamBold
title.TextSize = 12; title.TextXAlignment = Enum.TextXAlignment.Left
title.TextColor3 = Color3.fromRGB(235, 235, 245); title.Text = "SAP v6"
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
dbg.Size = UDim2.new(1, -16, 0, 130); dbg.Position = UDim2.fromOffset(8, 26)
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

local autoBtn = mkBtn("AUTO OFF", 0.5, 160, 0.5, 38, Color3.fromRGB(44, 46, 60), function()
    CFG.AutoSteal = not CFG.AutoSteal
    autoBtn.Text = CFG.AutoSteal and "AUTO ON" or "AUTO OFF"
    autoBtn.BackgroundColor3 = CFG.AutoSteal and Color3.fromRGB(38, 90, 58) or Color3.fromRGB(44, 46, 60)
end)
mkBtn("STEAL", 0, 160, 0.5, 38, Color3.fromRGB(52, 108, 70), function() steal() end)
mkBtn("PROBE", 0, 202, 0.34, 28, Color3.fromRGB(40, 42, 54), function() probe() end)
mkBtn("BRUTE", 0.34, 202, 0.33, 28, Color3.fromRGB(60, 52, 90), function() brute() end)
mkBtn("PLACE", 0.67, 202, 0.33, 28, Color3.fromRGB(40, 42, 54), function() placeCarried() end)
mkBtn("SELL", 0, 234, 0.5, 26, Color3.fromRGB(40, 42, 54), function()
    report(callRemote("sell") and "sell sent" or "no sell remote")
end)
mkBtn("SPEED", 0.5, 234, 0.5, 26, Color3.fromRGB(40, 42, 54), function()
    CFG.SpeedOn = not CFG.SpeedOn
    local h = hum(); if h then h.WalkSpeed = CFG.SpeedOn and CFG.Speed or 16 end
end)
mkBtn("ANTI-AFK", 0, 264, 1, 24, Color3.fromRGB(40, 42, 54), function()
    CFG.AntiAfk = not CFG.AntiAfk; report("anti-afk " .. (CFG.AntiAfk and "on" or "off"))
end)

local carryLbl = Instance.new("TextLabel")
carryLbl.Size = UDim2.new(1, -16, 0, 16); carryLbl.Position = UDim2.fromOffset(8, 292)
carryLbl.BackgroundTransparency = 1; carryLbl.Font = Enum.Font.Code
carryLbl.TextSize = 10; carryLbl.TextXAlignment = Enum.TextXAlignment.Left
carryLbl.TextColor3 = Color3.fromRGB(200, 200, 120); carryLbl.Text = "carry: ?"
carryLbl.Parent = main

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
    for _, k in ipairs({"Carrying","HasPack","Holding","Equipped"}) do
        if c:GetAttribute(k) then return true end
    end
    return false
end

local function teleportTo(pos, hold)
    local hrp, h = root(), hum()
    if not hrp then return false end
    hrp.AssemblyLinearVelocity = Vector3.zero
    hrp.AssemblyAngularVelocity = Vector3.zero
    if h then h:ChangeState(Enum.HumanoidStateType.Physics) end
    local target = CFrame.new(pos + Vector3.new(0, 2.5, 0))
    local t0 = os.clock()
    task.spawn(function()
        while os.clock() - t0 < (hold or CFG.TeleportHold) do
            if not hrp.Parent then return end
            hrp.CFrame = target
            RunService.RenderStepped:Wait()
        end
        if h and h.Parent then h:ChangeState(Enum.HumanoidStateType.Running) end
    end)
    return true
end

--------------------------------------------------------------------
-- REMOTES
--------------------------------------------------------------------
local KEYWORDS = {"open","steal","pack","grab","take","pick","place","drop","collect","carry"}

local function remoteFolder()
    for _, n in ipairs({"Remotes","RemoteEvents","RemoteFunctions","Net"}) do
        local f = ReplicatedStorage:FindFirstChild(n, true); if f then return f end
    end
end
local function remoteList()
    local f = remoteFolder(); if not f then return {} end
    local out = {}
    for _, i in ipairs(f:GetDescendants()) do
        if i:IsA("RemoteEvent") or i:IsA("RemoteFunction") then table.insert(out, i) end
    end
    return out
end
local function invoke(inst, args)
    return pcall(function()
        if inst:IsA("RemoteFunction") then inst:InvokeServer(unpack(args)) else inst:FireServer(unpack(args)) end
    end)
end
local function callRemote(kw, ...)
    local a = {...}
    for _, i in ipairs(remoteList()) do
        if i.Name:lower():find(kw, 1, true) then return invoke(i, a) end
    end
    return false
end

--------------------------------------------------------------------
-- INDEX
--------------------------------------------------------------------
local Packs, Recent = {}, {}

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

local function stageOf(model)
    for _, k in ipairs({"Stage","Tier","Level","Rarity"}) do
        local v = model:GetAttribute(k)
        if type(v) == "number" then return v end
        if type(v) == "string" then local n = tonumber(v:match("%d+")); if n then return n end end
        local c = model:FindFirstChild(k, true)
        if c and c:IsA("ValueBase") then
            local n = tonumber(c.Value) or tonumber(tostring(c.Value):match("%d+"))
            if n then return n end
        end
    end
    local n = tonumber(model.Name:match("%d+"))
    return n or 0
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
-- APPROACH + FIRE
--------------------------------------------------------------------
local function prep(prompt)
    pcall(function()
        prompt.RequiresLineOfSight = false
        prompt.HoldDuration = 0
        prompt.Exclusivity = Enum.ProximityPromptExclusivity.AlwaysShow
        prompt.ClickablePrompt = true
    end)
end

local function fireOnce(prompt)
    if pcall(function() prompt:InputHoldBegin(); task.wait(0.06); prompt:InputHoldEnd() end) then return "inputhold" end
    if fireproximityprompt and pcall(fireproximityprompt, prompt) then return "fpp" end
    if pcall(function()
        VIM:SendKeyEvent(true, Enum.KeyCode.E, false, game); task.wait(0.1)
        VIM:SendKeyEvent(false, Enum.KeyCode.E, false, game)
    end) then return "keyE" end
end

local function approach(e)
    local base = e.cf.Position
    local look = e.cf.LookVector
    if look.Magnitude < 0.1 then look = Vector3.new(0, 0, 1) end
    look = look.Unit
    local right = Vector3.new(look.Z, 0, -look.X)
    local spots = {base + look * 5, base, base + right * 4, base - right * 4}
    for _, s in ipairs(spots) do
        teleportTo(Vector3.new(s.X, base.Y, s.Z), 0.25)
        local t0 = os.clock()
        while os.clock() - t0 < 0.7 do
            if e.prompt.Enabled then break end
            RunService.RenderStepped:Wait()
        end
        prep(e.prompt)
        RunService.RenderStepped:Wait()
        if e.prompt.Enabled then return true end
    end
    return false
end

--------------------------------------------------------------------
-- STEAL
--------------------------------------------------------------------
local busy = false

local function attempt(e)
    local beforeParent = e.model.Parent
    if not approach(e) then return false end

    -- learned remote first
    if LearnedRemote and LearnedRemote.Parent then
        local before = e.model.Parent
        invoke(LearnedRemote, {e.model})
        task.wait(0.3)
        if e.model.Parent ~= before or isMine(e.model) then return true, "learned" end
    end

    for _ = 1, 2 do
        local tier = fireOnce(e.prompt)
        task.wait(CFG.Cooldown)
        if e.model.Parent ~= beforeParent or isMine(e.model) then return true, tier end
    end
    return false
end

function steal()
    if busy then return end
    busy = true
    if carrying() then
        busy = false
        report("carrying a pack — PLACE first")
        return
    end
    if #Packs == 0 then rebuild() end
    local list = ranked()
    if #list == 0 then busy = false; return report("no stealable target") end

    report(("target %.0f studs"):format(list[1].d))
    local n = 0
    for _, entry in ipairs(list) do
        n = n + 1
        local ok, tier = attempt(entry.e)
        if ok then
            Recent[entry.e.model] = os.clock()
            busy = false
            return report("STOLEN via " .. tostring(tier))
        end
        if n >= 3 then break end
    end
    busy = false
    report("3 failed — run BRUTE")
end

--------------------------------------------------------------------
-- BRUTE (learns the remote)
--------------------------------------------------------------------
function brute()
    if busy then return end
    busy = true
    local list = ranked()
    if #list == 0 then busy = false; return report("no target to brute") end
    local e = list[1].e

    if not approach(e) then busy = false; return report("could not get in range") end

    local before = e.model.Parent
    local remotes = {}
    for _, i in ipairs(remoteList()) do
        local nm = i.Name:lower()
        for _, k in ipairs(KEYWORDS) do
            if nm:find(k, 1, true) then table.insert(remotes, i); break end
        end
    end
    if #remotes == 0 then busy = false; return report("no pack-ish remotes: " .. #remoteList()) end

    local argSets = {{e.model}, {e.model.Name}, {e.stage}, {e.model, e.stage}, {}}
    local lines = {}
    for _, r in ipairs(remotes) do
        for ai, args in ipairs(argSets) do
            invoke(r, args)
            task.wait(0.28)
            if e.model.Parent ~= before or isMine(e.model) then
                LearnedRemote = r
                busy = false
                return report(("WINNER: %s arg%d"):format(r.Name, ai))
            end
            table.insert(lines, ("%s a%d -"):format(r.Name, ai))
        end
    end
    busy = false
    report(("no winner of %d x %d\n%s"):format(#remotes, #argSets, table.concat(lines, " ")))
end

--------------------------------------------------------------------
-- PLACE
--------------------------------------------------------------------
function placeCarried()
    if not carrying() then return report("not carrying") end
    local best, bd
    for _, e in ipairs(Packs) do
        if e.mine and e.action:find("place") then
            local hrp = root(); if not hrp then break end
            local d = (hrp.Position - e.cf.Position).Magnitude
            if not bd or d < bd then best, bd = e, d end
        end
    end
    if not best then return report("no place prompt at base") end
    teleportTo(best.cf.Position + best.cf.LookVector * 4, 0.3)
    task.wait(0.5)
    fireOnce(best.prompt)
    report("place fired")
end

--------------------------------------------------------------------
-- PROBE
--------------------------------------------------------------------
function probe()
    rebuild()
    local lines = {
        "char: " .. (getChar() and "ok" or "MISSING"),
        "carry: " .. tostring(carrying()),
        "indexed: " .. #Packs .. " max st " .. maxStage(),
        "learned: " .. tostring(LearnedRemote),
    }
    local remotes = remoteList()
    local names = {}
    for i, r in ipairs(remotes) do
        if i > 14 then break end
        table.insert(names, r.Name)
    end
    table.insert(lines, "remotes(" .. #remotes .. "): " .. table.concat(names, ","))
    local list = ranked()
    if list[1] then
        local m = list[1].e.model
        table.insert(lines, "sample: " .. m:GetFullName())
        local attrs = {}
        for k, v in pairs(m:GetAttributes()) do table.insert(attrs, k .. "=" .. tostring(v)) end
        table.insert(lines, " attrs: " .. (#attrs > 0 and table.concat(attrs, ",") or "none"))
        local kids = {}
        for _, c in ipairs(m:GetChildren()) do table.insert(kids, c.ClassName .. ":" .. c.Name) end
        table.insert(lines, " kids: " .. table.concat(kids, ","))
    end
    report(table.concat(lines, "\n"))
end

--------------------------------------------------------------------
-- INIT
--------------------------------------------------------------------
pcall(function()
    rebuild()
    report(("ready — %d packs"):format(#Packs))
    task.spawn(function()
        while gui.Parent do
            task.wait(0.3)
            if CFG.AutoSteal then steal() else task.wait(0.15) end
        end
    end)
    task.spawn(function()
        while gui.Parent do
            task.wait(1)
            carryLbl.Text = "carry: " .. tostring(carrying())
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
