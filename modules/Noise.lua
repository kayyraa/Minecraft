local NoiseModule = {}
local Seed = 0

local function Hash(X, Y)
    local N = X * 37476393 + Y * 668265263 + Seed * 1274126177
    N = bit.bxor(N, bit.rshift(N, 13))
    return (N * 1274126177) % 2147483647 / 2147483647
end

local function SmoothNoise(X, Y)
    local IntX = math.floor(X)
    local IntY = math.floor(Y)
    local FracX = X - IntX
    local FracY = Y - IntY
    FracX = FracX * FracX * (3 - 2 * FracX)
    FracY = FracY * FracY * (3 - 2 * FracY)
    local V00 = Hash(IntX, IntY)
    local V10 = Hash(IntX + 1, IntY)
    local V01 = Hash(IntX, IntY + 1)
    local V11 = Hash(IntX + 1, IntY + 1)
    return V00 * (1 - FracX) * (1 - FracY) + V10 * FracX * (1 - FracY) + V01 * (1 - FracX) * FracY + V11 * FracX * FracY
end

function NoiseModule.SetSeed(NewSeed)
    Seed = NewSeed
end

function NoiseModule.FBM(X, Y, Octaves)
    local Value = 0
    local Amp = 1
    local Freq = 1
    local Max = 0
    for I = 1, Octaves do
        Value = Value + Amp * SmoothNoise(X * Freq, Y * Freq)
        Max = Max + Amp
        Amp = Amp * 0.5
        Freq = Freq * 2
    end
    return Value / Max
end

return NoiseModule