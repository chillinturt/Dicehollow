# World kinds: everything the Adventure world can put on the map

This is the input list for a 3D view. It lists every kind of square, ground, object, prop, landmark and seasonal look that world generation (up to generation 9) can make, with its size in squares and a height. A 3D view needs a model or material for each entry. Rules never depend on the look: two maps that look different but have the same cells play the same. The models of the objects and props (sections 5 and 6) are in `scripts/ui/props_3d.gd`; `tests/props3d_test` fails when a kind has none.

**Scale.** 1 square = 5 ft. A chunk is 20 × 20 squares; a region is 4 × 4 chunks (80 × 80 squares, 400 ft). Heights are in feet above the square's ground.

**Sources.** Cell kinds: `EngineBase` (FLOOR ... PIT). Ground codes: `MapGenerator.G_*`. Objects: `MapObjects.KINDS`. Props: `MapDecor.draw_prop`. Landmarks: `Landmarks.KINDS`. Heights of the land: `Adventure.height_at`.

Where a height is marked *(suggested)*, the game doesn't store one. It is a sensible size for a model, not a rule.

## 1. The land's height

Every square of an Adventure map from generation 4 has a height in 5 ft steps (`Adventure.height_at`), from about −100 ft to +100 ft, smooth across chunks.

| Feature | What it is in cells | Height |
|---|---|---|
| Ridge (cliff) | WALL squares 2–4 thick along a line, in mountains, tarns and some badlands | the cliff face: 10–30 ft *(suggested; the edge where the ground drops 10 ft or more is drawn)* |
| Pass | FLOOR gap about 5 squares wide in a ridge; a road cuts its own | ground height |
| Scree | DIFFICULT squares at a cliff's foot | ground height, rubble 1 ft *(suggested)* |
| Cliff edge | an edge between squares whose heights differ by 10 ft or more (bits per square: 1 east, 2 south, 4 west, 8 north) | the difference |
| Cave opening | a FLOOR gap in a cave chunk's wall (seeded per world) | ground height |

## 2. Cell kinds (the rules)

| Code | Kind | Meaning | 3D |
|---|---|---|---|
| 0 | FLOOR | open ground | ground surface |
| 1 | WALL | blocks movement and sight | full height: wall 10 ft, tree 30–60 ft, boulder 5 ft *(suggested; the ground code and props say which)* |
| 2 | DIFFICULT | walkable at double cost | ground with clutter: brush, rubble, mud, ice |
| 3 | WATER | swim | water surface 1–2 ft below the ground *(suggested)* |
| 4 | PIT | impassable drop | hole 10+ ft deep, or lava (ground G_LAVA) |

## 3. Ground codes (the look)

A square's ground code says what its floor (or wall) is made of. 0 means the terrain theme's own look.

| Code | Name | On a floor | On a wall |
|---|---|---|---|
| 0 | G_NONE | the theme's own floor | the theme's own wall |
| 1 | G_PLANK | wooden planks | timber frame |
| 2 | G_COBBLE | cobblestones | brick, masonry |
| 3 | G_DIRT | dirt path | log palisade |
| 4 | G_FLAG | flagstones | dressed stone blocks (dwarven) |
| 5 | G_GRASS | grass | hedge |
| 6 | G_RUG | rug, carpet | — |
| 7 | G_STRAW | straw, hay | — |
| 8 | G_LEAF | woven leaf-wood (elven) | living wood |
| 9 | G_SAND | beach sand | sandstone, dune rock |
| 10 | G_DEEP | deep water (open sea, middle of a lake), under WATER | — |
| 11 | G_ROAD | a road's packed earth | — |
| 12 | G_SNOW | snow lying on the ground (winter, mild lands) | snow-capped rock |
| 13 | G_ICE | a lake's frozen edge (cell DIFFICULT) | — |
| 14 | G_AUTUMN | fallen leaves | — |
| 15 | G_BLOOM | spring flowers | — |
| 16 | G_MUD | wet, muddy patch (look only) | — |
| 17 | G_ASH | volcanic ash and cinders | black volcanic rock |
| 18 | G_LAVA | molten rock (cell PIT) | — |
| 19 | G_FUNGUS | a spongy mat of fungus (the Underdark's fungus forests, drow cities) | fungus-grown rock |
| 29 | G_CRYSTAL | crystal-flecked stone (crystal caves, deep gnome burrows) | crystal-veined rock |
| 30 | G_BASALT | black basalt (all the Lower Underdark; drow lanes and walls) | black stone |
| 31 | G_FEY | fey meadow, bright grass and flowers (the Feywild's green lands, fey towns) | a flowering thorn hedge |
| 32 | G_TWILIGHT | twilight moss (a Feywild region of endless dusk) | shadowed thorn |
| 20–28 | G_BIOME + n | another terrain's colours where biomes meet: forest, cave, snow, swamp, ruins, badlands, village, stone, beach | the same |

## 4. Terrain themes

Each chunk is built in a terrain whose theme sets the default floor and wall: forest, swamp, arctic (snow), mountain (badlands rock), graveyard (ruins), badlands, cave, town (village), Underdark (cave), the sea and its beaches (beach), plus the biomes inside them (taiga, tundra, frozen marsh, tarns...). See `MapGenerator.TERRAINS` and `Adventure.BIOMES`.

## 5. Map objects (things with AC and HP)

Objects stand on one square. Size is the DMG object size (it sets HP), not the footprint. A cell entry means the object's square plays as that cell while the object stands; when it breaks it becomes its "broken" cell.

| Kind | Name | Size | Material | Square | Height *(suggested)* |
|---|---|---|---|---|---|
| weak_wall | Rotten timber wall | small | wood | WALL | 10 ft |
| cracked_wall | Cracked stone wall | medium | stone | WALL | 10 ft |
| crate | Crate | small | wood | WALL | 3 ft |
| barrel | Barrel | small | wood | WALL | 4 ft |
| chest | Chest | small | wood | DIFFICULT | 2 ft |
| stash | Storage chest | medium | wood | DIFFICULT | 3 ft |
| chair | Chair | small | wood | — | 3 ft |
| table_leg | Table leg | tiny | wood | — | lying |
| branch | Heavy branch | small | wood | — | lying |
| rock | Rock | tiny | stone | — | lying |
| bottle | Bottle | tiny | glass | — | lying |
| pitchfork | Pitchfork | small | wood | — | lying |
| torch | Torch | tiny | wood | — | lying or held |
| item | Weapon | tiny | iron | — | lying |
| pile | Loot | tiny | cloth | — | 1 ft |
| anvil | Forge and anvil | medium | iron | DIFFICULT | 4 ft |
| hide_rack | Drying rack | small | wood | DIFFICULT | 5 ft |
| alchemy_bench | Alchemist's bench | small | wood | DIFFICULT | 3 ft |
| ore_vein | Ore vein | medium | stone | DIFFICULT | 3 ft |
| timber_pile | Felled timber | medium | wood | DIFFICULT | 3 ft |
| herb_patch | Herb patch | small | cloth | — | 1 ft |
| clay_bank | Clay bank | small | stone | — | 1 ft |
| door | Door | medium | wood | WALL (closed) | 7 ft |
| iron_door | Iron door | medium | iron | WALL (closed) | 7 ft |
| secret_door | Secret door | medium | stone | WALL (closed) | as the wall |
| trap | Trap | tiny | iron | — | flat |
| lamp | Lamp | tiny | iron | — | 6 ft post |
| npc | Person | medium | cloth | — | a figure |
| board | Bounty board | medium | wood | WALL | 7 ft |
| signpost | Signpost | small | wood | WALL | 7 ft |
| waymark | Milestone shrine | small | stone | WALL | 4 ft |
| tower_stair | Watchtower stair | medium | stone | WALL | the tower: 30 ft |
| shrine | Wayside shrine | small | stone | WALL | 5 ft |
| standing_stone | Standing stone | medium | stone | WALL | 12 ft |
| toll_post | Toll post | small | wood | WALL | 6 ft, with a bar |
| thin_ice | Thin ice | medium | glass (AC 13) | DIFFICULT; breaks to WATER | flush with the ice, cracks showing |
| brittle_ice | Cracked ice | small | glass | DIFFICULT; breaks to WATER, in a chain | flush, webbed with cracks |
| descent | Way down / Deep stairs | medium | stone | WALL | a stair cut down into the rock, open floor round it |
| ascent | Way up | medium | stone | WALL | a stair climbing into the rock overhead |
| fey_ring | Fairy ring | medium | stone | WALL | a ring of toadstools round a stone, open meadow round it (a fey crossing) |
| moon_gate | Moon-gate | medium | stone | WALL | a silver ring standing 10 ft high in a town's middle (a fey crossing) |
| unicorn | Unicorn | medium | stone | WALL | a unicorn, 5 ft at the shoulder (talked to with 💬) |
| hag_stall | Hag's stall | medium | wood | WALL | a stall under a patched awning, 7 ft |

## 6. Props (look only)

Props are drawn things with a footprint (`w` × `h` squares, 1 × 1 unless noted). The square under a prop keeps its own cell kind (a tree's square is WALL, a bed's FLOOR). Heights are *(suggested)*.

| Group | Kinds | Height |
|---|---|---|
| Nature | tree (30–60 ft), palm, plant, flowers, mushroom, stone (boulder, 5 ft), bones, nest, eggs, web, spray (waterfall spray) | as noted, else 1–3 ft |
| The Feywild | bush (brambles, 3–5 ft, on a DIFFICULT square), glowflower (glowing flowers, look only; a lamp lights them), fey_ring, moon_gate, unicorn (the objects' pictures) | as noted |
| The Underdark | giant_mushroom (a fungus tree, 15–25 ft, WALL), glowcap (glowing toadstools, look only), crystal (a glowing crystal cluster, 4–8 ft, WALL), stalagmite (6–10 ft, WALL) | as noted |
| Furniture | bed, bedroll, bench, pew, chair, armchair, table_round, table_long (2 × 1), counter, bar, shelf, wallshelf, rack, worktable, stage, rail | 1–4 ft (shelves 6 ft) |
| Hearth and work | hearth, oven, forge, camp_forge, anvil, cauldron, brazier, fire, firepit, keg, bigbarrel, barrel, crate, chest, chest_open, loot_pile, hoard, trough, dummy, hay | 2–5 ft |
| Buildings and places | door, door_obj, door_open, secret_door, trapdoor, stairs, slit (arrow slit), gatepost (8 ft), pillar (to the ceiling or 12 ft), statue (8 ft), altar, sarcophagus, urn, fountain, well, stall, tent (8 ft), cart, banner, trophy, dartboard, ring (pit-fight ring), board, signpost, waymark, shrine | as noted |
| Objects drawn as props | weak_wall, cracked_wall, rubble, lamp, lamp_out, torch, trap, trap_off, weapon_item, bottle, pitchfork, branch, table_leg, herb_patch, clay_bank, ore_vein, timber_pile, hide_rack, thin_ice, brittle_ice | see section 5 |

## 7. Places built across several squares

| Place | Footprint | Notes |
|---|---|---|
| Town | 2 × 2 chunks (40 × 40) for a town; villages and cities are smaller or larger plans | ten peoples, each with its own layout (`TownLayouts`, `TownPeoples`); buildings are WALL rings with G_PLANK / G_COBBLE / G_FLAG / G_LEAF floors, doors as objects |
| Road | 3–4 squares wide, G_ROAD | bridges (G_PLANK over WATER), fords, signposts and waystations |
| Lair | 1–3 chunks | open lairs (camps, nests) and enclosed ones (caves, crypts, forts) |
| Minor site | a 1-chunk footprint (`Sites.FOOT`) | watchtower, shrine, standing stones, bandit toll, campsite, hermit, pedlar, den, farmstead, beach wreck |
| Underdark pocket | 2 × 2 or 3 × 2 chunks (40 × 40 or 60 × 40) of cave, plus the mouth chunk to the west | walls 2 squares thick all round, a 3-square gap on the west side, cave floor and walls inside, under a mountain region; its hoard chunk holds a way down to the Upper Underdark (generation 9) |
| Underdark city | 2 × 2 chunks, like a town | drow "spires" (black stone halls, basalt lanes, spider statues, webs), duergar "forgehold" (a hold in the rock, forges round lava channels), deep gnome "geode" (crystal halls on a winding path) |
| Feywild town | 2 × 2 chunks, like a town, on G_FEY | eladrin "court" (white stone halls, flagstone walks, fountains, a moon-pool plaza with the moon-gate on town square 19,19), satyr "revel" (timber huts round bonfire rings and barrels), forest gnome "hollow" (root-houses among thick trees and giant mushrooms), fairy "bower" (flower-hedged houses in drifts of flowers round fountains) |
| Unicorn glade | a 1-chunk minor site | a glade of G_FEY in a ring of oaks with gaps, two old pillars, flowers, the unicorn (or, under attack, its attackers); its domain reaches 12 squares |
| Hag market | a 1-chunk minor site | a dirt glade with a tent, a stall, a cauldron and a barrel |

## 8. Landmarks

Each landmark is planned whole over 2 × 2 chunks (40 × 40 squares, 200 × 200 ft) and stands in the middle of a region. Its height is how high it rises above the land.

| Kind | Name | Footprint | Height | Built from |
|---|---|---|---|---|
| giant_tree | Giant tree | 40 × 40 | 180 ft | a trunk of living wood about 7 squares across (WALL, G_LEAF) with a hollow into it from the south (FLOOR, G_LEAF), mushrooms, eight roots winding out as rough ground (DIFFICULT) over a grassy clearing (G_GRASS) |
| broken_tower | Broken wizard's tower | 40 × 40 | 90 ft | a round stone tower 14 squares across (a WALL ring 2 thick, G_FLAG floor) broken open on the east, rubble (DIFFICULT) thrown across the ground; a door on the west, stairs, a brazier |
| volcano | Smoking volcano | 40 × 40 | 400 ft | a cone of black rock (WALL, G_ASH) round a crater of lava (PIT, G_LAVA), ash and cinder slopes (G_ASH) |
| waterfall | Great waterfall | 40 × 40 | 220 ft | a cliff along the north (WALL) with the fall pouring down it (WATER) into a plunge pool 16 squares across (WATER, deep in the middle: G_DEEP) ringed with sand (G_SAND) and boulders, a stream south, spray at the cliff's foot, a ledge path up the west end |
| colossus | Fallen colossus | 40 × 40 | 35 ft (lying on its back) | a giant stone figure lying broken: head (with a face looking up), chest, arms and a leg as WALL blocks of G_FLAG, rubble (DIFFICULT) all about, a few standing pillars |

Each landmark has its name written on the map. A minor site of a kind that suits it stands in a chunk beside it. The 3D view draws each at its full height (`scripts/ui/landmarks_3d.gd`).

## 9. Seasons on the ground

The calendar's season repaints the open ground (only the ground code, and lake squares that freeze). Biomes, danger and everything else stay the same.

| Season | Where | Look |
|---|---|---|
| Spring | mild lands (not the arctic, tundra, taiga, frozen marsh or badlands) | G_MUD in noise patches, G_BLOOM on about 7% of bare squares |
| Summer | everywhere | the land as it is |
| Autumn | forest, taiga and swamp | G_AUTUMN on about 62% of bare squares |
| Winter | mild lands | G_SNOW on all bare ground; lake squares within 2 squares of a shore freeze (WATER → DIFFICULT, G_ICE). Some ice is thin (`thin_ice`), rare patches are cracked (`brittle_ice`); the rest is solid. Lakes differ: some all solid, some all thin, most a mix |

"Bare" means a floor or difficult square whose ground code is 0 (the theme's) or G_GRASS. Roads, buildings, sand and water keep their look. When thin or cracked ice breaks, its square becomes WATER (G_ICE stays the ground code until the season turns).

## 10. The realms below (generation 9)

The Underdark is a separate layer under the surface, square for square: a crossing at world square (x, y) comes out at the same (x, y) in the realm below. Only one realm is on the map at a time; crossing builds the map afresh round the stair.

| Realm | Danger | Lands | Light |
|---|---|---|---|
| The surface | 1 up | as sections 3–9 | the time of day |
| The Upper Underdark | 3–5 | tunnels (cave walls and floor), fungus forest (G_FUNGUS, giant mushrooms, glowcaps), dark lake (WATER, G_DEEP in the middle), crystal caves (G_CRYSTAL, crystal clusters), lava chasm (PIT + G_LAVA channels edged with G_ASH) | dark; glowcaps, crystals and lava give off light (up to 3 glowing spots a chunk), cities are lamp-lit |
| The Lower Underdark | 6–8 | the same lands on black basalt (G_BASALT) | dark, as above |

Crossings: a way down in cave country or (rarely) the mountains of a surface region, one in every Underdark pocket's hoard chunk, and deep stairs from about one Upper Underdark region in five down to the Lower. Each end is a `descent` or `ascent` object on a WALL square with open floor round it.

## 11. The Feywild (generation 10)

The Feywild lies beside the world, square for square: its land (biomes, seas, rivers, height, woods, ridges) is the world's, built from the world's seed, while its towns, roads, region names, lairs and minor sites are its own. Only one realm is on the map at a time.

| Thing | Notes |
|---|---|
| Danger | the world's danger at the same spot + 1 (up to the top) |
| Ground | green lands get G_FEY (or G_TWILIGHT in a twilight region) under the theme's own floor; 6% flowers, 4% brambles (bush on DIFFICULT) in green lands; flowers on the badlands' and mountains' ground too |
| Light | the time of day; a twilight region (about one in five) is dim by day, with up to 3 glowing flowers a chunk (lamps, bright 5 ft, dim 15 ft) |
| Lairs | dungeons are hag covens (theme "coven"), fortresses wild fey courts ("wildfey"); no Underdark hollows |
| Minor sites | campsites, standing stones, hermits, dens, beach wrecks, hag markets and unicorn glades (no landmarks, ground seasons or pockets) |
| Towns | eladrin, satyr, forest gnome and fairy; the town under a surface elf town is an eladrin court city (spring, summer, autumn or winter, by the seed) |

Crossings (each end on the same square of both layers, a WALL object with open ground round it):

| Kind | Key | Where |
|---|---|---|
| Fairy ring (fey_ring) | f:rx,ry | out in the wilds of about one region in three: not the home region, a town, set piece, lair, landmark, minor site, cave, mountain or water |
| Old grove's ring (fey_ring) | g:rx,ry | just outside a giant-tree landmark, in its own region |
| Moon-gate (moon_gate) | m:rx,ry | the middle (town square 19,19) of every elf town, opening into the eladrin court on the same ground |
