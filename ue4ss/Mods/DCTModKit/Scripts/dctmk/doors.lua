-- Doors that open by themselves: a mod's own actors (e.g. from DCT.block) slide or swing open while somebody is near,
-- and close again. Only on this PC, like the blocks: each player's mod moves its own copy, and the game's staff and
-- other players open them too, because every pawn counts. From Area Extension (sliding, swinging and lorry gates).
local ue = require("dctmk.ue")
local util = require("dctmk.util")

local doors = { list = {} }

local LOOK_EVERY = 0.25   -- s between looks for who is near
local loop

local function vec(v, what)
  if type(v) ~= "table" then error(what .. " must be { x, y, z }", 3) end
  local x, y, z = v[1] or v.x or 0, v[2] or v.y or 0, v[3] or v.z or 0
  if type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" then error(what .. " must be numbers", 3) end
  return x, y, z
end

local function ease(t) return t * t * (3 - 2 * t) end

-- Where a part stands at `s` (0 shut .. 1 open).
local function place(d, p, s)
  local x, y, z = p.x, p.y, p.z
  local yaw = p.yaw
  if d.kind == "slide" then
    x, y, z = x + d.move[1] * s, y + d.move[2] * s, z + d.move[3] * s
  else
    local phi = math.rad(d.angle * s)
    local c, n = math.cos(phi), math.sin(phi)
    local dx, dy = p.x - d.hinge[1], p.y - d.hinge[2]
    x, y = d.hinge[1] + dx * c - dy * n, d.hinge[2] + dx * n + dy * c
    yaw = yaw + d.angle * s
  end
  p.a:K2_SetActorLocation({ X = x, Y = y, Z = z }, false, {}, false)
  if d.kind == "swing" then p.a:K2_SetActorRotation({ Pitch = p.pitch, Yaw = yaw, Roll = p.roll }, false) end
end

local function wanted(d)
  if d.forced ~= nil then return d.forced and 1 or 0 end
  local n = d.near
  for _, cls in ipairs(d.who) do
    for _, a in ipairs(ue.find_all(cls) or {}) do
      local ok, q = pcall(function() return a:K2_GetActorLocation() end)
      if ok and q and q.X > n[1] and q.X < n[3] and q.Y > n[2] and q.Y < n[4] then return 1 end
    end
  end
  return 0
end

local function step()
  local now = os.clock()
  local look = now - (doors.looked or -1) >= LOOK_EVERY
  if look then doors.looked = now end
  for i = #doors.list, 1, -1 do
    local d = doors.list[i]
    local dt = math.min(0.1, now - (d.at or now))
    d.at = now
    local ok, e = pcall(function()
      -- Also between two looks while it moves: a call on an actor that is gone can crash the game.
      if look or d.open ~= d.want then
        for k = #d.parts, 1, -1 do if not ue.valid(d.parts[k].a) then table.remove(d.parts, k) end end
        if #d.parts == 0 then d.gone = true; return end
      end
      if look then d.want = wanted(d) end
      if d.open == d.want then return end
      local run = dt / d.seconds
      d.open = d.want > d.open and math.min(1, d.open + run) or math.max(0, d.open - run)
      local s = ease(d.open)
      for _, p in ipairs(d.parts) do place(d, p, s) end
    end)
    if not ok then
      d.gone = true
      util.err("[%s] door stopped: %s", d.mod, tostring(e))
    end
    if d.gone then table.remove(doors.list, i) end
  end
  if #doors.list == 0 then loop = nil; return true end   -- stops the loop
end

-- DCT.door(actors, opts): opts.near = { x1, y1, x2, y2 } (who stands there opens it), and either
-- slide = { x, y, z } (cm it moves when open) or swing = { hinge = { x, y }, angle = 90 } (turns around a
-- vertical axis). seconds (default 1), who (classes that open it, default { "Pawn" }).
-- Returns a handle: handle.open(true/false/nil) forces it open or shut (nil: by itself again), handle.remove().
function doors.add(mod, actors, opts)
  if type(actors) ~= "table" or #actors == 0 then error("DCT.door(actors, opts): actors must be a list", 2) end
  if type(opts) ~= "table" then error("DCT.door(actors, opts): opts are missing", 2) end
  local near = opts.near
  if type(near) ~= "table" or #near ~= 4 then error("'near' must be { x1, y1, x2, y2 }", 2) end
  for _, v in ipairs(near) do if type(v) ~= "number" then error("'near' must be numbers", 2) end end
  local d = { mod = mod, open = 0, want = 0, parts = {},
    near = { math.min(near[1], near[3]), math.min(near[2], near[4]), math.max(near[1], near[3]), math.max(near[2], near[4]) },
    seconds = opts.seconds or 1, who = opts.who or { "Pawn" } }
  if type(d.seconds) ~= "number" or d.seconds <= 0 then error("'seconds' must be a number above 0", 2) end
  if type(d.who) ~= "table" then error("'who' must be a list of classes", 2) end
  if opts.slide ~= nil and opts.swing ~= nil then error("use either 'slide' or 'swing'", 2) end
  if opts.slide ~= nil then
    d.kind, d.move = "slide", { vec(opts.slide, "'slide'") }
  elseif type(opts.swing) == "table" then
    d.kind = "swing"
    local hx, hy = vec(opts.swing.hinge, "'swing.hinge'")
    d.hinge, d.angle = { hx, hy }, opts.swing.angle or 90
    if type(d.angle) ~= "number" then error("'swing.angle' must be a number", 2) end
  else
    error("give 'slide' = { x, y, z } or 'swing' = { hinge = { x, y }, angle = 90 }", 2)
  end
  for _, a in ipairs(actors) do
    if not ue.valid(a) then error("an actor of the door is not valid", 2) end
    local p, r = a:K2_GetActorLocation(), a:K2_GetActorRotation()
    d.parts[#d.parts + 1] = { a = a, x = p.X, y = p.Y, z = p.Z, pitch = r.Pitch, yaw = r.Yaw, roll = r.Roll }
  end
  doors.list[#doors.list + 1] = d
  if not loop then loop = true; ue.loop(1, step) end
  local handle = {}
  function handle.open(v) d.forced = v; d.want = wanted(d) end
  function handle.state() return d.open end
  function handle.remove()
    for i, x in ipairs(doors.list) do if x == d then table.remove(doors.list, i); break end end
  end
  return handle
end

-- A new world: its doors are gone.
function doors.reset_world()
  doors.list = {}   -- the loop stops by itself at its next step
end

return doors
