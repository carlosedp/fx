# fx mod v2: user manual

fx adds an **effects rack** behind any norns script. It gives you four **insert**
slots in series and two **send** chains, each with two slots. The rack can also
process your audio inputs and softcut, and the included **fx** script turns it
into a small mixing console for live sound or a file.

Effects are supplied by separate effect mods, such as fx_tanh, fx_dverb, and
fx_delay. fx v2 works with effects made for the original fx, and new effects
can live in a single SuperCollider file.

This manual covers **v2**, vehka's rewrite of
[sixolet/fx](https://github.com/sixolet/fx) and sonoCircuit's fork for norns
3.x.

Forum thread: <https://llllllll.co/t/fx-mod/62726>

---

## Contents

- [fx mod v2: user manual](#fx-mod-v2-user-manual)
  - [Contents](#contents)
  - [Install](#install)
  - [Quick start](#quick-start)
    - [With any script](#with-any-script)
    - [With no script, for an external instrument or a file](#with-no-script-for-an-external-instrument-or-a-file)
  - [How the rack is wired](#how-the-rack-is-wired)
  - [The rack page (SYSTEM \> MODS \> fx)](#the-rack-page-system--mods--fx)
  - [The fx script: a mixing console](#the-fx-script-a-mixing-console)
    - [MIX](#mix)
    - [RACK](#rack)
    - [FILE](#file)
    - [TAPE](#tape)
    - [TRACKS](#tracks)
    - [Good to know](#good-to-know)
  - [The params menu](#the-params-menu)
  - [Inserts](#inserts)
  - [Sends](#sends)
  - [Processing the audio input](#processing-the-audio-input)
  - [Softcut through the rack](#softcut-through-the-rack)
  - [Sidechain, mod values and tempo](#sidechain-mod-values-and-tempo)
  - [Presets, scenes and defaults](#presets-scenes-and-defaults)
  - [Keep rack: across script changes](#keep-rack-across-script-changes)
  - [Copies of an effect](#copies-of-an-effect)
  - [What works with what](#what-works-with-what)
  - [Known effect mods](#known-effect-mods)
  - [Troubleshooting](#troubleshooting)
    - [SUPERCOLLIDER FAIL](#supercollider-fail)
    - [The rack page rows are dim / "needs a script"](#the-rack-page-rows-are-dim--needs-a-script)
    - [An effect does nothing](#an-effect-does-nothing)
    - [I hear the input dry as well as processed](#i-hear-the-input-dry-as-well-as-processed)
    - [A feedback patch howls](#a-feedback-patch-howls)
    - [Inspect the rack](#inspect-the-rack)
  - [For script authors](#for-script-authors)
  - [For engine authors](#for-engine-authors)
  - [For effect authors](#for-effect-authors)

---

## Install

fx v2 needs **norns 3.x** to route softcut. The rest of it also works on older
norns releases. It replaces v1 in the `dust/code/fx` folder, so keep only one
copy of fx in `dust`.

If no previous version of fx is installed, simply install it using maiden:

```text
;install https://github.com/vehka/fx
```

In case you already have other fx v1 forks installed, uninstall or back it up before installing v2.

Then install one or more effect mods. For example, in maiden:

```text
;install https://github.com/sixolet/fx_tanh
;install https://github.com/sonocircuit/fx_dverb
```

1. Turn on **fx** and each effect you want to use in **SYSTEM > MODS**.
2. Restart norns. If SuperCollider fails after a menu restart, power norns off
   and on again; see [Troubleshooting](#troubleshooting).

> Keep the only copy of fx under `dust/`. An old backup such as
> `dust/code/fx-old` is still compiled, and two copies of `FxBase` can make
> SuperCollider fail and leave you with no sound.

## Quick start

### With any script

1. Load a script, for example _awake_.
2. Open **SYSTEM > MODS > fx**. The cursor is on `ins 1`.
3. Hold **K1** and turn **E3** to scroll through the effects; let go of K1 to
   load the one shown.
4. Turn **E3** to set its dry/wet, **K3** to bypass it.

Everything can also be done from **PARAMETERS > EDIT**, at the end of the
script's params.

### With no script, for an external instrument or a file

Load **fx** script from SELECT. Turn
the `in` fader up on the MIX page, go to RACK with **E1** and load effects as
above. See [The fx script](#the-fx-script-a-mixing-console).

Now the whole rack is available for processing your gear plugged into norns' inputs.

## How the rack is wired

![Signal flow of the fx rack](docs/img/routing.svg)

- The **main bus** is SuperCollider's output, where every script's engine
  plays. Sources join it at the top: the engine, then the audio inputs and
  softcut if you bring them in.
- The **inserts** process the main bus in place, one after the other.
- Each **send** takes a copy of the main bus, either before the inserts
  (**pre**) or after them (**post**), runs it through its own effects and adds
  the result back, again before or after the inserts. A send can also feed the
  other send (a delay into a reverb).
- After the rack, the sound goes to the **norns mixer** as usual: LEVELS >
  engine, the built-in reverb and compressor, tape and the output.

In SuperCollider the rack is one group after norns' own output group. Some
engines (Sines, for one) add an output stage at the end of the node tree when
they load, so once a script's engine is up the rack moves to the very end.

## The rack page (SYSTEM > MODS > fx)

![The rack page, as the fx script's RACK page](docs/img/fx-rack.png)

_Shown here inside the fx script. In SYSTEM > MODS > fx the title line reads
FX RACK instead of the script's page names._

The whole rack in signal order: `input`, `ins 1` to `ins 4`, `send a` with
`a 1` and `a 2`, `send b` with `b 1` and `b 2`, then `sidechain`, `mod 1`,
the scenes and two settings. On the right are meters for the rack input
(i), the two sends (a, b) and the rack output (o); at the top, SuperCollider's
average and peak CPU.

| control | does                                                                                    |
| ------- | --------------------------------------------------------------------------------------- |
| E2      | select a row                                                                            |
| E3      | the row's value: an insert's dry/wet, the input or send level, a setting, which scene   |
| K3      | bypass the effect on/off; load the scene shown; save a scene                            |
| K1 + E2 | move the effect up or down in its chain                                                 |
| K1 + E3 | scroll through the effects; **releasing K1** loads the one shown (`-` empties the slot) |
| K1 + E3 | on a level (input, send, mod, sidechain gain): fine adjustment                          |
| K1 + K3 | open the row                                                                            |
| K2      | back                                                                                    |

Hold K1 for a moment before pressing K3 or turning an encoder. A quick tap of
K1 leaves the menu, as everywhere on norns.

**Fine adjustment**: K1 + E3 moves a level, or a param in an opened row, in
steps a twentieth of the normal size, and shows more decimals while K1 is
held. Use it for a fine dry/wet too. Params that count or choose keep their
normal step.

**Opening a row** (K1 + K3) shows its params in place of the list:

- an effect: bypass, dry/wet, its own params, then **preset** (E3 picks a
  preset, K3 loads it), **save preset...** and **copies**;
- `input`: level, stereo/mono, softcut;
- a send: level, tap, return level, return to, and its level into the other
  send;
- `sidechain`: source and gain; `mod 1`: all four mod values.

E2 selects, E3 changes (K1 + E3 finely), K3 toggles a switch or loads a
preset, K2 goes back. Opening an empty slot says "empty slot".

Below the rack:

- **scene**: E3 picks a scene (`?` until loaded), K3 loads it.
- **save scene...**: asks for a name.
- **keep rack**: who the rack belongs to; see
  [Keep rack](#keep-rack-across-script-changes).
- **fade**: how long effects take to fade in and out when loaded, removed or
  bypassed.

With no script loaded you can still load, move and bypass effects and set
dry/wet. Everything else on the page is a param, and params exist only while a
script runs: those rows are dim and say "needs a script". The fx script is
there for exactly that case.

## The fx script: a mixing console

Load **fx** from SELECT. It is installed with the mod and needs the mod turned
on; without it, the screen says so. It processes what is patched into the
norns inputs, or a sound file, with no other script. **E1** switches between
five pages.

### MIX

![The MIX page, with a file playing](docs/img/fx-mix.png)

One strip per level, with the rack's meters beside the faders:

| strip        | fader (E3)                                  | K2                                                                                    |
| ------------ | ------------------------------------------- | ------------------------------------------------------------------------------------- |
| `in`         | the audio inputs into the rack              | stereo / mono: mono sums both inputs, so one instrument on input 1 reaches both sides |
| `file`       | the file player                             | play / stop                                                                           |
| `snd` (a, b) | how much of the main bus goes into the send | where it taps: pre or post insert (`pre` / `pst`)                                     |
| `ret` (a, b) | how loud the send comes back                | where it returns: pre or post insert                                                  |
| `out`        | the rack's output, which is LEVELS > engine | the dry input monitor on / off                                                        |

**E2** selects a strip. **K3** mutes it, and K3 again brings the level back.
The meters show the rack's input on `in`, each send's effects on its `ret`,
and the rack's output on `out`. The line above the faders shows what K2 does
on each strip.

Play and each strip's mute are also params (PARAMETERS > EDIT > file player
> play, and the **mutes** group), so they can be mapped to MIDI buttons. They
are not saved: loading a PSET never starts the file or leaves a strip muted.

### RACK

![The RACK page, with two inserts loaded](docs/img/fx-rack.png)

The rack page from SYSTEM > MODS > fx, with the same controls. Since a script is
running, everything on it works: effect params and presets, the send and
input routing, and loading and saving scenes.

### FILE

![The FILE page, with a file playing](docs/img/fx-file.png)

A player for mono or stereo sound files in `dust/audio`, playing into the rack
like an engine. The file streams from disk, so it can be any length.

| control | does             |
| ------- | ---------------- |
| K3      | choose a file    |
| K2      | play / stop      |
| K1 + K2 | loop on / off    |
| E2      | seek             |
| E3      | file level       |

The top right shows `loop` or `once`. For K1 + K2, hold K1 for a moment
first, as on the RACK page: the hint at the bottom changes to `K2 loop off`
(or `on`) when K2 is ready to switch it. Loop is also in the params menu
(PARAMETERS > EDIT > file player).

### TAPE

![TAPE: the deck while recording to tracks 3 and 4](docs/img/fx-tape.png)

A four-track recorder wrapped around the rack: it records what leaves the
rack, and its tracks can go back in.

| control | does |
| ------- | ---- |
| E2 | move along the tape |
| E3 | the track or pair to record; one step before track 1 is the tape itself |
| K2 | play / stop; the stop after a take goes back to where it began |
| K2 held | go to the start of the tape |
| K3 | record on / off; on the tape, its menu |
| E3 one step past 3+4 | edit: K2 lifts, K3 drops |
| K1 + E1 | speed, through slow into backwards |
| K1 + E2, K1 + E3 | loop start, loop end |
| K1 + K2 | loop on / off |
| K1 + K3 | undo the last take; again to redo it |

All of the tape's controls on one page, next to those of the OP-1:
[docs/TAPE_CONTROLS.md](docs/TAPE_CONTROLS.md).

The bars between the reels show the level a take would get, also while the
tape is stopped: one for a single track, two for a pair, with the peak held.
Under them the tape runs past the erase, record and play heads, each lit while
it works. The icon left of the reels is K2, the one on the right K3: play and
record, lit while they are on, loop and undo while K1 is held, or the tape
menu. The lit squares are the tracks a take goes to. 

**First take.** Press K3 for the tape menu and choose `new tape...`. Pick a
track or a pair with E3 and press K3: the tape starts and records until the
next K3. K2 stops it and goes back to where the take began, so K2 again plays
it. That happens once per take, and not if you move the tape first: otherwise
K2 stops where the tape is. Hold K2 to go to the start of the tape. The four lanes show where each track holds a recording.

**Overdub.** Leave the recorded tracks on `direct`: you hear them, but only
the new sound is recorded.

**The tape menu.** Turn E3 left past track 1, until the tape's name is bright,
and press K3. E2 moves, K3 chooses (E3 changes an option), K2 closes. It loads,
makes, renames and deletes tapes, erases the chosen track (K1 + K3 brings it
back), sets the record mode, and puts a loop point where the tape is.

**Lift and drop.** Choose the track or pair, then turn E3 one step past `3+4`.
The bar over the lanes is what K2 lifts: the loop if it is on, otherwise the
recorded part under the head. Move the tape and drop it with K3; the blinking
line shows how far it will reach. The tape moves to the end of what was
dropped, so pressing K3 again repeats it. The clip can go on another tape, and
one track's clip can fill a pair. To copy without lifting use `copy to clip`
in the tape menu. K1 + K3 takes back a lift or a drop.

**Playing in time.** `grid...` in the tape menu:

| row | does |
| --- | ---- |
| grid | off, or lines every bar, beat, half or quarter beat |
| tempo | the tape's, kept with it; a new tape takes that of norns |
| beats per bar | 1 to 12 |
| takes | begin and end on the grid while the tape runs, or at once |
| count in | one or two bars of click before a take from a stopped tape |
| click | also while the tape runs |
| click level | for both |

With a grid E2 and the loop points move from line to line, and the time at the
top reads as bar, beat and sixteenth. Small marks under the lanes are the
bars. A drop lands on the nearest line, and the tape then moves to the first
line after the clip: a take that ended a little early still repeats in time.

To build a loop: set the grid to `bar`, `count in` to `1 bar`, and place the loop
points with K1 + E2 and K1 + E3. Turn the loop on with K1 + K2, press K3 and
play. Every pass adds a layer.

**Punching in.** With a grid, K3 on a running tape waits: the deck shows `to line`,
and the take begins at the next line. K3 again ends it at the next line after
that; press it once more while it waits to end it right there. K2 always stops at
once. For example, with the grid at `bar`, press K3 anywhere in the bar before you
play, and again anywhere in your last bar: the take is whole bars and nothing else.

The count and the click are never recorded. The click follows the tape, so at
half speed it is half as fast. With a grid, the tape's tempo is also set as
norns' own, for effects that follow it, unless norns follows an outside clock.
Changing the tempo moves the lines, not what is recorded.

**Speed and reverse.** Hold K1 and turn E1: down to 25%, then backwards, up to
200% either way, with a stop at 100%. Whatever is not normal shows at the
right of the reels, and the play icon points the way the tape runs. The pitch
goes with the speed, and changes glide as on a real transport. `speed` and
`reverse` are in the tape menu too, and among the params for MIDI.

Record at another speed and play at normal speed to change what you play: at
50% it comes out an octave up and twice as fast, at 200% an octave down.
Record with the tape running backwards, and it plays reversed. A slow tape
holds less treble. A take keeps the speed it began with; a change made
meanwhile comes after it. Backwards from the start of the tape, K2 begins at
its end.

**Machines.** `machine` in the tape menu chooses what the tape runs on. It is
kept with the tape, and a new tape goes on the machine that is there.

| machine | sounds like |
| ------- | ----------- |
| clean | exactly what was recorded |
| studio | a large open-reel machine in good order: slight saturation, very little hiss |
| vintage | an old one: more bass, softer highs, saturates earlier, drifts a little |
| cassette | a four-track cassette recorder: narrow, hissy, compressed, unsteady, and the tracks leak into each other |
| minidisc | no hiss and no drift, but lossy coding, and a hard ceiling where it clips |

![The machines while recording: studio, vintage, cassette and minidisc](docs/img/fx-machines.png)

`wear` makes any of them worse: speed drifts, highs fade, hiss rises and the
sound drops out now and then. A worn minidisc skips: the last moment repeats
until the laser finds its way again.

`calibrate...` opens the machine. E2 and E3 work as in the menu, `as built`
puts everything back, and K2 returns to the menu.

| setting | does |
| ------- | ---- |
| record level | hotter saturates more; the loudness of quiet sounds stays |
| bias | below 0 is bright and distorted, above 0 is dull |
| azimuth error | a tilted playback head: highs go |
| built for speed | the speed the machine was made to run at: half has less treble, more hiss and more drift; double the opposite. The pitch does not change |
| wow, flutter | slow and fast speed errors, as a share of the machine's own |
| hiss, crosstalk | more or less than the machine's own |

The minidisc has only these:

| setting | does |
| ------- | ---- |
| record level | hotter clips, hard |
| disc mode | `long` and `longest` code more coarsely: duller, with a watery top |
| laser error | makes it skip, like wear |

Record level, bias, saturation, disc mode and the record side's bandwidth are printed on
the tape with a take, so choose them before it. The rest is heard on playback and can be changed at any
time. Bouncing prints it, and every bounce adds more, as on a real machine.
Wow, flutter and skips pause while a track is recorded onto itself through the rack.

**Start on the first sound.** In the tape menu set `take starts` to `on
signal`. The record icon becomes a ring. K3 arms the tape: the ring blinks and
the tape stands still until the sound leaving the rack is louder than `signal
level`, shown by the marks beside the VU. If the tape is already playing it
goes on, and the take punches in with the sound. K3 again calls it off. If
hum or an effect's tail starts it too early, raise the level.

**Print effects onto a track.** On TRACKS, set the track to `rack`, load the effects, and
record to that same track. The sound keeps its place on the tape. K1 + K3
brings the dry track back.

**Bounce 1+2 to 3+4.** Set tracks 1 and 2 to `rack`, 3 and 4 to `direct`,
and record to `3+4`. Turn `in` and `file` down on MIX first, or they will be
on it too.

A single track records in mono, a pair in stereo. Takes add to
what is on the track, so a loop builds up layers; set `record mode` to
`replace` to overwrite. A track playing through the rack is always replaced.
Moving the position is blocked while recording. Tapes of 1, 3 or 5:49 minutes
are held in memory and saved after each take to `dust/audio/fx/tapes`.
Params to map to MIDI are in PARAMETERS > EDIT > tape.

### TRACKS

The tape's mixer, with the gestures of MIX.

![TRACKS: a strip per track, the fourth one muted](docs/img/fx-tracks.png)

| control | does |
| ------- | ---- |
| E2      | choose a track |
| E3      | its level |
| K1 + E3 | its pan |
| K2      | where it plays: direct, off, rack |
| K3      | mute |

Mutes are not saved. Levels, pans and returns are kept with each tape.

### Good to know

- **The dry monitor is muted** while the script runs, so you hear the input
  only through the rack. `out` K2 (or the `dry monitor` param) brings it back.
  Your LEVELS > monitor setting is restored when you leave the script.
- **The input is turned up** at the script's very first start.
- **It remembers.** When the script ends it saves its own settings (file,
  level, loop, dry monitor) to `dust/data/fx/last.pset`, and the rack, input
  and send levels as a scene, `dust/data/fx/last.fxs`. The next start reads
  them back, so the console comes back as you left it, also after a restart.
  The saved scene is not in the scene lists.
  - With **keep rack** on, a rack that is already running wins: the saved
    scene is loaded only when nothing is running, as after a restart.
  - With **keep rack** off, `last.pset` holds the whole console and the
    saved scene is not used.
- **PSETs** saved from the script's params menu hold the whole console, rack
  included, only with **keep rack** off. With it on they hold the script's
  own settings: file, level, loop and dry monitor. Save the rack as a scene.
- **`out` is the norns engine level**, which every script shares. Mutes are
  undone when the script ends, so the next script is never left silent.
- To record the result, use norns **TAPE**: it records the output, rack
  included.

## The params menu

At the end of every script's PARAMETERS > EDIT, after an `fx` separator:

- **one group per effect**: its `slot` (none / send a / send b / insert),
  `bypass`, `dry/wet` (inserts only) and the effect's own params.
- **fx rack**: what is in each slot (`insert 1` ... `send b 2`). Older (v1)
  effects have their bypass here too, as `<effect> bypass`.
- **fx input**: input level, stereo/mono, softcut.
- **fx sends**: per send, its level, tap, return level, return to, and its level
  into the other send.
- **fx sidechain + mod**: sidechain source and gain, mod 1 to 4.
- **fx scenes**: scenes (the whole rack) and effect presets.

**Choosing an effect is scroll-then-confirm.** On a slot row (`insert 1:
delay`, or an effect's `slot`), E3 only moves the choice and adds a `?`;
**K3 applies it**. Scrolling past an effect never loads it.

Everything here can be mapped to MIDI. With **keep rack** off it is also
saved in the script's PSETs, except the slot rows themselves (each effect's
position is saved instead); with it on, PSETs leave the fx params out (see
[Keep rack](#keep-rack-across-script-changes)).

## Inserts

- **Four slots, in series**, on the main bus. Each effect replaces the signal
  in place with its own mix of dry and wet.
- **Order is slot order.** Move an effect with K1 + E2 on the rack page, or
  pick another slot for it.
- **dry/wet** per effect (`100/0` is all dry, `0/100` all wet), and **bypass**
  per effect.
- **No clicks.** Effects fade in and out (the `fade` setting), and a removed or
  bypassed effect keeps ringing: a reverb or delay tail is not cut off.
  Switching scripts does not cut tails either.

## Sends

A send is a separate chain with two slots, always 100% wet.

- **send level** is how much of the main bus goes in. It works with any
  script: the voices don't need to support sends. Voices that do (nb voices,
  fx-aware engines) still add their own sends on top.
- **tap: pre or post insert** is where that copy is taken.
- **return level** is how loud the send comes back, and **return to** is where:
  before the inserts (they then process the send too) or after them.
- **a to send b / b to send a** feeds one send's output into the other, for a
  delay into a reverb.
- A send with no effects in it is muted, so the dry signal is never doubled.

**Feedback.** Two settings make a loop: a post-insert tap with a pre-insert
return (out of the inserts, through the send, back into the inserts), and
both `a to send b` and `b to send a` above zero. Loops are allowed. Each send
input has a limiter, so a loop stays below full scale, but it can sustain or
howl: bring the levels up slowly. A pre tap with a pre return is _not_ a loop.

## Processing the audio input

Turn up **input level** (rack page `input`, or **fx input** in the params
menu). The inputs then join the main bus like the engine: the inserts process
them and the sends tap them. **stereo / mono**: mono sums both inputs to both
sides, for a single instrument on input 1.

The norns **monitor** is the dry input, mixed by norns after the rack. Turn it
down (LEVELS > monitor) to hear only the processed input. The fx script does
this for you.

No extra mod, pass-through engine or JACK patching is needed for this.

## Softcut through the rack

Softcut normally reaches the norns mixer directly, after SuperCollider. On
norns 3.x set **softcut** to `through rack` (fx input, or the `input` row on the
rack page) and softcut plays into the rack instead: inserts and sends process
it like the engine.

Softcut still records the engine at the level LEVELS > "input engine" or the
script sets, but it records the engine **dry, before the rack**. So softcut
never records itself, and effects are heard once, on playback.

Through the rack, some norns mixer controls behave differently:

- LEVELS > softcut still sets softcut's level. LEVELS > engine also scales
  softcut too, and softcut shows on the engine meter, not the softcut meter.
- REVERB > "input softcut" does nothing. Softcut reaches the norns reverb
  through "input engine"; for reverb on softcut alone, use an fx send.
- Tape's multitrack "softcut" source records nothing; the main tape still
  has softcut.

The routing is put back when a script ends and set up again for the next one.
Older norns versions have no `softcut` setting.

## Sidechain, mod values and tempo

These do nothing by themselves; effects that are written to use them read them.

- **sidechain** chooses a key signal: off, the rack input, the audio inputs
  alone, the output of send a or b, or softcut, scaled by **sc gain**. With
  `audio in` as the source and the input level at 0, a kick on the input can
  duck the engine through a ducker effect without being heard itself.
- **mod 1 to 4** are four 0..1 values. Map them to MIDI or set them from a
  script, and effects that follow them move.
- **tempo** follows the norns clock (any clock source), for synced effects.
  It is followed while a script is loaded.

## Presets, scenes and defaults

| what               | where it lives                             | made from                                                                         |
| ------------------ | ------------------------------------------ | --------------------------------------------------------------------------------- |
| **effect preset**  | `dust/data/fx/presets/<effect>/<name>.fxp` | one effect's params and dry/wet                                                   |
| **factory preset** | inside the effect's own folder, read-only  | the same; a user preset of the same name wins                                     |
| **scene**          | `dust/data/fx/scenes/<name>.fxs`           | every fx param: which effect is where, order, sends, input, every effect's values |

- Save and load from **fx scenes** in the params menu, or on the rack page:
  `save scene...` and `scene` for whole racks, `preset` and `save preset...`
  in an opened effect.
- **save as default** makes a preset the effect's starting values. **save as
  default scene** makes a scene the one a script gets when nothing else
  applies (see below).
- Loading a scene removes the effects it does not mention.
- A script's own **PSETs** hold the fx params only with **keep rack** off.

When a script starts, the rack comes from the first of these that applies:

1. with **keep rack** on, the rack already running; with it off, the fx
   values in the PSET the script loads;
2. a rack the script asks for;
3. the default scene;
4. each effect's default preset.

The fx script adds its own saved scene: see
[Good to know](#good-to-know).

## Keep rack: across script changes

**keep rack** (on the rack page) decides who the rack belongs to.

- **On** (the default), it is yours. It keeps running when you change
  scripts: the new script's fx params take the live values, and a rack you set
  up on the rack page with no script loaded is kept too. Tails ring out across
  the change. A script's PSETs neither save the rack nor change it, so save it
  as a scene. After a restart the rack starts from the scene named `default`,
  if there is one.
- **Off**, it is the script's. The rack is cleared when a script ends, PSETs
  save and recall it, and each script starts from its own PSET or the default
  scene.

PSETs saved by earlier versions of fx hold the rack. They recall it with
**keep rack** off; saving over one with it on leaves the rack out.

## Copies of an effect

An effect can be loaded more than once, for example two delays with different
times. Open the effect on the rack page and set **copies** (up to four). The
second copy shows up among the effects as `<effect> 2` and can be loaded at
once; its params appear in the params menu from the next script start. Copies
share the effect's presets. Older (v1) effects have one copy.

## What works with what

| source                                                        | inserts                               | sends                    |
| ------------------------------------------------------------- | ------------------------------------- | ------------------------ |
| any SuperCollider engine                                      | yes                                   | yes, with **send level** |
| nb voices / engines with their own sends                      | yes                                   | yes, both ways add up    |
| audio inputs                                                  | yes, with **input level**             | yes                      |
| softcut (norns 3.x)                                           | yes, with **softcut: through rack**   | yes                      |
| softcut (older norns)                                         | no                                    | no                       |
| engines that add nodes at the end of the tree _while running_ | partly: what they add later is missed | partly                   |

## Known effect mods

Effects written for v1 work unchanged. Install each with `;install <url>` and
turn it on in SYSTEM > MODS.

| effect                            | what it is                                                   | url                                                     |
| --------------------------------- | ------------------------------------------------------------ | ------------------------------------------------------- |
| fx_tanh                           | tanh saturator; also the simplest code example               | <https://github.com/sixolet/fx_tanh>                    |
| fx_delay                          | simple delay with a gentle filter                            | <https://github.com/sixolet/fx_delay>                   |
| fx_resonator                      | Mutable Rings; also an nb voice (needs mi-UGens)             | <https://github.com/sixolet/fx_resonator>               |
| fx_grains                         | Mutable Clouds + LFO/random modulation (needs mi-UGens)      | <https://github.com/sixolet/fx_grains>                  |
| fx_filter                         | DFM1 filter                                                  | <https://github.com/xmacex/fx_filter>                   |
| fx_comb                           | comb filter                                                  | <https://github.com/xmacex/fx_comb>                     |
| fixed-filter-banking-crisis       | fixed filter bank                                            | <https://github.com/xmacex/fixed-filter-banking-crisis> |
| fx_distortion                     | distortion ported from Pedalboard                            | <https://github.com/vehka/fx_distortion>                |
| fx_bitcrusher                     | bitcrusher ported from Pedalboard                            | <https://github.com/vehka/fx_bitcrusher>                |
| fx_dverb                          | Dattorro plate reverb                                        | <https://github.com/sonocircuit/fx_dverb>               |
| fx_rele                           | multimode delay (stereo / dual mono / ping-pong, clock sync) | <https://github.com/sonocircuit/fx_rele>                |
| fx_pete                           | freeze delay / beat repeater (best as a 100% wet insert)     | <https://github.com/sonocircuit/fx_pete>                |
| fx_koro                           | chorus                                                       | <https://github.com/sonocircuit/fx_koro>                |
| fx_delayyy, fx_shimmer, fx_spring | experimental (unreleased)                                    | <https://github.com/sonocircuit>                        |
| fx_llll, fx_reflex                | community (made with an LLM)                                 | <https://github.com/notrobintaylor>                     |
| fx_miUGens                        | Mutable effects (granular, reverb, texture, etc.)            | <https://github.com/glassgarden/fx_miUGens>             |
| longevity                         | one-band parametric EQ with tilt                             | <https://github.com/glassgarden/longevity>              |
| harold                            | dark analogue delay                                          | <https://github.com/glassgarden/harold>                 |
| shallows                          | k-field modulator                                            | <https://github.com/glassgarden/shallows>               |
| temper                            | two-channel texture machine                                  | <https://github.com/glassgarden/temper>                 |
| householder                       | bucket brigade reverb                                        | <https://github.com/glassgarden/householder>            |
| wilco                             | FM modulator / demodulator                                   | <https://github.com/glassgarden/wilco>                  |

Tips from the forum thread:

- fx_grains **freeze** and **lofi** are continuous 0–1 params but act as on/off.
  Keep turning E3 until they switch.
- fx_rele and fx_pete don't follow tempo changes by themselves. After changing
  the tempo, set their rate again.
- Effects using the Mutable Instruments UGens download them on first run, after
  SuperCollider has already started, so they can take **2–3 restarts** to work.

## Troubleshooting

### SUPERCOLLIDER FAIL

- Two copies of fx: search `dust/` for another folder containing `FxRack.sc`
  or `FxBase` (an old backup, a second clone) and move it out of `dust/`.
- Mutable effects (`Class 'MiRings' not found`, ...): restart 2–3 times. If
  that doesn't help, install the UGens from the maiden REPL:

  ```lua
  os.execute("wget -T 180 -q -P /tmp/ https://github.com/okyeron/mi-UGens/raw/master/linux-norns-binaries/mi-UGens-linux-v.03.tar && tar -xvf /tmp/mi-UGens-linux-v.03.tar -C /tmp && mkdir -p /home/we/.local/share/SuperCollider/Extensions/ && cp -r /tmp/mi-UGens-linux-v.03/* /home/we/.local/share/SuperCollider/Extensions/ && rm -r /tmp/mi-UGens-linux-v.03 /tmp/mi-UGens-linux-v.03.tar")
  ```

- "jack server is not running" in the SuperCollider log after a menu restart:
  the audio server got stuck. Power the norns off and on.

### The rack page rows are dim / "needs a script"

- Those rows are params, which exist while a script runs. Load any script, or
  the fx script.

### An effect does nothing

- Is it bypassed (`byp` on the rack page)? Is its dry/wet at `100/0`?
- In a send: is the send level above 0, and the return level?
- Softcut scripts on norns before 3.x: softcut can't reach the rack.
- An engine that adds sound at the end of the node tree while it runs: see
  [What works with what](#what-works-with-what).

### I hear the input dry as well as processed

- That is the norns monitor: turn LEVELS > monitor down, or use the fx script.

### A feedback patch howls

- Turn down a send's level, its return level, or one of `a to send b` /
  `b to send a`. The limiter keeps it below full scale but not quiet.

### Inspect the rack

- In maiden's SuperCollider REPL, `Crone.server.queryAllNodes;` prints the node
  tree; the fx group should be last. A bypassed v1 effect shows as an empty
  group: its synths are paused, not gone.

## For script authors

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
name with its dry/wet (`mix`), `bypass` and own params. `params` sets any fx
param by id, and a string instead of the table names a scene. Effects that
are not installed are skipped.

It is a request. With **keep rack** on a rack that is already running comes
first, and with it off the fx values in the PSET the script loads. Add
`replace = true` to take the rack over anyway.

## For engine authors

Nothing is needed for the inserts or for **send level**. For per-voice sends,
write to `FxSetup.sendA` / `FxSetup.sendB` (also `~sendA` / `~sendB`), and fall
back to the main output if the mod isn't there:

```supercollider
SynthDef(\myVoice, { |out, sendABus, sendBBus, sendA = 0, sendB = 0, freq = 220|
    var snd = SinOsc.ar(freq ! 2) * 0.1;
    Out.ar(out, snd);
    Out.ar(sendABus, snd * Lag.kr(sendA));
    Out.ar(sendBBus, snd * Lag.kr(sendB));
}).add;

Synth(\myVoice, [
    \out, context.out_b,
    \sendABus, ~sendA ? context.out_b,
    \sendBBus, ~sendB ? context.out_b,
], context.xg);
```

Add your synths to `context.xg`. Synths added at the tail of the root group
after the script has started land behind the rack and are not processed.

The rack raises SuperCollider's inputs and outputs to four each (for softcut),
so hardware input buses start at 4. Engines that use `context.in_b` and
`context.out_b` are not affected.

## For effect authors

**The shortest effect is one SuperCollider file**, anywhere under `dust/code`
(for example in `lib/` of your own mod):

```supercollider
FxMyDelay {
    *initClass {
        Class.initClassTree(FxUnit);
        FxUnit.register(\mydelay, { |in, time = 0.3, fb = 0.4|
            var local = LocalIn.ar(2) + in;
            LocalOut.ar(DelayC.ar(local, 2, time) * fb);
            local  // the wet signal
        }, (
            tail: 4,
            title: "My Delay",
            specs: (time: [0.01, 2, \exp, 0, 0.3, "s"], fb: [0, 0.95]),
        ));
    }
}
```

- The function gets the stereo input and returns the wet signal. Its other
  arguments become params with the given specs. Dry/wet, bypass, fades and
  tails are handled for you.
- `tail` is how long the effect keeps ringing after it is removed or bypassed.
- `instances: 2` offers two copies from the start.
- A control without a spec gets SuperCollider's spec of that name if there is
  one (`\freq`, `\rq`, ...), and no param otherwise.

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

**For options, switches, formatters or factory presets**, describe the params
in Lua, in your mod's `lib/mod.lua`:

```lua
local fx = require 'fx/lib/fx'

fx.register{
  name = "mydelay",
  title = "My Delay",
  params = function()
    return {
      { id = "time", spec = controlspec.new(0.01, 2, 'exp', 0, 0.3, 's') },
      { id = "fb", name = "feedback", spec = controlspec.new(0, 0.95, 'lin', 0, 0.4) },
      { id = "mode", type = "option", options = { "clean", "tape" } },
    }
  end,
}
```

Param types: `control` (default), `taper`, `number`, `option`, `binary`. Param
ids are `fx_<name>_<id>`. Factory presets go in `presets/<name>/<preset>.fxp`
in your mod's folder: save them on the device from **fx presets** and copy them
from `dust/data/fx/presets/<name>/`.

**v1 effects** (`FxBase` subclass plus `fx:new{subpath=...}`, `add_slot`,
`add_control` and so on) keep working unchanged, with one bypass and one copy.
