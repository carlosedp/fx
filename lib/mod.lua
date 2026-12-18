-- fx: send and insert effects rack for any script. See docs/DESIGN.md.

local mods = require 'core/mods'
local core = require 'fx/lib/core'

local mod_name = mods.this_name or "fx"

-- '~' sorts after letters: run after other mods' hooks, so the fx params land
-- at the end of the params menu and v1 plugins have finished their own setup.
local hook_name = "~" .. mod_name
-- the rack's own hooks: Core.track_hooks wraps every other one
core.own_hooks = { [hook_name] = true, ["!" .. mod_name] = true }

mods.hook.register("system_post_startup", hook_name, function()
  core.load_settings()
  core.load_units_file()
  core.ensure()
  core.watch_tempo()
end)

-- '!' sorts before letters: clear the per-script param bookkeeping before any
-- other mod's script_pre_init hook, since some v1 plugins add params there.
mods.hook.register("script_pre_init", "!" .. mod_name, function()
  core.reset_params()
end)

mods.hook.register("script_pre_init", hook_name, function()
  core.pre_init()
end)

mods.hook.register("script_post_init", hook_name, function()
  core.post_init()
end)

mods.hook.register("script_post_cleanup", hook_name, function()
  core.post_cleanup()
end)

-- norns 3.x only: core resets the JACK routes when a script ends, and softcut
-- may be patched through the rack. Older versions have neither the routing
-- functions nor this hook, and softcut stays out of the rack there.
if core.softcut_available() then
  core.wrap_eng_cut()
  core.wrap_cut()
  pcall(mods.hook.register, "audio_post_restore_default_routing", hook_name, function()
    core.restore_routing()
  end)
end

core.enabled = true

-- the rack page, with the mod's settings as its last rows
mods.menu.register(mod_name, require('fx/lib/page').new{
  redraw = function() mods.menu.redraw() end,
  exit = function() mods.menu.exit() end,
})

return core
