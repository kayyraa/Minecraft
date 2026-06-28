local ItemsModule = {}
local Entities = {}
local WorldRef = nil
local InventoryRef = nil

function ItemsModule.Init(WorldModule, InventoryModule)
    WorldRef = WorldModule
    InventoryRef = InventoryModule
end

function ItemsModule.Spawn(ItemId, X, Y, Z)
    table.insert(Entities, {
        Id = ItemId,
        X = X, Y = Y, Z = Z,
        Vx = (math.random() - 0.5) * 2,
        Vy = 4 + math.random() * 2,
        Vz = (math.random() - 0.5) * 2,
        TimeOffset = math.random() * 100.0,
        OnGround = false
    })
end

function ItemsModule.Update(Dt, PlayerModule)
    local Cam = PlayerModule.GetCamera()
    local PlayerX, PlayerY, PlayerZ = Cam.Px, Cam.Py, Cam.Pz
    local Gravity = 9.8
    local GroundFriction = 0.7
    local BounceFactor = 0.4
    local PickupDist = 1.2
    local MagnetRange = 3.0
    local MagnetSpeed = 5.0

    for I = #Entities, 1, -1 do
        local E = Entities[I]

        E.Vy = E.Vy - Gravity * Dt
        E.X = E.X + E.Vx * Dt
        E.Y = E.Y + E.Vy * Dt
        E.Z = E.Z + E.Vz * Dt

        local BlockBelow = WorldRef.GetBlock(math.floor(E.X), math.floor(E.Y - 0.1), math.floor(E.Z))
        if BlockBelow ~= 0 and WorldRef.IsSolidBlock(math.floor(E.X), math.floor(E.Y - 0.1), math.floor(E.Z)) then
            E.Y = math.floor(E.Y) + 0.1
            E.Vy = -E.Vy * BounceFactor
            if math.abs(E.Vy) < 0.2 then
                E.Vy = 0
                E.OnGround = true
            end
            E.Vx = E.Vx * GroundFriction
            E.Vz = E.Vz * GroundFriction
        else
            E.OnGround = false
        end

        local Dx = PlayerX - E.X
        local Dy = PlayerY - E.Y
        local Dz = PlayerZ - E.Z
        local Dist = math.sqrt(Dx*Dx + Dy*Dy + Dz*Dz)

        if Dist < PickupDist then
            if InventoryRef then
                InventoryRef.AddItem(E.Id, 1)
            end
            table.remove(Entities, I)
        elseif Dist < MagnetRange and Dist > 0.01 then
            local Move = math.min(Dist, MagnetSpeed * Dt)
            local Factor = Move / Dist
            E.X = E.X + Dx * Factor
            E.Y = E.Y + Dy * Factor
            E.Z = E.Z + Dz * Factor
            E.OnGround = false
        end
    end
end

function ItemsModule.GetEntityArray()
    return Entities
end

return ItemsModule