-- The fx host script's tape and its TAPE page: a four-track recorder around
-- the rack (FxTape in SC). Each track plays through the rack, straight to
-- the output, or not at all; a take records what leaves the rack, on one
-- track (the mean of both sides) or on a pair in stereo.
--
-- A tape is a directory in dust/audio/fx/tapes: 1.wav to 4.wav, <n>.prev.wav
-- for undo, and tape.lua with its length and mix. The audio files are SC's
-- business; this module keeps the rest.
--
--   K2        play / stop
--   K3        record on / off; on the tape's name, choose a tape
--   K1 + K2   back to the start
--   K1 + K3   undo the last take, and redo it
--   E2        move between fields, E3 change the one selected

local Meter = require 'fx/lib/meter'
local Player = require 'fx/lib/host/player'

local TRACKS = 4
local LENGTHS = { 60, 180, 349 } -- seconds; SC counts samples up to 5:49
local TARGETS = { { 1 }, { 2 }, { 3 }, { 4 }, { 1, 2 }, { 3, 4 } }
local TARGET_NAMES = { "1", "2", "3", "4", "1+2", "3+4" }
local RETURNS = { "off", "rack", "direct" }
local RESERVE = 100 * 1024 -- KB of memory a tape must leave free

local Tape = {
  name = nil,
  length = 0,      -- seconds
  at = 0,          -- position in seconds, as SC last reported it
  ready = false,   -- loaded in SC
  playing = false,
  recording = false,
  busy = false,    -- SC is writing files
  can_undo = false,
  level = { 0, 0, 0, 0 },
  note = nil,      -- a message on the page until the next input
  choosing = false, -- a list has the screen
  redraw = function() end, -- set by the script: something changed
}

local held = false     -- K1, on the TAPE page
local seek_clock = nil
local doomed = nil     -- a tape to delete once SC has let go of it
local loading = false  -- the mix is being set from tape.lua

local function dir_of(name) return _path.audio .. "fx/tapes/" .. name .. "/" end
local function exists(id) return params.lookup[id] ~= nil end
local function silently(id, v) if exists(id) then params:set(id, v, true) end end

local function clock_text(s)
  s = math.max(0, s)
  return string.format("%d:%04.1f", s // 60, math.floor(s % 60 * 10) / 10)
end

--- A name that is safe as a directory, or nil.
function Tape.clean(name)
  name = tostring(name or ""):gsub("[^%w%-_ ]", ""):gsub("^%s+", ""):gsub("%s+$", "")
  return name ~= "" and name or nil
end

--- The names of all tapes, sorted.
function Tape.list()
  local out = {}
  local dir = _path.audio .. "fx/tapes/"
  if not util.file_exists(dir) then return out end
  for _, entry in ipairs(util.scandir(dir)) do
    local name = entry:match("^(.-)/$")
    if name and util.file_exists(dir_of(name) .. "tape.lua") then table.insert(out, name) end
  end
  table.sort(out)
  return out
end

-- Would a tape of this length leave the device enough memory? There is no
-- swap on norns, so running out stops everything.
local function fits(length)
  local f = io.open("/proc/meminfo")
  local free = f and tonumber(f:read("a"):match("MemAvailable:%s*(%d+)"))
  if f then f:close() end
  if not free then return true end
  local function kb(seconds) return seconds * 48000 * 4 * TRACKS / 1024 end
  if Tape.ready then free = free + kb(Tape.length) end -- given back first
  return free - kb(length) >= RESERVE
end

----------------------------------------------------------------------------
-- the mix, kept with the tape

--- Write the tape's length and mix.
function Tape.save_mix()
  if not Tape.name or not exists("fxh_tape_loop") then return end
  local t = {
    version = 1, length = Tape.length, returns = {}, levels = {}, pans = {},
    loop = params:get("fxh_tape_loop"),
    loop_start = params:get("fxh_tape_loop_start"),
    loop_end = params:get("fxh_tape_loop_end"),
  }
  for i = 1, TRACKS do
    t.returns[i] = params:get("fxh_tape_return_" .. i)
    t.levels[i] = params:get("fxh_tape_level_" .. i)
    t.pans[i] = params:get("fxh_tape_pan_" .. i)
  end
  tab.save(t, dir_of(Tape.name) .. "tape.lua")
end

local function send_loop()
  if loading then return end
  engine.tape_loop(params:get("fxh_tape_loop") - 1, params:get("fxh_tape_loop_start"), params:get("fxh_tape_loop_end"))
end

-- set a param and run its action even if the value is the same
local function apply(id, v)
  params:set(id, v, true)
  params:lookup_param(id):bang()
end

local function load_mix(t)
  loading = true
  for i = 1, TRACKS do
    apply("fxh_tape_return_" .. i, t.returns and t.returns[i] or 3)
    apply("fxh_tape_level_" .. i, t.levels and t.levels[i] or 1)
    apply("fxh_tape_pan_" .. i, t.pans and t.pans[i] or 0)
  end
  params:set("fxh_tape_loop", t.loop or 1, true)
  params:set("fxh_tape_loop_start", t.loop_start or 0, true)
  params:set("fxh_tape_loop_end", t.loop_end or t.length, true)
  loading = false
end

----------------------------------------------------------------------------
-- tapes

--- Load a tape. Returns false, with a note, if that is not possible.
function Tape.open(name)
  local t = name and util.file_exists(dir_of(name) .. "tape.lua") and tab.load(dir_of(name) .. "tape.lua")
  if type(t) ~= "table" or type(t.length) ~= "number" then
    Tape.note = "cannot read tape"
    return false
  elseif not fits(t.length) then
    Tape.note = "not enough memory"
    return false
  end
  Tape.save_mix()
  Tape.name, Tape.length = name, t.length
  Tape.at, Tape.ready, Tape.can_undo = 0, false, false
  silently("fxh_tape_name", name)
  engine.tape_open(dir_of(name), t.length)
  load_mix(t)
  -- the loop is sent once SC is ready: loading resets it to the whole tape
  return true
end

--- Make a blank tape and load it.
function Tape.create(name, length)
  name = Tape.clean(name)
  if not name then
    Tape.note = "no name"
    return false
  elseif util.file_exists(dir_of(name)) then
    Tape.note = name .. " exists"
    return false
  elseif not fits(length) then
    Tape.note = "not enough memory"
    return false
  end
  util.make_dir(dir_of(name))
  tab.save({ version = 1, length = length }, dir_of(name) .. "tape.lua")
  return Tape.open(name)
end

-- Only what a tape consists of: anything else in the directory stays, and
-- the directory with it.
local function remove(name)
  local dir = dir_of(name)
  for i = 1, TRACKS do
    for _, kind in ipairs({ "", ".prev", ".new", ".swap" }) do os.remove(dir .. i .. kind .. ".wav") end
  end
  os.remove(dir .. "tape.lua")
  os.remove(dir)
end

--- Delete the loaded tape. Its files go when SC has let go of them.
function Tape.delete()
  if not Tape.name then return end
  doomed = Tape.name
  Tape.name, Tape.length, Tape.at = nil, 0, 0
  silently("fxh_tape_name", "")
  engine.tape_close()
end

----------------------------------------------------------------------------
-- transport

-- the params follow what SC reports, whoever asked for it
local function show()
  silently("fxh_tape_play", Tape.playing and 1 or 0)
  silently("fxh_tape_rec", Tape.recording and 1 or 0)
end

local function loaded()
  if Tape.ready then return true end
  Tape.note = Tape.name and "loading" or "no tape: K3 on its name"
  show()
  return false
end

function Tape.play() if loaded() then engine.tape_play(Tape.at) end end
function Tape.stop() engine.tape_stop() end
function Tape.toggle() if Tape.playing then Tape.stop() else Tape.play() end end

function Tape.record(on)
  if not on then engine.tape_rec(0, 0) return end
  if not loaded() then return end
  local target = TARGETS[params:get("fxh_tape_target")]
  -- a stereo take is heard as it was recorded
  if #target == 2 then
    params:set("fxh_tape_pan_" .. target[1], -1)
    params:set("fxh_tape_pan_" .. target[2], 1)
  end
  engine.tape_rec(1, Tape.at)
end

--- Go to a position. While the tape plays SC is asked once the encoder has
-- rested a moment, and a running take is left alone: a jump would end it.
function Tape.locate(seconds)
  if not Tape.name or Tape.recording then return end
  Tape.at = util.clamp(seconds, 0, math.max(0, Tape.length - 0.01))
  if not Tape.playing then return end
  if seek_clock then clock.cancel(seek_clock) end
  seek_clock = clock.run(function()
    clock.sleep(0.15)
    seek_clock = nil
    if Tape.playing and not Tape.recording then engine.tape_play(Tape.at) end
  end)
end

function Tape.undo()
  if Tape.recording or Tape.busy or not Tape.can_undo then
    Tape.note = "nothing to undo"
    return
  end
  engine.tape_undo()
  Tape.note = "last take swapped"
end

-- what SC reports: /fx/tape/<event>
local events = {
  pos = function(a)
    if not seek_clock then Tape.at = tonumber(a[1]) or 0 end
    for i = 1, TRACKS do Tape.level[i] = tonumber(a[i + 1]) or 0 end
  end,
  playing = function(a)
    Tape.playing = a[1] == 1
    if not Tape.playing then Tape.level = { 0, 0, 0, 0 } end
    show()
  end,
  recording = function(a) Tape.recording = a[1] == 1 show() end,
  busy = function(a) Tape.busy = a[1] == 1 end,
  undo = function(a) Tape.can_undo = a[1] == 1 end,
  note = function(a) Tape.note = tostring(a[1]) show() end,
  ready = function(a)
    -- SC says which tape: another one may have been chosen meanwhile
    Tape.ready = a[1] == 1 and Tape.name ~= nil and a[2] == dir_of(Tape.name)
    if Tape.ready then send_loop() end
    if doomed and doomed ~= Tape.name then
      remove(doomed)
      doomed = nil
    end
  end,
}

----------------------------------------------------------------------------
-- choosing tapes: norns' own list and text entry

local NEW, DELETE = "+ new tape", "- delete "

-- like fileselect, listselect does not keep a script that draws on a timer
-- off the screen; the script checks `choosing`
local function list(entries, callback)
  Tape.choosing = true
  require('listselect').enter(entries, function(entry)
    Tape.choosing = false
    callback(entry)
    Tape.redraw()
  end)
end

function Tape.ask_new()
  local n = 1
  while util.file_exists(dir_of("tape " .. n)) do n = n + 1 end
  require('textentry').enter(function(name)
    if name then Tape.create(name, LENGTHS[params:get("fxh_tape_length")]) end
    Tape.redraw()
  end, "tape " .. n, "new tape")
end

function Tape.ask_delete()
  if not Tape.name then return end
  local yes = "delete " .. Tape.name
  list({ "keep " .. Tape.name, yes }, function(entry) if entry == yes then Tape.delete() end end)
end

function Tape.choose()
  local entries = Tape.list()
  table.insert(entries, NEW)
  if Tape.name then table.insert(entries, DELETE .. Tape.name) end
  list(entries, function(entry)
    if entry == NEW then
      Tape.ask_new()
    elseif Tape.name and entry == DELETE .. Tape.name then
      Tape.ask_delete()
    elseif entry ~= "cancel" and entry ~= Tape.name then
      Tape.open(entry)
    end
  end)
end

----------------------------------------------------------------------------
-- params

local function trigger(id, name, fn)
  params:add_trigger(id, name)
  params:set_action(id, fn)
end

local function toggle(id, name, fn)
  params:add_binary(id, name, "toggle", 0)
  params:set_save(id, false) -- a PSET never starts the tape
  params:set_action(id, fn)
end

function Tape.add_params()
  local seconds = controlspec.new(0, LENGTHS[#LENGTHS], 'lin', 0.01, 0, "s")
  params:add_group("fxh_tape", "tape", 14 + TRACKS * 3)
  trigger("fxh_tape_choose", "choose tape...", Tape.choose)
  trigger("fxh_tape_new", "new tape...", Tape.ask_new)
  params:add_option("fxh_tape_length", "new tape length", { "1 min", "3 min", "5:49" }, 2)
  trigger("fxh_tape_delete", "delete tape...", Tape.ask_delete)
  toggle("fxh_tape_play", "play", function(v)
    if v == 1 then Tape.play() else Tape.stop() end
  end)
  toggle("fxh_tape_rec", "record", function(v) Tape.record(v == 1) end)
  trigger("fxh_tape_rewind", "back to start", function() Tape.locate(0) end)
  trigger("fxh_tape_undo", "undo / redo take", Tape.undo)
  params:add_option("fxh_tape_target", "record to", TARGET_NAMES, 1)
  params:set_action("fxh_tape_target", function(v) engine.tape_arm(TARGETS[v][1], TARGETS[v][2] or 0) end)
  params:add_option("fxh_tape_mode", "record mode", { "replace", "add" }, 1)
  params:set_action("fxh_tape_mode", function(v) engine.tape_add(v - 1) end)
  params:add_option("fxh_tape_loop", "loop", { "off", "on" }, 1)
  params:add_control("fxh_tape_loop_start", "loop start", seconds)
  params:add_control("fxh_tape_loop_end", "loop end", seconds)
  -- from here on what is kept with the tape, not in a PSET
  for _, id in ipairs({ "fxh_tape_loop", "fxh_tape_loop_start", "fxh_tape_loop_end" }) do
    params:set_action(id, send_loop)
    params:set_save(id, false)
  end
  for i = 1, TRACKS do
    local function track(key, name, action)
      local id = "fxh_tape_" .. key .. "_" .. i
      params:set_save(id, false)
      params:set_action(id, function(v) engine.tape_track(i, name, action and action(v) or v) end)
    end
    params:add_option("fxh_tape_return_" .. i, "track " .. i .. " plays", RETURNS, 3)
    track("return", "return", function(v) return v - 1 end)
    params:add_control("fxh_tape_level_" .. i, "track " .. i .. " level", controlspec.new(0, 1, 'lin', 0, 1),
      function(p) return Player.db(p:get()) end)
    track("level", "level")
    params:add_control("fxh_tape_pan_" .. i, "track " .. i .. " pan", controlspec.new(-1, 1, 'lin', 0.01, 0))
    track("pan", "pan")
  end
  -- which tape was loaded, for the script's PSET
  params:add_text("fxh_tape_name", "loaded tape", "")
  params:hide("fxh_tape_name")
end

--- Once the script's PSET has been read: load the last tape.
function Tape.start(redraw)
  Tape.redraw = redraw or Tape.redraw
  for name, fn in pairs(events) do
    Meter.handle("/fx/tape/" .. name, function(args)
      fn(args)
      Tape.redraw()
    end)
  end
  params:lookup_param("fxh_tape_target"):bang()
  params:lookup_param("fxh_tape_mode"):bang()
  local name = Tape.clean(params:get("fxh_tape_name"))
  if name and util.file_exists(dir_of(name)) then Tape.open(name) end
end

--- For the script's cleanup. norns has freed the engine by then, which ends
-- and saves a running take by itself.
function Tape.reset()
  Tape.save_mix()
  if seek_clock then clock.cancel(seek_clock) end
  seek_clock, doomed, held = nil, nil, false
  for name in pairs(events) do Meter.handle("/fx/tape/" .. name, nil) end
  Tape.name, Tape.length, Tape.at, Tape.note = nil, 0, 0, nil
  Tape.ready, Tape.playing, Tape.recording = false, false, false
  Tape.busy, Tape.can_undo, Tape.choosing = false, false, false
  Tape.level = { 0, 0, 0, 0 }
  Tape.redraw = function() end
end

----------------------------------------------------------------------------
-- the TAPE page

local View = {}
Tape.view = View

local function alt() return held or (_menu ~= nil and _menu.alt == true) end

-- what E2 moves through; `id` is changed with params:delta
local fields = {
  { name = "tape" },
  { name = "position", turn = function(d) Tape.locate(Tape.at + d * (alt() and 0.05 or 1)) end },
  { name = "target", id = "fxh_tape_target" },
  { name = "mode", id = "fxh_tape_mode" },
  { name = "loop", id = "fxh_tape_loop" },
}
for i = 1, TRACKS do
  for _, key in ipairs({ "return", "level", "pan" }) do
    table.insert(fields, { name = key .. " " .. i, id = "fxh_tape_" .. key .. "_" .. i })
  end
end
local selected = 1

--- Put the cursor on a field by its name. For tests.
function View.select(name)
  for i, f in ipairs(fields) do if f.name == name then selected = i end end
end

function View.key(n, z)
  if n == 1 then held = z == 1 return end
  if z ~= 1 then return end
  Tape.note = nil
  if n == 2 then
    if alt() then Tape.locate(0) else Tape.toggle() end
  elseif n == 3 then
    if alt() then
      Tape.undo()
    elseif fields[selected].name == "tape" then
      Tape.choose()
    else
      Tape.record(not Tape.recording)
    end
  end
end

function View.enc(n, d)
  Tape.note = nil
  if n == 2 then
    selected = util.clamp(selected + (d > 0 and 1 or -1), 1, #fields)
  elseif n == 3 then
    local f = fields[selected]
    if f.turn then f.turn(d) elseif f.id then params:delta(f.id, d) end
  end
end

local function pan_text(v)
  if math.abs(v) < 0.005 then return "C" end
  return (v < 0 and "L" or "R") .. util.round(math.abs(v) * 100)
end

--- Everything below the title line, which the script draws.
function View.redraw()
  local here = fields[selected].name
  local function text(name, x, y, s, right)
    screen.level(here == name and 15 or 5)
    screen.move(x, y)
    if right then screen.text_right(s) else screen.text(s) end
  end

  text("position", 127, 7, clock_text(Tape.at), true)
  text("tape", 0, 17, Tape.note or Tape.name or "no tape: K3")
  local state = Tape.recording and "REC" or Tape.busy and "saving"
    or Tape.name and not Tape.ready and "loading" or Tape.playing and "play" or "stop"
  screen.level(Tape.recording and 15 or 5)
  screen.move(127, 17)
  screen.text_right(state)

  -- the tape, its loop and the head
  screen.level(2)
  screen.rect(0, 20, 128, 2)
  screen.fill()
  if Tape.length > 0 then
    local function x(s) return util.round(127 * util.clamp(s / Tape.length, 0, 1)) end
    if params:get("fxh_tape_loop") == 2 then
      local a, b = x(params:get("fxh_tape_loop_start")), x(params:get("fxh_tape_loop_end"))
      screen.level(6)
      screen.rect(a, 20, math.max(1, b - a), 2)
      screen.fill()
    end
    screen.level(15)
    screen.rect(x(Tape.at), 19, 1, 4)
    screen.fill()
  end

  text("target", 0, 30, "rec > " .. params:string("fxh_tape_target"))
  text("mode", 48, 30, params:string("fxh_tape_mode"))
  text("loop", 127, 30, "loop " .. params:string("fxh_tape_loop"), true)

  local target = TARGETS[params:get("fxh_tape_target")]
  for i = 1, TRACKS do
    local y = 30 + i * 8
    local armed = target[1] == i or target[2] == i
    screen.level(armed and 15 or 3)
    screen.move(0, y)
    screen.text(i)
    if armed then
      screen.rect(6, y - 4, 3, 3)
      if Tape.recording then screen.fill() else screen.stroke() end
    end
    text("return " .. i, 14, y, params:string("fxh_tape_return_" .. i))
    text("level " .. i, 74, y, Player.db(params:get("fxh_tape_level_" .. i)), true)
    text("pan " .. i, 98, y, pan_text(params:get("fxh_tape_pan_" .. i)), true)
    local w = util.round(26 * Meter.scale(Tape.level[i], -48))
    if w > 0 then
      screen.level(Tape.level[i] >= 1 and 15 or 6)
      screen.rect(102, y - 4, w, 3)
      screen.fill()
    end
  end
end

return Tape
