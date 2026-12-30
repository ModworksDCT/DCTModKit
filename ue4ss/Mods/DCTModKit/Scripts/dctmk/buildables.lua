-- New buildables: buildables/*.json of a mod.
--
--   { "buildables": [ { "id": "FiberCabinet", "base": "NetworkSwitch8", "name": "Fiber cabinet",
--                       "description": "...", "price": 4500, "category_of": "NetworkSwitch12",
--                       "unlock_level": 4, "outputs": 30, "set": { "CapacityKW": 400 } } ] }
--
-- A new buildable is a copy of an existing build definition in memory, added to the game's build
-- catalog right after its base. It places the same actor as its base.
local util = require("dctmk.util")
local ue = require("dctmk.ue")
local parts = require("dctmk.parts")
local mesh = require("dctmk.mesh")
local cables = require("dctmk.cables")
local ports = require("dctmk.ports")
local events = require("dctmk.events")

local buildables = {
  entries = {},   -- { mod, id, base, name, description, price, refund, category, unlock_level, state, error }
  by_id = {},
}

buildables.CATALOG = "/Game/DCT/Data/DA_DCT_BuildCatalog.DA_DCT_BuildCatalog"
buildables.PROGRESSION = parts.PROGRESSION
local DATA = "/Game/DCT/Data/DA_Build_"
local THUMBS = "/Game/DCT/UI/Thumbnails/T_Build_"
local KRL = "/Script/Engine.Default__KismetRenderingLibrary"
local MOD_LIBRARY = "/Script/AITycoon.Default__DCTModLibrary"

-- RF_Public | RF_Standalone | RF_MarkAsRootSet: findable by path, never garbage collected.
local FLAGS = 0x1 | 0x2 | 0x80
local MAX_LEVEL = 99

-- Loading -----------------------------------------------------------------------

local function check_text(v, what)
  if type(v) ~= "string" or util.trim(v) == "" then error("'" .. what .. "' must be a text", 0) end
  return v
end

local function check_number(v, what, low, high, whole)
  if type(v) ~= "number" or v ~= v or v < low or v > high then
    error("'" .. what .. "' must be a number from " .. low .. " to " .. high, 0)
  end
  if whole then v = math.tointeger(v) or error("'" .. what .. "' must be a whole number", 0) end
  return v
end

-- Texts for the game's language (see parts.pick).
function buildables.pick_texts(e)
  e.name = parts.pick(e.raw.name)
  e.description = e.raw.description ~= nil and parts.pick(e.raw.description) or nil
  e.category = e.raw.category ~= nil and parts.pick(e.raw.category) or nil
end

local function parse(mod, b, mod_dir)
  if type(b) ~= "table" then error("must be an object", 0) end
  for _, key in ipairs({ "id", "base" }) do
    if type(b[key]) ~= "string" or not b[key]:match("^%a[%w_]*$") then
      error("'" .. key .. "' must look like \"FiberCabinet\" (letters, digits and _)", 0)
    end
  end
  local e = { mod = mod, id = b.id, base = b.base, state = "waiting" }
  -- Texts may be one per language: { "en": "...", "de": "..." } (picked when the buildable is made).
  e.raw = { name = parts.check_text(b.name, "name") }
  if b.description ~= nil then e.raw.description = parts.check_text(b.description, "description") end
  if b.category ~= nil then e.raw.category = parts.check_text(b.category, "category") end
  if b.category_of ~= nil then
    if b.category ~= nil then error("use either 'category' or 'category_of', not both", 0) end
    if type(b.category_of) ~= "string" or not b.category_of:match("^%a[%w_]*$") then
      error("'category_of' must be a buildable of the game, e.g. \"NetworkSwitch12\"", 0)
    end
    e.category_of = b.category_of
  end
  buildables.pick_texts(e)
  if b.price ~= nil then e.price = check_number(b.price, "price", 0, 1e12, true) end
  if b.refund ~= nil then e.refund = check_number(b.refund, "refund", 0, 1) end
  if b.unlock_level ~= nil then e.unlock_level = check_number(b.unlock_level, "unlock_level", 1, MAX_LEVEL, true) end
  -- Parts its rack menu takes (dctmk/fits.lua): part ids, "*" at the end for "starts with".
  if b.only_parts ~= nil then e.only_parts = parts.check_names(b.only_parts, "only_parts", true) end
  -- The class of the placed object, when it is not the base's: a class of the game ("/Script/AITycoon.DCTWaterMain")
  -- or a blueprint ("/Game/DCT/.../BP_X.BP_X_C"). Set when the buildable is made, before any save loads.
  if b.class ~= nil then
    if type(b.class) ~= "string" or not (b.class:match("^/Script/[%w_]+%.[%w_]+$") or b.class:match("^/Game/[%w_/]+%.[%w_]+_C$")) then
      error("'class' must be a class like \"/Script/AITycoon.DCTWaterMain\" or \"/Game/DCT/.../BP_X.BP_X_C\"", 0)
    end
    e.class = b.class
  end
  -- May be built outside the game's build zones (Placement.bIgnoreZones). Where exactly is up to the mod's
  -- DCT.on_can_place.
  if b.outside ~= nil then
    if type(b.outside) ~= "boolean" then error("'outside' must be true or false", 0) end
    e.outside = b.outside
  end
  if b.max_cable_m ~= nil then
    e.max_cable_m = check_number(b.max_cable_m, "max_cable_m", 1, 1000, true)
    cables.users[mod] = true
  end
  if b.outputs ~= nil then e.outputs = check_number(b.outputs, "outputs", 1, 128, true) end
  if b.set ~= nil then
    if type(b.set) ~= "table" or next(b.set) == nil or #b.set > 0 then
      error("'set' must be an object like { \"CapacityKW\": 400 }", 0)
    end
    e.set = {}
    for path, v in pairs(b.set) do
      if type(path) ~= "string" or not path:match("^%a[%w_]*$") and not path:match("^%a[%w_]*[%.%w_]*$") then
        error("'set': '" .. tostring(path) .. "' is not a property name", 0)
      end
      local t = type(v)
      if t ~= "number" and t ~= "boolean" and t ~= "string" then
        error("'set': " .. path .. " must be a number, true/false or a text", 0)
      end
      if t == "number" and v ~= v then error("'set': " .. path .. " is not a number", 0) end
      e.set[#e.set + 1] = { path = path, value = v }
    end
    table.sort(e.set, function(a, c) return a.path < c.path end)
  end
  if b.picture ~= nil then
    local f = check_text(b.picture, "picture"):gsub("\\", "/")
    if f:find("..", 1, true) or f:match("^/") or f:match("^%a:") or not f:lower():match("%.png$") and not f:lower():match("%.jpe?g$") then
      error("'picture' must be a .png or .jpg file inside the mod folder", 0)
    end
    e.picture, e.picture_file = util.join(mod_dir, f), f
    if not util.read_file(e.picture) then error("'picture' file not found: " .. f, 0) end
  end
  if b.model ~= nil then
    local m = type(b.model) == "string" and { file = b.model } or b.model
    if type(m) ~= "table" or type(m.file) ~= "string" then error("'model' must be a file name or { \"file\": ... }", 0) end
    local f = m.file:gsub("\\", "/")
    if f:find("..", 1, true) or f:match("^/") or f:match("^%a:") or not f:lower():match("%.obj$") then
      error("'model' must be an .obj file inside the mod folder", 0)
    end
    if m.up ~= nil and m.up ~= "y" and m.up ~= "z" then error("'model' up must be \"y\" or \"z\"", 0) end
    if m.scale ~= nil then check_number(m.scale, "model scale", 0.001, 100000) end
    if m.keep ~= nil and type(m.keep) ~= "table" then error("'model' keep must be a list of names", 0) end
    local keep = {}
    for _, n in ipairs(m.keep or {}) do keep[#keep + 1] = n end
    if m.move ~= nil then
      if type(m.move) ~= "table" or next(m.move) == nil or #m.move > 0 then
        error("'model' move must be an object like { \"Screen\": { \"by\": [17, 0, 0] } }", 0)
      end
      local function vec(v, what, len)
        if type(v) == "number" and len == 1 then return { v, v, v } end
        if type(v) ~= "table" or #v ~= 3 then error("'model' move " .. what .. " must be a list of 3 numbers", 0) end
        for i = 1, 3 do
          if type(v[i]) ~= "number" or v[i] ~= v[i] or math.abs(v[i]) > 100000 then
            error("'model' move " .. what .. " must be a list of 3 numbers", 0)
          end
        end
        return { v[1], v[2], v[3] }
      end
      e.model_move = {}
      for name, mv in pairs(m.move) do
        if type(name) ~= "string" or not name:match("^[%a_][%w_]*$") then
          error("'model' move: '" .. tostring(name) .. "' is not a part name", 0)
        end
        if type(mv) ~= "table" then error("'model' move " .. name .. " must be an object", 0) end
        for k in pairs(mv) do
          if k ~= "at" and k ~= "by" and k ~= "rot" and k ~= "scale" then
            error("'model' move " .. name .. ": unknown '" .. tostring(k) .. "' (at, by, rot, scale)", 0)
          end
        end
        if mv.at ~= nil and mv.by ~= nil then error("'model' move " .. name .. ": use 'at' or 'by', not both", 0) end
        if mv.at == nil and mv.by == nil and mv.rot == nil and mv.scale == nil then
          error("'model' move " .. name .. " needs at, by, rot or scale", 0)
        end
        local s = { name = name }
        if mv.at ~= nil then s.at = vec(mv.at, name .. ".at") end
        if mv.by ~= nil then s.by = vec(mv.by, name .. ".by") end
        if mv.rot ~= nil then s.rot = vec(mv.rot, name .. ".rot") end
        if mv.scale ~= nil then
          s.scale = vec(mv.scale, name .. ".scale", 1)
          for i = 1, 3 do if s.scale[i] <= 0 then error("'model' move " .. name .. ".scale must be above 0", 0) end end
        end
        e.model_move[#e.model_move + 1] = s
        keep[#keep + 1] = name   -- a moved part is meant to be seen
      end
      table.sort(e.model_move, function(a, c) return a.name < c.name end)
    end
    local ok, model = pcall(mesh.load_file, util.join(mod_dir, f), { up = m.up, scale = m.scale, flip = m.flip == true })
    if not ok then error("'model' " .. f .. ": " .. tostring(model), 0) end
    if m.follow ~= nil then
      if type(m.follow) ~= "table" or next(m.follow) == nil or #m.follow > 0 then
        error("'model' follow must be an object like { \"service_door\": \"SvcHatch\" }", 0)
      end
      local known = {}
      for _, g in ipairs(model.groups) do known[g] = true end
      e.model_follow = {}
      for g, p in pairs(m.follow) do
        if not known[g] then error("'model' follow: the model has no group '" .. tostring(g) .. "' (o or g lines)", 0) end
        if type(p) ~= "string" or not p:match("^[%a_][%w_]*$") then
          error("'model' follow " .. g .. " must be the name of a part, e.g. \"SvcHatch\"", 0)
        end
        e.model_follow[g] = p
      end
    end
    if m.invisible ~= nil then
      if type(m.invisible) ~= "table" or (next(m.invisible) ~= nil and #m.invisible == 0) then
        error("'model' invisible must be a list of part names", 0)
      end
      for _, p in ipairs(m.invisible) do
        if type(p) ~= "string" or not p:match("^[%a_][%w_]*$") then error("'model' invisible: '" .. tostring(p) .. "' is not a part name", 0) end
      end
      e.model_invisible = m.invisible
    end
    e.model, e.model_keep = model, keep
  end
  -- The space the game keeps free for the object when building: from the model, or given in cm.
  if b.footprint ~= nil then
    local f = b.footprint
    if f == "model" then
      if not e.model then error("'footprint': \"model\" needs a 'model'", 0) end
      local lo, hi = e.model.bounds.min, e.model.bounds.max
      e.footprint = { size = { hi.X - lo.X, hi.Y - lo.Y, hi.Z - lo.Z },
                      center = { (hi.X + lo.X) / 2, (hi.Y + lo.Y) / 2, (hi.Z + lo.Z) / 2 } }
    elseif type(f) == "table" and #f == 0 then
      for k in pairs(f) do
        if k ~= "size" and k ~= "center" then error("'footprint': unknown '" .. tostring(k) .. "' (size, center)", 0) end
      end
      local function vec(v, what, min)
        if type(v) ~= "table" or #v ~= 3 then error("'footprint' " .. what .. " must be a list of 3 numbers (cm)", 0) end
        for i = 1, 3 do
          if type(v[i]) ~= "number" or v[i] ~= v[i] or math.abs(v[i]) > 100000 or (min and v[i] < min) then
            error("'footprint' " .. what .. " must be a list of 3 numbers (cm)" .. (min and ", each at least " .. min or ""), 0)
          end
        end
        return { v[1], v[2], v[3] }
      end
      local size = vec(f.size, "size", 1)
      e.footprint = { size = size, center = f.center and vec(f.center, "center") or { 0, 0, size[3] / 2 } }
    else
      error("'footprint' must be \"model\" or { \"size\": [x, y, z] }", 0)
    end
  end
  return e
end

function buildables.load_file(mod, path, json)
  local data = json.decode(util.read_file(path) or error("cannot read file", 0))
  if type(data) ~= "table" or type(data.buildables) ~= "table" or #data.buildables == 0 then
    error("needs a non-empty 'buildables' list", 0)
  end
  local n = 0
  local mod_dir = path:gsub("\\", "/"):match("^(.*)/[^/]+/[^/]+$") or "."
  for i, b in ipairs(data.buildables) do
    local ok, e = pcall(parse, mod, b, mod_dir)
    if not ok then
      util.err("[%s] %s, buildable #%d: %s", mod, path, i, tostring(e))
    elseif buildables.by_id[e.id:lower()] then
      util.err("[%s] buildable '%s' is already added by mod '%s' (ignored)", mod, e.id, buildables.by_id[e.id:lower()].mod)
    else
      buildables.entries[#buildables.entries + 1] = e
      buildables.by_id[e.id:lower()] = e
      n = n + 1
    end
  end
  return n
end

-- Creating ----------------------------------------------------------------------

local function same(a, b) return ue.is_valid(a) and ue.is_valid(b) and ue.full_name(a) == ue.full_name(b) end

local function index_of(list, obj)
  for i = 1, #list do
    if same(list[i], obj) then return i end
  end
  return nil
end

local function text(v) return tostring(ue.to_lua(v)) end

-- The tab of another buildable of the game, with its translations: a plain text that differs from the
-- game's tab in the player's language (e.g. "Cable management" in a German game) makes a tab of its own.
-- Found by Shinobi (Fiber Cabinet, MIT).
local function copy_category(e, def, base)
  local src = ue.find_object(DATA .. e.category_of .. ".DA_Build_" .. e.category_of)
  if not ue.is_valid(src) then error("'category_of': the game has no buildable '" .. e.category_of .. "'", 0) end
  local want, before = text(src.MenuCategory), text(base.MenuCategory)
  pcall(function() def.MenuCategory = src.MenuCategory end)
  if text(def.MenuCategory) ~= want then parts.set_text(def, base, "MenuCategory", want) end
  if text(base.MenuCategory) ~= before then
    ue.set_path(base, "MenuCategory", before)
    error("'category_of' can't be set without changing the original buildable", 0)
  end
end

local KSL = "/Script/Engine.Default__KismetSystemLibrary"

-- The class for 'class', loaded if it is a blueprint that is not loaded yet.
local function find_class(path)
  local c = ue.find_object(path)
  if not ue.is_valid(c) and path:match("^/Game/") then
    pcall(ue.load_asset, (path:gsub("_C$", "")))
    c = ue.find_object(path)
  end
  if not ue.is_valid(c) then error("'class': the game has no class " .. path, 0) end
  return c
end

-- Points the copy at another class. Checked before writing: a wrong value in a soft reference could crash the game.
local function set_class(e, def, base)
  local class = find_class(e.class)
  local ksl = ue.find_object(KSL) or error("KismetSystemLibrary not found", 0)
  local soft = ksl:Conv_ClassToSoftClassReference(class)
  local back = ksl:Conv_SoftClassReferenceToClass(soft)
  if not same(back, class) then error("'class': can't make a reference to " .. e.class, 0) end
  -- Compared as paths: the base's class is often not loaded yet, and then it resolves to an empty object. Never
  -- written back: writing an empty object's reference would empty the base (seen in game 2026-12-17).
  local function path_of(d) return ksl:Conv_SoftClassReferenceToString(d.ActorClass):ToString() end
  local before = path_of(base)
  def.ActorClass = soft
  if path_of(def) ~= e.class then error("'class' could not be set", 0) end
  if path_of(base) ~= before then error("'class' changed the original buildable: don't save, restart the game", 0) end
end

local function create_definition(e, base)
  -- Same package as the original, like new parts.
  local package = base:GetOuter()
  local name = "DA_Build_" .. e.id
  local path = package:GetFName():ToString() .. "." .. name
  local def = ue.find_object(path)
  if def then return def end
  def = ue.construct(base:GetClass(), package, name, FLAGS, base)
  -- Before the game asks for it the first time: it keeps the footprint once worked out.
  if e.footprint then
    local s, c = e.footprint.size, e.footprint.center
    def.bAutoFootprint = false
    def.FootprintExtent = { X = s[1] / 2, Y = s[2] / 2, Z = s[3] / 2 }
    def.FootprintCenter = { X = c[1], Y = c[2], Z = c[3] }
  end
  parts.set_text(def, base, "DisplayName", e.name)
  if e.description then parts.set_text(def, base, "Description", e.description) end
  if e.category then parts.set_text(def, base, "MenuCategory", e.category) end
  if e.category_of then copy_category(e, def, base) end
  if e.class then set_class(e, def, base) end
  if e.outside ~= nil then
    local was = ue.get_path(base, "Placement.bIgnoreZones")
    ue.set_path(def, "Placement.bIgnoreZones", e.outside)
    if ue.get_path(base, "Placement.bIgnoreZones") ~= was then
      ue.set_path(base, "Placement.bIgnoreZones", was)
      error("'outside' can't be set without changing the original buildable", 0)
    end
  end
  if e.price then def.Cost = e.price end
  if e.refund then def.RefundFraction = e.refund end
  if not ue.find_object(path) then error("the new buildable can't be found as " .. path, 0) end
  return def
end

-- Puts def right after base, so it shows next to it in the build menu.
local function insert_after(list, base_index, def)
  local n = #list
  local _ = list[n + 1]
  if #list ~= n + 1 then error("the build catalog did not grow", 0) end
  for i = n + 1, base_index + 2, -1 do list[i] = list[i - 1] end
  list[base_index + 1] = def
end

local function create(e, catalog)
  local list = catalog.Entries
  local own = ue.find_object(DATA .. e.base .. ".DA_Build_" .. e.id)
  if ue.find_object(DATA .. e.id .. ".DA_Build_" .. e.id) then
    error("the game already has a buildable with this id", 0)
  end
  if own and index_of(list, own) then return own end   -- still there after UE4SS restarted its mods
  local base = ue.find_object(DATA .. e.base .. ".DA_Build_" .. e.base)
  local at = base and index_of(list, base)
  if not at then error("the game has no buildable '" .. e.base .. "' in its build menu", 0) end
  local def = create_definition(e, base)
  parts.keep(catalog, base:GetOuter())
  insert_after(list, at, def)
  if list[at + 1] ~= nil and not same(list[at + 1], def) then error("the new buildable is not in the build catalog", 0) end
  return def
end

-- True while there are buildables that still have to be created.
function buildables.waiting()
  for _, e in ipairs(buildables.entries) do
    if e.state == "waiting" then return true end
  end
  return false
end

-- Loads the build catalog and the progression if the game has not done so yet.
function buildables.load_catalog()
  for _, path in ipairs({ buildables.CATALOG, buildables.PROGRESSION }) do
    if not ue.find_object(path) then ue.load_asset(path) end
  end
  return ue.find_object(buildables.CATALOG) ~= nil
end

-- Creates every missing buildable. Tweaks must be reverted before, or a copy would inherit them.
function buildables.ensure()
  if #buildables.entries == 0 then return end
  local catalog = ue.find_object(buildables.CATALOG)
  if not catalog then return end
  for _, e in ipairs(buildables.entries) do
    if e.state ~= "failed" then
      if e.state == "waiting" then buildables.pick_texts(e) end   -- the game's language is known by now
      local ok, def = pcall(create, e, catalog)
      if not ok then
        e.state, e.error = "failed", tostring(def)
        util.err("[%s] buildable '%s' not added: %s. Don't save a game that uses it.", e.mod, e.id, e.error)
      else
        e.def = def
        if e.unlock_level and not e.unlock_done then
          local uok, uerr = pcall(parts.set_unlock, def, e.unlock_level)
          e.unlock_done = true
          if not uok then
            e.unlock_error = tostring(uerr)
            util.err("[%s] buildable '%s': unlock level not set, it can be built from the start: %s", e.mod, e.id, e.unlock_error)
          end
        end
        if e.state == "waiting" then
          e.state = "active"
          util.log("[%s] new buildable %s '%s' (copy of %s)%s", e.mod, e.id, e.name, e.base,
            e.unlock_level and not e.unlock_error and (", unlocked at level " .. e.unlock_level) or "")
        end
      end
    end
  end
end

-- Build cards -------------------------------------------------------------------
-- The game finds the picture of a card by the name of the build definition, so a copy has none.
-- While the build menu is open, cards of new buildables get the picture of their base, or the
-- mod's own picture.

-- The game (1.0.3) blocks the engine's import for mods and has its own function instead; older versions only have the import.
local function load_picture(e)
  local world = ue.world()
  local ok, t = pcall(function() return ue.find_object(MOD_LIBRARY):LoadModImage(world, e.mod, e.picture_file) end)
  if ok and ue.is_valid(t) then return t end
  ok, t = pcall(function() return ue.find_object(KRL):ImportFileAsTexture2D(world, e.picture) end)
  return ok and ue.is_valid(t) and t or nil
end

local function texture_for(e)
  if ue.is_valid(e.texture) then return e.texture end
  if e.picture then
    local t = load_picture(e)
    if t then
      parts.keep(t, e.def:GetOuter())
      e.texture = t
      return t
    end
    util.err("[%s] buildable '%s': picture %s can't be loaded, the picture of %s is used", e.mod, e.id, e.picture, e.base)
    e.picture = nil
  end
  local path = THUMBS .. e.base .. ".T_Build_" .. e.base
  if not ue.find_object(path) then ue.load_asset(path) end
  e.texture = ue.find_object(path)
  return e.texture
end

local function title_of(card)
  local ok, t = pcall(function() return card.TitleText:GetText():ToString() end)
  return ok and type(t) == "string" and t:lower() or nil
end

local function picture_of(card)
  local ok, r = pcall(function() return card.Picture.Brush.ResourceObject end)
  return ok and ue.is_valid(r) and r or nil
end

local function visibility(widget)
  local ok, v = pcall(function() return widget:GetVisibility() end)
  return ok and v or nil
end

-- Returns how many cards were changed.
function buildables.fix_cards()
  local by_name = {}
  for _, e in ipairs(buildables.entries) do
    if e.state == "active" and ue.is_valid(e.def) then by_name[e.name:lower()] = e end
  end
  if next(by_name) == nil then return 0 end
  -- Looking up all widgets is slow, so the pages are looked up again only now and then.
  buildables.ticks = (buildables.ticks or 0) + 1
  local pages = buildables.pages
  local stale = not pages or buildables.ticks % 8 == 0
  for _, p in ipairs(pages or {}) do if not ue.is_valid(p) then stale = true end end
  if stale then
    pages = FindAllOf("DCTBuildPageWidget") or {}
    buildables.pages = pages
  end
  local fixed = 0
  for _, page in ipairs(pages) do
    local ok, shown = pcall(function() return page:IsVisible() end)
    if ok and shown then
      local grid = page.Grid
      local ours, ref = {}, nil
      for i = 0, grid:GetChildrenCount() - 1 do
        local card = grid:GetChildAt(i)
        local e = by_name[title_of(card) or ""]
        if e then ours[#ours + 1] = { card, e }
        elseif not ref and picture_of(card) then ref = card end
      end
      for _, x in ipairs(ours) do
        local card, e = x[1], x[2]
        local tex = texture_for(e)
        local now = picture_of(card)
        if tex and not (now and ue.full_name(now) == ue.full_name(tex)) then
          card.Picture:SetBrushFromTexture(tex, false)
          if ref then
            local pv, fv = visibility(ref.Picture), visibility(ref.FallbackBox)
            if pv then card.Picture:SetVisibility(pv) end
            if fv then card.FallbackBox:SetVisibility(fv) end
          end
          fixed = fixed + 1
        end
      end
    end
  end
  return fixed
end

-- Placed objects ----------------------------------------------------------------
-- The game keeps every placed object with its build definition in BaquBuildManager.Placed.
-- A placed object shows the name of its actor class, so objects of new buildables get theirs.

local function address(o)
  local ok, a = pcall(function() return o:GetAddress() end)
  return ok and a or nil
end

local function manager()
  local world = ue.world()
  local w = world and address(world)
  if not w then return nil end
  if buildables.manager_world == w and ue.is_valid(buildables.manager) then return buildables.manager end
  buildables.manager, buildables.manager_world = ue.find_current("BaquBuildManager"), w
  return buildables.manager
end

-- Calls fn(actor, entry, record) for every placed object of a new buildable.
local function each_placed(fn)
  local ours = {}
  for _, e in ipairs(buildables.entries) do
    local a = e.state == "active" and ue.is_valid(e.def) and address(e.def)
    if a then ours[a] = e end
  end
  if next(ours) == nil then return end
  local m = manager()
  if not m then return end
  local list = m.Placed
  for i = 1, #list do
    local r = list[i]
    local e = ours[address(r.Definition) or false]
    if e and ue.is_valid(r.Actor) then fn(r.Actor, e, r) end
  end
end

-- Placed objects of a new buildable in the current world.
function buildables.placed(id)
  local want = buildables.by_id[tostring(id):lower()]
  local out = {}
  if not want then return out end
  each_placed(function(actor, e) if e == want then out[#out + 1] = actor end end)
  return out
end

-- Extra outputs ("outputs"). The game does not save them, and when a save loads it moves a cable on an
-- extra output down to the last own output unless the outputs are back right after BeginPlay. At
-- BeginPlay the object is not yet in BaquBuildManager.Placed: its record comes a moment later, before
-- the next object's BeginPlay. So every BeginPlay looks at the newest records for objects that began
-- before. fix_names catches the rest (newly built objects, the last object of a save).
local function give_outputs(actor, e, early)
  if not e.outputs or e.outputs_error then return false end
  local n = ports.count(actor)
  if not n or n >= e.outputs then return false end
  local ok, made = pcall(ports.add, actor, e.outputs)
  if not ok then
    e.outputs_error = tostring(made)
    util.err("[%s] buildable '%s': extra outputs not added: %s", e.mod, e.id, e.outputs_error)
    return false
  end
  events.emit("ports_restored", actor, e.id, early)
  return true
end

local waiting = {}   -- objects with outputs whose BeginPlay ran, not yet found in Placed: { address = actor }
local waiting_n = 0

local function look_at_newest(m)
  local ours = {}
  for _, e in ipairs(buildables.entries) do
    local a = e.outputs and e.state == "active" and ue.is_valid(e.def) and address(e.def)
    if a then ours[a] = e end
  end
  local list = m.Placed
  local n = #list
  for i = n, math.max(1, n - 3), -1 do
    local r = list[i]
    local a = address(r.Actor)
    local actor = a and waiting[a]
    if actor then
      waiting[a] = nil
      waiting_n = waiting_n - 1
      local e = ours[address(r.Definition) or false]
      if e and ue.is_valid(actor) then give_outputs(actor, e, true) end
    end
  end
end

local function on_begin_play(actor)
  if waiting_n > 0 or ports.count(actor) then
    if ports.count(actor) then
      local a = address(actor)
      if a and not waiting[a] then
        if waiting_n >= 16 then waiting, waiting_n = {}, 0 end
        waiting[a] = actor
        waiting_n = waiting_n + 1
      end
    end
    local m = manager()
    if m then look_at_newest(m) end
  end
end

function buildables.watch_outputs()
  if buildables.outputs_hooked then return end
  for _, e in ipairs(buildables.entries) do
    if e.outputs then
      buildables.outputs_hooked = true
      ue.on_begin_play(on_begin_play)
      return
    end
  end
end

-- Values of the placed object ("set"). Set again whenever the game puts its own value back, e.g. after a load.
local function same_value(now, want)
  if type(want) == "number" then return type(now) == "number" and math.abs(now - want) <= 1e-4 * math.max(1, math.abs(want)) end
  if type(want) == "string" then
    local ok, s = pcall(function() return type(now) == "string" and now or now:ToString() end)
    return ok and s == want
  end
  return now == want
end

local function give_values(actor, e)
  local changed = false
  for _, s in ipairs(e.set) do
    if not s.error then
      local ok, now = pcall(ue.get_path, actor, s.path)
      if not ok or now == nil then
        s.error = ok and "no such property" or tostring(now)
      elseif not same_value(now, s.value) then
        local sok, err = pcall(ue.set_path, actor, s.path, s.value)
        if sok then changed = true else s.error = tostring(err) end
      end
      if s.error then util.err("[%s] buildable '%s': %s not set: %s", e.mod, e.id, s.path, s.error) end
    end
  end
  -- Machines draw their screen again only when their state changes: without power, a new capacity would not show.
  if changed then pcall(function() actor:OnRep_Runtime() end) end
  return changed
end

-- Parts of the object moved to fit the model ("model": { "move": ... }), set again after loads.
local part_cache = {}   -- full name of the actor -> part name -> { c = component, orig = original place }
local part_count = 0

local function find_part(actor, name)
  local key = ue.full_name(actor)
  local parts = part_cache[key]
  if not parts then
    if part_count > 1000 then part_cache, part_count = {}, 0 end
    parts = {}; part_cache[key] = parts; part_count = part_count + 1
  end
  local p = parts[name]
  if p and ue.valid(p.c) then return p end
  local cls = ue.find_object("/Script/Engine.SceneComponent")
  if not cls then return nil end
  local ok, list = pcall(function() return actor:K2_GetComponentsByClass(cls) end)
  if not ok or not list then return nil end
  for i = 1, #list do
    local c = list[i]
    if type(c) == "userdata" and c.get then c = c:get() end
    -- valid first: a method on an empty object reference crashes the game, pcall does not help
    local nok, n = false, nil
    if ue.is_valid(c) then nok, n = pcall(function() return c:GetFName():ToString() end) end
    if nok and n == name then
      local l = c.RelativeLocation
      -- The original place stays from the first time: a part found again after a load starts there too.
      p = { c = c, orig = p and p.orig or { l.X, l.Y, l.Z } }
      parts[name] = p
      return p
    end
  end
  return nil
end

local function near(a, b) return math.abs(a - b) <= 0.05 end

local function is_socket(c)
  local ok, yes = pcall(function() return c:IsA("/Script/AITycoon.DCTCablePortComponent") end)
  return ok and yes == true
end

-- Cables at moved sockets: the game builds them a moment after the object (and again while a save loads), so the
-- ModKit checks a few times: after 1, 3, 8 and 20 seconds.
local refreshing = {}   -- full name -> true while checks are planned
local world_gen = 0     -- counts loaded worlds: checks planned in an older world stop without touching its objects
local function plan_refresh(actor)
  local key = ue.full_name(actor)
  if refreshing[key] then return end
  refreshing[key] = true
  local cables = require("dctmk.cables")
  local steps, i, gen = { 1000, 2000, 5000, 12000 }, 0, world_gen
  local function step()
    i = i + 1
    if gen ~= world_gen then return end
    if not ue.valid(actor) then refreshing[key] = nil; return end
    local ok, n = pcall(cables.refresh, actor)
    if ok and n > 0 then util.log("cables at moved sockets laid again: %d (%s)", n, key) end
    if not ok then util.err("cables at moved sockets: %s", tostring(n)) end
    if steps[i + 1] then ue.delay(steps[i + 1], step) else refreshing[key] = nil end
  end
  ue.delay(steps[1], step)
end
-- A new world (a save loaded): parts and planned checks of the old objects are dropped. A full name can come again
-- in the next world, for another object.
function buildables.reset_world()
  world_gen = world_gen + 1
  part_cache, part_count, refreshing = {}, 0, {}
end

local function move_parts(actor, e)
  local changed = false
  local socket_moved = false
  for _, s in ipairs(e.model_move) do
    if not s.error then
      local p = find_part(actor, s.name)
      if not p then
        s.error = "the object has no part '" .. s.name .. "'"
      else
        local ok, err = pcall(function()
          local c, l = p.c, p.c.RelativeLocation
          local want = s.at or (s.by and { p.orig[1] + s.by[1], p.orig[2] + s.by[2], p.orig[3] + s.by[3] })
          if want and not (near(l.X, want[1]) and near(l.Y, want[2]) and near(l.Z, want[3])) then
            c:K2_SetRelativeLocation({ X = want[1], Y = want[2], Z = want[3] }, false, {}, false)
            changed = true
            if is_socket(c) then socket_moved = true end
          end
          if s.rot then
            local r = c.RelativeRotation
            if not (near(r.Pitch, s.rot[1]) and near(r.Yaw, s.rot[2]) and near(r.Roll, s.rot[3])) then
              c:K2_SetRelativeRotation({ Pitch = s.rot[1], Yaw = s.rot[2], Roll = s.rot[3] }, false, {}, false)
              changed = true
            end
          end
          if s.scale then
            local sc = c.RelativeScale3D
            if not (near(sc.X, s.scale[1]) and near(sc.Y, s.scale[2]) and near(sc.Z, s.scale[3])) then
              c:SetRelativeScale3D({ X = s.scale[1], Y = s.scale[2], Z = s.scale[3] })
              changed = true
            end
          end
        end)
        if not ok then s.error = tostring(err) end
      end
      if s.error then util.err("[%s] buildable '%s': part %s not moved: %s", e.mod, e.id, s.name, s.error) end
    end
  end
  if socket_moved then plan_refresh(actor) end
  return changed
end

-- Gives placed objects their name and model. Returns how many objects were changed.
function buildables.fix_names()
  local fixed = 0
  each_placed(function(actor, e)
    local ok, now = pcall(function() return actor.DeviceName:ToString() end)
    if ok and now ~= e.name then
      actor.DeviceName = FText(e.name)
      fixed = fixed + 1
    end
    if e.max_cable_m and not e.cable_error and cables.max_length_of(actor) ~= e.max_cable_m then
      local cok, done, why = pcall(cables.max_length, e.mod, actor, e.max_cable_m)
      if cok and not done and why and not why:find("code_patches.txt", 1, true) then
        e.cable_error = why
        util.err("[%s] buildable '%s': longer cable not set: %s", e.mod, e.id, why)
      elseif not cok then
        e.cable_error = tostring(done)
        util.err("[%s] buildable '%s': longer cable not set: %s", e.mod, e.id, e.cable_error)
      end
      fixed = fixed + 1
    end
    if e.outputs and give_outputs(actor, e, false) then fixed = fixed + 1 end
    if e.set and give_values(actor, e) then fixed = fixed + 1 end
    -- Parts first: a group that follows a part is fastened where the part is now.
    if e.model and e.model_move and move_parts(actor, e) then fixed = fixed + 1 end
    if e.model and not mesh.look_of(actor) then
      local mok, err = pcall(mesh.apply, actor, e.model,
        { keep = e.model_keep, follow = e.model_follow, invisible = e.model_invisible })
      if mok then
        fixed = fixed + 1
        if err and err.missing and #err.missing > 0 and not e.missing_logged then
          e.missing_logged = true
          util.err("[%s] buildable '%s': model parts not found: %s", e.mod, e.id, table.concat(err.missing, ", "))
        end
      else
        e.model, e.model_error = nil, tostring(err)
        util.err("[%s] buildable '%s': model not shown: %s", e.mod, e.id, e.model_error)
      end
    end
  end)
  return fixed
end

-- The build ghost: shows the model while a new buildable with a model is being placed.
local function builder()
  local world = ue.world()
  local w = world and address(world)
  if not w then return nil end
  if buildables.builder_world == w and ue.is_valid(buildables.builder) then return buildables.builder end
  local found
  for _, b in ipairs(ue.find_all_current("BaquBuilderComponent")) do
    local ok, owner = pcall(function() return b:GetOwner() end)
    local ok2, is_local = pcall(function() return owner:IsLocallyControlled() end)
    if not found or (ok and ok2 and is_local) then found = b end
  end
  buildables.builder, buildables.builder_world = found, w
  return found
end

function buildables.fix_preview()
  local b = builder()
  if not b then return false end
  local preview = b.Preview
  if not ue.is_valid(preview) then return false end
  local def = b.Definition
  local a = ue.is_valid(def) and address(def)
  local want
  for _, e in ipairs(buildables.entries) do
    if e.model and e.state == "active" and a and address(e.def) == a then want = e end
  end
  local look = mesh.look_of(preview)
  if want then
    if not look or look.model ~= want.model then
      -- The grid and the snap markers help to place it, so they stay.
      mesh.apply(preview, want.model, { material = preview.GhostMID, plain = true, keep = { "GridPlane", "SnapMarkers" } })
      return true
    end
    -- The ghost makes new meshes when it changes, e.g. when it snaps to something.
    if look.hide_originals then look:hide_originals() end
  elseif look then
    look:remove()
    return true
  end
  return false
end

-- Runs while the game runs, once there are new buildables. A part that fails is switched off
-- and logged once; the others go on.
local JOBS = {
  { name = "build menu pictures", fn = function() return buildables.fix_cards() end, every = 1 },
  { name = "build ghost model", fn = function() return buildables.fix_preview() end, every = 1 },
  -- Once a second: the list of placed objects can be long.
  { name = "names and models of placed objects", fn = function() return buildables.fix_names() end, every = 4 },
}

function buildables.watch_cards()
  if buildables.watching then return end
  for _, e in ipairs(buildables.entries) do
    if e.state == "active" then
      buildables.watching = true
      local ticks, off = 0, {}
      ue.loop(250, function()
        ticks = ticks + 1
        local running = false
        for _, job in ipairs(JOBS) do
          if not off[job] then
            running = true
            if ticks % job.every == 0 then
              local ok, err = pcall(job.fn)
              if not ok then
                off[job] = true
                util.err("%s: %s (switched off until the game restarts)", job.name, tostring(err))
              end
            end
          end
        end
        if not running then buildables.watching = false; return true end
      end)
      return
    end
  end
end

-- The build definition of a new buildable, or nil.
function buildables.definition(id)
  local e = buildables.by_id[tostring(id):lower()]
  if e and e.state == "active" and ue.is_valid(e.def) then return e.def end
  return nil
end

function buildables.status_lines()
  local out = {}
  for _, e in ipairs(buildables.entries) do
    local err = e.error or e.unlock_error
    err = err or e.model_error
    out[#out + 1] = string.format("  %-24s buildable %s: %s%s%s", e.mod, e.id, e.state,
      e.model and (", model " .. e.model.triangles .. " triangles") or "", err and (" - " .. err) or "")
  end
  return out
end

return buildables
