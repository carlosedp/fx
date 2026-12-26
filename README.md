# fx

A send and insert effects rack for norns, usable with any script. SuperCollider
effects are placed in a serial insert chain on the engine output or in one of
two send chains.

This is v2, written for norns 3.x. It replaces v1 in `dust/code/fx`; do not
keep both installed. v1 plugins and v1-aware engines keep working. Routing
softcut through the rack uses the audio routing functions of 3.x and is left
out where norns does not have them.
User manual: [MANUAL.md](MANUAL.md). Design notes: [docs/DESIGN.md](docs/DESIGN.md).

## Signal flow

Everything the rack can route. `[brackets]` are params; the main bus is
SuperCollider's output, which is where any script's engine plays.

```
 SOURCES                         MAIN BUS
                                    ║
 engine of any script ──┬──────────►║
                        │           ║
   softcut's input ◄────┘           ║
     dry, [LEVELS: input engine],   ║
     only with softcut through rack ║
                                    ║
 audio in ── [input level, mode] ──►║
 softcut ─ [softcut: through rack] ►║
                                    ║
                                    ╟──► SEND A / B   tap: pre insert
                                    ║      [send level]
                                    ║◄── SEND A / B   return to: pre insert
                                    ║      [return level]
                               ┌────╨────┐
                               │  ins 1  │
                               │  ins 2  │  in series, each with
                               │  ins 3  │  [dry/wet] and [bypass]
                               │  ins 4  │
                               └────╥────┘
                                    ╟──► SEND A / B   tap: post insert
                                    ║      [send level]
                                    ║◄── SEND A / B   return to: post insert
                                    ║      [return level]
                                    ▼
                 norns mixer: reverb, compressor, tape, output


 SEND A  (send b is the same, with a and b exchanged)

 tap from the main bus ─────┐
 send b ── [b to send a] ───┼─► limiter ─► a 1 ─► a 2 ─┐
 voices of an fx-aware      │                100 % wet │
 engine ────────────────────┘                          │
                                                       │
         main bus ◄── [return level] ◄─────────────────┤
         send b   ◄── [a to send b]  ◄─────────────────┘


 SIDECHAIN AND CONTROL  (for the effects that read them)

 [sidechain: off | rack input | audio in | send a | send b | softcut]
     ─► [sc gain] ─► key signal + its envelope
 [mod 1] .. [mod 4]   four values any effect may follow; map them
                      to MIDI or set them from a script
 tempo                the norns clock, for synced effects
```

What follows from it:

- **Inserts** process everything on the main bus: the engine, and the audio
  input and softcut once they are brought in. Without the rack those two are
  mixed in after SuperCollider and cannot be processed.
- **A send is tapped and returned on either side of the inserts**, each side
  chosen separately. Pre tap with post return is the usual parallel effect;
  pre tap with pre return sends the effect through the inserts too.
- **Post tap with pre return is a feedback loop**: out of the inserts, through
  the send, back into the inserts. So are `a to send b` and `b to send a`
  together. `a to send b` alone is a delay feeding a reverb.
- **The sidechain is heard only by effects that use it.** With `audio in` as
  the source and the input level at 0, a kick on the input can duck the
  engine without being in the rack itself.
- An effect can be loaded more than once (see copies, below).

In SuperCollider the rack is one group placed directly after norns' output
group. Some engines (Sines, for one) add an output stage at the end of the
node tree when they load, after the rack, so once a script's engine is up the
rack is moved to the end again. A node an engine adds there later, while the
script runs, is not processed. The tree, for an engine that stays in its
group:

```
1 group
   group  Crone.context.ig     adc passthrough to Crone.context.in_b
   group  Crone.context.xg     the script's engine, writing to the main bus
                               [0, 1]
   group  Crone.context.og
   group  FxRack.group
      fxTap                    the engine alone -> server outputs 3, 4,
                               for softcut to record
      fxInput                  audio inputs (in_b) -> main bus
      fxInput                  softcut (server inputs 3, 4) -> main bus
      fxKey                    the chosen sidechain source -> key bus
                               and envelope
      group  preTaps           the tap of each send with tap = pre insert
      group  preSends          the sends that return pre insert
      group  insert            ins 1..4, each replacing the main bus in place
      group  postTaps          the tap of each send with tap = post insert
      group  postSends         the sends that return post insert
         group  send a
            fxInlet            taps and send b -> the send's own bus,
                               behind a limiter
            group  chain       a 1, a 2, in place on that bus
            fxReturn           -> main bus
            fxReturn           -> send b
```

A loop works because a send reads its input one block late when the writer
runs after it. An empty send is muted, and removed effects ring out before
their node is freed.

## Using it

Enable the mod and its effect plugins under SYSTEM > MODS and restart. Every
script then has these at the end of its params menu:

- **fx rack**: what is in each insert and send slot. Inserts run in slot order.
  Turn E3 to scroll through the effects and press K3 to load the one shown; a
  `?` marks a choice that is not loaded yet.
- **fx input**: the level of the audio inputs into the rack, stereo or summed
  to mono. The input then passes through the inserts and send taps like the
  engine does. Turn the norns monitor level down to hear only the processed
  signal. **softcut** (norns 3.x) can be set to "through rack": its output
  then goes into the rack instead of straight to the norns mixer. Softcut
  still records the engine at the level the script or LEVELS > "input engine"
  sets, but it records the engine as it is before the rack, so softcut never
  records itself and effects are heard once, on playback.

  Through the rack, softcut reaches the norns mixer inside the engine signal,
  which changes what some of the mixer's own controls do:

  - LEVELS > "softcut" still sets softcut's level: the mod applies it where
    softcut enters the rack. The "engine" level now scales softcut too, and
    the LEVELS softcut meter stays at zero; softcut shows on the engine meter.
  - REVERB > "input softcut" does nothing. Softcut reaches the norns reverb
    through "input engine", at the engine's send level. For reverb on softcut
    alone, put a reverb on an fx send instead.
  - Tape's multitrack source "softcut" records nothing; the main tape, which
    records the output, still has softcut.
- **fx sends**: per send, the level tapped from the engine output, where it is
  tapped (pre/post insert), the return level, where it returns, and the level
  from its effects into the other send (delay into reverb).

  Two settings make a feedback loop: a post-insert tap with a pre-insert
  return, and both "a to send b" and "b to send a" above zero. Each send input
  has a limiter, so a loop stays below full scale, but it can sustain or howl:
  bring the levels up slowly.
- **fx sidechain + mod**: where the sidechain signal comes from and its gain,
  and the four mod values. They do nothing by themselves: effects that have a
  sidechain or follow a mod value read them.
- **fx scenes**: save and load scenes, which are the whole rack, and presets
  per effect. "save as default scene" makes a scene the one a script starts
  with when no rack is running and it has none of its own; "save as default"
  makes a preset the effect's starting values. Files live in `dust/data/fx/`.
- one group per effect, with `slot` (none / send a / send b / insert; E3 then
  K3, as in the rack), dry/wet and the effect's own params.

Effects fade in and out, and tails ring out when an effect is removed or
bypassed. Every effect has a bypass: in its own group, or for older (v1)
plugins in **fx rack** as "<effect> bypass".

### The rack page

SYSTEM > MODS > fx shows the whole rack in signal order: the input, the four
inserts, and each send with its two slots. Inserts show their dry/wet (or
`byp` when bypassed), the input and the sends their level. On the right are
meters for the rack input (i), the two sends (a, b) and the rack output (o);
at the top the average / peak CPU of SuperCollider.

| | |
|---|---|
| E2 | select a row |
| E3 | dry/wet of an insert, or the level of the input or a send |
| K3 | bypass on/off |
| K1 + E2 | move the effect up or down in its chain |
| K1 + E3 | scroll through the effects, release K1 to load the one shown (`-` empties the slot) |
| K1 + E3 on a level | fine adjustment: the input, send and mod levels, sidechain gain |
| K1 + K3 | open the row: an effect's params, or the routing of a send or the input |
| K2 | back |

In an opened row E2 selects a param, E3 changes it, K3 toggles a switch and
K2 goes back to the rack. K1 + E3 changes a value in steps a twentieth of the
normal size and shows more decimals meanwhile; use this for a fine dry/wet
too. Params that count or choose keep their normal step. Hold K1 for a moment before pressing K3: a quick
tap of K1 leaves the menu, as everywhere on norns.

An opened effect ends with **preset** (E3 picks one of the effect's presets,
K3 loads it), **save preset...** and **copies**: how many of that effect the
rack offers, up to four. A second copy appears among the effects as
"<effect> 2" and can be loaded at once; its own params (and so its place in
scenes) come with the next script start. Copies share the effect's presets.
Older (v1) plugins have one copy.

Below the sends are rows for the **sidechain** source and **mod 1**; open
them for the gain and the other mod values.

Below the rack:

- **scene** and **save scene...**: E3 picks a scene and K3 loads it; save
  asks for a name. A scene holds the whole rack: which effects are where, the
  sends and input, and every effect's own settings. These are the same scenes
  as in **fx scenes**, and they work with any script.
- **keep rack**: who the rack belongs to.
  - On (the default), it is yours: it keeps running across script changes, and
    a script's PSETs neither save it nor change it. Save it as a scene. After
    a restart the rack starts from the scene named `default`, if there is one.
  - Off, it is the script's: PSETs save and recall it, and each script starts
    from its own PSET or the default scene.

  Older versions always put the rack in PSETs. Those PSETs still recall it,
  with **keep rack** off. Saving over one with it on leaves the rack out.
- **fade**: the fade time for loading and bypass.

The page and the params menu show the same things; change them in either.
With no script loaded you can still place, move and bypass effects and set
dry/wet, but effect params, sends, input and scenes need a running
script: load the **fx** script below for those.

### The fx script

The mod also installs a script, **fx** in SELECT, that makes the rack a
mixing console of its own: for processing what is patched into the norns
inputs, or a sound file, with no other script. It needs the mod enabled.
E1 switches between five pages.

**MIX** has a strip for each level the rack has, with the rack's meters:

![MIX: console strips with faders and meters, a file playing](docs/img/fx-mix.png)

| strip | fader (E3) | K2 |
|---|---|---|
| in | the audio inputs into the rack | stereo / mono (mono sums both inputs: one guitar on input 1 reaches both sides) |
| file | the file player | play / stop |
| snd, ret (a, b) | a send's level and its return | where it taps / where it returns: pre or post insert |
| out | the rack's output, which is LEVELS > engine | the dry input monitor on / off |

E2 selects a strip; K3 mutes it, and K3 again brings the level back.
Play and each mute are also params (`fxh_play`, `fxh_mute_in` ...
`fxh_mute_out`), for MIDI maps; they are not saved in PSETs.
Meters: the rack's input on `in`, each send's effects on its `ret`, the
rack's output on `out`.

**RACK** is the rack page from SYSTEM > MODS > fx, with everything working
since a script is running: effects, order, bypass, dry/wet, each effect's
params and presets, the sends and input routing, and scenes.

![RACK: the rack page inside the script, two inserts loaded](docs/img/fx-rack.png)

**FILE** plays a mono or stereo sound file from `dust/audio` through the rack:
K3 chooses a file, K2 plays and stops, E2 seeks and E3 sets its level. It
loops unless loop is turned off with K1 + K2 (hold K1 first) or in the
params menu. The file streams from disk,
so it can be any length.

![FILE: a file playing, with its position and level](docs/img/fx-file.png)

**TAPE** is a four-track recorder around the rack. It records what leaves the
rack, and each of its tracks plays back **direct** (heard, but not recorded
again), through the **rack** like any other source, or not at all (**off**).

| control | does |
| ------- | ---- |
| E2 | move along the tape |
| E3 | the track or pair to record; one step before track 1 is the tape itself |
| K2 | play / stop; the stop after a take goes back to where it began |
| K2 held | go to the start of the tape; from there, to the end of the last take |
| K3 | record on / off; on the tape, its menu |
| E3 one step past 3+4 | edit: K2 lifts, K3 drops, K1 + K2 splits or joins, K1 + E2 slides a take, K1 + E3 moves the loop along |
| K1 + E1 | speed, through slow into backwards |
| K1 + E2, K1 + E3 | loop start, loop end (not in edit) |
| K1 + K2 | loop on / off |
| K1 + K3 | undo the last take; again to redo it |

![TAPE: the deck while recording to tracks 3 and 4](docs/img/fx-tape.png)

The bars between the reels show the level a take would get, also while the
tape is stopped: one for a single track, two for a pair, with the peak held.
Under them the tape runs past the erase, record and play heads, each lit while
it works. The icon left of the reels is K2, the one on the right K3: play and
record, lit while they are on, loop and undo while K1 is held, or the tape
menu. The lit squares are the tracks a take goes to. The four
lanes show where each track holds a recording. The menu loads, makes,
renames and deletes tapes, erases the chosen track, sets the record mode, and
puts a loop point where the tape is.

![The machines while recording: studio, vintage, cassette and minidisc](docs/img/fx-machines.png)

**TRACKS** is the tape's mixer and works like MIX: E2 track, E3 level, K1 + E3
pan, K2 where the track plays (direct, off, rack), K3 mute. Hold K1 + K2 to silence
the tape (break) or K1 + K3 to repeat a short piece of it (chop); K1 + E2 sets how
long that piece is. The tape runs on underneath, so it comes back in time.

![TRACKS: a strip per track, the fourth one muted](docs/img/fx-tracks.png)

- Recording to 1, 2, 3 or 4 is mono, the mean of both sides; 1+2 and 3+4
  record in stereo and pan the pair left and right.
- To print effects onto a track, set it to `rack` and record to that same
  track. To bounce, set 1 and 2 to `rack` and record to 3+4. Turn `in` and
  `file` down on MIX if they should not be on it.
- Takes add to what is there; set `record mode` to `replace` to overwrite. A
  track that plays through the rack is always replaced.
- Lift takes the loop, if it is on, or else the recorded part under the head,
  off the chosen tracks. Drop puts it where the tape is, on any track or pair,
  or on another tape; dropping again repeats it. The menu can also copy
  without lifting. Undo takes back a lift or a drop.
- Split cuts a take in two, so that you can lift or slide each part on its own.
  Slide moves a take until it meets the next one. `lift all tracks` in the menu
  lifts from all four tracks, and `merge drop` mixes that onto a track or pair.
- `machine` in the tape's menu is what the tape runs on: `clean` (the default,
  no colour), `studio`, `vintage`, `cassette` or `minidisc`. `wear` ages it, and
  `calibrate...` has record level, bias, azimuth, speed, wow, flutter, hiss and
  crosstalk; for the minidisc record level, disc mode and laser error.
  Saturation, the record side's bandwidth and the minidisc's coding stay on the
  tape; the rest is heard on playback and changes with the machine. All are
  kept with each tape.
- `grid...` in the tape's menu puts the tape in time: with a grid of a bar, a
  beat, a half or a quarter, moving, loop points and drops go from line to
  line and places read as bar.beat.sixteenth. Tempo, grid and beats per bar
  are kept with the tape, and with a grid norns' clock takes that tempo. While
  the tape runs, takes begin and end on the next line (`takes`: `on the grid`,
  or `at once`); pressing K3 once more while a take waits for its last line ends
  it there and then. A take can be counted in for one or two bars, and a click can stay on; neither
  is recorded.
- The tape runs at 25 to 200% of normal speed, forwards or backwards, for
  playing and recording: a take made at half speed is an octave up at normal
  speed. Changes glide, also during a take; only the direction waits until the
  take has ended. Speed is not saved.
- A take can wait for a signal: set `take starts` to `on signal` in the tape's
  menu, and the level under it. K3 then arms (a blinking ring); the tape stands
  still until something louder comes out of the rack, or, if it is playing,
  goes on and punches in there. The marks beside the VU are the level.
- Tapes are 1, 3 or 5:49 minutes long (`new tape length` in the params menu)
  and are held in memory: about 45, 130 and 270 MB. One that does not fit is
  refused.
- Takes are saved when they end, to `dust/audio/fx/tapes/<name>/` as WAV files.
- `save mix as file` in the menu plays the tape and saves what you hear, effects
  included, as a stereo WAV in `dust/audio/fx/mixes`. With the loop on it saves
  the loop, at its exact length.
- The settings are also in PARAMETERS > EDIT > tape. Most can be mapped to MIDI;
  `docs/TAPE_CONTROLS.md` lists which, and compares the controls with the OP-1's.

Notes:

- The norns monitor (the dry input, mixed after the rack) is muted while the
  script runs, so you hear the input through the rack only; `out` K2 or the
  `dry monitor` param brings it back. LEVELS > monitor is restored when the
  script ends.
- At its first start the script turns the input level up.
- When the script ends it saves its own settings to `dust/data/fx/last.pset`
  and the rack, input and send levels as a scene, `dust/data/fx/last.fxs`
  (not listed with the scenes), and reads them back at the next start: the
  console comes back as you left it, also after a restart. With **keep
  rack** on, a rack that is already running wins and the saved scene is
  loaded only when nothing runs; with it off, `last.pset` holds the whole
  console and the saved scene is not used.
- PSETs saved from the script's params menu hold the whole console only with
  **keep rack** off. With it on they hold the script's own settings: file,
  level, loop and dry monitor.
- `out` is the norns engine level, which every script shares. Mutes are
  undone when the script ends.

## Writing an effect

SuperCollider, in `lib/` of your mod:

```supercollider
FxMyDelay {
    *initClass {
        Class.initClassTree(FxUnit);
        FxUnit.register(\mydelay, { |in, time = 0.3, fb = 0.4|
            var local = LocalIn.ar(2) + in;
            LocalOut.ar(DelayC.ar(local, 2, time) * fb);
            local  // the wet signal
        }, (tail: 4));
    }
}
```

The function receives the stereo input and returns the wet signal. Its other
arguments become lagged controls. `tail` is how long the output keeps ringing
after the effect is removed.

That file can be the whole plugin. Give the controls specs and the rack makes
the params itself; the file only has to be somewhere under `dust/code`:

```supercollider
FxUnit.register(\mydelay, { |in, time = 0.3, fb = 0.4| ... }, (
    tail: 4,
    title: "My Delay",
    specs: (time: [0.01, 2, \exp, 0, 0.3, "s"], fb: [0, 0.95]),
));
```

A control without a spec gets one if SuperCollider has a spec of that name
(`\freq`, `\rq`, ...) and is otherwise left at its default. The default
value is the one in the function. `instances: 2` offers two copies from the
start.

Inside the function these read the shared signals:

| | |
|---|---|
| `FxRack.key` | the sidechain signal, stereo |
| `FxRack.env` | its envelope, 0 to 1 for a full-scale signal |
| `FxRack.mod(n)` | mod value n (1 to 4), 0 to 1 |
| `FxRack.tempo`, `FxRack.beat` | the norns clock in bpm, and seconds per beat |

```supercollider
// a ducker, and a delay of a dotted eighth
FxUnit.register(\duck, { |in, depth = 1| in * (1 - (FxRack.env * depth).clip(0, 1)) },
    (specs: (depth: [0, 1])));
FxUnit.register(\sync, { |in| DelayC.ar(in, 4, (FxRack.beat * 0.75).min(4)) }, (tail: 4));
```

For option and switch params, formatters or factory presets, describe the
params in Lua instead, in `lib/mod.lua`:

```lua
local fx = require 'fx/lib/fx'

fx.register{
  name = "mydelay",
  title = "My Delay",
  params = function()
    return {
      { id = "time", spec = controlspec.new(0.01, 2, 'exp', 0, 0.3, 's') },
      { id = "fb", name = "feedback", spec = controlspec.new(0, 0.95, 'lin', 0, 0.4) },
    }
  end,
}
```

Param types: `control` (default), `taper`, `number`, `option`, `binary`.
`instances = 2` offers two copies. A Lua description replaces the specs.

Factory presets go in `presets/<name>/<preset>.fxp` in the plugin's directory.
Save them on the device from **fx scenes** and copy them from
`dust/data/fx/presets/<name>/`.

## Scripts

A script can ask for a rack in its `init`, without depending on the mod:

```lua
local ok, fx = pcall(require, 'fx/lib/fx')
if ok then
  fx.request{
    insert = { "mydelay", { "drive", mix = 0.4, gain = 2 } },
    a = { "reverb" },
    params = { fx_send_a_level = 0.3 },
  }
end
```

`insert`, `a` and `b` list effects in slot order: a name, or a table of the
name with its dry/wet (`mix`), `bypass` and own params. An effect named twice
uses a second copy if there is one. `params` sets any fx param by id, and a
string instead of the table names a scene. Effects that are not
installed are skipped.

It is a request. With **keep rack** on a rack that is already running comes
first, and with it off the fx values in the PSET the script loads; add
`replace = true` to take over a running rack anyway. Called later than `init`, it
is applied at once under the same rule.

## Engines

Nothing is needed for inserts or the send levels in **fx sends**. An engine
that wants per-voice sends can write to `FxSetup.sendA` / `FxSetup.sendB`
(also `~sendA` / `~sendB`), as in v1.

## Tests

```
lua5.3 test/run.lua [path/to/norns/lua]   # Lua core against the real paramset
test/run_sc.sh                            # click test; needs sclang and JACK
```
