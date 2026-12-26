-- The fx host script's tape: a four-track recorder around the rack (FxTape in
-- SC). Each track plays through the rack, straight to the output, or not at
-- all; a take records what leaves the rack, on one track (the mean of both
-- sides) or on a pair in stereo. Its pages are in tape_view.lua.
--
-- A tape is a directory in dust/audio/fx/tapes: 1.wav to 4.wav, <n>.prev.wav
-- for undo, and tape.lua with its length, its mix and where each track holds
-- a recording. The audio files are SC's business; this module keeps the rest.

local Meter = require 'fx/lib/meter'
local Player = require 'fx/lib/host/player'
local Machines = require 'fx/lib/host/machines'

local TRACKS = 4
local LENGTHS = { 30, 60, 120, 180, 240, 300, 349 } -- seconds; SC counts samples up to 5:49
local LENGTH_NAMES = { "30 s", "1 min", "2 min", "3 min", "4 min", "5 min", "5:49" }
local TARGETS = { { 1 }, { 2 }, { 3 }, { 4 }, { 1, 2 }, { 3, 4 } }
local TARGET_NAMES = { "1", "2", "3", "4", "1+2", "3+4" }
local ALL = { 1, 2, 3, 4 }
local CHOPS = { 1, 1 / 2, 1 / 4, 1 / 8 } -- in beats
local RETURNS = { "off", "rack", "direct" }
local RESERVE = 100 * 1024 -- KB of memory a tape must leave free

local Tape = {
  name = nil,
  length = 0,      -- seconds
  at = 0,          -- position in seconds, as SC last reported it
  ready = false,   -- loaded in SC
  playing = false,
  recording = false,
  waiting = false, -- armed: the take starts with the first sound
  mixing = false,  -- the mix is being saved
  busy = false,    -- SC is writing files
  can_undo = false,
  level = { 0, 0, 0, 0 },  -- what each track plays
  input = { 0, 0, 0 },     -- what a take would hold: left, right, their mean
  clip = nil,      -- what was lifted: { length, spans = one list per track }
  spans = { {}, {}, {}, {} }, -- per track, the recorded parts: { from, to }
  sliding = nil,   -- a take on its way: { tracks, from, to, by }, see Tape.slide
  muted = {},      -- track -> true
  note = nil,      -- a message on the page until the next input
  choosing = false, -- a list has the screen
  redraw = function() end, -- set by the script: something changed
}

local ending = nil     -- how far a take had come that has just ended
local on_time = false  -- the take that has just ended did so on a line
local backwards = false -- the running take goes backwards
local take_from = nil  -- where the last take began, until a stop has returned there
local returning = false -- the stop that was asked for goes back to it
local before = nil     -- spans of the last take's tracks before it, for undo
local taken = {}       -- what the running take covers so far
local stop_at = nil    -- where the tape goes once it has stopped
local take_at = nil    -- how far the running take has been drawn
local seek_clock = nil
local doomed = nil     -- a tape to delete once SC has let go of it
local GRIDS = { 0, 4, 1, 1 / 2, 1 / 4 } -- in beats; the second is a bar
local SLOWEST = 25     -- percent of normal speed
local loading = false  -- the mix is being set from tape.lua
local sent = {}        -- the machine's controls as SC has them

local function dir_of(name) return _path.audio .. "fx/tapes/" .. name .. "/" end
local function exists(id) return params.lookup[id] ~= nil end
local function silently(id, v) if exists(id) then params:set(id, v, true) end end

--- The level to show for a track: what it would record while it is chosen
-- and the tape is stopped or recording, otherwise what it plays.
function Tape.meter(i)
  local target = Tape.target()
  if Tape.recording or not Tape.playing then
    if #target == 1 and target[1] == i then return Tape.input[3] end
    if #target == 2 and target[1] == i then return Tape.input[1] end
    if #target == 2 and target[2] == i then return Tape.input[2] end
  end
  return Tape.level[i]
end

--- The level a take waits for, or nil if it starts at once.
function Tape.threshold()
  if params:get("fxh_tape_start") == 2 then return util.dbamp(params:get("fxh_tape_threshold")) end
end

--- The tracks the next take goes to.
function Tape.target() return TARGETS[params:get("fxh_tape_target")] end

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

-- Would a tape of this length, or this many tracks of a clip, leave the device
-- enough memory? There is no swap on norns, so running out stops everything.
local function fits(length, clip_tracks)
  local f = io.open("/proc/meminfo")
  local free = f and tonumber(f:read("a"):match("MemAvailable:%s*(%d+)"))
  if f then f:close() end
  if not free then return true end
  local function kb(seconds, tracks) return seconds * 48000 * 4 * (tracks or TRACKS) / 1024 end
  if clip_tracks then return free - kb(length, clip_tracks) >= RESERVE / 2 end
  if Tape.ready then free = free + kb(Tape.length) end -- given back first
  return free - kb(length) >= RESERVE
end

----------------------------------------------------------------------------
-- where the tracks hold recordings

-- add a part to a list, joining what it touches
local function add_span(list, from, to)
  if to <= from then return list end
  local out = {}
  for _, s in ipairs(list) do
    if s[2] < from or s[1] > to then
      table.insert(out, s)
    else
      from, to = math.min(from, s[1]), math.max(to, s[2])
    end
  end
  table.insert(out, { from, to })
  table.sort(out, function(a, b) return a[1] < b[1] end)
  return out
end

-- Lay a part over a list as a take of its own: it joins what it overlaps, but
-- not what it only touches. So takes that follow each other stay apart, and a
-- split stays one.
local function lay_span(list, from, to)
  local hair = 0.001
  local out = {}
  for _, s in ipairs(list) do
    if s[2] <= from + hair then
      from = math.max(from, s[2])
      table.insert(out, s)
    elseif s[1] >= to - hair then
      to = math.min(to, s[1])
      table.insert(out, s)
    else
      from, to = math.min(from, s[1]), math.max(to, s[2])
    end
  end
  if to > from then table.insert(out, { from, to }) end
  table.sort(out, function(a, b) return a[1] < b[1] end)
  return out
end

-- the list without what lies between from and to
local function cut_span(list, from, to)
  local out = {}
  for _, s in ipairs(list) do
    if s[1] < from then table.insert(out, { s[1], math.min(s[2], from) }) end
    if s[2] > to then table.insert(out, { math.max(s[1], to), s[2] }) end
  end
  return out
end

-- remember what a take or an erase on these tracks is about to change
local function keep_spans(tracks)
  before = {}
  for _, i in ipairs(tracks) do before[i] = Tape.spans[i] end
end

-- the running take has come this far
local function extend_take(to)
  if not take_at then return end
  local function add(a, b)
    taken = add_span(taken, a, b)
  end
  if backwards and to > take_at then -- round the loop
    add(params:get("fxh_tape_loop_start"), take_at)
    add(to, params:get("fxh_tape_loop_end"))
  elseif backwards then
    add(to, take_at)
  elseif to < take_at then
    add(take_at, params:get("fxh_tape_loop_end"))
    add(params:get("fxh_tape_loop_start"), to)
  else
    add(take_at, to)
  end
  for i, spans in pairs(before) do
    for _, s in ipairs(taken) do spans = lay_span(spans, s[1], s[2]) end
    Tape.spans[i] = spans
  end
  take_at = to
end

----------------------------------------------------------------------------
-- the mix, kept with the tape

--- Write the tape's length, mix and recorded parts.
function Tape.save_mix()
  if not Tape.name or not exists("fxh_tape_loop") then return end
  local t = {
    version = 1, length = Tape.length, spans = Tape.spans, returns = {}, levels = {}, pans = {},
    loop = params:get("fxh_tape_loop"),
    loop_start = params:get("fxh_tape_loop_start"),
    loop_end = params:get("fxh_tape_loop_end"),
    machine = params:string("fxh_tape_machine"),
    wear = params:get("fxh_tape_wear"),
    calibration = {},
  }
  for _, key in ipairs({ "grid", "tempo", "bar" }) do t[key] = params:get("fxh_tape_" .. key) end
  for _, c in ipairs(Machines.calibration) do t.calibration[c[1]] = params:get("fxh_tape_cal_" .. c[1]) end
  for i = 1, TRACKS do
    t.returns[i] = params:get("fxh_tape_return_" .. i)
    t.levels[i] = params:get("fxh_tape_level_" .. i)
    t.pans[i] = params:get("fxh_tape_pan_" .. i)
  end
  tab.save(t, dir_of(Tape.name) .. "tape.lua")
end

-- the machine as SC should play it; only what changed is sent
local function send_tone()
  if loading then return end
  local cal = {}
  for _, c in ipairs(Machines.calibration) do cal[c[1]] = params:get("fxh_tape_cal_" .. c[1]) end
  local tone, colour = Machines.tone(params:string("fxh_tape_machine"), cal, params:get("fxh_tape_wear") / 100)
  for key, value in pairs(tone or {}) do
    if sent[key] ~= value then
      engine.tape_tone(key, value)
      sent[key] = value
    end
  end
  if sent.colour ~= colour then
    engine.tape_colour(colour)
    sent.colour = colour
  end
end

--- Set the machine back to how it was built.
function Tape.reset_calibration()
  for _, c in ipairs(Machines.calibration) do params:lookup_param("fxh_tape_cal_" .. c[1]):set_default() end
end

local function send_loop()
  if loading or Tape.mixing then return end
  engine.tape_loop(params:get("fxh_tape_loop") - 1, params:get("fxh_tape_loop_start"), params:get("fxh_tape_loop_end"))
end

-- set a param and run its action even if the value is the same
local function apply(id, v)
  params:set(id, v, true)
  params:lookup_param(id):bang()
end

----------------------------------------------------------------------------
-- the grid: the beat of what is on the tape, counted from its start

local function beat() return 60 / params:get("fxh_tape_tempo") end

local function grid()
  local v = params:get("fxh_tape_grid")
  if v == 1 then return end
  return beat() * (v == 2 and params:get("fxh_tape_bar") or GRIDS[v])
end

--- Is there a grid?
function Tape.has_grid() return params:get("fxh_tape_grid") > 1 end

-- the line n lines on from a place, or back; between lines the next one is
-- the first. Lines are worked out from the start each time and do not drift.
local function line(at, n, unit)
  unit = unit or grid()
  local k = at / unit
  if n > 0 then return (math.floor(k + 0.001) + n) * unit end
  return (math.ceil(k - 0.001) + n) * unit
end

-- the nearest line on the tape, or the place itself without a grid
local function snap(at, unit)
  unit = unit or grid()
  if not unit then return at end
  return math.max(0, math.min(util.round(at / unit), math.floor(Tape.length / unit + 0.001)) * unit)
end

-- SC tells where a take began and ended to within a block: on the grid it is
-- the line. At the end of a loop that is where the loop starts again.
local function on_line(at)
  local place = snap(at)
  if math.abs(place - at) > 0.02 then return at end
  return place
end

--- The place that n clicks of an encoder lead to: lines of the grid, or else
-- steps of `fine` seconds, or `coarse` ones on a fast turn.
function Tape.step(at, n, fine, coarse)
  if grid() then return line(at, n) end
  return at + n * (math.abs(n) > 1 and coarse or fine)
end

--- A place as bar, beat and sixteenth.
function Tape.beats_text(at)
  local b, bar = at / beat() + 0.002, params:get("fxh_tape_bar")
  return string.format("%d.%d.%d", b // bar + 1, b // 1 % bar + 1, b % 1 * 4 // 1 + 1)
end

--- Bars that can be told apart when `width` pixels show the whole tape: their
-- places in seconds.
function Tape.bars(width)
  local unit = beat() * params:get("fxh_tape_bar")
  while unit / Tape.length * width < 4 do unit = unit * 2 end
  local out = {}
  for k = 0, math.floor(Tape.length / unit) do table.insert(out, k * unit) end
  return out
end

local function send_chop()
  engine.tape_chop(params:get("fxh_tape_chop"), CHOPS[params:get("fxh_tape_chop_size")] * beat())
end

-- With a grid, norns runs at the tape's tempo, and with it the effects that
-- follow the tempo. Not against a clock from elsewhere.
local function send_tempo()
  if loading then return end
  engine.tape_tempo(params:get("fxh_tape_tempo"), params:get("fxh_tape_bar"))
  send_chop()
  if Tape.has_grid() and exists("clock_tempo") and params:string("clock_source") == "internal" then
    params:set("clock_tempo", params:get("fxh_tape_tempo"))
  end
end

local function send_click()
  engine.tape_click(params:get("fxh_tape_click") - 1, util.dbamp(params:get("fxh_tape_click_level")))
end

local function load_mix(t)
  loading = true
  for i = 1, TRACKS do
    apply("fxh_tape_return_" .. i, t.returns and t.returns[i] or 3)
    apply("fxh_tape_level_" .. i, t.levels and t.levels[i] or 1)
    apply("fxh_tape_pan_" .. i, t.pans and t.pans[i] or 0)
  end
  -- a new tape goes on the machine that is there, an old one was clean
  if not t.new then
    params:set("fxh_tape_machine", tab.key(Machines.names, t.machine) or 1, true)
    params:set("fxh_tape_wear", t.wear or 0, true)
    for _, c in ipairs(Machines.calibration) do
      local p = params:lookup_param("fxh_tape_cal_" .. c[1])
      if t.calibration and t.calibration[c[1]] then p:set(t.calibration[c[1]], true) else p:set_default() end
    end
    params:set("fxh_tape_grid", t.grid or 1, true)
    params:set("fxh_tape_bar", t.bar or 4, true)
  end
  -- without a tempo of its own a tape starts out with that of norns
  params:set("fxh_tape_tempo", t.tempo or util.round(clock.get_tempo(), 0.1), true)
  params:set("fxh_tape_loop", t.loop or 1, true)
  params:set("fxh_tape_loop_start", t.loop_start or 0, true)
  params:set("fxh_tape_loop_end", t.loop_end or t.length, true)
  loading = false
  send_tone()
  send_tempo()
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
  before, take_at, ending = nil, nil, nil
  take_from, returning, stop_at, Tape.sliding = nil, false, nil, nil
  for i = 1, TRACKS do
    -- a tape from before the parts were kept: all of a track that has a file
    local whole = util.file_exists(dir_of(name) .. i .. ".wav") and { { 0, t.length } } or {}
    Tape.spans[i] = t.spans and t.spans[i] or whole
    if exists("fxh_tape_mute_" .. i) then params:set("fxh_tape_mute_" .. i, 0) end
  end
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
  -- not util.make_dir, which does not quote: "tape 1" would make two
  -- directories. Tape.clean leaves nothing in a name that needs escaping.
  _norns.execute('mkdir -p "' .. dir_of(name) .. '"')
  tab.save({ version = 1, length = length, new = true }, dir_of(name) .. "tape.lua")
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
  Tape.spans = { {}, {}, {}, {} }
  Tape.name, Tape.length, Tape.at = nil, 0, 0
  silently("fxh_tape_name", "")
  engine.tape_close()
end

----------------------------------------------------------------------------
-- transport

-- the params follow what SC reports, whoever asked for it
local function show()
  silently("fxh_tape_play", Tape.playing and 1 or 0)
  silently("fxh_tape_rec", (Tape.recording or Tape.waiting) and 1 or 0)
end

local function loaded()
  if Tape.ready then return true end
  Tape.note = Tape.name and "loading" or "no tape"
  show()
  return false
end

--- The tape's speed: 1 is normal, below 0 is backwards.
function Tape.speed()
  return params:get("fxh_tape_speed") / 100 * (params:get("fxh_tape_reverse") == 2 and -1 or 1)
end

--- Would this speed have to wait until the take is over? A take can change its
-- speed but not its direction, and one that has not begun yet neither.
function Tape.speed_waits()
  return Tape.waiting or Tape.mixing or Tape.recording and (Tape.speed() < 0) ~= ((sent.speed or 1) < 0)
end

local function send_speed()
  if Tape.speed_waits() then return end
  local speed = Tape.speed()
  if sent.speed ~= speed then
    engine.tape_speed(speed)
    sent.speed = speed
  end
end

--- Turn the speed as one range, from backwards through slow to forwards. It
-- stops at normal speed on the way.
function Tape.turn_speed(d)
  local percent = util.round(Tape.speed() * 100)
  local at = percent > 0 and percent - SLOWEST or percent + SLOWEST - 1
  at = util.clamp(at + d, SLOWEST - 201, 200 - SLOWEST)
  local to = at >= 0 and at + SLOWEST or at - SLOWEST + 1
  for _, normal in ipairs({ 100, -100 }) do
    if (percent < normal and to > normal) or (percent > normal and to < normal) then to = normal break end
  end
  params:set("fxh_tape_speed", math.abs(to))
  params:set("fxh_tape_reverse", to < 0 and 2 or 1)
end

-- backwards from the start of the tape means from its end
local function ready_to_start()
  if not loaded() then return false end
  if not Tape.playing and Tape.speed() < 0 and Tape.at < 0.05 and params:get("fxh_tape_loop") == 1 then
    Tape.at = Tape.length - 0.01
  end
  return true
end

function Tape.play() if ready_to_start() then engine.tape_play(Tape.at) end end

--- Stop. The first stop after a take, or in the middle of one, goes back to
-- where it began, so that the next play is heard from there.
function Tape.stop()
  returning = Tape.playing and take_from ~= nil
  engine.tape_stop()
end

function Tape.toggle()
  if Tape.mixing then
    engine.tape_mix("", 0, 0)
    Tape.note = "mix not saved"
    return
  end
  if Tape.playing then Tape.stop() else Tape.play() end
end

-- the grid a take on a running tape begins and ends on, or nil
local function punch_grid()
  return Tape.playing and params:get("fxh_tape_punch") == 2 and grid() or nil
end

--- Begin or end a take. With a grid and the tape running that happens at the
-- next line; ending it a second time ends it at once.
function Tape.record(on)
  if not on then
    local line = Tape.recording and not Tape.closing and punch_grid()
    Tape.closing = line and true or false
    engine.tape_rec(0, 0, 0, 0, line or 0)
    show() -- the param stays on until the line
    return
  end
  if not ready_to_start() then return end
  if Tape.mixing then
    Tape.note = "saving the mix"
    show()
    return
  end
  local target = Tape.target()
  -- a stereo take is heard as it was recorded
  if #target == 2 then
    params:set("fxh_tape_pan_" .. target[1], -1)
    params:set("fxh_tape_pan_" .. target[2], 1)
  end
  -- counted in, a take begins on a beat
  local count = 0
  if not Tape.playing and not Tape.threshold() then
    count = (params:get("fxh_tape_count") - 1) * params:get("fxh_tape_bar")
    if count > 0 then Tape.at = math.min(snap(Tape.at, beat()), Tape.length - 0.01) end
  end
  Tape.counting = count > 0
  local line = not Tape.threshold() and punch_grid()
  Tape.punching = line and true or false
  engine.tape_rec(1, Tape.at, Tape.threshold() or 0, count, line or 0)
end

--- Go to a position. While the tape plays SC is asked once the encoder has
-- rested a moment, and a running take is left alone: a jump would end it.
function Tape.locate(seconds)
  if not Tape.name or Tape.recording or Tape.mixing then return end
  -- a tape that stands waiting would start from the old place
  if Tape.waiting and not Tape.playing then Tape.record(false) end
  take_from = nil
  Tape.at = util.clamp(seconds, 0, math.max(0, Tape.length - 0.01))
  if not Tape.playing then return end
  if seek_clock then clock.cancel(seek_clock) end
  seek_clock = clock.run(function()
    clock.sleep(0.15)
    seek_clock = nil
    if Tape.playing and not Tape.recording then engine.tape_play(Tape.at) end
  end)
end

--- Jump to the next line of the grid, or the one before; without a grid by a
-- second. While the tape plays the last line has only just gone by when a
-- second jump back is asked for, so that one counts from a little earlier.
function Tape.jump(n)
  local at, unit = Tape.at, grid()
  if unit and n < 0 and Tape.playing then at = math.max(0, at - math.min(0.3, unit / 2)) end
  Tape.locate(Tape.step(at, n, 1, 1))
end

--- Go to a position by hand: a stopped tape is heard on its way there.
function Tape.scrub(seconds)
  local from = Tape.at
  Tape.locate(seconds)
  if not Tape.ready or Tape.playing or Tape.recording or Tape.mixing or params:get("fxh_tape_scrub") == 1 then return end
  if Tape.at ~= from then engine.tape_scrub(from, Tape.at) end
end

--- Go to the end of the last take on the tape, and stop there.
function Tape.to_end()
  if not Tape.name or Tape.recording or Tape.mixing then return end
  local last = 0
  for i = 1, TRACKS do
    for _, s in ipairs(Tape.spans[i]) do last = math.max(last, s[2]) end
  end
  if last == 0 then return end
  if grid() then last = line(last - 0.03, 1) end
  if Tape.playing then
    stop_at = last
    engine.tape_stop()
  else
    Tape.locate(last)
  end
end

function Tape.undo()
  if Tape.recording or Tape.busy or Tape.mixing or not Tape.can_undo then
    Tape.note = "nothing to undo"
    return
  end
  engine.tape_undo()
  for i, spans in pairs(before or {}) do before[i], Tape.spans[i] = Tape.spans[i], spans end
  Tape.save_mix()
  Tape.note = "last take swapped"
end

--- Blank the tracks that are set to be recorded. Undo brings them back.
function Tape.erase()
  if not loaded() then return end
  if Tape.recording or Tape.busy or Tape.mixing then
    Tape.note = Tape.mixing and "saving the mix" or "still recording"
    return
  end
  local target = Tape.target()
  keep_spans(target)
  for _, i in ipairs(target) do Tape.spans[i] = {} end
  engine.tape_erase(target[1], target[2] or 0)
  Tape.note = "erased " .. params:string("fxh_tape_target")
end

-- the take under the head on these tracks, or nil; of a pair, both sides
local function take_here(tracks)
  local from, to
  local at = Tape.at + 0.0005 -- a place on a split belongs to what follows it
  for _, i in ipairs(tracks) do
    for _, s in ipairs(Tape.spans[i]) do
      if at >= s[1] and at < s[2] then
        from, to = math.min(from or s[1], s[1]), math.max(to or s[2], s[2])
      end
    end
  end
  return from, to
end

--- What lift would take, in seconds: the loop while it is on, otherwise the
-- take under the head on the chosen tracks, or on those given. Nil if there is
-- none.
function Tape.selection(tracks)
  if not Tape.name then return end
  if params:get("fxh_tape_loop") == 2 then
    return params:get("fxh_tape_loop_start"), math.min(params:get("fxh_tape_loop_end"), Tape.length)
  end
  return take_here(tracks or Tape.target())
end

local function can_edit()
  if not loaded() then return false end
  if Tape.recording or Tape.busy or Tape.mixing then
    Tape.note = Tape.mixing and "saving the mix" or Tape.busy and "still saving" or "still recording"
    return false
  end
  return true
end

--- Take the selection into the clip; unless it is a copy, off the tape. With
-- all, from every track.
function Tape.lift(copy, all)
  if not can_edit() then return end
  local target = all and ALL or Tape.target()
  local from, to = Tape.selection(target)
  if not from then
    Tape.note = "no recording at the head"
    return
  elseif not fits(to - from, #target) then
    Tape.note = "not enough memory"
    return
  end
  local clip = { length = to - from, spans = {}, tracks = target }
  for k, i in ipairs(target) do
    clip.spans[k] = {}
    for _, s in ipairs(Tape.spans[i]) do
      local a, b = math.max(s[1], from), math.min(s[2], to)
      if b > a then table.insert(clip.spans[k], { a - from, b - from }) end
    end
  end
  Tape.clip = clip
  if not copy then
    keep_spans(target)
    for _, i in ipairs(target) do Tape.spans[i] = cut_span(Tape.spans[i], from, to) end
  end
  Tape.busy = true
  engine.tape_lift(all and -1 or target[1], target[2] or 0, from, to, copy and 0 or 1)
  Tape.note = (copy and "copied" or "lifted") .. (all and " all tracks" or "")
end

--- Put the clip where the tape is. A stopped tape moves to its end, so that
-- dropping again repeats it: with a grid, to the first line after it, so that
-- a take which ended a little early or late repeats in time. A clip of all
-- tracks goes back to all of them; with merge, any clip is mixed onto the
-- chosen ones.
function Tape.drop(merge)
  if not can_edit() then return end
  local clip, target = Tape.clip, Tape.target()
  if not clip then
    Tape.note = "nothing lifted yet"
    return
  end
  merge = merge and #clip.spans > #target
  if not merge and #clip.spans == TRACKS then target = ALL end
  if not merge and #clip.spans > #target then
    Tape.note = "clip is stereo: 1+2, 3+4"
    return
  elseif merge and not fits(clip.length, #target) then
    Tape.note = "not enough memory"
    return
  end
  local at = math.min(snap(Tape.at), Tape.length - 0.01)
  local to = math.min(at + clip.length, Tape.length)
  keep_spans(target)
  for k, i in ipairs(target) do
    local list = cut_span(Tape.spans[i], at, to)
    local parts = clip.spans[k] or clip.spans[1]
    if merge then
      parts = {}
      for n, spans in ipairs(clip.spans) do
        for _, s in ipairs(Tape.muted[clip.tracks[n]] and {} or spans) do parts = lay_span(parts, s[1], s[2]) end
      end
    end
    for _, s in ipairs(parts) do list = lay_span(list, at + s[1], math.min(at + s[2], to)) end
    Tape.spans[i] = list
  end
  Tape.busy = true
  engine.tape_drop(target[1], target[2] or 0, at, merge and 1 or 0)
  if merge then Tape.note = "merged onto " .. params:string("fxh_tape_target") end
  if not Tape.playing then Tape.locate(grid() and line(to - 0.03, 1) or to) end
end

-- The takes around a place on a track: the one it is in, or else the last one
-- before it and the first one after it, as places in the list.
local function around(list, at)
  local prev, next
  for k, s in ipairs(list) do
    if at > s[1] + 0.002 and at < s[2] - 0.002 then return k end
    if s[2] <= at + 0.002 then prev = k elseif not next then next = k end
  end
  return nil, prev, next
end

--- What Tape.split would do where the tape is: "split" a take, "join" the two
-- on either side, or nil.
function Tape.split_action()
  if not Tape.name then return end
  local at, join = snap(Tape.at), nil
  for _, i in ipairs(Tape.target()) do
    local inside, prev, next = around(Tape.spans[i], at)
    if inside then return "split" end
    if prev and next then join = "join" end
  end
  return join
end

--- Split the take under the head in two, or join the takes on either side of
-- it. This changes what lift and slide take for one piece, not the sound.
function Tape.split()
  if not can_edit() then return end
  local action, at = Tape.split_action(), snap(Tape.at)
  if not action then
    Tape.note = "nothing to split or join"
    return
  end
  for _, i in ipairs(Tape.target()) do
    local list = { table.unpack(Tape.spans[i]) } -- undo may hold the old one
    local inside, prev, next = around(list, at)
    if action == "split" and inside then
      local s = list[inside]
      list[inside] = { s[1], at }
      table.insert(list, inside + 1, { at, s[2] })
    elseif action == "join" and prev and next then
      list[prev] = { list[prev][1], list[next][2] }
      table.remove(list, next)
    end
    Tape.spans[i] = list
  end
  Tape.save_mix()
  Tape.note = action == "split" and "split" or "joined"
end

--- Move the take under the head by n clicks, as far as its neighbours. Only the
-- picture moves until Tape.slide_done: each move is written to disk.
function Tape.slide(n)
  local s = Tape.sliding
  if not s then
    if not can_edit() then return end
    local tracks = Tape.target()
    local from, to = take_here(tracks)
    if not from then
      Tape.note = "no recording at the head"
      return
    end
    -- the takes on both tracks of a pair can overlap: they go together
    local lo, hi, grown
    repeat
      lo, hi, grown = 0, Tape.length, false
      for _, i in ipairs(tracks) do
        for _, x in ipairs(Tape.spans[i]) do
          if x[2] <= from + 0.0005 then lo = math.max(lo, x[2])
          elseif x[1] >= to - 0.0005 then hi = math.min(hi, x[1])
          elseif x[1] < from or x[2] > to then
            from, to, grown = math.min(from, x[1]), math.max(to, x[2]), true
          end
        end
      end
    until not grown
    s = { tracks = tracks, from = from, to = to, by = 0, lo = lo - from, hi = hi - to }
    Tape.sliding = s
  end
  local by = util.clamp(Tape.step(s.from + s.by, n, 0.01, 0.1) - s.from, s.lo, s.hi)
  -- a stopped tape goes along, so that the take stays under the head
  if not Tape.playing then Tape.at = util.clamp(Tape.at + by - s.by, 0, Tape.length - 0.01) end
  s.by = by
end

--- Where a recorded part of a track is shown while it slides.
function Tape.slid(i, span)
  local s = Tape.sliding
  if s and tab.contains(s.tracks, i) and span[1] >= s.from - 0.0005 and span[2] <= s.to + 0.0005 then return s.by end
  return 0
end

--- Put the take that slides where it is now.
function Tape.slide_done()
  local s = Tape.sliding
  if not s then return end
  if math.abs(s.by) < 0.001 or not can_edit() then
    Tape.sliding = nil
    return
  end
  keep_spans(s.tracks)
  for _, i in ipairs(s.tracks) do
    local list = {}
    for k, x in ipairs(Tape.spans[i]) do
      local by = Tape.slid(i, x)
      list[k] = { x[1] + by, x[2] + by }
    end
    Tape.spans[i] = list
  end
  Tape.sliding = nil
  Tape.busy = true
  engine.tape_slide(s.tracks[1], s.tracks[2] or 0, s.from, s.to, s.from + s.by)
end

--- Move the loop along the tape by its own length, forwards or back. While the
-- tape plays it goes on at the same place within the loop.
function Tape.shift_loop(n)
  if not Tape.name then return end
  if Tape.recording or Tape.waiting or Tape.mixing then
    Tape.note = Tape.mixing and "saving the mix" or "still recording"
    return
  end
  local from, to = params:get("fxh_tape_loop_start"), params:get("fxh_tape_loop_end")
  local by = n * (to - from)
  if from + by < -0.001 or to + by > Tape.length + 0.001 then return end
  params:set("fxh_tape_loop_start", math.max(0, from + by), true)
  params:set("fxh_tape_loop_end", math.min(Tape.length, to + by), true)
  send_loop()
  if not Tape.playing and Tape.at >= from - 0.001 and Tape.at < to then Tape.locate(Tape.at + by) end
end

--- Move a loop point by n clicks of an encoder; the two keep a little apart.
function Tape.move_loop(point, n)
  if not Tape.name then return end
  local from, to = params:get("fxh_tape_loop_start"), params:get("fxh_tape_loop_end")
  if point == "start" then
    params:set("fxh_tape_loop_start", util.clamp(Tape.step(from, n, 0.1, 0.5), 0, math.max(0, to - 0.1)))
  else
    params:set("fxh_tape_loop_end", util.clamp(Tape.step(to, n, 0.1, 0.5), from + 0.1, Tape.length))
  end
end

--- Put a loop point where the tape is. A point past the other one takes the
-- whole rest of the tape with it.
function Tape.loop_here(point)
  if not Tape.name then return end
  local at = snap(Tape.at)
  if point == "start" then
    at = math.min(at, Tape.length - 0.1)
    if params:get("fxh_tape_loop_end") < at + 0.1 then params:set("fxh_tape_loop_end", Tape.length) end
    params:set("fxh_tape_loop_start", at)
  else
    at = math.max(at, 0.1)
    if params:get("fxh_tape_loop_start") > at - 0.1 then params:set("fxh_tape_loop_start", 0) end
    params:set("fxh_tape_loop_end", at)
  end
end

--- Play the tape and save what is heard to dust/audio/fx/mixes: the loop if it
-- is on, otherwise from the first take that is heard to the end of the last.
function Tape.save_mix_file()
  if not can_edit() then return end
  if Tape.waiting then Tape.record(false) end
  local from, to
  if params:get("fxh_tape_loop") == 2 then
    from, to = Tape.selection()
  else
    for i = 1, TRACKS do
      if not Tape.muted[i] and params:get("fxh_tape_return_" .. i) > 1 then
        for _, s in ipairs(Tape.spans[i]) do from, to = math.min(from or s[1], s[1]), math.max(to or 0, s[2]) end
      end
    end
  end
  if not from then
    Tape.note = "nothing to hear on the tape"
    return
  end
  local dir = _path.audio .. "fx/mixes/"
  _norns.execute('mkdir -p "' .. dir .. '"')
  local n = 1
  while util.file_exists(dir .. Tape.name .. " " .. n .. ".wav") do n = n + 1 end
  Tape.mixing = true
  engine.tape_mix(dir .. Tape.name .. " " .. n .. ".wav", from, to)
end

-- what SC reports: /fx/tape/<event>
local events = {
  pos = function(a)
    local at = tonumber(a[1]) or 0
    if not seek_clock then Tape.at = at end
    extend_take(at)
    for i = 1, TRACKS do Tape.level[i] = tonumber(a[i + 1]) or 0 end
  end,
  input = function(a)
    for i = 1, 3 do Tape.input[i] = tonumber(a[i]) or 0 end
  end,
  playing = function(a)
    Tape.playing = a[1] == 1
    if not Tape.playing then
      Tape.level = { 0, 0, 0, 0 }
      if returning and take_from then Tape.at = take_from end
      if stop_at then Tape.at = stop_at end
      take_from, returning, stop_at = nil, false, nil
    end
    show()
  end,
  recording = function(a)
    Tape.recording = a[1] == 1
    if Tape.recording then
      keep_spans(Tape.target())
      taken = {}
      Tape.sliding = nil
      take_at, ending = tonumber(a[2]) or Tape.at, nil
      if Tape.punching then take_at = on_line(take_at) end
      take_from, backwards = take_at, (sent.speed or 1) < 0
    else
      take_at, ending = nil, take_at
      if Tape.closing then on_time, Tape.closing = true, false end
      send_speed()
    end
    show()
  end,
  -- the exact end of a take: positions come only 15 times a second
  punched = function(a)
    local to = tonumber(a[1])
    if not ending or not to then return end
    if on_time then to, on_time = on_line(to), false end
    local looped = params:get("fxh_tape_loop") == 2
    if looped and backwards then
      to = math.max(to, params:get("fxh_tape_loop_start"))
    elseif looped and ending <= params:get("fxh_tape_loop_end") then
      to = math.min(to, params:get("fxh_tape_loop_end"))
    end
    take_at = ending
    extend_take(to)
    take_at, ending = nil, nil
  end,
  waiting = function(a)
    Tape.waiting = a[1] == 1
    if not Tape.waiting then Tape.counting, Tape.punching = false, false end
    send_speed()
    show()
  end,
  busy = function(a) Tape.busy = a[1] == 1 end,
  mixing = function(a)
    Tape.mixing = a[1] == 1
    if not Tape.mixing and Tape.ready then -- what was held back
      send_loop()
      send_speed()
    end
  end,
  mixed = function(a) Tape.note = "saved " .. (tostring(a[1]):match("([^/]+)$") or "mix") end,
  undo = function(a)
    Tape.can_undo = a[1] == 1
    if Tape.can_undo then Tape.save_mix() end
  end,
  renamed = function(a)
    local name = tostring(a[1]):match("([^/]+)/?$")
    if Tape.name and name then
      Tape.name = name
      silently("fxh_tape_name", name)
      Tape.save_mix()
    end
  end,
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
    if name then Tape.create(name, LENGTHS[params:get("fxh_tape_new_length")]) end
    Tape.redraw()
  end, "tape " .. n, "new tape")
end

function Tape.ask_delete()
  if not Tape.name then return end
  local yes = "delete " .. Tape.name
  list({ "keep " .. Tape.name, yes }, function(entry) if entry == yes then Tape.delete() end end)
end

function Tape.ask_rename()
  if not loaded() then return end
  require('textentry').enter(function(name)
    name = name and Tape.clean(name)
    if name and name ~= Tape.name then
      if util.file_exists(dir_of(name)) then
        Tape.note = name .. " exists"
      else
        engine.tape_rename(dir_of(name))
      end
    end
    Tape.redraw()
  end, Tape.name, "rename tape")
end

--- Load one of the tapes, listed with their lengths.
function Tape.choose()
  local entries, names = {}, {}
  for _, name in ipairs(Tape.list()) do
    local t = tab.load(dir_of(name) .. "tape.lua")
    local length = type(t) == "table" and tonumber(t.length) or 0
    local entry = string.format("%s  %d:%02d", name, length // 60, length % 60)
    table.insert(entries, entry)
    names[entry] = name
  end
  if #entries == 0 then
    Tape.note = "no tapes yet"
    return
  end
  list(entries, function(entry)
    if names[entry] and names[entry] ~= Tape.name then Tape.open(names[entry]) end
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

-- What a MIDI button can do, in a group of its own. norns maps no trigger
-- params, only binary ones that behave like one. An option mapped to a button
-- goes back when the button is let go, so what has two or more states has a
-- button here that steps through them.
local function flip(id)
  return function() params:set(id, params:get(id) % 2 + 1) end
end

local slide_clock = nil

-- Each press moves the take a step; it is put down once the presses stop.
local function nudge(n)
  Tape.slide(n)
  if slide_clock then clock.cancel(slide_clock) end
  slide_clock = clock.run(function()
    clock.sleep(0.6)
    slide_clock = nil
    Tape.slide_done()
    Tape.redraw()
  end)
end

local BUTTONS = {
  { "rewind", "back to start", function() Tape.locate(0) end },
  { "last", "end of last take", function() Tape.to_end() end },
  { "prev", "previous line", function() Tape.jump(-1) end },
  { "next", "next line", function() Tape.jump(1) end },
  { "turn", "forwards / backwards", flip("fxh_tape_reverse") },
  { "loop_flip", "loop on / off", flip("fxh_tape_loop") },
  { "loop_in", "loop starts here", function() Tape.loop_here("start") end },
  { "loop_out", "loop ends here", function() Tape.loop_here("end") end },
  { "loop_prev", "move loop back", function() Tape.shift_loop(-1) end },
  { "loop_next", "move loop on", function() Tape.shift_loop(1) end },
  { "lift", "lift", function() Tape.lift() end },
  { "copy", "copy", function() Tape.lift(true) end },
  { "drop", "drop", function() Tape.drop() end },
  { "lift_all", "lift all tracks", function() Tape.lift(false, true) end },
  { "merge", "merge drop", function() Tape.drop(true) end },
  { "split", "split / join", function() Tape.split() end },
  { "slide_prev", "slide take back", function() nudge(-1) end, slides = true },
  { "slide_next", "slide take on", function() nudge(1) end, slides = true },
  { "undo", "undo / redo", function() Tape.undo() end },
  { "erase", "erase track", function() Tape.erase() end },
  { "save_mix", "save mix as file", function() Tape.save_mix_file() end },
}

local function add_buttons()
  params:add_group("fxh_tape_buttons", "tape buttons", 4 + #TARGETS + #BUTTONS)
  toggle("fxh_tape_play", "play / stop", function(v)
    if Tape.mixing then Tape.toggle() elseif v == 1 then Tape.play() else Tape.stop() end
  end)
  toggle("fxh_tape_rec", "record", function(v) Tape.record(v == 1) end)
  -- held: on for as long as the button is down
  for _, x in ipairs({ { "chop", send_chop }, { "break", function(v) engine.tape_break(v) end } }) do
    local id = "fxh_tape_" .. x[1]
    params:add_binary(id, x[1] .. " (hold)", "momentary", 0)
    params:set_save(id, false)
    params:set_action(id, x[2])
  end
  local function button(key, name, fn, slides)
    local id = "fxh_tape_" .. key
    params:add_binary(id, name, "trigger", 0)
    params:set_save(id, false)
    params:set_action(id, function()
      if not slides then Tape.slide_done() end
      Tape.note = nil
      fn()
      Tape.redraw()
    end)
  end
  for i, name in ipairs(TARGET_NAMES) do
    button("pick_" .. i, "record to " .. name, function() params:set("fxh_tape_target", i) end)
  end
  for _, b in ipairs(BUTTONS) do button(b[1], b[2], b[3], b.slides) end
end

function Tape.add_params()
  local seconds = controlspec.new(0, LENGTHS[#LENGTHS], 'lin', 0, 0, "s", 0.1 / LENGTHS[#LENGTHS])
  local function seconds_text(p) return string.format("%.2f s", p:get()) end
  params:add_group("fxh_tape", "tape", 26 + #Machines.calibration + TRACKS * 4)
  trigger("fxh_tape_choose", "load tape...", Tape.choose)
  trigger("fxh_tape_new", "new tape...", Tape.ask_new)
  params:add_option("fxh_tape_new_length", "new tape length", LENGTH_NAMES, 4)
  trigger("fxh_tape_rename", "rename tape...", Tape.ask_rename)
  trigger("fxh_tape_delete", "delete tape...", Tape.ask_delete)
  params:add_option("fxh_tape_target", "record to", TARGET_NAMES, 1)
  params:set_action("fxh_tape_target", function(v) engine.tape_arm(TARGETS[v][1], TARGETS[v][2] or 0) end)
  params:add_option("fxh_tape_mode", "record mode", { "replace", "add" }, 2)
  params:set_action("fxh_tape_mode", function(v) engine.tape_add(v - 1) end)
  params:add_control("fxh_tape_speed", "speed", controlspec.new(SLOWEST, 200, 'lin', 1, 100, "%", 1 / (200 - SLOWEST)))
  params:add_option("fxh_tape_reverse", "reverse", { "off", "on" }, 1)
  for _, id in ipairs({ "fxh_tape_speed", "fxh_tape_reverse" }) do
    params:set_action(id, send_speed)
    params:set_save(id, false) -- a tape starts out at normal speed
  end
  params:add_option("fxh_tape_start", "take starts", { "at once", "on signal" }, 1)
  params:add_control("fxh_tape_threshold", "signal level", controlspec.new(-60, 0, 'lin', 1, -40, "dB", 1 / 60))
  params:add_option("fxh_tape_grid", "grid", { "off", "bar", "beat", "1/2 beat", "1/4 beat" }, 1)
  params:add_control("fxh_tape_tempo", "tape tempo", controlspec.new(30, 300, 'lin', 0.1, 120, "bpm", 1 / 270))
  params:add_number("fxh_tape_bar", "beats per bar", 1, 12, 4)
  for _, id in ipairs({ "fxh_tape_grid", "fxh_tape_tempo", "fxh_tape_bar" }) do
    params:set_action(id, send_tempo)
    params:set_save(id, false) -- kept with the tape
  end
  params:add_option("fxh_tape_punch", "takes begin and end", { "at once", "on the grid" }, 2)
  params:add_option("fxh_tape_count", "count in", { "off", "1 bar", "2 bars" }, 1)
  params:add_option("fxh_tape_click", "click", { "off", "on" }, 1)
  params:add_control("fxh_tape_click_level", "click level", controlspec.new(-40, 0, 'lin', 1, -12, "dB", 1 / 40))
  params:set_action("fxh_tape_click", send_click)
  params:set_action("fxh_tape_click_level", send_click)
  params:add_option("fxh_tape_scrub", "hear the tape when moving it", { "off", "on" }, 2)
  params:add_option("fxh_tape_chop_size", "chop size", { "1 beat", "1/2 beat", "1/4 beat", "1/8 beat" }, 3)
  params:set_action("fxh_tape_chop_size", send_chop)
  params:add_option("fxh_tape_loop", "loop", { "off", "on" }, 1)
  params:add_control("fxh_tape_loop_start", "loop start", seconds, seconds_text)
  params:add_control("fxh_tape_loop_end", "loop end", seconds, seconds_text)
  -- from here on what is kept with the tape, not in a PSET
  for _, id in ipairs({ "fxh_tape_loop", "fxh_tape_loop_start", "fxh_tape_loop_end" }) do
    params:set_action(id, send_loop)
    params:set_save(id, false)
  end
  params:add_option("fxh_tape_machine", "machine", Machines.names, 1)
  params:add_control("fxh_tape_wear", "wear", controlspec.new(0, 100, 'lin', 1, 0, "%", 2 / 100))
  local tones = { "fxh_tape_machine", "fxh_tape_wear" }
  for _, c in ipairs(Machines.calibration) do
    local id = "fxh_tape_cal_" .. c[1]
    if c[4] then params:add_option(id, c[2], c[3], c[4]) else params:add_control(id, c[2], c[3]) end
    table.insert(tones, id)
  end
  for _, id in ipairs(tones) do
    params:set_action(id, send_tone)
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
    track("level", "level", function(v) return Tape.muted[i] and 0 or v end)
    params:add_control("fxh_tape_pan_" .. i, "track " .. i .. " pan", controlspec.new(-1, 1, 'lin', 0.01, 0))
    track("pan", "pan")
    toggle("fxh_tape_mute_" .. i, "track " .. i .. " mute", function(v)
      Tape.muted[i] = v == 1 or nil
      params:lookup_param("fxh_tape_level_" .. i):bang()
    end)
  end
  -- which tape was loaded, for the script's PSET
  params:add_text("fxh_tape_name", "loaded tape", "")
  params:hide("fxh_tape_name")
  add_buttons()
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
  send_speed()
  send_tempo()
  send_click()
  local name = Tape.clean(params:get("fxh_tape_name"))
  if name and util.file_exists(dir_of(name)) then Tape.open(name) end
end

--- For the script's cleanup. norns has freed the engine by then, which ends
-- and saves a running take by itself.
function Tape.reset()
  Tape.save_mix()
  if seek_clock then clock.cancel(seek_clock) end
  if slide_clock then clock.cancel(slide_clock) end
  slide_clock = nil
  seek_clock, doomed, before, take_at, ending = nil, nil, nil, nil, nil
  take_from, returning, backwards = nil, false, false
  stop_at, taken, Tape.sliding = nil, {}, nil
  Tape.spans, Tape.muted, Tape.clip = { {}, {}, {}, {} }, {}, nil
  sent = {}
  for name in pairs(events) do Meter.handle("/fx/tape/" .. name, nil) end
  Tape.name, Tape.length, Tape.at, Tape.note = nil, 0, 0, nil
  Tape.ready, Tape.playing, Tape.recording = false, false, false
  Tape.busy, Tape.can_undo, Tape.choosing, Tape.waiting, Tape.mixing = false, false, false, false, false
  Tape.counting, Tape.punching, Tape.closing, on_time = false, false, false, false
  Tape.level, Tape.input = { 0, 0, 0, 0 }, { 0, 0, 0 }
  Tape.redraw = function() end
end

return Tape
