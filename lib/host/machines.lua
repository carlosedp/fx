-- The tape machines of the fx host script: what each one does to the sound,
-- and how calibration and wear change that. The result is a value for each
-- control of the coloured synths (FxTape.reproduce and .magnetise in SC).
--
-- Bandwidth, level and saturation of the record side are printed on the tape;
-- speed errors, dropouts, crosstalk, hiss, head bump and the playback
-- bandwidth are heard, and change with the machine the tape is played on.
--
-- The minidisc has none of that: its coding is printed, and it skips when the
-- disc is worn or the laser is off (FxTape.encode and .decode).

local Machines = {}

Machines.names = { "clean", "studio", "vintage", "cassette", "minidisc" }

-- wow, flutter: peak speed error, percent. drops: per second and track.
-- xtalk, hiss: dB. bump, bump_freq: the head's bass resonance, dB and Hz.
-- drive: how early it saturates. emph: treble boost into the tape, dB, which
-- makes highs saturate first. low, high: Hz.
local machines = {
  studio = { wow = 0.03, flutter = 0.02, drops = 0, xtalk = -60, hiss = -74, bump = 1.5, bump_freq = 50,
    drive = 0.6, asym = 0.02, emph = 2, low = 18, high = 20000, play_high = 19000 },
  vintage = { wow = 0.09, flutter = 0.06, drops = 0.02, xtalk = -48, hiss = -62, bump = 3, bump_freq = 85,
    drive = 1.1, asym = 0.1, emph = 4, low = 28, high = 16000, play_high = 14000 },
  cassette = { wow = 0.18, flutter = 0.12, drops = 0.08, xtalk = -38, hiss = -54, bump = 2.5, bump_freq = 110,
    drive = 1.8, asym = 0.06, emph = 6, low = 42, high = 13000, play_high = 11000 },
}

local SPEEDS = { 0.5, 1, 2 }

-- the minidisc's modes: how coarse the low and the high band get, relative to
-- their loudness, and the bandwidth
local MODES = {
  { 0.015, 0.12, 16500 },
  { 0.06, 0.35, 14500 },
  { 0.16, 0.8, 11000 },
}

-- calibration: param key, name, its values and the one that is "as built";
-- disc: only on the minidisc (true), only on the others (false) or on all
Machines.calibration = {
  { "level", "record level", controlspec.new(-12, 12, 'lin', 0.5, 0, "dB", 0.5 / 24) },
  { "bias", "bias", controlspec.new(-100, 100, 'lin', 1, 0, "%", 5 / 200), disc = false },
  { "azimuth", "azimuth error", controlspec.new(0, 100, 'lin', 1, 0, "%", 2 / 100), disc = false },
  { "speed", "built for speed", { "half", "normal", "double" }, 2, disc = false },
  { "wow", "wow", controlspec.new(0, 400, 'lin', 1, 100, "%", 10 / 400), disc = false },
  { "flutter", "flutter", controlspec.new(0, 400, 'lin', 1, 100, "%", 10 / 400), disc = false },
  { "hiss", "hiss", controlspec.new(-24, 24, 'lin', 0.5, 0, "dB", 1 / 48), disc = false },
  { "xtalk", "crosstalk", controlspec.new(-24, 24, 'lin', 0.5, 0, "dB", 1 / 48), disc = false },
  { "mode", "disc mode", { "standard", "long", "longest" }, 1, disc = true },
  { "laser", "laser error", controlspec.new(0, 100, 'lin', 1, 0, "%", 2 / 100), disc = true },
}

--- The calibration a machine has.
function Machines.settings(name)
  local out = {}
  for _, c in ipairs(Machines.calibration) do
    if c.disc == nil or c.disc == (name == "minidisc") then table.insert(out, c) end
  end
  return out
end

local function disc_tone(cal, wear)
  local mode = MODES[cal.mode]
  local laser = cal.laser / 100
  return {
    recGain = util.dbamp(cal.level),
    coarse = mode[1],
    coarseHigh = mode[2],
    recLp = mode[3],
    skips = 6 * (wear * wear + laser * laser),
    stuck = 2 + 6 * math.max(wear, laser), -- frames, 11 at most fit a skip
  }
end

--- The value of every control for a machine, or nil for the clean one, and
-- the version of the synths that has them.
-- cal: the calibration values by key; wear: 0..1
function Machines.tone(name, cal, wear)
  if name == "minidisc" then return disc_tone(cal, wear), "disc" end
  local m = machines[name]
  if not m then return nil, "none" end
  local speed = SPEEDS[cal.speed]
  local bias = cal.bias / 100
  local under, slow = math.max(0, -bias), 1 / math.sqrt(speed)
  -- a speed error of e at f Hz moves the place read by e / (2 pi f) seconds
  local function samples(percent, f) return percent / 100 / (2 * math.pi * f) * 48000 end
  return {
    wow = samples(m.wow, 0.55) * cal.wow / 100 * slow * (1 + wear * 8),
    flutter = samples(m.flutter, 7.1) * cal.flutter / 100 * slow * (1 + wear * 6),
    drops = m.drops + 3 * wear * wear,
    xtalk = util.dbamp(m.xtalk + cal.xtalk),
    hiss = util.dbamp(m.hiss + cal.hiss + 10 * wear + 3 * math.log(1 / speed, 2)),
    bump = m.bump,
    bumpFreq = m.bump_freq * speed,
    playLp = math.min(20000, m.play_high / slow * (1 - 0.55 * wear) * (1 - 0.007 * cal.azimuth)),
    recGain = util.dbamp(cal.level),
    drive = m.drive * (1 + under * 0.6),
    -- too little bias distorts and is bright, too much is dull
    asym = m.asym + under * 0.3,
    tilt = -5 * bias,
    emph = m.emph,
    low = m.low,
    recLp = math.min(20000, m.high / slow),
  }, "tape"
end

return Machines
