-- DCT.rack(actor): what a server rack is doing and why it does less than it could, as plain Lua values.
-- Only reads. Ideas from BuildModePlus by rzrMC and Upgrade All by bartek1978 (both MIT).
local ue = require("dctmk.ue")

local racks = {}

local RACK = "/Script/AITycoon.DCTServerRack"

-- The game's numbers as words. A number added by a game update comes as "unknown (12)".
racks.STATUS = { [0] = "off", "missing_parts", "psu_overloaded", "no_power", "running", "throttled", "no_network", "network_outage" }
racks.MODE = { [0] = "projects", "mining", "cloud" }
racks.CAUSE = { [0] = "none", "power_overloaded", "cooling_overloaded", "no_cooling", "power_failure", "cooling_failure",
  "starting_up", "needs_service", "cable_damaged", "splitter_overloaded", "air_filter", "coolant_loop" }
racks.JOB = { [0] = "none", "generator_service", "generator_repair", "coolant_service", "coolant_repair", "rack_network",
  "generator_breaker", "coolant_reset", "air_filter", "generator_auto_swap", "generator_auto_reset", "coolant_auto_flush",
  "reactor_resin", "drive_swap", "blade_swap" }

local function word(names, v)
  local n = math.tointeger(tonumber(v))
  if not n then return nil end
  return names[n] or "unknown (" .. n .. ")"
end

-- "none" is left out, so that a mod can ask `if rack.cause then`.
local function reason(names, v)
  local w = word(names, v)
  return w ~= "none" and w or nil
end

-- fn's value, or nil when the game has no such field or function (any more)
local function read(fn)
  local ok, v = pcall(fn)
  if ok then return v end
  return nil
end

-- An empty reference comes as an object too: never call a method on it.
local function object(fn)
  local o = read(fn)
  return ue.valid(o) and o or nil
end

function racks.read(actor)
  if not ue.valid(actor) then return nil end
  if read(function() return actor:IsA(RACK) end) ~= true then return nil end
  local out = {
    name = ue.to_lua(read(function() return actor:GetRackName() end)),
    tier = tonumber(read(function() return actor.RackTier end)),
    on = read(function() return actor.bPoweredOn end) == true,
    mode = word(racks.MODE, read(function() return actor.RackMode end)),
    group = tonumber(read(function() return actor.RackGroup end)),
    power = { source = object(function() return actor.PowerSource end) },
    cooling = { source = object(function() return actor.CoolingSource end) },
    network = { source = object(function() return actor.DataSource end) },
  }
  local project = tonumber(read(function() return actor.AssignedProjectId end))
  if project and project >= 0 then out.project = project end

  local run = read(function() return actor.Runtime end)
  if run then
    local function num(field) return tonumber(read(function() return run[field] end)) end
    out.status = word(racks.STATUS, read(function() return run.Status end))
    out.tokens_per_second, out.cost_per_second = num("TokensPerSecond"), num("CostPerSecond")
    out.power.factor, out.power.demand_kw, out.power.supply_kw = num("PowerFactor"), num("PowerDemandKW"), num("PowerSupplyKW")
    out.cooling.factor, out.cooling.demand_kw, out.cooling.supply_kw = num("CoolingFactor"), num("CoolingDemandKW"), num("CoolingSupplyKW")
    out.network.factor = num("NetworkFactor")
  end
  out.running = out.status == "running" or out.status == "throttled"

  -- The game's own answer to "why is this rack slow?"
  local slow = read(function() return actor:GetThrottleInfo() end)
  if slow then
    out.cause = reason(racks.CAUSE, read(function() return slow.Cause end))
    out.device = object(function() return slow.Device end)
    out.output = tonumber(read(function() return slow.OutputFactor end))
    out.lost_tokens_per_second = tonumber(read(function() return slow.LostTokensPerSecond end))
  end
  -- A repair or service the rack waits for
  for _, part in ipairs({ "Repair", "FilterRepair", "LoopRepair" }) do
    local c = not out.job and object(function() return actor[part] end)
    if c then out.job = reason(racks.JOB, read(function() return c.State.Job end)) end
  end
  return out
end

return racks
