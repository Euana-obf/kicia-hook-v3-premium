--[=[
    LUAX | Obsidian UI + Server Detection Profile Guard
    Target universe: 10768266283
    Built from the uploaded scripts, with duplicated/unsafe experimental code removed.

    Notes:
    - Skin overrides are client-side presentation only; they do not grant server ownership.
    - No guessed UnlockAll remotes are fired.
    - Requires an executor that supports loadstring + game:HttpGet.
]=]

if game.GameId ~= 10768266283 then
    warn("[LuaX] Wrong game universe. Expected 10768266283, got " .. tostring(game.GameId))
    return
end

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")
local ENV = (getgenv and getgenv()) or _G
local ENV_KEY = "__LUAX_OBSIDIAN_HUB"

if ENV[ENV_KEY] and type(ENV[ENV_KEY].Unload) == "function" then
    pcall(ENV[ENV_KEY].Unload)
end

local STATE = {
    Unloaded = false,
    Connections = {},
    AimEnabled = false,
    SilentAimEnabled = false,
    WallbangEnabled = false,
    InSilentHook = false,
    SilentHookInstalled = false,
    ServerProfileGuard = false,
    AimFOV = 300,
    AimSmooth = 0.50,
    AimPart = "Head",
    TeamCheck = true,
    WallCheck = true,
    ESPEnabled = false,
    ESPHighlight = true,
    ESPNames = true,
    ESPDistance = true,
    ESPHealth = true,
    ESPBoxes = true,
    EnemyGlow = false,
    GlowColor = Color3.fromRGB(160, 110, 255),
    TriggerEnabled = false,
    TriggerDelay = 65,
    AntiSmoke = false,
    SmokeTransparency = 0.35,
    Noclip = false,
    ThirdPerson = false,
    CameraDistance = 12,
    AimHeld = false,
    LastTarget = nil,
    LastAimUpdate = 0,
    LastTrigger = 0,
    TriggerDown = false,
    OriginalCollide = {},
    OriginalSmoke = {},
    OriginalGlow = {},
    OriginalCamera = nil,
    Highlights = {},
    Tags = {},
    Drawings = {},
    SkinState = nil,
    SkinOriginalGet = nil,
    SkinReplacementGet = nil,
    SkinWeapons = {},
    SelectedSkins = {},
    SkinReady = false,
    SkinError = nil,
    Library = nil,
    SaveManager = nil,
    ThemeManager = nil,
}
ENV[ENV_KEY] = STATE

local function track(connection)
    table.insert(STATE.Connections, connection)
    return connection
end

local function notify(title, message)
    if STATE.Library then
        pcall(function()
            STATE.Library:Notify({ Title = title, Description = message, Time = 4 })
        end)
    else
        warn("[LuaX] " .. tostring(title) .. ": " .. tostring(message))
    end
end

local function isSameTeam(target)
    if not target then return false end
    if LocalPlayer.Team and target.Team then
        return LocalPlayer.Team == target.Team
    end
    if LocalPlayer.TeamColor and target.TeamColor then
        return LocalPlayer.TeamColor == target.TeamColor
    end
    return false
end

local function getCamera()
    return Workspace.CurrentCamera
end

local function getTargetPart(character)
    if not character then return nil end
    if STATE.AimPart == "Closest" then
        local camera = getCamera()
        local best, bestDistance = nil, math.huge
        for _, name in ipairs({ "Head", "UpperTorso", "Torso", "HumanoidRootPart" }) do
            local part = character:FindFirstChild(name)
            if part and part:IsA("BasePart") and camera then
                local screen, visible = camera:WorldToViewportPoint(part.Position)
                if visible and screen.Z > 0 then
                    local center = camera.ViewportSize * 0.5
                    local distance = (Vector2.new(screen.X, screen.Y) - center).Magnitude
                    if distance < bestDistance then
                        best, bestDistance = part, distance
                    end
                end
            end
        end
        return best
    end
    return character:FindFirstChild(STATE.AimPart)
        or character:FindFirstChild("Head")
        or character:FindFirstChild("HumanoidRootPart")
end

local function isOccluded(character, part)
    local camera = getCamera()
    if not camera or not part then return true end
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.IgnoreWater = true
    params.FilterDescendantsInstances = { LocalPlayer.Character, camera, character }
    local direction = part.Position - camera.CFrame.Position
    local hit = Workspace:Raycast(camera.CFrame.Position, direction, params)
    return hit ~= nil and not hit.Instance:IsDescendantOf(character)
end

local function getBestTarget()
    local camera = getCamera()
    if not camera then return nil end
    local center = camera.ViewportSize * 0.5
    local bestPart, bestDistance = nil, STATE.AimFOV

    for _, target in ipairs(Players:GetPlayers()) do
        if target ~= LocalPlayer and (not STATE.TeamCheck or not isSameTeam(target)) then
            local character = target.Character
            local humanoid = character and character:FindFirstChildOfClass("Humanoid")
            local part = character and getTargetPart(character)
            if humanoid and humanoid.Health > 0 and part then
                local screen, visible = camera:WorldToViewportPoint(part.Position)
                if visible and screen.Z > 0 then
                    local distance = (Vector2.new(screen.X, screen.Y) - center).Magnitude
                    if distance < bestDistance and (not STATE.WallCheck or not isOccluded(character, part)) then
                        bestPart, bestDistance = part, distance
                    end
                end
            end
        end
    end
    return bestPart
end

-- FOV ring: Drawing when available, ScreenGui fallback otherwise.
local FOVDrawing
local VisualGui = Instance.new("ScreenGui")
VisualGui.Name = "LuaXVisuals"
VisualGui.ResetOnSpawn = false
VisualGui.IgnoreGuiInset = true
VisualGui.DisplayOrder = 180
VisualGui.Parent = PlayerGui

local FOVFrame = Instance.new("Frame")
FOVFrame.Name = "FOVRing"
FOVFrame.AnchorPoint = Vector2.new(0.5, 0.5)
FOVFrame.Position = UDim2.fromScale(0.5, 0.5)
FOVFrame.Size = UDim2.fromOffset(STATE.AimFOV * 2, STATE.AimFOV * 2)
FOVFrame.BackgroundTransparency = 1
FOVFrame.Visible = false
FOVFrame.Parent = VisualGui
local FOVCorner = Instance.new("UICorner")
FOVCorner.CornerRadius = UDim.new(1, 0)
FOVCorner.Parent = FOVFrame
local FOVStroke = Instance.new("UIStroke")
FOVStroke.Color = Color3.fromRGB(160, 110, 255)
FOVStroke.Thickness = 1.5
FOVStroke.Transparency = 0.15
FOVStroke.Parent = FOVFrame

pcall(function()
    if Drawing and type(Drawing.new) == "function" then
        FOVDrawing = Drawing.new("Circle")
        FOVDrawing.NumSides = 64
        FOVDrawing.Thickness = 1.5
        FOVDrawing.Filled = false
        FOVDrawing.Color = Color3.fromRGB(160, 110, 255)
        FOVDrawing.Transparency = 0.85
        FOVDrawing.Visible = false
    end
end)

local function makeDrawing(kind, color, thickness, filled)
    if not Drawing or type(Drawing.new) ~= "function" then return nil end
    local ok, object = pcall(Drawing.new, kind)
    if not ok or not object then return nil end
    pcall(function()
        object.Visible = false
        object.Color = color
        object.Thickness = thickness or 1
        if filled ~= nil then object.Filled = filled end
        object.Transparency = 1
    end)
    return object
end

local function getDrawingSet(userId)
    if STATE.Drawings[userId] then return STATE.Drawings[userId] end
    local set = {
        Outline = makeDrawing("Square", Color3.fromRGB(8, 8, 12), 3, false),
        Box = makeDrawing("Square", Color3.fromRGB(160, 110, 255), 1.5, false),
        HealthBG = makeDrawing("Square", Color3.fromRGB(15, 15, 20), 1, true),
        Health = makeDrawing("Square", Color3.fromRGB(90, 240, 140), 1, true),
    }
    STATE.Drawings[userId] = set
    return set
end

local function hideDrawingSet(set)
    if not set then return end
    for _, object in pairs(set) do
        if object then pcall(function() object.Visible = false end) end
    end
end

local function removeDrawingSet(userId)
    local set = STATE.Drawings[userId]
    if not set then return end
    for _, object in pairs(set) do
        if object then pcall(function() object:Remove() end) end
    end
    STATE.Drawings[userId] = nil
end

local function cleanupPlayer(userId)
    if STATE.Highlights[userId] then
        pcall(function() STATE.Highlights[userId]:Destroy() end)
        STATE.Highlights[userId] = nil
    end
    if STATE.Tags[userId] then
        pcall(function() STATE.Tags[userId]:Destroy() end)
        STATE.Tags[userId] = nil
    end
    removeDrawingSet(userId)
end

local function cleanupESP()
    for userId in pairs(STATE.Highlights) do cleanupPlayer(userId) end
    for userId in pairs(STATE.Tags) do cleanupPlayer(userId) end
    for userId in pairs(STATE.Drawings) do removeDrawingSet(userId) end
    for part, old in pairs(STATE.OriginalGlow) do
        if part and part.Parent then
            pcall(function() part.Color = old.Color; part.Material = old.Material end)
        end
    end
    table.clear(STATE.OriginalGlow)
end

local function renderESP(target)
    local character = target.Character
    local userId = target.UserId
    if not STATE.ESPEnabled or not character or not character.Parent or (STATE.TeamCheck and isSameTeam(target)) then
        cleanupPlayer(userId)
        return
    end
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    local root = character:FindFirstChild("HumanoidRootPart")
    local head = character:FindFirstChild("Head")
    if not humanoid or humanoid.Health <= 0 or not root then
        cleanupPlayer(userId)
        return
    end

    local color = STATE.GlowColor
    local blocked = STATE.WallCheck and isOccluded(character, head or root)

    if STATE.ESPHighlight then
        local highlight = STATE.Highlights[userId]
        if not highlight or highlight.Parent ~= character then
            if highlight then pcall(function() highlight:Destroy() end) end
            highlight = Instance.new("Highlight")
            highlight.Name = "LuaXESP"
            highlight.Adornee = character
            highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
            highlight.FillTransparency = 0.72
            highlight.OutlineTransparency = 0.08
            highlight.Parent = character
            STATE.Highlights[userId] = highlight
        end
        highlight.FillColor = blocked and Color3.fromRGB(255, 75, 85) or color
        highlight.OutlineColor = blocked and Color3.fromRGB(255, 110, 120) or color
    elseif STATE.Highlights[userId] then
        STATE.Highlights[userId]:Destroy()
        STATE.Highlights[userId] = nil
    end

    if STATE.EnemyGlow then
        for _, part in ipairs(character:GetDescendants()) do
            if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
                if not STATE.OriginalGlow[part] then
                    STATE.OriginalGlow[part] = { Color = part.Color, Material = part.Material }
                end
                part.Color = color
                part.Material = Enum.Material.Neon
            end
        end
    end

    local tag = STATE.Tags[userId]
    if STATE.ESPNames or STATE.ESPDistance or STATE.ESPHealth then
        if not tag or tag.Parent ~= VisualGui then
            if tag then pcall(function() tag:Destroy() end) end
            tag = Instance.new("BillboardGui")
            tag.Name = "LuaXESPTag_" .. tostring(userId)
            tag.Adornee = head or root
            tag.Size = UDim2.fromOffset(190, 48)
            tag.StudsOffset = Vector3.new(0, 3.1, 0)
            tag.AlwaysOnTop = true
            tag.Parent = VisualGui
            local label = Instance.new("TextLabel")
            label.Name = "Info"
            label.Size = UDim2.fromScale(1, 1)
            label.BackgroundTransparency = 1
            label.Font = Enum.Font.GothamSemibold
            label.TextSize = 12
            label.TextColor3 = Color3.fromRGB(245, 245, 250)
            label.TextStrokeTransparency = 0.25
            label.TextWrapped = true
            label.Parent = tag
            STATE.Tags[userId] = tag
        end
        tag.Adornee = head or root
        local parts = {}
        if STATE.ESPNames then table.insert(parts, target.DisplayName) end
        if STATE.ESPDistance then
            local myRoot = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            if myRoot then table.insert(parts, tostring(math.floor((root.Position - myRoot.Position).Magnitude)) .. "m") end
        end
        if STATE.ESPHealth then table.insert(parts, string.format("HP %d/%d", math.floor(humanoid.Health), math.floor(humanoid.MaxHealth))) end
        tag.Info.Text = table.concat(parts, "  |  ")
    elseif tag then
        tag:Destroy()
        STATE.Tags[userId] = nil
    end

    local set = getDrawingSet(userId)
    if set.Box or set.Outline or set.Health then
        local camera = getCamera()
        if not camera then hideDrawingSet(set); return end
        local topWorld = (head and head.Position or root.Position) + Vector3.new(0, 0.9, 0)
        local bottomWorld = root.Position - Vector3.new(0, 2.7, 0)
        local top, topVisible = camera:WorldToViewportPoint(topWorld)
        local bottom, bottomVisible = camera:WorldToViewportPoint(bottomWorld)
        if topVisible and bottomVisible and top.Z > 0 and bottom.Z > 0 then
            local height = math.max(12, math.abs(bottom.Y - top.Y))
            local width = height * 0.52
            local x, y = top.X - width * 0.5, math.min(top.Y, bottom.Y)
            if STATE.ESPBoxes then
                if set.Outline then set.Outline.Position = Vector2.new(x, y); set.Outline.Size = Vector2.new(width, height); set.Outline.Visible = true end
                if set.Box then set.Box.Position = Vector2.new(x, y); set.Box.Size = Vector2.new(width, height); set.Box.Color = blocked and Color3.fromRGB(255, 75, 85) or color; set.Box.Visible = true end
            else
                if set.Outline then set.Outline.Visible = false end
                if set.Box then set.Box.Visible = false end
            end
            if STATE.ESPHealth and set.HealthBG and set.Health then
                local ratio = math.clamp(humanoid.Health / math.max(humanoid.MaxHealth, 1), 0, 1)
                set.HealthBG.Position = Vector2.new(x - 6, y)
                set.HealthBG.Size = Vector2.new(3, height)
                set.HealthBG.Visible = true
                set.Health.Position = Vector2.new(x - 6, y + height * (1 - ratio))
                set.Health.Size = Vector2.new(3, height * ratio)
                set.Health.Color = Color3.fromRGB(255 * (1 - ratio), 255 * ratio, 90)
                set.Health.Visible = true
            else
                if set.HealthBG then set.HealthBG.Visible = false end
                if set.Health then set.Health.Visible = false end
            end
        else
            hideDrawingSet(set)
        end
    end
end

-- Smoke transparency with restoration of original values.
local function setSmokeObject(object)
    if not STATE.AntiSmoke or not object:IsA("BasePart") then return end
    if STATE.OriginalSmoke[object] == nil then
        STATE.OriginalSmoke[object] = object.Transparency
    end
    object.Transparency = STATE.SmokeTransparency
end

local function applyAntiSmoke()
    local folder = Workspace:FindFirstChild("Smokes")
    if not folder then return end
    for _, object in ipairs(folder:GetDescendants()) do setSmokeObject(object) end
end

local function restoreSmoke()
    for object, transparency in pairs(STATE.OriginalSmoke) do
        if object and object.Parent then
            pcall(function() object.Transparency = transparency end)
        end
    end
    table.clear(STATE.OriginalSmoke)
end

local function restoreNoclip()
    for part, canCollide in pairs(STATE.OriginalCollide) do
        if part and part.Parent then pcall(function() part.CanCollide = canCollide end) end
    end
    table.clear(STATE.OriginalCollide)
end

local function updateNoclip()
    local character = LocalPlayer.Character
    if not character then return end
    local seen = {}
    for _, part in ipairs(character:GetDescendants()) do
        if part:IsA("BasePart") then
            seen[part] = true
            if STATE.OriginalCollide[part] == nil then STATE.OriginalCollide[part] = part.CanCollide end
            if part.CanCollide then part.CanCollide = false end
        end
    end
    for part, old in pairs(STATE.OriginalCollide) do
        if not seen[part] then
            if part and part.Parent then pcall(function() part.CanCollide = old end) end
            STATE.OriginalCollide[part] = nil
        end
    end
end

local function enableThirdPerson()
    if not STATE.OriginalCamera then
        STATE.OriginalCamera = {
            Min = LocalPlayer.CameraMinZoomDistance,
            Max = LocalPlayer.CameraMaxZoomDistance,
            Mode = LocalPlayer.CameraMode,
        }
    end
    pcall(function()
        LocalPlayer.CameraMode = Enum.CameraMode.Classic
        LocalPlayer.CameraMinZoomDistance = STATE.CameraDistance
        LocalPlayer.CameraMaxZoomDistance = STATE.CameraDistance
    end)
end

local function restoreThirdPerson()
    local old = STATE.OriginalCamera
    if not old then return end
    STATE.OriginalCamera = nil
    pcall(function()
        LocalPlayer.CameraMinZoomDistance = math.min(old.Min, old.Max)
        LocalPlayer.CameraMaxZoomDistance = math.max(old.Min, old.Max)
        LocalPlayer.CameraMode = old.Mode
    end)
end

-- Skin catalog: derive valid weapon/skin IDs from the game's own modules.
local function findPath(root, ...)
    local current = root
    for _, name in ipairs({ ... }) do
        current = current:WaitForChild(name, 12)
        if not current then error("Missing module path: " .. name) end
    end
    return current
end

local function refreshSkinState()
    local state = STATE.SkinState
    if not state or type(state.get) ~= "function" then return end
    local ok, snapshot = pcall(state.get)
    if ok and snapshot and state.changed and type(state.changed.Fire) == "function" then
        pcall(state.changed.Fire, state.changed, snapshot)
    end
end

local function restoreSkinChanger()
    local state = STATE.SkinState
    if state and STATE.SkinOriginalGet and state.get == STATE.SkinReplacementGet then
        state.get = STATE.SkinOriginalGet
        refreshSkinState()
    end
    STATE.SkinReady = false
end

local function initSkinChanger()
    local ok, err = pcall(function()
        if not game:IsLoaded() then game.Loaded:Wait() end
        local shared = findPath(ReplicatedStorage, "Shared", "Config")
        local catalog = require(findPath(shared, "SkinCatalog"))
        local models = require(findPath(shared, "SkinModels"))
        local skinState = require(findPath(LocalPlayer, "PlayerScripts", "Client", "Controllers", "SkinState"))
        assert(type(catalog.byId) == "table" and type(models.entries) == "table", "Skin catalog format changed")
        assert(type(skinState.get) == "function" and type(skinState.changed) == "table", "SkinState API changed")

        local byId, weapons = {}, {}
        for _, entry in ipairs(models.entries) do
            local definition = catalog.byId[entry.skinId]
            if definition and definition.weaponId == entry.weaponId then
                local weapon = byId[entry.weaponId]
                if not weapon then
                    local standardId = catalog.standardByWeapon and catalog.standardByWeapon[entry.weaponId]
                    local standard = standardId and catalog.byId[standardId]
                    weapon = {
                        id = entry.weaponId,
                        label = ({ AK = "Vandal", Revolver = "Sheriff", SilentSMG = "Spectre", Scattergun = "Judge", Ranger = "Guardian", Harpoon = "Operator", Anvil = "Odin" })[entry.weaponId] or entry.weaponId,
                        skins = { { id = nil, name = "Default", image = standard and standard.iconAssetId or "" } },
                    }
                    byId[entry.weaponId] = weapon
                    table.insert(weapons, weapon)
                end
                table.insert(weapon.skins, { id = entry.skinId, name = definition.displayName or tostring(entry.skinId), image = definition.iconAssetId or "" })
            end
        end
        assert(#weapons > 0, "No valid skins found")
        table.sort(weapons, function(a, b) return a.label < b.label end)

        STATE.SkinState = skinState
        STATE.SkinOriginalGet = skinState.get
        STATE.SkinReplacementGet = function(...)
            local snapshot = STATE.SkinOriginalGet(...)
            if type(snapshot) ~= "table" or type(snapshot.equipped) ~= "table" then return snapshot end
            local copy = table.clone(snapshot)
            copy.equipped = table.clone(snapshot.equipped)
            for weaponId, skinId in pairs(STATE.SelectedSkins) do
                copy.equipped[weaponId] = skinId
            end
            return copy
        end
        skinState.get = STATE.SkinReplacementGet
        STATE.SkinWeapons = weapons
        STATE.SkinReady = true
        refreshSkinState()
    end)
    if not ok then
        STATE.SkinError = tostring(err)
        STATE.SkinReady = false
        warn("[LuaX] Skin changer unavailable: " .. STATE.SkinError)
    end
end

initSkinChanger()

-- Obsidian UI
local repo = "https://raw.githubusercontent.com/deividcomsono/Obsidian/main/"
local okLibrary, LibraryOrError = pcall(function()
    return loadstring(game:HttpGet(repo .. "Library.lua"))()
end)
if not okLibrary or type(LibraryOrError) ~= "table" then
    restoreSkinChanger()
    VisualGui:Destroy()
    warn("[LuaX] Obsidian failed to load: " .. tostring(LibraryOrError))
    return
end
local Library = LibraryOrError
STATE.Library = Library
local Options = Library.Options

local Window = Library:CreateWindow({
    Title = "LuaX",
    Footer = "LuaX | Server Profile Guard",
    NotifySide = "Right",
    ShowCustomCursor = true,
    MobileButtonsSide = "Right",
})

local Tabs = {
    Combat = Window:AddTab("Combat", "crosshair"),
    Visuals = Window:AddTab("Visuals", "eye"),
    Skins = Window:AddTab("Skins", "palette"),
    Misc = Window:AddTab("Misc", "sliders"),
    Settings = Window:AddTab("Settings", "settings"),
    Runtime = Window:AddTab("Runtime", "activity"),
}

local AimGroup = Tabs.Combat:AddGroupbox({ Side = "Left", Name = "AIM ASSIST", IconName = "crosshair" })
local SilentGroup = Tabs.Combat:AddGroupbox({ Side = "Right", Name = "SILENT AIM", IconName = "target" })
local AimTune = Tabs.Combat:AddGroupbox({ Side = "Right", Name = "TARGET SETTINGS", IconName = "target" })
local TriggerGroup = Tabs.Combat:AddGroupbox({ Side = "Left", Name = "TRIGGERBOT", IconName = "mouse-pointer-click" })
local ServerProfileGroup = Tabs.Combat:AddGroupbox({ Side = "Right", Name = "SERVER PROFILE", IconName = "shield-check" })

AimGroup:AddToggle("AimEnabled", { Text = "Enable Aim Assist", Default = false, Tooltip = "Camera-based aim assist" })
SilentGroup:AddToggle("SilentAimEnabled", { Text = "Enable Silent Aim", Default = false, Tooltip = "Redirects compatible Workspace:Raycast calls; custom projectile systems may not use this API." })
SilentGroup:AddToggle("WallbangEnabled", { Text = "Wallbang (client raycast only)", Default = false, Tooltip = "For compatible client raycasts, limits the raycast to the selected target character. Server validation may reject the hit." })
SilentGroup:AddLabel("Silent Aim uses the Aim Hold Key; hook support depends on the weapon trace API.")
SilentGroup:AddLabel("Wallbang is client-side only; server-side hit validation remains authoritative.", true)
ServerProfileGroup:AddToggle("ServerProfileGuard", { Text = "Server Profile Guard", Default = false, Tooltip = "Restricts large camera-to-ray direction offsets using the uploaded server thresholds." })
ServerProfileGroup:AddLabel("Yaw mismatch: 16° | Pitch: +16° / -24°", true)
ServerProfileGroup:AddLabel("Triggerbot fast-response threshold: 35 ms", true)
ServerProfileGroup:AddLabel("Local angle limiting can block redirection; disabling it does not prevent server detection.", true)
AimGroup:AddLabel("Aim Hold Key"):AddKeyPicker("AimKey", { Default = "MB2", Mode = "Hold", Text = "Aim Assist", NoUI = false })
AimTune:AddSlider("AimFOV", { Text = "FOV Radius", Default = 300, Min = 60, Max = 500, Rounding = 0, Suffix = "px" })
AimTune:AddSlider("AimSmooth", { Text = "Aim Power (Core Light)", Default = 50, Min = 10, Max = 100, Rounding = 0, Suffix = "%" })
AimTune:AddDropdown("AimPart", { Text = "Target Part", Values = { "Head", "UpperTorso", "HumanoidRootPart", "Closest" }, Default = "Head", Searchable = false })
AimTune:AddToggle("TeamCheck", { Text = "Team Check", Default = true })
AimTune:AddToggle("WallCheck", { Text = "Visible Check", Default = true })
TriggerGroup:AddToggle("TriggerEnabled", { Text = "Enable Triggerbot", Default = false, Tooltip = "Requires mouse1press/mouse1release executor functions" })
TriggerGroup:AddSlider("TriggerDelay", { Text = "Trigger Delay", Default = 65, Min = 60, Max = 300, Rounding = 0, Suffix = "ms" })

local ESPGroup = Tabs.Visuals:AddGroupbox({ Side = "Left", Name = "PLAYER ESP", IconName = "scan-eye" })
local ESPStyle = Tabs.Visuals:AddGroupbox({ Side = "Right", Name = "ESP STYLE", IconName = "paintbrush" })
ESPGroup:AddToggle("ESPEnabled", { Text = "Enable ESP", Default = false })
ESPGroup:AddToggle("ESPHighlight", { Text = "Highlight", Default = true })
ESPGroup:AddToggle("ESPNames", { Text = "Player Names", Default = true })
ESPGroup:AddToggle("ESPDistance", { Text = "Distance", Default = true })
ESPGroup:AddToggle("ESPHealth", { Text = "Health Bar / HP", Default = true })
ESPGroup:AddToggle("ESPBoxes", { Text = "2D Boxes", Default = true })
ESPStyle:AddToggle("EnemyGlow", { Text = "Enemy Glow", Default = false })
ESPStyle:AddLabel("Glow Color"):AddColorPicker("GlowColor", { Default = Color3.fromRGB(160, 110, 255), Title = "Enemy Glow Color" })

local SkinGroup = Tabs.Skins:AddGroupbox({ Side = "Left", Name = "LOCAL SKIN OVERRIDES", IconName = "palette" })
local SkinInfo = Tabs.Skins:AddGroupbox({ Side = "Right", Name = "STATUS", IconName = "info" })
SkinGroup:AddLabel("Selections affect local presentation only. They do not unlock inventory on the server.", true)
if STATE.SkinReady then
    for index, weapon in ipairs(STATE.SkinWeapons) do
        local values, defaultValue = {}, "Default"
        for _, skin in ipairs(weapon.skins) do
            table.insert(values, skin.name)
            if STATE.SelectedSkins[weapon.id] == skin.id then defaultValue = skin.name end
        end
        local optionId = "Skin_" .. tostring(index)
        SkinGroup:AddDropdown(optionId, {
            Text = weapon.label,
            Values = values,
            Default = defaultValue,
            Searchable = true,
            Callback = function(value)
                for _, skin in ipairs(weapon.skins) do
                    if skin.name == value then
                        STATE.SelectedSkins[weapon.id] = skin.id
                        refreshSkinState()
                        break
                    end
                end
            end,
        })
    end
    SkinInfo:AddLabel("Skin catalog loaded: " .. tostring(#STATE.SkinWeapons) .. " weapons", true)
else
    SkinInfo:AddLabel("Skin catalog unavailable: " .. tostring(STATE.SkinError or "unknown error"), true)
end
SkinInfo:AddButton({ Text = "Reset All Skin Overrides", Func = function()
    table.clear(STATE.SelectedSkins)
    refreshSkinState()
    notify("Skins", "All local skin overrides cleared")
end })

local MoveGroup = Tabs.Misc:AddGroupbox({ Side = "Left", Name = "MOVEMENT", IconName = "footprints" })
local CameraGroup = Tabs.Misc:AddGroupbox({ Side = "Right", Name = "CAMERA", IconName = "camera" })
local SmokeGroup = Tabs.Misc:AddGroupbox({ Side = "Right", Name = "ANTI-SMOKE", IconName = "cloud-off" })
MoveGroup:AddToggle("Noclip", { Text = "Noclip", Default = false })
CameraGroup:AddToggle("ThirdPerson", { Text = "Third Person", Default = false })
CameraGroup:AddSlider("CameraDistance", { Text = "Camera Distance", Default = 12, Min = 5, Max = 60, Rounding = 0, Suffix = " studs" })
SmokeGroup:AddToggle("AntiSmoke", { Text = "Reduce Smoke", Default = false })
SmokeGroup:AddSlider("SmokeTransparency", { Text = "Smoke Transparency", Default = 35, Min = 0, Max = 100, Rounding = 0, Suffix = "%" })

local MenuGroup = Tabs.Settings:AddGroupbox({ Side = "Left", Name = "MENU", IconName = "keyboard" })
local ConfigGroup = Tabs.Settings:AddGroupbox({ Side = "Right", Name = "CONFIGURATION", IconName = "save" })
MenuGroup:AddToggle("ShowKeybinds", { Text = "Show Keybind List", Default = true, Callback = function(value)
    if Library.KeybindFrame then Library.KeybindFrame.Visible = value end
end })
MenuGroup:AddLabel("Menu Toggle"):AddKeyPicker("MenuKeybind", { Default = "RightShift", NoUI = true, Text = "Toggle UI" })
ConfigGroup:AddButton({ Text = "Unload Hub", Func = function() Library:Unload() end })

-- Runtime / emulator diagnostics. These are capability checks, not anti-cheat bypasses.
local RuntimeGroup = Tabs.Runtime:AddGroupbox({ Side = "Left", Name = "EMULATOR / EXECUTOR CHECK", IconName = "monitor" })
local ProtectionGroup = Tabs.Runtime:AddGroupbox({ Side = "Right", Name = "ANTI-CHEAT STATUS", IconName = "shield-check" })
RuntimeGroup:AddLabel("Checks device hints and executor APIs. Emulator detection is heuristic only.", true)
RuntimeGroup:AddButton({ Text = "Run Environment Diagnostics", Func = function()
    local hints = {}
    local executorName = "Unknown"
    pcall(function()
        if type(identifyexecutor) == "function" then
            local name, version = identifyexecutor()
            executorName = tostring(name or "Unknown") .. (version and (" " .. tostring(version)) or "")
        elseif type(getexecutorname) == "function" then
            executorName = tostring(getexecutorname())
        end
    end)

    local touch = UserInputService.TouchEnabled
    local keyboard = UserInputService.KeyboardEnabled
    local gamepad = UserInputService.GamepadEnabled
    local platform = "Unknown"
    pcall(function() platform = tostring(UserInputService:GetPlatform()) end)
    local emulatorHint = (touch and keyboard) or gamepad

    local capabilities = {
        "loadstring=" .. tostring(type(loadstring) == "function"),
        "HttpGet=" .. tostring(type(game.HttpGet) == "function"),
        "Drawing=" .. tostring(Drawing ~= nil and type(Drawing.new) == "function"),
        "mouse input=" .. tostring(type(mouse1press) == "function" and type(mouse1release) == "function"),
        "hookmetamethod=" .. tostring(type(hookmetamethod) == "function"),
        "getconnections=" .. tostring(type(getconnections) == "function"),
        "request=" .. tostring(type(request) == "function" or type(http_request) == "function"),
    }
    notify("Runtime diagnostics", "Executor: " .. executorName .. " | Platform: " .. platform .. " | Touch: " .. tostring(touch) .. " | Keyboard: " .. tostring(keyboard) .. " | Gamepad: " .. tostring(gamepad))
    notify("Emulator estimate", emulatorHint and "Mixed input signals detected; emulator is possible, not confirmed." or "No mixed-input emulator hint detected. This is not proof of a physical device.")
    notify("Executor APIs", table.concat(capabilities, " | "))
end })

ProtectionGroup:AddLabel("Client cannot verify server anti-cheat internals or guarantee a bypass.", true)
ProtectionGroup:AddLabel("Server-side validation cannot be disabled by a LocalScript.", true)
ProtectionGroup:AddButton({ Text = "Check Compatibility", Func = function()
    local missing = {}
    if type(loadstring) ~= "function" then table.insert(missing, "loadstring") end
    if type(game.HttpGet) ~= "function" then table.insert(missing, "HttpGet") end
    if type(mouse1press) ~= "function" or type(mouse1release) ~= "function" then table.insert(missing, "mouse input APIs (Triggerbot unavailable)") end
    if not Drawing or type(Drawing.new) ~= "function" then table.insert(missing, "Drawing API (2D boxes use fallback / may be unavailable)") end
    if #missing == 0 then
        notify("Compatibility", "Required APIs for the current feature set are present. This does not mean anti-cheat safe or undetected.")
    else
        notify("Compatibility limitations", table.concat(missing, ", "))
    end
end })

-- Silent Aim compatibility hook. This only redirects Workspace:Raycast calls;
-- games using custom FastCast modules or server-side projectile remotes need a game-specific adapter.
if type(hookmetamethod) == "function" and type(newcclosure) == "function" then
    local oldNamecall
    local okHook, hookResult = pcall(function()
        oldNamecall = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
            local args = table.pack(...)
            if STATE.Unloaded or not STATE.SilentAimEnabled or STATE.InSilentHook then
                return oldNamecall(self, table.unpack(args, 1, args.n))
            end
            local method = getnamecallmethod and getnamecallmethod()
            local aimHeld = STATE.AimHeld
            pcall(function()
                if Library.Options.AimKey then aimHeld = aimHeld or Library.Options.AimKey:GetState() end
            end)
            if aimHeld and self == Workspace and method == "Raycast" and typeof(args[1]) == "Vector3" and typeof(args[2]) == "Vector3" then
                local camera = getCamera()
                local localCharacter = LocalPlayer.Character
                local localRoot = localCharacter and localCharacter:FindFirstChild("HumanoidRootPart")
                local nearCamera = camera and (args[1] - camera.CFrame.Position).Magnitude < 12
                local nearPlayer = localRoot and (args[1] - localRoot.Position).Magnitude < 18
                if camera and (nearCamera or nearPlayer) then
                    STATE.InSilentHook = true
                    local targetPart = getBestTarget()
                    STATE.InSilentHook = false
                    if targetPart and targetPart.Parent then
                        local origin, direction = args[1], args[2]
                        local length = direction.Magnitude
                        if length > 0 then
                            local redirected = targetPart.Position - origin
                            if redirected.Magnitude > 0 then
                                local allowRedirect = true
                                if STATE.ServerProfileGuard then
                                    -- Mirror the uploaded server module's camera/ray mismatch envelope.
                                    -- This only limits local redirection; the server may use additional signals.
                                    local look = camera.CFrame.LookVector
                                    local a = look.Unit
                                    local b = redirected.Unit
                                    local camYaw = math.atan2(-a.X, -a.Z)
                                    local rayYaw = math.atan2(-b.X, -b.Z)
                                    local camPitch = math.asin(math.clamp(a.Y, -1, 1))
                                    local rayPitch = math.asin(math.clamp(b.Y, -1, 1))
                                    local yawDelta = math.abs((rayYaw - camYaw + math.pi) % (2 * math.pi) - math.pi)
                                    yawDelta = math.deg(yawDelta * math.cos((camPitch + rayPitch) / 2))
                                    local pitchDelta = math.deg(rayPitch - camPitch)
                                    local pitchLimit = pitchDelta >= 0 and 16 or 24
                                    allowRedirect = yawDelta < 16 and math.abs(pitchDelta) < pitchLimit
                                end
                                if allowRedirect then
                                    args[2] = redirected.Unit * length
                                    -- Client-side wall-ignore adapter for games whose weapon trace uses
                                    -- Workspace:Raycast. This cannot override server-side hit validation.
                                    if STATE.WallbangEnabled and (args[3] == nil or typeof(args[3]) == "RaycastParams") then
                                        local targetCharacter = targetPart:FindFirstAncestorOfClass("Model")
                                        if targetCharacter then
                                            local targetOnly = RaycastParams.new()
                                            targetOnly.FilterType = Enum.RaycastFilterType.Include
                                            targetOnly.FilterDescendantsInstances = { targetCharacter }
                                            targetOnly.IgnoreWater = true
                                            if args[3] then
                                                pcall(function()
                                                    targetOnly.CollisionGroup = args[3].CollisionGroup
                                                    targetOnly.RespectCanCollide = args[3].RespectCanCollide
                                                end)
                                            end
                                            args[3] = targetOnly
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            return oldNamecall(self, table.unpack(args, 1, args.n))
        end))
    end)
    STATE.SilentHookInstalled = okHook and type(oldNamecall) == "function"
    if not STATE.SilentHookInstalled then
        warn("[LuaX] Silent Aim hook unavailable: " .. tostring(hookResult))
    end
end

-- Report Roblox teleport failures with the platform-provided reason.
track(Players.LocalPlayer.OnTeleport:Connect(function(state, placeId, spawnName)
    if state == Enum.TeleportState.Failed then
        notify("Teleport failed", "Roblox reported a teleport failure. Check network, destination access, or server availability.")
    end
end))

-- Wire UI state to the feature state.
Library.Toggles.AimEnabled:OnChanged(function() STATE.AimEnabled = Library.Toggles.AimEnabled.Value end)
Library.Toggles.SilentAimEnabled:OnChanged(function() STATE.SilentAimEnabled = Library.Toggles.SilentAimEnabled.Value end)
Library.Toggles.WallbangEnabled:OnChanged(function() STATE.WallbangEnabled = Library.Toggles.WallbangEnabled.Value end)
Library.Toggles.ServerProfileGuard:OnChanged(function() STATE.ServerProfileGuard = Library.Toggles.ServerProfileGuard.Value end)
Library.Options.AimFOV:OnChanged(function() STATE.AimFOV = Library.Options.AimFOV.Value end)
Library.Options.AimSmooth:OnChanged(function() STATE.AimSmooth = math.clamp(Library.Options.AimSmooth.Value / 100, 0.05, 1) end)
Library.Options.AimPart:OnChanged(function() STATE.AimPart = Library.Options.AimPart.Value end)
Library.Toggles.TeamCheck:OnChanged(function() STATE.TeamCheck = Library.Toggles.TeamCheck.Value end)
Library.Toggles.WallCheck:OnChanged(function() STATE.WallCheck = Library.Toggles.WallCheck.Value end)
Library.Toggles.TriggerEnabled:OnChanged(function()
    STATE.TriggerEnabled = Library.Toggles.TriggerEnabled.Value
    if not STATE.TriggerEnabled and STATE.TriggerDown then
        STATE.TriggerDown = false
        if type(mouse1release) == "function" then pcall(mouse1release) end
    end
end)
Library.Options.TriggerDelay:OnChanged(function() STATE.TriggerDelay = math.max(60, Library.Options.TriggerDelay.Value) end)
Library.Toggles.ESPEnabled:OnChanged(function()
    STATE.ESPEnabled = Library.Toggles.ESPEnabled.Value
    if not STATE.ESPEnabled then cleanupESP() end
end)
Library.Toggles.ESPHighlight:OnChanged(function() STATE.ESPHighlight = Library.Toggles.ESPHighlight.Value end)
Library.Toggles.ESPNames:OnChanged(function() STATE.ESPNames = Library.Toggles.ESPNames.Value end)
Library.Toggles.ESPDistance:OnChanged(function() STATE.ESPDistance = Library.Toggles.ESPDistance.Value end)
Library.Toggles.ESPHealth:OnChanged(function() STATE.ESPHealth = Library.Toggles.ESPHealth.Value end)
Library.Toggles.ESPBoxes:OnChanged(function() STATE.ESPBoxes = Library.Toggles.ESPBoxes.Value end)
Library.Toggles.EnemyGlow:OnChanged(function()
    STATE.EnemyGlow = Library.Toggles.EnemyGlow.Value
    if not STATE.EnemyGlow then
        for part, old in pairs(STATE.OriginalGlow) do
            if part and part.Parent then pcall(function() part.Color = old.Color; part.Material = old.Material end) end
        end
        table.clear(STATE.OriginalGlow)
    end
end)
Library.Options.GlowColor:OnChanged(function() STATE.GlowColor = Library.Options.GlowColor.Value end)
Library.Toggles.Noclip:OnChanged(function()
    STATE.Noclip = Library.Toggles.Noclip.Value
    if not STATE.Noclip then restoreNoclip() end
end)
Library.Toggles.ThirdPerson:OnChanged(function()
    STATE.ThirdPerson = Library.Toggles.ThirdPerson.Value
    if not STATE.ThirdPerson then restoreThirdPerson() end
end)
Library.Options.CameraDistance:OnChanged(function() STATE.CameraDistance = Library.Options.CameraDistance.Value end)
Library.Toggles.AntiSmoke:OnChanged(function()
    STATE.AntiSmoke = Library.Toggles.AntiSmoke.Value
    if STATE.AntiSmoke then applyAntiSmoke() else restoreSmoke() end
end)
Library.Options.SmokeTransparency:OnChanged(function()
    STATE.SmokeTransparency = Library.Options.SmokeTransparency.Value / 100
    if STATE.AntiSmoke then applyAntiSmoke() end
end)

Library.ToggleKeybind = Library.Options.MenuKeybind

-- Built-in theme/config managers.
local addonOK, addonErr = pcall(function()
    local ThemeManager = loadstring(game:HttpGet(repo .. "addons/ThemeManager.lua"))()
    local SaveManager = loadstring(game:HttpGet(repo .. "addons/SaveManager.lua"))()
    ThemeManager:SetLibrary(Library)
    SaveManager:SetLibrary(Library)
    SaveManager:IgnoreThemeSettings()
    SaveManager:SetIgnoreIndexes({ "MenuKeybind" })
    ThemeManager:SetFolder("LuaX")
    SaveManager:SetFolder("LuaX")
    SaveManager:BuildConfigSection(Tabs.Settings)
    ThemeManager:ApplyToTab(Tabs.Settings)
    STATE.ThemeManager = ThemeManager
    STATE.SaveManager = SaveManager
    SaveManager:LoadAutoloadConfig()
end)
if not addonOK then warn("[LuaX] Config/theme addons unavailable: " .. tostring(addonErr)) end

local function isCrosshairOnEnemy()
    local camera = getCamera()
    if not camera then return false end
    local center = camera.ViewportSize * 0.5
    local ray = camera:ViewportPointToRay(center.X, center.Y)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.IgnoreWater = true
    params.FilterDescendantsInstances = { LocalPlayer.Character, camera }
    local result = Workspace:Raycast(ray.Origin, ray.Direction * 1200, params)
    if not result then return false end
    local model = result.Instance:FindFirstAncestorOfClass("Model")
    local target = model and Players:GetPlayerFromCharacter(model)
    local humanoid = model and model:FindFirstChildOfClass("Humanoid")
    return target ~= nil and target ~= LocalPlayer and humanoid ~= nil and humanoid.Health > 0
        and (not STATE.TeamCheck or not isSameTeam(target))
end

local function setTrigger(down)
    if down == STATE.TriggerDown then return end
    STATE.TriggerDown = down
    if down then
        if type(mouse1press) == "function" then pcall(mouse1press) end
    else
        if type(mouse1release) == "function" then pcall(mouse1release) end
    end
end

track(UserInputService.InputBegan:Connect(function(input, processed)
    if processed then return end
    if input.UserInputType == Enum.UserInputType.MouseButton2 then STATE.AimHeld = true end
end))
track(UserInputService.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton2 then STATE.AimHeld = false end
end))
track(Players.PlayerRemoving:Connect(function(target) cleanupPlayer(target.UserId) end))
track(Workspace.DescendantAdded:Connect(function(object)
    if STATE.AntiSmoke and object:IsA("BasePart") then
        local folder = Workspace:FindFirstChild("Smokes")
        if folder and object:IsDescendantOf(folder) then task.defer(setSmokeObject, object) end
    end
end))

local renderName = "LuaX_Render"
pcall(function() RunService:UnbindFromRenderStep(renderName) end)
RunService:BindToRenderStep(renderName, Enum.RenderPriority.Camera.Value + 1, function(dt)
    if STATE.Unloaded then return end
    local camera = getCamera()
    if not camera then return end

    local center = camera.ViewportSize * 0.5
    local fovVisible = STATE.AimEnabled
    FOVFrame.Size = UDim2.fromOffset(STATE.AimFOV * 2, STATE.AimFOV * 2)
    FOVFrame.Position = UDim2.fromOffset(center.X, center.Y)
    FOVFrame.Visible = fovVisible and not FOVDrawing
    if FOVDrawing then
        FOVDrawing.Position = Vector2.new(center.X, center.Y)
        FOVDrawing.Radius = STATE.AimFOV
        FOVDrawing.Visible = fovVisible
    end

    if STATE.Noclip then updateNoclip() end
    if STATE.ThirdPerson then enableThirdPerson() end

    local aimKeyDown = STATE.AimHeld
    pcall(function()
        if Library.Options.AimKey then
            aimKeyDown = aimKeyDown or Library.Options.AimKey:GetState()
        end
    end)

    if STATE.AimEnabled and aimKeyDown then
        -- Core Light aim routine: select the closest on-screen Head inside the FOV,
        -- reject teammates/dead players/occluded targets, then smoothly steer the camera.
        local screenCenter = Vector2.new(camera.ViewportSize.X / 2, camera.ViewportSize.Y / 2)
        local bestPart, bestDistance = nil, STATE.AimFOV
        for _, targetPlayer in ipairs(Players:GetPlayers()) do
            if targetPlayer ~= LocalPlayer and targetPlayer.Character then
                local character = targetPlayer.Character
                local humanoid = character:FindFirstChildOfClass("Humanoid")
                local isAlly = STATE.TeamCheck and isSameTeam(targetPlayer)
                if humanoid and humanoid.Health > 0 and not isAlly then
                    local part = character:FindFirstChild(STATE.AimPart == "Closest" and "Head" or STATE.AimPart) or character:FindFirstChild("Head")
                    if part and part:IsA("BasePart") then
                        local screenPos, onScreen = camera:WorldToViewportPoint(part.Position)
                        if onScreen and screenPos.Z > 0 then
                            local distance = (Vector2.new(screenPos.X, screenPos.Y) - screenCenter).Magnitude
                            if distance < bestDistance then
                                local clear = true
                                if STATE.WallCheck then
                                    local rayParams = RaycastParams.new()
                                    rayParams.FilterType = Enum.RaycastFilterType.Exclude
                                    rayParams.FilterDescendantsInstances = { camera, LocalPlayer.Character }
                                    local hit = Workspace:Raycast(camera.CFrame.Position, part.Position - camera.CFrame.Position, rayParams)
                                    clear = hit == nil or hit.Instance:IsDescendantOf(character)
                                end
                                if clear then
                                    bestDistance = distance
                                    bestPart = part
                                end
                            end
                        end
                    end
                end
            end
        end
        STATE.LastTarget = bestPart
        if bestPart then
            local desired = CFrame.lookAt(camera.CFrame.Position, bestPart.Position)
            camera.CFrame = camera.CFrame:Lerp(desired, math.clamp(STATE.AimSmooth, 0.05, 1))
        end
    else
        STATE.LastTarget = nil
    end

    if STATE.TriggerEnabled then
        local now = os.clock()
        if isCrosshairOnEnemy() and now - STATE.LastTrigger >= math.max(0, STATE.TriggerDelay) / 1000 then
            if type(mouse1press) == "function" and type(mouse1release) == "function" then
                STATE.LastTrigger = now
                setTrigger(true)
                task.delay(0.025, function() setTrigger(false) end)
            end
        elseif STATE.TriggerDown then
            setTrigger(false)
        end
    elseif STATE.TriggerDown then
        setTrigger(false)
    end

    if STATE.ESPEnabled then
        for _, target in ipairs(Players:GetPlayers()) do
            if target ~= LocalPlayer then
                pcall(renderESP, target)
            end
        end
    end
end)

local function unload()
    if STATE.Unloaded then return end
    STATE.Unloaded = true
    pcall(function() RunService:UnbindFromRenderStep(renderName) end)
    for _, connection in ipairs(STATE.Connections) do pcall(function() connection:Disconnect() end) end
    table.clear(STATE.Connections)
    setTrigger(false)
    STATE.AimHeld = false
    STATE.SilentAimEnabled = false
    STATE.WallbangEnabled = false
    STATE.ServerProfileGuard = true
    STATE.Noclip = false
    STATE.ThirdPerson = false
    STATE.AntiSmoke = false
    restoreNoclip()
    restoreThirdPerson()
    restoreSmoke()
    cleanupESP()
    restoreSkinChanger()
    if FOVDrawing then pcall(function() FOVDrawing:Remove() end); FOVDrawing = nil end
    pcall(function() VisualGui:Destroy() end)
    if ENV[ENV_KEY] == STATE then ENV[ENV_KEY] = nil end
end

STATE.Unload = unload
Library:OnUnload(unload)
notify("LuaX", "Obsidian Hub loaded successfully")
print("[LuaX] Loaded | RightShift toggles UI")
