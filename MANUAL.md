# fx mod v2: user manual

fx adds an **effects rack** behind any norns script: four **insert** slots in
series, plus two **send** chains with two slots each. It can also put your audio
inputs and softcut through the same effects. The included **fx** script gives
you a small mixing console for working with live sound or a file.

Effects are supplied by separate effect mods, such as fx_tanh, fx_dverb, and
fx_delay. fx v2 works with effects made for the original fx as well.

This manual covers **v2**, vehka's rewrite of
[sixolet/fx](https://github.com/sixolet/fx) and sonoCircuit's fork of the
original fx mod.

Forum thread: <https://llllllll.co/t/fx-mod/62726>

---

## Contents

- [fx mod v2: user manual](#fx-mod-v2-user-manual)
  - [Contents](#contents)
  - [Install](#install)
  - [Quick start](#quick-start)
    - [When a script is loaded](#when-a-script-is-loaded)
    - [When there is no script](#when-there-is-no-script)
  - [How the rack is wired](#how-the-rack-is-wired)
  - [The rack page (SYSTEM \> MODS \> fx)](#the-rack-page-system--mods--fx)
  - [The fx script: a mixing console](#the-fx-script-a-mixing-console)
    - [MIX](#mix)
    - [RACK](#rack)
    - [FILE](#file)
    - [TAPE](#tape)
      - [Recording](#recording)
      - [The tape menu](#the-tape-menu)
      - [Editing](#editing)
      - [Loops and playing in time](#loops-and-playing-in-time)
      - [Speed and reverse](#speed-and-reverse)
      - [Machines](#machines)
      - [Effects and bouncing](#effects-and-bouncing)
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

### When a script is loaded

1. Load a script, for example _awake_.
2. Open **SYSTEM > MODS > fx**. The cursor is on `ins 1`.
3. Hold **K1** and turn **E3** to browse effects. Release K1 to load the effect
   you stopped on.
4. Turn **E3** to set how much of the effect you hear, or press **K3** to
   bypass it.

Everything can also be done from **PARAMETERS > EDIT**, at the end of the
script's params.

### When there is no script

Choose **fx** in SELECT. On the MIX page, turn the `in` fader up. Turn **E1**
until RACK is selected, then load effects as above. See
[The fx script](#the-fx-script-a-mixing-console).

The rack is now ready to shape sound coming from instruments plugged into
norns' audio inputs.

## How the rack is wired

![Signal flow of the fx rack](docs/img/routing.svg)

- The **main bus** is where a script's sound enters fx. It may contain the
  engine, the audio inputs, softcut or a combination of those sources.
- The **inserts** sit in series, so sound passes through them one after another.
- Each **send** takes a copy of the main bus, either before or after the inserts.
  That copy goes through the send's effects and comes back at a selected point.
  Sends can also feed one another, which makes patches such as a delay into a
  reverb possible.
- After the rack, sound continues to the norns mixer as usual: LEVELS > engine,
  the built-in reverb and compressor, tape and the output.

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

Play and the mute of each strip are also params, so you can map them to MIDI buttons.
You find them in PARAMETERS > EDIT, in the **file player** and **mutes** groups. They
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

| control | does          |
| ------- | ------------- |
| K3      | choose a file |
| K2      | play / stop   |
| K1 + K2 | loop on / off |
| E2      | seek          |
| E3      | file level    |

The top right shows `loop` or `once`. For K1 + K2, hold K1 for a moment
first, as on the RACK page: the hint at the bottom changes to `K2 loop off`
(or `on`) when K2 is ready to switch it. Loop is also in the params menu
(PARAMETERS > EDIT > file player).

### TAPE

![TAPE: the deck while recording to tracks 3 and 4](docs/img/fx-tape.png)

A four-track recorder. It captures the sound coming from the rack, and you can
send the recorded tracks through the rack again when you play them back.

| control          | does                                                                        |
| ---------------- | --------------------------------------------------------------------------- |
| E2               | move along the tape                                                         |
| E3               | choose what to record to: a track, or a pair for stereo                     |
| K2               | play / stop; the first stop after a take goes back to where the take began  |
| hold K2          | go to the start of the tape; from the start, go to the end of the last take |
| K3               | start or stop recording                                                     |
| K1 + E1          | change the speed; keep turning left to run backwards                        |
| K1 + E2, K1 + E3 | move the loop start, move the loop end                                      |
| K1 + K2          | turn the loop on or off                                                     |
| K1 + K3          | undo the last take; press again to redo it                                  |

E3 also goes one step further at each end of the tracks. To the left of track 1
is the **tape menu**, and to the right of 3+4 is **Edit**. Both are explained below.

If you know the OP-1 tape workflow, check [docs/TAPE_CONTROLS.md](docs/TAPE_CONTROLS.md), which explains
how the fx controls correspond to the OP-1 actions.

**What the screen shows.** The icons beside the reels show what K2 (left) and K3
(right) do right now. The bars between the reels show how loud your next take would
be, even when the tape is stopped. At the bottom there is a lane for each track. The
blocks on it are your takes, and the lit squares on the left show which tracks you
will record to.

**Finding a place by ear.** When the tape is stopped, turn E2 to scrub the sound,
as if you were moving a tape machine's reels by hand. Turn slowly for a low,
slow sound; turn quickly to move faster. Turning left plays backwards. With a
grid, E2 jumps from line to line instead. To move silently, set `hear E2` to
`off` in the tape menu.

#### Recording

**Your first take.**

1. Turn E3 left until the tape name is selected, then press K3 to open the tape menu.
   Choose `new tape...`.
2. Turn E3 to choose a track or a pair.
3. Press K3 to start recording.
4. Press K3 to stop recording, or K2 to stop the tape. K2 also returns to where
   the take began, so press it again to hear the take.

A single track records in mono and a pair records in stereo. You can't move along the
tape while it records.

**Overdub.** New takes are added to what is already on the track, so nothing is lost.
If you want to record over the old sound instead, set `record mode` to `replace` in
the tape menu. You hear the other tracks while you record, but they don't end up in
the new take.

**Undo.** K1 + K3 takes back the last thing you did to the tape: a take, a lift, a
drop, a slide or an erase. Press it again to redo it. There is one level of undo.

**Start on the first sound.** Set `take starts` to `on signal` in the tape menu, and
K3 won't record right away. The record icon blinks and the tape waits until it hears
something. If the tape is already playing, it keeps playing and starts recording at
the first sound. Press K3 again to cancel. If noise starts it too early, raise
`signal level`. The marks beside the bars show where that level is.

The tape listens to what comes out of the rack. A track that plays through the rack
can therefore start the recording before you play anything. Tracks set to `direct` or
`off` on the TRACKS page can't.

#### The tape menu

Turn E3 left past track 1, until the tape's name lights up, and press K3. In the menu,
E2 moves between the rows, K3 chooses a row, E3 changes its value and K2 closes the
menu.

This is where you load, make, rename and delete tapes, and choose how the tape sounds
and records. Each take is saved when it ends, in `dust/audio/fx/tapes`.

`new tape length` sets how long the next new tape will be: 30 seconds, 1, 2, 3, 4 or 5
minutes, or 5:49, which is the longest a tape can be. The length can't be changed later.
The whole tape is held in memory, about 45 MB for each minute, so norns refuses a tape
that would leave it too little.

#### Editing

Turn E3 right past `3+4`. You are now in Edit, and the keys work on the takes that are
already on the tape. The top line shows which track or pair you are editing.

To edit another track, wait a moment and keep turning E3 to the right. It steps through
all the tracks and pairs and then starts again at track 1. So you can lift from one track
and drop on another without leaving Edit. Turn E3 to the left when you want to play and
record again.

| control | does in Edit                                                 |
| ------- | ------------------------------------------------------------ |
| E2      | move along the tape                                          |
| K2      | lift: take the sound off the tape and keep it in memory      |
| K3      | drop: put what you lifted on the tape, where the tape is now |
| K1 + K2 | split the take under the head in two, or join two takes      |
| K1 + E2 | slide the take under the head to another place               |
| K1 + E3 | move the whole loop along by its own length                  |
| K1 + K3 | undo                                                         |

The white line across the lanes is the head. A thin bar above the lanes shows what
K2 would lift.

**Lift and drop.** Move the tape until the take is under the head and press K2 to lift
it. Move to another place and press K3 to drop it there. The tape then moves to the
end of what you dropped, so you can keep pressing K3 to repeat it. You can choose
another track before you drop, or even load another tape.

If the loop is on, K2 lifts everything inside the loop instead of a single take. To
keep the original where it is, use `copy to clip` in the tape menu instead of K2.

**Split and join.** Hold K1 and press K2 to cut the take where the head is. You don't
hear a difference, but you can now lift or slide each part on its own. A small gap in
the lane shows where the split is. Do the same on a split to join the two parts
again. It also joins two takes when the head is in the empty space between them.

**Slide.** Hold K1 and turn E2 to move a take earlier or later. Let go of K1 to leave
it there. It stops when it reaches the next take. Turn slowly to move it by a
hundredth of a second at a time. With a grid, the start of the take moves from line
to line.

**All four tracks at once.** `lift all tracks` in the tape menu lifts the same piece
from every track, and K3 then puts it back on all four. To mix it down instead, choose
a track or a pair and use `merge drop`. It uses the level and pan of each track and
leaves muted tracks out.

#### Loops and playing in time

Hold K1 and turn E2 and E3 to set where the loop starts and ends, then press K1 + K2
to turn it on.

In Edit, K1 + E3 moves the loop along by its own length. If the tape is playing, it
jumps to the same place in the new part, so it stays in time. Set the loop to one
part of a song, for example, and use this to play the parts in any order.

Choose `grid...` in the tape menu if you want to work with bars and beats:

| row           | does                                                                |
| ------------- | ------------------------------------------------------------------- |
| grid          | puts lines on the tape every bar, beat, half beat or quarter beat   |
| tempo         | the tempo of this tape; a new tape starts with the tempo of norns   |
| beats per bar | 1 to 12                                                             |
| takes         | start and stop recording on the grid, or as soon as you press K3    |
| count in      | one or two bars of click before recording, when the tape is stopped |
| click         | keeps the click on while the tape runs                              |
| click level   | how loud the click is                                               |

With a grid, E2 and the loop points move from line to line, and what you drop lands on
the nearest line. The time at the top is shown as bar, beat and sixteenth, and small
marks under the lanes show the bars. The click is never recorded. If you change the
tempo later, the lines move but your recordings stay as they are.

The tape's tempo also becomes the tempo of norns, so that delays and other effects
follow it. This doesn't happen when norns follows an outside clock.

**Build a loop.** Set the grid to `bar` and `count in` to `1 bar`. Set the loop start
and end, turn the loop on, press K3 and play. Every time the loop goes round, what you
play is added on top.

**Punch in while the tape runs.** Press K3 a little early. The screen shows `to line`,
and recording starts at the next line. Press K3 again and it stops at the next line
after that. If you can't wait for the line, press K3 once more to stop right away. K2
always stops right away.

#### Speed and reverse

Hold K1 and turn E1. The tape slows down to 25%, and if you keep turning it runs
backwards. To the right it goes up to 200%. The pitch changes with the speed, as on a
real tape. The speed is shown beside the reels when it isn't 100%.

What you record at one speed changes when you play it at another:

- Record at 50% and play at 100%: it sounds an octave higher and twice as fast.
- Record at 200% and play at 100%: it sounds an octave lower and half as fast.
- Record backwards and play forwards: it plays in reverse.

You can also change the speed while you record, for pitch bends and tape stops that
stay on the tape. The tape can't change direction in the middle of a take, so it waits
until the take has ended.

#### Machines

`machine` in the tape menu chooses what kind of recorder the tape runs on. Each tape
remembers its own.

| machine  | sounds like                                                                                     |
| -------- | ----------------------------------------------------------------------------------------------- |
| clean    | exactly what you recorded                                                                       |
| studio   | a large tape machine in good shape: slight saturation, very little hiss                         |
| vintage  | an older one: more bass, softer highs, more saturation, and it drifts a little                  |
| cassette | a four-track cassette recorder: narrow, hissy and unsteady, and the tracks leak into each other |
| minidisc | no hiss or drift, but compressed like a minidisc, with harsh clipping                           |

![The machines while recording: studio, vintage, cassette and minidisc](docs/img/fx-machines.png)

`wear` makes the machine older. The speed drifts more, the highs fade, the hiss gets
louder and the sound drops out now and then. A worn minidisc skips instead.

`calibrate...` lets you adjust the machine. `as built` puts everything back, and K2
returns to the tape menu.

| setting         | does                                                                                  |
| --------------- | ------------------------------------------------------------------------------------- |
| record level    | higher values saturate more; quiet sounds stay as loud as they were                   |
| bias            | below 0 is brighter and more distorted, above 0 is duller                             |
| azimuth error   | tilts the playback head, which takes away highs                                       |
| built for speed | a slower machine has less treble, more hiss and more drift; the pitch does not change |
| wow, flutter    | how much the speed drifts slowly (wow) and quickly (flutter)                          |
| hiss, crosstalk | how much noise there is, and how much the tracks leak into each other                 |

The minidisc has its own settings:

| setting      | does                                                                         |
| ------------ | ---------------------------------------------------------------------------- |
| record level | higher values clip hard                                                      |
| disc mode    | `long` and `longest` compress more, so the sound gets duller and more watery |
| laser error  | makes it skip                                                                |

Some of this is recorded with the take and can't be changed afterwards: record level,
bias, saturation, disc mode, and part of the lost treble. Set those before you record. You can change
the rest at any time, because it is only added when the tape plays.

#### Effects and bouncing

**Record an effect onto a track.** On the TRACKS page, set the track to `rack` and load
the effects you want. Then record to that same track. The effect replaces the dry
sound, in the same place on the tape. Undo brings the dry track back.

**Bounce tracks 1 and 2 to 3+4.** On the TRACKS page, set tracks 1 and 2 to `rack`,
and 3 and 4 to `direct`. Record to `3+4`. If you don't want your inputs or the sound
file in the bounce, turn `in` and `file` down on the MIX page first.

A track that plays through the rack is always replaced when you record to it, even
when `record mode` is `add`. Otherwise you would hear it twice.

**Save the mix as a file.** Choose `save mix as file` in the tape menu. The tape plays
from the first take to the end of the last one, and what you hear is saved as a stereo
WAV file: the levels and pans from TRACKS, the effects, and anything you play along with
it. It keeps going until the echoes and reverb have faded out. Muted tracks and the
click are left out, and so are the reverb and compressor of norns itself.

This takes as long as the music does. The screen shows `mixing` until the file is ready,
and then its name. Press K2 if you want to cancel; nothing is saved then. You can use
break and chop during the mix, and they will be in the file.

If the loop is on, the row is called `save loop as file` and you get only the loop. The
tape goes round twice and the second time is saved, so the echoes from the end of the
loop carry over into its start. The file has the exact length of the loop, so it
repeats cleanly in a sampler or another program.

The files are in `dust/audio/fx/mixes`, named after the tape. You can play them on the
FILE page. If your mix is louder than full scale, the file still holds all of it: turn
it down in your audio program and nothing is clipped.

**MIDI.** You can work the whole tape from a MIDI controller. PARAMETERS > EDIT has two
groups for it: **tape** has the settings, for knobs and faders, and **tape buttons** has
everything you can press, such as play, record, lift, drop, undo and the track to record
to. Map them in PARAMETERS > MAP. Your controller's buttons have to send CC messages, not
notes, and be set to momentary.
[docs/TAPE_CONTROLS.md](docs/TAPE_CONTROLS.md#midi) lists them all.

### TRACKS

The mixer for the tape. It works like the MIX page.

![TRACKS: a strip per track, the fourth one muted](docs/img/fx-tracks.png)

| control      | does                                                             |
| ------------ | ---------------------------------------------------------------- |
| E2           | choose a track                                                   |
| E3           | set its level                                                    |
| K1 + E3      | set its pan                                                      |
| K2           | choose where it plays: `direct`, `off` or `rack`                 |
| K3           | mute it                                                          |
| hold K1 + K2 | break: silence the tape for as long as you hold it               |
| hold K1 + K3 | chop: repeat a short piece for as long as you hold it            |
| K1 + E2      | set how long that piece is, from one beat to an eighth of a beat |

A track set to `direct` goes straight to the output, without effects. `rack` sends it
through the effects.

**Break and chop** are for playing live. The tape keeps running underneath, so when
you let go the music is where it would have been, still in time. Chop follows the
tape's tempo, so set that in the `grid...` menu first. When you let go of chop, it
finishes the piece it is on.

Break and chop change what the tape plays, not what is on it. To keep them, set the
tracks to `rack` and record to another track.

Each tape remembers its levels, pans and where the tracks play. Mutes are not saved.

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
