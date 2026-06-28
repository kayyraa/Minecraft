local PlayerModule = {}

local Camera = {Px = 36, Py = 5.5, Pz = 0, Yaw = math.rad(45), Pitch = 0, Fov = 67.5}
local WalkSpeed = 4
local RunSpeed = 6
local CrouchSpeed = 1.5
local MoveSpeed = 4
local SwimSpeed = 3
local MouseSens = 0.002
local MouseDx = 0
local MouseDy = 0
local Vy = 0
local Vx = 0
local Vz = 0
local OnGround = false
local InWater = false
local Gravity = 32
local WaterGravity = 2
local JumpVelocity = 9
local SwimUpVelocity = 5
local GroundAccel = 48
local GroundFriction = 32
local AirAccel = 12
local WaterAccel = 24
local WorldRef = nil
local MaxStep = 0.4
local Running = false
local Crouching = false
local EyeHeight = 1.5
local PendingBreak = false

local TargetBlockX, TargetBlockY, TargetBlockZ = nil, nil, nil
local TargetFace = nil
local TargetHitPos = nil
local TargetHitDist = 0
local BreakProgress = 0
local MiningActive = false

PlayerModule.HotbarSlot = 1

local function Lerp(A, B, T) return A + (B - A) * T end

function PlayerModule.Init(WorldModule) WorldRef = WorldModule end

function PlayerModule.MouseMoved(Dx, Dy)
    MouseDx = MouseDx - Dx
    MouseDy = MouseDy + Dy
end

function PlayerModule.Lerp(Name, Value, Time)
    Camera[Name] = Camera[Name] + (Value - Camera[Name]) * Time
end

function PlayerModule.KeyPressed(Key)
    if Key == "lshift" then Running = true end
end

function PlayerModule.Wheel(Dy)
    PlayerModule.HotbarSlot = PlayerModule.HotbarSlot - Dy
    PlayerModule.HotbarSlot = math.max(1, math.min(9, PlayerModule.HotbarSlot))
end

local function CheckSolid(X, Y, Z)
    if not WorldRef then return false end
    return WorldRef.IsSolidBlock(X, Y, Z)
end

local function CheckWater(X, Y, Z)
    if not WorldRef then return false end
    local Id = WorldRef.GetBlock(X, Y, Z)
    return Id == 5
end

local function AABBOverlapsSolid(Px, Py, Pz, EH)
    local HalfW = 0.3
    local MinX = Px - HalfW
    local MaxX = Px + HalfW
    local MinY = Py - EH
    local MaxY = Py + 0.5
    local MinZ = Pz - HalfW
    local MaxZ = Pz + HalfW

    local MinBlockX = math.floor(MinX)
    local MaxBlockX = math.floor(MaxX)
    local MinBlockY = math.floor(MinY)
    local MaxBlockY = math.floor(MaxY)
    local MinBlockZ = math.floor(MinZ)
    local MaxBlockZ = math.floor(MaxZ)

    for Bx = MinBlockX, MaxBlockX do
        for By = MinBlockY, MaxBlockY do
            for Bz = MinBlockZ, MaxBlockZ do
                if CheckSolid(Bx, By, Bz) then return true end
            end
        end
    end
    return false
end

local function ResolvePenetration()
    if not AABBOverlapsSolid(Camera.Px, Camera.Py, Camera.Pz, EyeHeight) then return end
    local Offsets = {
        {1,0,0}, {-1,0,0},
        {0,1,0}, {0,-1,0},
        {0,0,1}, {0,0,-1}
    }
    for Dist = 0.05, 1.0, 0.05 do
        for _, Off in ipairs(Offsets) do
            local Tx = Camera.Px + Off[1] * Dist
            local Ty = Camera.Py + Off[2] * Dist
            local Tz = Camera.Pz + Off[3] * Dist
            if not AABBOverlapsSolid(Tx, Ty, Tz, EyeHeight) then
                Camera.Px, Camera.Py, Camera.Pz = Tx, Ty, Tz
                return
            end
        end
    end
end

local function MoveAxis(Dx, Dy, Dz)
    local Dist = math.sqrt(Dx*Dx + Dy*Dy + Dz*Dz)
    if Dist <= 0 then return end
    local Steps = math.ceil(Dist / MaxStep)
    local StepX = Dx / Steps
    local StepY = Dy / Steps
    local StepZ = Dz / Steps
    for _ = 1, Steps do
        local NewPx = Camera.Px + StepX
        local NewPy = Camera.Py + StepY
        local NewPz = Camera.Pz + StepZ
        if not AABBOverlapsSolid(NewPx, NewPy, NewPz, EyeHeight) then
            Camera.Px, Camera.Py, Camera.Pz = NewPx, NewPy, NewPz
        else
            if not AABBOverlapsSolid(NewPx, Camera.Py, Camera.Pz, EyeHeight) then
                Camera.Px = NewPx
            else
                if Dx ~= 0 then Vx = 0 end
            end
            if not AABBOverlapsSolid(Camera.Px, NewPy, Camera.Pz, EyeHeight) then
                Camera.Py = NewPy
            else
                if Dy ~= 0 then Vy = 0 end
            end
            if not AABBOverlapsSolid(Camera.Px, Camera.Py, NewPz, EyeHeight) then
                Camera.Pz = NewPz
            else
                if Dz ~= 0 then Vz = 0 end
            end
        end
    end
end

function PlayerModule.Update(Dt, ItemsModule)
    local OldEyeHeight = EyeHeight
    Crouching = love.keyboard.isDown("lctrl")
    local TargetEyeHeight = Crouching and 1.0 or 1.5

    if TargetEyeHeight ~= OldEyeHeight then
        local Delta = TargetEyeHeight - OldEyeHeight
        local TestPy = Camera.Py + Delta
        if not AABBOverlapsSolid(Camera.Px, TestPy, Camera.Pz, TargetEyeHeight) then
            EyeHeight = TargetEyeHeight
            Camera.Py = TestPy
        end
    end

    Camera.Yaw = (Camera.Yaw + MouseDx * MouseSens) % (2 * math.pi)
    Camera.Pitch = Camera.Pitch - MouseDy * MouseSens
    MouseDx = 0
    MouseDy = 0
    Camera.Pitch = math.max(-math.pi / 2 + 0.01, math.min(math.pi / 2 - 0.01, Camera.Pitch))

    local HeadY = Camera.Py + 0.5
    local FeetY = Camera.Py - EyeHeight
    local BlockX = math.floor(Camera.Px)
    local BlockYHead = math.floor(HeadY)
    local BlockYFeet = math.floor(FeetY)
    local BlockZ = math.floor(Camera.Pz)

    InWater = CheckWater(BlockX, BlockYHead, BlockZ) or CheckWater(BlockX, BlockYFeet, BlockZ)

    if InWater then
        Vy = Vy - WaterGravity * Dt
        if love.keyboard.isDown("space") then Vy = SwimUpVelocity end
        if math.abs(Vy) > 2 then Vy = Vy * 0.95 end
    else
        Vy = Vy - Gravity * Dt
    end

    local Forward = {}
    Forward.Px = -math.sin(Camera.Yaw) * math.cos(Camera.Pitch)
    Forward.Py = math.sin(Camera.Pitch)
    Forward.Pz = math.cos(Camera.Yaw) * math.cos(Camera.Pitch)
    local Right = {}
    Right.Px = math.cos(Camera.Yaw)
    Right.Py = 0
    Right.Pz = math.sin(Camera.Yaw)

    local MoveDirX = 0
    local MoveDirZ = 0
    local AnyMove = false
    if love.keyboard.isDown("w") then MoveDirX = MoveDirX + Forward.Px; MoveDirZ = MoveDirZ + Forward.Pz; AnyMove = true end
    if love.keyboard.isDown("s") then MoveDirX = MoveDirX - Forward.Px; MoveDirZ = MoveDirZ - Forward.Pz; AnyMove = true end
    if love.keyboard.isDown("d") then MoveDirX = MoveDirX + Right.Px; MoveDirZ = MoveDirZ + Right.Pz; AnyMove = true end
    if love.keyboard.isDown("a") then MoveDirX = MoveDirX - Right.Px; MoveDirZ = MoveDirZ - Right.Pz; AnyMove = true end

    if not AnyMove then Running = false end
    if Crouching then Running = false end

    local TargetSpeed = Crouching and CrouchSpeed or Running and RunSpeed or WalkSpeed
    MoveSpeed = Lerp(MoveSpeed, TargetSpeed, Dt * 8)

    local MoveDirMag = math.sqrt(MoveDirX * MoveDirX + MoveDirZ * MoveDirZ)
    if MoveDirMag > 0 then MoveDirX = MoveDirX / MoveDirMag; MoveDirZ = MoveDirZ / MoveDirMag end

    local Accel = GroundAccel
    if InWater then Accel = WaterAccel
    elseif not OnGround then Accel = AirAccel end

    if OnGround or InWater then
        if MoveDirMag > 0 then
            local TargetX = MoveDirX * MoveSpeed
            local TargetZ = MoveDirZ * MoveSpeed
            local DiffX = TargetX - Vx
            local DiffZ = TargetZ - Vz
            local DiffMag = math.sqrt(DiffX * DiffX + DiffZ * DiffZ)
            local A = Accel * Dt
            if DiffMag < A then Vx = TargetX; Vz = TargetZ
            else Vx = Vx + (DiffX / DiffMag) * A; Vz = Vz + (DiffZ / DiffMag) * A end
        else
            local VelMag = math.sqrt(Vx * Vx + Vz * Vz)
            if VelMag > 0 then
                local Friction = GroundFriction * Dt
                if InWater then Friction = Friction * 0.5 end
                if VelMag < Friction then Vx = 0; Vz = 0
                else Vx = Vx - (Vx / VelMag) * Friction; Vz = Vz - (Vz / VelMag) * Friction end
            end
        end
    else
        if MoveDirMag > 0 then
            local TargetX = MoveDirX * MoveSpeed
            local TargetZ = MoveDirZ * MoveSpeed
            local DiffX = TargetX - Vx
            local DiffZ = TargetZ - Vz
            local DiffMag = math.sqrt(DiffX * DiffX + DiffZ * DiffZ)
            local A = Accel * Dt
            if DiffMag < A then Vx = TargetX; Vz = TargetZ
            else Vx = Vx + (DiffX / DiffMag) * A; Vz = Vz + (DiffZ / DiffMag) * A end
        end
    end

    MoveAxis(Vx * Dt, Vy * Dt, Vz * Dt)

    if not InWater then
        OnGround = AABBOverlapsSolid(Camera.Px, Camera.Py - 0.001, Camera.Pz, EyeHeight)
    else
        OnGround = false
    end

    if OnGround and Vy < 0 then Vy = 0 end
    ResolvePenetration()

    if love.keyboard.isDown("space") and OnGround then
        Vy = JumpVelocity
        OnGround = false
    end

    local EyeX = Camera.Px
    local EyeY = Camera.Py + 0.5
    local EyeZ = Camera.Pz
    local DirX = Forward.Px
    local DirY = Forward.Py
    local DirZ = Forward.Pz
    local MaxDist = 4.5

    TargetBlockX, TargetBlockY, TargetBlockZ = nil, nil, nil
    TargetFace = nil
    TargetHitPos = nil
    TargetHitDist = MaxDist

    local function HitBlock(X, Y, Z, Side, T, HitX, HitY, HitZ)
        TargetBlockX = X
        TargetBlockY = Y
        TargetBlockZ = Z
        TargetFace = Side
        TargetHitPos = {HitX, HitY, HitZ}
        TargetHitDist = T
    end

    local X = math.floor(EyeX)
    local Y = math.floor(EyeY)
    local Z = math.floor(EyeZ)
    local StepX = (DirX > 0) and 1 or -1
    local StepY = (DirY > 0) and 1 or -1
    local StepZ = (DirZ > 0) and 1 or -1
    local TMaxX = (DirX > 0) and ((X + 1) - EyeX) / DirX or (EyeX - X) / -DirX
    local TMaxY = (DirY > 0) and ((Y + 1) - EyeY) / DirY or (EyeY - Y) / -DirY
    local TMaxZ = (DirZ > 0) and ((Z + 1) - EyeZ) / DirZ or (EyeZ - Z) / -DirZ
    local TDeltaX = math.abs(1 / DirX)
    local TDeltaY = math.abs(1 / DirY)
    local TDeltaZ = math.abs(1 / DirZ)
    local Side = 0
    local T = 0

    for _ = 1, 50 do
        if T > MaxDist then break end
        if X < -32000 or X > 32000 or Y < 0 or Y >= 64 or Z < -32000 or Z > 32000 then break end
        local BlockId = WorldRef.GetBlock(X, Y, Z)
        if BlockId ~= 0 and WorldRef.IsSolidBlock(X, Y, Z) then
            local HitX = EyeX + DirX * T
            local HitY = EyeY + DirY * T
            local HitZ = EyeZ + DirZ * T
            HitBlock(X, Y, Z, Side, T, HitX, HitY, HitZ)
            break
        end
        if TMaxX < TMaxY then
            if TMaxX < TMaxZ then
                X = X + StepX
                T = TMaxX
                TMaxX = TMaxX + TDeltaX
                Side = (StepX > 0) and 0 or 1
            else
                Z = Z + StepZ
                T = TMaxZ
                TMaxZ = TMaxZ + TDeltaZ
                Side = (StepZ > 0) and 4 or 5
            end
        else
            if TMaxY < TMaxZ then
                Y = Y + StepY
                T = TMaxY
                TMaxY = TMaxY + TDeltaY
                Side = (StepY > 0) and 2 or 3
            else
                Z = Z + StepZ
                T = TMaxZ
                TMaxZ = TMaxZ + TDeltaZ
                Side = (StepZ > 0) and 4 or 5
            end
        end
    end

    MiningActive = love.mouse.isDown(1) and TargetBlockX ~= nil
    if not MiningActive then
        BreakProgress = 0
        PendingBreak = false
    end

    if MiningActive and TargetBlockX then
        local BlockId = WorldRef.GetBlock(TargetBlockX, TargetBlockY, TargetBlockZ)
        if BlockId == 0 then
            MiningActive = false
            BreakProgress = 0
            PendingBreak = false
        else
            local Hardness = WorldRef.GetBlockHardness(BlockId)
            if Hardness <= 0 then
                BreakProgress = 1.0
            else
                local MiningSpeed = 1.0
                local ProgressPerSec = MiningSpeed / Hardness / 30
                BreakProgress = math.min(1.0, BreakProgress + ProgressPerSec * Dt)
            end

            if PendingBreak then
                PendingBreak = false
                local DropAttr = WorldRef.GetBlockDrop(BlockId)
                local DropId = nil
                if DropAttr == false then
                    DropId = BlockId
                elseif type(DropAttr) == "string" and DropAttr ~= "" then
                    DropId = WorldRef.GetBlockId(DropAttr)
                end
                if DropId and DropId > 0 and ItemsModule then
                    ItemsModule.Spawn(DropId,
                        TargetBlockX + 0.5, TargetBlockY + 0.5, TargetBlockZ + 0.5)
                end
                WorldRef.SetBlock(TargetBlockX, TargetBlockY, TargetBlockZ, 0)
                BreakProgress = 0
                MiningActive = false
                TargetBlockX, TargetBlockY, TargetBlockZ = nil, nil, nil
            elseif BreakProgress >= 1.0 and not PendingBreak then
                PendingBreak = true
            end
        end
    end
end

function PlayerModule.GetTargetBlock()
    if TargetBlockX then
        return TargetBlockX, TargetBlockY, TargetBlockZ, TargetFace, TargetHitPos, TargetHitDist
    end
end

function PlayerModule.GetBreakProgress()
    return BreakProgress
end

function PlayerModule.GetCamera()
    return Camera
end

return PlayerModule