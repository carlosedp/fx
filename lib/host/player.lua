-- The fx host script's file player and its FILE page. The FxPlayer engine
-- streams a mono or stereo sound file onto the main bus, so the rack
-- processes it like any engine. The play position is counted here from the
-- clock rather than asked of SC: the engine plays at the file's own rate.
--
--   K2   play / stop
--   K1 + K2  loop on / off
--   K3   choose a file (dust/audio)
--   E2   seek
--   E3   file level

local Player = {
  path = nil,     -- the open file
  name = nil,
  duration = 0,   -- seconds
  playing = false,
  loop = true,
  at = 0,         -- position at `since`, seconds
  since = 0,
  note = nil,     -- a message on the page until the next input
  choosing = false, -- the file browser has the screen
}

local seek_clock = nil
local held = false -- K1, on the FILE page

local function now() return util.time() end

-- fxh_play follows the player: K2, the end of a file and a file that
-- cannot play set it without running its action
local function show(on)
  if params.lookup["fxh_play"] then params:set("fxh_play", on and 1 or 0, true) end
end

--- dB text for a 0..1 amplitude
function Player.db(amp)
  if amp <= 0 then return "-inf" end
  return string.format("%.1f dB", 20 * math.log(amp, 10))
end

local function clock_text(seconds)
  seconds = math.max(0, math.floor(seconds))
  return string.format("%d:%02d", seconds // 60, seconds % 60)
end

--- The play position in seconds. A file that ends without loop stops and
-- goes back to its start.
function Player.position()
  if not Player.playing then return Player.at end
  local p = Player.at + (now() - Player.since)
  if Player.duration > 0 and p >= Player.duration then
    if Player.loop then
      p = p % Player.duration
    else
      Player.playing = false
      Player.at = 0
      show(false)
      engine.stop()
      return 0
    end
  end
  return p
end

--- Open a file. Returns false (and leaves the page a note) if it cannot be
-- played: only mono and stereo files are.
function Player.open(path)
  if type(path) ~= "string" or path == "" or path:sub(-1) == "/" then return false end
  local ch, samples, rate = audio.file_info(path)
  if not ch or ch < 1 or not rate or rate <= 0 then
    Player.note = "cannot read file"
    return false
  elseif ch > 2 then
    Player.note = "mono or stereo files only"
    return false
  end
  Player.stop()
  engine.open(path)
  Player.path = path
  Player.name = path:match("([^/]+)$")
  Player.duration = samples / rate
  Player.at = 0
  return true
end

function Player.play()
  if not Player.path then
    Player.note = "K3: choose a file"
    show(false)
    return
  end
  if Player.at >= Player.duration then Player.at = 0 end
  engine.play(Player.at)
  Player.since = now()
  Player.playing = true
  show(true)
end

function Player.stop()
  if not Player.playing then return end
  Player.at = Player.position()
  Player.playing = false
  show(false)
  engine.stop()
end

function Player.toggle()
  if Player.playing then Player.stop() else Player.play() end
end

--- Jump by `d` seconds. Playing, the engine is asked once the encoder has
-- rested a moment: every jump reads the file again.
function Player.seek(d)
  if not Player.path then return end
  Player.at = util.clamp(Player.position() + d, 0, math.max(0, Player.duration - 0.01))
  Player.since = now()
  if Player.playing then
    if seek_clock then clock.cancel(seek_clock) end
    seek_clock = clock.run(function()
      clock.sleep(0.15)
      seek_clock = nil
      if Player.playing then
        Player.at = Player.position()
        Player.since = now()
        engine.play(Player.at)
      end
    end)
  end
end

function Player.set_loop(on)
  Player.loop = on
  engine.loop(on and 1 or 0)
end

function Player.add_params()
  params:add_separator("fxh_player", "file player")
  params:add_file("fxh_file", "file", _path.audio)
  params:set_action("fxh_file", function(path) Player.open(path) end)
  -- for MIDI maps; not saved, so a PSET never starts the file
  params:add_binary("fxh_play", "play", "toggle", 0)
  params:set_save("fxh_play", false)
  params:set_action("fxh_play", function(v)
    if v == 1 then
      if not Player.playing then Player.play() end
    else
      Player.stop()
    end
  end)
  params:add_control("fxh_level", "file level", controlspec.new(0, 1, 'lin', 0, 1),
    function(p) return Player.db(p:get()) end)
  params:set_action("fxh_level", function(v) engine.level(v) end)
  params:add_option("fxh_loop", "loop", { "off", "on" }, 2)
  params:set_action("fxh_loop", function(v) Player.set_loop(v == 2) end)
end

--- For the script's cleanup: the next script's engine replaces this one.
function Player.reset()
  if seek_clock then clock.cancel(seek_clock) end
  seek_clock = nil
  Player.path, Player.name, Player.duration = nil, nil, 0
  Player.playing, Player.at, Player.note = false, 0, nil
  Player.choosing = false
  held = false
end

----------------------------------------------------------------------------
-- the FILE page

local View = {}
Player.view = View

-- K1 reaches a script only after a long press, but crone's menu sets
-- _menu.alt (not a documented interface) as soon as it goes down
local function alt() return held or (_menu ~= nil and _menu.alt == true) end

-- In play mode fileselect calls norns.menu.init(), which puts the script's
-- redraw back in place of the no-op fileselect set: a script that draws on a
-- timer then paints over the file list. The script checks `choosing`.
local function choose()
  Player.choosing = true
  require('fileselect').enter(_path.audio, function(path)
    Player.choosing = false
    if path and path ~= "cancel" then
      if Player.open(path) then params:set("fxh_file", path, true) end
    end
  end, "audio")
end

function View.key(n, z)
  if n == 1 then held = z == 1 return end
  if z ~= 1 then return end
  Player.note = nil
  if n == 2 and alt() then
    params:set("fxh_loop", Player.loop and 1 or 2)
  elseif n == 2 then
    Player.toggle()
  elseif n == 3 then
    choose()
  end
end

function View.enc(n, d)
  Player.note = nil
  if n == 2 then
    Player.seek(d * math.max(1, Player.duration / 100))
  elseif n == 3 then
    params:delta("fxh_level", d)
  end
end

--- Everything below the title line, which the script draws.
function View.redraw()
  local pos = Player.position()
  screen.level(4)
  screen.move(127, 7)
  screen.text_right(Player.loop and "loop" or "once")

  screen.level(Player.path and 15 or 4)
  screen.move(0, 21)
  screen.text(Player.note or (Player.name and string.sub(Player.name, 1, 30) or "no file"))

  screen.level(2)
  screen.rect(0, 26, 128, 3)
  screen.fill()
  if Player.duration > 0 then
    screen.level(Player.playing and 15 or 8)
    screen.rect(0, 26, util.round(128 * util.clamp(pos / Player.duration, 0, 1)), 3)
    screen.fill()
  end

  screen.level(8)
  screen.move(0, 39)
  screen.text(clock_text(pos) .. " / " .. clock_text(Player.duration))
  screen.move(127, 39)
  screen.text_right(params.lookup["fxh_level"] and params:string("fxh_level") or "")

  screen.level(3)
  screen.move(0, 53)
  if alt() then
    screen.level(15)
    screen.text(Player.loop and "K2 loop off" or "K2 loop on")
    screen.level(3)
  else
    screen.text(Player.playing and "K2 stop" or "K2 play")
  end
  screen.move(127, 53)
  screen.text_right("K3 choose file")
  screen.move(0, 62)
  screen.text("E2 seek")
  screen.move(127, 62)
  screen.text_right("E3 level")
end

return Player
