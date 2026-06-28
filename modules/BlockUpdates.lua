local BlockUpdates = {}
local Index = 0
local BlocksPerTick = 1024

function BlockUpdates.Tick(WorldModule, Dt)
    local Sx, Sy, Sz = WorldModule.GetDimensions()
    local TotalBlocks = Sx * Sy * Sz
    local Processed = 0
    while Processed < BlocksPerTick do
        if Index >= TotalBlocks then Index = 0 end
        local Px = Index % Sx
        local Pz = math.floor(Index / Sx) % Sz
        local Py = math.floor(Index / (Sx * Sz))
        local BlockId = WorldModule.GetBlock(Px, Py, Pz)
        if BlockId == 1 then
            if WorldModule.GetBlock(Px, Py + 1, Pz) ~= 0 then
                WorldModule.SetBlock(Px, Py, Pz, 2)
            end
        elseif BlockId == 2 then
            if WorldModule.GetBlock(Px, Py + 1, Pz) == 0 then
                local HasGrass = false
                for Dx = -1, 1 do
                    for Dz = -1, 1 do
                        if Dx ~= 0 or Dz ~= 0 then
                            local Nx = Px + Dx
                            local Nz = Pz + Dz
                            if Nx >= 0 and Nx < Sx and Nz >= 0 and Nz < Sz then
                                if WorldModule.GetBlock(Nx, Py, Nz) == 1 then
                                    HasGrass = true
                                    break
                                end
                            end
                        end
                    end
                    if HasGrass then break end
                end
                if HasGrass and math.random() < 0.05 then
                    WorldModule.SetBlock(Px, Py, Pz, 1)
                end
            end
        end
        Index = Index + 1
        Processed = Processed + 1
    end
end

return BlockUpdates