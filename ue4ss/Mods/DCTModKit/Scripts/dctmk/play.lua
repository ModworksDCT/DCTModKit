-- Helpers around playing: what the player aims at, vetoes on building, money and the company level.
-- Ideas from community mods: MultiMove by Oxren (aiming), BuildLimit by CosCosCos and Second Floor by TheBeepBoop
-- (the CanPlace veto), TheOffice by p0st21 and the DCT helpers by TheBeepBoop (money). The code is the ModKit's own.
local util = require("dctmk.util")
local ue = require("dctmk.ue")
local events = require("dctmk.events")

local play = {}

-- Aiming ---------------------------------------------------------------------------

local KSL, KML = "/Script/Engine.Default__KismetSystemLibrary", "/Script/Engine.Default__KismetMathLibrary"
local NONE = { R = 0, G = 0, B = 0, A = 0 }
local VISIBILITY = 0

local function unwrap(v)
  local ok, inner = pcall(function() return v:get() end)
  return (ok and inner ~= nil) and inner or v
end

local function placed_by_game(actor)
  for _, manager in ipairs(ue.find_all_current("BaquBuildManager")) do
    local ok, yes = pcall(function() return manager:IsRegistered(actor) end)
    if ok and yes == true then return true end
  end
  return false
end

-- The thing the player built that `actor` belongs to: itself or a parent (attached to / owned by), nil if none.
-- A part in a rack counts as the rack.
function play.placed_owner(actor)
  local current = actor
  for _ = 1, 5 do
    if not ue.valid(current) then return nil end
    local ok, rack = pcall(function()
      return current:IsA("/Script/AITycoon.DCTHardwareModule") and current:GetRack() or nil
    end)
    if ok and ue.valid(rack) then current = rack end
    if placed_by_game(current) then return current end
    local okp, parent = pcall(function() return current:GetAttachParentActor() end)
    if not (okp and ue.valid(parent)) then
      okp, parent = pcall(function() return current:GetOwner() end)
    end
    current = okp and parent or nil
  end
  return nil
end

local function reach()
  local s = ue.cdo("DCTBuildActionSettings")
  local ok, r = pcall(function() return s.LookReach end)
  return (ok and type(r) == "number" and r > 0) and r or 500
end

-- DCT.aim{ reach = cm, through = true } -> actor, { location, distance, component, placed }
-- actor: what the player looks at, or with `through` the first built thing behind walls and other objects.
-- placed: the built thing it belongs to (or nil). Only on this PC, for the local player.
function play.aim(opts)
  opts = opts or {}
  local pc = ue.local_player()
  if not ue.valid(pc) then return nil end
  local pawn = pc.Pawn
  if not ue.valid(pawn) then return nil end
  local ksl, kml = ue.find_object(KSL), ue.find_object(KML)
  if not ksl or not kml then return nil end
  local cam = pc.PlayerCameraManager
  local from, rot = cam:GetCameraLocation(), cam:GetCameraRotation()
  local dir = kml:GetForwardVector(rot)
  local length = tonumber(opts.reach) or (opts.through and 3000 or reach())
  local to = { X = from.X + dir.X * length, Y = from.Y + dir.Y * length, Z = from.Z + dir.Z * length }
  local ignore = { pawn }
  for _ = 1, (opts.through and 12 or 1) do
    local hit = {}
    if not ksl:LineTraceSingle(pawn, { X = from.X, Y = from.Y, Z = from.Z }, to, VISIBILITY, false, ignore, 0, hit, true, NONE, NONE, 0) then
      return nil
    end
    local thing = unwrap(hit.HitObjectHandle and hit.HitObjectHandle.ReferenceObject and hit.HitObjectHandle.ReferenceObject:Get())
    local component = unwrap(hit.Component)
    if ue.valid(thing) and thing:IsA("/Script/Engine.ActorComponent") then component, thing = thing, thing:GetOwner() end
    if not ue.valid(thing) and ue.valid(component) then thing = component:GetOwner() end
    if not ue.valid(thing) then return nil end
    local placed = play.placed_owner(thing)
    if not opts.through or placed then
      local l = hit.Location or hit.ImpactPoint
      return opts.through and placed or thing, {
        location = l and { X = l.X, Y = l.Y, Z = l.Z },
        distance = hit.Distance,
        component = ue.valid(component) and component or nil,
        placed = placed,
        socket = play.is_socket(component) or nil,   -- true when it is a cable socket
      }
    end
    ignore[#ignore + 1] = thing
  end
  return nil
end

-- Is E (or the use key) the game's own right now? true and why: "cable" while the player carries a cable, "socket"
-- while they look at a cable socket, "menu" while the mouse cursor shows (a game screen or another menu is open).
-- A mod with its own menu on E opens it only when this gives false. Idea from GlasfaserSchrank by shinobiofgloom (MIT).
function play.game_uses_e()
  local pc = ue.local_player()
  if not ue.valid(pc) then return true, "menu" end
  local ok, cursor = pcall(function() return pc.bShowMouseCursor end)
  if ok and cursor == true then return true, "menu" end
  local pawn = pc.Pawn
  if ue.valid(pawn) then
    local cok, src = pcall(function() return pawn.CarriedCableSource end)
    if cok and ue.valid(src) then return true, "cable" end
  end
  local aok, _, info = pcall(play.aim)
  if aok and info and play.is_socket(info.component) then return true, "socket" end
  return false
end

-- A cable socket's catch area: the game names it ..._Catch.
function play.is_socket(component)
  if not ue.valid(component) then return false end
  local ok, name = pcall(function() return component:GetFName():ToString() end)
  return ok and type(name) == "string" and name:find("_Catch", 1, true) ~= nil
end

-- Vetoes on building ------------------------------------------------------------------
-- The game asks BaquBuildRules:CanPlace before every placement, and every frame while the player holds a preview.
-- One hook for all mods; the first veto wins.

local vetoes = {}            -- { mod, fn, errors }
local hooked, shape, broken = false, nil, false
local MAX_ERRORS = 20

local function is_check(x)
  local ok, b = pcall(function() return x.bAllowed end)
  return ok and type(b) == "boolean"
end

local function is_request(x)
  local ok, n = pcall(function() return x.Transform.Translation.X end)
  return ok and type(n) == "number"
end

-- Which parameter is the answer and which the request: found once, from what they hold.
local function find_shape(args, n)
  local check, request
  for i = 1, n do
    local x = unwrap(args[i])
    if x ~= nil then
      if not check and is_check(x) then check = i elseif not request and is_request(x) then request = i end
    end
  end
  return check and request and { check = check, request = request } or nil
end

local function after_can_place(_, ...)
  if broken or #vetoes == 0 then return end
  local n, args = select("#", ...), { ... }
  if not shape or n < math.max(shape.check, shape.request) then
    shape = find_shape(args, n)
    if not shape then
      broken = true
      util.err("building vetoes are off: the parameters of CanPlace were not recognised (%d values)", n)
      return
    end
  end
  local check, request = unwrap(args[shape.check]), unwrap(args[shape.request])
  if check.bAllowed ~= true then return end            -- the game already says no
  for _, v in ipairs(vetoes) do
    if v.errors < MAX_ERRORS then
      local ok, reason = pcall(v.fn, request)
      if not ok then
        v.errors = v.errors + 1
        util.err("[%s] building veto: %s%s", v.mod, tostring(reason), v.errors >= MAX_ERRORS and " (switched off)" or "")
      elseif reason then
        check.bAllowed = false
        pcall(function() check.Reason = FText(tostring(reason)) end)
        return
      end
    end
  end
end

-- fn(request) -> nil to allow, or the text the player sees. request: Definition, Transform, Builder (the player
-- controller), MoveTarget (set when the player moves a built thing). Runs very often: keep it quick.
function play.on_can_place(mod_id, fn)
  if type(fn) ~= "function" then error("DCT.on_can_place needs a function", 2) end
  vetoes[#vetoes + 1] = { mod = mod_id, fn = fn, errors = 0 }
  if hooked then return end
  hooked = true
  local ok, e = pcall(ue.register_hook, "/Script/BaquBuild.BaquBuildRules:CanPlace", function() end, after_can_place)
  if not ok then util.err("building vetoes: could not hook CanPlace: %s", tostring(e)) end
end

-- Money -----------------------------------------------------------------------------

play.CATEGORIES = {
  products = 0, investor_bonus = 1, sales = 2, power = 3, cooling = 4, hardware = 5, construction = 6, location = 7,
  other = 8, platform = 9, marketing = 10, supplies = 11, staff = 12, mining = 13, cloud = 14,
}

local function state() return ue.find_current("DCTGameState") end

local function category(name)
  local c = play.CATEGORIES[name or "other"]
  if not c then error("unknown money category: " .. tostring(name), 3) end
  return c
end

-- The company's money, nil without a save.
function play.money()
  local gs = state()
  if not gs then return nil end
  local ok, m = pcall(function() return gs.CompanyMoney end)
  return ok and math.tointeger(m) or nil
end

-- Adds money (the host only: false for a guest). Shows up in the finance overview under `category`.
function play.add_money(amount, cat)
  amount = math.tointeger(amount) or error("DCT.add_money: whole number expected", 2)
  local c = category(cat)
  local gs = state()
  if not gs or not ue.has_authority() then return false end
  gs:AddMoney(amount, c)
  return true
end

-- Spends money if the company can afford it: true when paid. The host only.
function play.spend_money(amount, cat)
  amount = math.tointeger(amount) or error("DCT.spend_money: whole number expected", 2)
  local c = category(cat)
  local gs = state()
  if not gs or not ue.has_authority() then return false end
  return gs:TrySpendMoney(amount, c) == true
end

-- The game keeps everything that was built in BaquBuildManager.Placed. fn(record) for each; a value ends the search.
local function each_record(fn)
  for _, manager in ipairs(ue.find_all_current("BaquBuildManager")) do
    local n = 0
    pcall(function() n = #manager.Placed end)
    for i = 1, n do
      local ok, r = pcall(function() return fn(manager.Placed[i]) end)
      if ok and r ~= nil then return r end
    end
  end
  return nil
end

-- What the player paid for a built thing: the game gives (a share of) it back when the thing is demolished.
-- DCT.add_paid(actor, amount) adds to it, e.g. for an upgrade bought later. Host only. Returns the new sum or nil.
-- Idea from GlasfaserSchrank by shinobiofgloom (MIT).
local function same(a, b)
  if a == b then return true end
  -- never call a method on an empty object reference: it crashes the game, pcall does not help
  if not (ue.is_valid(a) and ue.is_valid(b)) then return false end
  local ok, x, y = pcall(function() return a:GetAddress(), b:GetAddress() end)
  return ok and x ~= nil and x == y
end

play.same, play.each_record, play.placed_by_game = same, each_record, placed_by_game

-- The game's record of a built thing (Actor, Definition, PaidCost, ...), or nil.
function play.record_of(actor)
  return each_record(function(r) if same(r.Actor, actor) then return r end end)
end

function play.add_paid(actor, amount)
  amount = math.tointeger(amount) or error("DCT.add_paid: whole number expected", 2)
  if not ue.valid(actor) or not ue.has_authority() then return nil end
  return each_record(function(entry)
    if not same(entry.Actor, actor) then return nil end
    entry.PaidCost = math.max(0, entry.PaidCost + amount)
    return entry.PaidCost
  end)
end

function play.paid(actor)
  if not ue.valid(actor) then return nil end
  return each_record(function(entry)
    if same(entry.Actor, actor) then return entry.PaidCost end
  end)
end

-- Placing objects -------------------------------------------------------------------------
-- DCT.place(what, { x =, y =, z = 0.6, yaw = 0 }, opts) asks the game to build an object like the player would: the
-- game checks the spot, charges its price and saves the object with its cables like anything that was built.
-- what: a buildable id (buildables/*.json of any mod), a game definition name ("DA_Build_StorageRackS1"), a path or
-- the definition object. On the grid (default) the ModKit moves the spot to the game's own grid place for that object
-- (BaquBuildSubsystem:SnapToGrid); opts.grid = false places freely, which the game refuses for some objects ("Grid
-- placement only"). opts.any_level = true lets it be placed before its unlock level. opts.done(actor, why)
-- comes when the object stands (actor), or with nil and the game's reason when it was refused. Host only. Returns true when asked, or false and
-- why. Idea and measurements from the mod Outdoor Area: the player's builder, reach lifted while asking.
local PROGRESSION = "/Game/DCT/Data/DA_DCT_Progression.DA_DCT_Progression"
local BUILD_SETTINGS = "/Script/BaquBuild.Default__BaquBuildSettings"

local function definition(what)
  if type(what) == "userdata" then return ue.is_valid(what) and what or nil end
  if type(what) ~= "string" then return nil end
  local def = require("dctmk.buildables").definition(what)
  if def then return def end
  local path = what:find("/", 1, true) and what or ("/Game/DCT/Data/" .. what .. "." .. what)
  return ue.find_object(path)
end

local function unlock_row(def)
  local ksl, prog = ue.find_object(KSL), ue.find_object(PROGRESSION)
  if not (ksl and prog) then return nil end
  local want = ue.full_name(def)
  local ok, row = pcall(function()
    local rows = prog.BuildableUnlocks
    for i = 1, #rows do
      local o = ksl:Conv_SoftObjectReferenceToObject(rows[i].Definition)
      if ue.is_valid(o) and ue.full_name(o) == want then return rows[i] end
    end
  end)
  return ok and row or nil
end

-- Placed entries of a definition: address of the actor -> true
local function placed_of(def)
  local out = {}
  each_record(function(e)
    if same(e.Definition, def) and ue.is_valid(e.Actor) then out[e.Actor:GetAddress()] = e.Actor end
  end)
  return out
end

-- DCT.built() -> everything the player built, DCT.built(what) -> only that (what as in DCT.place).
-- { { actor, name = "DA_Build_Ups", id = id of a new buildable or nil, definition, paid, at = { x, y, z, yaw } }, ... }
-- `at` fits DCT.place. Idea from BuildModePlus by rzrMC and Upgrade All by bartek1978 (both MIT).
function play.built(what)
  -- By its name too: definitions of other mods are not in the game's folder.
  local want = what ~= nil and definition(what) or nil
  local by_name = what ~= nil and not want and tostring(what) or nil
  local ids = {}
  for _, e in ipairs(require("dctmk.buildables").entries or {}) do
    if e.state == "active" and ue.is_valid(e.def) then ids[e.def:GetAddress()] = e.id end
  end
  local out = {}
  each_record(function(r)
    local actor, def = r.Actor, r.Definition
    if (want and not same(def, want)) or (by_name and not (ue.is_valid(def) and ue.short_name(def) == by_name)) then return nil end
    if not ue.valid(actor) then return nil end
    local item = { actor = actor, paid = r.PaidCost }
    if ue.is_valid(def) then item.definition, item.name, item.id = def, ue.short_name(def), ids[def:GetAddress()] end
    local l, rot = actor:K2_GetActorLocation(), actor:K2_GetActorRotation()
    item.at = { x = l.X, y = l.Y, z = l.Z, yaw = rot.Yaw }
    out[#out + 1] = item
  end)
  return out
end

-- The game's answer to a build request: ClientBuildResult(bSuccess, bWasPlacement, Reason), e.g. "Grid placement only -
-- switch to grid". One hook, set at the first DCT.place.
local last_result = nil   -- { ok, reason, t }
local result_hooked = false
local function hook_result()
  if result_hooked then return end
  result_hooked = true
  pcall(ue.register_hook, "/Script/BaquBuild.BaquBuilderComponent:ClientBuildResult", function() end, function(_, ok, was, reason)
    local r = nil
    pcall(function() r = reason:get():ToString() end)
    local placement = true
    pcall(function() placement = was:get() end)
    if placement then last_result = { ok = ok:get(), reason = r, t = os.clock() } end
  end)
end

-- The place on the game's grid for this definition, as the player would get it (BaquBuildSubsystem:SnapToGrid).
local function snapped(def, at, yaw)
  local sub = ue.find_current("BaquBuildSubsystem")
  if not sub then return nil end
  local out = {}
  local ok = pcall(function() sub:SnapToGrid(def, { X = at.x, Y = at.y, Z = tonumber(at.z) or 0 }, yaw, out) end)
  local t = ok and (out.OutActorTransform or out)
  local okt, tr, q = pcall(function() return t.Translation, t.Rotation end)
  if not (okt and tr and q and type(tr.X) == "number") then return nil end
  return { Rotation = { X = q.X, Y = q.Y, Z = q.Z, W = q.W }, Translation = { X = tr.X, Y = tr.Y, Z = tr.Z },
    Scale3D = { X = 1, Y = 1, Z = 1 } }
end

play.snapped = snapped

local function near_spot(actor, at)
  local ok, l = pcall(function() return actor:K2_GetActorLocation() end)
  if not ok or not l then return false end
  local dx, dy = l.X - at.x, l.Y - at.y
  return dx * dx + dy * dy <= 60 * 60   -- the grid moves it a little
end

function play.place(what, at, opts)
  opts = opts or {}
  if type(at) ~= "table" or type(at.x) ~= "number" or type(at.y) ~= "number" then
    error("DCT.place: a place { x =, y =, z =, yaw = } in cm is needed", 2)
  end
  if opts.done ~= nil and type(opts.done) ~= "function" then error("DCT.place: done must be a function", 2) end
  local def = definition(what)
  if not def then return false, "no build definition '" .. tostring(what) .. "' (not loaded yet?)" end
  if not ue.has_authority() then return false, "only the host can place" end
  local pc = ue.local_player()
  local okb, builder = pcall(function() return pc:GetBuilder() end)
  if not (okb and ue.valid(builder)) then return false, "no builder (no game, or the player is not ready)" end
  local before = opts.done and placed_of(def) or nil
  local yaw = math.rad(tonumber(at.yaw) or 0)
  local grid = opts.grid ~= false
  -- On the grid the game wants its own grid place: the ModKit asks the game for it.
  local transform = grid and snapped(def, at, tonumber(at.yaw) or 0) or {
    Rotation = { X = 0, Y = 0, Z = math.sin(yaw / 2), W = math.cos(yaw / 2) },
    Translation = { X = at.x, Y = at.y, Z = tonumber(at.z) or 0.6 },
    Scale3D = { X = 1, Y = 1, Z = 1 },
  }
  hook_result()
  last_result = nil
  local asked = os.clock()
  -- The game builds only within 8 m of the player (read on every request) and checks the unlock level for this
  -- request too: both are lifted while asking and put back right after.
  local settings = ue.find_object(BUILD_SETTINGS)
  local reach = settings and settings.MaxBuildDistance
  local row = opts.any_level and unlock_row(def) or nil
  local level = row and row.Level
  if reach then settings.MaxBuildDistance = 1000000 end
  if level then row.Level = 1 end
  local ok, e = pcall(function()
    builder:ServerRequestPlace(def, transform, grid and 1 or 0, nil, nil, 0)
  end)
  if level then row.Level = level end
  if reach then settings.MaxBuildDistance = reach end
  if not ok then return false, tostring(e) end
  if opts.done then
    local waits, i = { 300, 700, 2000 }, 0
    local function look()
      i = i + 1
      for addr, actor in pairs(placed_of(def)) do
        if not before[addr] and near_spot(actor, at) then
          util.try("DCT.place done", opts.done, actor)
          return
        end
      end
      local refused = last_result and last_result.t >= asked and last_result.ok == false
      if waits[i + 1] and not (refused and i >= 2) then ue.delay(waits[i + 1], look)
      else
        local why = refused and last_result.reason or "not built (the game gave no reason)"
        util.try("DCT.place done", opts.done, nil, why)
      end
    end
    ue.delay(waits[1], look)
  end
  return true
end

-- Marks in the save ---------------------------------------------------------------------
-- A mark is a name in the game's own list of XP marks (Progression.XPMarks). The game keeps it in the save file and
-- copies the list to every co-op player, so a mark fits yes/no states such as "bought". It can't be taken back.
-- Idea and measurements from the mod Outdoor Area (DCT-OutdoorArea): unknown names stay in the list after loading.

local function marks()
  local gs = state()
  if not gs then return nil end
  local ok, list = pcall(function() return gs:GetProgression().XPMarks end)
  return ok and list or nil
end

local function check_name(name)
  if type(name) ~= "string" or not name:match("^[%w_]+$") or #name > 60 then
    error("a mark is a name of letters, digits and _ (at most 60)", 3)
  end
end

function play.has_mark(mod_id, name)
  check_name(name)
  local list = marks()
  if not list then return false end
  local want, found = "Mod_" .. mod_id .. "_" .. name, false
  pcall(function()
    list:ForEach(function(_, e)
      if not found and e:get():ToString() == want then found = true end
    end)
  end)
  return found
end

-- Sets the mark; true when it is there. Host only: a guest gets false, the host's marks reach it by themselves.
function play.mark(mod_id, name)
  check_name(name)
  if play.has_mark(mod_id, name) then return true end
  if not ue.has_authority() then return false end
  local list = marks()
  if not list then return false end
  local ok = pcall(function() list[list:GetArrayNum() + 1] = FName("Mod_" .. mod_id .. "_" .. name) end)
  return ok and play.has_mark(mod_id, name)
end

-- Company level ---------------------------------------------------------------------
-- "level_up"(new_level, old_level) when the company level rises. Not when a save loads.

local last_level, watching = nil, false
function play.reset_level() last_level = nil end
function play.watch_level()
  local level = ue.company_level()
  if not level then return end
  if last_level and level > last_level then events.emit("level_up", level, last_level) end
  last_level = level
end

-- Started by the first mod that listens to "level_up": the level is read once a second.
function play.start_level_watch()
  if watching then return end
  watching = true
  ue.loop(1000, function() util.try("company level", play.watch_level) end)
end

return play
