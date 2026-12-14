---Declarative Husk scantlings for Hanok landmarks, interior fittings, and extracted scenery objects.
local factory = require("src.vessel.husk.huskFactory")

---@class scenery
local scenery = {}
local assets = {}

---Register Hanok and scenery prop scantlings into `registry`.
---@param registry table<string, HuskScantling>
---@return nil
function scenery.register(registry)
    -- Entries are {name, width, depth, walkable, opts} in sprite sheet order.
    -- Start each strip at an explicit tile so changes stay local.
    local function sheet(key, size, columns, cutoff, wide)
        return function(first, ...)
            for i, item in ipairs({ ... }) do
                local id, w, h, sensor, opts = unpack(item)
                local tile = first + i - 2
                local col = tile % columns + 1
                local shadow = w > cutoff and wide or "medium"
                registry["prop" .. id] = factory.define({
                    spriteKey = "hanok-" .. key,
                    width = size,
                    height = size,
                    colliderWidth = w,
                    colliderHeight = h,
                    sensor = sensor,
                    extraColliders = opts and opts.extraColliders,
                    sortOffsetY = opts and opts.sortOffsetY,
                    animOpts = { frames = col .. "-" .. col, row = math.floor(tile / columns) + 1, interval = 1 },
                    shadow = not sensor and { spriteKey = "shadow-wide-" .. shadow, offsetY = -2 } or nil,
                    hiddenInEditor = true,
                })
            end
        end
    end

    -- Gate lintels are walkable; only their two base posts are solid.
    local gatePosts = {
        { offsetX = -10.5, offsetY = -2.5, width = 5, height = 5, sensor = false },
        { offsetX = 10.5, offsetY = -2.5, width = 5, height = 5, sensor = false },
    }
    local landmark = sheet("landmarks", 64, 6, 30, "xlarge")
    landmark(1, { "Shrine", 60, 24 }, { "TeaHouse", 60, 24 }, { "Torii", 32, 2, true, { extraColliders = gatePosts } })
    landmark(4, { "SnowPine", 22, 10 }, { "Cherry", 22, 10 }, { "Pine", 22, 10 })
    landmark(7, { "Tree", 22, 10 }, { "BareTree", 22, 10 }, { "RootTree", 22, 10 })
    landmark(10, { "SnowTree", 22, 10 }, { "Bamboo", 26, 10 }, { "Ruins", 56, 15 })

    local fittings = sheet("fittings", 48, 8, 26, "large")
    fittings(1, { "Aerial", 22, 10 }, { "Dish", 18, 8 }, { "Planet", 24, 10 }, { "Orrery", 27, 10 })
    fittings(5, { "Computer", 28, 12 }, { "Stacks", 29, 12 }, { "Crystals", 30, 11 }, { "Switches", 30, 12 })
    fittings(9, { "Protyon", 36, 13 }, { "Cell", 22, 11 }, { "AirTank", 26, 10 }, { "Fan", 32, 8 })
    fittings(13, { "Terminal", 30, 11 }, { "Hologram", 30, 9 }, { "Spiral", 24, 11 }, { "Prism", 21, 10 })
    fittings(17, { "BlueBed", 30, 37 }, { "RedBed", 30, 37 }, { "Sofa", 38, 16 }, { "Television", 22, 9 })
    fittings(21, { "FoodMachine", 27, 12 }, { "Fridge", 22, 12 }, { "Sink", 24, 11 }, { "Spa", 36, 20 })
    fittings(25, { "Diagnostics", 36, 15 }, { "Web", 36, 15 }, { "Quarantine", 31, 13 }, { "Regeneration", 26, 12 })
    fittings(29, { "Dampener", 23, 9 }, { "Bench", 38, 14 }, { "Samples", 30, 10 }, { "Blackboard", 34, 6 })
    fittings(33, { "RedRobe", 26, 7 }, { "Washer", 27, 12 }, { "Screen", 37, 8 }, { "Easel", 27, 10 })
    fittings(37, { "Projector", 27, 10 }, { "Billiards", 39, 22 }, { "Roses", 28, 10 }, { "Butterflies", 6, 2, true })
    fittings(41, { "Fountain", 38, 13 }, { "Lens", 22, 9 }, { "Echo", 25, 11 }, { "Armour", 25, 10 })
    fittings(45, { "Bottles", 36, 8 }, { "Drum", 21, 11 }, { "Vault", 33, 13 }, { "Lectern", 37, 13 })
    fittings(49, { "Mainframe", 37, 12 }, { "Files", 35, 10 }, { "Bell", 37, 10 }, { "Eye", 36, 14 })
    fittings(53, { "Beam", 30, 10, true }, { "Palm", 24, 11 }, { "Ladder", 19, 7 }, { "Cube", 31, 11 })
    fittings(57, { "SacredStone", 38, 13 }, { "Gauge", 33, 11 }, { "Gears", 24, 11 }, { "Clock", 22, 11 })
    fittings(61, { "Lamp", 12, 8 }, { "Scroll", 29, 10 }, { "Gate", 31, 11 }, { "BlueRobe", 26, 7 })
    fittings(65, { "MoonJar", 15, 8 }, { "Soban", 26, 12 }, { "Bandaji", 35, 12 }, { "Seoan", 35, 12 })
    -- A floor cushion sorts at its far edge so the player can stand on it.
    fittings(69, { "Bangseok", 22, 10, true, { sortOffsetY = -16 } }, { "Onggi", 35, 11 }, { "Bookcase", 18, 9 })
    fittings(72, { "GiwaGate", 32, 2, true, { extraColliders = gatePosts } })

    -- Extracted objects use the whole image. Each adds its sprite filename.
    local function objects(...)
        for _, item in ipairs({ ... }) do
            local id, name, w, h = unpack(item)
            local key = "ninja-" .. name
            assets[key] = "art/sprites/objects/" .. key .. ".png"
            registry["prop" .. id] = factory.define({
                spriteKey = key,
                colliderWidth = w,
                colliderHeight = h,
                shadow = { spriteKey = w > 20 and "shadow-wide-large" or "shadow-medium", offsetY = -2 },
                hiddenInEditor = true,
            })
        end
    end
    objects({ "StoneBench", "stone-bench", 15, 7 }, { "Lantern", "street-lantern", 8, 6 })
    objects({ "Tanuki", "tanuki-statue", 12, 9 }, { "Cart", "cart-loaded", 25, 12 })
    objects({ "SnowCrates", "snowy-crates", 22, 13 }, { "ShrineSign", "shrine-sign", 12, 6 })
    objects({ "Well", "well-roofed", 19, 12 }, { "Table", "red-table", 16, 10 }, { "Vase", "blue-vase", 10, 7 })
    objects({ "Books", "bookshelf-wide", 29, 9 }, { "Shelf", "bookshelf-narrow", 17, 9 })
    objects({ "EmptyShelf", "bookshelf-wide-empty", 29, 9 }, { "Cabinet", "cabinet-round", 16, 8 })
    objects({ "Toolbox", "cabinet-small", 16, 8 }, { "EmptyCart", "cart-empty", 25, 12 })
    objects({ "Cauldron", "cauldron", 15, 9 }, { "Chair", "chair", 11, 9 }, { "Chest", "chest-closed", 17, 9 })
    objects({ "Trunk", "chest-open", 17, 9 }, { "Crate", "crate", 15, 11 }, { "Crates", "crate-stack", 27, 11 })
    objects({ "Curtain", "curtain-wide", 30, 5 }, { "Desk", "long-table", 41, 10 }, { "Doghouse", "doghouse", 18, 11 })
    objects({ "Dresser", "dresser", 25, 10 }, { "Flask", "red-jar", 11, 7 }, { "Hearth", "hearth", 19, 9 })
    objects({ "Jar", "glazed-pot", 12, 7 }, { "LampOrb", "crimson-orb", 13, 7 }, { "Linen", "cloth-crate", 16, 10 })
    objects({ "Line", "clothesline-full", 29, 6 }, { "LockedChest", "locked-chest", 17, 10 })
    objects({ "Locker", "metal-box", 16, 9 }, { "Nightstand", "nightstand", 12, 7 }, { "OpenBook", "open-book", 13, 8 })
    objects({ "Pitcher", "clay-vase", 12, 8 }, { "Rack", "wood-rack", 16, 10 }, { "Rope", "rope-coil", 14, 7 })
    objects({ "Stove", "stove-top", 18, 10 }, { "Barrel", "strapped-barrel", 16, 10 })
    objects({ "Basin", "stone-basin", 16, 10 }, { "Monument", "stone-monument", 15, 10 })
    objects({ "Pillar", "stone-pillar", 13, 10 }, { "Statue", "stone-statue", 15, 9 })
    objects({ "Dummy", "training-dummy", 10, 7 }, { "Water", "water-bucket", 13, 9 })
    objects({ "WaterTray", "water-tray", 17, 9 }, { "Sign", "wooden-sign", 14, 5 })
end

---Load extracted object PNGs referenced by registered scenery scantlings into `art`.
---@param art table<string, love.Image>
---@return nil
function scenery.loadArt(art)
    for key, path in pairs(assets) do
        art[key] = art[key] or love.graphics.newImage(path)
    end
end

return scenery
