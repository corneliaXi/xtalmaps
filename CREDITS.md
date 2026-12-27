# Credits and licenses

xtalmaps is under the GPL-3.0 (see `LICENSE`), with one exception:

**`data/leveling.lua` is under [CC BY-NC-SA 3.0](https://creativecommons.org/licenses/by-nc-sa/3.0/).** It is adapted from [Fantastic EXPs and Where to Find Them](https://www.bg-wiki.com/ffxi/Fantastic_EXPs_and_Where_to_Find_Them), by the BG Wiki contributors, as saved on December 24, 2026. Changes: the notes were shortened and reworded, the page was turned into a table, and enemy levels were checked against LandSandBoat. The file is optional: without it, xtalmaps only hides the "Leveling Guidance" tab.

## Data

- **[Uberwarp](https://github.com/ThornyFFXI/Uberwarp)**, by ThornyFFXI (GPL-3.0): positions, names and unlock bits of the destinations. It is also the optional plugin that does the teleporting.
- **[LandSandBoat](https://github.com/LandSandBoat/server)** (GPL-3.0): zone exits, portals, docks, notorious monsters, chests and coffers, NPC positions and roles, shop items and prices, enemy levels and positions.
- What calls about 40 of the notorious monsters of Abyssea, and how Voidwatch, Unity Wanted and Geas Fete work, was checked on BG Wiki and FFXIclopedia. The squares of the lost articles also come from there.
- **UberGuide**, by rockerudon (MIT): reference for the numbers of the teleport menus. License below.

## Reference only, no code used

- **The map of XIV**: the main basis for the design, from the layout of the window to browsing areas and teleports on the map. No files from that game are used.
- **[Chronicle](https://github.com/jintawk/ffxi-chronicle)**, by jintawk: inspiration for using the game's own window style.

xtalmaps runs on **[Ashita](https://www.ashitaxi.com/)** and uses its libraries.

## Game content

Map images, window backgrounds, the font and item icons do not come with the addon: they are read from your own game installation. The menu option names in `data/menus.lua`, and the names of areas, NPCs, items and enemies, are from the game and belong to its owners.


## UberGuide license

MIT License

Copyright (c) 2026 rockerudon

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
