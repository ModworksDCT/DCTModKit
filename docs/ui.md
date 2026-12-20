# In-game UI in the look of DataCenter Tycoon

How to build menus and prompts that look like the game's own, from Lua, without any new assets. Needs DCT ModKit 0.5.3 or newer,
so set `"min_modkit": "0.5.3"` in your `mod.json`. Values are from game build 27358307 (1.0.1).

| What | State |
|---|---|
| Own widgets, rounded boxes, the game's font ([prompt of Outdoor Area](https://github.com/ModworksDCT/DCT-OutdoorArea/blob/main/OutdoorArea/hint.lua)) | **Works in game** |
| Colours and sizes of the game's style | **Read from the running game** (value dump) |
| `DCT.ui.menu`: window, buttons, switches, mouse and Esc | **Works in game**, also after loading another save. Co-op is not tested |
| Reading the colours per kind of panel and button | **Works in game** (9 kinds of panels, 8 of buttons) |

## Quick start

Try [`ExampleMenu`](../DCTMods/ExampleMenu) first: set `"enabled": true` in its `mod.json`, start the game, load a save and press **Home**.
A menu in your own mod:

```lua
local cfg = DCT.config({ lights = true, count = 3 })

local menu
menu = DCT.ui.menu({
  title = "My menu", subtitle = "What it does", width = 640, height = 420,
  build = function(m)
    m:section("Settings")
    m:toggle("Lights", function() return cfg.lights end, function(v) cfg.lights = v end)
    m:stepper("Number", function() return cfg.count end, function(d) cfg.count = cfg.count + d end)
    m:button("Save", "Primary", function() DCT.save_config(cfg); menu:close() end)
  end,
})
DCT.key("HOME", function() if menu:is_open() then menu:close() else menu:open() end end)
```

## Reference

| Function | Purpose |
|---|---|
| `DCT.ui.menu(options)` | Describes a menu. `title` and `build` are required; `subtitle`, `width` (640) and `height` (420) are optional. `close_button = false` leaves out the X (Esc still closes). `over_game_ui = true`: see `menu:open()` |
| `menu:open()` | Builds and shows the menu. Returns `false` without a player, or while a menu of the game or of any mod is open. With `over_game_ui = true` it also opens while the game shows its mouse cursor, e.g. in the main menu, and leaves the cursor on when it closes |
| `menu:close()`, `menu:is_open()` | Esc and the X button also close it |
| `DCT.ui.style()` | Colours, sizes and `font` of the game as a plain table, with built-in values as a fallback. Only read it |
| `DCT.ui.text(tree, text, size, color, face)` | A text for your own widgets. `face`: `Regular`, `SemiBold` or `Bold` |
| `DCT.ui.box(tree, fill, outline, radius, width, padding)` | A rounded box. `padding` has `Left`, `Top`, `Right` and `Bottom` |
| `DCT.ui.font_scale` | Factor for all text of your mod, default 1 |

Inside `build(m)`:

| Function | Purpose |
|---|---|
| `m:section(text)` | Heading in the list |
| `m:toggle(label, get, set)` | Switch. `get()` returns the state, `set(on)` changes it |
| `m:stepper(label, get, change)` | Value with - and +. `get()` returns what to show, `change(-1)` or `change(1)` changes it. Check the limits yourself |
| `m:button(label, kind, fn)` | Button at the bottom. `kind`: see the `Buttons` table below, default `Secondary` |
| `m:input(hint, changed, text)` | A text field above the list, one per menu, with the keyboard when the menu opens. `changed(text)` runs when the player stopped typing for a quarter of a second. Needs 0.6.1 |
| `m:item(title, detail, value, fn)` | A row to click: title, a second line and a value on the right (both optional). Needs 0.6.1 |
| `m:text(text)` | A line of text in the list, e.g. a hint. Needs 0.6.1 |

`menu:refresh()` (0.6.1) builds the list and the buttons again with your `build` function, e.g. in `changed` after a
search. The text field and its text stay. While the player types into it, the keys of mods (`DCT.key`) stay quiet, so
typing an `E` does not use anything in the game. The ModKit's own search, Ctrl+F6, is built this way
([values.lua](../ue4ss/Mods/DCTModKit/Scripts/dctmk/values.lua)):

```lua
local query, menu = "", nil
menu = DCT.ui.menu({
  title = "Racks", build = function(m)
    m:input("Name of a rack", function(text) query = text; menu:refresh() end, query)
    for _, r in ipairs(DCT.find_all("DCTServerRack")) do
      local name = r:GetFName():ToString()
      if name:lower():find(query:lower(), 1, true) then m:item(name, nil, nil, function() DCT.log("picked %s", name) end) end
    end
  end,
})
```

- Only one menu of all mods can be open. The ModKit takes care of the mouse, Esc and loading a save.
- If one of your functions fails, the menu closes, the player gets the mouse back and the log names your mod.
- The menu is built new each time it opens, and the `get` functions are called about 20 times per second while it is open.
  Keep them quick.

The rest of this page explains how it works, so that you can build your own elements.

## 1. Use the game's style, don't guess

The game keeps the look of its UI in one asset. Read it instead of picking colours by eye:

```lua
local style = DCT.ui.style()
local accent, radius = style.Accent, style.CornerRadius

-- The asset itself, for values that DCT.ui.style() does not have
local asset = DCT.object("/Game/DCT/UI/DA_DCT_UIStyle.DA_DCT_UIStyle")
```

| Colour | sRGB | Use |
|---|---|---|
| `Text` | `#F2F6FF` | Main text |
| `TextSubtle` | `#AABAD2` | Second line |
| `TextMuted` | `#8694AC` | Captions |
| `TextOnBright` | `#040E1E` | Text on bright buttons |
| `Accent`, `AccentBright` | `#0A84FF`, `#40BEFF` | Main buttons, active things |
| `Success`, `Warning`, `Danger` | `#34D378`, `#FFC43D`, `#FF6E6E` | States |
| `Money` | `#40EBA0` | Amounts of money |
| `InputFill`, `InputOutline` | `#081428`, `#2E5C9A` | Fields |
| `Backdrop` | `#020814`, 59 % | Dark layer behind a menu |

| Size | Value | Size | Value |
|---|---|---|---|
| `CornerRadius` / `SmallCornerRadius` / `ChipRadius` | 12 / 8 / 6 | `ControlHeight` (small, large) | 44 (34, 56) |
| `SpaceXS` / `S` / `M` / `L` / `XL` / `XXL` | 4 / 8 / 12 / 16 / 24 / 32 | `KeyCapHeight` | 26 |
| `PageTitleSize`, `HeadingSize` | 24, 22 | `SettingRowMinHeight` | 52 |
| `BodySize`, `SmallSize`, `CaptionSize` | 17, 15, 13 | `ToggleSize` | 52 x 30 |

- **Colours are linear, not sRGB.** `#0A84FF` is `{ R = 0.003, G = 0.231, B = 1 }`. Per channel, with `s` from 0 to 1:
  `s <= 0.04045 and s / 12.92 or ((s + 0.055) / 1.055) ^ 2.4`. Forgetting this gives washed-out, far too bright colours.
- Box and spacing sizes match pixels on a 1920 x 1080 screenshot: the key cap of the game's prompt is 26 pixels high.
- The font sizes can be used for `Font.Size` as they are: the game's own prompt uses size 15, the same as `SmallSize`.
  `DCT.ui.font_scale` makes all text of your mod larger or smaller.
- Two maps hold the colours per kind: `Panels` (`Fill`, `Outline`, `OutlineWidth`) and `Buttons` (`Fill`, `FillHovered`,
  `FillPressed`, `Outline`, `OutlineHovered`, `Text`). The keys are numbers:

| | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 |
|---|---|---|---|---|---|---|---|---|---|
| `Panels` | Window | Card | Inset | Highlight | Gold | Lab | Success | Bar | Hud |
| `Buttons` | Primary | Secondary | Tab | Lab | Success | Danger | Ghost | Segment | |

- The measured background of the game's prompt is about `#06111F`. Use it if you can't read the maps.
- Only read the asset. Changing it would restyle the whole game. Always keep fallback values, an update may rename things.

Press Ctrl+F8 in game to write all values to `DCTMods/_dump/assets.json`, also after an update.

## 2. Create widgets

```lua
local n = 0
local function new(class, outer)
  n = n + 1
  return StaticConstructObject(StaticFindObject("/Script/UMG." .. class), outer, FName("MyMod_" .. class .. n))
end

local widget = new("UserWidget", DCT.player())
local tree = new("WidgetTree", widget)
widget.WidgetTree = tree
local canvas = new("CanvasPanel", tree)
tree.RootWidget = canvas
-- ... add your widgets to the canvas ...
widget:AddToViewport(50)
```

- The outer object is the player for the `UserWidget`, the `UserWidget` for the tree, and **the tree for everything else**.
- **Never use a name twice** with the same outer. The engine can stop the game for that, and `pcall` does not help. Count up.
- Build everything first and call `AddToViewport` last.
- `Border` and `SizeBox` hold one child (`SetContent`). `VerticalBox`, `HorizontalBox`, `ScrollBox` and `CanvasPanel` hold many.
- The `AddChildTo...` functions return a *slot*. Padding, alignment and size of the child are set there:

```lua
local slot = row:AddChildToHorizontalBox(child)
slot:SetPadding({ Left = 12, Top = 0, Right = 0, Bottom = 0 })
slot:SetVerticalAlignment(2)                 -- 0 fill, 1 top, 2 centre, 3 bottom
slot:SetSize({ SizeRule = 1, Value = 1 })    -- take the free width
```

To centre a window on every resolution:

```lua
local slot = canvas:AddChildToCanvas(window)
slot:SetAnchors({ Minimum = { X = 0.5, Y = 0.5 }, Maximum = { X = 0.5, Y = 0.5 } })
slot:SetAlignment({ X = 0.5, Y = 0.5 })
slot:SetAutoSize(true)
```

## 3. Text in the game's font

`DCT.ui.text` does this:

```lua
local t = new("TextBlock", tree)
t.Font.FontObject = DCT.ui.style().font
t.Font.TypefaceFontName = FName("SemiBold")
t.Font.Size = 15
t:SetText(FText("Hello"))
t:SetColorAndOpacity({ SpecifiedColor = { R = 0.888, G = 0.922, B = 1, A = 1 }, ColorUseRule = 0 })
```

- Set `Font` **before** the widget is shown. Writing to `t.Font` later changes the value, but not the picture.
- `SetText` needs an `FText`, not a plain string.
- For an exact match, copy the font of a text the game shows. The prompt of Outdoor Area does this:

```lua
local prompt = DCT.find("DCTInteractionPromptWidget")
local f = prompt and prompt.ActionText.Font
-- f.FontObject, f.TypefaceFontName:ToString(), f.Size
```

## 4. Rounded boxes

`DCT.ui.box` does this: a `Border` becomes a rounded panel through its brush:

```lua
local b = new("Border", tree)
local brush = b.Background
brush.OutlineSettings.CornerRadii = { X = 8, Y = 8, Z = 8, W = 8 }
brush.OutlineSettings.RoundingType = 0                 -- fixed radius
brush.OutlineSettings.Width = 1
brush.OutlineSettings.Color.SpecifiedColor = outline
brush.TintColor.SpecifiedColor = { R = 1, G = 1, B = 1, A = 1 }
brush.DrawAs = 4                                       -- rounded box
b:SetBrushColor(fill)
```

Keep the tint white and give the fill to `SetBrushColor`. Then you can change the colour while the menu is open, e.g. for hover.
Change the other brush values only before the widget is shown.

**A key cap** is such a box without fill, radius 5, outline 1.5, with the key name inside.
**A switch** is a 52 x 30 box with radius 15 and a 22 x 22 box inside; `SetHorizontalAlignment(1)` or `(3)` moves the thumb.

## 5. Mouse and clicks

`DCT.ui.menu` does all of this for you. You only need it for your own windows.

Lua can't attach a function directly to `OnClicked` of a button. Ask instead which box is under the mouse when it is pressed:

```lua
box:SetVisibility(0)                                   -- takes the mouse
label:SetVisibility(3)                                 -- visible, but lets the mouse through to the box

DCT.key("LEFT_MOUSE_BUTTON", function()
  if is_open and box:IsHovered() then on_click() end
end)
```

| Visibility | Meaning |
|---|---|
| 0 | Visible, takes the mouse |
| 1 | Gone, takes no space |
| 2 | Invisible, keeps its space |
| 3 | Visible, it and its children take no mouse. Right for text, prompts and HUD |
| 4 | Visible, only its children take the mouse. Right for the `UserWidget` of a menu |

For hover colours, look at `IsHovered()` in a timer of about 50 ms, and only call `SetBrushColor` when something changed.

A menu needs the cursor, and the game must not react to the keys:

```lua
local lib = DCT.object("/Script/UMG.Default__WidgetBlueprintLibrary")
local pc = DCT.player()
-- open
lib:SetInputMode_UIOnlyEx(pc, widget, 0, true)
pc.bShowMouseCursor = true
-- close
lib:SetInputMode_GameOnly(pc, true)
pc.bShowMouseCursor = false
```

- Don't open your menu while `pc.bShowMouseCursor` is already true. Then a menu of the game is open, and closing yours would
  take the mouse away from it.
- Every way out must give the mouse back: button, Esc and **errors**. Otherwise the player is stuck.
- A prompt or HUD needs none of this. Give it visibility 3.

## 6. Pitfalls

- **Loading a save destroys your widgets.** Forget all references in `DCT.on("map_loaded", ...)` and build again later. Never
  touch the old ones. `DCT.ui.menu` does this itself.
- Up to ModKit 0.8.5 an error in `DCT.every` stopped that timer for good. Since 0.8.6 it is logged and the timer goes on.
- Only call `SetText` and colour functions when the value changed, not on every tick.
- Wrap what is only looks in `pcall`, so that the menu still works, just plainer, after a game update.
- `DCT.key` also fires while the player types in a text field of the game. Pick a key that nobody types, and let players change it
  ([settings in `mod.json`](../README.md#settings-for-players), type `key`).
- Changing values of the game from a menu is a different topic. Check `DCT.has_authority()` before you do it.

## 7. Adding a page to a menu of the game

You can also hang your widgets into an open menu of the game, where mouse and Esc already work. The Company menu is
`DCT.player().MyHUD.CompanyMenuWidget`. Use **its** `WidgetTree` as the outer object. Its frame has a list of entries on the left
(`Rail.ItemBox`) and a switcher with the pages (`Pages`).
[AI Platform Control](https://github.com/jcodog/dct-ai-platform) by JCoNet does this for a whole page with tabs, see
`PlatformProbe/company_panel.lua` there.

It is more work than an own window: the game rebuilds its menus, so check with `IsValid()` each time, put everything back when the
player leaves your page, and expect changes with every game update.

## Not covered yet

Text fields, sliders, icons, gamepad control and co-op. The game's finished elements such as `DCTStyledButton` exist as classes, but
creating them from a mod is untested.
