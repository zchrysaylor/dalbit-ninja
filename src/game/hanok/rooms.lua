-- Each gallery runs west to east, alternating north and south bays.
-- Each room lists its finish, features, note, then the furniture in spawn order.
-- Positions are local floor anchors in a 192 x 160 bay.
local p = require("src.game.hanok.RoomBuilder").props
local decks = {}
local annexes = {}
local mirrors = { { 0 } } -- the first feed is the main console

local function room(name, finish, features, note, ...)
    features.name = name
    features.finish = finish
    features.detail = note
    features.props = { ... }
    return features
end

local function deck(name, finish, loft, ...)
    local rooms = { ... }
    table.insert(decks, { name = name, finish = finish, loft = loft, rooms = rooms })
    for i, bay in ipairs(rooms) do
        if bay.mirror then
            mirrors[bay.mirror] = { #decks, i }
        end
    end
end

local function link(label, level, index, via, dx, dy)
    return { kind = "link", label = label, level = level, room = index, via = via, dx = dx, dy = dy }
end

local function control(kind, label, via)
    return { kind = kind, label = label, via = via }
end

local function annex(label, address, dx, dy)
    return { kind = "link", label = label, level = 13, address = address, via = "annex", dx = dx, dy = dy }
end

deck(
    "Watchtower",
    "ivory",
    nil,
    room(
        "Sky lookout",
        "sky",
        { rug = true },
        "The mast on the Sky pagoda listens for messages in the wind. Tonight it picked up someone humming in the wash house.",
        p.Dish(34, 69),
        p.Aerial(96, 75),
        p.Dish(159, 69),
        p.Terminal(49, 113),
        p.Computer(145, 113)
    ),
    room(
        "Messenger post",
        "slate",
        {},
        "The emergency receiver reaches every floor. The tiny copper key sends a message a heartbeat before you tap it.",
        p.Aerial(35, 57),
        p.Computer(151, 61),
        p.Terminal(53, 105),
        p.Terminal(98, 107),
        p.Dish(155, 122),
        p.Chair(68, 136)
    ),

    room(
        "Star map room",
        "sky",
        { rug = true },
        "This model sky tracks our four stops. The blue moon is painted on. Nobody has told the tide.",
        p.Planet(37, 66),
        p.Hologram(148, 68),
        p.Orrery(95, 82, control("map", "Star chart")),
        p.Lectern(45, 117),
        p.Scroll(156, 119)
    ),
    room(
        "Spyglass room",
        "slate",
        { scanner = true },
        "The spyglass shows the world outside, here and at the main console. In flight, the view turns into a whirlpool.",
        p.Switches(41, 65),
        p.Gauge(153, 66),
        p.Terminal(94, 100, control("window", "Outside view")),
        p.Chair(101, 132),
        p.Lamp(27, 125)
    ),

    room(
        "Moon gate hall",
        "ivory",
        { rug = true },
        "A sliver of empty space lies between the inner gate and the disguise outside. Even the rice ball has one.",
        p.Pillar(32, 60),
        p.Gate(96, 71, link("Main console", 0, nil, "gallery")),
        p.Pillar(160, 60),
        p.Lamp(48, 112),
        p.Lamp(144, 112)
    ),
    room(
        "Crossroads",
        "cedar",
        { rug = true },
        "There are two paths through the column of light. Approach from the north for the healer's room or the south for the robe hall.",
        p.Gate(39, 68, link("Pavilions", 7, nil, "gate")),
        p.Gate(155, 68, link("Vaults", 9, nil, "gate")),
        p.Beam(98, 100, { north = link("Healer's room", 4, 1), south = link("Robe hall", 5, 1) }),
        p.Gate(43, 131, link("Archives", 11, nil, "gate")),
        p.Gate(154, 131, link("Sun shrine", 12, nil, "gate"))
    ),

    room(
        "Quick bath",
        "aqua",
        {},
        "A quick soak for ninjas who cannot spare the walk to Bath 14. A very small automatic barber naps under the sink.",
        p.Basin(24, 65),
        p.Sink(57, 68),
        p.Screen(153, 55),
        p.Spa(139, 108),
        p.Water(39, 105)
    ),
    room(
        "Builder's lodge",
        "ivory",
        {},
        "Behind each paper window is a little panel. The builders use them to find their way home when a hallway moves.",
        p.Files(40, 55),
        p.BlueRobe(157, 63),
        p.Desk(88, 98),
        p.Terminal(129, 111, control("guide", "Open deck guide")),
        p.Chair(75, 122),
        p.pointPottedPlant(26, 126)
    )
)

deck(
    "Engine halls",
    "slate",
    nil,
    room(
        "Switch hall",
        "foundry",
        { grate = true },
        "Climb the ladder to come out of the hatch by the main console. The switches around this stream of light guide the rotor.",
        p.Ladder(34, 61, link("Climb to console", 0, nil, "hatch")),
        p.Switches(157, 61),
        p.Beam(96, 87),
        p.Switches(44, 112),
        p.Switches(148, 112)
    ),
    room(
        "Ember vault",
        "foundry",
        { grate = true, mirror = 7 },
        "These red cells charge at every landing. A single cell can keep the lights on through a long winter.",
        p.Cell(28, 59),
        p.Cell(57, 59),
        p.Cell(134, 59),
        p.Cell(163, 59),
        p.Gauge(39, 117),
        p.Switches(91, 102),
        p.Stacks(152, 128)
    ),

    room(
        "Power drums",
        "slate",
        { emergency = true, grate = true, mirror = 5 },
        "These three dials measure the power rising from the ancestral shrine. The middle one jumps whenever the tea kettle boils.",
        p.Gauge(34, 65),
        p.Gauge(76, 65, control("status", "Check instruments")),
        p.Gauge(118, 65),
        p.Stacks(34, 111),
        p.Stacks(152, 111)
    ),
    room(
        "Crystal forge",
        "sky",
        { emergency = true, mirror = 6 },
        "A seam of jade runs up through the roof. Its green light feeds the rotor. Look for the red emergency door.",
        p.Crystals(32, 63),
        p.Crystals(162, 68),
        p.Crystals(73, 103),
        p.Crystals(155, 132),
        p.Terminal(34, 137)
    ),

    room(
        "Wind chamber",
        "ivory",
        { mirror = 9 },
        "The fans turn in pairs. Tanks of tiny leaves feed the air vents, while a separate system keeps the floor below your feet.",
        p.Fan(32, 55),
        p.AirTank(72, 68),
        p.AirTank(120, 68),
        p.Fan(160, 55),
        p.pointPottedPlant(34, 110),
        p.Terminal(148, 115)
    ),
    room(
        "Watch mirrors",
        "slate",
        { mirror = 10 },
        "Fifteen rooms keep the ship running. A circle of mirrors lets the watch see inside each one without opening a single door.",
        p.Mainframe(41, 65),
        p.Mainframe(150, 65),
        p.Computer(43, 117),
        p.Terminal(100, 104, control("survey", "View watch mirrors")),
        p.Computer(154, 117),
        p.Chair(95, 136)
    ),

    room(
        "Spirit seed",
        "rose",
        { mirror = 8, rug = true },
        "Every room in the hanok grows from a pattern inside this seed. All its eyes shut when you blink. You will have to take its word for it.",
        p.AirTank(34, 70),
        p.Protyon(96, 74),
        p.AirTank(158, 70),
        p.Cube(46, 119),
        p.Palm(150, 114)
    ),
    room(
        "Lift workshop",
        "foundry",
        { grate = true },
        "The carriages run up the Sky pagoda to the mast. A ladder leads down to the gadget shop. The next inspection was last Tuesday.",
        p.Gears(38, 60),
        p.Rack(155, 57),
        p.EmptyCart(58, 110),
        p.Locker(90, 115),
        p.Toolbox(34, 133),
        p.Ladder(156, 121, link("Gadget shop", 5, 5, "workshop"))
    )
)

deck(
    "Clan house",
    "cedar",
    nil,
    room(
        "Sarangbang",
        "cedar",
        { ondol = true },
        "Sit by the tea table and tell the scholar about your journey. Even when he is away, his brush takes notes.",
        p.Bookcase(29, 77),
        p.Screen(95, 60),
        p.MoonJar(154, 77),
        p.Seoan(94, 87),
        p.Bangseok(94, 103),
        p.Soban(53, 101),
        p.Bangseok(53, 118),
        p.Lamp(130, 115)
    ),
    room(
        "Guest room",
        "cedar",
        { ondol = true },
        "The ondol keeps the floor warm till dawn. Fold the quilts onto the chest before the house wakes up.",
        p.BlueBed(38, 82),
        p.RedBed(154, 82),
        p.Lamp(68, 72),
        p.Soban(133, 126),
        p.Bandaji(48, 130, annex("Guest rooms", 19, 24, 0))
    ),

    room(
        "Master's room",
        "rose",
        { ondol = true },
        "Eighteen keys hang inside the chest. Each opens a suite with its own bath, and each is warm to the touch.",
        p.RedBed(43, 75),
        p.Lamp(71, 68),
        p.Screen(146, 61),
        p.Bandaji(38, 122, annex("Master suites", 1, 24, 0)),
        p.Basin(118, 93),
        p.Spa(153, 106, link("Cedar bath", 3, 4, "bath"))
    ),
    room(
        "Cedar bath",
        "aqua",
        {},
        "The shower sends water up. The basin sends it back down. A wooden bucket has been supplied in case of disagreement.",
        p.Sink(41, 68),
        p.Screen(152, 67),
        p.WaterTray(34, 111, annex("Baths 1 to 13", 55)),
        p.Spa(132, 121),
        p.Water(163, 116),
        p.Gate(66, 134, link("Master's room", 3, 3, "bath", 21, -2))
    ),

    room(
        "Elder's suite",
        "cedar",
        { ondol = true },
        "The brass sign says NO ENTRY. The guest book is full of paw prints and someone has ordered another bowl of noodles.",
        p.RedBed(36, 84),
        p.Screen(100, 59),
        p.RedRobe(159, 68),
        p.Lamp(64, 61),
        p.Seoan(137, 106),
        p.Bangseok(138, 121),
        p.Sign(62, 114)
    ),
    room(
        "Supply closet",
        "ivory",
        {},
        "The little cabinet holds bandages. The taller one counts the tools every night and sends a list of the missing ones to the gadget shop.",
        p.Cabinet(25, 55),
        p.Quarantine(54, 63),
        p.Files(144, 59),
        p.Toolbox(59, 103),
        p.Locker(30, 121),
        p.Vault(152, 126),
        p.Rope(85, 127)
    ),

    room(
        "Snack stall",
        "cedar",
        {},
        "The cook here remembers a few quadrillion recipes. Every one comes out looking like a white wafer.",
        p.Onggi(34, 62),
        p.Onggi(75, 58),
        p.FoodMachine(153, 67, control("food", "Order a snack")),
        p.Soban(50, 98),
        p.Bangseok(50, 115),
        p.Soban(138, 104),
        p.Bangseok(138, 121)
    ),
    room(
        "Noodle pantry",
        "cedar",
        {},
        "Just enough room for a pot and two bowls. The moon gate leads to the guksu kitchen, where the noodles are made by hand.",
        p.Onggi(34, 64),
        p.Sink(69, 65),
        p.Hearth(132, 60),
        p.Stove(160, 59),
        p.Soban(57, 105),
        p.Bangseok(57, 122),
        p.Gate(153, 130, link("Guksu kitchen", 6, 7, "pantry", -23, -2))
    )
)

deck(
    "Healing hall",
    "ivory",
    nil,
    room(
        "Healer's room",
        "ivory",
        { cross = true },
        "Three bronze mirrors must agree before the healing arch will speak. Two think you need a rest. The third recommends soup.",
        p.Computer(34, 59),
        p.Computer(95, 54),
        p.Computer(158, 59),
        p.Diagnostics(57, 103),
        p.Hologram(132, 109)
    ),
    room(
        "Surgeon's room",
        "aqua",
        { cross = true },
        "A blue web hangs above the table, ready to keep a patient still. The light passes straight through your hand.",
        p.Regeneration(37, 62),
        p.Terminal(147, 61),
        p.Web(89, 100),
        p.Diagnostics(152, 128),
        p.Toolbox(36, 125)
    ),

    room(
        "Sealed ward",
        "ivory",
        { cross = true },
        "Two seals and a second air supply keep the chamber apart from the rest of the ship. The plant is its only resident.",
        p.AirTank(32, 62),
        p.Quarantine(95, 70),
        p.AirTank(160, 62),
        p.Computer(50, 109),
        p.pointPottedPlant(148, 110)
    ),
    room(
        "Healing pods",
        "slate",
        {},
        "A faint green light moves between the ends of each cabinet. The display counts down in days.",
        p.Regeneration(36, 66),
        p.Regeneration(156, 66),
        p.Regeneration(65, 117),
        p.Regeneration(127, 117),
        p.Terminal(97, 87)
    ),

    room(
        "Dream chamber",
        "sky",
        { ondol = true },
        "The charm above the pillow has eight settings. On the last setting even the clock stops dreaming.",
        p.BlueBed(62, 82),
        p.Dampener(112, 68),
        p.Clock(155, 61),
        p.Lamp(32, 74),
        p.Screen(143, 113)
    ),
    room(
        "Bath 14",
        "aqua",
        { pool = true },
        "Swimming pool. The water is so buoyant that a dropped coin comes straight back up. The gravity dial has its own lifeguard.",
        p.Gauge(26, 60),
        p.Water(163, 57),
        p.pointPottedPlant(25, 134),
        p.Basin(163, 132)
    ),

    room(
        "Floating bath",
        "aqua",
        {},
        "The bubbles escape from the tubs and hover at eye level. Good luck catching your towel.",
        p.Spa(38, 73),
        p.Spa(151, 73),
        p.Beam(96, 84),
        p.Water(60, 113),
        p.Sink(147, 118)
    ),
    room(
        "Mist falls",
        "ivory",
        {},
        "The shower heads double as fountains. The warm mist smells of pine needles and clean laundry.",
        p.Screen(39, 61),
        p.Screen(150, 61),
        p.Sink(87, 87),
        p.Beam(42, 119),
        p.Beam(147, 119),
        p.WaterTray(100, 138)
    )
)

deck(
    "Outfitters",
    "cedar",
    "Costume loft",
    room(
        "Robe hall",
        "cedar",
        {},
        "A silk hanbok and a scholar's black gat are ready for the festival. Take the spiral stair to the costume loft.",
        p.RedRobe(36, 70),
        p.BlueRobe(88, 70),
        p.Spiral(151, 70, control("loft", "Up to costume loft", "spiral")),
        p.Screen(46, 117),
        p.Bandaji(124, 119)
    ),
    room(
        "Dressing room",
        "rose",
        { ondol = true },
        "Behind the screen, a young ninja once changed into a log. The tailor is still waiting for the log to change back.",
        p.Screen(42, 65),
        p.BlueRobe(152, 71),
        p.Bandaji(41, 118),
        p.Linen(69, 123),
        p.RedRobe(139, 124),
        p.pointBoots(164, 119)
    ),

    room(
        "Wash house",
        "aqua",
        {},
        "Each night the house collects, mends and presses the clothes. The lost socks are asking for their own room.",
        p.Washer(35, 62),
        p.Washer(71, 62),
        p.Line(144, 59),
        p.Linen(42, 111),
        p.Water(60, 116),
        p.Line(128, 100),
        p.Linen(161, 103)
    ),
    room(
        "Sandal closet",
        "cedar",
        {},
        "A shelf for every pair of sandals. The shelf marked SILENT has a bell on it. The ladder leads to the attic.",
        p.EmptyShelf(34, 57),
        p.EmptyShelf(152, 57),
        p.pointBoots(32, 83),
        p.pointBoots(61, 84),
        p.pointBoots(120, 96),
        p.pointBoots(150, 95),
        p.Bell(54, 137),
        p.Ladder(133, 131, link("Dusty attic", 7, 8, "attic", -24, 0))
    ),

    room(
        "Gadget shop",
        "foundry",
        { grate = true },
        "Three floors below the ember vault, the workbench holds a cube much bigger inside than outside. The ladder leads to the lift workshop.",
        p.Ladder(29, 64, link("Lift workshop", 2, 8, "workshop")),
        p.Gears(82, 59),
        p.Cube(145, 70),
        p.Desk(50, 114),
        p.Toolbox(134, 111),
        p.Rack(162, 112)
    ),
    room(
        "Inventor's den",
        "slate",
        {},
        "The inventors are trying to fold a garden into a lunch box. The lunch was last seen somewhere in the garden.",
        p.Blackboard(44, 61),
        p.Bench(148, 61),
        p.Chair(48, 119),
        p.Desk(89, 113),
        p.Cube(155, 126),
        p.Locker(120, 120)
    ),

    room(
        "Alchemy lab",
        "ivory",
        {},
        "Four benches share the instruments. The blackboard traces the history of a grain of sand. A hidden door leads to the potion vault.",
        p.Bench(39, 61),
        p.Bench(151, 61),
        p.Blackboard(95, 52),
        p.Bench(43, 112),
        p.Bench(150, 112),
        p.Books(96, 82, link("Potion vault", 5, 8, "potions"))
    ),
    room(
        "Potion vault",
        "slate",
        {},
        "Every drawer has its own lining. Most of the jars are labelled in six dimensions. One just says DO NOT SHAKE.",
        p.Samples(38, 62),
        p.Samples(151, 62),
        p.Samples(40, 117),
        p.Samples(151, 117),
        p.Vault(95, 98, link("Alchemy lab", 5, 7, "potions"))
    )
)

deck(
    "Star temple",
    "slate",
    nil,
    room(
        "Stone console",
        "grove",
        { console = 3, mirror = 3, rug = true },
        "Four stone faces and a tiny rotor. The third console sits at the centre of the ship in a room that could double as a lifeboat.",
        p.SacredStone(38, 65),
        p.Bamboo(153, 70),
        p.StoneBench(42, 107),
        p.Lantern(152, 113)
    ),
    room(
        "Star chamber",
        "sky",
        { console = 4 },
        "The lights follow the orbits of planets. The smaller console can steer by the stars or take you straight back to camp.",
        p.Planet(36, 65),
        p.Hologram(152, 70),
        p.Orrery(40, 128),
        p.Prism(154, 124)
    ),

    room(
        "Mirage hall",
        "sky",
        { scanner = true },
        "The walls borrow light from the world outside. Close one eye and you can almost see the edge of the projection.",
        p.Hologram(42, 74),
        p.Hologram(150, 74),
        p.Palm(94, 85, control("window", "Project outside")),
        p.StoneBench(35, 115),
        p.StoneBench(157, 115)
    ),
    room(
        "Star relay",
        "ivory",
        { console = 4, mirror = 12, rug = true },
        "A copy of the silver console. Turn the key here and the pilot at the main console will hear it click.",
        p.Gauge(35, 66),
        p.Terminal(156, 62),
        p.Stacks(45, 125),
        p.Lamp(152, 121)
    ),

    room(
        "Anchor hall",
        "foundry",
        { rug = true },
        "An unassuming black rod keeps this whole place attached to the little door outside. Gold at one end, white at the other.",
        p.Prism(31, 63),
        p.Gate(96, 73),
        p.Prism(157, 63),
        p.Gauge(40, 113),
        p.Vault(152, 110)
    ),
    room(
        "Tracker's den",
        "sky",
        {},
        "The clan can trace any object back to its source. That paper fan came from a tree on the hill above Snow Shrine.",
        p.Computer(41, 63),
        p.Files(151, 62),
        p.Lens(87, 90),
        p.Bench(140, 133),
        p.Lectern(45, 125)
    ),

    room(
        "Guksu kitchen",
        "cedar",
        {},
        "A bowl sealed here stays hot for a thousand years. The moon gate leads to the noodle pantry in the clan house.",
        p.Onggi(33, 64),
        p.Onggi(72, 64),
        p.Sink(112, 58),
        p.Gate(157, 67, link("Noodle pantry", 3, 8, "pantry")),
        p.Cauldron(36, 106),
        p.Stove(59, 107),
        p.Soban(136, 101),
        p.Bangseok(136, 118)
    ),
    room(
        "Rice wine cellar",
        "foundry",
        {},
        "The oldest jar bears a harvest date later than tomorrow. The newest has been ageing for six centuries.",
        p.Onggi(34, 65),
        p.Onggi(74, 65),
        p.Onggi(149, 64),
        p.Barrel(38, 96),
        p.Barrel(62, 97),
        p.Pitcher(93, 122),
        p.Onggi(151, 127),
        p.Barrel(33, 132)
    )
)

deck(
    "Pavilions",
    "ivory",
    nil,
    room(
        "Ink gallery",
        "ivory",
        { rug = true },
        "The paintings are hung in order of when the places were last visited. The sun in the mountain scene has moved again.",
        p.Easel(37, 62),
        p.Easel(96, 55),
        p.Easel(155, 62),
        p.Statue(40, 98),
        p.StoneBench(140, 112)
    ),
    room(
        "Bamboo house",
        "grove",
        { pond = "left" },
        "The windows collect morning light from a dozen different seasons. The bamboo has been trying to reach the next floor.",
        p.Bamboo(30, 71),
        p.Roses(157, 72),
        p.Fountain(95, 104),
        p.pointPottedPlant(47, 126),
        p.StoneBench(149, 137)
    ),

    room(
        "Shadow theatre",
        "sky",
        { rug = true },
        "The projector only runs when the reels turn in opposite directions. Tonight's feature is a twelve-hour sunset in three minutes.",
        p.Curtain(38, 54),
        p.Television(96, 53),
        p.Curtain(151, 54),
        p.Sofa(54, 87),
        p.Sofa(144, 87),
        p.Projector(33, 121)
    ),
    room(
        "Painter's den",
        "cedar",
        {},
        "The moon has been sitting for its portrait since breakfast. Please take care around the wet paint.",
        p.Easel(39, 62),
        p.Screen(150, 62),
        p.Echo(125, 91),
        p.Bangseok(48, 134),
        p.Seoan(48, 116),
        p.MoonJar(155, 134)
    ),

    room(
        "Training hall",
        "slate",
        { rug = true },
        "The floor can call up a pitch for any sport in the archives. Today it has picked billiards, much to the relief of the windows.",
        p.Dummy(35, 56),
        p.Dummy(69, 55),
        p.Dummy(157, 56),
        p.Billiards(113, 82),
        p.StoneBench(45, 116),
        p.Rope(149, 115)
    ),
    room(
        "Cart shed",
        "foundry",
        { grate = true },
        "Every cart comes with a spare wheel and an apology to the driver. The ramp at the back is for very small vehicles.",
        p.Cart(33, 64),
        p.EmptyCart(76, 93),
        p.Rack(150, 62),
        p.Cart(145, 127),
        p.Gears(37, 128)
    ),

    room(
        "Waterworks",
        "aqua",
        {},
        "The waterfall in the jungle, the hot tubs and the giant pool all share this filter. The goldfish have a separate line.",
        p.Drum(28, 59),
        p.Drum(61, 60),
        p.Drum(131, 60),
        p.Drum(162, 59),
        p.Well(37, 117),
        p.Fan(96, 87),
        p.Basin(149, 109)
    ),
    room(
        "Dusty attic",
        "cedar",
        {},
        "The roof has no outside. Somehow it still leaks. Down the ladder, the sandal closet is collecting the rain in a hat.",
        p.Crates(32, 56),
        p.Trunk(62, 57),
        p.Rack(150, 54),
        p.Rope(142, 92),
        p.Ladder(154, 128, link("Sandal closet", 5, 4, "attic", -24, 0)),
        p.Linen(53, 105),
        p.Chest(33, 126),
        p.Doghouse(93, 129)
    )
)

deck(
    "Gardens",
    "grove",
    nil,
    room(
        "Rainforest",
        "grove",
        { fish = true, pond = "left", weather = "rain" },
        "Goldfish swim around the broken steps of a stone temple. The rain is real. So are the muddy footprints in the lift.",
        p.RootTree(38, 64),
        p.Ruins(121, 64),
        p.Bamboo(164, 111),
        p.Monument(99, 99, control("trail", "Forest trail", "trail"))
    ),
    room(
        "Snow peaks",
        "grove",
        { weather = "snow" },
        "Beyond the gate are two hidden summits. Climb the terraces from the south and listen for the wind.",
        p.Pine(34, 73),
        p.SnowPine(152, 72),
        p.Gate(96, 95, control("trail", "Mountain trail", "trail")),
        p.Sign(47, 123),
        p.pointBoulderLarge(150, 125)
    ),

    room(
        "Rose garden",
        "grove",
        { weather = "petals" },
        "The stems grow in pairs. A quiet room near the bottom of the ship borrows its scent from here.",
        p.Roses(28, 62),
        p.Roses(57, 67),
        p.Fountain(96, 82),
        p.Roses(151, 63),
        p.Roses(151, 106),
        p.Roses(39, 112),
        p.StoneBench(62, 117)
    ),
    room(
        "Hidden forest",
        "grove",
        {},
        "A path winds past trees taller than the room. When the door closes, its hinges turn into bark.",
        p.Tree(33, 70),
        p.Pine(146, 71),
        p.RootTree(52, 103),
        p.Tree(158, 138),
        p.pointMossyLog(39, 134),
        p.pointNotchedStump(132, 138)
    ),

    room(
        "Blossom grove",
        "grove",
        { pond = "right", weather = "petals" },
        "A spring breeze runs through the flowering trees. The gardener has tied a tiny prayer to every branch.",
        p.Cherry(32, 69),
        p.Cherry(144, 64),
        p.Soban(61, 96),
        p.StoneBench(37, 116),
        p.Lamp(98, 60)
    ),
    room(
        "Frost grove",
        "sky",
        { weather = "snow" },
        "It snows here all year. The oldest tree remembers the hillside it was copied from.",
        p.SnowTree(35, 71),
        p.SnowPine(157, 71),
        p.BareTree(53, 110),
        p.SnowTree(146, 140),
        p.StoneBench(39, 136)
    ),

    room(
        "Butterfly garden",
        "grove",
        { weather = "butterflies" },
        "Hundreds of wings move the warm air. Walking in a straight line is surprisingly difficult when one lands on your nose.",
        p.Roses(37, 65),
        p.Butterflies(86, 68),
        p.Butterflies(148, 59),
        p.Roses(142, 94),
        p.Butterflies(43, 115),
        p.Butterflies(158, 119),
        p.pointPottedPlant(94, 48)
    ),
    room(
        "Storm hall",
        "aqua",
        { weather = "rain" },
        "One dial for thunder, one for rain and one for the scent of wet stone. A weather system of its own for every landscape.",
        p.Gauge(32, 67),
        p.Switches(153, 64),
        p.Fan(85, 101),
        p.AirTank(37, 128),
        p.Dish(144, 131)
    )
)

deck(
    "Vaults",
    "foundry",
    nil,
    room(
        "Annex hall",
        "foundry",
        { grate = true },
        "The dial opens the guest quarters and baths. Turn to 68 for the cedar store, 69 for the planet scrolls or 70 for the relic store.",
        p.Crates(40, 62),
        p.Terminal(96, 70, control("annexes", "Annex dial", "annex")),
        p.Crates(152, 62),
        p.Barrel(45, 97),
        p.Locker(39, 117),
        p.Chest(151, 112)
    ),
    room(
        "Echo vault",
        "ivory",
        {},
        "The spirit seed keeps its spare patterns here. Each pale copy looks perfect. The moon gate leads to the original patterns.",
        p.Echo(31, 68),
        p.Echo(67, 68),
        p.Echo(130, 68),
        p.Echo(163, 68),
        p.Echo(48, 122),
        p.Echo(97, 112),
        p.Gate(149, 122, link("Pattern vault", 10, 5, "echo"))
    ),

    room(
        "Disguise hall",
        "cedar",
        { shells = true },
        "The keeper carves a little model of each disguise you wear. Only the real door leads outside."
    ),
    room(
        "Lost and found",
        "ivory",
        { rug = true },
        "The fountain catches things that have slipped out of time. A ring of prisms keeps them safe until their minute comes round again.",
        p.Prism(34, 60),
        p.Prism(155, 60),
        p.Fountain(94, 94),
        p.Prism(40, 133),
        p.Prism(151, 133)
    ),

    room(
        "Lost hour",
        "sky",
        {},
        "The lens bends time around this room. Look closely. The last person to visit is still leaving.",
        p.Clock(33, 57),
        p.Lens(97, 77),
        p.Clock(155, 57),
        p.Prism(38, 109),
        p.Prism(150, 109)
    ),
    room(
        "Parade armour",
        "cedar",
        { rug = true },
        "The armour is ceremonial. The cabinet holds a parade helmet made entirely of lacquered paper.",
        p.Armour(37, 62),
        p.Armour(153, 62),
        p.BlueRobe(61, 118),
        p.RedRobe(129, 118),
        p.LockedChest(96, 92)
    ),

    room(
        "Vault relay",
        "foundry",
        { console = 4, grate = true, mirror = 13 },
        "Surrounded by spare parts and empty cases, this little silver plinth is quietly running a whole second set of flight instruments.",
        p.Crates(39, 50),
        p.Cell(155, 61),
        p.Terminal(42, 111),
        p.Barrel(152, 112)
    ),
    room(
        "Sealed vault",
        "slate",
        { lock = true },
        "Light all three lamps on the time seal to visit the relic store. The center gate will bring you back to this room.",
        p.Crate(27, 65),
        p.Crate(53, 69),
        p.Barrel(166, 60),
        p.Vault(143, 113),
        p.Drum(31, 132),
        p.Locker(64, 123)
    )
)

deck(
    "Clan records",
    "slate",
    nil,
    room(
        "Silver console",
        "ivory",
        { console = 2, mainDoors = true, mirror = 2, rug = true },
        "The silver console works even when the main deck is asleep. The gate leads to the ancestral shrine. The switches open the disguise den.",
        p.Locker(32, 55),
        p.Lamp(158, 57),
        p.Gate(38, 115, link("Ancestral shrine", 12, 5, "shrine", 24, 0)),
        p.Switches(156, 106, link("Disguise den", 11, 6, "disguise"))
    ),
    room(
        "Signal lanterns",
        "foundry",
        { grate = true, mirror = 11 },
        "A lantern for each instrument. Green means ready, amber means waiting, red means trouble. One amber lamp is waiting for itself.",
        p.Gauge(33, 62),
        p.Stacks(152, 61),
        p.Computer(55, 115),
        p.Terminal(97, 98, control("status", "Reality check")),
        p.Computer(140, 112)
    ),

    room(
        "Spirit engine",
        "slate",
        { grate = true },
        "Most of this machine works on translating what you meant into something the hanok understands. It does everything else in its spare time.",
        p.Mainframe(36, 62),
        p.Mainframe(95, 62),
        p.Mainframe(155, 62),
        p.Mainframe(41, 114),
        p.Palm(95, 90),
        p.Mainframe(150, 114)
    ),
    room(
        "Record hall",
        "ivory",
        {},
        "Behind each round wall lamp hides a little keyboard. Two taps bring up the clan records.",
        p.Files(40, 62),
        p.Files(150, 62),
        p.Terminal(72, 106, control("guide", "Read index")),
        p.Chair(70, 129),
        p.Computer(152, 128),
        p.Shelf(34, 105)
    ),

    room(
        "Pattern vault",
        "sky",
        {},
        "The lattice holds a pattern for each object the ship can make. The pale copies are kept one level above us.",
        p.Mainframe(39, 62),
        p.Mainframe(155, 62),
        p.Cube(94, 80),
        p.Terminal(43, 117),
        p.Gate(144, 114, link("Echo vault", 9, 2, "echo", -24, 0))
    ),
    room(
        "Travel logs",
        "slate",
        {},
        "The blue cylinders hold a record of every journey. The drawers are sorted by destination, departure and the exact shade of sky.",
        p.Drum(27, 59),
        p.Drum(60, 59),
        p.Drum(130, 59),
        p.Drum(163, 59),
        p.Files(46, 122),
        p.Terminal(90, 111),
        p.Files(147, 122)
    ),

    room(
        "Memory mirrors",
        "rose",
        { rug = true },
        "The mirrors can recall a face for the healer. They also remember the moment you first opened the door to the hanok.",
        p.Hologram(38, 67),
        p.Hologram(155, 68),
        p.Palm(93, 86),
        p.Files(44, 116),
        p.Files(149, 116)
    ),
    room(
        "Binding seals",
        "slate",
        { grate = true },
        "These seals hold each room in place. The wobbly line on the right is the mountain settling after a very heavy snowfall.",
        p.Aerial(35, 62),
        p.Aerial(156, 62),
        p.Gears(54, 119),
        p.Gauge(95, 96),
        p.Gears(140, 118)
    )
)

deck(
    "Archives",
    "cedar",
    "Scroll loft",
    room(
        "Scroll archives",
        "cedar",
        { rug = true },
        "Two ways up. Take the spiral stair on the right to the scroll loft. The brass ladder on the left leads to the scrolls of other worlds.",
        p.Bookcase(30, 64),
        p.Bookcase(58, 64),
        p.Spiral(151, 67, control("loft", "Up to scroll loft", "spiral")),
        p.Seoan(96, 84),
        p.OpenBook(138, 116),
        p.Ladder(39, 114, annex("Planet scrolls", 69, 22, 0))
    ),
    room(
        "Map studio",
        "cedar",
        {},
        "Earth, under Oceans, under Pacific, under Islands. The mapmaker has devoted an entire shelf to one fishing village.",
        p.Books(34, 56),
        p.Books(151, 56),
        p.Planet(97, 86),
        p.Desk(47, 111),
        p.Chair(74, 133),
        p.Books(146, 125),
        p.OpenBook(110, 128)
    ),

    room(
        "Moon clock",
        "sky",
        {},
        "Every hour the moon above the stand turns just enough to reveal a single footprint. Blink and you miss it.",
        p.Books(34, 55),
        p.Books(157, 55),
        p.Hologram(98, 60),
        p.Books(34, 105),
        p.Books(157, 105),
        p.Lectern(96, 88)
    ),
    room(
        "Pilot scrolls",
        "ivory",
        { rug = true },
        "Seventy-two rolls of instructions. The first explains how to open the second. A pilot card is tucked into the knot.",
        p.Bookcase(34, 62),
        p.Bookcase(152, 62),
        p.Scroll(45, 105),
        p.Seoan(96, 102, control("manual", "Pilot card")),
        p.Bookcase(151, 127),
        p.Bangseok(96, 124)
    ),

    room(
        "Scroll relay",
        "cedar",
        { console = 4, mirror = 14, rug = true },
        "A silver console in the reading room. The keeper of the scrolls has put felt under the handbrake to keep the noise down.",
        p.Books(34, 56),
        p.Shelf(158, 58),
        p.Lectern(43, 110),
        p.Lamp(150, 113)
    ),
    room(
        "Disguise den",
        "slate",
        {},
        "The disguise seal cracked when the Hidden Eddy fell. The keeper mended it with a tile from the hanok roof. Try the switches.",
        p.Switches(41, 65, control("skins", "Select disguise")),
        p.Screen(150, 64),
        p.Echo(42, 124),
        p.Palm(97, 99),
        p.Gate(151, 128, link("Silver console", 10, 1, "disguise"))
    ),

    room(
        "Mind shrine",
        "rose",
        { rug = true },
        "A handprint in warm metal. For a second the ship knows just which room you are thinking of.",
        p.Prism(34, 65),
        p.Prism(158, 65),
        p.Palm(96, 82, control("guide", "Think of a room")),
        p.Beam(50, 113),
        p.Beam(144, 113)
    ),
    room(
        "Ink workshop",
        "cedar",
        {},
        "The scribes grind pine soot into ink here. A single brushstroke can make a wave roll right off the paper.",
        p.Scroll(37, 63),
        p.Bookcase(154, 60),
        p.Seoan(51, 112),
        p.Bangseok(51, 134),
        p.Basin(122, 102),
        p.MoonJar(152, 120),
        p.Lamp(111, 134)
    )
)

deck(
    "Sun shrine",
    "sky",
    nil,
    room(
        "Solar forge",
        "foundry",
        { grate = true },
        "Light from the captive sun climbs the Sky pagoda. The great bronze drums pass its power from floor to floor.",
        p.Stacks(33, 64),
        p.Beam(95, 82),
        p.Stacks(155, 64),
        p.Gauge(40, 112),
        p.Gears(144, 112)
    ),
    room(
        "Cinder well",
        "slate",
        { grate = true },
        "The remains of a journey fall down this shaft like sparks. They go on falling long after the ship has stopped.",
        p.Fan(37, 62),
        p.Fan(152, 62),
        p.Beam(98, 107),
        p.Drum(45, 129),
        p.Drum(145, 129)
    ),

    room(
        "Still shrine",
        "rose",
        { rug = true, secret = true, weather = "petals" },
        "Quiet at last. The air smells of roses, the floor lets go of your feet, and even the instruments upstairs cannot find this place.",
        p.Roses(35, 67),
        p.Roses(150, 67),
        p.Roses(151, 112),
        p.Roses(38, 112)
    ),
    room(
        "Shrine relay",
        "slate",
        { console = 4, grate = true, mirror = 15 },
        "You can feel the shrine bell through the soles of your feet. This little console can still take the whole hanok home.",
        p.Cell(35, 62),
        p.Prism(156, 62),
        p.Gauge(42, 125),
        p.Switches(159, 123)
    ),

    room(
        "Ancestral shrine",
        "sky",
        { mirror = 4, rug = true, weather = "stars" },
        "All paths meet here under an impossible open sky. The bell calls the clan home. The gate beside it leads to the silver console.",
        p.Bell(36, 68, control("bell", "Ring shrine bell")),
        p.Eye(97, 85),
        p.Palm(153, 66),
        p.Gate(42, 117, link("Silver console", 10, 1, "shrine", 24, 0)),
        p.SacredStone(146, 117)
    ),
    room(
        "Star cradle",
        "sky",
        { weather = "stars" },
        "At the foot of the Sky pagoda, gold rings keep a fragment of a star in balance. The rest of the hanok hangs above it.",
        p.Prism(39, 65),
        p.Prism(154, 65),
        p.Orrery(96, 99),
        p.Prism(40, 127),
        p.Prism(153, 127)
    ),

    room(
        "Rift catcher",
        "foundry",
        { grate = true },
        "These dishes draw power from the edge of a rift. Their cables run down to the heart, then all the way up to the pilot.",
        p.Dish(33, 60),
        p.Aerial(95, 71),
        p.Dish(152, 60),
        p.Stacks(40, 112),
        p.Terminal(145, 109)
    ),
    room(
        "Dragon heart",
        "sky",
        { weather = "stars" },
        "Stand very still. Beneath the hum of the engines is a second, slower rhythm. For a moment it matches yours.",
        p.SacredStone(37, 65),
        p.SacredStone(157, 65),
        p.Prism(96, 100),
        p.LampOrb(63, 116),
        p.LampOrb(126, 116),
        p.Beam(96, 131)
    )
)

-- Suite trim uses the original room numbers as its seed.
local finishes = { "cedar", "foundry", "rose", "slate", "ivory" }
local function quarters(count, name, bay, note, ...)
    for i = 1, count do
        local rng = love.math.newRandomGenerator(#annexes + 37)
        local finish = bay == 4 and "aqua" or finishes[rng:random(#finishes)]
        local features = { origin = { 3, bay }, ondol = bay ~= 4 }
        annexes[#annexes + 1] = room(name .. " " .. i, finish, features, note:format(i), ...)
    end
end

quarters(
    18,
    "Master suite",
    3,
    "A private bath, a warm quilt and a chest that never runs out of clean sheets. This key is stamped %d of 18.",
    p.RedBed(39, 81),
    p.Lamp(67, 62),
    p.Screen(149, 58),
    p.Spa(142, 105),
    p.Bandaji(45, 125)
)
quarters(
    36,
    "Guest room",
    2,
    "Fresh bedding for a visiting ninja. The morning bell is set to the sleeper's own time.",
    p.BlueBed(39, 81),
    p.Lamp(66, 65),
    p.Bandaji(147, 69),
    p.Soban(133, 111),
    p.Bangseok(133, 128),
    p.MoonJar(36, 126)
)
quarters(
    13,
    "Bath",
    4,
    "Water and towels are provided. For the swimming pool look for Bath 14 in the healing hall.",
    p.Spa(40, 72),
    p.Sink(149, 66),
    p.Screen(136, 107),
    p.WaterTray(59, 118)
)

-- The two stores flank the library on the annex stairs.
annexes[68] = room(
    "Cedar store",
    "cedar",
    {},
    "Cedar chests full of rope, travel blankets and enough rice for a long winter. The east stair leads to the planet scrolls.",
    p.Crates(39, 57),
    p.Rope(59, 87),
    p.Barrel(36, 115),
    p.Linen(152, 59),
    p.Chest(137, 89),
    p.pointSupplySack(154, 116)
)
annexes[69] = { name = "Planet scrolls", library = true, origin = { 11, 1 } }
annexes[70] = room(
    "Relic store",
    "rose",
    {},
    "The masks and old festival robes are put away until the next full moon. The west stair leads to the planet scrolls.",
    p.Statue(38, 63),
    p.MoonJar(56, 103),
    p.Lamp(29, 120),
    p.RedRobe(149, 67),
    p.Bandaji(147, 115)
)

return { decks = decks, annexes = annexes, mirrors = mirrors }
