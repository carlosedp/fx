-- The fx host script's pages for its tape (tape.lua).
--
-- TAPE, the deck: reels, transport, and a lane per track with its recorded
-- parts, the loop and the head.
--
--   E2        move along the tape          K1 + E2   loop start
--   E3        track to record, or the tape K1 + E3   loop end
--   K2        play / stop, held: from the start
--   K3        record on / off; on the tape, its menu
--   K1 + K2   loop on / off
--   K1 + K3   undo the last take, and redo it
--
-- TRACKS, the tape's mixer, with the gestures of MIX:
--
--   E2 track, E3 level, K1 + E3 pan, K2 where it plays, K3 mute

local Meter = require 'fx/lib/meter'
local Player = require 'fx/lib/host/player'
local Tape = require 'fx/lib/host/tape'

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

local function menu_rows()
  local rows = {
    { "load tape...", Tape.choose },
    { "new tape...", Tape.ask_new },
    { "new tape length", id = "fxh_tape_length" },
  }
  if Tape.name then
    for _, row in ipairs({
      { "record mode", id = "fxh_tape_mode" },
      { "loop starts here", function() Tape.loop_here("start") end },
      { "loop ends here", function() Tape.loop_here("end") end },
      { "erase track " .. params:string("fxh_tape_target"), Tape.erase },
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
  if n == 2 then
    menu = nil
  elseif n == 3 and row.id then
    local p = params:lookup_param(row.id)
    params:set(row.id, params:get(row.id) % p.count + 1)
  elseif n == 3 then
    menu = nil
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
    screen.level(first + i == menu and 15 or 4)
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

local on_tape = false -- E3 is on the tape rather than on a track
local down = nil      -- K2, while it is held

--- For tests: is the tape menu open?
function Deck.in_menu() return menu ~= nil end

-- slow turns are fine, fast ones cover ground
local function step(d, fine, coarse)
  return d * (math.abs(d) > 1 and coarse or fine)
end

function Deck.key(n, z)
  if n == 1 then held = z == 1 return end
  if n == 2 and z == 0 then down = nil end
  if z ~= 1 then return end
  if menu then menu_key(n) return end
  Tape.note = nil
  if not Tape.name then
    open_menu()
  elseif n == 2 and alt() then
    params:set("fxh_tape_loop", params:get("fxh_tape_loop") % 2 + 1)
  elseif n == 2 then
    Tape.toggle()
    local press = {}
    down = press
    clock.run(function()
      clock.sleep(HOLD)
      if down == press then Tape.locate(0) end
    end)
  elseif n == 3 and alt() then
    Tape.undo()
  elseif n == 3 and on_tape then
    open_menu()
  elseif n == 3 then
    Tape.record(not Tape.recording)
  end
end

function Deck.enc(n, d)
  if menu then menu_enc(n, d) return end
  Tape.note = nil
  if n == 2 and alt() then
    Tape.move_loop("start", step(d, 0.1, 0.5))
  elseif n == 2 then
    Tape.locate(Tape.at + step(d, 0.25, 1))
  elseif n == 3 and alt() then
    Tape.move_loop("end", step(d, 0.1, 0.5))
  elseif n == 3 then
    -- the tape sits before the first track
    if on_tape then
      on_tape = d < 0
    elseif d < 0 and params:get("fxh_tape_target") == 1 then
      on_tape = true
    else
      params:delta("fxh_tape_target", d > 0 and 1 or -1)
    end
  end
end

local REEL, HUB = 10, 3
local LANE_X, LANE_Y = 7, 46 -- the first lane; one every 4 pixels
local LANE_W = 128 - LANE_X

-- fill: how much of the tape is on this reel, 0..1
local function draw_reel(x, y, fill, angle)
  screen.level(2)
  screen.circle(x, y, math.sqrt(HUB * HUB + (81 - HUB * HUB) * fill))
  screen.fill()
  -- light spokes over the tape: detail inside the hub is lost at this size
  screen.level(7)
  for i = 0, 2 do
    local a = angle + i * 2 * math.pi / 3
    screen.move(x, y)
    screen.line(x + math.cos(a) * REEL, y + math.sin(a) * REEL)
    screen.stroke()
  end
  screen.circle(x, y, REEL)
  screen.stroke()
  screen.level(12)
  screen.circle(x, y, HUB)
  screen.fill()
end

local function draw_transport(x, y)
  if Tape.recording then
    screen.level(15)
    screen.circle(x, y, 3)
    screen.fill()
  elseif Tape.playing then
    screen.level(15)
    screen.move(x - 2, y - 3)
    screen.line(x + 3, y)
    screen.line(x - 2, y + 3)
    screen.close()
    screen.fill()
  else
    screen.level(5)
    screen.rect(x - 2, y - 2, 5, 5)
    screen.fill()
  end
end

local function lane_x(seconds)
  if Tape.length <= 0 then return LANE_X end
  return LANE_X + util.round((LANE_W - 1) * util.clamp(seconds / Tape.length, 0, 1))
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
  screen.text_right(clock_text(Tape.at))
  if menu then draw_menu() return end

  -- the tape's name; what the loop does while K1 is held
  screen.move(0, 17)
  if Tape.note then
    screen.level(15)
    screen.text(Tape.note)
  elseif alt() and Tape.name then
    screen.level(15)
    screen.text("loop " .. params:string("fxh_tape_loop"))
    screen.move(127, 17)
    screen.text_right(clock_text(params:get("fxh_tape_loop_start")) .. " > " .. clock_text(params:get("fxh_tape_loop_end")))
  else
    screen.level((on_tape or not Tape.name) and 15 or 5)
    screen.text(Tape.name and string.sub(Tape.name, 1, 20) or "no tape")
    screen.move(127, 17)
    local state = not Tape.name and "K3 tapes" or Tape.recording and "REC" or Tape.busy and "saving"
      or not Tape.ready and "loading" or on_tape and "K3 menu"
    if state then
      screen.level(15)
      screen.text_right(state)
    end
  end

  local target = Tape.target()
  local played = Tape.length > 0 and util.clamp(Tape.at / Tape.length, 0, 1) or 0
  local angle = -(Tape.at * 2.4) % (2 * math.pi)
  draw_reel(47, 30, 1 - played, angle)
  draw_reel(81, 30, played, angle)
  draw_transport(64, 30)
  screen.level(on_tape and 5 or 15)
  screen.move(0, 33)
  screen.text("> " .. params:string("fxh_tape_target"))
  screen.level(5)
  screen.move(127, 33)
  screen.text_right(params:string("fxh_tape_mode"))

  for i = 1, TRACKS do
    local y = LANE_Y + (i - 1) * 4
    local armed = target[1] == i or target[2] == i
    screen.level(armed and not on_tape and 15 or 3)
    screen.rect(1, y, 3, 3)
    screen.fill()
    screen.level(1)
    screen.rect(LANE_X, y + 1, LANE_W, 1)
    screen.fill()
    local silent = Tape.muted[i] or params:get("fxh_tape_return_" .. i) == 1
    screen.level(silent and 2 or armed and (Tape.recording and 15 or 10) or 5)
    for _, s in ipairs(Tape.spans[i]) do
      local a = lane_x(s[1])
      screen.rect(a, y, math.max(1, lane_x(s[2]) - a), 3)
      screen.fill()
    end
  end

  if Tape.name then
    draw_loop()
    screen.level(15)
    screen.rect(lane_x(Tape.at), LANE_Y - 4, 1, 21)
    screen.fill()
  end
end

----------------------------------------------------------------------------
-- the tracks

local Tracks = {}

local STRIP_W = 32
local TOP, BOTTOM = 20, 46 -- fader travel
local track = 1

local function id(key, i) return "fxh_tape_" .. key .. "_" .. (i or track) end

function Tracks.key(n, z)
  if n == 1 then held = z == 1 return end
  if z ~= 1 then return end
  Tape.note = nil
  if n == 2 then
    params:set(id("return"), params:get(id("return")) % 3 + 1)
  elseif n == 3 then
    params:set(id("mute"), Tape.muted[track] and 0 or 1)
  end
end

function Tracks.enc(n, d)
  Tape.note = nil
  if n == 2 then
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
  if alt() then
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
    local amp = Tape.level[i]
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
  held, menu, on_tape, down = false, nil, false, nil
end

return { deck = Deck, tracks = Tracks, reset = reset }
