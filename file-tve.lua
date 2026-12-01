--[[ Steal an Anime Pack | TP + Auto Steal + Treadmill + Sell + Rebirth + Luck + Speed ]]
-- Paste into your executor and press Execute.

local Players      = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UIS          = game:GetService("UserInputService")
local RS           = game:GetService("ReplicatedStorage")
local VIM          = game:GetService("VirtualInputManager")
local LocalPlayer  = Players.LocalPlayer
local unpack       = unpack or table.unpack

local CFG = {
	-- keywords used to find things (lowercase, substring match)
	packKeywords      = { "pack" },
	treadmillKeywords = { "treadmill" },
	baseKeywords      = { "base", "plot", "pad", "drop" },
	sellKeywords      = { "sell" },
	rebirthKeywords   = { "rebirth", "prestige" },
	luckKeywords      = { "luck" },
	excludeKeywords   = { "ui", "gui", "shop", "button", "frame", "billboard" },

	-- exact args for remotes that need them: ["RemoteName"] = { 1, "x" }
	remoteArgs        = {},

	-- in-game GUI button text used as fallback
	sellButtonText    = "sell",
	rebirthButtonText = "rebirth",
	luckButtonText    = "luck",

	tweenSpeed        = 500,
	holdAtPack        = 0.30,
	holdAtBase        = 0.55,
	stealCooldown     = 0.15,
	treadmillRefresh  = 0.40,
	sellInterval      = 2.0,
	rebirthInterval   = 3.0,
	luckInterval      = 1.5,
	walkSpeed         = 90,
	skipPlacedPacks   = true,
	preferRare        = true,
	noclip            = true,
}

local autoSteal, autoTreadmill, autoSell, autoRebirth, autoLuck, speedOn = false, false, false, false, false, false
local running, busy = false, false
local tween, homePoint
local remoteCache, remoteCacheAt = {}, 0

--// helpers ---------------------------------------------------------------

local function char()
	local c = LocalPlayer.Character
	if c and c:FindFirstChild("HumanoidRootPart") and c:FindFirstChildOfClass("Humanoid") then return c end
end

local function hrp() local c = char() return c and c.HumanoidRootPart end

local function matches(name, list)
	name = string.lower(name)
	for _, k in ipairs(list) do
		if string.find(name, k, 1, true) then return true end
	end
	return false
end

local function excluded(name) return matches(name, CFG.excludeKeywords) end

local function pointOf(inst)
	if inst:IsA("BasePart") then return inst.Position end
	if inst:IsA("Model") then
		local ok, pivot = pcall(function() return inst:GetPivot().Position end)
		if ok then return pivot end
		if inst.PrimaryPart then return inst.PrimaryPart.Position end
	end
end

local function applyNoclip()
	local c = char() if not c then return end
	for _, p in ipairs(c:GetDescendants()) do
		if p:IsA("BasePart") and p.Name ~= "HumanoidRootPart" then
			p.CanCollide = not CFG.noclip
		end
	end
end

local function tp(pos, speed)
	local root = hrp() if not root or not pos then return end
	if tween then pcall(function() tween:Cancel() end) end
	root.AssemblyLinearVelocity = Vector3.zero
	local dist = (root.Position - pos).Magnitude
	local t = math.clamp(dist / (speed or CFG.tweenSpeed), 0.05, 8)
	tween = TweenService:Create(root, TweenInfo.new(t, Enum.EasingStyle.Linear), { CFrame = CFrame.new(pos) })
	tween:Play()
	local t0 = os.clock()
	while tween and tween.PlaybackState == Enum.PlaybackState.Playing and os.clock() - t0 < 9 do
		task.wait()
	end
end

local function firePrompts(inst)
	for _, d in ipairs(inst:GetDescendants()) do
		if d:IsA("ProximityPrompt") then
			pcall(function() fireproximityprompt(d) end)
		elseif d:IsA("ClickDetector") then
			pcall(function() fireclickdetector(d) end)
		end
	end
end

--// remotes ---------------------------------------------------------------

local function remotesFor(keywords)
	if os.clock() - remoteCacheAt > 20 then
		remoteCache, remoteCacheAt = {}, os.clock()
		for _, d in ipairs(RS:GetDescendants()) do
			if d:IsA("RemoteEvent") or d:IsA("RemoteFunction") then
				table.insert(remoteCache, d)
			end
		end
	end
	local out = {}
	for _, r in ipairs(remoteCache) do
		if r.Parent and matches(r.Name, keywords) then table.insert(out, r) end
	end
	return out
end

local function fireRemote(rem)
	local args = CFG.remoteArgs[rem.Name] or {}
	pcall(function()
		if rem:IsA("RemoteEvent") then
			rem:FireServer(unpack(args))
		else
			rem:InvokeServer(unpack(args))
		end
	end)
end

local function findGuiButton(text)
	for _, d in ipairs(LocalPlayer.PlayerGui:GetDescendants()) do
		if d:IsA("TextButton") and d.Visible and d.AbsoluteSize.Magnitude > 0 then
			if string.find(string.lower(d.Text), string.lower(text), 1, true) then return d end
		end
	end
end

local function clickGuiButton(text)
	local b = findGuiButton(text)
	if not b then return false end
	pcall(function() firesignal(b.MouseButton1Click) end)
	pcall(function() firesignal(b.Activated) end)
	pcall(function()
		local p = b.AbsolutePosition + b.AbsoluteSize / 2
		VIM:SendMouseButtonEvent(p.X, p.Y, 0, true, game, 1)
		task.wait(0.04)
		VIM:SendMouseButtonEvent(p.X, p.Y, 0, false, game, 1)
	end)
	return true
end

local function action(keywords, buttonText)
	local remotes = remotesFor(keywords)
	for _, r in ipairs(remotes) do fireRemote(r) end
	if #remotes == 0 and buttonText then clickGuiButton(buttonText) end
	return #remotes > 0
end

--// discovery -------------------------------------------------------------

local function collect(keywords, wantBase)
	local root = hrp() if not root then return {} end
	local out = {}
	for _, d in ipairs(workspace:GetDescendants()) do
		if (d:IsA("Model") or d:IsA("BasePart")) and not excluded(d.Name) and matches(d.Name, keywords) then
			local pos = pointOf(d)
			if pos and (pos - root.Position).Magnitude < 4000 then
				local ownerName = d.Parent and d.Parent.Name or ""
				local onBase = matches(ownerName, CFG.baseKeywords)
					or (CFG.skipPlacedPacks and matches(d.Name, CFG.baseKeywords))
				local tier = 0
				for i, k in ipairs({ "godlike","primordial","eternal","omniversal","divine","cosmic","mythical","legendary","epic","rare","uncommon","common" }) do
					if string.find(string.lower(d.Name), k, 1, true) then tier = 13 - i break end
				end
				table.insert(out, { inst = d, pos = pos, tier = tier,
					dist = (pos - root.Position).Magnitude, onBase = onBase and not wantBase })
			end
		end
	end
	return out
end

local function findPack()
	local list = {}
	for _, p in ipairs(collect(CFG.packKeywords, false)) do
		if not p.onBase then table.insert(list, p) end
	end
	if #list == 0 then return end
	if CFG.preferRare then
		table.sort(list, function(a, b)
			if a.tier ~= b.tier then return a.tier > b.tier end
			return a.dist < b.dist
		end)
	else
		table.sort(list, function(a, b) return a.dist < b.dist end)
	end
	return list[1]
end

local function findTreadmill()
	local list = collect(CFG.treadmillKeywords, false)
	table.sort(list, function(a, b) return a.dist < b.dist end)
	return list[1]
end

local function findBase()
	local root = hrp() if not root then return homePoint end
	local best
	for _, d in ipairs(workspace:GetDescendants()) do
		if d:IsA("BasePart") and matches(d.Name, CFG.baseKeywords) then
			local n = string.lower(d.Name .. " " .. (d.Parent and d.Parent.Name or ""))
			if string.find(n, string.lower(LocalPlayer.Name), 1, true) then
				local dist = (d.Position - root.Position).Magnitude
				if not best or dist < best.dist then best = { pos = d.Position, dist = dist } end
			end
		end
	end
	return best and best.pos or homePoint
end

local function carrying()
	local c = char() if not c then return false end
	for _, t in ipairs(c:GetChildren()) do
		if t:IsA("Tool") then return true end
	end
	return false
end

--// loops ----------------------------------------------------------------

local function stealOnce()
	local pack = findPack()
	if not pack then return false end
	tp(pack.pos)
	task.wait(CFG.holdAtPack)
	firePrompts(pack.inst)
	task.wait(CFG.holdAtPack)
	local home = findBase()
	if home then
		tp(home)
		task.wait(CFG.holdAtBase)
	end
	return true
end

local function treadmillOnce()
	local tm = findTreadmill()
	if not tm then return false end
	tp(tm.pos + Vector3.new(0, 3, 0))
	task.wait(CFG.treadmillRefresh)
	firePrompts(tm.inst)
	return true
end

task.spawn(function()
	while true do
		if running and not busy then
			busy = true
			local ok = pcall(function()
				if autoSteal then
					if carrying() then
						local home = findBase() if home then tp(home) task.wait(CFG.holdAtBase) end
					end
					if not stealOnce() then task.wait(1) end
					task.wait(CFG.stealCooldown)
				elseif autoTreadmill then
					if not treadmillOnce() then task.wait(1) end
				end
			end)
			busy = false
			if not ok then task.wait(0.5) end
		end
		task.wait(0.1)
	end
end)

task.spawn(function()
	while true do
		if running then
			if autoSell then action(CFG.sellKeywords, CFG.sellButtonText) task.wait(CFG.sellInterval) end
			if autoRebirth then action(CFG.rebirthKeywords, CFG.rebirthButtonText) task.wait(CFG.rebirthInterval) end
			if autoLuck then action(CFG.luckKeywords, CFG.luckButtonText) task.wait(CFG.luckInterval) end
			if speedOn then
				local c = char()
				if c then c:FindFirstChildOfClass("Humanoid").WalkSpeed = CFG.walkSpeed end
			end
			if not (autoSell or autoRebirth or autoLuck or speedOn) then task.wait(0.2) end
		else
			task.wait(0.2)
		end
	end
end)

task.spawn(function()
	while true do
		if CFG.noclip then applyNoclip() end
		task.wait(0.5)
	end
end)

--// hotkeys --------------------------------------------------------------

local function flip(name)
	if name == "steal" then autoSteal = not autoSteal if autoSteal then autoTreadmill = false end
	elseif name == "tm" then autoTreadmill = not autoTreadmill if autoTreadmill then autoSteal = false end
	elseif name == "sell" then autoSell = not autoSell
	elseif name == "rebirth" then autoRebirth = not autoRebirth
	elseif name == "luck" then autoLuck = not autoLuck
	elseif name == "speed" then speedOn = not speedOn end
	if _G.__refresh then _G.__refresh() end
end

UIS.InputBegan:Connect(function(input, gp)
	if gp then return end
	local k = input.KeyCode
	if k == Enum.KeyCode.P then
		local p = findPack() if p then tp(p.pos) end
	elseif k == Enum.KeyCode.T then
		local t = findTreadmill() if t then tp(t.pos + Vector3.new(0, 3, 0)) end
	elseif k == Enum.KeyCode.B then
		local b = findBase() if b then tp(b) end
	elseif k == Enum.KeyCode.G then flip("steal")
	elseif k == Enum.KeyCode.H then flip("tm")
	elseif k == Enum.KeyCode.J then flip("sell")
	elseif k == Enum.KeyCode.K then flip("rebirth")
	elseif k == Enum.KeyCode.L then flip("luck")
	elseif k == Enum.KeyCode.V then flip("speed")
	end
end)

--// gui ------------------------------------------------------------------

local gui = Instance.new("ScreenGui")
gui.Name = "AnimePackTP"
gui.ResetOnSpawn = false
gui.Parent = LocalPlayer:WaitForChild("PlayerGui")

local frame = Instance.new("Frame")
frame.Size = UDim2.fromOffset(216, 396)
frame.Position = UDim2.new(0, 20, 0.28, 0)
frame.BackgroundColor3 = Color3.fromRGB(22, 22, 28)
frame.BorderSizePixel = 0
frame.Active = true
frame.Draggable = true
frame.Parent = gui

local corner = Instance.new("UICorner", frame)
corner.CornerRadius = UDim.new(0, 8)

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, 0, 0, 28)
title.BackgroundTransparency = 1
title.Font = Enum.Font.GothamBold
title.TextSize = 13
title.TextColor3 = Color3.fromRGB(235, 235, 245)
title.Text = "STEAL AN ANIME PACK"
title.Parent = frame

local function button(text, y, onClick)
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(1, -20, 0, 28)
	b.Position = UDim2.new(0, 10, 0, y)
	b.BackgroundColor3 = Color3.fromRGB(46, 46, 58)
	b.BorderSizePixel = 0
	b.Font = Enum.Font.GothamMedium
	b.TextSize = 12
	b.TextColor3 = Color3.fromRGB(240, 240, 245)
	b.Text = text
	b.Parent = frame
	local c = Instance.new("UICorner", b)
	c.CornerRadius = UDim.new(0, 6)
	b.MouseButton1Click:Connect(onClick)
	return b
end

local refs = {}
refs.steal   = button("Auto Steal  [G]", 34, function() flip("steal") end)
refs.tm      = button("Auto Treadmill  [H]", 68, function() flip("tm") end)
refs.sell    = button("Auto Sell  [J]", 102, function() flip("sell") end)
refs.rebirth = button("Auto Rebirth  [K]", 136, function() flip("rebirth") end)
refs.luck    = button("Auto Luck  [L]", 170, function() flip("luck") end)
refs.speed   = button("Speed Boost  [V]", 204, function() flip("speed") end)
button("TP to nearest pack  [P]", 242, function()
	local p = findPack() if p then tp(p.pos) end
end)
button("TP to treadmill  [T]", 276, function()
	local t = findTreadmill() if t then tp(t.pos + Vector3.new(0, 3, 0)) end
end)
button("TP to my base  [B]", 310, function()
	local b = findBase() if b then tp(b) end
end)
button("Dump remotes (console)", 344, function()
	for _, r in ipairs(RS:GetDescendants()) do
		if r:IsA("RemoteEvent") or r:IsA("RemoteFunction") then print(r:GetFullName(), r.ClassName) end
	end
	print("--- copy useful names into CFG.remoteArgs ---")
end)

local on = { steal = autoSteal, tm = autoTreadmill, sell = autoSell, rebirth = autoRebirth, luck = autoLuck, speed = speedOn }
local function paint()
	on.steal, on.tm, on.sell, on.rebirth, on.luck, on.speed =
		autoSteal, autoTreadmill, autoSell, autoRebirth, autoLuck, speedOn
	for k, b in pairs(refs) do
		b.BackgroundColor3 = on[k] and Color3.fromRGB(38, 128, 74) or Color3.fromRGB(46, 46, 58)
	end
end
_G.__refresh = paint
task.spawn(function() while true do paint() task.wait(0.2) end end)

--// boot -----------------------------------------------------------------

local c = char()
homePoint = c and c.HumanoidRootPart.Position or Vector3.zero
LocalPlayer.CharacterAdded:Connect(function(newChar)
	newChar:WaitForChild("HumanoidRootPart")
	task.wait(1)
	homePoint = newChar.HumanoidRootPart.Position
	running = true
end)
running = true
