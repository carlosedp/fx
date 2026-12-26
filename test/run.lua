-- Runs the Lua core against the real norns paramset with stubbed OSC.
--
--   lua5.3 test/run.lua [path to norns/lua]
--
-- Must be run from the repository root.

local norns_lua = arg[1] or os.getenv("NORNS_LUA") or (os.getenv("HOME") .. "/git/norns/lua")
local tmp = os.tmpname()
os.remove(tmp)
os.execute("mkdir -p " .. tmp .. "/code " .. tmp .. "/data/script")
-- make `require 'fx/lib/...'` resolve to this checkout
local pwd = io.popen("pwd"):read("*l")
os.execute("ln -s '" .. pwd .. "' " .. tmp .. "/code/fx")

package.path = norns_lua .. "/?.lua;" .. norns_lua .. "/lib/?.lua;" .. tmp .. "/code/?.lua;" .. package.path

-- just enough of matron for paramset and the core
_path = { data = tmp .. "/data/" }
norns = {
  state = { data = tmp .. "/data/script/", shortname = "script", pset_last = 1 },
  pmap = { data = {} },
}
norns.state.mix = { cut_input_eng = -6 }
_norns = {
  execute = function(cmd)
    local p = io.popen(cmd .. " 2>/dev/null")
    local out = p:read("*a")
    p:close()
    return out
  end,
}
_menu = {
  rebuilds = 0,
  rebuild_params = function() _menu.rebuilds = _menu.rebuilds + 1 end,
  binarystates = { on = {}, triggered = {} },
}
util = require 'util'
tab = require 'tabutil'
controlspec = require 'core/controlspec'
paramset = require 'core/paramset'
params = paramset.new()

local sent = {}
osc = { send = function(to, path, args) table.insert(sent, { path = path, args = args or {} }) end }

-- the routing functions of norns 3.x; routes records what was asked for
local routes = {}
local crone_eng_cut = {} -- the levels that reached crone
local crone_cut = {}     -- the same for crone's softcut fader
audio = {
  ports = { "SuperCollider:in_1", "SuperCollider:in_2", "SuperCollider:in_3", "SuperCollider:in_4" },
  input_ports = function() return audio.ports end,
  output_ports = function() return { "SuperCollider:out_1", "SuperCollider:out_2", "SuperCollider:out_3", "SuperCollider:out_4" } end,
  level_eng_cut = function(value) table.insert(crone_eng_cut, value) end,
  level_cut = function(value) table.insert(crone_cut, value) end,
  port_connect = function(from, to) table.insert(routes, "+ " .. from .. " " .. to) return true end,
  port_disconnect = function(from, to) table.insert(routes, "- " .. from .. " " .. to) return true end,
}

-- a clock whose coroutines the test steps by hand
local tempo, clocks = 120, {}
clock = {
  get_tempo = function() return tempo end,
  run = function(f)
    local co = coroutine.create(f)
    table.insert(clocks, co)
    coroutine.resume(co)
    return #clocks
  end,
  sleep = function() coroutine.yield() end,
  cancel = function() end,
}

local hooks = {}
local page, redraws, exits = nil, 0, 0
package.preload['core/mods'] = function()
  return {
    this_name = "fx",
    hook = { register = function(which, name, fn) hooks[which] = hooks[which] or {}; hooks[which][name] = fn end },
    menu = {
      register = function(_, m) page = m end,
      redraw = function() redraws = redraws + 1 end,
      exit = function() exits = exits + 1 end,
    },
  }
end
-- norns' hook registry: the same tables the mod stub registers into, so the
-- rack's hook tracking (Core.track_hooks) wraps them as it does on a device
package.preload['core/hook'] = function()
  return setmetatable({}, { __index = function(_, which)
    hooks[which] = hooks[which] or {}
    return { callbacks = hooks[which] }
  end })
end
-- drawing calls do nothing
screen = setmetatable({}, { __index = function() return function() end end })

-- textentry answers with whatever the test queued
local typed
package.preload['textentry'] = function()
  return { enter = function(callback, default) callback(typed == "default" and default or typed) end }
end

local quiet_print = print
print = function() end -- paramset is chatty

----------------------------------------------------------------------------

local failures, count = 0, 0
local function check(label, cond)
  count = count + 1
  if not cond then failures = failures + 1 end
  quiet_print((cond and "  ok   " or "  FAIL ") .. label)
end

local function messages(path)
  local out = {}
  for _, m in ipairs(sent) do
    if m.path == path then table.insert(out, table.concat(m.args, " ")) end
  end
  return out
end

local function has(path, text)
  for _, m in ipairs(messages(path)) do
    if m == text then return true end
  end
  return false
end

local function run_hook(which)
  local names = {}
  for name in pairs(hooks[which] or {}) do table.insert(names, name) end
  table.sort(names)
  for _, name in ipairs(names) do hooks[which][name]() end
end

-- one script run: script_init stands in for the script's init()
local function start_script(script_init)
  sent = {}
  run_hook("script_pre_init")
  if script_init then script_init() end
  run_hook("script_post_init")
end

local function trigger(id) params:lookup_param(id):bang() end

-- what the params menu does: E3 steps call delta, K3 calls params:set
local function row(id) return params:lookup_param(id) end
local function turn(id, steps)
  for _ = 1, math.abs(steps) do row(id):delta(steps > 0 and 1 or -1) end
end
local function press(id) params:set(id) end
local function pick(id, text)
  assert(row(id):choose(text), "no option " .. text)
  press(id)
end

local function stop_script()
  sent = {}
  run_hook("script_post_cleanup")
  params:clear()
end

----------------------------------------------------------------------------
-- plugins: one written against the v1 API, one against v2

local core = require 'fx/lib/mod'
local fx = require 'fx/lib/fx'
local mods = require 'core/mods'

local Dist = fx:new{ subpath = "/fx_distortion" }
-- pretend the plugin ships a factory preset
Dist.unit.plugin_dir = tmp .. "/code/fx_distortion"
os.execute("mkdir -p " .. tmp .. "/code/fx_distortion/presets/fx_distortion")
do
  local f = io.open(tmp .. "/code/fx_distortion/presets/fx_distortion/crunch.fxp", "w")
  f:write('-- fx preset: fx_distortion\n"fx_distortion_drive": 0.9\n"fx_distortion_mode": 2\n"fx_echo_time": 1.5\n')
  f:close()
end
function Dist:add_params()
  params:add_group("fx_distortion", "FX Distortion", 4)
  Dist:add_slot("fx_distortion_slot", "slot")
  Dist:add_control("fx_distortion_drive", "drive", "drive", controlspec.new(0, 1, 'lin', 0, 0.5))
  Dist:add_option("fx_distortion_mode", "mode", "mode", { "soft", "hard" }, 1)
end
mods.hook.register("script_pre_init", "distortion mod pre init", function() Dist:install() end)

-- a v1 plugin that adds its own params from script_post_init, uses separators
-- and sends one param over its own OSC path, as fx_resonator and fx_grains do
local Res = fx:new{ subpath = "/fx_res" }
function Res:add_params()
  params:add_separator("fx_res", "fx res")
  Res:add_slot("fx_res_slot", "slot")
  Res:add_control("fx_res_damping", "damping", "damping", controlspec.new(0, 1, 'lin', 0, 0.7))
  params:add_option("fx_res_model", "model", { "modal", "string" }, 1)
  params:set_action("fx_res_model", function(m)
    osc.send({ "localhost", 57120 }, self.subpath .. "/set", { "model", m - 1 })
  end)
end
mods.hook.register("script_post_init", "fx res post init", function() Res:add_params() end)

fx.register{
  name = "echo",
  title = "Echo",
  params = function()
    return {
      { id = "time", spec = controlspec.new(0.01, 2, 'exp', 0, 0.3, 's') },
      { id = "mode", type = "option", options = { "clean", "tape" } },
    }
  end,
}

local function script_init()
  params:add_number("script_param", "script param", 0, 10, 3)
  params:default()
end

quiet_print("fx lua test")
core.settings.persist = false

-- first run -----------------------------------------------------------------
start_script(script_init)
check("ensure is sent before init", sent[1] and sent[1].path == "/fx/ensure")
check("the rack is moved behind the engine once the script is up", #messages("/fx/tail") == 1)
check("v1 plugin params exist with their v1 ids",
  params.lookup["fx_distortion_slot"] and params.lookup["fx_distortion_slot_drywet"] and params.lookup["fx_distortion_drive"])
check("v2 unit params exist", params.lookup["fx_echo_slot"] and params.lookup["fx_echo_time"] and params.lookup["fx_echo_bypass"])
check("a v1 plugin adding its own params is not added twice",
  params.lookup["fx_res_slot"] and params:get("fx_res_damping") == 0.7 and core.units.fx_res.slot_id == "fx_res_slot")
params:set("fx_res_slot", 4)
check("and its slot works", core.rack.insert[1] == "fx_res" and has("/fx/slot", "insert 1 fx_res"))
params:set("fx_res_slot", 1)
check("fx params come after the script's own", params.lookup["script_param"] < params.lookup["fx_rack"])
stop_script()
check("params.read override is removed at cleanup", rawget(params, "read") == nil)
start_script(script_init)

check("dry/wet hidden while the unit is not an insert", not params:visible("fx_distortion_slot_drywet"))
check("defaults are sent to SC", has("/fx/set", "fx_distortion drive 0.5") and has("/fx/set", "echo time 0.3"))

sent = {}
params:set("fx_distortion_slot", 4)
check("slot = insert places the unit in insert 1", has("/fx/slot", "insert 1 fx_distortion"))
check("rack view follows", params:string("fx_ins_1") == "distortion")
check("position is recorded", params:get("fx_pos_fx_distortion") == 1)
check("dry/wet shown for an insert", params:visible("fx_distortion_slot_drywet"))

-- rack rows: E3 scrolls, K3 applies
sent = {}
turn("fx_ins_2", 3)
check("scrolling a row loads nothing", #messages("/fx/slot") == 0 and core.rack.insert[2] == nil)
check("an unapplied choice is marked", row("fx_ins_2").name == "insert 2: res ?")
check("applied rows are not marked", row("fx_ins_1").name == "insert 1: distortion")
press("fx_ins_2")
check("K3 loads the choice on that row only",
  core.rack.insert[2] == "fx_res" and core.rack.insert[1] == "fx_distortion" and #messages("/fx/slot") == 1
  and row("fx_ins_2").name == "insert 2: res")
sent = {}
pick("fx_ins_2", "echo")
check("applying another unit unloads the previous one, it does not move to another row",
  core.rack.insert[2] == "echo" and core.locate("fx_res") == nil and core.rack.insert[3] == nil
  and params:get("fx_res_slot") == 1)
pick("fx_ins_3", "distortion")
check("applying a unit that is loaded elsewhere moves it",
  core.rack.insert[3] == "fx_distortion" and core.rack.insert[1] == nil and row("fx_ins_1").name == "insert 1: none")
turn("fx_ins_1", 2)
pick("fx_ins_2", "none")
check("none empties the row", core.rack.insert[2] == nil and core.locate("echo") == nil)
check("a rack change drops unapplied choices on other rows", row("fx_ins_1").name == "insert 1: none")
pick("fx_ins_3", "none")
check("every insert can go back to none", core.rack.insert[1] == nil and core.rack.insert[2] == nil
  and core.rack.insert[3] == nil and core.rack.insert[4] == nil)
check("unit slot params follow the rows", params:get("fx_distortion_slot") == 1 and params:get("fx_res_slot") == 1)

-- the slot row in each effect's own group works the same way
sent = {}
turn("fx_echo_slot_pick", 3)
check("scrolling an effect's slot loads nothing",
  #messages("/fx/slot") == 0 and row("fx_echo_slot_pick").name == "slot: insert ?" and params:get("fx_echo_slot") == 1)
turn("fx_echo_slot_pick", -1)
press("fx_echo_slot_pick")
check("K3 applies the slot", core.rack.b[1] == "echo" and row("fx_echo_slot_pick").name == "slot: send b"
  and params:get("fx_echo_slot") == 3 and row("fx_b_1").name == "send b 1: echo")
pick("fx_echo_slot_pick", "none")
check("slot none unloads", core.locate("echo") == nil)
params:set("fx_distortion_slot", 4)
params:set("fx_echo_slot", 4)
pick("fx_echo_slot_pick", "send a")
check("moving a unit to another chain takes that chain's first free slot", core.rack.a[1] == "echo")
row("fx_ins_2"):delta(2)
check("a fast encoder turn moves several steps", row("fx_ins_2").selected == 3)
row("fx_ins_2"):delta(-0.05)
check("a fine step counts as one", row("fx_ins_2").selected == 2)
row("fx_ins_2"):delta(-9)
check("and it stops at the ends", row("fx_ins_2").selected == 1)
pick("fx_echo_slot_pick", "none")
pick("fx_distortion_slot_pick", "none")
check("choosers are not saved and not mappable", row("fx_ins_1").t == params.tTRIGGER and row("fx_ins_1").allow_pmap == false)

-- unit slot params: these do move things, PSET restore depends on it
params:set("fx_echo_slot", 4)
params:set("fx_distortion_slot", 4)
check("slot = insert takes the first free slot", core.rack.insert[1] == "echo" and core.rack.insert[2] == "fx_distortion")
params:set("fx_pos_echo", 2)
check("a position swaps with the occupant", core.rack.insert[1] == "fx_distortion" and core.rack.insert[2] == "echo")
params:set("fx_pos_echo", 1)
check("unit slot param follows", params:get("fx_echo_slot") == 4)

sent = {}
params:set("fx_echo_slot", 2)
check("slot = send a places in send a 1", has("/fx/slot", "a 1 echo"))
params:set("fx_echo_slot", 4)
check("back to insert takes the first free slot",
  core.rack.insert[1] == "echo" and core.rack.insert[2] == "fx_distortion")

params:set("fx_distortion_drive", 0.8)
params:set("fx_echo_mode", 2)
params:set("fx_send_a_level", 0.4)
params:set("fx_send_a_dest", 1)
check("send params reach SC", has("/fx/send", "a level 0.4") and has("/fx/send", "a dest 0"))
params:set("fx_send_a_to_b", 0.3)
params:set("fx_send_b_to_a", 0.2)
check("send-to-send levels reach SC", has("/fx/xsend", "a b 0.3") and has("/fx/xsend", "b a 0.2"))
params:set("fx_input_level", 0.6)
params:set("fx_input_mode", 2)
check("input params reach SC", has("/fx/input", "level 0.6") and has("/fx/input", "mono 1"))
params:write(1)
local pset = io.open(norns.state.data .. "script-01.pset"):read("*a")
check("PSET holds slot and position", pset:find('"fx_echo_slot": 4', 1, true) and pset:find('"fx_pos_echo": 1', 1, true))
check("PSET does not hold the rack view", not pset:find("fx_ins_1", 1, true))

-- persist off: rack cleared, restored from the PSET the script reads ---------
stop_script()
check("persist off clears the rack at cleanup", #messages("/fx/clear") == 1)
start_script(function()
  params:add_number("script_param", "script param", 0, 10, 3)
  params:read(1)
end)
check("values restored from the script's PSET", params:get("fx_distortion_drive") == 0.8 and params:get("fx_echo_mode") == 2)
check("rack order restored", core.rack.insert[1] == "echo" and core.rack.insert[2] == "fx_distortion")
check("restored rack is sent to SC", has("/fx/slot", "insert 1 echo") and has("/fx/slot", "insert 2 fx_distortion"))
check("restored values are sent to SC", has("/fx/set", "fx_distortion drive 0.8") and has("/fx/send", "a level 0.4"))
check("view restored", params:string("fx_ins_2") == "distortion")
check("routing restored and sent to SC", params:get("fx_send_a_to_b") == 0.3 and params:get("fx_input_mode") == 2
  and has("/fx/xsend", "a b 0.3") and has("/fx/input", "level 0.6") and has("/fx/input", "mono 1"))

stop_script()
start_script(function() params:add_number("script_param", "script param", 0, 10, 3) end)
check("a script that reads no PSET starts with an empty rack", core.rack.insert[1] == nil and params:get("fx_distortion_drive") == 0.5)
check("and with the input and send-to-send levels at zero",
  params:get("fx_input_level") == 0 and params:get("fx_send_b_to_a") == 0 and has("/fx/input", "level 0") and has("/fx/xsend", "b a 0"))

-- persist on: the rack survives script changes -------------------------------
core.settings.persist = true
params:set("fx_distortion_slot", 4)
params:set("fx_echo_slot", 3)
params:set("fx_distortion_drive", 0.25)
stop_script()
check("persist on does not clear the rack", #messages("/fx/clear") == 0)
start_script(script_init) -- this script reads PSET 1, live state wins
check("live values win over the PSET", params:get("fx_distortion_drive") == 0.25)
check("rack kept", core.rack.insert[1] == "fx_distortion" and core.rack.b[1] == "echo")
check("params mirror the kept rack", params:get("fx_distortion_slot") == 4 and params:get("fx_echo_slot") == 3
  and params:string("fx_b_1") == "echo")

local presets = require "fx/lib/presets"
-- the rack is the user's: PSETs neither change it nor hold it
local function pset_text(n)
  return io.open(norns.state.data .. string.format("script-%02d.pset", n)):read("*a")
end
-- the bound fx params; group headers and what a v1 plugin adds by itself stay
local function fx_values_in(n)
  local text, count = pset_text(n), 0
  for _, id in ipairs(core.ids) do
    if text:find('"' .. id .. '":', 1, true) then count = count + 1 end
  end
  return count
end
params:set("script_param", 9)
sent = {}
params:read(1)
check("persist on: loading a PSET leaves the rack alone", params:get("fx_distortion_drive") == 0.25
  and core.rack.insert[1] == "fx_distortion" and core.rack.b[1] == "echo" and #sent == 0)
check("but applies the script's own params", params:get("script_param") == 3)
params:set_action("script_param", function() params:set("fx_send_a_level", 0.7) end)
params:set("script_param", 9, true)
params:read(1)
check("and a script's action can still set an fx param", params:get("fx_send_a_level") == 0.7)
params:write(2)
check("persist on: a PSET holds no fx values", fx_values_in(2) == 0
  and pset_text(2):find('"script_param"', 1, true))
presets.save_scene("kept")
local scene_file = io.open(presets.scene_path("kept")):read("*a")
check("a scene still does", scene_file:find('"fx_distortion_slot": 4', 1, true) and scene_file:find('"fx_distortion_drive": 0.25', 1, true))
presets.delete_scene("kept")

-- the setting takes effect at once, both ways
page.select("keep rack")
page.enc(3, -1)
params:write(2)
check("keep rack off puts the fx values in PSETs", pset_text(2):find('"fx_distortion_drive": 0.25', 1, true)
  and not pset_text(2):find('"fx_ins_1"', 1, true))
params:read(1)
check("and loading one applies them", params:get("fx_distortion_drive") == 0.8
  and core.rack.insert[1] == "echo" and core.rack.insert[2] == "fx_distortion" and core.rack.b[1] == nil)
page.enc(3, 1)
page.select("ins 1")
params:write(2)
check("and on takes them out again", core.settings.persist and fx_values_in(2) == 0)

-- as after a restart: persist on, but no rack is running
stop_script()
core.settings.persist = false
run_hook("script_post_cleanup")
core.settings.persist = true
start_script(script_init)
check("persist on: the script's PSET does not fill an empty rack", core.rack.insert[1] == nil
  and params:get("fx_distortion_drive") == 0.5)

-- a full chain ----------------------------------------------------------------
stop_script()
core.settings.persist = false
run_hook("script_post_cleanup")
for i = 1, 4 do fx.register{ name = "filler" .. i, params = {} } end
start_script()
for i = 1, 4 do params:set("fx_filler" .. i .. "_slot", 4) end
params:set("fx_echo_slot", 4)
check("a fifth insert takes the last slot and the occupant leaves the rack",
  core.rack.insert[4] == "echo" and core.locate("filler4") == nil and params:get("fx_filler4_slot") == 1)

-- presets ---------------------------------------------------------------------
stop_script()
start_script()
os.execute("mkdir -p " .. tmp .. "/code/plug/lib")
do
  local f = io.open(tmp .. "/code/plug/lib/mod.lua", "w")
  f:write("local unit = require('fx/lib/fx').register{ name = 'plug', params = {} }\nreturn unit")
  f:close()
end
check("plugin directory is found from the registering file", require('plug/lib/mod').plugin_dir == tmp .. "/code/plug")
check("factory preset is listed", params:string("fx_preset_name") == "-" and (function()
  params:set("fx_preset_unit", 2) -- echo, fx_distortion, filler1..4 sorted: echo, filler1.., fx_distortion
  for i, name in ipairs(core.names) do
    if name == "fx_distortion" then params:set("fx_preset_unit", i) end
  end
  return params:string("fx_preset_name") == "crunch"
end)())
params:set("fx_echo_time", 0.3)
sent = {}
trigger("fx_preset_load")
check("loading a preset sets the unit's params and reaches SC",
  params:get("fx_distortion_drive") == 0.9 and params:get("fx_distortion_mode") == 2 and has("/fx/set", "fx_distortion drive 0.9"))
check("a preset cannot touch another unit's params", math.abs(params:get("fx_echo_time") - 0.3) < 0.001)

params:set("fx_distortion_drive", 0.33)
params:set("fx_distortion_slot", 4)
params:set("fx_distortion_slot_drywet", 0.6)
typed = "my/../preset"
trigger("fx_preset_save_as")
check("save as writes a user preset with a safe file name",
  util.file_exists(_path.data .. "fx/presets/fx_distortion/my_.._preset.fxp") and params:string("fx_preset_name") == "my_.._preset")
local text = io.open(_path.data .. "fx/presets/fx_distortion/my_.._preset.fxp"):read("*a")
check("preset holds the unit's params and dry/wet but not its slot",
  text:find('"fx_distortion_drive": 0.33', 1, true) and text:find('"fx_distortion_slot_drywet": 0.6', 1, true)
  and not text:find('fx_distortion_slot"', 1, true))
params:set("fx_distortion_drive", 0.1)
trigger("fx_preset_save_default")
check("default is listed first", presets.list(core.units.fx_distortion)[1] == "default")
check("factory presets cannot be deleted", presets.delete(core.units.fx_distortion, "crunch") == false)
params:set("fx_preset_name", 3)
trigger("fx_preset_delete")
check("delete removes the selected user preset", #presets.list(core.units.fx_distortion) == 2)

-- scenes --------------------------------------------------------------------
params:set("fx_echo_slot", 2)
params:set("fx_send_a_level", 0.7)
typed = "wide"
trigger("fx_scene_save")
check("scene saved and selected", params:string("fx_scene_name") == "wide")
params:set("fx_echo_slot", 1)
params:set("fx_filler1_slot", 4)
params:set("fx_send_a_level", 0)
params:set("fx_distortion_drive", 0.99)
trigger("fx_scene_load")
check("scene restores rack, sends and values",
  core.rack.a[1] == "echo" and core.locate("filler1") == nil and params:get("fx_send_a_level") == 0.7
  and params:get("fx_distortion_drive") == 0.1)
check("scene load puts the insert back first", core.rack.insert[1] == "fx_distortion")

-- a unit installed after the scene was saved leaves the rack on load
fx.register{ name = "newcomer", params = {} }
stop_script()
start_script()
params:set("fx_newcomer_slot", 4)
for i, name in ipairs(presets.scenes()) do
  if name == "wide" then params:set("fx_scene_name", i) end
end
trigger("fx_scene_load")
check("units the scene does not mention leave the rack", core.locate("newcomer") == nil)

-- defaults at script start --------------------------------------------------
stop_script()
start_script()
check("unit default preset replaces the built-in default", params:get("fx_distortion_drive") == 0.1)
check("without a default scene the rack starts empty", core.rack.insert[1] == nil)
check("the default is sent to SC", has("/fx/set", "fx_distortion drive 0.1"))

params:set("fx_echo_slot", 4)
params:set("fx_distortion_drive", 0.45)
trigger("fx_scene_save_default")
stop_script()
start_script()
check("default scene applies to a script with no fx state",
  core.rack.insert[1] == "echo" and params:get("fx_distortion_drive") == 0.45 and has("/fx/slot", "insert 1 echo"))

stop_script()
start_script(function()
  params:add_number("script_param", "script param", 0, 10, 3)
  params:read(1)
end)
check("fx values in the script's PSET win over the default scene",
  params:get("fx_distortion_drive") == 0.8 and core.rack.insert[2] == "fx_distortion")

-- the rack page -------------------------------------------------------------
-- The cursor starts on ins 1; page.select(label) puts it on a row.
local function near(a, b) return math.abs(a - b) < 0.001 end
stop_script()
core.settings.persist = true
start_script() -- the default scene: echo in insert 1
local script_osc = {}
osc.event = function(path) table.insert(script_osc, path) end
local script_handler = osc.event
sent = {}
page.init()
check("opening the page starts the meters", has("/fx/meter", "1"))
page.key(3, 1)
check("K3 bypasses the selected effect through its param",
  params:get("fx_echo_bypass") == 1 and has("/fx/set", "echo bypass 1") and core.units.echo.bypass == 1)
page.key(3, 1)
check("and again un-bypasses", params:get("fx_echo_bypass") == 0 and core.units.echo.bypass == 0)
page.enc(3, -5)
check("E3 sets the dry/wet of an insert", near(params:get("fx_echo_mix"), 0.95) and near(core.units.echo.mix, 0.95))
page.enc(2, 1)
check("E2 moves the cursor one row", pcall(page.redraw))
sent = {}
page.key(1, 1)
page.enc(3, 1) -- none -> distortion; the choices are sorted by label
check("K1 + E3 scrolls without loading", #messages("/fx/slot") == 0 and core.rack.insert[2] == nil)
page.key(1, 0)
check("releasing K1 loads the effect shown",
  core.rack.insert[2] == "fx_distortion" and has("/fx/slot", "insert 2 fx_distortion") and params:string("fx_ins_2") == "distortion")
page.key(1, 1)
page.enc(2, -1)
page.key(1, 0)
check("K1 + E2 moves the effect and swaps with its neighbour",
  core.rack.insert[1] == "fx_distortion" and core.rack.insert[2] == "echo"
  and params:get("fx_pos_echo") == 2 and params:get("fx_pos_fx_distortion") == 1)
page.key(1, 1)
page.enc(2, -1)
page.key(1, 0)
check("a move stops at the end of the chain", core.rack.insert[1] == "fx_distortion")
page.key(3, 1) -- the cursor followed the move
check("a v1 unit has a bypass too",
  params:get("fx_bypass_fx_distortion") == 1 and has("/fx/set", "fx_distortion bypass 1"))
page.key(3, 1)
redraws = 0
osc.event("/fx/meter", { 0.5, 0, 0.1, 1.2, 17, 24 })
osc.event("/something/else", {})
check("a meter message redraws the page and is not passed to the script", redraws == 1 and #script_osc == 1)
check("other OSC still reaches the script", script_osc[1] == "/something/else")
check("the page draws", pcall(page.redraw))
for _ = 1, 30 do page.enc(2, 1) end
page.enc(3, 1)
check("the settings are the last rows", near(core.settings.fade, 0.06))
page.enc(3, -1)

-- input and send rows, and opening a row with K1 + K3
page.select("send a")
page.enc(3, 1)
check("E3 on a send row sets its level", params:get("fx_send_a_level") > 0 and #messages("/fx/send") > 0)
params:set("fx_send_a_level", 0)
page.key(1, 1) page.key(3, 1) page.key(1, 0)
page.enc(2, 1) -- the second row of the send: tap
page.enc(3, 1)
check("K1 + K3 opens a send's routing", params:get("fx_send_a_tap") == 2)
params:set("fx_send_a_tap", 1)
exits = 0
page.key(2, 1)
check("K2 closes the opened row, not the page", exits == 0)
page.select("input")
do
  local level = params:get("fx_input_level")
  params:set("fx_input_level", 0.5)
  page.key(1, 1)
  page.enc(3, 1)
  local drawn = {}
  local text_right = screen.text_right
  screen.text_right = function(s) drawn[tostring(s)] = true end
  page.redraw()
  screen.text_right = text_right
  page.key(1, 0)
  check("K1 + E3 on a level is fine, and shown", near(params:get("fx_input_level"), 0.5005) and drawn["0.5005 "])
  params:set("fx_input_level", level)
end
page.select("sidechain") -- an option: whole steps only
page.key(1, 1)
page.enc(3, 1)
page.key(1, 0)
check("K1 + E3 moves an option by whole steps", params:get("fx_key_source") == 2)
page.enc(3, -1)

page.select("ins 2") -- echo
page.key(1, 1) page.key(3, 1) page.key(1, 0)
check("opening does not bypass", params:get("fx_echo_bypass") == 0)
page.key(3, 1) -- the first row is bypass
check("an opened effect starts with its bypass, toggled with K3", params:get("fx_echo_bypass") == 1)
page.key(3, 1)
page.enc(2, 1) page.enc(2, 1) -- past dry/wet to time
local time_before = params:get("fx_echo_time")
page.enc(3, 5)
check("and lists its params for E3", params:get("fx_echo_time") > time_before and pcall(page.redraw))
do
  local p = params:lookup_param("fx_echo_time")
  local raw = p:get_raw()
  page.key(1, 1)
  page.enc(3, 1)
  check("K1 + E3 in an opened row moves a twentieth of a step",
    math.abs(p:get_raw() - raw - p:get_delta() / 20) < 1e-9 and pcall(page.redraw))
  page.key(1, 0)
  page.enc(2, -1) -- dry/wet
  local mix = params:get("fx_echo_mix")
  params:set("fx_echo_mix", 0.5)
  page.key(1, 1)
  page.enc(3, 2)
  page.key(1, 0)
  check("and the dry/wet shows it", params:string("fx_echo_mix") == "49.9/50.1")
  params:set("fx_echo_mix", mix)
end
params:set("fx_echo_time", time_before)
page.key(2, 1)
page.select("a 1")
page.key(1, 1) page.key(3, 1) page.key(1, 0)
page.key(2, 1)
check("opening an empty slot does nothing", exits == 1)

-- racks are saved and loaded from the page
page.select("save scene...")
typed = "from page"
page.key(3, 1)
check("a rack is saved with every fx param", (function()
  local f = io.open(presets.scene_path("from page") or "", "r")
  local text = f and f:read("*a") or ""
  if f then f:close() end
  return text:find('"fx_echo_time"', 1, true) and text:find('"fx_pos_echo"', 1, true)
    and text:find('"fx_send_a_level"', 1, true) and text:find('"fx_bypass_fx_distortion"', 1, true)
end)())
check("and the fx scenes group lists it", params:string("fx_scene_name") == "from page")
params:set("fx_echo_time", 1.25)
core.set_row("insert", 1, nil)
page.select("scene")
page.key(3, 1)
check("K3 on the rack row loads the rack shown",
  core.rack.insert[1] == "fx_distortion" and near(params:get("fx_echo_time"), time_before))
for _ = 1, 10 do page.enc(3, -1) end -- the first rack in the list: default
core.set_row("insert", 1, nil)
check("E3 picks a rack without loading it", core.rack.insert[1] == nil)
page.key(3, 1)
check("and K3 loads that one: the default rack has only echo",
  core.rack.insert[1] == "echo" and core.locate("fx_distortion") == nil)
page.enc(3, 1) -- the next: from page
page.key(3, 1)
check("the saved rack comes back", core.rack.insert[1] == "fx_distortion" and core.rack.insert[2] == "echo")
page.select("ins 1")
sent = {}
page.deinit()
check("closing the page stops the meters and gives osc.event back",
  has("/fx/meter", "0") and osc.event == script_handler)
osc.event = nil

-- with no script loaded the page edits the model and SC directly
stop_script()
sent = {}
page.init()
page.select("ins 2") -- echo
page.enc(3, -10)
page.key(3, 1)
check("without a script dry/wet and bypass go straight to SC",
  near(core.units.echo.mix, 0.85) and core.units.echo.bypass == 1 and has("/fx/set", "echo bypass 1")
  and #messages("/fx/set") == 2)
page.enc(2, 1) -- ins 3
page.key(1, 1)
for _ = 1, 20 do page.enc(3, 1) end -- the last choice: res
page.key(1, 0)
check("and effects can be loaded", core.rack.insert[3] == "fx_res" and has("/fx/slot", "insert 3 fx_res"))
sent = {}
page.select("send a")
page.enc(3, 1)
page.key(1, 1) page.key(3, 1) page.key(1, 0)
page.select("ins 2")
page.key(1, 1) page.key(3, 1) page.key(1, 0)
local function title_after_opening(label)
  page.select(label)
  page.key(1, 1) page.key(3, 1) page.key(3, 0) page.key(1, 0)
  local text, first = screen.text, nil
  screen.text = function(s) first = first or s end
  page.redraw()
  screen.text = text
  return first
end
check("opening a row without a script says why, also after the keys are released",
  title_after_opening("ins 2") == "needs a script, e.g. fx")
check("and so does an empty slot", title_after_opening("a 2") == "empty slot")
page.select("scene")
page.key(3, 1)
page.select("save scene...")
typed = "no script"
page.key(3, 1)
check("rows that are params do nothing without a script",
  #sent == 0 and presets.scene_path("no script") == nil and pcall(page.redraw))
page.deinit()
start_script(script_init) -- reads PSET 1; the live rack wins
check("the next script's params take up what the page did",
  core.rack.insert[1] == "fx_distortion" and core.rack.insert[2] == "echo" and core.rack.insert[3] == "fx_res"
  and params:get("fx_res_slot") == 4 and params:get("fx_pos_fx_res") == 3
  and params:get("fx_echo_bypass") == 1 and near(params:get("fx_echo_mix"), 0.85))
check("and SC is told the same", has("/fx/set", "echo bypass 1") and has("/fx/slot", "insert 3 fx_res"))

-- a rack built on the page before any script ran
stop_script()
core.clear_rack()
core.live = {}
page.init()
page.select("ins 1")
page.key(1, 1)
page.enc(3, 2) -- one step per detent: distortion
page.key(1, 0)
page.deinit()
start_script(script_init)
check("a rack set up before the first script survives its start",
  core.rack.insert[1] == "fx_distortion" and params:get("fx_distortion_slot") == 4 and core.rack.insert[2] == nil)

core.settings.persist = false
stop_script()
check("persist off resets dry/wet and bypass at cleanup",
  core.units.echo.bypass == 0 and core.units.echo.mix == 1 and has("/fx/set", "echo bypass 0"))

-- step 6 ---------------------------------------------------------------------
-- softcut as a source
start_script(script_init)
check("there is a softcut param when core has the routing functions",
  params.lookup["fx_softcut"] ~= nil and params:get("fx_softcut") == 1 and #routes == 0)
audio.level_eng_cut(0.8)
check("with softcut out of the rack the engine-to-softcut level goes to crone as ever",
  crone_eng_cut[#crone_eng_cut] == 0.8 and #messages("/fx/cutfeed") == 0)
params:set("fx_softcut", 2)
check("through rack: softcut is patched to SuperCollider instead of crone",
  table.concat(routes, "|") == "- softcut:output_1 crone:input_3|+ softcut:output_1 SuperCollider:in_3"
    .. "|- softcut:output_2 crone:input_4|+ softcut:output_2 SuperCollider:in_4"
    .. "|+ SuperCollider:out_3 softcut:input_1|+ SuperCollider:out_4 softcut:input_2"
  and has("/fx/softcut", "1.0"))
check("crone's engine-to-softcut path is closed and the dry feed takes its level",
  crone_eng_cut[#crone_eng_cut] == 0 and has("/fx/cutfeed", "0.8"))
local crone_calls = #crone_eng_cut
audio.level_eng_cut(0.3)
check("a level set meanwhile goes to the feed, not to crone",
  #crone_eng_cut == crone_calls and has("/fx/cutfeed", "0.3"))
audio.level_cut(0.5)
check("crone's softcut fader sets the rack's softcut input too",
  crone_cut[#crone_cut] == 0.5 and messages("/fx/softcut")[#messages("/fx/softcut")] == "0.5")
routes = {}
run_hook("audio_post_restore_default_routing")
check("and patched again after core restored the default routes",
  #routes == 6 and routes[2] == "+ softcut:output_1 SuperCollider:in_3" and routes[5] == "+ SuperCollider:out_3 softcut:input_1")
routes = {}
stop_script()
check("persist off puts softcut back at cleanup",
  routes[1] == "- softcut:output_1 SuperCollider:in_3" and routes[2] == "+ softcut:output_1 crone:input_3"
  and routes[5] == "- SuperCollider:out_3 softcut:input_1"
  and core.softcut == false and has("/fx/softcut", "0"))
check("and hands the last level back to crone", crone_eng_cut[#crone_eng_cut] == 0.3 and has("/fx/cutfeed", "0"))
routes = {}
run_hook("audio_post_restore_default_routing")
check("and the hook then leaves the defaults alone", #routes == 0)
local cut_msgs = #messages("/fx/softcut")
audio.level_cut(0.25)
check("out of the rack the softcut fader goes to crone alone",
  crone_cut[#crone_cut] == 0.25 and #messages("/fx/softcut") == cut_msgs)

audio.ports = { "SuperCollider:in_1", "SuperCollider:in_2" }
start_script(script_init)
params:set("fx_softcut", 2)
check("nothing is repatched when SuperCollider has no inputs for it",
  #routes == 0 and core.softcut == false and crone_eng_cut[#crone_eng_cut] == 0.3)
stop_script()
audio.ports[3], audio.ports[4] = "SuperCollider:in_3", "SuperCollider:in_4"

-- an older norns: no routing functions
local port_connect = audio.port_connect
audio.port_connect = nil
start_script(script_init)
check("without audio.port_connect there is no softcut param and the rest is there",
  params.lookup["fx_softcut"] == nil and params.lookup["fx_input_level"] ~= nil
  and #params:lookup_param("fx_key_source").options == 5)
core.set_softcut(true)
audio.level_eng_cut(0.5)
check("and softcut routing is skipped", #routes == 0 and core.softcut == false and not has("/fx/softcut", "1")
  and crone_eng_cut[#crone_eng_cut] == 0.5)
stop_script()
audio.port_connect = port_connect

-- sidechain, modulation buses, tempo
start_script(script_init)
check("the sidechain can be softcut where it can be routed",
  params:lookup_param("fx_key_source").options[6] == "softcut" and has("/fx/key", "src 0"))
params:set("fx_key_source", 3)
params:set("fx_mod_2", 0.5)
check("sidechain source and mod values go to SC", has("/fx/key", "src 2") and has("/fx/mod", "2 0.5"))
check("the tempo is sent when a script starts", has("/fx/tempo", "120"))
sent = {}
coroutine.resume(clocks[#clocks])
check("and not again while it stays the same", #messages("/fx/tempo") == 0)
tempo = 90
coroutine.resume(clocks[#clocks])
check("a tempo change is followed", has("/fx/tempo", "90"))
stop_script()

-- units from single .sc files: sclang writes this file
os.execute("mkdir -p " .. tmp .. "/data/fx")
do
  local f = io.open(tmp .. "/data/fx/units.lua", "w")
  f:write([[return {
  { name = "echo", title = "echo", instances = 1, params = { { id = "wrong", min = 0, max = 1, warp = "lin", step = 0.0, default = 0, units = "" } } },
  { name = "shimmer", title = "Shimmer", instances = 2, params = { { id = "size", min = 0.1, max = 10, warp = "exp", step = 0.0, default = 2, units = "s" }, { id = "mix2", min = 0, max = 1, warp = "lin", step = 0.0, default = 0.5, units = "" } } },
}
]])
  f:close()
end
start_script(script_init)
check("a unit known only from the units file gets params from its specs",
  core.units.shimmer ~= nil and near(params:get("fx_shimmer_size"), 2) and params.lookup["fx_shimmer_mix2"] ~= nil
  and params:lookup_param("fx_shimmer_size").controlspec.maxval == 10 and has("/fx/set", "shimmer size 2.0"))
check("a unit registered from Lua keeps its Lua params",
  params.lookup["fx_echo_wrong"] == nil and params.lookup["fx_echo_mode"] ~= nil)

-- multiple instances
check("a declared second instance is a unit with params of its own",
  core.units.shimmer_2 ~= nil and core.units.shimmer_2.label == "shimmer 2"
  and params.lookup["fx_shimmer_2_size"] ~= nil and core.units.shimmer_3 == nil)
sent = {}
core.clear_rack()
params:set("fx_shimmer_slot", 4)
params:set("fx_shimmer_2_slot", 4)
params:set("fx_shimmer_2_size", 5)
check("both instances can be in the rack, each with its own values",
  core.rack.insert[1] == "shimmer" and core.rack.insert[2] == "shimmer_2"
  and has("/fx/slot", "insert 2 shimmer_2") and has("/fx/set", "shimmer_2 size 5.0")
  and near(params:get("fx_shimmer_size"), 2))
presets.save(core.units.shimmer_2, "big")
check("a copy saves its presets as its base's",
  presets.path(core.units.shimmer, "big") ~= nil
  and io.open(presets.path(core.units.shimmer, "big")):read("*a"):find('"fx_shimmer_size": 5', 1, true) ~= nil)
presets.load(core.units.shimmer, "big")
params:set("fx_shimmer_2_size", 1)
presets.load(core.units.shimmer_2, "big")
check("and either instance loads them", near(params:get("fx_shimmer_size"), 5) and near(params:get("fx_shimmer_2_size"), 5))

core.set_instances("fx_distortion", 2)
check("v1 plugins have one instance", core.units.fx_distortion_2 == nil and core.instances("fx_distortion") == 1)
-- on the page: the last row of an opened effect
page.init()
core.place("echo", "insert", 3)
page.select("ins 3")
page.key(1, 1) page.key(3, 1) page.key(1, 0)
for _ = 1, 10 do page.enc(2, 1) end
page.enc(3, 1)
check("the page's copies row adds an instance, placeable at once",
  core.instances("echo") == 2 and core.units.echo_2 ~= nil and pcall(page.redraw))
page.key(2, 1)
page.select("ins 4")
page.key(1, 1)
for _ = 1, 30 do page.enc(3, 1) end
for _ = 1, 30 do page.enc(3, -1) end
page.enc(3, 1) page.enc(3, 1) page.enc(3, 1) -- none, distortion, echo, echo 2
page.key(1, 0)
check("it is among the page's effects", core.rack.insert[4] == "echo_2" and has("/fx/slot", "insert 4 echo_2"))
page.deinit()
check("the number of copies is saved with the settings",
  (tab.load(tmp .. "/data/fx/settings.data").instances or {}).echo == 2)
stop_script()
start_script(script_init)
check("and its params exist from the next script start", params.lookup["fx_echo_2_time"] ~= nil)
core.place("echo_2", "insert", 1)
core.set_instances("echo", 1)
check("removing a copy takes it out of the rack", core.units.echo_2 == nil and core.rack.insert[1] == nil)
core.set_instances("echo", 2)
stop_script()

-- a rack requested by the script (no PSET is read here)
local function requesting(spec)
  return function()
    params:add_number("script_param", "script param", 0, 10, 3)
    check_request = fx.request(spec)
  end
end
start_script(requesting{
  insert = { "echo", { "echo", time = 1, mix = 0.5 }, "nosuch", "shimmer" },
  a = "fx_distortion",
  params = { fx_send_a_level = 0.3, script_param = 9 },
})
check("a requested rack is built when nothing else claims the rack",
  check_request == true and core.rack.insert[1] == "echo" and core.rack.insert[2] == "echo_2"
  and core.rack.insert[3] == nil and core.rack.insert[4] == "shimmer" and core.rack.a[1] == "fx_distortion"
  and has("/fx/slot", "insert 2 echo_2"))
check("with the values it names",
  near(params:get("fx_echo_2_time"), 1) and near(params:get("fx_echo_2_mix"), 0.5) and near(params:get("fx_send_a_level"), 0.3)
  and params:get("script_param") == 3 and has("/fx/set", "echo_2 time 1.0"))
check("at run time a request leaves a rack in use alone", fx.request{ insert = { "fx_res" } } == false
  and core.rack.insert[1] == "echo")
check("unless it says replace", fx.request{ b = { "fx_res" }, replace = true } == true
  and core.rack.insert[1] == nil and core.rack.b[1] == "fx_res")
check("an unknown saved rack is not applied", fx.request("no such rack") == false)
core.settings.persist = true
stop_script()
start_script(requesting{ insert = { "echo" } })
check("a kept rack wins over a request", core.rack.insert[1] == nil and core.rack.b[1] == "fx_res")
stop_script()
start_script(requesting{ insert = { "echo" }, replace = true })
check("but not over one that replaces", core.rack.insert[1] == "echo" and core.rack.b[1] == nil)
stop_script()
start_script(script_init)
check("a request does not outlive its script", core.requested == nil and core.rack.insert[1] == "echo")
core.settings.persist = false
stop_script()

-- a v1 plugin that adds its params from script_pre_init, as fx_comb and
-- fixed-filter-banking-crisis do --------------------------------------------
local Comb = fx:new{ subpath = "/fx_comb" }
function Comb:add_params()
  params:add_group("fx_comb", "FX Comb", 3)
  Comb:add_slot("fx_comb_slot", "slot")
  Comb:add_control("fx_comb_delaytime", "delay time", "delaytime", controlspec.new(0, 1, 'lin', 0, 0.25))
end
mods.hook.register("script_pre_init", "fx comb mod pre init", function() Comb:add_params() end)
local function count_id(id)
  local n = 0
  for _, p in ipairs(params.params) do
    if p.id == id then n = n + 1 end
  end
  return n
end
for run = 1, 2 do
  start_script(script_init)
  check("a v1 plugin adding its params from script_pre_init is not added twice (run " .. run .. ")",
    count_id("fx_comb_slot_pick") == 1 and count_id("fx_comb_delaytime") == 1 and count_id("fx_comb_slot") == 1)
  check("and its params are fx params (run " .. run .. ")",
    core.is_fx_id["fx_comb_delaytime"] and core.units.fx_comb.slot_id == "fx_comb_slot"
    and has("/fx/set", "fx_comb delaytime 0.25"))
  params:set("fx_comb_slot", 4)
  check("and its slot works (run " .. run .. ")", core.locate("fx_comb") == "insert")
  params:set("fx_comb_slot", 1)
  stop_script()
end
-- its params exist while init runs: the defaults init bangs must not replace
-- the kept values
core.settings.persist = true
start_script(script_init)
params:set("fx_comb_slot", 4)
params:set("fx_comb_delaytime", 0.8)
params:set("fx_comb_slot_drywet", 0.3)
stop_script()
start_script(script_init)
check("and the kept rack's values survive the script's init",
  params:get("fx_comb_delaytime") == 0.8 and params:get("fx_comb_slot_drywet") == 0.3
  and core.locate("fx_comb") == "insert" and has("/fx/set", "fx_comb delaytime 0.8"))
core.settings.persist = false
stop_script()
hooks.script_pre_init["fx comb mod pre init"] = nil
core.unregister("fx_comb")

-- the fx host script (fx.lua) ---------------------------------------------
local engine_calls = {}
engine = setmetatable({}, { __index = function(_, k)
  return function(...) table.insert(engine_calls, { k, ... }) end
end })
local function engine_called(name, arg)
  for _, c in ipairs(engine_calls) do
    if c[1] == name and (arg == nil or c[2] == arg) then return true end
  end
  return false
end
local now_s = 1000
_norns.get_time = function() return now_s, 0 end
_path.audio = tmp .. "/audio/"
os.execute("mkdir -p " .. _path.audio)
local loop_wav, quad_wav = _path.audio .. "loop.wav", _path.audio .. "quad.wav"
os.execute("touch " .. loop_wav .. " " .. quad_wav)
local file_infos = { [loop_wav] = { 2, 48000 * 10, 48000 }, [quad_wav] = { 4, 48000, 48000 } }
audio.file_info = function(path)
  local f = file_infos[path]
  if f then return f[1], f[2], f[3] end
  return 0, 0, 0
end
local monitor = {}
audio.level_monitor = function(v) table.insert(monitor, v) end
norns.state.mix.monitor = -6
local menu_mode = false
norns.menu = { status = function() return menu_mode end }
local chosen_file
package.preload['fileselect'] = function() return { enter = function(_, callback) callback(chosen_file) end } end
local script_state = { data = norns.state.data, shortname = norns.state.shortname }
local Console = require 'fx/lib/host/console'
local Player = require 'fx/lib/host/player'

local function host_start()
  engine_calls = {}
  start_script(function()
    norns.state.data = tmp .. "/data/fx/"
    norns.state.shortname = "fx"
    os.execute("mkdir -p " .. norns.state.data)
    -- one of the LEVELS params norns adds for every script
    params:add_control("engine_level", "engine", controlspec.new(-math.huge, 6, 'db', 0, 0, "dB"))
    dofile(pwd .. "/fx.lua")
    init()
  end)
end
local function host_stop()
  cleanup()
  stop_script()
end

page.deinit() -- the menu's page is closed
core.settings.persist = false
host_start()
check("the host script turns the input up at its first start", params:get("fx_input_level") == 1
  and has("/fx/input", "level 1"))
check("mutes the dry monitor and starts the meters", monitor[#monitor] == 0 and has("/fx/meter", "1"))
check("and sets up the player", engine_called("level", 1) and engine_called("loop", 1) and not engine_called("open"))
local drew = true
for _ = 1, 3 do
  drew = drew and pcall(redraw)
  enc(1, 1)
end
enc(1, 1)
drew = drew and pcall(redraw)
check("its five pages draw", drew)

-- MIX
for _ = 1, 4 do enc(1, -1) end
Console.select("in")
enc(3, -20)
check("E3 sets a strip's level", near(params:get("fx_input_level"), 0.8))
key(3, 1)
check("K3 mutes it", params:get("fx_input_level") == 0 and Console.is_muted("fx_input_level") and pcall(redraw))
check("and shows it in its mute param", params:get("fxh_mute_in") == 1)
key(3, 1)
check("and unmutes it to where it was", near(params:get("fx_input_level"), 0.8) and params:get("fxh_mute_in") == 0)
params:set("fxh_mute_in", 1)
check("the mute param mutes too, for MIDI maps", params:get("fx_input_level") == 0 and Console.is_muted("fx_input_level"))
params:set("fxh_mute_in", 0)
check("and unmutes", near(params:get("fx_input_level"), 0.8) and not Console.is_muted("fx_input_level"))
key(3, 1)
enc(3, 1)
check("turning a muted fader takes it from the bottom", near(params:get("fx_input_level"), 0.01)
  and not Console.is_muted("fx_input_level") and params:get("fxh_mute_in") == 0)
params:set("fx_input_level", 0.5)
Console.select("send a")
key(2, 1)
check("K2 on a send switches its tap", params:get("fx_send_a_tap") == 2)
Console.select("ret a")
key(2, 1)
check("and on a return where it returns", params:get("fx_send_a_dest") == 1)
Console.select("out")
key(2, 1)
check("K2 on out brings the dry monitor back at its LEVELS value",
  params:get("fxh_dry_monitor") == 2 and near(monitor[#monitor], util.dbamp(-6)))
key(2, 1)
enc(3, -3)
check("and out is LEVELS > engine", near(params:get("engine_level"), -1.5) or params:get("engine_level") < 0)

-- RACK: the same page as in the menu
enc(1, 1)
local before = core.rack.insert[1] -- echo, from the default scene
key(1, 1)
enc(3, 1)
key(1, 0)
local loaded = core.rack.insert[1]
check("the RACK page loads effects as the menu page does",
  loaded and loaded ~= before and has("/fx/slot", "insert 1 " .. loaded))

-- FILE
enc(1, 1)
key(2, 1)
check("with no file K2 does nothing", not engine_called("play"))
params:set("fxh_play", 1)
check("nor does the play param, which goes back off", not engine_called("play") and params:get("fxh_play") == 0)
-- a browser that stays open until closed, as the real one does
local close_browser
package.loaded['fileselect'] = { enter = function(_, callback) close_browser = callback end }
local clears = 0
screen.clear = function() clears = clears + 1 end
key(3, 1)
for _, co in ipairs(clocks) do
  if coroutine.status(co) == "suspended" then coroutine.resume(co) end
end
redraw()
check("while the file browser is open the script does not draw over it", Player.choosing and clears == 0)
close_browser("cancel")
for _, co in ipairs(clocks) do
  if coroutine.status(co) == "suspended" then coroutine.resume(co) end
end
check("and draws again once it closes", not Player.choosing and clears == 1)
screen.clear = nil
package.loaded['fileselect'] = nil
chosen_file = quad_wav
key(3, 1)
check("a file of four channels is refused", not engine_called("open") and Player.path == nil)
chosen_file = loop_wav
key(3, 1)
check("K3 opens a chosen file and puts it in the file param",
  engine_called("open", loop_wav) and params:get("fxh_file") == loop_wav and Player.duration == 10)
key(2, 1)
check("K2 plays it", engine_called("play", 0) and Player.playing and params:get("fxh_play") == 1)
now_s = now_s + 12
check("the position wraps when it loops", near(Player.position(), 2))
key(2, 1)
check("K2 stops it where it is", engine_called("stop") and not Player.playing and near(Player.at, 2)
  and params:get("fxh_play") == 0)
enc(2, 1)
check("E2 seeks", near(Player.at, 3))
key(1, 1) key(2, 1) key(1, 0)
check("K1 + K2 turns loop off", params:get("fxh_loop") == 1 and engine_called("loop", 0) and not Player.playing)
key(1, 1) key(2, 1)
check("and on again", params:get("fxh_loop") == 2 and pcall(redraw))
key(1, 0)
params:set("fxh_loop", 1)
params:set("fxh_play", 1)
check("the play param plays from where it was", Player.playing and engine_called("play", 3))
now_s = now_s + 8
check("without loop it stops at the end and goes back to the start",
  near(Player.position(), 0) and not Player.playing and params:get("fxh_play") == 0)
enc(3, -10)
check("E3 sets the file level", near(params:get("fxh_level"), 0.9) and engine_called("level", params:get("fxh_level")))
enc(1, -1) enc(1, -1) -- MIX
Console.select("file")
key(2, 1)
check("K2 on the file strip plays the file", Player.playing)
now_s = now_s + 11
for _, co in ipairs(clocks) do
  if coroutine.status(co) == "suspended" then coroutine.resume(co) end
end
check("the end of the file is noticed on any page", not Player.playing and pcall(redraw))
params:set("fxh_loop", 2)
Console.select("out")
key(3, 1)
check("K3 on out mutes the engine level", params:get("engine_level") == -math.huge)

sent = {}
cleanup()
check("at the end the meters stop and the monitor is back",
  has("/fx/meter", "0") and near(monitor[#monitor], util.dbamp(-6)))
check("with mutes undone first: out is the global engine level", params:get("engine_level") > -math.huge
  and not Console.is_muted("engine_level"))
stop_script()
check("and the state is saved", util.file_exists(tmp .. "/data/fx/last.pset"))
local saved = io.open(tmp .. "/data/fx/last.pset"):read("a")
check("with the script's ids prefixed, and without play or mutes",
  saved:find('"fxh_level"', 1, true) and not saved:find('fxh_play', 1, true) and not saved:find("fxh_mute_", 1, true))
host_start()
local opens = 0
for _, c in ipairs(engine_calls) do if c[1] == "open" then opens = opens + 1 end end
check("the saved file is opened once at start", opens == 1)
check("the next start reads it back, without turning the input up again",
  near(params:get("fx_input_level"), 0.5) and engine_called("open", loop_wav) and core.rack.insert[1] == loaded
  and near(params:get("fxh_level"), 0.9))
local function fx_values_at(path)
  local text, count = io.open(path):read("a"), 0
  for _, id in ipairs(core.ids) do
    if text:find('"' .. id .. '":', 1, true) then count = count + 1 end
  end
  return count
end
check("with keep rack off, a PSET holds the whole console", fx_values_at(tmp .. "/data/fx/last.pset") > 0)

-- keep rack on: PSETs leave the rack out, and last.fxs brings it back
core.set_persist(true)
params:set("fx_input_level", 0.3)
params:set("fx_send_a_level", 0.4)
cleanup()
check("with keep rack on the state PSET holds only the script's own params",
  fx_values_at(tmp .. "/data/fx/last.pset") == 0
  and io.open(tmp .. "/data/fx/last.pset"):read("a"):find('"fxh_level"', 1, true) ~= nil)
check("and the rack is saved as a scene outside the scene list", util.file_exists(tmp .. "/data/fx/last.fxs")
  and not tab.contains(presets.scenes(), "last"))
-- as after a restart: nothing is running
core.settings.persist = false
stop_script()
core.settings.persist = true
host_start()
check("after a restart with keep rack on the rack and its levels come back",
  core.rack.insert[1] == loaded and near(params:get("fx_input_level"), 0.3)
  and near(params:get("fx_send_a_level"), 0.4) and has("/fx/send", "a level 0.4"))
check("with the script's own params from its PSET", near(params:get("fxh_level"), 0.9))
host_stop()

-- a rack that is running wins over the saved one
start_script(script_init)
params:set("fx_input_level", 0.6)
stop_script()
host_start()
check("starting with a live rack leaves it alone", near(params:get("fx_input_level"), 0.6)
  and core.rack.insert[1] == loaded and not has("/fx/input", "level 0.3"))
host_stop()

-- keep rack off again: last.pset brings the console back, last.fxs is not read
core.set_persist(false)
start_script(script_init)
stop_script()
host_start()
params:set("fx_input_level", 0.2)
local kept = core.rack.insert[1]
cleanup()
-- a saved scene that says otherwise
local f = io.open(tmp .. "/data/fx/last.fxs", "w") f:write('"fx_input_level": 0.7\n') f:close()
stop_script()
host_start()
check("with keep rack off the console comes from its PSET, not the saved scene",
  near(params:get("fx_input_level"), 0.2) and kept ~= nil and core.rack.insert[1] == kept)
host_stop()

-- TAPE
local Tape = require 'fx/lib/host/tape'
local TapeView = require 'fx/lib/host/tape_view'
local tapes = _path.audio .. "fx/tapes/"
local function from_sc(event, ...) osc.event("/fx/tape/" .. event, { ... }) end
local function run_clocks()
  for _, co in ipairs(clocks) do
    if coroutine.status(co) == "suspended" then coroutine.resume(co) end
  end
end
local function tap(n) key(n, 1) key(n, 0) end
local picked, offered
package.preload['listselect'] = function()
  return { enter = function(entries, callback) offered = entries callback(picked) end }
end
-- open the tape menu and choose a row by how it begins
local function menu(row)
  if Tape.name then enc(3, -1) for _ = 1, 6 do enc(3, -1) end end
  tap(3)
  local opened = TapeView.deck.in_menu()
  local order = { "load", "new", "length", "machine", "wear", "calibrate", "grid", "mode", "speed", "reverse", "starts", "level", "hear", "loop in", "loop out", "track", "copy", "liftall", "merge", "erase", "savemix", "rename", "delete" }
  for _ = 1, 23 do enc(2, -1) end
  for _, name in ipairs(order) do
    if name == row then break end
    enc(2, 1)
  end
  return opened
end
local function spans(i)
  local out = {}
  for _, s in ipairs(Tape.spans[i]) do table.insert(out, string.format("%g-%g", s[1], s[2])) end
  return table.concat(out, " ")
end

host_start()
for _ = 1, 3 do enc(1, 1) end
params:set("fxh_tape_rec", 1)
check("with no tape the record param goes back off", not engine_called("tape_rec") and params:get("fxh_tape_rec") == 0)
check("a new tape is 3 minutes long unless chosen otherwise", params:string("fxh_tape_new_length") == "3 min")
params:set("fxh_tape_new_length", 1)
Tape.create("short", 30)
check("a tape can be as short as 30 seconds", Tape.length == 30 and pcall(redraw))
Tape.delete()
from_sc("ready", 0, tapes .. "short/")
params:set("fxh_tape_new_length", 2)
engine_calls = {}
tap(2)
check("with no tape any key opens the menu", TapeView.deck.in_menu() and pcall(redraw))
tap(2)
check("and K2 closes it", not TapeView.deck.in_menu())
typed = "default"
menu("new") tap(3)
check("the name offered for a new tape works", Tape.name == "tape 1" and util.file_exists(tapes .. "tape 1/tape.lua")
  and not util.file_exists(tapes .. "tape"))
Tape.delete()
from_sc("ready", 0, tapes .. "tape 1/")
check("and it can be deleted again", not util.file_exists(tapes .. "tape 1"))
typed = "../one/"
check("the menu makes a new tape", menu("new"))
tap(3)
check("in a directory of its own, its name made safe", Tape.name == "one" and not TapeView.deck.in_menu()
  and util.file_exists(tapes .. "one/tape.lua") and engine_called("tape_open", tapes .. "one/") and Tape.length == 60)
tap(2)
check("it does not play before SC has loaded it", not engine_called("tape_play"))
from_sc("ready", 1, tapes .. "other/")
check("nor when another tape is ready", not Tape.ready)
from_sc("ready", 1, tapes .. "one/")
check("once ready its loop is sent", Tape.ready and engine_called("tape_loop", 0))
tap(2)
from_sc("playing", 1)
from_sc("pos", 12.5, 0.5, 0, 0, 0)
check("K2 plays it, and SC reports the position", engine_called("tape_play", 0) and Tape.playing
  and Tape.at == 12.5 and Tape.level[1] == 0.5 and params:get("fxh_tape_play") == 1)
run_clocks()
check("a short K2 does not go back to the start", Tape.at == 12.5)
for _ = 1, 5 do enc(3, 1) end
check("E3 chooses the tracks to record", params:string("fxh_tape_target") == "3+4" and engine_called("tape_arm", 3))
tap(3)
check("K3 records, a pair panned as recorded", engine_called("tape_rec", 1)
  and params:get("fxh_tape_pan_3") == -1 and params:get("fxh_tape_pan_4") == 1)
from_sc("recording", 1, 12.5)
enc(2, 1)
check("a take is not cut by turning the position", Tape.at == 12.5)
from_sc("pos", 14, 0, 0, 0, 0)
check("the lanes show the take as it grows", spans(3) == "12.5-14" and spans(4) == "12.5-14" and spans(1) == "" and pcall(redraw))
tap(3)
check("K3 again ends the take", engine_called("tape_rec", 0))
from_sc("recording", 0)
from_sc("pos", 15, 0, 0, 0, 0)
check("and the part with it", spans(3) == "12.5-14")
from_sc("punched", 14.05)
check("which ends where SC stopped writing", spans(3) == "12.5-14.05" and spans(4) == "12.5-14.05")
from_sc("punched", 20)
check("once", spans(3) == "12.5-14.05")
Tape.spans[3], Tape.spans[4] = { { 12.5, 14 } }, { { 12.5, 14 } }
key(1, 1) key(3, 1)
check("nothing to undo until SC has saved a take", not engine_called("tape_undo"))
from_sc("undo", 1)
key(3, 1)
check("K1 + K3 undoes it, on the lanes too", engine_called("tape_undo") and spans(3) == "")
key(3, 1)
check("and again redoes it", spans(3) == "12.5-14")

-- K3 records again after the menu, whatever it was opened for
key(1, 0)
menu("load")
tap(2)
engine_calls = {}
tap(3)
check("after the menu K3 records", engine_called("tape_rec", 1) and not TapeView.deck.in_menu())

-- a take that waits for a signal
from_sc("playing", 0)
menu("starts") enc(3, 1) enc(2, 1) enc(3, 10) tap(3) tap(2)
check("the menu sets a take to wait for a signal, and its level", params:string("fxh_tape_start") == "on signal"
  and near(params:get("fxh_tape_threshold"), -30))
engine_calls = {}
tap(3)
check("K3 then arms it", engine_calls[#engine_calls][1] == "tape_rec" and near(engine_calls[#engine_calls][4], util.dbamp(-30)))
from_sc("waiting", 1)
check("which shows, with nothing recorded yet", Tape.waiting and not Tape.recording and params:get("fxh_tape_rec") == 1
  and pcall(redraw))
engine_calls = {}
tap(3)
check("K3 again calls it off", engine_called("tape_rec", 0))
from_sc("waiting", 0)
tap(3)
from_sc("waiting", 1) from_sc("playing", 1) from_sc("waiting", 0) from_sc("recording", 1, 15)
check("the signal starts the take", Tape.recording and not Tape.waiting and params:get("fxh_tape_rec") == 1)
-- K2 after a take
local spans_before = { table.unpack(Tape.spans) }
from_sc("pos", 17, 0, 0, 0, 0)
engine_calls = {}
tap(2)
from_sc("recording", 0) from_sc("playing", 0) from_sc("punched", 17.1)
check("K2 ends a take and goes back to where it began", engine_called("tape_stop") and Tape.at == 15 and spans(1) == "15-17.1")
engine_calls = {}
tap(2)
check("so that K2 plays it", engine_called("tape_play", 15))
from_sc("playing", 1) from_sc("pos", 16, 0, 0, 0, 0)
tap(2) from_sc("playing", 0)
check("after which K2 stops where the tape is", Tape.at == 16)
tap(2) from_sc("playing", 1) from_sc("recording", 1, 16) from_sc("pos", 18, 0, 0, 0, 0)
from_sc("recording", 0) from_sc("pos", 19, 0, 0, 0, 0)
tap(2) from_sc("playing", 0)
check("a take that K3 has ended counts too", Tape.at == 16)
tap(2) from_sc("playing", 1) from_sc("recording", 1, 16) from_sc("recording", 0) from_sc("pos", 18, 0, 0, 0, 0)
Tape.locate(20)
coroutine.resume(clocks[#clocks]) -- the encoder has rested
from_sc("pos", 20, 0, 0, 0, 0)
tap(2) from_sc("playing", 0)
check("but not once the tape has been moved", Tape.at == 20)
from_sc("playing", 1) from_sc("recording", 1, 16) from_sc("recording", 0)
from_sc("playing", 0) from_sc("pos", 0, 0, 0, 0, 0)
check("nor when the tape ran to its end", Tape.at == 0)
Tape.spans = spans_before
from_sc("playing", 1)
params:set("fxh_tape_start", 1)

-- the input level
from_sc("input", 0.5, 0.25, 0.375)
from_sc("playing", 0)
params:set("fxh_tape_target", 1)
check("a chosen track shows its input while the tape is stopped", Tape.meter(1) == 0.375 and Tape.meter(2) == 0 and pcall(redraw))
params:set("fxh_tape_target", 5)
check("a pair the two sides", Tape.meter(1) == 0.5 and Tape.meter(2) == 0.25 and pcall(redraw))
from_sc("playing", 1)
from_sc("pos", 15, 0.1, 0.2, 0, 0)
check("playing, a track shows what it plays", Tape.meter(1) == 0.1 and Tape.meter(2) == 0.2)
params:set("fxh_tape_target", 6)
key(1, 1)

-- loop points
enc(2, 1) enc(3, -1)
check("K1 + E2 and E3 move the loop points", near(params:get("fxh_tape_loop_start"), 0.1)
  and near(params:get("fxh_tape_loop_end"), 59.9) and pcall(redraw))
tap(2)
check("K1 + K2 turns the loop on", params:get("fxh_tape_loop") == 2 and engine_called("tape_loop", 1))
key(1, 0)
params:set("fxh_tape_loop_start", 0) params:set("fxh_tape_loop_end", 20)
Tape.at = 30
params:set("fxh_tape_target", 1)
menu("loop in") tap(3)
check("a loop start past the loop's end takes the rest of the tape", near(params:get("fxh_tape_loop_start"), 30)
  and near(params:get("fxh_tape_loop_end"), 60))
Tape.at = 40
menu("loop out") tap(3)
check("the loop ends at the head", near(params:get("fxh_tape_loop_end"), 40) and near(params:get("fxh_tape_loop_start"), 30))
params:set("fxh_tape_target", 1)
from_sc("recording", 1, 38)
from_sc("pos", 39.5, 0, 0, 0, 0)
from_sc("pos", 31, 0, 0, 0, 0)
check("a take round the loop is drawn in two parts", spans(1) == "30-31 38-40")
from_sc("pos", 38.5, 0, 0, 0, 0)
check("that meet again", spans(1) == "30-40")
from_sc("recording", 0)
from_sc("undo", 1)
menu("erase") tap(3)
check("the menu erases the track that was chosen before E3 went to the tape", engine_called("tape_erase", 1) and spans(1) == "" and spans(3) == "12.5-14"
  and params:get("fxh_tape_target") == 1)
from_sc("undo", 1)
Tape.undo()
check("which undo brings back", spans(1) == "30-40")
-- lift and drop
from_sc("busy", 0)
from_sc("playing", 0)
params:set("fxh_tape_target", 1)
params:set("fxh_tape_loop", 1)
for _ = 1, 8 do enc(3, 1) end
check("E3 past the last pair is for editing, the track still chosen", params:get("fxh_tape_target") == 1 and pcall(redraw))
Tape.at = 5
engine_calls = {}
tap(2)
check("with nothing under the head there is nothing to lift", not engine_called("tape_lift") and Tape.note ~= nil)
tap(3)
check("nor to drop yet", not engine_called("tape_drop") and Tape.note == "nothing lifted yet")
Tape.at = 35
tap(2)
check("K2 lifts the part under the head", engine_called("tape_lift", 1) and near(engine_calls[1][4], 30) and near(engine_calls[1][5], 40)
  and spans(1) == "" and near(Tape.clip.length, 10))
tap(3)
check("not dropped while SC still works", not engine_called("tape_drop"))
from_sc("busy", 0) from_sc("undo", 1)
Tape.at = 5
tap(3)
from_sc("busy", 0) from_sc("undo", 1)
check("K3 drops it at the head, which moves to its end", engine_called("tape_drop", 1) and spans(1) == "5-15"
  and near(Tape.at, 15) and pcall(redraw))
tap(3)
from_sc("busy", 0) from_sc("undo", 1)
check("and again repeats it, as a take of its own", spans(1) == "5-15 15-25")
key(1, 1) tap(3) key(1, 0)
check("undo takes back one drop", spans(1) == "5-15")
params:set("fxh_tape_loop_start", 8) params:set("fxh_tape_loop_end", 10) params:set("fxh_tape_loop", 2)
tap(2)
from_sc("busy", 0) from_sc("undo", 1)
check("with the loop on, the loop is lifted", spans(1) == "5-8 10-15" and near(Tape.clip.length, 2))
params:set("fxh_tape_target", 5)
Tape.at = 59
Tape.drop()
from_sc("busy", 0) from_sc("undo", 1)
check("a single clip fills a pair, up to the end of the tape", spans(2) == "59-60" and spans(1) == "5-8 10-15 59-60")
Tape.at = 9
Tape.lift(true)
from_sc("busy", 0)
check("a copy leaves the tape alone", #Tape.clip.spans == 2 and spans(2) == "59-60")
params:set("fxh_tape_target", 1)
Tape.drop()
check("a stereo clip needs a pair", Tape.note:find("stereo") ~= nil)

-- slide, split and join, on the same step of E3
local function hold(f) key(1, 1) f() key(1, 0) end
local function done() from_sc("busy", 0) from_sc("undo", 1) end
params:set("fxh_tape_loop", 1)
Tape.spans = { { { 10, 20 }, { 30, 40 } }, { { 12, 22 } }, {}, {} }
Tape.at = 15
engine_calls = {}
hold(function() tap(2) end)
check("K1 + K2 splits the take under the head", spans(1) == "10-15 15-20 30-40" and Tape.note == "split" and pcall(redraw))
check("and only there: nothing is sent, the loop stays off", #engine_calls == 0 and params:get("fxh_tape_loop") == 1)
check("the head on a split lifts what follows", near(select(1, Tape.selection()), 15) and near(select(2, Tape.selection()), 20))
check("the split is kept with the tape", #tab.load(_path.audio .. "fx/tapes/" .. Tape.name .. "/tape.lua").spans[1] == 3)
hold(function() tap(2) end)
check("again on the split joins", spans(1) == "10-20 30-40" and Tape.note == "joined")
Tape.at = 25
hold(function() tap(2) end)
check("so do two takes with the head between them", spans(1) == "10-40")
Tape.at = 50
hold(function() tap(2) end)
check("with nothing around there is nothing to do", spans(1) == "10-40" and Tape.note:find("nothing") ~= nil)
params:set("fxh_tape_grid", 1)

Tape.spans[1] = { { 10, 15 }, { 15, 20 }, { 30, 40 } }
Tape.at = 16
key(1, 1)
enc(2, 1) enc(2, 5)
check("K1 + E2 slides a take, at first only to look at", near(Tape.sliding.by, 0.51) and near(Tape.at, 16.51) and #engine_calls == 0
  and spans(1) == "10-15 15-20 30-40" and pcall(redraw))
key(1, 0)
check("letting go of K1 puts it down", engine_called("tape_slide", 1) and near(engine_calls[1][4], 15) and near(engine_calls[1][5], 20)
  and near(engine_calls[1][6], 15.51) and spans(1) == "10-15 15.51-20.51 30-40" and not Tape.sliding)
done()
hold(function() tap(3) end)
check("undo puts it back", spans(1) == "10-15 15-20 30-40")
hold(function() for _ = 1, 30 do enc(2, 9) end end) done()
check("it stops at the next take", spans(1) == "10-15 25-30 30-40")
Tape.at = 27
hold(function() for _ = 1, 60 do enc(2, -9) end end) done()
check("and at the one before", spans(1) == "10-15 15-20 30-40")
engine_calls = {}
hold(function() enc(2, 1) enc(2, -1) end)
check("back where it was, nothing is written", not engine_called("tape_slide"))
params:set("fxh_tape_target", 5)
Tape.at = 13
hold(function() enc(2, 9) end) done()
check("a pair slides with all that overlaps on it", spans(1) == "10.9-15.9 15.9-20.9 30-40" and spans(2) == "12.9-22.9")
params:set("fxh_tape_grid", 3) params:set("fxh_tape_tempo", 60)
params:set("fxh_tape_target", 1)
Tape.spans[1] = { { 10.2, 14 } }
Tape.at = 11
hold(function() enc(2, 1) end) done()
check("with a grid its start goes from line to line", spans(1) == "11-14.8")
params:set("fxh_tape_grid", 1) params:set("fxh_tape_tempo", 90)

-- the loop moves along
params:set("fxh_tape_loop_start", 10) params:set("fxh_tape_loop_end", 14)
Tape.at = 11
hold(function() enc(3, 1) end)
check("K1 + E3 moves the loop on by its length, and the head with it", near(params:get("fxh_tape_loop_start"), 14)
  and near(params:get("fxh_tape_loop_end"), 18) and near(Tape.at, 15))
hold(function() for _ = 1, 9 do enc(3, -1) end end)
check("not off the tape", near(params:get("fxh_tape_loop_start"), 2) and near(params:get("fxh_tape_loop_end"), 6))

-- all tracks, and merged
Tape.spans = { { { 10, 14 } }, { { 12, 16 } }, {}, { { 30, 31 } } }
Tape.at = 13
engine_calls = {}
Tape.lift(false, true)
check("lift all takes what is under the head on every track", engine_called("tape_lift", -1) and near(Tape.clip.length, 6)
  and spans(1) == "" and spans(2) == "" and spans(4) == "30-31")
done()
Tape.at = 40
tap(3) done()
check("K3 puts all of it back on all tracks", spans(1) == "40-44" and spans(2) == "42-46" and spans(4) == "30-31" and pcall(redraw))
params:set("fxh_tape_target", 4)
Tape.at = 50
engine_calls = {}
Tape.drop(true) done()
check("merge drop puts it on the chosen track", engine_calls[1][1] == "tape_drop" and engine_calls[1][2] == 4 and engine_calls[1][5] == 1
  and spans(4) == "30-31 50-56" and spans(1) == "40-44")
params:set("fxh_tape_target", 1)

-- E3 in editing goes round the tracks
now_s = now_s + 5
params:set("fxh_tape_target", 1)
enc(3, 1)
check("E3 to the right in editing takes the next track", params:get("fxh_tape_target") == 2 and pcall(redraw))
for _ = 1, 5 do enc(3, 1) end
check("and after the last pair the first again", params:get("fxh_tape_target") == 1)
enc(3, 1) enc(3, 1)
now_s = now_s + 5
enc(3, -1)
check("to the left it leaves, with that track", params:get("fxh_tape_target") == 3)
for _ = 1, 9 do enc(3, 1) now_s = now_s + 0.05 end
engine_calls = {}
Tape.spans[3], Tape.at = { { 5, 9 } }, 6
tap(2)
check("a quick turn into editing keeps the track it came from", params:get("fxh_tape_target") == 3 and engine_called("tape_lift", 3))
from_sc("busy", 0)
now_s = now_s + 5
for _ = 1, 4 do enc(3, 1) end
check("back on the first", params:get("fxh_tape_target") == 1)

-- moved by hand, the tape is heard
engine_calls = {}
Tape.at = 6
enc(2, 1)
check("E2 on a stopped tape is heard", engine_called("tape_scrub", 6) and near(engine_calls[1][3], 6.25))
from_sc("playing", 1) engine_calls = {} enc(2, 1)
check("not while it plays", not engine_called("tape_scrub"))
from_sc("playing", 0) params:set("fxh_tape_scrub", 1) enc(2, 1)
check("nor when that is off", not engine_called("tape_scrub") and near(Tape.at, 6.75))
params:set("fxh_tape_scrub", 2)

-- MIDI buttons: what norns does with a mapped controller, down and up
local function press(id) params:delta("fxh_tape_" .. id, 1) params:delta("fxh_tape_" .. id, 0) end
do
  local first, buttons = params.lookup["fxh_tape_buttons"], {}
  local group = params.params[first]
  local fits = true
  for i = first + 1, first + group.n do
    local p = params.params[i]
    buttons[p.id] = true
    fits = fits and p.t == params.tBINARY and p.save == false
  end
  check("the buttons are all mappable, not in PSETs, and in one group", fits and buttons.fxh_tape_play and buttons.fxh_tape_save_mix
    and (params.params[first + group.n + 1] == nil or not tostring(params.params[first + group.n + 1].id):find("^fxh_tape")))
  local tape = params.params[params.lookup["fxh_tape"]]
  check("and the tape's own group ends where they begin", params.lookup["fxh_tape"] + tape.n + 1 == first)
end
Tape.spans = { { { 10, 20 } }, { { 12, 22 } }, {}, {} }
Tape.at = 15
engine_calls = {}
params:bang()
check("a bang of all params presses none", spans(1) == "10-20" and Tape.at == 15 and not engine_called("tape_lift") and not engine_called("tape_undo"))
press("pick_5")
check("a button chooses the track, and it stays", params:string("fxh_tape_target") == "1+2")
engine_calls = {}
press("lift")
check("lift, once for a press and its release", #engine_calls == 1 and engine_called("tape_lift", 1) and spans(1) == "" and spans(2) == "")
done()
press("pick_4")
engine_calls = {}
press("drop")
check("drop does not merge", not engine_called("tape_drop") and Tape.note:find("stereo") ~= nil)
press("merge")
check("merge drop does", engine_called("tape_drop", 4) and engine_calls[1][5] == 1)
done()
press("undo") done()
check("undo", spans(4) == "")
press("pick_1") Tape.at = 40
press("lift_all")
check("lift all finds nothing there", Tape.note:find("no recording") ~= nil)
Tape.spans[1], Tape.at = { { 10, 20 } }, 15
press("split")
check("split, and again to join", spans(1) == "10-15 15-20")
press("split")
check("which joins", spans(1) == "10-20")
engine_calls = {}
press("slide_next") press("slide_next")
check("slide waits for the presses to stop", near(Tape.sliding.by, 0.02) and #engine_calls == 0)
run_clocks()
check("and then puts the take down once", #engine_calls == 1 and engine_called("tape_slide", 1) and spans(1) == "10.02-20.02" and not Tape.sliding)
done()
press("slide_prev") press("rewind")
check("another button puts it down first", not Tape.sliding and spans(1) == "10.01-20.01" and Tape.at == 0)
done()
press("last")
check("to the end of the last take", near(Tape.at, 20.01))
press("prev")
check("without a grid a jump is a second", near(Tape.at, 19.01))
params:set("fxh_tape_tempo", 60) params:set("fxh_tape_grid", 3)
press("next")
check("with one it goes to the next line", near(Tape.at, 20))
press("prev") press("prev")
check("and back from line to line", near(Tape.at, 18))
from_sc("playing", 1) Tape.at = 18.1
press("prev")
check("also just after a line while it plays", near(Tape.at, 17))
run_clocks()
from_sc("playing", 0)
params:set("fxh_tape_grid", 1) params:set("fxh_tape_tempo", 90)
params:set("fxh_tape_loop", 1)
press("loop_flip")
check("the loop stays on when the button is let go", params:get("fxh_tape_loop") == 2)
Tape.at = 10 press("loop_in") Tape.at = 12 press("loop_out") press("loop_next")
check("loop points at the head, and the loop moved on", near(params:get("fxh_tape_loop_start"), 12) and near(params:get("fxh_tape_loop_end"), 14))
press("loop_prev") press("loop_flip")
check("and back, and off", near(params:get("fxh_tape_loop_start"), 10) and params:get("fxh_tape_loop") == 1)
press("turn")
check("a button turns the tape round", params:get("fxh_tape_reverse") == 2 and engine_called("tape_speed", -1))
press("turn")
Tape.spans[1], Tape.at = { { 10, 20 } }, 15
engine_calls = {}
press("copy")
check("copy leaves the take", engine_called("tape_lift", 1) and spans(1) == "10-20")
done()
press("erase")
check("erase", engine_called("tape_erase", 1) and spans(1) == "")
done()
from_sc("recording", 1, 3)
engine_calls = {}
for _, id in ipairs({ "lift", "drop", "merge", "lift_all", "split", "slide_next", "undo", "erase", "save_mix", "rewind", "last", "prev", "next", "loop_next" }) do press(id) end
check("none of them gets in the way of a take", #engine_calls == 0 and Tape.recording and not Tape.sliding)
from_sc("recording", 0) from_sc("playing", 0)
Tape.spans = { { { 5, 9 } }, {}, {}, {} }
engine_calls = {}
press("save_mix")
check("a button saves the mix", engine_called("tape_mix") and Tape.mixing)
from_sc("mixing", 1) from_sc("playing", 1)
engine_calls = {}
press("play")
check("and play / stop calls it off, as K2 does", engine_called("tape_mix", "") and not engine_called("tape_stop"))
from_sc("playing", 0) from_sc("mixing", 0)
run_clocks()

-- the mix as a file
Tape.spans = { { { 5, 9 } }, { { 12, 16 } }, { { 1, 2 } }, { { 3, 20 } } }
params:set("fxh_tape_mute_3", 1) params:set("fxh_tape_return_4", 1)
engine_calls = {}
Tape.save_mix_file()
local mix_path = _path.audio .. "fx/mixes/" .. Tape.name .. " 1.wav"
check("a mix goes from the first take that is heard to the end of the last", engine_called("tape_mix", mix_path)
  and near(engine_calls[1][3], 5) and near(engine_calls[1][4], 16) and Tape.mixing)
from_sc("mixing", 1) from_sc("playing", 1)
engine_calls = {}
Tape.record(true) Tape.locate(3) Tape.lift() Tape.undo() params:set("fxh_tape_speed", 50) params:set("fxh_tape_loop", 2)
check("nothing gets in its way", #engine_calls == 0 and Tape.note ~= nil and pcall(redraw))
from_sc("playing", 0) from_sc("mixed", mix_path) from_sc("mixing", 0)
check("it says what it is called, and catches up", Tape.note == "saved " .. Tape.name .. " 1.wav" and engine_called("tape_speed", 0.5) and engine_called("tape_loop"))
params:set("fxh_tape_speed", 100)
os.execute('touch "' .. mix_path .. '"')
engine_calls = {}
Tape.save_mix_file()
check("the next one has a name of its own, and with the loop on it is the loop", engine_called("tape_mix", (mix_path:gsub("1%.wav", "2.wav")))
  and near(engine_calls[1][3], params:get("fxh_tape_loop_start")) and near(engine_calls[1][4], params:get("fxh_tape_loop_end")))
from_sc("mixing", 1) from_sc("playing", 1)
now_s = now_s + 5
enc(3, -1)
engine_calls = {}
tap(2)
check("K2 calls it off", engine_called("tape_mix", ""))
from_sc("playing", 0) from_sc("mixing", 0)
now_s = now_s + 5
for _ = 1, 8 do enc(3, 1) end
Tape.spans = {}
for i = 1, 4 do Tape.spans[i] = {} end
params:set("fxh_tape_loop", 1)
Tape.save_mix_file()
check("a blank tape has no mix", not Tape.mixing and Tape.note:find("nothing") ~= nil)
params:set("fxh_tape_mute_3", 0) params:set("fxh_tape_return_4", 3)
Tape.spans = { {}, {}, {}, { { 50, 56 } } }
Tape.note = nil

-- K2 held
now_s = now_s + 5
enc(3, -1)
clocks = {}
Tape.at = 0
key(2, 1) from_sc("playing", 1)
engine_calls = {}
run_clocks() run_clocks()
check("held at the start of the tape K2 goes to the end of the last take", engine_called("tape_stop"))
from_sc("playing", 0) key(2, 0)
check("and stays there", near(Tape.at, 56))
key(2, 1) from_sc("playing", 1)
run_clocks() run_clocks() key(2, 0)
check("held anywhere else it goes to the start", near(Tape.at, 0))
from_sc("playing", 0)
now_s = now_s + 5
for _ = 1, 8 do enc(3, 1) end

-- takes that follow each other stay apart
Tape.spans[1] = { { 10, 20 } }
from_sc("playing", 1) from_sc("recording", 1, 20) from_sc("pos", 22, 0, 0, 0, 0) from_sc("pos", 24, 0, 0, 0, 0)
from_sc("recording", 0) from_sc("punched", 24.1)
check("a take right after another is one of its own", spans(1) == "10-20 20-24.1")
from_sc("recording", 1, 19) from_sc("pos", 21, 0, 0, 0, 0) from_sc("recording", 0) from_sc("punched", 21)
check("one over both joins them", spans(1) == "10-24.1")
from_sc("playing", 0)

-- as before for what follows
Tape.spans = { { { 30, 40 } }, {}, {}, {} }
params:set("fxh_tape_loop_start", 30) params:set("fxh_tape_loop_end", 40)
for _ = 1, 2 do enc(3, -1) end

from_sc("playing", 1)
check("takes add unless told otherwise", params:string("fxh_tape_mode") == "add")
params:set("fxh_tape_mode", 1)
menu("mode") enc(3, 1)
check("E3 changes an option in the menu", params:string("fxh_tape_mode") == "add" and TapeView.deck.in_menu() and pcall(redraw))
tap(3)
check("and so does K3", params:string("fxh_tape_mode") == "replace")
tap(2)
key(2, 1)
run_clocks()
key(2, 0)
check("K2 held goes back to the start", Tape.at == 0)
run_clocks()
from_sc("playing", 0)
check("the play param follows SC when the tape stops", params:get("fxh_tape_play") == 0)

-- speed
engine_calls = {}
Tape.at = 20
from_sc("undo", 0)
key(1, 1)
enc(1, 1)
check("K1 + E1 turns the speed, not the page", params:get("fxh_tape_speed") == 101 and engine_called("tape_speed", 1.01))
enc(1, -3)
check("which stops at normal on the way", params:get("fxh_tape_speed") == 100 and engine_called("tape_speed", 1))
enc(1, -30) enc(1, -30)
check("through slow it goes backwards", params:get("fxh_tape_reverse") == 2 and Tape.speed() < 0 and engine_called("tape_speed", Tape.speed()) and pcall(redraw))
enc(1, -200)
check("again stopping at normal", Tape.speed() == -1)
enc(1, -200)
check("down to twice the speed", Tape.speed() == -2)
enc(1, 20)
check("and back", near(Tape.speed(), -1.6))
enc(1, 60)
check("to normal again", Tape.speed() == -1)
key(1, 0)
enc(1, 1) enc(1, -1)
check("E1 alone still turns pages", Tape.speed() == -1)
engine_calls = {}
Tape.at = 0
params:set("fxh_tape_loop", 1)
tap(2)
check("backwards from the start is from the end", engine_called("tape_play", 59.99))
local kept_spans = { table.unpack(Tape.spans) }
Tape.spans = { {}, {}, {}, {} }
from_sc("playing", 1) from_sc("recording", 1, 30) from_sc("pos", 28, 0, 0, 0, 0)
engine_calls = {}
params:set("fxh_tape_speed", 50)
check("the speed changes during a take", engine_called("tape_speed", -0.5))
engine_calls = {}
params:set("fxh_tape_reverse", 1)
check("but the tape does not turn round in it", not engine_called("tape_speed") and Tape.speed_waits())
local target_track = Tape.target()[1]
from_sc("recording", 0) from_sc("punched", 27.9)
check("a take backwards is drawn backwards", spans(target_track) == "27.9-30")
check("it turns after the take", engine_called("tape_speed", 0.5))
params:set("fxh_tape_reverse", 2)
local loop_was = { params:get("fxh_tape_loop_start"), params:get("fxh_tape_loop_end") }
params:set("fxh_tape_loop_start", 10) params:set("fxh_tape_loop_end", 20) params:set("fxh_tape_loop", 2)
Tape.spans = { {}, {}, {}, {} }
from_sc("recording", 1, 12) from_sc("pos", 10.5, 0, 0, 0, 0) from_sc("pos", 19, 0, 0, 0, 0) from_sc("recording", 0) from_sc("punched", 18.9)
check("also round the loop", spans(target_track) == "10-12 18.9-20")
from_sc("playing", 0)
Tape.spans = kept_spans
params:set("fxh_tape_loop", 1)
params:set("fxh_tape_loop_start", loop_was[1]) params:set("fxh_tape_loop_end", loop_was[2])
menu("reverse") tap(3) tap(2)
check("the menu has it too", Tape.speed() == 0.5)
params:set("fxh_tape_speed", 100)

-- the grid
params:add_option("clock_source", "source", { "internal", "midi" }, 1)
params:add_number("clock_tempo", "tempo", 1, 300, 120)
engine_calls = {}
menu("grid") tap(3)
check("the grid has a menu of its own", TapeView.deck.in_menu() and params:get("fxh_tape_tempo") == 90)
enc(3, 2) enc(2, 1)
params:set("fxh_tape_tempo", 97)
check("with a grid norns takes the tape's tempo", params:string("fxh_tape_grid") == "beat" and engine_called("tape_tempo", 97) and params:get("clock_tempo") == 97 and pcall(redraw))
params:set("clock_source", 2)
params:set("fxh_tape_tempo", 90)
check("but not against a clock from elsewhere", params:get("clock_tempo") == 97 and engine_called("tape_tempo", 90))
params:set("clock_source", 1)
params:set("fxh_tape_tempo", 97)
tap(2) tap(2)
local b = 60 / 97
Tape.at = 0.3
enc(2, 1)
check("E2 goes to the next line", near(Tape.at, b))
enc(2, 1) enc(2, -1)
check("from line to line", near(Tape.at, b))
for _ = 1, 40 do enc(2, 1) end
check("without drifting", math.abs(Tape.at - 41 * b) < 1e-9 and Tape.beats_text(Tape.at) == "11.2.1" and pcall(redraw))
enc(2, 100)
check("up to the end of the tape", near(Tape.at, 59.99))
local loop_was = { params:get("fxh_tape_loop_start"), params:get("fxh_tape_loop_end") }
Tape.at = 8 * b + 0.05
Tape.loop_here("start")
Tape.at = 12 * b - 0.05
Tape.loop_here("end")
check("loop points land on it, exactly", math.abs(params:get("fxh_tape_loop_start") - 8 * b) < 1e-6 and math.abs(params:get("fxh_tape_loop_end") - 12 * b) < 1e-6)
key(1, 1) enc(3, 1) key(1, 0)
check("and move along it", math.abs(params:get("fxh_tape_loop_end") - 13 * b) < 1e-6)
params:set("fxh_tape_loop_start", loop_was[1]) params:set("fxh_tape_loop_end", loop_was[2])
local spans_were, clip_was, target_was = { table.unpack(Tape.spans) }, Tape.clip, params:get("fxh_tape_target")
params:set("fxh_tape_target", 1)
Tape.clip = { length = 3.9 * b, spans = { { { 0, 3.9 * b } } } }
Tape.at = 4 * b + 0.04
engine_calls = {}
Tape.drop()
local dropped
for _, c in ipairs(engine_calls) do if c[1] == "tape_drop" then dropped = c[4] end end
check("a clip drops on a line, and again on the first one after it", near(dropped, 4 * b) and near(Tape.at, 8 * b))
Tape.busy = false
Tape.spans, Tape.clip = spans_were, clip_was
params:set("fxh_tape_target", target_was)
params:set("fxh_tape_count", 2)
params:set("fxh_tape_bar", 3)
Tape.at = 2 * b + 0.02
engine_calls = {}
Tape.record(true)
local call = engine_calls[#engine_calls]
check("a take is counted in, from a beat", call[1] == "tape_rec" and near(call[3], 2 * b) and call[5] == 3)
from_sc("waiting", 1)
check("which shows", Tape.counting and pcall(redraw))
from_sc("waiting", 0)
params:set("fxh_tape_start", 2)
Tape.record(true)
check("but not when it waits for a signal", engine_calls[#engine_calls][5] == 0 and not Tape.counting)
params:set("fxh_tape_start", 1)
from_sc("playing", 1)
Tape.record(true)
check("nor when the tape runs: then it begins on the next line", engine_calls[#engine_calls][5] == 0 and near(engine_calls[#engine_calls][6], b))
from_sc("waiting", 1)
check("which shows too", Tape.punching and pcall(redraw))
local punch_spans, punch_loop = { table.unpack(Tape.spans) }, params:get("fxh_tape_loop")
params:set("fxh_tape_loop", 1)
Tape.spans = { {}, {}, {}, {} }
from_sc("recording", 1, 4 * b - 0.001) from_sc("waiting", 0) from_sc("pos", 6 * b, 0, 0, 0, 0)
params:set("fxh_tape_rec", 0)
check("it ends on the next line as well", engine_calls[#engine_calls][2] == 0 and near(engine_calls[#engine_calls][6], b)
  and Tape.closing and params:get("fxh_tape_rec") == 1 and pcall(redraw))
from_sc("recording", 0) from_sc("punched", 7 * b + 0.001)
local punched = Tape.spans[Tape.target()[1]][1]
check("and the lane shows it from line to line", near(punched[1], 4 * b) and near(punched[2], 7 * b) and not Tape.closing)
from_sc("recording", 1, 8 * b)
Tape.record(false) Tape.record(false)
check("asked again it ends at once", engine_calls[#engine_calls][6] == 0 and not Tape.closing)
from_sc("recording", 0)
params:set("fxh_tape_punch", 1)
Tape.record(true)
check("and all of it at once if wanted", engine_calls[#engine_calls][6] == 0)
params:set("fxh_tape_punch", 2)
Tape.spans = punch_spans
params:set("fxh_tape_loop", punch_loop)
from_sc("playing", 0)
Tape.record(true)
check("a stopped tape starts at once", engine_calls[#engine_calls][6] == 0)
engine_calls = {}
params:set("fxh_tape_click", 2)
check("the click can stay on", engine_called("tape_click", 1))
params:set("fxh_tape_click", 1) params:set("fxh_tape_count", 1)

-- machines
local function tone(key)
  local value
  for _, c in ipairs(engine_calls) do if c[1] == "tape_tone" and c[2] == key then value = c[3] end end
  return value
end
engine_calls = {}
menu("calibrate") tap(3)
check("a clean tape has nothing to calibrate", TapeView.deck.in_menu() and pcall(redraw))
tap(2)
menu("machine") enc(3, 1)
check("a machine colours the tape", params:string("fxh_tape_machine") == "studio" and engine_called("tape_colour", "tape")
  and tone("wow") > 0 and tone("playLp") == 19000)
local studio_wow, studio_hiss = tone("wow"), tone("hiss")
engine_calls = {}
enc(3, 2)
check("each its own way", params:string("fxh_tape_machine") == "cassette" and tone("wow") > studio_wow
  and tone("hiss") > studio_hiss and tone("playLp") < 19000 and not engine_called("tape_colour"))
local new_wow, new_high = tone("wow"), tone("playLp")
enc(2, 1) enc(3, 20)
check("wear makes it worse", near(params:get("fxh_tape_wear"), 40) and tone("wow") > new_wow * 3
  and tone("playLp") < new_high and tone("drops") > 0.4 and pcall(redraw))
engine_calls = {}
enc(2, 1) tap(3)
enc(3, 4)
check("calibration has a menu of its own", TapeView.deck.in_menu() and params:get("fxh_tape_cal_level") == 2
  and near(tone("recGain"), util.dbamp(2)) and tone("wow") == nil and pcall(redraw))
for _ = 1, 9 do enc(2, 1) end tap(3)
check("which can be put back as built", params:get("fxh_tape_cal_level") == 0 and tone("recGain") == 1 and TapeView.deck.in_menu())
params:set("fxh_tape_cal_speed", 1)
tap(2)
check("K2 leaves it for the tape menu", TapeView.deck.in_menu())
tap(2)
check("and that for the deck", not TapeView.deck.in_menu())
engine_calls = {}
params:set("fxh_tape_machine", 5)
check("the minidisc codes and skips instead", engine_called("tape_colour", "disc") and tone("coarse") > 0
  and tone("skips") > 0 and tone("wow") == nil)
menu("calibrate") tap(3) enc(2, 1)
enc(3, 1)
check("and has settings of its own", params:string("fxh_tape_cal_mode") == "long" and tone("recLp") == 14500 and pcall(redraw))
for _ = 1, 5 do enc(2, 1) end tap(3) tap(2) tap(2)
check("put back as built with the rest", params:get("fxh_tape_cal_mode") == 1 and not TapeView.deck.in_menu())
params:set("fxh_tape_cal_speed", 1)
for _, name in ipairs({ 2, 3, 5, 4 }) do
  params:set("fxh_tape_machine", name)
  Tape.at = 20
  check("the deck draws machine " .. name, pcall(redraw))
end

-- TRACKS
enc(1, 1)
engine_calls = {}
key(1, 1) key(2, 1)
check("on TRACKS K1 + K2 is break while it is held", engine_called("tape_break", 1) and params:get("fxh_tape_break") == 1 and pcall(redraw))
key(1, 0) key(2, 0)
check("also when K1 goes up first", engine_calls[#engine_calls][1] == "tape_break" and engine_calls[#engine_calls][2] == 0)
engine_calls = {}
key(1, 1) key(3, 1)
check("K1 + K3 is chop", engine_called("tape_chop", 1) and near(engine_calls[1][3], 60 / params:get("fxh_tape_tempo") / 4))
enc(2, 1)
check("and K1 + E2 its size", near(engine_calls[#engine_calls][3], 60 / params:get("fxh_tape_tempo") / 8) and engine_calls[#engine_calls][2] == 1 and pcall(redraw))
enc(2, -1)
enc(1, -1) key(3, 0) key(1, 0)
check("it ends with the key, on another page too", params:get("fxh_tape_chop") == 0 and engine_calls[#engine_calls][2] == 0)
enc(1, 1)
enc(2, 1)
key(2, 1) key(2, 1)
check("K2 moves a track between direct, off and rack", params:string("fxh_tape_return_2") == "rack"
  and engine_called("tape_track", 2) and pcall(redraw))
enc(3, -20)
engine_calls = {}
tap(3)
check("K3 mutes it and leaves its level", Tape.muted[2] and engine_calls[1][4] == 0
  and near(params:get("fxh_tape_level_2"), 0.8) and pcall(redraw))
tap(3)
check("and unmutes it", not Tape.muted[2] and near(engine_calls[#engine_calls][4], 0.8))
key(1, 1) enc(3, -10) key(1, 0)
check("K1 + E3 pans it", params:get("fxh_tape_pan_2") < 0)
tap(3)
enc(1, -1)

-- tapes
typed = "two"
menu("new") tap(3)
from_sc("ready", 1, tapes .. "two/")
check("another tape starts with a mix of its own, unmuted", Tape.name == "two" and not Tape.muted[2]
  and params:string("fxh_tape_return_2") == "direct" and spans(1) == "")
menu("new") tap(3)
check("and on the machine that was there", params:string("fxh_tape_machine") == "cassette")
params:set("fxh_tape_machine", 1)
params:set("fxh_tape_wear", 0)
check("a name in use is refused", Tape.name == "two" and Tape.note == "two exists")
picked = "one  1:00"
menu("load") tap(3)
check("each tape brings its mix, loop and parts back", Tape.name == "one" and params:string("fxh_tape_return_2") == "rack"
  and params:string("fxh_tape_machine") == "cassette" and near(params:get("fxh_tape_wear"), 40) and params:get("fxh_tape_cal_speed") == 1
  and params:string("fxh_tape_grid") == "beat" and params:get("fxh_tape_tempo") == 97 and params:get("fxh_tape_bar") == 3
  and params:get("fxh_tape_pan_4") == 1 and near(params:get("fxh_tape_loop_start"), 30) and spans(1) == "30-40")
from_sc("ready", 1, tapes .. "one/")
typed = "two"
menu("rename") tap(3)
check("renaming to a name in use is refused", not engine_called("tape_rename"))
typed = "three"
menu("rename") tap(3)
check("SC moves a renamed tape", engine_called("tape_rename", tapes .. "three/") and Tape.name == "one")
os.rename(tapes .. "one", tapes .. "three")
from_sc("renamed", tapes .. "three/")
check("and the script follows", Tape.name == "three" and params:get("fxh_tape_name") == "three")
host_stop()
check("the tape is not in the way of osc.event at the end", osc.event == nil)
host_start()
check("the next start loads the last tape", Tape.name == "three" and engine_called("tape_open", tapes .. "three/"))
from_sc("ready", 1, tapes .. "three/")
os.execute("touch " .. tapes .. "three/1.wav " .. tapes .. "three/1.prev.wav " .. tapes .. "three/notes.txt")
picked = "keep three"
Tape.ask_delete()
check("deleting asks first", Tape.name == "three" and offered[2] == "delete three")
picked = "delete three"
Tape.ask_delete()
check("and waits for SC to close the tape", engine_called("tape_close") and util.file_exists(tapes .. "three/1.wav"))
from_sc("ready", 0, tapes .. "three/")
check("then removes the tape and nothing else", not util.file_exists(tapes .. "three/1.wav")
  and not util.file_exists(tapes .. "three/1.prev.wav") and util.file_exists(tapes .. "three/notes.txt")
  and Tape.list()[1] == "two" and #Tape.list() == 1)
-- a tape made before the recorded parts were kept
os.execute("mkdir -p " .. tapes .. "old && touch " .. tapes .. "old/2.wav")
local old = io.open(tapes .. "old/tape.lua", "w") old:write("return {{length=60}}") old:close()
check("on an older tape a track with a file is shown whole", Tape.open("old") and spans(2) == "0-60" and spans(1) == ""
  and params:string("fxh_tape_machine") == "clean" and params:get("fxh_tape_wear") == 0)
-- too long for the memory there is
local real_open = io.open
io.open = function(path, ...)
  if path == "/proc/meminfo" then
    return { read = function() return "MemAvailable:   150000 kB" end, close = function() end }
  end
  return real_open(path, ...)
end
check("a tape that does not fit in memory is refused", not Tape.create("big", 349)
  and Tape.note == "not enough memory" and not util.file_exists(tapes .. "big"))
check("a short one is not", Tape.create("small", 60))
io.open = real_open
host_stop()

core.enabled = false
start_script(function() dofile(pwd .. "/fx.lua") init() end)
check("without the mod enabled the script only says so", pcall(redraw) and pcall(key, 2, 1) and pcall(enc, 1, 1))
cleanup()
stop_script()
core.enabled = true
norns.state.data, norns.state.shortname = script_state.data, script_state.shortname

os.execute("rm -rf " .. tmp)
-- param layout --------------------------------------------------------------
-- Last, so the plugins it adds don't change the effect lists the tests above
-- step through. Every plugin style found in the wild, in one script run.
stop_script()
-- a v1 plugin that adds its params from its own script_pre_init hook, above
-- the script's params, as fx_comb does
local Comb = fx:new{ subpath = "/fx_comb" }
function Comb:add_params()
  params:add_group("fx_comb", "FX COMB", 3)
  Comb:add_slot("fx_comb_slot", "slot")
  Comb:add_control("fx_comb_delay", "delay", "delay", controlspec.new(0, 0.2, 'lin', 0, 0.05))
end
mods.hook.register("script_pre_init", "fx comb mod pre init", function() Comb:add_params() end)

-- one mod adding two effects from one hook under a mod-wide separator, one of
-- them with an inner group, as fx_miUGens and fx_grains do
local Gran = fx:new{ subpath = "/fx_mi_granular" }
local Verb = fx:new{ subpath = "/fx_mi_reverb" }
mods.hook.register("script_post_init", "fx mi post init", function()
  params:add_separator("fx_mi", "fx mi")
  params:add_group("fx_mi_granular", "granular", 3)
  Gran:add_slot("fx_mi_granular_slot", "slot")
  Gran:add_control("fx_mi_granular_size", "size", "size", controlspec.new(0, 1, 'lin', 0, 0.5))
  params:add_group("fx_mi_granular_mod", "modulation", 1)
  Gran:add_control("fx_mi_granular_lfo", "lfo", "lfo", controlspec.new(0, 1, 'lin', 0, 0))
  params:add_group("fx_mi_reverb", "reverb", 3)
  Verb:add_slot("fx_mi_reverb_slot", "slot")
  Verb:add_control("fx_mi_reverb_time", "time", "time", controlspec.new(0, 1, 'lin', 0, 0.5))
end)

-- an effect named like another one: told apart by its unit name
local Echo1 = fx:new{ subpath = "/fx_mi_res" }
mods.hook.register("script_post_init", "fx mi res post init", function()
  params:add_group("fx_mi_res", "res", 2)
  Echo1:add_slot("fx_mi_res_slot", "slot")
end)

-- another mod's params from its own post-init hook: not an effect, left alone
mods.hook.register("script_post_init", "nb voices post init", function()
  params:add_separator("nb_sep", "voices")
  params:add_number("nb_voice", "voice", 1, 4, 1)
end)

start_script(script_init)
-- layout: the fx separator, the rack's groups, then one group per effect by name
do
  local top, gleft = {}, 0
  for i, p in ipairs(params.params) do
    if gleft > 0 then
      gleft = gleft - 1
    else
      table.insert(top, (p.t == params.tGROUP and "G " or p.t == params.tSEPARATOR and "S " or "") .. p.name)
      if p.t == params.tGROUP then gleft = p.n end
    end
  end
  local layout = table.concat(top, " | ")
  -- the head is fixed; after "fx scenes" come only effect groups, sorted
  local head = "script param | S voices | voice | S fx | G fx rack | G fx input | G fx sends | "
    .. "G fx sidechain + mod | G fx scenes | S effects | "
  local effects, sorted, all_groups = {}, true, true
  for item in layout:sub(#head + 1):gmatch("[^|]+") do
    local name = item:gsub("^%s+", ""):gsub("%s+$", "")
    if name:sub(1, 2) ~= "G " then all_groups = false end
    if #effects > 0 and effects[#effects] > name then sorted = false end
    table.insert(effects, name)
  end
  local seen = " " .. table.concat(effects, " | ") .. " "
  local ok = layout:sub(1, #head) == head and sorted and all_groups
  for _, want in ipairs({ "comb", "distortion", "echo", "granular", "res", "reverb" }) do
    if not seen:find("G " .. want .. " ", 1, true) then ok = false end
  end
  check("effects are one group each, sorted, after the rack's groups", ok)
  if not ok then quiet_print("    got:  " .. layout) end
  local function group_of(id)
    local idx, gstart = params.lookup[id], nil
    for i = idx, 1, -1 do
      if params.params[i].t == params.tGROUP and i + params.params[i].n >= idx and i < idx then gstart = i break end
    end
    return gstart and params.params[gstart].name
  end
  check("a pre-init plugin's params move out from above the script's", group_of("fx_comb_delay") == "comb"
    and params.lookup["fx_comb_delay"] > params.lookup["script_param"])
  check("a plugin's own separator becomes its group", group_of("fx_res_damping") == "res"
    and params:lookup_param("fx_res").t == params.tGROUP)
  check("the slot row leads each group", params.params[params.lookup["fx_res_slot_pick"]].id == "fx_res_slot_pick"
    and params.lookup["fx_res_slot_pick"] == params.lookup["fx_res"] + 1)
  check("one hook, two effects: split, the mod-wide separator dropped",
    group_of("fx_mi_granular_size") == "granular" and group_of("fx_mi_reverb_time") == "reverb"
    and params.lookup["fx_mi"] == nil)
  check("an inner group becomes a separator inside the effect's group",
    params:lookup_param("fx_mi_granular_mod").t == params.tSEPARATOR and group_of("fx_mi_granular_lfo") == "granular")
  check("group sizes cover their params, hidden ones included",
    params:lookup_param("fx_res").n == 4 and params:lookup_param("fx_mi_granular").n == 5)
  check("the dry/wet keeps its hidden flag", not params:visible("fx_res_slot_drywet"))
  check("another mod's params stay where they were", params.lookup["nb_voice"] < params.lookup["fx_mod"])
  check("two effects named alike are told apart by their unit",
    params:lookup_param("fx_res").name == "res" and params:lookup_param("fx_mi_res").name == "mi res")
  check("every id still finds its param", params:lookup_param("fx_echo_time").id == "fx_echo_time"
    and params:get("fx_comb_delay") == 0.05)
end


quiet_print(failures == 0 and ("PASS (" .. count .. " checks)") or ("FAILED: " .. failures .. " of " .. count))
os.exit(failures == 0 and 0 or 1)
