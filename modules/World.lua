local WorldModule = {}
local Sx, Sy, Sz = 256, 128, 256
local WorldData = {}
local AtlasTex = nil
local NormalAtlasTex = nil
local WorldTex = nil
local WaterTex = nil
local DepthTex = nil
local Dirty = true
local BlockFaceUVs = {}
local NormalFaceUVs = {}
local BlockAttribs = {}
local BlockCount = 0
local WorldOffsetX = 0
local WorldOffsetZ = 0
local Seed = 4000
local Noise = require("modules.Noise")
local BlockConfig = require("modules.Assets")

local AttributeDefs = {
    LightColor       = { Default = {0,0,0,0}, Type = "vec4" },
    LightStrength    = { Default = 0,         Type = "float" },
    LightRange       = { Default = 0,         Type = "float" },
    Reflectivity     = { Default = 0,         Type = "float" },
    Roughness        = { Default = 0,         Type = "float" },
    AnimFPS          = { Default = 0,         Type = "float" },
    AnimFrameCount   = { Default = 1,         Type = "float" },
    IsWater          = { Default = false,     Type = "float" },
    Opacity          = { Default = 1,         Type = "float" },
    UseTextureAlpha  = { Default = false,     Type = "float" },
    Refraction       = { Default = 0,         Type = "float" },
    CanCollide       = { Default = true,      Type = "float" },
    Hardness         = { Default = 0,         Type = "float" },
    Drop             = { Default = "",        Type = "string" },
    ToolRequired     = { Default = "",        Type = "string" },
    UseNormalMap     = { Default = false,     Type = "float" }
}

local GenCo = nil
local GenColumns = {}
local GenIndex = 1
local GenActive = false
WorldModule.LoadedFromSave = false

local WaterLevel = 10
local DepthData = {}
local ChangedBlocks = {}

local NameToId = {}

WorldModule.BlockLights = {}

local function GetSavePath()
    local Base = love.filesystem.getSourceBaseDirectory()
    return Base .. "/world_save.dat"
end

local function ResizeImageData(Src, W, H)
    local Canvas = love.graphics.newCanvas(W, H)
    love.graphics.setCanvas(Canvas)
    love.graphics.clear()
    local Img = love.graphics.newImage(Src)
    love.graphics.draw(Img, 0, 0, 0, W / Img:getWidth(), H / Img:getHeight())
    love.graphics.setCanvas()
    local Out = Canvas:newImageData()
    love.graphics.setCanvas()
    return Out
end

local function CreateStripImageData(Paths)
    if #Paths == 0 then return nil end
    local First = love.image.newImageData(Paths[1])
    local W, H = First:getWidth(), First:getHeight()
    local TotalH = H * #Paths
    local Strip = love.image.newImageData(W, TotalH)
    for I = 0, #Paths - 1 do
        local Img = love.image.newImageData(Paths[I + 1])
        for X = 0, W - 1 do
            for Y = 0, H - 1 do
                local R, G, B, A = Img:getPixel(X, Y)
                Strip:setPixel(X, I * H + Y, R, G, B, A)
            end
        end
    end
    return Strip
end

function WorldModule.GetBlockId(Name)
    return NameToId[Name] or 0
end

function WorldModule.GetBlockCount()
    return BlockCount
end

function WorldModule.GetBlockAttribArray(Name, MaxBlocks)
    local Def = AttributeDefs[Name]
    if not Def then return {} end
    local Result = {}
    for Id = 0, MaxBlocks - 1 do
        local Val = (BlockAttribs[Id] and BlockAttribs[Id][Name]) or Def.Default
        if Def.Type == "vec4" then
            if type(Val) == "table" then table.insert(Result, {Val[1] or 0, Val[2] or 0, Val[3] or 0, Val[4] or 0})
            else table.insert(Result, {0,0,0,0}) end
        else
            if type(Val) == "boolean" then table.insert(Result, Val and 1.0 or 0.0)
            else table.insert(Result, Val * 1.0) end
        end
    end
    return Result
end

function WorldModule.Init()
    local BlockList = {}
    for Name, Def in pairs(BlockConfig) do
        if Def.Faces or Def.AnimationTextures then
            table.insert(BlockList, {Name = Name, Def = Def})
        end
    end
    table.sort(BlockList, function(A, B) return (A.Def.Id or 99) < (B.Def.Id or 99) end)

    BlockCount = #BlockList
    local MaxId = 0
    for _, Entry in ipairs(BlockList) do
        local Name = Entry.Name
        local Def = Entry.Def
        local Id = Def.Id
        NameToId[Name] = Id
        BlockAttribs[Id] = {}
        for AttrName, AttrDef in pairs(AttributeDefs) do
            local Value = Def[AttrName]
            if Value == nil then Value = AttrDef.Default end
            BlockAttribs[Id][AttrName] = Value
        end
        BlockAttribs[Id].UseNormalMap = (Def.Normals ~= nil) and true or false
        if Id > MaxId then MaxId = Id end
    end

    WorldModule.BlockLights = {}

    local SyntheticStrips = {}
    for _, Entry in ipairs(BlockList) do
        local Def = Entry.Def
        if Def.AnimationTextures and not Def.Faces then
            local Strip = CreateStripImageData(Def.AnimationTextures)
            local SyntheticPath = "__anim__" .. Entry.Name
            SyntheticStrips[SyntheticPath] = Strip
            Def.Faces = SyntheticPath
        end
    end

    -- Build colour atlas (unchanged)
    local AtlasSlots = {}
    local SlotIndex = 0
    local function LoadTexture(Path)
        if SyntheticStrips[Path] then
            return SyntheticStrips[Path]
        end
        local ImgData = love.image.newImageData(Path)
        if ImgData:getWidth() == 512 and ImgData:getHeight() == 512 then
            return ImgData
        else
            return ResizeImageData(ImgData, 512, 512)
        end
    end
    local TexToSlot = {}
    local function GetSlot(Path)
        if TexToSlot[Path] then return TexToSlot[Path] end
        SlotIndex = SlotIndex + 1
        TexToSlot[Path] = SlotIndex
        AtlasSlots[SlotIndex] = LoadTexture(Path)
        return SlotIndex
    end

    local AtlasCols = 2
    for _, Entry in ipairs(BlockList) do
        local Def = Entry.Def
        local FaceDefs = Def.Faces
        if type(FaceDefs) == "string" then GetSlot(FaceDefs)
        else
            local function Get(Path) if Path then GetSlot(Path) end end
            Get(FaceDefs.Top or FaceDefs.top or FaceDefs.side)
            Get(FaceDefs.Bottom or FaceDefs.bottom or FaceDefs.side)
            Get(FaceDefs.Left or FaceDefs.left or FaceDefs.side)
            Get(FaceDefs.Right or FaceDefs.right or FaceDefs.side)
            Get(FaceDefs.Front or FaceDefs.front or FaceDefs.side)
            Get(FaceDefs.Back or FaceDefs.back or FaceDefs.side)
        end
    end

    local ColumnHeights = {0, 0}
    local SlotColumn = {}
    local SlotYOffset = {}
    for S = 1, SlotIndex do
        local Col = (S - 1) % AtlasCols + 1
        SlotColumn[S] = Col
        SlotYOffset[S] = ColumnHeights[Col]
        ColumnHeights[Col] = ColumnHeights[Col] + AtlasSlots[S]:getHeight()
    end
    local AtlasW = AtlasCols * 512
    local AtlasH = math.max(ColumnHeights[1], ColumnHeights[2])
    local Atlas = love.image.newImageData(AtlasW, AtlasH)
    for S = 1, SlotIndex do
        local ImgData = AtlasSlots[S]
        local Col = SlotColumn[S] - 1
        local Y0 = SlotYOffset[S]
        local W, H = ImgData:getWidth(), ImgData:getHeight()
        for X = 0, W - 1 do
            for Y = 0, H - 1 do
                local R, G, B, A = ImgData:getPixel(X, Y)
                Atlas:setPixel(Col * 512 + X, Y0 + Y, R, G, B, A)
            end
        end
    end
    AtlasTex = love.graphics.newImage(Atlas)

    for _, Entry in ipairs(BlockList) do
        local Def = Entry.Def
        local Id = Def.Id
        local FaceDefs = Def.Faces
        local Faces = {}
        if type(FaceDefs) == "string" then
            for F = 0, 5 do Faces[F] = FaceDefs end
        else
            Faces[0] = FaceDefs.Left   or FaceDefs.left   or FaceDefs.side
            Faces[1] = FaceDefs.Right  or FaceDefs.right  or FaceDefs.side
            Faces[2] = FaceDefs.Bottom or FaceDefs.bottom or FaceDefs.side
            Faces[3] = FaceDefs.Top    or FaceDefs.top    or FaceDefs.side
            Faces[4] = FaceDefs.Back   or FaceDefs.back   or FaceDefs.side
            Faces[5] = FaceDefs.Front  or FaceDefs.front  or FaceDefs.side
        end

        for Face = 0, 5 do
            local Slot = GetSlot(Faces[Face])
            local Col = SlotColumn[Slot] - 1
            local Y0 = SlotYOffset[Slot]
            local H = AtlasSlots[Slot]:getHeight()
            local U1 = (Col * 512) / AtlasW + 0.0005
            local V1 = Y0 / AtlasH + 0.0005
            local U2 = ((Col + 1) * 512) / AtlasW - 0.0005
            local V2 = (Y0 + H) / AtlasH - 0.0005
            BlockFaceUVs[Id * 6 + Face] = {U1, V1, U2, V2}
        end
    end

    -- Build normal atlas (unchanged)
    local FlatNormalImageData = love.image.newImageData(512, 512)
    for Y = 0, 511 do
        for X = 0, 511 do
            FlatNormalImageData:setPixel(X, Y, 128, 128, 255, 255)
        end
    end
    local NormalAtlasSlots = {}
    local NormalSlotIndex = 0
    local NormalTexToSlot = {}
    local function GetNormalSlot(Path)
        local Key = Path or "__flat__"
        if NormalTexToSlot[Key] then return NormalTexToSlot[Key] end
        NormalSlotIndex = NormalSlotIndex + 1
        NormalTexToSlot[Key] = NormalSlotIndex
        if not Path then
            NormalAtlasSlots[NormalSlotIndex] = FlatNormalImageData
        else
            local ImgData = love.image.newImageData(Path)
            if ImgData:getWidth() == 512 and ImgData:getHeight() == 512 then
                NormalAtlasSlots[NormalSlotIndex] = ImgData
            else
                NormalAtlasSlots[NormalSlotIndex] = ResizeImageData(ImgData, 512, 512)
            end
        end
        return NormalSlotIndex
    end

    local NormalColumnHeights = {0, 0}
    local NormalSlotColumn = {}
    local NormalSlotYOffset = {}
    for _, Entry in ipairs(BlockList) do
        local Def = Entry.Def
        local NormDefs = Def.Normals
        if not NormDefs then
            for F = 0, 5 do GetNormalSlot(nil) end
        elseif type(NormDefs) == "string" then
            for F = 0, 5 do GetNormalSlot(NormDefs) end
        else
            local function GetN(Path) GetNormalSlot(Path) end
            GetN(NormDefs.Top or NormDefs.top or NormDefs.side or nil)
            GetN(NormDefs.Bottom or NormDefs.bottom or NormDefs.side or nil)
            GetN(NormDefs.Left or NormDefs.left or NormDefs.side or nil)
            GetN(NormDefs.Right or NormDefs.right or NormDefs.side or nil)
            GetN(NormDefs.Front or NormDefs.front or NormDefs.side or nil)
            GetN(NormDefs.Back or NormDefs.back or NormDefs.side or nil)
        end
    end
    for S = 1, NormalSlotIndex do
        local Col = (S - 1) % AtlasCols + 1
        NormalSlotColumn[S] = Col
        NormalSlotYOffset[S] = NormalColumnHeights[Col]
        NormalColumnHeights[Col] = NormalColumnHeights[Col] + NormalAtlasSlots[S]:getHeight()
    end
    local NormalAtlasW = AtlasCols * 512
    local NormalAtlasH = math.max(NormalColumnHeights[1], NormalColumnHeights[2])
    local NormalAtlasImage = love.image.newImageData(NormalAtlasW, NormalAtlasH)
    for S = 1, NormalSlotIndex do
        local ImgData = NormalAtlasSlots[S]
        local Col = NormalSlotColumn[S] - 1
        local Y0 = NormalSlotYOffset[S]
        local W, H = ImgData:getWidth(), ImgData:getHeight()
        for X = 0, W - 1 do
            for Y = 0, H - 1 do
                local R, G, B, A = ImgData:getPixel(X, Y)
                NormalAtlasImage:setPixel(Col * 512 + X, Y0 + Y, R, G, B, A)
            end
        end
    end
    NormalAtlasTex = love.graphics.newImage(NormalAtlasImage)

    local NormalFaceIdx = 0
    for _, Entry in ipairs(BlockList) do
        local Def = Entry.Def
        local Id = Def.Id
        local NormDefs = Def.Normals
        local NormFaces = {}
        if not NormDefs then
            for F = 0, 5 do NormFaces[F] = nil end
        elseif type(NormDefs) == "string" then
            for F = 0, 5 do NormFaces[F] = NormDefs end
        else
            NormFaces[0] = NormDefs.Left   or NormDefs.left   or NormDefs.side
            NormFaces[1] = NormDefs.Right  or NormDefs.right  or NormDefs.side
            NormFaces[2] = NormDefs.Bottom or NormDefs.bottom or NormDefs.side
            NormFaces[3] = NormDefs.Top    or NormDefs.top    or NormDefs.side
            NormFaces[4] = NormDefs.Back   or NormDefs.back   or NormDefs.side
            NormFaces[5] = NormDefs.Front  or NormDefs.front  or NormDefs.side
        end
        for Face = 0, 5 do
            local Slot = GetNormalSlot(NormFaces[Face])
            local Col = NormalSlotColumn[Slot] - 1
            local Y0 = NormalSlotYOffset[Slot]
            local H = NormalAtlasSlots[Slot]:getHeight()
            local U1 = (Col * 512) / NormalAtlasW + 0.0005
            local V1 = Y0 / NormalAtlasH + 0.0005
            local U2 = ((Col + 1) * 512) / NormalAtlasW - 0.0005
            local V2 = (Y0 + H) / NormalAtlasH - 0.0005
            NormalFaceUVs[Id * 6 + Face] = {U1, V1, U2, V2}
        end
    end

    WaterTex = love.graphics.newImage(BlockConfig.Water.Faces)
    WaterTex:setFilter("nearest", "nearest")

    if WorldModule.LoadFromFile() then
        Dirty = true
        WorldModule.RebuildDepthData()
        WorldModule.UpdateTexture()
    else
        for I = 0, Sx * Sy * Sz - 1 do WorldData[I] = 0 end
        DepthData = {}
        for I = 0, Sx * Sz - 1 do DepthData[I] = 0 end
        local DummyImage = love.image.newImageData(Sx * Sy, Sz)
        WorldTex = love.graphics.newImage(DummyImage)
        WorldTex:setFilter("nearest", "nearest")
        local DummyDepth = love.image.newImageData(Sx, Sz)
        DepthTex = love.graphics.newImage(DummyDepth)
        DepthTex:setFilter("nearest", "nearest")
        WorldModule.StartGeneration(0, 0, true)
    end
end

function WorldModule.AddBlockLight(Px, Py, Pz, Id)
    if not BlockAttribs[Id] then return end
    local Attr = BlockAttribs[Id]
    if Attr.LightStrength <= 0 or Attr.LightRange <= 0 then return end
    local Key = string.format("%d,%d,%d", Px, Py, Pz)
    WorldModule.BlockLights[Key] = {
        Px = Px, Py = Py, Pz = Pz,
        R = Attr.LightColor[1] or 0,
        G = Attr.LightColor[2] or 0,
        B = Attr.LightColor[3] or 0,
        Strength = Attr.LightStrength,
        Range = Attr.LightRange
    }
end

function WorldModule.RemoveBlockLight(Px, Py, Pz)
    local Key = string.format("%d,%d,%d", Px, Py, Pz)
    WorldModule.BlockLights[Key] = nil
end

function WorldModule.LoadFromFile()
    local Path = GetSavePath()
    local File, Err = io.open(Path, "rb")
    if not File then
        WorldModule.LoadedFromSave = false
        return false
    end
    local Contents = File:read("*all")
    File:close()

    if #Contents < 4 then return false end
    local Pos = 1
    local function ReadByte()
        local B = string.byte(Contents, Pos)
        Pos = Pos + 1
        return B
    end
    local function ReadInt()
        local A = ReadByte(); local B = ReadByte(); local C = ReadByte(); local D = ReadByte()
        return A + B*256 + C*65536 + D*16777216
    end

    Seed = ReadInt()
    local ChangeCount = ReadInt()

    ChangedBlocks = {}
    for _ = 1, ChangeCount do
        local Px = ReadInt()
        local Py = ReadInt()
        local Pz = ReadInt()
        local Id = ReadByte()
        ChangedBlocks[string.format("%d,%d,%d", Px, Py, Pz)] = Id
    end

    WorldOffsetX = 0
    WorldOffsetZ = 0
    for _ = 0, Sx * Sy * Sz - 1 do WorldData[_] = 0 end
    DepthData = {}
    for _ = 0, Sx * Sz - 1 do DepthData[_] = 0 end
    WorldModule.RegenerateWindow()

    GenActive = false
    GenCo = nil
    GenIndex = 1
    GenColumns = {}
    WorldModule.LoadedFromSave = true
    Dirty = true
    return true
end

function WorldModule.SaveWorld()
    local Path = GetSavePath()
    local Data = {}
    local function WriteInt(N)
        table.insert(Data, string.char(N % 256))
        table.insert(Data, string.char(math.floor(N / 256) % 256))
        table.insert(Data, string.char(math.floor(N / 65536) % 256))
        table.insert(Data, string.char(math.floor(N / 16777216) % 256))
    end

    WriteInt(Seed)
    local CountPos = #Data + 1
    WriteInt(0)

    local Count = 0
    for Coord, Id in pairs(ChangedBlocks) do
        local Px, Py, Pz = Coord:match("(-?%d+),(-?%d+),(-?%d+)")
        Px = tonumber(Px); Py = tonumber(Py); Pz = tonumber(Pz)
        if Px and Py and Pz then
            WriteInt(Px)
            WriteInt(Py)
            WriteInt(Pz)
            table.insert(Data, string.char(Id))
            Count = Count + 1
        end
    end

    local C1 = string.char(Count % 256)
    local C2 = string.char(math.floor(Count / 256) % 256)
    local C3 = string.char(math.floor(Count / 65536) % 256)
    local C4 = string.char(math.floor(Count / 16777216) % 256)
    Data[CountPos]   = C1
    Data[CountPos+1] = C2
    Data[CountPos+2] = C3
    Data[CountPos+3] = C4

    local Binary = table.concat(Data)
    local File, Err = io.open(Path, "wb")
    if File then
        File:write(Binary)
        File:close()
    end
end

function WorldModule.RegenerateWindow()
    for Lx = 0, Sx - 1 do
        for Lz = 0, Sz - 1 do WorldModule.GenerateColumn(Lx, Lz, WorldOffsetX, WorldOffsetZ) end
    end
    Dirty = true
    WorldModule.UpdateTexture()
end

function WorldModule.StartGeneration(OriginX, OriginZ, InstantInner)
    GenColumns = {}
    for Px = 0, Sx - 1 do
        for Pz = 0, Sz - 1 do table.insert(GenColumns, {Px = Px, Pz = Pz}) end
    end

    local CenterX = OriginX + Sx / 2
    local CenterZ = OriginZ + Sz / 2
    table.sort(GenColumns, function(A, B)
        local DA = (A.Px + OriginX - CenterX)^2 + (A.Pz + OriginZ - CenterZ)^2
        local DB = (B.Px + OriginX - CenterX)^2 + (B.Pz + OriginZ - CenterZ)^2
        return DA < DB
    end)

    GenIndex = 1
    WorldOffsetX = OriginX
    WorldOffsetZ = OriginZ

    if InstantInner then
        local Threshold = 80 * 80
        while GenIndex <= #GenColumns do
            local Col = GenColumns[GenIndex]
            local Dist = (Col.Px + OriginX - CenterX)^2 + (Col.Pz + OriginZ - CenterZ)^2
            if Dist > Threshold then break end
            WorldModule.GenerateColumn(Col.Px, Col.Pz, OriginX, OriginZ)
            GenIndex = GenIndex + 1
        end
        Dirty = true
        WorldModule.UpdateTexture()
    end

    GenCo = coroutine.create(function()
        while GenIndex <= #GenColumns do
            local Col = GenColumns[GenIndex]
            WorldModule.GenerateColumn(Col.Px, Col.Pz, OriginX, OriginZ)
            GenIndex = GenIndex + 1
            if GenIndex % 256 == 0 then coroutine.yield() end
        end
        Dirty = true
    end)
    GenActive = true
end

function WorldModule.GenerateColumn(Px, Pz, OriginX, OriginZ)
    local Gx = Px + OriginX
    local Gz = Pz + OriginZ

    -- Biome blending using two large-scale noises (temperature and humidity)
    local Temperature = Noise.FBM(Gx * 0.0015, Gz * 0.0015, 4)   -- 0..1, cold to hot
    local Humidity    = Noise.FBM(Gx * 0.0015 + 500, Gz * 0.0015 + 500, 4) -- 0..1, dry to wet

    -- Map temperature/humidity to a continuous "mountain factor" (0 = plains, 1 = extreme mountains)
    local MountainFactor = (Temperature * 0.8 + Humidity * 0.2)   -- colder + drier = higher terrain
    MountainFactor = MountainFactor * MountainFactor * 1.5          -- push extremes
    MountainFactor = math.min(math.max(MountainFactor, 0), 1)

    -- Base height using same FBM but scaled differently per biome factor
    local BaseHeight = Noise.FBM(Gx * 0.02, Gz * 0.02, 5) * 64   -- same as before

    -- Smooth blending between biome heights
    local PlainsHeight  = 4 + math.floor(BaseHeight * 0.2 + 2)     -- very flat
    local HillsHeight   = 4 + math.floor(BaseHeight * 0.6 + 8)     -- rolling hills
    local MountainHeight= 8 + math.floor(BaseHeight * 1.0 + 20)    -- tall mountains

    -- Interpolate between the three based on MountainFactor
    local Height
    if MountainFactor < 0.5 then
        -- Blend plains to hills
        local t = MountainFactor * 2.0   -- 0..1
        Height = math.floor(PlainsHeight + (HillsHeight - PlainsHeight) * t)
    else
        -- Blend hills to mountains
        local t = (MountainFactor - 0.5) * 2.0   -- 0..1
        Height = math.floor(HillsHeight + (MountainHeight - HillsHeight) * t)
    end

    if Height < 1 then Height = 1 end
    if Height > Sy - 1 then Height = Sy - 1 end

    local GrassId = NameToId["GrassBlock"] or 1
    local DirtId  = NameToId["Dirt"] or 2
    local StoneId = NameToId["Stone"] or 3
    local SandId  = NameToId["Sand"] or 4
    local WaterId = NameToId["Water"] or 5
    local SnowId  = NameToId["SnowBlock"] or 11

    local DirtThickness = 3
    local SnowThreshold = 45 + MountainFactor * 20   -- snow line rises with mountain factor
    if SnowThreshold > Sy - 1 then SnowThreshold = Sy - 1 end

    for Py = 0, Sy - 1 do
        local Id = 0

        if Py > Height and Py <= WaterLevel then
            Id = WaterId
        elseif Py == Height then
            -- Surface block, blend between grass/stone/snow
            if Height <= WaterLevel + 1 then
                Id = SandId
            elseif Height >= SnowThreshold then
                Id = SnowId
            elseif MountainFactor > 0.7 then
                Id = StoneId
            elseif MountainFactor > 0.3 then
                -- Interpolate grass vs stone surface
                local t = (MountainFactor - 0.3) / 0.4
                if math.random() < t then Id = StoneId else Id = GrassId end
            else
                Id = GrassId
            end
        elseif Py < Height and Py > Height - DirtThickness then
            -- Sub-surface layer
            if MountainFactor > 0.7 then
                Id = StoneId
            elseif Height <= WaterLevel + 1 then
                Id = SandId
            else
                Id = DirtId
            end
        elseif Py <= Height - DirtThickness then
            Id = StoneId
        end

        WorldData[Px + Pz * Sx + Py * Sx * Sz] = Id
    end

    -- Water fill above terrain
    for Py = Height + 1, WaterLevel do
        if Py >= 0 and Py < Sy then
            WorldData[Px + Pz * Sx + Py * Sx * Sz] = WaterId
        end
    end

    -- Replace sand underwater
    for Py = 1, Sy - 1 do
        local Idx = Px + Pz * Sx + Py * Sx * Sz
        if WorldData[Idx] == WaterId then
            for Offset = 1, 3 do
                local SandPy = Py - Offset
                if SandPy >= 0 then
                    local BelowIdx = Px + Pz * Sx + SandPy * Sx * Sz
                    if WorldData[BelowIdx] ~= WaterId then
                        WorldData[BelowIdx] = SandId
                    end
                end
            end
        end
    end

    -- Caves
    for Py = 1, Height - 2 do
        local CaveNoise = Noise.FBM(Gx * 0.08, Gz * 0.08, 3)
        local CaveNoise2 = Noise.FBM(Gx * 0.15 + 1000, Gz * 0.15 + 1000, 2)
        local CaveThreshold = 0.35 + (Py / Sy) * 0.25
        if CaveNoise < CaveThreshold and CaveNoise2 < 0.5 then
            WorldData[Px + Pz * Sx + Py * Sx * Sz] = 0
        end
    end

    -- Apply saved changes
    for Py = 0, Sy - 1 do
        local Key = string.format("%d,%d,%d", Gx, Py, Gz)
        local Changed = ChangedBlocks[Key]
        if Changed then
            WorldData[Px + Pz * Sx + Py * Sx * Sz] = Changed
        end
    end

    -- Update block lights
    for Py = 0, Sy - 1 do
        local Id = WorldData[Px + Pz * Sx + Py * Sx * Sz]
        local Key = string.format("%d,%d,%d", Gx, Py, Gz)
        WorldModule.BlockLights[Key] = nil
        if Id > 0 and BlockAttribs[Id] and BlockAttribs[Id].LightStrength > 0 and BlockAttribs[Id].LightRange > 0 then
            WorldModule.AddBlockLight(Gx, Py, Gz, Id)
        end
    end

    local Depth = WaterLevel - Height
    if Depth < 0 then Depth = 0 end
    DepthData[Px + Pz * Sx] = Depth
end

function WorldModule.UpdateGeneration()
    if not GenActive or not GenCo then return end
    local Success, Err = coroutine.resume(GenCo)
    if not Success then
        GenActive = false
        GenCo = nil
    end
    if coroutine.status(GenCo) == "dead" then
        GenActive = false
        GenCo = nil
    end
end

function WorldModule.EnsurePlayerArea(WorldX, WorldZ, Radius)
    local OriginX = WorldOffsetX
    local OriginZ = WorldOffsetZ
    for Px = WorldX - Radius, WorldX + Radius do
        for Pz = WorldZ - Radius, WorldZ + Radius do
            local Lx = Px - OriginX
            local Lz = Pz - OriginZ
            if Lx >= 0 and Lx < Sx and Lz >= 0 and Lz < Sz then
                WorldModule.GenerateColumn(Lx, Lz, OriginX, OriginZ)
            end
        end
    end
    Dirty = true
    WorldModule.UpdateTexture()
end

function WorldModule.IsSolidBlock(Px, Py, Pz)
    local Id = WorldModule.GetBlock(Px, Py, Pz)
    if Id == 0 then return false end
    if BlockAttribs[Id] and BlockAttribs[Id].IsWater then return false end
    if BlockAttribs[Id] and BlockAttribs[Id].CanCollide == false then return false end
    return true
end

function WorldModule.SetBlock(Px, Py, Pz, Id)
    local oldId = WorldModule.GetBlock(Px, Py, Pz)
    ChangedBlocks[string.format("%d,%d,%d", Px, Py, Pz)] = Id
    local Lx = Px - WorldOffsetX
    local Lz = Pz - WorldOffsetZ
    if Lx >= 0 and Lx < Sx and Py >= 0 and Py < Sy and Lz >= 0 and Lz < Sz then
        WorldData[Lx + Lz * Sx + Py * Sx * Sz] = Id
        Dirty = true
    end
    if oldId ~= Id then
        WorldModule.RemoveBlockLight(Px, Py, Pz)
        WorldModule.AddBlockLight(Px, Py, Pz, Id)
    end
end

function WorldModule.GetBlock(Px, Py, Pz)
    local Lx = Px - WorldOffsetX
    local Lz = Pz - WorldOffsetZ
    if Lx < 0 or Lx >= Sx or Py < 0 or Py >= Sy or Lz < 0 or Lz >= Sz then return 0 end
    return WorldData[Lx + Lz * Sx + Py * Sx * Sz]
end

function WorldModule.GetBlockName(Px, Py, Pz)
    local Id = WorldModule.GetBlock(Px, Py, Pz)
    for Name, Config in pairs(BlockConfig) do if Config.Id == Id then return Name end end
    return "Unknown"
end

function WorldModule.GetDimensions() return Sx, Sy, Sz end
function WorldModule.GetOffset() return WorldOffsetX, WorldOffsetZ end

function WorldModule.UpdateTexture()
    if not Dirty then return end
    local TexW = Sx * Sy
    local TexH = Sz
    local WorldImage = love.image.newImageData(TexW, TexH)
    for Pz = 0, Sz - 1 do
        for Py = 0, Sy - 1 do
            for Px = 0, Sx - 1 do
                local Id = WorldData[Px + Pz * Sx + Py * Sx * Sz] or 0
                local Col = Px + Py * Sx
                WorldImage:setPixel(Col, Pz, Id / 255, Id / 255, Id / 255, 1)
            end
        end
    end
    WorldTex = love.graphics.newImage(WorldImage)
    WorldTex:setFilter("nearest", "nearest")

    local DepthImage = love.image.newImageData(Sx, Sz)
    for Pz = 0, Sz - 1 do
        for Px = 0, Sx - 1 do
            local D = DepthData[Px + Pz * Sx] or 0
            local Val = math.min(1, D / WaterLevel)
            DepthImage:setPixel(Px, Pz, Val, Val, Val, 1)
        end
    end
    DepthTex = love.graphics.newImage(DepthImage)
    DepthTex:setFilter("linear", "linear")

    Dirty = false
end

function WorldModule.RebuildDepthData()
    DepthData = {}
    for Px = 0, Sx - 1 do
        for Pz = 0, Sz - 1 do
            local Depth = 0
            local WaterId = NameToId["Water"] or 5
            for Py = Sy - 1, 0, -1 do
                local Id = WorldData[Px + Pz * Sx + Py * Sx * Sz]
                if Id == WaterId then
                    Depth = WaterLevel - Py
                    break
                elseif Id ~= 0 then
                    Depth = math.max(0, WaterLevel - (Py + 1))
                    break
                end
            end
            DepthData[Px + Pz * Sx] = Depth
        end
    end
    Dirty = true
end

function WorldModule.GetWorldTexture() return WorldTex end
function WorldModule.GetAtlasTexture() return AtlasTex end
function WorldModule.GetNormalAtlasTexture() return NormalAtlasTex end
function WorldModule.GetWaterTexture() return WaterTex end
function WorldModule.GetDepthTexture() return DepthTex end

function WorldModule.GetBlockFaceDataFlat()
    local MaxId = 0
    for Id, _ in pairs(BlockAttribs) do if Id > MaxId then MaxId = Id end end
    local MaxBlocks = MaxId + 1
    local Flat = {}
    for Id = 0, MaxBlocks - 1 do
        for Face = 0, 5 do
            local Uv = BlockFaceUVs[Id * 6 + Face]
            if Uv then table.insert(Flat, {Uv[1], Uv[2], Uv[3], Uv[4]})
            else table.insert(Flat, {0,0,0.5,0.5}) end
        end
    end
    while #Flat < 96 do table.insert(Flat, {0,0,0.5,0.5}) end
    return Flat
end

function WorldModule.GetBlockNormalDataFlat()
    local MaxId = 0
    for Id, _ in pairs(BlockAttribs) do if Id > MaxId then MaxId = Id end end
    local MaxBlocks = MaxId + 1
    local Flat = {}
    for Id = 0, MaxBlocks - 1 do
        for Face = 0, 5 do
            local Uv = NormalFaceUVs[Id * 6 + Face]
            if Uv then table.insert(Flat, {Uv[1], Uv[2], Uv[3], Uv[4]})
            else table.insert(Flat, {0,0,0.5,0.5}) end
        end
    end
    while #Flat < 96 do table.insert(Flat, {0,0,0.5,0.5}) end
    return Flat
end

function WorldModule.GetBlockHardness(Id)
    if BlockAttribs[Id] then return BlockAttribs[Id].Hardness or 0 end
    return 0
end

function WorldModule.GetBlockDrop(Id)
    if BlockAttribs[Id] then return BlockAttribs[Id].Drop or "" end
    return ""
end

function WorldModule.GetBlockUV(Id, Face)
    local FaceIdx = (Id * 6 + Face)
    return BlockFaceUVs[FaceIdx]
end

local Lights = {}
function WorldModule.AddLight(Px, Py, Pz, R, G, B, Strength, IsSun)
    table.insert(Lights, {Px = Px, Py = Py, Pz = Pz, R = R, G = G, B = B, Strength = Strength, IsSun = IsSun or false})
end
function WorldModule.RemoveAllLights() Lights = {} end

function WorldModule.GetLightsLocal(OffX, OffZ, CamX, CamY, CamZ)
    local Local = {}
    for _, Light in ipairs(Lights) do
        table.insert(Local, {
            Lx = Light.Px - OffX,
            Ly = Light.Py,
            Lz = Light.Pz - OffZ,
            R = Light.R * Light.Strength,
            G = Light.G * Light.Strength,
            B = Light.B * Light.Strength,
            Range = 0,
            IsSun = Light.IsSun
        })
    end

    local BlockLights = {}
    for _, Light in pairs(WorldModule.BlockLights) do
        local Dx = Light.Px - OffX - CamX
        local Dy = Light.Py - CamY
        local Dz = Light.Pz - OffZ - CamZ
        local DistSq = Dx*Dx + Dy*Dy + Dz*Dz
        local Range = Light.Range
        if DistSq <= (Range * 1.5) * (Range * 1.5) then
            table.insert(BlockLights, {
                Lx = Light.Px - OffX,
                Ly = Light.Py,
                Lz = Light.Pz - OffZ,
                R = Light.R * Light.Strength,
                G = Light.G * Light.Strength,
                B = Light.B * Light.Strength,
                Range = Range,
                IsSun = false
            })
        end
    end

    local Clx = CamX - OffX
    local Cly = CamY
    local Clz = CamZ - OffZ
    table.sort(BlockLights, function(A, B)
        local da = (A.Lx - Clx)^2 + (A.Ly - Cly)^2 + (A.Lz - Clz)^2
        local db = (B.Lx - Clx)^2 + (B.Ly - Cly)^2 + (B.Lz - Clz)^2
        return da < db
    end)

    local MaxTotal = 32
    local Remaining = MaxTotal - #Local
    for _ = 1, math.min(#BlockLights, Remaining) do table.insert(Local, BlockLights[_]) end
    return Local
end

return WorldModule