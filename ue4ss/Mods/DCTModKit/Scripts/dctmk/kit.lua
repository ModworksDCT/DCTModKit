-- Mod discovery, load order, loading and the game lifecycle wiring.
local util = require("dctmk.util")
local json = require("dctmk.json")
local ue = require("dctmk.ue")
local events = require("dctmk.events")
local tweaks = require("dctmk.tweaks")
local patches = require("dctmk.patches")
local parts = require("dctmk.parts")
local buildables = require("dctmk.buildables")
local cables = require("dctmk.cables")
local deliveries = require("dctmk.deliveries")
local dlls = require("dctmk.dlls")
local ui = require("dctmk.ui")
local api = require("dctmk.api")
local play = require("dctmk.play")

local kit = {
  mods = {},          -- in load order
  mods_by_id = {},
  exports = {},
  spawn_events = {},
  mods_dir = nil,
  reapply_pending = false,
}

-- Manifest --------------------------------------------------------------------

local function read_manifest(dir, folder)
  local path = util.join(dir, "mod.json")
  local src = util.read_file(path)
  if not src then error("mod.json missing", 0) end
  local m = json.decode(src)
  if type(m) ~= "table" then error("mod.json must be an object", 0) end
  m.id = m.id or folder
  if type(m.id) ~= "string" or not m.id:match("^[%w_%-]+$") then
    error("'id' may only contain letters, digits, _ and -", 0)
  end
  m.name = m.name or m.id
  m.version = m.version or "0.0.0"
  m.multiplayer = m.multiplayer or "host_only"
  if m.multiplayer ~= "host_only" and m.multiplayer ~= "any" then
    error("'multiplayer' must be \"host_only\" or \"any\"", 0)
  end
  m.requires = m.requires or {}
  m.load_after = m.load_after or {}
  m.dir = dir
  m.state = "found"
  return m
end

-- load_order.txt: one mod id per line; "-Id" disables, "#" comments.
local function read_load_order(mods_dir)
  local order, disabled = {}, {}
  local src = util.read_file(util.join(mods_dir, "load_order.txt"))
  if not src then return order, disabled end
  for line in src:gmatch("[^\r\n]+") do
    line = util.trim(line)
    if line ~= "" and line:sub(1, 1) ~= "#" then
      if line:sub(1, 1) == "-" then
        disabled[util.trim(line:sub(2))] = true
      else
        order[#order + 1] = line
      end
    end
  end
  return order, disabled
end

-- Sorts mods: load_order.txt first, then alphabetically; requires/load_after
-- always win. Mods in a dependency cycle are marked failed.
function kit.sort(mods, order)
  local rank = {}
  for i, id in ipairs(order) do rank[id] = i end
  local by_id = {}
  for _, m in ipairs(mods) do by_id[m.id] = m end
  local base = { table.unpack(mods) }
  table.sort(base, function(a, b)
    local ra, rb = rank[a.id] or math.huge, rank[b.id] or math.huge
    if ra ~= rb then return ra < rb end
    return a.id:lower() < b.id:lower()
  end)

  local out, mark = {}, {}
  local function visit(m, stack)
    if mark[m.id] == "done" then return true end
    if mark[m.id] == "visiting" then
      m.state = "failed"; m.error = "dependency cycle: " .. table.concat(stack, " -> ") .. " -> " .. m.id
      return false
    end
    mark[m.id] = "visiting"
    stack[#stack + 1] = m.id
    local deps = {}
    for dep in pairs(m.requires) do deps[#deps + 1] = dep end
    for _, dep in ipairs(m.load_after) do deps[#deps + 1] = dep end
    table.sort(deps)
    for _, dep in ipairs(deps) do
      local d = by_id[dep]
      if d and not visit(d, stack) then
        if m.state ~= "failed" then m.state = "failed"; m.error = d.error end
      end
    end
    stack[#stack] = nil
    mark[m.id] = "done"
    out[#out + 1] = m
    return m.state ~= "failed"
  end
  for _, m in ipairs(base) do visit(m, {}) end
  return out
end

local function check_requirements(m)
  if m.min_modkit and util.compare_versions(api.VERSION, m.min_modkit) < 0 then
    return "needs DCT ModKit " .. m.min_modkit .. " (installed " .. api.VERSION .. ")"
  end
  for dep, ver in pairs(m.requires) do
    local d = kit.mods_by_id[dep]
    if not d then return "requires missing mod '" .. dep .. "'" end
    if d.state ~= "loaded" then return "requires '" .. dep .. "', which did not load" end
    if type(ver) == "string" and ver ~= "" and util.compare_versions(d.version, ver) < 0 then
      return "requires '" .. dep .. "' " .. ver .. "+ (found " .. d.version .. ")"
    end
  end
  return nil
end

-- Loading ---------------------------------------------------------------------

local function make_env(m, DCT)
  local env = setmetatable({ DCT = DCT }, { __index = _G })
  -- require() looks in the mod's own folder first.
  local cache = {}
  env.require = function(name)
    if cache[name] ~= nil then return cache[name] end
    local file = util.join(m.dir, (name:gsub("%.", "/")) .. ".lua")
    if util.exists(file) then
      local chunk, e = loadfile(file, "t", env)
      if not chunk then error(e, 2) end
      local r = chunk()
      if r == nil then r = true end
      cache[name] = r
      return r
    end
    return require(name)
  end
  return env
end

-- Data: patches/*.json (code patches, off until the player approves the mod)
local function load_patches(m)
  local dir = util.join(m.dir, "patches")
  for _, f in ipairs(util.list_dir(dir, "file")) do
    if f:lower():match("%.json$") then
      local ok, e = pcall(patches.load_file, m.id, util.join(dir, f), json)
      if not ok then util.err("[%s] %s: %s", m.id, f, tostring(e)) end
    end
  end
end

-- Data: parts/*.json (new hardware parts). Only read at game start.
local function load_parts(m)
  local dir = util.join(m.dir, "parts")
  for _, f in ipairs(util.list_dir(dir, "file")) do
    if f:lower():match("%.json$") then
      local ok, e = pcall(parts.load_file, m.id, util.join(dir, f), json)
      if not ok then util.err("[%s] %s: %s", m.id, f, tostring(e)) end
    end
  end
end

-- Data: buildables/*.json (new buildables). Only read at game start.
local function load_buildables(m)
  local dir = util.join(m.dir, "buildables")
  for _, f in ipairs(util.list_dir(dir, "file")) do
    if f:lower():match("%.json$") then
      local ok, e = pcall(buildables.load_file, m.id, util.join(dir, f), json)
      if not ok then util.err("[%s] %s: %s", m.id, f, tostring(e)) end
    end
  end
end

local function load_mod(m)
  local reason = check_requirements(m)
  if reason then m.state = "failed"; m.error = reason; return end

  -- Data: tweaks/*.json
  local tweak_dir = util.join(m.dir, "tweaks")
  local count = 0
  for _, f in ipairs(util.list_dir(tweak_dir, "file")) do
    if f:lower():match("%.json$") then
      local ok, n = pcall(tweaks.load_file, m.id, util.join(tweak_dir, f), json)
      if ok then count = count + n else util.err("[%s] %s: %s", m.id, f, tostring(n)) end
    end
  end
  m.tweak_count = count

  -- Code: main.lua
  local main = util.join(m.dir, m.main or "main.lua")
  if util.exists(main) then
    local DCT = api.create(m, kit)
    local env = make_env(m, DCT)
    local chunk, e = loadfile(main, "t", env)
    if not chunk then m.state = "failed"; m.error = e; return end
    local ok, err = pcall(chunk)
    if not ok then
      events.off_owner(m.id)
      m.state = "failed"; m.error = tostring(err)
      return
    end
  end
  load_patches(m)
  load_parts(m)
  load_buildables(m)
  m.state = "loaded"
end

function kit.discover(mods_dir)
  local order, disabled = read_load_order(mods_dir)
  local found = {}
  local folders, readable = util.list_dir(mods_dir, "dir")
  if not readable then
    kit.unreadable = true
    util.err("NO MODS LOADED: the mods folder could not be read. Restart the game. If it happens again, check your antivirus.")
  end
  for _, folder in ipairs(folders) do
    if folder:sub(1, 1) ~= "_" and folder:sub(1, 1) ~= "." then
      local dir = util.join(mods_dir, folder)
      if util.exists(util.join(dir, "mod.json")) then
        local ok, m = pcall(read_manifest, dir, folder)
        if not ok then
          util.err("mod folder '%s': %s", folder, tostring(m))
        elseif kit.mods_by_id[m.id] then
          util.err("duplicate mod id '%s' in '%s' (ignored)", m.id, folder)
        elseif disabled[m.id] or m.enabled == false then
          m.state = "disabled"
          kit.mods_by_id[m.id] = m
        else
          found[#found + 1] = m
          kit.mods_by_id[m.id] = m
        end
      end
    end
  end
  return kit.sort(found, order)
end

function kit.load_all(mods_dir)
  kit.mods_dir = mods_dir
  util.mkdir(mods_dir)
  kit.mods = kit.discover(mods_dir)
  for _, m in ipairs(kit.mods) do
    if m.state ~= "failed" then load_mod(m) end
    if m.state == "loaded" then
      util.log("loaded %s %s (%d tweaks)", m.id, m.version, m.tweak_count or 0)
    else
      util.err("mod '%s' not loaded: %s", m.id, tostring(m.error))
    end
  end
  for id, m in pairs(kit.mods_by_id) do
    if m.state == "disabled" then util.log("disabled: %s", id) end
  end
  if next(kit.mods_by_id) == nil and not kit.unreadable then util.log("no mods found in %s", mods_dir) end
  events.emit("mods_loaded")
end

-- Multiplayer: tweaks of host_only mods apply only with authority (solo/host).
local function mod_allowed(id)
  local m = kit.mods_by_id[id]
  if m and m.multiplayer == "any" then return true end
  return ue.has_authority()
end
tweaks.filter = function(entry) return mod_allowed(entry.mod) end
cables.approved = function(id) return patches.approved_ids()[id] == true and mod_allowed(id) end

function kit.reapply(reason)
  kit.reapply_pending = false
  -- New parts are copies of untouched originals, so tweaks have to be off while they are made.
  tweaks.revert()
  util.try("new parts", parts.ensure)
  util.try("new buildables", buildables.ensure)
  local s = tweaks.reapply()
  util.log("tweaks (%s): %d applied, %d failed, %d waiting for content, %d skipped (no authority)",
    reason, s.applied, s.failed, s.pending, s.skipped)
  util.try("code patches", patches.sync, mod_allowed)
  util.try("longer cables", cables.sync)
  events.emit("tweaks_applied", s.applied)
end

-- Coalesces many DCT.tweak() calls into one reapply.
function kit.request_reapply()
  if kit.reapply_pending then return end
  kit.reapply_pending = true
  ue.delay(200, function() kit.reapply("lua") end)
end

-- New parts and buildables must exist before a save is loaded, so they are created in the main menu.
local PART_TRIES = 120
local function waiting() return parts.waiting() or buildables.waiting() end
function kit.wait_for_parts()
  if not waiting() then return end
  local tries = 0
  ue.loop(1000, function()
    tries = tries + 1
    -- A player controller shows that the engine is up and the menu is open.
    if tries >= 2 and ue.find_first("PlayerController") then
      local ready = true
      if parts.waiting() then
        local ok, r = util.try("loading the hardware catalog", parts.load_catalog)
        ready = ok and r
      end
      if buildables.waiting() then
        local ok, r = util.try("loading the build catalog", buildables.load_catalog)
        ready = ready and ok and r
      end
      if ready then kit.reapply("new parts") end
    end
    if not waiting() then return true end
    if tries >= PART_TRIES then
      if parts.waiting() then util.err("new parts were not added: the game's hardware catalog was not found") end
      if buildables.waiting() then util.err("new buildables were not added: the game's build catalog was not found") end
      return true
    end
  end)
end

-- Hot reload of data (tweaks/*.json + config). Lua code needs a game restart
-- or UE4SS' own "restart all mods" key.
function kit.reload_data()
  tweaks.clear()
  util.try("code patches", patches.clear)
  for _, m in ipairs(kit.mods) do
    if m.state == "loaded" then
      local dir = util.join(m.dir, "tweaks")
      for _, f in ipairs(util.list_dir(dir, "file")) do
        if f:lower():match("%.json$") then
          local ok, e = pcall(tweaks.load_file, m.id, util.join(dir, f), json)
          if not ok then util.err("[%s] %s: %s", m.id, f, tostring(e)) end
        end
      end
      load_patches(m)
    end
  end
  kit.reapply("hot reload")
  events.emit("data_reloaded")
end

-- For mods (DCT.reload): one reload, a moment later, also when asked from inside "data_reloaded".
function kit.request_reload()
  if kit.reload_pending then return end
  kit.reload_pending = true
  ue.delay(200, function()
    kit.reload_pending = false
    util.try("reloading data", kit.reload_data)
  end)
end

function kit.status_text()
  local lines = { "DCT ModKit " .. api.VERSION .. " - mods:" }
  local ids = {}
  for id in pairs(kit.mods_by_id) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local m = kit.mods_by_id[id]
    lines[#lines + 1] = string.format("  %-24s %-8s %s%s", id, m.version, m.state, m.error and (" - " .. m.error) or "")
  end
  for _, l in ipairs(patches.status_lines()) do lines[#lines + 1] = l end
  for _, l in ipairs(dlls.status_lines()) do lines[#lines + 1] = l end
  for _, l in ipairs(parts.status_lines()) do lines[#lines + 1] = l end
  for _, l in ipairs(buildables.status_lines()) do lines[#lines + 1] = l end
  for _, l in ipairs(cables.status_lines()) do lines[#lines + 1] = l end
  for _, l in ipairs(require("dctmk.languages").status_lines()) do lines[#lines + 1] = l end
  return table.concat(lines, "\n")
end

-- Game lifecycle ----------------------------------------------------------------

-- The engine's LoadMap hook does not fire for every level change in this game,
-- so "map_loaded" is also emitted from game_ready when the world is new.
local last_world_name = nil
local map_world = nil   -- address of the world the LoadMap hook reported last, until its DCTGameState is there

local function emit_map_loaded(world)
  local name = world and ue.full_name(world) or "?"
  if name == last_world_name then return false end
  last_world_name = name
  events.emit("map_loaded", world)
  return true
end

-- Objects of the old world: never touch them again.
local function reset_world()
  play.reset_level()
  cables.reset_looks()
  buildables.reset_world()
  require("dctmk.blocks").reset_world()
  require("dctmk.doors").reset_world()
  require("dctmk.staff").reset_world()
  require("dctmk.prompts").reset_world()
  last_world_name = nil   -- the same map again is a new world too
end

function kit.wire_game()
  -- Extra outputs of new buildables must be back right after BeginPlay when a save loads.
  util.try("extra outputs", buildables.watch_outputs)
  util.try("part rules", require("dctmk.fits").start)
  ue.on_map_loaded(function(world)
    deliveries.reset()
    ui.reset()
    reset_world()
    map_world = ue.is_valid(world) and world:GetAddress() or nil
    ue.in_game_thread(function()
      kit.reapply("map loaded")
      emit_map_loaded(world)
    end)
  end)

  ue.notify_on_new("DCTGameState", function(gs)
    deliveries.reset()
    ui.reset()
    -- From the main menu into a save the LoadMap hook stays silent (seen in game), so the new world shows here first.
    -- A co-op guest's hook comes before this: what mods built for that same world since then stays.
    local here = ue.world_address(gs)
    if not here or here ~= map_world then
      reset_world()
    end
    map_world = nil
    -- Give the game a moment to finish loading the save.
    ue.delay(1000, function()
      if not ue.is_valid(gs) then return end
      kit.reapply("game ready")
      emit_map_loaded(ue.world())
      deliveries.reset(gs)
      util.try("menus", ui.game_ready)
      util.try("build menu pictures", buildables.watch_cards)
      util.try("save in play", require("dctmk.saves").game_ready)
      events.emit("game_ready", gs)
    end)
  end)

  kit.wait_for_parts()
end

return kit
