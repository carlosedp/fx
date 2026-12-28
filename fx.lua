-- fx
-- the rack as a mixing console
--
-- process the audio inputs
-- or a sound file through
-- the fx rack, no other
-- script needed
--
-- E1 page: MIX, RACK, FILE,
--   TAPE, TRACKS
--
-- MIX
-- E2 strip, E3 level
-- K2 strip option, K3 mute
--
-- RACK
-- as SYSTEM > MODS > fx
--
-- FILE
-- K2 play, K3 choose file
-- K1 + K2 loop on / off
-- E2 seek, E3 level
--
-- TAPE
-- E2 position, E3 track or tape
-- K2 play (hold: from start)
-- K3 record; on tape: menu
-- K1 + E1 speed, reverse
-- K1 + E2, E3 loop points
-- K1 + K2 loop, K1 + K3 undo
-- E3 past 3+4 is edit:
-- E3 right next track
-- K2 lift, K3 drop
-- K1 + K2 split / join
-- K1 + E2 slide a take
-- K1 + E3 move the loop on
--
-- TRACKS
-- E2 track, E3 level
-- K1 + E3 pan
-- K2 plays where, K3 mute
-- hold K1 + K2 break
-- hold K1 + K3 chop
-- K1 + E2 chop size
--
-- needs the fx mod enabled
--
-- https://github.com/glassgarden/fx

engine.name = "FxPlayer"

local ok, core = pcall(require, 'fx/lib/core')
local Page = require 'fx/lib/page'
local presets = require 'fx/lib/presets'
local Meter = require 'fx/lib/meter'
local Console = require 'fx/lib/host/console'
local Player = require 'fx/lib/host/player'
local Tape = require 'fx/lib/host/tape'
local TapeView = require 'fx/lib/host/tape_view'

local pages = { "mix", "rack", "file", "tape", "tracks" }
local page = 1
local rack -- the rack page, an instance of its own
local running = false
local dirty = true
local ui_clock

-- The script's last state, written at cleanup and read at the next start:
-- its params in a PSET and the rack in a scene. With keep rack on, PSETs
-- leave the fx params out, so the scene is what brings back the rack and its
-- levels. It sits outside scenes/, so the scene lists do not show it.
local function state_file() return norns.state.data .. "last.pset" end
local function scene_file() return norns.state.data .. "last.fxs" end

-- crone's monitor is the dry input mixed after the rack; muted here unless
-- asked for, and put back to the LEVELS value when the script ends
local function set_monitor(on)
  local db = norns.state.mix and norns.state.mix.monitor or 0
  audio.level_monitor(on and util.dbamp(db) or 0)
end

-- the page's name and where it is among the others: five names would run into
-- the reading each page puts at the right
local function draw_title()
  screen.level(15)
  screen.move(0, 7)
  screen.text(pages[page])
  for i = 1, #pages do
    screen.level(i == page and 15 or 3)
    screen.rect(27 + i * 5, 3, 3, 3)
    screen.fill()
  end
end

-- Meter readings and the rack page mark the screen; a clock draws it at
-- 15 fps through the global redraw, which core, fileselect and textentry
-- replace while they have the screen. While a file plays the position moves,
-- and a file that ends without loop is noticed here whatever the page.
local function mark() dirty = true end

local function start_ui()
  local was_choosing = false
  ui_clock = clock.run(function()
    while true do
      clock.sleep(1 / 15)
      -- a file or tape list closed: draw the page again
      local choosing = Player.choosing or Tape.choosing
      if was_choosing and not choosing then dirty = true end
      was_choosing = choosing
      if Player.playing then
        Player.position()
        dirty = dirty or page ~= 2
      end
      if dirty then
        dirty = false
        redraw()
      end
    end
  end)
end

function init()
  if not (ok and core.enabled) then return end
  running = true

  Player.add_params()
  Tape.add_params()
  params:add_option("fxh_dry_monitor", "dry monitor", { "off", "on" }, 1)
  params:set_action("fxh_dry_monitor", function(v) set_monitor(v == 2) end)
  Console.add_params()

  -- read silently, then run each action once. With keep rack off the fx
  -- values in this file are applied by the mod once its params exist.
  local first_run = not util.file_exists(state_file())
  -- asked now: by the time the hook below runs, the restore may have loaded
  -- the default scene. A rack that is running wins over the saved one.
  local load_saved = core.settings.persist and not core.has_live()
  params:read(state_file(), true)
  for _, id in ipairs({ "fxh_file", "fxh_level", "fxh_loop", "fxh_dry_monitor" }) do
    params:lookup_param(id):bang()
  end
  core.after_restore = function()
    if load_saved then presets.load_scene_file(scene_file()) end
    -- the inputs are what this script is for: on at the first start
    if first_run then params:set("fx_input_level", 1) end
  end

  rack = Page.new{ redraw = mark, draw_title = draw_title }
  rack.init()
  Tape.start(mark)
  start_ui()
end

function key(n, z)
  if not running then return end
  Meter.listen()
  if z == 0 then TapeView.tracks.release(n) end
  if page == 1 then
    Console.key(n, z)
  elseif page == 2 then
    rack.key(n, z)
    return -- the rack page redraws itself
  elseif page == 3 then
    Player.view.key(n, z)
  elseif page == 4 then
    TapeView.deck.key(n, z)
  else
    TapeView.tracks.key(n, z)
  end
  redraw()
end

function enc(n, d)
  if not running then return end
  Meter.listen()
  if n == 1 and not (page == 4 and TapeView.deck.takes_e1()) then
    page = util.clamp(page + (d > 0 and 1 or -1), 1, #pages)
  elseif page == 1 then
    Console.enc(n, d)
  elseif page == 2 then
    rack.enc(n, d)
    return
  elseif page == 3 then
    Player.view.enc(n, d)
  elseif page == 4 then
    TapeView.deck.enc(n, d)
  else
    TapeView.tracks.enc(n, d)
  end
  redraw()
end

function redraw()
  -- a list has the screen (see Player.choosing)
  if Player.choosing or Tape.choosing then return end
  if not running then
    screen.clear()
    screen.level(15)
    screen.move(64, 28)
    screen.text_center("enable the fx mod:")
    screen.move(64, 38)
    screen.text_center("SYSTEM > MODS > fx")
    screen.move(64, 48)
    screen.text_center("then restart")
    screen.update()
    return
  end
  if page == 2 then
    rack.redraw()
    return
  end
  screen.clear()
  draw_title()
  if page == 1 then
    Console.redraw()
  elseif page == 3 then
    Player.view.redraw()
  elseif page == 4 then
    TapeView.deck.redraw()
  else
    TapeView.tracks.redraw()
  end
  screen.update()
end

function cleanup()
  if not running then return end
  running = false
  if ui_clock then clock.cancel(ui_clock) end
  ui_clock = nil
  Console.unmute_all()
  params:write(state_file())
  presets.save_scene_file(scene_file())
  -- init may have stopped part way
  if rack then rack.deinit() end
  -- norns frees the engine before cleanup: nothing to stop there
  Player.reset()
  Tape.reset()
  TapeView.reset()
  audio.level_monitor(util.dbamp(norns.state.mix and norns.state.mix.monitor or 0))
end
