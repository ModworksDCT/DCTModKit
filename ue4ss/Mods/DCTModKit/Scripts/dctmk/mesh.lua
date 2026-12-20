-- Own 3D models for placed objects: Wavefront OBJ files of a mod, drawn with a ProceduralMeshComponent.
--
--   local model = DCT.mesh.load("models/cabinet.obj")          -- once, at load time
--   local look = DCT.mesh.apply(actor, model)                  -- hides the actor's own meshes
--   look:show("door", false)                                   -- groups are "o"/"g" names of the file
--
-- Colours come from the "Kd" colour of each material in the .mtl file (or "v x y z r g b").
-- Materials whose name starts with "glow" use the actor's own LED material.
local util = require("dctmk.util")
local ue = require("dctmk.ue")

local mesh = {}

local PMC = "/Script/ProceduralMeshComponent.ProceduralMeshComponent"
local MAX_TRIANGLES = 60000

-- Loading -----------------------------------------------------------------------

local function num(s, what, line)
  local n = tonumber(s)
  if not n or n ~= n or n == math.huge or n == -math.huge then error(what .. " on line " .. line .. " is not a number", 0) end
  return n
end

local function read_mtl(path)
  local colors, current = {}, nil
  local text = util.read_file(path)
  if not text then return colors end
  local n = 0
  for line in (text .. "\n"):gmatch("([^\n]*)\n") do
    n = n + 1
    local key, rest = line:match("^%s*(%S+)%s*(.-)%s*$")
    if key == "newmtl" then
      current = rest
      colors[current] = colors[current] or { 0.8, 0.8, 0.8 }
    elseif key == "Kd" and current then
      local r, g, b = rest:match("^(%S+)%s+(%S+)%s+(%S+)")
      if r then colors[current] = { num(r, "Kd", n), num(g, "Kd", n), num(b, "Kd", n) } end
    end
  end
  return colors
end

-- Converts a point of the file into the game: Unreal is Z-up, left-handed and in centimetres.
local function converter(opts)
  local s = opts.scale or 100
  if opts.up == "z" then
    return function(x, y, z) return { X = x * s, Y = -y * s, Z = z * s } end
  end
  -- Y-up, as Blender writes OBJ files by default.
  return function(x, y, z) return { X = x * s, Y = z * s, Z = y * s } end
end

local function cross(a, b, c)
  local ux, uy, uz = b.X - a.X, b.Y - a.Y, b.Z - a.Z
  local vx, vy, vz = c.X - a.X, c.Y - a.Y, c.Z - a.Z
  local x, y, z = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
  local l = math.sqrt(x * x + y * y + z * z)
  if l == 0 then return { X = 0, Y = 0, Z = 1 } end
  return { X = x / l, Y = y / l, Z = z / l }
end

-- Parses OBJ text. Returns { groups = { name, ... }, sections = { { group, material, glow,
-- vertices, triangles, normals, uvs, colors }, ... }, triangles = n, bounds = { min = {X,Y,Z}, max = {X,Y,Z} } }
-- (bounds in cm, of the points the faces use).
function mesh.parse(text, opts, mtl_colors)
  opts = opts or {}
  local conv = converter(opts)
  local flip = opts.flip == true
  local pos, col, uvs = {}, {}, {}
  local mtl = mtl_colors or {}
  local sections, by_key, groups, seen = {}, {}, {}, {}
  local group, material = "default", "default"
  local total = 0
  local lo, hi = { X = math.huge, Y = math.huge, Z = math.huge }, { X = -math.huge, Y = -math.huge, Z = -math.huge }

  local function section()
    local key = group .. "\0" .. material
    local s = by_key[key]
    if not s then
      s = { group = group, material = material, glow = material:lower():match("^glow") ~= nil,
            vertices = {}, triangles = {}, normals = {}, uvs = {}, colors = {} }
      by_key[key] = s
      sections[#sections + 1] = s
      if not seen[group] then seen[group] = true; groups[#groups + 1] = group end
    end
    return s
  end

  local function corner(tok, line)
    local vi, ti = tok:match("^(-?%d+)/?(-?%d*)")
    if not vi then error("face on line " .. line .. " can't be read", 0) end
    vi = math.tointeger(tonumber(vi))
    if vi < 0 then vi = #pos + 1 + vi end
    if not pos[vi] then error("face on line " .. line .. " uses a point that does not exist", 0) end
    ti = tonumber(ti)
    if ti then ti = math.tointeger(ti); if ti < 0 then ti = #uvs + 1 + ti end end
    return vi, ti and uvs[ti]
  end

  local n = 0
  for line in (text .. "\n"):gmatch("([^\n]*)\n") do
    n = n + 1
    local key, rest = line:match("^%s*(%S+)%s*(.-)%s*$")
    if key == "v" then
      local p = {}
      for x in rest:gmatch("%S+") do p[#p + 1] = num(x, "point", n) end
      if #p < 3 then error("point on line " .. n .. " needs x y z", 0) end
      pos[#pos + 1] = conv(p[1], p[2], p[3])
      col[#pos] = #p >= 6 and { p[4], p[5], p[6] } or false
    elseif key == "vt" then
      local u, v = rest:match("^(%S+)%s+(%S+)")
      uvs[#uvs + 1] = { X = num(u or "0", "texture point", n), Y = 1 - num(v or "0", "texture point", n) }
    elseif key == "o" or key == "g" then
      group = rest ~= "" and rest or "default"
    elseif key == "usemtl" then
      material = rest ~= "" and rest or "default"
    elseif key == "f" then
      local corners = {}
      for tok in rest:gmatch("%S+") do corners[#corners + 1] = tok end
      if #corners < 3 then error("face on line " .. n .. " needs 3 points", 0) end
      local s = section()
      local base = mtl[material] or { 1, 1, 1 }
      -- A fan of triangles; every triangle gets its own corners, so faces look flat like the game's models.
      for i = 2, #corners - 1 do
        total = total + 1
        if total > MAX_TRIANGLES then error("the model has more than " .. MAX_TRIANGLES .. " triangles", 0) end
        local ids = { corners[1], corners[i], corners[i + 1] }
        if flip then ids[2], ids[3] = ids[3], ids[2] end
        local pts, tex, cols = {}, {}, {}
        for k = 1, 3 do
          local vi, uv = corner(ids[k], n)
          pts[k], tex[k] = pos[vi], uv or { X = 0, Y = 0 }
          for _, a in ipairs({ "X", "Y", "Z" }) do
            if pts[k][a] < lo[a] then lo[a] = pts[k][a] end
            if pts[k][a] > hi[a] then hi[a] = pts[k][a] end
          end
          local c = col[vi] or base
          cols[k] = { R = c[1], G = c[2], B = c[3], A = 1 }
        end
        local normal = cross(pts[1], pts[3], pts[2])
        for k = 1, 3 do
          local at = #s.vertices
          s.vertices[at + 1] = { X = pts[k].X, Y = pts[k].Y, Z = pts[k].Z }
          s.normals[at + 1] = normal
          s.uvs[at + 1] = tex[k]
          s.colors[at + 1] = cols[k]
          s.triangles[#s.triangles + 1] = at   -- 0-based, as the engine wants it
        end
      end
    end
  end
  if total == 0 then error("the model has no faces", 0) end
  return { groups = groups, sections = sections, triangles = total, colors = mtl, bounds = { min = lo, max = hi } }
end

-- Reads an OBJ file and the .mtl files it names.
function mesh.load_file(path, opts)
  local text = util.read_file(path) or error("can't read " .. path, 0)
  local colors = {}
  local dir = util.dirname(path)
  for name in text:gmatch("mtllib%s+([^\r\n]+)") do
    for k, v in pairs(read_mtl(util.join(dir, util.trim(name)))) do colors[k] = v end
  end
  local model = mesh.parse(text, opts, colors)
  model.file = path
  return model
end

-- Putting a model on an object ---------------------------------------------------

local function comps(actor, class)
  local cls = ue.find_object(class)
  if not cls then return {} end   -- without a class the engine would return every component
  local ok, list = pcall(function() return actor:K2_GetComponentsByClass(cls) end)
  local out = {}
  if ok and list then
    for i = 1, #list do
      local c = list[i]
      if type(c) == "userdata" and c.get then c = c:get() end
      if ue.is_valid(c) then out[#out + 1] = c end
    end
  end
  return out
end

-- The actor's own material: its main mesh is painted with it.
local function base_material(actor, meshes)
  for _, name in ipairs({ "ArtMesh", "Body" }) do
    local ok, c = pcall(function() return actor[name] end)
    if ok and ue.is_valid(c) then
      local ok2, m = pcall(function() return c:GetMaterial(0) end)
      if ok2 and ue.is_valid(m) then return m end
    end
  end
  for _, c in ipairs(meshes) do
    local ok, m = pcall(function() return c:GetMaterial(0) end)
    if ok and ue.is_valid(m) then return m end
  end
  return nil
end

local function glow_material(actor)
  for _, name in ipairs({ "LedMID", "StatusLed" }) do
    local ok, c = pcall(function() return actor[name] end)
    if ok and ue.is_valid(c) then
      if name == "LedMID" then return c end
      local ok2, m = pcall(function() return c:GetMaterial(0) end)
      if ok2 and ue.is_valid(m) then return m end
    end
  end
  return nil
end

-- A dynamic material instance belongs to its object: the engine would hand it back instead of a
-- copy, and the game changes it (the LED colour). Copies start from its parent, with its values.
local function is_mid(m)
  return ue.full_name(m):match("^MaterialInstanceDynamic ") ~= nil
end

local function copy_values(from, to)
  pcall(function()
    local list = from.ScalarParameterValues
    for i = 1, #list do to:SetScalarParameterValue(list[i].ParameterInfo.Name, list[i].ParameterValue) end
  end)
  pcall(function()
    local list = from.VectorParameterValues
    for i = 1, #list do to:SetVectorParameterValue(list[i].ParameterInfo.Name, list[i].ParameterValue) end
  end)
end

-- A new dynamic instance for one section, made from m (or from its parent if m is a dynamic one).
local function section_mid(comp, index, m)
  local source = m
  if is_mid(m) then
    local ok, parent = pcall(function() return m.Parent end)
    if not ok or not ue.is_valid(parent) then return nil end
    source = parent
  end
  comp:SetMaterial(index, source)
  local ok, mid = pcall(function() return comp:CreateDynamicMaterialInstance(index, source, FName("None")) end)
  if not ok or not ue.is_valid(mid) or not is_mid(mid) then return nil end
  if source ~= m then copy_values(m, mid) end
  return mid
end

-- Colour parameters of a material instance and how bright they are now.
local function color_params(m)
  local out = {}
  pcall(function()
    local list = m.VectorParameterValues
    for i = 1, #list do
      local v = list[i]
      local name = v.ParameterInfo.Name:ToString()
      local c = v.ParameterValue
      out[#out + 1] = { name = name, peak = math.max(c.R, c.G, c.B, 1) }
    end
  end)
  return out
end

-- A glowing copy of the LED material in the colour of the file. The LED is driven by colour
-- parameters, so each of them gets the colour, as bright as the LED is now.
local function glow_section(comp, index, glow, c)
  local mid = section_mid(comp, index, glow)
  if not mid then return end
  local params = color_params(glow)
  if #params == 0 then params = { { name = "Color", peak = 1 }, { name = "EmissiveColor", peak = 4 } } end
  for _, p in ipairs(params) do
    pcall(function()
      mid:SetVectorParameterValue(FName(p.name), { R = c[1] * p.peak, G = c[2] * p.peak, B = c[3] * p.peak, A = 1 })
    end)
  end
end

local Look = {}
Look.__index = Look

function Look:groups() return self.model.groups end

function Look:show(group, on)
  local any = false
  for i, s in ipairs(self.model.sections) do
    if s.group == group then
      self.component:SetMeshSectionVisible(i - 1, on ~= false)
      any = true
    end
  end
  if not any then error("the model has no group '" .. tostring(group) .. "'", 2) end
end

-- What the model replaces: meshes, and screens and texts that would float in the air. Cable ports always stay.
local HIDE = { "/Script/Engine.StaticMeshComponent", "/Script/UMG.WidgetComponent", "/Script/Engine.TextRenderComponent" }

-- Hides the actor's own visible parts, except those in keep. The game can add parts later
-- (the build ghost does when it switches buildables), so this can be called again.
function Look:hide_originals()
  local keep, keep_name, seen = {}, {}, {}
  for _, name in ipairs(self.keep) do
    keep_name[name] = true
    local ok, c = pcall(function() return self.actor[name] end)
    if ok and ue.is_valid(c) then keep[ue.full_name(c)] = true end
  end
  -- The cable into the actor stays, with its plugs and clips: the game shows and hides them itself.
  local routes = {}
  for _, route in ipairs(comps(self.actor, "/Script/AITycoon.DCTCableRouteComponent")) do routes[ue.full_name(route)] = true end
  local function of_cable(c)
    if next(routes) == nil then return false end
    local ok, parent = pcall(function() return c:GetAttachParent() end)
    return ok and ue.is_valid(parent) and routes[ue.full_name(parent)] == true
  end
  for _, c in ipairs(self.hidden) do if ue.is_valid(c) then seen[ue.full_name(c)] = true end end
  local n = 0
  for _, class in ipairs(HIDE) do
    for _, c in ipairs(comps(self.actor, class)) do
      local name = ue.full_name(c)
      -- Cable ports stay: the cable tool only finds visible ports. Repair parts stay too: the player can
      -- only open a service hatch that is visible (the game shows and hides them itself).
      if not keep[name] and not keep_name[ue.short_name(c)] and not name:match("^DCTCablePortComponent ")
        and not name:match("^DCTServicePartComponent ") and not of_cable(c) then
        local ok, vis = pcall(function() return c:IsVisible() end)
        if ok and vis then
          c:SetVisibility(false, false)
          pcall(function() c:SetHiddenInGame(true, false) end)
          if not seen[name] then self.hidden[#self.hidden + 1] = c; seen[name] = true end
          n = n + 1
        end
      end
    end
  end
  return n
end

-- Puts the actor's own meshes back and removes the model.
function Look:remove()
  if ue.is_valid(self.component) then pcall(function() self.component:K2_DestroyComponent(self.component) end) end
  for _, c in ipairs(self.followers or {}) do
    if ue.is_valid(c) then pcall(function() c:K2_DestroyComponent(c) end) end
  end
  for _, c in ipairs(self.unseen or {}) do
    if ue.is_valid(c) then
      pcall(function() c:SetRenderInMainPass(true) end)
      pcall(function() c:SetCastShadow(true) end)
    end
  end
  self.followers, self.unseen = {}, {}
  for _, c in ipairs(self.hidden) do
    if ue.is_valid(c) then
      pcall(function() c:SetHiddenInGame(false, false) end)
      pcall(function() c:SetVisibility(true, false) end)
    end
  end
  self.hidden = {}
  if self.actor_key then mesh.looks[self.actor_key] = nil end
end

mesh.looks = {}   -- actor address -> Look

local function key_of(actor)
  local ok, a = pcall(function() return actor:GetAddress() end)
  return ok and a or nil
end

-- The look a model gave an actor, or nil.
function mesh.look_of(actor)
  local k = key_of(actor)
  local l = k and mesh.looks[k]
  if l and ue.is_valid(l.component) then return l end
  return nil
end

-- opts.keep: names of the actor's mesh components that stay visible, e.g. { "StatusLed" }.
-- opts.material: a material for the whole model instead of the actor's own one.
-- opts.plain: use opts.material as it is, without the colours of the file (for the build ghost).
-- opts.follow: { group = "PartName" }: these groups of the model move with that part of the actor, e.g. a door
--   with the service hatch "SvcHatch"; the part is no longer drawn but the player can still use it.
-- opts.invisible: names of parts that are no longer drawn but stay usable (the model draws them).
-- look.missing lists parts that were not found (their groups stay on the model).
function mesh.apply(actor, model, opts)
  opts = opts or {}
  if not ue.is_valid(actor) then error("not a valid object", 2) end
  if type(model) ~= "table" or not model.sections then error("not a model from DCT.mesh.load", 2) end
  local old = mesh.look_of(actor)
  if old then
    if old.model == model then return old end
    old:remove()
  end

  local class = ue.find_object(PMC) or error("the game has no ProceduralMeshComponent", 0)
  local meshes = comps(actor, "/Script/Engine.StaticMeshComponent")
  local material = opts.material or base_material(actor, meshes)
  local glow = glow_material(actor) or material

  -- Parts of the actor by name, for follow and invisible.
  local by_name
  local function part(name)
    if not by_name then
      by_name = {}
      for _, c in ipairs(comps(actor, "/Script/Engine.SceneComponent")) do by_name[ue.short_name(c)] = by_name[ue.short_name(c)] or c end
    end
    return by_name[name]
  end

  -- follow: groups of the model that move with a part of the actor, e.g. a door with the service hatch.
  local groups_of = { [false] = {} }   -- part (or false for the model itself) -> sections
  local order, missing = { false }, {}
  for _, s in ipairs(model.sections) do
    local name = opts.follow and opts.follow[s.group]
    local p = name and part(name)
    if name and not p then missing[name] = true end
    local k = p or false
    if not groups_of[k] then groups_of[k] = {}; order[#order + 1] = k end
    table.insert(groups_of[k], s)
  end

  local function build(list)
    -- Not manual: the engine attaches it to the root with this relative transform.
    local comp = actor:AddComponentByClass(class, false, { Rotation = { X = 0, Y = 0, Z = 0, W = 1 },
      Translation = { X = 0, Y = 0, Z = 0 }, Scale3D = { X = 1, Y = 1, Z = 1 } }, false)
    if not ue.is_valid(comp) then error("can't add a mesh to " .. ue.full_name(actor), 0) end
    comp:SetCollisionEnabled(0)

    -- UE 5: index, vertices, triangles, normals, UV0..UV3, colours, tangents, collision, sRGB.
    local function sections()
      for i, s in ipairs(list) do
        comp:CreateMeshSection_LinearColor(i - 1, s.vertices, s.triangles, s.normals, s.uvs, {}, {}, {}, s.colors, {}, false, false)
      end
    end
    local ok, err = pcall(sections)
    if not ok then
      pcall(function() comp:K2_DestroyComponent(comp) end)
      error(err, 0)
    end
    for i, s in ipairs(list) do
      local m = s.glow and glow or material
      if opts.plain and opts.material then
        comp:SetMaterial(i - 1, opts.material)
      elseif m then
        -- Each material of the file gets the actor's material with its own colour.
        local c = model.colors[s.material]
        if c and s.glow then
          glow_section(comp, i - 1, m, c)
        elseif c then
          local mid = section_mid(comp, i - 1, m)
          if mid then
            pcall(function() mid:SetVectorParameterValue(FName("Color"), { R = c[1], G = c[2], B = c[3], A = 1 }) end)
          end
        elseif not is_mid(m) then
          comp:SetMaterial(i - 1, m)
        else
          section_mid(comp, i - 1, m)
        end
      end
    end
    return comp
  end

  local comp = build(groups_of[false])
  local look = setmetatable({ actor = actor, model = model, component = comp, hidden = {}, keep = opts.keep or {},
    actor_key = key_of(actor), followers = {}, unseen = {}, missing = {} }, Look)
  for name in pairs(missing) do look.missing[#look.missing + 1] = name end
  table.sort(look.missing)

  -- A part the player still uses, but that the model draws itself: not drawn, still there to aim at.
  local function unseen(p)
    pcall(function() p:SetRenderInMainPass(false) end)
    pcall(function() p:SetCastShadow(false) end)
    look.unseen[#look.unseen + 1] = p
  end
  for _, p in ipairs(order) do
    if p then
      local ok, f = pcall(build, groups_of[p])
      if ok then
        -- Keeps its place in the world (the actor's), so from now on it moves with the part.
        pcall(function() f:K2_AttachToComponent(p, FName("None"), 1, 1, 1, false) end)
        look.followers[#look.followers + 1] = f
        unseen(p)
      else
        look.missing[#look.missing + 1] = tostring(f)
      end
    end
  end
  for _, name in ipairs(opts.invisible or {}) do
    local p = part(name)
    if p then unseen(p) else look.missing[#look.missing + 1] = name end
  end
  look:hide_originals()
  if look.actor_key then mesh.looks[look.actor_key] = look end
  return look
end

-- Forgets looks of actors that are gone, e.g. after a load.
function mesh.forget_gone()
  for k, l in pairs(mesh.looks) do
    if not ue.is_valid(l.actor) or not ue.is_valid(l.component) then mesh.looks[k] = nil end
  end
end

return mesh
