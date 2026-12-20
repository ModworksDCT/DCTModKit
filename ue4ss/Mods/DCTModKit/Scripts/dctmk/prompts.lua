-- DCT.prompt: the game's own "press E" prompt with its outline on an actor of a mod, e.g. one from DCT.block.
-- Way of doing it from Office Cat by EvilGnome93 (MIT), where it was found and tested: the game's InteractableComponent
-- shows the prompt, and the mesh has to stop the trace the player's InteractionComponent looks with.
local ue = require("dctmk.ue")
local util = require("dctmk.util")

local prompts = { list = {} }

local INTERACTABLE = "/Script/InteractionSystem.InteractableComponent"
local IGNORE, BLOCK, QUERY_ONLY = 0, 2, 1
local NO_OFFSET = { Rotation = { X = 0, Y = 0, Z = 0, W = 1 }, Translation = { X = 0, Y = 0, Z = 0 }, Scale3D = { X = 1, Y = 1, Z = 1 } }
local AGAIN = 0.3   -- s: one press can reach the host in two ways

local function trace_channel()
  local ok, ch = pcall(function() return ue.local_player().Pawn:GetInteractionComponent().TraceChannel end)
  return ok and math.tointeger(tonumber(ch)) or 16
end

-- What the player has to look at: opts.part, or the mesh every block and every machine of the game has.
local function mesh_of(actor, part)
  for _, name in ipairs(part and { part } or { "StaticMeshComponent", "ArtMesh" }) do
    local ok, c = pcall(function() return actor[name] end)
    if ok and ue.is_valid(c) and pcall(function() return c:GetCollisionEnabled() end) then return c end
  end
  error("DCT.prompt: no mesh to look at" .. (part and " named " .. part or ", name one with part = \"...\""), 0)
end

local function same(a, b)
  if not (ue.is_valid(a) and ue.is_valid(b)) then return false end
  return a:GetAddress() == b:GetAddress()
end

-- Hooks run in the middle of the key press: the mod's function is called a moment later.
local function pressed(target, by)
  if not ue.is_valid(target) then return end
  for _, p in ipairs(prompts.list) do
    if not p.gone and same(p.actor, target) then
      local now = os.clock()
      if p.at and now - p.at < AGAIN then return end
      p.at = now
      ue.delay(1, function()
        if p.gone or not ue.valid(p.actor) then return end
        util.try("[" .. p.mod .. "] prompt", p.fn, p.actor, ue.valid(by) and by or nil)
      end)
      return
    end
  end
end

local hooked = false
local function hook_presses()
  if hooked then return end
  hooked = true
  local function get(x) local ok, v = pcall(function() return x:get() end); return ok and v or nil end
  -- The player at this PC
  local ok1, e1 = pcall(ue.register_hook, "/Script/AITycoon.DCTCharacter:HandleInteractionCompleted", function(self, target)
    pressed(get(target), get(self))
  end, function() end)
  -- A guest, seen by the host. Only for actors the host and the guest share.
  local ok2, e2 = pcall(ue.register_hook, "/Script/InteractionSystem.InteractionComponent:Server_Interact", function(self, target)
    local c = get(self)
    local ok, owner = pcall(function() return ue.is_valid(c) and c:GetOwner() or nil end)
    pressed(get(target), ok and owner or nil)
  end, function() end)
  if not ok1 then util.err("prompts: %s", tostring(e1)) end
  if not ok2 then util.err("prompts (guests): %s", tostring(e2)) end
end

local function text(v, what)
  if type(v) ~= "string" or v == "" then error("DCT.prompt: " .. what .. " must be a text", 3) end
  return v
end

-- DCT.prompt(actor, { action = "Open", name = "Vault", fn = function(actor, by) end, hold = 1.5, part = "Body" })
function prompts.add(mod, actor, opts)
  if type(opts) ~= "table" or type(opts.fn) ~= "function" then
    error("DCT.prompt: { action = \"...\", name = \"...\", fn = function } is needed", 2)
  end
  local action, name = text(opts.action, "action"), text(opts.name, "name")
  if opts.hold ~= nil and (type(opts.hold) ~= "number" or opts.hold <= 0) then error("DCT.prompt: hold must be seconds above 0", 2) end
  if not ue.valid(actor) then error("DCT.prompt: the actor is gone", 2) end
  local class = ue.find_object(INTERACTABLE)
  if not class then error("DCT.prompt: the game's InteractableComponent was not found", 0) end
  local okh, has = pcall(function() return actor:GetComponentByClass(class) end)
  if okh and ue.is_valid(has) then error("DCT.prompt: this actor has a prompt already", 0) end

  local mesh, channel = mesh_of(actor, opts.part), trace_channel()
  local comp = actor:AddComponentByClass(class, false, NO_OFFSET, false)
  if not ue.is_valid(comp) then error("DCT.prompt: could not add the prompt", 0) end
  local p = { mod = mod, actor = actor, comp = comp, fn = opts.fn }
  comp:SetPromptTexts(FText(action), FText(name))
  if opts.hold then
    comp.InteractionOptions.InteractionType = 1
    comp.InteractionOptions.HoldDuration = opts.hold
  end
  -- A mesh without collision gets one for this look only: nobody bumps into it.
  local was_off = mesh:GetCollisionEnabled() == 0
  local was = mesh:GetCollisionResponseToChannel(channel)
  if was_off then
    mesh:SetCollisionEnabled(QUERY_ONLY)
    mesh:SetCollisionResponseToAllChannels(IGNORE)
  end
  mesh:SetCollisionResponseToChannel(channel, BLOCK)
  comp:SetInteractionEnabled(true)
  hook_presses()
  prompts.list[#prompts.list + 1] = p

  local handle = {}
  function handle.text(new_action, new_name)
    if p.gone or not ue.valid(p.actor) then return end
    action, name = new_action and text(new_action, "action") or action, new_name and text(new_name, "name") or name
    comp:SetPromptTexts(FText(action), FText(name))
  end
  function handle.enable(on)
    if not p.gone and ue.valid(p.actor) then comp:SetInteractionEnabled(on ~= false) end
  end
  function handle.remove()
    if p.gone then return end
    p.gone = true
    for i = #prompts.list, 1, -1 do if prompts.list[i] == p then table.remove(prompts.list, i) end end
    if not ue.valid(p.actor) then return end
    comp:SetInteractionEnabled(false)
    pcall(function() comp:K2_DestroyComponent(comp) end)
    if ue.valid(mesh) then
      if was_off then mesh:SetCollisionEnabled(0) end
      mesh:SetCollisionResponseToChannel(channel, was)
    end
  end
  return handle
end

-- A new world: the actors are gone, touch nothing.
function prompts.reset_world()
  for _, p in ipairs(prompts.list) do p.gone = true end
  prompts.list = {}
end

return prompts
