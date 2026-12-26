# Joseon buildings, rooms and props · 조선

Historical-drama (sageuk 사극) scenery on a **16 × 16 px** grid, drawn to sit beside [Ninja Adventure by Pixel-boy and AAA](https://pixel-boy.itch.io/ninja-adventure-asset-pack) and the [Giwa houses](../giwa/README.md). See the [side-by-side](../../reference/joseon/pack-comparison.png) and [in-game overview](../../reference/joseon/in-game-overview.png), and the newer [town and landmark buildings](../../reference/joseon/buildings-overview.png). Weapons, clothing and items are in [art/sprites/joseon](../../sprites/joseon/README.md).

Every sheet uses the [64-color Apollo + Joseon palette](../../apollo-joseon-64.gpl) and has an Aseprite source with a named slice for each piece. The names below are the slice names. Cells are **one-based**: `c5r1` means column 5, row 1. Sizes are in tiles; pieces without a size are 1 × 1.

## Buildings and rooms

[joseon-exteriors.png](joseon-exteriors.png) is `tiles.joseonExteriors`. Add 13 to the source row to open the door without moving the building. [joseon-rooms.png](joseon-rooms.png) is `tiles.joseonRooms`; each room is **9 × 7** with its entrance in column 5 on the south wall, and local pixel (72, 91) is a clear spot just inside.

| Building | Size | Closed | Open | Door column | Interior | Room origin |
| --- | --- | --- | --- | --- | --- | --- |
| Palace hall 正宮 | 8 × 6 | `c1r1` | `c1r14` | 4–5 | Throne hall | `c1r1` |
| Fortress gate 大門 | 7 × 6 | `c9r1` | `c9r14` | 4 | | |
| Dongheon 동헌 · magistrate’s office | 7 × 4 | `c1r7` | `c1r20` | 4 | Magistrate’s hall | `c10r1` |
| Temple hall 법당 | 7 × 4 | `c8r7` | `c8r20` | 4 | Buddha hall | `c19r1` |
| Yakbang 약방 · apothecary | | Giwa soft sheet | | | Apothecary | `c1r8` |
| Seodang 서당 · village school | 4 × 3 | `c11r11` | `c11r24` | 2 | Schoolroom | `c10r8` |
| Jumak 주막 · tavern | | Giwa soft sheet | | | Tavern | `c19r8` |
| Daejanggan 대장간 · smithy | 5 × 3 | `c1r11` | `c1r24` | 3 | Smithy | `c1r15` |
| Oksa 옥사 · jail | 5 × 3 | `c6r11` | `c6r24` | 3 | Jail | `c10r15` |
| Gibang 기방 · music house | | [Town sheet](#town-buildings) | | | Music room | `c19r15` |

- For an empty room, hide every layer above **Wall panels** in [joseon-rooms.aseprite](joseon-rooms.aseprite). Hide **Signs** in [joseon-exteriors.aseprite](joseon-exteriors.aseprite) to remove plaques and signposts.
- Join the fortress wall to either side of the gate with their bottom edges aligned: the gate’s lower three rows match `fortress-mid` (`c15r7`, 2 × 3). Finish with `fortress-left` (`c15r10`) and `fortress-right` (`c16r10`), each 1 × 3. Repeat `fortress-vertical` (`c15r13`) downwards and end it with `fortress-vertical-end` (`c16r13`).
- `stone-stair` (`c16r2`, 1 × 2) and `war-banner` (`c16r4`, 1 × 3) fill the spare column.
- The sheets supply artwork only. Set barriers, room transitions and draw order on the map. Doors are two static poses.

## Town buildings

[joseon-town.png](joseon-town.png) is `tiles.joseonTown`. Add 26 to the source row to open the door without moving the building.

| Building | Slice | Size | Closed | Open | Door column |
| --- | --- | --- | --- | --- | --- |
| Gibang 기방 · music house | `gibang` | 7 × 4 | `c1r16` | `c1r42` | 4 |
| Seowon 서원 · Confucian academy | `academy` | 8 × 5 | `c1r11` | `c1r37` | 4 |
| Yeokcham 역참 · post station and stables | `post-station` | 8 × 3 | `c1r24` | `c1r50` | 2 |
| Changgo 창고 · raised granary | `granary` | 5 × 4 | `c1r20` | `c1r46` | 3 |
| Mogyoktang 목욕탕 · bathhouse | `bathhouse` | 5 × 4 | `c6r20` | `c6r46` | 3 |
| Jongmyo 종묘 · royal ancestral shrine | `ancestral-shrine` | 10 × 5 | `c1r6` | `c1r32` | 5–6 |
| Jongi-bang 종이방 · paper mill | `paper-mill` | 6 × 3 | `c9r24` | `c9r50` | 2 |
| Yangjojang 양조장 · brewery | `brewery` | 6 × 3 | `c11r6` | `c11r32` | 3 |
| Yeomsaek 염색 · dye yard | `dye-yard` | 7 × 4 | `c9r11` | `c9r37` | 2 |
| Seokbinggo 석빙고 · stone ice house | `ice-house` | 6 × 4 | `c11r20` | `c11r46` | 3–4 |
| Amja 암자 · mountain hermitage | `hermitage` | 5 × 5 | `c10r1` | `c10r27` | 2–3 |
| Heungga 흉가 · haunted house | `haunted-house` | 7 × 4 | `c8r16` | `c8r42` | 4 |
| Sanchae 산채 · bandit hideout | `bandit-hideout` | 9 × 5 | `c1r1` | `c1r27` | 5 |

Each open slice ends in `-open`.

## Landmarks

[joseon-landmarks.png](joseon-landmarks.png) is `tiles.joseonLandmarks`. Each has one pose.

| Landmark | Slice | Size | Cell |
| --- | --- | --- | --- |
| Gyeonghoeru-style lakeside pavilion 누각 | `banquet-pavilion` | 8 × 6 | `c1r1` |
| Neung 능 · royal tomb | `royal-tomb` | 8 × 6 | `c9r1` |
| Geobukseon 거북선 · turtle ship | `turtle-ship` | 9 × 6 | `c1r7` |
| Hongyegyo 홍예교 · arched bridge | `arched-bridge` | 7 × 4 | `c10r7` |
| Naru 나루 · ferry dock | `ferry-dock` | 8 × 5 | `c1r13` |
| Jonggak 종각 · bell pavilion | `bell-pavilion` | 4 × 5 | `c9r13` |
| Gwancheondae 관천대 · observatory | `observatory` | 4 × 4 | `c13r13` |
| Sijeon 시전 · market shops | `market-row` | 9 × 4 | `c1r18` |
| Seonghwangdang 성황당 · village spirit shrine | `spirit-shrine` | 6 × 4 | `c10r18` |
| Deunggama 등가마 · climbing kiln | `climbing-kiln` | 8 × 4 | `c1r22` |

- Both sheets have the layers **Base**, **Walls**, **Doors**, **Roof** and **Details**. Signs, lanterns, steam and other extras are on **Details**.
- The dock and turtle ship have transparent surroundings with a few ripples, so place them on water. The bridge and lakeside pavilion include their own water.

## Outdoor props

[joseon-props.png](joseon-props.png) is `tiles.joseonProps`.

| Rows | Slice and upper-left cell |
| --- | --- |
| 1–3 | jangseung-male `c1r1` 1×3, jangseung-female `c2r1` 1×3, sotdae `c3r1` 1×3, hongsalmun `c4r1` 3×3, banner-red `c7r1` 1×3, banner-blue `c8r1` 1×3, sinmungo `c9r1` 2×3, bongsu `c11r1` 2×3, lantern-post `c13r1` 1×3, pagoda `c14r1` 2×3, dol-hareubang `c16r1` 1×3 |
| 4–5 | gama `c1r4` 3×2, hwacha `c4r4` 2×2, chongtong `c6r4` 2×2, hyeongteul `c8r4` 2×2, notice-board `c10r4` 2×2, jige `c12r4` 2×2, haetae `c14r4` 2×2, archery-target `c16r4` 1×2 |
| 6–7 | stall-cloth `c1r6` 3×2, stall-pottery `c4r6` 3×2, stall-produce `c7r6` 3×2, pyeongsang `c10r6` 3×2, rice-sacks `c13r6` 2×2, straw-stack `c15r6` 2×2 |
| 8–9 | stele `c1r8` 2×2, stone-lantern `c3r8` 1×2, angbuilgu `c4r8` 1×2, cheugugi `c5r8` 1×2, chicken-coop `c6r8`, maetdol `c6r9`, water-bucket `c7r8`, jeolgu `c7r9`, weapon-rack `c8r8` 3×2, doltap `c11r8` 1×2, hwaro `c12r8` 1×2, training-dummy `c13r8` 1×2, kimchi-hut `c14r8` 2×2, tavern-lantern `c16r8` 1×2 |
| 10–11 | tree-pine `c1r10` 2×2, tree-persimmon `c3r10` 2×2, tree-ginkgo `c5r10` 2×2, tree-maple `c7r10` 2×2, tree-willow `c9r10` 2×2, tree-plum `c11r10` 2×2, bamboo `c13r10` 2×2, tree-dangsan `c15r10` 2×2 |
| 12–13 | gate-closed `c1r12` 2×2, gate-open `c3r12` 2×2, wattle-left `c5r12` 1×2, wattle-mid `c6r12` 1×2, wattle-right `c7r12` 1×2, doldam-left `c8r12` 1×2, doldam-mid `c9r12` 1×2, doldam-right `c10r12` 1×2, footbridge `c11r12` 3×2, rice-young `c14r12`, chili-plant `c14r13`, rice-ripe `c15r12`, lotus-pads `c15r13`, cabbage `c16r12`, lotus-flower `c16r13` |
| 14 | chili-mat `c1r14`, firewood `c2r14`, cauldron `c3r14`, stone-step `c4r14`, broom `c5r14`, chicken `c6r14`, grain-basket `c7r14`, radishes `c8r14`, hive `c9r14`, trough `c10r14`, lantern-small `c11r14`, lantern-lotus `c12r14`, drying-rack `c13r14`, stepping-stone `c14r14`, flower-pot `c15r14`, winnow `c16r14` |

Put any number of `wattle-mid` or `doldam-mid` pieces between their left and right ends. The gates stand in a gap two tiles wide.

## Furniture and wall panels

[joseon-furniture.png](joseon-furniture.png) is `tiles.joseonFurniture`. The wall panels share the profile of the Giwa [room kit](../giwa/README.md#furnish-a-custom-room), so both sets fit the same frame.

| Rows | Slice and upper-left cell |
| --- | --- |
| 1–3 | irworobongdo `c1r1` 4×3, throne `c5r1` 3×3, palace-column `c8r1` 1×3, yakjang `c9r1` 3×3, altar `c12r1` 3×3, bell `c15r1` 2×3 |
| 4–5 | magistrate-desk `c1r4` 3×2, tiger-chair `c4r4` 2×2, jail-bars-left `c6r4` 1×2, jail-door `c7r4` 1×2, jail-bars-right `c8r4` 1×2, armor-stand `c9r4` 1×2, weapon-shelf `c10r4` 2×2, forge `c12r4` 2×2, anvil `c14r4` 1×2, bellows `c15r4` 2×2 |
| 6–7 | calligraphy-screen `c1r6` 3×2, najeon-wardrobe `c4r6` 2×2, gyeongdae `c6r6` 1×2, baduk-board `c7r6` 2×2, jesa-table `c9r6` 3×2, candlestand `c12r6` 1×2, royal-fan `c13r6` 1×2, jumak-counter `c14r6` 3×2 |
| 8–9 | gamasot `c1r8` 2×2, soban-stack `c3r8` 1×2, makgeolli-jar `c4r8` 1×2, yakyeon `c5r8` 2×1, hanging-herbs `c5r9` 2×1, yaktanggi `c7r8` 1×2, teacher-desk `c8r8` 2×1, student-desk `c8r9` 2×1, moktak-large `c10r8` 2×1, cangue `c10r9` 2×1, straw-bale `c12r8` 2×1, herb-shelf `c12r9` 2×1, smith-tools `c14r8` 2×1, padded-bench `c14r9` 2×1, gat-shelf `c16r8`, incense-burner `c16r9` |
| 10–11 | wall-lattice `c1r10` 2×2, wall-plain `c3r10` 1×2, wall-red-door `c4r10` 2×2, wall-lotus `c6r10` 2×2, wall-stone `c8r10` 1×2, wall-barred `c9r10` 1×2, wall-torch `c10r10` 1×2, plaque `c11r10` 2×1, mask-rack `c11r11` 2×1, wall-curtain `c13r10` 2×2, landscape-scroll `c15r10` 1×2, taegeuk-banner `c16r10` 1×2 |
| 12–13 | floor-brick `c1r12`, straw-bed `c1r13`, floor-carpet `c2r12`, shackles `c2r13`, floor-paving `c3r12`, moktak `c3r13`, floor-dungeon `c4r12`, water-bowl `c4r13`, floor-earth `c5r12`, stool `c5r13`, royal-carpet `c6r12` 3×2, tiger-rug `c9r12` 3×2, hanbok-rack `c12r12` 2×2, standing-drum `c14r12` 2×2, flower-vase `c16r12` 1×2 |
| 14 | cushion-royal `c1r14`, cushion-grey `c2r14`, janggi-board `c3r14`, herb-scale `c4r14`, gayageum `c5r14` 2×1, janggu `c7r14`, soban-drinks `c8r14`, soban-food `c9r14`, herb-packets `c10r14`, brass-bowl `c11r14`, hat-case `c12r14`, brazier `c13r14`, pillow `c14r14`, brush-jar `c15r14`, brazier-pot `c16r14` |

Put any number of `jail-bars-left` and `jail-bars-right` pieces around one `jail-door`.

## What is historical and what is drama

| Piece | Basis |
| --- | --- |
| `irworobongdo`, `throne` | The [Sun, Moon and Five Peaks screen](https://en.wikipedia.org/wiki/Irworobongdo) stood behind the king’s throne: a white moon, a red sun, five peaks, two waterfalls and red-trunked pines. |
| `yakjang` | [Medicine chests](https://encykorea.aks.ac.kr/Article/E0035296) usually had 50–70 drawers. This one has 56. |
| `hwacha`, `chongtong` | The [hwacha](https://en.wikipedia.org/wiki/Hwacha) launched up to 100 singijeon rockets; the [chongtong](https://en.wikipedia.org/wiki/Chongtong) was the standard bronze cannon. |
| `cheugugi`, `angbuilgu` | The [rain gauge](https://en.wikipedia.org/wiki/Cheugugi) and bowl-shaped sundial both date from King Sejong’s reign. |
| `jangseung`, `sotdae`, `hongsalmun` | [Village guardians](https://en.wikipedia.org/wiki/Jangseung), [bird poles](https://en.wikipedia.org/wiki/Sotdae) and the roofless [red arrow gate](https://en.wikipedia.org/wiki/Hongsalmun) that marks royal tombs, shrines and Confucian schools. |
| `fortress-gate` | A stone arch under a wooden pavilion, after [Hwaseong Fortress](https://en.wikipedia.org/wiki/Hwaseong_Fortress). |
| `gibang`, `bathhouse`, `haunted-house`, `bandit-hideout` | Drama staging rather than copies of real buildings. |
| `ancestral-shrine` | Jongmyo’s main hall is a very long, plain gabled hall on a stone terrace. This one is far shorter. |
| `ice-house` | A half-buried granite vault under a grass mound with chimney vents, after the [Gyeongju Seokbinggo](https://en.wikipedia.org/wiki/Gyeongju_Seokbinggo). |
| `observatory` | The palace [Gwancheondae](https://www.ktriptips.com/eng/tourspot/4241722) was a stone platform for a small instrument. The large armillary sphere is a simplification. |
| `bell-pavilion` | [Bosingak’s](https://en.wikipedia.org/wiki/Bosingak) bell opened and closed Seoul’s gates each day. |
| `royal-tomb` | A curved wall on three sides, stone sheep and tigers, a stone table, a lantern and officials, as at the [royal tombs](https://en.wikipedia.org/wiki/Royal_Tombs_of_the_Joseon_Dynasty). |
| `climbing-kiln` | Linked chambers climb a slope so each heats the next, as in other [dragon kilns](https://en.wikipedia.org/wiki/Dragon_kiln). |
| `paper-mill` | [Hanji](https://en.wikipedia.org/wiki/Korean_paper) sheets were formed in a vat and dried on boards. |
| `turtle-ship` | Dragon head, spiked roof, gun ports and oars follow descriptions of the [geobukseon](https://en.wikipedia.org/wiki/Turtle_ship). Whether the roof was iron-plated is disputed. |
| `dol-hareubang` | [Stone grandfathers](https://en.wikipedia.org/wiki/Dol_hareubang) belong to Jeju Island. |
| `hyeongteul` | A flogging bench is standard in courtroom dramas. The heaviest paddle, the [gonjang](https://encykorea.aks.ac.kr/Article/E0004169), was mainly for military offenses. |
| `tiger-chair`, `tiger-rug`, `notice-board` | Drama staging. The magistrate’s room of a real dongheon was plainer. |

Writing on the plaques is simplified to fit the grid. 正宮 (main palace) and 大門 (great gate) are generic labels, not the names of real buildings. The jail sign is Hangul 옥. The town signs are 花 (flower), 書院 (academy), 倉 (storehouse), 湯 (hot bath) and 酒 (liquor), and the lakeside pavilion’s is 月樓 (moon pavilion). The calligraphy screen, shop signs and carved posts carry decorative strokes, not readable text.
