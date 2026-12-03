if _G.SECRET_HUB_LOADED then
	pcall(function()
		if _G.SECRET_HUB_GUI then
			_G.SECRET_HUB_GUI:Destroy()
		end
	end)
end
_G.SECRET_HUB_LOADED = true

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local CoreGui = game:GetService("CoreGui")

local player = Players.LocalPlayer
local mouse = player:GetMouse()

-- สถานะฟีเจอร์ (Aimlock & Auto Fire เริ่มต้นเป็น OFF กดเปิด/ปิดเองได้อิสระ)
local aimLock = false
local wallCheck = true
local teamCheck = true
local smoothness = 0.05
local mouseAssist = true
local aimTolerance = 22

local autoFireInFOV = false
local fireRate = 25
local lastShotTime = 0
local isFiring = false

local keyXTpBehind = true
local keyLTpLoop = true
local keyZKillOnce = true
local tpBackDistance = 3.2
local tpBurstShots = 10
local tpKillActive = false
local tpKillAllRunning = false
local tpKillDelay = 0.18
local lastTpTime = 0
local savedReturnCFrame = nil

local fovSize = 150
local showFov = true

local espCharacter = false
local espName = false
local espTeamCheck = true

local invisibleEnabled = false
local wasInvisible = false
local savedPartTransparency = {}

local thirdPersonEnabled = false
local wasThirdPerson = false
local savedCameraMode = nil
local savedMinZoom = nil
local savedMaxZoom = nil

local godModeEnabled = false
local speedEnabled = false
local walkSpeedValue = 28

local spin360Enabled = false
local spinSpeed = 18

local flying = false
local noclip = false
local flySpeed = 50
local wasFlying = false
local wasNoclip = false

local currentLockedPlayer = nil

local toggleAutoTpLoop
local updateTpLoopButtonVisual

-- Drawing FOV Circle (ถ้า Executor รองรับ)
local fovCircle
local drawingOk = false
if type(Drawing) == "table" and type(Drawing.new) == "function" then
	drawingOk = pcall(function()
		fovCircle = Drawing.new("Circle")
		fovCircle.Visible = showFov
		fovCircle.Radius = fovSize
		fovCircle.Thickness = 2
		fovCircle.NumSides = 64
		fovCircle.Filled = false
		fovCircle.Color = Color3.fromRGB(0, 255, 170)
		fovCircle.Transparency = 1
	end)
end

local highlights = {}
local nameTags = {}

local function isSameTeam(targetPlayer)
	if not player.Team or not targetPlayer.Team then
		return false
	end
	return player.Team == targetPlayer.Team
end

local function clearPlayerESP(targetPlayer)
	if highlights[targetPlayer] then
		pcall(function()
			highlights[targetPlayer]:Destroy()
		end)
		highlights[targetPlayer] = nil
	end

	if nameTags[targetPlayer] then
		pcall(function()
			nameTags[targetPlayer]:Remove()
		end)
		nameTags[targetPlayer] = nil
	end
end

local function ensureHighlight(targetPlayer, character)
	if not character then
		return nil
	end
	local hl = highlights[targetPlayer]
	if not hl or not hl.Parent then
		local ok, created = pcall(function()
			local h = Instance.new("Highlight")
			h.Name = "SecretHub_ESP_" .. targetPlayer.Name
			h.FillTransparency = 0.55
			h.OutlineTransparency = 0
			h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
			pcall(function()
				h.Parent = CoreGui
			end)
			if not h.Parent then
				h.Parent = character
			end
			return h
		end)
		if ok and created then
			hl = created
			highlights[targetPlayer] = hl
		end
	end
	if hl then
		pcall(function()
			hl.Adornee = character
		end)
	end
	return hl
end

local function ensureNameTag(targetPlayer)
	if not drawingOk then
		return nil
	end
	if not nameTags[targetPlayer] then
		local ok, tag = pcall(function()
			local t = Drawing.new("Text")
			t.Size = 15
			t.Center = true
			t.Outline = true
			t.OutlineColor = Color3.fromRGB(0, 0, 0)
			t.Color = Color3.fromRGB(255, 255, 255)
			t.Visible = false
			return t
		end)
		if ok and tag then
			nameTags[targetPlayer] = tag
		end
	end
	return nameTags[targetPlayer]
end

local function resetCharacterCollisions(character, state)
	if not character then
		return
	end
	for _, part in ipairs(character:GetDescendants()) do
		if part:IsA("BasePart") then
			part.CanCollide = state
		end
	end
end

local function applyCharacterVisibility(character, hide)
	if not character then
		return
	end
	if hide then
		for _, obj in ipairs(character:GetDescendants()) do
			if obj:IsA("BasePart") and obj.Name ~= "HumanoidRootPart" then
				if savedPartTransparency[obj] == nil then
					savedPartTransparency[obj] = obj.Transparency
				end
				pcall(function()
					obj.Transparency = 1
					obj.LocalTransparencyModifier = 1
				end)
			elseif obj:IsA("Decal") then
				if savedPartTransparency[obj] == nil then
					savedPartTransparency[obj] = obj.Transparency
				end
				pcall(function()
					obj.Transparency = 1
				end)
			end
		end
	else
		for obj, origTrans in pairs(savedPartTransparency) do
			if obj and obj.Parent then
				pcall(function()
					obj.Transparency = origTrans
					if obj:IsA("BasePart") then
						obj.LocalTransparencyModifier = 0
					end
				end)
			end
		end
		table.clear(savedPartTransparency)
	end
end

local function applyThirdPersonView(enable)
	pcall(function()
		if enable then
			if savedCameraMode == nil then
				savedCameraMode = player.CameraMode
			end
			if savedMinZoom == nil then
				savedMinZoom = player.CameraMinZoomDistance
			end
			if savedMaxZoom == nil then
				savedMaxZoom = player.CameraMaxZoomDistance
			end
			player.CameraMode = Enum.CameraMode.Classic
			player.CameraMinZoomDistance = 8
			player.CameraMaxZoomDistance = 16
		else
			if savedCameraMode ~= nil then
				player.CameraMode = savedCameraMode
				savedCameraMode = nil
			end
			if savedMinZoom ~= nil then
				player.CameraMinZoomDistance = savedMinZoom
				savedMinZoom = nil
			end
			if savedMaxZoom ~= nil then
				player.CameraMaxZoomDistance = savedMaxZoom
				savedMaxZoom = nil
			end
		end
	end)
end

local function isTargetVisible(targetCharacter, targetHead)
	if not wallCheck then
		return true
	end

	local camera = workspace.CurrentCamera
	if not camera or not targetCharacter or not targetHead then
		return false
	end

	local origin = camera.CFrame.Position
	local direction = targetHead.Position - origin

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.IgnoreWater = true

	local ignoreList = { camera }
	if player.Character then
		table.insert(ignoreList, player.Character)
	end
	rayParams.FilterDescendantsInstances = ignoreList

	local result = workspace:Raycast(origin, direction, rayParams)
	if not result then
		return true
	end

	if result.Instance:IsDescendantOf(targetCharacter) then
		return true
	end

	if result.Instance.Transparency >= 0.85 or not result.Instance.CanCollide then
		table.insert(ignoreList, result.Instance)
		rayParams.FilterDescendantsInstances = ignoreList
		local secondResult = workspace:Raycast(origin, direction, rayParams)
		if not secondResult or secondResult.Instance:IsDescendantOf(targetCharacter) then
			return true
		end
	end

	return false
end

local function isValidTargetPlayer(targetPlayer, maxRadius, ignoreFovAndWall)
	if not targetPlayer or targetPlayer == player then
		return nil, math.huge
	end
	if teamCheck and isSameTeam(targetPlayer) then
		return nil, math.huge
	end

	local character = targetPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local head = character and character:FindFirstChild("Head")
	local root = character and character:FindFirstChild("HumanoidRootPart")

	if not character or not humanoid or humanoid.Health <= 0 or not head or not head:IsA("BasePart") or not root then
		return nil, math.huge
	end

	if character:FindFirstChildOfClass("ForceField") then
		return nil, math.huge
	end

	local myRoot = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if ignoreFovAndWall then
		local dist3D = myRoot and (root.Position - myRoot.Position).Magnitude or 0
		return head, dist3D
	end

	local camera = workspace.CurrentCamera
	if not camera then
		return nil, math.huge
	end

	local center = Vector2.new(camera.ViewportSize.X / 2, camera.ViewportSize.Y / 2)
	local screenPos, onScreen = camera:WorldToViewportPoint(head.Position)
	if not onScreen or screenPos.Z <= 0 then
		return nil, math.huge
	end

	local distFromCenter = (Vector2.new(screenPos.X, screenPos.Y) - center).Magnitude
	if distFromCenter > maxRadius then
		return nil, math.huge
	end

	if not isTargetVisible(character, head) then
		return nil, math.huge
	end

	return head, distFromCenter
end

local function resolveTargetHead()
	if currentLockedPlayer then
		local stickyHead = isValidTargetPlayer(currentLockedPlayer, fovSize * 1.15, false)
		if stickyHead then
			return stickyHead
		else
			currentLockedPlayer = nil
		end
	end

	local bestPlayer = nil
	local bestHead = nil
	local shortestDist = fovSize

	for _, targetPlayer in ipairs(Players:GetPlayers()) do
		local head, dist = isValidTargetPlayer(targetPlayer, shortestDist, false)
		if head and dist < shortestDist then
			shortestDist = dist
			bestHead = head
			bestPlayer = targetPlayer
		end
	end

	currentLockedPlayer = bestPlayer
	return bestHead
end

local function findNearestEnemyForTP()
	if currentLockedPlayer then
		local lockedHead = isValidTargetPlayer(currentLockedPlayer, math.huge, true)
		if lockedHead then
			return currentLockedPlayer, lockedHead
		end
	end

	local nearestPlayer = nil
	local nearestHead = nil
	local nearestDist = math.huge

	for _, targetPlayer in ipairs(Players:GetPlayers()) do
		local head, dist = isValidTargetPlayer(targetPlayer, math.huge, true)
		if head and dist < nearestDist then
			nearestDist = dist
			nearestHead = head
			nearestPlayer = targetPlayer
		end
	end

	return nearestPlayer, nearestHead
end

local function guideMouseToHead(targetHead, screenPos)
	if not mouseAssist or not targetHead then
		return
	end

	pcall(function()
		if mouse then
			mouse.TargetFilter = player.Character
		end
	end)

	if type(mousemoverel) == "function" and screenPos then
		local camera = workspace.CurrentCamera
		if camera then
			local center = Vector2.new(camera.ViewportSize.X / 2, camera.ViewportSize.Y / 2)
			local deltaX = (screenPos.X - center.X) * 0.55
			local deltaY = (screenPos.Y - center.Y) * 0.55
			if math.abs(deltaX) > 0.5 or math.abs(deltaY) > 0.5 then
				pcall(function()
					mousemoverel(deltaX, deltaY)
				end)
			end
		end
	end
end

local function fireOnce()
	if isFiring then
		return
	end
	isFiring = true

	local character = player.Character
	local tool = character and character:FindFirstChildOfClass("Tool")
	if tool then
		pcall(function()
			tool:Activate()
		end)
	end

	if type(mouse1press) == "function" and type(mouse1release) == "function" then
		pcall(function()
			mouse1press()
			task.wait(0.01)
			mouse1release()
		end)
	elseif type(mouse1click) == "function" then
		pcall(function()
			mouse1click()
		end)
	end

	isFiring = false
end

local function positionBehindAndAim(targetPlayer, targetHead)
	local myRoot = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	local enemyRoot = targetPlayer and targetPlayer.Character and targetPlayer.Character:FindFirstChild("HumanoidRootPart")
	if not myRoot or not enemyRoot or not targetHead then
		return false
	end

	pcall(function()
		local backOffset = -enemyRoot.CFrame.LookVector * tpBackDistance
		local destPos = enemyRoot.Position + backOffset + Vector3.new(0, 0.35, 0)
		myRoot.CFrame = CFrame.lookAt(destPos, targetHead.Position)
		myRoot.AssemblyLinearVelocity = Vector3.zero

		local camera = workspace.CurrentCamera
		if camera then
			camera.CFrame = CFrame.lookAt(camera.CFrame.Position, targetHead.Position)
		end
	end)
	return true
end

local function teleportBehindAndFire(targetPlayer, targetHead)
	local enemyHum = targetPlayer and targetPlayer.Character and targetPlayer.Character:FindFirstChildOfClass("Humanoid")
	if not enemyHum or not targetHead then
		return
	end

	currentLockedPlayer = targetPlayer

	task.spawn(function()
		local stepDelay = math.clamp(1 / math.max(fireRate, 1), 0.02, 0.15)
		for _ = 1, tpBurstShots do
			if not enemyHum or enemyHum.Health <= 0 then
				break
			end
			if not positionBehindAndAim(targetPlayer, targetHead) then
				break
			end
			fireOnce()
			task.wait(stepDelay)
		end
	end)
end

-- ฟังก์ชันแยก: ไล่เก็บศัตรูทีละตัวจนหมดในรอบเดียว (กด Z หรือกดปุ่มในเมนู)
local function triggerTpKillAllOnce()
	if tpKillAllRunning then
		return
	end
	tpKillAllRunning = true

	task.spawn(function()
		local myRoot = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		local returnCFrame = myRoot and myRoot.CFrame or nil
		local stepDelay = math.clamp(1 / math.max(fireRate, 1), 0.02, 0.14)

		local queue = {}
		for _, p in ipairs(Players:GetPlayers()) do
			local head = isValidTargetPlayer(p, math.huge, true)
			if head then
				table.insert(queue, p)
			end
		end

		for _, targetPlayer in ipairs(queue) do
			currentLockedPlayer = targetPlayer

			local startWait = os.clock()
			while true do
				local head = isValidTargetPlayer(targetPlayer, math.huge, true)
				local enemyHum = targetPlayer.Character and targetPlayer.Character:FindFirstChildOfClass("Humanoid")
				if not head or not enemyHum or enemyHum.Health <= 0 then
					break
				end
				if (os.clock() - startWait) > 2.2 then
					break
				end

				if not positionBehindAndAim(targetPlayer, head) then
					break
				end
				fireOnce()
				task.wait(stepDelay)
			end

			task.wait(math.max(tpKillDelay, 0.08))
		end

		currentLockedPlayer = nil
		local curRoot = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if returnCFrame and curRoot then
			pcall(function()
				curRoot.CFrame = returnCFrame
				curRoot.AssemblyLinearVelocity = Vector3.zero
			end)
		end

		tpKillAllRunning = false
	end)
end

toggleAutoTpLoop = function(state)
	tpKillActive = state
	local myRoot = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if tpKillActive and myRoot then
		savedReturnCFrame = myRoot.CFrame
	elseif not tpKillActive and savedReturnCFrame and myRoot then
		pcall(function()
			myRoot.CFrame = savedReturnCFrame
		end)
		savedReturnCFrame = nil
	end
	if updateTpLoopButtonVisual then
		updateTpLoopButtonVisual(tpKillActive)
	end
end

-- สร้าง ScreenGui หลัก
local screenGui = Instance.new("ScreenGui")
screenGui.Name = "SecretHubNativeUI"
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = true

local parentOk = pcall(function()
	screenGui.Parent = CoreGui
end)
if not parentOk or not screenGui.Parent then
	screenGui.Parent = player:WaitForChild("PlayerGui")
end
_G.SECRET_HUB_GUI = screenGui

-- ปุ่มเปิด/ปิดหน้าต่างลอย
local openBtn = Instance.new("TextButton")
openBtn.Name = "OpenToggleButton"
openBtn.Size = UDim2.new(0, 110, 0, 34)
openBtn.Position = UDim2.new(0, 14, 0, 140)
openBtn.BackgroundColor3 = Color3.fromRGB(28, 30, 38)
openBtn.TextColor3 = Color3.fromRGB(0, 255, 170)
openBtn.Font = Enum.Font.GothamBold
openBtn.TextSize = 13
openBtn.Text = "SECRET HUB"
openBtn.BorderSizePixel = 0
openBtn.Parent = screenGui

-- กรอบหน้าต่างหลัก
local mainFrame = Instance.new("Frame")
mainFrame.Name = "MainFrame"
mainFrame.Size = UDim2.new(0, 520, 0, 360)
mainFrame.Position = UDim2.new(0.5, -260, 0.5, -180)
mainFrame.BackgroundColor3 = Color3.fromRGB(20, 22, 28)
mainFrame.BorderSizePixel = 0
mainFrame.Active = true
mainFrame.Draggable = true
mainFrame.Parent = screenGui

-- แถบหัวข้อ
local topBar = Instance.new("Frame")
topBar.Size = UDim2.new(1, 0, 0, 38)
topBar.BackgroundColor3 = Color3.fromRGB(28, 31, 40)
topBar.BorderSizePixel = 0
topBar.Parent = mainFrame

local titleLabel = Instance.new("TextLabel")
titleLabel.Size = UDim2.new(1, -80, 1, 0)
titleLabel.Position = UDim2.new(0, 14, 0, 0)
titleLabel.BackgroundTransparency = 1
titleLabel.TextXAlignment = Enum.TextXAlignment.Left
titleLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
titleLabel.Font = Enum.Font.GothamBold
titleLabel.TextSize = 15
titleLabel.Text = "SECRET HUB"
titleLabel.Parent = topBar

local closeBtn = Instance.new("TextButton")
closeBtn.Size = UDim2.new(0, 32, 0, 26)
closeBtn.Position = UDim2.new(1, -40, 0.5, -13)
closeBtn.BackgroundColor3 = Color3.fromRGB(180, 50, 60)
closeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
closeBtn.Font = Enum.Font.GothamBold
closeBtn.TextSize = 13
closeBtn.Text = "X"
closeBtn.BorderSizePixel = 0
closeBtn.Parent = topBar

closeBtn.MouseButton1Click:Connect(function()
	mainFrame.Visible = false
end)

openBtn.MouseButton1Click:Connect(function()
	mainFrame.Visible = not mainFrame.Visible
end)

UIS.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if input.KeyCode == Enum.KeyCode.RightShift then
		mainFrame.Visible = not mainFrame.Visible
	elseif input.KeyCode == Enum.KeyCode.X and keyXTpBehind then
		local targetPlayer, targetHead = findNearestEnemyForTP()
		if targetPlayer and targetHead then
			teleportBehindAndFire(targetPlayer, targetHead)
		end
	elseif input.KeyCode == Enum.KeyCode.L and keyLTpLoop then
		toggleAutoTpLoop(not tpKillActive)
	elseif input.KeyCode == Enum.KeyCode.Z and keyZKillOnce then
		triggerTpKillAllOnce()
	end
end)

-- แถบแท็บซ้าย
local tabList = Instance.new("Frame")
tabList.Size = UDim2.new(0, 122, 1, -46)
tabList.Position = UDim2.new(0, 8, 0, 42)
tabList.BackgroundColor3 = Color3.fromRGB(25, 28, 36)
tabList.BorderSizePixel = 0
tabList.Parent = mainFrame

-- พื้นที่เนื้อหาขวา
local contentHolder = Instance.new("Frame")
contentHolder.Size = UDim2.new(1, -142, 1, -46)
contentHolder.Position = UDim2.new(0, 136, 0, 42)
contentHolder.BackgroundColor3 = Color3.fromRGB(25, 28, 36)
contentHolder.BorderSizePixel = 0
contentHolder.Parent = mainFrame

local pages = {}
local tabButtons = {}
local tabIndex = 0

local function createPage(name)
	tabIndex += 1
	local page = Instance.new("Frame")
	page.Name = name .. "Page"
	page.Size = UDim2.new(1, 0, 1, 0)
	page.BackgroundTransparency = 1
	page.BorderSizePixel = 0
	page.Visible = false
	page:SetAttribute("NextY", 10)
	page.Parent = contentHolder

	pages[name] = page

	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, -16, 0, 32)
	btn.Position = UDim2.new(0, 8, 0, 8 + (tabIndex - 1) * 38)
	btn.BackgroundColor3 = Color3.fromRGB(35, 39, 50)
	btn.TextColor3 = Color3.fromRGB(220, 225, 235)
	btn.Font = Enum.Font.GothamSemibold
	btn.TextSize = 13
	btn.Text = name
	btn.BorderSizePixel = 0
	btn.Parent = tabList

	tabButtons[name] = btn

	btn.MouseButton1Click:Connect(function()
		for pName, pFrame in pairs(pages) do
			local active = (pName == name)
			pFrame.Visible = active
			tabButtons[pName].BackgroundColor3 = active
				and Color3.fromRGB(0, 175, 120)
				or Color3.fromRGB(35, 39, 50)
			tabButtons[pName].TextColor3 = active
				and Color3.fromRGB(15, 20, 18)
				or Color3.fromRGB(220, 225, 235)
		end
	end)

	return page
end

local function claimRowPos(parent, height)
	local y = parent:GetAttribute("NextY") or 10
	parent:SetAttribute("NextY", y + height + 6)
	return UDim2.new(0, 10, 0, y), UDim2.new(1, -20, 0, height)
end

local function addToggle(parent, text, defaultVal, callback)
	local state = defaultVal
	local pos, size = claimRowPos(parent, 30)
	local btn = Instance.new("TextButton")
	btn.Position = pos
	btn.Size = size
	btn.BackgroundColor3 = state and Color3.fromRGB(34, 120, 86) or Color3.fromRGB(40, 44, 56)
	btn.TextColor3 = Color3.fromRGB(255, 255, 255)
	btn.Font = Enum.Font.GothamSemibold
	btn.TextSize = 13
	btn.Text = text .. ": " .. (state and "ON" or "OFF")
	btn.BorderSizePixel = 0
	btn.Parent = parent

	local function setVisual(newState)
		state = newState
		btn.Text = text .. ": " .. (state and "ON" or "OFF")
		btn.BackgroundColor3 = state and Color3.fromRGB(34, 120, 86) or Color3.fromRGB(40, 44, 56)
	end

	btn.MouseButton1Click:Connect(function()
		setVisual(not state)
		callback(state)
	end)
	return btn, setVisual
end

local function addActionButton(parent, text, bgColor, callback)
	local pos, size = claimRowPos(parent, 30)
	local btn = Instance.new("TextButton")
	btn.Position = pos
	btn.Size = size
	btn.BackgroundColor3 = bgColor or Color3.fromRGB(52, 92, 165)
	btn.TextColor3 = Color3.fromRGB(255, 255, 255)
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 13
	btn.Text = text
	btn.BorderSizePixel = 0
	btn.Parent = parent

	btn.MouseButton1Click:Connect(callback)
	return btn
end

local function addStepControl(parent, labelText, initialVal, stepVal, minVal, maxVal, callback)
	local currentVal = initialVal
	local pos, size = claimRowPos(parent, 30)
	local row = Instance.new("Frame")
	row.Position = pos
	row.Size = size
	row.BackgroundColor3 = Color3.fromRGB(40, 44, 56)
	row.BorderSizePixel = 0
	row.Parent = parent

	local minusBtn = Instance.new("TextButton")
	minusBtn.Size = UDim2.new(0, 34, 1, 0)
	minusBtn.Position = UDim2.new(0, 0, 0, 0)
	minusBtn.BackgroundColor3 = Color3.fromRGB(55, 60, 75)
	minusBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	minusBtn.Font = Enum.Font.GothamBold
	minusBtn.TextSize = 15
	minusBtn.Text = "-"
	minusBtn.BorderSizePixel =
