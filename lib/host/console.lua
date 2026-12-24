-- The fx host script's MIX page: the rack's levels as console strips, with
-- the rack's meters.
--
--   in     audio inputs into the rack (fx_input_level)   K2 stereo / mono
--   file   the file player                              K2 play / stop
--   snd    a send's level, tapped from the main bus      K2 tap pre / post
--   ret    its return, metered after its effects        K2 return pre / post
--   out    the rack's output: LEVELS > engine            K2 dry input monitor
--
--   E2 select a strip, E3 its level, K3 mute (unmute restores the level).
--
-- Each mute is also a param (fxh_mute_<strip>) for MIDI maps. Mutes are not
-- saved: a PSET holds the levels themselves.

local Meter = require 'fx/lib/meter'
local Player = require 'fx/lib/host/player'

local Console = {}

local STRIP_W = 18
local TOP, BOTTOM = 18, 48 -- fader travel
local FLOOR = -48          -- dB at the bottom of a meter

local function option(id, texts)
  return {
    text = function() return texts[params:get(id)] or "" end,
    press = function() params:set(id, params:get(id) % #texts + 1) end,
  }
end

local strips = {
  { label = "in", name = "in", key = "in", id = "fx_input_level", meter = 1, db = true,
    alt = option("fx_input_mode", { "st", "mo" }) },
  { label = "file", name = "file", key = "file", id = "fxh_level", db = true, alt = {
    text = function() return Player.playing and "play" or (Player.path and "stop" or "-") end,
    press = function() Player.toggle() end,
  } },
  { label = "snd", name = "send a", key = "send_a", group = "a", id = "fx_send_a_level", db = true,
    alt = option("fx_send_a_tap", { "pre", "pst" }) },
  { label = "ret", name = "ret a", key = "ret_a", group = "a", id = "fx_send_a_return", meter = 2, db = true,
    alt = option("fx_send_a_dest", { "pre", "pst" }) },
  { label = "snd", name = "send b", key = "send_b", group = "b", id = "fx_send_b_level", db = true,
    alt = option("fx_send_b_tap", { "pre", "pst" }) },
  { label = "ret", name = "ret b", key = "ret_b", group = "b", id = "fx_send_b_return", meter = 3, db = true,
    alt = option("fx_send_b_dest", { "pre", "pst" }) },
  { label = "out", name = "out", key = "out", id = "engine_level", meter = 4,
    alt = option("fxh_dry_monitor", { "-", "dry" }) },
}
Console.strips = strips
for _, s in ipairs(strips) do s.mute = "fxh_mute_" .. s.key end

local selected = 1
local muted = {} -- param id -> the value before muting

local function exists(id) return params.lookup[id] ~= nil end

--- Put the cursor on a strip by its name. For tests.
function Console.select(name)
  for i, s in ipairs(strips) do
    if s.name == name then selected = i end
  end
end

function Console.is_muted(id) return muted[id] ~= nil end

local function mute(id, on)
  if not exists(id) then return end
  if on and not muted[id] then
    muted[id] = params:get(id)
    params:set_raw(id, 0)
  elseif not on and muted[id] then
    params:set(id, muted[id])
    muted[id] = nil
  end
end

-- the mute param shows the mute, whoever changed it
local function show(s)
  if exists(s.mute) then params:set(s.mute, muted[s.id] and 1 or 0, true) end
end

local function strip_of(id)
  for _, s in ipairs(strips) do
    if s.id == id then return s end
  end
end

function Console.toggle_mute(id)
  local s = strip_of(id)
  if s and exists(s.mute) then
    params:set(s.mute, muted[id] and 0 or 1)
  else
    mute(id, not muted[id])
  end
end

function Console.add_params()
  params:add_group("fxh_mutes", "mutes", #strips)
  for _, s in ipairs(strips) do
    params:add_binary(s.mute, "mute " .. s.name, "toggle", 0)
    params:set_save(s.mute, false)
    params:set_action(s.mute, function(v)
      mute(s.id, v == 1)
      show(s) -- a strip whose level param is missing stays unmuted
    end)
  end
end

--- Put every muted level back. Mutes are not part of the saved state, and
-- out is LEVELS > engine, which outlives the script.
function Console.unmute_all()
  for id, value in pairs(muted) do
    if exists(id) then params:set(id, value) end
  end
  muted = {}
  for _, s in ipairs(strips) do show(s) end
end

local function value_text(s)
  if not exists(s.id) then return "-" end
  if muted[s.id] then return "muted" end
  if s.db then return Player.db(params:get(s.id)) end
  return params:string(s.id)
end

function Console.key(n, z)
  if z ~= 1 then return end
  local s = strips[selected]
  if n == 2 then
    if s.alt then s.alt.press() end
  elseif n == 3 then
    Console.toggle_mute(s.id)
  end
end

function Console.enc(n, d)
  if n == 2 then
    selected = util.clamp(selected + (d > 0 and 1 or -1), 1, #strips)
  elseif n == 3 then
    local s = strips[selected]
    if not exists(s.id) then return end
    -- moving a muted fader takes it from the bottom
    muted[s.id] = nil
    show(s)
    params:delta(s.id, d)
  end
end

--- Everything below the title line, which the script draws.
function Console.redraw()
  local current = strips[selected]
  screen.level(15)
  screen.move(127, 7)
  screen.text_right(current.name .. " " .. value_text(current))

  for i, s in ipairs(strips) do
    local x = (i - 1) * STRIP_W + 1
    local here = i == selected
    local present = exists(s.id)
    local center = x + STRIP_W // 2

    -- what K2 does, above the fader
    if s.alt and present then
      screen.level(here and 12 or 3)
      screen.move(center, 16)
      screen.text_center(s.alt.text())
    end

    -- the fader: track, and its level as a fill; a muted fader is drawn
    -- hollow at the level it returns to
    local fx = center - 4
    screen.level(1)
    screen.rect(fx, TOP, 4, BOTTOM - TOP)
    screen.fill()
    if present then
      local raw = muted[s.id] and params:lookup_param(s.id):unmap_value(muted[s.id]) or params:get_raw(s.id)
      local h = util.round(util.clamp(raw, 0, 1) * (BOTTOM - TOP))
      if h > 0 then
        screen.level(here and 15 or 6)
        if muted[s.id] then
          screen.rect(fx + 0.5, BOTTOM - h + 0.5, 3, h - 1)
          screen.stroke()
        else
          screen.rect(fx, BOTTOM - h, 4, h)
          screen.fill()
        end
      end
    end

    -- the meter beside it
    if s.meter then
      local amp = Meter.level[s.meter]
      local h = util.round(Meter.scale(amp, FLOOR) * (BOTTOM - TOP))
      if h > 0 then
        screen.level(amp >= 1 and 15 or 4)
        screen.rect(fx + 6, BOTTOM - h, 2, h)
        screen.fill()
      end
    end

    screen.level(here and 15 or (present and 4 or 1))
    screen.move(center, 55)
    screen.text_center(s.label)
  end

  -- each send's two strips under one bracket with its letter
  for i = 1, #strips - 1 do
    local g = strips[i].group
    if g and strips[i + 1].group == g then
      local left, right = (i - 1) * STRIP_W + 3, (i + 1) * STRIP_W - 1
      local mid = (left + right) // 2
      local here = selected == i or selected == i + 1
      screen.level(here and 8 or 2)
      screen.move(left, 59.5)
      screen.line(mid - 4, 59.5)
      screen.move(mid + 4, 59.5)
      screen.line(right, 59.5)
      screen.stroke()
      screen.level(here and 15 or 4)
      screen.move(mid, 63)
      screen.text_center(g)
    end
  end
end

return Console
