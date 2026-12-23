-- Simple scenery from the engine's basic shapes: coloured blocks, glowing panels, spheres, cylinders. For walls,
-- fences, floors, signs and lamps a mod builds itself. Only on this PC and only for the world in play: nothing is
-- saved and nothing is sent to other players, so every player's mod builds its own (from the same data).
-- From Area Extension (yard, office, park), where hundreds of these make the buildings.
local ue = require("dctmk.ue")

local blocks = {
  by_mod = {},      -- mod id -> list of { a = actor, group = name or nil }
  materials = {},   -- "r,g,b,glow" -> material instance, only while shapes are being built (see paint)
}

local SHAPES = { Cube = true, Sphere = true, Cylinder = true, Cone = true, Plane = true }
local PAINT = "/Engine/BasicShapes/BasicShapeMaterial.BasicShapeMaterial"
local GLOW = "/Engine/EngineMaterials/EmissiveMeshMaterial.EmissiveMeshMaterial"
local ACTOR = "/Script/Engine.StaticMeshActor"
local GREY = { 0.5, 0.5, 0.5 }

local function need(path)
  local o = ue.find_object(path)
  if not ue.is_valid(o) then error(path .. " not found", 0) end
  return o
end

-- The world is looked up at most once a second: a mod may build hundreds of blocks at once.
local world, world_at = nil, -1
local function current_world()
  if world and ue.valid(world) and os.clock() - world_at < 1 then return world end
  world, world_at = ue.world(), os.clock()
  if not world then error("no world (main menu or loading)", 0) end
  return world
end

local function check_color(c, what)
  if c == nil then return GREY end
  if type(c) ~= "table" or type(c[1]) ~= "number" or type(c[2]) ~= "number" or type(c[3]) ~= "number" then
    error(what .. ": color must be { r, g, b }, e.g. { 0.9, 0.55, 0.05 }", 3)
  end
  return c
end

-- One material per colour, shared by the shapes built within a moment: hundreds of shapes stay cheap.
-- Lua must not hold the materials longer: the game crashed on "Return to lobby" while it did (issue 2, by TheFlipside).
-- The shapes keep them alive by themselves.
local dropping = false
local function drop_soon()
  if dropping then return end
  dropping = true
  ue.delay(250, function()
    dropping = false
    blocks.materials = {}
    collectgarbage()
  end)
end

local function paint(comp, color, glow)
  local key = string.format("%g,%g,%g,%s", color[1], color[2], color[3], glow and "glow" or "")
  local m = blocks.materials[key]
  if m and ue.valid(m) then
    comp:SetMaterial(0, m)
    return
  end
  m = comp:CreateDynamicMaterialInstance(0, need(glow and GLOW or PAINT), FName("None"))
  if not ue.is_valid(m) then error("no material for the colour", 0) end
  m:SetVectorParameterValue(FName("Color"), { R = color[1], G = color[2], B = color[3], A = 1 })
  blocks.materials[key] = m
  drop_soon()
end

-- The shape at x, y, z (its middle), sx, sy, sz cm big. opts: color, solid, glow, hidden, shadow, rot, group.
local function make(mod, mesh, x, y, z, sx, sy, sz, opts)
  opts = opts or {}
  if type(opts) ~= "table" then error("options must be a table", 3) end
  local color = check_color(opts.color, "DCT.block")
  local a = current_world():SpawnActor(need(ACTOR), { X = x, Y = y, Z = z }, { Pitch = 0, Yaw = 0, Roll = 0 })
  if not ue.is_valid(a) then error("could not create a shape", 0) end
  local list = blocks.by_mod[mod] or {}
  blocks.by_mod[mod] = list
  list[#list + 1] = { a = a, group = opts.group }
  local c = a.StaticMeshComponent
  c:SetMobility(2)
  c:SetStaticMesh(need("/Engine/BasicShapes/" .. mesh .. "." .. mesh))
  a:SetActorScale3D({ X = sx / 100, Y = sy / 100, Z = sz / 100 })
  -- UE4SS' SpawnActor mixes up pitch and roll, so the rotation is set afterwards.
  if opts.rot then
    a:K2_SetActorRotation({ Pitch = opts.rot.pitch or 0, Yaw = opts.rot.yaw or 0, Roll = opts.rot.roll or 0 }, false)
  end
  local solid = opts.solid
  if solid == nil then solid = not opts.glow end
  c:SetCollisionEnabled(solid and 3 or 0)
  local shadow = opts.shadow
  if shadow == nil then shadow = not opts.glow end
  if not shadow then c:SetCastShadow(false) end
  if opts.hidden then
    a:SetActorHiddenInGame(true)   -- only its collision: a wall nobody sees
  else
    paint(c, color, opts.glow)
  end
  return a
end

local function number(v, what)
  if type(v) ~= "number" or v ~= v then error(what .. " must be a number", 3) end
  return v
end

-- DCT.block(x1, y1, z1, x2, y2, z2, opts): a box from corner to corner, in cm, along the world's axes.
function blocks.block(mod, x1, y1, z1, x2, y2, z2, opts)
  for i, v in ipairs({ x1, y1, z1, x2, y2, z2 }) do number(v, "corner value " .. i) end
  local function order(a, b) if a > b then return b, a end return a, b end
  x1, x2 = order(x1, x2); y1, y2 = order(y1, y2); z1, z2 = order(z1, z2)
  if x2 - x1 < 0.01 or y2 - y1 < 0.01 or z2 - z1 < 0.01 then return nil end   -- nothing to see
  return make(mod, "Cube", (x1 + x2) / 2, (y1 + y2) / 2, (z1 + z2) / 2, x2 - x1, y2 - y1, z2 - z1, opts)
end

-- DCT.shape("Sphere", { x, y, z }, { sx, sy, sz }, opts): a basic shape around its middle, size in cm.
function blocks.shape(mod, mesh, at, size, opts)
  if not SHAPES[mesh] then error("shape must be Cube, Sphere, Cylinder, Cone or Plane", 2) end
  if type(at) ~= "table" or type(size) ~= "table" then error("DCT.shape(mesh, { x, y, z }, { sx, sy, sz }, opts)", 2) end
  local x, y, z = number(at[1] or at.x, "x"), number(at[2] or at.y, "y"), number(at[3] or at.z, "z")
  local sx, sy, sz = number(size[1], "size x"), number(size[2], "size y"), number(size[3], "size z")
  return make(mod, mesh, x, y, z, sx, sy, sz, opts)
end

-- DCT.blocks_clear(group): removes this mod's shapes, all or those of one group. Returns how many.
function blocks.clear(mod, group)
  local list, keep, n = blocks.by_mod[mod] or {}, {}, 0
  for _, b in ipairs(list) do
    if group == nil or b.group == group then
      if ue.valid(b.a) then pcall(function() b.a:K2_DestroyActor() end) end
      n = n + 1
    else
      keep[#keep + 1] = b
    end
  end
  blocks.by_mod[mod] = keep
  return n
end

-- How many shapes a mod has, all or of one group.
function blocks.count(mod, group)
  local n = 0
  for _, b in ipairs(blocks.by_mod[mod] or {}) do
    if (group == nil or b.group == group) and ue.valid(b.a) then n = n + 1 end
  end
  return n
end

-- Block letters, 5 x 7 dots (from Area Extension). Unknown characters are a gap.
local DOTS = {
  A = "01110 10001 10001 11111 10001 10001 10001", B = "11110 10001 10001 11110 10001 10001 11110",
  C = "01110 10001 10000 10000 10000 10001 01110", D = "11110 10001 10001 10001 10001 10001 11110",
  E = "11111 10000 10000 11110 10000 10000 11111", F = "11111 10000 10000 11110 10000 10000 10000",
  G = "01110 10001 10000 10111 10001 10001 01110", H = "10001 10001 10001 11111 10001 10001 10001",
  I = "01110 00100 00100 00100 00100 00100 01110", J = "00111 00010 00010 00010 00010 10010 01100",
  K = "10001 10010 10100 11000 10100 10010 10001", L = "10000 10000 10000 10000 10000 10000 11111",
  M = "10001 11011 10101 10101 10001 10001 10001", N = "10001 11001 10101 10011 10001 10001 10001",
  O = "01110 10001 10001 10001 10001 10001 01110", P = "11110 10001 10001 11110 10000 10000 10000",
  Q = "01110 10001 10001 10001 10101 10010 01101", R = "11110 10001 10001 11110 10100 10010 10001",
  S = "01111 10000 10000 01110 00001 00001 11110", T = "11111 00100 00100 00100 00100 00100 00100",
  U = "10001 10001 10001 10001 10001 10001 01110", V = "10001 10001 10001 10001 10001 01010 00100",
  W = "10001 10001 10001 10101 10101 11011 10001", X = "10001 10001 01010 00100 01010 10001 10001",
  Y = "10001 10001 01010 00100 00100 00100 00100", Z = "11111 00001 00010 00100 01000 10000 11111",
  ["0"] = "01110 10001 10011 10101 11001 10001 01110", ["1"] = "00100 01100 00100 00100 00100 00100 01110",
  ["2"] = "01110 10001 00001 00110 01000 10000 11111", ["3"] = "11110 00001 00001 01110 00001 00001 11110",
  ["4"] = "00010 00110 01010 10010 11111 00010 00010", ["5"] = "11111 10000 11110 00001 00001 10001 01110",
  ["6"] = "01110 10000 10000 11110 10001 10001 01110", ["7"] = "11111 00001 00010 00100 01000 01000 01000",
  ["8"] = "01110 10001 10001 01110 10001 10001 01110", ["9"] = "01110 10001 10001 01111 00001 00001 01110",
  ["$"] = "00100 01111 10100 01110 00101 11110 00100", ["."] = "00000 00000 00000 00000 00000 00100 00100",
  [","] = "00000 00000 00000 00000 00100 00100 01000", ["-"] = "00000 00000 00000 11111 00000 00000 00000",
  [":"] = "00000 00100 00100 00000 00100 00100 00000", ["!"] = "00100 00100 00100 00100 00100 00000 00100",
  ["/"] = "00001 00010 00010 00100 01000 01000 10000", ["+"] = "00000 00100 00100 11111 00100 00100 00000",
  ["^"] = "00011 00110 01100 11111 00110 01100 11000", ["~"] = "00100 00100 01110 01110 11111 11111 01110",
}

-- The text as boxes { x, y, width, height } in dots (y = 0 at the bottom), and its width in dots.
function blocks.letter_boxes(text)
  local out, left = {}, 0
  for ch in tostring(text):upper():gmatch(".") do
    local rows = {}
    for row in (DOTS[ch] or ""):gmatch("%d+") do rows[#rows + 1] = row end
    local used = {}
    local function on(x, y) return rows[y] and rows[y]:sub(x, x) == "1" and not used[y * 10 + x] end
    for y = 1, #rows do
      for x = 1, 5 do
        if on(x, y) then                                  -- the longest line from here, across or down
          local w, h = 1, 1
          while on(x + w, y) do w = w + 1 end
          while on(x, y + h) do h = h + 1 end
          if w >= h then h = 1 else w = 1 end
          for i = 0, w - 1 do for j = 0, h - 1 do used[(y + j) * 10 + x + i] = true end end
          out[#out + 1] = { left + x - 1, 8 - y - h, w, h }
        end
      end
    end
    left = left + 6
  end
  return out, math.max(1, left - 1)
end

-- DCT.text("OFFICE", { x, y, z }, opts): block letters standing upright, their middle at x, y and their foot at z.
-- opts: facing (yaw the letters look to, where the reader stands; default 0 = +X), height (cm, default 50),
-- depth (cm, default 2), and color, glow, group as for DCT.block. Returns the list of actors.
function blocks.text(mod, text, at, opts)
  if type(text) ~= "string" then error("DCT.text(text, { x, y, z }, opts)", 2) end
  if type(at) ~= "table" then error("DCT.text(text, { x, y, z }, opts)", 2) end
  opts = opts or {}
  local x, y, z = number(at[1] or at.x, "x"), number(at[2] or at.y, "y"), number(at[3] or at.z, "z")
  local yaw = number(opts.facing or 0, "facing")
  local d = number(opts.height or 50, "height") / 7
  local depth = number(opts.depth or 2, "depth")
  local a = math.rad(yaw)
  local fx, fy = math.cos(a), math.sin(a)                 -- toward the reader
  local rx, ry = math.sin(a), -math.cos(a)                -- the reader's right: the way the text runs
  local boxes, dots = blocks.letter_boxes(text)
  local shape_opts = { color = opts.color, glow = opts.glow, group = opts.group, shadow = opts.shadow,
    solid = opts.solid == true, rot = { yaw = yaw } }
  local out = {}
  for _, q in ipairs(boxes) do
    local u = (q[1] + q[3] / 2 - dots / 2) * d
    local v = (q[2] + q[4] / 2) * d
    out[#out + 1] = make(mod, "Cube", x + rx * u + fx * depth / 2, y + ry * u + fy * depth / 2, z + v,
      depth, q[3] * d, q[4] * d, shape_opts)
  end
  return out
end

-- A new world: the shapes and materials of the old one are gone with it.
function blocks.reset_world()
  blocks.by_mod, blocks.materials = {}, {}
  world, world_at = nil, -1
end

return blocks
