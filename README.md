# DCT ModKit – a modding interface for DataCenter Tycoon

A mod interface for **DataCenter Tycoon** (Unreal Engine 5.8). It runs as a layer on top of
[UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) and works at runtime through Unreal's reflection system. Optional code patches change the running process only.
The game's encrypted content packages are **not** touched.

> Unofficial community project. Not affiliated with or endorsed by the developer of DataCenter Tycoon.
>
> **Two kits, one name:** since game version 1.0.3 the game supports mods itself, and the developer offers a kit for Unreal
> Engine that is also called "DCT ModKit": [DataCenterTycoon-Modding](https://github.com/UndercoverLama/DataCenterTycoon-Modding).
> This one is the community ModKit for Lua, code patches and DLLs on UE4SS. The Steam Workshop does not accept Lua or DLLs,
> so mods that use them can't be published there.

**What you can do with it**

- **Data mods without code:** change prices, delivery times, interest rates, staff behaviour, failure rates and
  1,000+ other values with a JSON file.
- **New hardware parts without code:** add e.g. a 512 GB RAM module with a JSON file.
- **New buildables without code:** add a copy of a buildable with its own name, price, picture and 3D model.
- **Lua mods:** react to game events, hook game functions, add key binds and timers, read per-mod config files.
- **Code patches (experimental):** change hard-coded rules in memory. Off until the player approves the mod.
- **DLL mods (experimental):** call functions in your own DLL, written in C++ or another compiled language.
- **Mod management:** load order, dependencies with version checks, per-mod multiplayer policy, hot reload of
  data mods, and a dump of every tweakable value in the game.

## Installation

1. Download **UE4SS v4.0.0 or newer** (the first version that supports UE 5.8):
   <https://github.com/UE4SS-RE/RE-UE4SS/releases> → `UE4SS_v4.0.0.zip`
2. Download `DCTModKit-v0.9.2.zip` from the [Releases](../../releases) page and extract it.
3. In PowerShell, inside the extracted folder:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\install.ps1 -GamePath "C:\Program Files (x86)\Steam\steamapps\common\DataCenter Tycoon" -UE4SSZip "$HOME\Downloads\UE4SS_v4.0.0.zip"
   ```
   Use your own game folder (Steam → right-click the game → Manage → Browse local files).
   If UE4SS 4.0.0 or newer is already installed, leave out `-UE4SSZip`. UE4SS 3.x does not work: remove it first.
4. Start the game. `ue4ss\UE4SS.log` (next to the game's `.exe`) shows `[DCTModKit] ready`.

**Uninstall:** `.\install.ps1 -GamePath "..." -Uninstall` removes the ModKit; your mods in `DCTMods` are kept.
To remove UE4SS too, delete `dwmapi.dll` and the `ue4ss` folder in `AITycoon\Binaries\Win64`.

## In-game keys

| Key | Action |
|---|---|
| Ctrl+F6 | **Find a value:** search every tweakable value of the running game. Click one to copy it as a line for `tweaks/*.json` |
| Ctrl+F7 | Reload `tweaks/*.json` and `patches/*.json` of all mods (no restart needed) |
| Ctrl+F8 | Write every tweakable game value to `DCTMods/_dump/` |
| Ctrl+F9 | Print the status of all mods to the UE4SS log and test the code patch helper |

## Creating a mod

```
DataCenter Tycoon/
  DCTMods/
    load_order.txt          # optional: load order, "-Id" disables a mod
    MyMod/
      mod.json              # required
      main.lua              # optional: code
      preview.png           # optional: picture of the mod in the game's Mods page
      config.json           # optional: settings for players
      tweaks/*.json         # optional: value changes without code
      parts/*.json          # optional: new hardware parts without code
      buildables/*.json     # optional: new buildables without code
      patches/*.json        # optional: code patches (experimental)
      dll/*.dll             # optional: your own DLLs (experimental)
```

### mod.json

```json
{
  "id": "MyMod",
  "name": "My Mod",
  "version": "1.0.0",
  "author": "You",
  "description": "What it does",
  "min_modkit": "0.1.0",
  "requires": { "OtherMod": "1.2.0" },
  "load_after": ["YetAnotherMod"],
  "multiplayer": "host_only"
}
```

Only `mod.json` itself is required. All fields are optional, but set at least `id`, `name` and `version`.

| Field | Meaning |
|---|---|
| `id` | Unique name: letters, digits, `_` and `-`. Default: the folder name |
| `name`, `version`, `author`, `description` | Shown to players. `version` is also used for `requires` |
| `descriptions` | The description in other languages, e.g. `{ "de": "Was der Mod macht" }`. `description` is the fallback |
| `enabled` | `false` turns the mod off, whatever `load_order.txt` says. Default: `true` |
| `main` | Lua file to run, relative to the mod folder. Default: `main.lua` |
| `min_modkit` | Oldest ModKit version the mod works with |
| `requires` | Mods that must be loaded, with their minimum version (`""` = any version) |
| `load_after` | Mods that load before this one if they are installed |
| `multiplayer` | `host_only` (default) or `any`, see below |
| `settings` | Settings for players, see [below](#settings-for-players) |
| `language` | The game in another language, see [Translations of the game](#translations-of-the-game-language) |

### Picture and formatted description

The game's own Mods page lists the mods in `DCTMods` too, also those installed with the ModRack Launcher. It needs no code:

- **Picture:** put a `preview.png` (or `preview.jpg`) next to `mod.json`. Best square, 512 x 512, under 1 MB: the page shows
  it small. Without one, players see a puzzle piece. The file must be in the ZIP of your release.
- **Description:** the page understands Steam's BBCode in `description` and `descriptions`: `[h1]`, `[h2]`, `[h3]`, `[b]`,
  `[list]`, `[olist]`, `[*]` and `[hr][/hr]`. A line break in JSON is `\n`:

```json
"description": "[h2]What it does[/h2][list][*][b]Faster:[/b] you walk at 1.5x speed[*]Works in co-op as host[/list]"
```

Other places, like the launcher, may show the tags as text. So start with a plain sentence that says what the mod does.

**Load order:** `requires` and `load_after` always come first, then `load_order.txt`, then the alphabet. So a mod can
load later than its place in `load_order.txt` or in the launcher suggests.

`multiplayer`: with `host_only` (default) tweaks only apply in single player and for the host of a co-op
session. With `any` they also apply for players who join, e.g. for visual mods and build rules. Code patches follow the same setting. Lua code, parts
and DLLs run on every PC that has the mod. How to make a mod work in co-op: [docs/coop.md](docs/coop.md).

### Data mods: tweaks/*.json

Start by pressing **Ctrl+F6** in game and type a few words, e.g. `freight seconds`. The list shows matching values with
the value they have now. Click one and a line like
`{ "target": "settings:DCTSupplySettings", "set": { "FreightDeliverySeconds": 90 } }` is on the clipboard: paste it
into the `tweaks` list and change the number. **Ctrl+F8** writes all of them to `DCTMods/_dump/settings.json` and
`assets.json` instead.

```json
{
  "tweaks": [
    { "target": "asset:/Game/DCT/Data/DA_Build_ServerRack*", "mul": { "Cost": 0.8 } },
    { "target": "asset:/Game/DCT/Data/DA_Build_Ups.DA_Build_Ups", "set": { "Cost": 3000 } },
    { "target": "settings:DCTSupplySettings", "mul": { "FreightDeliverySeconds": 0.5 } },
    { "target": "settings:DCTMainframeSettings", "set": { "bBladeFailures": false } }
  ]
}
```

- **Targets:** `settings:<Class>` (game settings), `asset:<path>` (data assets such as buildables; `*` is a
  wildcard, e.g. `asset:/Game/DCT/Data/DA_Build_ServerRack*` for every rack tier), `all:<Class>` (every placed
  object of a class, including ones built later)
- **Operations**, applied in this order: `set`, `mul`, `add`, `clamp` (`[min, max]`)
- **Paths:** `A.B.C` for nested structs, `List[2].Value` for arrays (1-based), `List[*].Value` for every entry
  (needs `"min_modkit": "0.8.6"`)
- Original values are remembered. Ctrl+F7 and every map load first restore them and then apply the tweaks again,
  so `mul`/`add` never stack up.
- Players can switch a mod from `DCTMods` on in the game's Mods page too (game version 1.0.3 and later). The game then applies
  `tweaks/*.json` itself, and since ModKit 0.9.1 every value still counts once
- `//` comments and trailing commas are allowed.

### New hardware parts: parts/*.json

A new part is a copy of an existing one with its own name, price and values. Needs `"min_modkit": "0.3.0"`.

```json
{
  "parts": [
    {
      "id": "ram_512",
      "base": "ram_256",
      "name": "512 GB DDR5 ECC",
      "description": "RAM: 512 GB, 24 W.",
      "price": 4500,
      "set": { "RamGB": 512, "PowerWatts": 24 }
    }
  ]
}
```

| Field | Meaning |
|---|---|
| `id` | Required. Unique: small letters, digits and `_`, with the same prefix as `base` (e.g. `ram_`). Never change it after a release, because saves refer to it |
| `base` | Required. The part to copy, e.g. `ram_256`. The file names `DA_Part_<base>` are in `DCTMods/_dump/assets.json` (Ctrl+F8) |
| `name` | Required. Name in the game. A text, or one per language (see below) |
| `description`, `short_name` | Optional texts. Without `description`, the name is used |
| `price` | Optional whole number. Default: the price of `base` |
| `unlock_level` | Optional company level from which it can be bought in the rack menu. Without it, it can be bought from the start. Needs `"min_modkit": "0.8.3"` |
| `only_in`, `not_in` | Optional lists of racks it may or may not go into, by buildable name: the game's (`ServerRackT5`, `StorageRackS1`: the name after `DA_Build_`) or the `id` of a new buildable. A `*` at the end means "starts with", e.g. `StorageRack*`. See below. Needs `"min_modkit": "0.8.3"` |
| `set` | Optional values: `RamGB`, `RamNeedGB`, `PowerWatts`, `PsuCapacityWatts`, `PsuEfficiency`, `CpuMultiplier`, `TokensPerSecond`, `HashRate`, `MaxGpus`, `StorageTokens`, `RebuildSeconds`, `FaultTolerance`, `FailWeight`, `Tier`. The others stay as in `base` |

- The part looks like its base: same 3D model and icon.
- **Saves:** placed parts are stored in the save. In our test with RAM, a save that was loaded without the mod got the
  base part (256 GB) instead. Still tell players to back up their saves.
- **Texts per language:** every text (`name`, `description`, `short_name`) may be `{ "en": "512 GB RAM", "de": "512 GB RAM (DE)" }`
  with two-letter language codes. The game's language is used, else English, else the first language from a to z. It is
  picked at game start, so a language changed in the game's options shows after a restart. The same works in buildables.
  Needs `"min_modkit": "0.8.3"`.
- **Which rack takes which part:** `only_in` / `not_in` of a part and `only_parts` of a new rack are checked when a
  part goes into a rack's place: the game then refuses it with "This part does not fit in this rack". While a rack
  menu is open, its list does not show parts that would be refused. Rows show only a title, so they are matched by the
  parts' names; a row whose title belongs to two parts is hidden only when both are refused. The game's own rules
  (e.g. its storage array takes only tier-1 parts) still apply. Tested in single player.
- Parts are created at game start, so changes to `parts/*.json` need a restart. Ctrl+F9 shows the state of every part.
- Tweaks with a fitting target or wildcard also change the build price (`Cost`) of new parts.
- Tested with RAM in single player. Other part types and co-op are untested. Parts ignore `multiplayer`, so everyone in the session should use the same mod version.

### New buildables: buildables/*.json

A new buildable is a copy of an existing one with its own name, price, picture and place in the build menu. It places the
same object as its base. Needs `"min_modkit": "0.6.0"`.

```json
{
  "buildables": [
    {
      "id": "FiberSwitch",
      "base": "NetworkSwitch8",
      "name": "Fiber switch",
      "description": "Works like the Network switch 8.",
      "price": 900,
      "refund": 0.75,
      "unlock_level": 3,
      "picture": "picture.png"
    }
  ]
}
```

| Field | Meaning |
|---|---|
| `id` | Required. Unique: letters, digits and `_`. Never change it after a release, because saves refer to it |
| `base` | Required. The buildable to copy: the name after `DA_Build_`, e.g. `NetworkSwitch8` for `DA_Build_NetworkSwitch8`. The names are in `DCTMods/_dump/assets.json` (Ctrl+F8) |
| `name` | Required. Name in the build menu and of placed objects. A text, or one per language: `{ "en": "...", "de": "..." }` (see new parts) |
| `description` | Optional. Default: the description of `base` |
| `category` | Optional tab of the build menu as a text. A text that differs from the game's tab in the player's language makes a new tab, so for a tab of the game use `category_of` |
| `category_of` | Optional: the tab of another buildable of the game, with its translations, e.g. `NetworkSwitch12` for the cable management tab. Not together with `category`. Default: the tab of `base`. Needs `"min_modkit": "0.8.3"` |
| `price` | Optional whole number. Default: the price of `base` |
| `refund` | Optional share of the price you get back when you remove it, from `0` to `1`. Default: as `base` |
| `unlock_level` | Optional company level from which it can be built. Without it, it can be built from the start |
| `only_parts` | Optional, for racks: the parts its rack menu takes, by part id, e.g. `["drive_net*", "psu_*"]`. A `*` at the end means "starts with". Others are refused and not listed. Needs `"min_modkit": "0.8.3"` |
| `class` | Optional: the class of the placed object when it is not the one of `base`, e.g. `"/Script/AITycoon.DCTWaterMain"` for a second water main built from `WaterRepeater`, or a blueprint `"/Game/DCT/.../BP_X.BP_X_C"`. Set when the buildable is made, before any save loads, so a save never builds the base's class instead. Needs `"min_modkit": "0.8.4"` |
| `outside` | Optional: `true` lets it be built outside the game's build zones (`Placement.bIgnoreZones`), e.g. in a yard. Anywhere outside, so limit the place with `DCT.on_can_place`. For buildables of the game use a tweak: `"set": { "Placement.bIgnoreZones": true }`. Needs `"min_modkit": "0.8.4"` |
| `picture` | Optional `.png` or `.jpg` in the mod folder for the card in the build menu, best square, at most 2048 x 2048. Default: the picture of `base` |
| `model` | Optional own 3D model, an `.obj` file in the mod folder. See [Own 3D models](docs/models.md) |
| `max_cable_m` | Optional longest cable into this object in metres (1 to 1000). See [Longer cables](#longer-cables-experimental) |
| `outputs` | Optional number of cable outputs (1 to 128) for a base with outputs, e.g. a switch. See [Extra cable outputs](#extra-cable-outputs) |
| `footprint` | Optional space the game keeps free for the object when building: `"model"` takes the size of the model, or `{ "size": [x, y, z], "center": [x, y, z] }` in cm (without `center` it stands on the floor). Needs `"min_modkit": "0.8.1"` |
| `set` | Optional values of the placed objects, e.g. `{ "CapacityKW": 400 }` for a transformer that carries 400 kW. Numbers, `true`/`false` or texts; paths like `"Runtime.Something"` work too. The ModKit checks them once a second and sets them again whenever the game puts its own value back, e.g. after loading a save. Needs `"min_modkit": "0.8.1"` |

- The buildable shows up in the build menu right after its base.
- Placed objects get the new name. `DCT.placed(id)` returns them, and `DCT.buildable(id)` returns the build definition.
- **Saves:** placed objects are stored with the new buildable. If a save is loaded without the mod, they are gone, and once
  the game saves, they are lost for good, also their cables. Tell players to back up their saves before they remove the mod.
- Buildables are created at game start, so changes to `buildables/*.json` need a restart. Ctrl+F9 shows the state of every buildable.
- Tested in single player with a copy of the Network switch 8: menu, price, unlock level, picture, model, name, save and load.
  `category` works in game too (reported by Void Smasher). `refund` is not tested in game yet, and co-op is untested. Buildables ignore `multiplayer`, so everyone in the
  session should use the same mod version.

### Translations of the game: language

A mod can show the game's own texts in a language the game does not have. It needs no code:

```json
{
  "id": "ThaiLanguage",
  "name": "Thai language",
  "version": "1.0.0",
  "min_modkit": "0.9.0",
  "multiplayer": "any",
  "language": { "culture": "th", "file": "th.po", "font": "MyThaiFont.ttf" }
}
```

| Field | Meaning |
|---|---|
| `culture` | Required. Language code: `th`, `nl`, `sv`, ... The game's own languages can't be replaced, but a variant can change single texts: with `de-AT` or `en-GB` all other texts stay German or English |
| `file` | Required. The translation as a `.po` file, UTF-8, made with Poedit or a similar tool |
| `font` | Optional `.ttf` or `.otf` for letters the game's font does not have, such as Thai. Without it they are not shown at all. Only ship a font whose license allows it |

- **The .po file** is made from the game's English texts: [translations/Game.po](https://github.com/ModworksDCT/DCTModKit/blob/main/translations/Game.po).
  They belong to the game's developer: use them only for translations of the game. Keep `msgctxt` and `msgid` as they are and fill in `msgstr`. Keep
  placeholders such as `{0}` too. Texts that are missing, empty or marked as fuzzy stay English.
- **After a game update**, texts whose English changed show in English again until the translation is updated.
- **The language is on while the mod is on.** The game's settings are not changed. A player who picks another language in the game's
  options gets that one until the next start. The new language does not show up in the options.
- Only one mod can set the language: the first one in the load order. Changes need a restart of the game.
- The ModKit writes the texts to `AITycoon/Content/Localization/Game/<culture>/Game.locres` in the game folder. The file does nothing
  without the mod and can be deleted.
- Ctrl+F9 shows the language and how many texts are translated.

### Code mods: main.lua

Every mod gets its own `DCT` object. Errors in one mod are logged and never stop the others.

```lua
local cfg = DCT.config({ factor = 2 })        -- reads config.json, with defaults

DCT.on("game_ready", function(game_state) DCT.log("save loaded") end)
DCT.on_spawn("DCTServerRack", function(rack) DCT.log("rack built") end)
DCT.key("F6", { "CONTROL" }, function() DCT.log("%d racks", #DCT.find_all("DCTServerRack")) end)
DCT.every(5000, function() --[[ every 5 s ]] end)
DCT.tweak({ target = "settings:DCTLoanSettings", mul = { LateInterestPerMinute = 1 / cfg.factor } })
```

| Function | Purpose |
|---|---|
| `DCT.log(fmt, ...)`, `DCT.warn` | Write to the UE4SS log, prefixed with the mod id |
| `DCT.on(event, fn)`, `DCT.emit(event, ...)` | Events (see below), including your own |
| `DCT.on_spawn(class, fn)` | Called for every new object of the class |
| `DCT.hook(function_path, pre, post)` | Hook a reflected game function |
| `DCT.unhook(function_path)` | Switches this mod's handlers on that function off. A later `DCT.hook` works again |
| `DCT.every(ms, fn)`, `DCT.after(ms, fn)` | Timers on the game thread, repeated or once. Return `true` from `fn` to stop `every`; an error is logged and the timer goes on. They start when all mods are loaded |
| `DCT.key(key, {modifiers}, fn)` | Key binds. `fn` runs on the game thread, and only when exactly these modifiers are held. Use it instead of UE4SS' `RegisterKeyBind`, which runs on a second thread and can crash the game together with a hook |
| `DCT.find(class)`, `DCT.find_all(class)` | Find objects in the current world. Destroyed objects are left out, objects without a world, such as assets, are included |
| `DCT.settings(class)`, `DCT.object(path)` | Settings default object / an asset |
| `DCT.get(obj, path)`, `DCT.set(obj, path, value)` | Read / write properties |
| `DCT.value(v)` | FString/FName/FText → Lua string |
| `DCT.game_state()`, `DCT.player()`, `DCT.world()` | Game state, the player at this PC, and the current world. `nil` if there is none, e.g. in the main menu. Ask again after a load instead of keeping them |
| `DCT.deliveries()` | Supply orders on their way (see Deliveries below) |
| `DCT.buildable(id)`, `DCT.placed(id)` | Build definition and placed objects of a new buildable, see [New buildables](#new-buildables-buildablesjson) |
| `DCT.built(what)` | Everything the player built, or only `what` (as in `DCT.place`): a list of `{ actor, name, id, definition, paid, at }`. `name` is the game's definition (`"DA_Build_Ups"`), `id` the id of a new buildable, `at = { x, y, z, yaw }` fits `DCT.place`. It goes through the whole list each time: not for every frame. Needs `"min_modkit": "0.8.6"` |
| `DCT.rack(actor)` | What a server rack does, `nil` if it is none: `status` (`off`, `missing_parts`, `psu_overloaded`, `no_power`, `running`, `throttled`, `no_network`, `network_outage`), `running`, `on`, `name`, `tier`, `mode`, `group`, `project`, `tokens_per_second`, `cost_per_second`. Why it is slow: `cause` (e.g. `power_overloaded`, `no_cooling`, `air_filter`), `device` (the machine to blame), `output` (0 to 1), `lost_tokens_per_second`, `job` (the repair it waits for). `power`, `cooling` and `network` have `source` and `factor`, the first two also `demand_kw` and `supply_kw`. Anything the game does not say is `nil`. Only reads. All racks: `DCT.find_all("DCTServerRack")`. Needs `"min_modkit": "0.8.6"` |
| `DCT.mesh.load`, `apply`, `look_of` | Own 3D models from OBJ files, see [Own 3D models](docs/models.md) |
| `DCT.cables.max_length(obj, m)`, `max_length_of(obj)` | Longer cable into one object, see [Longer cables](#longer-cables-experimental) |
| `DCT.ports.add(obj, n, opts)`, `DCT.ports.count(obj)` | Extra cable outputs, see [Extra cable outputs](#extra-cable-outputs) |
| `DCT.ports.set_active(obj, n, on)`, `DCT.ports.is_active(obj, n)` | Switch output `n` (1 = first) off or on: an output that is off can't be seen and takes no cable, e.g. until the player bought it. A cable that is already in stays in. Not saved: set it again after a load |
| `DCT.cables.refresh(obj)` | Has the game lay again every cable into or out of `obj` whose end is more than 15 cm from its socket, e.g. after a mod moved a socket. Returns how many |
| `DCT.cables.look(obj, { color, plug, radius })` | Colour (`{r, g, b}`, 0 to 1) of the cable into an object and of its plugs, radius in cm (the game's cables 0.9). Kept when the game draws the cable anew; `radius` takes effect then. Loading a save drops all looks: set them again, e.g. in `game_ready`. `nil` gives back the game's look |
| `DCT.test(name, fn)` | A test an AI assistant can run in the game, see [AI assistants (MCP)](docs/mcp.md) |
| `DCT.on_begin_play(fn)` | `fn(actor)` right after the BeginPlay of every actor, also while a save loads. Keep it short |
| `DCT.has_authority()` | `true` in single player and for the host, and while no world is loaded. See [Co-op](docs/coop.md) |
| `DCT.valid(obj)` | `true` if the object exists and is not destroyed. UE4SS' own `obj:IsValid()` still accepts destroyed objects for up to a minute |
| `DCT.level()` | The company level (the same for all players of a co-op game), `nil` without a save |
| `DCT.toast(text, kind)` | A message in the game's notification corner, on this PC only. `kind`: `info` (default), `success`, `warning`, `error`. All mods share one queue, 0.7 s apart, because the game merges messages of the same moment |
| `DCT.language()` | The language the game shows, as two letters: `"en"`, `"de"`, ... (`"en"` if it can't be read) |
| `DCT.game_uses_e()` | `true` and why (`"cable"`, `"socket"`, `"menu"`) while E belongs to the game: the player carries a cable, looks at a cable socket, or the mouse cursor shows. Ask it before opening an own menu on E |
| `DCT.aim(opts)` | What the player looks at: `actor, info`. `info` has `location`, `distance`, `component`, `placed` (the built thing it belongs to, a part counts as its rack) and `socket` (`true` on a cable socket). `opts.reach` in cm (default: the game's reach); `opts.through = true`: the first built thing behind walls and other objects |
| `DCT.placed_owner(actor)` | The built thing an actor belongs to, or `nil` |
| `DCT.on_can_place(fn)` | A veto on building: `fn(request)` returns `nil` to allow, or the text the player sees. `request` has `Definition`, `Transform`, `Builder` and `MoveTarget` (set while moving). It runs every frame while the player holds a preview: keep it quick. The first veto wins |
| `DCT.money()` | The company's money, `nil` without a save |
| `DCT.add_money(amount, category)`, `DCT.spend_money(amount, category)` | Host only (`false` for a guest). `spend_money` pays only what the company can afford and returns `true` when paid. `category` as in the finance overview: `other` (default), `sales`, `construction`, `hardware`, `power`, `cooling`, `staff`, ... |
| `DCT.place(what, at, opts)` | Asks the game to build an object like the player would: the game checks the spot, charges its price and saves the object with its cables. `what`: a buildable id, a game definition (`"DA_Build_StorageRackS1"`) or its object; `at = { x =, y =, z =, yaw = }` in cm. On the grid by default: the ModKit moves the spot to the game's own grid place for that object. `opts.grid = false` places freely, `opts.any_level = true` before the unlock level, `opts.done(actor, why)` comes with the new object or with `nil` and the game's reason (e.g. `"Grid placement only - switch to grid"`). Host only. Idea from the mod Outdoor Area |
| `DCT.move(actor, at, opts)` | Moves a built object like the player would, with its cables: `at = { x =, y =, z =, yaw = }` in cm, what is left out stays. On the grid by default, `opts.grid = false` moves freely. Returns `true` when asked, or `false` and the game's reason (e.g. `"Space is blocked"`). `opts.done(ok, why)` comes a moment later, when the object stands there. Works from any distance. Host only. Needs `"min_modkit": "0.8.7"` |
| `DCT.remove(actor, opts)` | Demolishes a built object like the player would: the game gives the money back. A rack with parts in it is only sold with `opts.contents = true`, parts included; otherwise you get `false` and why. Return values and `opts.done` as for `DCT.move`. There is no way back, so ask the player first. Host only. Needs `"min_modkit": "0.8.7"` |
| `DCT.prompt(actor, opts)` | The game's own E prompt with outline on an actor of your mod, e.g. from `DCT.block`: `{ action = "Open", name = "Vault", fn = function(actor, by) end }`. `by` is the player character. `hold = 1.5`: E has to be held that many seconds. `part`: the name of the mesh to look at, if it is not `StaticMeshComponent` or `ArtMesh`. One prompt per actor, so not for machines that have one already. Returns a handle: `handle.text(action, name)`, `handle.enable(false)`, `handle.remove()`. Only on this PC and gone after a load: add it again in `game_ready`. Way of doing it from Office Cat by EvilGnome93 (MIT). Needs `"min_modkit": "0.8.7"` |
| `DCT.block(x1, y1, z1, x2, y2, z2, opts)` | A box from corner to corner, in cm along the world's axes, for walls, floors, fences or signs a mod builds itself. `opts`: `color` (`{r, g, b}`, default grey), `glow = true` (shines, no shadow, no collision), `solid = false` (walk through), `hidden = true` (only its collision: an invisible wall), `shadow = false`, `group` (a name for `DCT.blocks_clear`). Returns the actor. Only on this PC and only for the world in play: nothing is saved or sent, so build it again in `game_ready` and on every player's PC. Needs `"min_modkit": "0.8.4"` |
| `DCT.shape(mesh, {x, y, z}, {sx, sy, sz}, opts)` | One of the engine's basic shapes (`"Cube"`, `"Sphere"`, `"Cylinder"`, `"Cone"`, `"Plane"`) around its middle, size in cm. Same `opts` as `DCT.block`, plus `rot = { yaw, pitch, roll }`. Shapes of the same colour share one material, so hundreds stay cheap. Needs `"min_modkit": "0.8.4"` |
| `DCT.blocks_clear(group)`, `DCT.blocks_count(group)` | Removes (or counts) this mod's blocks and shapes, all or those of one group. Loading a save forgets them: the world they stood in is gone. Needs `"min_modkit": "0.8.4"` |
| `DCT.text(text, {x, y, z}, opts)` | Block letters (A–Z, 0–9, `$ . , - : ! / +`), standing upright with their middle at x, y and their foot at z. `opts`: `facing` (the yaw the letters look to, where the reader stands; 0 = toward +X), `height` (cm, default 50), `depth` (cm, default 2), and `color`, `glow`, `group` as for `DCT.block`. No collision unless `solid = true`. Returns the list of actors. Needs `"min_modkit": "0.8.4"` |
| `DCT.door(actors, opts)` | Makes actors (e.g. from `DCT.block`) a door that opens by itself while somebody stands in `near = { x1, y1, x2, y2 }`, and closes again. `slide = { x, y, z }` (cm it moves) or `swing = { hinge = { x, y }, angle = 90 }`. `seconds` (default 1), `who` (classes that open it, default `{ "Pawn" }`: players and staff; add `"DCTFreightTruck"` for lorries). Returns a handle: `handle.open(true)` / `open(false)` forces it, `open(nil)` lets it go by itself again, `handle.remove()`. Only on this PC, like the blocks. Needs `"min_modkit": "0.8.4"` |
| `DCT.staff_area({ x1, y1, x2, y2 })` | Staff also work and walk there (cm, world), e.g. in an office the mod built: the hall's area (`DCTLocation.Size`) and the level's navigation bounds are stretched over it, and put back when no mod wants more (`DCT.staff_area(nil)`). The hall's area starts at its east wall, so it only grows west and to both sides. The game gives a desk outside the area to a new employee all the same, who then stands and waits: call it before staff need the place. Tested in game 2026-12-17 west and south of the hall. Not saved: ask again in `game_ready` after every load. Way of doing it from "The Office" by p0st21 (MIT). Needs `"min_modkit": "0.8.4"` |
| `DCT.add_paid(obj, amount)`, `DCT.paid(obj)` | What the player paid for a built object; demolishing gives (a share of) it back. `add_paid` adds an upgrade bought later, so it comes back too. Host only, returns the new sum or `nil` |
| `DCT.tweak(entry)` | A tweak from Lua, same format as the JSON |
| `DCT.untweak()` | Takes back all tweaks of this mod, from Lua and from `tweaks/*.json`, so the game's values return. Returns how many |
| `DCT.reapply()` | Applies all tweaks again, starting from the game's values |
| `DCT.reload()` | Like Ctrl+F7: reads `tweaks/*.json` and `patches/*.json` of all mods again, then sends `data_reloaded`. Don't call it from `data_reloaded` |
| `DCT.patch_state()` | `{ approved, groups = { { file, state, error } } }` for this mod's code patches. `state`: `loaded`, `active` or `failed` |
| `DCT.config(defaults)`, `DCT.save_config(t)` | The mod's `config.json` |
| `DCT.dll(file)` | Loads a DLL from the mod's `dll` folder, see [DLL mods](#dll-mods-dlldll-experimental) |
| `DCT.on_native(name, fn)`, `DCT.native_hooks()` | Events from native hooks of your DLL, and the hooks that are on, see [Native hooks](docs/hooks.md) |
| `DCT.ui.menu`, `text`, `box`, `style` | Menus in the look of the game, see [In-game UI](docs/ui.md) |
| `DCT.export(t)`, `DCT.import(id)`, `DCT.is_loaded(id)` | Cooperation between mods |
| `DCT.json.decode/encode`, `DCT.json.array(t)` | JSON; `array` marks a table as a list so it is written as `[]` even when empty |
| `require("module")` | Looks for `module.lua` in the mod's own folder first |

#### Pitfalls

Seen in the game. Thanks to 3vilGn0m3 and Shinobi for several of them.

- **Nothing in the main menu:** don't load or change game objects before `game_ready`. In one mod that froze the game.
- **Instanced meshes:** don't move single instances, such as the rails of a cable tray. That was followed by a graphics
  card crash when the object was picked up, and the game undoes it when it rebuilds the object. Change the whole
  component instead.
- **The build preview:** ask `DCT.player().Builder` for the one the player holds (`:IsSessionActive()`, `.Preview`).
  An old preview can stay in memory for minutes after placing.
- **Destroyed objects** stay in memory for up to a minute: check them with `DCT.valid(obj)`.
- **Empty object references:** calling a method such as `GetFName()` on an empty reference (for example
  `Builder.Definition` while the player moves something) can crash the game, and `pcall` does not catch it. Check
  with `DCT.valid` first.
- **Buildables stand on the floor:** the game puts everything on the grid at floor height, wherever the player aims.
  Things that hang, like the game's cable trays, set their height themselves.
- **Key binds:** use `DCT.key`, not UE4SS' `RegisterKeyBind`, which runs on a second thread.
- **An own menu on E:** the game uses E to take and plug cables. Open the menu only when `DCT.game_uses_e()` is
  `false`, or the player can't plug a cable at your object.
- **Toasts:** the game merges notifications that come in the same moment, so only the last ones show. `DCT.toast` waits
  between them.
- **Stacking:** switching `Placement.bAllowStacking` off while the player aims does not stop a stack from growing.

#### In-game UI (experimental)

`DCT.ui` builds menus in the look of the game, with the game's own colours and font. Needs `"min_modkit": "0.5.3"`;
the text field, rows to click and `menu:refresh()` need `"min_modkit": "0.6.1"`.
The guide is in [docs/ui.md](docs/ui.md), and ExampleMenu shows a small menu. Not tested in co-op yet.

#### Settings for players

The [ModRack Launcher](https://github.com/ModworksDCT/DCT-Launcher) (formerly DCT Launcher, 0.3.0 or newer) shows a settings window for your mod if you
describe the settings in `mod.json`. It writes the values to `config.json`, so `DCT.config()` reads them as usual.

```json
"settings": [
  { "key": "stacking", "type": "bool", "default": true, "label": { "en": "Stack shelves", "de": "Regale stapeln" } },
  { "key": "lane_width", "type": "number", "default": 25, "min": 20, "max": 25, "step": 1, "unit": "cm",
    "label": { "en": "Cable lane width", "de": "Breite der Kabelspur" },
    "help": { "en": "The game itself uses 20 cm.", "de": "Das Spiel selbst nutzt 20 cm." } },
  { "key": "lang", "type": "choice", "default": "auto", "label": { "en": "Language", "de": "Sprache" },
    "options": [ { "value": "auto", "label": { "en": "Like the game", "de": "Wie im Spiel" } }, "en", "de" ] },
  { "key": "menu_key", "type": "key", "default": "F6", "label": { "en": "Menu key", "de": "Menütaste" } }
]
```

| Field | Meaning |
|---|---|
| `key` | Name in `config.json`. `table.name` reaches into a table |
| `type` | `bool`, `number` (needs `min` and `max`, optional `step` and `unit`), `choice` (needs `options`) or `key` (key name for `DCT.key`) |
| `default` | Required, and must be an allowed value. Use the same default in `DCT.config()` |
| `label`, `help` | One text, or one per language. The launcher uses the Windows display language, otherwise English |

- Players can only choose allowed values. Settings you don't list stay hidden, and the launcher does not touch them.
- The limits only apply in the launcher. Players can still edit `config.json` by hand, so check critical values in Lua too.
- If you use `table.name`, list every value of that table or use a top-level key instead: a table in `config.json`
  replaces the whole default table.
- "Check this mod" in DCT Launcher 0.10 and older names mistakes in the list. Older launchers and the ModKit ignore `settings`.

**Defaults:** put a complete, working set of defaults into `DCT.config(defaults)`. `config.json` may be missing (DCT Launcher
0.10 and older leave it out when they pack a mod) or come from an older version without your newest settings. Only the
top level is merged: a table in `config.json` replaces the whole default table. Their "Pack as ZIP" also leaves out files and
folders that start with a dot, so an empty folder that only holds `.gitkeep` is not in the ZIP.

**Events:** `mods_loaded`, `map_loaded(world)`, `game_ready(game_state)`, `tweaks_applied(n)`, `ports_restored(obj, id, at_load)`,
`data_reloaded`, `level_up(new_level, old_level)` (not when a save loads), `save_loaded(slot, name)`, `game_saved(slot)` (see [Data per save](#data-per-save)), `spawn:<Class>(obj)`, `delivery_ordered(delivery)`, `delivery_arrived(delivery)`.

**Deliveries** (ModKit 0.4.0 or newer, so set `"min_modkit": "0.4.0"`):

```lua
DCT.on("delivery_arrived", function(d)
  for _, line in ipairs(d.items) do DCT.log("%s x%d arrived at %s", line.item, line.count, d.destination) end
end)
```

- A delivery has `id`, `items` (a list of `{ item, count }`), `destination` (`parcel_station`, `freight_dock` or `bot_hub`),
  `express` and `auto` (both `true` or `false`).
- `DCT.deliveries()` returns all deliveries on their way, or `nil` while no game is running.
- The ModKit looks once per second, so events can come up to a second late. Orders that are already in a save when it
  loads only fire `delivery_arrived`.
- An order counts as arrived when the game removes it from its list of open orders. At the parcel station that is when the
  items are in the tray. If the tray is full, the order keeps waiting and has not arrived yet. With a freight truck it is
  when the truck reaches the dock, before all crates are unloaded. Crates for the bot hub also come by truck.
- Tested in game with the parcel station and one truck for the bot hub. Trucks for the freight dock and co-op are untested.

Parameters in `DCT.hook` callbacks arrive wrapped; get the value with `:get()`, e.g.
`function(self, amount) local rack = self:get() end`.

**What can be hooked (tested in game):** `DCT.hook` only sees calls that go through reflection: UI/Blueprint
calls, delegates, `OnRep_*` functions and network RPCs. Plain C++ calls inside the game are invisible to it. Of
30 hooked `DCTServerRack` functions, only `HandleBuildRegistryChanged` fired during testing. Good entry points are
the ~60 `Server*` RPCs on `DCTPlayerController`, since every player action goes through them, e.g.
`ServerOrderSupplies`, `ServerHireStaff`, `ServerTakeLoan`, `ServerRepayLoan`, `ServerRenameRack`,
`ServerSetRackMode`, `ServerSellEverything`. Callable from Lua are e.g. `DCT.game_state():GetCompanyMoney()`,
`:CanAfford(n)` and `:GetRevenuePerSecond()`.

**`all:` and `on_spawn` include subclasses:** `all:DCTServerRack` also hits storage racks
(`BP_DCT_StorageRackS1`). `on_spawn` also fires for objects created while a save is loading, not only for newly
built ones. Use the game's own class (`DCTDistributor`, `DCTServerRack`): with a blueprint class such as
`BP_DCT_NetworkSwitch8_C`, `on_spawn` did not fire while a save loaded (game build 27393617).

To find more function names, enable the header dump in `UE4SS-settings.ini` and press Ctrl+H / Ctrl+J in game.

### Data per save

A mod can keep its own values with the save they belong to, e.g. upgrades the player bought for a built object.
Needs `"min_modkit": "0.8.2"`.

```lua
DCT.save_data()   -- once when main.lua loads: this starts the watch
DCT.on("save_loaded", function(slot, name)
  local data = DCT.save_data()          -- this save's table: change it whenever you like
  data.upgrades = data.upgrades or {}
end)
```

- `DCT.save_data()` gives the table of the save in play, `nil` without a game. The ModKit writes it to
  `DCTMods/_saves/<mod id>/<slot>.json` each time the game saves (also autosaves), and reads it when that save loads.
  Not in the mod's own folder: a launcher replaces that folder when the mod is updated. A full reset of the launcher
  ("Remove everything") deletes the whole `DCTMods` folder, and `_saves` with it.
  Values: what JSON holds (tables, strings, numbers, true/false). Keys are text in JSON: since 0.8.3 a key that is a
  whole number (`t[5]`, a list with gaps) comes back as a number; other keys stay text. Keys of objects in the world:
  their place, not their name, which changes with every game start.
- The file is written safely: a new file first, then swapped; the one before stays as `<slot>.json.bak`. A file that
  can't be read is never written over: it is kept as `<slot>.broken-<time>.json` and the mod starts empty (0.8.3).
- `DCT.save_slot()` gives `slot, name`, e.g. `"DCT_20261213202729_Testing", "Testing"`, or `nil` for a new game.
- `save_loaded(slot, name)` comes right before `game_ready`; `game_saved(slot)` right after the game saved, before the
  ModKit writes the data.
- What is not saved is lost, like in the game: after loading without saving, the data is that of the last save.
- A new game has no slot until its first save. Its data stays in memory until then.
- Only the host writes. Guests get `nil` for the slot and an empty table (0.8.3).
- The save in play is found by level and money. When two saves fit equally well, there is no slot for that game and
  the log says so. A menu that lists saves is never taken for "the game saved" (0.8.3).
- A save that was not recognised when it loaded gets its slot at the first save. Its data so far started empty, so when
  that slot has data already, the two are joined instead of written over (0.8.8). Lists get the new entries added, other
  tables go key by key, and a single value of the game wins; a list of numbers only, like a place, counts as a single
  value. The file as it was stays as `<slot>.before-<time>.json`. `save_loaded(slot, name)` then comes a second time, right
  before `game_saved`: read your data from `DCT.save_data()` again there (0.8.9).

**Marks** are for yes/no states such as "bought" or "unlocked", and they also work in co-op:

```lua
if not DCT.has_mark("yard_bought") and DCT.spend_money(45000000, "location") then DCT.mark("yard_bought") end
```

- `DCT.mark(name)` puts `Mod_<mod id>_<name>` into the game's own list of XP marks; `true` when it is there. Host only.
  `DCT.has_mark(name)` works for everybody. Names: letters, digits and `_`.
- The mark is in the save file itself (it moves and is backed up with it), and the game sends the list to every co-op
  player. It can't be taken back. Idea from the mod Outdoor Area; The Office uses the same list.

How it works: the game does not tell which save is in play. It reads every save it loads, writes or lists into an
object with its slot, name, level and money; the ModKit compares those with the running game (a save: level equal,
money within 0.2 %; a load: the newest fitting one of the last 3 minutes). The game's own backups (`Backup_...`) are
left out. Thanks to Shinobi, whose Fiber Cabinet mod found this way. Tested with game build 27393617: load, save and
load again keep the values, with all saves listed in the main menu.

### Extra cable outputs

Switches and other distributors can get more cable outputs than their model has. Needs `"min_modkit": "0.6.0"`.

- In `buildables/*.json`: `"outputs": 30`. Every placed object of that buildable gets 30 outputs, also after loading.
  The event `ports_restored(obj, id, at_load)` follows each time the ModKit gave an object its outputs.
- From Lua: `DCT.ports.add(actor, 30)` gives an object 30 outputs in all and returns how many it added; it never removes
  any. A new output is a copy of the last one (kind, socket, look, colour), 8 cm above the one before. With
  `{ at = { {x=0, y=10, z=40}, ... } }` the new outputs go to these places (cm, relative to the object), with
  `{ step = 12 }` they are stacked 12 cm apart. `DCT.ports.count(actor)` gives the number of outputs.

**Loading:** the game does not save added outputs. When a save loads, it moves a cable on an added output down to the
object's last own output, unless the outputs are there again right after the object's BeginPlay. Timers, `game_ready`
and `on_spawn` are too late. For buildables with `"outputs"` the ModKit does this itself. A mod that adds outputs with
`DCT.ports.add` must add them in `DCT.on_begin_play` and remember itself which objects get them. The object's place is
a good key; its name changes with every game start. Measured with game build 27393617 in single player: the cable stays
on output 14 after loading. Co-op is untested.

### Longer cables (experimental)

The game allows 20 m per cable (or what `MaxCableLength` says). A mod can give single objects a longer maximum for
the cable that feeds them, for example a fiber uplink of 60 m. Needs `"min_modkit": "0.6.0"`.

- In `buildables/*.json`: `"max_cable_m": 60`. Every placed object of that buildable gets it, also after loading.
- From Lua: `DCT.cables.max_length(actor, 60)` returns `true`, or `false` and the reason. `nil` removes it again.
  `DCT.cables.max_length_of(actor)` gives the value or `nil`.

The value is a tag `DCTMK_MaxCable_60` on the object itself and on its `InputRoute`. The ModKit's native helper
changes the seven places that read the maximum: route planner, the check when a cable is laid, the cable in the
player's hand while it is aimed at a socket, pressing E to plug it in, and the cable tool's display and info window.
A cable into a marked object may then be as long as its tag says, also a cable that starts at the marked object's
input. Cables only get longer: a smaller value than the game's has no effect. Objects without the tag are not changed.

This changes game code, so it works only after the player approved the mod in `DCTMods/code_patches.txt`, like code
patches. Without approval cables stay at the game's length. The ModKit finds the places by their code and checks the
bytes before it changes them; it does not depend on a code patch of the mod, and it is kept up to date with new game
builds. Tested with game build 27393617 in single player: a 28 m cable into a fiber switch with 60 m plugs in, the info
window shows 60 m, and other switches keep 20 m (also for a cable that starts at the fiber switch's output). Co-op is
untested; it needs the host's approval.

The places and the idea come from GlasfaserSchrankNative by shinobiofgloom (MIT License, see
[native/THIRD_PARTY_NOTICES.md](native/THIRD_PARTY_NOTICES.md)).

### Code patches: patches/*.json (experimental)

For rules that are hard-coded in the game. Needs `"min_modkit": "0.2.0"`. The bytes below are only an illustration:

```json
{ "patches": [ {
    "name": "Short description",
    "find":    "84 C0 74 ?? 48 8B 5C 24 30",
    "offset":  2,
    "expect":  "74",
    "replace": "EB"
} ] }
```

- `find` must match **exactly once** in the game's code (`??` = any byte, at least 6 fixed bytes).
- `offset` counts from the start of the match. `expect` and `replace` have the same length (max. 64 bytes) and lie inside `find`.
- If anything does not match, nothing is changed and the reason is logged. All patches in one file are applied together or not at all.
- Only the running process is changed, never a file. Ctrl+F7 undoes and re-applies patches.

**Players:** code patches are off by default. To allow them, add the mod id as a line to `DCTMods/code_patches.txt`.
Only do this for mods you trust: a wrong patch can crash the game or damage a save, so back up your saves first.
Without this permission only the code patches stay off. The mod's tweaks and Lua code still run. To turn off the whole
mod, add `-ModId` to `load_order.txt`.

`dctmk_native.dll` is not signed and changes code of a running program, so some antivirus tools may flag it.
It is loaded at every game start to read the mod folders. It only changes game code for mods you approved.
If it is missing or blocked, the ModKit reads the folders with `cmd.exe`, and code patches and DLLs of mods stay off.
The helper DLL is built from [`native/`](native) with `native/build.ps1` (Visual Studio 2022 C++ Build Tools).

### DLL mods: dll/*.dll (experimental)

For things Lua can't do or is too slow for. Needs `"min_modkit": "0.5.0"`. Put your DLL into the `dll` folder of your mod
and load it from `main.lua`:

```lua
local lib, reason = DCT.dll("MyMod.dll")
if not lib then
  DCT.log("running without the DLL: %s", reason)   -- missing or broken
  return
end
DCT.log("%s", lib.call("greet", "datacenter"))
```

A function that Lua may call takes one text and returns one text:

```cpp
#include <string>

extern "C" __declspec(dllexport) const char* greet(const char* text) {
  static std::string out;
  out = std::string("Hello ") + text;
  return out.c_str();
}
```

- `DCT.dll(file)` returns an object, or `nil` and the reason. Always handle `nil`: the DLL can be missing or blocked by an
  antivirus tool, and ModKit 0.5.0 to 0.5.3 need a permission of the player.
- `lib.call(name, text)` returns the text, or `nil` if the function returned `nullptr`. If the call failed, the second result
  is the reason. Use `DCT.json.encode` and `DCT.json.decode` for more than one value.
- Text is UTF-8 without zero bytes, and an answer can be up to 16 MB long. The ModKit copies the answer at once, so a static
  string is fine. The argument is only valid during the call.
- One call takes several milliseconds (about 7 ms in our test), because the ModKit exchanges the text through a file. Don't call a function every frame. Let it do
  a big piece of work at once.
- Calls run on the thread that runs your Lua code, so the game waits until the function returns. Use your own thread for long
  work, and never touch game objects from that thread.
- Build for **64-bit** and link the C++ runtime statically (`/MT`), or the DLL may not load on other PCs. DLLs it needs must be in
  the same `dll` folder or part of Windows. File names may only contain English letters, digits, `_`, `-` and `.`.
- Folders inside `dll` are not allowed.
- Catch C++ exceptions inside your function. The ModKit tries to catch the rest, but that is only a safety net. A crash in your DLL, such as a bad pointer, crashes the game.
- Tested in game in single player with ExampleDll. Co-op is untested.
- A DLL stays loaded until the game closes. Close the game before you replace it. Ctrl+F7 does not reload it.
- `multiplayer` has no effect on DLLs. Check `DCT.has_authority()` yourself.
- A DLL can also hook functions of the game, including C++ code that Lua can't reach. See [Native hooks](docs/hooks.md)
  and the example ExampleHooks (needs 0.7.0).

ExampleDll contains the C++ source, a build script and the Lua side. Run `src\build.ps1` in its folder first (Visual Studio 2022
C++ Build Tools), then set `"enabled": true` in its `mod.json`.

**Players:** DLLs of mods run without a question when the mod is on (since v0.5.4). The UE4SS log and Ctrl+F9 show which DLLs are
loaded. To keep a DLL off, disable its mod in `load_order.txt`. `DCTMods/dll_mods.txt` from older versions is no longer used.

Only install mods with DLLs from people you trust. A DLL can do everything a program on your PC can do, and the ModKit does not
check what is inside. The Lua code of a mod is not restricted either. Some antivirus tools may flag unsigned DLLs.

**Publishing:** the [community mod list](https://github.com/ModworksDCT/DCT-Mods) of the ModRack Launcher does not accept mods with DLLs.
Publish the source code of your DLL, so that others can check it.

### What can be changed (excerpt from the dump)

- **Buildables** (`asset:/Game/DCT/Data/DA_Build_*`, 132 of them): `Cost`, `RefundFraction`, `DisplayName`,
  `Description`, `bMovable`, `bRemovable`, `Placement.*`
- **Hardware parts** (`asset:/Game/DCT/Hardware/Parts/DA_Part_*`, 29 of them): `Cost`, `DisplayName`, `Description`
- **32 settings classes** with 1,000+ values, e.g. `DCTSupplySettings` (delivery times, fees), `DCTLoanSettings`
  (interest), `DCTStaffSettings` (staff, mood), `DCTBreakdownSettings` (failures), `DCTMarketSettings` (market
  events), `DCTPlatformSettings` (demand, prices), `DCTMiningSettings`, `DCTBotSettings`, `DCTMainframeSettings`

Values the game reads only once when a save is loaded take effect on the next load.

### AI assistants (MCP, developer tool)

`dctmk_mcp.exe` in `ue4ss/Mods/DCTModKit/mcp` is an MCP server: an AI assistant such as Claude Code can look into the
running game, run Lua there, start your mod's tests (`DCT.test`) and read the log. It is off until `DCTMods/mcp.txt`
says `on`, and it only works on your own PC. Setup and tools: [docs/mcp.md](docs/mcp.md).

## Included example mods

- **ExampleHello** (enabled): shows events, spawn hooks, a key bind (Ctrl+F6) and config.
- **ExampleTweaks** (disabled): cheaper server racks and GPUs, half late-payment interest, faster freight.
  Enable it by removing `-ExampleTweaks` from `load_order.txt`.
- **ExampleParts** (disabled): adds a 512 GB RAM module. Enable it by setting `"enabled": true` in its `mod.json`.
- **ExampleDll** (disabled): calls C++ functions in its own DLL. Comes as source code, see [DLL mods](#dll-mods-dlldll-experimental).
- **ExampleBuildables** (disabled): adds a fiber cabinet with its own 3D model and picture to the build menu. Enable it by setting `"enabled": true` in its `mod.json`.
- **ExampleMenu** (disabled): a small menu in the look of the game, opens with Home. Enable it by setting `"enabled": true` in its `mod.json`.
- **ModKitSelfTest** (disabled): developer test for `DCT.hook` and `all:` targets; Ctrl+F5 prints a report.

## Limitations

- New buildables can have their own 3D model ([docs/models.md](docs/models.md)), but no textures, and the collision of their base.
  New hardware parts look like their base. The game's paks are encrypted and signed, and this
  project deliberately does not work around that protection.
- Lua code and DLLs are loaded at game start. Hot reload covers `tweaks/*.json` and `patches/*.json`; for parts and buildables, restart the game. For code, restart the game or use
  UE4SS' own "restart all mods" feature.
- Game updates may rename properties. Missing paths are logged and skipped; they do not crash the game.
- Code patches can stop matching after a game update. They are then skipped and the reason is logged.
- Co-op: the ModKit does not compare or share the mods of the players. Tweaks, parts, buildables, code patches, DLL mods and `DCT.ui` are untested in
  co-op. Only use mods that change the game when everyone in the session agrees, and use the same versions. See [docs/coop.md](docs/coop.md).

## Requirements

- DataCenter Tycoon (Windows, Steam)
- UE4SS v4.0.0+ (MIT license, not included in this repository)

## License

All rights reserved, see [LICENSE](LICENSE). **Your mods stay yours:** you may use the ModKit and its examples for your own
mods and publish them under any license. Uploading the ModKit itself again needs permission. Versions up to 0.8.8 were
published under the MIT License, which still applies to them. Parts by others keep their licenses, see
[third-party notices](native/THIRD_PARTY_NOTICES.md).
