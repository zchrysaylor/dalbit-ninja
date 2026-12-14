---Library annex layout installer and guidance router.
local RoomBuilder = require("src.game.hanok.RoomBuilder")
local p = RoomBuilder.props
local folios = {
    Orcus = "The librarian closed the last book. Somewhere behind the first shelf a fresh page began to turn.",
    Mercury = "A messenger made shoes from sunrise. She could outrun the dawn, but never quite caught up to yesterday.",
    Venus = "The cloud village has no streets. The postman tosses a paper crane into the wind and lets it find its own way.",
}

---@class HanokLibrary
local library = {}

---Install the three-bay library annex tiles, shelves, ladders, and folios into `builder`.
---@param builder RoomBuilder
---@return nil
function library.install(builder)
    builder.area.library = true
    builder:arrival("selector", 384, 88)
    builder:stamp(0, 0, 1, 1, 48, 20, "tiles.hanokLibrary")
    builder:frame(72, 28, 1)
    local start = 0
    for i, name in ipairs({ "Orcus", "Mercury", "Venus" }) do
        local x = 128 + (i - 1) * 256
        -- Each gap through the lower shelf is a traversable brass ladder.
        builder:wall(start, 140, x - 12 - start, 68)
        start = x + 12
        if i == 2 then
            builder:point(x, 73, { kind = "annexes", label = "Annex dial", marker = true })
        end
        local read = { kind = "info", label = name .. " folio", detail = folios[name], prompt = "Read folio" }
        local globe = i == 2 and p.Hologram or p.Planet
        builder:place(p.Lectern(x - 53, 242, read), globe(x + 56, 240), p.Lamp(x - 91, 225), p.Lamp(x + 91, 225))
        builder:place(p.Scroll(x - 82, 91), p.Cube(x + 77, 95), p.Books(x + 92, 130))
    end
    builder:wall(start, 140, 768 - start, 68)
end

---Return the next wayfinding step toward the return gate from inside the library.
---@param player Player
---@return string label
---@return number x
---@return number y
function library.route(player)
    if player.y < 214 then
        local x = math.floor(player.x / 256) * 256 + 128
        if math.abs(player.x - x) > 6 then
            return "Find the brass ladder", x, 111
        end
        return "Climb down", x, 218
    end
    if math.abs(player.x - 384) > 12 then
        return "Follow the red runner", 384, 260
    end
    return "South to return gate", 384, 292
end

return library
