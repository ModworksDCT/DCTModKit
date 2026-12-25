-- Thin wrapper over the UE4SS Lua API. Everything that touches the engine goes
-- through here, so the rest of the ModKit can be tested with a mock.
local util = require("dctmk.util")

local ue = {}

ue.GAME_MODULE = "/Script/AITycoon"

local function call(name, ...)
  local f = _G[name]
  if type(f) ~= "function" then return nil end
  return f(...)
end

function ue.is_valid(obj)
  if obj == nil then return false end
  local ok, res = pcall(function() return obj:IsValid() end)
  return ok and res == true
end

-- "UDCTMarketSettings" / "DCTMarketSettings" / "/Script/AITycoon.DCTMarketSettings"
-- -> short name "DCTMarketSettings" and full path.
function ue.normalize_class(name)
  if name:sub(1, 1) == "/" then
    return name:match("%.([^.]+)$") or name, name
  end
  local short = name
  if short:match("^[UAF]DCT") or short:match("^[UA]Baqu") then short = short:sub(2) end
  return short, ue.GAME_MODULE .. "." .. short
end

function ue.find_object(path)
  local obj = call("StaticFindObject", path)
  if ue.is_valid(obj) then return obj end
  return nil
end

function ue.find_class(name)
  local _, path = ue.normalize_class(name)
  return ue.find_object(path)
end

-- Class default object: where UDeveloperSettings-style values live.
function ue.cdo(name)
  local short, path = ue.normalize_class(name)
  local module = path:match("^(.*)%.[^.]+$") or ue.GAME_MODULE
  local obj = ue.find_object(module .. ".Default__" .. short)
  if obj then return obj end
  local cls = ue.find_class(name)
  if cls then
    local ok, d = pcall(function() return cls:GetCDO() end)
    if ok and ue.is_valid(d) then return d end
  end
  return nil
end

function ue.find_all(name)
  local short = ue.normalize_class(name)
  local list = call("FindAllOf", short) or {}
  local out = {}
  for _, o in ipairs(list) do
    if ue.is_valid(o) then out[#out + 1] = o end
  end
  return out
end

function ue.find_first(name)
  local short = ue.normalize_class(name)
  local o = call("FindFirstOf", short)
  if ue.is_valid(o) then return o end
  return nil
end

function ue.full_name(obj)
  local ok, n = pcall(function() return obj:GetFullName() end)
  return ok and n or tostring(obj)
end

function ue.short_name(obj)
  local ok, n = pcall(function() return obj:GetFName():ToString() end)
  return ok and n or tostring(obj)
end

function ue.utype(v)
  if type(v) ~= "userdata" then return type(v) end
  local ok, t = pcall(function() return v:type() end)
  return ok and t or "userdata"
end

-- Converts an engine value into something plain Lua / JSON can hold.
function ue.to_lua(v)
  local t = ue.utype(v)
  if t == "FString" or t == "FName" or t == "FText" then
    local ok, s = pcall(function() return v:ToString() end)
    return ok and s or nil
  elseif t == "RemoteUnrealParam" or t == "LocalUnrealParam" then
    local ok, inner = pcall(function() return v:get() end)
    if ok then return ue.to_lua(inner) end
  elseif t ~= "userdata" and type(v) ~= "userdata" then
    return v
  end
  if t == "UObject" or t:match("^U") or t:match("^A") then
    if ue.is_valid(v) then return ue.full_name(v) end
    return nil
  end
  return v
end

-- Converts a Lua value so it can be written over `current`.
function ue.from_lua(current, value)
  local t = ue.utype(current)
  -- UE4SS does not check what is written to a name or text: a wrong type crashes the game.
  -- FName and FText are callable objects, not functions, so call() can't be used for them.
  if t == "FName" or t == "FText" then
    if type(value) == "string" then return t == "FName" and FName(value) or FText(value) end
    if ue.utype(value) ~= t then error("the value must be a text", 0) end
    return value
  end
  if (t == "UObject" or t:match("^[UA]")) and type(value) == "string" then
    local o = ue.find_object(value)
    if not o then error("object not found: " .. value, 0) end
    return o
  end
  return value
end

-- Property paths --------------------------------------------------------------
-- "Foo", "Foo.Bar", "Items[2].Price"  (array indices are 1-based, like Lua)
-- "Items[*].Price" stands for every entry: only for tweaks, see ue.expand_path.

function ue.parse_path(path)
  local tokens = {}
  for seg in path:gmatch("[^.]+") do
    local name, rest = seg:match("^([%w_]+)(.*)$")
    if not name then error("bad property path: " .. path, 0) end
    tokens[#tokens + 1] = { key = name }
    for idx in rest:gmatch("%[([%d*]+)%]") do
      local key = idx == "*" and "*" or tonumber(idx)
      if not key then error("bad property path: " .. path, 0) end
      tokens[#tokens + 1] = { key = key }
    end
  end
  if #tokens == 0 then error("empty property path", 0) end
  return tokens
end

local function unwrap(v)
  local t = ue.utype(v)
  if t == "RemoteUnrealParam" or t == "LocalUnrealParam" then
    local ok, inner = pcall(function() return v:get() end)
    if ok then return inner end
  end
  return v
end

local function index(container, key)
  if key == "*" then error("[*] works in tweaks only", 0) end
  local v = container[key]
  if v == nil then error("property '" .. tostring(key) .. "' not found", 0) end
  return unwrap(v)
end

function ue.get_path(obj, path)
  local cur = obj
  for _, tok in ipairs(ue.parse_path(path)) do
    cur = index(cur, tok.key)
  end
  return cur
end

-- The paths that "Items[*].Price" stands for right now: Items[1].Price, Items[2].Price, ... A path without [*] stays.
function ue.expand_path(obj, path)
  if not path:find("[*]", 1, true) then return { path } end
  local before, after = path:match("^(.-)%[%*%](.*)$")
  local list = ue.get_path(obj, before)
  local ok, n = pcall(function() return #list end)
  if not ok then error("'" .. before .. "' is not a list", 0) end
  local out = {}
  for i = 1, n do
    for _, p in ipairs(ue.expand_path(obj, before .. "[" .. i .. "]" .. after)) do out[#out + 1] = p end
  end
  return out
end

function ue.set_path(obj, path, value)
  local tokens = ue.parse_path(path)
  local parent = obj
  for i = 1, #tokens - 1 do parent = index(parent, tokens[i].key) end
  local last = tokens[#tokens].key
  local current = index(parent, last)
  parent[last] = ue.from_lua(current, value)
end

-- World / network -------------------------------------------------------------

local function world_of(obj)
  local ok, w = pcall(function() return obj:GetWorld() end)
  if ok and ue.is_valid(w) then return w end
  return nil
end

-- Address of the world an object is in, or nil.
function ue.world_address(obj)
  local w = world_of(obj)
  return w and w:GetAddress() or nil
end

-- The world the player is in. After a load, objects of the world before stay in memory for up to
-- a minute and can be found first. The engine keeps the world of the game window up to date.
function ue.world()
  for _, cls in ipairs({ "GameViewportClient", "DCTGameState", "PlayerController" }) do
    local o = ue.find_first(cls)
    local w = o and world_of(o)
    if w then return w end
  end
  return nil
end

local KSL = "/Script/Engine.Default__KismetSystemLibrary"

-- Destroyed objects stay in memory for up to a minute, and UE4SS' own IsValid() still accepts them.
-- It also hides the engine function of the same name, so that one is called by its path.
-- (IsActorBeingDestroyed() is no help: it is false again once the actor is gone, seen in game.)
local function is_alive(obj)
  local ksl, engine_valid = ue.find_object(KSL), ue.find_object("/Script/Engine.KismetSystemLibrary:IsValid")
  if not ksl or not engine_valid then return true end
  local ok, alive = pcall(function() return engine_valid(ksl, obj) end)
  return not ok or alive ~= false
end

-- Valid and not destroyed. For mods: DCT.valid(obj).
function ue.valid(obj) return ue.is_valid(obj) and is_alive(obj) end

-- The company level, the same for all players of a co-op game. nil without a save.
function ue.company_level()
  local state = ue.find_current("DCTGameState")
  if not state then return nil end
  local ok, level = pcall(function()
    local p = state.Progression
    return ue.is_valid(p) and p:GetLevel() or nil
  end)
  return ok and math.tointeger(level) or nil
end

-- world: address of the current world, or nil if there is none.
local function is_current(obj, world)
  if not is_alive(obj) then return false end
  local w = world_of(obj)
  if w then return not world or w:GetAddress() == world end
  -- Assets have no world. An actor without one is left over from a world that is gone.
  local ok, actor = pcall(function() return obj:IsA("/Script/Engine.Actor") end)
  return not (ok and actor == true)
end

-- Like find_all, without destroyed objects and objects that belong to another world.
-- Objects without a world, such as assets, are kept.
function ue.find_all_current(name)
  local list, out = ue.find_all(name), {}
  if #list == 0 then return out end
  local world = ue.world()
  local address = world and world:GetAddress()
  for _, o in ipairs(list) do
    if is_current(o, address) then out[#out + 1] = o end
  end
  return out
end

function ue.find_current(name)
  local o = ue.find_first(name)
  if not o then return nil end
  local world = ue.world()
  if is_current(o, world and world:GetAddress()) then return o end
  return ue.find_all_current(name)[1]
end

-- The controller of the player at this PC. The host of a co-op session has one for every player.
function ue.local_player()
  local list = ue.find_all_current("DCTPlayerController")
  for _, pc in ipairs(list) do
    local ok, is_local = pcall(function() return pc:IsLocalPlayerController() end)
    if ok and is_local == true then return pc end
  end
  return list[1]
end

-- True in single player and for the host of a co-op session, and while no world is loaded.
function ue.has_authority()
  local world = ue.world()
  if not world then return true end
  -- While a guest joins, IsServer can still say yes. The game state comes from the host, so it knows better.
  -- (Seen by EvilGnome93 in Office Cat.)
  local state = ue.find_current("DCTGameState")
  if state then
    local ok, own = pcall(function() return state:HasAuthority() end)
    if ok and own == false then return false end
  end
  local ksl = ue.find_object(KSL)
  if not ksl then return true end
  local ok, server = pcall(function() return ksl:IsServer(world) end)
  if not ok then return true end
  return server == true
end

-- Hooks -------------------------------------------------------------------------

-- Mods the game itself has switched on (its Mods page, since 1.0.3): { [id in small letters] = true }, and whether any is.
-- They stay on in the main menu until the next game starts. Older game versions have none.
function ue.game_mods()
  local on, world, lib = {}, ue.world(), ue.find_object("/Script/AITycoon.Default__DCTModLibrary")
  if world and lib then
    pcall(function()
      for _, id in ipairs(lib:GetActiveMods(world)) do on[tostring(ue.to_lua(id)):lower()] = true end
    end)
  end
  return on, next(on) ~= nil
end

function ue.notify_on_new(class_name, fn)
  local _, path = ue.normalize_class(class_name)
  return call("NotifyOnNewObject", path, fn)
end

function ue.register_hook(fn_path, pre, post)
  return call("RegisterHook", fn_path, pre, post)
end

-- fn(actor) right after an actor's BeginPlay, on the game thread. One hook for the whole kit.
local begin_play = nil
function ue.on_begin_play(fn)
  if begin_play then begin_play[#begin_play + 1] = fn; return true end
  if type(_G.RegisterBeginPlayPostHook) ~= "function" then
    util.warn("RegisterBeginPlayPostHook not available in this UE4SS build")
    return false
  end
  begin_play = { fn }
  RegisterBeginPlayPostHook(function(ctx)
    local ok, actor = pcall(function() return ctx:get() end)
    if not ok or not actor then return end
    for _, f in ipairs(begin_play) do util.try("BeginPlay", f, actor) end
  end)
  return true
end

function ue.on_map_loaded(fn)
  if type(_G.RegisterLoadMapPostHook) == "function" then
    RegisterLoadMapPostHook(function(engine, world)
      -- Hook parameters arrive wrapped (RemoteUnrealParam).
      fn(unwrap(world))
    end)
    return true
  end
  util.warn("RegisterLoadMapPostHook not available in this UE4SS build")
  return false
end

-- UE4SS runs main.lua on its own thread. Until that is done nothing may run on the game thread:
-- both would use the same Lua state and the same request.txt of the native helper at once.
local held = nil

function ue.hold() held = held or {} end

-- Starts everything that was asked for since ue.hold(), in the same order.
function ue.release()
  local list = held
  held = nil
  for _, start in ipairs(list or {}) do util.try("starting a timer", start) end
end

local function later(start)
  if not held then return false end
  held[#held + 1] = start
  return true
end

function ue.in_game_thread(fn)
  if later(function() ue.in_game_thread(fn) end) then return end
  if type(_G.ExecuteInGameThread) == "function" then return ExecuteInGameThread(fn) end
  return fn()
end

-- Timers run fn on the game thread. UE4SS' ExecuteWithDelay and LoopAsync use a second thread
-- that shares the Lua state with the game thread, so many timers at once can break both.
function ue.delay(ms, fn)
  if later(function() ue.delay(ms, fn) end) then return end
  ms = math.floor(ms + 0.5)
  if type(_G.ExecuteInGameThreadWithDelay) == "function" then ExecuteInGameThreadWithDelay(ms, fn)
  else call("ExecuteWithDelay", ms, function() ue.in_game_thread(fn) end) end
end

-- fn returns true to stop.
function ue.loop(ms, fn)
  if later(function() ue.loop(ms, fn) end) then return end
  ms = math.floor(ms + 0.5)
  local handle, stopped = nil, false
  local function run()
    if stopped then return end
    if fn() == true then
      stopped = true
      if handle then CancelDelayedAction(handle) end
    end
  end
  if type(_G.LoopInGameThreadWithDelay) == "function" then
    handle = LoopInGameThreadWithDelay(ms, run)
  else
    call("LoopAsync", ms, function()
      if not stopped then ue.in_game_thread(run) end
      return stopped
    end)
  end
end

-- Creating and loading objects (game thread only) --------------------------------

function ue.construct(class, outer, name, flags, template)
  if ue.find_object(ue.full_name(outer):match("^%S+%s+(.+)$") .. "." .. name) then
    error("object " .. name .. " already exists", 0) -- the engine would stop the game
  end
  local obj = StaticConstructObject(class, outer, FName(name), flags, 0, false, false, template)
  if not ue.is_valid(obj) then error("could not create " .. name, 0) end
  return obj
end

function ue.load_asset(path) return call("LoadAsset", path) end

-- key = "F8", mods = {"CONTROL", "SHIFT"}
function ue.bind_key(key, mods, fn)
  if type(_G.Key) ~= "table" or Key[key] == nil then
    error("unknown key: " .. tostring(key), 0)
  end
  if mods and #mods > 0 then
    local m = {}
    for i, name in ipairs(mods) do
      m[i] = ModifierKey[name] or error("unknown modifier: " .. tostring(name), 0)
    end
    return RegisterKeyBind(Key[key], m, fn)
  end
  return RegisterKeyBind(Key[key], fn)
end

return ue
