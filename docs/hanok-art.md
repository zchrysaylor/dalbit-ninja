# Hanok art references

The flying house borrows its domestic details from a Joseon scholar’s home. The glowing door, moving star globe and flight controls belong to Dalbit Ninja. All new pixels were drawn in Aseprite with the [local Apollo palette](../art/apollo.gpl), also listed on [Lospec](https://lospec.com/palette-list/apollo). The collection images served as visual references only.

| In the game | Design references |
| --- | --- |
| Giwa Hanok (기와집) | The shallow roof sweep, exposed timbers, raised porch and paper doors follow [Yeoyudang](https://commons.wikimedia.org/wiki/File:Yeoyudang2.jpg). See also the Korea Heritage Service on [Hahoe and Yangdong](https://english.khs.go.kr/cop/bbs/selectBoardArticle.do?ctgryLrcls=CTGRY209&nttId=58003&bbsId=BBSMSTR_1205&uniq=0&mn=EN_03_01) and the National Folk Museum on [roof tiles](https://folkency.nfm.go.kr/en/topic/detail/8265) and [changho](https://folkency.nfm.go.kr/en/topic/detail/8537). |
| Main hall and console | The hall has joined [maru (마루) floorboards](https://folkency.nfm.go.kr/en/topic/detail/8320). The ring assembly and cross-shaped base come from the National Museum of Korea’s [wooden honcheonui (혼천의)](https://www.emuseum.go.kr/detail?relicId=PS0100100101601003500000). The National Palace Museum’s [Science Culture gallery](https://www.gogung.go.kr/gogung/main/contents.do?menuNo=800049) gives the court astronomy context. |
| Sarangbang (사랑방) | The [British Museum’s reconstructed room](https://commons.wikimedia.org/wiki/File:British_Museum_-_Room_67_(21774246364).jpg) informed the low desk and cushions. The [soban (소반)](https://folkency.nfm.go.kr/en/topic/detail/7768) carries small cups inspired by a [Smithsonian bronze bowl](https://www.si.edu/object/bowl:fsg_F1917.303). The stand by the window holds a [white porcelain moon jar](https://www.metmuseum.org/art/collection/search/45432). |
| Living quarters | The [bandaji (반닫이)](https://folkency.nfm.go.kr/en/topic/detail/8356) has a hinged front and folded quilts. The peonies, bird and green silk borders draw on the National Folk Museum’s [eight-panel flower-and-bird screen](https://www.emuseum.go.kr/detail?relicId=PS0100200100107895500000). |
| Robe hall and lofts | The gat silhouette comes from Kim Hong-do’s [Dancing Child](https://www.emuseum.go.kr/detail?relicId=PS0100100100100650400024). The loft displays [Hahoe masks](https://folkency.nfm.go.kr/en/topic/detail/1438) with [carved expressions](https://commons.wikimedia.org/wiki/File:Korean_mask-Hahoe_mask-02.jpg) over [patterned rush mats](https://commons.wikimedia.org/wiki/File:Hwamunseok.jpg). |
| Foxfire Gate | The red posts and open rails follow the [hongsalmun at Naganeupseong](https://commons.wikimedia.org/wiki/File:Hongsalmun_in_Naganeupseong.jpg). |

## Sprite sheets

The [full-size disguises](../art/sprites/hanok/disguises.aseprite) and [shelf models](../art/sprites/hanok/shell-models.aseprite) share row IDs. Giwa Hanok occupies row 11. Its 15 frames show five door positions at three light levels. The picker and model hall use the order in [Flight.skinGroups](../src/game/hanok/Flight.lua).

Run `love . --scenario hanok` to capture the house, bridge, selector, flight and living quarters in `dev/out/hanok/`.
