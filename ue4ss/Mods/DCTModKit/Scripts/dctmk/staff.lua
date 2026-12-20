-- Where staff may work: they only set off for a desk or a rack if the way stays inside the area of the hall in use
-- (DCTLocation.Size: X measured west from the hall's actor at its east wall, Y across, around the actor) and they
-- only walk where the level's navigation bounds reach. DCT.staff_area stretches both over a box of the mod's, e.g. an
-- office it built, and puts them back when no mod wants more. Not saved: the game sets its own sizes on every load.
-- The way of doing it follows Area Extension and "The Office" by p0st21 (MIT License).
local ue = require("dctmk.ue")
local util = require("dctmk.util")
local blocks = require("dctmk.blocks")

local staff = { boxes = {} }   -- mod id -> { x1, y1, x2, y2 }

local MARGIN = 100
local orig_size = {}           -- hall full name -> { hall, X, Y }
local orig_nav                 -- { volume, scale, loc }
local watching = false

local function hall_in_use()
  for _, loc in ipairs(ue.find_all("DCTLocation")) do
    local ok, on = pcall(function() return loc:IsActive() end)
    if ok and on then return loc end
  end
end

-- The box all mods want, or nil.
local function union()
  local u
  for _, b in pairs(staff.boxes) do
    if not u then u = { b[1], b[2], b[3], b[4] }
    else u = { math.min(u[1], b[1]), math.min(u[2], b[2]), math.max(u[3], b[3]), math.max(u[4], b[4]) } end
  end
  return u
end

local function restore()
  for key, o in pairs(orig_size) do
    if ue.valid(o.hall) then o.hall.Size = { X = o.X, Y = o.Y } end
    orig_size[key] = nil
  end
  if orig_nav then
    local v = orig_nav.volume
    if ue.valid(v) then
      v:SetActorScale3D(orig_nav.scale)
      v:K2_SetActorLocation(orig_nav.loc, false, {}, false)
      local ns = ue.find_all("NavigationSystemV1")[1]
      if ns then ns:OnNavigationBoundsUpdated(v) end
    end
    orig_nav = nil
  end
end

-- Stretches the hall's area and the navigation bounds over u. Returns true when something changed.
local function apply(u)
  local changed = false
  local hall = hall_in_use()
  if hall then
    local key = hall:GetFullName()
    local p, s = hall:K2_GetActorLocation(), hall.Size
    if not orig_size[key] then orig_size[key] = { hall = hall, X = s.X, Y = s.Y } end
    local want_x = math.max(s.X, p.X - u[1] + MARGIN)
    local want_y = math.max(s.Y, 2 * (math.max(math.abs(u[2] - p.Y), math.abs(u[4] - p.Y)) + MARGIN))
    if want_x > s.X + 1 or want_y > s.Y + 1 then hall.Size = { X = want_x, Y = want_y }; changed = true end
  end
  local v = ue.find_all("NavMeshBoundsVolume")[1]
  local ns = ue.find_all("NavigationSystemV1")[1]
  if v and ns then
    local o, e = {}, {}
    v:GetActorBounds(false, o, e, false)
    local x1, x2 = math.min(o.X - e.X, u[1] - MARGIN), math.max(o.X + e.X, u[3] + MARGIN)
    local y1, y2 = math.min(o.Y - e.Y, u[2] - MARGIN), math.max(o.Y + e.Y, u[4] + MARGIN)
    if x1 < o.X - e.X - 1 or x2 > o.X + e.X + 1 or y1 < o.Y - e.Y - 1 or y2 > o.Y + e.Y + 1 then
      local sc, p = v:GetActorScale3D(), v:K2_GetActorLocation()
      if not orig_nav then
        orig_nav = { volume = v, scale = { X = sc.X, Y = sc.Y, Z = sc.Z }, loc = { X = p.X, Y = p.Y, Z = p.Z } }
      end
      v.RootComponent:SetMobility(2)
      v:SetActorScale3D({ X = sc.X * (x2 - x1) / (2 * e.X), Y = sc.Y * (y2 - y1) / (2 * e.Y), Z = sc.Z })
      v:K2_SetActorLocation({ X = p.X + (x1 + x2) / 2 - o.X, Y = p.Y + (y1 + y2) / 2 - o.Y, Z = p.Z }, false, {}, false)
      ns:OnNavigationBoundsUpdated(v)
      changed = true
    end
  end
  return changed
end

-- The navigation mesh is only built anew where the game hears of a change: switching collision off and on says so.
local function refresh_blocks()
  for _, list in pairs(blocks.by_mod) do
    for _, b in ipairs(list) do
      -- A property read on an actor that is gone crashes the game, and pcall does not catch that.
      if ue.valid(b.a) then pcall(function()
        local c = b.a.StaticMeshComponent
        local was = c:GetCollisionEnabled()
        if was ~= 0 then c:SetCollisionEnabled(0); c:SetCollisionEnabled(was) end
      end) end
    end
  end
end

local function check()
  local u = union()
  if not u then restore(); watching = false; return true end   -- stops the loop
  local ok, changed = pcall(apply, u)
  if not ok then util.err("staff area: %s", tostring(changed))
  elseif changed then refresh_blocks() end
end

-- DCT.staff_area({ x1, y1, x2, y2 }): staff may work and walk there too (cm, world). nil: this mod wants no more.
-- The hall's area can only grow west and to both sides: it starts at the hall's east wall.
function staff.set(mod, box)
  if box == nil then
    staff.boxes[mod] = nil
  else
    if type(box) ~= "table" or #box ~= 4 then error("DCT.staff_area({ x1, y1, x2, y2 })", 2) end
    for _, v in ipairs(box) do if type(v) ~= "number" then error("DCT.staff_area: numbers in cm", 2) end end
    staff.boxes[mod] = { math.min(box[1], box[3]), math.min(box[2], box[4]), math.max(box[1], box[3]), math.max(box[2], box[4]) }
  end
  check()
  if staff.boxes[mod] and not watching then
    watching = true
    ue.loop(2000, check)   -- the company can move to another hall at any time
  end
end

-- A new world: the game set its own sizes again, and what the mods built is gone. They ask again for the new one.
function staff.reset_world()
  orig_size, orig_nav = {}, nil
  staff.boxes = {}   -- the loop stops by itself at its next check
end

return staff
