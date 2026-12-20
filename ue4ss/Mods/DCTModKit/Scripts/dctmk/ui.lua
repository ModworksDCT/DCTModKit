-- DCT.ui: menus and prompts in the look of the game, built from UMG widgets at runtime.
-- Colours, fonts and sizes come from the game's own style asset. Guide: docs/ui.md
--
-- Every mod gets its own DCT.ui, so widget names and errors belong to the right mod. The open menu,
-- the mouse button, Esc and the timer exist only once for all mods.
local util = require("dctmk.util")
local ue = require("dctmk.ue")
local keys = require("dctmk.keys")

local ui = {}

-- Enum values, the same names as in the engine
local VISIBLE, NO_MOUSE, NO_MOUSE_SELF = 0, 3, 4                 -- ESlateVisibility
local LEFT, CENTER, RIGHT = 1, 2, 3                              -- EHorizontalAlignment (CENTER also vertically)
local ROUNDED_BOX, FIXED_RADIUS = 4, 0                           -- ESlateBrushDrawType, ESlateBrushRoundingType
local PANEL = { Window = 0, Card = 1, Inset = 2, Highlight = 3, Gold = 4, Lab = 5, Success = 6, Bar = 7, Hud = 8 }
local BUTTON = { Primary = 0, Secondary = 1, Tab = 2, Lab = 3, Success = 4, Danger = 5, Ghost = 6, Segment = 7 }

local count = 0                                          -- for widget names, over all mods
local SESSION = string.format("%x", os.time()) .. "_"
local open_menu, owner_of_input                          -- only one menu of all mods at a time
local lost = false                                       -- a load destroyed an open menu
local worlds = 0                                         -- counts the loads

local valid = ue.is_valid

local function rgba(r, g, b, a) return { R = r, G = g, B = b, A = a or 1 } end
local function copy(c) return rgba(c.R, c.G, c.B, c.A) end

local FONT = "/Game/DCT/UI/Fonts/F_DCT_UI.F_DCT_UI"
-- Fallbacks: values of game build 27358307
local COLORS = {
  Text = rgba(0.888, 0.922, 1), TextSubtle = rgba(0.402, 0.491, 0.645), TextMuted = rgba(0.238, 0.296, 0.413),
  TextOnBright = rgba(0.0012, 0.0044, 0.013), Accent = rgba(0.003, 0.231, 1), AccentBright = rgba(0.051, 0.515, 1),
  Success = rgba(0.034, 0.651, 0.188), Warning = rgba(1, 0.552, 0.047), Danger = rgba(1, 0.156, 0.156),
  Money = rgba(0.051, 0.831, 0.352), Backdrop = rgba(0.0006, 0.0024, 0.007, 0.59),
  InputFill = rgba(0.0024, 0.007, 0.0212, 0.94), InputOutline = rgba(0.0273, 0.107, 0.3231, 0.86),
}
local SIZES = {
  CornerRadius = 12, SmallCornerRadius = 8, ChipRadius = 6, SpaceM = 12, SpaceL = 16, SpaceXL = 24, CardPadding = 20,
  ControlHeight = 44, ControlHeightSmall = 34, KeyCapHeight = 26, SettingRowMinHeight = 52,
  BodySize = 17, SmallSize = 15, CaptionSize = 13, PageTitleSize = 24,
}

-- Input: shared by all mods ----------------------------------------------------------

local function library()
  return ue.find_object("/Script/UMG.Default__WidgetBlueprintLibrary") or error("WidgetBlueprintLibrary not found", 0)
end

local function take_input(pc, widget)
  library():SetInputMode_UIOnlyEx(pc, widget, 0, true)    -- 0: the mouse is not locked to the window
  pc.bShowMouseCursor = true
end

-- Both steps on their own: the player must never be stuck without mouse and keys.
local function give_back(pc)
  util.try("menu: mouse cursor", function() pc.bShowMouseCursor = false end)
  util.try("menu: input of the game", function() library():SetInputMode_GameOnly(pc, true) end)
end

-- Runs fn for the open menu. After an error the menu is closed, so that the player gets the mouse back.
local function guarded(fn)
  local menu = open_menu
  if not menu then return end
  local ok, e = pcall(fn, menu)
  if ok then return end
  menu.owner.warn("menu closed: %s", tostring(e))
  if open_menu then open_menu:close() end
end

local function click(menu)
  for _, c in ipairs(menu.controls) do
    if c.fn and valid(c.box) and c.box:IsHovered() then
      c.fn()
      if open_menu == menu then menu:paint() end
      return
    end
  end
end

local started = false
local function start()                                   -- with the first menu: without one, no keys are used
  if started then return end
  started = true
  local function bind(key, fn)
    keys.bind(key, nil, function()
      if open_menu then guarded(fn) end
    end)
  end
  bind("LEFT_MOUSE_BUTTON", click)
  bind("ESCAPE", function(menu) menu:close() end)
end

-- True while the player types into a field of an open menu. DCT.key skips the keys of mods then.
function ui.typing()
  local f = open_menu and open_menu.field
  return f ~= nil and valid(f.edit) and f.edit:HasKeyboardFocus()
end

-- A new world has destroyed the widgets: forget them without touching them.
function ui.reset()
  lost = lost or open_menu ~= nil
  open_menu, owner_of_input = nil, nil
  worlds = worlds + 1
end

-- The game is ready again: give the keyboard back if a menu was open before the load.
function ui.game_ready()
  if not lost then return end
  lost = false
  local pc = ue.local_player()
  if valid(pc) and not pc.bShowMouseCursor then library():SetInputMode_GameOnly(pc, true) end
end

-- One DCT.ui per mod. owner: { id, warn }
function ui.create(owner)
  local UI = { font_scale = 1 }                          -- font_scale: for all text of this mod
  local warned, style, style_world = {}, nil, nil

  local function optional(what, fn)                      -- looks only: without it, the menu is plainer but works
    local ok, r = pcall(fn)
    if ok then return r end
    if not warned[what] then warned[what] = true; owner.warn("%s: %s", what, tostring(r)) end
  end

  -- Style ------------------------------------------------------------------------------

  function UI.style()
    if style and style_world == worlds then return style end -- a font of an old world may be gone
    local s = { panels = {}, buttons = {} }
    local asset = ue.find_object("/Game/DCT/UI/DA_DCT_UIStyle.DA_DCT_UIStyle")
    if not asset then                                    -- not loaded: not kept, so it is read again
      for k, v in pairs(COLORS) do s[k] = copy(v) end
      for k, v in pairs(SIZES) do s[k] = v end
      s.font = ue.find_object(FONT)
      optional("style of the game", function() error("not found, using built-in colours", 0) end)
      return s
    end
    for k, v in pairs(COLORS) do s[k] = optional("style " .. k, function() return copy(asset[k]) end) or copy(v) end
    for k, v in pairs(SIZES) do
      local n = optional("style " .. k, function() return asset[k] end)
      s[k] = type(n) == "number" and n or v
    end
    -- Two maps: kind -> struct of colours
    optional("style Panels", function()
      asset.Panels:ForEach(function(k, v)
        local p = v:get()
        s.panels[k:get()] = { fill = copy(p.Fill), outline = copy(p.Outline), width = p.OutlineWidth }
      end)
    end)
    optional("style Buttons", function()
      asset.Buttons:ForEach(function(k, v)
        local b = v:get()
        s.buttons[k:get()] = { fill = copy(b.Fill), hover = copy(b.FillHovered), outline = copy(b.Outline), text = copy(b.Text) }
      end)
    end)
    s.font = optional("font", function() return valid(asset.UIFont) and asset.UIFont or nil end)
      or ue.find_object(FONT)
    style, style_world = s, worlds
    return s
  end

  local function panel_style(kind)
    local s = UI.style()
    return s.panels[PANEL[kind]] or { fill = rgba(0.0018, 0.0056, 0.0137, 0.96), outline = s.InputOutline, width = 1 }
  end

  local function button_style(kind)
    local s = UI.style()
    if s.buttons[BUTTON[kind]] then return s.buttons[BUTTON[kind]] end
    if kind == "Primary" then return { fill = s.Accent, hover = s.AccentBright, outline = s.AccentBright, text = s.Text } end
    return { fill = s.InputFill, hover = rgba(0.006, 0.03, 0.09), outline = s.InputOutline, text = s.Text }
  end

  -- Widgets ----------------------------------------------------------------------------

  -- With a name that already exists in the same outer, the engine returns that object instead of a new one.
  -- So no name comes twice: one count over all mods, and the session, because widgets can outlive a restart of
  -- the Lua mods. Asking the engine for every name made big menus slow. (Idea: fast_widgets by bartek1978, MIT.)
  -- "_<number>" at the end: the engine keeps the text before it only once.
  local function free_name(class)
    count = count + 1
    return owner.id .. "_" .. SESSION .. class .. "_" .. count
  end

  local function new(class, outer)
    local o = StaticConstructObject(StaticFindObject("/Script/UMG." .. class), outer, FName(free_name(class)))
    if not valid(o) then error("could not create " .. class, 0) end
    return o
  end

  local function pad(l, t, r, b) return { Left = l, Top = t or l, Right = r or l, Bottom = b or t or l } end
  local function ink(c) return { SpecifiedColor = c, ColorUseRule = 0 } end

  -- Text. Set the font before the widget is shown: later changes of t.Font have no effect on screen.
  function UI.text(tree, value, size, color, face)
    local s, t = UI.style(), new("TextBlock", tree)
    optional("font", function()
      if valid(s.font) then
        t.Font.FontObject = s.font
        t.Font.TypefaceFontName = FName(face or "Regular")
      end
      t.Font.Size = size * UI.font_scale
    end)
    t:SetText(FText(value))
    t:SetColorAndOpacity(ink(color))
    t:SetVisibility(NO_MOUSE)                              -- the box behind the text takes the mouse
    return t
  end

  -- Rounded box. The fill is the brush colour, so SetBrushColor can change it at any time, e.g. for hover.
  function UI.box(tree, fill, outline, radius, width, padding)
    local b = new("Border", tree)
    optional("rounded box", function()
      local brush = b.Background
      brush.OutlineSettings.CornerRadii = { X = radius, Y = radius, Z = radius, W = radius }
      brush.OutlineSettings.RoundingType = FIXED_RADIUS
      brush.OutlineSettings.Width = width
      brush.OutlineSettings.Color.SpecifiedColor = outline
      brush.TintColor.SpecifiedColor = rgba(1, 1, 1)
      brush.DrawAs = ROUNDED_BOX
    end)
    b:SetBrushColor(fill)
    b:SetPadding(padding)
    return b
  end

  local function sized(tree, child, width, height)
    local b = new("SizeBox", tree)
    if width then b:SetWidthOverride(width) end
    if height then b:SetHeightOverride(height) end
    b:SetContent(child)
    return b
  end

  local function add_row(row, child, left, fill)           -- fill: takes the free width
    local slot = row:AddChildToHorizontalBox(child)
    slot:SetPadding(pad(left or 0, 0, 0, 0))
    slot:SetVerticalAlignment(CENTER)
    if fill then slot:SetSize({ SizeRule = 1, Value = 1 }) end
    return slot
  end

  -- Menu -------------------------------------------------------------------------------
  -- local menu = DCT.ui.menu({ title = "...", subtitle = "...", width = 640, height = 420, build = function(m) ... end })
  -- Optional: close_button = false (no X; Escape still closes), over_game_ui = true (see Menu:open)
  -- In build: m:section(text), m:toggle(label, get, set), m:stepper(label, get, change), m:button(label, kind, fn),
  -- m:input(hint, changed), m:item(title, detail, value, fn), m:text(text); menu:refresh() builds the list again


  local Menu = {}
  Menu.__index = Menu

  function UI.menu(opts)
    if type(opts) ~= "table" or type(opts.title) ~= "string" or type(opts.build) ~= "function" then
      error("DCT.ui.menu needs a table with 'title' (text) and 'build' (function)", 2)
    end
    start()
    return setmetatable({ opts = opts, controls = {}, owner = owner }, Menu)
  end

  function Menu:is_open() return open_menu == self end

  function Menu:button_at(parent_add, label, kind, fn, height)
    local s, b = UI.style(), button_style(kind)
    local text = UI.text(self.tree, label, s.SmallSize, b.text, "SemiBold")
    local box = UI.box(self.tree, b.fill, b.outline, s.SmallCornerRadius, 1, pad(16, 0))
    box:SetVerticalAlignment(CENTER)
    box:SetHorizontalAlignment(CENTER)
    box:SetContent(text)
    box:SetVisibility(VISIBLE)                             -- takes the mouse, needed for IsHovered
    parent_add(sized(self.tree, box, nil, height or s.ControlHeight))
    local c = { box = box, text = text, fn = fn, fill = b.fill, hover = b.hover }
    self.controls[#self.controls + 1] = c
    return c
  end

  function Menu:section(title)
    local s = UI.style()
    self.list:AddChild(UI.text(self.tree, title:upper(), s.CaptionSize, s.TextMuted, "SemiBold"))
  end

  function Menu:row(label)                                 -- a card with a label, returns its line for the controls
    local s, p = UI.style(), panel_style("Card")
    local line = new("HorizontalBox", self.tree)
    add_row(line, UI.text(self.tree, label, s.BodySize, s.Text, "Regular"), 0, true)
    local card = UI.box(self.tree, p.fill, p.outline, s.SmallCornerRadius, p.width, pad(s.SpaceL, 0))
    card:SetVerticalAlignment(CENTER)
    card:SetContent(line)
    local gap = new("Border", self.tree)                   -- space between two rows
    gap:SetBrushColor(rgba(0, 0, 0, 0))
    gap:SetPadding(pad(0, 4, s.SpaceM, 4))
    gap:SetContent(sized(self.tree, card, nil, s.SettingRowMinHeight))
    self.list:AddChild(gap)
    return line
  end

  function Menu:toggle(label, get, set)
    local s, line = UI.style(), self:row(label)
    local thumb = UI.box(self.tree, s.Text, s.Text, 11, 0, pad(0))
    local track = UI.box(self.tree, s.InputFill, s.InputOutline, 15, 1, pad(4, 0))
    track:SetVerticalAlignment(CENTER)
    track:SetContent(sized(self.tree, thumb, 22, 22))
    track:SetVisibility(VISIBLE)
    add_row(line, sized(self.tree, track, 52, 30), s.SpaceM)
    local c = { box = track, fn = function() set(not get()) end }
    function c.update()
      local on = get() and true or false
      if on == c.on then return end
      c.on = on
      c.fill, c.hover, c.state = on and s.Accent or s.InputFill, on and s.AccentBright or button_style("Secondary").hover, nil
      track:SetHorizontalAlignment(on and RIGHT or LEFT)
    end
    self.controls[#self.controls + 1] = c
  end

  function Menu:stepper(label, get, change)                -- get() returns the text, change(-1 or 1) the next value
    local s, line = UI.style(), self:row(label)
    local function at(w) add_row(line, w, 8) end
    self:button_at(at, "-", "Secondary", function() change(-1) end, s.ControlHeightSmall)
    local value = UI.text(self.tree, "", s.BodySize, s.Text, "SemiBold")
    at(value)
    local plus = self:button_at(at, "+", "Secondary", function() change(1) end, s.ControlHeightSmall)
    function plus.update()
      local v = tostring(get())
      if v ~= plus.value then plus.value = v; value:SetText(FText(v)) end
    end
  end

  -- A text field above the list, at most one per menu. It has the keyboard when the menu opens.
  -- changed(text) runs after the player stopped typing for a moment, also for an empty text.
  function Menu:input(hint, changed, initial)
    if self.field then return end                        -- menu:refresh() keeps the field and its text
    local s = UI.style()
    local edit = new("EditableTextBox", self.tree)
    local st = edit.WidgetStyle                             -- each part on its own: an update may rename one
    optional("text field font", function()
      if valid(s.font) then
        st.TextStyle.Font.FontObject = s.font
        st.TextStyle.Font.TypefaceFontName = FName("Regular")
      end
      st.TextStyle.Font.Size = s.BodySize * UI.font_scale
    end)
    optional("text field colours", function()
      st.TextStyle.ColorAndOpacity = ink(s.Text)
      st.ForegroundColor = ink(s.Text)
      st.FocusedForegroundColor = ink(s.Text)
      st.ReadOnlyForegroundColor = ink(s.TextMuted)
    end)
    optional("text field background", function()          -- the rounded box behind it is the background
      st.BackgroundColor = ink(rgba(0, 0, 0, 0))
      for _, k in ipairs({ "BackgroundImageNormal", "BackgroundImageHovered", "BackgroundImageFocused", "BackgroundImageReadOnly" }) do
        st[k].TintColor.SpecifiedColor = rgba(0, 0, 0, 0)
      end
      st.Padding = pad(0)
    end)
    if hint then edit:SetHintText(FText(hint)) end
    if initial and initial ~= "" then edit:SetText(FText(initial)) end
    local box = UI.box(self.tree, s.InputFill, s.InputOutline, s.SmallCornerRadius, 1, pad(s.SpaceM, 0))
    box:SetVerticalAlignment(CENTER)
    box:SetContent(edit)
    local slot = self.top:AddChildToVerticalBox(sized(self.tree, box, nil, s.ControlHeight))
    slot:SetPadding(pad(0, s.SpaceL, 0, 0))
    local f = { edit = edit, text = initial or "", typed = nil }
    self.field = f
    f.update = function()                                -- called about 20 times per second
      local now = edit:GetText():ToString()
      if now ~= f.text then f.text, f.typed = now, os.clock(); return end
      if f.typed and os.clock() - f.typed >= 0.25 then
        f.typed = nil
        changed(now)
      end
    end
    self.controls[#self.controls + 1] = f
    if not self.keep then self.keep = {} end
    self.keep[f] = true
  end

  -- A row to click: title, a second line (optional) and a value on the right (optional).
  function Menu:item(title, detail, value, fn)
    local s, p = UI.style(), panel_style("Card")
    local line, texts = new("HorizontalBox", self.tree), new("VerticalBox", self.tree)
    texts:AddChildToVerticalBox(UI.text(self.tree, title, s.BodySize, s.Text, "Regular"))
    if detail and detail ~= "" then texts:AddChildToVerticalBox(UI.text(self.tree, detail, s.CaptionSize, s.TextMuted, "Regular")) end
    add_row(line, texts, 0, true)
    if value ~= nil then add_row(line, UI.text(self.tree, tostring(value), s.BodySize, s.AccentBright, "SemiBold"), s.SpaceM) end
    local card = UI.box(self.tree, p.fill, p.outline, s.SmallCornerRadius, p.width, pad(s.SpaceL, 6))
    card:SetVerticalAlignment(CENTER)
    card:SetContent(line)
    card:SetVisibility(VISIBLE)                           -- takes the mouse, needed for IsHovered
    local gap = new("Border", self.tree)
    gap:SetBrushColor(rgba(0, 0, 0, 0))
    gap:SetPadding(pad(0, 3, s.SpaceM, 3))
    gap:SetContent(card)
    self.list:AddChild(gap)
    local c = { box = card, fn = fn, fill = p.fill, hover = button_style("Secondary").hover }
    self.controls[#self.controls + 1] = c
    return c
  end

  -- A line of text in the list, e.g. a hint or a result.
  function Menu:text(value)
    local s = UI.style()
    local t = UI.text(self.tree, value, s.SmallSize, s.TextSubtle, "Regular")
    pcall(function() t:SetAutoWrapText(true) end)
    self.list:AddChild(t)
  end

  -- Builds the list and the buttons again with build(m), e.g. after a search. The text field stays.
  function Menu:refresh()
    if open_menu ~= self or not valid(self.list) then return end
    local kept = {}
    for _, c in ipairs(self.controls) do if self.keep and self.keep[c] then kept[#kept + 1] = c end end
    self.controls = kept
    self.list:ClearChildren()
    self.footer:ClearChildren()
    self.opts.build(self)
    self:paint()
  end

  function Menu:button(label, kind, fn)
    return self:button_at(function(w) add_row(self.footer, w, 8) end, label, kind or "Secondary", fn)
  end

  function Menu:build(pc)
    local s, p, o = UI.style(), panel_style("Window"), self.opts
    self.controls, self.field, self.keep = {}, nil, nil
    local w = new("UserWidget", pc)
    local tree = new("WidgetTree", w)
    w.WidgetTree, self.tree = tree, tree
    local canvas = new("CanvasPanel", tree)
    tree.RootWidget = canvas

    local shade = new("Border", tree)                      -- dark layer over the whole screen
    shade:SetBrushColor(s.Backdrop)
    local slot = canvas:AddChildToCanvas(shade)
    slot:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 1, Y = 1 } })
    slot:SetOffsets(pad(0))

    local column = new("VerticalBox", tree)
    local window = UI.box(tree, p.fill, p.outline, s.CornerRadius, p.width, pad(s.SpaceXL))
    window:SetContent(column)
    slot = canvas:AddChildToCanvas(sized(tree, window, o.width or 640, o.height or 420))
    slot:SetAnchors({ Minimum = { X = 0.5, Y = 0.5 }, Maximum = { X = 0.5, Y = 0.5 } })
    slot:SetAlignment({ X = 0.5, Y = 0.5 })
    slot:SetAutoSize(true)

    local head, titles = new("HorizontalBox", tree), new("VerticalBox", tree)
    titles:AddChildToVerticalBox(UI.text(tree, o.title, s.PageTitleSize, s.Text, "Bold"))
    if o.subtitle then titles:AddChildToVerticalBox(UI.text(tree, o.subtitle, s.SmallSize, s.TextSubtle, "Regular")) end
    add_row(head, titles, 0, true)
    column:AddChildToVerticalBox(head)
    if o.close_button ~= false then
      self:button_at(function(b) add_row(head, b, 8) end, "X", "Ghost", function() self:close() end, s.ControlHeightSmall)
    end

    self.top = new("VerticalBox", tree)                    -- for the text field: does not scroll
    column:AddChildToVerticalBox(self.top)
    self.list = new("ScrollBox", tree)
    slot = column:AddChildToVerticalBox(self.list)
    slot:SetSize({ SizeRule = 1, Value = 1 })
    slot:SetPadding(pad(0, s.SpaceL))
    self.footer = new("HorizontalBox", tree)
    slot = column:AddChildToVerticalBox(self.footer)
    slot:SetHorizontalAlignment(RIGHT)

    o.build(self)
    self:paint()
    return w
  end

  function Menu:paint()
    for _, c in ipairs(self.controls) do
      if c.update then c.update() end
      if c.fill and valid(c.box) then
        local state = c.box:IsHovered() and "hover" or "fill"
        if state ~= c.state then c.state = state; c.box:SetBrushColor(c[state]) end
      end
    end
  end

  -- Returns false when there is no player, or when a menu of the game or of a mod is already open.
  -- With opts.over_game_ui = true it also opens while the game shows its mouse cursor (main menu, a game window),
  -- and leaves the cursor on when it closes.
  function Menu:open()
    if open_menu then return false end
    local pc = ue.local_player()
    if not valid(pc) then return false end
    local had_cursor = pc.bShowMouseCursor == true
    if had_cursor and not self.opts.over_game_ui then return false end
    self.had_cursor = had_cursor
    self.widget = self:build(pc)                         -- new each time: never keeps widgets of an old world
    self.widget.bIsFocusable = true
    self.widget:SetVisibility(NO_MOUSE_SELF)
    self.widget:AddToViewport(50)
    open_menu, owner_of_input = self, pc
    local focus = self.field and valid(self.field.edit) and self.field.edit or self.widget
    local ok, e = pcall(take_input, pc, focus)
    if not ok then self:close(); error(e, 0) end
    local widget = self.widget
    ue.loop(50, function()                               -- hover and values, only while this menu is open
      if open_menu ~= self or self.widget ~= widget then return true end
      guarded(self.paint)
    end)
    return true
  end

  function Menu:close()
    if open_menu ~= self then return end
    local widget, pc = self.widget, owner_of_input
    open_menu, owner_of_input = nil, nil
    self.widget, self.controls, self.field, self.keep = nil, {}, nil, nil
    if valid(pc) then
      if self.had_cursor then
        util.try("menu: input of the game", function() library():SetInputMode_GameAndUIEx(pc, nil, 0, false, false) end)
      else
        give_back(pc)
      end
    end
    self.had_cursor = nil
    if valid(widget) then util.try("menu: remove", function() widget:RemoveFromParent() end) end
  end

  return UI
end

return ui
