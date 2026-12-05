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
local TeleportService = game:GetService("TeleportService")
local HttpService = game:GetService("HttpService")

local player = Players.LocalPlayer
local mouse = player:GetMouse()

-- สถานะฟีเจอร์ (ปรับให้พร้อมสู้ทันทีเมื่อรัน + ดักทางเป้าหมายเคลื่อนที่ + กันกระสุนลอยเวลายิงค้าง)
local aimLock = true
local aimTargetMode = "Head" -- "Head", "Neck", "Body"
local predictionEnabled = true
local predictionStrength = 1.0 -- 0.0 - 2.0 (1.0 = 100%)
local noRecoilEnabled = true
local noRecoilStrength = 0.95 -- 0.0 - 1.0
local antiSkyRecoilStrength = 1.0 -- 0.0 - 2.0 (แรงกดจุดเล็งลงกันกระสุนลอยขึ้นเหนือหัวเวลายิงค้าง)
local wallCheck = true
local teamCheck = true
local smoothness = 0.0 -- 0 = ล็อคตรงทันทีไม่หน่วงเวลาเป้าหมายเปลี่ยนทิศซ้าย-ขวา
local mouseAssist = false
local aimTolerance = 52

local autoFireInFOV = true
local holdFireMode = false
local fireRate = 22
local lastShotTime = 0
local lastShotClock = 0
local sustainedShotCount = 0
local isFiring = false
local isHoldingMouse = false

local keyKTpBehind = true
local keyLTpLoop = true
local tpBackDistance = 3.2
local tpBurstShots = 5
local tpKillActive = false
local tpKillAllRunning = false
local tpKillSelectedRunning = false
local tpKillDelay = 0.14
local savedReturnCFrame = nil

local selectedTpPlayer = nil
local tpPlayerCandidates = {}
local tpPlayerIndex = 0

local fovSize = 220
local showFov = true

local espCharacter = true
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
local refreshAimPartButtons
local updateSelectedTpPlayerButton
local cycleSelectedTpPlayer

-- ย้ายไปเซิร์ฟเวอร์อื่นเมื่อเจอโปรในห้อง (Client เตะผู้เล่นอื่นไม่ได้)
local function hopToOtherServer()
	task.spawn(function()
		local placeId = game.PlaceId
		local currentJobId = game.JobId
		local targetServerId = nil

		if game and type(game.HttpGet) == "function" then
			pcall(function()
				local url = string.format(
					"https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100",
					placeId
				)
				local raw = game:HttpGet(url)
				local data = HttpService:JSONDecode(raw)
				if data and type(data.data) == "table" then
					for _, srv in ipairs(data.data) do
						if srv.id and srv.id ~= currentJobId and (srv.playing or 0) < (srv.maxPlayers or 1) then
							targetServerId = srv.id
							break
						end
					end
				end
			end)
		end

		if targetServerId then
			pcall(function()
				TeleportService:TeleportToPlaceInstance(placeId, targetServerId, player)
			end)
		else
			pcall(function()
				TeleportService:Teleport(placeId, player)
			end)
		end
	end)
end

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

-- คืนค่าตำแหน่งจุดเล็ง (Position) และชิ้นส่วนอ้างอิง (BasePart) ตามโหมด Head / Neck / Body + ดักทาง + กันกระสุนลอยเวลายิงค้าง
local function getTargetAimPoint(character, mode, applyPrediction)
	if not character then
		return nil, nil
	end

	local head = character:FindFirstChild("Head")
	local root = character:FindFirstChild("HumanoidRootPart")
	local upperTorso = character:FindFirstChild("UpperTorso")
	local torso = character:FindFirstChild("Torso")
	local bodyPart = upperTorso or torso or root
	local refPart = head or bodyPart

	if not refPart then
		return nil, nil
	end

	local basePos = nil
	local targetPart = refPart

	if mode == "Neck" then
		local neckJoint = head and head:FindFirstChild("Neck")
		if neckJoint and neckJoint:IsA("Motor6D") and neckJoint.Part0 then
			basePos = neckJoint.Part0.CFrame:PointToWorldSpace(neckJoint.C0.Position)
			targetPart = neckJoint.Part0
		elseif head and bodyPart then
			basePos = head.Position:Lerp(bodyPart.Position, 0.45)
			targetPart = head
		elseif head then
			basePos = head.Position - Vector3.new(0, head.Size.Y * 0.55, 0)
			targetPart = head
		else
			basePos = bodyPart.Position + Vector3.new(0, (bodyPart.Size.Y * 0.45), 0)
			targetPart = bodyPart
		end
	elseif mode == "Body" then
		if upperTorso and upperTorso:IsA("BasePart") then
			basePos, targetPart = upperTorso.Position, upperTorso
		elseif torso and torso:IsA("BasePart") then
			basePos, targetPart = torso.Position, torso
		elseif root and root:IsA("BasePart") then
			basePos, targetPart = root.Position, root
		end
	end

	if not basePos then
		if head and head:IsA("BasePart") then
			basePos, targetPart = head.Position, head
		else
			basePos, targetPart = bodyPart.Position, bodyPart
		end
	end

	-- คำนวณดักทางเมื่อเป้าหมายเดินซ้าย-ขวาหรือเคลื่อนที่เร็ว
	if applyPrediction and predictionEnabled and predictionStrength > 0 then
		local velPart = root or targetPart
		local velocity = velPart and velPart.AssemblyLinearVelocity or Vector3.zero
		local horizontalVel = Vector3.new(velocity.X, velocity.Y * 0.35, velocity.Z)

		if horizontalVel.Magnitude > 0.5 then
			local camera = workspace.CurrentCamera
			local dist = camera and (basePos - camera.CFrame.Position).Magnitude or 40
			local leadTime = math.clamp((dist / 360) + 0.045, 0.045, 0.32) * predictionStrength
			basePos = basePos + (horizontalVel * leadTime)
		end
	end

	-- กดจุดเล็งลงเล็กน้อยเวลายิงค้างต่อเนื่อง เพื่อกันกระสุนลอยขึ้นเหนือหัว
	if noRecoilEnabled and antiSkyRecoilStrength > 0 then
		local sinceShot = os.clock() - lastShotClock
		if (sinceShot <= 0.22 or isHoldingMouse) and sustainedShotCount > 0 then
			local stackFactor = math.clamp(sustainedShotCount / 6, 0.2, 1.0)
			local dropStuds = (0.18 + (stackFactor * 0.42)) * antiSkyRecoilStrength * math.max(noRecoilStrength, 0.35)
			basePos = basePos - Vector3.new(0, dropStuds, 0)
		end
	end

	return basePos, targetPart
end

local function isTargetVisible(targetCharacter, aimPos, refPart)
	if not wallCheck then
		return true
	end

	local camera = workspace.CurrentCamera
	if not camera or not targetCharacter or not aimPos then
		return false
	end

	local origin = camera.CFrame.Position
	local checkPos = refPart and refPart.Position or aimPos
	local direction = checkPos - origin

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

	if result.Instance:IsDescendantOf(targetCharacter) or (refPart and result.Instance == refPart) then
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
		return nil, nil, math.huge
	end
	if teamCheck and isSameTeam(targetPlayer) then
		return nil, nil, math.huge
	end

	local character = targetPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")

	if not character or not humanoid or humanoid.Health <= 0 or not root then
		return nil, nil, math.huge
	end

	if character:FindFirstChildOfClass("ForceField") then
		return nil, nil, math.huge
	end

	local aimPos, refPart = getTargetAimPoint(character, aimTargetMode, not ignoreFovAndWall)
	if not aimPos then
		return nil, nil, math.huge
	end

	local myRoot = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if ignoreFovAndWall then
		local dist3D = myRoot and (root.Position - myRoot.Position).Magnitude or 0
		return aimPos, refPart, dist3D
	end

	local camera = workspace.CurrentCamera
	if not camera then
		return nil, nil, math.huge
	end

	local center = Vector2.new(camera.ViewportSize.X / 2, camera.ViewportSize.Y / 2)
	local screenPos, onScreen = camera:WorldToViewportPoint(aimPos)
	if not onScreen or screenPos.Z <= 0 then
		return nil, nil, math.huge
	end

	local distFromCenter = (Vector2.new(screenPos.X, screenPos.Y) - center).Magnitude
	if distFromCenter > maxRadius then
		return nil, nil, math.huge
	end

	if not isTargetVisible(character, aimPos, refPart) then
		return nil, nil, math.huge
	end

	return aimPos, refPart, distFromCenter
end

local function rebuildTpPlayerCandidates(keepCurrent)
	local list = {}
	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= player then
			table.insert(list, p)
		end
	end
	table.sort(list, function(a, b)
		return string.lower(a.Name) < string.lower(b.Name)
	end)

	tpPlayerCandidates = list
	if #tpPlayerCandidates == 0 then
		selectedTpPlayer = nil
		tpPlayerIndex = 0
		if updateSelectedTpPlayerButton then
			updateSelectedTpPlayerButton()
		end
		return
	end

	if keepCurrent and selectedTpPlayer then
		for idx, p in ipairs(tpPlayerCandidates) do
			if p == selectedTpPlayer then
				tpPlayerIndex = idx
				if updateSelectedTpPlayerButton then
					updateSelectedTpPlayerButton()
				end
				return
			end
		end
	end

	tpPlayerIndex = math.clamp(tpPlayerIndex > 0 and tpPlayerIndex or 1, 1, #tpPlayerCandidates)
	selectedTpPlayer = tpPlayerCandidates[tpPlayerIndex]
	if updateSelectedTpPlayerButton then
		updateSelectedTpPlayerButton()
	end
end

cycleSelectedTpPlayer = function()
	rebuildTpPlayerCandidates(true)
	if #tpPlayerCandidates == 0 then
		selectedTpPlayer = nil
		tpPlayerIndex = 0
		if updateSelectedTpPlayerButton then
			updateSelectedTpPlayerButton()
		end
		return
	end

	tpPlayerIndex = (tpPlayerIndex % #tpPlayerCandidates) + 1
	selectedTpPlayer = tpPlayerCandidates[tpPlayerIndex]
	if updateSelectedTpPlayerButton then
		updateSelectedTpPlayerButton()
	end
end

local function resolveTargetPoint()
	if currentLockedPlayer then
		local stickyPos, stickyPart = isValidTargetPlayer(currentLockedPlayer, fovSize * 1.4, false)
		if stickyPos then
			return stickyPos, stickyPart
		else
			currentLockedPlayer = nil
		end
	end

	local bestPlayer = nil
	local bestPos = nil
	local bestPart = nil
	local shortestDist = fovSize

	for _, targetPlayer in ipairs(Players:GetPlayers()) do
		local aimPos, refPart, dist = isValidTargetPlayer(targetPlayer, shortestDist, false)
		if aimPos and dist < shortestDist then
			shortestDist = dist
			bestPos = aimPos
			bestPart = refPart
			bestPlayer = targetPlayer
		end
	end

	currentLockedPlayer = bestPlayer
	return bestPos, bestPart
end

local function findNearestEnemyForTP()
	if currentLockedPlayer then
		local lockedPos, lockedPart = isValidTargetPlayer(currentLockedPlayer, math.huge, true)
		if lockedPos then
			return currentLockedPlayer, lockedPos, lockedPart
		end
	end

	local nearestPlayer = nil
	local nearestPos = nil
	local nearestPart = nil
	local nearestDist = math.huge

	for _, targetPlayer in ipairs(Players:GetPlayers()) do
		local aimPos, refPart, dist = isValidTargetPlayer(targetPlayer, math.huge, true)
		if aimPos and dist < nearestDist then
			nearestDist = dist
			nearestPos = aimPos
			nearestPart = refPart
			nearestPlayer = targetPlayer
		end
	end

	return nearestPlayer, nearestPos, nearestPart
end

local function setHoldFireState(active)
	if active == isHoldingMouse then
		return
	end
	isHoldingMouse = active
	if not active then
		sustainedShotCount = 0
	end

	if type(mouse1press) == "function" and type(mouse1release) == "function" then
		pcall(function()
			if active then
				mouse1press()
			else
				mouse1release()
			end
		end)
	end
end

local function triggerShotNow()
	if isFiring then
		return
	end
	isFiring = true
	local now = os.clock()
	if (now - lastShotClock) <= 0.25 then
		sustainedShotCount = math.min(sustainedShotCount + 1, 12)
	else
		sustainedShotCount = 1
	end
	lastShotClock = now

	local character = player.Character
	local tool = character and character:FindFirstChildOfClass("Tool")
	if tool then
		pcall(function()
			tool:Activate()
		end)
	end

	if holdFireMode then
		setHoldFireState(true)
	elseif type(mouse1press) == "function" and type(mouse1release) == "function" then
		pcall(function()
			mouse1press()
			task.wait(0.015)
			mouse1release()
		end)
	elseif type(mouse1click) == "function" then
		pcall(function()
			mouse1click()
		end)
	end

	isFiring = false
end

local function positionBehindAndAim(targetPlayer, aimPos)
	local myRoot = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	local enemyRoot = targetPlayer and targetPlayer.Character and targetPlayer.Character:FindFirstChild("HumanoidRootPart")
	if not myRoot or not enemyRoot or not aimPos then
		return false
	end

	pcall(function()
		local backOffset = -enemyRoot.CFrame.LookVector * tpBackDistance
		local destPos = enemyRoot.Position + backOffset + Vector3.new(0, 0.35, 0)
		myRoot.CFrame = CFrame.lookAt(destPos, aimPos)
		myRoot.AssemblyLinearVelocity = Vector3.zero

		local camera = workspace.CurrentCamera
		if camera then
			camera.CFrame = CFrame.lookAt(camera.CFrame.Position, aimPos)
		end
	end)
	return true
end

-- TP Kill ผู้เล่นที่เลือกแล้วกลับที่เดิมอัตโนมัติ
local function triggerTpKillSelectedAndReturn()
	if tpKillSelectedRunning then
		return
	end
	rebuildTpPlayerCandidates(true)
	local targetPlayer = selectedTpPlayer
	if not targetPlayer or targetPlayer == player then
		return
	end

	tpKillSelectedRunning = true
	currentLockedPlayer = targetPlayer

	task.spawn(function()
		local myRoot = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		local returnCFrame = myRoot and myRoot.CFrame or nil
		local stepDelay = math.clamp(1 / math.max(fireRate, 1), 0.025, 0.12)
		local startClock = os.clock()
		local maxShots = math.max(tpBurstShots * 3, 12)

		for _ = 1, maxShots do
			if (os.clock() - startClock) > 2.2 then
				break
			end
			local char = targetPlayer.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			local root = char and char:FindFirstChild("HumanoidRootPart")
			if not char or not hum or hum.Health <= 0 or not root then
				break
			end

			local aimPos = select(1, getTargetAimPoint(char, aimTargetMode, false)) or root.Position
			if not positionBehindAndAim(targetPlayer, aimPos) then
				break
			end
			triggerShotNow()
			task.wait(stepDelay)
		end

		if holdFireMode then
			setHoldFireState(false)
		end
		if currentLockedPlayer == targetPlayer then
			currentLockedPlayer = nil
		end

		local curRoot = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if returnCFrame and curRoot then
			pcall(function()
				curRoot.CFrame = returnCFrame
				curRoot.AssemblyLinearVelocity = Vector3.zero
			end)
		end

		tpKillSelectedRunning = false
	end)
end

local function teleportBehindAndFire(targetPlayer, aimPos)
	local enemyHum = targetPlayer and targetPlayer.Character and targetPlayer.Character:FindFirstChildOfClass("Humanoid")
	if not enemyHum or not aimPos then
		return
	end

	currentLockedPlayer = targetPlayer

	task.spawn(function()
		local stepDelay = math.clamp(1 / math.max(fireRate, 1), 0.025, 0.14)
		for _ = 1, tpBurstShots do
			if not enemyHum or enemyHum.Health <= 0 then
				break
			end
			local curAimPos = select(1, getTargetAimPoint(targetPlayer.Character, aimTargetMode, false)) or aimPos
			if not positionBehindAndAim(targetPlayer, curAimPos) then
				break
			end
			triggerShotNow()
			task.wait(stepDelay)
		end
		if holdFireMode then
			setHoldFireState(false)
		end
	end)
end

-- ฟังก์ชันหลัก: กดครั้งเดียวแล้วไล่เก็บศัตรูทีละตัวจนครบ 1 รอบ แล้วหยุดและกลับจุดเดิมอัตโนมัติ
local function triggerTpKillOneCycle()
	if tpKillAllRunning then
		return
	end
	tpKillAllRunning = true
	tpKillActive = true
	if updateTpLoopButtonVisual then
		updateTpLoopButtonVisual(true)
	end

	task.spawn(function()
		local myRoot = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		local returnCFrame = savedReturnCFrame or (myRoot and myRoot.CFrame or nil)
		local stepDelay = math.clamp(1 / math.max(fireRate, 1), 0.025, 0.12)

		-- เก็บรายชื่อศัตรูที่ยังมีชีวิตอยู่ ณ ตอนกดรอบนี้ (1 รอบ)
		local roundTargets = {}
		for _, p in ipairs(Players:GetPlayers()) do
			local aimPos = isValidTargetPlayer(p, math.huge, true)
			if aimPos then
				table.insert(roundTargets, p)
			end
		end

		for _, targetPlayer in ipairs(roundTargets) do
			currentLockedPlayer = targetPlayer

			local startWait = os.clock()
			while true do
				local aimPos = isValidTargetPlayer(targetPlayer, math.huge, true)
				local enemyHum = targetPlayer.Character and targetPlayer.Character:FindFirstChildOfClass("Humanoid")
				if not aimPos or not enemyHum or enemyHum.Health <= 0 then
					break
				end
				if (os.clock() - startWait) > 1.6 then
					break
				end

				if not positionBehindAndAim(targetPlayer, aimPos) then
					break
				end
				triggerShotNow()
				task.wait(stepDelay)
			end

			task.wait(math.max(tpKillDelay, 0.06))
		end

		if holdFireMode then
			setHoldFireState(false)
		end
		currentLockedPlayer = nil
		savedReturnCFrame = nil

		local curRoot = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if returnCFrame and curRoot then
			pcall(function()
				curRoot.CFrame = returnCFrame
				curRoot.AssemblyLinearVelocity = Vector3.zero
			end)
		end

		tpKillActive = false
		tpKillAllRunning = false
		if updateTpLoopButtonVisual then
			updateTpLoopButtonVisual(false)
		end
	end)
end

toggleAutoTpLoop = function(state)
	if state then
		local myRoot = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if myRoot and not savedReturnCFrame then
			savedReturnCFrame = myRoot.CFrame
		end
		triggerTpKillOneCycle()
	else
		tpKillActive = false
		if holdFireMode then
			setHoldFireState(false)
		end
		local curRoot = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if savedReturnCFrame and curRoot then
			pcall(function()
				curRoot.CFrame = savedReturnCFrame
				curRoot.AssemblyLinearVelocity = Vector3.zero
			end)
			savedReturnCFrame = nil
		end
		if updateTpLoopButtonVisual then
			updateTpLoopButtonVisual(false)
		end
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
mainFrame.Size = UDim2.new(0, 470, 0, 325)
mainFrame.Position = UDim2.new(0.5, -235, 0.5, -162)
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
	elseif input.KeyCode == Enum.KeyCode.K and keyKTpBehind then
		local targetPlayer, aimPos = findNearestEnemyForTP()
		if targetPlayer and aimPos then
			teleportBehindAndFire(targetPlayer, aimPos)
		end
	elseif input.KeyCode == Enum.KeyCode.L and keyLTpLoop then
		toggleAutoTpLoop(not tpKillActive)
	end
end)

-- แถบแท็บซ้าย
local tabList = Instance.new("Frame")
tabList.Size = UDim2.new(0, 115, 1, -46)
tabList.Position = UDim2.new(0, 8, 0, 42)
tabList.BackgroundColor3 = Color3.fromRGB(25, 28, 36)
tabList.BorderSizePixel = 0
tabList.Parent = mainFrame

local tabCorner = Instance.new("UICorner")
tabCorner.CornerRadius = UDim.new(0, 8)
tabCorner.Parent = tabList

local tabLayout = Instance.new("UIListLayout")
tabLayout.Padding = UDim.new(0, 6)
tabLayout.Parent = tabList

local tabPad = Instance.new("UIPadding")
tabPad.PaddingTop = UDim.new(0, 8)
tabPad.PaddingLeft = UDim.new(0, 8)
tabPad.PaddingRight = UDim.new(0, 8)
tabPad.Parent = tabList

-- พื้นที่เนื้อหาขวา
local contentHolder = Instance.new("Frame")
contentHolder.Size = UDim2.new(1, -135, 1, -46)
contentHolder.Position = UDim2.new(0, 129, 0, 42)
contentHolder.BackgroundColor3 = Color3.fromRGB(25, 28, 36)
contentHolder.BorderSizePixel = 0
contentHolder.Parent = mainFrame

local contentCorner = Instance.new("UICorner")
contentCorner.CornerRadius = UDim.new(0, 8)
contentCorner.Parent = contentHolder

local pages = {}
local tabButtons = {}

local function createPage(name)
	local page = Instance.new("ScrollingFrame")
	page.Name = name .. "Page"
	page.Size = UDim2.new(1, 0, 1, 0)
	page.BackgroundTransparency = 1
	page.BorderSizePixel = 0
	page.ScrollBarThickness = 4
	page.CanvasSize = UDim2.new(0, 0, 0, 0)
	page.AutomaticCanvasSize = Enum.AutomaticSize.Y
	page.Visible = false
	page.Parent = contentHolder

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 8)
	layout.Parent = page

	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 10)
	pad.PaddingLeft = UDim.new(0, 10)
	pad.PaddingRight = UDim.new(0, 10)
	pad.PaddingBottom = UDim.new(0, 10)
	pad.Parent = page

	pages[name] = page

	local btn = Instance.new("TextButton")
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
		for pName, pFrame in pairs(pages) do
			pFrame.Visible = (pName == name)
			tabButtons[pName].BackgroundColor3 = (pName == name)
				and Color3.fromRGB(0, 175, 120)
				or Color3.fromRGB(35, 39, 50)
			tabButtons[pName].TextColor3 = (pName == name)
				and Color3.fromRGB(15, 20, 18)
				or Color3.fromRGB(220, 225, 235)
		end
	end)

	return page
end

local function addToggle(parent, text, defaultVal, callback)
	local state = defaultVal
	local btn = Instance.new("TextButton")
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

	btn.MouseButton1Click:Connect(function()
		callback(btn)
	end)
	return btn
end

local function addStepControl(parent, labelText, initialVal, stepVal, minVal, maxVal, callback)
	local currentVal = initialVal
	local row = Instance.new("Frame")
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
tabButtons["Main"].BackgroundColor3 = Color3.fromRGB(0, 175, 120)
tabButtons["Main"].TextColor3 = Color3.fromRGB(15, 20, 18)

-- เนื้อหาแท็บ Main
local infoBox = Instance.new("TextLabel")
infoBox.Size = UDim2.new(1, 0, 0, 92)
infoBox.BackgroundColor3 = Color3.fromRGB(33, 37, 48)
infoBox.TextColor3 = Color3.fromRGB(215, 225, 235)
infoBox.Font = Enum.Font.Gotham
infoBox.TextSize = 12
infoBox.TextWrapped = true
infoBox.Text = "SECRET HUB v2.9\n- แก้กระสุนลอยขึ้นเหนือหัวเวลายิงค้าง + Prediction ดักทาง\n- กด K: วาร์ปหลังศัตรู + ยิงรัว | กด L: เก็บ 1 รอบแล้วกลับที่เดิม\n- Client เตะคนอื่นไม่ได้ ใช้ Server Hop ในแท็บ Settings เพื่อย้ายห้องแทน"
infoBox.Parent = mainPage

local infoCorner = Instance.new("UICorner")
infoCorner.CornerRadius = UDim.new(0, 6)
infoCorner.Parent = infoBox

-- เนื้อหาแท็บ Combat
addToggle(combatPage, "Aimlock", aimLock, function(v)
	aimLock = v
	if not v then
		currentLockedPlayer = nil
	end
	if refreshAimPartButtons then
		refreshAimPartButtons()
	end
end)

local setAimHeadVisual, setAimNeckVisual, setAimBodyVisual
local _, fHead = addToggle(combatPage, "Aim Head", aimLock and aimTargetMode == "Head", function(v)
	if v then
		aimTargetMode = "Head"
		aimLock = true
		currentLockedPlayer = nil
	elseif aimTargetMode == "Head" then
		aimLock = false
	end
	if refreshAimPartButtons then
		refreshAimPartButtons()
	end
end)
setAimHeadVisual = fHead

local _, fNeck = addToggle(combatPage, "Aim Neck", aimLock and aimTargetMode == "Neck", function(v)
	if v then
		aimTargetMode = "Neck"
		aimLock = true
		currentLockedPlayer = nil
	elseif aimTargetMode == "Neck" then
		aimLock = false
	end
	if refreshAimPartButtons then
		refreshAimPartButtons()
	end
end)
setAimNeckVisual = fNeck

local _, fBody = addToggle(combatPage, "Aim Body", aimLock and aimTargetMode == "Body", function(v)
	if v then
		aimTargetMode = "Body"
		aimLock = true
		currentLockedPlayer = nil
	elseif aimTargetMode == "Body" then
		aimLock = false
	end
	if refreshAimPartButtons then
		refreshAimPartButtons()
	end
end)
setAimBodyVisual = fBody

refreshAimPartButtons = function()
	if setAimHeadVisual then
		setAimHeadVisual(aimLock and aimTargetMode == "Head")
	end
	if setAimNeckVisual then
		setAimNeckVisual(aimLock and aimTargetMode == "Neck")
	end
	if setAimBodyVisual then
		setAimBodyVisual(aimLock and aimTargetMode == "Body")
	end
end

addToggle(combatPage, "Prediction (Strafe Lead)", predictionEnabled, function(v)
	predictionEnabled = v
end)
addStepControl(combatPage, "Prediction Strength (%)", math.floor(predictionStrength * 100), 10, 0, 200, function(v)
	predictionStrength = v / 100
end)

local selectTpBtn = addActionButton(combatPage, "TP Target: None", Color3.fromRGB(48, 118, 148), function()
	cycleSelectedTpPlayer()
end)

updateSelectedTpPlayerButton = function()
	if not selectTpBtn then
		return
	end
	if selectedTpPlayer and selectedTpPlayer.Parent then
		selectTpBtn.Text = "TP Target: " .. selectedTpPlayer.Name
	else
		selectTpBtn.Text = "TP Target: None"
	end
end

addActionButton(combatPage, "Refresh TP Players", Color3.fromRGB(64, 74, 96), function()
	rebuildTpPlayerCandidates(true)
end)

addActionButton(combatPage, "TP Kill Selected & Return", Color3.fromRGB(190, 58, 78), function()
	triggerTpKillSelectedAndReturn()
end)

addToggle(combatPage, "No Recoil", noRecoilEnabled, function(v)
	noRecoilEnabled = v
end)
addStepControl(combatPage, "No Recoil Strength (%)", math.floor(noRecoilStrength * 100), 5, 0, 100, function(v)
	noRecoilStrength = v / 100
end)
addStepControl(combatPage, "Anti-Sky Recoil (%)", math.floor(antiSkyRecoilStrength * 100), 10, 0, 200, function(v)
	antiSkyRecoilStrength = v / 100
end)
addToggle(combatPage, "Wall Check", wallCheck, function(v)
	wallCheck = v
end)
addToggle(combatPage, "Auto Fire", autoFireInFOV, function(v)
	autoFireInFOV = v
	if not v then
		setHoldFireState(false)
	end
end)
addToggle(combatPage, "Hold Fire Mode", holdFireMode, function(v)
	holdFireMode = v
	if not v then
		setHoldFireState(false)
	end
end)
addToggle(combatPage, "Key [K] TP Behind Enemy", keyKTpBehind, function(v)
	keyKTpBehind = v
end)
addToggle(combatPage, "Key [L] TP 1 Round", keyLTpLoop, function(v)
	keyLTpLoop = v
end)
addActionButton(combatPage, "TP Behind Enemy Now [K]", Color3.fromRGB(185, 70, 55), function()
	local targetPlayer, aimPos = findNearestEnemyForTP()
	if targetPlayer and aimPos then
		teleportBehindAndFire(targetPlayer, aimPos)
	end
end)
addActionButton(combatPage, "TP Kill All (Once / No Loop)", Color3.fromRGB(145, 52, 130), function()
	triggerTpKillOneCycle()
end)
local _, setTpLoopBtnVisual = addToggle(combatPage, "TP Kill 1 Round [L]", tpKillActive, function(v)
	toggleAutoTpLoop(v)
end)
updateTpLoopButtonVisual = setTpLoopBtnVisual

addStepControl(combatPage, "TP Back Dist (x0.5)", math.floor(tpBackDistance * 2), 1, 4, 16, function(v)
	tpBackDistance = v * 0.5
end)
addStepControl(combatPage, "TP Burst Shots", tpBurstShots, 1, 1, 10, function(v)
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
addStepControl(combatPage, "Aim Tolerance (px)", aimTolerance, 2, 6, 90, function(v)
	aimTolerance = v
end)
addStepControl(combatPage, "TP Step Delay (x0.05s)", math.floor(tpKillDelay * 20), 1, 2, 20, function(v)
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
addActionButton(settingsPage, "Server Hop (ย้ายห้องหนีโปร)", Color3.fromRGB(45, 125, 155), function()
	hopToOtherServer()
end)

local resetBtn = Instance.new("TextButton")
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

rebuildTpPlayerCandidates(false)

Players.PlayerAdded:Connect(function()
	rebuildTpPlayerCandidates(true)
end)

Players.PlayerRemoving:Connect(function(removedPlayer)
	if currentLockedPlayer == removedPlayer then
		currentLockedPlayer = nil
	end
	if selectedTpPlayer == removedPlayer then
		selectedTpPlayer = nil
	end
	clearPlayerESP(removedPlayer)
	rebuildTpPlayerCandidates(true)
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

	local aimPos = (aimLock or autoFireInFOV or noRecoilEnabled) and resolveTargetPoint() or nil
	local targetScreenPos, onScreen

	if aimPos then
		targetScreenPos, onScreen = camera:WorldToViewportPoint(aimPos)
	end

	if aimLock and aimPos and onScreen and targetScreenPos and targetScreenPos.Z > 0 then
		pcall(function()
			camera.CameraType = Enum.CameraType.Custom
		end)
		local targetCFrame = CFrame.lookAt(camera.CFrame.Position, aimPos)
		if smoothness <= 0 then
			camera.CFrame = targetCFrame
		else
			local alpha = math.clamp(1 - smoothness, 0.45, 0.96)
			camera.CFrame = camera.CFrame:Lerp(targetCFrame, alpha)
		end
	elseif noRecoilEnabled and aimPos and onScreen and targetScreenPos and targetScreenPos.Z > 0 then
		local sinceShot = os.clock() - lastShotClock
		if sinceShot <= 0.25 or isHoldingMouse then
			local targetCFrame = CFrame.lookAt(camera.CFrame.Position, aimPos)
			local recoilAlpha = math.clamp(noRecoilStrength * 0.85, 0.15, 0.95)
			camera.CFrame = camera.CFrame:Lerp(targetCFrame, recoilAlpha)
		end
	end

	local shouldFire = false
	if autoFireInFOV and aimPos and onScreen and targetScreenPos and targetScreenPos.Z > 0 then
		local aimError = (Vector2.new(targetScreenPos.X, targetScreenPos.Y) - center).Magnitude
		if aimLock or aimError <= aimTolerance then
			shouldFire = true
		end
	end

	if shouldFire and fireRate > 0 then
		local interval = 1 / fireRate
		local now = os.clock()
		if (now - lastShotTime) >= interval then
			lastShotTime = now
			task.spawn(triggerShotNow)
		end
	elseif isHoldingMouse then
		setHoldFireState(false)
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
	local root = character and character:FindFirstChild("HumanoidRootPart")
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
