local InventoryModule = {}
local Slots = {}
local MaxSlots = 36
local MaxStack = 64
local Assets = require("modules.Assets")

function InventoryModule.Init()
    for I = 1, MaxSlots do
        Slots[I] = {Name = "", Count = 0}
    end
end

function InventoryModule.AddItem(ItemId, Count)
    local ItemName = nil
    for Name, Config in pairs(Assets) do
        if Config.Id == ItemId then
            ItemName = Name
            break
        end
    end
    if not ItemName then return false end

    local Remaining = Count

    for I = 1, MaxSlots do
        if Slots[I].Name == ItemName and Slots[I].Count < MaxStack then
            local Space = MaxStack - Slots[I].Count
            local Add = math.min(Remaining, Space)
            Slots[I].Count = Slots[I].Count + Add
            Remaining = Remaining - Add
            if Remaining <= 0 then return true end
        end
    end

    for I = 1, MaxSlots do
        if Slots[I].Count == 0 then
            local Add = math.min(Remaining, MaxStack)
            Slots[I].Name = ItemName
            Slots[I].Count = Add
            Remaining = Remaining - Add
            if Remaining <= 0 then return true end
        end
    end

    return Remaining < Count
end

function InventoryModule.GetHotbar(Slot)
    return Slots[Slot]
end

function InventoryModule.GetItemTexture(ItemName)
    local Config = Assets[ItemName]
    if Config and Config.Item then
        return Config.Texture
    end
    return nil
end

return InventoryModule