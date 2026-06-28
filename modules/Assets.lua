return {
    GrassBlock = {
        Id = 1,
        Faces = {
            Top    = "textures/block/grass_top.png",
            Bottom = "textures/block/dirt.png",
            Left   = "textures/block/grass_side.png",
            Right  = "textures/block/grass_side.png",
            Front  = "textures/block/grass_side.png",
            Back   = "textures/block/grass_side.png"
        },
        Normals = {
            Top = "textures/block/grass_top_normal.png",
            Bottom = "textures/block/dirt_normal.png",
            Left = "textures/block/grass_side_normal.png",
            Right = "textures/block/grass_side_normal.png",
            Front = "textures/block/grass_side_normal.png",
            Back = "textures/block/grass_side_normal.png"
        },
        Hardness = 0.025,
        Drop = "Dirt",
        ToolRequired = "shovel"
    },
    Dirt = {
        Id = 2,
        Faces = "textures/block/dirt.png",
        Normals = "textures/block/dirt_normal.png",
        Hardness = 0.025,
        Drop = "Dirt",
        ToolRequired = "shovel",
        Reflectivity = 0
    },
    Stone = {
        Id = 3,
        Faces = "textures/block/stone.png",
        Hardness = 0.125,
        Drop = "Stone",
        ToolRequired = "pickaxe",
        Reflectivity = 0
    },
    Sand = {
        Id = 4,
        Faces = "textures/block/sand.png",
        Hardness = 0.0125,
        Drop = "Sand",
        ToolRequired = "shovel",
        Reflectivity = 0
    },
    Water = {
        Id = 5,
        Faces = "textures/block/water.png",
        Hardness = -1,
        Reflectivity = 1,
        Roughness = 0.0125,
        AnimFPS = 4.0,
        AnimFrameCount = 32,
        IsWater = true
    },
    SeaLantern = {
        Id = 10,
        AnimationTextures = {
            "textures/block/sea_lantern1.png",
            "textures/block/sea_lantern2.png",
            "textures/block/sea_lantern3.png",
            "textures/block/sea_lantern4.png",
            "textures/block/sea_lantern5.png"
        },
        Hardness = 0.075,
        LightColor = {0.75, 0.875, 1, 1},
        LightStrength = 1,
        LightRange = 8,
        Reflectivity = 0.5,
        Roughness = 0.125,
        AnimFPS = 4.0,
        AnimFrameCount = 5
    },
    GoldBlock = {
        Id = 6,
        Faces = "textures/block/gold_block.png",
        Hardness = 0.5,
        Drop = "GoldBlock",
        ToolRequired = "pickaxe",
        Reflectivity = 0.25,
        Roughness = 0.05
    },
    DiamondBlock = {
        Id = 7,
        Faces = "textures/block/diamond_block.png",
        Hardness = 0.5,
        Drop = "DiamondBlock",
        ToolRequired = "pickaxe",
        Reflectivity = 0.5,
        Roughness = 0.025
    },
    GlassBlock = {
        Id = 8,
        Faces = "textures/block/glass.png",
        Hardness = 0.025,
        Drop = "",
        Reflectivity = 0.5,
        Roughness = 0.0125,
        Refraction = 0.5,
        Opacity = 1,
        UseTextureAlpha = true
    },
    SnowBlock = {
        Id = 11,
        Faces = "textures/block/snow.png",
        Hardness = 0.0125,
        Drop = "Snowball"
    },
    Snowball = {
        Id = 9,
        Item = true,
        Texture = "textures/items/snowball.png"
    }
}