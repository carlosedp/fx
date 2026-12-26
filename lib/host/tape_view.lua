-- The fx host script's pages for its tape (tape.lua).
--
-- TAPE, the deck: reels, tape and heads, what K2 and K3 do, the level a take would get, and a
-- lane per track with its recorded parts, the loop and the head.
--
--   E2        move along the tape          K1 + E2   loop start
--   E3        track to record             K1 + E3   loop end
--   K2        play / stop, held: from the start
--   K3        record on / off, or wait for a signal; one step
--             before track 1, on the tape, its menu
--   E3 one step past 3+4 is for editing: K2 lifts, K3 drops, E3 further to
--             the right goes round the tracks.
--             There K1 + K2 splits or joins, K1 + E2 slides a take and
--             K1 + E3 moves the loop along by its length
--   K1 + E1   speed, through slow into backwards
--   K1 + K2   loop on / off
--   K1 + K3   undo the last take, and redo it
--
-- TRACKS, the tape's mixer, with the gestures of MIX:
--
--   E2 track, E3 level, K1 + E3 pan, K2 where it plays, K3 mute;
--   held, K1 + K2 is break and K1 + K3 chop; K1 + E2 sets its size

local Meter = require 'fx/lib/meter'
local Player = require 'fx/lib/host/player'
local Tape = require 'fx/lib/host/tape'
local Machines = require 'fx/lib/host/machines'

local TRACKS = 4
local HOLD = 0.5 -- seconds K2 is held to go back to the start

local held = false -- K1
-- true from the moment K1 goes down, see Player
local function alt() return held or (_menu ~= nil and _menu.alt == true) end

local function clock_text(s)
  -- in tenths, so that 59.96 does not read 0:60.0
  local t = math.floor(math.max(0, s) * 10 + 0.001)
  return string.format("%d:%02d.%d", t // 600, t // 10 % 60, t % 10)
end

----------------------------------------------------------------------------
-- the tape menu: over the deck, opened with K3 on the tape

local menu = nil -- the selected row while it is open
local on = "tracks" -- where E3 is: "tape", "tracks" or "edit"

local sub = nil -- the menu shows this part of it: "calibrate" or "grid"
local parent = nil -- the row it was opened from

local function calibration_rows()
  local rows = {}
  for _, c in ipairs(Machines.settings(params:string("fxh_tape_machine"))) do table.insert(rows, { c[2], id = "fxh_tape_cal_" .. c[1] }) end
  table.insert(rows, { "as built", Tape.reset_calibration, stay = true })
  return rows
end

local function open_sub(name) sub, parent, menu = name, menu, 1 end

local function menu_rows()
  if sub == "calibrate" then return calibration_rows() end
  if sub == "grid" then
    return {
      { "grid", id = "fxh_tape_grid" },
      { "tempo", id = "fxh_tape_tempo" },
      { "beats per bar", id = "fxh_tape_bar" },
      { "takes", id = "fxh_tape_punch" },
      { "count in", id = "fxh_tape_count" },
      { "click", id = "fxh_tape_click" },
      { "click level", id = "fxh_tape_click_level" },
    }
  end
  local rows = {
    { "load tape...", Tape.choose },
    { "new tape...", Tape.ask_new },
    { "new tape length", id = "fxh_tape_new_length" },
  }
  if Tape.name then
    local coloured = params:get("fxh_tape_machine") > 1
    for _, row in ipairs({
      { "machine", id = "fxh_tape_machine" },
      { "wear", id = coloured and "fxh_tape_wear" or nil, off = not coloured },
      { "calibrate...", function() open_sub("calibrate") end, stay = true, off = not coloured },
      { "grid...", function() open_sub("grid") end, stay = true },
      { "record mode", id = "fxh_tape_mode" },
      { "speed", id = "fxh_tape_speed" },
      { "reverse", id = "fxh_tape_reverse" },
      { "take starts", id = "fxh_tape_start" },
      { "signal level", id = "fxh_tape_threshold" },
      { "hear E2", id = "fxh_tape_scrub" },
      { "loop starts here", function() Tape.loop_here("start") end },
      { "loop ends here", function() Tape.loop_here("end") end },
      { "track", id = "fxh_tape_target" },
      { "copy to clip", function() Tape.lift(true) end },
      { "lift all tracks", function() Tape.lift(false, true) end },
      { "merge drop on " .. params:string("fxh_tape_target"), function() Tape.drop(true) end },
      { "erase track " .. params:string("fxh_tape_target"), Tape.erase },
      { params:get("fxh_tape_loop") == 2 and "save loop as file" or "save mix as file", Tape.save_mix_file },
      { "rename tape...", Tape.ask_rename },
      { "delete tape...", Tape.ask_delete },
    }) do table.insert(rows, row) end
  end
  return rows
end

local function open_menu()
  menu = (not Tape.name and #Tape.list() == 0) and 2 or 1
end

local function menu_key(n)
  local row = menu_rows()[menu]
  -- closed, the cursor is back on a track: K3 records again
  if n == 2 and sub then
    sub, menu = nil, parent
  elseif n == 2 then
    menu, on = nil, "tracks"
  elseif row.off then
    return
  elseif n == 3 and row.id then
    local p = params:lookup_param(row.id)
    if p.count then params:set(row.id, params:get(row.id) % p.count + 1) end
  elseif n == 3 and row.stay then
    row[2]()
  elseif n == 3 then
    menu, on = nil, "tracks"
    row[2]()
  end
end

local function menu_enc(n, d)
  local rows = menu_rows()
  if n == 2 then
    menu = util.clamp(menu + (d > 0 and 1 or -1), 1, #rows)
  elseif n == 3 and rows[menu].id then
    params:delta(rows[menu].id, d)
  end
end

local function draw_menu()
  local rows, shown = menu_rows(), 6
  menu = math.min(menu, #rows)
  local first = util.clamp(menu - 3, 0, math.max(0, #rows - shown))
  for i = 1, math.min(shown, #rows) do
    local row, y = rows[first + i], 10 + i * 8
    screen.level(row.off and (first + i == menu and 4 or 1) or first + i == menu and 15 or 4)
    screen.move(0, y)
    screen.text(row[1])
    if row.id then
      screen.move(127, y)
      screen.text_right(params:string(row.id))
    end
  end
end

----------------------------------------------------------------------------
-- the deck

local Deck = {}

local down = nil      -- K2, while it is held

--- For tests: is the tape menu open?
function Deck.in_menu() return menu ~= nil end

-- a place on the tape, in what it is counted in
local function place_text(at)
  return Tape.has_grid() and Tape.beats_text(at) or clock_text(at)
end

function Deck.key(n, z)
  Tape.slide_done()
  if n == 1 then held = z == 1 return end
  if n == 2 and z == 0 then down = nil end
  if z ~= 1 then return end
  if menu then menu_key(n) return end
  Tape.note = nil
  if not Tape.name then
    open_menu()
  elseif n == 2 and alt() and on == "edit" then
    Tape.split()
  elseif n == 2 and alt() then
    params:set("fxh_tape_loop", params:get("fxh_tape_loop") % 2 + 1)
  elseif n == 2 and on == "edit" then
    Tape.lift()
  elseif n == 2 then
    local press, at_start = {}, not Tape.playing and Tape.at < 0.05
    Tape.toggle()
    down = press
    clock.run(function()
      clock.sleep(HOLD)
      if down ~= press then return end
      -- from the start there is nowhere to go back to: to the last take's end
      if at_start then Tape.to_end() else Tape.locate(0) end
    end)
  elseif n == 3 and alt() then
    Tape.undo()
  elseif n == 3 and on == "tape" then
    open_menu()
  elseif n == 3 and on == "edit" then
    Tape.drop()
  elseif n == 3 then
    Tape.record(not (Tape.recording or Tape.waiting))
  end
end

-- The tape sits before the first track and editing after the last pair. On
-- the way there E3 passes other tracks: the one it started from stays chosen.
local chosen, turned = 1, 0
-- In editing, E3 to the right goes round the tracks. A quick turn that arrives
-- there would run on through them, so it has to rest first.
local ARRIVE = 0.4
local arrived = false

local function turn_target(d)
  local id, now = "fxh_tape_target", util.time()
  local v, count = params:get(id), params:lookup_param("fxh_tape_target").count
  if on == "tracks" then
    if now - turned > 1 then chosen = v end
    if v + d < 1 or v + d > count then
      on, arrived = d < 0 and "tape" or "edit", false
      params:set(id, chosen)
    else
      params:set(id, v + d)
    end
  elseif (d > 0) == (on == "tape") then
    on = "tracks"
  elseif on == "edit" and (arrived or now - turned > ARRIVE) then
    arrived = true
    chosen = v % count + 1
    params:set(id, chosen)
  end
  turned = now
end

--- Does the deck want E1 for itself? With K1 it is the speed.
function Deck.takes_e1() return alt() and Tape.name ~= nil and not menu end

-- The take is put down when K1 is let go. That never reaches the page after a
-- press too short for norns' menu key, so a clock looks after it as well.
local function slide(d)
  local new = Tape.sliding == nil
  Tape.slide(d)
  if not new or not Tape.sliding then return end
  clock.run(function()
    repeat clock.sleep(0.5) until not alt()
    Tape.slide_done()
  end)
end

function Deck.enc(n, d)
  if menu then menu_enc(n, d) return end
  Tape.note = nil
  if n == 1 then
    Tape.turn_speed(d * (math.abs(d) > 1 and 2 or 1))
    if Tape.speed_waits() then Tape.note = Tape.mixing and "saving the mix" or Tape.waiting and "speed changes after the take" or "it turns after the take" end
  elseif n == 2 and alt() and on == "edit" then
    slide(d)
  elseif n == 2 and alt() then
    Tape.move_loop("start", d)
  elseif n == 2 then
    Tape.scrub(Tape.step(Tape.at, d, 0.25, 1))
  elseif n == 3 and alt() and on == "edit" then
    Tape.shift_loop(d > 0 and 1 or -1)
  elseif n == 3 and alt() then
    Tape.move_loop("end", d)
  elseif n == 3 then
    turn_target(d > 0 and 1 or -1)
  end
end

local REEL, HUB = 12, 4
local REEL_Y, LEFT, RIGHT = 23, 46, 82
local PATH_Y = 42 -- where the tape runs past the heads, under the rollers
local LANE_X, LANE_Y = 7, 48 -- the first lane; one every 4 pixels
local LANE_W = 128 - LANE_X

-- The radius of the tape on a reel that holds this much of it, 0..1. Never
-- down to the hub: the tape would drop straight from an empty reel, and the
-- two sides look unlike each other.
local function pack(fill)
  local empty, full = 7, REEL - 1
  return math.sqrt(empty * empty + (full * full - empty * empty) * fill)
end

local function open_reel(x, y, fill, angle)
  screen.level(3)
  screen.circle(x, y, pack(fill))
  screen.fill()
  -- light spokes over the tape: detail inside the hub is lost at this size
  screen.level(5)
  for i = 0, 2 do
    local a = angle + i * 2 * math.pi / 3
    screen.move(x, y)
    screen.line(x + math.cos(a) * REEL, y + math.sin(a) * REEL)
    screen.stroke()
  end
  screen.circle(x, y, REEL)
  screen.stroke()
  screen.level(8)
  screen.circle(x, y, HUB)
  screen.fill()
end

-- the studio machine's: the bare tape on a wide hub, without a flange
local function hub_reel(x, y, fill, angle)
  screen.level(4)
  screen.circle(x, y, pack(fill))
  screen.fill()
  screen.level(9)
  screen.circle(x, y, 5)
  screen.fill()
  screen.level(0)
  for i = 0, 2 do
    local a = angle + i * 2 * math.pi / 3
    screen.rect(util.round(x + math.cos(a) * 3) - 1, util.round(y + math.sin(a) * 3) - 1, 2, 2)
  end
  screen.fill()
end

-- the vintage machine's: a metal flange with three round windows, through
-- which the tape is seen while it reaches that far
local function metal_reel(x, y, fill, angle)
  screen.level(3)
  screen.circle(x, y, REEL)
  screen.fill()
  screen.level(6)
  screen.circle(x, y, REEL)
  screen.stroke()
  screen.level(pack(fill) > 9 and 1 or 0)
  for i = 0, 2 do
    local a = angle + i * 2 * math.pi / 3
    screen.circle(x + math.cos(a) * 7, y + math.sin(a) * 7, 3)
    screen.fill()
  end
  screen.level(10)
  screen.circle(x, y, 2)
  screen.fill()
end

-- a cassette: its shell, the window with both hubs, and the opening for the
-- heads
local function draw_cassette(played, angle)
  screen.level(6)
  screen.rect(34.5, 11.5, 59, 30)
  screen.stroke()
  screen.level(1)
  screen.rect(39, 15, 50, 18)
  screen.fill()
  screen.level(4)
  for _, x in ipairs({ 36, 91 }) do
    screen.rect(x, 13, 1, 1)
    screen.rect(x, 39, 1, 1)
  end
  screen.fill()
  for i, x in ipairs({ 50, 78 }) do
    local fill = i == 1 and 1 - played or played
    screen.level(4)
    screen.circle(x, 24, math.sqrt(25 + (64 - 25) * fill))
    screen.fill()
    screen.level(10)
    screen.circle(x, 24, 4)
    screen.fill()
    screen.level(0)
    screen.circle(x, 24, 2)
    screen.fill()
    screen.level(10)
    for k = 0, 2 do
      local a = angle + k * 2 * math.pi / 3
      screen.rect(math.floor(x + math.cos(a) * 1.6), math.floor(24 + math.sin(a) * 1.6), 1, 1)
    end
    screen.fill()
  end
  screen.level(0)
  screen.rect(47, 36, 34, 7)
  screen.fill()
  screen.level(6)
  screen.rect(46, 36, 36, 1)
  screen.rect(46, 36, 1, 6)
  screen.rect(81, 36, 1, 6)
  screen.fill()
end

-- A minidisc: the disc in its cartridge and, in the shutter's opening, the
-- pickup, which moves outwards as the disc plays. The laser is lit while it
-- plays, the magnetic head over it while it records.
local DISC_X, DISC_Y = 57, 25

local function draw_disc(played, angle)
  screen.level(6)
  screen.rect(40.5, 10.5, 33, 32)
  screen.stroke()
  screen.level(3)
  screen.circle(DISC_X, DISC_Y, 13)
  screen.fill()
  -- the light on the disc turns with it, or it would seem to stand still
  for i = 0, 5 do
    local a = angle + (i % 3 - 1) * 0.22 + (i > 2 and math.pi or 0)
    screen.level(i % 3 == 1 and 8 or 5)
    screen.move(DISC_X + math.cos(a) * 5, DISC_Y + math.sin(a) * 5)
    screen.line(DISC_X + math.cos(a) * 12, DISC_Y + math.sin(a) * 12)
    screen.stroke()
  end
  screen.level(0)
  screen.rect(DISC_X - 4, DISC_Y + 4, 8, 13)
  screen.fill()
  screen.level(6)
  screen.rect(DISC_X - 5, DISC_Y + 5, 1, 12)
  screen.rect(DISC_X + 4, DISC_Y + 5, 1, 12)
  screen.fill()
  screen.level(10)
  screen.circle(DISC_X, DISC_Y, 4)
  screen.fill()
  screen.level(0)
  screen.circle(DISC_X, DISC_Y, 1)
  screen.fill()
  local y = DISC_Y + 6 + util.round(played * 7)
  screen.level(Tape.recording and 15 or 4)
  screen.rect(DISC_X - 3, y, 6, 1)
  screen.fill()
  screen.level(Tape.playing and 15 or 4)
  screen.rect(DISC_X - 1, y + 1, 2, 2)
  screen.fill()
  -- the label's corner and the write protect tab
  screen.level(3)
  screen.rect(43, 38, 5, 2)
  screen.rect(69, 38, 2, 2)
  screen.fill()
end

-- One side of the tape's way: it leaves the outer edge of what is wound on
-- the reel, at a tangent, so it moves in as the reel empties, and slants in to
-- a roller under the reel's middle.
-- Set pixel by pixel, for the left side and mirrored for the right one: lines
-- are rounded differently on the two sides.
-- behind: the reel is closed and hides the tape up to its edge.
local function draw_side(radius, mirrored, behind)
  local function dot(x, y, w, h)
    screen.rect(mirrored and 128 - x - w or x, y, w, h)
  end
  local rx, ry = LEFT - 2, PATH_Y - 2 -- the roller's outer edge
  local dx, dy = rx - LEFT, ry - REEL_Y
  local a = math.atan(dy, dx) + math.acos(radius / math.sqrt(dx * dx + dy * dy))
  local x, y = LEFT + math.cos(a) * radius, REEL_Y + math.sin(a) * radius
  screen.level(12)
  for row = math.floor(y), ry do
    local t = util.clamp((row + 0.5 - y) / (ry + 0.5 - y), 0, 1)
    local px = x + (rx - x) * t
    if not behind or (px - LEFT) ^ 2 + (row + 0.5 - REEL_Y) ^ 2 > (REEL + 0.5) ^ 2 then
      dot(math.floor(px), row, 1, 1)
    end
  end
  screen.fill()
  screen.level(7)
  dot(LEFT - 1, PATH_Y - 4, 2, 4)
  dot(LEFT - 2, PATH_Y - 3, 4, 2)
  screen.fill()
end

-- The tape under the heads: erase, record, play. A head is lit while it works.
local function draw_heads()
  screen.level(12)
  screen.rect(LEFT - 1, PATH_Y, RIGHT - LEFT + 2, 1)
  screen.fill()
  -- marks on the tape, so that it is seen to move
  screen.level(2)
  for x = LEFT + math.floor(Tape.at * 20) % 6, RIGHT - 1, 6 do
    screen.rect(x, PATH_Y, 1, 1)
  end
  screen.fill()
  local heads = {
    Tape.recording and params:get("fxh_tape_mode") == 1,
    Tape.recording,
    Tape.playing,
  }
  for i = 1, 3 do
    local x = 64 + (i - 2) * 9
    screen.level(heads[i] and 15 or 4)
    screen.rect(x - 3, PATH_Y - 4, 6, 3)
    screen.rect(x - 1, PATH_Y - 1, 2, 1)
    screen.fill()
  end
end

local function draw_machine(played, angle)
  local name = params:string("fxh_tape_machine")
  if name == "minidisc" then
    draw_disc(played, angle * 2)
    return
  elseif name == "cassette" then
    draw_cassette(played, angle)
  else
    local closed = name == "vintage"
    local reel = closed and metal_reel or name == "studio" and hub_reel or open_reel
    reel(LEFT, REEL_Y, 1 - played, angle)
    reel(RIGHT, REEL_Y, played, angle)
    draw_side(pack(1 - played), false, closed)
    draw_side(pack(played), true, closed)
  end
  draw_heads()
end

-- the input level: a bar for one track, two for a pair, with the peak held
local VU_FLOOR = -60
local peaks = {} -- bar -> { height, time }

local function draw_vu(amps)
  local x = params:string("fxh_tape_machine") == "minidisc" and 84 or 64 -- beside the disc, between the reels
  local threshold = Tape.threshold()
  local small = params:string("fxh_tape_machine") == "cassette" -- it has to fit the window
  local VU_TOP, VU_BOTTOM = small and 16 or 12, small and 32 or 35
  local full = VU_BOTTOM - VU_TOP
  local w = #amps == 1 and 5 or 3
  for i, amp in ipairs(amps) do
    local left = x - 2 + (i - 1) * 4 - (#amps - 1)
    local h = util.round(Meter.scale(amp, VU_FLOOR) * full)
    local peak = peaks[i]
    if not peak or h >= peak[1] or util.time() - peak[2] > 1.2 then
      peak = { h, util.time() }
      peaks[i] = peak
    end
    screen.level(2)
    screen.rect(left, VU_TOP, w, full)
    screen.fill()
    if h > 0 then
      screen.level(amp >= 1 and 15 or 9)
      screen.rect(left, VU_BOTTOM - h, w, h)
      screen.fill()
    end
    peak[1] = math.min(peak[1], full) -- held from a machine with a taller meter
    if peak[1] > 0 then
      screen.level(15)
      screen.rect(left, VU_BOTTOM - peak[1], w, 1)
      screen.fill()
    end
  end
  -- the level a take waits for, as a mark on each side
  if threshold then
    local y = VU_BOTTOM - 1 - util.round(Meter.scale(threshold, VU_FLOOR) * (full - 1))
    screen.level(Tape.waiting and 15 or 8)
    screen.rect(x - 6, y, 2, 1)
    screen.rect(x + 4, y, 2, 1)
    screen.fill()
  end
end

-- What K2 and K3 do, at the left and the right of the reels. Play and record
-- are lit while they are on.
local ICONS = {
  play = { "##.....", "####...", "######.", "#######", "######.", "####...", "##....." },
  back = { ".....##", "...####", ".######", "#######", ".######", "...####", ".....##" },
  record = { "..###..", ".#####.", "#######", "#######", "#######", ".#####.", "..###.." },
  wait = { "..###..", ".#...#.", "#.....#", "#.....#", "#.....#", ".#...#.", "..###.." },
  menu = { "#######", ".......", ".......", "#######", ".......", ".......", "#######" },
  loop = { "....#..", ".#####.", "#...#..", "#.....#", "..#...#", ".#####.", "..#...." },
  lift = { "...#...", "..###..", ".#####.", "...#...", ".......", "#.....#", "#######" },
  drop = { "...#...", "...#...", ".#####.", "..###..", "...#...", "#.....#", "#######" },
  split = { ".#...#.", ".#...#.", "..#.#..", "...#...", "..#.#..", "##...##", "##...##" },
  join = { ".......", "#.....#", "##...##", "#######", "##...##", "#.....#", "......." },
  undo = { "..#....", ".#.....", "######.", ".#....#", "..#...#", "......#", "..####." },
}

local function draw_icon(name, x, level)
  screen.level(level)
  for row, dots in ipairs(ICONS[name]) do
    for from, run in dots:gmatch("()(#+)") do screen.rect(x + from - 1, 25 + row, #run, 1) end
  end
  screen.fill()
end

local function draw_keys()
  local k2, k3 = "play", "record"
  if alt() then k2, k3 = on == "edit" and (Tape.split_action() or "split") or "loop", "undo" elseif on == "tape" then k3 = "menu"
  elseif on == "edit" then k2, k3 = "lift", "drop" end
  if not Tape.name then k2, k3 = "menu", "menu" end
  -- an open ring is a take that starts with a signal; it blinks while it waits
  if k3 == "record" and (Tape.threshold() or Tape.waiting) and not Tape.recording then k3 = "wait" end
  local lit = k2 == "play" and Tape.playing or k2 == "lift" and Tape.selection() ~= nil or k2 == "loop" and params:get("fxh_tape_loop") == 2
    or (k2 == "split" or k2 == "join") and Tape.split_action() ~= nil
  if k2 == "play" and Tape.speed() < 0 then k2 = "back" end
  draw_icon(k2, 13, lit and 15 or 5)
  lit = k3 == "record" and Tape.recording or k3 == "wait" and Tape.waiting and util.time() * 2 % 1 < 0.6 or k3 == "menu" or k3 == "drop" and Tape.clip ~= nil or k3 == "undo" and Tape.can_undo
  draw_icon(k3, 108, lit and 15 or 5)
end

-- a line over the title, for what needs its whole width
local function draw_banner(left, right)
  screen.level(0)
  screen.rect(0, 0, 128, 10)
  screen.fill()
  screen.level(15)
  screen.move(0, 7)
  screen.text(left)
  if right then
    screen.move(127, 7)
    screen.text_right(right)
  end
end

local function lane_x(seconds)
  if Tape.length <= 0 then return LANE_X end
  return LANE_X + util.round((LANE_W - 1) * util.clamp(seconds / Tape.length, 0, 1))
end

-- while editing: what K2 would lift, as a bar over the lanes, and how far the
-- clip would reach, as a line through the chosen ones
local function draw_edit(target)
  local from, to = Tape.selection()
  local s = Tape.sliding
  if s then from, to = s.from + s.by, s.to + s.by end
  if from then
    screen.level(12)
    screen.rect(lane_x(from), LANE_Y - 2, math.max(1, lane_x(to) - lane_x(from)), 1)
    screen.fill()
  end
  if Tape.clip then
    local a, b = lane_x(Tape.at), lane_x(Tape.at + Tape.clip.length)
    for _, i in ipairs(#Tape.clip.spans == TRACKS and { 1, 2, 3, 4 } or target) do
      screen.level(util.time() * 2 % 1 < 0.6 and 15 or 0)
      screen.rect(a, LANE_Y + (i - 1) * 4 + 1, math.max(1, b - a), 1)
      screen.fill()
    end
  end
end

local function draw_loop()
  local on = params:get("fxh_tape_loop") == 2
  local a, b = lane_x(params:get("fxh_tape_loop_start")), lane_x(params:get("fxh_tape_loop_end"))
  if not on and not alt() then return end
  screen.level(on and 10 or 3)
  screen.rect(a, LANE_Y - 3, math.max(1, b - a), 1)
  screen.fill()
  screen.rect(a, LANE_Y - 4, 1, 3)
  screen.fill()
  screen.rect(b, LANE_Y - 4, 1, 3)
  screen.fill()
end

--- Everything below the title line, which the script draws.
function Deck.redraw()
  screen.level(8)
  screen.move(127, 7)
  screen.text_right(place_text(Tape.at))
  if menu then draw_menu() return end

  if Tape.note then
    draw_banner(Tape.note)
  elseif Tape.sliding then
    draw_banner("slide", string.format("%+.2f s", Tape.sliding.by))
  elseif alt() and on == "edit" and params:get("fxh_tape_loop") == 1 then
    draw_banner("K2 " .. (Tape.split_action() or "split"), "E2 slide")
  elseif alt() and Tape.name then
    draw_banner("loop " .. params:string("fxh_tape_loop"),
      place_text(params:get("fxh_tape_loop_start")) .. " > " .. place_text(params:get("fxh_tape_loop_end")))
  elseif on == "tape" then
    draw_banner(Tape.name, "K3 tape menu")
  elseif on == "edit" then
    draw_banner("edit " .. params:string("fxh_tape_target"), place_text(Tape.at))
  end
  -- beside the reels: the name, cut short, and what is out of the ordinary
  if on ~= "tape" then -- the banner has it whole
    screen.level(Tape.name and 5 or 15)
    screen.move(0, 18)
    screen.text(Tape.name and string.sub(Tape.name, 1, 7) or "no tape")
  end
  local state = Tape.mixing and "mixing" or Tape.waiting and (Tape.counting and "count" or Tape.punching and "to line" or "armed")
    or Tape.closing and "to line" or Tape.busy and "saving" or Tape.name and not Tape.ready and "loading"
    or Tape.speed() ~= 1 and util.round(Tape.speed() * 100) .. "%"
    or params:get("fxh_tape_mode") == 1 and "replace"
  if state then
    screen.level(5)
    screen.move(127, 18)
    screen.text_right(state)
  end

  local target = Tape.target()
  local played = Tape.length > 0 and util.clamp(Tape.at / Tape.length, 0, 1) or 0
  local angle = -(Tape.at * 2.4) % (2 * math.pi)
  draw_machine(played, angle)
  draw_vu(#target == 1 and { Tape.input[3] } or { Tape.input[1], Tape.input[2] })
  draw_keys()

  for i = 1, TRACKS do
    local y = LANE_Y + (i - 1) * 4
    local armed = target[1] == i or target[2] == i
    screen.level(armed and 15 or 3)
    screen.rect(1, y, 3, 3)
    screen.fill()
    screen.level(1)
    screen.rect(LANE_X, y + 1, LANE_W, 1)
    screen.fill()
    local silent = Tape.muted[i] or params:get("fxh_tape_return_" .. i) == 1
    screen.level(silent and 2 or armed and (Tape.recording and 15 or 10) or 5)
    for k, s in ipairs(Tape.spans[i]) do
      local by = Tape.slid(i, s)
      local a, b = lane_x(s[1] + by), lane_x(s[2] + by)
      -- takes that touch are told apart by a gap
      local after = Tape.spans[i][k + 1]
      if after and b > a + 1 and lane_x(after[1] + Tape.slid(i, after)) == b then b = b - 1 end
      screen.rect(a, y, math.max(1, b - a), 3)
      screen.fill()
    end
  end

  if Tape.name then
    if Tape.has_grid() then -- a mark per bar, or per so many that they stay apart
      screen.level(4)
      for _, at in ipairs(Tape.bars(LANE_W)) do screen.rect(lane_x(at), 63, 1, 1) end
      screen.fill()
    end
    if on == "edit" then draw_edit(target) end
    draw_loop()
    screen.level(15)
    screen.rect(lane_x(Tape.at), LANE_Y - 4, 1, 20)
    screen.fill()
  end
end

----------------------------------------------------------------------------
-- the tracks

local Tracks = {}

local STRIP_W = 32
local TOP, BOTTOM = 20, 46 -- fader travel
local track = 1
local size_shown = 0 -- until when the chop size is shown instead of the pan

local function id(key, i) return "fxh_tape_" .. key .. "_" .. (i or track) end

local HELD = { [2] = "fxh_tape_break", [3] = "fxh_tape_chop" }

--- A key has gone up, on whatever page: break and chop end with it.
function Tracks.release(n)
  if HELD[n] and params:get(HELD[n]) == 1 then params:set(HELD[n], 0) end
end

function Tracks.key(n, z)
  if n == 1 then held = z == 1 return end
  if z ~= 1 then return end
  Tape.note = nil
  if HELD[n] and alt() then
    params:set(HELD[n], 1)
  elseif n == 2 then
    params:set(id("return"), params:get(id("return")) % 3 + 1)
  elseif n == 3 then
    params:set(id("mute"), Tape.muted[track] and 0 or 1)
  end
end

function Tracks.enc(n, d)
  Tape.note = nil
  if n == 2 and alt() then
    params:delta("fxh_tape_chop_size", d > 0 and 1 or -1)
    size_shown = util.time() + 1
  elseif n == 2 then
    track = util.clamp(track + (d > 0 and 1 or -1), 1, TRACKS)
  elseif n == 3 and alt() then
    params:delta(id("pan"), d)
  elseif n == 3 then
    params:set(id("mute"), 0)
    params:delta(id("level"), d)
  end
end

local function pan_text(v)
  if math.abs(v) < 0.005 then return "center" end
  return (v < 0 and "L" or "R") .. util.round(math.abs(v) * 100)
end

--- Everything below the title line, which the script draws.
function Tracks.redraw()
  screen.level(15)
  screen.move(127, 7)
  if params:get("fxh_tape_break") == 1 then
    screen.text_right("break")
  elseif params:get("fxh_tape_chop") == 1 or util.time() < size_shown then
    screen.text_right("chop " .. params:string("fxh_tape_chop_size"))
  elseif alt() then
    screen.text_right(pan_text(params:get(id("pan"))))
  else
    screen.text_right(Tape.muted[track] and "muted" or Player.db(params:get(id("level"))))
  end

  for i = 1, TRACKS do
    local x = (i - 1) * STRIP_W
    local here = i == track
    local center = x + STRIP_W // 2
    screen.level(here and 12 or 3)
    screen.move(center, 17)
    screen.text_center(params:string(id("return", i)))

    -- the fader, hollow while the track is muted
    local fx = center - 5
    screen.level(1)
    screen.rect(fx, TOP, 6, BOTTOM - TOP)
    screen.fill()
    local h = util.round(params:get(id("level", i)) * (BOTTOM - TOP))
    if h > 0 then
      screen.level(here and 15 or 6)
      if Tape.muted[i] then
        screen.rect(fx + 0.5, BOTTOM - h + 0.5, 5, h - 1)
        screen.stroke()
      else
        screen.rect(fx, BOTTOM - h, 6, h)
        screen.fill()
      end
    end
    local amp = Tape.meter(i)
    local m = util.round(Meter.scale(amp, -48) * (BOTTOM - TOP))
    if m > 0 then
      screen.level(amp >= 1 and 15 or 4)
      screen.rect(fx + 8, BOTTOM - m, 2, m)
      screen.fill()
    end

    -- pan: a line with the position on it
    screen.level(2)
    screen.rect(center - 10, 51, 21, 1)
    screen.fill()
    screen.level(here and 15 or 6)
    screen.rect(center - 1 + util.round(params:get(id("pan", i)) * 9), 50, 3, 3)
    screen.fill()

    screen.level(here and 15 or 4)
    screen.move(center, 62)
    screen.text_center(i)
  end
end

--- For the script's cleanup.
local function reset()
  sub, parent = nil, nil
  held, menu, on, down, peaks = false, nil, "tracks", nil, {}
end

return { deck = Deck, tracks = Tracks, reset = reset }
