# Joseon weapons, clothing and items · 조선

Icons for the [Joseon scenery](../../tiles/joseon/README.md), using the cell sizes, outline and light direction of [Ninja Adventure by Pixel-boy and AAA](https://pixel-boy.itch.io/ninja-adventure-asset-pack) and the [64-color Apollo + Joseon palette](../../apollo-joseon-64.gpl). See the [side-by-side](../../reference/joseon/pack-comparison.png).

Each sheet has an Aseprite source with a named slice for each cell. Cells are **one-based** and measured in that sheet’s own cell size, so `c2r1` on the weapon sheet starts at pixel (16, 0).

| Sheet | Art key | Cell |
| --- | --- | --- |
| [joseon-weapons.png](joseon-weapons.png) | `GArt["joseon-weapons"]` | 16 × 24 |
| [joseon-equipment.png](joseon-equipment.png) | `GArt["joseon-equipment"]` | 24 × 24 |
| [joseon-items.png](joseon-items.png) | `GArt["joseon-items"]` | 16 × 16 |

The images are loaded but no weapon, item or shop uses them yet.

## Weapons

Slices ending in `-hand` point down and leave out the grip, for drawing at a character’s hand.

| Rows | Slice and upper-left cell |
| --- | --- |
| 1 | hwando `c1r1`, ssangsudo `c2r1`, saingeom `c3r1`, eunjangdo `c4r1`, woldo `c5r1`, hyeopdo `c6r1`, dangpa `c7r1`, jangchang `c8r1`, gichang `c9r1`, nangseon `c10r1`, pyeongon `c11r1`, yukmo-bangmangi `c12r1` |
| 2 | hwando-hand `c1r2`, ssangsudo-hand `c2r2`, saingeom-hand `c3r2`, eunjangdo-hand `c4r2`, woldo-hand `c5r2`, hyeopdo-hand `c6r2`, dangpa-hand `c7r2`, jangchang-hand `c8r2`, gichang-hand `c9r2`, nangseon-hand `c10r2`, pyeongon-hand `c11r2`, yukmo-bangmangi-hand `c12r2` |
| 3 | gakgung `c1r3`, arrow `c2r3`, tonga `c3r3`, jochong `c4r3`, seungja-chongtong `c5r3`, singijeon `c6r3`, deungpae `c7r3`, bigyeokjincheolloe `c8r3`, nat `c9r3`, dokkaebi-club `c10r3`, fan-open `c11r3`, gonbong `c12r3` |
| 4 | gakgung-drawn `c1r4`, fire-arrow `c2r4`, pyeonjeon `c3r4`, jochong-hand `c4r4`, seungja-chongtong-hand `c5r4`, singijeon-lit `c6r4`, dokkaebi-shield `c7r4`, bigyeokjincheolloe-lit `c8r4`, nat-hand `c9r4`, dokkaebi-club-hand `c10r4`, fan-closed `c11r4`, gonbong-hand `c12r4` |

| Weapon | Notes |
| --- | --- |
| `hwando` 환도, `ssangsudo` 쌍수도 | The [curved service sword](https://en.wikipedia.org/wiki/Korean_sword), named for the ring on its scabbard, and the two-handed sword. |
| `saingeom` 사인검 | Straight ceremonial sword inlaid with stars to ward off evil. |
| `eunjangdo` 은장도 | Small silver ornamental knife. |
| `woldo` 월도, `hyeopdo` 협도, `dangpa` 당파, `jangchang` 장창, `gichang` 기창, `nangseon` 낭선, `pyeongon` 편곤 | Polearms and the flail from the [Muyedobotongji](https://en.wikipedia.org/wiki/Muyedobotongji), the 1790 martial arts manual. The nangseon is a spear that keeps its branches. |
| `yukmo-bangmangi` 육모방망이 | Six-sided club carried by constables. |
| `gakgung` 각궁, `tonga` 통아, `pyeonjeon` 편전 | The [horn bow](https://en.wikipedia.org/wiki/Gakgung) is C-shaped, and its short pyeonjeon arrows were shot through a split tube. |
| `jochong` 조총, `seungja-chongtong` 승자총통, `singijeon` 신기전, `bigyeokjincheolloe` 비격진천뢰 | Matchlock, [hand cannon](https://en.wikipedia.org/wiki/Chongtong), [rocket arrow](https://en.wikipedia.org/wiki/Singijeon) and delayed-fuse shell. |
| `dokkaebi-club` 도깨비방망이 | Folklore. |

## Clothing and carried goods

| Rows | Slice and upper-left cell |
| --- | --- |
| 1 · hats | heungnip `c1r1`, jurip `c2r1`, satgat `c3r1`, paeraengi `c4r1`, samo `c5r1`, ikseongwan `c6r1`, jeongjagwan `c7r1`, jeonrip `c8r1`, tugu `c9r1`, jokduri `c10r1` |
| 2 · clothes | gonryongpo `c1r2`, dallyeong `c2r2`, dopo `c3r2`, cheollik `c4r2`, dujeonggap `c5r2`, pojol-uniform `c6r2`, hanbok-yellow-red `c7r2`, jeogori-baji `c8r2`, jangot `c9r2`, wedding-hanbok `c10r2` |
| 3 · accessories | jipsin `c1r3`, mokhwa `c2r3`, danghye `c3r3`, norigae `c4r3`, binyeo `c5r3`, daenggi `c6r3`, hopae `c7r3`, gakdae `c8r3`, mapae `c9r3`, oksae `c10r3` |
| 4 · gear | hwando-scabbard `c1r4`, gakgung-quiver `c2r4`, woldo `c3r4`, jochong `c4r4`, yangban-mask `c5r4`, gaksi-mask `c6r4`, bangpae-kite `c7r4`, janggu `c8r4`, gayageum `c9r4`, cheongsachorong `c10r4` |

Hats show rank. The black [gat](https://en.wikipedia.org/wiki/Gat_(hat)) (`heungnip`) is for gentlemen, the red `jurip` for military officers, the split-bamboo `paeraengi` for commoners, the winged `samo` for officials and the `ikseongwan` for the king, who wears the red dragon robe (`gonryongpo`). `dujeonggap` is [brigandine armor](https://en.wikipedia.org/wiki/Korean_armour). `mapae` is the horse token of a secret royal inspector.

## Food, medicine and household items

| Rows | Slice and upper-left cell |
| --- | --- |
| 1 · dishes | rice `c1r1`, tteokguk `c2r1`, kimchi `c3r1`, songpyeon `c4r1`, yakgwa `c5r1`, gotgam `c6r1`, jeon `c7r1`, gulbi `c8r1`, sanjeok `c9r1`, makgeolli `c10r1`, soju `c11r1`, ginseng `c12r1` |
| 2 · produce | persimmon `c1r2`, pear `c2r2`, chestnut `c3r2`, jujube `c4r2`, chili `c5r2`, garlic `c6r2`, radish `c7r2`, tofu `c8r2`, sirutteok `c9r2`, ttukbaegi `c10r2`, teacup `c11r2`, honey `c12r2` |
| 3 · medicine, money | cheopyak `c1r3`, tangyak `c2r3`, needle-case `c3r3`, bujeok `c4r3`, mortar `c5r3`, yeopjeon `c6r3`, yeopjeon-string `c7r3`, silver `c8r3`, bokjumeoni `c9r3`, key `c10r3`, letter `c11r3`, brush `c12r3` |
| 4 · study, ceramics | inkstick `c1r4`, inkstone `c2r4`, book `c3r4`, gyoji `c4r4`, celadon-bottle `c5r4`, taegeuk-fan `c6r4`, celadon-maebyeong `c7r4`, moon-jar `c8r4`, incense-burner `c9r4`, candlestick `c10r4`, pipe `c11r4`, silk `c12r4` |
| 5 · games, music, tools | yut `c1r5`, jegi `c2r5`, top `c3r5`, baduk-bowl `c4r5`, janggi-piece `c5r5`, danso `c6r5`, buk `c7r5`, kkwaenggwari `c8r5`, gourd `c9r5`, rope `c10r5`, torch `c11r5`, straw-eggs `c12r5` |

Chilies reached Korea only around the time of the 1592–98 Imjin War. For an earlier setting, leave out `chili` and the red `kimchi` here, and `chili-mat` and `chili-plant` on the prop sheet.
