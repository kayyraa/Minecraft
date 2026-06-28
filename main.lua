local ShaderModule = require("modules.Shader")
local WorldModule = require("modules.World")
local GuiModule = require("modules.Gui")
local PlayerModule = require("modules.Player")
local BlockUpdates = require("modules.BlockUpdates")
local ItemsModule = require("modules.Items")
local InventoryModule = require("modules.Inventory")

local _, _, Flags = love.window.getMode()
local Hz = Flags.refreshrate

local HotbarSprite, HotbarSelectionSprite

function love.load()
    love.graphics.setFont(love.graphics.newFont("Font.ttf", 16))
    love.window.setMode(1250, 750, { resizable = true, vsync = 0 })
    WorldModule.Init()
    PlayerModule.Init(WorldModule)
    InventoryModule.Init()
    ShaderModule.Init(WorldModule, PlayerModule.GetCamera())
    ItemsModule.Init(WorldModule, InventoryModule)

    HotbarSprite = love.graphics.newImage("textures/gui/hotbar.png")
    HotbarSelectionSprite = love.graphics.newImage("textures/gui/hotbar_selection.png")

    local Cam = PlayerModule.GetCamera()
    local Sx, Sy, Sz = WorldModule.GetDimensions()
    local HalfWorld = Sx / 2
    local NewOriginX = math.floor(Cam.Px - HalfWorld)
    local NewOriginZ = math.floor(Cam.Pz - HalfWorld)
    WorldModule.StartGeneration(NewOriginX, NewOriginZ, true)
    WorldModule.EnsurePlayerArea(math.floor(Cam.Px), math.floor(Cam.Pz), 5)

    local SpawnX = math.floor(Cam.Px)
    local SpawnZ = math.floor(Cam.Pz)
    local GroundY = 0
    for Y = Sy - 1, 0, -1 do
        if WorldModule.GetBlock(SpawnX, Y, SpawnZ) ~= 0 then
            GroundY = Y + 1
            break
        end
    end
    Cam.Py = GroundY + 1.5

    WorldModule.AddLight(5000, 10000, 2500, 1.0, 1.0, 0.875, 1.25, true)
    WorldModule.SetBlock(38, GroundY, 8, 10)
    WorldModule.SetBlock(39, GroundY, 8, 6)
    WorldModule.SetBlock(40, GroundY, 8, 7)

    love.mouse.setVisible(false)
    love.mouse.setRelativeMode(true)

    local CrackStages = {}
    for _ = 0, 5 do
        CrackStages[_] = love.graphics.newImage("textures/block/destroy_stage_" .. _ .. ".png")
    end
    local AtlasW = CrackStages[0]:getWidth() * 6
    local AtlasH = CrackStages[0]:getHeight()
    local CrackAtlas = love.graphics.newCanvas(AtlasW, AtlasH)
    love.graphics.setCanvas(CrackAtlas)
    love.graphics.clear()
    for I = 0, 5 do
        love.graphics.draw(CrackStages[I], I * CrackStages[0]:getWidth(), 0)
    end
    love.graphics.setCanvas()
    local CrackTex = love.graphics.newImage(CrackAtlas:newImageData())
    CrackTex:setFilter("nearest", "nearest")
    if ShaderModule.Shader then
        ShaderModule.Shader:send("CrackTex", CrackTex)
    end
end

function love.quit()
    --WorldModule.SaveWorld()
end

local Zoom = false
function love.keypressed(Key)
    PlayerModule.KeyPressed(Key)
    if Key == "escape" then
        --WorldModule.SaveWorld()
        love.event.quit()
    end
    if Key == "c" then Zoom = true end
end

function love.keyreleased(Key)
    if Key == "c" then Zoom = false end
end

function love.mousemoved(_, _, Dx, Dy)
    PlayerModule.MouseMoved(Dx, Dy)
end

function love.wheelmoved(_, Dy)
    PlayerModule.Wheel(Dy)
end

local Framerate = 0
local RecenterTimer = 0
local AutoSaveTimer = 0

function love.update(Dt)
    Framerate = 1 / Dt
    PlayerModule.Update(Dt, ItemsModule)
    BlockUpdates.Tick(WorldModule, Dt)
    WorldModule.UpdateGeneration()

    ItemsModule.Update(Dt, PlayerModule)

    AutoSaveTimer = AutoSaveTimer + Dt
    if AutoSaveTimer > 10.0 then
        AutoSaveTimer = 0
        --WorldModule.SaveWorld()
    end

    RecenterTimer = RecenterTimer + Dt
    if RecenterTimer > 2.0 then
        RecenterTimer = 0
        local Cam = PlayerModule.GetCamera()
        local OffX, OffZ = WorldModule.GetOffset()
        local Sx, Sy, Sz = WorldModule.GetDimensions()
        local HalfWorld = Sx / 2
        local DistX = Cam.Px - (OffX + HalfWorld)
        local DistZ = Cam.Pz - (OffZ + HalfWorld)
        if math.abs(DistX) > HalfWorld - 32 or math.abs(DistZ) > HalfWorld - 32 then
            local NewOriginX = math.floor((Cam.Px - HalfWorld) / 16) * 16
            local NewOriginZ = math.floor((Cam.Pz - HalfWorld) / 16) * 16
            WorldModule.StartGeneration(NewOriginX, NewOriginZ, true)
        end
    end

    WorldModule.UpdateTexture()
    ShaderModule.UpdateTime(Dt)
    PlayerModule.Lerp("Fov", Zoom and 40 or 67.5, Dt * 16)
end

function love.draw()
    local CanvasWidth, CanvasHeight = love.graphics.getWidth(), love.graphics.getHeight()

    local TX, TY, TZ = PlayerModule.GetTargetBlock()
    local Progress = PlayerModule.GetBreakProgress()
    if TX then
        local OffX, OffZ = WorldModule.GetOffset()
        ShaderModule.SetTargetBlock(TX - OffX, TY, TZ - OffZ, Progress)
    else ShaderModule.SetTargetBlock(nil, nil, nil, 0) end

    local OffX, OffZ = WorldModule.GetOffset()
    ShaderModule.SetEntityData(ItemsModule.GetEntityArray(), OffX, OffZ)

    love.graphics.clear(0, 0, 0, 1)
    ShaderModule.SetCameraUniforms(PlayerModule.GetCamera())
    love.graphics.setShader(ShaderModule.Shader)
    love.graphics.rectangle("fill", 0, 0, CanvasWidth, CanvasHeight)
    love.graphics.setShader()

    local Width = GuiModule:DrawText(string.format("Framerate: %.1f", Framerate), {4, 30}, { 1, 1, 1, 1 }, "left", { Color = { 0, 0, 0, 1 }, Padding = 4 })
    GuiModule:DrawText(
        "Performance: " .. math.floor(Framerate / Hz * 100) .. "%",
        { Width + 8, 30 }, { 1, 1, 1, 1 }, "left", { Color = { 0, 0, 0, 1 }, Padding = 4 }
    )
    GuiModule:DrawText(
        string.format("Position: %.1f, %.1f, %.1f", PlayerModule.GetCamera().Px, PlayerModule.GetCamera().Py, PlayerModule.GetCamera().Pz),
        {4, 4}, { 1, 1, 1, 1 }, "left", { Color = { 0, 0, 0, 1 }, Padding = 4 }
    )

    local HotbarQuads = {}
    for _ = 1, 9 do
        HotbarQuads[_] = love.graphics.newQuad((_ - 1) * 512, 0, 512, 512, HotbarSprite:getDimensions())
    end
    for _ = 1, 9 do
        love.graphics.draw(HotbarSprite, HotbarQuads[_], CanvasWidth / 2 - 144 + _ * 32, CanvasHeight - 32 - 8, 0, 0.0625, 0.0625)
    end
    love.graphics.draw(HotbarSelectionSprite, CanvasWidth / 2 - 144 + PlayerModule.HotbarSlot * 32 - 4, CanvasHeight - 40 - 4, 0, 0.078125, 0.078125)

    for Slot = 1, 9 do
        local SlotData = InventoryModule.GetHotbar(Slot)
        if SlotData and SlotData.Count > 0 then
            local ItemName = SlotData.Name
            local ItemTexturePath = InventoryModule.GetItemTexture(ItemName)
            if ItemTexturePath then
                -- Draw item texture (e.g., snowball)
                local Icon = love.graphics.newImage(ItemTexturePath)
                local Size = 16
                local Px = CanvasWidth / 2 - 144 + Slot * 32 + 8
                local Py = CanvasHeight - 32 - 8 + 8
                love.graphics.draw(Icon, Px, Py, 0, Size / Icon:getWidth(), Size / Icon:getHeight())
            else
                -- Draw block from atlas
                local BlockId = WorldModule.GetBlockId(ItemName)
                if BlockId then
                    local Uv = WorldModule.GetBlockUV(BlockId, 5)
                    if Uv then
                        local AtlasTex = ShaderModule.AtlasTex
                        if AtlasTex then
                            local TexW, TexH = AtlasTex:getWidth(), AtlasTex:getHeight()
                            local Quad = love.graphics.newQuad(
                                Uv[1] * TexW, Uv[2] * TexH,
                                (Uv[3] - Uv[1]) * TexW,
                                (Uv[4] - Uv[2]) * TexH,
                                TexW, TexH
                            )
                            local ItemSize = 16
                            local Px = CanvasWidth / 2 - 144 + Slot * 32 + 8
                            local Py = CanvasHeight - 32 - 8 + 8
                            love.graphics.draw(AtlasTex, Quad, Px, Py, 0, ItemSize / ((Uv[3] - Uv[1]) * TexW), ItemSize / ((Uv[4] - Uv[2]) * TexH))
                        end
                    end
                end
            end
            GuiModule:DrawText(
                tostring(SlotData.Count),
                { CanvasWidth / 2 - 144 + Slot * 32 + 22, CanvasHeight - 32 - 12 + 20 },
                { 1, 1, 1, 1 }, "right"
            )
        end
    end
end

function love.run()
    if love.load then love.load(love.arg.parseGameArguments(arg)) end
    if love.timer then love.timer.step() end
    local Dt = 0
    return function()
        if love.event then
            love.event.pump()
            for Name, A, B, C, D, E, F in love.event.poll() do
                if Name == "quit" then
                    if not love.quit or not love.quit() then
                        return A or 0
                    end
                end
                love.handlers[Name](A, B, C, D, E, F)
            end
        end
        if love.timer then
            Dt = love.timer.step()
        end
        if love.update then love.update(Dt) end
        if love.graphics and love.graphics.isActive() then
            love.graphics.origin()
            love.graphics.clear(love.graphics.getBackgroundColor())
            if love.draw then love.draw() end
            love.graphics.present()
        end
    end
end