if _G.SECRET_HUB_LOADED then
    return
end
_G.SECRET_HUB_LOADED = true

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local CoreGui = game:GetService("CoreGui")

local player = Players.LocalPlayer

local okRayfield, Rayfield = pcall(function()
    return loadstring(game:HttpGet("https://sirius.menu/rayfield", true))()
end)

if not okRayfield or not Rayfield then
    warn("[SECRET HUB] Failed to load Rayfield UI")
    _G.SECRET_HUB_LOADED = false
    return
end

local Window = Rayfield:CreateWindow({
    Name = "SECRET HUB",
    LoadingTitle = "Secret Hub",
    LoadingSubtitle = "Combat & Visual Panel",
    ConfigurationSaving = {
        Enabled = false
    }
})

local Main = Window:CreateTab("Main", 4483362458)
local Combat = Window:CreateTab("Combat", 4483362458)
local Visual = Window:CreateTab("Visual", 4483362458)
local Movement = Window:CreateTab("Movement", 4483362458)
local Settings = Window:CreateTab("Settings", 4483362458)

local flying = false
local noclip = false
local flySpeed = 50
local wasFlying = false
local wasNoclip = false

local aimLock = false
local wallCheck = true
local teamCheck = true
local smoothness = 0.15

local autoFireInFOV = false
local fireRate = 12
local lastShotTime = 0
local isFiring = false

local fovSize = 150
local showFov = true

local espCharacter = false
local espName = false
local espTeamCheck = true

local currentLockedPlayer = nil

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
    if not character then return nil end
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
    if not drawingOk then return nil end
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
    if not character then return end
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

local function isValidTargetPlayer(targetPlayer, maxRadius)
    if not targetPlayer or targetPlayer == player then
        return nil, math.huge
    end
    if teamCheck and isSameTeam(targetPlayer) then
        return nil, math.huge
    end

    local character = targetPlayer.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local head = character and character:FindFirstChild("Head")

    if not character or not humanoid or humanoid.Health <= 0 or not head or not head:IsA("BasePart") then
        return nil, math.huge
    end

    if character:FindFirstChildOfClass("ForceField") then
        return nil, math.huge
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
        local stickyHead = isValidTargetPlayer(currentLockedPlayer, fovSize * 1.15)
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
        local head, dist = isValidTargetPlayer(targetPlayer, shortestDist)
        if head and dist < shortestDist then
            shortestDist = dist
            bestHead = head
            bestPlayer = targetPlayer
        end
    end

    currentLockedPlayer = bestPlayer
    return bestHead
end

local function fireOnce()
    if isFiring then return end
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
            task.wait(0.02)
            mouse1release()
        end)
    elseif type(mouse1click) == "function" then
        pcall(function()
            mouse1click()
        end)
    end

    isFiring = false
end

-- แท็บ Main
pcall(function()
    Main:CreateSection("Status")
    Main:CreateLabel("Drawing FOV Support: " .. tostring(drawingOk))
    Main:CreateButton({
        Name = "Test Notification",
        Callback = function()
            pcall(function()
                Rayfield:Notify({
                    Title = "SECRET HUB",
                    Content = "UI & Loops Running Normally",
                    Duration = 3
                })
            end)
        end
    })
end)

-- แท็บ Combat
pcall(function()
    Combat:CreateSection("Aim & Auto Fire")
    Combat:CreateToggle({
        Name = "Aimlock (Head Lock)",
        CurrentValue = false,
        Callback = function(Value)
            aimLock = Value
            if not Value then
                currentLockedPlayer = nil
            end
        end
    })

    Combat:CreateToggle({
        Name = "Wall Check",
        CurrentValue = true,
        Callback = function(Value)
            wallCheck = Value
        end
    })

    Combat:CreateToggle({
        Name = "Auto Fire (When Aimed at Head)",
        CurrentValue = false,
        Callback = function(Value)
            autoFireInFOV = Value
        end
    })

    Combat:CreateSlider({
        Name = "Auto Fire Speed (Shots/Sec)",
        Range = {1, 25},
        Increment = 1,
        CurrentValue = 12,
        Callback = function(Value)
            fireRate = Value
        end
    })

    Combat:CreateToggle({
        Name = "Team Check",
        CurrentValue = true,
        Callback = function(Value)
            teamCheck = Value
        end
    })

    Combat:CreateSlider({
        Name = "Lock Smoothness (0 = Instant)",
        Range = {0, 80},
        Increment = 5,
        CurrentValue = 15,
        Callback = function(Value)
            smoothness = Value / 100
        end
    })
end)

-- แท็บ Visual
pcall(function()
    Visual:CreateSection("FOV & ESP")
    Visual:CreateSlider({
        Name = "FOV Size",
        Range = {50, 500},
        Increment = 10,
        CurrentValue = 150,
        Callback = function(Value)
            fovSize = Value
            if drawingOk and fovCircle then
                pcall(function()
                    fovCircle.Radius = fovSize
                end)
            end
        end
    })

    Visual:CreateToggle({
        Name = "Show FOV",
        CurrentValue = true,
        Callback = function(Value)
            showFov = Value
            if drawingOk and fovCircle then
                pcall(function()
                    fovCircle.Visible = showFov
                end)
            end
        end
    })

    Visual:CreateToggle({
        Name = "ESP Character (Highlight)",
        CurrentValue = false,
        Callback = function(Value)
            espCharacter = Value
        end
    })

    Visual:CreateToggle({
        Name = "ESP Name",
        CurrentValue = false,
        Callback = function(Value)
            espName = Value
        end
    })

    Visual:CreateToggle({
        Name = "ESP Team Check",
        CurrentValue = true,
        Callback = function(Value)
            espTeamCheck = Value
        end
    })
end)

-- แท็บ Movement
pcall(function()
    Movement:CreateSection("Movement")
    Movement:CreateToggle({
        Name = "Fly",
        CurrentValue = false,
        Callback = function(Value)
            flying = Value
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
        end
    })

    Movement:CreateSlider({
        Name = "Fly Speed",
        Range = {10, 150},
        Increment = 5,
        CurrentValue = 50,
        Callback = function(Value)
            flySpeed = Value
        end
    })

    Movement:CreateToggle({
        Name = "Noclip",
        CurrentValue = false,
        Callback = function(Value)
            noclip = Value
            if not noclip and wasNoclip then
                resetCharacterCollisions(player.Character, true)
            end
            wasNoclip = noclip
        end
    })
end)

-- แท็บ Settings
pcall(function()
    Settings:CreateSection("Character")
    Settings:CreateButton({
        Name = "Reset Character",
        Callback = function()
            local character = player.Character
            if character then
                character:BreakJoints()
            end
        end
    })
end)

Players.PlayerRemoving:Connect(function(removedPlayer)
    if currentLockedPlayer == removedPlayer then
        currentLockedPlayer = nil
    end
    clearPlayerESP(removedPlayer)
end)

RunService.RenderStepped:Connect(function()
    local camera = workspace.CurrentCamera
    if not camera then return end

    local center = Vector2.new(camera.ViewportSize.X / 2, camera.ViewportSize.Y / 2)

    if drawingOk and fovCircle then
        pcall(function()
            fovCircle.Position = center
            fovCircle.Radius = fovSize
            fovCircle.Visible = showFov
            fovCircle.Color = currentLockedPlayer and Color3.fromRGB(255, 65, 65) or Color3.fromRGB(0, 255, 170)
        end)
    end

    local targetHead = (aimLock or autoFireInFOV) and resolveTargetHead() or nil

    if aimLock and targetHead then
        local targetCFrame = CFrame.lookAt(camera.CFrame.Position, targetHead.Position)
        if smoothness <= 0 then
            camera.CFrame = targetCFrame
        else
            local alpha = math.clamp(1 - smoothness, 0.08, 1)
            camera.CFrame = camera.CFrame:Lerp(targetCFrame, alpha)
        end
    end

    if autoFireInFOV and targetHead and fireRate > 0 then
        local headScreenPos, onScreen = camera:WorldToViewportPoint(targetHead.Position)
        if onScreen and headScreenPos.Z > 0 then
            local aimError = (Vector2.new(headScreenPos.X, headScreenPos.Y) - center).Magnitude
            if aimError <= 28 then
                local interval = 1 / fireRate
                local now = os.clock()
                if (now - lastShotTime) >= interval then
                    lastShotTime = now
                    task.spawn(fireOnce)
                end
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
                local screenPos, onScreen = camera:WorldToViewportPoint(worldPos)
                if onScreen and screenPos.Z > 0 then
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
    if not character then return end

    local humanoid = character:FindFirstChildOfClass("Humanoid")
    local root = character:FindFirstChild("HumanoidRootPart")
    if not humanoid or not root then return end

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
    else
        humanoid.PlatformStand = false
    end
end)

pcall(function()
    Rayfield:Notify({
        Title = "SECRET HUB",
        Content = "Loaded Successfully",
        Duration = 4
    })
end)
