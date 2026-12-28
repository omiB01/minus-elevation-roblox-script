-- ============================================================================
-- MASTER DEV HUB v2.0 | PART 1 OF 7: CORE_ENGINE_AND_CONSOLE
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
local TextChatService = game:GetService("TextChatService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
local StarterGui = game:GetService("StarterGui")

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
		DigDelay = 0.85,
	},
	Config = {
		WalkSpeed = 36,
		StaminaRegen = 15,
		SafeRadius = 20,
		DigDelay = 0.85,
	},

	-- Default Customizable Keybinds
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
	camera.CameraType = Enum.CameraType.Custom
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if hum then camera.CameraSubject = hum end
	if savedCF then camera.CFrame = savedCF end
end

function Hub.UnfreezeCharacter(char)
	if not char then return end
	local root = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	if root then
		root.Anchored = false
		root.AssemblyLinearVelocity = Vector3.zero
	end
	if hum then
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
	if not (char and root) then return end
	Hub.UnfreezeCharacter(char)
	char:PivotTo(targetCF)
	task.wait(0.12)
	Hub.UnfreezeCharacter(char)
	char:PivotTo(targetCF)
end

function Hub.SmoothTeleport(char, targetCF, duration)
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not (char and root) then return end

	duration = duration or 0.35
	Hub.UnfreezeCharacter(char)
	root.Anchored = true

	local cfVal = Instance.new("CFrameValue")
	cfVal.Value = char:GetPivot()

	local conn = cfVal.Changed:Connect(function(newCF)
		if char and char.Parent then
			char:PivotTo(newCF)
		end
	end)

	local tweenInfo = TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local tween = TweenService:Create(cfVal, tweenInfo, {Value = targetCF})

	tween:Play()
	tween.Completed:Wait()

	conn:Disconnect()
	cfVal:Destroy()

	root.Anchored = false
	Hub.UnfreezeCharacter(char)
	char:PivotTo(targetCF)
end

-- Event-Driven Workspace Cache
Hub.Cache = {
	Prompts = {},
	Entities = {},
}

local function trackDescendant(obj)
	if not Hub.Alive or not obj then return end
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
	for _, obj in safeIpairs(Workspace:GetDescendants()) do
		trackDescendant(obj)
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
		if typeof(fireproximityprompt) == "function" then
			pcall(fireproximityprompt, prompt)
		else
			prompt:InputHoldBegin()
			task.wait(0.05)
			prompt:InputHoldEnd()
		end
		return true
	end

	prompt:InputHoldBegin()
	local held = 0
	local targetDur = prompt.HoldDuration + 0.05
	while held < targetDur and Hub.Alive do
		if abortCheckFn and abortCheckFn() then
			prompt:InputHoldEnd()
			return false
		end
		task.wait(0.05)
		held += 0.05
	end
	prompt:InputHoldEnd()
	return true
end

function Hub.IsPositionSafe(checkPos, ignoreObj)
	local entities = Workspace:FindFirstChild("Entities")
	if not entities then return true end
	local radius = Hub.Config.SafeRadius or 20

	for _, ent in safeIpairs(entities:GetChildren()) do
		local eye = ent:IsA("Model") and (ent:FindFirstChild("Head") or ent.PrimaryPart or ent:FindFirstChild("HumanoidRootPart")) or ent
		if eye and eye:IsA("BasePart") then
			local toPos = checkPos - eye.Position
			if toPos.Magnitude <= radius then
				local params = RaycastParams.new()
				params.FilterType = Enum.RaycastFilterType.Exclude
				params.FilterDescendantsInstances = {ent, player.Character, ignoreObj}
				local hit = Workspace:Raycast(eye.Position, toPos, params)
				if not hit or not hit.Instance.CanCollide then
					return false
				end
			end
		end
	end
	return true
end

function Hub.ResetAllStats()
	for k, v in pairs(Hub.Defaults) do
		Hub.Config[k] = v
	end
	for _, resetFn in safeIpairs(Hub.ResetCallbacks) do
		pcall(resetFn)
	end
	Hub.Log("BASIC", "SYSTEM", "All stats & modifiers reset to game defaults.")
end

local CONFIG_FILE = "MasterDevHubV2_Config.json"

function Hub.SaveConfig()
	if typeof(writefile) ~= "function" then return end
	local saveData = {
		Config = Hub.Config,
		Keybinds = {},
		ThemePreset = Hub.ThemePreset,
		Theme = {
			BgMain = colorToTbl(Hub.Theme.BgMain),
			BgHeader = colorToTbl(Hub.Theme.BgHeader),
			BgCard = colorToTbl(Hub.Theme.BgCard),
			BgInput = colorToTbl(Hub.Theme.BgInput),
			BgConsole = colorToTbl(Hub.Theme.BgConsole),
			Border = colorToTbl(Hub.Theme.Border),
			Accent = colorToTbl(Hub.Theme.Accent),
			AccentSoft = colorToTbl(Hub.Theme.AccentSoft),
			TextMain = colorToTbl(Hub.Theme.TextMain),
			TextSub = colorToTbl(Hub.Theme.TextSub),
		},
	}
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
				if Hub.Config[k] ~= nil then
					Hub.Config[k] = v
				end
			end
		end
		if decoded.Keybinds then
			for name, keyName in pairs(decoded.Keybinds) do
				if Enum.KeyCode[keyName] then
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

function Hub.Shutdown()
	if not Hub.Alive then return end
	Hub.SaveConfig()
	Hub.Alive = false
	Hub.LobbyLock = nil
	if Hub.Lobby then
		Hub.Lobby.AutoDigOn = false
		Hub.Lobby.AutoCatOn = false
	end
	if Hub.Round then
		Hub.Round.AutoButtonsOn = false
		Hub.Round.VendingEspOn = false
	end
	if Hub.Items then
		Hub.Items.Collecting = false
	end

	for _, fn in safeIpairs(Hub.CleanupCallbacks) do
		pcall(fn)
	end
	for _, conn in safeIpairs(Hub.Connections) do
		if conn and conn.Connected then conn:Disconnect() end
	end
	table.clear(Hub.Connections)

	for key, hl in pairs(Hub.Highlights) do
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
-- MASTER DEV HUB v2.0 | PART 2A: UI_SHELL_AND_THEME_REGISTRY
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
		TextMain = Color3.fromRGB(238, 241, 248),
		TextSub = Color3.fromRGB(155, 164, 184),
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
		TextMain = Color3.fromRGB(225, 255, 248),
		TextSub = Color3.fromRGB(125, 210, 195),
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
	box.PlaceholderText = tostring(Hub.Defaults[configKey])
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
		local def = Hub.Defaults[configKey]
		Hub.Config[configKey] = def
		box.Text = tostring(def)
		Hub.Log("DETAILED", "CONFIG", string.format("%s reset to default (%s)", labelText, tostring(def)))
		if onChanged then pcall(onChanged, def) end
		Hub.SaveConfig()
	end)

	table.insert(Hub.ResetCallbacks, function()
		box.Text = tostring(Hub.Defaults[configKey])
	end)
	return row, box
end

local main = Instance.new("Frame", gui)
main.Name = "MainWindow"
main.Size = UDim2.new(0, 490, 0, 430)
main.Position = UDim2.new(0.5, -245, 0.5, -215)
main.BackgroundColor3 = T.BgMain
main.Active = true
main.Draggable = true
Hub.StyleCard(main, 10, T.Border, "BgMain")
Hub.MainWindow = main

local header = Instance.new("Frame", main)
header.Size = UDim2.new(1, 0, 0, 36)
header.BackgroundColor3 = T.BgHeader
Hub.StyleCard(header, 10, T.Border, "BgHeader")

local titleLbl = Instance.new("TextLabel", header)
titleLbl.Size = UDim2.new(1, -210, 1, 0)
titleLbl.Position = UDim2.new(0, 12, 0, 0)
titleLbl.BackgroundTransparency = 1
titleLbl.Text = "MASTER DEV HUB v2.0"
titleLbl.TextColor3 = T.TextMain
titleLbl.Font = Enum.Font.GothamBold
titleLbl.TextSize = 12
titleLbl.TextXAlignment = Enum.TextXAlignment.Left
trackLabel(titleLbl, "TextMain")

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
tabBar.Position = UDim2.new(0, 10, 0, 42)
tabBar.BackgroundTransparency = 1

local tabLayout = Instance.new("UIListLayout", tabBar)
tabLayout.FillDirection = Enum.FillDirection.Horizontal
tabLayout.Padding = UDim.new(0, 4)

local dockedHost = Instance.new("Frame", main)
dockedHost.Size = UDim2.new(1, -20, 0, 224)
dockedHost.Position = UDim2.new(0, 10, 0, 76)
dockedHost.BackgroundColor3 = T.BgHeader
Hub.StyleCard(dockedHost, 8, T.Border, "BgHeader")

-- ============================================================================
-- MASTER DEV HUB v2.0 | PART 2B: TAB_SWITCHER_AND_CONSOLE
-- ============================================================================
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
	scroll.ScrollBarThickness = 4
	scroll.ScrollBarImageColor3 = T.Accent
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y

	local list = Instance.new("UIListLayout", scroll)
	list.Padding = UDim.new(0, 6)
	list.SortOrder = Enum.SortOrder.LayoutOrder

	local tabData = {
		Container = container,
		Scroll = scroll,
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
			floatWin.Size = UDim2.new(0, 340, 0, 260)
			floatWin.Position = UDim2.new(0.5, 255, 0.5, -130)
			floatWin.BackgroundColor3 = T.BgMain
			floatWin.Active = true
			floatWin.Draggable = true
			Hub.StyleCard(floatWin, 9, T.Accent, "BgMain")

			container.Parent = floatWin
			container.Visible = true
			tabData.FloatWin = floatWin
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
consoleDock.Size = UDim2.new(1, -20, 0, 118)
consoleDock.Position = UDim2.new(0, 10, 0, 306)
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
cTitle.Size = UDim2.new(0, 96, 1, 0)
cTitle.BackgroundTransparency = 1
cTitle.Text = "LIVE CONSOLE"
cTitle.TextColor3 = T.TextSub
cTitle.Font = Enum.Font.GothamBold
cTitle.TextSize = 10
cTitle.TextXAlignment = Enum.TextXAlignment.Left
trackLabel(cTitle, "TextSub")

local btnAutoScroll = Hub.MakeButton(cHeader, "SCROLL: ON", T.AccentSoft, T.TextMain)
btnAutoScroll.Size = UDim2.new(0, 74, 0, 20)
btnAutoScroll.Position = UDim2.new(1, -296, 0.5, -10)
btnAutoScroll.TextSize = 9

local btnVerbosity = Hub.MakeButton(cHeader, "LOG: DETAILED", T.BgCard, T.Accent)
btnVerbosity.Size = UDim2.new(0, 96, 0, 20)
btnVerbosity.Position = UDim2.new(1, -218, 0.5, -10)
btnVerbosity.TextSize = 9

local btnClearLog = Hub.MakeButton(cHeader, "CLEAR", T.BgCard, T.TextSub)
btnClearLog.Size = UDim2.new(0, 48, 0, 20)
btnClearLog.Position = UDim2.new(1, -118, 0.5, -10)
btnClearLog.TextSize = 9

local btnPopConsole = Hub.MakeButton(cHeader, "POP OUT", T.BgCard, T.TextSub)
btnPopConsole.Size = UDim2.new(0, 64, 0, 20)
btnPopConsole.Position = UDim2.new(1, -66, 0.5, -10)
btnPopConsole.TextSize = 9

local cScroll = Instance.new("ScrollingFrame", consoleInner)
cScroll.Size = UDim2.new(1, -12, 1, -30)
cScroll.Position = UDim2.new(0, 6, 0, 27)
cScroll.BackgroundTransparency = 1
cScroll.BorderSizePixel = 0
cScroll.ScrollBarThickness = 4
cScroll.ScrollBarImageColor3 = T.Border
cScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y

local cList = Instance.new("UIListLayout", cScroll)
cList.Padding = UDim.new(0, 2)

local function rebuildConsoleLines()
	for _, ch in safeIpairs(cScroll:GetChildren()) do
		if ch:IsA("TextLabel") then ch:Destroy() end
	end
	local currentRank = LEVEL_RANK[Hub.Verbosity] or 2
	for _, entry in safeIpairs(Hub.LogHistory) do
		if (LEVEL_RANK[entry.level] or 2) <= currentRank then
			local l = Instance.new("TextLabel", cScroll)
			l.Size = UDim2.new(1, -6, 0, 14)
			l.AutomaticSize = Enum.AutomaticSize.Y
			l.BackgroundTransparency = 1
			l.Font = Enum.Font.Code
			l.TextSize = 10
			l.TextWrapped = true
			l.TextXAlignment = Enum.TextXAlignment.Left
			l.Text = entry.text
			l.TextColor3 = (entry.level == "ERROR") and Color3.fromRGB(255, 110, 115)
				or (entry.level == "BASIC") and Color3.fromRGB(130, 235, 175)
				or (entry.level == "DEBUG") and T.TextMuted
				or T.TextSub
		end
	end
	if Hub.AutoScroll then
		cScroll.CanvasPosition = Vector2.new(0, 99999)
	end
end

Hub.OnLogAdded = rebuildConsoleLines

btnAutoScroll.MouseButton1Click:Connect(function()
	Hub.AutoScroll = not Hub.AutoScroll
	btnAutoScroll.Text = "SCROLL: " .. (Hub.AutoScroll and "ON" or "OFF")
	btnAutoScroll.BackgroundColor3 = Hub.AutoScroll and T.AccentSoft or T.BgCard
	if Hub.AutoScroll then
		cScroll.CanvasPosition = Vector2.new(0, 99999)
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

local isConsolePopped = false
local consoleFloat = nil
btnPopConsole.MouseButton1Click:Connect(function()
	if not isConsolePopped then
		isConsolePopped = true
		btnPopConsole.Text = "DOCK"
		btnPopConsole.BackgroundColor3 = T.AccentSoft

		consoleFloat = Instance.new("Frame", gui)
		consoleFloat.Name = "FloatConsole"
		consoleFloat.Size = UDim2.new(0, 440, 0, 220)
		consoleFloat.Position = UDim2.new(0.5, -220, 1, -240)
		consoleFloat.BackgroundColor3 = T.BgConsole
		consoleFloat.Active = true
		consoleFloat.Draggable = true
		Hub.StyleCard(consoleFloat, 9, T.Accent, "BgConsole")

		consoleInner.Parent = consoleFloat
	else
		isConsolePopped = false
		btnPopConsole.Text = "POP OUT"
		btnPopConsole.BackgroundColor3 = T.BgCard

		consoleInner.Parent = consoleDock
		if consoleFloat then
			consoleFloat:Destroy()
			consoleFloat = nil
		end
	end
end)

-- ============================================================================
-- MASTER DEV HUB v2.0 | PART 3A: ROUND_UI_AND_TOGGLES
-- ============================================================================
local roundScroll = Hub.TabScrolls.ROUND
Hub.Round = {
	EspMode = "OFF",
	ShieldOn = false,
	ButtonEspOn = false,
	AutoButtonsOn = false,
	RadarVisible = true,
	VendingEspOn = false,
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

Hub.CreateNumberControl(roundScroll, "Shield / LoS Safe Radius (studs)", "SafeRadius", 5, 100)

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
radarList.ScrollBarThickness = 3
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

-- ============================================================================
-- MASTER DEV HUB v2.0 | PART 3B: ROUND_LOGIC_RADAR_AND_VENDING_MACHINES
-- ============================================================================
local function checkEntityLoS(ent, char, root)
	if not (ent and char and root) then return false end
	local eye = ent:IsA("Model") and (ent:FindFirstChild("Head") or ent.PrimaryPart or ent:FindFirstChild("HumanoidRootPart")) or ent
	if not (eye and eye:IsA("BasePart")) then return false end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = {ent, char}
	local hit = Workspace:Raycast(eye.Position, root.Position - eye.Position, params)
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

local vendListLayout = Instance.new("UIListLayout", vendList)
vendListLayout.Padding = UDim.new(0, 4)

local vendPadBottom = Instance.new("UIPadding", vendCard)
vendPadBottom.PaddingBottom = UDim.new(0, 6)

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
	Hub.Log("DETAILED", "Vending", "Vending Machine Highlight: " .. (Hub.Round.VendingEspOn and "ON" or "OFF"))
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

local function getVendingFrontCFrame(prompt, machineModel, anchorPart)
	local baseCF = nil
	if anchorPart and anchorPart:IsA("BasePart") then
		baseCF = anchorPart.CFrame
	elseif machineModel and machineModel:IsA("Model") then
		baseCF = machineModel:GetPivot()
	elseif prompt.Parent and prompt.Parent:IsA("BasePart") then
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
	if posClear then
		return cfPosLook
	end

	local cfNegLook, negClear = candidateCF(-baseCF.LookVector)
	if negClear then
		return cfNegLook
	end

	return cfPosLook
end

local function scanVendingMachines()
	local found = {}
	local seenPrompts = {}
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")

	local snackFolder = Workspace:FindFirstChild("Map") and Workspace.Map:FindFirstChild("SnackMachines")
	local searchRoots = {}
	if snackFolder then
		table.insert(searchRoots, snackFolder)
	else
		table.insert(searchRoots, Workspace)
	end

	for _, sRoot in safeIpairs(searchRoots) do
		for _, desc in safeIpairs(sRoot:GetDescendants()) do
			if desc:IsA("ProximityPrompt") and not seenPrompts[desc] then
				local pNameLower = string.lower(desc.Name)
				local pathLower = string.lower(desc:GetFullName() .. " " .. tostring(desc.ObjectText) .. " " .. tostring(desc.ActionText))
				if string.find(pNameLower, "vending") or string.find(pathLower, "snackmachine") or string.find(pathLower, "vending") then
					seenPrompts[desc] = true
					local machineModel = desc:FindFirstAncestorWhichIsA("Model")
					if machineModel == Workspace.Map or machineModel == snackFolder then
						machineModel = nil
					end
					local anchorPart = (desc.Parent and desc.Parent:IsA("BasePart")) and desc.Parent
						or (machineModel and (machineModel:FindFirstChild("Dispense") or machineModel.PrimaryPart or machineModel:FindFirstChildWhichIsA("BasePart")))
						or nil

					local frontCF = getVendingFrontCFrame(desc, machineModel, anchorPart)
					local colorLabel = machineModel and machineModel.Name or (anchorPart and anchorPart.Name or "Machine")
					local itemName, costText = parseVendingPrompt(desc)
					local dist = (root and frontCF) and math.floor((frontCF.Position - root.Position).Magnitude) or 9999

					table.insert(found, {
						prompt = desc,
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
	end

	table.sort(found, function(a, b)
		if a.itemName == b.itemName then
			return a.dist < b.dist
		end
		return a.itemName < b.itemName
	end)

	return found
end

local function refreshVendingUI()
	for _, ch in safeIpairs(vendList:GetChildren()) do
		if ch:IsA("Frame") then ch:Destroy() end
	end

	local machines = scanVendingMachines()
	syncVendingHighlights(machines)
	vendHdr.Text = string.format("VENDING MACHINES — Found: %d", #machines)

	if #machines == 0 then
		local emptyLbl = Instance.new("TextLabel", vendList)
		emptyLbl.Size = UDim2.new(1, 0, 0, 20)
		emptyLbl.BackgroundTransparency = 1
		emptyLbl.Text = "No vending machines on current map."
		emptyLbl.TextColor3 = T.TextMuted
		emptyLbl.Font = Enum.Font.Code
		emptyLbl.TextSize = 9
		emptyLbl.TextXAlignment = Enum.TextXAlignment.Left
		return
	end

	for _, m in safeIpairs(machines) do
		local row = Instance.new("Frame", vendList)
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
			if not Hub.IsCharacterAlive(char) then
				Hub.Log("ERROR", "Vending", "Character is not alive.")
				return
			end
			local latestCF = getVendingFrontCFrame(m.prompt, m.model, m.anchor) or m.frontCF
			if latestCF then
				Hub.SafeTeleport(char, latestCF)
				Hub.Log("DETAILED", "Vending", string.format("Teleported in front of [%s] %s (%s)", m.colorLabel, m.itemName, m.costText))
			else
				Hub.Log("ERROR", "Vending", "Could not compute front position for " .. tostring(m.itemName))
			end
		end)
	end
end

Hub.RefreshVendingUI = refreshVendingUI
btnRefreshVend.MouseButton1Click:Connect(refreshVendingUI)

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

			local function getSafeRetreatCF()
				if startCF and Hub.IsPositionSafe(startCF.Position, nil) then
					return startCF
				end
				for i = #visitedSafeCFs, 1, -1 do
					if Hub.IsPositionSafe(visitedSafeCFs[i].Position, nil) then
						return visitedSafeCFs[i]
					end
				end
				return startCF
			end

			while Hub.Alive and Hub.Round.AutoButtonsOn do
				char = player.Character
				if not Hub.IsCharacterAlive(char) then
					break
				end
				root = char.HumanoidRootPart

				local buttonsFolder = Workspace:FindFirstChild("Buttons")
				local allButtons = {}
				for obj in pairs(Hub.Cache.Prompts) do
					if obj and obj.Parent and obj.Enabled and (not buttonsFolder or obj:IsDescendantOf(buttonsFolder)) then
						local p = obj.Parent
						if p and p:IsA("BasePart") then
							table.insert(allButtons, {
								prompt = obj,
								part = p,
								dist = (p.Position - root.Position).Magnitude,
							})
						end
					end
				end

				if #allButtons == 0 then
					allPressed = true
					break
				end

				table.sort(allButtons, function(a, b)
					return a.dist < b.dist
				end)

				local safeBtn = nil
				for _, entry in safeIpairs(allButtons) do
					if Hub.IsPositionSafe(entry.part.Position + Vector3.new(0, 3, 0), entry.part) then
						safeBtn = entry
						break
					end
				end

				if not safeBtn then
					Hub.Log("DETAILED", "AutoButtons", "Entity guarding button(s)—retreating to safe spot & waiting...")
					Hub.SafeTeleport(char, getSafeRetreatCF())
					Hub.RestoreCamera(nil)
					task.wait(1.5)
					continue
				end

				Hub.Log("DETAILED", "AutoButtons", "Pressing button: " .. safeBtn.part.Name)
				local standPos = safeBtn.part.Position + Vector3.new(0, 3, 0)
				local targetCF = CFrame.new(standPos)

				camera.CameraType = Enum.CameraType.Scriptable
				Hub.SafeTeleport(char, targetCF)
				camera.CFrame = CFrame.lookAt(standPos + Vector3.new(0, 2, 0.05), safeBtn.part.Position)
				table.insert(visitedSafeCFs, targetCF)
				task.wait(0.18)

				if not Hub.IsPositionSafe(standPos, safeBtn.part) then
					Hub.Log("DETAILED", "AutoButtons", "Entity approached mid-teleport—aborting & retreating!")
					Hub.SafeTeleport(char, getSafeRetreatCF())
					Hub.RestoreCamera(nil)
					task.wait(1.2)
					continue
				end

				local triggered = Hub.TriggerPrompt(safeBtn.prompt, function()
					if not Hub.Round.AutoButtonsOn or not Hub.IsCharacterAlive(char) then
						return true
					end
					if not Hub.IsPositionSafe(standPos, safeBtn.part) then
						Hub.Log("DETAILED", "AutoButtons", "Entity entered LoS during hold—retreating!")
						Hub.SafeTeleport(char, getSafeRetreatCF())
						Hub.RestoreCamera(nil)
						return true
					end
					return false
				end)

				if not triggered then
					task.wait(0.5)
					continue
				end
				task.wait(0.3)
			end

			if allPressed and Hub.Alive and Hub.Round.AutoButtonsOn then
				char = player.Character
				root = char and char:FindFirstChild("HumanoidRootPart")
				if root and Hub.IsCharacterAlive(char) and not Hub.IsPositionSafe(startCF.Position, nil) then
					Hub.Log("BASIC", "AutoButtons", "All buttons pressed! Threat near original spot—holding at safe spot until clear...")
					Hub.RestoreCamera(nil)
					while Hub.Alive and Hub.Round.AutoButtonsOn and Hub.IsCharacterAlive(char) do
						if Hub.IsPositionSafe(startCF.Position, nil) then
							Hub.Log("BASIC", "AutoButtons", "Original spot is now clear! Returning...")
							break
						end
						local holdCF = getSafeRetreatCF()
						if holdCF and (root.Position - holdCF.Position).Magnitude > 6 then
							Hub.SafeTeleport(char, holdCF)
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
				Hub.SafeTeleport(char, getSafeRetreatCF())
			end
			Hub.RestoreCamera(startCamCF)
		end)
	end
end

btnEntESP.MouseButton1Click:Connect(Hub.Round.CycleEntityESP)
btnShield.MouseButton1Click:Connect(Hub.Round.ToggleShield)
btnBtnESP.MouseButton1Click:Connect(Hub.Round.ToggleButtonESP)
btnAutoBtn.MouseButton1Click:Connect(Hub.Round.ToggleAutoButtons)

local radarThrottle = 0
local vendThrottle = 0
Hub.AddConn(RunService.Heartbeat:Connect(function(dt)
	if not Hub.Alive then return end
	local entitiesFolder = Workspace:FindFirstChild("Entities")
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")

	if Hub.Round.ShieldOn and entitiesFolder and root then
		local pushRadius = Hub.Config.SafeRadius or 20
		for _, ent in safeIpairs(entitiesFolder:GetChildren()) do
			local entRoot = ent:IsA("Model") and (ent:FindFirstChild("HumanoidRootPart") or ent.PrimaryPart) or ent
			if entRoot and entRoot:IsA("BasePart") then
				local diff = root.Position - entRoot.Position
				local mag = diff.Magnitude
				if mag > 0.1 and mag <= pushRadius then
					local pushDir = Vector3.new(diff.X, 0, diff.Z)
					if pushDir.Magnitude > 0.01 then
						root.AssemblyLinearVelocity = (pushDir.Unit * 40) + Vector3.new(0, root.AssemblyLinearVelocity.Y, 0)
					end
				end
			end
		end
	end

	vendThrottle += dt
	if vendThrottle >= 3.0 then
		vendThrottle = 0
		pcall(refreshVendingUI)
	end

	radarThrottle += dt
	if radarThrottle < 0.2 then return end
	radarThrottle = 0

	local activeEnts = entitiesFolder and entitiesFolder:GetChildren() or {}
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

		if Hub.Round.RadarVisible then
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

	for ent, row in pairs(radarRows) do
		if not seen[ent] then
			row:Destroy()
			radarRows[ent] = nil
		end
	end

	local btnFolder = Workspace:FindFirstChild("Buttons")
	if btnFolder then
		for _, obj in safeIpairs(btnFolder:GetDescendants()) do
			if obj:IsA("ProximityPrompt") and obj.Parent and obj.Parent:IsA("BasePart") then
				local bhl = obj.Parent:FindFirstChild("HubButtonHL")
				if Hub.Round.ButtonEspOn and obj.Enabled then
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

table.insert(Hub.CleanupCallbacks, function()
	for _, d in safeIpairs(Workspace:GetDescendants()) do
		if d.Name == "HubEntityHL" or d.Name == "HubEntityBB" or d.Name == "HubButtonHL" or d.Name == "HubVendingHL" then
			d:Destroy()
		end
	end
end)

-- ============================================================================
-- MASTER DEV HUB v2.0 | PART 4A: ITEMS_UI_AND_HIGHLIGHTS
-- ============================================================================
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
						table.insert(found, {model = model, name = model.Name, prompt = prompt, part = part})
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

-- ============================================================================
-- MASTER DEV HUB v2.0 | PART 4B: ITEMS_GRAB_LOOP_AND_REFRESH
-- ============================================================================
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

local function getSafeReturnCF(startCF)
	if startCF and Hub.IsPositionSafe(startCF.Position, nil) then return startCF end
	for i = #visitedSafeCFrames, 1, -1 do
		if Hub.IsPositionSafe(visitedSafeCFrames[i].Position, nil) then
			return visitedSafeCFrames[i]
		end
	end
	return startCF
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

			while Hub.Alive and Hub.Items.Collecting do
				char = player.Character
				root = char and char:FindFirstChild("HumanoidRootPart")
				if not root then break end

				local rawItems = getMapItems()
				local candidates = {}

				for _, entry in safeIpairs(rawItems) do
					if Hub.Items.FilterMode == "ALL" or Hub.Items.SelectedTypes[entry.name] then
						local dist = (entry.part.Position - root.Position).Magnitude
						table.insert(candidates, {
							model = entry.model,
							name = entry.name,
							prompt = entry.prompt,
							part = entry.part,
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
					if Hub.IsPositionSafe(entry.part.Position + Vector3.new(0, 3, 0), entry.model) then
						safeTarget = entry
						break
					end
				end

				if not safeTarget then
					Hub.Items.RefreshUI("Entity near item! Waiting...")
					Hub.Log("DETAILED", "ITEMS", "Entity within LoS radius—holding at safe spot...")
					Hub.SafeTeleport(char, getSafeReturnCF(startCF))
					Hub.RestoreCamera(nil)
					task.wait(1.5)
					continue
				end

				Hub.Items.RefreshUI("Grabbing " .. safeTarget.name)
				Hub.Log("DETAILED", "ITEMS", "Grabbing: " .. safeTarget.name)
				camera.CameraType = Enum.CameraType.Scriptable

				local pos = safeTarget.part.Position + Vector3.new(0, 3, 0)
				local targetCF = CFrame.new(pos)
				Hub.SafeTeleport(char, targetCF)
				camera.CFrame = CFrame.lookAt(pos + Vector3.new(0, 2, 0.05), safeTarget.part.Position)
				table.insert(visitedSafeCFrames, targetCF)
				task.wait(0.12)

				if not Hub.IsCharacterAlive(char) then break end
				Hub.TriggerPrompt(safeTarget.prompt, function()
					return not (Hub.Alive and Hub.Items.Collecting and Hub.IsCharacterAlive(char))
				end)

				collectedModels[safeTarget.model] = true
				Hub.Items.RefreshUI()
				task.wait(0.25)
			end

			Hub.Items.Collecting = false
			btnStartGrab.Text = "[L] START SAFE GRAB"
			btnStartGrab.BackgroundColor3 = T.Success
			Hub.SafeTeleport(char, getSafeReturnCF(startCF))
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

Hub.SafeSpawn("ItemsRefreshLoop", function()
	while Hub.Alive do
		Hub.Items.RefreshUI()
		task.wait(1)
	end
end)

-- ============================================================================
-- MASTER DEV HUB v2.0 | PART 5: LOBBY_AND_PLAYERS_MODULES
-- ============================================================================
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

local btnSyncBoth = Hub.MakeButton(lobbyScroll, "START BOTH (NON-CLASHING TURN-TAKING)", T.AccentSoft, T.TextMain)
btnSyncBoth.Size = UDim2.new(1, 0, 0, 26)
btnSyncBoth.TextSize = 10

Hub.CreateNumberControl(lobbyScroll, "Dig Animation Delay (sec)", "DigDelay", 0.2, 5.0)

local columnHeights = {}
local isPitCalibrated = false
local isRecentlyDigging = false
local sessionLoot = {}
local lastKnownMoney = player:GetAttribute("Money") or 0

local function stripRichText(str)
	return (tostring(str or ""):gsub("<[^>]+>", ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function recordDigLoot(rawName, amount)
	if not (Hub.Lobby.AutoDigOn or isRecentlyDigging) then return end
	local clean = stripRichText(tostring(rawName))
	if clean == "" then return end
	amount = amount or 1
	sessionLoot[clean] = (sessionLoot[clean] or 0) + amount
	Hub.Log("DETAILED", "AutoDig", string.format("Loot: +%d %s", amount, clean))
end

local function printDigSummary()
	local parts = {}
	for name, total in pairs(sessionLoot) do
		table.insert(parts, string.format("%s (x%d)", name, total))
	end
	if #parts > 0 then
		Hub.Log("BASIC", "AutoDig", "Session Summary -> " .. table.concat(parts, ", "))
	else
		Hub.Log("BASIC", "AutoDig", "Session Summary -> No drops this batch.")
	end
	table.clear(sessionLoot)
end

Hub.AddConn(TextChatService.MessageReceived:Connect(function(msg)
	if not Hub.Alive or not (Hub.Lobby.AutoDigOn or isRecentlyDigging) then return end
	if not msg.TextSource then
		local txt = stripRichText(msg.Text or "")
		if txt ~= "" and (string.find(txt, player.Name) or string.find(txt, player.DisplayName)) then
			recordDigLoot(txt, 1)
		end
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

local function runAutoDigLoop()
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local digRemote = remotes and remotes:FindFirstChild("DigSand")
	if not digRemote then
		Hub.Log("ERROR", "AutoDig", "ReplicatedStorage.Remotes.DigSand not found!")
		return
	end

	while Hub.Alive and Hub.Lobby.AutoDigOn do
		local digs = player:GetAttribute("Digs") or 0
		lobbyStatusLbl.Text = string.format("Lobby Lock: %s | Digs: %d", tostring(Hub.LobbyLock or "IDLE"), digs)

		if digs <= 0 then
			task.wait(2)
			continue
		end

		if Hub.LobbyLock ~= nil and Hub.LobbyLock ~= "DIG" then
			Hub.Log("DEBUG", "AutoDig", "Waiting for Cat Quest cycle to finish before digging...")
			task.wait(1)
			continue
		end

		Hub.LobbyLock = "DIG"
		isRecentlyDigging = true

		if ensureShovelEquipped() then
			if not isPitCalibrated then
				Hub.Log("DETAILED", "AutoDig", "Calibrating pit surface depth at (-4, -4)...")
				for y = 16, 1, -1 do
					if not (Hub.Alive and Hub.Lobby.AutoDigOn) or (player:GetAttribute("Digs") or 0) <= 0 then break end
					local before = player:GetAttribute("Digs") or 0
					digRemote:FireServer({X = -4, Y = y, Z = -4})
					task.wait(0.24)
					if (player:GetAttribute("Digs") or 0) < before then
						local topLayer = math.min(16, y)
						for x = -4, 5 do
							for z = -4, 4 do columnHeights[x .. "," .. z] = topLayer end
						end
						columnHeights["-4,-4"] = y - 1
						isPitCalibrated = true
						Hub.Log("DETAILED", "AutoDig", "Calibrated surface layer at Y=" .. y)
						task.wait(Hub.Config.DigDelay)
						break
					end
				end
				isPitCalibrated = true
			end

			local maxStartY = 16
			for _, h in pairs(columnHeights) do
				if type(h) == "number" and h > maxStartY then
					maxStartY = h
				end
			end

			local dugAny = false
			for y = maxStartY, 1, -1 do
				if not (Hub.Alive and Hub.Lobby.AutoDigOn) or (player:GetAttribute("Digs") or 0) <= 0 then break end
				local layerDug = false
				for x = -4, 5 do
					if not (Hub.Alive and Hub.Lobby.AutoDigOn) or (player:GetAttribute("Digs") or 0) <= 0 then break end
					for z = -4, 4 do
						if not (Hub.Alive and Hub.Lobby.AutoDigOn) or (player:GetAttribute("Digs") or 0) <= 0 then break end
						local key = x .. "," .. z
						local colTop = columnHeights[key] or maxStartY
						if y <= colTop then
							local before = player:GetAttribute("Digs") or 0
							digRemote:FireServer({X = x, Y = y, Z = z})
							task.wait(0.24)
							local after = player:GetAttribute("Digs") or 0
							if after < before then
								dugAny = true
								layerDug = true
								columnHeights[key] = y - 1
								Hub.Log("DETAILED", "AutoDig", string.format("Layer Y=%d | Dug (%d,%d,%d) | Digs left: %d", y, x, y, z, after))
								task.wait(Hub.Config.DigDelay)
							else
								if y < colTop then
									columnHeights[key] = y
								end
							end
						end
					end
				end
				if layerDug then
					Hub.Log("DEBUG", "AutoDig", string.format("Finished sweep pass on layer Y=%d", y))
				end
			end

			if (player:GetAttribute("Digs") or 0) <= 0 then
				task.wait(1.2)
				printDigSummary()
				Hub.Log("BASIC", "AutoDig", "All digs spent! Waiting for 3m recharge...")
			elseif not dugAny then
				isPitCalibrated = false
				table.clear(columnHeights)
				Hub.Log("DEBUG", "AutoDig", "No blocks dug in pass; resetting calibration.")
			end
		end

		isRecentlyDigging = false
		if Hub.LobbyLock == "DIG" then Hub.LobbyLock = nil end
		task.wait(1)
	end

	if Hub.LobbyLock == "DIG" then Hub.LobbyLock = nil end
end

function Hub.Lobby.ToggleAutoDig()
	Hub.Lobby.AutoDigOn = not Hub.Lobby.AutoDigOn
	btnAutoDig.Text = "[P] Memory Auto-Dig: " .. (Hub.Lobby.AutoDigOn and "ON" or "OFF")
	btnAutoDig.BackgroundColor3 = Hub.Lobby.AutoDigOn and T.Success or T.BgCard
	Hub.Log("BASIC", "LOBBY", "Memory Auto-Dig: " .. (Hub.Lobby.AutoDigOn and "ON" or "OFF"))
	if Hub.Lobby.AutoDigOn then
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

local function clickGuiBtn(btn)
	if not (btn and btn.Visible) then return false end
	if firesignal then
		pcall(function() firesignal(btn.MouseButton1Click) end)
		pcall(function() firesignal(btn.Activated) end)
	end
	local pos = btn.AbsolutePosition + (btn.AbsoluteSize / 2)
	VirtualInputManager:SendMouseButtonEvent(pos.X, pos.Y, 0, true, game, 1)
	task.wait(0.06)
	VirtualInputManager:SendMouseButtonEvent(pos.X, pos.Y, 0, false, game, 1)
	return true
end

local function restorePlayerUIState()
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, true)
	end)
end

local function closeCatDialog()
	local newGui = playerGui:FindFirstChild("NewGuiV2")
	local dialog = newGui and newGui:FindFirstChild("DialogFrame")
	if dialog then dialog.Visible = false end
	restorePlayerUIState()
	Hub.UnfreezeCharacter(player.Character)
end

local function interactWithCatDummy(mode)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local npcs = Workspace:FindFirstChild("NPCs")
	local catDummy = npcs and npcs:FindFirstChild("Cat Dummy")
	local head = catDummy and catDummy:FindFirstChild("Head")
	local prompt = head and (head:FindFirstChild("DialogPrompt") or head:FindFirstChildOfClass("ProximityPrompt"))

	if not (root and head and prompt) then
		Hub.Log("ERROR", "CatQuest", "Cat Dummy or DialogPrompt not found (" .. tostring(mode) .. ").")
		return "ERROR"
	end

	Hub.Log("DETAILED", "CatQuest", "Interacting with Cat Dummy [" .. tostring(mode) .. "]...")
	closeCatDialog()
	task.wait(0.2)
	prompt.Enabled = true
	prompt.RequiresLineOfSight = false

	camera.CameraType = Enum.CameraType.Scriptable
	Hub.SafeTeleport(char, CFrame.new(COUNTER_STAND_POS, head.Position))
	camera.CFrame = CFrame.lookAt(COUNTER_STAND_POS + Vector3.new(0, 1.8, 0), head.Position)
	task.wait(0.45)

	prompt.Enabled = true
	Hub.TriggerPrompt(prompt)

	local newGui = playerGui:FindFirstChild("NewGuiV2")
	local dialog = newGui and newGui:FindFirstChild("DialogFrame")
	local pathHolder = dialog and dialog:FindFirstChild("PathHolder")

	local t = 0
	while Hub.Alive and Hub.Lobby.AutoCatOn and t < 3.5 do
		if dialog and dialog.Visible and pathHolder then
			for _, child in safeIpairs(pathHolder:GetChildren()) do
				if child:IsA("TextButton") and child.Visible and child.Text ~= "" then
					task.wait(0.35)
					local txt = child.Text:lower()
					if mode == "ACCEPT" and string.find(txt, "drink") then
						clickGuiBtn(child)
						task.wait(1.0)
						closeCatDialog()
						prompt.Enabled = true
						Hub.Log("DETAILED", "CatQuest", "Accepted Cat Quest (" .. child.Text .. ").")
						return "ACCEPTED"
					else
						clickGuiBtn(child)
						task.wait(1.0)
						closeCatDialog()
						prompt.Enabled = true
						Hub.Log("DETAILED", "CatQuest", "Selected dialog option: " .. child.Text)
						return "DONE"
					end
				end
			end
			if mode == "TURNIN" and t > 1.8 then
				task.wait(0.8)
				closeCatDialog()
				prompt.Enabled = true
				Hub.Log("DETAILED", "CatQuest", "Completed Cat Quest turn-in.")
				return "TURNED_IN"
			end
		end
		task.wait(0.1)
		t += 0.1
	end

	closeCatDialog()
	prompt.Enabled = true
	Hub.Log("DEBUG", "CatQuest", "Cat Dummy dialog timed out (" .. tostring(mode) .. ").")
	return "TIMEOUT"
end

local function getActiveCats(originPos, collectedSpots)
	local folder = Workspace:FindFirstChild("KittieSpawns")
	if not folder then return {} end
	local cats = {}
	for _, spot in safeIpairs(folder:GetChildren()) do
		if not collectedSpots[spot] then
			local prompt = spot:FindFirstChildWhichIsA("ProximityPrompt", true)
			if prompt and prompt.Enabled and prompt.ActionText == "RETRIEVE" then
				local part = (prompt.Parent and prompt.Parent:IsA("BasePart")) and prompt.Parent or spot
				if part and part:IsA("BasePart") then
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
	table.sort(cats, function(a, b) return a.dist < b.dist end)
	return cats
end

local function runCatCycleLoop()
	Hub.Log("BASIC", "CatQuest", "Cat Quest Cycle loop started.")
	while Hub.Alive and Hub.Lobby.AutoCatOn do
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		if not root then task.wait(1) continue end

		local collectedSpots = {}
		local activeCats = getActiveCats(root.Position, collectedSpots)

		if #activeCats == 0 then
			local remaining = math.ceil(nextCatReadyTime - os.clock())
			if remaining > 0 then
				Hub.Log("BASIC", "CatQuest", string.format("On cooldown (%ds remaining). Waiting...", remaining))
				while Hub.Alive and Hub.Lobby.AutoCatOn and os.clock() < nextCatReadyTime do
					task.wait(1)
				end
				if not (Hub.Alive and Hub.Lobby.AutoCatOn) then break end
			end
		end

		if Hub.LobbyLock ~= nil and Hub.LobbyLock ~= "CATS" then
			Hub.Log("DEBUG", "CatQuest", "Waiting for " .. tostring(Hub.LobbyLock) .. " lock to release...")
			task.wait(1)
			continue
		end

		Hub.LobbyLock = "CATS"
		lobbyStatusLbl.Text = string.format("Lobby Lock: CATS | Digs: %d", player:GetAttribute("Digs") or 0)

		local startCF = root.CFrame
		local startCamCF = camera.CFrame

		activeCats = getActiveCats(root.Position, collectedSpots)
		if #activeCats == 0 then
			interactWithCatDummy("ACCEPT")
			task.wait(0.6)
			activeCats = getActiveCats(root.Position, collectedSpots)

			if #activeCats == 0 then
				nextCatReadyTime = os.clock() + CAT_COOLDOWN_SEC
				Hub.Log("BASIC", "CatQuest", "No active cats available; cooldown set to 605s.")
				closeCatDialog()
				if Hub.Alive and Hub.Lobby.AutoCatOn then
					task.wait(0.15)
					Hub.SafeTeleport(char, startCF)
					Hub.RestoreCamera(startCamCF)
				end
				if Hub.LobbyLock == "CATS" then Hub.LobbyLock = nil end
				continue
			end
		end

		camera.CameraType = Enum.CameraType.Scriptable
		local retrieved = 0
		Hub.Log("DETAILED", "CatQuest", string.format("Retrieving cats (%d found)...", #activeCats))

		while Hub.Alive and Hub.Lobby.AutoCatOn and retrieved < 5 do
			char = player.Character
			root = char and char:FindFirstChild("HumanoidRootPart")
			if not root then break end

			local cats = getActiveCats(root.Position, collectedSpots)
			local target = table.remove(cats, 1)
			if not target then break end

			local standPos = target.part.Position + Vector3.new(0, 3.5, 0)
			Hub.SafeTeleport(char, CFrame.new(standPos))
			camera.CFrame = CFrame.lookAt(standPos + Vector3.new(0, 2, 0.05), target.part.Position)
			task.wait(0.15)

			if not Hub.IsCharacterAlive(char) then break end
			Hub.TriggerPrompt(target.prompt, function()
				return not (Hub.Alive and Hub.Lobby.AutoCatOn and Hub.IsCharacterAlive(char))
			end)

			collectedSpots[target.spot] = true
			retrieved += 1
			Hub.Log("DETAILED", "CatQuest", string.format("Retrieved cat #%d (%s)", retrieved, tostring(target.spot.Name)))
			task.wait(0.3)
		end

		if Hub.Alive and Hub.Lobby.AutoCatOn and retrieved > 0 then
			interactWithCatDummy("TURNIN")
			nextCatReadyTime = os.clock() + CAT_COOLDOWN_SEC
			Hub.Log("BASIC", "CatQuest", string.format("Cycle complete (%d cats turned in). Cooldown: 605s.", retrieved))
			task.wait(0.6)
		end

		closeCatDialog()
		if Hub.Alive and Hub.Lobby.AutoCatOn then
			task.wait(0.2)
			Hub.SafeTeleport(char, startCF)
			Hub.RestoreCamera(startCamCF)
		end

		if Hub.LobbyLock == "CATS" then Hub.LobbyLock = nil end
		lobbyStatusLbl.Text = string.format("Lobby Lock: IDLE | Digs: %d", player:GetAttribute("Digs") or 0)
	end

	if Hub.LobbyLock == "CATS" then Hub.LobbyLock = nil end
	restorePlayerUIState()
	Hub.Log("BASIC", "CatQuest", "Cat Quest Cycle loop stopped.")
end

function Hub.Lobby.ToggleAutoCat()
	Hub.Lobby.AutoCatOn = not Hub.Lobby.AutoCatOn
	btnAutoCat.Text = "[K] Cat Quest Cycle: " .. (Hub.Lobby.AutoCatOn and "ON" or "OFF")
	btnAutoCat.BackgroundColor3 = Hub.Lobby.AutoCatOn and T.Success or T.BgCard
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
	btnSyncBoth.Text = targetState and "STOP BOTH LOBBY AUTOMATIONS" or "START BOTH (NON-CLASHING TURN-TAKING)"
	btnSyncBoth.BackgroundColor3 = targetState and T.Danger or T.AccentSoft
end)

-- ============================================================================
-- MASTER DEV HUB v2.0 | PART 5.5: PLAYERS_SPECTATOR_AND_STATS_MODULE
-- ============================================================================
local playersScroll = Hub.TabScrolls.PLAYERS
Hub.Players = {
	ViewMode = "AUTO",   -- "AUTO", "COMPACT", "EXPANDED"
	StatMode = "CORE",   -- "CORE", "FULL"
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

local function getTargetAnchor(targetPlayer)
	local char = targetPlayer and targetPlayer.Character
	if not (char and char.Parent) then return nil, nil end
	local anchor = char:FindFirstChild("Head") or char:FindFirstChild("HumanoidRootPart")
	return char, anchor
end

local function recenterSpectateCamera()
	if not spectatorTarget then return end
	local _, anchor = getTargetAnchor(spectatorTarget)
	if not anchor then return end

	if specCamMode == "FREECAM" then
		camera.CameraType = Enum.CameraType.Scriptable
		camera.CameraSubject = nil
		specCamPos = anchor.Position + Vector3.new(0, 5, 8)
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
	if not spectatorTarget then
		Hub.Log("DETAILED", "PLAYERS", "Select a player to spectate first.")
		return
	end
	recenterSpectateCamera()
	Hub.Log("DEBUG", "PLAYERS", "Recentered camera on " .. spectatorTarget.Name)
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

	pHeaderLbl.Text = string.format("PLAYERS & STATS (%s | %s)",
		roundNow and "IN-ROUND" or "LOBBY",
		Hub.Players.StatMode)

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
				spectatorTarget = nil
				lastSpectatedChar = nil
				specCamPos = nil
				isRightDragging = false
				Hub.RestoreCamera(nil)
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
					if spectatorTarget == p then
						spectatorTarget = nil
						lastSpectatedChar = nil
						specCamPos = nil
						isRightDragging = false
						specBtn.Text = "SPECTATE"
						specBtn.BackgroundColor3 = T.BgHeader
						Hub.RestoreCamera(nil)
						Hub.Log("BASIC", "PLAYERS", "Stopped spectating " .. p.Name)
					else
						spectatorTarget = p
						lastSpectatedChar = nil
						specCamPos = nil
						isRightDragging = false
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

Hub.SafeSpawn("PlayerListLoop", function()
	while Hub.Alive do
		refreshPlayerList()
		task.wait(1)
	end
end)

Hub.AddConn(UserInputService.InputBegan:Connect(function(input)
	if not Hub.Alive or not spectatorTarget or specCamMode ~= "FREECAM" then return end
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
	if not Hub.Alive or not spectatorTarget or specCamMode ~= "FREECAM" or not isRightDragging then return end
	if input.UserInputType == Enum.UserInputType.MouseMovement then
		specYaw -= input.Delta.X * 0.004
		specPitch = math.clamp(specPitch - input.Delta.Y * 0.004, -1.4, 1.4)
	end
end))

table.insert(Hub.CleanupCallbacks, function()
	spectatorTarget = nil
	lastSpectatedChar = nil
	specCamPos = nil
	isRightDragging = false
end)

Hub.AddConn(RunService.RenderStepped:Connect(function(dt)
	if not spectatorTarget then
		lastSpectatedChar = nil
		specCamPos = nil
		return
	end

	local char, anchor = getTargetAnchor(spectatorTarget)
	if not anchor then return end

	if specCamMode == "ORBIT" then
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
			specCamPos = anchor.Position + Vector3.new(0, 5, 8)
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

-- ============================================================================
-- MASTER DEV HUB v2.0 | PART 6: MODULE_BOOSTERS_AND_FX
-- ============================================================================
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
	restoreBoostDefaults()
	syncBoostButtons()
end)
table.insert(Hub.CleanupCallbacks, restoreBoostDefaults)

local fxTick = 0
Hub.AddConn(RunService.Heartbeat:Connect(function(dt)
	if not Hub.Alive then return end

	if Hub.Boost.SpeedOn then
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

-- ============================================================================
-- MASTER DEV HUB v2.0 | PART 7: MODULE_GUIDE_THEME_AND_KEYBINDS
-- ============================================================================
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

	if gameProcessed or UserInputService:GetFocusedTextBox() then return end

	local kc = input.KeyCode
	if kc == Hub.Keybinds.ToggleMenu then
		main.Visible = not main.Visible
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

Hub.Log("BASIC", "SYSTEM", "Master Dev Hub v2.0 (v7) initialized successfully.")