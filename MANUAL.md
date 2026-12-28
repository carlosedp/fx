# fx mod v2: user manual

fx adds an **effects rack** behind any norns script. It gives you four **insert**
slots in series and two **send** chains, each with two slots. The rack can also
process your audio inputs and softcut. The included **fx** script turns the rack
into a small mixing console with a four-track tape, for live sound or a file.

Separate effect mods, such as fx_tanh, fx_dverb, and fx_delay, supply the
effects. fx v2 works with effects made for the original fx. A new effect can be
a single SuperCollider file.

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

If you have another version of fx, such as a v1 fork, uninstall it before you
install v2. You can also back it up, but keep the backup outside `dust/`.

Install fx from maiden:

```text
;install https://github.com/glassgarden/fx
```

Then install one or more effect mods. For example, in maiden:

```text
;install https://github.com/sixolet/fx_tanh
;install https://github.com/sonocircuit/fx_dverb
```

1. Turn on **fx** and each effect you want to use in **SYSTEM > MODS**.
2. Restart norns. If SuperCollider fails after a menu restart, power norns off
   and on again. See [Troubleshooting](#troubleshooting).

> Keep only one copy of fx under `dust/`. SuperCollider still compiles an old
> backup such as `dust/code/fx-old`. Two copies of `FxBase` can make
> SuperCollider fail and leave you with no sound.

## Quick start

### When a script is loaded

1. Load a script, for example _awake_.
2. Open **SYSTEM > MODS > fx**. The cursor is on `ins 1`.
3. Hold **K1** and turn **E3** to scroll through the effects. Release K1 to load
   the one shown.
4. Turn **E3** to set its dry/wet. Press **K3** to bypass it.

You can also do all of this from **PARAMETERS > EDIT**, at the end of the
script's params.

### When there is no script

1. Load the **fx** script from SELECT.
2. On the MIX page, turn up the `in` fader.
3. Turn **E1** to go to the RACK page, and load effects as above.

The whole rack now processes the gear you plug into the norns inputs. See
[The fx script](#the-fx-script-a-mixing-console).

## How the rack is wired

![Signal flow of the fx rack](docs/img/routing.svg)

- The **main bus** is SuperCollider's output, where every script's engine
  plays. Sources join it at the top. The engine comes first, then the audio
  inputs and softcut if you bring them in.
- The **inserts** process the main bus in place, one after the other.
- Each **send** takes a copy of the main bus, either before the inserts
  (**pre**) or after them (**post**). It runs the copy through its own effects.
  It then adds the result back, again before or after the inserts. A send can
  also feed the other send, for example a delay into a reverb.
- After the rack, the sound goes to the **norns mixer** as usual: LEVELS >
  engine, the built-in reverb and compressor, tape and the output.

In SuperCollider, the rack is one group after norns' own output group. Some
engines, such as Sines, add an output stage at the end of the node tree when
they load. For this reason, the rack moves to the very end after the script's
engine loads.

## The rack page (SYSTEM > MODS > fx)

![The rack page, as the fx script's RACK page](docs/img/fx-rack.png)

_Shown here inside the fx script. In SYSTEM > MODS > fx the title line reads
FX RACK instead of the script's page names._

The page shows the whole rack in signal order:

1. `input`
2. `ins 1` to `ins 4`
3. `send a` with `a 1` and `a 2`
4. `send b` with `b 1` and `b 2`
5. `sidechain` and `mod 1`
6. the scenes and two settings

The meters on the right show the rack input (i), the two sends (a, b) and the
rack output (o). The top of the page shows SuperCollider's average and peak CPU.

| control | does                                                                                    |
| ------- | --------------------------------------------------------------------------------------- |
| E2      | select a row                                                                            |
| E3      | the row's value: an insert's dry/wet, the input or send level, a setting, which scene   |
| K3      | on an effect: bypass on/off. On a scene row: load the scene shown, or save a scene      |
| K1 + E2 | move the effect up or down in its chain                                                 |
| K1 + E3 | scroll through the effects. **Release K1** to load the one shown (`-` empties the slot) |
| K1 + E3 | on a level (input, send, mod, sidechain gain): fine adjustment                          |
| K1 + K3 | open the row                                                                            |
| K2      | back                                                                                    |

Hold K1 for a moment before you press K3 or turn an encoder. A quick tap of K1
leaves the menu, as everywhere on norns.

**Fine adjustment**: K1 + E3 moves a level, or a param in an opened row, in
steps a twentieth of the normal size. The page shows more decimals while you
hold K1. In an opened row, you can also use this for a fine dry/wet. Params that
count or choose keep their normal step.

**Opening a row** (K1 + K3) shows its params in place of the list:

- **An effect** shows bypass, dry/wet and its own params. Below them are
  **preset**, **save preset...** and **copies**. For **preset**, E3 picks a
  preset and K3 loads it.
- **`input`** shows level, stereo/mono and softcut.
- **A send** shows level, tap, return level, return to, and its level into the
  other send.
- **`sidechain`** shows source and gain.
- **`mod 1`** shows all four mod values.

In an opened row, E2 selects a param and E3 changes it. K1 + E3 changes it
finely. K3 toggles a switch or loads a preset. K2 goes back. If you open an
empty slot, the page says "empty slot".

Below the rack are these rows:

- **scene**: E3 picks a scene and K3 loads it. A `?` marks a scene that is not
  loaded yet.
- **save scene...**: asks for a name.
- **keep rack**: sets who the rack belongs to. See
  [Keep rack](#keep-rack-across-script-changes).
- **fade**: how long effects take to fade in and out when you load, remove or
  bypass them.

With no script loaded, you can still load, move and bypass effects and set
dry/wet. Everything else on the page is a param, and params exist only while a
script runs. Without a script, those rows are dim and say "needs a script". Load
the fx script when you want to use them without another script.

## The fx script: a mixing console

Load **fx** from SELECT. The mod installs it, and it needs the mod turned on. If
the mod is off, the screen says so. The script processes the norns inputs, or a
sound file, with no other script. **E1** switches between five pages.

### MIX

![The MIX page, with a file playing](docs/img/fx-mix.png)

The page has one strip per level, with the rack's meters beside the faders:

| strip        | fader (E3)                                  | K2                                                                                    |
| ------------ | ------------------------------------------- | ------------------------------------------------------------------------------------- |
| `in`         | the audio inputs into the rack              | stereo / mono: mono sums both inputs, so one instrument on input 1 reaches both sides |
| `file`       | the file player                             | play / stop                                                                           |
| `snd` (a, b) | how much of the main bus goes into the send | where it taps: pre or post insert (`pre` / `pst`)                                     |
| `ret` (a, b) | how loud the send comes back                | where it returns: pre or post insert                                                  |
| `out`        | the rack's output, which is LEVELS > engine | the dry input monitor on / off                                                        |

**E2** selects a strip. **K3** mutes it, and K3 again brings the level back. The
line above the faders shows what K2 does on each strip.

The `in` meter shows the rack's input. Each `ret` meter shows the effects of its
send. The `out` meter shows the rack's output.

Play and each strip's mute are also params, so you can map them to MIDI buttons.
They are in PARAMETERS > EDIT, under **file player** and **mutes**. PSETs do not
save them. Loading a PSET never starts the file or leaves a strip muted.

### RACK

![The RACK page, with two inserts loaded](docs/img/fx-rack.png)

This is the rack page from SYSTEM > MODS > fx, with the same controls.
Everything on it works, because a script is running. This includes effect params
and presets, the send and input routing, and loading and saving scenes.

### FILE

![The FILE page, with a file playing](docs/img/fx-file.png)

This page plays mono or stereo sound files from `dust/audio` into the rack, like
an engine. The file streams from disk, so it can be any length.

| control | does          |
| ------- | ------------- |
| K3      | choose a file |
| K2      | play / stop   |
| K1 + K2 | loop on / off |
| E2      | seek          |
| E3      | file level    |

The top right shows `loop` or `once`. To switch the loop, hold K1 for a moment
first, as on the RACK page. The hint at the bottom changes to `K2 loop off` (or
`on`) when K2 is ready. Loop is also in PARAMETERS > EDIT > file player.

### TAPE

![TAPE: the deck while recording to tracks 3 and 4](docs/img/fx-tape.png)

This page is a four-track recorder. It records the sound that comes from the rack.
When you play the tracks back, you can send them through the rack again.

| control          | does                                                                        |
| ---------------- | --------------------------------------------------------------------------- |
| E2               | move along the tape                                                         |
| E3               | choose what to record to: a track, or a pair for stereo                     |
| K2               | play / stop. The first stop after a take goes back to where the take began  |
| hold K2          | go to the start of the tape. From the start, go to the end of the last take |
| K3               | start or stop recording                                                     |
| K1 + E1          | change the speed. Keep turning left to run backwards                        |
| K1 + E2, K1 + E3 | move the loop start, move the loop end                                      |
| K1 + K2          | turn the loop on or off                                                     |
| K1 + K3          | undo the last take. Press again to redo it                                  |

E3 also goes one step further at each end of the tracks. To the left of track 1
is the **tape menu**, and to the right of 3+4 is **Edit**. The sections below explain
both.

If you know the OP-1 tape, see [docs/TAPE_CONTROLS.md](docs/TAPE_CONTROLS.md). It
shows the fx control for each OP-1 action.

**What the screen shows.**

- The icons beside the reels show what K2 (left) and K3 (right) do right now.
- The bars between the reels show how loud your next take would be, even when the
  tape is stopped.
- The lanes at the bottom show the tracks. The blocks on a lane are your takes.
- The lit squares on the left show which tracks you will record to.

**Finding a place by ear.** When the tape is stopped, turn E2 to scrub the sound,
as if you were moving a tape machine's reels by hand. Turn slowly for a low,
slow sound. Turn quickly to move faster. Turn left to play backwards. With a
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

A single track records in mono and a pair records in stereo. You cannot move along the
tape while it records.

**Overdub.** New takes add to what is already on the track, so you lose nothing.
If you want to record over the old sound instead, set `record mode` to `replace` in
the tape menu. You hear the other tracks while you record. They do not go into the new
take, unless they play through the rack.

**Undo.** K1 + K3 takes back the last thing you did to the tape: a take, a lift, a
drop, a slide or an erase. Press it again to redo it. There is one level of undo.

**Start on the first sound.** Set `take starts` to `on signal` in the tape menu, and
K3 will not start to record immediately. The record icon blinks and the tape waits until it hears
something. If the tape is already playing, it keeps playing and starts recording at
the first sound. Press K3 again to cancel. If noise starts it too early, raise
`signal level`. The marks beside the bars show where that level is.

The tape listens to what comes out of the rack. A track that plays through the rack
can therefore start the recording before you play anything. Tracks set to `direct` or
`off` on the TRACKS page cannot.

#### The tape menu

Turn E3 left past track 1, until the tape's name lights up, and press K3. In the menu,
E2 moves between the rows, K3 chooses a row, E3 changes its value and K2 closes the
menu.

In this menu you load, make, rename and delete tapes. You also choose how the tape
sounds and records. fx saves each take when it ends, in `dust/audio/fx/tapes`.

`new tape length` sets how long the next new tape will be. The choices are 30 seconds,
1, 2, 3, 4 or 5 minutes, or 5:49. The longest possible tape is 5:49. You cannot change the
length later. norns holds the whole tape in memory, about 45 MB for each minute. It
refuses a tape that would leave too little memory.

#### Editing

Turn E3 right past `3+4`. You are now in Edit, and the keys work on the takes that are
already on the tape. The top line shows which track or pair you are editing.

To edit another track, wait a moment and keep turning E3 to the right. It steps through
all the tracks and pairs, then starts again at track 1. This lets you lift from one track
and drop on another without leaving Edit. To play and record again, turn E3 to the left.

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

**Split and join.** Hold K1 and press K2 to cut the take where the head is. You do not
hear a difference, but you can now lift or slide each part on its own. A small gap in
the lane shows where the split is. Do the same on a split to join the two parts
again. It also joins two takes when the head is in the empty space between them.

**Slide.** Hold K1 and turn E2 to move a take earlier or later. Release K1 to leave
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
| tempo         | the tempo of this tape. A new tape starts with the tempo of norns   |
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
follow it. This does not happen when norns follows an outside clock.

**Build a loop.** Set the grid to `bar` and `count in` to `1 bar`. Set the loop start
and end, turn the loop on, press K3 and play. Every time the loop goes round, what you
play is added on top.

**Punch in while the tape runs.** Press K3 a little early. The screen shows `to line`,
and recording starts at the next line. Press K3 again and it stops at the next line
after that. To stop immediately, without waiting for the line, press K3 once more. K2
always stops immediately.

#### Speed and reverse

Hold K1 and turn E1. The tape slows down to 25%, and if you keep turning it runs
backwards. To the right it goes up to 200%. The pitch changes with the speed, as on a
real tape. The speed is shown beside the reels when it is not 100%.

What you record at one speed changes when you play it at another:

- Record at 50% and play at 100%: it sounds an octave higher and twice as fast.
- Record at 200% and play at 100%: it sounds an octave lower and half as fast.
- Record backwards and play forwards: it plays in reverse.

You can also change the speed while you record, for pitch bends and tape stops that
stay on the tape. The tape cannot change direction in the middle of a take, so it waits
until the take ends.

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
| record level    | higher values saturate more. Quiet sounds stay as loud as they were                   |
| bias            | below 0 is brighter and more distorted, above 0 is duller                             |
| azimuth error   | tilts the playback head, which takes away highs                                       |
| built for speed | a slower machine has less treble, more hiss and more drift. The pitch does not change |
| wow, flutter    | how much the speed drifts slowly (wow) and quickly (flutter)                          |
| hiss, crosstalk | how much noise there is, and how much the tracks leak into each other                 |

The minidisc has its own settings:

| setting      | does                                                                         |
| ------------ | ---------------------------------------------------------------------------- |
| record level | higher values clip hard                                                      |
| disc mode    | `long` and `longest` compress more, so the sound gets duller and more watery |
| laser error  | makes it skip                                                                |

Some of these settings become part of the take, and you cannot change them afterwards.
These are record level, bias, saturation, disc mode, and part of the lost treble. Set
them before you record. You can change the rest at any time, because the tape adds them
only when it plays.

#### Effects and bouncing

**Record an effect onto a track.** On the TRACKS page, set the track to `rack` and load
the effects you want. Then record to that same track. The effect replaces the dry
sound, in the same place on the tape. Undo brings the dry track back.

**Bounce tracks 1 and 2 to 3+4.** On the TRACKS page, set tracks 1 and 2 to `rack`,
and 3 and 4 to `direct`. Record to `3+4`. If you do not want your inputs or the sound
file in the bounce, turn `in` and `file` down on the MIX page first.

When you record to a track that plays through the rack, the new take always replaces
the old sound. This happens even when `record mode` is `add`. Otherwise you would hear
the sound twice.

**Save the mix as a file.** Choose `save mix as file` in the tape menu. The tape plays
from the first take to the end of the last one, and fx saves what you hear as a stereo
WAV file. It continues until the echoes and reverb fade out.

- The file includes the levels and pans from TRACKS, the effects, and anything you play
  along with the tape.
- The file does not include muted tracks, the click, or the reverb and compressor of
  norns itself.

This takes as long as the music does. The screen shows `mixing` until the file is ready,
and then its name. To cancel, press K2. fx then saves nothing. You can use
break and chop during the mix, and they will be in the file.

If the loop is on, the row is called `save loop as file` and you get only the loop. The
tape goes round twice, and fx saves the second time. The echoes from the end of the loop
therefore carry over into its start. The file has the exact length of the loop, so it
repeats cleanly in a sampler or another program.

The files are in `dust/audio/fx/mixes`, named after the tape. You can play them on the
FILE page. If your mix is louder than full scale, the file still holds all of it. Turn
it down in your audio program and nothing clips.

**MIDI.** You can work the whole tape from a MIDI controller. PARAMETERS > EDIT has two
groups for it:

- **tape** has the settings, for knobs and faders.
- **tape buttons** has everything you can press, such as play, record, lift, drop, undo
  and the track to record to.

Map them in PARAMETERS > MAP. Your controller's buttons must send CC messages, not notes.
Set the buttons to momentary.
[docs/TAPE_CONTROLS.md](docs/TAPE_CONTROLS.md#midi) lists them all.

### TRACKS

This page is the mixer for the tape. It works like the MIX page.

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

**Break and chop** are for playing live. The tape continues to run underneath. When you
release the keys, the music is where it would have been, still in time. Chop follows the
tape's tempo, so set that in the `grid...` menu first. When you release chop, it finishes
the piece it is on.

Break and chop change what the tape plays, not what is on it. To keep them, set the
tracks to `rack` and record to another track.

Each tape remembers its levels, pans and where the tracks play. Mutes are not saved.

### Good to know

- **The script mutes the dry monitor** while it runs, so you hear the input only
  through the rack. To bring the monitor back, press K2 on `out` or use the
  `dry monitor` param. When you leave the script, it restores your LEVELS >
  monitor setting.
- **The script turns the input up** at its very first start.
- **The script remembers the console.** When it ends, it saves two files. The
  next start reads them back, so the console comes back as you left it, also
  after a restart.
  - `dust/data/fx/last.pset` holds the script's own settings: file, level, loop
    and dry monitor.
  - `dust/data/fx/last.fxs` is a scene with the rack, input and send levels. The
    scene lists do not show it.
- **keep rack changes what the script restores.**
  - On, a rack that is already running stays. The script loads the saved scene
    only when no rack is running, as after a restart.
  - Off, `last.pset` holds the whole console, and the script does not use the
    saved scene.
- **PSETs** saved from the script's params menu hold the whole console, rack
  included, only with **keep rack** off. With it on, they hold only the script's
  own settings, so save the rack as a scene.
- **`out` is the norns engine level**, which every script shares. When the script
  ends, it undoes the mutes, so the next script is never left silent.
- To record the result, use norns **TAPE**. It records the output, rack included.

## The params menu

The fx params are at the end of every script's PARAMETERS > EDIT, after an `fx`
separator:

- **One group per effect**: its `slot` (none / send a / send b / insert),
  `bypass`, `dry/wet` (inserts only) and the effect's own params.
- **fx rack**: the effect in each slot (`insert 1` ... `send b 2`). Older (v1)
  effects have their bypass here too, as `<effect> bypass`.
- **fx input**: input level, stereo/mono, softcut.
- **fx sends**: for each send, its level, tap, return level, return to, and its
  level into the other send.
- **fx sidechain + mod**: sidechain source and gain, mod 1 to 4.
- **fx scenes**: scenes (the whole rack) and effect presets.

**You scroll to an effect, then apply it.** This applies to the slot rows:
`insert 1: delay`, for example, or an effect's `slot`. E3 only moves the choice
and adds a `?`. **K3 applies it**. Scrolling past an effect never loads it.

You can map everything here to MIDI.

PSETs hold the fx params only with **keep rack** off. They do not hold the slot
rows themselves. They hold each effect's position instead. With **keep rack**
on, PSETs leave the fx params out. See
[Keep rack](#keep-rack-across-script-changes).

## Inserts

- **There are four slots, in series**, on the main bus. Each effect replaces the
  signal in place with its own mix of dry and wet.
- **Effects run in slot order.** To change the order, move an effect with
  K1 + E2 on the rack page, or pick another slot for it.
- **Each effect has dry/wet and bypass.** `100/0` is all dry and `0/100` is all
  wet.
- **Changes do not click.** Effects fade in and out over the `fade` time. A
  removed or bypassed effect continues to ring, so a reverb or delay tail is not
  cut off. Switching scripts does not cut tails either.

## Sends

A send is a separate chain with two slots, always 100% wet.

- **send level** is how much of the main bus goes in. It works with any script,
  because the voices do not need to support sends. Voices that do support them
  (nb voices, fx-aware engines) still add their own sends on top.
- **tap: pre or post insert** is where the send takes its copy.
- **return level** is how loud the send comes back.
- **return to** is where the send comes back, before or after the inserts. If it
  returns before them, the inserts process the send too.
- **a to send b / b to send a** feeds one send's output into the other, for
  example a delay into a reverb.
- The rack mutes a send with no effects in it, so the dry signal is never
  doubled.

**Feedback.** Two settings make a loop:

- a post-insert tap with a pre-insert return. The signal leaves the inserts, goes
  through the send, and enters the inserts again.
- both `a to send b` and `b to send a` above zero.

You can use loops. Each send input has a limiter, so a loop stays below full
scale. The loop can still sustain or howl, so raise the levels slowly. A pre tap
with a pre return is _not_ a loop.

## Processing the audio input

Turn up **input level** on the `input` row of the rack page, or in **fx input**
in the params menu. The inputs then join the main bus like the engine. The
inserts process them and the sends tap them.

**stereo / mono**: mono sums both inputs to both sides. Use it for a single
instrument on input 1.

The norns **monitor** is the dry input, which norns mixes in after the rack. To
hear only the processed input, turn it down in LEVELS > monitor. The fx script
does this for you.

You need no extra mod, pass-through engine or JACK patching for this.

## Softcut through the rack

Softcut normally reaches the norns mixer directly, after SuperCollider. On norns
3.x, you can set **softcut** to `through rack`. The setting is in **fx input**
and on the `input` row of the rack page. Softcut then plays into the rack
instead, and the inserts and sends process it like the engine.

Softcut still records the engine, at the level set by LEVELS > "input engine" or
by the script. It records the engine **dry, before the rack**. As a result,
softcut never records itself, and you hear the effects once, on playback.

Through the rack, some norns mixer controls behave differently:

- LEVELS > softcut still sets softcut's level.
- LEVELS > engine now scales softcut too.
- Softcut shows on the engine meter, not the softcut meter.
- REVERB > "input softcut" does nothing. Softcut reaches the norns reverb through
  "input engine". For reverb on softcut alone, use an fx send.
- Tape's multitrack "softcut" source records nothing. The main tape still has
  softcut.

When a script ends, the mod puts the routing back. It sets the routing up again
for the next script. Older norns versions have no `softcut` setting.

## Sidechain, mod values and tempo

These do nothing by themselves. They work only with effects written to read them.

- **sidechain** chooses a key signal: off, the rack input, the audio inputs
  alone, the output of send a or b, or softcut. **sc gain** scales the signal.
  For example, set the source to `audio in` and the input level to 0. A kick on
  the input can then duck the engine through a ducker effect, but you do not hear
  the kick itself.
- **mod 1 to 4** are four values from 0 to 1. Map them to MIDI or set them from a
  script, and effects that follow them move.
- **tempo** follows the norns clock, from any clock source, for synced effects.
  It follows the clock only while a script is loaded.

## Presets, scenes and defaults

| what               | where it lives                             | made from                                                                         |
| ------------------ | ------------------------------------------ | --------------------------------------------------------------------------------- |
| **effect preset**  | `dust/data/fx/presets/<effect>/<name>.fxp` | one effect's params and dry/wet                                                   |
| **factory preset** | inside the effect's own folder, read-only  | the same. A user preset of the same name wins                                     |
| **scene**          | `dust/data/fx/scenes/<name>.fxs`           | every fx param: which effect is where, order, sends, input, every effect's values |

- In the params menu, save and load from **fx scenes**.
- On the rack page, use `save scene...` and `scene` for whole racks. Use `preset`
  and `save preset...` in an opened effect.
- **save as default** makes a preset the effect's starting values.
- **save as default scene** sets the scene that a script gets when nothing else
  applies. See the list below.
- Loading a scene removes the effects it does not mention.
- A script's own **PSETs** hold the fx params only with **keep rack** off.

When a script starts, the rack comes from the first of these that applies:

1. With **keep rack** on, the rack that is already running. With it off, the fx
   values in the PSET the script loads.
2. A rack the script asks for.
3. The default scene.
4. Each effect's default preset.

The fx script adds its own saved scene. See [Good to know](#good-to-know).

## Keep rack: across script changes

**keep rack** (on the rack page) sets who the rack belongs to.

- **On** (the default), the rack is yours.
  - It continues to run when you change scripts, and tails ring out across the
    change. The new script's fx params take the live values.
  - It also keeps a rack that you set up on the rack page with no script loaded.
  - A script's PSETs neither save the rack nor change it, so save it as a scene.
  - After a restart, the rack starts from the scene named `default`, if there is
    one.
- **Off**, the rack is the script's.
  - The mod clears the rack when a script ends.
  - PSETs save and recall it.
  - Each script starts from its own PSET or the default scene.

PSETs saved by earlier versions of fx hold the rack. They recall it when **keep
rack** is off. If you save over one with **keep rack** on, the new PSET does not
contain the rack.

## Copies of an effect

You can load an effect more than once, for example two delays with different
times. Open the effect on the rack page and set **copies** (up to four). The
second copy appears among the effects as `<effect> 2`, and you can load it at
once. Its params appear in the params menu from the next script start. Copies
share the effect's presets. Older (v1) effects have one copy.

## What works with what

| source                                                        | inserts                               | sends                    |
| ------------------------------------------------------------- | ------------------------------------- | ------------------------ |
| any SuperCollider engine                                      | yes                                   | yes, with **send level** |
| nb voices / engines with their own sends                      | yes                                   | yes, both ways add up    |
| audio inputs                                                  | yes, with **input level**             | yes                      |
| softcut (norns 3.x)                                           | yes, with **softcut: through rack**   | yes                      |
| softcut (older norns)                                         | no                                    | no                       |
| engines that add nodes at the end of the tree _while running_ | partly: not what they add later       | partly                   |

## Known effect mods

Effects written for v1 work unchanged. Install each with `;install <url>` and
turn it on in SYSTEM > MODS.

| effect                            | what it is                                                   | url                                                     |
| --------------------------------- | ------------------------------------------------------------ | ------------------------------------------------------- |
| fx_tanh                           | tanh saturator, also the simplest code example               | <https://github.com/sixolet/fx_tanh>                    |
| fx_delay                          | simple delay with a gentle filter                            | <https://github.com/sixolet/fx_delay>                   |
| fx_resonator                      | Mutable Rings, also an nb voice (needs mi-UGens)             | <https://github.com/sixolet/fx_resonator>               |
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
- fx_rele and fx_pete do not follow tempo changes by themselves. After you change
  the tempo, set their rate again.
- Effects that use the Mutable Instruments UGens download them on first run,
  after SuperCollider starts. They can take **2–3 restarts** to work.

## Troubleshooting

### SUPERCOLLIDER FAIL

- **There are two copies of fx.** Search `dust/` for another folder that contains
  `FxRack.sc` or `FxBase`, such as an old backup or a second clone. Move it out
  of `dust/`.
- **A Mutable effect fails** (`Class 'MiRings' not found`, ...). Restart 2–3
  times. If that does not help, install the UGens from the maiden REPL:

  ```lua
  os.execute("wget -T 180 -q -P /tmp/ https://github.com/okyeron/mi-UGens/raw/master/linux-norns-binaries/mi-UGens-linux-v.03.tar && tar -xvf /tmp/mi-UGens-linux-v.03.tar -C /tmp && mkdir -p /home/we/.local/share/SuperCollider/Extensions/ && cp -r /tmp/mi-UGens-linux-v.03/* /home/we/.local/share/SuperCollider/Extensions/ && rm -r /tmp/mi-UGens-linux-v.03 /tmp/mi-UGens-linux-v.03.tar")
  ```

- **The SuperCollider log says "jack server is not running" after a menu
  restart.** The audio server is stuck. Power the norns off and on.

### The rack page rows are dim / "needs a script"

- Those rows are params, which exist only while a script runs. Load any script,
  or the fx script.

### An effect does nothing

- Check that it is not bypassed (`byp` on the rack page), and that its dry/wet is
  not at `100/0`.
- For an effect in a send, check that the send level and the return level are
  above 0.
- For a softcut script on norns before 3.x, softcut cannot reach the rack.
- For an engine that adds sound at the end of the node tree while it runs, see
  [What works with what](#what-works-with-what).

### I hear the input dry as well as processed

- The dry sound is the norns monitor. Turn LEVELS > monitor down, or use the fx
  script.

### A feedback patch howls

- Turn down a send's level, its return level, or one of `a to send b` /
  `b to send a`. The limiter keeps the loop below full scale but not quiet.

### Inspect the rack

- In maiden's SuperCollider REPL, `Crone.server.queryAllNodes;` prints the node
  tree. The fx group should be last. A bypassed v1 effect shows as an empty
  group, because its synths are paused. They are still there.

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

`insert`, `a` and `b` list effects in slot order. Each entry is a name, or a
table with the name, its dry/wet (`mix`), `bypass` and own params. `params` sets
any fx param by id. To load a scene, pass its name as a string instead of the
table. The rack skips effects that are not installed.

The call is a request, and other settings can come first:

- With **keep rack** on, a rack that is already running comes first.
- With **keep rack** off, the fx values in the PSET that the script loads come
  first.

Add `replace = true` to take over a running rack anyway.

## For engine authors

An engine needs no changes for the inserts or for **send level**. For per-voice
sends, write to `FxSetup.sendA` / `FxSetup.sendB` (also `~sendA` / `~sendB`). Use
the main output instead if the mod is not there:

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

Add your synths to `context.xg`. Synths that you add at the tail of the root group
after the script starts land behind the rack. The rack does not process them.

The rack raises SuperCollider's inputs and outputs to four each, for softcut.
Hardware input buses therefore start at 4. This does not affect engines that use
`context.in_b` and `context.out_b`.

## For effect authors

**The shortest effect is one SuperCollider file.** It can be anywhere under
`dust/code`, for example in `lib/` of your own mod:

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
  arguments become params with the given specs. The rack handles dry/wet, bypass,
  fades and tails for you.
- `tail` is how long the effect continues to ring after you remove or bypass it.
- `instances: 2` offers two copies from the start.
- A control without a spec gets SuperCollider's spec of that name if there is one
  (`\freq`, `\rq`, ...). Otherwise it gets no param.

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

**For options, switches, formatters or factory presets**, describe the params in
Lua, in your mod's `lib/mod.lua`:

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
ids are `fx_<name>_<id>`.

Factory presets go in `presets/<name>/<preset>.fxp` in your mod's folder. Save
them on the device from **fx scenes**, then copy them from
`dust/data/fx/presets/<name>/`.

**v1 effects** (`FxBase` subclass plus `fx:new{subpath=...}`, `add_slot`,
`add_control` and so on) continue to work unchanged, with one bypass and one copy.
