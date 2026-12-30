# Changelog

## v0.9.2 – 2026-12-30

- Fixed: `"picture"` of a buildable did not load in game version 1.0.3, so its card showed the picture of the base. The
  game blocks the old way for mods; the ModKit now uses the game's own function. Found by Void Smasher

## v0.9.1 – 2026-12-25

- For game version 1.0.3 with its own mod support
- Fixed: with a mod from `DCTMods` switched on in the game's Mods page as well, the game and the ModKit both applied its
  `tweaks/*.json`, so a price could rise twice. Now every value counts once, and nothing sticks after leaving the save
- Docs: a mod can bring its own picture (`preview.png`) and a formatted description (BBCode) for the game's Mods page
- Docs: the difference between this ModKit and the developer's kit for Unreal Engine

## v0.9.0 – 2026-12-23

- New: translations of the game. A mod with `"language"` in its `mod.json` shows the game's own texts in another language, from a
  `.po` file and with its own font if needed. See "Translations of the game" in the README

## v0.8.9 – 2026-12-23

- Fixed: the data of a save that was not recognised still lost list entries in 0.8.8: a new entry took the place of a
  stored one. Now new entries are added to the stored list, and `save_loaded` comes a second time so mods take up the
  joined data. Found and fixed by EvilGnome93
- The ModKit no longer holds the materials of `DCT.block`, `DCT.shape` and `DCT.text`. The crash on "Return to lobby"
  reported by TheFlipside came from `DCT.staff_area` and was already fixed in 0.8.5
- New license: all rights reserved instead of MIT, see `LICENSE`. Your mods stay yours: use the ModKit and its examples for
  them and publish them under any license. Versions up to 0.8.8 stay under the MIT License

## v0.8.8 – 2026-12-20

- Fixed: when a loaded save was not recognised ("save in play: none yet"), the first save wrote the mods' new data
  over what was stored for that save. Now the stored data is kept and joined with the new, and the old file is kept as
  `<slot>.before-<date>.json`

## v0.8.7 – 2026-12-20

- New: `DCT.move(actor, at)` and `DCT.remove(actor)`: move or demolish a built object through the game, with its reason
  when it refuses. A full rack is only sold when the mod says so
- New: `DCT.prompt(actor, opts)`: the game's own E prompt on an actor of a mod, pressed or held
- Ideas from BuildModePlus by rzrMC, Fiber Cabinet by shinobiofgloom and Office Cat by EvilGnome93 (all MIT)

## v0.8.6 – 2026-12-20

- New: `DCT.built()`: everything the player built, with definition, price paid and place
- New: `DCT.rack(actor)`: what a server rack does and why it is slow, in words
- New: `List[*].Value` in tweaks: every entry of a list, without counting it first
- Changed: an error in `DCT.every` no longer stops the timer. It is logged, the same error once a minute
- Fixed: menus with many texts and boxes were slow to build, because every widget name was looked up first
- Fixed: `DCT.has_authority()` could be `true` for a guest who was just joining
- Fixed: plugs and clips of a cable that was connected when an own model was put on a machine stayed hidden
- Ideas from BuildModePlus by rzrMC, Upgrade All by bartek1978, Limit Remover by p0st21 and Office Cat by EvilGnome93
  (all MIT)

## v0.8.5 – 2026-12-20

- Fixed: the game crashed when `DCT.staff_area` grew while blocks of the mod were already gone, e.g. after a change of
  the world. Doors check their parts the same way now
- Fixed: going from the main menu into a save did not count as a new world, so blocks, doors, staff areas and cable looks
  of the world before were kept. `map_loaded` also comes again when the same map loads a second time

## v0.8.4 – 2026-12-17

- New: `"class"` for buildables: the class of the placed object, when it is not the base's (e.g. a second water main
  made from a water repeater). Set when the buildable is made, so a save that loads right after the start never
  builds the base's class instead. Found in Area Extension, which did this by hand
- New: `DCT.block`, `DCT.shape`, `DCT.blocks_clear`, `DCT.blocks_count`: scenery from the engine's basic shapes
  (coloured, glowing, invisible walls), with one material per colour. From Area Extension, which builds its yards,
  office and park this way
- New: `DCT.text` (block letters from shapes), `DCT.door` (actors that slide or swing open while somebody is near) and
  `DCT.staff_area` (staff work and walk in an area the mod built, e.g. an office). From Area Extension; the staff
  area follows "The Office" by p0st21 (MIT)
- New: `"outside": true` for buildables: may be built outside the game's build zones; the mod limits where with
  `DCT.on_can_place`

## v0.8.3 – 2026-12-17

- New: `"unlock_level"` for new parts in `parts/*.json`: the company level from which a part can be bought in the rack
  menu, like for buildables
- New: `"category_of"` for buildables: the build menu tab of a buildable of the game, with its translations. A plain
  `"category"` text made a tab of its own in games in another language (e.g. "Cable management" in a German game)
- New: texts in `parts/*.json` and `buildables/*.json` may be one per language: `{ "en": "...", "de": "..." }`;
  the game's language is used, else English
- New: `"only_in"` / `"not_in"` for new parts and `"only_parts"` for new racks: which parts go into which racks. The
  game refuses a part that does not fit, and the rack menu does not list it
- Thanks to Shinobi (Fiber Cabinet 2.0.0, MIT): all of these come from his mod and his wishes
- Fixed (found in Shinobi's review of 0.8.2):
  - Data per save: whole-number keys came back as text after loading; now they are numbers again
  - Data per save: a file that can't be read was written over with an empty one at the next save; now it is kept as
    `<slot>.broken-<time>.json`. Files are written to a new file first and swapped, the one before stays as `.bak`
  - Data per save: a menu listing saves could be taken for "the game saved"; two saves that fit equally no longer give a
    guessed slot; guests get no slot
  - `DCT.cables.look`: looks are dropped when a save loads (the objects are new) and for destroyed objects
  - `DCT.cables.refresh` and moved sockets: racks' `DataPort`, `PowerPort` and `CoolingPort` and the power and cooling
    cables to racks are laid again too
  - Moved model parts and planned cable checks of the old world are dropped when a save loads
- MCP bridge (tips from Shinobi's review of `dctmk_mcp.exe`):
  - `run_lua` and `run_tests` stop with "time limit" before the server gives up: a loop that never ends no longer hangs
    the game
  - `inspect_object` and `show()` show `(empty)` for an empty object reference instead of calling methods on it
  - "game not running" and "bridge is off" come at once; a request the game can't read is answered with "bad request"
    at once instead of a timeout. Request ids start from the clock, so a late answer to an earlier server is never
    taken for a new one
  - `DCTMods/_mcp` is for your own Windows account only; requests are at most 1 MB, `read_log` reads the end of the log;
    `initialize` answers with a protocol version the server speaks

## v0.8.2 – 2026-12-16

- New: `DCT.add_paid(obj, amount)` and `DCT.paid(obj)`: an upgrade bought later for a built object comes back when it
  is demolished, like the build price
- New: `DCT.ports.set_active(obj, n, on)` and `DCT.ports.is_active(obj, n)` switch single cable outputs off and on,
  e.g. until the player bought them
- New: `DCT.cables.look(obj, { color, plug, radius })` gives the cable into an object its own colour and thickness,
  e.g. an orange fiber uplink
- New: `DCT.game_uses_e()` tells whether E belongs to the game right now (cable in hand, cable socket aimed at, a
  menu open); `DCT.aim` gives `info.socket`. A new pitfall in the README: an own menu on E
- New: a buildable's model can move cable sockets with `"move"` (`InputPort`, `CablePort`, `Outlet1`, ...); the
  cables follow, also after loading. `DCT.cables.refresh(obj)` lays cables at moved sockets again. See docs/models.md
- New: data per save. `DCT.save_data()` gives a table the ModKit writes to `DCTMods/_saves/<mod>/<slot>.json` each
  time the game saves and reads when that save loads; `DCT.save_slot()`, events `save_loaded` and `game_saved`. See
  "Data per save" in the README
- New: `DCT.mark(name)` and `DCT.has_mark(name)`: a yes/no mark in the save file itself that the game also sends to
  co-op players. Idea from the mod Outdoor Area
- New: `DCT.place(what, at, opts)` builds an object through the game itself, on the game's own grid place, for the
  game's price; the game saves it like anything that was built. `opts.done` gets the new object or the game's reason.
  Idea from the mod Outdoor Area
- Fixed: comparing objects never calls a method on an empty object reference (that crashes the game)
- Thanks to Shinobi: the first six come from his Fiber Cabinet mod (GlasfaserSchrank, MIT)

## v0.8.1 – 2026-12-16

- New: `"set"` in `buildables/*.json` gives the placed objects of a new buildable their own values, e.g. a copy of
  the large transformer with `"set": { "CapacityKW": 400 }`. Asked for by Oxren (Better Transformers)
- New: `"move"` in a buildable's model moves the object's own parts to fit the model, e.g. the live screen of a
  transformer onto the front panel of a bigger model: `"move": { "Screen": { "by": [18, 0, 0] } }`. See docs/models.md
- New: `"footprint"` in `buildables/*.json`: `"model"` makes building keep the space of the model free, or give a
  size in cm. Tested with Oxren's NOX transformer model, which is bigger than the base
- New: `"follow"` and `"invisible"` in a buildable's model: a group of the model moves with a part of the object,
  e.g. a model's service door opens with the service hatch; the hatch is no longer drawn but still works
- Fixed: models hid the repair parts (service hatch, start button), so devices with a model could not be repaired
- Fixed: a machine screen now shows a value set by `"set"` at once, not only when the machine's state changes

## v0.8.0 – 2026-12-16

- New: `DCT.valid(obj)`, true if an object exists and is not destroyed, and `DCT.level()`, the company level. Thanks
  to 3vilGn0m3: both come from his Ceiling Shelf mod
- New: `DCT.toast(text, kind)` shows a message in the game's notification corner, with one queue for all mods, and
  `DCT.language()` gives the game's language. Thanks to Shinobi: both come from his mods (SLA Diagnose, Cable
  Management, Fast Feet)
- New: a public API for what some mods did through ModKit internals (`dctmk.tweaks`, `dctmk.kit`,
  `dctmk.patches`): `DCT.untweak()`, `DCT.reapply()`, `DCT.reload()` and `DCT.patch_state()`. Mods that use the
  internals keep working for now, but should switch
- New: `DCT.unhook(function_path)` switches a mod's own hook handlers off
- New: `DCT.ui.menu` options `close_button = false` and `over_game_ui = true` (opens while the game shows its mouse
  cursor, e.g. in the main menu)
- Fixed: a widget of `DCT.ui` could not be created when another widget of the same name existed; names are now checked
- New: `DCT.aim()` (what the player looks at, also through walls) and `DCT.placed_owner(actor)`. Idea from
  MultiMove by Oxren
- New: `DCT.on_can_place(fn)`, a veto on building with a reason the player sees. All mods share one hook. Idea from
  BuildLimit by CosCosCos and Second Floor by TheBeepBoop
- New: `DCT.money()`, `DCT.add_money()` and `DCT.spend_money()`, and the event `level_up`. Ideas from TheOffice by
  p0st21, BuildLimit and the helpers of TheBeepBoop
- New: a "Pitfalls" section in the README with things seen in the game, several of them from 3vilGn0m3 and Shinobi

## v0.7.1 – 2026-12-16

- Fixed: key binds could crash the game together with a hook. UE4SS runs `RegisterKeyBind` on its own thread, in
  the Lua state that hooks use on the game thread (UE4SS issue #1445). Now `dctmk_native.dll` watches the keys on
  its own thread, without Lua, and the game thread asks once a frame. This covers `DCT.key`, the menus and the
  ModKit's own keys, also while a menu is open. A key with modifiers fires only when exactly those are held.
  Without the DLL, the keys use `RegisterKeyBind` as before. Thanks to 3vilGn0m3 for finding it

## v0.7.0 – 2026-12-16

- New (experimental): **native hooks** for DLL mods. A DLL can take over functions of the game, also C++ code that
  Lua can't reach: at the start of a function (inline, with MinHook) or in a class's table of virtual functions
  (vtable). C API in `native/dctmk_hooks.h`. Hooks, code patches and longer cables refuse each other's places.
  Guide: [docs/hooks.md](docs/hooks.md)
- New: `DCT.on_native(name, fn)` gets events that native hooks post, on the game thread; `DCT.native_hooks()` lists
  the hooks that are on
- New example mod ExampleHooks (disabled): its DLL hooks the native code of `DCTServerRack:GetRackTier` and reports
  every result to Lua
- When UE4SS restarts the Lua mods, the ModKit removes all native hooks; the mods set them again when they load
- `native/THIRD_PARTY_NOTICES.md` contains the license of MinHook (BSD 2-Clause)
- Fixed: `install.ps1` doubled lines of UE4SS's `mods.txt` when its keybinds comment was the first line

## v0.6.1 – 2026-12-15

- New: **Find a value** (Ctrl+F6), a menu in the game that searches every tweakable value (the same as the Ctrl+F8
  dump) with its value of now. A click copies it as a line for `tweaks/*.json` to the clipboard
- ExampleBuildables has an author in its `mod.json`
- `DCT.ui`: a text field (`m:input`), rows to click (`m:item`), lines of text (`m:text`) and `menu:refresh()`.
  While the player types into a field, the keys of mods (`DCT.key`) stay quiet

## v0.6.0 – 2026-12-15

- New buildables without code: `buildables/*.json` copies an existing buildable with its own name, description, price,
  refund, build menu tab, unlock level and picture. Placed objects get the new name
- New: `DCT.buildable(id)` and `DCT.placed(id)` for the build definition and the placed objects of a new buildable
- Own 3D models: `"model"` in `buildables/*.json` and `DCT.mesh` draw Wavefront OBJ files with their colours on placed
  objects and the build ghost. Guide: [docs/models.md](docs/models.md)
- New example mod ExampleBuildables (disabled): a fiber cabinet with its own model and picture
- Longer cables into single objects: `"max_cable_m"` in `buildables/*.json` and `DCT.cables.max_length`. The native
  helper hooks the game's seven cable length checks, including the cable in hand and plugging it in; only for mods
  approved in `DCTMods/code_patches.txt`. Based on GlasfaserSchrankNative by shinobiofgloom (MIT), with three more
  places found by measuring in game build 27393617
- Extra cable outputs: `"outputs"` in `buildables/*.json` and `DCT.ports.add` / `DCT.ports.count`. The ModKit gives
  buildables their outputs back while a save loads, early enough that cables stay on them, and sends `ports_restored`
- New: `DCT.on_begin_play(fn)` runs right after the BeginPlay of every actor, also while a save loads
- New (developer tool, off by default): `dctmk_mcp.exe`, an MCP server for AI assistants such as Claude Code. With
  `on` in `DCTMods/mcp.txt` they can look into the running game, run Lua there, start the tests of mods
  (`DCT.test`) and read the log. Guide: [docs/mcp.md](docs/mcp.md)
- New guide: [docs/coop.md](docs/coop.md) explains how to write mods for co-op

## v0.5.4 – 2026-12-14

- Changed: DLLs of mods run without a permission of the player. `DCTMods/dll_mods.txt` is no longer used. The log and Ctrl+F9 still
  show which DLLs are loaded. Only install mods with DLLs from people you trust

## v0.5.3 – 2026-12-14

- New (experimental): `DCT.ui` builds menus in the look of the game, with sections, switches, steppers and buttons. Only one
  menu of all mods can be open at a time. Guide: [docs/ui.md](docs/ui.md)
- New example mod ExampleMenu (disabled)

## v0.5.2 – 2026-12-14

- Fixed: when loading the mods took longer than 200 ms, the ModKit applied tweaks and code patches while it was still loading.
  Code patches then could fail, and some patches of a mod stayed off. `DCT.after`, `DCT.every` and all other timers now start when all
  mods are loaded
- Fixed: when the native helper gave no answer, the patches of a file that were already applied stayed active. They are undone now

## v0.5.1 – 2026-12-14

- Fixed: after loading another save, `DCT.game_state()`, `DCT.player()`, `DCT.world()`, `DCT.find` and `DCT.has_authority()` could
  use objects of the world before for up to a minute, and `DCT.find_all` returned them too. All now only use the current world
- Fixed: `DCT.find` and `DCT.find_all` returned objects that the game had already destroyed, until the engine cleaned them up
- `DCT.player()` returns the player at this PC. Before, the host of a co-op session could get another player (untested in co-op)

## v0.5.0 – 2026-12-14

- New (experimental): mods can bring their own DLLs in `dll/` and call their functions with `DCT.dll("MyMod.dll")`
- DLLs of mods are off until the player adds a line with the mod id and a checksum to `DCTMods/dll_mods.txt`. The line is in the
  log. A changed DLL needs a new permission
- Ctrl+F9 also shows the DLLs of all mods
- New example mod ExampleDll (disabled): C++ source, build script and the Lua side

## v0.4.0 – 2026-12-13

- New events `delivery_ordered` and `delivery_arrived`: mods can react when a supply order is placed and when it arrives
- `DCT.deliveries()` returns all supply orders that are on their way, with items, destination, express and auto

## v0.3.0 – 2026-12-13

- New hardware parts without code: `parts/*.json` copies an existing part and changes its name, price and values
- New example mod ExampleParts (disabled): a 512 GB RAM module
- `DCT.every`, `DCT.after` and the ModKit's own timers run on the game thread only. Before, they used a second thread
  that shares the Lua state with the game, which is the likely cause of Lua errors while a save loads
- Fixed: returning `true` from a `DCT.every` function did not stop the timer
- Fixed: tweaks and `DCT.set` crashed the game when they changed a text such as `DisplayName`
- `install.ps1` refuses UE4SS older than 4.0.0 and wrong UE4SS downloads before it changes anything
- README: all `mod.json` fields, how the load order is decided, and what runs without permission for code patches

## v0.2.1 – 2026-12-12

- Fixed: sometimes no mods were loaded at game start, without any message. The ModKit listed folders through `cmd.exe`
  and treated a failed call like an empty folder. It now reads folders directly with `dctmk_native.dll`
- If the native helper can't be used, `cmd.exe` is the fallback. Failed calls are noticed, repeated and logged
- Mod folders with umlauts or accents are found. Folders with names that Lua can't open are named in the log
- Mods load faster, because no `cmd.exe` is started any more

## v0.2.0 – 2026-12-12

- Code patches: mods can change game code in memory with `patches/*.json` (byte pattern search, original bytes are
  checked first, reversible, all-or-nothing per file). Off until the player lists the mod in `DCTMods/code_patches.txt`
- New native helper `dctmk_native.dll` (source, build script and offline test in `native/`)
- Ctrl+F9 also tests the native helper

## v0.1.0 – 2026-12-10

First public release. Tested with DataCenter Tycoon (UE 5.8) and UE4SS v4.0.0.

- Mod loader for `DCTMods/<Mod>/mod.json` with load order, dependencies, version checks and a per-mod
  multiplayer policy (`host_only` / `any`)
- Data mods via `tweaks/*.json`: `settings:`, `asset:` (with `*` wildcards) and `all:` targets;
  `set`, `mul`, `add`, `clamp`; originals are restored before every re-apply, so values never stack
- Lua API (`DCT`): events, spawn notifications, function hooks, timers, key binds, config, mod-to-mod exports
- Ctrl+F8 dumps all 32 settings classes and 190 data assets with their tweakable values
- Ctrl+F7 hot-reloads tweak files, Ctrl+F9 prints mod status
- PowerShell installer/uninstaller
- Example mods: ExampleHello, ExampleTweaks, ModKitSelfTest
