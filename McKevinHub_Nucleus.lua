local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local CoreGui = game:GetService("CoreGui")
local GuiService = game:GetService("GuiService")
local HttpService = game:GetService("HttpService")
local MarketplaceService = game:GetService("MarketplaceService")

local localPlayer = Players.LocalPlayer
local isTouchDevice = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled

local TARGET_MODES = { "Head", "HumanoidRootPart" }
local ESP_INSET_MODES = { "none", "subtract", "add" }

local CONFIG = {
	ToggleKey = Enum.KeyCode.Q,
	TargetModeIndex = 1, -- 1 = Head, 2 = HumanoidRootPart
	FovRadius = isTouchDevice and 60 or 45,
	FovMin = 0,
	FovMax = 100,
	FovStep = 5,
	Smoothness = 0.75,
	SmoothMin = 0.05,
	SmoothMax = 1.0,
	SmoothStep = 0.05,
	AimOffsetX = 0,
	FovScreenOffsetX = 0,
	FovScreenOffsetY = 0,
	ShiftLockComp = false,
	EspInsetMode = "none", -- "none" | "subtract" | "add"
	FlipEspY = false,
	TeamCheck = false,
	MaxDistance = 350,
	FovColor = Color3.fromRGB(255, 255, 255),
	VisibleColor = Color3.fromRGB(80, 235, 130),
	HiddenColor = Color3.fromRGB(255, 85, 85),
	ConfigFile = "mckevin_hub_config.json",
	LegacyPosFile = "mckevin_hub_pos.json",
	WallpaperAsset = "",
	WallpaperFile = "mckevin_wallpaper.jpg",
	WallpaperTransparency = 0.55,
}

local state = {
	aimbot = false,
	wallCheck = false,
	fov = false,
	esp = false,
	tracer = true,
	box = true,
	healthBar = true,
	skeleton = true,
	toolEsp = true,
	hideOnDeadOrLobby = true,
	menuOpen = true,
	activeTab = "Combat", -- "Combat" | "Visuals" | "Config"
}

local sessionCache = {
	panel = nil,
	openBtn = nil,
	state = nil,
	targetModeIndex = nil,
	fovRadius = nil,
	smoothness = nil,
	espInsetMode = nil,
	flipEspY = nil,
}

local isLoadingConfig = false
local toolIconCache = {}
local toolIconPending = {}

local R15_BONES = {
	{ "Head", "UpperTorso" },
	{ "UpperTorso", "LowerTorso" },
	{ "UpperTorso", "LeftUpperArm" },
	{ "LeftUpperArm", "LeftLowerArm" },
	{ "LeftLowerArm", "LeftHand" },
	{ "UpperTorso", "RightUpperArm" },
	{ "RightUpperArm", "RightLowerArm" },
	{ "RightLowerArm", "RightHand" },
	{ "LowerTorso", "LeftUpperLeg" },
	{ "LeftUpperLeg", "LeftLowerLeg" },
	{ "LeftLowerLeg", "LeftFoot" },
	{ "LowerTorso", "RightUpperLeg" },
	{ "RightUpperLeg", "RightLowerLeg" },
	{ "RightLowerLeg", "RightFoot" },
}

local R6_BONES = {
	{ "Head", "Torso" },
	{ "Torso", "Left Arm" },
	{ "Torso", "Right Arm" },
	{ "Torso", "Left Leg" },
	{ "Torso", "Right Leg" },
}

local guiRoot = nil
local espLayer = nil
local mainPanel = nil
local openButton = nil
local fovUiCircle = nil
local fovValueLabel = nil
local smoothValueLabel = nil
local targetModeButton = nil
local insetModeButton = nil
local flipEspYButton = nil
local statusPill = nil
local tabPages = {}
local tabButtons = {}
local buttons = {}
local espCache = {}

local function getTargetPartName(): string
	return TARGET_MODES[CONFIG.TargetModeIndex] or "Head"
end

local function worldToScreen(camera: Camera, worldPos: Vector3): (Vector2, number, boolean)
	local pos, onScreen = camera:WorldToViewportPoint(worldPos)
	local insetMin = GuiService:GetGuiInset()
	local y = pos.Y

	if CONFIG.EspInsetMode == "subtract" then
		y -= insetMin.Y
	elseif CONFIG.EspInsetMode == "add" then
		y += insetMin.Y
	end

	if CONFIG.FlipEspY then
		y = camera.ViewportSize.Y - y
	end

	return Vector2.new(pos.X, y), pos.Z, onScreen
end

local function resolveWallpaperImage(): string
	if CONFIG.WallpaperAsset ~= "" then
		return CONFIG.WallpaperAsset
	end
	if type(isfile) == "function" and type(getcustomasset) == "function" then
		local ok, asset = pcall(function()
			if isfile(CONFIG.WallpaperFile) then
				return getcustomasset(CONFIG.WallpaperFile)
			end
			return ""
		end)
		if ok and type(asset) == "string" then
			return asset
		end
	end
	return ""
end

local function readJsonFile(path: string)
	if type(isfile) ~= "function" or type(readfile) ~= "function" then
		return nil
	end
	local ok, raw = pcall(function()
		return isfile(path) and readfile(path) or nil
	end)
	if not ok or type(raw) ~= "string" or raw == "" then
		return nil
	end
	local decOk, data = pcall(function()
		return HttpService:JSONDecode(raw)
	end)
	return (decOk and type(data) == "table") and data or nil
end

local function loadSavedConfig()
	isLoadingConfig = true

	local data = readJsonFile(CONFIG.ConfigFile)
	if not data then
		data = readJsonFile(CONFIG.LegacyPosFile)
	end

	if type(data) == "table" then
		if type(data.panel) == "table" and tonumber(data.panel.x) and tonumber(data.panel.y) then
			sessionCache.panel = Vector2.new(data.panel.x, data.panel.y)
		end
		if type(data.openBtn) == "table" and tonumber(data.openBtn.x) and tonumber(data.openBtn.y) then
			sessionCache.openBtn = Vector2.new(data.openBtn.x, data.openBtn.y)
		end

		if type(data.state) == "table" then
			for key in pairs(state) do
				if key == "activeTab" then
					if data.state.activeTab == "Combat" or data.state.activeTab == "Visuals" or data.state.activeTab == "Config" then
						state.activeTab = data.state.activeTab
					end
				elseif type(data.state[key]) == "boolean" then
					state[key] = data.state[key]
				end
			end
		end

		if tonumber(data.targetModeIndex) then
			CONFIG.TargetModeIndex = math.clamp(math.floor(tonumber(data.targetModeIndex)), 1, #TARGET_MODES)
		end
		if tonumber(data.fovRadius) then
			CONFIG.FovRadius = math.clamp(tonumber(data.fovRadius), CONFIG.FovMin, CONFIG.FovMax)
		end
		if tonumber(data.smoothness) then
			CONFIG.Smoothness = math.clamp(tonumber(data.smoothness), CONFIG.SmoothMin, CONFIG.SmoothMax)
		end
		if table.find(ESP_INSET_MODES, data.espInsetMode) then
			CONFIG.EspInsetMode = data.espInsetMode
		end
		if type(data.flipEspY) == "boolean" then
			CONFIG.FlipEspY = data.flipEspY
		end
	elseif type(sessionCache.state) == "table" then
		for key, val in pairs(sessionCache.state) do
			if key == "activeTab" and (val == "Combat" or val == "Visuals" or val == "Config") then
				state.activeTab = val
			elseif type(val) == "boolean" and state[key] ~= nil then
				state[key] = val
			end
		end
		if sessionCache.targetModeIndex then
			CONFIG.TargetModeIndex = sessionCache.targetModeIndex
		end
		if sessionCache.fovRadius then
			CONFIG.FovRadius = sessionCache.fovRadius
		end
		if sessionCache.smoothness then
			CONFIG.Smoothness = sessionCache.smoothness
		end
		if sessionCache.espInsetMode then
			CONFIG.EspInsetMode = sessionCache.espInsetMode
		end
		if type(sessionCache.flipEspY) == "boolean" then
			CONFIG.FlipEspY = sessionCache.flipEspY
		end
	end

	isLoadingConfig = false
end

local function saveConfig()
	if isLoadingConfig then
		return
	end

	if mainPanel then
		sessionCache.panel = Vector2.new(mainPanel.AbsolutePosition.X, mainPanel.AbsolutePosition.Y)
	end
	if openButton then
		sessionCache.openBtn = Vector2.new(openButton.AbsolutePosition.X, openButton.AbsolutePosition.Y)
	end

	local stateCopy = {}
	for k, v in pairs(state) do
		stateCopy[k] = v
	end

	sessionCache.state = stateCopy
	sessionCache.targetModeIndex = CONFIG.TargetModeIndex
	sessionCache.fovRadius = CONFIG.FovRadius
	sessionCache.smoothness = CONFIG.Smoothness
	sessionCache.espInsetMode = CONFIG.EspInsetMode
	sessionCache.flipEspY = CONFIG.FlipEspY

	if type(writefile) == "function" then
		local payload = {
			panel = sessionCache.panel and { x = sessionCache.panel.X, y = sessionCache.panel.Y } or nil,
			openBtn = sessionCache.openBtn and { x = sessionCache.openBtn.X, y = sessionCache.openBtn.Y } or nil,
			state = stateCopy,
			targetModeIndex = CONFIG.TargetModeIndex,
			fovRadius = CONFIG.FovRadius,
			smoothness = CONFIG.Smoothness,
			espInsetMode = CONFIG.EspInsetMode,
			flipEspY = CONFIG.FlipEspY,
		}
		pcall(function()
			writefile(CONFIG.ConfigFile, HttpService:JSONEncode(payload))
		end)
	end
end

local function getGuiParent()
	local ok, hui = pcall(function()
		return type(gethui) == "function" and gethui() or nil
	end)
	if ok and hui then
		return hui
	end
	local coreOk = pcall(function()
		local f = Instance.new("Folder")
		f.Parent = CoreGui
		f:Destroy()
	end)
	if coreOk then
		return CoreGui
	end
	return localPlayer:WaitForChild("PlayerGui")
end

local function clampToViewport(obj)
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local vp = camera.ViewportSize
	local insetMin, insetMax = GuiService:GetGuiInset()
	local w = obj.AbsoluteSize.X
	local h = obj.AbsoluteSize.Y
	local minX = insetMin.X + 4
	local maxX = math.max(minX, vp.X - insetMax.X - w - 4)
	local minY = insetMin.Y + 4
	local maxY = math.max(minY, vp.Y - insetMax.Y - h - 4)
	local x = math.clamp(obj.AbsolutePosition.X, minX, maxX)
	local y = math.clamp(obj.AbsolutePosition.Y, minY, maxY)
	obj.Position = UDim2.fromOffset(x, y)
end

local function makeDraggable(obj, targetObj, onTap, onDragEnd)
	local activeInput = nil
	local dragStart = Vector2.zero
	local startPos = Vector2.zero
	local moved = false
	local threshold = isTouchDevice and 10 or 5

	obj.InputBegan:Connect(function(input)
		if activeInput then
			return
		end
		if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
			activeInput = input
			dragStart = Vector2.new(input.Position.X, input.Position.Y)
			startPos = targetObj.AbsolutePosition
			moved = false
		end
	end)

	UserInputService.InputChanged:Connect(function(input)
		if input ~= activeInput then
			return
		end
		if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseMovement then
			local delta = Vector2.new(input.Position.X, input.Position.Y) - dragStart
			if delta.Magnitude >= threshold then
				moved = true
			end
			if moved then
				targetObj.Position = UDim2.fromOffset(startPos.X + delta.X, startPos.Y + delta.Y)
				clampToViewport(targetObj)
			end
		end
	end)

	local function finish(input)
		if input ~= activeInput then
			return
		end
		local wasDrag = moved
		activeInput = nil
		if wasDrag and onDragEnd then
			onDragEnd()
		elseif not wasDrag and onTap then
			onTap()
		end
	end

	obj.InputEnded:Connect(finish)
	UserInputService.InputEnded:Connect(finish)
end

local function createUiLine(parent, color, thickness)
	local line = Instance.new("Frame")
	line.AnchorPoint = Vector2.new(0.5, 0.5)
	line.BorderSizePixel = 0
	line.BackgroundColor3 = color
	line.Size = UDim2.fromOffset(0, thickness)
	line.Visible = false
	line.ZIndex = 2
	line.Parent = parent
	return line
end

local function drawUiLine(line, p1, p2, thickness, color)
	local delta = p2 - p1
	local len = delta.Magnitude
	if len < 1 then
		line.Visible = false
		return
	end
	local mid = (p1 + p2) * 0.5
	line.BackgroundColor3 = color
	line.Position = UDim2.fromOffset(mid.X, mid.Y)
	line.Size = UDim2.fromOffset(len, thickness)
	line.Rotation = math.deg(math.atan2(delta.Y, delta.X))
	line.Visible = true
end

local function getHealthBarColor(ratio: number): Color3
	ratio = math.clamp(ratio, 0, 1)
	if ratio > 0.5 then
		local t = (ratio - 0.5) / 0.5
		return Color3.fromRGB(245, 210, 45):Lerp(Color3.fromRGB(45, 225, 95), t)
	else
		local t = ratio / 0.5
		return Color3.fromRGB(235, 55, 55):Lerp(Color3.fromRGB(245, 210, 45), t)
	end
end

local function normalizeAssetId(raw): string
	if type(raw) ~= "string" and type(raw) ~= "number" then
		return ""
	end
	local s = tostring(raw)
	if s == "" or s == "0" then
		return ""
	end
	if string.find(s, "rbxassetid://", 1, true) or string.find(s, "rbxthumb://", 1, true) then
		return s
	end
	local digits = string.match(s, "%d+")
	if digits and digits ~= "0" then
		return "rbxassetid://" .. digits
	end
	return ""
end

local function getEquippedTool(char)
	if not char then
		return nil
	end
	for _, child in ipairs(char:GetChildren()) do
		if child:IsA("Tool") then
			return child
		end
	end
	return nil
end

local function resolveToolIcon(tool: Tool): string
	if not tool then
		return ""
	end
	local direct = normalizeAssetId(tool.TextureId)
	if direct ~= "" then
		return direct
	end

	local cacheKey = tool.Name
	if toolIconCache[cacheKey] ~= nil then
		return toolIconCache[cacheKey]
	end

	local attrIcon = tool:GetAttribute("Icon") or tool:GetAttribute("Image") or tool:GetAttribute("TextureId")
	local normAttr = normalizeAssetId(attrIcon)
	if normAttr ~= "" then
		toolIconCache[cacheKey] = normAttr
		return normAttr
	end

	if not toolIconPending[cacheKey] then
		toolIconPending[cacheKey] = true
		task.spawn(function()
			local found = ""
			for _, obj in ipairs(tool:GetDescendants()) do
				if obj:IsA("Decal") or obj:IsA("ImageLabel") or obj:IsA("ImageButton") then
					local img = normalizeAssetId(obj.Texture or obj.Image)
					if img ~= "" then
						found = img
						break
					end
				end
			end
			if found == "" then
				local idAttr = tool:GetAttribute("AssetId") or tool:GetAttribute("Id")
				local numId = tonumber(idAttr)
				if numId and numId > 0 then
					local ok, info = pcall(function()
						return MarketplaceService:GetProductInfo(numId)
					end)
					if ok and type(info) == "table" and info.IconImageAssetId and info.IconImageAssetId > 0 then
						found = "rbxassetid://" .. tostring(info.IconImageAssetId)
					end
				end
			end
			toolIconCache[cacheKey] = found
			toolIconPending[cacheKey] = nil
		end)
	end

	return ""
end

local function createEspEntry(player)
	local thicknessBox = isTouchDevice and 2 or 1.5
	local thicknessLine = isTouchDevice and 1.5 or 1.25

	local corners = {}
	for i = 1, 8 do
		corners[i] = createUiLine(espLayer, CONFIG.HiddenColor, thicknessBox)
	end

	local bones = {}
	for i = 1, #R15_BONES do
		bones[i] = createUiLine(espLayer, CONFIG.HiddenColor, thicknessLine)
	end

	local barBg = Instance.new("Frame")
	barBg.BorderSizePixel = 0
	barBg.BackgroundColor3 = Color3.fromRGB(15, 17, 22)
	barBg.Visible = false
	barBg.ZIndex = 2
	barBg.Parent = espLayer

	local barStroke = Instance.new("UIStroke")
	barStroke.Color = Color3.fromRGB(0, 0, 0)
	barStroke.Thickness = 1
	barStroke.Parent = barBg

	local barFill = Instance.new("Frame")
	barFill.AnchorPoint = Vector2.new(0, 1)
	barFill.Position = UDim2.fromScale(0, 1)
	barFill.Size = UDim2.fromScale(1, 1)
	barFill.BorderSizePixel = 0
	barFill.BackgroundColor3 = Color3.fromRGB(45, 225, 95)
	barFill.ZIndex = 3
	barFill.Parent = barBg

	local toolCard = Instance.new("Frame")
	toolCard.Name = "ToolEspCard"
	toolCard.BackgroundColor3 = Color3.fromRGB(10, 13, 19)
	toolCard.BackgroundTransparency = 0.6
	toolCard.BorderSizePixel = 0
	toolCard.Visible = false
	toolCard.ZIndex = 3
	toolCard.Parent = espLayer

	local toolCorner = Instance.new("UICorner")
	toolCorner.CornerRadius = UDim.new(0, 2)
	toolCorner.Parent = toolCard

	local toolStroke = Instance.new("UIStroke")
	toolStroke.Color = Color3.fromRGB(80, 235, 130)
	toolStroke.Thickness = 0.6
	toolStroke.Transparency = 0.6
	toolStroke.Parent = toolCard

	local toolIcon = Instance.new("ImageLabel")
	toolIcon.Name = "ToolIcon"
	toolIcon.Size = UDim2.fromOffset(8, 8)
	toolIcon.Position = UDim2.fromOffset(1.5, 1.5)
	toolIcon.BackgroundTransparency = 1
	toolIcon.ScaleType = Enum.ScaleType.Fit
	toolIcon.Visible = false
	toolIcon.ZIndex = 4
	toolIcon.Parent = toolCard

	local toolIconCorner = Instance.new("UICorner")
	toolIconCorner.CornerRadius = UDim.new(0, 1.5)
	toolIconCorner.Parent = toolIcon

	local toolLabel = Instance.new("TextLabel")
	toolLabel.Name = "ToolName"
	toolLabel.Size = UDim2.new(1, -12, 1, 0)
	toolLabel.Position = UDim2.fromOffset(11, 0)
	toolLabel.BackgroundTransparency = 1
	toolLabel.TextColor3 = Color3.fromRGB(238, 243, 250)
	toolLabel.TextTransparency = 0.1
	toolLabel.TextStrokeTransparency = 0.55
	toolLabel.Font = Enum.Font.GothamBold
	toolLabel.TextSize = isTouchDevice and 7 or 6.5
	toolLabel.TextXAlignment = Enum.TextXAlignment.Left
	toolLabel.TextTruncate = Enum.TextTruncate.AtEnd
	toolLabel.ZIndex = 4
	toolLabel.Parent = toolCard

	local entry = {
		tracer = createUiLine(espLayer, CONFIG.HiddenColor, thicknessLine),
		corners = corners,
		bones = bones,
		healthBg = barBg,
		healthFill = barFill,
		toolCard = toolCard,
		toolStroke = toolStroke,
		toolIcon = toolIcon,
		toolLabel = toolLabel,
	}
	espCache[player] = entry
	return entry
end

local function hideEspEntry(entry)
	if not entry then
		return
	end
	entry.tracer.Visible = false
	entry.healthBg.Visible = false
	entry.toolCard.Visible = false
	for _, l in ipairs(entry.corners) do
		l.Visible = false
	end
	for _, l in ipairs(entry.bones) do
		l.Visible = false
	end
end

local function destroyEsp(player)
	local entry = espCache[player]
	if not entry then
		return
	end
	entry.tracer:Destroy()
	entry.healthBg:Destroy()
	entry.toolCard:Destroy()
	for _, l in ipairs(entry.corners) do
		l:Destroy()
	end
	for _, l in ipairs(entry.bones) do
		l:Destroy()
	end
	espCache[player] = nil
end

local function drawToolEsp(entry, char, tl, br, color)
	if not state.toolEsp or not tl or not br then
		entry.toolCard.Visible = false
		return
	end
	local tool = getEquippedTool(char)
	if not tool then
		entry.toolCard.Visible = false
		return
	end

	local boxW = math.max(30, br.X - tl.X)
	local cardH = 11
	local cardW = math.clamp(boxW, 34, 72)
	local centerX = (tl.X + br.X) * 0.5
	local x = centerX - (cardW * 0.5)
	local y = br.Y + 2

	local iconAsset = resolveToolIcon(tool)
	if iconAsset ~= "" then
		local iconSize = 8
		entry.toolIcon.Image = iconAsset
		entry.toolIcon.Size = UDim2.fromOffset(iconSize, iconSize)
		entry.toolIcon.Position = UDim2.fromOffset(1.5, math.floor((cardH - iconSize) * 0.5))
		entry.toolIcon.Visible = true
		entry.toolLabel.Position = UDim2.fromOffset(iconSize + 3, 0)
		entry.toolLabel.Size = UDim2.new(1, -(iconSize + 4.5), 1, 0)
		entry.toolLabel.TextXAlignment = Enum.TextXAlignment.Left
	else
		entry.toolIcon.Visible = false
		entry.toolLabel.Position = UDim2.fromOffset(2, 0)
		entry.toolLabel.Size = UDim2.new(1, -4, 1, 0)
		entry.toolLabel.TextXAlignment = Enum.TextXAlignment.Center
	end

	entry.toolLabel.Text = tool.Name
	entry.toolStroke.Color = color
	entry.toolCard.Position = UDim2.fromOffset(x, y)
	entry.toolCard.Size = UDim2.fromOffset(cardW, cardH)
	entry.toolCard.Visible = true
end

local function selectTab(tabName: string)
	if state.activeTab ~= tabName then
		state.activeTab = tabName
		saveConfig()
	end
	for name, page in pairs(tabPages) do
		page.Visible = (name == tabName)
	end
	for name, btn in pairs(tabButtons) do
		local active = (name == tabName)
		btn.BackgroundColor3 = active and Color3.fromRGB(64, 118, 224) or Color3.fromRGB(30, 34, 44)
		btn.TextColor3 = active and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(165, 174, 192)
	end
end

local function syncMenu()
	if mainPanel then
		mainPanel.Visible = state.menuOpen
	end
	if openButton then
		openButton.Visible = not state.menuOpen
	end

	local labels = {
		aimbot = "AIMBOT",
		wallCheck = "WALL CHECK",
		fov = "FOV RING",
		esp = "ESP MASTER",
		tracer = "TRACER",
		box = "BOX CORNER",
		healthBar = "HEALTH BAR",
		skeleton = "SKELETON",
		toolEsp = "TOOL ESP",
		hideOnDeadOrLobby = "HIDE DEAD/LOBBY",
	}
	for key, label in pairs(labels) do
		local btn = buttons[key]
		if btn then
			local on = state[key]
			btn.Text = label .. "  " .. (on and "ON" or "OFF")
			btn.BackgroundColor3 = on and Color3.fromRGB(35, 118, 76) or Color3.fromRGB(35, 39, 49)
			btn.BackgroundTransparency = on and 0.14 or 0.26
		end
	end

	if targetModeButton then
		local partName = getTargetPartName()
		local shortName = if partName == "HumanoidRootPart" then "ROOT" else "HEAD"
		targetModeButton.Text = "ALVO: " .. shortName
	end

	if insetModeButton then
		insetModeButton.Text = "ESP INSET: " .. string.upper(CONFIG.EspInsetMode)
	end

	if flipEspYButton then
		flipEspYButton.Text = "FLIP ESP Y  " .. (CONFIG.FlipEspY and "ON" or "OFF")
		flipEspYButton.BackgroundColor3 = CONFIG.FlipEspY and Color3.fromRGB(35, 118, 76) or Color3.fromRGB(35, 39, 49)
	end

	if fovValueLabel then
		fovValueLabel.Text = "FOV " .. tostring(CONFIG.FovRadius)
	end
	if smoothValueLabel then
		smoothValueLabel.Text = string.format("SMOOTH %.0f%%", CONFIG.Smoothness * 100)
	end

	if statusPill then
		local activeCount = 0
		for k, v in pairs(state) do
			if k ~= "menuOpen" and k ~= "activeTab" and v == true then
				activeCount += 1
			end
		end
		statusPill.Text = tostring(activeCount) .. " ON • AUTO-SAVE"
	end

	selectTab(state.activeTab)

	if not state.fov and fovUiCircle then
		fovUiCircle.Visible = false
	end
	if not state.esp then
		for _, entry in pairs(espCache) do
			hideEspEntry(entry)
		end
	end
end

local function setMenuOpen(open)
	state.menuOpen = open
	syncMenu()
	if open and mainPanel then
		task.defer(function()
			clampToViewport(mainPanel)
			saveConfig()
		end)
	elseif not open and openButton then
		task.defer(function()
			clampToViewport(openButton)
			saveConfig()
		end)
	else
		saveConfig()
	end
end

local function toggleFlag(key)
	state[key] = not state[key]
	syncMenu()
	saveConfig()
end

local function cycleTargetMode()
	CONFIG.TargetModeIndex = (CONFIG.TargetModeIndex % #TARGET_MODES) + 1
	syncMenu()
	saveConfig()
end

local function cycleEspInsetMode()
	local idx = table.find(ESP_INSET_MODES, CONFIG.EspInsetMode) or 1
	CONFIG.EspInsetMode = ESP_INSET_MODES[(idx % #ESP_INSET_MODES) + 1]
	syncMenu()
	saveConfig()
end

local function toggleFlipEspY()
	CONFIG.FlipEspY = not CONFIG.FlipEspY
	syncMenu()
	saveConfig()
end

local function adjustFov(delta)
	CONFIG.FovRadius = math.clamp(CONFIG.FovRadius + delta, CONFIG.FovMin, CONFIG.FovMax)
	syncMenu()
	saveConfig()
end

local function adjustSmooth(delta)
	CONFIG.Smoothness = math.clamp(math.round((CONFIG.Smoothness + delta) * 100) / 100, CONFIG.SmoothMin, CONFIG.SmoothMax)
	syncMenu()
	saveConfig()
end

local function createSectionLabel(parent, text, order)
	local lbl = Instance.new("TextLabel")
	lbl.LayoutOrder = order
	lbl.Size = UDim2.new(1, 0, 0, 18)
	lbl.BackgroundTransparency = 1
	lbl.Text = string.upper(text)
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.TextColor3 = Color3.fromRGB(135, 152, 186)
	lbl.Font = Enum.Font.GothamBold
	lbl.TextSize = 10
	lbl.ZIndex = 12
	lbl.Parent = parent
	return lbl
end

local function createToggleRow(parent, key, rowH, order)
	local btn = Instance.new("TextButton")
	btn.LayoutOrder = order
	btn.Size = UDim2.new(1, 0, 0, rowH)
	btn.BackgroundColor3 = Color3.fromRGB(35, 39, 49)
	btn.BackgroundTransparency = 0.26
	btn.TextColor3 = Color3.fromRGB(242, 246, 252)
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = isTouchDevice and 11 or 10.5
	btn.AutoButtonColor = false
	btn.ZIndex = 12
	btn.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 7)
	corner.Parent = btn

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(75, 84, 102)
	stroke.Thickness = 0.8
	stroke.Transparency = 0.55
	stroke.Parent = btn

	btn.MouseButton1Click:Connect(function()
		toggleFlag(key)
	end)

	buttons[key] = btn
end

local function createActionRow(parent, text, rowH, order, onClick)
	local btn = Instance.new("TextButton")
	btn.LayoutOrder = order
	btn.Size = UDim2.new(1, 0, 0, rowH)
	btn.BackgroundColor3 = Color3.fromRGB(45, 53, 72)
	btn.BackgroundTransparency = 0.18
	btn.TextColor3 = Color3.fromRGB(242, 246, 252)
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = isTouchDevice and 11 or 10.5
	btn.AutoButtonColor = false
	btn.Text = text
	btn.ZIndex = 12
	btn.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 7)
	corner.Parent = btn

	btn.MouseButton1Click:Connect(onClick)
	return btn
end

local function createStepperRow(parent, prefix, rowH, order, onMinus, onPlus)
	local row = Instance.new("Frame")
	row.LayoutOrder = order
	row.Size = UDim2.new(1, 0, 0, rowH)
	row.BackgroundTransparency = 1
	row.ZIndex = 12
	row.Parent = parent

	local btnW = isTouchDevice and 38 or 30

	local minusBtn = Instance.new("TextButton")
	minusBtn.Size = UDim2.fromOffset(btnW, rowH)
	minusBtn.Position = UDim2.fromOffset(0, 0)
	minusBtn.BackgroundColor3 = Color3.fromRGB(48, 54, 68)
	minusBtn.TextColor3 = Color3.fromRGB(242, 246, 252)
	minusBtn.Font = Enum.Font.GothamBold
	minusBtn.TextSize = isTouchDevice and 15 or 13
	minusBtn.Text = "-"
	minusBtn.AutoButtonColor = false
	minusBtn.ZIndex = 12
	minusBtn.Parent = row

	local mCorner = Instance.new("UICorner")
	mCorner.CornerRadius = UDim.new(0, 7)
	mCorner.Parent = minusBtn

	local valLabel = Instance.new("TextLabel")
	valLabel.Size = UDim2.new(1, -(btnW * 2 + 8), 1, 0)
	valLabel.Position = UDim2.fromOffset(btnW + 4, 0)
	valLabel.BackgroundColor3 = Color3.fromRGB(28, 32, 40)
	valLabel.BackgroundTransparency = 0.2
	valLabel.TextColor3 = Color3.fromRGB(242, 246, 252)
	valLabel.Font = Enum.Font.GothamBold
	valLabel.TextSize = isTouchDevice and 11 or 10.5
	valLabel.Text = prefix
	valLabel.ZIndex = 12
	valLabel.Parent = row

	local vCorner = Instance.new("UICorner")
	vCorner.CornerRadius = UDim.new(0, 7)
	vCorner.Parent = valLabel

	local plusBtn = Instance.new("TextButton")
	plusBtn.Size = UDim2.fromOffset(btnW, rowH)
	plusBtn.Position = UDim2.new(1, -btnW, 0, 0)
	plusBtn.BackgroundColor3 = Color3.fromRGB(48, 54, 68)
	plusBtn.TextColor3 = Color3.fromRGB(242, 246, 252)
	plusBtn.Font = Enum.Font.GothamBold
	plusBtn.TextSize = isTouchDevice and 15 or 13
	plusBtn.Text = "+"
	plusBtn.AutoButtonColor = false
	plusBtn.ZIndex = 12
	plusBtn.Parent = row

	local pCorner = Instance.new("UICorner")
	pCorner.CornerRadius = UDim.new(0, 7)
	pCorner.Parent = plusBtn

	minusBtn.MouseButton1Click:Connect(onMinus)
	plusBtn.MouseButton1Click:Connect(onPlus)

	return valLabel
end

local function createTabPage(parent, name, rowH, gap)
	local page = Instance.new("ScrollingFrame")
	page.Name = name .. "Page"
	page.Size = UDim2.fromScale(1, 1)
	page.BackgroundTransparency = 1
	page.BorderSizePixel = 0
	page.ScrollBarThickness = isTouchDevice and 5 or 3.5
	page.ScrollBarImageColor3 = Color3.fromRGB(115, 132, 168)
	page.ScrollingDirection = Enum.ScrollingDirection.Y
	page.ElasticBehavior = Enum.ElasticBehavior.Always
	page.Active = true
	page.Visible = false
	page.ZIndex = 12
	page.Parent = parent

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, gap)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = page

	local pad = Instance.new("UIPadding")
	pad.PaddingRight = UDim.new(0, isTouchDevice and 7 or 5)
	pad.PaddingBottom = UDim.new(0, 6)
	pad.Parent = page

	layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
		page.CanvasSize = UDim2.fromOffset(0, layout.AbsoluteContentSize.Y + 8)
	end)

	tabPages[name] = page
	return page
end

local nucleusWindow = nil
local Nucleus = nil
local antiAfkEnabled = false
local antiAfkConnection = nil

local function applyPreset(name)
	if name == "SAFE" then
		state.aimbot = false
		state.wallCheck = false
		state.fov = false
		state.esp = true
		state.tracer = false
		state.box = true
		state.healthBar = true
		state.skeleton = false
		state.toolEsp = false
	elseif name == "LEGIT" then
		state.aimbot = true
		state.wallCheck = true
		state.fov = true
		state.esp = false
		state.tracer = false
		state.box = false
		state.healthBar = false
		state.skeleton = false
		state.toolEsp = false
	elseif name == "ESP" then
		state.aimbot = false
		state.wallCheck = false
		state.fov = false
		state.esp = true
		state.tracer = true
		state.box = true
		state.healthBar = true
		state.skeleton = true
		state.toolEsp = true
	end
	saveConfig()
	if Nucleus and Nucleus.Notify then
		Nucleus:Notify({Title = "Snow Hub", Content = "Preset " .. name .. " aplicado.", Type = "Success", Duration = 3})
	end
end

local function setAntiAfk(enabled)
	antiAfkEnabled = enabled
	if antiAfkConnection then
		antiAfkConnection:Disconnect()
		antiAfkConnection = nil
	end
	if enabled then
		local VirtualUser = game:GetService("VirtualUser")
		antiAfkConnection = localPlayer.Idled:Connect(function()
			pcall(function()
				VirtualUser:CaptureController()
				VirtualUser:ClickButton2(Vector2.new())
			end)
		end)
	end
end

local function panicMode()
	state.aimbot = false
	state.wallCheck = false
	state.fov = false
	state.esp = false
	state.tracer = false
	state.box = false
	state.healthBar = false
	state.skeleton = false
	state.toolEsp = false
	setAntiAfk(false)
	saveConfig()
	for _, entry in pairs(espCache) do
		hideEspEntry(entry)
	end
	if Nucleus and Nucleus.Notify then
		Nucleus:Notify({Title = "Snow Hub", Content = "Panic ativado: recursos desativados.", Type = "Warning", Duration = 4})
	end
end

local function createGui()
	loadSavedConfig()
	local parent = getGuiParent()
	local old = parent:FindFirstChild("McKevinHubGui")
	if old then old:Destroy() end

	local overlay = Instance.new("ScreenGui")
	overlay.Name = "McKevinHubGui"
	overlay.ResetOnSpawn = false
	overlay.IgnoreGuiInset = true
	overlay.DisplayOrder = 9998
	overlay.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	overlay.Parent = parent
	guiRoot = overlay

	local layer = Instance.new("Frame")
	layer.Name = "EspLayer"
	layer.Size = UDim2.fromScale(1, 1)
	layer.BackgroundTransparency = 1
	layer.ZIndex = 1
	layer.Parent = overlay
	espLayer = layer

	local ring = Instance.new("Frame")
	ring.Name = "FovRing"
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.BackgroundTransparency = 1
	ring.BorderSizePixel = 0
	ring.Visible = false
	ring.ZIndex = 5
	ring.Parent = overlay
	local ringCorner = Instance.new("UICorner")
	ringCorner.CornerRadius = UDim.new(1, 0)
	ringCorner.Parent = ring
	local ringStroke = Instance.new("UIStroke")
	ringStroke.Color = CONFIG.FovColor
	ringStroke.Thickness = 1.5
	ringStroke.Parent = ring
	fovUiCircle = ring

	local ok, library = pcall(function()
		return loadstring(game:HttpGet("https://github.com/hassanxzayn-lua/Nucleus-UI/releases/latest/download/NucleusUI.lua"))()
	end)
	if not ok or not library then
		warn("[Mc Kevin Hub] Não foi possível carregar a Nucleus UI: " .. tostring(library))
		return
	end
	Nucleus = library
	nucleusWindow = Nucleus:CreateWindow("Mc Kevin Hub", "Snow Hub Edition")

	local combat = nucleusWindow:Tab("Combat", "crosshair")
	combat:Section("Aimbot original")
	combat:Toggle("Aimbot", state.aimbot, function(value)
		state.aimbot = value
		saveConfig()
	end)
	combat:Toggle("Wall Check", state.wallCheck, function(value)
		state.wallCheck = value
		saveConfig()
	end)
	combat:Toggle("FOV Ring", state.fov, function(value)
		state.fov = value
		saveConfig()
	end)
	combat:Paragraph("Preservação", "A lógica original de seleção e movimentação da câmera foi mantida. A tecla Q continua alternando o aimbot.")

	local visuals = nucleusWindow:Tab("Visuals", "eye")
	visuals:Section("ESP")
	visuals:Toggle("ESP Master", state.esp, function(value)
		state.esp = value
		saveConfig()
	end)
	visuals:Toggle("Corner Box", state.box, function(value)
		state.box = value
		saveConfig()
	end)
	visuals:Toggle("Skeleton R6/R15", state.skeleton, function(value)
		state.skeleton = value
		saveConfig()
	end)
	visuals:Toggle("Health Bar", state.healthBar, function(value)
		state.healthBar = value
		saveConfig()
	end)
	visuals:Toggle("Tracer", state.tracer, function(value)
		state.tracer = value
		saveConfig()
	end)
	visuals:Toggle("Tool ESP", state.toolEsp, function(value)
		state.toolEsp = value
		saveConfig()
	end)
	visuals:Toggle("Hide Dead / Lobby", state.hideOnDeadOrLobby, function(value)
		state.hideOnDeadOrLobby = value
		saveConfig()
	end)

	local utilities = nucleusWindow:Tab("Utilities", "wrench")
	utilities:Section("Utilidades")
	utilities:Toggle("Anti-AFK", false, function(value) setAntiAfk(value) end)
	utilities:Button("Panic - desativar tudo", function() panicMode() end)
	utilities:Paragraph("Atalho", "Pressione Q para alternar o aimbot. O Panic desativa os recursos do hub e o Anti-AFK.")

	local presets = nucleusWindow:Tab("Presets", "sliders-horizontal")
	presets:Section("Perfis rápidos")
	presets:Button("SAFE", function() applyPreset("SAFE") end)
	presets:Button("LEGIT", function() applyPreset("LEGIT") end)
	presets:Button("ESP", function() applyPreset("ESP") end)

	local settings = nucleusWindow:Tab("Settings", "settings")
	settings:Section("Configuração")
	settings:Button("Salvar configuração", function()
		saveConfig()
		Nucleus:Notify({Title = "Mc Kevin Hub", Content = "Configuração salva.", Type = "Success", Duration = 3})
	end)
	settings:Button("Recarregar interface", function()
		if nucleusWindow and nucleusWindow.Destroy then nucleusWindow:Destroy() end
		createGui()
	end)
	settings:Paragraph("Arquivo", "Salvamento: mckevin_hub_config.json (quando writefile/readfile estiverem disponíveis).")
end

local function isLocalPlayerAliveInMatch()
	if not state.hideOnDeadOrLobby then
		return true
	end
	local char = localPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	return char ~= nil and hum ~= nil and hum.Health > 0
end

local function isEnemy(player)
	if player == localPlayer then
		return false
	end
	if CONFIG.TeamCheck and localPlayer.Team and player.Team == localPlayer.Team then
		return false
	end
	return true
end

local function getCharacterParts(char)
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then
		return nil, nil, nil
	end
	local preferredName = getTargetPartName()
	local targetPart = char:FindFirstChild(preferredName)
	if not (targetPart and targetPart:IsA("BasePart")) then
		targetPart = char:FindFirstChild("Head")
	end
	if not (targetPart and targetPart:IsA("BasePart")) then
		targetPart = char:FindFirstChild("UpperTorso") or char:FindFirstChild("Torso") or char:FindFirstChild("HumanoidRootPart")
	end
	local head = char:FindFirstChild("Head")
	return hum, targetPart, if head and head:IsA("BasePart") then head else targetPart
end

local function isPartVisible(camera, targetPart, char)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local filter = { char }
	if localPlayer.Character then
		table.insert(filter, localPlayer.Character)
	end
	params.FilterDescendantsInstances = filter
	local origin = camera.CFrame.Position
	return Workspace:Raycast(origin, targetPart.Position - origin, params) == nil
end

local function getBounds(camera, char)
	local minX, minY = math.huge, math.huge
	local maxX, maxY = -math.huge, -math.huge
	local found = false
	for _, part in ipairs(char:GetChildren()) do
		if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
			local pos, z, onScreen = worldToScreen(camera, part.Position)
			if onScreen and z > 0 then
				found = true
				minX = math.min(minX, pos.X)
				minY = math.min(minY, pos.Y)
				maxX = math.max(maxX, pos.X)
				maxY = math.max(maxY, pos.Y)
			end
		end
	end
	if not found then
		return nil, nil
	end
	return Vector2.new(minX, minY), Vector2.new(maxX, maxY)
end

local function drawCornerBox(corners, tl, br, color)
	local w = br.X - tl.X
	local h = br.Y - tl.Y
	local sx = math.max(5, w * 0.22)
	local sy = math.max(5, h * 0.22)
	local thickness = isTouchDevice and 2 or 1.5

	local segs = {
		{ tl, Vector2.new(tl.X + sx, tl.Y) },
		{ tl, Vector2.new(tl.X, tl.Y + sy) },
		{ Vector2.new(br.X, tl.Y), Vector2.new(br.X - sx, tl.Y) },
		{ Vector2.new(br.X, tl.Y), Vector2.new(br.X, tl.Y + sy) },
		{ Vector2.new(tl.X, br.Y), Vector2.new(tl.X + sx, br.Y) },
		{ Vector2.new(tl.X, br.Y), Vector2.new(tl.X, br.Y - sy) },
		{ br, Vector2.new(br.X - sx, br.Y) },
		{ br, Vector2.new(br.X, br.Y - sy) },
	}
	for i = 1, 8 do
		drawUiLine(corners[i], segs[i][1], segs[i][2], thickness, color)
	end
end

local function drawSkeleton(camera, char, bones, color)
	local hum = char:FindFirstChildOfClass("Humanoid")
	local rig = (hum and hum.RigType == Enum.HumanoidRigType.R6) and R6_BONES or R15_BONES
	local thickness = isTouchDevice and 1.5 or 1.25

	for i, line in ipairs(bones) do
		local pair = rig[i]
		if not pair then
			line.Visible = false
			continue
		end
		local a = char:FindFirstChild(pair[1])
		local b = char:FindFirstChild(pair[2])
		if not (a and b and a:IsA("BasePart") and b:IsA("BasePart")) then
			line.Visible = false
			continue
		end
		local pa, za, onA = worldToScreen(camera, a.Position)
		local pb, zb, onB = worldToScreen(camera, b.Position)
		if not (onA and onB and za > 0 and zb > 0) then
			line.Visible = false
			continue
		end
		drawUiLine(line, pa, pb, thickness, color)
	end
end

local function drawHealthBar(entry, hum, tl, br)
	if not state.healthBar or not hum or hum.MaxHealth <= 0 then
		entry.healthBg.Visible = false
		return
	end
	local h = math.max(1, br.Y - tl.Y)
	local barW = isTouchDevice and 5 or 4
	local gapX = 4
	local x = math.max(2, tl.X - gapX - barW)

	local ratio = math.clamp(hum.Health / hum.MaxHealth, 0, 1)
	entry.healthBg.Position = UDim2.fromOffset(x, tl.Y)
	entry.healthBg.Size = UDim2.fromOffset(barW, h)
	entry.healthBg.Visible = true

	entry.healthFill.Size = UDim2.fromScale(1, ratio)
	entry.healthFill.BackgroundColor3 = getHealthBarColor(ratio)
end

local function updateEsp(camera)
	if not state.esp or not espLayer or not isLocalPlayerAliveInMatch() then
		for _, entry in pairs(espCache) do
			hideEspEntry(entry)
		end
		return
	end

	local camPos = camera.CFrame.Position
	local topCenter = Vector2.new(camera.ViewportSize.X * 0.5, 0)
	local thickness = isTouchDevice and 1.5 or 1.25

	for _, player in ipairs(Players:GetPlayers()) do
		local char = player.Character
		local hum, targetPart, head = nil, nil, nil
		if isEnemy(player) then
			hum, targetPart, head = getCharacterParts(char)
		end
		if not hum or not targetPart or (targetPart.Position - camPos).Magnitude > CONFIG.MaxDistance then
			hideEspEntry(espCache[player])
			continue
		end

		local entry = espCache[player] or createEspEntry(player)
		local visible = isPartVisible(camera, targetPart, char)
		local color = visible and CONFIG.VisibleColor or CONFIG.HiddenColor

		local tracerPart = head or targetPart
		local hp, hz, onH = worldToScreen(camera, tracerPart.Position)
		if state.tracer and onH and hz > 0 then
			drawUiLine(entry.tracer, topCenter, hp, thickness, color)
		else
			entry.tracer.Visible = false
		end

		local tl, br = getBounds(camera, char)
		if tl and br then
			if state.box then
				drawCornerBox(entry.corners, tl, br, color)
			else
				for _, l in ipairs(entry.corners) do
					l.Visible = false
				end
			end
			drawHealthBar(entry, hum, tl, br)
			drawToolEsp(entry, char, tl, br, color)
		else
			for _, l in ipairs(entry.corners) do
				l.Visible = false
			end
			entry.healthBg.Visible = false
			entry.toolCard.Visible = false
		end

		if state.skeleton then
			drawSkeleton(camera, char, entry.bones, color)
		else
			for _, l in ipairs(entry.bones) do
				l.Visible = false
			end
		end
	end
end

local function getAimScreenPoint(camera)
	local vp = camera.ViewportSize
	local x = vp.X * 0.5 + CONFIG.FovScreenOffsetX
	local y = vp.Y * 0.5 + CONFIG.FovScreenOffsetY
	if CONFIG.ShiftLockComp and localPlayer.Character then
		local hum = localPlayer.Character:FindFirstChildOfClass("Humanoid")
		if hum then
			x += hum.CameraOffset.X * 35
		end
	end
	return Vector2.new(x, y)
end

local function updateFov(camera)
	local aimPoint = getAimScreenPoint(camera)
	if not state.fov or not fovUiCircle or not isLocalPlayerAliveInMatch() then
		if fovUiCircle then
			fovUiCircle.Visible = false
		end
		return
	end
	local diam = CONFIG.FovRadius * 2
	fovUiCircle.Size = UDim2.fromOffset(diam, diam)
	fovUiCircle.Position = UDim2.fromOffset(aimPoint.X, aimPoint.Y)
	fovUiCircle.Visible = true
end

local function getBestTarget(camera)
	local aimPoint = getAimScreenPoint(camera)
	local camPos = camera.CFrame.Position
	local best = nil
	local bestDist = CONFIG.FovRadius

	for _, player in ipairs(Players:GetPlayers()) do
		if not isEnemy(player) then
			continue
		end
		local char = player.Character
		local _, targetPart = getCharacterParts(char)
		if not targetPart or (targetPart.Position - camPos).Magnitude > CONFIG.MaxDistance then
			continue
		end
		local pos, z, onScreen = worldToScreen(camera, targetPart.Position)
		if not onScreen or z <= 0 then
			continue
		end
		local dist = (pos - aimPoint).Magnitude
		if dist > bestDist then
			continue
		end
		if state.wallCheck and not isPartVisible(camera, targetPart, char) then
			continue
		end
		bestDist = dist
		best = targetPart
	end
	return best
end

Players.PlayerRemoving:Connect(destroyEsp)
createGui()

UserInputService.InputBegan:Connect(function(input, gp)
	if not gp and input.KeyCode == CONFIG.ToggleKey then
		toggleFlag("aimbot")
	end
end)

local BIND_NAME = "McKevinHub_Loop"
pcall(function()
	RunService:UnbindFromRenderStep(BIND_NAME)
end)

RunService:BindToRenderStep(BIND_NAME, Enum.RenderPriority.Camera.Value + 1, function()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end

	updateFov(camera)
	updateEsp(camera)

	if state.aimbot and isLocalPlayerAliveInMatch() then
		local target = getBestTarget(camera)
		if target then
			local cur = camera.CFrame
			local offsetWorld = cur.RightVector * CONFIG.AimOffsetX
			local goal = CFrame.lookAt(cur.Position, target.Position + offsetWorld)
			camera.CFrame = cur:Lerp(goal, CONFIG.Smoothness)
		end
	end
end)