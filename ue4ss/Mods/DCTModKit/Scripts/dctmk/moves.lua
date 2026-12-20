-- DCT.move and DCT.remove: move or demolish what the player built, the way the player does it. The game checks the
-- request, moves the cables along or gives the money back, and says why when it refuses. Host only.
-- Ideas from BuildModePlus by rzrMC and Fiber Cabinet by shinobiofgloom (both MIT).
local ue = require("dctmk.ue")
local util = require("dctmk.util")
local play = require("dctmk.play")

local moves = {}

local BUILDER = "/Script/BaquBuild.BaquBuilderComponent:"
local RACK = "/Script/AITycoon.DCTServerRack"
local PART = "/Script/AITycoon.DCTHardwareModule"
-- How far from the player the game allows each kind of request; read when the request is checked.
local REACH = {
  { "/Script/BaquBuild.Default__BaquBuildSettings", "MaxBuildDistance" },
  { "/Script/AITycoon.Default__DCTBuildActionSettings", "LookReach" },
  { "/Script/AITycoon.Default__DCTBreakdownSettings", "ServiceReach" },
}
local FAR = 1000000
local WAITS = { 100, 400, 1500 }   -- ms: looks for the result, when the game did not answer at once

-- The game answers a request with ClientMoveResult or ClientBuildResult, for the host before the request returns.
local asking = nil                  -- { kind, ok, reason }
local hooked = false

local function answer(kind, ok, reason)
  if not asking or asking.kind ~= kind then return end
  local req = asking
  pcall(function() req.ok = ok:get() == true end)
  pcall(function() req.reason = reason:get():ToString() end)
end

local function hook_results()
  if hooked then return end
  hooked = true
  local function nothing() end
  pcall(ue.register_hook, BUILDER .. "ClientMoveResult", nothing, function(_, ok, reason) answer("move", ok, reason) end)
  pcall(ue.register_hook, BUILDER .. "ClientBuildResult", nothing, function(_, ok, was_placement, reason)
    local okp, placement = pcall(function() return was_placement:get() end)
    if okp and placement == false then answer("remove", ok, reason) end
  end)
end

local function with_reach(fn)
  local before = {}
  for _, r in ipairs(REACH) do
    local o = ue.find_object(r[1])
    local ok, v = pcall(function() return o[r[2]] end)
    if o and ok and type(v) == "number" then
      before[#before + 1] = { o, r[2], v }
      o[r[2]] = FAR
    end
  end
  local ok, e = pcall(fn)
  for _, b in ipairs(before) do b[1][b[2]] = b[3] end
  return ok, e
end

local function refusal(req)
  if req.reason and req.reason ~= "" then return req.reason end
  return "refused (the game gave no reason)"
end

-- send(): the request. there(): is it done? done(ok, why) comes later. Returns true when asked, or false and why.
local function ask(kind, send, there, done)
  hook_results()
  local req = { kind = kind }
  asking = req
  local ok, e = with_reach(send)
  if not ok then return false, tostring(e) end
  if req.ok == false then return false, refusal(req) end
  if not done then return true end
  local i = 0
  local function look()
    i = i + 1
    local okt, yes = pcall(there)
    if req.ok == false then util.try("DCT." .. kind .. " done", done, false, refusal(req))
    elseif okt and yes then util.try("DCT." .. kind .. " done", done, true)
    elseif WAITS[i + 1] then ue.delay(WAITS[i + 1], look)
    else util.try("DCT." .. kind .. " done", done, false, "nothing happened (the game gave no reason)") end
  end
  ue.delay(WAITS[1], look)
  return true
end

local function check(name, actor, opts)
  if opts ~= nil and type(opts) ~= "table" then error(name .. ": options must be a table", 3) end
  if opts and opts.done ~= nil and type(opts.done) ~= "function" then error(name .. ": done must be a function", 3) end
  if not ue.valid(actor) then return "the object is gone" end
  if not ue.has_authority() then return "only the host can do that" end
  if not play.placed_by_game(actor) then return "not something the player built" end
  return nil
end

local function player_and_builder()
  local pc = ue.local_player()
  local ok, builder = pcall(function() return pc:GetBuilder() end)
  if not (ok and ue.valid(builder)) then return nil end
  return pc, builder
end

-- DCT.move(actor, { x =, y =, z =, yaw = }, { grid = true, done = fn(ok, why) }). What is left out of the place stays.
function moves.move(actor, at, opts)
  if type(at) ~= "table" then error("DCT.move: a place { x =, y =, z =, yaw = } in cm is needed", 2) end
  for _, k in ipairs({ "x", "y", "z", "yaw" }) do
    if at[k] ~= nil and type(at[k]) ~= "number" then error("DCT.move: " .. k .. " must be a number", 2) end
  end
  local why = check("DCT.move", actor, opts)
  if why then return false, why end
  opts = opts or {}
  local _, builder = player_and_builder()
  if not builder then return false, "no builder (no game, or the player is not ready)" end
  local now, turned = actor:K2_GetActorLocation(), actor:K2_GetActorRotation()
  local to = { x = at.x or now.X, y = at.y or now.Y, z = at.z or now.Z }
  local yaw = at.yaw or turned.Yaw
  local record = play.record_of(actor)
  local grid = opts.grid ~= false
  local transform = grid and record and play.snapped(record.Definition, to, yaw) or nil
  if not transform then
    local half = math.rad(yaw) / 2
    transform = { Rotation = { X = 0, Y = 0, Z = math.sin(half), W = math.cos(half) },
      Translation = { X = to.x, Y = to.y, Z = to.z }, Scale3D = { X = 1, Y = 1, Z = 1 } }
  end
  local t = transform.Translation
  return ask("move", function() builder:ServerRequestMove(actor, transform, grid and 1 or 0, nil) end, function()
    if not ue.valid(actor) then return false end
    local l = actor:K2_GetActorLocation()
    return math.abs(l.X - t.X) < 2 and math.abs(l.Y - t.Y) < 2
  end, opts.done)
end

-- How many parts a rack holds, as the game counts them when a full rack is sold.
local function parts_in(rack)
  local n = 0
  play.each_record(function(r)
    local a = r.Actor
    if ue.valid(a) and a:IsA(PART) and play.same(a.Rack, rack) then n = n + 1 end
  end)
  return n
end

-- DCT.remove(actor, { contents = true, done = fn(ok, why) }): demolishes it; the player gets back what the game gives.
-- A rack with parts in it only goes with contents = true: the parts are sold with it.
function moves.remove(actor, opts)
  local why = check("DCT.remove", actor, opts)
  if why then return false, why end
  opts = opts or {}
  local pc, builder = player_and_builder()
  if not builder then return false, "no builder (no game, or the player is not ready)" end
  local parts = actor:IsA(RACK) and parts_in(actor) or 0
  if parts > 0 and not opts.contents then
    return false, string.format("the rack still holds %d parts (contents = true sells them too)", parts)
  end
  return ask("remove", function()
    if parts > 0 then pc:ServerSellRackWithContents(actor, parts) else builder:ServerRequestRemove(actor) end
  end, function() return not ue.valid(actor) or not play.placed_by_game(actor) end, opts.done)
end

return moves
