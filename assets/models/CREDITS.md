# Models of the 3D view

`props.res` holds 39 models made from five free kits by **Kay Lousberg (KayKit, www.kaylousberg.com)**. All five are
**CC0 1.0** (public domain, http://creativecommons.org/publicdomain/zero/1.0/), as each kit's own `LICENSE.txt` says.
CC0 asks for no credit; it is given gladly. Everything else in `scripts/ui/props_3d.gd` is built in code for this game.

| Letter | Kit | Official source | Commit used |
| --- | --- | --- | --- |
| D | Dungeon Remastered 1.0 | https://github.com/KayKit-Game-Assets/KayKit-Dungeon-Remastered-1.0 | b0ca9bd96a8072ab36a3a5464f00ed1e06a16d07 |
| H | Halloween Bits 1.0 | https://github.com/KayKit-Game-Assets/KayKit-Halloween-Bits-1.0 | 6dc69bf6b2fa766a985754f35ec6a0324090e6c6 |
| M | Medieval Hexagon Pack 1.0 | https://github.com/KayKit-Game-Assets/KayKit-Medieval-Hexagon-Pack-1.0 | 84fa4e91af6a88989be7c99e0891cede11f2ca38 |
| F | Furniture Bits 1.0 | https://github.com/KayKit-Game-Assets/KayKit-Furniture-Bits-1.0 | 96d5930a8dbdb363409bbc2d3341718b00e17c9c |
| R | Restaurant Bits 1.0 | https://github.com/KayKit-Game-Assets/KayKit-Restaurant-Bits-1.0 | 153c8a7535b48237854cb54ff6890679f8c574d1 |

`tests/models/bake_props.gd` lists which model comes from which kit (by the letters above). The models were scaled and
recoloured to suit the map. To add or change one, clone the kits outside the project, edit that list and run:

    Godot --headless --path . --script res://tests/models/bake_props.gd -- <folder with the cloned kits>
