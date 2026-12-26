# fx

An fx rack and mixing console with recording for norns. Use send and insert effects with your norns scripts, audio files, audio inputs and softcut with many available fx mod scripts and record them into a 4-track tape.

fx v2 is not only a mod that adds fx capabilities to be used by other scripts but also it's a script by itself (launchable from SELECT > fx) which works as a standalone fx rack, mixing console and tape recorder which can be used to process audio from external inputs, softcut and audio files.

This is v2, built for norns 3.x. It's an overhaul of the original sixolet fx v1. Do not install it alongside v1 in `dust/code/fx` as only one copy should be installed. v1 plugins and engines written for v1 still work. Please open an an issue if you encounter problems with compatibility.
Routing softcut through the rack uses norns 3.x audio routing; older norns versions do not have this feature.

Read the [user manual](MANUAL.md) for everyday use, or [the design notes](docs/DESIGN.md)
for the signal routing and implementation. For the tape workflow, see [docs/TAPE_CONTROLS.md](docs/TAPE_CONTROLS.md).

Install the script using maiden with:

```text
;install https://github.com/carlosedp/fx
```

## Signal flow

Everything the rack can route. `[brackets]` are params; the main bus is
SuperCollider's output, which is where any script's engine plays.

```text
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

Main characteristics:

- **Inserts process the whole main bus.** That includes the engine, and the
  audio input or softcut once you bring them in. Without the rack, those
  sources reach the mixer after SuperCollider and cannot go through effects.
- **A send can tap and return on different sides of the inserts.** Pre to post
  is the usual parallel effect. Pre to pre sends the send through the inserts
  too.
- **Post tap with pre return makes a feedback loop.** The signal leaves the
  inserts, passes through the send and comes back into the inserts. Both send
  cross-feeds make another loop; just `a to send b` is a simple delay feeding
  a reverb.
- **The sidechain is only heard by effects that use it.** With `audio in` as
  the source and the input level at zero, a kick on the input can duck the
  engine without being audible itself.
- **An effect can be loaded more than once.**

In SuperCollider the rack is one group placed directly after norns' output
group. Some engines (Sines, for one) add an output stage at the end of the
node tree when they load, after the rack, so once a script's engine is up the
rack is moved to the end again. A node an engine adds there later, while the
script runs, is not processed. The tree, for an engine that stays in its
group:

```text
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

After installing fx and any additional fx mods, turn them on under SYSTEM > MODS, then restart
norns. Most scripts that support fx mods will show these fx rows at the end of their params menu:

- **fx rack**: what is loaded in each insert and send slot. Inserts run in slot
  order. Turn E3 to browse effects and press K3 to load the one shown; a `?`
  marks a choice that has not been applied yet.
- **fx input**: how much audio from the inputs enters the rack, in stereo or
  summed to mono. The input then passes through the inserts and send taps just
  like the engine. Turn the norns monitor level down to hear only the processed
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

|                    |                                                                                     |
| ------------------ | ----------------------------------------------------------------------------------- |
| E2                 | select a row                                                                        |
| E3                 | dry/wet of an insert, or the level of the input or a send                           |
| K3                 | bypass on/off                                                                       |
| K1 + E2            | move the effect up or down in its chain                                             |
| K1 + E3            | scroll through the effects, release K1 to load the one shown (`-` empties the slot) |
| K1 + E3 on a level | fine adjustment: the input, send and mod levels, sidechain gain                     |
| K1 + K3            | open the row: an effect's params, or the routing of a send or the input             |
| K2                 | back                                                                                |

Inside an opened row, E2 selects a param and E3 changes it. K3 toggles a
switch, while K2 takes you back to the rack. Hold K1 while turning E3 for fine
adjustment: values move in twentieth-size steps and show extra decimals. Use
this for a precise dry/wet too; counting and option params keep their normal
step. A quick tap of K1 leaves the menu, as it does elsewhere on norns.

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

### The fx script host

In addition to the mod, the script installs **fx** in SELECT. It turns the rack into a mixing
console for norns' audio inputs or a sound file, while no other script is running.
It needs the mod to be enabled. Turn E1 to move between its five pages.

**MIX** has a strip for each level the rack has, with the rack's meters:

![MIX: console strips with faders and meters, a file playing](docs/img/fx-mix.png)

| strip           | fader (E3)                                  | K2                                                                              |
| --------------- | ------------------------------------------- | ------------------------------------------------------------------------------- |
| in              | the audio inputs into the rack              | stereo / mono (mono sums both inputs: one guitar on input 1 reaches both sides) |
| file            | the file player                             | play / stop                                                                     |
| snd, ret (a, b) | a send's level and its return               | where it taps / where it returns: pre or post insert                            |
| out             | the rack's output, which is LEVELS > engine | the dry input monitor on / off                                                  |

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

**TAPE** is a four-track recorder built around the rack. It captures the sound
at the end of the chain. Each track can play **direct** to the output, pass
through the **rack** for imprinting effects onto them (and maybe re-recording), or be turned **off**.

| control           | does                                                                                                                                                    |
| ----------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------- |
| E2                | scrub along the tape                                                                                                                                    |
| E3                | select the tape, the tracks or pair of tracks(stereo) to record or track editing                                                                        |
| K2                | play / stop; on a take, stop takes you back to where it began                                                                                           |
| K2 held           | go to the start of the tape; hold again to go to the end of the last take                                                                               |
| K3                | starts/stops recording;                                                                                                                                 |
| E3 on edit option | Edit; keep turning right to change the track. In Edit, K2 lifts, K3 drops, K1 + K2 splits or joins, K1 + E2 slides a take, K1 + E3 moves the loop along |
| K1 + E1           | playback speed, negative values plays backwards                                                                                                         |
| K1 + E2, K1 + E3  | set loop start, loop end (not in Edit)                                                                                                                  |
| K1 + K2           | loop on / off                                                                                                                                           |
| K1 + K3           | undo the last take; again to redo it                                                                                                                    |

![TAPE: the deck while recording to tracks 3 and 4](docs/img/fx-tape.png)

The bars between the reels show the level of an incoming take, even while the
tape is stopped. You get one bar for a mono track or two for a stereo pair,
with peaks held briefly. Below them, the tape passes the erase, record and play
heads, and each head lights up when it is working. The icon beside the left
reel follows K2, and the one beside the right reel follows K3. It shows play
and record, loop and undo while K1 is held, or entry to the tape menu. Lit
squares show which tracks will record. The four lanes show each track's
recordings. The menu opens, creates, renames and deletes tapes, erases a track,
changes the record mode and sets loop points at the tape head.

![The machines while recording: studio, vintage, cassette and minidisc](docs/img/fx-machines.png)

**TRACKS** is the tape's mixer and works like MIX: E2 track, E3 level, K1 + E3
pan, K2 where the track plays (direct, off, rack), K3 mute. Hold K1 + K2 to silence
the tape (break) or K1 + K3 to repeat a short piece of it (chop); K1 + E2 sets how
long that piece is. The tape runs on underneath, so it comes back in time.

![TRACKS: a strip per track, the fourth one muted](docs/img/fx-tracks.png)

- Recording to track 1, 2, 3 or 4 makes a mono take. Recording to 1+2 or 3+4
  makes a stereo take, panned left and right.
- To print effects onto a track, send that track through the rack and record
  back onto the same track. To bounce tracks 1 and 2 onto 3+4, route 1 and 2
  to `rack` and record to `3+4`. Lower `in` and `file` on MIX if they should
  not be included.
- New takes overdub what is already there. Choose `replace` in record mode to
  overwrite instead. A track that plays through the rack is always replaced
  when it records, so it cannot be heard twice.
- Lift removes the loop, or the piece under the tape head, from the selected
  tracks and keeps it in the clip memory. Drop puts it at the current head
  position, on another track or tape if you choose. Drop it again to repeat
  it. The menu can also copy a piece without lifting it. Undo reverses a lift
  or drop.
- Split cuts a take in two, so that you can lift or slide each part on its own.
  Slide moves a take until it meets the next one. `lift all tracks` in the menu
  lifts from all four tracks, and `merge drop` mixes that onto a track or pair.
- `machine` in the tape menu chooses how the recorder behaves: `clean` (the
  default, with no added colour), `studio`, `vintage`, `cassette` or
  `minidisc`. `wear` ages the machine. `calibrate...` adjusts record level,
  bias, azimuth, speed, wow, flutter, hiss and crosstalk. Minidisc adds record
  level, disc mode and laser error. Saturation and the record-side bandwidth
  stay with each take; playback noise and drift follow the machine and can be
  changed later. The tape remembers all of these settings.
- `grid...` puts the tape in time. Choose a bar, beat, half-beat or quarter-beat
  grid, then movement, loop points and drops land on grid lines. Positions are
  shown as bar.beat.sixteenth. The tape remembers tempo, grid and beats per
  bar, and norns follows that tempo while a grid is active. In `on the grid`
  mode, takes begin and end on the next line. Press K3 once more while a take
  is waiting to end it immediately. A take can count in for one or two bars,
  and a click can stay running; the count-in and click are never recorded.
- The tape plays and records from 25 to 200 percent speed, forwards or
  backwards. A take recorded at half speed is an octave higher and twice as
  fast at normal speed. Speed changes can glide, even during a take, but the
  tape waits for the take to end before changing direction. Speed is not saved.
- A take can wait for sound. In the tape menu, set `take starts` to `on signal`
  and choose a signal level. K3 then arms the take and shows a blinking ring.
  A stopped tape waits for a loud enough signal. A playing tape keeps moving
  and starts recording when the signal appears. The marks beside the VU show
  the threshold.
- Tapes are 30 seconds, 1 to 5 minutes or 5:49 long (`new tape length` in the
  tape menu) and are held in memory, about 45 MB per minute. One that does not
  fit is refused.
- Takes are saved when they end, to `dust/audio/fx/tapes/<name>/` as WAV files.
- `save mix as file` in the menu plays the tape and saves what you hear, effects
  included, as a stereo WAV in `dust/audio/fx/mixes`. With the loop on it saves
  the loop, at its exact length.
- The whole tape can be worked from a MIDI controller. The settings are in
  PARAMETERS > EDIT > tape and the actions in `tape buttons`; map them in
  PARAMETERS > MAP. `docs/TAPE_CONTROLS.md` lists them all, and compares the
  controls with the OP-1's.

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

Here is the shortest possible effect, written in SuperCollider as `lib/` inside
your mod:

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

|                               |                                              |
| ----------------------------- | -------------------------------------------- |
| `FxRack.key`                  | the sidechain signal, stereo                 |
| `FxRack.env`                  | its envelope, 0 to 1 for a full-scale signal |
| `FxRack.mod(n)`               | mod value n (1 to 4), 0 to 1                 |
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

A script can ask fx to build a rack during `init`, without treating fx as a
required dependency:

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

`insert`, `a` and `b` list effects in slot order. Each entry is a name, or a
table containing the name, dry/wet (`mix`), bypass and any effect params.
Naming an effect twice uses another copy if one is available. `params` sets fx
params by id. Use a scene name as a string instead of the table to request a
saved rack. Effects that are not installed are skipped.

This is a request, not an override. With **keep rack** on, a rack that is
already running takes priority. With it off, values loaded from the script's
PSET take priority. Add `replace = true` to take over a running rack anyway.
Requests made after `init` follow the same rules and are applied immediately.

## Engines

Nothing is needed for inserts or the send levels in **fx sends**. An engine
that wants per-voice sends can write to `FxSetup.sendA` / `FxSetup.sendB`
(also `~sendA` / `~sendB`), as in v1.

## Tests

```
lua5.3 test/run.lua [path/to/norns/lua]   # Lua core against the real paramset
test/run_sc.sh                            # click test; needs sclang and JACK
```
