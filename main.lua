-- ============================================================================
-- MASTER DEV HUB v2.0 (v10.1 FIXED BUILD) | PART 1: CORE_ENGINE_AND_SAFETY
-- ============================================================================
if _G.MasterHubShutdown then
	pcall(_G.MasterHubShutdown)
end

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local VirtualInputManager = game:GetService("VirtualInputManager")
local VirtualUser = game:GetService("VirtualUser")
local TextChatService = game:GetService("TextChatService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
local StarterGui = game:GetService("StarterGui")
local GuiService = game:GetService("GuiService")
local CoreGui = nil
pcall(function() CoreGui = game:GetService("CoreGui") end)

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local camera = Workspace.CurrentCamera

local function safeIpairs(tbl)
	if type(tbl) == "table" then
		return ipairs(tbl)
	end
	return function() return nil end
end

local function colorToTbl(c)
	return {
		R = math.floor((c and c.R or 0) * 255 + 0.5),
		G = math.floor((c and c.G or 0) * 255 + 0.5),
		B = math.floor((c and c.B or 0) * 255 + 0.5),
	}
end

local function tblToColor(t, fallback)
	if type(t) == "table" and tonumber(t.R) and tonumber(t.G) and tonumber(t.B) then
		return Color3.fromRGB(
			math.clamp(tonumber(t.R), 0, 255),
			math.clamp(tonumber(t.G), 0, 255),
			math.clamp(tonumber(t.B), 0, 255)
		)
	end
	return fallback
end

local Hub = {
	Alive = true,
	Connections = {},
	Highlights = {},
	CleanupCallbacks = {},
	ResetCallbacks = {},
	Refs = {},

	-- Mutual-Exclusion Lock for Lobby Automation ("DIG", "CATS", or nil)
	LobbyLock = nil,

	-- Console Logging System ("BASIC", "DETAILED", "DEBUG")
	Verbosity = "DETAILED",
	AutoScroll = true,
	LogHistory = {},
	OnLogAdded = nil,

	-- Active Theme Preset & Palette
	ThemePreset = "LowGlareDark",
	Theme = {
		BgMain = Color3.fromRGB(19, 21, 27),
		BgHeader = Color3.fromRGB(25, 28, 36),
		BgCard = Color3.fromRGB(27, 30, 39),
		BgInput = Color3.fromRGB(15, 17, 22),
		BgConsole = Color3.fromRGB(13, 15, 20),
		Border = Color3.fromRGB(48, 54, 70),
		Accent = Color3.fromRGB(99, 132, 255),
		AccentSoft = Color3.fromRGB(42, 54, 92),
		Success = Color3.fromRGB(46, 160, 105),
		Warning = Color3.fromRGB(215, 155, 55),
		Danger = Color3.fromRGB(205, 65, 75),
		TextMain = Color3.fromRGB(238, 241, 248),
		TextSub = Color3.fromRGB(155, 164, 184),
		TextMuted = Color3.fromRGB(105, 114, 134),
	},

	-- Shared Editable Parameters (with Game Defaults)
	Defaults = {
		WalkSpeed = 16,
		StaminaRegen = 1,
		SafeRadius = 20,
		ButtonSafeDist = 28,
		ItemSafeDist = 22,
		ShieldTriggerDist = 20,
		DigDelay = 0.85,
		MoveMode = "TELEPORT", -- "TELEPORT" | "TWEEN" | "WALK"
		ShopFilter = "ALL", -- "ALL" | "SCRAP" | "TOKENS"
		LureItemPolicy = "SAFE COLLECT", -- "SKIP" | "SAFE COLLECT" | "NORMAL"
		DebuffMoveLock = true,
		AntiAfkEnabled = false,
		AntiAfkIntervalSec = 540, -- 9 minutes
		GuardedButtonCooldownSec = 8,
	},
	Config = {
		WalkSpeed = 36,
		StaminaRegen = 15,
		SafeRadius = 20,
		ButtonSafeDist = 28,
		ItemSafeDist = 22,
		ShieldTriggerDist = 20,
		DigDelay = 0.85,
		MoveMode = "TELEPORT", -- "TELEPORT" | "TWEEN" | "WALK"
		ShopFilter = "ALL", -- "ALL" | "SCRAP" | "TOKENS"
		LureItemPolicy = "SAFE COLLECT", -- "SKIP" | "SAFE COLLECT" | "NORMAL"
		DebuffMoveLock = true,
		AntiAfkEnabled = false,
		AntiAfkIntervalSec = 540, -- 9 minutes
		GuardedButtonCooldownSec = 8,
	},

	-- Runtime v10 State
	Runtime = {
		ActiveMoveCount = 0,
		ActiveDebuffLock = false,
		LockReasons = { Debuff = false, SafeHold = false },
		SavedMovement = nil,
		GuardedButtons = {},
		ShieldFallbackBusy = false,
	},

	-- Default Customizable Keybinds (plus [N] Anti-AFK)
	Keybinds = {
		ToggleMenu = Enum.KeyCode.RightShift,
		EntityESP = Enum.KeyCode.X,
		Shield = Enum.KeyCode.C,
		ButtonESP = Enum.KeyCode.V,
		AutoButtons = Enum.KeyCode.B,
		Radar = Enum.KeyCode.U,
		ItemGrab = Enum.KeyCode.L,
		AutoDig = Enum.KeyCode.P,
		CatQuest = Enum.KeyCode.K,
		AntiAfk = Enum.KeyCode.N,
		SpeedBoost = Enum.KeyCode.I,
		Vitals = Enum.KeyCode.O,
		Vision = Enum.KeyCode.J,
		Shutdown = Enum.KeyCode.Equals,
	},
}

local LEVEL_RANK = {
	ERROR = 0,
	BASIC = 1,
	DETAILED = 2,
	DEBUG = 3,
}

function Hub.Log(level, moduleName, msg)
	if not Hub.Alive then return end
	local timestamp = os.date("%H:%M:%S")
	local line = string.format("[%s] [%s] (%s) %s", timestamp, level, moduleName, tostring(msg))

	table.insert(Hub.LogHistory, {level = level, text = line})
	if #Hub.LogHistory > 150 then
		table.remove(Hub.LogHistory, 1)
	end

	local currentRank = LEVEL_RANK[Hub.Verbosity] or 2
	local msgRank = LEVEL_RANK[level] or 2
	if msgRank <= currentRank then
		if level == "ERROR" then
			warn(line)
		else
			print(line)
		end
	end

	if Hub.OnLogAdded then
		pcall(Hub.OnLogAdded, level, line)
	end
end

function Hub.SafeSpawn(moduleName, fn)
	task.spawn(function()
		local ok, err = xpcall(fn, function(e)
			return debug.traceback(tostring(e), 2)
		end)
		if not ok and Hub.Alive then
			Hub.Log("ERROR", moduleName, err)
		end
	end)
end

function Hub.AddConn(conn)
	if conn then
		table.insert(Hub.Connections, conn)
	end
	return conn
end

function Hub.RegisterHighlight(key, hl)
	if Hub.Highlights[key] and Hub.Highlights[key].Parent then
		Hub.Highlights[key]:Destroy()
	end
	Hub.Highlights[key] = hl
	return hl
end

function Hub.RemoveHighlight(key)
	local hl = Hub.Highlights[key]
	if hl and hl.Parent then
		hl:Destroy()
	end
	Hub.Highlights[key] = nil
end

function Hub.RestoreCamera(savedCF)
	if Hub.Spectator and Hub.Spectator.Active then
		Hub.Spectator.Active = false
		Hub.Spectator.Target = nil
	end
	camera.CameraType = Enum.CameraType.Custom
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if hum then camera.CameraSubject = hum end
	if savedCF then camera.CFrame = savedCF end
end

function Hub.UnfreezeCharacter(char)
	if not char then return end
	local root = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	if root and not Hub.Runtime.ActiveDebuffLock then
		root.Anchored = false
		root.AssemblyLinearVelocity = Vector3.zero
	end
	if hum and not Hub.Runtime.ActiveDebuffLock then
		hum.PlatformStand = false
		if hum.WalkSpeed == 0 then
			hum.WalkSpeed = player:GetAttribute("WalkSpeed") or 16
		end
	end
	for _, part in safeIpairs(char:GetDescendants()) do
		if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
			part.LocalTransparencyModifier = 0
			part.Transparency = 0
		elseif part:IsA("Decal") or part:IsA("Texture") then
			part.Transparency = 0
		end
	end
end

function Hub.SafeTeleport(char, targetCF)
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not (char and root) or Hub.Runtime.ActiveDebuffLock then return false end
	Hub.Runtime.ActiveMoveCount += 1
	local ok, err = pcall(function()
		Hub.UnfreezeCharacter(char)
		char:PivotTo(targetCF)
		task.wait(0.12)
		if char == player.Character and root.Parent and Hub.Alive and not Hub.Runtime.ActiveDebuffLock then
			Hub.UnfreezeCharacter(char)
			char:PivotTo(targetCF)
		end
	end)
	Hub.Runtime.ActiveMoveCount = math.max(0, Hub.Runtime.ActiveMoveCount - 1)
	if not ok and Hub.Alive then
		Hub.Log("ERROR", "MOVE", "SafeTeleport failed: " .. tostring(err))
	end
	return ok and not Hub.Runtime.ActiveDebuffLock
end

function Hub.SmoothTeleport(char, targetCF, duration)
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not (char and root) or Hub.Runtime.ActiveDebuffLock then return false end

	duration = duration or 0.35
	Hub.Runtime.ActiveMoveCount += 1
	Hub.UnfreezeCharacter(char)
	root.Anchored = true

	local cfVal = Instance.new("CFrameValue")
	cfVal.Value = char:GetPivot()

	local aborted = false
	local conn = cfVal.Changed:Connect(function(newCF)
		if Hub.Runtime.ActiveDebuffLock or not Hub.Alive or char ~= player.Character or not root.Parent then
			aborted = true
			return
		end
		char:PivotTo(newCF)
	end)

	local tweenInfo = TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local tween = TweenService:Create(cfVal, tweenInfo, {Value = targetCF})
	local completed = false
	tween.Completed:Connect(function()
		completed = true
	end)
	tween:Play()

	local elapsed = 0
	while not completed and not aborted and elapsed < (duration + 0.15) do
		if Hub.Runtime.ActiveDebuffLock or not Hub.Alive or char ~= player.Character or not root.Parent then
			aborted = true
			break
		end
		task.wait(0.03)
		elapsed += 0.03
	end
	if not completed and not aborted then
		pcall(function() tween:Cancel() end)
	end

	conn:Disconnect()
	cfVal:Destroy()

	Hub.Runtime.ActiveMoveCount = math.max(0, Hub.Runtime.ActiveMoveCount - 1)

	if aborted or Hub.Runtime.ActiveDebuffLock or char ~= player.Character or not root.Parent then
		-- If a debuff interrupted the tween, leave the character anchored for the lock.
		if root.Parent and char == player.Character and not Hub.Runtime.ActiveDebuffLock then
			root.Anchored = false
		end
		return false
	end

	root.Anchored = false
	Hub.UnfreezeCharacter(char)
	char:PivotTo(targetCF)
	return true
end

function Hub.MoveByMode(char, targetCF)
	if not (char and targetCF) or Hub.Runtime.ActiveDebuffLock then return false end
	local mode = Hub.Config.MoveMode or "TELEPORT"
	if mode == "TWEEN" then
		local root = char:FindFirstChild("HumanoidRootPart")
		local dist = root and (root.Position - targetCF.Position).Magnitude or 10
		return Hub.SmoothTeleport(char, targetCF, math.clamp(dist / 45, 0.08, 0.85))
	elseif mode == "WALK" then
		local hum = char:FindFirstChildOfClass("Humanoid")
		local root = char:FindFirstChild("HumanoidRootPart")
		if hum and root then
			Hub.Runtime.ActiveMoveCount += 1
			hum:MoveTo(targetCF.Position)
			local t = 0
			while Hub.Alive and not Hub.Runtime.ActiveDebuffLock and t < 4.0 do
				if not root.Parent or (root.Position - targetCF.Position).Magnitude <= 3.5 then
					break
				end
				task.wait(0.08)
				t += 0.08
			end
			Hub.Runtime.ActiveMoveCount = math.max(0, Hub.Runtime.ActiveMoveCount - 1)
			return not Hub.Runtime.ActiveDebuffLock
		end
	end
	return Hub.SafeTeleport(char, targetCF)
end

-- Event-Driven Workspace Cache
Hub.Cache = {
	Prompts = {},
	Entities = {},
}

local function trackDescendant(obj)
	if not Hub.Alive or not obj or not obj.Parent then return end
	if obj:IsA("ProximityPrompt") then
		Hub.Cache.Prompts[obj] = true
	elseif obj:IsA("Model") and obj:FindFirstChildOfClass("Humanoid") and obj ~= player.Character then
		Hub.Cache.Entities[obj] = true
	end
end

local function untrackDescendant(obj)
	Hub.Cache.Prompts[obj] = nil
	Hub.Cache.Entities[obj] = nil
end

task.spawn(function()
	local list = Workspace:GetDescendants()
	for i = 1, #list do
		if not Hub.Alive then return end
		trackDescendant(list[i])
		if i % 400 == 0 then
			task.wait()
		end
	end
end)

Hub.AddConn(Workspace.DescendantAdded:Connect(trackDescendant))
Hub.AddConn(Workspace.DescendantRemoving:Connect(untrackDescendant))

function Hub.IsCharacterAlive(char)
	char = char or player.Character
	if not char or not char.Parent then return false end
	local root = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not (root and hum) then return false end
	return hum.Health > 0 and hum:GetState() ~= Enum.HumanoidStateType.Dead
end

function Hub.TriggerPrompt(prompt, abortCheckFn)
	if not (prompt and prompt.Parent) then return false end

	if prompt.HoldDuration <= 0 then
		local fired = false
		if typeof(fireproximityprompt) == "function" then
			fired = pcall(fireproximityprompt, prompt)
		end
		if not fired then
			local okHold = pcall(function()
				prompt:InputHoldBegin()
				task.wait(0.05)
				prompt:InputHoldEnd()
			end)
			return okHold
		end
		return true
	end

	local completed = false
	local aborted = false
	local okHold, errHold = pcall(function()
		prompt:InputHoldBegin()
		local held = 0
		local targetDur = prompt.HoldDuration + 0.05
		while held < targetDur and Hub.Alive do
			if abortCheckFn and abortCheckFn() then
				aborted = true
				break
			end
			task.wait(0.05)
			held += 0.05
		end
		prompt:InputHoldEnd()
		completed = not aborted
	end)
	if not okHold then
		pcall(function() prompt:InputHoldEnd() end)
		Hub.Log("ERROR", "PROMPT", "Prompt hold failed: " .. tostring(errHold))
	end
	return completed
end

-- Unified hostile list: Workspace.Entities plus monster/statue folders and
-- hostile Humanoid models placed directly in Workspace.
-- Benign NPC filter for loose Workspace Humanoid models. Hostile folders
-- (Entities/Monsters/Statues/Hostiles) remain trusted threat sources.
local BENIGN_NPC_NAME_TOKENS = {
	"cat", "dummy", "npc", "shop", "merchant", "vendor", "keeper",
	"quest", "friendly", "trainer", "guide", "citizen", "villager",
}
local BENIGN_PROMPT_ACTIONS = {
	talk = true, speak = true, dialog = true, dialogue = true,
	shop = true, buy = true, sell = true, trade = true,
	quest = true, drink = true, greet = true, interact = true,
}

local function isBenignDirectHumanoid(model)
	if not model or not model.Parent then return true end
	local cur = model
	while cur and cur ~= Workspace do
		local lowerName = string.lower(tostring(cur.Name or ""))
		if lowerName == "npcs" or lowerName == "kittiespawns" then
			return true
		end
		cur = cur.Parent
	end
	local modelName = string.lower(tostring(model.Name or ""))
	for _, token in ipairs(BENIGN_NPC_NAME_TOKENS) do
		if string.find(modelName, token, 1, true) then
			return true
		end
	end
	local h = model:GetAttribute("Hostile")
	if h == false then return true end
	if model:GetAttribute("Friendly") == true or model:GetAttribute("NPC") == true then
		return true
	end
	for _, desc in safeIpairs(model:GetDescendants()) do
		if desc:IsA("ProximityPrompt") then
			local act = string.lower(tostring(desc.ActionText or ""))
			if BENIGN_PROMPT_ACTIONS[act] then
				return true
			end
		end
	end
	return false
end

function Hub.GetThreatEntries()
	local entries = {}
	local seen = {}
	local function addThreat(obj)
		if not obj or not obj.Parent or seen[obj] then return end
		local anchor = nil
		if obj:IsA("Model") then
			anchor = obj:FindFirstChild("Head") or obj:FindFirstChild("HumanoidRootPart") or obj.PrimaryPart
			if not anchor then anchor = obj:FindFirstChildWhichIsA("BasePart", true) end
		elseif obj:IsA("BasePart") then
			anchor = obj
		end
		if anchor and anchor:IsA("BasePart") then
			seen[obj] = true
			table.insert(entries, { model = obj, part = anchor })
		end
	end

	for _, folderName in ipairs({"Entities", "Monsters", "Statues", "Hostiles"}) do
		local folder = Workspace:FindFirstChild(folderName)
		if folder then
			for _, child in safeIpairs(folder:GetChildren()) do
				addThreat(child)
			end
		end
	end

	for _, obj in safeIpairs(Workspace:GetChildren()) do
		if obj:IsA("Model") and obj ~= player.Character and not Players:GetPlayerFromCharacter(obj)
			and obj:FindFirstChildOfClass("Humanoid") and not isBenignDirectHumanoid(obj) then
			addThreat(obj)
		end
	end

	return entries
end

function Hub.IsPositionSafe(checkPos, ignoreObj, customRadius)
	local radius = customRadius or Hub.Config.SafeRadius or 20

	for _, threat in safeIpairs(Hub.GetThreatEntries()) do
		local eye = threat.part
		if eye and eye:IsA("BasePart") and eye.Parent then
			local toPos = checkPos - eye.Position
			if toPos.Magnitude <= radius then
				local exclude = { player.Character, threat.model }
				if ignoreObj then table.insert(exclude, ignoreObj) end
				local params = RaycastParams.new()
				params.FilterType = Enum.RaycastFilterType.Exclude
				params.FilterDescendantsInstances = exclude
				local hit = Workspace:Raycast(eye.Position, toPos, params)
				if not hit or not hit.Instance.CanCollide then
					return false
				end
			end
		end
	end
	return true
end

local function findClearSurfaceNear(basePos, yOffset, maxUp, maxDown)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = {player.Character}

	local upCheck = Workspace:Raycast(basePos + Vector3.new(0, 1, 0), Vector3.new(0, (maxUp or 14) + math.max(0, yOffset), 0), params)
	local ceilY = upCheck and (upCheck.Position.Y - 3.2) or (basePos.Y + (maxUp or 14) + math.max(0, yOffset))

	local probeOrigin = Vector3.new(basePos.X, math.min(basePos.Y + yOffset + 4, ceilY), basePos.Z)
	local downHit = Workspace:Raycast(probeOrigin, Vector3.new(0, -(maxDown or 36), 0), params)
	if downHit then
		local safeY = math.min(downHit.Position.Y + 3.1, ceilY)
		return CFrame.new(basePos.X, safeY, basePos.Z)
	end
	return nil
end

function Hub.FindSafestReturnCFrame(startCF, anchors, customRadius)
	local radius = customRadius or Hub.Config.SafeRadius or 20
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	startCF = startCF or (root and root.CFrame) or CFrame.identity

	-- Tier 1: Original position
	if Hub.IsPositionSafe(startCF.Position, nil, radius) then
		return startCF
	end

	-- Tier 2A: Safe button/item anchors
	if type(anchors) == "table" then
		for i = #anchors, 1, -1 do
			local cf = anchors[i]
			if typeof(cf) == "CFrame" and Hub.IsPositionSafe(cf.Position, nil, radius) then
				return cf
			end
		end
	end

	-- Tier 2B: Height-shifted original spot (+Y / -Y with clearance)
	for _, dy in ipairs({10, 18, -10, -18}) do
		local shifted = findClearSurfaceNear(startCF.Position, dy, 12, 20)
		if shifted and Hub.IsPositionSafe(shifted.Position, nil, radius * 0.85) then
			return shifted
		end
	end

	-- Tier 3: Furthest walkable / elevated floor around start position
	local bestFloor = nil
	local bestThreatDist = -1
	local threats = Hub.GetThreatEntries()
	for _, r in ipairs({18, 32, 46}) do
		for deg = 0, 315, 45 do
			local rad = math.rad(deg)
			local testOrigin = startCF.Position + Vector3.new(math.cos(rad) * r, 6, math.sin(rad) * r)
			local floorCF = findClearSurfaceNear(testOrigin, 8, 18, 40)
			if floorCF and Hub.IsPositionSafe(floorCF.Position, nil, radius * 0.7) then
				local minD = math.huge
				for _, threat in safeIpairs(threats) do
					local eRoot = threat.part
					if eRoot and eRoot:IsA("BasePart") then
						minD = math.min(minD, (floorCF.Position - eRoot.Position).Magnitude)
					end
				end
				if minD > bestThreatDist then
					bestThreatDist = minD
					bestFloor = floorCF
				end
			end
		end
	end
	if bestFloor then
		return bestFloor
	end

	-- Tier 4: Temporary above-map / outside offset hold (ceiling-checked)
	local aboveHold = findClearSurfaceNear(startCF.Position, 24, 30, 8)
	if aboveHold then
		return aboveHold
	end
	return CFrame.new(startCF.Position + Vector3.new(0, 22, 0))
end

-- Trance / Ashen / Lure Debuff Detection & Lock
local PULL_DEBUFF_NAMES = {
	trance = true,
	ashen = true,
	lure = true,
	lured = true,
	luredface = true,
	tranceface = true,
	ashenface = true,
}

local function safeProp(obj, propName)
	local ok, val = pcall(function() return obj[propName] end)
	if ok then return val end
	return nil
end

local function isGuiOrEffectActive(obj)
	if not obj or not obj.Parent then return false end

	if obj:IsA("GuiObject") then
		local cur = obj
		while cur and cur ~= playerGui do
			if cur:IsA("GuiObject") then
				if cur.Visible == false then return false end
			elseif cur:IsA("LayerCollector") then
				if cur.Enabled == false then return false end
			end
			cur = cur.Parent
		end
		if obj:IsA("ImageLabel") or obj:IsA("ImageButton") then
			if (obj.ImageTransparency or 0) >= 0.985 then return false end
		elseif obj:IsA("TextLabel") or obj:IsA("TextButton") or obj:IsA("TextBox") then
			if obj.Text == "" then return false end
		end
		return true
	end

	if obj:IsA("LayerCollector") then
		return obj.Enabled == true
	end
	if obj:IsA("ParticleEmitter") or obj:IsA("Beam") or obj:IsA("Trail") or obj:IsA("Light") then
		return obj.Enabled == true
	end
	if obj:IsA("Decal") or obj:IsA("Texture") then
		return (obj.Transparency or 0) < 0.985
	end

	local enabled = safeProp(obj, "Enabled")
	if type(enabled) == "boolean" and not enabled then return false end
	local transparency = safeProp(obj, "Transparency")
	if type(transparency) == "number" and transparency >= 0.985 then return false end
	return true
end

local function isTruthyDebuffAttr(v)
	if v == nil or v == false then return false end
	if type(v) == "number" then return v ~= 0 end
	if type(v) == "string" then
		local s = string.lower(v)
		return s ~= "" and s ~= "false" and s ~= "0" and s ~= "none"
	end
	return true
end

local EXCLUDED_DEBUFF_GUI_NAMES = {
	inventoryframe = true,
	dialogframe = true,
	pathholder = true,
	shopframe = true,
	shopstallframe = true,
	masterdevhubv2 = true,
}
local debuffScanStack = {}

-- Scans one GUI subtree, pruning the hub's own window and game panels that can
-- never hold a Trance/Ashen/Lure indicator. Avoids walking every ancestor name
-- and avoids pcall property reads for nodes that are not relevant.
local function scanGuiSubtreeForPullDebuff(root)
	table.clear(debuffScanStack)
	debuffScanStack[1] = root
	local top = 1
	while top > 0 do
		local obj = debuffScanStack[top]
		debuffScanStack[top] = nil
		top -= 1
		local lname = string.lower(obj.Name)
		if not EXCLUDED_DEBUFF_GUI_NAMES[lname] then
			if PULL_DEBUFF_NAMES[lname] and isGuiOrEffectActive(obj) then
				return true
			end
			if (obj:IsA("TextLabel") or obj:IsA("TextButton")) and isGuiOrEffectActive(obj) then
				local t = string.lower(obj.Text or "")
				if t == "trance" or t == "ashen" or t == "lure" then
					return true
				end
			end
			for _, child in ipairs(obj:GetChildren()) do
				top += 1
				debuffScanStack[top] = child
			end
		end
	end
	return false
end

function Hub.HasActivePullDebuff()
	local char = player.Character
	if not char then return false end

	local head = char:FindFirstChild("Head")
	if head then
		local luredFace = head:FindFirstChild("LuredFace")
		if luredFace and isGuiOrEffectActive(luredFace) then return true end
		local statusBar = head:FindFirstChild("StatusBar")
		local holder = statusBar and statusBar:FindFirstChild("Holder")
		local luredBadge = holder and holder:FindFirstChild("Lured")
		if luredBadge and isGuiOrEffectActive(luredBadge) then return true end
	end

	for k, v in pairs(char:GetAttributes()) do
		if isTruthyDebuffAttr(v) and PULL_DEBUFF_NAMES[string.lower(tostring(k))] then return true end
	end
	for k, v in pairs(player:GetAttributes()) do
		if isTruthyDebuffAttr(v) and PULL_DEBUFF_NAMES[string.lower(tostring(k))] then return true end
	end

	if scanGuiSubtreeForPullDebuff(char) then return true end

	for _, top in ipairs(playerGui:GetChildren()) do
		if top ~= Hub.Gui and scanGuiSubtreeForPullDebuff(top) then
			return true
		end
	end

	return false
end

local function applyDebuffLockConstraints()
	local char = player.Character
	if not char then return end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local root = char:FindFirstChild("HumanoidRootPart")

	if not Hub.Runtime.SavedMovement and hum then
		Hub.Runtime.SavedMovement = {
			Character = char,
			WalkSpeed = hum.WalkSpeed,
			JumpPower = hum.JumpPower,
			UseJumpPower = hum.UseJumpPower,
			AutoRotate = hum.AutoRotate,
		}
	elseif Hub.Runtime.SavedMovement then
		Hub.Runtime.SavedMovement.Character = char
	end

	if hum then
		hum.WalkSpeed = 0
		hum.JumpPower = 0
		hum.AutoRotate = false
		pcall(function() hum:Move(Vector3.zero, false) end)
	end
	if root then
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
		root.Anchored = true
	end
end

local function releaseDebuffLockConstraints()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local saved = Hub.Runtime.SavedMovement

	if root then
		root.Anchored = false
		root.AssemblyLinearVelocity = Vector3.zero
	end
	if hum then
		hum.AutoRotate = (saved and saved.AutoRotate ~= nil) and saved.AutoRotate or true
		hum.WalkSpeed = (saved and saved.WalkSpeed) or (player:GetAttribute("WalkSpeed") or 16)
		if saved and saved.UseJumpPower ~= nil then
			hum.UseJumpPower = saved.UseJumpPower
		end
		if saved and saved.JumpPower ~= nil then
			hum.JumpPower = saved.JumpPower
		elseif hum.JumpPower == 0 then
			hum.JumpPower = 50
		end
	end
	Hub.Runtime.SavedMovement = nil
end

function Hub.ApplyDebuffLock()
	local reasons = Hub.Runtime.LockReasons
	local shouldLock = (reasons and (reasons.Debuff or reasons.SafeHold)) and true or false

	if shouldLock then
		if not Hub.Runtime.ActiveDebuffLock then
			Hub.Runtime.ActiveDebuffLock = true
		end
		-- Re-apply every reconciliation so a respawned/new character is also locked.
		applyDebuffLockConstraints()
	else
		if Hub.Runtime.ActiveDebuffLock then
			Hub.Runtime.ActiveDebuffLock = false
			releaseDebuffLockConstraints()
		else
			Hub.Runtime.SavedMovement = nil
		end
	end
end

function Hub.SetDebuffLock(locked, reason)
	if not Hub.Runtime.LockReasons then
		Hub.Runtime.LockReasons = { Debuff = false, SafeHold = false }
	end
	if reason then
		Hub.Runtime.LockReasons[reason] = locked and true or false
	else
		-- No source means a full clear (used by shutdown / explicit unlock-all).
		Hub.Runtime.LockReasons.Debuff = false
		Hub.Runtime.LockReasons.SafeHold = false
	end
	Hub.ApplyDebuffLock()
end

function Hub.IsItemLureImbued(item)
	if not item then return false end
	if item:GetAttribute("AnglerTrap") == true then return true end
	for _, desc in safeIpairs(item:GetDescendants()) do
		if desc:IsA("ParticleEmitter") and desc.Name == "AnglerTrapParticle" and desc.Enabled then
			return true
		end
		if desc:GetAttribute("AnglerTrap") == true then
			return true
		end
	end
	return false
end
-- ============================================================================
-- MASTER DEV HUB v2.0 (v10.1 FIXED BUILD) | PART 2: CONFIG, UI SHELL & ROUND TAB
-- ============================================================================
local CONFIG_FILE = "MasterDevHubV2_Config.json"
local CONFIG_ENUM_VALUES = {
	MoveMode = { TELEPORT = true, TWEEN = true, WALK = true },
	ShopFilter = { ALL = true, SCRAP = true, TOKENS = true },
	LureItemPolicy = { SKIP = true, ["SAFE COLLECT"] = true, NORMAL = true },
}
local CONFIG_NUMBER_BOUNDS = {
	WalkSpeed = { 16, 150 },
	StaminaRegen = { 1, 100 },
	SafeRadius = { 1, 200 },
	ButtonSafeDist = { 5, 120 },
	ItemSafeDist = { 5, 120 },
	ShieldTriggerDist = { 5, 120 },
	DigDelay = { 0.2, 5.0 },
	AntiAfkIntervalSec = { 60, 3600 },
	GuardedButtonCooldownSec = { 0.5, 60 },
}

function Hub.SaveConfig()
	if typeof(writefile) ~= "function" then return end
	local saveData = {
		Config = Hub.Config,
		Keybinds = {},
		ThemePreset = Hub.ThemePreset,
		Theme = {},
	}
	for k, c in pairs(Hub.Theme) do
		if typeof(c) == "Color3" then
			saveData.Theme[k] = colorToTbl(c)
		end
	end
	for name, key in pairs(Hub.Keybinds) do
		saveData.Keybinds[name] = key.Name
	end

	local success, encoded = pcall(function()
		return HttpService:JSONEncode(saveData)
	end)

	if success then
		pcall(writefile, CONFIG_FILE, encoded)
		Hub.Log("DETAILED", "CONFIG", "Saved configuration, keybinds & theme to file.")
	end
end

function Hub.LoadConfig()
	if typeof(readfile) ~= "function" or typeof(isfile) ~= "function" then return end
	if not isfile(CONFIG_FILE) then return end

	local success, raw = pcall(readfile, CONFIG_FILE)
	if not success or not raw then return end

	local decodedSuccess, decoded = pcall(function()
		return HttpService:JSONDecode(raw)
	end)

	if decodedSuccess and decoded then
		if decoded.Config then
			for k, v in pairs(decoded.Config) do
				local current = Hub.Config[k]
				if current ~= nil and type(v) == type(current) then
					if type(v) == "number" then
						if v == v and v ~= math.huge and v ~= -math.huge then
							local bounds = CONFIG_NUMBER_BOUNDS[k]
							if bounds then v = math.clamp(v, bounds[1], bounds[2]) end
							Hub.Config[k] = v
						end
					elseif type(v) == "string" then
						local allowed = CONFIG_ENUM_VALUES[k]
						if not allowed or allowed[v] then Hub.Config[k] = v end
					else
						Hub.Config[k] = v
					end
				end
			end
		end
		if decoded.Keybinds then
			for name, keyName in pairs(decoded.Keybinds) do
				if Hub.Keybinds[name] and Enum.KeyCode[keyName] then
					Hub.Keybinds[name] = Enum.KeyCode[keyName]
				end
			end
		end
		if decoded.ThemePreset then
			Hub.ThemePreset = decoded.ThemePreset
		end
		if decoded.Theme then
			for k, cTbl in pairs(decoded.Theme) do
				if Hub.Theme[k] ~= nil then
					Hub.Theme[k] = tblToColor(cTbl, Hub.Theme[k])
				end
			end
		end
		Hub.Log("BASIC", "CONFIG", "Loaded saved configuration, keybinds & theme from file.")
	end
end

Hub.LoadConfig()

function Hub.ResetAllStats()
	for k, v in pairs(Hub.Defaults) do
		Hub.Config[k] = v
	end
	for _, resetFn in safeIpairs(Hub.ResetCallbacks) do
		pcall(resetFn)
	end
	Hub.SaveConfig()
	Hub.Log("BASIC", "SYSTEM", "All stats, v10 settings, modifiers & UI states reset to defaults.")
end

function Hub.Shutdown()
	if not Hub.Alive then return end
	Hub.SaveConfig()
	Hub.Alive = false
	Hub.LobbyLock = nil
	Hub.Runtime.ShieldFallbackBusy = false
	Hub.SetDebuffLock(false)
	if Hub.Lobby then
		Hub.Lobby.AutoDigOn = false
		Hub.Lobby.AutoCatOn = false
	end
	if Hub.Round then
		Hub.Round.AutoButtonsOn = false
		Hub.Round.VendingEspOn = false
		Hub.Round.ShopEspOn = false
	end
	if Hub.Items then
		Hub.Items.Collecting = false
	end

	for _, fn in safeIpairs(Hub.CleanupCallbacks) do
		pcall(fn)
	end
	for _, conn in safeIpairs(Hub.Connections) do
		if typeof(conn) == "RBXScriptConnection" and conn.Connected then
			conn:Disconnect()
		elseif type(conn) == "thread" then
			pcall(task.cancel, conn)
		end
	end
	table.clear(Hub.Connections)

	for _, hl in pairs(Hub.Highlights) do
		if hl and hl.Parent then hl:Destroy() end
	end
	table.clear(Hub.Highlights)

	Hub.UnfreezeCharacter(player.Character)
	Hub.RestoreCamera(nil)

	local oldGui = playerGui:FindFirstChild("MasterDevHubV2")
	if oldGui then
		oldGui.Enabled = false
		task.defer(function()
			if oldGui and oldGui.Parent then
				oldGui:Destroy()
			end
		end)
	end

	_G.MasterHubShutdown = nil
	print("[MasterDevHub] Completely shut down & unloaded.")
end
_G.MasterHubShutdown = Hub.Shutdown

-- ============================================================================
-- UI SHELL, THEME REGISTRY, TABS & CONSOLE
-- ============================================================================
local T = Hub.Theme
local R = Hub.Refs
R.Frames = {}
R.Buttons = {}
R.Strokes = {}
R.Inputs = {}
R.Labels = {}

local function trackFrame(frame, role)
	if frame and role then
		table.insert(R.Frames, {obj = frame, role = role})
	end
	return frame
end

local function trackStroke(stroke, role)
	if stroke and role then
		table.insert(R.Strokes, {obj = stroke, role = role})
	end
	return stroke
end

local function trackLabel(lbl, role)
	if lbl and role then
		table.insert(R.Labels, {obj = lbl, role = role})
	end
	return lbl
end

local main

-- Keep GUI construction in a lexical block so its many UI locals do not remain
-- active toward Luau's 200-local limit at the main-chunk level.
do
local gui = Instance.new("ScreenGui")
gui.Name = "MasterDevHubV2"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = playerGui
Hub.Gui = gui

function Hub.StyleCard(frame, radius, strokeColor, bgRole)
	local c = Instance.new("UICorner", frame)
	c.CornerRadius = UDim.new(0, radius or 8)
	local s = Instance.new("UIStroke", frame)
	s.Color = strokeColor or T.Border
	s.Thickness = 1
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border

	if bgRole then
		trackFrame(frame, bgRole)
	end
	trackStroke(s, strokeColor == T.Accent and "accent" or "border")
	return frame
end

function Hub.MakeButton(parent, text, bgColor, textColor)
	local btn = Instance.new("TextButton", parent)
	btn.BackgroundColor3 = bgColor or T.BgCard
	btn.Text = text
	btn.TextColor3 = textColor or T.TextMain
	btn.Font = Enum.Font.GothamSemibold
	btn.TextSize = 11
	btn.AutoButtonColor = true
	Hub.StyleCard(btn, 6, T.Border)
	table.insert(R.Buttons, btn)
	return btn
end

function Hub.RenderCompactList(container, entries, emptyText, rowHeight, makeRowFn)
	for _, ch in safeIpairs(container:GetChildren()) do
		if ch:IsA("Frame") or ch:IsA("TextLabel") then
			ch:Destroy()
		end
	end

	local count = type(entries) == "table" and #entries or 0
	if count == 0 then
		local emptyLbl = Instance.new("TextLabel", container)
		emptyLbl.Name = "SingleEmptyState"
		emptyLbl.Size = UDim2.new(1, 0, 0, 20)
		emptyLbl.BackgroundTransparency = 1
		emptyLbl.Text = emptyText or "None detected."
		emptyLbl.TextColor3 = T.TextMuted
		emptyLbl.Font = Enum.Font.Code
		emptyLbl.TextSize = 9
		emptyLbl.TextXAlignment = Enum.TextXAlignment.Left
		return
	end

	for idx, entry in ipairs(entries) do
		local row = makeRowFn(entry, idx, rowHeight or 24)
		if row then
			row.Parent = container
		end
	end
end

-- Returns true only when obj and every ancestor up to playerGui are visible/enabled.
local function isGuiVisibleInTree(obj)
	if not (obj and obj.Parent) then return false end
	local cur = obj
	while cur and cur ~= playerGui do
		if cur:IsA("GuiObject") and cur.Visible == false then return false end
		if cur:IsA("LayerCollector") and cur.Enabled == false then return false end
		cur = cur.Parent
	end
	return cur == playerGui
end

-- Replaces the tiny native scrollbar with a thicker, high-contrast custom thumb
-- and a controlled mouse-wheel step so the debug console and tabs are easy to use.
local function attachSmoothScroll(scroll, wheelStep, onUserScroll)
	wheelStep = wheelStep or 46
	local fullSize = scroll.Size
	-- Reserve a 14px gutter inside the scrolling viewport for the custom bar so
	-- rows never render underneath the thumb.
	scroll.Size = UDim2.new(fullSize.X.Scale, fullSize.X.Offset - 14, fullSize.Y.Scale, fullSize.Y.Offset)
	scroll.ScrollingEnabled = false
	scroll.ScrollBarThickness = 0
	scroll.ClipsDescendants = true

	local host = Instance.new("Frame", scroll.Parent)
	host.Name = "SmoothBarHost"
	host.Size = fullSize
	host.Position = scroll.Position
	host.BackgroundTransparency = 1
	host.Active = false
	host.ZIndex = 30

	local track = Instance.new("Frame", host)
	track.Name = "Track"
	track.AnchorPoint = Vector2.new(1, 0)
	track.Position = UDim2.new(1, -3, 0, 4)
	track.Size = UDim2.new(0, 10, 1, -8)
	track.BackgroundColor3 = T.BgInput
	track.BackgroundTransparency = 0.25
	track.BorderSizePixel = 0
	track.ZIndex = 31
	track.Active = true
	local trackCorner = Instance.new("UICorner", track)
	trackCorner.CornerRadius = UDim.new(1, 0)
	trackFrame(track, "BgInput")

	local thumb = Instance.new("Frame", track)
	thumb.Name = "Thumb"
	thumb.AnchorPoint = Vector2.new(0.5, 0)
	thumb.Position = UDim2.new(0.5, 0, 0, 0)
	thumb.Size = UDim2.new(1, 0, 0, 28)
	thumb.BackgroundColor3 = T.Accent
	thumb.BackgroundTransparency = 0.05
	thumb.BorderSizePixel = 0
	thumb.ZIndex = 32
	thumb.Active = true
	local thumbCorner = Instance.new("UICorner", thumb)
	thumbCorner.CornerRadius = UDim.new(1, 0)
	trackFrame(thumb, "Accent")

	local function getMetrics()
		local windowY = scroll.AbsoluteWindowSize.Y
		local canvasY = scroll.AbsoluteCanvasSize.Y
		if windowY <= 0 then windowY = scroll.AbsoluteSize.Y end
		if canvasY < windowY then canvasY = windowY end
		local trackY = track.AbsoluteSize.Y
		local maxScroll = math.max(0, canvasY - windowY)
		local ratio = (canvasY > 0) and (windowY / canvasY) or 1
		local thumbY = math.clamp(trackY * ratio, 26, math.max(26, trackY))
		return windowY, canvasY, trackY, maxScroll, thumbY
	end

	local lastThumbH = -1
	local lastThumbPos = -1
	local lastBarVisible = nil
	local lastTrackTrans = nil
	local function updateThumb()
		if not (host.Parent and track.Parent and thumb.Parent) then return end
		local _, _, trackY, maxScroll, thumbY = getMetrics()
		local span = math.max(1, trackY - thumbY)
		local rel = (maxScroll > 0) and math.clamp(scroll.CanvasPosition.Y / maxScroll, 0, 1) or 0
		local pos = math.floor(rel * span + 0.5)
		local visible = maxScroll > 0.5
		if thumbY ~= lastThumbH then
			lastThumbH = thumbY
			thumb.Size = UDim2.new(1, 0, 0, thumbY)
		end
		if pos ~= lastThumbPos then
			lastThumbPos = pos
			thumb.Position = UDim2.new(0.5, 0, 0, pos)
		end
		if visible ~= lastBarVisible then
			lastBarVisible = visible
			thumb.Visible = visible
		end
		local trackTrans = visible and 0.25 or 1
		if trackTrans ~= lastTrackTrans then
			lastTrackTrans = trackTrans
			track.BackgroundTransparency = trackTrans
		end
	end

	local function setCanvasY(y)
		local _, _, _, maxScroll = getMetrics()
		local clamped = math.clamp(y, 0, maxScroll)
		if math.abs(scroll.CanvasPosition.Y - clamped) > 0.01 then
			scroll.CanvasPosition = Vector2.new(0, clamped)
		end
		updateThumb()
	end

	local function userScrolled()
		if onUserScroll then pcall(onUserScroll) end
	end

	local dragging = false
	local dragStartMouseY = 0
	local dragStartCanvasY = 0
	local dragWindow = nil

	-- Roblox's legacy Draggable captures mouse drags from descendants too, so
	-- grabbing the scrollbar thumb used to drag the whole hub window instead.
	-- Temporarily disable the draggable ancestor while interacting with the bar.
	local function suppressWindowDrag()
		dragWindow = nil
		local cur = host.Parent
		while cur and cur ~= playerGui do
			if cur:IsA("GuiObject") and cur.Draggable then
				dragWindow = cur
				pcall(function() cur.Draggable = false end)
			end
			cur = cur.Parent
		end
	end

	local function restoreWindowDrag()
		if dragWindow then
			local win = dragWindow
			dragWindow = nil
			pcall(function()
				if win and win.Parent then win.Draggable = true end
			end)
		end
	end

	local function pointInScrollRect(px, py)
		local ap, asz = scroll.AbsolutePosition, scroll.AbsoluteSize
		return px >= ap.X and px <= ap.X + asz.X and py >= ap.Y and py <= ap.Y + asz.Y
	end

	local function isMouseOverScroll()
		local mp = UserInputService:GetMouseLocation()
		-- ScreenGui.AbsolutePosition may or may not include the topbar inset
		-- depending on how the game/executor reports mouse coordinates. Accept
		-- both coordinate spaces, then fall back to the engine's own GUI hit test.
		if pointInScrollRect(mp.X, mp.Y) then return true end
		local okInset, inset = pcall(function() return GuiService:GetGuiInset() end)
		if okInset and inset then
			if pointInScrollRect(mp.X - inset.X, mp.Y - inset.Y) then return true end
		end
		local okObjs, objs = pcall(function() return UserInputService:GetGuiObjectsAtPosition(mp.X, mp.Y) end)
		if okObjs and type(objs) == "table" then
			for _, obj in ipairs(objs) do
				if obj == scroll or obj == host or obj:IsDescendantOf(scroll) or obj:IsDescendantOf(host) then
					return true
				end
			end
		end
		return false
	end

	track.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			suppressWindowDrag()
			local _, _, trackY, maxScroll = getMetrics()
			if maxScroll > 0 and trackY > 0 then
				local relY = math.clamp((input.Position.Y - track.AbsolutePosition.Y) / trackY, 0, 1)
				setCanvasY(relY * maxScroll)
				userScrolled()
			end
			restoreWindowDrag()
		end
	end)

	thumb.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			suppressWindowDrag()
			dragging = true
			dragStartMouseY = input.Position.Y
			dragStartCanvasY = scroll.CanvasPosition.Y
			userScrolled()
		end
	end)

	Hub.AddConn(UserInputService.InputChanged:Connect(function(input)
		local itype = input.UserInputType
		if itype == Enum.UserInputType.MouseWheel then
			if not isGuiVisibleInTree(scroll) then return end
			if isMouseOverScroll() then
				setCanvasY(scroll.CanvasPosition.Y - input.Position.Z * wheelStep)
				userScrolled()
			end
		elseif dragging and (itype == Enum.UserInputType.MouseMovement or itype == Enum.UserInputType.Touch) then
			if not isGuiVisibleInTree(scroll) then return end
			local _, _, trackY, maxScroll, thumbY = getMetrics()
			local span = math.max(1, trackY - thumbY)
			local delta = input.Position.Y - dragStartMouseY
			setCanvasY(dragStartCanvasY + (delta / span) * maxScroll)
		end
	end))

	Hub.AddConn(UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			if dragging then
				dragging = false
				restoreWindowDrag()
			end
		end
	end))

	local thumbRefreshScheduled = false
	local function refreshThumb()
		updateThumb()
		if thumbRefreshScheduled then return end
		thumbRefreshScheduled = true
		task.defer(function()
			thumbRefreshScheduled = false
			updateThumb()
		end)
	end
	scroll:GetPropertyChangedSignal("CanvasPosition"):Connect(refreshThumb)
	scroll:GetPropertyChangedSignal("CanvasSize"):Connect(refreshThumb)
	scroll:GetPropertyChangedSignal("AbsoluteSize"):Connect(refreshThumb)
	scroll:GetPropertyChangedSignal("AbsoluteCanvasSize"):Connect(refreshThumb)
	scroll:GetPropertyChangedSignal("AbsoluteWindowSize"):Connect(refreshThumb)

	task.defer(updateThumb)
	return {
		Update = updateThumb,
		Reset = function() task.defer(updateThumb) end,
		Host = host,
		Track = track,
		Thumb = thumb,
	}
end

-- Adds a bottom-right drag grip so any panel can be resized without touching layout code.
local function attachResizeGrip(win, minW, minH, onResize)
	minW = minW or 360
	minH = minH or 260
	local grip = Instance.new("TextButton", win)
	grip.Name = "ResizeGrip"
	grip.AnchorPoint = Vector2.new(1, 1)
	grip.Position = UDim2.new(1, -4, 1, -4)
	grip.Size = UDim2.new(0, 22, 0, 22)
	grip.BackgroundColor3 = T.BgHeader
	grip.BackgroundTransparency = 0.25
	grip.AutoButtonColor = false
	grip.Text = "◢"
	grip.TextColor3 = T.TextSub
	grip.Font = Enum.Font.GothamBold
	grip.TextSize = 11
	grip.TextXAlignment = Enum.TextXAlignment.Right
	grip.TextYAlignment = Enum.TextYAlignment.Bottom
	grip.ZIndex = 60
	grip.Active = true
	Hub.StyleCard(grip, 5, T.Border)
	trackFrame(grip, "BgHeader")
	trackLabel(grip, "TextSub")

	local resizing = false
	local dead = false
	local startPos = Vector2.new()
	local startSize = Vector2.new()
	win.Destroying:Connect(function() dead = true; resizing = false end)

	local wasDraggable = win.Draggable
	grip.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			resizing = true
			startPos = input.Position
			startSize = win.AbsoluteSize
			wasDraggable = win.Draggable
			win.Draggable = false
		end
	end)

	Hub.AddConn(UserInputService.InputChanged:Connect(function(input)
		if dead or not resizing then return end
		if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then return end
		if not win.Parent then resizing = false return end
		local viewport = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
		local maxW = math.max(minW, viewport.X - 16)
		local maxH = math.max(minH, viewport.Y - 16)
		local newW = math.clamp(startSize.X + (input.Position.X - startPos.X), minW, maxW)
		local newH = math.clamp(startSize.Y + (input.Position.Y - startPos.Y), minH, maxH)
		win.Size = UDim2.new(0, math.floor(newW + 0.5), 0, math.floor(newH + 0.5))
		if onResize then pcall(onResize, newW, newH) end
	end))

	Hub.AddConn(UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			if resizing then
				resizing = false
				if not dead and win.Parent then
					win.Draggable = wasDraggable
					if onResize then pcall(onResize, win.AbsoluteSize.X, win.AbsoluteSize.Y) end
				end
			end
		end
	end))

	return grip
end

-- Window dragging is limited to a dedicated handle (title label) instead of
-- GuiObject.Draggable. Roblox's legacy Draggable moves a window from mouse
-- drags started on ANY descendant, including a custom scrollbar thumb; our own
-- handle-only drag guarantees scrollbar and resize-grip gestures never move
-- the window and cannot leave the engine's drag state stuck.
local function attachWindowDrag(win, handle)
	if not (win and handle) then return end
	win.Draggable = false
	handle.Active = true
	local dragging = false
	local dead = false
	local startMouse = Vector2.new()
	local startAbsPos = Vector2.new()
	local startPos = UDim2.new()
	local startSize = Vector2.new()
	win.Destroying:Connect(function()
		dead = true
		dragging = false
	end)

	handle.InputBegan:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then return end
		if dead or not win.Parent then return end
		dragging = true
		startMouse = input.Position
		startAbsPos = win.AbsolutePosition
		startPos = win.Position
		startSize = win.AbsoluteSize
	end)

	Hub.AddConn(UserInputService.InputChanged:Connect(function(input)
		if not dragging or dead then return end
		if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then return end
		if not win.Parent then
			dragging = false
			return
		end
		local viewport = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
		local targetX = startAbsPos.X + (input.Position.X - startMouse.X)
		local targetY = startAbsPos.Y + (input.Position.Y - startMouse.Y)
		local keepVisible = 90
		local maxX = math.max(0, viewport.X - keepVisible)
		local maxY = math.max(0, viewport.Y - 44)
		local clampedX = math.clamp(targetX, -(startSize.X - keepVisible), maxX)
		local clampedY = math.clamp(targetY, 0, maxY)
		local dx = clampedX - startAbsPos.X
		local dy = clampedY - startAbsPos.Y
		win.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + dx, startPos.Y.Scale, startPos.Y.Offset + dy)
	end))

	Hub.AddConn(UserInputService.InputEnded:Connect(function(input)
		if not dragging then return end
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end))
end

Hub.ThemePresets = {
	LowGlareDark = {
		BgMain = Color3.fromRGB(19, 21, 27),
		BgHeader = Color3.fromRGB(25, 28, 36),
		BgCard = Color3.fromRGB(27, 30, 39),
		BgInput = Color3.fromRGB(15, 17, 22),
		BgConsole = Color3.fromRGB(13, 15, 20),
		Border = Color3.fromRGB(48, 54, 70),
		Accent = Color3.fromRGB(99, 132, 255),
		AccentSoft = Color3.fromRGB(42, 54, 92),
		Success = Color3.fromRGB(46, 160, 105),
		Warning = Color3.fromRGB(215, 155, 55),
		Danger = Color3.fromRGB(205, 65, 75),
		TextMain = Color3.fromRGB(238, 241, 248),
		TextSub = Color3.fromRGB(155, 164, 184),
		TextMuted = Color3.fromRGB(105, 114, 134),
	},
	CyberNeon = {
		BgMain = Color3.fromRGB(12, 16, 24),
		BgHeader = Color3.fromRGB(17, 23, 34),
		BgCard = Color3.fromRGB(20, 28, 40),
		BgInput = Color3.fromRGB(9, 12, 18),
		BgConsole = Color3.fromRGB(8, 11, 16),
		Border = Color3.fromRGB(0, 145, 135),
		Accent = Color3.fromRGB(0, 255, 200),
		AccentSoft = Color3.fromRGB(0, 70, 60),
		Success = Color3.fromRGB(46, 180, 125),
		Warning = Color3.fromRGB(235, 170, 65),
		Danger = Color3.fromRGB(220, 75, 95),
		TextMain = Color3.fromRGB(225, 255, 248),
		TextSub = Color3.fromRGB(125, 210, 195),
		TextMuted = Color3.fromRGB(80, 135, 130),
	},
}

function Hub.ApplyTheme(presetName, skipSave)
	if presetName and Hub.ThemePresets[presetName] then
		Hub.ThemePreset = presetName
		for k, v in pairs(Hub.ThemePresets[presetName]) do
			T[k] = v
		end
	else
		Hub.ThemePreset = "Custom"
	end

	for i = #R.Frames, 1, -1 do
		local item = R.Frames[i]
		if item.obj and item.obj.Parent then
			if T[item.role] then
				item.obj.BackgroundColor3 = T[item.role]
			end
		else
			table.remove(R.Frames, i)
		end
	end

	for i = #R.Strokes, 1, -1 do
		local item = R.Strokes[i]
		if item.obj and item.obj.Parent then
			item.obj.Color = (item.role == "accent") and T.Accent or T.Border
		else
			table.remove(R.Strokes, i)
		end
	end

	for i = #R.Inputs, 1, -1 do
		local box = R.Inputs[i]
		if box and box.Parent then
			box.BackgroundColor3 = T.BgInput
			box.TextColor3 = T.TextMain
		else
			table.remove(R.Inputs, i)
		end
	end

	for i = #R.Labels, 1, -1 do
		local item = R.Labels[i]
		if item.obj and item.obj.Parent then
			item.obj.TextColor3 = T[item.role] or T.TextMain
		else
			table.remove(R.Labels, i)
		end
	end

	for i = #R.Buttons, 1, -1 do
		local btn = R.Buttons[i]
		if btn and btn.Parent then
			if btn.BackgroundColor3 ~= T.Success and btn.BackgroundColor3 ~= T.Danger and btn.BackgroundColor3 ~= T.Warning then
				btn.BackgroundColor3 = T.BgCard
				if btn.TextColor3 ~= Color3.fromRGB(0, 255, 200) then
					btn.TextColor3 = T.TextMain
				end
			end
		else
			table.remove(R.Buttons, i)
		end
	end

	if Hub.SelectTab then
		Hub.SelectTab(Hub.ActiveTabName or "ROUND")
	end
	if not skipSave then
		Hub.SaveConfig()
	end
	Hub.Log("BASIC", "THEME", "Applied theme: " .. tostring(Hub.ThemePreset))
end

function Hub.CreateNumberControl(parent, labelText, configKey, minVal, maxVal, onChanged)
	local row = Instance.new("Frame", parent)
	row.Size = UDim2.new(1, 0, 0, 30)
	row.BackgroundColor3 = T.BgCard
	Hub.StyleCard(row, 6, T.Border, "BgCard")

	local lbl = Instance.new("TextLabel", row)
	lbl.Size = UDim2.new(1, -135, 1, 0)
	lbl.Position = UDim2.new(0, 10, 0, 0)
	lbl.BackgroundTransparency = 1
	lbl.Text = labelText
	lbl.TextColor3 = T.TextSub
	lbl.Font = Enum.Font.GothamMedium
	lbl.TextSize = 11
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	trackLabel(lbl, "TextSub")

	local box = Instance.new("TextBox", row)
	box.Size = UDim2.new(0, 62, 0, 22)
	box.Position = UDim2.new(1, -118, 0.5, -11)
	box.BackgroundColor3 = T.BgInput
	box.Text = tostring(Hub.Config[configKey])
	box.PlaceholderText = tostring(Hub.Defaults[configKey] or Hub.Config[configKey])
	box.TextColor3 = T.TextMain
	box.Font = Enum.Font.Code
	box.TextSize = 11
	box.ClearTextOnFocus = false
	Hub.StyleCard(box, 5, T.Border, "BgInput")
	table.insert(R.Inputs, box)

	local rst = Hub.MakeButton(row, "RST", T.BgHeader, T.TextSub)
	rst.Size = UDim2.new(0, 44, 0, 22)
	rst.Position = UDim2.new(1, -50, 0.5, -11)
	rst.TextSize = 10

	local function applyValue(raw)
		local num = tonumber(raw)
		if num then
			num = math.clamp(num, minVal, maxVal)
			Hub.Config[configKey] = num
			box.Text = tostring(num)
			Hub.Log("DETAILED", "CONFIG", string.format("%s set to %s", labelText, tostring(num)))
			if onChanged then pcall(onChanged, num) end
			Hub.SaveConfig()
		else
			box.Text = tostring(Hub.Config[configKey])
		end
	end

	box.FocusLost:Connect(function() applyValue(box.Text) end)
	rst.MouseButton1Click:Connect(function()
		local def = Hub.Defaults[configKey] or Hub.Config[configKey]
		Hub.Config[configKey] = def
		box.Text = tostring(def)
		Hub.Log("DETAILED", "CONFIG", string.format("%s reset to default (%s)", labelText, tostring(def)))
		if onChanged then pcall(onChanged, def) end
		Hub.SaveConfig()
	end)

	table.insert(Hub.ResetCallbacks, function()
		box.Text = tostring(Hub.Defaults[configKey] or Hub.Config[configKey])
	end)
	return row, box
end

main = Instance.new("Frame", gui)
main.Name = "MainWindow"
main.Size = UDim2.new(0, 540, 0, 470)
main.Position = UDim2.new(0.5, -270, 0.5, -235)
main.BackgroundColor3 = T.BgMain
main.Active = true
main.Draggable = false
Hub.StyleCard(main, 12, T.Border, "BgMain")
Hub.MainWindow = main

local header = Instance.new("Frame", main)
header.Size = UDim2.new(1, 0, 0, 40)
header.BackgroundColor3 = T.BgHeader
Hub.StyleCard(header, 12, T.Border, "BgHeader")

local titleLbl = Instance.new("TextLabel", header)
titleLbl.Size = UDim2.new(1, -210, 1, 0)
titleLbl.Position = UDim2.new(0, 12, 0, 0)
titleLbl.BackgroundTransparency = 1
titleLbl.Text = "MASTER DEV HUB v2.0 (v10.1 FIXED)"
titleLbl.TextColor3 = T.TextMain
titleLbl.Font = Enum.Font.GothamBold
titleLbl.TextSize = 12
titleLbl.TextXAlignment = Enum.TextXAlignment.Left
trackLabel(titleLbl, "TextMain")
attachWindowDrag(main, titleLbl)

local btnResetAll = Hub.MakeButton(header, "RESET ALL", T.BgCard, T.Warning)
btnResetAll.Size = UDim2.new(0, 76, 0, 24)
btnResetAll.Position = UDim2.new(1, -166, 0.5, -12)
btnResetAll.TextSize = 10
btnResetAll.MouseButton1Click:Connect(function() Hub.ResetAllStats() end)

local btnShutdown = Hub.MakeButton(header, "SHUTDOWN", T.Danger, Color3.new(1, 1, 1))
btnShutdown.Size = UDim2.new(0, 78, 0, 24)
btnShutdown.Position = UDim2.new(1, -84, 0.5, -12)
btnShutdown.TextSize = 10
btnShutdown.MouseButton1Click:Connect(function() Hub.Shutdown() end)

local tabBar = Instance.new("Frame", main)
tabBar.Size = UDim2.new(1, -20, 0, 28)
tabBar.Position = UDim2.new(0, 10, 0, 46)
tabBar.BackgroundTransparency = 1

local tabLayout = Instance.new("UIListLayout", tabBar)
tabLayout.FillDirection = Enum.FillDirection.Horizontal
tabLayout.Padding = UDim.new(0, 4)

local dockedHost = Instance.new("Frame", main)
dockedHost.Size = UDim2.new(1, -20, 1, -232)
dockedHost.Position = UDim2.new(0, 10, 0, 80)
dockedHost.BackgroundColor3 = T.BgHeader
Hub.StyleCard(dockedHost, 8, T.Border, "BgHeader")

Hub.Tabs = {}
Hub.TabButtons = {}
Hub.ActiveTabName = "ROUND"

function Hub.SelectTab(tabName)
	Hub.ActiveTabName = tabName
	for name, data in pairs(Hub.Tabs) do
		local btn = Hub.TabButtons[name]
		local isSelected = (name == tabName)
		if btn then
			btn.BackgroundColor3 = isSelected and T.Accent or T.BgCard
			btn.TextColor3 = isSelected and Color3.new(1, 1, 1) or T.TextSub
		end
		if not data.IsPoppedOut then
			data.Container.Visible = isSelected
		end
	end
	if Hub.OnTabSelected then
		pcall(Hub.OnTabSelected, tabName)
	end
end

-- True only when a tab's content can actually be seen (main window showing that
-- tab, or the tab is popped out into its own floating window).
function Hub.IsTabOnScreen(tabName)
	local data = Hub.Tabs and Hub.Tabs[tabName]
	if not data then return false end
	if data.IsPoppedOut and data.FloatWin and data.FloatWin.Parent then
		return true
	end
	return main ~= nil and main.Visible == true and Hub.ActiveTabName == tabName
end

function Hub.CreateTab(tabName, displayLabel)
	local tabBtn = Hub.MakeButton(tabBar, displayLabel, T.BgCard, T.TextSub)
	tabBtn.Size = UDim2.new(0.166, -4, 1, 0)
	tabBtn.TextSize = 9
	Hub.TabButtons[tabName] = tabBtn

	local container = Instance.new("Frame", dockedHost)
	container.Name = "Tab_" .. tabName
	container.Size = UDim2.new(1, 0, 1, 0)
	container.BackgroundTransparency = 1
	container.Visible = false

	local subBar = Instance.new("Frame", container)
	subBar.Size = UDim2.new(1, -16, 0, 24)
	subBar.Position = UDim2.new(0, 8, 0, 6)
	subBar.BackgroundTransparency = 1

	local subTitle = Instance.new("TextLabel", subBar)
	subTitle.Size = UDim2.new(1, -80, 1, 0)
	subTitle.BackgroundTransparency = 1
	subTitle.Text = displayLabel .. " MODULE"
	subTitle.TextColor3 = T.Accent
	subTitle.Font = Enum.Font.GothamBold
	subTitle.TextSize = 11
	subTitle.TextXAlignment = Enum.TextXAlignment.Left
	trackLabel(subTitle, "Accent")

	local popBtn = Hub.MakeButton(subBar, "POP OUT", T.BgCard, T.TextSub)
	popBtn.Size = UDim2.new(0, 72, 0, 22)
	popBtn.Position = UDim2.new(1, -72, 0, 1)
	popBtn.TextSize = 10

	local scroll = Instance.new("ScrollingFrame", container)
	scroll.Size = UDim2.new(1, -16, 1, -38)
	scroll.Position = UDim2.new(0, 8, 0, 32)
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	local scrollCtl = attachSmoothScroll(scroll, 46)

	local list = Instance.new("UIListLayout", scroll)
	list.Padding = UDim.new(0, 6)
	list.SortOrder = Enum.SortOrder.LayoutOrder

	local tabData = {
		Container = container,
		Scroll = scroll,
		ScrollCtl = scrollCtl,
		IsPoppedOut = false,
		FloatWin = nil,
	}
	Hub.Tabs[tabName] = tabData

	popBtn.MouseButton1Click:Connect(function()
		if not tabData.IsPoppedOut then
			tabData.IsPoppedOut = true
			popBtn.Text = "DOCK BACK"
			popBtn.BackgroundColor3 = T.AccentSoft

			local floatWin = Instance.new("Frame", gui)
			floatWin.Name = "Float_" .. tabName
			floatWin.Size = UDim2.new(0, 380, 0, 300)
			floatWin.Position = UDim2.new(0.5, 270, 0.5, -150)
			floatWin.BackgroundColor3 = T.BgMain
			floatWin.Active = true
			floatWin.Draggable = false
			Hub.StyleCard(floatWin, 10, T.Accent, "BgMain")
			attachWindowDrag(floatWin, subTitle)
			attachResizeGrip(floatWin, 320, 220, function()
				if tabData.ScrollCtl then tabData.ScrollCtl.Update() end
			end)

			container.Parent = floatWin
			container.Visible = true
			tabData.FloatWin = floatWin
			scrollCtl.Update()
			Hub.Log("DETAILED", "UI", displayLabel .. " tab popped out to floating window.")
		else
			tabData.IsPoppedOut = false
			popBtn.Text = "POP OUT"
			popBtn.BackgroundColor3 = T.BgCard

			container.Parent = dockedHost
			container.Visible = (Hub.ActiveTabName == tabName)
			if tabData.FloatWin then
				tabData.FloatWin:Destroy()
				tabData.FloatWin = nil
			end
			scrollCtl.Update()
			Hub.Log("DETAILED", "UI", displayLabel .. " tab docked back into main window.")
		end
	end)

	tabBtn.MouseButton1Click:Connect(function()
		Hub.SelectTab(tabName)
	end)

	return scroll
end

Hub.TabScrolls = {
	ROUND = Hub.CreateTab("ROUND", "ROUND"),
	ITEMS = Hub.CreateTab("ITEMS", "ITEMS"),
	LOBBY = Hub.CreateTab("LOBBY", "LOBBY"),
	PLAYERS = Hub.CreateTab("PLAYERS", "PLAYERS"),
	BOOST = Hub.CreateTab("BOOST", "BOOST"),
	GUIDE = Hub.CreateTab("GUIDE", "GUIDE"),
}
Hub.SelectTab("ROUND")

local consoleDock = Instance.new("Frame", main)
consoleDock.Size = UDim2.new(1, -20, 0, 120)
consoleDock.Position = UDim2.new(0, 10, 1, -146)
consoleDock.BackgroundColor3 = T.BgConsole
Hub.StyleCard(consoleDock, 8, T.Border, "BgConsole")

local consoleInner = Instance.new("Frame", consoleDock)
consoleInner.Size = UDim2.new(1, 0, 1, 0)
consoleInner.BackgroundTransparency = 1

local cHeader = Instance.new("Frame", consoleInner)
cHeader.Size = UDim2.new(1, -12, 0, 24)
cHeader.Position = UDim2.new(0, 6, 0, 3)
cHeader.BackgroundTransparency = 1

local cTitle = Instance.new("TextLabel", cHeader)
cTitle.Size = UDim2.new(0, 70, 1, 0)
cTitle.BackgroundTransparency = 1
cTitle.Text = "LIVE CONSOLE"
cTitle.TextColor3 = T.TextSub
cTitle.Font = Enum.Font.GothamBold
cTitle.TextSize = 10
cTitle.TextXAlignment = Enum.TextXAlignment.Left
trackLabel(cTitle, "TextSub")

local btnCopyLog = Hub.MakeButton(cHeader, "COPY LOGS", T.BgCard, T.Accent)
btnCopyLog.Size = UDim2.new(0, 62, 0, 20)
btnCopyLog.Position = UDim2.new(0, 74, 0.5, -10)
btnCopyLog.TextSize = 9

local btnAutoScroll = Hub.MakeButton(cHeader, "SCROLL: ON", T.AccentSoft, T.TextMain)
btnAutoScroll.Size = UDim2.new(0, 66, 0, 20)
btnAutoScroll.Position = UDim2.new(1, -268, 0.5, -10)
btnAutoScroll.TextSize = 9

local btnVerbosity = Hub.MakeButton(cHeader, "LOG: DETAILED", T.BgCard, T.Accent)
btnVerbosity.Size = UDim2.new(0, 88, 0, 20)
btnVerbosity.Position = UDim2.new(1, -198, 0.5, -10)
btnVerbosity.TextSize = 9

local btnClearLog = Hub.MakeButton(cHeader, "CLEAR", T.BgCard, T.TextSub)
btnClearLog.Size = UDim2.new(0, 44, 0, 20)
btnClearLog.Position = UDim2.new(1, -106, 0.5, -10)
btnClearLog.TextSize = 9

local btnPopConsole = Hub.MakeButton(cHeader, "POP OUT", T.BgCard, T.TextSub)
btnPopConsole.Size = UDim2.new(0, 56, 0, 20)
btnPopConsole.Position = UDim2.new(1, -58, 0.5, -10)
btnPopConsole.TextSize = 9

local cScroll = Instance.new("ScrollingFrame", consoleInner)
cScroll.Size = UDim2.new(1, -12, 1, -30)
cScroll.Position = UDim2.new(0, 6, 0, 27)
cScroll.BackgroundTransparency = 1
cScroll.BorderSizePixel = 0
cScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y

local cList = Instance.new("UIListLayout", cScroll)
cList.Padding = UDim.new(0, 2)

local consoleCtl = attachSmoothScroll(cScroll, 48, function()
	if Hub.AutoScroll then
		Hub.AutoScroll = false
		btnAutoScroll.Text = "SCROLL: OFF"
		btnAutoScroll.BackgroundColor3 = T.BgCard
	end
end)

-- Incremental console rows: avoids destroying and recreating up to 150 TextLabels
-- on every single log call, which was causing noticeable frame-time spikes.
local MAX_CONSOLE_ROWS = 90
local consoleRows = {}
local consoleOrder = 0
local isConsolePopped = false
local pendingConsoleLines = {}
local consoleFlushScheduled = false

local function consoleRowColor(level)
	return (level == "ERROR") and Color3.fromRGB(255, 110, 115)
		or (level == "BASIC") and Color3.fromRGB(130, 235, 175)
		or (level == "DEBUG") and T.TextMuted
		or T.TextSub
end

local function makeConsoleRow(level, text)
	-- Read-only TextBox: looks like a label but lets the user drag-select text
	-- and copy with Ctrl+C / the context menu.
	local l = Instance.new("TextBox", cScroll)
	l.Name = "LogRow"
	l.Size = UDim2.new(1, -18, 0, 14)
	l.AutomaticSize = Enum.AutomaticSize.Y
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.Code
	l.TextSize = 10
	l.TextWrapped = true
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextEditable = false
	l.ClearTextOnFocus = false
	l.MultiLine = true
	l.Active = true
	l.Text = text
	l.TextColor3 = consoleRowColor(level)
	consoleOrder += 1
	l.LayoutOrder = consoleOrder
	return l
end

local pendingConsoleScroll = false
local function scrollConsoleToBottom()
	if not Hub.AutoScroll then return end
	cScroll.CanvasPosition = Vector2.new(0, 99999)
	if pendingConsoleScroll then return end
	pendingConsoleScroll = true
	task.defer(function()
		pendingConsoleScroll = false
		if Hub.AutoScroll and cScroll.Parent then
			cScroll.CanvasPosition = Vector2.new(0, 99999)
		end
	end)
end

local function trimConsoleRows()
	while #consoleRows > MAX_CONSOLE_ROWS do
		local old = table.remove(consoleRows, 1)
		if old then old:Destroy() end
	end
end

local function rebuildConsoleLines()
	for _, ch in safeIpairs(cScroll:GetChildren()) do
		if ch:IsA("TextBox") or ch:IsA("TextLabel") then ch:Destroy() end
	end
	table.clear(consoleRows)
	table.clear(pendingConsoleLines)
	consoleOrder = 0
	local currentRank = LEVEL_RANK[Hub.Verbosity] or 2
	for idx = 1, #Hub.LogHistory do
		local entry = Hub.LogHistory[idx]
		if entry and (LEVEL_RANK[entry.level] or 2) <= currentRank then
			table.insert(consoleRows, makeConsoleRow(entry.level, entry.text))
		end
	end
	trimConsoleRows()
	consoleCtl.Update()
	scrollConsoleToBottom()
end
Hub.RefreshConsoleLines = rebuildConsoleLines

local function consoleIsOnScreen()
	return (main and main.Visible) or isConsolePopped
end

local function flushConsoleQueue()
	consoleFlushScheduled = false
	if #pendingConsoleLines == 0 then return end
	if not consoleIsOnScreen() then
		table.clear(pendingConsoleLines)
		return
	end
	for i = 1, #pendingConsoleLines do
		local item = pendingConsoleLines[i]
		table.insert(consoleRows, makeConsoleRow(item.level, item.text))
	end
	table.clear(pendingConsoleLines)
	trimConsoleRows()
	consoleCtl.Update()
	scrollConsoleToBottom()
end

local function appendConsoleLine(level, text)
	local currentRank = LEVEL_RANK[Hub.Verbosity] or 2
	if (LEVEL_RANK[level] or 2) > currentRank then return end
	if not consoleIsOnScreen() then return end
	pendingConsoleLines[#pendingConsoleLines + 1] = {level = level, text = text}
	if not consoleFlushScheduled then
		consoleFlushScheduled = true
		task.defer(flushConsoleQueue)
	end
end

Hub.OnLogAdded = appendConsoleLine

btnAutoScroll.MouseButton1Click:Connect(function()
	Hub.AutoScroll = not Hub.AutoScroll
	btnAutoScroll.Text = "SCROLL: " .. (Hub.AutoScroll and "ON" or "OFF")
	btnAutoScroll.BackgroundColor3 = Hub.AutoScroll and T.AccentSoft or T.BgCard
	if Hub.AutoScroll then
		scrollConsoleToBottom()
	end
end)

local verbModes = {"BASIC", "DETAILED", "DEBUG"}
local verbIdx = 2
btnVerbosity.MouseButton1Click:Connect(function()
	verbIdx = (verbIdx % #verbModes) + 1
	Hub.Verbosity = verbModes[verbIdx]
	btnVerbosity.Text = "LOG: " .. Hub.Verbosity
	rebuildConsoleLines()
end)

btnClearLog.MouseButton1Click:Connect(function()
	table.clear(Hub.LogHistory)
	rebuildConsoleLines()
end)

local copyResetToken = 0
local function copyVisibleLogsToClipboard()
	local lines = {}
	local currentRank = LEVEL_RANK[Hub.Verbosity] or 2
	for i = 1, #Hub.LogHistory do
		local entry = Hub.LogHistory[i]
		if entry and (LEVEL_RANK[entry.level] or 2) <= currentRank then
			lines[#lines + 1] = entry.text
		end
	end
	local copied = false
	if #lines > 0 then
		local fn = nil
		if type(setclipboard) == "function" then
			fn = setclipboard
		elseif type(toclipboard) == "function" then
			fn = toclipboard
		end
		if fn then
			local ok, res = pcall(fn, table.concat(lines, "\n"))
			copied = ok and (res ~= false)
		end
	end
	copyResetToken += 1
	local token = copyResetToken
	if #lines == 0 then
		btnCopyLog.Text = "EMPTY"
		btnCopyLog.BackgroundColor3 = T.Warning
	elseif copied then
		btnCopyLog.Text = "COPIED!"
		btnCopyLog.BackgroundColor3 = T.Success
	else
		btnCopyLog.Text = "NO CLIP"
		btnCopyLog.BackgroundColor3 = T.Warning
	end
	task.delay(1.3, function()
		if token ~= copyResetToken or not btnCopyLog.Parent then return end
		btnCopyLog.Text = "COPY LOGS"
		btnCopyLog.BackgroundColor3 = T.BgCard
	end)
end
btnCopyLog.MouseButton1Click:Connect(copyVisibleLogsToClipboard)

local consoleFloat = nil
btnPopConsole.MouseButton1Click:Connect(function()
	if not isConsolePopped then
		isConsolePopped = true
		btnPopConsole.Text = "DOCK"
		btnPopConsole.BackgroundColor3 = T.AccentSoft

		consoleFloat = Instance.new("Frame", gui)
		consoleFloat.Name = "FloatConsole"
		consoleFloat.Size = UDim2.new(0, 470, 0, 280)
		consoleFloat.Position = UDim2.new(0.5, -235, 1, -300)
		consoleFloat.BackgroundColor3 = T.BgConsole
		consoleFloat.Active = true
		consoleFloat.Draggable = false
		Hub.StyleCard(consoleFloat, 10, T.Accent, "BgConsole")
		attachWindowDrag(consoleFloat, cTitle)
		attachResizeGrip(consoleFloat, 340, 190, function()
			consoleCtl.Update()
		end)

		consoleInner.Parent = consoleFloat
		consoleCtl.Update()
		scrollConsoleToBottom()
	else
		isConsolePopped = false
		btnPopConsole.Text = "POP OUT"
		btnPopConsole.BackgroundColor3 = T.BgCard

		consoleInner.Parent = consoleDock
		if consoleFloat then
			consoleFloat:Destroy()
			consoleFloat = nil
		end
		consoleCtl.Update()
		scrollConsoleToBottom()
	end
end)

rebuildConsoleLines()
attachResizeGrip(main, 440, 380, function()
	consoleCtl.Update()
end)
end

-- ============================================================================
-- ROUND TAB: ESP, SHIELD, AUTO-BUTTONS, RADAR, VENDING & SHOP STALLS
-- ============================================================================
do
local roundScroll = Hub.TabScrolls.ROUND
Hub.Round = {
	EspMode = "OFF",
	ShieldOn = false,
	ButtonEspOn = false,
	AutoButtonsOn = false,
	RadarVisible = true,
	VendingEspOn = false,
	ShopEspOn = false,
}

local rGrid = Instance.new("Frame", roundScroll)
rGrid.Size = UDim2.new(1, 0, 0, 62)
rGrid.BackgroundTransparency = 1

local rGridLayout = Instance.new("UIGridLayout", rGrid)
rGridLayout.CellSize = UDim2.new(0.5, -4, 0, 28)
rGridLayout.CellPadding = UDim2.new(0, 6, 0, 6)

local btnEntESP = Hub.MakeButton(rGrid, "[X] Entity ESP: OFF", T.BgCard, T.TextMain)
local btnShield = Hub.MakeButton(rGrid, "[C] Repulsion Shield: OFF", T.BgCard, T.TextMain)
local btnBtnESP = Hub.MakeButton(rGrid, "[V] Button ESP: OFF", T.BgCard, T.TextMain)
local btnAutoBtn = Hub.MakeButton(rGrid, "[B] Safe Auto-Buttons: OFF", T.BgCard, T.TextMain)

local moveModeRow = Instance.new("Frame", roundScroll)
moveModeRow.Size = UDim2.new(1, 0, 0, 26)
moveModeRow.BackgroundTransparency = 1

local btnMoveMode = Hub.MakeButton(moveModeRow, "Move Mode: " .. (Hub.Config.MoveMode or "TELEPORT"), T.AccentSoft, T.TextMain)
btnMoveMode.Size = UDim2.new(1, 0, 1, 0)
btnMoveMode.TextSize = 10

local moveModes = {"TELEPORT", "TWEEN", "WALK"}
btnMoveMode.MouseButton1Click:Connect(function()
	local idx = table.find(moveModes, Hub.Config.MoveMode) or 1
	idx = (idx % #moveModes) + 1
	Hub.Config.MoveMode = moveModes[idx]
	btnMoveMode.Text = "Move Mode: " .. Hub.Config.MoveMode
	Hub.Log("DETAILED", "MOVE", "Movement mode set to " .. Hub.Config.MoveMode)
	Hub.SaveConfig()
end)

table.insert(Hub.ResetCallbacks, function()
	btnMoveMode.Text = "Move Mode: " .. (Hub.Config.MoveMode or "TELEPORT")
end)

Hub.CreateNumberControl(roundScroll, "Button Safe Dist / LoS (studs)", "ButtonSafeDist", 5, 120)
Hub.CreateNumberControl(roundScroll, "Item Safe Dist / LoS (studs)", "ItemSafeDist", 5, 120)
Hub.CreateNumberControl(roundScroll, "Repulsor Shield Radius (studs)", "ShieldTriggerDist", 5, 120)

local radarCard = Instance.new("Frame", roundScroll)
radarCard.Size = UDim2.new(1, 0, 0, 128)
radarCard.BackgroundColor3 = T.BgInput
Hub.StyleCard(radarCard, 7, T.Border, "BgInput")

local radarHdr = Instance.new("TextLabel", radarCard)
radarHdr.Size = UDim2.new(1, -14, 0, 20)
radarHdr.Position = UDim2.new(0, 8, 0, 2)
radarHdr.BackgroundTransparency = 1
radarHdr.Text = "LIVE ENTITY RADAR [U: Toggle] — Active: 0"
radarHdr.TextColor3 = T.Accent
radarHdr.Font = Enum.Font.GothamBold
radarHdr.TextSize = 10
radarHdr.TextXAlignment = Enum.TextXAlignment.Left
trackLabel(radarHdr, "Accent")

local radarList = Instance.new("ScrollingFrame", radarCard)
radarList.Size = UDim2.new(1, -10, 1, -24)
radarList.Position = UDim2.new(0, 5, 0, 22)
radarList.BackgroundTransparency = 1
radarList.BorderSizePixel = 0
radarList.ScrollBarThickness = 8
radarList.ScrollBarImageColor3 = T.Accent
radarList.AutomaticCanvasSize = Enum.AutomaticSize.Y
Instance.new("UIListLayout", radarList).Padding = UDim.new(0, 3)

local radarRows = {}
local espModes = {"OFF", "HIGHLIGHT", "NAME", "BOTH"}
local espIdx = 1

function Hub.Round.CycleEntityESP()
	espIdx = (espIdx % #espModes) + 1
	Hub.Round.EspMode = espModes[espIdx]
	btnEntESP.Text = "[X] Entity ESP: " .. Hub.Round.EspMode
	btnEntESP.BackgroundColor3 = (Hub.Round.EspMode ~= "OFF") and T.AccentSoft or T.BgCard
	Hub.Log("DETAILED", "ROUND", "Entity ESP switched to " .. Hub.Round.EspMode)
end

function Hub.Round.ToggleShield()
	Hub.Round.ShieldOn = not Hub.Round.ShieldOn
	btnShield.Text = "[C] Repulsion Shield: " .. (Hub.Round.ShieldOn and "ON" or "OFF")
	btnShield.BackgroundColor3 = Hub.Round.ShieldOn and T.Success or T.BgCard

	if Hub.Round.ShieldOn and player.Character then
		local hl = Instance.new("Highlight")
		hl.FillColor = Color3.fromRGB(0, 225, 255)
		hl.OutlineColor = Color3.new(1, 1, 1)
		hl.FillTransparency = 0.55
		hl.Adornee = player.Character
		hl.Parent = player.Character
		Hub.RegisterHighlight("SelfShieldGlow", hl)
	else
		Hub.RemoveHighlight("SelfShieldGlow")
	end
	Hub.Log("BASIC", "ROUND", "Repulsion Shield: " .. (Hub.Round.ShieldOn and "ON" or "OFF"))
end

function Hub.Round.ToggleButtonESP()
	Hub.Round.ButtonEspOn = not Hub.Round.ButtonEspOn
	btnBtnESP.Text = "[V] Button ESP: " .. (Hub.Round.ButtonEspOn and "ON" or "OFF")
	btnBtnESP.BackgroundColor3 = Hub.Round.ButtonEspOn and T.Success or T.BgCard
	Hub.Log("DETAILED", "ROUND", "Button ESP: " .. (Hub.Round.ButtonEspOn and "ON" or "OFF"))
end

function Hub.Round.ToggleRadar()
	Hub.Round.RadarVisible = not Hub.Round.RadarVisible
	radarCard.Visible = Hub.Round.RadarVisible
	Hub.Log("DEBUG", "ROUND", "Entity Radar visible: " .. tostring(Hub.Round.RadarVisible))
end

local radarLoSrayParams = RaycastParams.new()
radarLoSrayParams.FilterType = Enum.RaycastFilterType.Exclude
local function checkEntityLoS(ent, char, root)
	if not (ent and char and root) then return false end
	local eye = ent:IsA("Model") and (ent:FindFirstChild("Head") or ent.PrimaryPart or ent:FindFirstChild("HumanoidRootPart")) or ent
	if not (eye and eye:IsA("BasePart")) then return false end
	radarLoSrayParams.FilterDescendantsInstances = {ent, char}
	local hit = Workspace:Raycast(eye.Position, root.Position - eye.Position, radarLoSrayParams)
	return (not hit or not hit.Instance.CanCollide)
end

-- Vending Machine Scanner, Highlight & Exact Front-Facing Teleport
local vendCard = Instance.new("Frame", roundScroll)
vendCard.Size = UDim2.new(1, 0, 0, 0)
vendCard.AutomaticSize = Enum.AutomaticSize.Y
vendCard.BackgroundColor3 = T.BgInput
Hub.StyleCard(vendCard, 7, T.Border, "BgInput")

local vendHdrRow = Instance.new("Frame", vendCard)
vendHdrRow.Size = UDim2.new(1, -12, 0, 22)
vendHdrRow.Position = UDim2.new(0, 6, 0, 4)
vendHdrRow.BackgroundTransparency = 1

local vendHdr = Instance.new("TextLabel", vendHdrRow)
vendHdr.Size = UDim2.new(1, -134, 1, 0)
vendHdr.BackgroundTransparency = 1
vendHdr.Text = "VENDING MACHINES — Found: 0"
vendHdr.TextColor3 = T.Accent
vendHdr.Font = Enum.Font.GothamBold
vendHdr.TextSize = 10
vendHdr.TextXAlignment = Enum.TextXAlignment.Left
trackLabel(vendHdr, "Accent")

local btnVendESP = Hub.MakeButton(vendHdrRow, "HL: OFF", T.BgCard, T.TextSub)
btnVendESP.Size = UDim2.new(0, 58, 1, 0)
btnVendESP.Position = UDim2.new(1, -130, 0, 0)
btnVendESP.TextSize = 9

local btnRefreshVend = Hub.MakeButton(vendHdrRow, "SCAN", T.BgCard, T.TextMain)
btnRefreshVend.Size = UDim2.new(0, 66, 1, 0)
btnRefreshVend.Position = UDim2.new(1, -66, 0, 0)
btnRefreshVend.TextSize = 9

local vendList = Instance.new("Frame", vendCard)
vendList.Size = UDim2.new(1, -12, 0, 0)
vendList.Position = UDim2.new(0, 6, 0, 28)
vendList.AutomaticSize = Enum.AutomaticSize.Y
vendList.BackgroundTransparency = 1
Instance.new("UIListLayout", vendList).Padding = UDim.new(0, 4)
Instance.new("UIPadding", vendCard).PaddingBottom = UDim.new(0, 6)

local vendingHighlights = {}

local function getMachineHighlightColor(colorLabel)
	local l = string.lower(tostring(colorLabel or ""))
	if string.find(l, "blue") then return Color3.fromRGB(75, 165, 255) end
	if string.find(l, "green") then return Color3.fromRGB(65, 225, 130) end
	if string.find(l, "red") then return Color3.fromRGB(255, 85, 95) end
	return Color3.fromRGB(255, 200, 75)
end

local function clearVendingHighlights()
	for targetObj, hl in pairs(vendingHighlights) do
		if hl and hl.Parent then hl:Destroy() end
		vendingHighlights[targetObj] = nil
	end
end

table.insert(Hub.CleanupCallbacks, clearVendingHighlights)

local function syncVendingHighlights(machines)
	if not Hub.Round.VendingEspOn then
		clearVendingHighlights()
		return
	end

	local activeTargets = {}
	for _, m in safeIpairs(machines) do
		local adornee = m.model or m.anchor or (m.prompt and m.prompt.Parent)
		if adornee and adornee.Parent then
			activeTargets[adornee] = true
			local hl = vendingHighlights[adornee]
			if not hl or not hl.Parent then
				hl = Instance.new("Highlight")
				hl.Name = "HubVendingHL"
				hl.Adornee = adornee
				hl.Parent = adornee
				vendingHighlights[adornee] = hl
			end
			hl.FillColor = getMachineHighlightColor(m.colorLabel)
			hl.OutlineColor = Color3.new(1, 1, 1)
			hl.FillTransparency = 0.45
			hl.OutlineTransparency = 0.1
		end
	end

	for adornee, hl in pairs(vendingHighlights) do
		if not activeTargets[adornee] or not adornee or not adornee.Parent then
			if hl and hl.Parent then hl:Destroy() end
			vendingHighlights[adornee] = nil
		end
	end
end

btnVendESP.MouseButton1Click:Connect(function()
	Hub.Round.VendingEspOn = not Hub.Round.VendingEspOn
	btnVendESP.Text = Hub.Round.VendingEspOn and "HL: ON" or "HL: OFF"
	btnVendESP.BackgroundColor3 = Hub.Round.VendingEspOn and T.Success or T.BgCard
	btnVendESP.TextColor3 = Hub.Round.VendingEspOn and Color3.new(1, 1, 1) or T.TextSub
	if Hub.RefreshVendingUI then pcall(Hub.RefreshVendingUI) end
end)

local function parseVendingPrompt(prompt)
	local rawObj = tostring(prompt.ObjectText or "")
	local rawAct = tostring(prompt.ActionText or "")
	local itemName = rawObj ~= "" and rawObj or rawAct
	local costText = nil

	local scrapMatch = rawAct:match("%((.-)%s*[Ss]crap") or rawAct:match("x%s*(%d+)%s*[Ss]crap") or rawAct:match("(%d+)%s*[Ss]crap")
	if scrapMatch then
		costText = (scrapMatch:match("^x?%d+$") and (scrapMatch:match("^x") and scrapMatch or ("x" .. scrapMatch)) or scrapMatch) .. " Scrap"
	else
		local paren = rawAct:match("%((.-)%)")
		if paren and paren ~= "" then
			costText = paren
		elseif rawObj ~= "" and rawAct ~= "" and rawAct ~= rawObj then
			costText = rawAct
		else
			costText = "Cost ?"
		end
	end
	return itemName, costText
end

local function getFrontCFrameForAnchor(prompt, machineModel, anchorPart)
	local baseCF = nil
	if anchorPart and anchorPart:IsA("BasePart") then
		baseCF = anchorPart.CFrame
	elseif machineModel and machineModel:IsA("Model") then
		baseCF = machineModel:GetPivot()
	elseif prompt and prompt.Parent and prompt.Parent:IsA("BasePart") then
		baseCF = prompt.Parent.CFrame
	end
	if not baseCF then return nil end

	local centerPos = baseCF.Position
	local halfExtentLook = 2.2
	if machineModel and machineModel:IsA("Model") then
		local _, size = machineModel:GetBoundingBox()
		local look = baseCF.LookVector.Unit
		halfExtentLook = math.max(1.8, (math.abs(size.X * look.X) + math.abs(size.Y * look.Y) + math.abs(size.Z * look.Z)) * 0.5)
	elseif anchorPart and anchorPart:IsA("BasePart") then
		local look = baseCF.LookVector.Unit
		halfExtentLook = math.max(1.8, (math.abs(anchorPart.Size.X * look.X) + math.abs(anchorPart.Size.Y * look.Y) + math.abs(anchorPart.Size.Z * look.Z)) * 0.5)
	end

	local standDist = halfExtentLook + 2.4
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	local ignoreList = {player.Character}
	if machineModel then table.insert(ignoreList, machineModel) end
	if anchorPart then table.insert(ignoreList, anchorPart) end
	rayParams.FilterDescendantsInstances = ignoreList

	local function candidateCF(dirVec)
		local horiz = Vector3.new(dirVec.X, 0, dirVec.Z)
		if horiz.Magnitude < 0.01 then horiz = Vector3.new(0, 0, 1) end
		horiz = horiz.Unit

		local rayStart = Vector3.new(centerPos.X, centerPos.Y, centerPos.Z)
		local hit = Workspace:Raycast(rayStart, horiz * (standDist + 1.0), rayParams)
		local actualDist = standDist
		if hit and hit.Distance > 1.5 then
			actualDist = math.min(standDist, math.max(1.8, hit.Distance - 1.2))
		end

		local standPos = Vector3.new(
			centerPos.X + horiz.X * actualDist,
			centerPos.Y,
			centerPos.Z + horiz.Z * actualDist
		)

		local floorHit = Workspace:Raycast(standPos + Vector3.new(0, 2.5, 0), Vector3.new(0, -6, 0), rayParams)
		if floorHit then
			standPos = Vector3.new(standPos.X, floorHit.Position.Y + 2.6, standPos.Z)
		end

		local lookTarget = Vector3.new(centerPos.X, standPos.Y, centerPos.Z)
		return CFrame.lookAt(standPos, lookTarget), (hit == nil or hit.Distance >= standDist)
	end

	local cfPosLook, posClear = candidateCF(baseCF.LookVector)
	if posClear then return cfPosLook end
	local cfNegLook, negClear = candidateCF(-baseCF.LookVector)
	if negClear then return cfNegLook end
	return cfPosLook
end

local function scanVendingMachines()
	local found = {}
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	local map = Workspace:FindFirstChild("Map")
	local snackFolder = map and map:FindFirstChild("SnackMachines")

	-- Uses the event-maintained prompt cache instead of scanning the whole
	-- Workspace descendant tree every refresh.
	for prompt, _ in pairs(Hub.Cache.Prompts) do
		if prompt and prompt.Parent then
			local accepted = false
			if snackFolder and prompt:IsDescendantOf(snackFolder) then
				accepted = true
			else
				local pNameLower = string.lower(prompt.Name)
				if string.find(pNameLower, "vending") then
					accepted = true
				else
					local pathLower = string.lower(prompt:GetFullName() .. " " .. tostring(prompt.ObjectText) .. " " .. tostring(prompt.ActionText))
					if string.find(pathLower, "snackmachine") or string.find(pathLower, "vending") then
						accepted = true
					end
				end
			end
			if accepted then
				local machineModel = prompt:FindFirstAncestorWhichIsA("Model")
				if machineModel == map or machineModel == snackFolder then
					machineModel = nil
				end
				local anchorPart = (prompt.Parent and prompt.Parent:IsA("BasePart")) and prompt.Parent
					or (machineModel and (machineModel:FindFirstChild("Dispense") or machineModel.PrimaryPart or machineModel:FindFirstChildWhichIsA("BasePart")))
					or nil

				local frontCF = getFrontCFrameForAnchor(prompt, machineModel, anchorPart)
				local colorLabel = machineModel and machineModel.Name or (anchorPart and anchorPart.Name or "Machine")
				local itemName, costText = parseVendingPrompt(prompt)
				local dist = (root and frontCF) and math.floor((frontCF.Position - root.Position).Magnitude) or 9999

				table.insert(found, {
					prompt = prompt,
					model = machineModel,
					anchor = anchorPart,
					colorLabel = colorLabel,
					itemName = itemName,
					costText = costText,
					frontCF = frontCF,
					dist = dist,
				})
			end
		end
	end

	table.sort(found, function(a, b)
		if a.itemName == b.itemName then return a.dist < b.dist end
		return a.itemName < b.itemName
	end)
	return found
end

local lastVendSnapshot = nil
local function refreshVendingUI()
	local machines = scanVendingMachines()
	syncVendingHighlights(machines)
	vendHdr.Text = string.format("VENDING MACHINES — Found: %d", #machines)

	-- Only tear down and rebuild rows when the list data actually changed.
	local changed = true
	local prev = lastVendSnapshot
	if prev and #prev == #machines then
		changed = false
		for i, m in ipairs(machines) do
			local p = prev[i]
			if p.prompt ~= m.prompt or p.colorLabel ~= m.colorLabel or p.itemName ~= m.itemName
				or p.costText ~= m.costText or p.dist ~= m.dist then
				changed = true
				break
			end
		end
	end
	if not changed then return end
	lastVendSnapshot = {}
	for i, m in ipairs(machines) do
		lastVendSnapshot[i] = {
			prompt = m.prompt,
			colorLabel = m.colorLabel,
			itemName = m.itemName,
			costText = m.costText,
			dist = m.dist,
		}
	end

	Hub.RenderCompactList(vendList, machines, "No vending machines on current map.", 24, function(m)
		local row = Instance.new("Frame")
		row.Size = UDim2.new(1, 0, 0, 24)
		row.BackgroundColor3 = T.BgCard
		Hub.StyleCard(row, 5, T.Border, "BgCard")

		local lbl = Instance.new("TextLabel", row)
		lbl.Size = UDim2.new(1, -66, 1, 0)
		lbl.Position = UDim2.new(0, 6, 0, 0)
		lbl.BackgroundTransparency = 1
		lbl.Text = string.format("[%s] %s — %s (%dm)", m.colorLabel, m.itemName, m.costText, m.dist)
		lbl.TextColor3 = T.TextMain
		lbl.Font = Enum.Font.Code
		lbl.TextSize = 9
		lbl.TextTruncate = Enum.TextTruncate.AtEnd
		lbl.TextXAlignment = Enum.TextXAlignment.Left
		trackLabel(lbl, "TextMain")

		local tpBtn = Hub.MakeButton(row, "TP FRONT", T.AccentSoft, T.TextMain)
		tpBtn.Size = UDim2.new(0, 56, 0, 18)
		tpBtn.Position = UDim2.new(1, -60, 0.5, -9)
		tpBtn.TextSize = 8
		tpBtn.MouseButton1Click:Connect(function()
			local char = player.Character
			if not Hub.IsCharacterAlive(char) then return end
			local latestCF = getFrontCFrameForAnchor(m.prompt, m.model, m.anchor) or m.frontCF
			if latestCF then
				Hub.MoveByMode(char, latestCF)
			end
		end)
		return row
	end)
end

Hub.RefreshVendingUI = refreshVendingUI
btnRefreshVend.MouseButton1Click:Connect(refreshVendingUI)

-- Shop Stalls (ScrapBuyPrompt) Scanner + ALL / SCRAP / TOKENS Filter
local shopCard = Instance.new("Frame", roundScroll)
shopCard.Size = UDim2.new(1, 0, 0, 0)
shopCard.AutomaticSize = Enum.AutomaticSize.Y
shopCard.BackgroundColor3 = T.BgInput
Hub.StyleCard(shopCard, 7, T.Border, "BgInput")

local shopHdrRow = Instance.new("Frame", shopCard)
shopHdrRow.Size = UDim2.new(1, -12, 0, 22)
shopHdrRow.Position = UDim2.new(0, 6, 0, 4)
shopHdrRow.BackgroundTransparency = 1

local shopHdr = Instance.new("TextLabel", shopHdrRow)
shopHdr.Size = UDim2.new(1, -182, 1, 0)
shopHdr.BackgroundTransparency = 1
shopHdr.Text = "SHOP STALLS — Found: 0"
shopHdr.TextColor3 = T.Accent
shopHdr.Font = Enum.Font.GothamBold
shopHdr.TextSize = 10
shopHdr.TextXAlignment = Enum.TextXAlignment.Left
trackLabel(shopHdr, "Accent")

local btnShopFilter = Hub.MakeButton(shopHdrRow, "F: " .. (Hub.Config.ShopFilter or "ALL"), T.AccentSoft, T.TextMain)
btnShopFilter.Size = UDim2.new(0, 64, 1, 0)
btnShopFilter.Position = UDim2.new(1, -180, 0, 0)
btnShopFilter.TextSize = 8

local btnShopHL = Hub.MakeButton(shopHdrRow, "HL: OFF", T.BgCard, T.TextSub)
btnShopHL.Size = UDim2.new(0, 52, 1, 0)
btnShopHL.Position = UDim2.new(1, -112, 0, 0)
btnShopHL.TextSize = 8

local btnShopScan = Hub.MakeButton(shopHdrRow, "SCAN", T.BgCard, T.TextMain)
btnShopScan.Size = UDim2.new(0, 56, 1, 0)
btnShopScan.Position = UDim2.new(1, -56, 0, 0)
btnShopScan.TextSize = 9

local shopList = Instance.new("Frame", shopCard)
shopList.Size = UDim2.new(1, -12, 0, 0)
shopList.Position = UDim2.new(0, 6, 0, 28)
shopList.AutomaticSize = Enum.AutomaticSize.Y
shopList.BackgroundTransparency = 1
Instance.new("UIListLayout", shopList).Padding = UDim.new(0, 4)
Instance.new("UIPadding", shopCard).PaddingBottom = UDim.new(0, 6)

local shopHighlights = {}
local function clearShopHighlights()
	for targetObj, hl in pairs(shopHighlights) do
		if hl and hl.Parent then hl:Destroy() end
		shopHighlights[targetObj] = nil
	end
end
table.insert(Hub.CleanupCallbacks, clearShopHighlights)

local function classifyShopCurrency(prompt)
	local act = tostring(prompt.ActionText or "")
	local obj = tostring(prompt.ObjectText or "")
	local lower = string.lower(act .. " " .. obj)
	if string.find(lower, "gift token") or string.find(lower, "tokens") then
		return "TOKENS"
	elseif string.find(lower, "scrap") then
		return "SCRAP"
	end
	return "OTHER"
end

local function syncShopHighlights(stalls)
	if not Hub.Round.ShopEspOn then
		clearShopHighlights()
		return
	end
	local active = {}
	for _, st in safeIpairs(stalls) do
		local adornee = st.model or st.anchor or (st.prompt and st.prompt.Parent)
		if adornee and adornee.Parent then
			active[adornee] = true
			local hl = shopHighlights[adornee]
			if not hl or not hl.Parent then
				hl = Instance.new("Highlight")
				hl.Name = "HubShopStallHL"
				hl.Adornee = adornee
				hl.Parent = adornee
				shopHighlights[adornee] = hl
			end
			hl.FillColor = (st.currency == "TOKENS") and Color3.fromRGB(90, 210, 255) or Color3.fromRGB(255, 190, 70)
			hl.OutlineColor = Color3.new(1, 1, 1)
			hl.FillTransparency = 0.45
		end
	end
	for adornee, hl in pairs(shopHighlights) do
		if not active[adornee] or not adornee or not adornee.Parent then
			if hl and hl.Parent then hl:Destroy() end
			shopHighlights[adornee] = nil
		end
	end
end

local function scanShopStalls()
	local found = {}
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	local filter = Hub.Config.ShopFilter or "ALL"

	for prompt, _ in pairs(Hub.Cache.Prompts) do
		if prompt and prompt.Parent and prompt.Name == "ScrapBuyPrompt" then
			local currency = classifyShopCurrency(prompt)
			if filter == "ALL" or filter == currency then
				local model = prompt:FindFirstAncestorWhichIsA("Model")
				if model == Workspace or model == Workspace:FindFirstChild("Map") then
					model = nil
				end
				local anchor = (prompt.Parent and prompt.Parent:IsA("BasePart")) and prompt.Parent
					or (model and (model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart")))
					or nil
				local frontCF = getFrontCFrameForAnchor(prompt, model, anchor)
				local itemName = (tostring(prompt.ObjectText or "") ~= "" and tostring(prompt.ObjectText))
					or (model and model.Name)
					or (anchor and anchor.Name)
					or "Stall"
				local costText = tostring(prompt.ActionText or "Cost ?")
				local dist = (root and frontCF) and math.floor((frontCF.Position - root.Position).Magnitude) or 9999

				table.insert(found, {
					prompt = prompt,
					model = model,
					anchor = anchor,
					currency = currency,
					itemName = itemName,
					costText = costText,
					frontCF = frontCF,
					dist = dist,
				})
			end
		end
	end

	table.sort(found, function(a, b)
		if a.dist == b.dist then return a.itemName < b.itemName end
		return a.dist < b.dist
	end)
	return found
end

local lastShopSnapshot = nil
local function refreshShopUI()
	local stalls = scanShopStalls()
	syncShopHighlights(stalls)
	shopHdr.Text = string.format("SHOP STALLS (%s) — Found: %d", Hub.Config.ShopFilter or "ALL", #stalls)

	-- Only tear down and rebuild rows when the list data actually changed.
	local changed = true
	local prev = lastShopSnapshot
	if prev and #prev == #stalls then
		changed = false
		for i, st in ipairs(stalls) do
			local p = prev[i]
			if p.prompt ~= st.prompt or p.currency ~= st.currency or p.itemName ~= st.itemName
				or p.costText ~= st.costText or p.dist ~= st.dist then
				changed = true
				break
			end
		end
	end
	if not changed then return end
	lastShopSnapshot = {}
	for i, st in ipairs(stalls) do
		lastShopSnapshot[i] = {
			prompt = st.prompt,
			currency = st.currency,
			itemName = st.itemName,
			costText = st.costText,
			dist = st.dist,
		}
	end

	Hub.RenderCompactList(shopList, stalls, "No shop stalls detected.", 24, function(st)
		local row = Instance.new("Frame")
		row.Size = UDim2.new(1, 0, 0, 24)
		row.BackgroundColor3 = T.BgCard
		Hub.StyleCard(row, 5, T.Border, "BgCard")

		local lbl = Instance.new("TextLabel", row)
		lbl.Size = UDim2.new(1, -66, 1, 0)
		lbl.Position = UDim2.new(0, 6, 0, 0)
		lbl.BackgroundTransparency = 1
		lbl.Text = string.format("[%s] %s — %s (%dm)", st.currency, st.itemName, st.costText, st.dist)
		lbl.TextColor3 = T.TextMain
		lbl.Font = Enum.Font.Code
		lbl.TextSize = 9
		lbl.TextTruncate = Enum.TextTruncate.AtEnd
		lbl.TextXAlignment = Enum.TextXAlignment.Left
		trackLabel(lbl, "TextMain")

		local tpBtn = Hub.MakeButton(row, "TP FRONT", T.AccentSoft, T.TextMain)
		tpBtn.Size = UDim2.new(0, 56, 0, 18)
		tpBtn.Position = UDim2.new(1, -60, 0.5, -9)
		tpBtn.TextSize = 8
		tpBtn.MouseButton1Click:Connect(function()
			local char = player.Character
			if not Hub.IsCharacterAlive(char) then return end
			local latestCF = getFrontCFrameForAnchor(st.prompt, st.model, st.anchor) or st.frontCF
			if latestCF then
				Hub.MoveByMode(char, latestCF)
			end
		end)
		return row
	end)
end

local shopFilters = {"ALL", "SCRAP", "TOKENS"}
btnShopFilter.MouseButton1Click:Connect(function()
	local idx = table.find(shopFilters, Hub.Config.ShopFilter) or 1
	idx = (idx % #shopFilters) + 1
	Hub.Config.ShopFilter = shopFilters[idx]
	btnShopFilter.Text = "F: " .. Hub.Config.ShopFilter
	Hub.SaveConfig()
	refreshShopUI()
end)

table.insert(Hub.ResetCallbacks, function()
	btnShopFilter.Text = "F: " .. (Hub.Config.ShopFilter or "ALL")
	pcall(refreshShopUI)
end)

btnShopHL.MouseButton1Click:Connect(function()
	Hub.Round.ShopEspOn = not Hub.Round.ShopEspOn
	btnShopHL.Text = Hub.Round.ShopEspOn and "HL: ON" or "HL: OFF"
	btnShopHL.BackgroundColor3 = Hub.Round.ShopEspOn and T.Success or T.BgCard
	btnShopHL.TextColor3 = Hub.Round.ShopEspOn and Color3.new(1, 1, 1) or T.TextSub
	refreshShopUI()
end)

btnShopScan.MouseButton1Click:Connect(refreshShopUI)
Hub.RefreshShopUI = refreshShopUI

-- Guarded Button Cooldown Helpers
local function getGuardedKey(inst)
	if typeof(inst) == "Instance" then
		return tostring(inst:GetDebugId())
	end
	return tostring(inst)
end

local function isButtonOnCooldown(prompt, part)
	local now = os.clock()
	for _, k in ipairs({getGuardedKey(prompt), getGuardedKey(part)}) do
		local exp = Hub.Runtime.GuardedButtons[k]
		if exp then
			if now < exp then
				return true
			else
				Hub.Runtime.GuardedButtons[k] = nil
			end
		end
	end
	return false
end

local function markButtonGuarded(prompt, part, sec)
	local untilTime = os.clock() + (sec or Hub.Config.GuardedButtonCooldownSec or 8)
	if prompt then Hub.Runtime.GuardedButtons[getGuardedKey(prompt)] = untilTime end
	if part then Hub.Runtime.GuardedButtons[getGuardedKey(part)] = untilTime end
end

function Hub.Round.ToggleAutoButtons()
	Hub.Round.AutoButtonsOn = not Hub.Round.AutoButtonsOn
	btnAutoBtn.Text = "[B] Safe Auto-Buttons: " .. (Hub.Round.AutoButtonsOn and "ON" or "OFF")
	btnAutoBtn.BackgroundColor3 = Hub.Round.AutoButtonsOn and T.Success or T.BgCard
	Hub.Log("BASIC", "ROUND", "Safe Auto-Buttons: " .. (Hub.Round.AutoButtonsOn and "ON" or "OFF"))

	if Hub.Round.AutoButtonsOn then
		Hub.SafeSpawn("AutoButtons", function()
			local char = player.Character
			local root = char and char:FindFirstChild("HumanoidRootPart")
			if not root then Hub.Round.AutoButtonsOn = false return end

			local startCF = root.CFrame
			local startCamCF = camera.CFrame
			local visitedSafeCFs = {}
			local allPressed = false
			local btnRadius = Hub.Config.ButtonSafeDist or Hub.Config.SafeRadius or 20

			local function getSafeRetreatCF()
				return Hub.FindSafestReturnCFrame(startCF, visitedSafeCFs, btnRadius)
			end

			while Hub.Alive and Hub.Round.AutoButtonsOn do
				char = player.Character
				if not Hub.IsCharacterAlive(char) then break end
				root = char.HumanoidRootPart

				if Hub.Runtime.ActiveDebuffLock then
					task.wait(0.25)
					continue
				end

				-- Check threats near current spot and return spot while waiting/running
				if not Hub.IsPositionSafe(root.Position, nil, btnRadius * 0.8) then
					local evadeCF = getSafeRetreatCF()
					if evadeCF and (root.Position - evadeCF.Position).Magnitude > 2.5 then
						Hub.Log("DETAILED", "AutoButtons", "Threat near current spot—evading to safe fallback...")
						Hub.MoveByMode(char, evadeCF)
					end
					task.wait(0.35)
					continue
				end

				local buttonsFolder = Workspace:FindFirstChild("Buttons")
				local allButtons = {}
				for obj in pairs(Hub.Cache.Prompts) do
					if obj and obj.Parent and obj.Enabled and (not buttonsFolder or obj:IsDescendantOf(buttonsFolder)) then
						local p = obj.Parent
						if p and p:IsA("BasePart") and not isButtonOnCooldown(obj, p) then
							table.insert(allButtons, {
								prompt = obj,
								part = p,
								dist = (p.Position - root.Position).Magnitude,
							})
						end
					end
				end

				local anyPromptExists = false
				for obj in pairs(Hub.Cache.Prompts) do
					if obj and obj.Parent and obj.Enabled and (not buttonsFolder or obj:IsDescendantOf(buttonsFolder)) then
						anyPromptExists = true
						break
					end
				end

				if not anyPromptExists then
					allPressed = true
					break
				end

				table.sort(allButtons, function(a, b) return a.dist < b.dist end)

				local safeBtn = nil
				for _, entry in safeIpairs(allButtons) do
					if Hub.IsPositionSafe(entry.part.Position + Vector3.new(0, 3, 0), entry.part, btnRadius) then
						safeBtn = entry
						break
					end
				end

				if not safeBtn then
					Hub.Log("DETAILED", "AutoButtons", "Buttons guarded/unsafe—retreating to safe spot & checking return safety...")
					local retreatCF = getSafeRetreatCF()
					if retreatCF and (root.Position - retreatCF.Position).Magnitude > 2.5 then
						Hub.MoveByMode(char, retreatCF)
					end
					Hub.RestoreCamera(nil)
					task.wait(1.0)
					continue
				end

				Hub.Log("DETAILED", "AutoButtons", "Pressing button: " .. safeBtn.part.Name)
				local standPos = safeBtn.part.Position + Vector3.new(0, 3, 0)
				local targetCF = CFrame.new(standPos)

				camera.CameraType = Enum.CameraType.Scriptable
				Hub.MoveByMode(char, targetCF)
				camera.CFrame = CFrame.lookAt(standPos + Vector3.new(0, 2, 0.05), safeBtn.part.Position)
				table.insert(visitedSafeCFs, targetCF)
				task.wait(0.18)

				if not Hub.IsPositionSafe(standPos, safeBtn.part, btnRadius) then
					Hub.Log("DETAILED", "AutoButtons", "Entity approached mid-move—retreating!")
					Hub.MoveByMode(char, getSafeRetreatCF())
					Hub.RestoreCamera(nil)
					task.wait(1.0)
					continue
				end

				local triggered = Hub.TriggerPrompt(safeBtn.prompt, function()
					if not Hub.Round.AutoButtonsOn or not Hub.IsCharacterAlive(char) or Hub.Runtime.ActiveDebuffLock then
						return true
					end
					if not Hub.IsPositionSafe(standPos, safeBtn.part, btnRadius) then
						Hub.Log("DETAILED", "AutoButtons", "Entity entered LoS during hold—retreating!")
						Hub.MoveByMode(char, getSafeRetreatCF())
						Hub.RestoreCamera(nil)
						return true
					end
					return false
				end)

				if not triggered then
					markButtonGuarded(safeBtn.prompt, safeBtn.part, Hub.Config.GuardedButtonCooldownSec)
					Hub.Log("DEBUG", "AutoButtons", "Button guarded/interrupted; cooling down: " .. safeBtn.part.Name)
					task.wait(0.4)
					continue
				end

				-- If prompt remains enabled immediately after trigger, put on cooldown so it isn't spammed
				task.wait(0.25)
				if safeBtn.prompt and safeBtn.prompt.Parent and safeBtn.prompt.Enabled then
					markButtonGuarded(safeBtn.prompt, safeBtn.part, Hub.Config.GuardedButtonCooldownSec)
				end
			end

			if allPressed and Hub.Alive and Hub.Round.AutoButtonsOn then
				char = player.Character
				root = char and char:FindFirstChild("HumanoidRootPart")
				if root and Hub.IsCharacterAlive(char) and not Hub.IsPositionSafe(startCF.Position, nil, btnRadius) then
					Hub.Log("BASIC", "AutoButtons", "All buttons pressed! Threat near original spot—holding safely until clear...")
					Hub.RestoreCamera(nil)
					while Hub.Alive and Hub.Round.AutoButtonsOn and Hub.IsCharacterAlive(char) do
						if Hub.IsPositionSafe(startCF.Position, nil, btnRadius) then
							Hub.Log("BASIC", "AutoButtons", "Original spot is now clear! Returning...")
							break
						end
						local holdCF = getSafeRetreatCF()
						if holdCF and (root.Position - holdCF.Position).Magnitude > 4 then
							Hub.MoveByMode(char, holdCF)
						end
						task.wait(0.5)
						char = player.Character
						root = char and char:FindFirstChild("HumanoidRootPart")
					end
				else
					Hub.Log("BASIC", "AutoButtons", "All buttons pressed! Returning safely.")
				end
			end

			Hub.Round.AutoButtonsOn = false
			btnAutoBtn.Text = "[B] Safe Auto-Buttons: OFF"
			btnAutoBtn.BackgroundColor3 = T.BgCard
			char = player.Character
			root = char and char:FindFirstChild("HumanoidRootPart")
			if root and root.Parent and Hub.IsCharacterAlive(char) then
				Hub.MoveByMode(char, getSafeRetreatCF())
			end
			Hub.RestoreCamera(startCamCF)
		end)
	end
end

btnEntESP.MouseButton1Click:Connect(Hub.Round.CycleEntityESP)
btnShield.MouseButton1Click:Connect(Hub.Round.ToggleShield)
btnBtnESP.MouseButton1Click:Connect(Hub.Round.ToggleButtonESP)
btnAutoBtn.MouseButton1Click:Connect(Hub.Round.ToggleAutoButtons)

-- Wall-sliding repulsor shield helper
local function applyWallSlidingRepulsion(char, root)
	if Hub.Runtime.ActiveMoveCount > 0 or Hub.Runtime.ActiveDebuffLock or Hub.Runtime.ShieldFallbackBusy then return end
	local pushRadius = Hub.Config.ShieldTriggerDist or Hub.Config.SafeRadius or 20
	local nearestRoot = nil
	local nearestDist = math.huge

	for _, threat in safeIpairs(Hub.GetThreatEntries()) do
		local entRoot = threat.part
		if entRoot and entRoot:IsA("BasePart") and entRoot.Parent then
			local d = (root.Position - entRoot.Position).Magnitude
			if d > 0.05 and d <= pushRadius and d < nearestDist then
				nearestDist = d
				nearestRoot = entRoot
			end
		end
	end

	if not nearestRoot then return end

	local baseDir = Vector3.new(root.Position.X - nearestRoot.Position.X, 0, root.Position.Z - nearestRoot.Position.Z)
	if baseDir.Magnitude < 0.01 then
		baseDir = Vector3.new(1, 0, 0)
	else
		baseDir = baseDir.Unit
	end

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = {char, nearestRoot.Parent}

	local angles = {0, 35, -35, 70, -70, 105, -105, 145, -145}
	local bestDir = nil
	local bestClearance = -1

	for _, deg in ipairs(angles) do
		local rad = math.rad(deg)
		local c, s = math.cos(rad), math.sin(rad)
		local cand = Vector3.new(baseDir.X * c - baseDir.Z * s, 0, baseDir.X * s + baseDir.Z * c).Unit
		local hit = Workspace:Raycast(root.Position + Vector3.new(0, 1.5, 0), cand * 7.5, rayParams)
		local clearDist = hit and hit.Distance or 7.5
		if clearDist > bestClearance then
			bestClearance = clearDist
			bestDir = cand
		end
	end

	if bestDir and bestClearance > 2.2 then
		root.AssemblyLinearVelocity = (bestDir * 44) + Vector3.new(0, root.AssemblyLinearVelocity.Y, 0)
	else
		-- Boxed-in fallback: defer to the safe movement path off the Heartbeat callback.
		local safeCF = Hub.FindSafestReturnCFrame(root.CFrame, nil, pushRadius)
		if safeCF and not Hub.Runtime.ShieldFallbackBusy then
			Hub.Runtime.ShieldFallbackBusy = true
			Hub.SafeSpawn("ShieldFallback", function()
				local ok, moved = pcall(function()
					if not Hub.Alive or not Hub.Round.ShieldOn or Hub.Runtime.ActiveDebuffLock then
						return false
					end
					local c = player.Character
					local r = c and c:FindFirstChild("HumanoidRootPart")
					if not (c and r and r.Parent) then return false end
					return Hub.SafeTeleport(c, safeCF)
				end)
				Hub.Runtime.ShieldFallbackBusy = false
				if not ok then
					Hub.Log("ERROR", "ROUND", "Shield fallback teleport error: " .. tostring(moved))
				end
			end)
		end
	end
end

local radarThrottle = 0
local scanCardThrottle = 0
local buttonHLActive = false
Hub.AddConn(RunService.Heartbeat:Connect(function(dt)
	if not Hub.Alive then return end
	local entitiesFolder = Workspace:FindFirstChild("Entities")
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local roundOnScreen = Hub.IsTabOnScreen("ROUND")

	if Hub.Round.ShieldOn and root and char then
		applyWallSlidingRepulsion(char, root)
	end

	scanCardThrottle += dt
	if scanCardThrottle >= 3.0 then
		scanCardThrottle = 0
		if roundOnScreen or Hub.Round.VendingEspOn then
			pcall(refreshVendingUI)
		end
		if roundOnScreen or Hub.Round.ShopEspOn then
			pcall(refreshShopUI)
		end
	end

	radarThrottle += dt
	if radarThrottle < 0.2 then return end
	radarThrottle = 0

	local activeEnts = entitiesFolder and entitiesFolder:GetChildren() or {}
	local radarUIOnScreen = roundOnScreen and Hub.Round.RadarVisible
	radarHdr.Text = string.format("LIVE ENTITY RADAR [U: Toggle] — Active: %d", #activeEnts)

	local seen = {}
	for _, ent in safeIpairs(activeEnts) do
		seen[ent] = true
		local tint = ent:GetAttribute("Tint") or Color3.fromRGB(255, 95, 95)

		local showHL = (Hub.Round.EspMode == "HIGHLIGHT" or Hub.Round.EspMode == "BOTH")
		local hl = ent:FindFirstChild("HubEntityHL")
		if showHL then
			if not hl then
				hl = Instance.new("Highlight", ent)
				hl.Name = "HubEntityHL"
			end
			hl.FillColor = tint
			hl.OutlineColor = Color3.new(1, 1, 1)
			hl.FillTransparency = 0.45
		elseif hl then
			hl:Destroy()
		end

		local showName = (Hub.Round.EspMode == "NAME" or Hub.Round.EspMode == "BOTH")
		local head = ent:IsA("Model") and (ent:FindFirstChild("Head") or ent.PrimaryPart) or ent
		if head and head:IsA("BasePart") then
			local bb = head:FindFirstChild("HubEntityBB")
			if showName then
				if not bb then
					bb = Instance.new("BillboardGui", head)
					bb.Name = "HubEntityBB"
					bb.Size = UDim2.new(0, 140, 0, 26)
					bb.StudsOffset = Vector3.new(0, 3.2, 0)
					bb.AlwaysOnTop = true
					local tl = Instance.new("TextLabel", bb)
					tl.Size = UDim2.new(1, 0, 1, 0)
					tl.BackgroundTransparency = 1
					tl.Font = Enum.Font.GothamBold
					tl.TextSize = 11
					tl.TextStrokeTransparency = 0.3
				end
				local lbl = bb:FindFirstChildOfClass("TextLabel")
				if lbl then
					lbl.Text = ent.Name
					lbl.TextColor3 = tint
				end
			elseif bb then
				bb:Destroy()
			end
		end

		if radarUIOnScreen then
			local row = radarRows[ent]
			if not row then
				row = Instance.new("TextLabel", radarList)
				row.Size = UDim2.new(1, -4, 0, 20)
				row.BackgroundColor3 = T.BgCard
				row.Font = Enum.Font.Code
				row.TextSize = 10
				row.TextXAlignment = Enum.TextXAlignment.Left
				Hub.StyleCard(row, 4, T.Border, "BgCard")
				radarRows[ent] = row
			end
			local dist = (head and head:IsA("BasePart") and root) and math.floor((head.Position - root.Position).Magnitude) or 0
			local sightMax = tonumber(ent:GetAttribute("SightMax")) or 200
			local inSight = checkEntityLoS(ent, char, root)
			local tag = (inSight and dist <= sightMax) and "IN SIGHT (ALERT!)" or (inSight and "IN SIGHT (FAR)" or "HIDDEN")
			row.TextColor3 = (tag == "IN SIGHT (ALERT!)") and Color3.fromRGB(255, 110, 115)
				or (tag == "IN SIGHT (FAR)") and Color3.fromRGB(255, 205, 110)
				or Color3.fromRGB(120, 235, 165)
			row.Text = string.format(" %s [%dm] | %s | Diff:%s Spd:%s",
				ent.Name, dist, tag, tostring(ent:GetAttribute("Difficulty") or "?"), tostring(ent:GetAttribute("WalkSpeedMax") or "?"))
		end
	end

	if radarUIOnScreen then
		for ent, row in pairs(radarRows) do
			if not seen[ent] then
				row:Destroy()
				radarRows[ent] = nil
			end
		end
	end

	if Hub.Round.ButtonEspOn then
		buttonHLActive = true
	end
	local btnFolder = Workspace:FindFirstChild("Buttons")
	if btnFolder and (Hub.Round.ButtonEspOn or buttonHLActive) then
		local btnEspOn = Hub.Round.ButtonEspOn
		if not btnEspOn then
			buttonHLActive = false
		end
		for _, obj in safeIpairs(btnFolder:GetDescendants()) do
			if obj:IsA("ProximityPrompt") and obj.Parent and obj.Parent:IsA("BasePart") then
				local bhl = obj.Parent:FindFirstChild("HubButtonHL")
				if btnEspOn and obj.Enabled then
					if not bhl then
						bhl = Instance.new("Highlight", obj.Parent)
						bhl.Name = "HubButtonHL"
						bhl.FillColor = Color3.fromRGB(70, 235, 130)
						bhl.OutlineColor = Color3.new(1, 1, 1)
						bhl.FillTransparency = 0.4
					end
				elseif bhl then
					bhl:Destroy()
				end
			end
		end
	end
end))

pcall(refreshVendingUI)
pcall(refreshShopUI)

table.insert(Hub.CleanupCallbacks, function()
	for _, d in safeIpairs(Workspace:GetDescendants()) do
		if d.Name == "HubEntityHL" or d.Name == "HubEntityBB" or d.Name == "HubButtonHL" or d.Name == "HubVendingHL" or d.Name == "HubShopStallHL" then
			d:Destroy()
		end
	end
end)

table.insert(Hub.ResetCallbacks, function()
	Hub.Round.EspMode = "OFF"
	espIdx = 1
	btnEntESP.Text = "[X] Entity ESP: OFF"
	btnEntESP.BackgroundColor3 = T.BgCard

	Hub.Round.ShieldOn = false
	btnShield.Text = "[C] Repulsion Shield: OFF"
	btnShield.BackgroundColor3 = T.BgCard
	Hub.RemoveHighlight("SelfShieldGlow")

	Hub.Round.ButtonEspOn = false
	btnBtnESP.Text = "[V] Button ESP: OFF"
	btnBtnESP.BackgroundColor3 = T.BgCard

	Hub.Round.AutoButtonsOn = false
	btnAutoBtn.Text = "[B] Safe Auto-Buttons: OFF"
	btnAutoBtn.BackgroundColor3 = T.BgCard

	Hub.Round.VendingEspOn = false
	btnVendESP.Text = "HL: OFF"
	btnVendESP.BackgroundColor3 = T.BgCard
	btnVendESP.TextColor3 = T.TextSub
	pcall(refreshVendingUI)

	Hub.Round.ShopEspOn = false
	btnShopHL.Text = "HL: OFF"
	btnShopHL.BackgroundColor3 = T.BgCard
	btnShopHL.TextColor3 = T.TextSub
	pcall(refreshShopUI)

	Hub.Round.RadarVisible = true
	radarCard.Visible = true
	table.clear(Hub.Runtime.GuardedButtons)
end)
end

-- ============================================================================
-- MASTER DEV HUB v2.0 (v10.1 FIXED BUILD) | PART 3: ITEMS & LOBBY TABS
-- ============================================================================
do
local itemsScroll = Hub.TabScrolls.ITEMS
Hub.Items = {
	Collecting = false,
	FilterMode = "ALL",
	SelectedTypes = {},
	EspTypes = {},
	AllEspOn = false,
}

local itemColors = {}
local itemRows = {}
local itemHighlights = {}
local collectedModels = {}
local visitedSafeCFrames = {}

local function getCategoryColor(name)
	if itemColors[name] then return itemColors[name] end
	local hash = 0
	for i = 1, #name do
		hash = (hash * 31 + string.byte(name, i)) % 360
	end
	local col = Color3.fromHSV(hash / 360, 0.85, 1)
	itemColors[name] = col
	return col
end

local itemHeaderCard = Instance.new("Frame", itemsScroll)
itemHeaderCard.Size = UDim2.new(1, 0, 0, 26)
itemHeaderCard.BackgroundColor3 = T.BgCard
Hub.StyleCard(itemHeaderCard, 6, T.Border, "BgCard")

local itemCountLbl = Instance.new("TextLabel", itemHeaderCard)
itemCountLbl.Size = UDim2.new(1, -16, 1, 0)
itemCountLbl.Position = UDim2.new(0, 8, 0, 0)
itemCountLbl.BackgroundTransparency = 1
itemCountLbl.Text = "Uncollected Items: 0 | Status: Idle"
itemCountLbl.TextColor3 = T.TextMain
itemCountLbl.Font = Enum.Font.GothamMedium
itemCountLbl.TextSize = 11
itemCountLbl.TextXAlignment = Enum.TextXAlignment.Left
trackLabel(itemCountLbl, "TextMain")

local btnStartGrab = Hub.MakeButton(itemsScroll, "[L] START SAFE GRAB", T.Success, Color3.new(1, 1, 1))
btnStartGrab.Size = UDim2.new(1, 0, 0, 28)

local iRow2 = Instance.new("Frame", itemsScroll)
iRow2.Size = UDim2.new(1, 0, 0, 26)
iRow2.BackgroundTransparency = 1

local btnItemMode = Hub.MakeButton(iRow2, "Mode: COLLECT ALL", T.AccentSoft, T.TextMain)
btnItemMode.Size = UDim2.new(0.62, -3, 1, 0)
btnItemMode.TextSize = 10

local btnAllItemESP = Hub.MakeButton(iRow2, "ESP: ALL OFF", T.BgCard, T.TextSub)
btnAllItemESP.Size = UDim2.new(0.38, -3, 1, 0)
btnAllItemESP.Position = UDim2.new(0.62, 6, 0, 0)
btnAllItemESP.TextSize = 10

local lurePolicyRow = Instance.new("Frame", itemsScroll)
lurePolicyRow.Size = UDim2.new(1, 0, 0, 26)
lurePolicyRow.BackgroundTransparency = 1

local btnLurePolicy = Hub.MakeButton(lurePolicyRow, "Lure Items: " .. (Hub.Config.LureItemPolicy or "SAFE COLLECT"), T.AccentSoft, T.TextMain)
btnLurePolicy.Size = UDim2.new(0.54, -3, 1, 0)
btnLurePolicy.TextSize = 9

local btnDebuffLock = Hub.MakeButton(lurePolicyRow, "Debuff Lock: " .. (Hub.Config.DebuffMoveLock and "ON" or "OFF"), Hub.Config.DebuffMoveLock and T.Success or T.BgCard, T.TextMain)
btnDebuffLock.Size = UDim2.new(0.46, -3, 1, 0)
btnDebuffLock.Position = UDim2.new(0.54, 6, 0, 0)
btnDebuffLock.TextSize = 9

local lurePolicies = {"SKIP", "SAFE COLLECT", "NORMAL"}
btnLurePolicy.MouseButton1Click:Connect(function()
	local idx = table.find(lurePolicies, Hub.Config.LureItemPolicy) or 1
	idx = (idx % #lurePolicies) + 1
	Hub.Config.LureItemPolicy = lurePolicies[idx]
	btnLurePolicy.Text = "Lure Items: " .. Hub.Config.LureItemPolicy
	Hub.Log("DETAILED", "ITEMS", "Lure item policy set to " .. Hub.Config.LureItemPolicy)
	Hub.SaveConfig()
end)

btnDebuffLock.MouseButton1Click:Connect(function()
	Hub.Config.DebuffMoveLock = not Hub.Config.DebuffMoveLock
	btnDebuffLock.Text = "Debuff Lock: " .. (Hub.Config.DebuffMoveLock and "ON" or "OFF")
	btnDebuffLock.BackgroundColor3 = Hub.Config.DebuffMoveLock and T.Success or T.BgCard
	if not Hub.Config.DebuffMoveLock then
		Hub.SetDebuffLock(false, "Debuff")
	end
	Hub.Log("DETAILED", "DEBUFF", "Debuff Move-Lock: " .. (Hub.Config.DebuffMoveLock and "ON" or "OFF"))
	Hub.SaveConfig()
end)

table.insert(Hub.ResetCallbacks, function()
	btnLurePolicy.Text = "Lure Items: " .. (Hub.Config.LureItemPolicy or "SAFE COLLECT")
	btnDebuffLock.Text = "Debuff Lock: " .. (Hub.Config.DebuffMoveLock and "ON" or "OFF")
	btnDebuffLock.BackgroundColor3 = Hub.Config.DebuffMoveLock and T.Success or T.BgCard
	if not Hub.Config.DebuffMoveLock then
		Hub.SetDebuffLock(false, "Debuff")
	end
end)

local catListFrame = Instance.new("Frame", itemsScroll)
catListFrame.Size = UDim2.new(1, 0, 0, 0)
catListFrame.AutomaticSize = Enum.AutomaticSize.Y
catListFrame.BackgroundTransparency = 1
Instance.new("UIListLayout", catListFrame).Padding = UDim.new(0, 4)

local function getMapItems()
	local folder = Workspace:FindFirstChild("Items")
	if not folder then return {} end

	for model, _ in pairs(collectedModels) do
		if not model or not model.Parent then
			collectedModels[model] = nil
		end
	end

	local found = {}
	local processedModels = {}

	for prompt, _ in pairs(Hub.Cache.Prompts) do
		if prompt and prompt.Parent and prompt.Enabled and prompt:IsDescendantOf(folder) then
			local model = prompt.Parent
			while model and model.Parent and model.Parent ~= folder do
				model = model.Parent
			end

			if model and model.Parent == folder and not collectedModels[model] and not processedModels[model] then
				local part = prompt.Parent
				if part and part:IsA("BasePart") then
					local act = (prompt.ActionText or ""):lower()
					if not string.find(act, "cost") and (act == "grab" or act == "collect" or act == "pick up" or act == "take") then
						processedModels[model] = true
						table.insert(found, {
							model = model,
							name = model.Name,
							prompt = prompt,
							part = part,
							lureImbued = Hub.IsItemLureImbued(model),
						})
					end
				end
			end
		end
	end
	return found
end

local function updateItemHighlights(items)
	local valid = {}
	for _, entry in safeIpairs(items) do
		if Hub.Items.EspTypes[entry.name] then
			valid[entry.model] = true
			if not itemHighlights[entry.model] or not itemHighlights[entry.model].Parent then
				local hl = Instance.new("Highlight")
				hl.Name = "HubItemCatESP"
				hl.FillColor = getCategoryColor(entry.name)
				hl.OutlineColor = Color3.new(1, 1, 1)
				hl.FillTransparency = 0.45
				hl.Adornee = entry.model
				hl.Parent = entry.model
				itemHighlights[entry.model] = hl
			end
		end
	end

	for model, hl in pairs(itemHighlights) do
		if not valid[model] or not model or not model.Parent then
			if hl and hl.Parent then hl:Destroy() end
			itemHighlights[model] = nil
		end
	end
end

table.insert(Hub.CleanupCallbacks, function()
	for _, hl in pairs(itemHighlights) do
		if hl and hl.Parent then hl:Destroy() end
	end
	table.clear(itemHighlights)
end)

function Hub.Items.RefreshUI(statusText)
	local items = getMapItems()
	local counts = {}
	for _, entry in safeIpairs(items) do
		counts[entry.name] = (counts[entry.name] or 0) + 1
	end

	itemCountLbl.Text = string.format("Uncollected: %d | %s", #items, statusText or (Hub.Items.Collecting and "Collecting..." or "Idle"))
	updateItemHighlights(items)

	for name, row in pairs(itemRows) do
		if not counts[name] then
			row.holder:Destroy()
			itemRows[name] = nil
		end
	end

	for name, qty in pairs(counts) do
		local row = itemRows[name]
		local catCol = getCategoryColor(name)

		if not row then
			local holder = Instance.new("Frame", catListFrame)
			holder.Size = UDim2.new(1, 0, 0, 24)
			holder.BackgroundTransparency = 1

			local grabBtn = Hub.MakeButton(holder, "", T.BgCard, T.TextMain)
			grabBtn.Size = UDim2.new(1, -60, 1, 0)
			grabBtn.TextSize = 10
			grabBtn.TextXAlignment = Enum.TextXAlignment.Left

			local espBtn = Hub.MakeButton(holder, "ESP", T.BgCard, T.TextSub)
			espBtn.Size = UDim2.new(0, 54, 1, 0)
			espBtn.Position = UDim2.new(1, -54, 0, 0)
			espBtn.TextSize = 10

			row = {holder = holder, grabBtn = grabBtn, espBtn = espBtn}
			itemRows[name] = row

			grabBtn.MouseButton1Click:Connect(function()
				Hub.Items.SelectedTypes[name] = not Hub.Items.SelectedTypes[name]
				Hub.Items.FilterMode = "SPECIFIC"
				btnItemMode.Text = "Mode: SPECIFIC ONLY"
				btnItemMode.BackgroundColor3 = T.Warning
				Hub.Items.RefreshUI()
			end)

			espBtn.MouseButton1Click:Connect(function()
				Hub.Items.EspTypes[name] = not Hub.Items.EspTypes[name]
				Hub.Log("DEBUG", "ITEMS", string.format("Category ESP [%s]: %s", name, tostring(Hub.Items.EspTypes[name])))
				Hub.Items.RefreshUI()
			end)
		end

		local isPicked = (Hub.Items.FilterMode == "ALL") or Hub.Items.SelectedTypes[name]
		row.grabBtn.BackgroundColor3 = isPicked and T.Success or T.BgCard
		row.grabBtn.Text = string.format("  [%s] %s (x%d)", isPicked and "✓" or " ", name, qty)

		local isEspOn = Hub.Items.EspTypes[name] == true
		row.espBtn.BackgroundColor3 = isEspOn and catCol or T.BgCard
		row.espBtn.TextColor3 = isEspOn and Color3.new(1, 1, 1) or T.TextSub
		row.espBtn.Text = isEspOn and "ESP ON" or "ESP"
	end
end

local function getSafeReturnCF(startCF, itemAnchors)
	return Hub.FindSafestReturnCFrame(startCF, itemAnchors or visitedSafeCFrames, Hub.Config.ItemSafeDist or Hub.Config.SafeRadius or 20)
end

function Hub.Items.ToggleCollect()
	Hub.Items.Collecting = not Hub.Items.Collecting
	btnStartGrab.Text = Hub.Items.Collecting and "[L] STOP SAFE GRAB" or "[L] START SAFE GRAB"
	btnStartGrab.BackgroundColor3 = Hub.Items.Collecting and T.Danger or T.Success
	Hub.Log("BASIC", "ITEMS", "Safe Item Collector: " .. (Hub.Items.Collecting and "STARTED" or "STOPPED"))

	if Hub.Items.Collecting then
		Hub.SafeSpawn("ItemCollector", function()
			local char = player.Character
			local root = char and char:FindFirstChild("HumanoidRootPart")
			if not root then Hub.Items.Collecting = false return end

			local startCF = root.CFrame
			local startCamCF = camera.CFrame
			table.clear(visitedSafeCFrames)
			local itemRadius = Hub.Config.ItemSafeDist or Hub.Config.SafeRadius or 20
			local policy = Hub.Config.LureItemPolicy or "SAFE COLLECT"

			while Hub.Alive and Hub.Items.Collecting do
				char = player.Character
				root = char and char:FindFirstChild("HumanoidRootPart")
				if not root then break end

				if Hub.Runtime.ActiveDebuffLock then
					Hub.Items.RefreshUI("Debuff Move-Lock active...")
					task.wait(0.25)
					continue
				end

				local rawItems = getMapItems()
				local candidates = {}

				for _, entry in safeIpairs(rawItems) do
					local matchesFilter = (Hub.Items.FilterMode == "ALL") or Hub.Items.SelectedTypes[entry.name]
					local isLure = entry.lureImbued or Hub.IsItemLureImbued(entry.model)
					if matchesFilter and not (isLure and policy == "SKIP") then
						local dist = (entry.part.Position - root.Position).Magnitude
						table.insert(candidates, {
							model = entry.model,
							name = entry.name,
							prompt = entry.prompt,
							part = entry.part,
							lureImbued = isLure,
							dist = dist,
						})
					end
				end

				if #candidates == 0 then
					Hub.Log("BASIC", "ITEMS", "All matching items collected! Returning safely.")
					break
				end

				table.sort(candidates, function(a, b) return a.dist < b.dist end)

				local safeTarget = nil
				for _, entry in safeIpairs(candidates) do
					if Hub.IsPositionSafe(entry.part.Position + Vector3.new(0, 3, 0), entry.model, itemRadius) then
						safeTarget = entry
						break
					end
				end

				if not safeTarget then
					Hub.Items.RefreshUI("Entity near item! Evading...")
					Hub.Log("DETAILED", "ITEMS", "Entity within safe radius—moving to safest fallback...")
					local safeCF = getSafeReturnCF(startCF, visitedSafeCFrames)
					if safeCF and (root.Position - safeCF.Position).Magnitude > 2.5 then
						Hub.MoveByMode(char, safeCF)
					end
					Hub.RestoreCamera(nil)
					task.wait(1.0)
					continue
				end

				Hub.Items.RefreshUI("Grabbing " .. safeTarget.name)
				Hub.Log("DETAILED", "ITEMS", "Grabbing: " .. safeTarget.name .. (safeTarget.lureImbued and (" [" .. policy .. "]") or ""))
				camera.CameraType = Enum.CameraType.Scriptable

				local pos = safeTarget.part.Position + Vector3.new(0, 3, 0)
				local targetCF = CFrame.new(pos)
				Hub.MoveByMode(char, targetCF)
				camera.CFrame = CFrame.lookAt(pos + Vector3.new(0, 2, 0.05), safeTarget.part.Position)
				table.insert(visitedSafeCFrames, targetCF)
				task.wait(0.12)

				local safeHoldArmed = false
				if safeTarget.lureImbued and policy == "SAFE COLLECT" then
					Hub.SetDebuffLock(true, "SafeHold")
					safeHoldArmed = true
				end

				if not Hub.IsCharacterAlive(char) then
					if safeHoldArmed then
						Hub.SetDebuffLock(false, "SafeHold")
						safeHoldArmed = false
					end
					break
				end

				local interactionOk = true
				local okCollect, collectErr = pcall(function()
					local promptTriggered = Hub.TriggerPrompt(safeTarget.prompt, function()
						return not (Hub.Alive and Hub.Items.Collecting and Hub.IsCharacterAlive(char))
					end)
					if not promptTriggered then
						interactionOk = false
						return
					end

					if safeHoldArmed then
						-- Adaptive SAFE COLLECT hold: arm before the prompt, detect the
						-- Lure pull debuff, then wait for it to clear after a short
						-- grace window. Bounded timeout ensures SafeHold can never
						-- deadlock the collector or BOOST heartbeat; cleanup below
						-- releases only the collector-owned reason on every exit path.
						local holdStart = os.clock()
						local sawDebuff = false
						local lastDebuffAt = nil
						local firstDebuffWindow = 6.0
						local safetyDeadline = holdStart + 45
						while Hub.Alive and Hub.Items.Collecting and Hub.IsCharacterAlive(char) do
							local active = Hub.HasActivePullDebuff()
							local now = os.clock()
							if active then
								sawDebuff = true
								lastDebuffAt = now
							end
							if sawDebuff then
								if not active and (now - (lastDebuffAt or holdStart)) >= 0.8 then
									break
								end
							elseif (now - holdStart) >= firstDebuffWindow then
								break
							end
							if now >= safetyDeadline then
								Hub.Log("BASIC", "ITEMS", "SAFE COLLECT hold timeout reached (45s); releasing SafeHold.")
								break
							end
							task.wait(0.2)
						end
					end
				end)

				-- Collector owns only "SafeHold"; BOOST heartbeat owns "Debuff".
				if safeHoldArmed then
					Hub.SetDebuffLock(false, "SafeHold")
					safeHoldArmed = false
				end

				if not okCollect then
					interactionOk = false
					Hub.Log("ERROR", "ITEMS", "SAFE COLLECT interaction error: " .. tostring(collectErr))
				end

				if interactionOk and Hub.Alive and Hub.Items.Collecting and Hub.IsCharacterAlive(player.Character) then
					if safeTarget.prompt and safeTarget.prompt.Parent and safeTarget.prompt.Enabled then
						Hub.Log("DEBUG", "ITEMS", "Item prompt still active after collection attempt: " .. safeTarget.name)
					end
					collectedModels[safeTarget.model] = true
					Hub.Items.RefreshUI()
				end
				task.wait(0.25)
			end

			-- Only release collector-owned SafeHold; BOOST heartbeat owns Debuff.
			Hub.SetDebuffLock(false, "SafeHold")
			Hub.Items.Collecting = false
			btnStartGrab.Text = "[L] START SAFE GRAB"
			btnStartGrab.BackgroundColor3 = T.Success
			char = player.Character
			if char and Hub.IsCharacterAlive(char) then
				Hub.MoveByMode(char, getSafeReturnCF(startCF, visitedSafeCFrames))
			end
			Hub.RestoreCamera(startCamCF)
			Hub.Items.RefreshUI("Idle")
		end)
	end
end

btnStartGrab.MouseButton1Click:Connect(Hub.Items.ToggleCollect)

btnItemMode.MouseButton1Click:Connect(function()
	Hub.Items.FilterMode = (Hub.Items.FilterMode == "ALL") and "SPECIFIC" or "ALL"
	btnItemMode.Text = "Mode: " .. (Hub.Items.FilterMode == "ALL" and "COLLECT ALL" or "SPECIFIC ONLY")
	btnItemMode.BackgroundColor3 = (Hub.Items.FilterMode == "ALL") and T.AccentSoft or T.Warning
	Hub.Items.RefreshUI()
end)

btnAllItemESP.MouseButton1Click:Connect(function()
	Hub.Items.AllEspOn = not Hub.Items.AllEspOn
	btnAllItemESP.Text = Hub.Items.AllEspOn and "ESP: ALL ON" or "ESP: ALL OFF"
	btnAllItemESP.BackgroundColor3 = Hub.Items.AllEspOn and T.Accent or T.BgCard
	btnAllItemESP.TextColor3 = Hub.Items.AllEspOn and Color3.new(1, 1, 1) or T.TextSub
	for _, entry in safeIpairs(getMapItems()) do
		Hub.Items.EspTypes[entry.name] = Hub.Items.AllEspOn
	end
	Hub.Items.RefreshUI()
end)

table.insert(Hub.ResetCallbacks, function()
	Hub.Items.FilterMode = "ALL"
	Hub.Items.AllEspOn = false
	table.clear(Hub.Items.SelectedTypes)
	table.clear(Hub.Items.EspTypes)
	btnItemMode.Text = "Mode: COLLECT ALL"
	btnItemMode.BackgroundColor3 = T.AccentSoft
	btnAllItemESP.Text = "ESP: ALL OFF"
	btnAllItemESP.BackgroundColor3 = T.BgCard
	btnAllItemESP.TextColor3 = T.TextSub
	if Hub.Items and Hub.Items.RefreshUI then
		pcall(Hub.Items.RefreshUI, "Idle")
	end
end)

local function anyItemEspOn()
	for _, on in pairs(Hub.Items.EspTypes) do
		if on then return true end
	end
	return false
end
local function itemsUiNeeded()
	if anyItemEspOn() then return true end
	return Hub.IsTabOnScreen("ITEMS")
end
Hub.SafeSpawn("ItemsRefreshLoop", function()
	while Hub.Alive do
		if itemsUiNeeded() then
			Hub.Items.RefreshUI()
		end
		task.wait(1)
	end
end)
end

-- Shared helper used by Auto-Dig and player status formatting.
local function stripRichText(str)
	return (tostring(str or ""):gsub("<[^>]+>", ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- ============================================================================
-- LOBBY TAB: AUTO-DIG (HYBRID CALIBRATION), CAT QUEST & ANTI-AFK [N]
-- ============================================================================
do
local lobbyScroll = Hub.TabScrolls.LOBBY
Hub.Lobby = {
	AutoDigOn = false,
	AutoCatOn = false,
}

local lobbyStatusCard = Instance.new("Frame", lobbyScroll)
lobbyStatusCard.Size = UDim2.new(1, 0, 0, 26)
lobbyStatusCard.BackgroundColor3 = T.BgCard
Hub.StyleCard(lobbyStatusCard, 6, T.Border, "BgCard")

local lobbyStatusLbl = Instance.new("TextLabel", lobbyStatusCard)
lobbyStatusLbl.Size = UDim2.new(1, -16, 1, 0)
lobbyStatusLbl.Position = UDim2.new(0, 8, 0, 0)
lobbyStatusLbl.BackgroundTransparency = 1
lobbyStatusLbl.Text = "Lobby Lock: IDLE | Available Digs: " .. tostring(player:GetAttribute("Digs") or 0)
lobbyStatusLbl.TextColor3 = T.TextMain
lobbyStatusLbl.Font = Enum.Font.GothamMedium
lobbyStatusLbl.TextSize = 11
lobbyStatusLbl.TextXAlignment = Enum.TextXAlignment.Left
trackLabel(lobbyStatusLbl, "TextMain")

-- Live status formatter: called on every Digs attribute change and lock change
-- so the LOBBY card never shows a stale dig count between loop iterations.
local function refreshLobbyStatusLabel()
	if not (lobbyStatusLbl and lobbyStatusLbl.Parent) then return end
	local digs = tonumber(player:GetAttribute("Digs")) or 0
	local text = string.format("Lobby Lock: %s | Digs: %d", tostring(Hub.LobbyLock or "IDLE"), digs)
	if lobbyStatusLbl.Text ~= text then
		lobbyStatusLbl.Text = text
	end
end
refreshLobbyStatusLabel()
Hub.AddConn(player:GetAttributeChangedSignal("Digs"):Connect(refreshLobbyStatusLabel))

local lRow1 = Instance.new("Frame", lobbyScroll)
lRow1.Size = UDim2.new(1, 0, 0, 28)
lRow1.BackgroundTransparency = 1

local btnAutoDig = Hub.MakeButton(lRow1, "[P] Memory Auto-Dig: OFF", T.BgCard, T.TextMain)
btnAutoDig.Size = UDim2.new(0.5, -3, 1, 0)
btnAutoDig.TextSize = 10

local btnAutoCat = Hub.MakeButton(lRow1, "[K] Cat Quest Cycle: OFF", T.BgCard, T.TextMain)
btnAutoCat.Size = UDim2.new(0.5, -3, 1, 0)
btnAutoCat.Position = UDim2.new(0.5, 6, 0, 0)
btnAutoCat.TextSize = 10

local btnAntiAfk = Hub.MakeButton(lobbyScroll, "[N] Anti-AFK: " .. (Hub.Config.AntiAfkEnabled and "ON" or "OFF"), Hub.Config.AntiAfkEnabled and T.Success or T.BgCard, T.TextMain)
btnAntiAfk.Size = UDim2.new(1, 0, 0, 26)
btnAntiAfk.TextSize = 10

local btnSyncBoth = Hub.MakeButton(lobbyScroll, "START BOTH (NON-CLASHING TURN-TAKING)", T.AccentSoft, T.TextMain)
btnSyncBoth.Size = UDim2.new(1, 0, 0, 26)
btnSyncBoth.TextSize = 10

local function syncLobbyAutomationButtons()
	btnAutoDig.Text = "[P] Memory Auto-Dig: " .. (Hub.Lobby.AutoDigOn and "ON" or "OFF")
	btnAutoDig.BackgroundColor3 = Hub.Lobby.AutoDigOn and T.Success or T.BgCard
	btnAutoCat.Text = "[K] Cat Quest Cycle: " .. (Hub.Lobby.AutoCatOn and "ON" or "OFF")
	btnAutoCat.BackgroundColor3 = Hub.Lobby.AutoCatOn and T.Success or T.BgCard
	local bothOn = Hub.Lobby.AutoDigOn and Hub.Lobby.AutoCatOn
	btnSyncBoth.Text = bothOn and "STOP BOTH LOBBY AUTOMATIONS" or "START BOTH (NON-CLASHING TURN-TAKING)"
	btnSyncBoth.BackgroundColor3 = bothOn and T.Danger or T.AccentSoft
end

table.insert(Hub.ResetCallbacks, function()
	-- RESET ALL stops active lobby automations safely (their loops observe these flags).
	if Hub.Lobby.AutoDigOn and Hub.Lobby.ToggleAutoDig then
		Hub.Lobby.ToggleAutoDig()
	end
	if Hub.Lobby.AutoCatOn and Hub.Lobby.ToggleAutoCat then
		Hub.Lobby.ToggleAutoCat()
	end
	syncLobbyAutomationButtons()
end)

Hub.CreateNumberControl(lobbyScroll, "Dig Animation Delay (sec)", "DigDelay", 0.2, 5.0)

local function syncAntiAfkUi()
	btnAntiAfk.Text = "[N] Anti-AFK: " .. (Hub.Config.AntiAfkEnabled and "ON" or "OFF")
	btnAntiAfk.BackgroundColor3 = Hub.Config.AntiAfkEnabled and T.Success or T.BgCard
end

table.insert(Hub.ResetCallbacks, function()
	syncAntiAfkUi()
end)

function Hub.Lobby.ToggleAntiAfk()
	Hub.Config.AntiAfkEnabled = not Hub.Config.AntiAfkEnabled
	syncAntiAfkUi()
	Hub.Log("BASIC", "AntiAFK", "Anti-AFK: " .. (Hub.Config.AntiAfkEnabled and "ON" or "OFF"))
	Hub.SaveConfig()
end
btnAntiAfk.MouseButton1Click:Connect(Hub.Lobby.ToggleAntiAfk)

local function sendAntiAfkPulse(reason)
	if not Hub.Alive or not Hub.Config.AntiAfkEnabled then return end
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
	Hub.Log("DEBUG", "AntiAFK", "Keep-alive heartbeat sent (" .. tostring(reason or "heartbeat") .. ")")
end

Hub.AddConn(player.Idled:Connect(function()
	sendAntiAfkPulse("Player.Idled")
end))

Hub.SafeSpawn("AntiAfkHeartbeat", function()
	while Hub.Alive do
		local interval = math.max(60, tonumber(Hub.Config.AntiAfkIntervalSec) or 540)
		local elapsed = 0
		while Hub.Alive and elapsed < interval do
			task.wait(1)
			elapsed += 1
		end
		if Hub.Alive and Hub.Config.AntiAfkEnabled then
			sendAntiAfkPulse("9m timer")
		end
	end
end)

local SAND_MAX_LAYERS = 16
local SAND_SAMPLE_COORDS = {{0, 0}, {-4, -4}, {5, 4}}
local columnHeights = {} -- [key] = exact remaining top layer (nil = not yet resolved)
local prunedCeiling = {} -- [key] = proven upper bound of remaining top layer
local detectedCeiling = nil -- highest filled layer seen during current pit pass
local calibrationDone = false
local isRecentlyDigging = false
local sessionLoot = {}
local recentPlayerLoot = {}
local pendingBroadcastLoot = {}
local lastKnownMoney = player:GetAttribute("Money") or 0

local function recordDigLoot(rawName, amount)
	if not (Hub.Lobby.AutoDigOn or isRecentlyDigging) then return end
	local clean = stripRichText(tostring(rawName))
	if clean == "" then return end
	amount = math.max(1, math.floor(tonumber(amount) or 1))
	sessionLoot[clean] = (sessionLoot[clean] or 0) + amount
	Hub.Log("DETAILED", "AutoDig", string.format("Loot: +%d %s", amount, clean))
end

local function printDigSummary()
	local names = {}
	for name in pairs(sessionLoot) do table.insert(names, name) end
	table.sort(names, function(a, b) return string.lower(a) < string.lower(b) end)
	local parts = {}
	for _, name in ipairs(names) do
		table.insert(parts, string.format("%s (x%d)", name, math.floor(tonumber(sessionLoot[name]) or 0)))
	end
	if #parts > 0 then
		Hub.Log("BASIC", "AutoDig", "Session Summary -> " .. table.concat(parts, ", "))
	else
		Hub.Log("BASIC", "AutoDig", "Session Summary -> No drops this batch.")
	end
	table.clear(sessionLoot)
	table.clear(recentPlayerLoot)
	table.clear(pendingBroadcastLoot)
end

-- Name-aware boundary check so "Bob" does not match "Bobby" in server broadcasts.
local function prefixMentionsName(prefix, name)
	if type(name) ~= "string" or name == "" then return false end
	local start = 1
	while true do
		local s, e = string.find(prefix, name, start, true)
		if not s then return false end
		local before = (s > 1) and string.sub(prefix, s - 1, s - 1) or ""
		local after = (e < #prefix) and string.sub(prefix, e + 1, e + 1) or ""
		local beforeWord = before ~= "" and string.match(before, "[%w_]") ~= nil
		local afterWord = after ~= "" and string.match(after, "[%w_]") ~= nil
		if not beforeWord and not afterWord then return true end
		start = s + 1
	end
end

-- Sand Pit chat forms (Minus Elevation):
--   Player-only : You dug up a 'Soda'. You will start with this item in the next game you play.
--   Broadcast   : <Player> dug up an ultra rare 'Witches Brew'.
-- Returns itemName, isBroadcast, or nil when the line is unrelated.
local function parseDigLootMessage(txt)
	if not txt or txt == "" then return nil, false end
	local item = txt:match("^You dug up an? ultra rare%s*'([^']+)'")
		or txt:match("^You dug up an?%s*'([^']+)'")
	if item then
		item = item:gsub("^%s+", ""):gsub("%s+$", "")
		if item ~= "" then return item, false end
	end
	local prefix, broadcastItem = txt:match("^(.-) dug up an ultra rare%s*'([^']+)'")
	if broadcastItem and prefix then
		prefix = prefix:gsub("^%s+", ""):gsub("%s+$", "")
		local isOwn = prefixMentionsName(prefix, player.Name)
			or prefixMentionsName(prefix, player.DisplayName)
		if isOwn then
			broadcastItem = broadcastItem:gsub("^%s+", ""):gsub("%s+$", "")
			if broadcastItem ~= "" then return broadcastItem, true end
		end
	end
	return nil, false
end

-- Shared between the chat listener and Cat Quest turn-in verification.
Hub.CatRewardState = { awaiting = false, confirmedAt = 0, deadline = 0 }

Hub.AddConn(TextChatService.MessageReceived:Connect(function(msg)
	if not Hub.Alive then return end
	if msg.TextSource == nil then
		local rewardState = Hub.CatRewardState
		if rewardState and rewardState.awaiting and os.clock() <= rewardState.deadline then
			local sysTxt = string.lower(stripRichText(msg.Text or ""))
			if string.find(sysTxt, "rewarded with", 1, true)
				or (string.find(sysTxt, "kitty", 1, true) and string.find(sysTxt, "reward", 1, true))
				or (string.find(sysTxt, "cat quest", 1, true) and (string.find(sysTxt, "complete", 1, true) or string.find(sysTxt, "finish", 1, true))) then
				rewardState.confirmedAt = os.clock()
				rewardState.awaiting = false
			end
		end
	end
	if not (Hub.Lobby.AutoDigOn or isRecentlyDigging) then return end
	if msg.TextSource then return end

	local txt = stripRichText(msg.Text or "")
	if txt == "" then return end

	local item, isBroadcast = parseDigLootMessage(txt)
	if not item then return end
	local key = string.lower(item)
	local now = os.clock()

	if isBroadcast then
		-- If the player-only line was already counted, this broadcast is a duplicate.
		local recentAt = recentPlayerLoot[key]
		if recentAt and (now - recentAt) <= 1.5 then
			recentPlayerLoot[key] = nil
			return
		end
		pendingBroadcastLoot[key] = (pendingBroadcastLoot[key] or 0) + 1
		recordDigLoot(item, 1)
	else
		-- If the server broadcast reached us first, let it stand as this item's single entry.
		local pending = pendingBroadcastLoot[key] or 0
		if pending > 0 then
			pendingBroadcastLoot[key] = pending - 1
			return
		end
		recentPlayerLoot[key] = now
		recordDigLoot(item, 1)
	end
end))

Hub.AddConn(player:GetAttributeChangedSignal("Money"):Connect(function()
	local cur = player:GetAttribute("Money") or 0
	local diff = cur - lastKnownMoney
	lastKnownMoney = cur
	if diff > 0 and (Hub.Lobby.AutoDigOn or isRecentlyDigging) then
		recordDigLoot("Money ($)", diff)
	end
end))

local function ensureShovelEquipped()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not (char and hum) then return false end
	if char:FindFirstChild("Shovel") then return true end

	local backpack = player:FindFirstChild("Backpack")
	local bagTool = backpack and backpack:FindFirstChild("Shovel")
	if bagTool then
		hum:EquipTool(bagTool)
		task.wait(0.25)
		return true
	end

	local lobby = Workspace:FindFirstChild("LobbyLayout")
	local borders = lobby and lobby:FindFirstChild("Borders")
	local giver = borders and borders:FindFirstChild("ShovelGiver")
	local prompt = giver and giver:FindFirstChildOfClass("ProximityPrompt")
	if giver and prompt then
		Hub.Log("DETAILED", "AutoDig", "Grabbing Shovel from ShovelGiver...")
		local oldCF = char:GetPivot()
		local oldCamCF = camera.CFrame
		camera.CameraType = Enum.CameraType.Scriptable

		local standPos = giver.Position + Vector3.new(0, 3, 4.5)
		Hub.SafeTeleport(char, CFrame.new(standPos, giver.Position))
		camera.CFrame = CFrame.lookAt(standPos + Vector3.new(0, 2, 0), giver.Position)
		task.wait(0.2)

		Hub.TriggerPrompt(prompt)
		task.wait(0.35)

		Hub.SafeTeleport(char, oldCF)
		Hub.RestoreCamera(oldCamCF)

		local updatedPack = player:FindFirstChild("Backpack")
		local newTool = (updatedPack and updatedPack:FindFirstChild("Shovel")) or char:FindFirstChild("Shovel")
		if newTool then
			hum:EquipTool(newTool)
			task.wait(0.25)
			return true
		end
	end
	return false
end

local function isDigRunActive()
	return Hub.Alive and Hub.Lobby.AutoDigOn
end

local function probeDigCellWithEarlyDrop(digRemote, x, y, z)
	local before = player:GetAttribute("Digs") or 0
	if before <= 0 then return false, 0 end
	local fired = pcall(function()
		digRemote:FireServer({X = x, Y = y, Z = z})
	end)
	if not fired then return false, before end

	local elapsed = 0
	while elapsed < 0.3 do
		task.wait(0.04)
		elapsed += 0.04
		local cur = player:GetAttribute("Digs") or 0
		if cur < before then
			return true, cur
		end
	end
	return false, player:GetAttribute("Digs") or before
end

local function getNeighborSeedY(x, z, fallback)
	local neighbors = {
		{x + 1, z}, {x - 1, z}, {x, z + 1}, {x, z - 1},
	}
	local best = nil
	for _, n in ipairs(neighbors) do
		local h = columnHeights[n[1] .. "," .. n[2]]
		if type(h) == "number" and (best == nil or h > best) then
			best = h
		end
	end
	if best ~= nil then
		return best
	end
	return math.max(0, tonumber(fallback) or 0)
end

local function resetDigCalibration()
	table.clear(columnHeights)
	table.clear(prunedCeiling)
	detectedCeiling = nil
	calibrationDone = false
end

-- Warm-started monotonic boundary solver for one column.
-- Column layers are filled from 1..top and empty above top.
-- It uses the neighbor/warm seed to avoid re-scanning empty air above the pit:
--   1) probe seed+1 upward until an empty layer is found (proves top <= seed),
--   2) otherwise walk down from seed to the first filled layer (which digs it).
-- Optional minDigY keeps sweep-time resolution from digging below the layer
-- currently being swept; columns with top < minDigY return status "below" and
-- are resolved again on a lower sweep layer.
local function resolveColumnBoundary(digRemote, x, z, seed, maxLayers, minDigY)
	local key = x .. "," .. z
	minDigY = math.max(1, math.floor(tonumber(minDigY) or 1))
	local cap = math.min(maxLayers or SAND_MAX_LAYERS, prunedCeiling[key] or SAND_MAX_LAYERS)
	if cap < minDigY then
		if minDigY <= 1 then
			columnHeights[key] = 0
			prunedCeiling[key] = 0
			return 0, player:GetAttribute("Digs") or 0, false, "resolved"
		end
		return nil, player:GetAttribute("Digs") or 0, false, "below"
	end
	seed = math.floor(tonumber(seed) or cap)
	seed = math.clamp(seed, 0, cap)
	if seed < minDigY then seed = minDigY end
	local digsLeft = player:GetAttribute("Digs") or 0
	local hadUpperFill = false

	if seed < cap then
		local y = seed + 1
		while y <= cap do
			if not isDigRunActive() or digsLeft <= 0 then
				return nil, digsLeft, false, "abort"
			end
			local dug, after = probeDigCellWithEarlyDrop(digRemote, x, y, z)
			digsLeft = after
			if not dug then
				prunedCeiling[key] = math.min(prunedCeiling[key] or cap, y - 1)
				break
			end
			hadUpperFill = true
			detectedCeiling = math.max(detectedCeiling or 0, y)
			Hub.Log("DETAILED", "AutoDig", string.format("Upper probe dug (%d,%d,%d) | Digs left: %d", x, y, z, after))
			task.wait(Hub.Config.DigDelay)
			y += 1
		end
		if hadUpperFill then
			columnHeights[key] = seed
			prunedCeiling[key] = math.min(prunedCeiling[key] or seed, seed)
			return seed, digsLeft, true, "resolved"
		end
	end

	local y = seed
	while y >= minDigY do
		if not isDigRunActive() or digsLeft <= 0 then
			prunedCeiling[key] = math.min(prunedCeiling[key] or cap, seed)
			return nil, digsLeft, false, "abort"
		end
		local dug, after = probeDigCellWithEarlyDrop(digRemote, x, y, z)
		digsLeft = after
		if dug then
			local remain = y - 1
			columnHeights[key] = remain
			prunedCeiling[key] = math.min(prunedCeiling[key] or y, remain)
			detectedCeiling = math.max(detectedCeiling or 0, y)
			Hub.Log("DETAILED", "AutoDig", string.format("Boundary resolved (%d,%d,%d) -> top Y=%d | Digs left: %d", x, y, z, remain, after))
			task.wait(Hub.Config.DigDelay)
			return remain, digsLeft, true, "resolved"
		end
		prunedCeiling[key] = math.min(prunedCeiling[key] or cap, y - 1)
		y -= 1
	end

	if minDigY <= 1 then
		columnHeights[key] = 0
		prunedCeiling[key] = 0
		return 0, digsLeft, false, "resolved"
	end
	prunedCeiling[key] = math.min(prunedCeiling[key] or (minDigY - 1), minDigY - 1)
	return nil, digsLeft, false, "below"
end

local function calibratePitSamples(digRemote)
	-- Calibration only needs ONE real dig to discover the surface height. Further
	-- columns are resolved lazily by the layer sweep using neighbor/warm seeds, so
	-- we no longer burn all available digs on three sample probes.
	local resolvedAny = false
	for _, coord in ipairs(SAND_SAMPLE_COORDS) do
		if not isDigRunActive() or (player:GetAttribute("Digs") or 0) <= 0 then break end
		local sx, sz = coord[1], coord[2]
		local key = sx .. "," .. sz
		if columnHeights[key] == nil then
			local seed = detectedCeiling or SAND_MAX_LAYERS
			local remain, digsLeft, dug, status = resolveColumnBoundary(digRemote, sx, sz, seed, SAND_MAX_LAYERS)
			if status == "abort" then break end
			if remain ~= nil then
				resolvedAny = true
				Hub.Log("DETAILED", "AutoDig", string.format("Sample (%d,%d) resolved -> remaining top %d | Digs: %d", sx, sz, remain, digsLeft or 0))
				if dug then break end
			end
		else
			resolvedAny = true
			-- A previous step already cut the top off this sample; if we know the
			-- ceiling we can stop calibrating and let the sweep take over.
			if detectedCeiling then break end
		end
	end
	if resolvedAny or detectedCeiling then calibrationDone = true end
	return calibrationDone
end

local function inspectDigGrid()
	local maxH = 0
	local unknown = 0
	for x = -4, 5 do
		for z = -4, 4 do
			local h = columnHeights[x .. "," .. z]
			if h == nil then
				unknown += 1
			elseif h > maxH then
				maxH = h
			end
		end
	end
	return maxH, unknown
end

local function runDigSweep(digRemote)
	local maxExact, unknown = inspectDigGrid()
	local maxStartY = math.max(maxExact, detectedCeiling or 0)
	if maxStartY <= 0 then
		if unknown > 0 then
			maxStartY = SAND_MAX_LAYERS
		else
			return false, true
		end
	end

	local dugAny = false
	local aborted = false

	for y = maxStartY, 1, -1 do
		if aborted or not isDigRunActive() or (player:GetAttribute("Digs") or 0) <= 0 then
			aborted = true
			break
		end
		local layerDug = false
		for x = -4, 5 do
			if aborted or not isDigRunActive() or (player:GetAttribute("Digs") or 0) <= 0 then
				aborted = true
				break
			end
			for z = -4, 4 do
				if aborted or not isDigRunActive() or (player:GetAttribute("Digs") or 0) <= 0 then
					aborted = true
					break
				end
				local key = x .. "," .. z
				local top = columnHeights[key]
				if top == nil then
					local cap = prunedCeiling[key]
					if cap and cap < y then
						-- Already proven empty at this layer; wait for a lower layer.
					else
						local fallbackSeed = math.max(detectedCeiling or 0, maxStartY, y)
						local seed = math.max(getNeighborSeedY(x, z, fallbackSeed), fallbackSeed)
						local _, _, dug, status = resolveColumnBoundary(digRemote, x, z, seed, SAND_MAX_LAYERS, y)
						if status == "abort" then
							aborted = true
							break
						end
						if dug then
							dugAny = true
							layerDug = true
						end
						top = columnHeights[key]
					end
				end

				-- If the resolved top is still exactly this layer, dig it now.
				-- (When resolveColumnBoundary already dug this layer, top is y-1.)
				if top and top > 0 and y == top then
					local dug, after = probeDigCellWithEarlyDrop(digRemote, x, y, z)
					if dug then
						dugAny = true
						layerDug = true
						columnHeights[key] = y - 1
						prunedCeiling[key] = math.min(prunedCeiling[key] or y, y - 1)
						Hub.Log("DETAILED", "AutoDig", string.format("Layer Y=%d | Dug (%d,%d,%d) | Digs left: %d", y, x, y, z, after))
						task.wait(Hub.Config.DigDelay)
					else
						-- Exact height was stale (e.g. pit reset); lower it safely instead of spamming.
						columnHeights[key] = y - 1
						prunedCeiling[key] = math.min(prunedCeiling[key] or y, y - 1)
					end
				end
			end
		end
		if layerDug then
			Hub.Log("DEBUG", "AutoDig", string.format("Finished sweep pass on layer Y=%d", y))
		end
	end

	local cleared = false
	if not aborted then
		local maxAfter, unknownAfter = inspectDigGrid()
		if maxAfter <= 0 and unknownAfter == 0 then
			cleared = true
		end
	end
	return dugAny, cleared
end

local function runAutoDigLoop()
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local digRemote = remotes and remotes:FindFirstChild("DigSand")
	if not digRemote then
		Hub.Log("ERROR", "AutoDig", "ReplicatedStorage.Remotes.DigSand not found!")
		return
	end

	local waitedForRecharge = false

	while Hub.Alive and Hub.Lobby.AutoDigOn do
		local digs = player:GetAttribute("Digs") or 0
		refreshLobbyStatusLabel()

		if digs <= 0 then
			waitedForRecharge = true
			task.wait(2)
			continue
		end

		if waitedForRecharge then
			waitedForRecharge = false
			-- Keep the cached pit map across recharge waits. Wiping it here forced a
			-- fresh calibration dig on every single recharge and could stall forever.
			Hub.Log("DETAILED", "AutoDig", "Digs recharged - resuming sweep with cached pit map.")
		end

		if Hub.LobbyLock ~= nil and Hub.LobbyLock ~= "DIG" then
			Hub.Log("DEBUG", "AutoDig", "Waiting for Cat Quest cycle to finish before digging...")
			task.wait(1)
			continue
		end

		Hub.LobbyLock = "DIG"
		refreshLobbyStatusLabel()
		isRecentlyDigging = true

		if ensureShovelEquipped() then
			if not calibrationDone then
				Hub.Log("DETAILED", "AutoDig", "Calibrating pit surface with one probe dig, then lazy layer sweep...")
				calibratePitSamples(digRemote)
			end

			if (player:GetAttribute("Digs") or 0) <= 0 then
				if Hub.Alive and Hub.Lobby.AutoDigOn then
					task.wait(1.2)
					printDigSummary()
					Hub.Log("BASIC", "AutoDig", "All digs spent! Waiting for 3m recharge...")
				end
			elseif calibrationDone then
				local dugAny, cleared = runDigSweep(digRemote)
				local remaining = player:GetAttribute("Digs") or 0
				if remaining <= 0 then
					task.wait(1.2)
					printDigSummary()
					Hub.Log("BASIC", "AutoDig", "All digs spent! Waiting for 3m recharge...")
				elseif cleared then
					resetDigCalibration()
					Hub.Log("BASIC", "AutoDig", "Pit fully cleared! Waiting for reset...")
					task.wait(2)
				elseif not dugAny then
					resetDigCalibration()
					Hub.Log("DEBUG", "AutoDig", "No blocks dug in pass; resetting calibration and rescanning...")
					task.wait(1.5)
				else
					Hub.Log("DEBUG", "AutoDig", string.format("Sweep pass complete. Digs left: %d", remaining))
					task.wait(0.35)
				end
			end
		else
			Hub.Log("DEBUG", "AutoDig", "Shovel not equipped; will retry...")
			task.wait(1)
		end

		isRecentlyDigging = false
		if Hub.LobbyLock == "DIG" then Hub.LobbyLock = nil end
		refreshLobbyStatusLabel()
		task.wait(0.5)
	end

	isRecentlyDigging = false
	if Hub.LobbyLock == "DIG" then Hub.LobbyLock = nil end
	refreshLobbyStatusLabel()
end

function Hub.Lobby.ToggleAutoDig()
	Hub.Lobby.AutoDigOn = not Hub.Lobby.AutoDigOn
	syncLobbyAutomationButtons()
	Hub.Log("BASIC", "LOBBY", "Memory Auto-Dig: " .. (Hub.Lobby.AutoDigOn and "ON" or "OFF"))
	if Hub.Lobby.AutoDigOn then
		resetDigCalibration()
		lastKnownMoney = player:GetAttribute("Money") or 0
		table.clear(sessionLoot)
		Hub.SafeSpawn("AutoDig", runAutoDigLoop)
	else
		printDigSummary()
	end
end
btnAutoDig.MouseButton1Click:Connect(Hub.Lobby.ToggleAutoDig)

-- CAT QUEST CYCLE
local COUNTER_STAND_POS = Vector3.new(98.7, 35.5, 62.5)
local CAT_COOLDOWN_SEC = 605
local nextCatReadyTime = 0

local function clickGuiBtn(btn, forceVirtual)
	if not (btn and btn.Parent and btn.Visible) then return false end
	local clicked = false
	if not forceVirtual and type(firesignal) == "function" then
		local okClick = pcall(function()
			firesignal(btn.MouseButton1Click)
		end)
		pcall(function()
			firesignal(btn.Activated)
		end)
		clicked = okClick
	end
	if not clicked then
		clicked = pcall(function()
			local pos = btn.AbsolutePosition + (btn.AbsoluteSize / 2)
			VirtualInputManager:SendMouseButtonEvent(pos.X, pos.Y, 0, true, game, 1)
			task.wait(0.06)
			VirtualInputManager:SendMouseButtonEvent(pos.X, pos.Y, 0, false, game, 1)
		end)
	end
	return clicked
end

local function isGuiTreeVisible(obj)
	if not (obj and obj.Parent) then return false end
	local cur = obj
	while cur do
		if cur:IsA("GuiObject") and cur.Visible == false then return false end
		if cur:IsA("LayerCollector") and cur.Enabled == false then return false end
		cur = cur.Parent
	end
	return true
end

local function isUnderMasterHubGui(obj)
	local cur = obj
	while cur and cur ~= playerGui do
		if tostring(cur.Name) == "MasterDevHubV2" then return true end
		cur = cur.Parent
	end
	return false
end

local function restorePlayerUIState()
	-- Re-enable the default backpack support only. Never force NewGuiV2.InventoryFrame
	-- visible here: that panel is the Q-key unlocked-items window and must only open
	-- from the player's Q key or backpack icon, never from Cat Quest cleanup.
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, true)
	end)
end

local function isDialogNamedGui(obj)
	if not (obj and obj:IsA("GuiObject")) then return false end
	return string.find(string.lower(tostring(obj.Name or "")), "dialog", 1, true) ~= nil
end

local function hideCatDialogs()
	local newGui = playerGui:FindFirstChild("NewGuiV2")
	if not newGui then return end
	-- Match baseline v10: only hide direct dialog containers (NewGuiV2.DialogFrame).
	-- Never walk into descendants here: the previous version hid every nested
	-- control whose name contained "dialog", leaving buttons invisible even after
	-- the game reopened DialogFrame, so the prompt looked accepted but no options
	-- were ever visible/clickable.
	for _, child in safeIpairs(newGui:GetChildren()) do
		if isDialogNamedGui(child) and child.Visible then
			pcall(function() child.Visible = false end)
		end
	end
end

local function closeCatDialog()
	hideCatDialogs()
	restorePlayerUIState()
	pcall(function() Hub.UnfreezeCharacter(player.Character) end)
end

local function collectDialogButtons(root)
	local out = {}
	if not root then return out end
	for _, desc in safeIpairs(root:GetDescendants()) do
		if desc:IsA("GuiButton") and isGuiTreeVisible(desc) then
			local label = ""
			local okText, rawText = pcall(function() return desc.Text end)
			if okText and type(rawText) == "string" then
				label = stripRichText(rawText)
			end
			if label == "" then
				for _, sub in safeIpairs(desc:GetDescendants()) do
					if sub:IsA("TextLabel") then
						local subText = stripRichText(sub.Text or "")
						if subText ~= "" then
							label = subText
							break
						end
					end
				end
			end
			if label == "" then
				label = tostring(desc.Name or "")
			end
			table.insert(out, { button = desc, label = label })
		end
	end
	return out
end

local function findActiveCatDialog()
	local roots = {}
	local foundRoots = {}
	local function scanForDialogs(container)
		if not container then return end
		local ok, descs = pcall(function() return container:GetDescendants() end)
		if not ok or type(descs) ~= "table" then return end
		for _, desc in safeIpairs(descs) do
			if desc:IsA("GuiObject") and not isUnderMasterHubGui(desc)
				and string.find(string.lower(tostring(desc.Name or "")), "dialog", 1, true)
				and isGuiTreeVisible(desc) and not foundRoots[desc] then
				foundRoots[desc] = true
				table.insert(roots, desc)
			end
		end
	end
	scanForDialogs(playerGui)
	if CoreGui then pcall(function() scanForDialogs(CoreGui) end) end
	local npcs = Workspace:FindFirstChild("NPCs")
	if npcs then pcall(function() scanForDialogs(npcs) end) end
	table.sort(roots, function(a, b)
		local an = string.lower(tostring(a.Name or ""))
		local bn = string.lower(tostring(b.Name or ""))
		local aExact = (an == "dialogframe") and 1 or 0
		local bExact = (bn == "dialogframe") and 1 or 0
		if aExact ~= bExact then return aExact > bExact end
		return #(a:GetDescendants()) > #(b:GetDescendants())
	end)
	for _, root in ipairs(roots) do
		local buttons = collectDialogButtons(root)
		if #buttons > 0 then
			return root, buttons
		end
	end
	return nil, {}
end

local function findCatDummy()
	local npcs = Workspace:FindFirstChild("NPCs")
	local candidates = {}
	if npcs then
		local direct = npcs:FindFirstChild("Cat Dummy")
		if direct and direct:IsA("Model") then
			table.insert(candidates, direct)
		end
		for _, desc in safeIpairs(npcs:GetDescendants()) do
			if desc:IsA("Model") then
				local n = string.lower(tostring(desc.Name or ""))
				if n == "cat dummy" or (string.find(n, "cat", 1, true) and string.find(n, "dummy", 1, true)) then
					table.insert(candidates, desc)
				end
			end
		end
	end
	if #candidates == 0 then
		for _, desc in safeIpairs(Workspace:GetDescendants()) do
			if desc:IsA("Model") then
				local n = string.lower(tostring(desc.Name or ""))
				if n == "cat dummy" or (string.find(n, "cat", 1, true) and string.find(n, "dummy", 1, true)) then
					table.insert(candidates, desc)
				end
			end
		end
	end
	local best, bestScore = nil, -1
	for _, model in ipairs(candidates) do
		if model.Parent then
			local score = 0
			if string.lower(tostring(model.Name or "")) == "cat dummy" then score += 4 end
			for _, desc in safeIpairs(model:GetDescendants()) do
				if desc:IsA("ProximityPrompt") then
					score += 3
					if string.find(string.lower(tostring(desc.Name or "")), "dialog", 1, true) then
						score += 2
					end
					if desc.Enabled then score += 1 end
				elseif desc:IsA("BasePart") then
					score += 0.1
				end
			end
			if score > bestScore then
				best = model
				bestScore = score
			end
		end
	end
	return best
end

local function findCatPrompt(catDummy, head)
	local prompts = {}
	local roots = {}
	if catDummy then table.insert(roots, catDummy) end
	if head and head.Parent ~= catDummy then table.insert(roots, head) end
	if catDummy then
		for _, desc in safeIpairs(catDummy:GetDescendants()) do
			if desc:IsA("ProximityPrompt") then
				table.insert(prompts, desc)
			end
		end
	end
	if #prompts == 0 and head then
		local prompt = head:FindFirstChildWhichIsA("ProximityPrompt", true)
		if prompt then table.insert(prompts, prompt) end
	end
	local best, bestScore = nil, -1
	for _, p in ipairs(prompts) do
		if p.Parent then
			local score = 0
			if p.Enabled then score += 4 end
			local pn = string.lower(tostring(p.Name or ""))
			if string.find(pn, "dialog", 1, true) then score += 3 end
			local act = string.lower(tostring(p.ActionText or ""))
			if act == "talk" or act == "speak" or act == "interact" or act == "dialog" then score += 2 end
			if score > bestScore then
				best = p
				bestScore = score
			end
		end
	end
	return best
end

local function triggerCatPrompt(prompt, abortCheckFn, preferFirePrompt)
	if not (prompt and prompt.Parent) then return false end
	pcall(function()
		if not prompt.Enabled then prompt.Enabled = true end
		if prompt.RequiresLineOfSight then prompt.RequiresLineOfSight = false end
	end)
	if not prompt.Enabled then return false end

	-- Drive the prompt's own hold input first. fireproximityprompt only invokes
	-- the server remote; if the game listens to the client-side
	-- ProximityPrompt.Triggered event to open DialogFrame, firing the remote can
	-- leave the dialog closed. Native hold fires the same client path as a real
	-- key press/E hold.
	local function nativeHold()
		local hold = math.max(0.05, tonumber(prompt.HoldDuration) or 0)
		local aborted = false
		local good = pcall(function()
			prompt:InputHoldBegin()
			local deadline = os.clock() + hold + 0.08
			while os.clock() < deadline do
				if abortCheckFn and abortCheckFn() then
					aborted = true
					break
				end
				task.wait(0.03)
			end
			pcall(function() prompt:InputHoldEnd() end)
		end)
		return good and not aborted, aborted
	end

	local function firePrompt()
		if type(fireproximityprompt) ~= "function" then return false end
		return pcall(fireproximityprompt, prompt)
	end

	if preferFirePrompt then
		if firePrompt() then return true end
		local nativeOk, aborted = nativeHold()
		if nativeOk or aborted then return nativeOk end
		return false
	end

	local nativeOk, aborted = nativeHold()
	if nativeOk then return true end
	if aborted then return false end
	return firePrompt()
end

local function getPromptWorldPosition(prompt, fallbackPart)
	local parent = prompt and prompt.Parent
	if parent and parent:IsA("BasePart") then return parent.Position end
	if parent and parent:IsA("Attachment") then return parent.WorldPosition end
	if fallbackPart and fallbackPart:IsA("BasePart") then return fallbackPart.Position end
	return COUNTER_STAND_POS
end

local function buildCatCounterCFrame(head, prompt)
	local standPos = COUNTER_STAND_POS
	local anchorPos = getPromptWorldPosition(prompt, head)
	local rawDist = (anchorPos - standPos).Magnitude
	local maxDist = tonumber(prompt and prompt.MaxActivationDistance) or 8
	maxDist = math.clamp(maxDist, 3, 20)
	local nudged = false
	-- Use the known-good baseline counter spot whenever the prompt is already in
	-- range. Only nudge closer if the prompt truly sits out of activation range,
	-- otherwise we risk teleporting onto/behind the counter where the server can
	-- reject the prompt interaction.
	if rawDist > maxDist * 0.98 then
		local flat = Vector3.new(head.Position.X - standPos.X, 0, head.Position.Z - standPos.Z)
		if flat.Magnitude > 0.1 then
			local targetDist = math.max(1.5, maxDist * 0.8)
			standPos = Vector3.new(
				head.Position.X - flat.Unit.X * targetDist,
				standPos.Y,
				head.Position.Z - flat.Unit.Z * targetDist
			)
			nudged = true
		end
	end
	return CFrame.new(standPos, head.Position), standPos, nudged, rawDist
end

local function dialogHasCooldownHint(root)
	if not root then return false end
	local hints = {"cooldown", "cool down", "come back", "not ready", "already", "minute", "time remaining", "try again"}
	local found = false
	for _, desc in safeIpairs(root:GetDescendants()) do
		if desc:IsA("TextLabel") and isGuiTreeVisible(desc) then
			local text = string.lower(stripRichText(desc.Text or ""))
			if text ~= "" then
				for _, hint in ipairs(hints) do
					if string.find(text, hint, 1, true) then
						found = true
						break
					end
				end
			end
		end
		if found then break end
	end
	return found
end

local function labelMatchesWord(text, word)
	if #word <= 3 then
		return text == word or string.find(text, "%f[%a]" .. word .. "%f[%A]") ~= nil
	end
	return string.find(text, word, 1, true) ~= nil
end

local CAT_DIALOG_NEGATIVES = {
	"leave", "cancel", "decline", "exit", "close", "back", "never",
	"later", "bye", "goodbye", "refuse", "reject", "not now", "dont", "don't",
	"no", "nope", "stop", "wait",
}
local CAT_ACCEPT_POSITIVES = {
	{"drink", 12}, {"accept", 10}, {"do it", 7}, {"i will", 6}, {"start", 6},
	{"take", 5}, {"quest", 5}, {"find", 4}, {"help", 4}, {"sure", 4},
	{"yes", 3}, {"ok", 2}, {"okay", 2}, {"please", 3}, {"continue", 4},
	{"cat", 2}, {"adventure", 2}, {"begin", 4},
}
local CAT_TURNIN_POSITIVES = {
	{"turn in", 12}, {"turnin", 12}, {"hand in", 11}, {"complete", 10},
	{"finish", 9}, {"submit", 9}, {"deliver", 8}, {"claim", 7},
	{"reward", 6}, {"return", 4}, {"done", 5}, {"yes", 3}, {"ok", 2},
	{"okay", 2}, {"sure", 3}, {"thank", 3}, {"give", 4}, {"collect", 4},
}

local function scoreDialogLabel(label, mode)
	local text = string.lower(tostring(label or ""))
	if text == "" then return -999, true end
	local negative = false
	for _, word in ipairs(CAT_DIALOG_NEGATIVES) do
		if labelMatchesWord(text, word) then
			negative = true
			break
		end
	end
	local positives = (mode == "TURNIN") and CAT_TURNIN_POSITIVES or CAT_ACCEPT_POSITIVES
	local score = 0
	for _, pair in ipairs(positives) do
		if string.find(text, pair[1], 1, true) then
			score += pair[2]
		end
	end
	if negative then score -= 30 end
	return score, negative
end

local CAT_TURNIN_HARD_EXITS = {
	"leave", "cancel", "decline", "exit", "close", "goodbye", "bye",
	"refuse", "reject", "not now", "never", "dont", "don't", "no", "nope", "stop",
}

local function isTurnInExitLabel(label)
	local text = string.lower(tostring(label or ""))
	for _, word in ipairs(CAT_TURNIN_HARD_EXITS) do
		if #word <= 3 then
			if labelMatchesWord(text, word) then return true end
		elseif string.find(text, word, 1, true) then
			return true
		end
	end
	return false
end

local function chooseDialogButton(buttons, mode, clickCounts)
	local best, bestScore, bestNegative = nil, -999, true
	for _, entry in ipairs(buttons) do
		local score, negative = scoreDialogLabel(entry.label, mode)
		local key = string.lower(entry.label or "")
		score -= ((clickCounts and clickCounts[key]) or 0) * 8
		if score > bestScore then
			best = entry
			bestScore = score
			bestNegative = negative
		end
	end
	if best and #buttons == 1 and not bestNegative and bestScore <= 0 then
		bestScore = 1
	end
	if not best or bestNegative or bestScore <= 0 then
		-- The verified older script simply clicked through the first visible
		-- turn-in option. The strict matcher rejects valid lines like
		-- "I'm back with the cats" (contains "back"). Fall back to the first
		-- non-exit option, or the first option if only exits are listed.
		if mode == "TURNIN" and #buttons > 0 then
			local fallback = nil
			for _, entry in ipairs(buttons) do
				local key = string.lower(entry.label or "")
				if ((clickCounts and clickCounts[key]) or 0) < 2 then
					if not fallback then fallback = entry end
					if not isTurnInExitLabel(entry.label) then
						return entry, 1
					end
				end
			end
			if fallback then
				return fallback, 1
			end
		end
		return nil, bestScore
	end
	return best, bestScore
end

local getActiveCats -- forward declaration used by interact verification

local function interactWithCatDummy(mode)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not (char and root) then
		Hub.Log("ERROR", "CatQuest", "No character for Cat Dummy interaction (" .. tostring(mode) .. ").")
		return "ERROR"
	end

	local catDummy = findCatDummy()
	local head = catDummy and (catDummy:FindFirstChild("Head") or catDummy:FindFirstChild("HumanoidRootPart") or catDummy.PrimaryPart or catDummy:FindFirstChildWhichIsA("BasePart", true))
	local prompt = catDummy and findCatPrompt(catDummy, head)
	if not (catDummy and head and head:IsA("BasePart")) then
		Hub.Log("ERROR", "CatQuest", "Cat Dummy/Head not found (" .. tostring(mode) .. ").")
		return "ERROR"
	end
	if not prompt then
		Hub.Log("ERROR", "CatQuest", "Cat Dummy ProximityPrompt not found (" .. tostring(mode) .. ").")
		return "ERROR"
	end

	Hub.Log("DETAILED", "CatQuest", "Interacting with Cat Dummy [" .. tostring(mode) .. "] prompt=" .. tostring(prompt:GetFullName()))
	closeCatDialog()
	task.wait(0.2)

	char = player.Character
	root = char and char:FindFirstChild("HumanoidRootPart")
	if not (char and root) then return "ERROR" end

	-- Baseline v10 forced these on every interaction; keep that behavior rather
	-- than relying on whatever state the previous dialog left behind.
	pcall(function()
		prompt.Enabled = true
		prompt.RequiresLineOfSight = false
	end)

	camera.CameraType = Enum.CameraType.Scriptable
	local destCF, standPos = buildCatCounterCFrame(head, prompt)
	local moved = Hub.SafeTeleport(char, destCF)
	if not moved then
		Hub.Log("ERROR", "CatQuest", "Could not teleport to Cat Dummy counter.")
		closeCatDialog()
		return "ERROR"
	end
	camera.CFrame = CFrame.lookAt(standPos + Vector3.new(0, 1.8, 0), head.Position)
	task.wait(0.45)

	-- Resolve the live prompt again after teleport; the server can stream/replace it.
	catDummy = findCatDummy() or catDummy
	head = (catDummy and (catDummy:FindFirstChild("Head") or catDummy:FindFirstChild("HumanoidRootPart") or catDummy.PrimaryPart)) or head
	if not (prompt and prompt.Parent) then
		prompt = catDummy and findCatPrompt(catDummy, head)
	end
	if prompt and prompt.Parent then
		pcall(function()
			prompt.Enabled = true
			prompt.RequiresLineOfSight = false
		end)
	end
	if not (prompt and prompt.Parent and prompt.Enabled) then
		Hub.Log("BASIC", "CatQuest", "Cat Dummy prompt unavailable (" .. tostring(mode) .. ").")
		closeCatDialog()
		return "ERROR"
	end

	local liveChar = player.Character
	local liveRoot = liveChar and liveChar:FindFirstChild("HumanoidRootPart")
	local promptPos = getPromptWorldPosition(prompt, head)
	local liveDist = liveRoot and (liveRoot.Position - promptPos).Magnitude or -1
	Hub.Log("DETAILED", "CatQuest", string.format(
		"Cat Dummy prompt ready: dist=%.1f max=%s hold=%.2f action=%s",
		liveDist,
		tostring(prompt.MaxActivationDistance),
		tonumber(prompt.HoldDuration) or 0,
		tostring(prompt.ActionText)
	))

	local abortFn = function()
		return not (Hub.Alive and Hub.Lobby.AutoCatOn and Hub.IsCharacterAlive(player.Character))
	end
	local rewardState = Hub.CatRewardState
	if mode == "TURNIN" then
		rewardState.awaiting = true
		rewardState.confirmedAt = 0
		rewardState.deadline = os.clock() + 12
	else
		rewardState.awaiting = false
	end
	local triggered = triggerCatPrompt(prompt, abortFn)
	if not triggered then
		if mode == "TURNIN" then rewardState.awaiting = false end
		Hub.Log("BASIC", "CatQuest", "Cat Dummy prompt trigger failed (" .. tostring(mode) .. ").")
		closeCatDialog()
		return "ERROR"
	end

	local deadline = os.clock() + 9.0
	local sawDialog = false
	local clickedCount = 0
	local positiveClicks = 0
	local clickCounts = {}
	local lastTriggerRetry = os.clock()
	local retryTriggers = 0
	local cooldownHint = false

	while Hub.Alive and Hub.Lobby.AutoCatOn and os.clock() < deadline do
		local charNow = player.Character
		if not Hub.IsCharacterAlive(charNow) then break end
		local dialog, buttons = findActiveCatDialog()
		if dialog and #buttons > 0 then
			sawDialog = true
			if not cooldownHint then cooldownHint = dialogHasCooldownHint(dialog) end
			local choice, score = chooseDialogButton(buttons, mode, clickCounts)
			if not choice then
				local labels = {}
				for i, entry in ipairs(buttons) do
					labels[i] = tostring(entry.label or "")
				end
				Hub.Log("DETAILED", "CatQuest", "Dialog visible but no safe option for " .. tostring(mode) .. " (" .. tostring(#buttons) .. " buttons: " .. table.concat(labels, " | ") .. ").")
				task.wait(0.25)
			else
				local label = choice.label or ""
				local key = string.lower(label)
				local prevCount = clickCounts[key] or 0
				Hub.Log("DETAILED", "CatQuest", string.format("Clicking dialog option for %s (score=%s, label=%s, attempt=%d)", tostring(mode), tostring(score), label, prevCount + 1))
				local useVirtual = prevCount >= 1
				local clicked = clickGuiBtn(choice.button, useVirtual)
				if not clicked then
					Hub.Log("BASIC", "CatQuest", "Dialog click failed for option: " .. label)
					task.wait(0.25)
				else
					clickCounts[key] = prevCount + 1
					clickedCount += 1
					if score > 0 then positiveClicks += 1 end
					task.wait(0.55)
					local stillDialog, stillButtons = findActiveCatDialog()
					if positiveClicks > 0 and not stillDialog then
						break
					end
					if stillDialog and #stillButtons > 0 and prevCount >= 2 then
						Hub.Log("BASIC", "CatQuest", "Dialog option did not advance after repeated clicks: " .. label)
						break
					end
				end
			end
		else
			if sawDialog and clickedCount > 0 then
				break
			end
			if not sawDialog and (os.clock() - lastTriggerRetry) > 1.15 and not abortFn() then
				lastTriggerRetry = os.clock()
				retryTriggers += 1
				if prompt and prompt.Parent then
					pcall(function()
						if not prompt.Enabled then prompt.Enabled = true end
						prompt.RequiresLineOfSight = false
					end)
					local preferFire = (retryTriggers % 2) == 1
					Hub.Log("DEBUG", "CatQuest", string.format("Retrying Cat Dummy prompt trigger [%s] (%s method).", tostring(mode), preferFire and "fire" or "hold"))
					triggerCatPrompt(prompt, abortFn, preferFire)
				end
			end
			task.wait(0.1)
		end
	end

	-- Record live UI state before our own cleanup hides dialog frames.
	local dialogStillOpen = findActiveCatDialog() ~= nil
	closeCatDialog()

	local checkChar = player.Character
	local checkRoot = checkChar and checkChar:FindFirstChild("HumanoidRootPart")
	local pos = checkRoot and checkRoot.Position or COUNTER_STAND_POS

	if mode == "ACCEPT" then
		if positiveClicks > 0 and clickedCount > 0 then
			local cats = {}
			local waitDeadline = os.clock() + 4.0
			repeat
				task.wait(0.2)
				cats = getActiveCats(pos, {}, {})
			until #cats > 0 or os.clock() >= waitDeadline or not (Hub.Alive and Hub.Lobby.AutoCatOn)
			if #cats > 0 then
				Hub.Log("DETAILED", "CatQuest", "Accept interaction confirmed (" .. tostring(#cats) .. " active cats).")
				return "ACCEPTED"
			end
			Hub.Log("BASIC", "CatQuest", "Accept clicked but no active cats confirmed (dialogStillOpen=" .. tostring(dialogStillOpen) .. ", cooldownHint=" .. tostring(cooldownHint) .. ").")
			if cooldownHint then return "ACCEPT_COOLDOWN" end
			return "ACCEPT_RETRY"
		end
		Hub.Log("BASIC", "CatQuest", "Accept interaction not confirmed (sawDialog=" .. tostring(sawDialog) .. ", clicks=" .. tostring(clickedCount) .. ", positive=" .. tostring(positiveClicks) .. ", cooldownHint=" .. tostring(cooldownHint) .. ").")
		if sawDialog and cooldownHint then return "ACCEPT_COOLDOWN" end
		return sawDialog and "ACCEPT_RETRY" or "NO_DIALOG"
	else
		if positiveClicks > 0 and clickedCount > 0 then
			-- Success is confirmed by the KittieSpawns leaving active state.
			-- A follow-up reward dialog may remain open, so dialog closure alone
			-- is neither required nor sufficient.
			local cats = getActiveCats(pos, {}, {})
			local waitDeadline = os.clock() + 5.0
			while #cats > 0 and rewardState.confirmedAt <= 0 and os.clock() < waitDeadline and Hub.Alive and Hub.Lobby.AutoCatOn do
				task.wait(0.2)
				cats = getActiveCats(pos, {}, {})
			end
			local rewardConfirmed = rewardState.confirmedAt > 0
			rewardState.awaiting = false
			if rewardConfirmed then
				Hub.Log("DETAILED", "CatQuest", "Turn-in interaction confirmed via reward chat (" .. tostring(#cats) .. " active cats remain; dialogStillOpen=" .. tostring(dialogStillOpen) .. ").")
				return "TURNED_IN"
			end
			if #cats == 0 then
				Hub.Log("DETAILED", "CatQuest", "Turn-in interaction confirmed (0 active cats remain; dialogStillOpen=" .. tostring(dialogStillOpen) .. ").")
				return "TURNED_IN"
			end
			Hub.Log("BASIC", "CatQuest", "Turn-in not confirmed; " .. tostring(#cats) .. " active cats still remain (dialogStillOpen=" .. tostring(dialogStillOpen) .. ").")
			return "TIMEOUT"
		end
		rewardState.awaiting = false
		Hub.Log("BASIC", "CatQuest", "Turn-in interaction not confirmed (sawDialog=" .. tostring(sawDialog) .. ", clicks=" .. tostring(clickedCount) .. ", positive=" .. tostring(positiveClicks) .. ", dialogStillOpen=" .. tostring(dialogStillOpen) .. ").")
		return "TIMEOUT"
	end
end

function getActiveCats(originPos, excludedA, excludedB)
	local folder = Workspace:FindFirstChild("KittieSpawns")
	if not folder then return {} end
	local cats = {}
	local seenSpots = {}
	for _, prompt in safeIpairs(folder:GetDescendants()) do
		if prompt:IsA("ProximityPrompt") and prompt.Parent then
			local action = string.lower(tostring(prompt.ActionText or ""))
			if prompt.Enabled and (action == "retrieve" or string.find(action, "retriev", 1, true)) then
				local spot = prompt
				while spot and spot.Parent and spot.Parent ~= folder do
					spot = spot.Parent
				end
				if spot and spot.Parent == folder and not seenSpots[spot]
					and not (excludedA and excludedA[spot]) and not (excludedB and excludedB[spot]) then
					local part = nil
					if prompt.Parent and prompt.Parent:IsA("BasePart") then
						part = prompt.Parent
					else
						part = spot:IsA("BasePart") and spot or spot:FindFirstChildWhichIsA("BasePart", true)
					end
					if part and part:IsA("BasePart") then
						seenSpots[spot] = true
						table.insert(cats, {
							spot = spot,
							part = part,
							prompt = prompt,
							dist = (part.Position - originPos).Magnitude,
						})
					end
				end
			end
		end
	end
	table.sort(cats, function(a, b) return a.dist < b.dist end)
	return cats
end

local pendingCatTurnIn = false

local function runCatCycleLoop()
	Hub.Log("BASIC", "CatQuest", "Cat Quest Cycle loop started.")
	while Hub.Alive and Hub.Lobby.AutoCatOn do
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		if not root then
			task.wait(1)
			continue
		end

		local collectedSpots = {}
		local attemptedSpots = {}
		local activeCats = getActiveCats(root.Position, collectedSpots, attemptedSpots)

		-- If some cats are still out in the map, resume retrieval before retrying turn-in.
		if pendingCatTurnIn and #activeCats > 0 then
			pendingCatTurnIn = false
			Hub.Log("DEBUG", "CatQuest", string.format("%d active cats still remain; resuming retrieval before turn-in.", #activeCats))
		end

		local waitUntil = nextCatReadyTime
		if pendingCatTurnIn then
			waitUntil = math.min(waitUntil, os.clock() + 15)
		end
		if #activeCats == 0 and os.clock() < waitUntil then
			local remaining = math.ceil(waitUntil - os.clock())
			local waitKind = pendingCatTurnIn and "Turn-in retry" or "Next Cat Quest attempt"
			Hub.Log("BASIC", "CatQuest", string.format("%s in %ds...", waitKind, remaining))
			while Hub.Alive and Hub.Lobby.AutoCatOn and os.clock() < waitUntil do
				task.wait(math.min(1, math.max(0.05, waitUntil - os.clock())))
			end
			if not (Hub.Alive and Hub.Lobby.AutoCatOn) then break end
		end

		if Hub.LobbyLock ~= nil and Hub.LobbyLock ~= "CATS" then
			Hub.Log("DEBUG", "CatQuest", "Waiting for " .. tostring(Hub.LobbyLock) .. " lock to release...")
			task.wait(1)
			continue
		end

		Hub.LobbyLock = "CATS"
		refreshLobbyStatusLabel()

		local startCF = root.CFrame
		local startCamCF = camera.CFrame

		activeCats = getActiveCats(root.Position, collectedSpots, attemptedSpots)
		if #activeCats == 0 and not pendingCatTurnIn then
			local acceptResult = interactWithCatDummy("ACCEPT")
			task.wait(0.6)
			activeCats = getActiveCats(root.Position, collectedSpots, attemptedSpots)
			if #activeCats == 0 then
				pendingCatTurnIn = false
				local result = tostring(acceptResult or "")
				if result == "ACCEPT_COOLDOWN" then
					nextCatReadyTime = os.clock() + CAT_COOLDOWN_SEC
					Hub.Log("BASIC", "CatQuest", "Server reported Cat Quest cooldown after ACCEPT; cooldown set to 605s.")
				else
					local retrySec = (result == "NO_DIALOG") and 8 or 15
					nextCatReadyTime = os.clock() + retrySec
					Hub.Log("BASIC", "CatQuest", "No active cats after ACCEPT (" .. result .. "); retrying in " .. tostring(retrySec) .. "s instead of locking out for 605s.")
				end
				closeCatDialog()
				char = player.Character
				root = char and char:FindFirstChild("HumanoidRootPart")
				if Hub.Alive and Hub.Lobby.AutoCatOn and char and root then
					task.wait(0.15)
					Hub.SafeTeleport(char, startCF)
					Hub.RestoreCamera(startCamCF)
				end
				if Hub.LobbyLock == "CATS" then Hub.LobbyLock = nil end
				continue
			end
			Hub.Log("DETAILED", "CatQuest", string.format("ACCEPT confirmed: %d active cats found.", #activeCats))
		end

		camera.CameraType = Enum.CameraType.Scriptable
		local retrieved = 0
		if not pendingCatTurnIn then
			Hub.Log("DETAILED", "CatQuest", string.format("Retrieving cats (%d found)...", #activeCats))
			local attempts = 0
			while Hub.Alive and Hub.Lobby.AutoCatOn and retrieved < 5 and attempts < 12 do
				char = player.Character
				root = char and char:FindFirstChild("HumanoidRootPart")
				if not root then break end

				local cats = getActiveCats(root.Position, collectedSpots, attemptedSpots)
				local target = table.remove(cats, 1)
				if not target then break end
				attempts += 1
				attemptedSpots[target.spot] = true

				local standPos = target.part.Position + Vector3.new(0, 3.5, 0)
				local moved = Hub.SafeTeleport(char, CFrame.new(standPos))
				if not moved then
					Hub.Log("BASIC", "CatQuest", "Teleport to cat failed; skipping this attempt.")
					task.wait(0.2)
					continue
				end
				camera.CFrame = CFrame.lookAt(standPos + Vector3.new(0, 2, 0.05), target.part.Position)
				task.wait(0.15)

				if not Hub.IsCharacterAlive(char) then break end
				local triggered = triggerCatPrompt(target.prompt, function()
					return not (Hub.Alive and Hub.Lobby.AutoCatOn and Hub.IsCharacterAlive(player.Character))
				end)
				if not triggered then
					Hub.Log("BASIC", "CatQuest", "Cat retrieve prompt trigger failed for " .. tostring(target.spot.Name))
					task.wait(0.25)
					continue
				end

				task.wait(0.25)
				if target.prompt.Parent and target.prompt.Enabled then
					local fallbackAbort = function()
						return not (Hub.Alive and Hub.Lobby.AutoCatOn and Hub.IsCharacterAlive(player.Character))
					end
					if triggerCatPrompt(target.prompt, fallbackAbort, true) then
						Hub.Log("DEBUG", "CatQuest", "Retry retrieve prompt via fallback method: " .. tostring(target.spot.Name))
					end
				end

				local verified = false
				local verifyDeadline = os.clock() + 2.5
				while os.clock() < verifyDeadline and Hub.Alive and Hub.Lobby.AutoCatOn do
					if not target.spot.Parent or not target.prompt.Parent or not target.prompt.Enabled then
						verified = true
						break
					end
					task.wait(0.1)
				end

				if verified then
					collectedSpots[target.spot] = true
					attemptedSpots[target.spot] = nil
					retrieved += 1
					Hub.Log("DETAILED", "CatQuest", string.format("Retrieved cat #%d (%s)", retrieved, tostring(target.spot.Name)))
				else
					Hub.Log("BASIC", "CatQuest", "Cat retrieve not confirmed for " .. tostring(target.spot.Name) .. " (prompt still active); not marking collected.")
				end
				task.wait(0.25)
			end

			if retrieved > 0 then
				pendingCatTurnIn = true
			end
		end

		if Hub.Alive and Hub.Lobby.AutoCatOn and pendingCatTurnIn then
			local turninResult = interactWithCatDummy("TURNIN")
			if turninResult == "TURNED_IN" then
				pendingCatTurnIn = false
				nextCatReadyTime = os.clock() + CAT_COOLDOWN_SEC
				Hub.Log("BASIC", "CatQuest", string.format("Cycle complete (%d cats turned in). Cooldown: 605s.", retrieved))
				task.wait(0.6)
			else
				nextCatReadyTime = os.clock() + 15
				Hub.Log("BASIC", "CatQuest", "Turn-in not confirmed (" .. tostring(turninResult) .. "); retrying in 15s.")
				task.wait(0.6)
			end
		end

		closeCatDialog()
		if Hub.Alive and Hub.Lobby.AutoCatOn then
			task.wait(0.2)
			char = player.Character
			root = char and char:FindFirstChild("HumanoidRootPart")
			if char and root then
				Hub.SafeTeleport(char, startCF)
				Hub.RestoreCamera(startCamCF)
			else
				Hub.RestoreCamera(nil)
			end
		end

		if Hub.LobbyLock == "CATS" then Hub.LobbyLock = nil end
		refreshLobbyStatusLabel()
	end

	if Hub.LobbyLock == "CATS" then Hub.LobbyLock = nil end
	closeCatDialog()
	refreshLobbyStatusLabel()
	Hub.Log("BASIC", "CatQuest", "Cat Quest Cycle loop stopped.")
end

table.insert(Hub.CleanupCallbacks, function()
	pcall(closeCatDialog)
end)

function Hub.Lobby.ToggleAutoCat()
	Hub.Lobby.AutoCatOn = not Hub.Lobby.AutoCatOn
	syncLobbyAutomationButtons()
	Hub.Log("BASIC", "LOBBY", "Cat Quest Cycle: " .. (Hub.Lobby.AutoCatOn and "ON" or "OFF"))
	if Hub.Lobby.AutoCatOn then
		Hub.SafeSpawn("CatCycle", runCatCycleLoop)
	else
		closeCatDialog()
		Hub.RestoreCamera(nil)
	end
end
btnAutoCat.MouseButton1Click:Connect(Hub.Lobby.ToggleAutoCat)

btnSyncBoth.MouseButton1Click:Connect(function()
	local targetState = not (Hub.Lobby.AutoDigOn and Hub.Lobby.AutoCatOn)
	Hub.Log("DETAILED", "LOBBY", (targetState and "Starting" or "Stopping") .. " both Auto-Dig & Cat Quest.")
	if Hub.Lobby.AutoDigOn ~= targetState then Hub.Lobby.ToggleAutoDig() end
	if Hub.Lobby.AutoCatOn ~= targetState then Hub.Lobby.ToggleAutoCat() end
	syncLobbyAutomationButtons()
end)
end

-- ============================================================================
-- MASTER DEV HUB v2.0 (v10.1 FIXED BUILD) | PART 4: PLAYERS, BOOST & GUIDE TABS
-- ============================================================================
do
local playersScroll = Hub.TabScrolls.PLAYERS
Hub.Players = {
	ViewMode = "AUTO",   -- "AUTO", "COMPACT", "EXPANDED"
	StatMode = "CORE",   -- "CORE", "FULL"
}
Hub.Spectator = {
	Active = false,
	Filter = "ALL", -- "ALL" | "PLAYERS" | "ENTITIES"
	Index = 1,
	Target = nil,
}

local pHeaderCard = Instance.new("Frame", playersScroll)
pHeaderCard.Size = UDim2.new(1, 0, 0, 26)
pHeaderCard.BackgroundColor3 = T.BgCard
Hub.StyleCard(pHeaderCard, 6, T.Border, "BgCard")

local pHeaderLbl = Instance.new("TextLabel", pHeaderCard)
pHeaderLbl.Size = UDim2.new(1, -16, 1, 0)
pHeaderLbl.Position = UDim2.new(0, 8, 0, 0)
pHeaderLbl.BackgroundTransparency = 1
pHeaderLbl.Text = "SERVER PLAYERS & STATS VIEWER"
pHeaderLbl.TextColor3 = T.Accent
pHeaderLbl.Font = Enum.Font.GothamBold
pHeaderLbl.TextSize = 10
pHeaderLbl.TextXAlignment = Enum.TextXAlignment.Left
trackLabel(pHeaderLbl, "Accent")

local pSpecRow = Instance.new("Frame", playersScroll)
pSpecRow.Size = UDim2.new(1, 0, 0, 24)
pSpecRow.BackgroundTransparency = 1

local btnSpecToggle = Hub.MakeButton(pSpecRow, "SPEC: OFF", T.BgCard, T.TextMain)
btnSpecToggle.Size = UDim2.new(0.24, -3, 1, 0)
btnSpecToggle.TextSize = 9

local btnSpecFilter = Hub.MakeButton(pSpecRow, "WHO: ALL", T.AccentSoft, T.TextMain)
btnSpecFilter.Size = UDim2.new(0.32, -3, 1, 0)
btnSpecFilter.Position = UDim2.new(0.24, 2, 0, 0)
btnSpecFilter.TextSize = 9

local btnSpecPrev = Hub.MakeButton(pSpecRow, "< PREV", T.BgCard, T.TextSub)
btnSpecPrev.Size = UDim2.new(0.22, -3, 1, 0)
btnSpecPrev.Position = UDim2.new(0.56, 4, 0, 0)
btnSpecPrev.TextSize = 9

local btnSpecNext = Hub.MakeButton(pSpecRow, "NEXT >", T.BgCard, T.TextSub)
btnSpecNext.Size = UDim2.new(0.22, -3, 1, 0)
btnSpecNext.Position = UDim2.new(0.78, 6, 0, 0)
btnSpecNext.TextSize = 9

local pCamRow = Instance.new("Frame", playersScroll)
pCamRow.Size = UDim2.new(1, 0, 0, 24)
pCamRow.BackgroundTransparency = 1

local btnCamMode = Hub.MakeButton(pCamRow, "Cam: ORBIT", T.AccentSoft, T.TextMain)
btnCamMode.Size = UDim2.new(0.5, -3, 1, 0)
btnCamMode.TextSize = 9

local btnRecenter = Hub.MakeButton(pCamRow, "RECENTER", T.BgCard, T.TextSub)
btnRecenter.Size = UDim2.new(0.5, -3, 1, 0)
btnRecenter.Position = UDim2.new(0.5, 3, 0, 0)
btnRecenter.TextSize = 9

local pModeRow = Instance.new("Frame", playersScroll)
pModeRow.Size = UDim2.new(1, 0, 0, 24)
pModeRow.BackgroundTransparency = 1

local btnViewMode = Hub.MakeButton(pModeRow, "View: AUTO", T.AccentSoft, T.TextMain)
btnViewMode.Size = UDim2.new(0.5, -3, 1, 0)
btnViewMode.TextSize = 9

local btnStatMode = Hub.MakeButton(pModeRow, "Stats: CORE", T.BgCard, T.Warning)
btnStatMode.Size = UDim2.new(0.5, -3, 1, 0)
btnStatMode.Position = UDim2.new(0.5, 3, 0, 0)
btnStatMode.TextSize = 9

-- Pinned Local Player ("YOU") Stats Card
local selfCard = Instance.new("Frame", playersScroll)
selfCard.Size = UDim2.new(1, 0, 0, 0)
selfCard.AutomaticSize = Enum.AutomaticSize.Y
selfCard.BackgroundColor3 = T.BgInput
Hub.StyleCard(selfCard, 7, T.Accent, "BgInput")

local selfPad = Instance.new("UIPadding", selfCard)
selfPad.PaddingTop = UDim.new(0, 4)
selfPad.PaddingBottom = UDim.new(0, 6)
selfPad.PaddingLeft = UDim.new(0, 8)
selfPad.PaddingRight = UDim.new(0, 8)

local selfLayout = Instance.new("UIListLayout", selfCard)
selfLayout.Padding = UDim.new(0, 2)
selfLayout.SortOrder = Enum.SortOrder.LayoutOrder

local selfTitleLbl = Instance.new("TextLabel", selfCard)
selfTitleLbl.LayoutOrder = 1
selfTitleLbl.Size = UDim2.new(1, 0, 0, 16)
selfTitleLbl.BackgroundTransparency = 1
selfTitleLbl.Text = "YOU (" .. tostring(player.Name) .. ")"
selfTitleLbl.TextColor3 = T.Accent
selfTitleLbl.Font = Enum.Font.GothamBold
selfTitleLbl.TextSize = 10
selfTitleLbl.TextXAlignment = Enum.TextXAlignment.Left
trackLabel(selfTitleLbl, "Accent")

local selfBodyLbl = Instance.new("TextLabel", selfCard)
selfBodyLbl.LayoutOrder = 2
selfBodyLbl.Size = UDim2.new(1, 0, 0, 16)
selfBodyLbl.AutomaticSize = Enum.AutomaticSize.Y
selfBodyLbl.BackgroundTransparency = 1
selfBodyLbl.Text = "Loading stats..."
selfBodyLbl.TextColor3 = T.TextMain
selfBodyLbl.Font = Enum.Font.Code
selfBodyLbl.TextSize = 10
selfBodyLbl.TextWrapped = true
selfBodyLbl.TextXAlignment = Enum.TextXAlignment.Left
selfBodyLbl.TextYAlignment = Enum.TextYAlignment.Top
trackLabel(selfBodyLbl, "TextMain")

local playerListContainer = Instance.new("Frame", playersScroll)
playerListContainer.Size = UDim2.new(1, 0, 0, 0)
playerListContainer.AutomaticSize = Enum.AutomaticSize.Y
playerListContainer.BackgroundTransparency = 1
Instance.new("UIListLayout", playerListContainer).Padding = UDim.new(0, 6)

local specCamMode = "ORBIT" -- "ORBIT" or "FREECAM"
local spectatorTarget = nil
local lastSpectatedChar = nil
local specCamPos = nil
local specYaw = 0
local specPitch = -0.25
local isRightDragging = false
local playerRows = {}

local EFF_SPECS = {
	{short = "Buff", attr = "BuffEffective", labels = {"BuffEff", "Buff EFF"}},
	{short = "Debuff", attr = "DebuffEffective", labels = {"DebuffEff", "Debuff EFF"}},
	{short = "Global", attr = "GlobalEffective", labels = {"GlobalEff", "Global EFF"}},
	{short = "Cons", attr = "ConsumableEffective", labels = {"ConsumableEff", "Consumable EFF"}},
	{short = "Luck", attr = "LuckEffective", labels = {"LuckEff", "Luck EFF"}},
	{short = "Prio", attr = "PriorityEffective", labels = {"PriorityEff", "Priority EFF"}},
	{short = "Stealth", attr = "StealthEffective", labels = {"StealthEff", "Stealth EFF"}},
	{short = "Tool", attr = "ToolEffective", labels = {"ToolEff", "Tool EFF"}},
	{short = "Vision", attr = "VisionEffective", labels = {"VisionEff", "Vision EFF"}},
}

local EXTRA_KEYS = {
	"Buttons",
	"Floors",
	"Grabbed",
	"Crafted",
	"Eaten",
	"Distance",
	"FloorDistance",
	"MaxSpeed",
	"TotalOverdriveStamina",
	"PumpkinCharm",
	"Digs",
	"InfoTotal",
}

local function isRoundActive()
	local entities = Workspace:FindFirstChild("Entities")
	if entities and #entities:GetChildren() > 0 then
		return true
	end
	local buttons = Workspace:FindFirstChild("Buttons")
	if buttons then
		for _, obj in safeIpairs(buttons:GetDescendants()) do
			if obj:IsA("ProximityPrompt") and obj.Enabled then
				return true
			end
		end
	end
	return false
end

local function fmtNum(val, fallback)
	if val == nil then return fallback or "?" end
	local n = tonumber(val)
	if not n then return tostring(val) end
	if math.abs(n - math.floor(n + 0.5)) < 0.01 then
		return tostring(math.floor(n + 0.5))
	end
	return string.format("%.1f", n)
end

local function extractStatsFrameMap(targetPlayer)
	local map = {}
	local pGui = targetPlayer and targetPlayer:FindFirstChild("PlayerGui")
	local screenGui = pGui and pGui:FindFirstChild("ScreenGui")
	local statsFrame = screenGui and screenGui:FindFirstChild("StatsFrame")
	local sfHolder = statsFrame and statsFrame:FindFirstChild("Holder")
	if sfHolder then
		for _, child in safeIpairs(sfHolder:GetChildren()) do
			if child:IsA("TextLabel") then
				local txt = stripRichText(child.Text)
				if txt ~= "" then
					map[child.Name] = txt
					local k, v = txt:match("^(.-)%s*%-%s*(.+)$")
					if k and v then
						map[string.lower(k:gsub("%s+", ""))] = v
					end
				end
			end
		end
	end
	return map
end

local function formatEffEntry(spec, targetPlayer, sfMap)
	local rawVal = targetPlayer and targetPlayer:GetAttribute(spec.attr)
	local rawNum = tonumber(rawVal)
	local rawStr = (rawVal ~= nil) and fmtNum(rawVal, "0") or "?"

	local pctStr = nil
	for _, lblName in safeIpairs(spec.labels) do
		local entry = sfMap[lblName] or sfMap[string.lower(lblName:gsub("%s+", ""))]
		if entry then
			local pct = entry:match("([%+%-]?%d+%.?%d*%%)")
			if pct then
				pctStr = pct
				break
			end
		end
	end

	if not pctStr then
		if rawNum ~= nil then
			local pctVal = (math.abs(rawNum) <= 1.0 and math.abs(rawNum) > 0.001) and (rawNum * 100) or (100 + rawNum)
			pctStr = fmtNum(pctVal, "100") .. "%"
		else
			pctStr = "100%"
		end
	end

	local isModified = (rawNum ~= nil and math.abs(rawNum) > 0.001) or (pctStr ~= "100%" and pctStr ~= "+100%")
	return string.format("%s:%s (%s)", spec.short, rawStr, pctStr), isModified
end

local function collectStatusEffects(targetPlayer, char)
	local effects = {}
	local seen = {}

	local function addEffect(label)
		if label and label ~= "" and not seen[label] then
			seen[label] = true
			table.insert(effects, label)
		end
	end

	local head = char and char:FindFirstChild("Head")
	local statusBar = head and head:FindFirstChild("StatusBar")
	local holder = statusBar and statusBar:FindFirstChild("Holder")
	if holder then
		for _, child in safeIpairs(holder:GetChildren()) do
			if child:IsA("GuiObject") and child.Visible then
				local lbl = child:FindFirstChild("Label")
				local detail = (lbl and lbl:IsA("TextLabel") and lbl.Text ~= "") and (" (" .. stripRichText(lbl.Text) .. ")") or ""
				addEffect(child.Name .. detail)
			end
		end
	end

	if targetPlayer then
		local okAttrs, attrs = pcall(function() return targetPlayer:GetAttributes() end)
		if okAttrs and type(attrs) == "table" then
			for k, v in pairs(attrs) do
				local kl = string.lower(tostring(k))
				if (string.find(kl, "effect") or string.find(kl, "status") or string.find(kl, "buff") or string.find(kl, "debuff"))
					and not string.find(kl, "effective") then
					if typeof(v) == "boolean" and v then
						addEffect(tostring(k))
					elseif typeof(v) == "string" and v ~= "" then
						addEffect(tostring(k) .. "=" .. v)
					elseif typeof(v) == "number" and math.abs(v) > 0.001 then
						addEffect(tostring(k) .. ":" .. fmtNum(v))
					end
				end
			end
		end
	end

	if char then
		local hum = char:FindFirstChildOfClass("Humanoid")
		local humStatus = hum and hum:FindFirstChild("Status")
		if humStatus then
			for _, child in safeIpairs(humStatus:GetChildren()) do
				if child:IsA("ValueBase") then
					if (child:IsA("BoolValue") and child.Value)
						or (child:IsA("NumberValue") and math.abs(child.Value) > 0.001)
						or (child:IsA("StringValue") and child.Value ~= "") then
						addEffect(child.Name .. "=" .. tostring(child.Value))
					end
				else
					addEffect(child.Name)
				end
			end
		end
	end

	return effects
end

local function buildPlayerStatStrings(targetPlayer, char, hum, myRoot)
	local hp = hum and math.floor(hum.Health) or 0
	local maxHp = hum and math.floor(hum.MaxHealth) or 100

	local walk = (targetPlayer and targetPlayer:GetAttribute("WalkSpeed")) or (hum and hum.WalkSpeed) or 16
	local run = (targetPlayer and targetPlayer:GetAttribute("RunSpeed")) or (targetPlayer and targetPlayer:GetAttribute("MaxSpeed")) or "?"
	local stam = targetPlayer and targetPlayer:GetAttribute("Stamina")
	local maxStam = targetPlayer and targetPlayer:GetAttribute("MaxStamina")
	local stamRegen = targetPlayer and targetPlayer:GetAttribute("StaminaRegen")
	local stamOvl = targetPlayer and targetPlayer:GetAttribute("StaminaOverload")
	local bat = targetPlayer and targetPlayer:GetAttribute("Battery")
	local maxBat = targetPlayer and targetPlayer:GetAttribute("MaxBattery")
	local batOvl = targetPlayer and targetPlayer:GetAttribute("BatteryOverload")
	local fear = targetPlayer and targetPlayer:GetAttribute("Fear")
	local prio = targetPlayer and targetPlayer:GetAttribute("Priority")
	local luck = targetPlayer and targetPlayer:GetAttribute("Luck")
	local money = targetPlayer and targetPlayer:GetAttribute("Money")

	local itemsList = {}
	local backpack = targetPlayer and targetPlayer:FindFirstChild("Backpack")
	if backpack then
		local okPack, packChildren = pcall(function() return backpack:GetChildren() end)
		if okPack and type(packChildren) == "table" then
			for _, item in safeIpairs(packChildren) do
				if item and item:IsA("Tool") then
					table.insert(itemsList, item.Name)
				end
			end
		end
	end
	if char then
		local okChar, charChildren = pcall(function() return char:GetChildren() end)
		if okChar and type(charChildren) == "table" then
			for _, item in safeIpairs(charChildren) do
				if item and item:IsA("Tool") then
					table.insert(itemsList, "[" .. item.Name .. "]")
				end
			end
		end
	end
	local itemsStr = (#itemsList > 0) and table.concat(itemsList, ", ") or "None"

	local distStr = ""
	if targetPlayer ~= player and myRoot and char then
		local tRoot = char:FindFirstChild("HumanoidRootPart") or char.PrimaryPart
		if tRoot and tRoot:IsA("BasePart") then
			distStr = string.format(" | %dm", math.floor((tRoot.Position - myRoot.Position).Magnitude))
		end
	end

	local effects = collectStatusEffects(targetPlayer, char)
	local fxStr = (#effects > 0) and table.concat(effects, ", ") or "None"

	local lineMoveVitals = string.format(
		"HP:%d/%d%s | Walk:%s | Run:%s | STM:%s/%s (R:%s/O:%s)",
		hp, maxHp, distStr, fmtNum(walk, "?"), fmtNum(run, "?"),
		fmtNum(stam, "?"), fmtNum(maxStam, "?"), fmtNum(stamRegen, "?"), fmtNum(stamOvl, "0")
	)

	local lineBatMisc = string.format(
		"BAT:%s/%s (O:%s) | Fear:%s | Prio:%s | Luck:%s | $%s",
		fmtNum(bat, "?"), fmtNum(maxBat, "?"), fmtNum(batOvl, "0"),
		fmtNum(fear, "?"), fmtNum(prio, "?"), fmtNum(luck, "?"), fmtNum(money, "?")
	)

	local lineFxBag = "FX: " .. fxStr .. "\nBag: " .. itemsStr

	if Hub.Players.StatMode ~= "FULL" then
		return table.concat({lineMoveVitals, lineBatMisc, lineFxBag}, "\n"), #effects, false
	end

	local sfMap = extractStatsFrameMap(targetPlayer)
	local effRow1 = {}
	local effRow2 = {}
	local anyEffMod = false

	for idx, spec in safeIpairs(EFF_SPECS) do
		local formatted, isMod = formatEffEntry(spec, targetPlayer, sfMap)
		if isMod then anyEffMod = true end
		if idx <= 4 then
			table.insert(effRow1, formatted)
		else
			table.insert(effRow2, formatted)
		end
	end

	local effLine = "EFF: " .. table.concat(effRow1, " | ")
	if #effRow2 > 0 then
		effLine = effLine .. "\n     " .. table.concat(effRow2, " | ")
	end

	local extraParts = {}
	if targetPlayer then
		for _, key in safeIpairs(EXTRA_KEYS) do
			local v = targetPlayer:GetAttribute(key)
			if v ~= nil then
				table.insert(extraParts, string.format("%s:%s", key, fmtNum(v, "0")))
			end
		end
	end
	local extraLine = "EXTRA: " .. ((#extraParts > 0) and table.concat(extraParts, " | ") or "None")

	return table.concat({lineMoveVitals, lineBatMisc, effLine, lineFxBag, extraLine}, "\n"), #effects, anyEffMod
end

local function isSameSpectateTarget(a, b)
	if not (a and b) then return false end
	if a.kind ~= b.kind then return false end
	if a.kind == "PLAYER" then
		return a.player == b.player
	end
	return a.entity == b.entity
end

local function gatherSpectatePool(excludeTarget)
	local pool = {}
	local filter = Hub.Spectator.Filter or "ALL"

	if filter == "ALL" or filter == "PLAYERS" then
		for _, p in safeIpairs(Players:GetPlayers()) do
			if p and p.Parent and p ~= player and p.Character then
				local anchor = p.Character:FindFirstChild("Head") or p.Character:FindFirstChild("HumanoidRootPart") or p.Character.PrimaryPart
				if anchor and anchor:IsA("BasePart") and anchor.Parent then
					local entry = {
						kind = "PLAYER",
						player = p,
						char = p.Character,
						anchor = anchor,
						label = p.Name,
					}
					if not isSameSpectateTarget(entry, excludeTarget) then
						table.insert(pool, entry)
					end
				end
			end
		end
	end

	if filter == "ALL" or filter == "ENTITIES" then
		local entFolder = Workspace:FindFirstChild("Entities")
		if entFolder then
			for _, ent in safeIpairs(entFolder:GetChildren()) do
				local anchor = ent:IsA("Model") and (ent:FindFirstChild("Head") or ent:FindFirstChild("HumanoidRootPart") or ent.PrimaryPart or ent:FindFirstChildWhichIsA("BasePart"))
					or (ent:IsA("BasePart") and ent or nil)
				if anchor and anchor:IsA("BasePart") and anchor.Parent then
					local entry = {
						kind = "ENTITY",
						entity = ent,
						char = ent,
						anchor = anchor,
						label = ent.Name,
					}
					if not isSameSpectateTarget(entry, excludeTarget) then
						table.insert(pool, entry)
					end
				end
			end
		end
	end

	return pool
end

local function getTargetAnchor(targetPlayer)
	local currentTarget = Hub.Spectator.Active and Hub.Spectator.Target or nil
	if currentTarget then
		local t = currentTarget
		if t.kind == "PLAYER" then
			-- Prefer the player's current character so a respawned target never
			-- leaves the camera tied to the previous character instance.
			local pchar = t.player and t.player.Character
			if pchar and pchar.Parent then
				local anchor = pchar:FindFirstChild("Head") or pchar:FindFirstChild("HumanoidRootPart") or pchar.PrimaryPart
				if anchor and anchor.Parent then
					return pchar, anchor
				end
			end
		end
		if t.anchor and t.anchor.Parent then
			return t.char, t.anchor
		end
	end
	local char = targetPlayer and targetPlayer.Character
	if not (char and char.Parent) then return nil, nil end
	local anchor = char:FindFirstChild("Head") or char:FindFirstChild("HumanoidRootPart") or char.PrimaryPart
	return char, anchor
end

local function recenterSpectateCamera()
	if not spectatorTarget and not (Hub.Spectator.Active and Hub.Spectator.Target) then return end
	local _, anchor = getTargetAnchor(spectatorTarget)
	if not anchor then return end

	local isEntity = (Hub.Spectator.Active and Hub.Spectator.Target and Hub.Spectator.Target.kind == "ENTITY")
	if specCamMode == "FREECAM" or isEntity then
		camera.CameraType = Enum.CameraType.Scriptable
		camera.CameraSubject = nil
		specCamPos = anchor.Position + Vector3.new(0, 5, 9)
		specYaw = 0
		specPitch = -0.25
		local rotCF = CFrame.Angles(0, specYaw, 0) * CFrame.Angles(specPitch, 0, 0)
		camera.CFrame = CFrame.new(specCamPos) * rotCF
	else
		specCamPos = nil
		camera.CameraType = Enum.CameraType.Custom
		camera.CameraSubject = anchor
	end
end

local function applySpectatorIndex(step, excludeTarget)
	local pool = gatherSpectatePool(excludeTarget)
	if #pool == 0 then
		Hub.Log("DETAILED", "SPECTATE", "No targets found for filter: " .. tostring(Hub.Spectator.Filter))
		return false
	end
	if excludeTarget then
		-- The excluded target's former slot is now occupied by the next candidate.
		Hub.Spectator.Index = ((Hub.Spectator.Index - 1) % #pool) + 1
	elseif step then
		Hub.Spectator.Index = ((Hub.Spectator.Index - 1 + step) % #pool) + 1
	else
		Hub.Spectator.Index = math.clamp(Hub.Spectator.Index, 1, #pool)
	end
	local chosen = pool[Hub.Spectator.Index]
	if not (chosen and chosen.anchor and chosen.anchor.Parent) then
		Hub.Log("DEBUG", "SPECTATE", "Selected spectate target is no longer valid; skipping.")
		return false
	end
	Hub.Spectator.Active = true
	Hub.Spectator.Target = chosen
	spectatorTarget = (chosen.kind == "PLAYER") and chosen.player or nil
	lastSpectatedChar = nil
	specCamPos = nil
	btnSpecToggle.Text = "SPEC: ON"
	btnSpecToggle.BackgroundColor3 = T.Success
	recenterSpectateCamera()
	Hub.Log("DETAILED", "SPECTATE", string.format("Spectating [%s] %s (%d/%d)", chosen.kind, chosen.label, Hub.Spectator.Index, #pool))
	return true
end

local function stopSpectatorMode()
	Hub.Spectator.Active = false
	Hub.Spectator.Target = nil
	spectatorTarget = nil
	lastSpectatedChar = nil
	specCamPos = nil
	isRightDragging = false
	btnSpecToggle.Text = "SPEC: OFF"
	btnSpecToggle.BackgroundColor3 = T.BgCard
	for _, otherRow in pairs(playerRows) do
		if otherRow and otherRow.specBtn then
			otherRow.specBtn.Text = "SPECTATE"
			otherRow.specBtn.BackgroundColor3 = T.BgHeader
		end
	end
	Hub.RestoreCamera(nil)
end

btnSpecToggle.MouseButton1Click:Connect(function()
	if Hub.Spectator.Active then
		stopSpectatorMode()
		Hub.Log("BASIC", "SPECTATE", "Spectator mode OFF.")
	else
		applySpectatorIndex(nil)
	end
end)

local specFilters = {"ALL", "PLAYERS", "ENTITIES"}
btnSpecFilter.MouseButton1Click:Connect(function()
	local idx = table.find(specFilters, Hub.Spectator.Filter) or 1
	idx = (idx % #specFilters) + 1
	Hub.Spectator.Filter = specFilters[idx]
	Hub.Spectator.Index = 1
	btnSpecFilter.Text = "WHO: " .. Hub.Spectator.Filter
	if Hub.Spectator.Active then
		applySpectatorIndex(nil)
	end
end)

btnSpecPrev.MouseButton1Click:Connect(function()
	applySpectatorIndex(-1)
end)

btnSpecNext.MouseButton1Click:Connect(function()
	applySpectatorIndex(1)
end)

btnCamMode.MouseButton1Click:Connect(function()
	if specCamMode == "ORBIT" then
		specCamMode = "FREECAM"
		btnCamMode.Text = "Cam: FREECAM"
		btnCamMode.BackgroundColor3 = T.Warning
	else
		specCamMode = "ORBIT"
		btnCamMode.Text = "Cam: ORBIT"
		btnCamMode.BackgroundColor3 = T.AccentSoft
	end
	recenterSpectateCamera()
	Hub.Log("DETAILED", "PLAYERS", "Spectate camera mode set to " .. specCamMode)
end)

btnRecenter.MouseButton1Click:Connect(function()
	if not spectatorTarget and not (Hub.Spectator.Active and Hub.Spectator.Target) then
		Hub.Log("DETAILED", "PLAYERS", "Select a player or entity to spectate first.")
		return
	end
	recenterSpectateCamera()
	Hub.Log("DEBUG", "PLAYERS", "Recentered camera.")
end)

local viewModes = {"AUTO", "COMPACT", "EXPANDED"}
local viewIdx = 1
btnViewMode.MouseButton1Click:Connect(function()
	viewIdx = (viewIdx % #viewModes) + 1
	Hub.Players.ViewMode = viewModes[viewIdx]
	btnViewMode.Text = "View: " .. Hub.Players.ViewMode
	btnViewMode.BackgroundColor3 = (Hub.Players.ViewMode ~= "COMPACT") and T.AccentSoft or T.BgCard
	Hub.Log("DETAILED", "PLAYERS", "Player card view mode set to " .. Hub.Players.ViewMode)
end)

btnStatMode.MouseButton1Click:Connect(function()
	Hub.Players.StatMode = (Hub.Players.StatMode == "CORE") and "FULL" or "CORE"
	btnStatMode.Text = "Stats: " .. Hub.Players.StatMode
	btnStatMode.BackgroundColor3 = (Hub.Players.StatMode == "FULL") and T.Warning or T.BgCard
	Hub.Log("DETAILED", "PLAYERS", "Player stat detail mode set to " .. Hub.Players.StatMode)
end)

local function refreshPlayerList()
	local roundNow = isRoundActive()
	local expanded = (Hub.Players.ViewMode == "EXPANDED") or (Hub.Players.ViewMode == "AUTO" and roundNow)
	local isFull = (Hub.Players.StatMode == "FULL")

	local specTag = Hub.Spectator.Active and Hub.Spectator.Target and (" | SPEC: " .. Hub.Spectator.Target.label) or ""
	pHeaderLbl.Text = string.format("PLAYERS & STATS (%s | %s)%s",
		roundNow and "IN-ROUND" or "LOBBY",
		Hub.Players.StatMode,
		specTag)

	local myChar = player.Character
	local myHum = myChar and myChar:FindFirstChildOfClass("Humanoid")
	local myRoot = myChar and (myChar:FindFirstChild("HumanoidRootPart") or myChar.PrimaryPart)

	local selfText, selfFxCount, selfEffMod = buildPlayerStatStrings(player, myChar, myHum, myRoot)
	selfBodyLbl.Text = selfText
	selfBodyLbl.TextSize = expanded and 11 or 10
	selfBodyLbl.TextColor3 = (selfFxCount > 0 or selfEffMod) and T.Warning or T.TextMain

	for p, row in pairs(playerRows) do
		if not p or not p.Parent then
			if spectatorTarget == p then
				stopSpectatorMode()
			end
			if row and row.holder then
				row.holder:Destroy()
			end
			playerRows[p] = nil
		end
	end

	local okPlayers, allPlayers = pcall(function() return Players:GetPlayers() end)
	if not okPlayers or type(allPlayers) ~= "table" then return end

	for _, p in safeIpairs(allPlayers) do
		if p and p.Parent and p ~= player then
			local row = playerRows[p]
			if not row then
				local holder = Instance.new("Frame", playerListContainer)
				holder.Size = UDim2.new(1, 0, 0, 0)
				holder.AutomaticSize = Enum.AutomaticSize.Y
				holder.BackgroundColor3 = T.BgCard
				Hub.StyleCard(holder, 6, T.Border, "BgCard")

				local pad = Instance.new("UIPadding", holder)
				pad.PaddingTop = UDim.new(0, 4)
				pad.PaddingBottom = UDim.new(0, 6)
				pad.PaddingLeft = UDim.new(0, 8)
				pad.PaddingRight = UDim.new(0, 8)

				local topRow = Instance.new("Frame", holder)
				topRow.Size = UDim2.new(1, 0, 0, 20)
				topRow.BackgroundTransparency = 1

				local nameLbl = Instance.new("TextLabel", topRow)
				nameLbl.Size = UDim2.new(1, -74, 1, 0)
				nameLbl.BackgroundTransparency = 1
				nameLbl.Text = tostring(p.Name) .. " (" .. tostring(p.DisplayName) .. ")"
				nameLbl.TextColor3 = T.TextMain
				nameLbl.Font = Enum.Font.GothamBold
				nameLbl.TextSize = 10
				nameLbl.TextXAlignment = Enum.TextXAlignment.Left
				trackLabel(nameLbl, "TextMain")

				local specBtn = Hub.MakeButton(topRow, "SPECTATE", T.BgHeader, T.TextSub)
				specBtn.Size = UDim2.new(0, 68, 1, 0)
				specBtn.Position = UDim2.new(1, -68, 0, 0)
				specBtn.TextSize = 9

				local infoLbl = Instance.new("TextLabel", holder)
				infoLbl.Size = UDim2.new(1, 0, 0, 16)
				infoLbl.Position = UDim2.new(0, 0, 0, 22)
				infoLbl.AutomaticSize = Enum.AutomaticSize.Y
				infoLbl.BackgroundTransparency = 1
				infoLbl.Text = "Loading..."
				infoLbl.TextColor3 = T.TextSub
				infoLbl.Font = Enum.Font.Code
				infoLbl.TextSize = 9
				infoLbl.TextWrapped = true
				infoLbl.TextXAlignment = Enum.TextXAlignment.Left
				infoLbl.TextYAlignment = Enum.TextYAlignment.Top
				trackLabel(infoLbl, "TextSub")

				row = {holder = holder, nameLbl = nameLbl, infoLbl = infoLbl, specBtn = specBtn}
				playerRows[p] = row

				specBtn.MouseButton1Click:Connect(function()
					if spectatorTarget == p and Hub.Spectator.Active then
						stopSpectatorMode()
						Hub.Log("BASIC", "PLAYERS", "Stopped spectating " .. p.Name)
					else
						local char = p.Character
						local anchor = char and (char:FindFirstChild("Head") or char:FindFirstChild("HumanoidRootPart") or char.PrimaryPart)
						if anchor and anchor:IsA("BasePart") then
							Hub.Spectator.Active = true
							Hub.Spectator.Target = {
								kind = "PLAYER",
								player = p,
								char = char,
								anchor = anchor,
								label = p.Name,
							}
							spectatorTarget = p
							lastSpectatedChar = nil
							specCamPos = nil
							isRightDragging = false
							btnSpecToggle.Text = "SPEC: ON"
							btnSpecToggle.BackgroundColor3 = T.Success
							for _, otherRow in pairs(playerRows) do
								if otherRow and otherRow.specBtn then
									otherRow.specBtn.Text = "SPECTATE"
									otherRow.specBtn.BackgroundColor3 = T.BgHeader
								end
							end
							specBtn.Text = "UNSPECTATE"
							specBtn.BackgroundColor3 = T.Danger
							recenterSpectateCamera()
							Hub.Log("BASIC", "PLAYERS", "Now spectating " .. p.Name .. " [" .. specCamMode .. "]")
						end
					end
				end)
			end

			local char = p.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			local fullText, fxCount, effMod = buildPlayerStatStrings(p, char, hum, myRoot)

			row.nameLbl.TextSize = expanded and 11 or 10
			row.infoLbl.TextSize = expanded and 10 or 9
			row.infoLbl.TextColor3 = (fxCount > 0 or effMod) and T.Warning or T.TextSub

			if expanded or isFull then
				row.infoLbl.Text = fullText
			else
				local hp = hum and math.floor(hum.Health) or 0
				local maxHp = hum and math.floor(hum.MaxHealth) or 100
				local walk = fmtNum((p:GetAttribute("WalkSpeed")) or (hum and hum.WalkSpeed) or 16, "16")
				local run = fmtNum((p:GetAttribute("RunSpeed")) or (p:GetAttribute("MaxSpeed")) or "?", "?")
				local stam = fmtNum(p:GetAttribute("Stamina"), "?")
				local maxStam = fmtNum(p:GetAttribute("MaxStamina"), "?")
				row.infoLbl.Text = string.format("HP:%d/%d | Walk:%s Run:%s | STM:%s/%s | FX:%d", hp, maxHp, walk, run, stam, maxStam, fxCount)
			end
		end
	end
end

Hub.RefreshPlayerList = refreshPlayerList
Hub.SafeSpawn("PlayerListLoop", function()
	while Hub.Alive do
		if Hub.IsTabOnScreen("PLAYERS") then
			refreshPlayerList()
		end
		task.wait(1)
	end
end)

Hub.AddConn(UserInputService.InputBegan:Connect(function(input)
	if not Hub.Alive or not (spectatorTarget or (Hub.Spectator.Active and Hub.Spectator.Target)) or specCamMode ~= "FREECAM" then return end
	if input.UserInputType == Enum.UserInputType.MouseButton2 then
		isRightDragging = true
	end
end))

Hub.AddConn(UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton2 then
		isRightDragging = false
	end
end))

Hub.AddConn(UserInputService.InputChanged:Connect(function(input)
	if not Hub.Alive or not (spectatorTarget or (Hub.Spectator.Active and Hub.Spectator.Target)) or specCamMode ~= "FREECAM" or not isRightDragging then return end
	if input.UserInputType == Enum.UserInputType.MouseMovement then
		specYaw -= input.Delta.X * 0.004
		specPitch = math.clamp(specPitch - input.Delta.Y * 0.004, -1.4, 1.4)
	end
end))

table.insert(Hub.CleanupCallbacks, function()
	stopSpectatorMode()
end)

Hub.AddConn(RunService.RenderStepped:Connect(function(dt)
	-- Hub.RestoreCamera may have turned off spectator mode externally (e.g. by
	-- Auto-Dig/Auto-Cat/Item Collector). Clear the stale player target and UI state.
	if spectatorTarget and not (Hub.Spectator.Active and Hub.Spectator.Target) then
		spectatorTarget = nil
		lastSpectatedChar = nil
		specCamPos = nil
		isRightDragging = false
		btnSpecToggle.Text = "SPEC: OFF"
		btnSpecToggle.BackgroundColor3 = T.BgCard
		for _, otherRow in pairs(playerRows) do
			if otherRow and otherRow.specBtn then
				otherRow.specBtn.Text = "SPECTATE"
				otherRow.specBtn.BackgroundColor3 = T.BgHeader
			end
		end
	end

	local activeSpec = spectatorTarget or (Hub.Spectator.Active and Hub.Spectator.Target)
	if not activeSpec then
		lastSpectatedChar = nil
		specCamPos = nil
		return
	end

	local char, anchor = getTargetAnchor(spectatorTarget)
	if not anchor or not anchor.Parent then
		if Hub.Spectator.Active and Hub.Spectator.Target then
			local lostTarget = Hub.Spectator.Target
			if applySpectatorIndex(nil, lostTarget) then
				Hub.Log("DETAILED", "SPECTATE", "Spectated target lost; auto-advancing to next candidate.")
			else
				Hub.Log("DETAILED", "SPECTATE", "Spectated target lost and no other candidates remain; stopping spectator mode.")
				stopSpectatorMode()
			end
		end
		return
	end

	local isEntity = (Hub.Spectator.Active and Hub.Spectator.Target and Hub.Spectator.Target.kind == "ENTITY")
	if specCamMode == "ORBIT" and not isEntity then
		specCamPos = nil
		if char ~= lastSpectatedChar or camera.CameraSubject ~= anchor or camera.CameraType ~= Enum.CameraType.Custom then
			lastSpectatedChar = char
			camera.CameraType = Enum.CameraType.Custom
			camera.CameraSubject = anchor
		end
	else
		lastSpectatedChar = char
		if camera.CameraType ~= Enum.CameraType.Scriptable then
			camera.CameraType = Enum.CameraType.Scriptable
		end
		if camera.CameraSubject ~= nil then
			camera.CameraSubject = nil
		end
		if not specCamPos then
			specCamPos = anchor.Position + Vector3.new(0, 5, 9)
			specYaw = 0
			specPitch = -0.25
		end

		local rotCF = CFrame.Angles(0, specYaw, 0) * CFrame.Angles(specPitch, 0, 0)
		local moveVec = Vector3.zero
		if not UserInputService:GetFocusedTextBox() then
			if UserInputService:IsKeyDown(Enum.KeyCode.W) then moveVec += rotCF.LookVector end
			if UserInputService:IsKeyDown(Enum.KeyCode.S) then moveVec -= rotCF.LookVector end
			if UserInputService:IsKeyDown(Enum.KeyCode.D) then moveVec += rotCF.RightVector end
			if UserInputService:IsKeyDown(Enum.KeyCode.A) then moveVec -= rotCF.RightVector end
			if UserInputService:IsKeyDown(Enum.KeyCode.E) then moveVec += Vector3.new(0, 1, 0) end
			if UserInputService:IsKeyDown(Enum.KeyCode.Q) then moveVec -= Vector3.new(0, 1, 0) end
		end

		if moveVec.Magnitude > 0 then
			local speed = UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) and 65 or 30
			specCamPos += moveVec.Unit * speed * dt
		end

		camera.CFrame = CFrame.new(specCamPos) * rotCF
	end
end))
end

-- ============================================================================
-- BOOST TAB: BOOSTERS, FX & AUTOMATIC TRANCE/ASHEN/LURE MOVEMENT LOCK
-- ============================================================================
do
local boostScroll = Hub.TabScrolls.BOOST
Hub.Boost = {
	SpeedOn = false,
	InfStamOn = false,
	InfBatOn = false,
	ZeroFearOn = false,
	ClearVisOn = false,
	EscGuardOn = true,
}

Hub.CreateNumberControl(boostScroll, "Custom WalkSpeed (Default: 16)", "WalkSpeed", 16, 150)
Hub.CreateNumberControl(boostScroll, "Custom Stamina Regen (Default: 1)", "StaminaRegen", 1, 100)

local bGrid = Instance.new("Frame", boostScroll)
bGrid.Size = UDim2.new(1, 0, 0, 96)
bGrid.BackgroundTransparency = 1

local bGridLayout = Instance.new("UIGridLayout", bGrid)
bGridLayout.CellSize = UDim2.new(0.5, -4, 0, 28)
bGridLayout.CellPadding = UDim2.new(0, 6, 0, 6)

local btnSpdToggle = Hub.MakeButton(bGrid, "[I] Speed Boost: OFF", T.BgCard, T.TextMain)
local btnStamToggle = Hub.MakeButton(bGrid, "[O] Inf Stamina: OFF", T.BgCard, T.TextMain)
local btnBatToggle = Hub.MakeButton(bGrid, "[O] Inf Battery: OFF", T.BgCard, T.TextMain)
local btnFearToggle = Hub.MakeButton(bGrid, "[O] Zero Fear: OFF", T.BgCard, T.TextMain)
local btnVisToggle = Hub.MakeButton(bGrid, "[J] Clear Vision: OFF", T.BgCard, T.TextMain)
local btnEscToggle = Hub.MakeButton(bGrid, "Esc Inv Guard: ON", T.Success, Color3.new(1, 1, 1))

local fxCard = Instance.new("Frame", boostScroll)
fxCard.Size = UDim2.new(1, 0, 0, 84)
fxCard.BackgroundColor3 = T.BgInput
Hub.StyleCard(fxCard, 7, T.Border, "BgInput")

local fxTitle = Instance.new("TextLabel", fxCard)
fxTitle.Size = UDim2.new(1, -14, 0, 20)
fxTitle.Position = UDim2.new(0, 8, 0, 2)
fxTitle.BackgroundTransparency = 1
fxTitle.Text = "ACTIVE STATUS EFFECTS (0)"
fxTitle.TextColor3 = T.Warning
fxTitle.Font = Enum.Font.GothamBold
fxTitle.TextSize = 10
fxTitle.TextXAlignment = Enum.TextXAlignment.Left

local fxBody = Instance.new("TextLabel", fxCard)
fxBody.Size = UDim2.new(1, -16, 1, -24)
fxBody.Position = UDim2.new(0, 8, 0, 22)
fxBody.BackgroundTransparency = 1
fxBody.Text = "None active"
fxBody.TextColor3 = T.TextSub
fxBody.Font = Enum.Font.Code
fxBody.TextSize = 10
fxBody.TextWrapped = true
fxBody.TextXAlignment = Enum.TextXAlignment.Left
fxBody.TextYAlignment = Enum.TextYAlignment.Top
trackLabel(fxBody, "TextSub")

local function syncBoostButtons()
	btnSpdToggle.Text = "[I] Speed Boost: " .. (Hub.Boost.SpeedOn and "ON" or "OFF")
	btnSpdToggle.BackgroundColor3 = Hub.Boost.SpeedOn and T.Success or T.BgCard

	btnStamToggle.Text = "[O] Inf Stamina: " .. (Hub.Boost.InfStamOn and "ON" or "OFF")
	btnStamToggle.BackgroundColor3 = Hub.Boost.InfStamOn and T.Success or T.BgCard

	btnBatToggle.Text = "[O] Inf Battery: " .. (Hub.Boost.InfBatOn and "ON" or "OFF")
	btnBatToggle.BackgroundColor3 = Hub.Boost.InfBatOn and T.Success or T.BgCard

	btnFearToggle.Text = "[O] Zero Fear: " .. (Hub.Boost.ZeroFearOn and "ON" or "OFF")
	btnFearToggle.BackgroundColor3 = Hub.Boost.ZeroFearOn and T.Success or T.BgCard

	btnVisToggle.Text = "[J] Clear Vision: " .. (Hub.Boost.ClearVisOn and "ON" or "OFF")
	btnVisToggle.BackgroundColor3 = Hub.Boost.ClearVisOn and T.Success or T.BgCard

	btnEscToggle.Text = "Esc Inv Guard: " .. (Hub.Boost.EscGuardOn and "ON" or "OFF")
	btnEscToggle.BackgroundColor3 = Hub.Boost.EscGuardOn and T.Success or T.BgCard
end

local function restoreBoostDefaults()
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if hum then hum.WalkSpeed = player:GetAttribute("WalkSpeed") or Hub.Defaults.WalkSpeed end
	player:SetAttribute("StaminaRegen", Hub.Defaults.StaminaRegen)
	player:SetAttribute("VisionEffective", 1)
end

function Hub.Boost.ToggleSpeed()
	Hub.Boost.SpeedOn = not Hub.Boost.SpeedOn
	if not Hub.Boost.SpeedOn then
		local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		if hum then hum.WalkSpeed = player:GetAttribute("WalkSpeed") or Hub.Defaults.WalkSpeed end
	end
	syncBoostButtons()
	Hub.Log("DETAILED", "BOOST", "Speed Boost: " .. (Hub.Boost.SpeedOn and "ON (" .. Hub.Config.WalkSpeed .. ")" or "OFF"))
end

function Hub.Boost.ToggleVitals()
	local nextVal = not (Hub.Boost.InfStamOn and Hub.Boost.InfBatOn and Hub.Boost.ZeroFearOn)
	Hub.Boost.InfStamOn = nextVal
	Hub.Boost.InfBatOn = nextVal
	Hub.Boost.ZeroFearOn = nextVal
	if not nextVal then player:SetAttribute("StaminaRegen", Hub.Defaults.StaminaRegen) end
	syncBoostButtons()
end

function Hub.Boost.ToggleVision()
	Hub.Boost.ClearVisOn = not Hub.Boost.ClearVisOn
	if not Hub.Boost.ClearVisOn then player:SetAttribute("VisionEffective", 1) end
	syncBoostButtons()
end

btnSpdToggle.MouseButton1Click:Connect(Hub.Boost.ToggleSpeed)
btnStamToggle.MouseButton1Click:Connect(function()
	Hub.Boost.InfStamOn = not Hub.Boost.InfStamOn
	if not Hub.Boost.InfStamOn then player:SetAttribute("StaminaRegen", Hub.Defaults.StaminaRegen) end
	syncBoostButtons()
end)
btnBatToggle.MouseButton1Click:Connect(function()
	Hub.Boost.InfBatOn = not Hub.Boost.InfBatOn
	syncBoostButtons()
end)
btnFearToggle.MouseButton1Click:Connect(function()
	Hub.Boost.ZeroFearOn = not Hub.Boost.ZeroFearOn
	syncBoostButtons()
end)
btnVisToggle.MouseButton1Click:Connect(Hub.Boost.ToggleVision)
btnEscToggle.MouseButton1Click:Connect(function()
	Hub.Boost.EscGuardOn = not Hub.Boost.EscGuardOn
	syncBoostButtons()
end)

table.insert(Hub.ResetCallbacks, function()
	Hub.Boost.SpeedOn = false
	Hub.Boost.InfStamOn = false
	Hub.Boost.InfBatOn = false
	Hub.Boost.ZeroFearOn = false
	Hub.Boost.ClearVisOn = false
	Hub.Boost.EscGuardOn = true
	restoreBoostDefaults()
	syncBoostButtons()
end)
table.insert(Hub.CleanupCallbacks, restoreBoostDefaults)

local fxTick = 0
local debuffCheckTick = 0
Hub.AddConn(RunService.Heartbeat:Connect(function(dt)
	if not Hub.Alive then return end

	-- Automatic Trance / Ashen / Lure movement lock while debuff is active.
	-- Reason ownership: BOOST owns only "Debuff"; collector owns "SafeHold".
	if Hub.Config.DebuffMoveLock then
		-- Sample the debuff scan at 10 Hz instead of every heartbeat. Keeping the
		-- previous lock state between samples avoids unlocking during the gap.
		debuffCheckTick += dt
		local pullActive = Hub.Runtime.LockReasons.Debuff
		if debuffCheckTick >= 0.1 then
			debuffCheckTick = 0
			pullActive = Hub.HasActivePullDebuff()
		end
		if pullActive then
			if not Hub.Runtime.LockReasons.Debuff then
				Hub.SetDebuffLock(true, "Debuff")
				Hub.Log("DETAILED", "DEBUFF", "Pull debuff (Trance/Ashen/Lure) detected—locked movement.")
			end
		elseif Hub.Runtime.LockReasons.Debuff then
			Hub.SetDebuffLock(false, "Debuff")
			Hub.Log("DETAILED", "DEBUFF", "Pull debuff cleared—released DEBUFF lock.")
		end
	elseif Hub.Runtime.LockReasons.Debuff then
		Hub.SetDebuffLock(false, "Debuff")
	end

	if Hub.Boost.SpeedOn and not Hub.Runtime.ActiveDebuffLock then
		local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		if hum then hum.WalkSpeed = Hub.Config.WalkSpeed end
	end
	if Hub.Boost.InfStamOn then
		local maxStam = player:GetAttribute("MaxStamina") or 100
		if player:GetAttribute("Stamina") ~= maxStam then player:SetAttribute("Stamina", maxStam) end
		if player:GetAttribute("StaminaRegen") ~= Hub.Config.StaminaRegen then
			player:SetAttribute("StaminaRegen", Hub.Config.StaminaRegen)
		end
	end
	if Hub.Boost.InfBatOn then
		local maxBat = player:GetAttribute("MaxBattery") or 115
		if player:GetAttribute("Battery") ~= maxBat then player:SetAttribute("Battery", maxBat) end
	end
	if Hub.Boost.ZeroFearOn then
		if player:GetAttribute("Fear") ~= 0 then player:SetAttribute("Fear", 0) end
	end
	if Hub.Boost.ClearVisOn then
		if player:GetAttribute("FogEnd") ~= 10000 then player:SetAttribute("FogEnd", 10000) end
		if player:GetAttribute("VisionEffective") ~= 2 then player:SetAttribute("VisionEffective", 2) end
		Lighting.FogEnd = 10000
		for _, fx in safeIpairs(Lighting:GetChildren()) do
			if fx:IsA("BlurEffect") or fx:IsA("ColorCorrectionEffect") then
				fx.Enabled = false
			end
		end
	end

	fxTick += dt
	if fxTick < 0.25 then return end
	fxTick = 0

	local char = player.Character
	local head = char and char:FindFirstChild("Head")
	local statusBar = head and head:FindFirstChild("StatusBar")
	local holder = statusBar and statusBar:FindFirstChild("Holder")
	if not holder then
		fxTitle.Text = "ACTIVE STATUS EFFECTS (0)"
		fxBody.Text = "None active"
		return
	end

	local lines = {}
	for _, child in safeIpairs(holder:GetChildren()) do
		if child:IsA("GuiObject") and child.Visible then
			local lbl = child:FindFirstChild("Label")
			local detail = (lbl and lbl:IsA("TextLabel") and lbl.Text ~= "") and (" (" .. lbl.Text .. ")") or ""
			table.insert(lines, "• " .. child.Name .. detail)
		end
	end
	fxTitle.Text = string.format("ACTIVE STATUS EFFECTS (%d)", #lines)
	fxBody.Text = (#lines > 0) and table.concat(lines, "\n") or "None active"
end))
end

-- ============================================================================
-- GUIDE TAB: THEMES & CUSTOMIZABLE KEYBINDS
-- ============================================================================
do
local guideScroll = Hub.TabScrolls.GUIDE

local themeCard = Instance.new("Frame", guideScroll)
themeCard.Size = UDim2.new(1, 0, 0, 118)
themeCard.BackgroundColor3 = T.BgCard
Hub.StyleCard(themeCard, 6, T.Border, "BgCard")

local themeLbl = Instance.new("TextLabel", themeCard)
themeLbl.Size = UDim2.new(1, -16, 0, 18)
themeLbl.Position = UDim2.new(0, 8, 0, 4)
themeLbl.BackgroundTransparency = 1
themeLbl.Text = "THEME CUSTOMIZER (PRESETS + RGB)"
themeLbl.TextColor3 = T.Accent
themeLbl.Font = Enum.Font.GothamBold
themeLbl.TextSize = 10
themeLbl.TextXAlignment = Enum.TextXAlignment.Left
trackLabel(themeLbl, "Accent")

local btnThemeDefault = Hub.MakeButton(themeCard, "Low-Glare Dark", T.BgInput, T.TextMain)
btnThemeDefault.Size = UDim2.new(0.48, -4, 0, 22)
btnThemeDefault.Position = UDim2.new(0, 8, 0, 24)
btnThemeDefault.TextSize = 10

local btnThemeNeon = Hub.MakeButton(themeCard, "Cyber Neon", T.BgInput, Color3.fromRGB(0, 255, 200))
btnThemeNeon.Size = UDim2.new(0.48, -4, 0, 22)
btnThemeNeon.Position = UDim2.new(0.52, 0, 0, 24)
btnThemeNeon.TextSize = 10

btnThemeDefault.MouseButton1Click:Connect(function()
	Hub.ApplyTheme("LowGlareDark")
end)

btnThemeNeon.MouseButton1Click:Connect(function()
	Hub.ApplyTheme("CyberNeon")
end)

local function makeRgbInput(yPos, placeholder, onParsed)
	local box = Instance.new("TextBox", themeCard)
	box.Size = UDim2.new(1, -16, 0, 20)
	box.Position = UDim2.new(0, 8, 0, yPos)
	box.BackgroundColor3 = T.BgInput
	box.PlaceholderText = placeholder
	box.Text = ""
	box.TextColor3 = T.TextMain
	box.Font = Enum.Font.Code
	box.TextSize = 10
	box.ClearTextOnFocus = false
	Hub.StyleCard(box, 5, T.Border, "BgInput")
	table.insert(R.Inputs, box)

	box.FocusLost:Connect(function()
		local r, g, b = box.Text:match("^%s*(%d+)%s*,%s*(%d+)%s*,%s*(%d+)%s*$")
		r, g, b = tonumber(r), tonumber(g), tonumber(b)
		if r and g and b then
			local col = Color3.fromRGB(math.clamp(r, 0, 255), math.clamp(g, 0, 255), math.clamp(b, 0, 255))
			onParsed(col, r, g, b)
			Hub.ApplyTheme("Custom")
		end
	end)
	return box
end

makeRgbInput(50, "Accent RGB (e.g. 99, 132, 255)", function(col, r, g, b)
	T.Accent = col
	T.AccentSoft = Color3.fromRGB(math.clamp(r * 0.35, 0, 255), math.clamp(g * 0.35, 0, 255), math.clamp(b * 0.35, 0, 255))
end)

makeRgbInput(74, "BgMain RGB (e.g. 19, 21, 27)", function(col)
	T.BgMain = col
end)

makeRgbInput(96, "TextMain RGB (e.g. 238, 241, 248)", function(col)
	T.TextMain = col
end)

local bindCard = Instance.new("Frame", guideScroll)
bindCard.Size = UDim2.new(1, 0, 0, 0)
bindCard.AutomaticSize = Enum.AutomaticSize.Y
bindCard.BackgroundColor3 = T.BgCard
Hub.StyleCard(bindCard, 6, T.Border, "BgCard")

local bindLayout = Instance.new("UIListLayout", bindCard)
bindLayout.Padding = UDim.new(0, 4)

local bindPad = Instance.new("UIPadding", bindCard)
bindPad.PaddingTop = UDim.new(0, 6)
bindPad.PaddingBottom = UDim.new(0, 6)
bindPad.PaddingLeft = UDim.new(0, 8)
bindPad.PaddingRight = UDim.new(0, 8)

local bindTitle = Instance.new("TextLabel", bindCard)
bindTitle.Size = UDim2.new(1, 0, 0, 18)
bindTitle.BackgroundTransparency = 1
bindTitle.Text = "CUSTOMIZABLE KEYBINDS (CLICK TO REBIND)"
bindTitle.TextColor3 = T.Accent
bindTitle.Font = Enum.Font.GothamBold
bindTitle.TextSize = 10
bindTitle.TextXAlignment = Enum.TextXAlignment.Left
trackLabel(bindTitle, "Accent")

local listeningBindName = nil
local bindButtons = {}

local bindOrder = {
	{"ToggleMenu", "Toggle Hub UI"},
	{"EntityESP", "Cycle Entity ESP"},
	{"Shield", "Toggle Shield"},
	{"ButtonESP", "Toggle Button ESP"},
	{"AutoButtons", "Safe Auto-Buttons"},
	{"Radar", "Toggle Entity Radar"},
	{"ItemGrab", "Safe Item Grab"},
	{"AutoDig", "Memory Auto-Dig"},
	{"CatQuest", "Cat Quest Cycle"},
	{"AntiAfk", "Toggle Anti-AFK"},
	{"SpeedBoost", "Speed Boost"},
	{"Vitals", "Vitals (Stam/Bat/Fear)"},
	{"Vision", "Clear Vision"},
	{"Shutdown", "Shutdown Hub"},
}

for _, pair in safeIpairs(bindOrder) do
	local bindKey, labelStr = pair[1], pair[2]
	local row = Instance.new("Frame", bindCard)
	row.Size = UDim2.new(1, 0, 0, 22)
	row.BackgroundTransparency = 1

	local lbl = Instance.new("TextLabel", row)
	lbl.Size = UDim2.new(1, -92, 1, 0)
	lbl.BackgroundTransparency = 1
	lbl.Text = labelStr
	lbl.TextColor3 = T.TextSub
	lbl.Font = Enum.Font.GothamMedium
	lbl.TextSize = 10
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	trackLabel(lbl, "TextSub")

	local btn = Hub.MakeButton(row, tostring(Hub.Keybinds[bindKey].Name), T.BgInput, T.TextMain)
	btn.Size = UDim2.new(0, 86, 1, 0)
	btn.Position = UDim2.new(1, -86, 0, 0)
	btn.TextSize = 9
	bindButtons[bindKey] = btn

	btn.MouseButton1Click:Connect(function()
		listeningBindName = bindKey
		btn.Text = "Press key..."
		btn.BackgroundColor3 = T.Warning
		Hub.Log("DETAILED", "BINDS", "Listening for new key for " .. labelStr)
	end)
end

-- Refreshes a tab's dynamic lists only when that tab becomes visible again,
-- since background refresh loops now pause while their tab is off screen.
Hub.OnTabSelected = function(tabName)
	if not Hub.IsTabOnScreen(tabName) then return end
	if tabName == "ROUND" then
		if Hub.RefreshVendingUI then pcall(Hub.RefreshVendingUI) end
		if Hub.RefreshShopUI then pcall(Hub.RefreshShopUI) end
	elseif tabName == "ITEMS" then
		if Hub.Items and Hub.Items.RefreshUI then pcall(Hub.Items.RefreshUI) end
	elseif tabName == "PLAYERS" then
		if Hub.RefreshPlayerList then pcall(Hub.RefreshPlayerList) end
	end
end

Hub.AddConn(UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if not Hub.Alive then return end

	if listeningBindName then
		if input.UserInputType == Enum.UserInputType.Keyboard then
			local key = input.KeyCode
			Hub.Keybinds[listeningBindName] = key
			local btn = bindButtons[listeningBindName]
			if btn then
				btn.Text = tostring(key.Name)
				btn.BackgroundColor3 = T.BgInput
			end
			Hub.Log("BASIC", "BINDS", string.format("Bound %s -> %s", listeningBindName, key.Name))
			listeningBindName = nil
			Hub.SaveConfig()
		end
		return
	end

	if input.KeyCode == Enum.KeyCode.Escape and Hub.Boost and Hub.Boost.EscGuardOn then
		task.defer(function()
			if not Hub.Alive or not (Hub.Boost and Hub.Boost.EscGuardOn) then return end
			local newGui = playerGui:FindFirstChild("NewGuiV2")
			local inv = newGui and newGui:FindFirstChild("InventoryFrame", true)
			if inv and inv:IsA("GuiObject") then
				pcall(function() inv.Visible = false end)
			end
		end)
		return
	end

	if gameProcessed or UserInputService:GetFocusedTextBox() then return end

	local kc = input.KeyCode
	if kc == Hub.Keybinds.ToggleMenu then
		main.Visible = not main.Visible
		if main.Visible then
			if Hub.RefreshConsoleLines then pcall(Hub.RefreshConsoleLines) end
			if Hub.OnTabSelected and Hub.ActiveTabName then pcall(Hub.OnTabSelected, Hub.ActiveTabName) end
		end
	elseif kc == Hub.Keybinds.EntityESP then
		Hub.Round.CycleEntityESP()
	elseif kc == Hub.Keybinds.Shield then
		Hub.Round.ToggleShield()
	elseif kc == Hub.Keybinds.ButtonESP then
		Hub.Round.ToggleButtonESP()
	elseif kc == Hub.Keybinds.AutoButtons then
		Hub.Round.ToggleAutoButtons()
	elseif kc == Hub.Keybinds.Radar then
		Hub.Round.ToggleRadar()
	elseif kc == Hub.Keybinds.ItemGrab then
		Hub.Items.ToggleCollect()
	elseif kc == Hub.Keybinds.AutoDig then
		Hub.Lobby.ToggleAutoDig()
	elseif kc == Hub.Keybinds.CatQuest then
		Hub.Lobby.ToggleAutoCat()
	elseif kc == Hub.Keybinds.AntiAfk then
		Hub.Lobby.ToggleAntiAfk()
	elseif kc == Hub.Keybinds.SpeedBoost then
		Hub.Boost.ToggleSpeed()
	elseif kc == Hub.Keybinds.Vitals then
		Hub.Boost.ToggleVitals()
	elseif kc == Hub.Keybinds.Vision then
		Hub.Boost.ToggleVision()
	elseif kc == Hub.Keybinds.Shutdown then
		Hub.Shutdown()
	end
end))

Hub.Log("BASIC", "SYSTEM", "Master Dev Hub v2.0 (v10.1 Fixed) initialized successfully.")
end