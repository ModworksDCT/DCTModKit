-- DCT ModKit - mod interface for DataCenter Tycoon, running on UE4SS.
--
-- Layout (game root = folder with AITycoon.exe):
--   AITycoon/Binaries/Win64/ue4ss/Mods/DCTModKit/   <- this mod
--   DCTMods/<YourMod>/mod.json                       <- player/modder mods
--
-- Keys:  Ctrl+F6  find a value and copy it as a tweak
--        Ctrl+F7  reload tweaks/*.json of all mods
--        Ctrl+F8  dump tweakable game values to DCTMods/_dump/
--        Ctrl+F9  print mod status and test the code patch helper

local script_dir = (debug.getinfo(1, "S").source:gsub("^@", ""):gsub("\\", "/"):match("^(.*)/[^/]*$")) or "."
package.path = script_dir .. "/?.lua;" .. package.path

local util = require("dctmk.util")
local json = require("dctmk.json")
local ue = require("dctmk.ue")
local kit = require("dctmk.kit")
local api = require("dctmk.api")
local inspector = require("dctmk.inspector")
local patches = require("dctmk.patches")
local keys = require("dctmk.keys")

-- Scripts -> DCTModKit -> Mods -> ue4ss -> Win64 -> Binaries -> AITycoon -> game root
local game_root
if script_dir:match("^%a:/") then
  game_root = util.resolve(script_dir .. "/../../../../../../..")
else
  -- Script path not absolute: ask UE4SS where the game project folder is.
  local ok, dirs = pcall(IterateGameDirectories)
  local project = ok and dirs and dirs.Game and dirs.Game.__absolute_path
  game_root = project and util.resolve(util.norm(project) .. "/..") or "."
end
local mods_dir = os.getenv("DCT_MODS_DIR") or util.join(game_root, "DCTMods")

util.log("DCT ModKit %s starting, mods folder: %s", api.VERSION, mods_dir)

ue.hold()
util.try("code patches", patches.init, util.join(script_dir, "native"), mods_dir)
util.try("loading mods", kit.load_all, mods_dir)
util.try("languages", require("dctmk.languages").start, kit.mods, game_root)
util.try("wiring game events", kit.wire_game)

-- MCP bridge for AI assistants, only with DCTMods/mcp.txt saying "on".
local mcp = require("dctmk.mcp")
if mcp.enabled(mods_dir) then
  local dct
  util.try("MCP bridge", mcp.start, mods_dir, {
    kit = kit, version = api.VERSION,
    dct = function()
      dct = dct or api.create({ id = "MCP", name = "MCP", version = api.VERSION, dir = util.join(mods_dir, "_mcp") }, kit)
      return dct
    end,
  })
end

local function bind(key, fn)
  util.try("key " .. key, keys.bind, key, { "CONTROL" }, function() util.try("Ctrl+" .. key, fn) end)
end

-- Find a value: a menu over the values of the running game. Click one: a line for tweaks/*.json on the clipboard.
local finder
bind("F6", function()
  if not finder then
    local ui = require("dctmk.ui")
    local values = require("dctmk.values")
    local UI = ui.create({ id = "DCTModKit", warn = function(f, ...) util.warn("find a value: " .. f, ...) end })
    finder = values.menu(UI, function(text)
      if util.native then
        local called, ok, msg = pcall(util.native, "clipboard\t" .. text)
        if called and ok then return true end
        util.warn("find a value: clipboard: %s", tostring(called and msg or ok))
      end
      local out = util.join(mods_dir, "_dump")
      util.mkdir(out)
      util.write_file(util.join(out, "tweak.txt"), text .. "\n")
      return false, "saved to DCTMods/_dump/tweak.txt"
    end)
  end
  finder.toggle()
end)

bind("F7", function() kit.reload_data() end)

bind("F8", function()
  local out = util.join(mods_dir, "_dump")
  local s = inspector.dump_all(out, json)
  util.log("dumped %d settings classes and %d data assets to %s (%d classes not loaded)",
    #s.settings, #s.assets, out, #s.missing)
end)

bind("F9", function()
  util.log("\n" .. kit.status_text())
  local ok, msg = patches.selftest()
  util.log("code patch helper: %s - %s", ok and "OK" or "NOT AVAILABLE", msg)
end)

util.log("ready")
ue.release() -- last line: from here on the game thread uses this Lua state too
