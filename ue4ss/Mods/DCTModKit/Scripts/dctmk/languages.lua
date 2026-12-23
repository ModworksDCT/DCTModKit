-- A mod can bring the game's own texts in another language: mod.json "language": { culture, file (.po), font (.ttf) }.
-- The .po file becomes a Game.locres next to the game's paks. The engine reads it when the language is switched; texts
-- that are missing there stay English. Nothing of the game is changed, and the choice is not written to its settings.
local util = require("dctmk.util")
local ue = require("dctmk.ue")

local languages = { active = nil }

-- The game's own files win over a loose one, so these can only be changed through a variant such as "de-AT".
-- shortcut: fixed list of the 13 languages of game 1.0.3, extend it when the game gets new ones
local OWN = {}
for c in ("en de fr it es pt-br pl tr ru ja ko zh-hans zh-hant"):gmatch("%S+") do OWN[c] = true end

local FONT = "/Game/DCT/UI/Fonts/F_DCT_UI.F_DCT_UI"
local INTL = "/Script/Engine.Default__KismetInternationalizationLibrary"

-- .po -> .locres ----------------------------------------------------------------

local ESCAPES = { n = "\n", r = "\r", t = "\t" }
local function unescape(s) return (s:gsub("\\(.)", function(c) return ESCAPES[c] or c end)) end

-- List of { ns, key, source, text } of the translated entries, and how many entries there are.
function languages.read_po(src)
  local out, total = {}, 0
  local entry, field, fuzzy = {}, nil, false
  local function finish()
    if entry.msgctxt then
      total = total + 1
      local ns, key = entry.msgctxt:match("^([^,]*),(.*)$")
      if not ns then error("msgctxt must be \"namespace,key\": " .. entry.msgctxt, 0) end
      -- "fuzzy": a guess of the translation tool nobody has checked
      if not fuzzy and entry.msgstr and entry.msgstr ~= "" then
        out[#out + 1] = { ns = ns, key = key, source = entry.msgid or "", text = entry.msgstr }
      end
    end
    entry, field, fuzzy = {}, nil, false
  end
  local n = 0
  for line in (src:gsub("^\239\187\191", "") .. "\n"):gmatch("([^\n]*)\n") do
    n = n + 1
    line = util.trim(line)
    local name, value = line:match('^(msg%a+)%s+"(.*)"$')
    if name then
      if entry.msgid and name ~= "msgstr" then finish() end   -- the next entry without an empty line between
      field = name
      entry[field] = unescape(value)
    elseif line:sub(1, 1) == '"' and line:sub(-1) == '"' and #line > 1 and field then
      entry[field] = entry[field] .. unescape(line:sub(2, -2))
    elseif line == "" then finish()
    elseif line:sub(1, 1) == "#" then
      if entry.msgid then finish() end
      if line:match("^#,.*fuzzy") then fuzzy = true end
    else error("line " .. n .. " is no .po line: " .. line:sub(1, 60), 0) end
  end
  finish()
  return out, total
end

local CRC = {}
for i = 0, 255 do
  local c = i
  for _ = 1, 8 do c = (c & 1 == 1) and (c >> 1) ~ 0xEDB88320 or c >> 1 end
  CRC[i] = c
end

local function utf16(s)
  local units = {}
  for _, c in utf8.codes(s) do
    if c >= 0x10000 then
      c = c - 0x10000
      units[#units + 1] = 0xD800 | (c >> 10)
      units[#units + 1] = 0xDC00 | (c & 0x3FF)
    else units[#units + 1] = c end
  end
  return units
end

-- The engine's hash of an English text (FCrc::StrCrc32: four bytes per character). A text whose English changed in a
-- game update has another hash and stays English.
function languages.hash(s)
  local crc = 0xFFFFFFFF
  for _, u in ipairs(utf16(s)) do
    crc = (crc >> 8) ~ CRC[(crc ~ u) & 0xFF]
    crc = (crc >> 8) ~ CRC[(crc ~ (u >> 8)) & 0xFF]
    crc = (crc >> 8) ~ CRC[crc & 0xFF]
    crc = (crc >> 8) ~ CRC[crc & 0xFF]
  end
  return crc ~ 0xFFFFFFFF
end

local function fstring(s)
  if s == "" then return string.pack("<i4", 0) end
  if not s:find("[\128-\255]") then return string.pack("<i4", #s + 1) .. s .. "\0" end
  local units = utf16(s)
  for i, u in ipairs(units) do units[i] = string.pack("<I2", u) end
  return string.pack("<i4", -(#units + 1)) .. table.concat(units) .. "\0\0"
end

-- Version 1 of the engine's format: later ones only add hashes of the keys to load faster.
local MAGIC = "\x0E\x14\x74\x75\x67\x4A\x03\xFC\x4A\x15\x90\x9D\xC3\x37\x7F\x1B"
function languages.locres(entries)
  local spaces, order = {}, {}
  for _, e in ipairs(entries) do
    if not spaces[e.ns] then spaces[e.ns] = {}; order[#order + 1] = e.ns end
    table.insert(spaces[e.ns], e)
  end
  local body, texts = { string.pack("<I4", #order) }, {}
  for _, ns in ipairs(order) do
    body[#body + 1] = fstring(ns) .. string.pack("<I4", #spaces[ns])
    for _, e in ipairs(spaces[ns]) do
      body[#body + 1] = fstring(e.key) .. string.pack("<I4i4", languages.hash(e.source), #texts)
      texts[#texts + 1] = fstring(e.text)
    end
  end
  body = table.concat(body)
  return MAGIC .. "\1" .. string.pack("<i8", 25 + #body) .. body .. string.pack("<i4", #texts) .. table.concat(texts)
end

-- mod.json ----------------------------------------------------------------------

-- A file in the mod's own folder.
local function own_file(m, name, what, ending)
  if type(name) ~= "string" or name:find("[:\\]") or name:find("..", 1, true) or name:sub(1, 1) == "/" or not name:lower():match(ending) then
    error("language: '" .. what .. "' must be a file in the mod's folder ending in " .. ending:gsub("[%%$]", ""), 0)
  end
  local path = util.join(m.dir, name)
  if not util.exists(path) then error("language: " .. name .. " not found", 0) end
  return path
end

local function prepare(m, game_root)
  local l = m.language
  if type(l) ~= "table" then error("'language' must be { \"culture\": \"th\", \"file\": \"th.po\" }", 0) end
  local culture = l.culture
  if type(culture) ~= "string" or not (culture:match("^%l%l%l?$") or culture:match("^%l%l%l?%-%w[%w%-]*$")) then
    error("language: 'culture' must be a code such as \"th\" or \"de-AT\"", 0)
  end
  if OWN[culture:lower()] then
    error("language: the game has its own " .. culture .. ", use a variant such as \"" .. culture:sub(1, 2) .. "-XX\" with a real country", 0)
  end
  local po = own_file(m, l.file, "file", "%.po$")
  local font
  if l.font ~= nil then
    font = own_file(m, l.font, "font", "%.[to]tf$")
  end
  local entries, total = languages.read_po(util.read_file(po))
  if #entries == 0 then error("language: " .. l.file .. " has no translated texts", 0) end
  local data = languages.locres(entries)
  local dir = util.join(game_root, "AITycoon/Content")
  for _, part in ipairs({ "Localization", "Game", culture }) do dir = util.join(dir, part); util.mkdir(dir) end
  local path = util.join(dir, "Game.locres")
  if util.read_file(path) ~= data then
    local ok, e = util.write_file(path, data)
    if not ok then error("language: can't write " .. path .. ": " .. tostring(e), 0) end
  end
  return { mod = m.id, culture = culture, font = font, texts = #entries, total = total }
end

-- In the game -------------------------------------------------------------------

-- Puts the mod's font where the game's font looks for letters it does not have. True when something changed.
local function set_font(path)
  local font = ue.find_object(FONT)
  if not font then return false end
  local fonts = font.CompositeFont.FallbackTypeface.Typeface.Fonts
  if #fonts == 0 or fonts[1].Font.FontFilename:ToString() == path then return false end
  for i = 1, #fonts do
    fonts[i].Font.FontFilename = path
    fonts[i].Font.FontFaceAsset = nil
  end
  return true
end

local function chosen()
  local s = ue.find_first("DCTUserSettings")
  return s and s.Language:ToString() or nil
end

-- Once a second: the game goes back to its own language when it applies its settings. Another language picked there by
-- the player counts until the next start.
function languages.check()
  local l = languages.active
  local lib = ue.find_object(INTL)
  if not l or not lib then return end
  local new_font = l.font and set_font(l.font)
  local current = lib:GetCurrentLanguage():ToString()
  if current:lower() == l.culture:lower() then
    if new_font then
      lib:SetCurrentLanguageAndLocale("en", false)   -- the texts on screen are drawn anew
      lib:SetCurrentLanguageAndLocale(l.culture, false)
    end
    return
  end
  local setting = chosen()
  if not setting then return end   -- too early: the settings are not there yet
  if l.setting and setting ~= l.setting then
    util.log("[%s] the player chose the language '%s': %s is off until the next start", l.mod, setting, l.culture)
    languages.active = nil
    return true
  end
  l.setting = setting
  if not lib:SetCurrentLanguageAndLocale(l.culture, false) then
    util.err("[%s] the game does not know the language '%s'", l.mod, l.culture)
    languages.active = nil
    return true
  end
  util.log("[%s] language %s: %d of %d texts", l.mod, l.culture, l.texts, l.total)
end

-- After all mods are loaded: the first mod with a language gets its way.
function languages.start(mods, game_root)
  for _, m in ipairs(mods) do
    if m.state == "loaded" and m.language ~= nil then
      if languages.active then
        util.warn("[%s] its language is not used: %s comes first", m.id, languages.active.mod)
      else
        local ok, l = pcall(prepare, m, game_root)
        if ok then languages.active = l
        else util.err("[%s] %s", m.id, tostring(l)) end
      end
    end
  end
  if not languages.active then return end
  ue.loop(1000, function()
    local ok, stop = util.try("language", languages.check)
    return not ok or stop == true
  end)
end

function languages.status_lines()
  local l = languages.active
  if not l then return {} end
  return { string.format("  language %s from %s: %d of %d texts", l.culture, l.mod, l.texts, l.total) }
end

return languages
