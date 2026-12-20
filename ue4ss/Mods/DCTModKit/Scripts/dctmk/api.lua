-- The `DCT` table every Lua mod receives. One instance per mod, so logs,
-- errors and handlers are attributed to the right mod.
local util = require("dctmk.util")
local ue = require("dctmk.ue")
local events = require("dctmk.events")
local tweaks = require("dctmk.tweaks")
local deliveries = require("dctmk.deliveries")
local dlls = require("dctmk.dlls")
local buildables = require("dctmk.buildables")
local mesh = require("dctmk.mesh")
local cables = require("dctmk.cables")
local ports = require("dctmk.ports")
local ui = require("dctmk.ui")
local json = require("dctmk.json")
local mcp = require("dctmk.mcp")
local native_hooks = require("dctmk.native_hooks")
local keys = require("dctmk.keys")
local toast = require("dctmk.toast")
local patches = require("dctmk.patches")
local play = require("dctmk.play")
local racks = require("dctmk.racks")
local moves = require("dctmk.moves")
local prompts = require("dctmk.prompts")
local blocks = require("dctmk.blocks")
local doors = require("dctmk.doors")
local staff = require("dctmk.staff")

local api = { VERSION = "0.8.8" }

function api.create(mod, kit)
  local id = mod.id
  local DCT = { version = api.VERSION, mod = { id = id, name = mod.name, version = mod.version, dir = mod.dir } }

  -- Logging -------------------------------------------------------------------
  function DCT.log(fmt, ...)
    local msg = select("#", ...) > 0 and string.format(fmt, ...) or tostring(fmt)
    util.log("[%s] %s", id, msg)
  end
  function DCT.warn(fmt, ...) DCT.log("WARN: " .. tostring(fmt), ...) end

  -- Events --------------------------------------------------------------------
  function DCT.on(name, fn)
    events.on(id, name, fn)
    if name == "delivery_ordered" or name == "delivery_arrived" then deliveries.start() end
    if name == "level_up" then play.start_level_watch() end
    if name == "save_loaded" or name == "game_saved" then require("dctmk.saves").start() end
  end
  function DCT.emit(name, ...) return events.emit(name, ...) end

  -- Called for every object of a class that is created from now on.
  function DCT.on_spawn(class_name, fn)
    local short = ue.normalize_class(class_name)
    local ev = "spawn:" .. short
    if not kit.spawn_events[short] then
      kit.spawn_events[short] = true
      ue.notify_on_new(class_name, function(obj) events.emit(ev, obj) end)
    end
    events.on(id, ev, fn)
  end

  -- Hooks a reflected game function, e.g. "/Script/AITycoon.DCTServerRack:SomeFunction".
  -- Handlers are wrapped in pcall; errors are logged, not thrown into the game.
  -- DCT.unhook(fn_path) switches this mod's handlers on fn_path off again. They stay registered in UE4SS but do
  -- nothing: UE4SS' own UnregisterHook is not used, so it can't remove another mod's hook by mistake.
  local hooks_off = {}
  function DCT.hook(fn_path, pre, post)
    local gen = (hooks_off[fn_path] or 0)
    local function wrap(f, phase)
      if not f then return nil end
      return function(...)
        if (hooks_off[fn_path] or 0) ~= gen then return end
        local ok, e = pcall(f, ...)
        if not ok then util.err("[%s] hook %s (%s): %s", id, fn_path, phase, tostring(e)) end
      end
    end
    return ue.register_hook(fn_path, wrap(pre, "pre") or function() end, wrap(post, "post"))
  end
  function DCT.unhook(fn_path) hooks_off[fn_path] = (hooks_off[fn_path] or 0) + 1 end

  -- Events that native hooks of DLL mods post (dctmk_hooks.h: dctmk.event(name, text)). fn(text) runs on the game thread.
  function DCT.on_native(name, fn) native_hooks.on(id, name, fn) end
  -- Native hooks that are on: { { owner, name, kind, at }, ... }, or nil and the reason.
  DCT.native_hooks = native_hooks.list

  -- Timers --------------------------------------------------------------------
  -- fn returns true to stop. Runs on the game thread.
  function DCT.every(ms, fn)
    -- An error does not stop the timer: it is often over a moment later, e.g. while a save loads. The log gets a new
    -- error at most once a second, the same one once a minute.
    local last, at, quiet = nil, 0, 0
    ue.loop(ms, function()
      local ok, r = pcall(fn)
      if ok then return r == true end
      local e, now = tostring(r), os.time()
      if last == nil or now - at >= (e == last and 60 or 1) then
        util.err("[%s] timer: %s%s", id, e, quiet > 0 and string.format(" (%d more errors since the last line)", quiet) or "")
        last, at, quiet = e, now, 0
      else
        quiet = quiet + 1
      end
      return false
    end)
  end

  function DCT.after(ms, fn)
    ue.delay(ms, function()
      local ok, e = pcall(fn)
      if not ok then util.err("[%s] delayed call: %s", id, tostring(e)) end
    end)
  end

  -- DCT.key("F8", {"CONTROL"}, fn). Quiet while the player types into a text field of a menu.
  function DCT.key(key, mods, fn)
    if type(mods) == "function" then fn, mods = mods, nil end
    return keys.bind(key, mods, function()
      if ui.typing() then return end
      local ok, e = pcall(fn)
      if not ok then util.err("[%s] key %s: %s", id, key, tostring(e)) end
    end)
  end

  -- Game objects --------------------------------------------------------------
  DCT.find = ue.find_current        -- DCT.find("DCTGameState")
  DCT.find_all = ue.find_all_current -- DCT.find_all("DCTServerRack")
  DCT.settings = ue.cdo             -- DCT.settings("DCTMarketSettings")
  DCT.object = ue.find_object       -- DCT.object("/Game/DCT/Data/DA_Build_Ups.DA_Build_Ups")
  DCT.get = ue.get_path             -- DCT.get(obj, "Some.Path")
  DCT.set = ue.set_path             -- DCT.set(obj, "Some.Path", 42)
  DCT.value = ue.to_lua             -- FString/FName/FText -> Lua string
  DCT.world = ue.world
  DCT.has_authority = ue.has_authority
  function DCT.game_state() return ue.find_current("DCTGameState") end
  DCT.player = ue.local_player
  DCT.valid = ue.valid               -- DCT.valid(obj): exists and is not destroyed
  DCT.level = ue.company_level       -- company level, nil without a save
  -- Scenery from basic shapes, on this PC only and not saved (dctmk/blocks.lua):
  -- DCT.block(x1, y1, z1, x2, y2, z2, { color = {0.9, 0.55, 0.05}, solid = false, glow = true, hidden = true, group = "door" })
  function DCT.block(...) return blocks.block(id, ...) end
  -- DCT.shape("Sphere", { x, y, z }, { 100, 100, 100 }, { color = ..., rot = { yaw = 45 } })
  function DCT.shape(...) return blocks.shape(id, ...) end
  function DCT.blocks_clear(group) return blocks.clear(id, group) end
  function DCT.blocks_count(group) return blocks.count(id, group) end
  -- DCT.text("OFFICE", { x, y, z }, { facing = 0, height = 50, color = {2.5, 2.5, 2.5}, glow = true })
  function DCT.text(...) return blocks.text(id, ...) end
  -- DCT.door(actors, { near = { x1, y1, x2, y2 }, slide = { 0, 120, 0 } }) or swing = { hinge = { x, y }, angle = 90 }
  function DCT.door(...) return doors.add(id, ...) end
  -- DCT.staff_area({ x1, y1, x2, y2 }): staff work and walk there too; nil: no more. Ask again after every load.
  function DCT.staff_area(box) return staff.set(id, box) end
  DCT.toast = toast.show             -- DCT.toast("Saved", "success"): a message in the game's corner, this PC only
  DCT.language = toast.language      -- "en", "de", ...: the language the game shows
  DCT.aim = play.aim                 -- actor, info = DCT.aim{ reach = 500, through = false }
  DCT.placed_owner = play.placed_owner -- the built thing an actor belongs to
  DCT.game_uses_e = play.game_uses_e -- true, "cable"/"socket"/"menu" when E belongs to the game right now
  DCT.money = play.money
  DCT.add_money = play.add_money     -- DCT.add_money(5000, "other"): host only
  DCT.spend_money = play.spend_money -- true when paid; host only
  DCT.add_paid = play.add_paid       -- DCT.add_paid(actor, 50000): demolishing gives it back too; host only
  DCT.paid = play.paid               -- what was paid for a built thing, or nil
  -- Data per save: a table the ModKit writes to DCTMods/_saves/<mod>/<slot>.json each time the game saves.
  -- Call it once when main.lua loads (that starts the watch), then use it after "save_loaded". nil without a game.
  function DCT.save_data() return require("dctmk.saves").data_of(id, mod.dir) end
  DCT.place = play.place  -- DCT.place("MyBuildable", { x = 0, y = 0, yaw = 90 }, { done = fn(actor, why) }): host only
  DCT.move = moves.move      -- DCT.move(actor, { x = 0, y = 0, yaw = 90 }, { done = fn(ok, why) }): host only
  DCT.remove = moves.remove  -- DCT.remove(actor, { contents = true, done = fn(ok, why) }): demolishes it, host only
  -- The game's "press E" prompt on a mod's actor: DCT.prompt(actor, { action = "Open", name = "Vault", fn = fn(actor, by) })
  function DCT.prompt(...) return prompts.add(id, ...) end
  -- A mark in the save itself: kept in the save file and sent to co-op players by the game. Can't be taken back.
  function DCT.mark(name) return play.mark(id, name) end         -- host only; true when set
  function DCT.has_mark(name) return play.has_mark(id, name) end
  function DCT.save_slot() local s = require("dctmk.saves"); s.start(); return s.slot, s.name end
  -- DCT.on_can_place(function(request) if ... then return "Not here" end end): a veto on building
  function DCT.on_can_place(fn) play.on_can_place(id, fn) end
  DCT.deliveries = deliveries.list  -- supply orders on their way, nil without a game
  DCT.buildable = buildables.definition -- build definition of a new buildable from buildables/*.json
  DCT.built = play.built                 -- everything the player built: DCT.built(), DCT.built("DA_Build_Ups")
  DCT.rack = racks.read                  -- what a server rack does and why it is slow, as plain values
  DCT.placed = buildables.placed         -- placed objects of a new buildable in the current world

  -- Extra cable outputs. The game does not save them: a mod gives them back in DCT.on_begin_play,
  -- right after the device's BeginPlay, or a cable on an extra output moves down when a save loads.
  DCT.ports = {
    add = ports.add,       -- DCT.ports.add(device, total, { at = { {x=,y=,z=}, ... }, step = 8 })
    count = ports.count,   -- outputs of a device, or nil
    set_active = ports.set_active, -- DCT.ports.set_active(device, 5, false): output 5 can't be seen or used
    is_active = ports.is_active,
  }
  -- A test the MCP server (dctmk_mcp.exe) can run in the game: fn(check), check.ok(cond, msg),
  -- check.equal(got, want, msg), check.note(msg). An error fails the test.
  function DCT.test(name, fn) mcp.add_test(id, name, fn) end

  -- fn(actor) right after the BeginPlay of every actor (also while a save loads). Keep it short.
  function DCT.on_begin_play(fn)
    return ue.on_begin_play(function(actor)
      local ok, e = pcall(fn, actor)
      if not ok then util.err("[%s] on_begin_play: %s", id, tostring(e)) end
    end)
  end

  -- Own 3D models (OBJ files in the mod folder) for placed objects.
  DCT.mesh = {
    load = function(file, opts)
      if type(file) ~= "string" or file:find("..", 1, true) then error("DCT.mesh.load needs a file in the mod folder", 2) end
      return mesh.load_file(util.join(mod.dir, file), opts)
    end,
    apply = mesh.apply,
    look_of = mesh.look_of,
  }

  -- Longer cables into a device (changes game code: only for mods in DCTMods/code_patches.txt).
  DCT.cables = {
    max_length = function(target, metres) return cables.max_length(id, target, metres) end,
    max_length_of = cables.max_length_of,
    describe = cables.describe,
    look = cables.look,
    -- DCT.cables.look(device, { color = {1, 0.28, 0}, plug = {1, 0.6, 0}, radius = 0.4 })
    refresh = cables.refresh, -- lays cables again whose end is away from a moved socket; returns how many
  }

  -- Tweaks from Lua (same format as tweaks/*.json). Applied on next reapply.
  function DCT.tweak(entry)
    tweaks.add_entry(id, entry)
    kit.request_reapply()
  end
  -- Takes back all tweaks of this mod, from Lua and from tweaks/*.json; the game's values return.
  -- DCT.reload() reads the files again. Returns how many were removed.
  function DCT.untweak()
    local n = tweaks.remove_mod(id)
    if n > 0 then kit.request_reapply() end
    return n
  end
  -- Applies all tweaks again from the game's values, e.g. after changing what DCT.tweak gets.
  DCT.reapply = kit.request_reapply
  -- Like Ctrl+F7: reads tweaks/*.json and patches/*.json of all mods again, then sends "data_reloaded".
  DCT.reload = kit.request_reload
  -- { approved = true/false, groups = { { file =, state = "loaded"|"active"|"failed", error = } } } for this mod's
  -- patches/*.json. approved: the player allowed code changes for this mod.
  function DCT.patch_state() return patches.state_of(id) end

  -- Config --------------------------------------------------------------------
  -- Reads <mod>/config.json merged over `defaults`. Missing file -> defaults.
  function DCT.config(defaults)
    local cfg = util.shallow_copy(defaults or {})
    local path = util.join(mod.dir, "config.json")
    local src = util.read_file(path)
    if src then
      local ok, data = pcall(json.decode, src)
      if ok and type(data) == "table" then
        for k, v in pairs(data) do cfg[k] = v end
      else
        DCT.warn("config.json ignored: %s", tostring(data))
      end
    end
    return cfg
  end

  function DCT.save_config(cfg)
    return util.write_file(util.join(mod.dir, "config.json"), json.encode(cfg, true))
  end

  -- DLLs ------------------------------------------------------------------------
  -- local lib, reason = DCT.dll("MyMod.dll"); lib.call("function_name", "text")
  function DCT.dll(file) return dlls.load(mod, file) end

  -- In-game UI ------------------------------------------------------------------
  -- DCT.ui.menu{ title, build }, text, box, style. Guide: docs/ui.md
  DCT.ui = ui.create({ id = id, warn = DCT.warn })

  -- Other mods ------------------------------------------------------------------
  -- Mods may publish a table for others: DCT.export({ ... }); DCT.import("OtherMod")
  function DCT.export(t) kit.exports[id] = t end
  function DCT.import(other_id) return kit.exports[other_id] end
  function DCT.is_loaded(other_id) return kit.mods_by_id[other_id] ~= nil and kit.mods_by_id[other_id].state == "loaded" end

  DCT.json = json
  return DCT
end

return api
