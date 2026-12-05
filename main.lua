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

	task.
