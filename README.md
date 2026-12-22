# Supply Cart

A rolling supply cart for Data Center Tycoon. It holds parts just like a supply shelf, but you can push it around the hall, so you load it up once at the parcel station and roll everything over to your racks in one trip instead of carrying parts back and forth.

Unofficial fan mod, not made by or affiliated with the devs.

![The supply cart in game, loaded with parts](docs/ingame.png)

**[Download](../../releases/latest)** · **[Report a bug](https://github.com/rzrMC/SupplyCart/issues/new?template=bug_report.yml)** · **[Suggest something](https://github.com/rzrMC/SupplyCart/issues/new?template=feature_request.yml)** · [Changelog](CHANGELOG.md) · [My other mods](https://github.com/topics/rzrmc-dct-mods)

## What's in it

**The cart**
- Build it from the **Supplies** tab, right next to the supply shelf. It costs $400, same as a shelf
- 4 trays with 2 bays each, on 15 cm casters, with a push handle at one end
- Put parts on and take them off with **E**, exactly like a supply shelf. Every supply item in the game fits, crates included, at full stacks
- Small parts sit in the middle of their bay. Big ones (like a large blade) go across the middle of the tray, the same way the game lays them out on a real shelf
- Its own picture in the build menu, and a cart-shaped ghost while you place it

**Pushing**
- Look at a cart and press **H** to grab it. It rolls in front of you and turns with you, moved every frame, so it's as smooth as walking
- It stops at walls, machines and fences instead of going through them, and picks back up once the way is clear
- You walk a little slower while pushing (you can turn that off)
- Press **H** again to park it. The game lines it up with its build grid, so building around it works right away
- Walk too far away and you let go of it

## Install

You need the **[DCT ModKit](https://github.com/ModworksDCT/DCTModKit) 0.8.7 or newer** (the ModRack launcher installs it for you).

Pick one:

- **ModRack launcher:** install it from Get mods.
- **By hand:** drop the `SupplyCart` folder from the zip into the game's `DCTMods` folder, so you end up with `DCTMods\SupplyCart\mod.json`. (In Steam: right-click the game > Manage > Browse local files to find it.)

Then launch, load a save, and build one from the Supplies tab. Last tested on game version 1.0.2b with DCT ModKit 0.8.8.

## Settings

If you installed it with the ModRack launcher, the settings are on its My mods page:

| Setting | Default |
|---|---|
| Grab and park a cart | H |
| Walk a bit slower while pushing | On |
| Line the cart up with the build grid when you park it | On |
| Show the key when you look at a cart | On |
| Crash recorder | On |
| Detailed logs | Off |

Leave the crash recorder on: it's what makes a crash fixable. Detailed logs are only for when I ask for them in a bug report.

Pick a different key if H is taken. The mod checks the game's own keys when a save loads and tells you if there's a clash.

## Works with other mods

- Tested in game next to DCT ModKit 0.8.8, [Build Mode+](https://github.com/rzrMC/BuildModePlus) and [Floor Tiles](https://github.com/EvilGnome93/DCT-FloorTiles)
- The default key is H because G is already taken by the game's move tool and by MultiMove

## Controls

| Key | |
|---|---|
| H | Grab a cart you're looking at / park it |
| E | Put a part on the cart / take one off (the game's own key) |
| Ctrl+Shift+H | Turn the supply shelf you're looking at into a cart, or a cart back into a plain shelf |
| Ctrl+Shift+F5 | Make a bug report |
| Ctrl+Shift+F6 | Switch the cart look off and on, to see the shelf underneath |

## Is it safe / is it a cheat?

It's four Lua scripts (`main.lua`, `hint.lua`, `leaving.lua` and `rzrlog.lua`), a 3D model and a picture. No DLLs, no exe, no internet, no shell commands. It writes its logs in its own `out` folder, and a small list of which shelves are carts next to your save in `DCTMods\_saves\SupplyCart` (through the ModKit). For a bug report it also reads UE4SS's own log and the logs of my other mods, if you have them, and saves the report in the `out` folder of each of them.

It doesn't give you anything. A cart costs what a shelf costs, and it holds what a shelf holds.

## Good to know

- Under the hood a cart is the game's own supply shelf with a cart look. That's why parts go on it like on any shelf, and why the game saves it and everything on it.
- **Co-op:** only the host can push carts for now. Everyone in the session needs the mod.
- **A cart turned into a plain shelf?** In 0.1.0 that could happen when you moved a cart and then left the game without saving first; 0.1.1 fixes that. It can still happen if a cart was moved by something else while the game saved, or after a crash. The mod keeps it on its list and tells you when the save loads. Look at the shelf and press **Ctrl+Shift+H** and it's a cart again. It costs nothing: a cart and a shelf are the same price.

## Uninstalling

Delete the `SupplyCart` folder. Your carts turn back into plain supply shelves where they stand, with all the parts still on them. Nothing is lost.

## Found a bug?

**[Report it here](https://github.com/rzrMC/SupplyCart/issues/new?template=bug_report.yml)**. The mod fills in most of the form for you, see below. You can also post in the Supply Cart thread on the game's Discord (#mod-showcase).

First check it's really Supply Cart: if it still happens with all mods off, it's a game bug, and those go to the game's own #bug-reports.

### Sending a good bug report

1. In the game, press **Ctrl+Shift+F5**. After a crash: start the game again and press it then.
2. Open Supply Cart's `out` folder:
   `DCTMods\SupplyCart\out\`
3. Double-click **`Report a bug.url`**. It opens the bug form with the version, game version, install and mod list already filled in.
4. Say what happened, and drag **`report.txt`** into the log box at the bottom.

(In Steam: right-click the game > Manage > Browse local files, then go from there.)

One report covers all of my mods. If you also have [Build Mode+](https://github.com/rzrMC/BuildModePlus), you still press the keys once, and every mod's `out` folder gets the same `report.txt`.

<details><summary>What's in the out folder</summary>

| File | What's in it |
|---|---|
| `report.txt` | The answers for the bug form, what went wrong at a glance, what my mods know right now, the last things they did in order, and all the logs below |
| `Report a bug.url` | A link to the bug form with those answers in it |
| `session.log`, `session_prev.log` | What the mod did this session, and the one before |
| `errors.log` | Warnings and errors of every session |
| `blackbox.txt`, `blackbox_prev.txt` | The crash recorder: the last few hundred things the mod did |
| `crash_latest.txt` | Written on the next start if the game closed while you were playing |

</details>

There's nothing personal in them: no Windows username, no Steam ID, and file paths are cut down to the game folder. The report does list the mods you have installed. Nothing gets sent by itself, you decide what goes in the form.

### Known issues

- Only the host can push carts in co-op.
- A part that's too wide for one bay (like a large blade) takes up the middle of the tray, so it sits over the other bay too. That's how the game lays it out on a real shelf as well.

## More mods

Supply Cart is one of my Data Center Tycoon mods. They work on their own, and together they share one log system, so one bug report covers all of them. See them all under the [rzrmc-dct-mods](https://github.com/topics/rzrmc-dct-mods) topic:

- [Build Mode+](https://github.com/rzrMC/BuildModePlus): a top-down map and build mode
- Supply Cart: this one

## Credits

Made by users. The key hint is adapted from [Floor Tiles](https://github.com/EvilGnome93/DCT-FloorTiles) by EvilGnome93 (MIT). Runs on the [DCT ModKit](https://github.com/ModworksDCT/DCTModKit) and [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS).
