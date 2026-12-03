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

-- สถานะฟีเจอร์
local aimLock = false
local wallCheck = true
local teamCheck = true
local smoothness = 0.05
local mouseAssist = true
local aimTolerance = 10

local autoFireInFOV = false
local fireRate = 14
local lastShotTime = 0
local isFiring = false

local keyXTpBehind = true
local tpKillActive = false
local tpKillDelay = 0.25
local lastTpTime = 0
local savedReturnCFrame = nil

local fovSize = 150
local showFov = true

local espCharacter = false
local espName = false
local espTeamCheck = true

local speedEnabled = false
local walkSpeedValue = 28

local flying = false
local noclip = false
local flySpeed = 50
local wasFlying = false
local wasNoclip = false

local currentLockedPlayer = nil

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
