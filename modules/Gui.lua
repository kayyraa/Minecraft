local Gui = {}

--- @param Text string
--- @param Position number[] Px, Py
--- @param Color number[] rgba, 1, 1, 1, 1
--- @param Align string "left", "center", "right"
--- @param Background table | nil { Color: number[4], Padding: number }
function Gui:DrawText(Text, Position, Color, Align, Background)
    local TextWidth = love.graphics.getFont():getWidth(Text)
    local TextHeight = love.graphics.getFont():getHeight()
    local Padding = Background and Background.Padding or 0
    local RectWidth = TextWidth + Padding * 2
    local RectHeight = TextHeight + Padding * 2

    if Background then
        love.graphics.setColor(Background.Color[1], Background.Color[2], Background.Color[3], Background.Color[4])
        love.graphics.rectangle("fill", Position[1], Position[2], RectWidth, RectHeight)
    end

    love.graphics.setColor(Color[1], Color[2], Color[3], Color[4])
    love.graphics.printf(Text, Position[1] + Padding, Position[2] + Padding, TextWidth, Align or "left")
    return RectWidth
end

--- @param Position number[] Px, Py
--- @param Size number[] Sx, Sy
--- @param Color number[] rgba
function Gui:DrawRect(Position, Size, Color)
    love.graphics.setColor(Color[1] or 1, Color[2] or 1, Color[3] or 1, Color[4] or 1)
    love.graphics.rectangle("fill", Position[1] or 0, Position[2] or 0, Size[1] or 0, Size[2] or 0)
end

--- @param Path string "Font.ttf"
---@param Size number 16
function Gui:Font(Path, Size)
    love.graphics.setFont(love.graphics.newFont(Path, Size))
end

return Gui