# fx

fx is an effects rack and mixing console with recording for norns. It gives you
insert and send effects for your norns scripts, sound files, audio inputs and
softcut. The effects come from the many fx mods that are available. You can
record the result to a four-track tape.

fx v2 is two things:

- **A mod** that adds the effects rack to other scripts.
- **A script** that you start from SELECT > fx. It is a standalone effects rack,
  mixing console and tape recorder. Use it to process external inputs, softcut
  and sound files.

This is v2, built for norns 3.x. It is [vehka's](https://github.com/vehka/fx)
overhaul of the original [fx v1](https://github.com/sixolet/fx) by sixolet,
developed further here. Do not install it alongside v1. Keep only one copy, in
`dust/code/fx`.
Plugins and engines written for v1 still work. If you have a compatibility
problem, please open an issue.

To route softcut through the rack, fx uses the audio routing of norns 3.x. Older
norns versions do not have this feature.

- [User manual](MANUAL.md): everyday use.
- [Tape controls](docs/TAPE_CONTROLS.md): the tape workflow.
- [Design notes](docs/DESIGN.md): the signal routing and the implementation.

Install the script from maiden:

```text
;install https://github.com/glassgarden/fx
```

## Signal flow

The diagram shows everything the rack can route. Names in `[brackets]` are
params. The main bus is SuperCollider's output, where the engine of any script
plays.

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

These are the main characteristics:

- **Inserts** process everything on the main bus. This is the engine, plus the
  audio input and softcut when you bring them into the rack. Without the rack,
  norns mixes the audio input and softcut in after SuperCollider, so effects
  cannot process them.
- **Each send has a tap and a return.** You can put each of them before or
  after the inserts, separately. A pre tap with a post return is the usual
  parallel effect. A pre tap with a pre return also sends the effect through
  the inserts.
- **A post tap with a pre return is a feedback loop.** The signal leaves the
  inserts, goes through the send, and enters the inserts again. `a to send b`
  and `b to send a` together also make a loop. `a to send b` alone does not. It
  can feed a delay into a reverb, for example.
- **Only effects that use the sidechain respond to it.** For example, set the
  source to `audio in` and the input level to 0. A kick on the input can then
  duck the engine, but the kick itself is not in the rack.
- You can load an effect more than once. See **copies** in
  [The rack page](#the-rack-page).

In SuperCollider, the rack is one group directly after norns' output group.
Some engines, such as Sines, add an output stage at the end of the node tree
when they load. That stage is then after the rack. For this reason, the mod
moves the rack to the end again after the script's engine loads. If an engine
adds a node at the end later, while the script runs, the rack does not process
that node.

This is the tree for an engine that stays in its group:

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
runs after it. The rack mutes an empty send. When you remove an effect, its
tail rings out before the rack frees its node.

## Using it

Install fx and the effect mods you want. Turn them on under SYSTEM > MODS, then
restart norns. Every script then has these groups at the end of its params menu:

- **fx rack**: the effect in each insert and send slot. Inserts run in slot
  order. Turn E3 to scroll through the effects, then press K3 to load the one
  shown. A `?` marks a choice that is not loaded yet.
- **fx input**: the level of the audio inputs into the rack, in stereo or
  summed to mono. The input then passes through the inserts and send taps, as
  the engine does. To hear only the processed signal, turn the norns monitor
  level down.

  This group also has **softcut** (norns 3.x). Set it to "through rack" to send
  softcut's output into the rack instead of straight to the norns mixer.
  Softcut still records the engine, at the level set by the script or by
  LEVELS > "input engine". It records the engine as it is before the rack. As a
  result, softcut never records itself, and you hear the effects once, on
  playback.

  Through the rack, softcut reaches the norns mixer inside the engine signal.
  This changes some of the mixer's own controls:

  - LEVELS > "softcut" still sets softcut's level. The mod applies it where
    softcut enters the rack.
  - LEVELS > "engine" now scales softcut too.
  - The LEVELS softcut meter stays at zero. Softcut shows on the engine meter.
  - REVERB > "input softcut" does nothing. Softcut reaches the norns reverb
    through "input engine", at the engine's send level. For reverb on softcut
    alone, put a reverb on an fx send instead.
  - Tape's multitrack source "softcut" records nothing. The main tape records
    the output, so it still has softcut.
- **fx sends**: the routing of the two sends. Each send has these settings:

  - the level tapped from the engine output
  - the tap position, pre or post insert
  - the return level
  - the return position, pre or post insert
  - the level from its effects into the other send, for example from a delay
    into a reverb

  Two settings make a feedback loop. One is a post-insert tap with a pre-insert
  return. The other is "a to send b" and "b to send a" both above zero. Each
  send input has a limiter, so a loop stays below full scale. The loop can
  still sustain or howl, so raise the levels slowly.
- **fx sidechain + mod**: the source and gain of the sidechain signal, and the
  four mod values. These do nothing by themselves. Effects that have a
  sidechain or follow a mod value read them.
- **fx scenes**: save and load scenes and presets. A scene is the whole rack. A
  preset belongs to one effect. The files are in `dust/data/fx/`.

  - "save as default scene" sets the scene that a script starts with. It
    applies when no rack is running and the script has no rack of its own.
  - "save as default" makes a preset the starting values of the effect.
- **One group per effect**, with `slot`, dry/wet and the effect's own params.
  The slot is none, send a, send b or insert. Turn E3 to choose it and press K3
  to apply it, as in the rack.

Effects fade in and out. When you remove or bypass an effect, its tail rings
out. Every effect has a bypass in its own group. For older (v1) plugins, the
bypass is in **fx rack** as "<effect> bypass".

### The rack page

SYSTEM > MODS > fx shows the whole rack in signal order: the input, the four
inserts, and each send with its two slots. An insert shows its dry/wet, or
`byp` when it is bypassed. The input and the sends show their level.

The meters on the right show the rack input (i), the two sends (a, b) and the
rack output (o). The top of the page shows the average and peak CPU of
SuperCollider.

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

In an opened row, E2 selects a param and E3 changes it. K3 toggles a switch.
K2 goes back to the rack.

K1 + E3 changes a value in steps a twentieth of the normal size, and shows more
decimals while you turn. You can also use this for a fine dry/wet. Params that
count or choose keep their normal step.

Hold K1 for a moment before you press K3. A quick tap of K1 leaves the menu, as
everywhere on norns.

An opened effect ends with these rows:

- **preset**: E3 picks one of the effect's presets and K3 loads it.
- **save preset...**: saves the effect's settings as a preset.
- **copies**: how many of that effect the rack offers, up to four. A second
  copy appears among the effects as "<effect> 2", and you can load it at once.
  Its own params appear at the next script start. Until then, scenes do not
  include it. Copies share the effect's presets. Older (v1) plugins have one
  copy.

Below the sends are rows for the **sidechain** source and **mod 1**. Open them
for the gain and the other mod values.

Below the rack are these rows:

- **scene** and **save scene...**: E3 picks a scene and K3 loads it. Save asks
  for a name. A scene holds the whole rack: the position of each effect, the
  sends and input, and every effect's own settings. These are the same scenes
  as in **fx scenes**, and they work with any script.
- **keep rack**: sets who the rack belongs to.
  - On (the default), the rack is yours. It continues to run across script
    changes, and a script's PSETs neither save it nor change it. Save it as a
    scene. After a restart, the rack starts from the scene named `default`, if
    there is one.
  - Off, the rack is the script's. PSETs save and recall it. Each script starts
    from its own PSET or the default scene.

  Older versions always put the rack in PSETs. Those PSETs still recall it when
  **keep rack** is off. If you save over one with **keep rack** on, the new
  PSET does not contain the rack.
- **fade**: the fade time for loading and bypass.

The page and the params menu show the same things. You can change them in
either. With no script loaded, you can still place, move and bypass effects and
set dry/wet. Effect params, sends, input and scenes need a running script. Load
the **fx** script below for those.

### The fx script host

The mod also installs a script, **fx** in SELECT. It turns the rack into a mixing
console for the norns audio inputs or a sound file, with no other script. The mod
must be enabled. Turn E1 to move between the five pages.

**MIX** has a strip for each level in the rack, with the rack's meters:

![MIX: console strips with faders and meters, a file playing](docs/img/fx-mix.png)

| strip           | fader (E3)                                  | K2                                                                              |
| --------------- | ------------------------------------------- | ------------------------------------------------------------------------------- |
| in              | the audio inputs into the rack              | stereo / mono (mono sums both inputs: one guitar on input 1 reaches both sides) |
| file            | the file player                             | play / stop                                                                     |
| snd, ret (a, b) | a send's level and its return               | where it taps / where it returns: pre or post insert                            |
| out             | the rack's output, which is LEVELS > engine | the dry input monitor on / off                                                  |

E2 selects a strip. K3 mutes it, and K3 again brings the level back.

Play and each mute are also params (`fxh_play`, `fxh_mute_in` ...
`fxh_mute_out`), so you can map them to MIDI. PSETs do not save them.

The `in` meter shows the rack's input. Each `ret` meter shows the effects of
its send. The `out` meter shows the rack's output.

**RACK** is the rack page from SYSTEM > MODS > fx. Everything on it works,
because a script is running: effects, order, bypass, dry/wet, each effect's
params and presets, the sends and input routing, and scenes.

![RACK: the rack page inside the script, two inserts loaded](docs/img/fx-rack.png)

**FILE** plays a mono or stereo sound file from `dust/audio` through the rack.
K3 chooses a file. K2 plays and stops. E2 seeks and E3 sets the level. The file
loops by default. To turn the loop off, hold K1 and press K2, or use the params
menu. The file streams from disk, so it can be any length.

![FILE: a file playing, with its position and level](docs/img/fx-file.png)

**TAPE** is a four-track recorder built around the rack. It records the sound at
the end of the chain. Each track plays in one of three ways:

- **direct**: straight to the output.
- **rack**: through the effects. You can then record the result back to a track.
- **off**: not at all.

| control          | does                                                                                        |
| ---------------- | ------------------------------------------------------------------------------------------- |
| E2               | move along the tape                                                                         |
| E3               | select the tape menu, a track or a stereo pair to record to, or Edit                        |
| K2               | play / stop. The first stop after a take goes back to where the take began                  |
| hold K2          | go to the start of the tape. Hold it again to go to the end of the last take                |
| K3               | start / stop recording                                                                      |
| K1 + E1          | playback speed. Negative values play backwards                                              |
| K1 + E2, K1 + E3 | set the loop start, set the loop end                                                        |
| K1 + K2          | loop on / off                                                                               |
| K1 + K3          | undo the last take. Press again to redo it                                                  |

To reach **Edit**, turn E3 right past the last pair. To change the track there,
continue to turn E3 to the right. Some controls do a different job in Edit:

| control in Edit | does                                    |
| --------------- | --------------------------------------- |
| K2              | lift                                    |
| K3              | drop                                    |
| K1 + K2         | split a take, or join two takes         |
| K1 + E2         | slide a take                            |
| K1 + E3         | move the loop along by its own length   |

![TAPE: the deck while recording to tracks 3 and 4](docs/img/fx-tape.png)

The page shows these things:

- **The bars between the reels** show the level of an incoming take, even while
  the tape is stopped. A mono track has one bar and a stereo pair has two. The
  bars hold the peaks briefly.
- **The heads** are below the bars. The tape passes the erase, record and play
  heads, and each head lights up when it works.
- **The icons beside the reels** show what the keys do. The left icon follows K2
  and the right icon follows K3. They show play and record, or loop and undo
  while you hold K1. They also show when K3 opens the tape menu.
- **The four lanes** show the recordings on each track. Lit squares show which
  tracks will record.

The tape menu opens, creates, renames and deletes tapes. It also erases a track,
changes the record mode and sets loop points at the tape head.

![The machines while recording: studio, vintage, cassette and minidisc](docs/img/fx-machines.png)

**TRACKS** is the mixer for the tape. It works like MIX:

| control      | does                                             |
| ------------ | ------------------------------------------------ |
| E2           | select a track                                   |
| E3           | level                                            |
| K1 + E3      | pan                                              |
| K2           | where the track plays: direct, off or rack       |
| K3           | mute                                             |
| hold K1 + K2 | break: silence the tape                          |
| hold K1 + K3 | chop: repeat a short piece of the tape           |
| K1 + E2      | the length of the piece that chop repeats        |

The tape continues to run during a break or a chop, so it comes back in time.

![TRACKS: a strip per track, the fourth one muted](docs/img/fx-tracks.png)

Recording:

- **Mono and stereo.** Recording to track 1, 2, 3 or 4 makes a mono take.
  Recording to 1+2 or 3+4 makes a stereo take, panned left and right.
- **Overdub and replace.** New takes add to what is already on the track. To
  overwrite it instead, choose `replace` in record mode. A track that plays
  through the rack is always replaced when it records, so you do not hear it
  twice.
- **Record effects onto a track.** Send the track through the rack and record
  back to the same track.
- **Bounce tracks 1 and 2 to 3+4.** Set tracks 1 and 2 to `rack` and record to
  `3+4`. To leave out the inputs and the sound file, lower `in` and `file` on MIX.
- **Start on the first sound.** In the tape menu, set `take starts` to
  `on signal` and choose a signal level. K3 then arms the take and shows a
  blinking ring. A stopped tape waits for a loud enough signal. A playing tape
  continues to move, and starts to record when the signal appears. The marks
  beside the bars show the threshold.

Editing:

- **Lift** removes a piece from the selected tracks and keeps it in memory. The
  piece is the loop, or the take under the tape head. The menu can also copy a
  piece without lifting it.
- **Drop** puts the piece at the tape head. You can choose another track or tape
  first. Drop it again to repeat it. Undo reverses a lift or a drop.
- **Split** cuts a take in two, so that you can lift or slide each part on its
  own.
- **Slide** moves a take until it meets the next one.
- **`lift all tracks`** in the menu lifts from all four tracks. **`merge drop`**
  mixes that onto a track or a pair.

Sound and time:

- **`machine`** in the tape menu sets how the recorder behaves: `clean`, `studio`,
  `vintage`, `cassette` or `minidisc`. `clean` is the default and adds no color.
  The tape remembers all of the machine settings.
  - `wear` ages the machine.
  - `calibrate...` adjusts record level, bias, azimuth, speed, wow, flutter, hiss
    and crosstalk. For minidisc, it adjusts record level, disc mode and laser
    error.
  - Saturation and the record-side bandwidth stay with each take. Playback noise
    and drift follow the machine, so you can change them later.
- **`grid...`** puts the tape in time. Choose a grid of a bar, beat, half beat or
  quarter beat. Movement, loop points and drops then land on grid lines, and
  positions show as bar.beat.sixteenth.
  - The tape remembers tempo, grid and beats per bar. norns follows that tempo
    while a grid is active, unless norns follows an external clock.
  - In `on the grid` mode, takes start and end on the next line. To end a waiting
    take immediately, press K3 once more.
  - A take can have a count-in of one or two bars, and a click can stay on. The
    tape never records the count-in or the click.
- **Speed** goes from 25 to 200 percent, forwards or backwards. A take recorded at
  half speed is an octave higher and twice as fast at normal speed. Speed changes
  can glide, even during a take. To change direction, the tape waits for the take
  to end. The tape does not save the speed.

Files and MIDI:

- **Length and memory.** Tapes are 30 seconds, 1 to 5 minutes, or 5:49 long. Set
  this with `new tape length` in the tape menu. norns holds the tape in memory, at
  about 45 MB per minute, and refuses a tape that does not fit.
- **Takes** are saved when they end, as WAV files in `dust/audio/fx/tapes/<name>/`.
- **`save mix as file`** in the menu plays the tape and saves what you hear,
  effects included. The result is a stereo WAV in `dust/audio/fx/mixes`. With the
  loop on, it saves the loop at its exact length.
- **MIDI.** You can work the whole tape from a MIDI controller. The settings are in
  PARAMETERS > EDIT > tape and the actions are in `tape buttons`. Map them in
  PARAMETERS > MAP. [docs/TAPE_CONTROLS.md](docs/TAPE_CONTROLS.md) lists them all
  and compares the controls with those of the OP-1.

Notes:

- The norns monitor is the dry input, mixed in after the rack. The script mutes
  it while it runs, so you hear the input through the rack only. To bring it
  back, press K2 on `out` or use the `dry monitor` param. When the script ends,
  it restores LEVELS > monitor.
- At its first start, the script turns the input level up.
- When the script ends, it saves the console, and it reads it back at the next
  start. The console comes back as you left it, also after a restart. The
  script saves two files:
  - `dust/data/fx/last.pset` holds the script's own settings.
  - `dust/data/fx/last.fxs` is a scene with the rack, input and send levels.
    The list of scenes does not show it.
- **keep rack** sets which file restores the rack. With it on, the script loads
  the saved scene only when no rack is running. A rack that is already running
  stays. With it off, `last.pset` holds the whole console and the script does
  not use the saved scene.
- PSETs saved from the script's params menu hold the whole console only with
  **keep rack** off. With it on, they hold the script's own settings: file,
  level, loop and dry monitor.
- `out` is the norns engine level, which every script shares. When the script
  ends, it undoes the mutes.

## Writing an effect

Put the SuperCollider file in `lib/` of your mod:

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
arguments become lagged controls. `tail` is how long the output continues to
ring after you remove the effect.

That file can be the whole plugin. If you give the controls specs, the rack
makes the params itself. The file only has to be somewhere under `dust/code`:

```supercollider
FxUnit.register(\mydelay, { |in, time = 0.3, fb = 0.4| ... }, (
    tail: 4,
    title: "My Delay",
    specs: (time: [0.01, 2, \exp, 0, 0.3, "s"], fb: [0, 0.95]),
));
```

A control without a spec gets one if SuperCollider has a spec of that name
(`\freq`, `\rq`, ...). Otherwise the control stays at its default. The default
value is the one in the function. `instances: 2` offers two copies from the
start.

Inside the function, these read the shared signals:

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
Save them on the device from **fx scenes**, then copy them from
`dust/data/fx/presets/<name>/`.

## Scripts

A script can ask for a rack in its `init`, without a hard dependency on fx:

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
table with the name, its dry/wet (`mix`), `bypass` and own params. If you name
an effect twice, the second one uses a second copy, if there is one. `params`
sets any fx param by id. To load a scene, pass its name as a string instead of
the table. The rack skips effects that are not installed.

The call is a request, and other settings can come first:

- With **keep rack** on, a rack that is already running comes first.
- With **keep rack** off, the fx values in the PSET that the script loads come
  first.

Add `replace = true` to take over a running rack anyway. If you call
`fx.request` later than `init`, it applies at once, under the same rule.

## Engines

An engine needs no changes for inserts or for the send levels in **fx sends**.
An engine that wants per-voice sends can write to `FxSetup.sendA` /
`FxSetup.sendB` (also `~sendA` / `~sendB`), as in v1.

## Tests

```
lua5.3 test/run.lua [path/to/norns/lua]   # Lua core against the real paramset
test/run_sc.sh                            # click test; needs sclang and JACK
```
