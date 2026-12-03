if _G.SECRET_HUB_LOADED then
    return
end
_G.SECRET_HUB_LOADED = true

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local CoreGui = game:GetService("CoreGui")

local player = Players.LocalPlayer

local Rayfield = loadstring(game:HttpGet("https://sirius.menu/rayfield"))()

local Window = Rayfield:CreateWindow({
    Name = "SECRET HUB",
    LoadingTitle = "Secret Hub",
    LoadingSubtitle = "Rayfield Interface",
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
local drawingOk = pcall(function()
    fovCircle = Drawing.new("Circle")
    fovCircle.Visible = showFov
    fovCircle.Radius = fovSize
    fovCircle.Thickness = 2
    fovCircle.NumSides = 64
    fovCircle.Filled = false
    fovCircle.Color = Color3.fromRGB(0, 255, 170)
    fovCircle.Transparency = 1
end)
