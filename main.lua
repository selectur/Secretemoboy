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

-- สถานะฟีเจอร์ (เริ่มต้นเป็น OFF เหมือนเดิม กดเปิด/ปิดเองได้อิสระ)
local aimLock = false
local wallCheck = true
local teamCheck = true
local smoothness = 0.05
local mouseAssist = true
local aimTolerance = 10

local autoFireInFOV = false
local fireRate = 16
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

local godModeEnabled = false
local speedEnabled = false
local walkSpeedValue = 28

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
		local stepDelay = math.clamp(1 / math.max(fireRate, 1), 0.025, 0.15)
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
		local stepDelay = math.clamp(1 / math.max(fireRate, 1), 0.025, 0.14)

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
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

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
openBtn.Position = UDim2.new(0, 14, 0, 120)
openBtn.BackgroundColor3 = Color3.fromRGB(28, 30, 38)
openBtn.TextColor3 = Color3.fromRGB(0, 255, 170)
openBtn.Font = Enum.Font.GothamBold
openBtn.TextSize = 13
openBtn.Text = "SECRET HUB"
openBtn.BorderSizePixel = 0
openBtn.Parent = screenGui

local openCorner = Instance.new("UICorner")
openCorner.CornerRadius = UDim.new(0, 8)
openCorner.Parent = openBtn

-- กรอบหน้าต่างหลัก
local mainFrame = Instance.new("Frame")
mainFrame.Name = "MainFrame"
mainFrame.Size = UDim2.new(0, 500, 0, 340)
mainFrame.Position = UDim2.new(0.5, -250, 0.5, -170)
mainFrame.BackgroundColor3 = Color3.fromRGB(20, 22, 28)
mainFrame.BorderSizePixel = 0
mainFrame.Active = true
mainFrame.Draggable = true
mainFrame.Parent = screenGui

local mainCorner = Instance.new("UICorner")
mainCorner.CornerRadius = UDim.new(0, 10)
mainCorner.Parent = mainFrame

-- แถบหัวข้อ
local topBar = Instance.new("Frame")
topBar.Size = UDim2.new(1, 0, 0, 38)
topBar.BackgroundColor3 = Color3.fromRGB(28, 31, 40)
topBar.BorderSizePixel = 0
topBar.Parent = mainFrame

local topCorner = Instance.new("UICorner")
topCorner.CornerRadius = UDim.new(0, 10)
topCorner.Parent = topBar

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

local closeCorner = Instance.new("UICorner")
closeCorner.CornerRadius = UDim.new(0, 6)
closeCorner.Parent = closeBtn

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
tabList.Size = UDim2.new(0, 120, 1, -48)
tabList.Position = UDim2.new(0, 8, 0, 42)
tabList.BackgroundColor3 = Color3.fromRGB(25, 28, 36)
tabList.BorderSizePixel = 0
tabList.Parent = mainFrame

local tabCorner = Instance.new("UICorner")
tabCorner.CornerRadius = UDim.new(0, 8)
tabCorner.Parent = tabList

local tabLayout = Instance.new("UIListLayout")
tabLayout.Padding = UDim.new(0, 6)
tabLayout.SortOrder = Enum.SortOrder.LayoutOrder
tabLayout.Parent = tabList

local tabPad = Instance.new("UIPadding")
tabPad.PaddingTop = UDim.new(0, 8)
tabPad.PaddingLeft = UDim.new(0, 8)
tabPad.PaddingRight = UDim.new(0, 8)
tabPad.Parent = tabList

-- พื้นที่เนื้อหาขวา
local contentHolder = Instance.new("Frame")
contentHolder.Size = UDim2.new(1, -140, 1, -48)
contentHolder.Position = UDim2.new(0, 134, 0, 42)
contentHolder.BackgroundColor3 = Color3.fromRGB(25, 28, 36)
contentHolder.BorderSizePixel = 0
contentHolder.Parent = mainFrame

local contentCorner = Instance.new("UICorner")
contentCorner.CornerRadius = UDim.new(0, 8)
contentCorner.Parent = contentHolder

local pages = {}
local tabButtons = {}
local tabOrderCounter = 0

local function syncCanvasSize(page, layout)
	task.defer(function()
		if page and page.Parent and layout then
			page.CanvasSize = UDim2.new(0, 0, 0, layout.AbsoluteContentSize.Y + 24)
		end
	end)
end

local function createPage(name)
	tabOrderCounter += 1
	local page = Instance.new("ScrollingFrame")
	page.Name = name .. "Page"
	page.Size = UDim2.new(1, 0, 1, 0)
	page.BackgroundTransparency = 1
	page.BorderSizePixel = 0
	page.ScrollBarThickness = 5
	page.CanvasSize = UDim2.new(0, 0, 0, 500)
	page.Visible = false
	page.Parent = contentHolder

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = page

	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 10)
	pad.PaddingLeft = UDim.new(0, 10)
	pad.PaddingRight = UDim.new(0, 10)
	pad.PaddingBottom = UDim.new(0, 10)
	pad.Parent = page

	layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
		syncCanvasSize(page, layout)
	end)

	pages[name] = { frame = page, layout = layout }

	local btn = Instance.new("TextButton")
	btn.LayoutOrder = tabOrderCounter
	btn.Size = UDim2.new(1, 0, 0, 32)
	btn.BackgroundColor3 = Color3.fromRGB(35, 39, 50)
	btn.TextColor3 = Color3.fromRGB(220, 225, 235)
	btn.Font = Enum.Font.GothamSemibold
	btn.TextSize = 13
	btn.Text = name
	btn.BorderSizePixel = 0
	btn.Parent = tabList

	local btnCorner = Instance.new("UICorner")
	btnCorner.CornerRadius = UDim.new(0, 6)
	btnCorner.Parent = btn

	tabButtons[name] = btn

	btn.MouseButton1Click:Connect(function()
		for pName, pData in pairs(pages) do
			local active = (pName == name)
			pData.frame.Visible = active
			if active then
				syncCanvasSize(pData.frame, pData.layout)
			end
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

local function nextOrder(parent)
	local idx = (parent:GetAttribute("ItemOrder") or 0) + 1
	parent:SetAttribute("ItemOrder", idx)
	return idx
end

local function addToggle(parent, text, defaultVal, callback)
	local state = defaultVal
	local btn = Instance.new("TextButton")
	btn.LayoutOrder = nextOrder(parent)
	btn.Size = UDim2.new(1, 0, 0, 34)
	btn.BackgroundColor3 = state and Color3.fromRGB(34, 120, 86) or Color3.fromRGB(40, 44, 56)
	btn.TextColor3 = Color3.fromRGB(255, 255, 255)
	btn.Font = Enum.Font.GothamSemibold
	btn.TextSize = 13
	btn.Text = text .. ": " .. (state and "ON" or "OFF")
	btn.BorderSizePixel = 0
	btn.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = btn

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
	local btn = Instance.new("TextButton")
	btn.LayoutOrder = nextOrder(parent)
	btn.Size = UDim2.new(1, 0, 0, 34)
	btn.BackgroundColor3 = bgColor or Color3.fromRGB(52, 92, 165)
	btn.TextColor3 = Color3.fromRGB(255, 255, 255)
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 13
	btn.Text = text
	btn.BorderSizePixel = 0
	btn.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = btn

	btn.MouseButton1Click:Connect(callback)
	return btn
end

local function addStepControl(parent, labelText, initialVal, stepVal, minVal, maxVal, callback)
	local currentVal = initialVal
	local row = Instance.new("Frame")
	row.LayoutOrder = nextOrder(parent)
	row.Size = UDim2.new(1, 0, 0, 34)
	row.BackgroundColor3 = Color3.fromRGB(40, 44, 56)
	row.BorderSizePixel = 0
	row.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = row

	local minusBtn = Instance.new("TextButton")
	minusBtn.Size = UDim2.new(0, 34, 1, 0)
	minusBtn.Position = UDim2.new(0, 0, 0, 0)
	minusBtn.BackgroundColor3 = Color3.fromRGB(55, 60, 75)
	minusBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	minusBtn.Font = Enum.Font.GothamBold
	minusBtn.TextSize = 15
	minusBtn.Text = "-"
	minusBtn.BorderSizePixel = 0
	minusBtn.Parent = row

	local infoLabel = Instance.new("TextLabel")
	infoLabel.Size = UDim2.new(1, -68, 1, 0)
	infoLabel.Position = UDim2.new(0, 34, 0, 0)
	infoLabel.BackgroundTransparency = 1
	infoLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	infoLabel.Font = Enum.Font.GothamSemibold
	infoLabel.TextSize = 13
	infoLabel.Text = labelText .. ": " .. tostring(currentVal)
	infoLabel.Parent = row

	local plusBtn = Instance.new("TextButton")
	plusBtn.Size = UDim2.new(0, 34, 1, 0)
	plusBtn.Position = UDim2.new(1, -34, 0, 0)
	plusBtn.BackgroundColor3 = Color3.fromRGB(55, 60, 75)
	plusBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	plusBtn.Font = Enum.Font.GothamBold
	plusBtn.TextSize = 15
	plusBtn.Text = "+"
	plusBtn.BorderSizePixel = 0
	plusBtn.Parent = row

	local function updateVal(newVal)
		currentVal = math.clamp(newVal, minVal, maxVal)
		infoLabel.Text = labelText .. ": " .. tostring(currentVal)
		callback(currentVal)
	end

	minusBtn.MouseButton1Click:Connect(function()
		updateVal(currentVal - stepVal)
	end)
	plusBtn.MouseButton1Click:Connect(function()
		updateVal(currentVal + stepVal)
	end)
end

-- สร้างหน้าแต่ละแท็บ
local mainPage = createPage("Main")
local combatPage = createPage("Combat")
local visualPage = createPage("Visual")
local movePage = createPage("Movement")
local settingsPage = createPage("Settings")

-- เปิดหน้า Main เป็นค่าเริ่มต้น
mainPage.Visible = true
syncCanvasSize(pages["Main"].frame, pages["Main"].layout)
tabButtons["Main"].BackgroundColor3 = Color3.fromRGB(0, 175, 120)
tabButtons["Main"].TextColor3 = Color3.fromRGB(15, 20, 18)

-- เนื้อหาแท็บ Main
local infoBox = Instance.new("TextLabel")
infoBox.LayoutOrder = nextOrder(mainPage)
infoBox.Size = UDim2.new(1, 0, 0, 104)
infoBox.BackgroundColor3 = Color3.fromRGB(33, 37, 48)
infoBox.TextColor3 = Color3.fromRGB(215, 225, 235)
infoBox.Font = Enum.Font.Gotham
infoBox.TextSize = 12
infoBox.TextWrapped = true
infoBox.Text = "SECRET HUB v2.8\n- กด Z: Kill All 1 รอบ (ไม่ลูปซ้ำ) | กด X: วาร์ปหลังศัตรู\n- Aimlock & Auto Fire: กดเปิด/ปิดเองในแท็บ Combat\n- TP Burst Shots: 10 | กด RightShift ซ่อน/เปิดเมนู"
infoBox.Parent = mainPage

local infoCorner = Instance.new("UICorner")
infoCorner.CornerRadius = UDim.new(0, 6)
infoCorner.Parent = infoBox

-- เนื้อหาแท็บ Combat
addToggle(combatPage, "Aimlock (Head)", aimLock, function(v)
	aimLock = v
	if not v then
		currentLockedPlayer = nil
	end
end)
addToggle(combatPage, "Wall Check", wallCheck, function(v)
	wallCheck = v
end)
addToggle(combatPage, "Auto Fire (Head)", autoFireInFOV, function(v)
	autoFireInFOV = v
end)
addToggle(combatPage, "Key [Z] Kill All (1 Round)", keyZKillOnce, function(v)
	keyZKillOnce = v
end)
addToggle(combatPage, "Key [X] TP Behind Enemy", keyXTpBehind, function(v)
	keyXTpBehind = v
end)
addToggle(combatPage, "Key [L] TP Kill Loop", keyLTpLoop, function(v)
	keyLTpLoop = v
end)
addActionButton(combatPage, "Kill All 1 Round Now [Z]", Color3.fromRGB(145, 52, 130), function()
	triggerTpKillAllOnce()
end)
addActionButton(combatPage, "TP Behind Enemy Now [X]", Color3.fromRGB(185, 70, 55), function()
	local targetPlayer, targetHead = findNearestEnemyForTP()
	if targetPlayer and targetHead then
		teleportBehindAndFire(targetPlayer, targetHead)
	end
end)
local _, setTpLoopBtnVisual = addToggle(combatPage, "Auto TP Kill Loop [L]", tpKillActive, function(v)
	toggleAutoTpLoop(v)
end)
updateTpLoopButtonVisual = setTpLoopBtnVisual

addStepControl(combatPage, "TP Back Dist (x0.5)", math.floor(tpBackDistance * 2), 1, 4, 16, function(v)
	tpBackDistance = v * 0.5
end)
addStepControl(combatPage, "TP Burst Shots", tpBurstShots, 1, 1, 15, function(v)
	tpBurstShots = v
end)
addToggle(combatPage, "Mouse Assist", mouseAssist, function(v)
	mouseAssist = v
end)
addToggle(combatPage, "Team Check", teamCheck, function(v)
	teamCheck = v
end)
addStepControl(combatPage, "Fire Rate", fireRate, 1, 1, 25, function(v)
	fireRate = v
end)
addStepControl(combatPage, "Smoothness (%)", math.floor(smoothness * 100), 5, 0, 80, function(v)
	smoothness = v / 100
end)
addStepControl(combatPage, "Aim Tolerance (px)", aimTolerance, 2, 4, 24, function(v)
	aimTolerance = v
end)
addStepControl(combatPage, "TP Loop Delay (x0.05s)", math.floor(tpKillDelay * 20), 1, 2, 20, function(v)
	tpKillDelay = v * 0.05
end)

-- เนื้อหาแท็บ Visual
addToggle(visualPage, "Show FOV", showFov, function(v)
	showFov = v
	if drawingOk and fovCircle then
		pcall(function()
			fovCircle.Visible = showFov
		end)
	end
end)
addStepControl(visualPage, "FOV Size (1-1000)", fovSize, 15, 1, 1000, function(v)
	fovSize = v
	if drawingOk and fovCircle then
		pcall(function()
			fovCircle.Radius = fovSize
		end)
	end
end)
addToggle(visualPage, "ESP Character", espCharacter, function(v)
	espCharacter = v
end)
addToggle(visualPage, "ESP Name", espName, function(v)
	espName = v
end)
addToggle(visualPage, "ESP Team Check", espTeamCheck, function(v)
	espTeamCheck = v
end)

-- เนื้อหาแท็บ Movement
addToggle(movePage, "God / Anti-Down", godModeEnabled, function(v)
	godModeEnabled = v
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if humanoid and v then
		pcall(function()
			if humanoid.MaxHealth > 0 then
				humanoid.Health = humanoid.MaxHealth
			end
			humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
		end)
	elseif humanoid and not v then
		pcall(function()
			humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, true)
		end)
	end
end)
addToggle(movePage, "Speed", speedEnabled, function(v)
	speedEnabled = v
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if humanoid and not v then
		humanoid.WalkSpeed = 16
	end
end)
addStepControl(movePage, "WalkSpeed (1-100)", walkSpeedValue, 2, 1, 100, function(v)
	walkSpeedValue = v
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if humanoid and speedEnabled then
		humanoid.WalkSpeed = walkSpeedValue
	end
end)
addToggle(movePage, "Fly", flying, function(v)
	flying = v
	if not flying and wasFlying then
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if humanoid then
			humanoid.PlatformStand = false
		end
		if root then
			root.AssemblyLinearVelocity = Vector3.zero
		end
	end
	wasFlying = flying
end)
addStepControl(movePage, "Fly Speed", flySpeed, 5, 10, 150, function(v)
	flySpeed = v
end)
addToggle(movePage, "Noclip", noclip, function(v)
	noclip = v
	if not noclip and wasNoclip then
		resetCharacterCollisions(player.Character, true)
	end
	wasNoclip = noclip
end)

-- เนื้อหาแท็บ Settings
local resetBtn = Instance.new("TextButton")
resetBtn.LayoutOrder = nextOrder(settingsPage)
resetBtn.Size = UDim2.new(1, 0, 0, 34)
resetBtn.BackgroundColor3 = Color3.fromRGB(165, 55, 65)
resetBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
resetBtn.Font = Enum.Font.GothamBold
resetBtn.TextSize = 13
resetBtn.Text = "Reset Character"
resetBtn.BorderSizePixel = 0
resetBtn.Parent = settingsPage

local resetCorner = Instance.new("UICorner")
resetCorner.CornerRadius = UDim.new(0, 6)
resetCorner.Parent = resetBtn

resetBtn.MouseButton1Click:Connect(function()
	if player.Character then
		player.Character:BreakJoints()
	end
end)

Players.PlayerRemoving:Connect(function(removedPlayer)
	if currentLockedPlayer == removedPlayer then
		currentLockedPlayer = nil
	end
	clearPlayerESP(removedPlayer)
end)

RunService.RenderStepped:Connect(function()
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end

	local center = Vector2.new(camera.ViewportSize.X / 2, camera.ViewportSize.Y / 2)

	if drawingOk and fovCircle then
		pcall(function()
			fovCircle.Position = center
			fovCircle.Radius = fovSize
			fovCircle.Visible = showFov
			fovCircle.Color = currentLockedPlayer and Color3.fromRGB(255, 65, 65) or Color3.fromRGB(0, 255, 170)
		end)
	end

	if tpKillActive and not tpKillAllRunning then
		local now = os.clock()
		if (now - lastTpTime) >= tpKillDelay then
			lastTpTime = now
			local targetPlayer, targetHead = findNearestEnemyForTP()
			if targetPlayer and targetHead then
				teleportBehindAndFire(targetPlayer, targetHead)
			end
		end
	end

	local targetHead = (aimLock or autoFireInFOV) and resolveTargetHead() or nil
	local headScreenPos, onScreen

	if targetHead then
		headScreenPos, onScreen = camera:WorldToViewportPoint(targetHead.Position)
	end

	if aimLock and targetHead then
		local targetCFrame = CFrame.lookAt(camera.CFrame.Position, targetHead.Position)
		if smoothness <= 0 then
			camera.CFrame = targetCFrame
		else
			local alpha = math.clamp(1 - smoothness, 0.12, 1)
			camera.CFrame = camera.CFrame:Lerp(targetCFrame, alpha)
		end
		if onScreen and headScreenPos and headScreenPos.Z > 0 then
			guideMouseToHead(targetHead, headScreenPos)
		end
	end

	if autoFireInFOV and targetHead and fireRate > 0 and onScreen and headScreenPos and headScreenPos.Z > 0 then
		local aimError = (Vector2.new(headScreenPos.X, headScreenPos.Y) - center).Magnitude
		if aimError <= aimTolerance then
			local interval = 1 / fireRate
			local now = os.clock()
			if (now - lastShotTime) >= interval then
				lastShotTime = now
				task.spawn(fireOnce)
			end
		end
	end

	for _, targetPlayer in ipairs(Players:GetPlayers()) do
		if targetPlayer == player then
			clearPlayerESP(targetPlayer)
			continue
		end

		local sameTeam = espTeamCheck and isSameTeam(targetPlayer)
		local character = targetPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local head = character and character:FindFirstChild("Head")
		local root = character and character:FindFirstChild("HumanoidRootPart")

		local isValidESP = (not sameTeam) and character and humanoid and humanoid.Health > 0

		if espCharacter and isValidESP then
			local hl = ensureHighlight(targetPlayer, character)
			if hl then
				pcall(function()
					hl.Enabled = true
					hl.FillColor = (targetPlayer == currentLockedPlayer)
						and Color3.fromRGB(255, 210, 0)
						or Color3.fromRGB(255, 70, 70)
					hl.OutlineColor = Color3.fromRGB(255, 255, 255)
				end)
			end
		else
			if highlights[targetPlayer] then
				pcall(function()
					highlights[targetPlayer].Enabled = false
				end)
			end
		end

		local tag = ensureNameTag(targetPlayer)
		if tag then
			if espName and isValidESP and (head or root) then
				local anchorPart = head or root
				local worldPos = anchorPart.Position + Vector3.new(0, 2.2, 0)
				local screenPos, tagOnScreen = camera:WorldToViewportPoint(worldPos)
				if tagOnScreen and screenPos.Z > 0 then
					pcall(function()
						tag.Position = Vector2.new(screenPos.X, screenPos.Y)
						tag.Text = string.format("%s [%d]", targetPlayer.DisplayName, math.floor(humanoid.Health))
						tag.Visible = true
					end)
				else
					pcall(function()
						tag.Visible = false
					end)
				end
			else
				pcall(function()
					tag.Visible = false
				end)
			end
		end
	end
end)

RunService.Heartbeat:Connect(function()
	local character = player.Character
	if not character then
		return
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root then
		return
	end

	if godModeEnabled then
		pcall(function()
			if humanoid.MaxHealth > 0 and humanoid.Health < humanoid.MaxHealth then
				humanoid.Health = humanoid.MaxHealth
			end
			if not flying then
				humanoid.PlatformStand = false
			end
		end)
	end

	if speedEnabled and humanoid.WalkSpeed ~= walkSpeedValue then
		humanoid.WalkSpeed = walkSpeedValue
	end

	if noclip then
		resetCharacterCollisions(character, false)
	end

	if flying then
		humanoid.PlatformStand = true

		local camera = workspace.CurrentCamera
		local direction = Vector3.zero

		if UIS:IsKeyDown(Enum.KeyCode.W) then
			direction += camera.CFrame.LookVector
		end
		if UIS:IsKeyDown(Enum.KeyCode.S) then
			direction -= camera.CFrame.LookVector
		end
		if UIS:IsKeyDown(Enum.KeyCode.A) then
			direction -= camera.CFrame.RightVector
		end
		if UIS:IsKeyDown(Enum.KeyCode.D) then
			direction += camera.CFrame.RightVector
		end
		if UIS:IsKeyDown(Enum.KeyCode.Space) then
			direction += Vector3.yAxis
		end
		if UIS:IsKeyDown(Enum.KeyCode.LeftControl) then
			direction -= Vector3.yAxis
		end

		root.AssemblyLinearVelocity =
			direction.Magnitude > 0
			and direction.Unit * flySpeed
			or Vector3.zero
	elseif not godModeEnabled then
		humanoid.PlatformStand = false
	end
end)
