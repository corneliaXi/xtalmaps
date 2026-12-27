# xtalmaps

[![license](https://img.shields.io/badge/license-GPL--3.0-blue)](LICENSE)
![Ashita v4](https://img.shields.io/badge/Ashita-v4-8a5a2b)
![version 1.1](https://img.shields.io/badge/version-1.1-green)

A map for XI, for Ashita v4, drawn with the game's own windows. Its main inspiration is the **map of XIV**: one window where you browse any area, see your teleports and click to move from map to map.

xtalmaps opens the map of any area, shows which teleports your character has unlocked, and works out how to get anywhere, down to the exact options to pick in each teleport menu. It also shows what every NPC does, who sells an item, and where to level.

**Finding a place and comparing the ways to get there**

![Searching for Qufim Island, asking for a route and comparing the ways to get there](docs/map-example.gif)

**Walking through a dungeon on the map, from exit to exit and passage to passage**

![Going from Castle Zvahl Baileys to the Keep, following the lettered passages to the last map and asking for a route there](docs/dungeon-example.gif)

- [Features](#features)
- [Installation](#installation)
- [First use](#first-use)
- [Using the map](#using-the-map)
- [Teleports](#teleports)
- [Uberwarp integration](#uberwarp-integration)
- [Routes](#routes)
- [NPCs](#npcs)
- [Notorious monsters](#notorious-monsters)
- [Chests, coffers and lost articles](#chests-coffers-and-lost-articles)
- [Shops](#shops)
- [Leveling Guidance](#leveling-guidance)
- [Appearance and options](#appearance-and-options)
- [Commands](#commands)
- [Known limits](#known-limits)
- [What it reads and sends](#what-it-reads-and-sends)
- [Problems and questions](#problems-and-questions)
- [Credits](#credits)
- [License](#license)

## Features

- 230 areas and 659 maps, opened from your own game files, so map packs installed with XIPivot show up by themselves
- The teleports your character has unlocked, the ones still locked, and the ones not checked yet, for nine systems
- Routes from where you are to any area, on foot, by boat or by teleport, updated as you move
- The exact menu options of each teleport step, in the order you pick them
- Faster routes you cannot use yet, and what to unlock to use them
- Clickable exits to the next area, and letters that link the maps of the same dungeon
- More than 4,000 NPCs with their roles
- The usual places of about 1,700 notorious monsters, in 154 areas
- The possible places of treasure chests and coffers in 38 areas, and of lost articles in 12
- Portals to Escha, Reisenjima, Al'Taieu, the past and Abyssea
- Search by item or NPC across 321 vendors, with approximate prices
- 59 leveling camps by level range, based on the BG Wiki guide
- The eight window styles and the chat font of the game, following your Config or fixed on the one you prefer
- Window size from 60% to 160%, panels that minimize, and a window that collapses to its title bar
- Settings and unlocks saved per character

## Installation

You need **Ashita v4** and the English client. xtalmaps works on Ashita's interfaces **4.30** and **4.16**, and adapts to the one you have.

On interface 4.16, after changing **Window scale** type `/addon reload xtalmaps` to make the text sharp again.

1. Download `xtalmaps-1.1.zip` from the [latest release](https://github.com/corneliaXi/xtalmaps/releases/latest) and extract it.
2. Copy the `xtalmaps` folder into Ashita's `addons` folder.
3. In game, type:

```
/addon load xtalmaps
/xmaps
```

The folder has to be called `xtalmaps`. GitHub's "Source code (zip)" unpacks with another name and will not load until you rename it.

To load it every time, add `/addon load xtalmaps` to your startup script, which is `scripts/default.txt` unless you changed it.

**To update**, copy the new folder over the old one and type `/addon reload xtalmaps`. Your settings and unlocks are kept.

## First use

Open the menu of each teleport system **once**: one Home Point, one Survival Guide, one Waypoint, and so on. The server sends the list of your destinations at that moment, and xtalmaps saves it for the character.

Until then, that system's teleports are gray with a "?". When you unlock a new destination, open the menu of that system again to refresh the list.

## Using the map

![The map, with the list of teleports](docs/home.png)

| To do this | Do this |
|---|---|
| Open or close the window | `/xmaps` |
| Choose an area | Click the region or area name in the corner of the map, or type `/xmaps jeuno` |
| Move around | Drag the map |
| Zoom | Mouse wheel, or the bar on the left |
| Go to the neighboring area | Click the green triangle of the exit |
| Go to another map of the same area | Click its letter |
| Go back to the previous map | Right-click the map |
| Return to your position | The crosshair button |
| Show the names of the exits | The "A" button |
| Choose what the map shows | The layers button |
| Read a coordinate | Point at the map: the grid square, such as H-8, shows at the top |
| Move the window | Drag its title bar |
| Resize the window | Drag an edge or a corner |

### Dungeons with several maps

![Garlaige Citadel, with the letters that link its maps](docs/dungeon.png)

The letters are the ones printed on the maps: A takes you to the other A, B to the other B. A letter with a small tip below is a one-way passage, such as a hole. A faded letter is only an arrival point.

### Making room

- Click the title of a panel, such as Route or a shop, to minimize it. Click again to open it.
- The list button hides the list at the top. Clicking the open tab does the same.
- The "-" button collapses the whole window to its title bar. "+" opens it again.

## Teleports

| Icon | Meaning |
|---|---|
| In color | Unlocked |
| Gray with a padlock | Not unlocked yet |
| Gray with a "?" | Not known yet: open that system's menu once |

Home Points, Survival Guides, Waypoints, Proto-Waypoints, Unity warps, Runic Portals, Abyssea warps, Abyssea Confluxes and Eschan Portals are checked against your character. Telepoints, outposts, chocobos, boats and airships are shown for reference only.

The **Teleports** tab lists what you have unlocked. **This map** lists everything in the area you are viewing, including what is missing. You can filter by system or search by name.

Point at any teleport to see the menu options that lead to it.

## Uberwarp integration

With the [Uberwarp](https://github.com/ThornyFFXI/Uberwarp) plugin, by ThornyFFXI, you can teleport by clicking a destination on the map.

![Clicking a Home Point on the map, confirming, and arriving there](docs/uberwarp-example.gif)

This is optional and **off by default**. Without it, the map still shows your unlocks and routes, but clicking a teleport does not take you anywhere.

**Turning it on**

1. Install [Uberwarp](https://github.com/ThornyFFXI/Uberwarp/releases) in the version for your Ashita interface. It is a separate download and does not come with xtalmaps.
2. In game, type `/load uberwarp`.
3. In the xtalmaps window, click the **gear** button at the top and check **Teleport with Uberwarp**.
4. If you want to be asked before each teleport, as in the example above, also check **Confirm before teleporting**.

The choice is saved for each character. To turn it off, uncheck the same option.

**Teleporting**

Stand next to a point of the same system as your destination: to go to a Home Point, be next to any Home Point. The bottom of the window says what you can use where you are. Then do one of these:

- Click an unlocked destination on the map
- Click the paper plane next to it in the list
- Click **Teleport now** in a step of a route

Good to know:

- Only destinations your character has unlocked can be used, and the game's normal costs apply
- Abyssea Confluxes and Eschan Portals only lead to points of the same area
- If the bottom of the window says the plugin is needed, type `/load uberwarp` again

## Routes

Open the route panel with the route button, with **Route to here** on the map you are viewing, or with `/xmaps route castle oztroja`.

![A route by Unity warp, with the options to choose in the menu](docs/route.png)

You get up to four routes, from fastest to slowest, always including one on foot when there is one. Each step is an exit, a boat or a teleport; click it to see it on the map. The route follows you: it is recalculated as you walk, when you change areas and when you unlock a teleport.

### The menu options

Below each teleport step are the exact options to choose, in order. For the route above:

1. Bring me to a Wanted encounter area.
2. Content level 122.
3. Meriphataud Mountains.

Home Points and Survival Guides can list destinations by region or by expansion. xtalmaps notices which one you use when you open their menu.

### Locked routes

![A locked route, with what is missing to use it](docs/locked.png)

Up to three faster routes that need a teleport you do not have are listed too, faded and with a padlock. Click one, and **To use this route** says what to unlock and where. The **All**, **Available** and **Locked** buttons filter the list.

## NPCs

![Pointing at an NPC](docs/npc.png)

Each dot is an NPC, colored by type: shops, guilds, services, quests, missions and others. Point at one to see its name and role. The people button hides them all, and the layers button hides them by type.

## Notorious monsters

![Pointing at a notorious monster in Valkurm Dunes, with the squares it roams highlighted](docs/monsters.png)

The skull button shows where notorious monsters usually appear. It is off by default.

- **Red** ones appear by themselves. **Purple** ones have to be called, or need a condition such as a quest, an item or the weather.
- Point at one to see its level, what makes it appear (the item to trade, the quest, the weather or the monster it replaces) and its usual place. Some conditions are not known yet, and those say so in general terms. If it roams an area, the squares are highlighted.
- The place is fixed: it does not tell if the monster is there now.

The layers button hides each color. It also has **Map letters and numbers always in view**, on by default, which keeps the grid at the edge of the map when you zoom in.

## Chests, coffers and lost articles

![Chests and coffers in Crawlers' Nest, with the key a coffer needs](docs/chests.png)

The box button shows where treasure chests, treasure coffers and lost articles may be. It is off by default.

- **Brown** boxes are chests, **gold** boxes are coffers, and **blue rings** are lost articles.
- **These are possible places only.** They move, and the map does not tell where they are now. The tooltip says so too.
- Point at a chest or coffer to see the key it needs. Point at a lost article to see its assignment and highlight the squares where it was seen.

![A lost article in Ceizak Battlegrounds, with the squares where it was seen highlighted](docs/lost-article.png)

The layers button hides each kind.

## Shops

![Searching for an item, and the stock of a vendor](docs/shops.png)

Click a vendor on the map to see what they sell. In the **Shops** tab, or with `/xmaps shop linen`, search by item or by NPC. **Route** takes you to the vendor.

- Point at an item for its level, jobs and description.
- "~" marks guild shops, where the price changes with the stock.
- Items in yellow have a condition. Point at them to see it.
- Items and prices are **approximate**. They come from LandSandBoat, not from the game's shops, and fame and nation rank change the real price.
- Shops that take Cruor, Bayld or Unity points are not included, and the Sparks list is incomplete.

## Leveling Guidance

![Camps for the character's level](docs/leveling.png)

Camps from the BG Wiki page [Fantastic EXPs and Where to Find Them](https://www.bg-wiki.com/ffxi/Fantastic_EXPs_and_Where_to_Find_Them), organized like the page: sections, level ranges and camps.

- The list opens on the section of your current job, and the ranges that suit you say "your level".
- Click a camp to see it on the map, with its grid squares highlighted. **Route** shows how to get there.
- Point at a camp for how the enemies detect you, what else attacks there, the training pages, the Records of Eminence objective and notes.
- "First time leveling up?" lists the quests for support jobs, advanced jobs and level caps.
- Search by area or enemy.

The page was saved on December 24, 2026, so later changes to it are not here. Enemy levels come from LandSandBoat and may differ a little from the ones in your game.

## Appearance and options

![The options menu](docs/options.png)

The gear button opens the options:

| Option | What it does |
|---|---|
| Window style | The game's eight window types. "Same as the game" follows your Config |
| Background opacity | From 30% to 100% |
| Font | "FFXI" is the game's chat font. "Ashita" and several Windows fonts are available too |
| Window scale | From 60% to 160%, texts and buttons included |
| Map icon size | Makes the icons on the map smaller or larger |
| Teleport with Uberwarp | Teleports by clicking on the map. See [Uberwarp integration](#uberwarp-integration) |
| Hide teleports I have not unlocked | Leaves only the unlocked ones on the map |
| Lock the window in place | Prevents moving it by accident |

## Commands

You will rarely need these: after `/xmaps` opens the window, everything can be done with the mouse. They are also there so that **other addons can work with the map**, to show an area, a route or a vendor.

| Command | What it does |
|---|---|
| `/xmaps` | Open or close the map |
| `/xmaps <area>` | Open the map of an area |
| `/xmaps route <area>` | Show how to get there |
| `/xmaps shop <item or NPC>` | Show who sells it |
| `/xmaps scale <60 to 160>` | Change the window size, in percent |
| `/xmaps reset` | Restore the window size and position |
| `/xmaps help` | List the commands in the chat |

`/xtalmaps` works in place of `/xmaps`.

### For other addons

Queue the command from your addon. For example, to show the way to Castle Oztroja:

```lua
AshitaCore:GetChatManager():QueueCommand(1, '/xmaps route castle oztroja');
```

`/xmaps <area>`, `/xmaps route <area>` and `/xmaps shop <item or NPC>` always open the window, even if it was closed or collapsed. `/xmaps` alone switches between open and closed. xtalmaps has to be loaded.

## Known limits

- Routes go area by area. The line inside a map is straight and does not follow walls, and times are estimates.
- Areas that need a mission, a pass or an expansion say "May require". Some passages with a key, a door or a quest of their own may not be marked.
- Areas with special entrances, such as Dynamis, Abyssea and the past, may have no route.
- Long lists in the game's menus, such as some Unity levels, may need "Next page." without xtalmaps saying so.
- NPCs, notorious monsters, chests, coffers, shops and enemy levels come from the LandSandBoat project, so some details may differ from your game.
- Teleports, NPCs, notorious monsters, shops and the guide follow the standard game. Anything your server changed, moved or added is not on the map.
- Other client languages have not been tested.

## What it reads and sends

- **Reads:** the maps, windows, font and item texts in your game files, your position and job level, and the teleport menu the server sends when you open it.
- **Sends:** nothing to the game server, and it does not use the internet. With the Uberwarp option on, clicking a destination runs Uberwarp's command.
- **Saves:** your settings, your unlocks and the font it builds from your game, in Ashita's `config/addons/xtalmaps` folder.
- Game files are never modified.

## Problems and questions

| Problem | Try this |
|---|---|
| The window is off the screen | `/xmaps reset` |
| Every teleport shows a "?" | Open that system's menu once, with the addon loaded |
| A new teleport still looks locked | Open that system's menu again |
| Clicking a teleport does nothing | Turn on the Uberwarp option, and stand next to a point of the same system |
| The window is too big or too small | `/xmaps scale 85` |

For anything else, open an issue with the area you were in, what you did, what happened, and a screenshot if you can. NPCs in the wrong place and routes that do not work are worth reporting too.

## Credits

The main basis for the design is the **map of XIV**. xtalmaps brings that way of using a map to XI, with its own code and no files from XIV.

It is also built on the work of others:

- **[Uberwarp](https://github.com/ThornyFFXI/Uberwarp)**, by ThornyFFXI: destinations and unlocks
- **[LandSandBoat](https://github.com/LandSandBoat/server)**: exits, NPCs, shops and enemy levels
- **[BG Wiki](https://www.bg-wiki.com)** contributors: the leveling guide
- **[Chronicle](https://github.com/jintawk/ffxi-chronicle)**, by jintawk: the idea of using the game's own windows
- **[Ashita](https://www.ashitaxi.com/)**, which makes it possible

Details are in [CREDITS.md](CREDITS.md). The screenshots use the Remapster maps: you see whatever maps your game has installed.

## License

The code is under the [GPL-3.0](LICENSE).

`data/leveling.lua` is adapted from BG Wiki and is under [CC BY-NC-SA 3.0](https://creativecommons.org/licenses/by-nc-sa/3.0/): credit the source, no commercial use, same license. The file is optional, and without it only the Leveling Guidance tab goes away.

xtalmaps is an unofficial fan project, not affiliated with or endorsed by the makers of the game. Third-party tools can go against the game's terms of service: use it at your own risk.
