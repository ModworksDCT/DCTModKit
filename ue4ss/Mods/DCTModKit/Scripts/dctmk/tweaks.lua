-- Declarative value tweaks ("data mods") read from JSON.
--
-- A tweak entry:
--   {
--     "target": "settings:DCTMarketSettings",   -- class default object (game settings)
--            | "asset:/Game/DCT/Data/DA_Build_ServerRack.DA_Build_ServerRack"
--            | "all:DCTServerRack",              -- every live instance + future spawns
--     "set":   { "Path.To.Prop": value },
--     "mul":   { "Prop": 0.5 },
--     "add":   { "Prop": 100 },
--     "clamp": { "Prop": [min, max] }
--   }
-- "List[*].Prop" is every entry of a list, counted anew each time the tweaks are applied.
-- Operations run in the order set, mul, add, clamp. The original value of each
-- property is remembered the first time it is touched, so everything can be
-- reverted (hot reload) and stacking mods compound predictably.
-- Since 1.0.3 the game applies tweaks/*.json of mods in DCTMods too, for a save that has the mod switched on. It does so
-- before "game_ready". So a value first seen while game mods are on may hold their change already: see `clean`.
local util = require("dctmk.util")
local ue = require("dctmk.ue")

local tweaks = {
  entries = {},      -- { mod = id, target = str, kind, name, ops }
  originals = {},    -- key "objname|path" -> { obj, path, value, written, clean = value is the game's own }
  known = {},        -- key -> the game's own value, seen while no game mod was on
  order = {},        -- keys in the order they were first touched
  spawn_hooked = {}, -- class -> true
  stats = { applied = 0, failed = 0, pending = 0 },
}

local OPS = { "set", "mul", "add", "clamp" }

local function parse_target(target)
  local kind, name = tostring(target):match("^(%a+):(.+)$")
  if kind == "settings" or kind == "asset" or kind == "all" then return kind, name end
  error("bad target '" .. tostring(target) .. "' (use settings:, asset: or all:)", 0)
end

function tweaks.validate(entry)
  if type(entry) ~= "table" then error("tweak must be an object", 0) end
  parse_target(entry.target)
  local any = false
  for _, op in ipairs(OPS) do
    local v = entry[op]
    if v ~= nil then
      if type(v) ~= "table" then error("'" .. op .. "' must be an object", 0) end
      for path, val in pairs(v) do
        ue.parse_path(path)
        if (op == "mul" or op == "add") and type(val) ~= "number" then
          error(op .. " value for '" .. path .. "' must be a number", 0)
        end
        if op == "clamp" and (type(val) ~= "table" or type(val[1]) ~= "number" or type(val[2]) ~= "number") then
          error("clamp value for '" .. path .. "' must be [min, max]", 0)
        end
      end
      any = true
    end
  end
  if not any then error("tweak has no set/mul/add/clamp", 0) end
end

function tweaks.add_entry(mod_id, entry)
  tweaks.validate(entry)
  local kind, name = parse_target(entry.target)
  tweaks.entries[#tweaks.entries + 1] = { mod = mod_id, target = entry.target, kind = kind, name = name, ops = entry }
end

-- A value that can be kept and compared; nil for structs and the like.
local function plain(obj, path)
  local v = ue.to_lua(ue.get_path(obj, path))
  if type(v) ~= "userdata" and type(v) ~= "table" then return v end
end

-- Returns the remembered original, or nil when the game has applied this file's tweak already.
local function remember(entry, obj, path, game_mods, any_on)
  local key = ue.full_name(obj) .. "|" .. path
  local o = tweaks.originals[key]
  if not o then
    local now = plain(obj, path)
    if not any_on then tweaks.known[key] = now end
    o = { obj = obj, path = path, value = ue.get_path(obj, path), clean = not any_on or (now ~= nil and tweaks.known[key] == now) }
  end
  if entry.file and not o.clean and game_mods[entry.mod:lower()] then return nil end
  if not tweaks.originals[key] then
    tweaks.originals[key] = o
    tweaks.order[#tweaks.order + 1] = key
  end
  return o
end

local function sorted_paths(t)
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = k end
  table.sort(keys)
  return keys
end

-- Applies one entry's operations to one object. Returns number of failures.
local function apply_ops(entry, obj, game_mods, any_on)
  local failed = 0
  for _, op in ipairs(OPS) do
    local values = entry.ops[op]
    if values then
      local paths = {}   -- { path in the object, path as written }
      for _, written in ipairs(sorted_paths(values)) do
        local ok, list = pcall(ue.expand_path, obj, written)
        if ok then
          for _, p in ipairs(list) do paths[#paths + 1] = { p, written } end
        else
          failed = failed + 1
          util.err("[%s] %s %s.%s: %s", entry.mod, op, entry.target, written, tostring(list))
        end
      end
      for _, p in ipairs(paths) do
        local path, val = p[1], values[p[2]]
        local ok, e = pcall(function()
          local original = remember(entry, obj, path, game_mods, any_on)
          if not original then return end
          if op == "set" then
            ue.set_path(obj, path, val)
          else
            local cur = ue.get_path(obj, path)
            if type(cur) ~= "number" then error("'" .. path .. "' is not a number", 0) end
            local new
            if op == "mul" then new = cur * val
            elseif op == "add" then new = cur + val
            else new = math.min(math.max(cur, val[1]), val[2]) end
            if math.type(cur) == "integer" then new = math.floor(new + 0.5) end
            ue.set_path(obj, path, new)
          end
          original.written = plain(obj, path)
        end)
        if not ok then
          failed = failed + 1
          util.err("[%s] %s %s.%s: %s", entry.mod, op, entry.target, path, tostring(e))
        end
      end
    end
  end
  return failed
end

local function resolve_targets(entry)
  if entry.kind == "settings" then
    local o = ue.cdo(entry.name)
    return o and { o } or nil
  elseif entry.kind == "asset" then
    if entry.name:find("*", 1, true) then
      -- Wildcard: "asset:/Game/DCT/Data/DA_Build_ServerRack*" matches every
      -- loaded data asset whose path fits.
      local pat = "^" .. entry.name:gsub("[%^%$%(%)%%%.%[%]%+%-%?]", "%%%0"):gsub("%*", ".*") .. "$"
      local out = {}
      for _, o in ipairs(ue.find_all("/Script/Engine.DataAsset")) do
        local path = ue.full_name(o):match("^%S+%s+(.+)$")
        if path and path:match(pat) and not path:find("Default__", 1, true) then out[#out + 1] = o end
      end
      return #out > 0 and out or nil
    end
    local o = ue.find_object(entry.name)
    return o and { o } or nil
  else
    return ue.find_all(entry.name)
  end
end

local function hook_spawns(class_name)
  local short = ue.normalize_class(class_name)
  if tweaks.spawn_hooked[short] then return end
  tweaks.spawn_hooked[short] = true
  ue.notify_on_new(class_name, function(obj)
    -- Defaults are filled in after construction; wait a moment.
    ue.delay(100, function()
      if not ue.is_valid(obj) then return end
      local game_mods, any_on = ue.game_mods()
      for _, entry in ipairs(tweaks.entries) do
        if entry.kind == "all" and ue.normalize_class(entry.name) == short then
          apply_ops(entry, obj, game_mods, any_on)
        end
      end
    end)
  end)
end

-- Applies every registered entry. Entries whose target is not loaded yet stay
-- pending and are retried on the next call (map load / game ready).
function tweaks.apply_all()
  local stats = { applied = 0, failed = 0, pending = 0, skipped = 0 }
  local game_mods, any_on = ue.game_mods()
  for _, entry in ipairs(tweaks.entries) do
    if tweaks.filter and not tweaks.filter(entry) then
      stats.skipped = stats.skipped + 1
    else
      if entry.kind == "all" then hook_spawns(entry.name) end
      local objs = resolve_targets(entry)
      if objs == nil then
        stats.pending = stats.pending + 1
        entry.done = false
      else
        local fails = 0
        for _, obj in ipairs(objs) do fails = fails + apply_ops(entry, obj, game_mods, any_on) end
        if fails > 0 then stats.failed = stats.failed + 1 else stats.applied = stats.applied + 1 end
        entry.done = true
      end
    end
  end
  tweaks.stats = stats
  return stats
end

-- Re-applying on map load must start from original values, or mul/add would
-- stack each time. So: revert, then apply.
function tweaks.reapply()
  tweaks.revert()
  return tweaks.apply_all()
end

function tweaks.revert()
  for i = #tweaks.order, 1, -1 do
    local key = tweaks.order[i]
    local o = tweaks.originals[key]
    if o and ue.is_valid(o.obj) then
      pcall(function()
        -- Not clean and no longer ours: the game has put its own value back.
        if o.clean or plain(o.obj, o.path) == o.written then ue.set_path(o.obj, o.path, o.value) end
      end)
    end
  end
  tweaks.originals = {}
  tweaks.order = {}
end

-- Removes every entry of one mod. The values come back with the next reapply (revert first).
function tweaks.remove_mod(mod_id)
  local kept, n = {}, 0
  for _, e in ipairs(tweaks.entries) do
    if e.mod == mod_id then n = n + 1 else kept[#kept + 1] = e end
  end
  tweaks.entries = kept
  return n
end

function tweaks.clear()
  tweaks.revert()
  tweaks.entries = {}
end

function tweaks.load_file(mod_id, path, json)
  local src = util.read_file(path)
  if not src then error("cannot read " .. path, 0) end
  local data = json.decode(src)
  local list = data.tweaks or data
  if type(list) ~= "table" then error("expected a 'tweaks' array", 0) end
  local n = 0
  for i, entry in ipairs(list) do
    local ok, e = pcall(tweaks.add_entry, mod_id, entry)
    if ok then n = n + 1; tweaks.entries[#tweaks.entries].file = true else util.err("[%s] %s, tweak #%d: %s", mod_id, path, i, tostring(e)) end
  end
  return n
end

return tweaks
