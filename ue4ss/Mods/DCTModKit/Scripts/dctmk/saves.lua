-- Data per save: a mod keeps its own values with the save they belong to.
--
-- The game does not tell which save is loaded. It reads a save into a DCTSaveGame object (Info.Slot, Name, Level,
-- Money) when it loads one, when it writes one and when the menu lists them. The ModKit looks at each such object
-- 30 and 330 ms after it appears (never longer: heavier work while the game saves froze it in GlasfaserSchrank):
--   - written while a game runs and its numbers are the live ones: the game was just saved to that slot;
--   - at game_ready: the newest object of the last 3 minutes whose numbers fit the world is the save just loaded.
-- A new game has no slot until its first save; its data is kept until then, like the game keeps the world.
-- The data of a mod is the file DCTMods/_saves/<mod id>/<slot>.json, written each time the game saves. Not in the mod's
-- own folder: a launcher replaces that folder on every update of the mod. Folders that start with "_" are no mods for
-- the ModKit nor for the launcher.
-- Idea and measurements from GlasfaserSchrank by shinobiofgloom (MIT).
local util = require("dctmk.util")
local ue = require("dctmk.ue")
local json = require("dctmk.json")
local events = require("dctmk.events")

local saves = {
  slot = nil,          -- slot of the save in play ("DCT_20261213202729_Testing"), nil for a new game
  name = nil,          -- its name as the game shows it
  seen = {},           -- recent save objects: { slot, name, level, money, t }
  data = {},           -- mod id -> table for the current save
  dirs = {},           -- mod id -> mod folder
  watching = false,
  world = nil,         -- full name of the game state the data belongs to
}

local function live()
  local gs = ue.find_current("DCTGameState")
  if not gs then return nil end
  local level, money
  pcall(function() level = gs.Progression.Level end)
  pcall(function() money = gs.CompanyMoney end)
  if type(level) ~= "number" or type(money) ~= "number" then return nil end
  return { level = level, money = money, gs = ue.full_name(gs) }
end

-- Money moves while the game runs: a save written 30 ms ago is nearly exact, a loaded one is some seconds old.
local function close(a, b, share, least)
  if type(a) ~= "number" or type(b) ~= "number" then return false end
  return math.abs(a - b) <= math.max(least, math.abs(b) * share)
end

local function str(v)
  local ok, s = pcall(function() return v:ToString() end)
  return ok and s or nil
end

-- "Backup_..." are the game's own backups, never the save in play.
local function valid_slot(s)
  return type(s) == "string" and s:match("^[%w_%-%.]+$") ~= nil and #s <= 120 and not s:find("^Backup_")
end

-- DCTMods/_saves/<mod id>: next to the mod folders
local function dir_of(id)
  local mods = saves.dirs[id]:match("^(.*)[/\\][^/\\]+[/\\]?$") or saves.dirs[id]
  return util.join(mods, "_saves", id)
end
local function file_of(id, slot) return util.join(dir_of(id), slot .. ".json") end

-- JSON keys are text: a key that was a whole number ({ [5] = true }, a list with gaps) comes back as one.
local function number_keys(t)
  local out = {}
  for k, v in pairs(t) do
    if type(v) == "table" then v = number_keys(v) end
    local n = type(k) == "string" and k:match("^%-?%d+$") and math.tointeger(tonumber(k))
    if n and tostring(n) == k then k = n end
    out[k] = v
  end
  return out
end

local function decode(src)
  local ok, doc = pcall(json.decode, src)
  if ok and type(doc) == "table" and type(doc.data) == "table" then return number_keys(doc.data) end
  return nil
end

local function read(id, slot)
  local path = file_of(id, slot)
  local src = util.read_file(path)
  if not src then
    -- the game stopped between the two renames of a write: the last good data is in the .bak
    src = util.read_file(path .. ".bak")
    if not src then return {} end
    util.warn("[%s] data of save %s read from %s.bak", id, slot, slot)
  end
  local data = decode(src)
  if data then return data end
  -- Kept for the player, never written over: the next save starts a new file.
  local broken = util.join(dir_of(id), slot .. ".broken-" .. os.date("%Y%m%d-%H%M%S") .. ".json")
  local moved = os.rename(path, broken)
  util.warn("[%s] data of save %s can't be read, starting empty%s", id, slot,
    moved and (" (the file is kept as " .. broken .. ")") or "")
  return {}
end

-- Writes a whole new file next to the old one and swaps them: a crash or a full disk while writing never leaves a
-- half file. The previous file stays as <slot>.json.bak.
local function write_safe(path, text)
  local tmp, bak = path .. ".tmp", path .. ".bak"
  local ok, e = util.write_file(tmp, text)
  if not ok then os.remove(tmp); return false, e end
  if util.read_file(tmp) ~= text then os.remove(tmp); return false, "the written file reads back different" end
  if util.exists(path) then
    os.remove(bak)
    local rok, re = os.rename(path, bak)
    if not rok then os.remove(tmp); return false, re end
  end
  local rok, re = os.rename(tmp, path)
  if not rok then os.rename(bak, path); return false, re end
  return true
end

-- Writes every mod's data to the current slot. Only the host saves.
function saves.write_all(why)
  if not saves.slot or not ue.has_authority() then return 0 end
  local n = 0
  for id, t in pairs(saves.data) do
    if next(t) ~= nil or util.exists(file_of(id, saves.slot)) then
      -- one level at a time: the native helper makes no parent folders
      util.mkdir((dir_of(id):gsub("[/\\][^/\\]+$", "")))
      util.mkdir(dir_of(id))
      local doc = { slot = saves.slot, name = saves.name, written = os.date("%Y-%m-%d %H:%M:%S"), data = t }
      local ok, text = pcall(json.encode, doc, true)
      if not ok then
        util.err("[%s] data of save %s not written: %s", id, saves.slot, tostring(text))
      else
        local w, e = write_safe(file_of(id, saves.slot), text)
        if w then n = n + 1 else util.err("[%s] can't write %s: %s", id, file_of(id, saves.slot), tostring(e)) end
      end
    end
  end
  if n > 0 then util.log("data of %d mod(s) written for save %s (%s)", n, saves.slot, why) end
  return n
end

local function set_slot(slot, name, why)
  if saves.slot == slot then saves.name = name or saves.name; return end
  util.log("save in play: %s -> %s (%s)", tostring(saves.slot), slot, why)
  saves.slot, saves.name = slot, name
end

-- Found late: a game without a slot was saved to a slot that has data already. A new game's slot is always new (it holds
-- the time the company was founded), so this was that save, loaded but not recognised, e.g. because objects of a mod
-- that is off were dropped while it loaded. Its data started empty and only holds what was added since: written as it
-- is, it would wipe the save's data (Floor Tiles lost 10 of 16 cable choices like this, 20-12-2026). So the two are
-- joined. By EvilGnome93 (pull request 1).
local function same(a, b)
  if type(a) ~= "table" or type(b) ~= "table" then return a == b end
  for k, v in pairs(a) do if not same(v, b[k]) then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end

-- A list to add to. One of numbers only is a single value, e.g. a place { x, y, z }: adding to it would break it.
local function is_list(t)
  local n, others = 0, false
  for _, v in pairs(t) do n = n + 1; others = others or type(v) ~= "number" end
  return n > 0 and n == #t, others
end

-- Puts the stored data into the live table, in place: a mod may keep the table or a part of it.
-- Lists get the stored entries first and then the new ones, other tables go key by key, a single value of this game wins.
local function join(live_t, stored)
  local list, others = is_list(live_t)
  local stored_list, stored_others = is_list(stored)
  if list and stored_list then
    if not others and not stored_others then return end
    local new = {}
    for i, v in ipairs(live_t) do
      local known = false
      for _, w in ipairs(stored) do if same(v, w) then known = true; break end end
      if not known then new[#new + 1] = v end
      live_t[i] = nil
    end
    for i, v in ipairs(stored) do live_t[i] = v end
    for _, v in ipairs(new) do live_t[#live_t + 1] = v end
    return
  end
  for k, v in pairs(stored) do
    if live_t[k] == nil then live_t[k] = v
    elseif type(live_t[k]) == "table" and type(v) == "table" then join(live_t[k], v) end
  end
end

-- Joins the stored data of every mod with the table it uses now. The file as it was stays as <slot>.before-<time>.json.
-- True when a mod had data stored for the slot.
local function found_late(slot)
  local any = false
  for id, t in pairs(saves.data) do
    local path = file_of(id, slot)
    local src = util.read_file(path) or util.read_file(path .. ".bak")
    local stored = src and read(id, slot)
    if stored and next(stored) ~= nil then
      local copy = util.join(dir_of(id), slot .. ".before-" .. os.date("%Y%m%d-%H%M%S") .. ".json")
      util.write_file(copy, src)
      join(t, stored)
      util.warn("[%s] the loaded save was not recognised: the data stored for %s is kept and joined with the new (old file: %s)",
        id, slot, copy)
      any = true
    end
  end
  return any
end

-- One save object: a save of the running game, or one to remember for game_ready.
-- listing: the menu read several saves at once (a list of saves, not a save just written).
function saves.note(slot, name, level, money, listing)
  if not valid_slot(slot) then return end
  local now = live()
  table.insert(saves.seen, { slot = slot, name = name, level = level, money = money, t = os.time() })
  while #saves.seen > 30 do table.remove(saves.seen, 1) end
  if not listing and now and ue.has_authority() and saves.world == now.gs and level == now.level
    and close(money, now.money, 0.002, 1000) then
    -- A new game's first save, or the player saved under a new name: the data so far goes to that slot.
    -- A save that was not recognised when it loaded: its data is joined first, see found_late.
    local late = saves.slot == nil and found_late(slot)
    set_slot(slot, name, late and "game saved, found late" or "game saved")
    if late then events.emit("save_loaded", slot, name) end  -- mods take up the joined data, as after a load
    events.emit("game_saved", slot)
    saves.write_all("game saved")
  end
end

local function scan()
  local new = {}
  for _, s in ipairs(ue.find_all_current("DCTSaveGame")) do
    if ue.valid(s) then
      local slot, name, level, money
      local ok = pcall(function()
        local info = s.Info
        slot, name, level, money = str(info.Slot), str(info.Name), info.Level, info.Money
      end)
      -- The game reuses object names: the key holds what the object says, so a new save is never taken for an old one.
      local key = ok and slot and string.format("%s|%s|%s|%s", ue.full_name(s), slot, tostring(level), tostring(money))
      if key and not saves.read_objects[key] then
        saves.read_count = (saves.read_count or 0) + 1
        if saves.read_count > 2000 then saves.read_objects, saves.read_count = {}, 0 end
        saves.read_objects[key] = true
        new[#new + 1] = { slot, name, level, money }
      end
    end
  end
  -- Saving writes one save; a menu that lists saves reads many at once (never taken for "the game saved").
  local slots = {}
  for _, n in ipairs(new) do slots[n[1]] = true end
  local listing = next(slots) ~= nil and next(slots, next(slots)) ~= nil
  for _, n in ipairs(new) do saves.note(n[1], n[2], n[3], n[4], listing) end
end
saves.read_objects = {}

function saves.start()
  if saves.watching then return end
  saves.watching = true
  local due = false
  ue.notify_on_new("/Script/AITycoon.DCTSaveGame", function()
    -- Keep nothing here: only plan the look.
    if due then return end
    due = true
    ue.delay(30, function()
      due = false
      util.try("save objects", scan)
      ue.delay(300, function() util.try("save objects", scan) end)
    end)
  end)
end

-- From kit at every game_ready: which save is this?
function saves.game_ready()
  if not saves.watching then return end
  local now = live()
  -- read_objects stays: a save object read before must not count again as a fresh save
  saves.data, saves.slot, saves.name = {}, nil, nil
  saves.world = now and now.gs or nil
  -- A guest's own saves say nothing about the host's game: no slot, no data from files.
  if now and ue.has_authority() then
    -- The save object closest to the world's money; two saves that fit equally well: none (no guessing).
    local best, tie
    for i = #saves.seen, 1, -1 do
      local s = saves.seen[i]
      if os.time() - s.t <= 180 and s.level == now.level and close(s.money, now.money, 0.02, 5000) then
        local d = math.abs(s.money - now.money)
        if not best or d < best.d then best, tie = { s = s, d = d }, nil
        elseif d == best.d and s.slot ~= best.s.slot then tie = s.slot end
      end
    end
    if best and tie then
      util.warn("save in play: %s and %s fit the world equally, data per save is off for this game", best.s.slot, tie)
    elseif best then
      set_slot(best.s.slot, best.s.name, "loaded")
    end
  end
  if not saves.slot then util.log("save in play: none yet (a new game, or the save was not seen)") end
  events.emit("save_loaded", saves.slot, saves.name)
end

-- The table of mod `id` for the current save; nil without a game.
function saves.data_of(id, dir)
  saves.dirs[id] = dir
  saves.start()
  local now = live()
  if not saves.world or not now or now.gs ~= saves.world then return nil end
  local t = saves.data[id]
  if not t then
    t = saves.slot and read(id, saves.slot) or {}
    saves.data[id] = t
  end
  return t
end

return saves
