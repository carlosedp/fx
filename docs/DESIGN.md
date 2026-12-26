# fx v2 design

Target: norns 3.x. Softcut as a source uses `audio.port_connect` and the
`audio_post_restore_default_routing` hook, which older versions (250926 and
the like) do not have: there it is skipped, see "Softcut" below.
v2 replaces v1 in the same `dust/code/fx` directory: both define
`FxBase`/`FxSetup`, and two copies would stop sclang compiling.

## Goals

1. Seamless switching: no clicks when loading, swapping, reordering or
   bypassing effects, and tails that ring out.
2. Serial insert chain with user-controlled order.
3. Configurable routing: sends with pre/post tap and pre/post return.
4. Per-fx presets, rack scenes and a default scene.
5. Works with unmodified scripts and with v1 plugins.
6. A base for a modular audio station: softcut and ADC as sources, sidechain
   and modulation buses, tempo sync.

## Problems in v1

| Problem | Cause |
|---|---|
| Clicks on load/switch | bare `syn.free` / `Synth.new`, replacer appears at full dry/wet, routing changed by several separate messages |
| Tails cut on script change | whole fx group freed at `script_post_cleanup` |
| Fx params not restored from the script PSET at load | params added by wrapping `init`, after the script's own `params:default()` |
| Inserts share one dry/wet, capped at four | single replacer, hard-coded `chain1..3` buses |
| Sends are not really pre/post | both returns summed after the insert |
| Only the SC engine is processed | softcut, monitor and tape are mixed in crone |

## Signal model

```
sources: engine (bus 0) | audio inputs | softcut | cooperative per-voice sends
main:    input -> PRE taps -> pre sends -> INSERT chain -> POST taps -> post sends -> out
send X:  tap level + other sends -> inlet -> chain -> return level -> main bus, pre or post insert
                                                   -> level into each other send
```

Node tree, inside one group placed directly after `context.og`:

```
fx group
  input       audio inputs (context.in_b) into the main bus, level 0 by default
  softcut     the server's inputs 3 and 4 into the main bus
              (ahead of both: the engine alone to outputs 3 and 4, for softcut)
  key         the sidechain source onto the key bus, its envelope onto a control bus
  preTaps     tap synths of sends with tap = pre
  preSends    send groups whose return is pre-insert
  insert      main chain, in place on bus 0
  postTaps    tap synths of sends with tap = post
  postSends   send groups whose return is post-insert
  postGroup   after the whole rack: empty but for the fx script's tape
```

The rack group is made directly after `context.og`, but that is not always
the end: some engines add an output stage at the tail of the root group
when they load (Sines sums its voices on a private bus and writes them to
the main bus from there), and the rack would see none of it. So at
`script_post_init`, when the engine is up, `/fx/tail` moves the rack group to
the tail of its parent. A node added to the tail later, while the script
runs, is still missed.

A send group holds the send's inlet, its chain group, its return synth and
one synth per other send (send-to-send). A pre-insert return passes through
the inserts.

### Send inputs and feedback

A tap and the other sends do not write to the send's chain bus but to a
second bus, `inBus`. The inlet copies it to the chain bus with `InFeedback`.
If the writer ran earlier in the same block the copy is immediate; if it runs
later in the node order, the inlet reads the previous block. So every routing
is valid, and those that loop are delayed by one block (1.3 ms at 64 frames):

- tap = post with return = pre: out of the inserts, through the send, back
  into the inserts;
- a -> b together with b -> a.

The inlet is the loop protection: NaN guard, `LeakDC`, and a limiter without
lookahead (envelope follower and a clip at full scale), so a send is not
delayed and signals below full scale pass unchanged. A loop with gain above 1
settles at the limiter instead of growing.

Cooperating engines write to the chain bus directly, as in v1; the inlet adds
to it.

The send-to-send synths are muted with the return while the chain is empty.

### In-place chains

A chain is one stereo bus and one group. Each occupied slot is a node that
reads the bus, processes, and writes back with `ReplaceOut`. Order is node
order; an empty slot is no node. There are no intermediate buses and no slot
limit on the SC side. The insert chain runs on bus 0, so any script works. Each
send has its own chain on a private bus, so a send can be delay -> reverb.

The return of a send whose chain is empty is muted, otherwise the dry send
signal would be added back to the output.

### Wrapper

Plugins supply DSP only: `{ |in, drive, tone| ... wet }`. The framework builds
the SynthDef around it:

```
dry  = In(bus)
on   = asr(fade) on gate                  -- input gate and dry replacement
life = 0 -> 1, hold, tail seconds, -> 0   -- output; frees the node
act  = lagged (1 - bypass)
wet  = fx(dry * on * act)                 -- NaN/inf guarded
out  = dry * (1 - mix * on * act) + wet * mix * life
```

- Release or bypass closes the input and restores the dry signal at once; the
  wet output keeps ringing for `tail` seconds (spillover).
- Wrapper controls are prefixed `fx_` so they cannot collide with plugin
  controls. Plugin controls are lagged by default.
- A bypassed node is paused once its tail has decayed and resumed on
  un-bypass.
- In a send chain the effective mix is 1.

### Switching

Every graph change is one server bundle. Replacing the effect in a slot starts
the new node directly after the old one and releases the old one in the same
bundle. Moving a unit (reorder, or to another chain) is release + start at the
new position, so it crossfades and the effect state restarts.

### v1 plugins

`FxBase` subclasses and `FxSetup.register` still work. A v1 SynthDef with
`inBus`/`outBus` runs inside a per-instance group: pre synth (chain bus ->
private in bus), the plugin synth, post synth (private wet bus -> chain bus,
same mix/tail maths, frees the group). `~sendA`, `~sendB`, `FxSetup.sendA` and
`FxSetup.sendB` stay for cooperating engines. `FxSetup.insertInput` returns
nil so older engine-driven routing that checks for this separate insert feed
disables its extra copy: inserts now process the engine's main output in place.

## Lua model

The rack model in Lua is the source of truth; SC executes `/fx/slot`,
`/fx/set`, `/fx/send`, `/fx/clear`. Each unit's dry/wet and bypass are part of
the model too (`unit.mix`, `unit.bypass`), so they exist when no script, and
so no param, does.

- **Units** are registered once at mod load, by the v1 API
  (`fx:new{subpath=...}` + `add_params`) or the declarative v2 API
  (`fx.register{name=..., params={...}}`), or read from the units file that
  sclang writes (see "Single-file plugins").
- **Params are plugin-centric with stable IDs**, so PSETs and PMAPs keep
  working. v1 IDs are unchanged.
- **Choosing where an effect goes is scroll-then-confirm.** The stock params
  menu applies an option on every encoder step, which would load every effect
  scrolled past. Rack rows and each unit's slot row are therefore `Chooser`
  params (`lib/chooser.lua`): they present as triggers, so E3 only moves the
  candidate (`delta`) and K3 applies it (`set`). A trigger row shows no value,
  so the choice is part of the row name, with ` ?` while unapplied. This uses
  only the param-object contract; core is not patched.
- **Rack rows** (`fx_ins_1..4`, `fx_a_1..2`, `fx_b_1..2`): applying a row
  unloads its occupant and moves the chosen unit there if it was elsewhere.
  Not saved; the option list depends on what is installed.
- **Per-unit slot row** (`<slot id>_pick`: none / send a / send b / insert):
  applying puts the unit in the first free slot of that chain.
- **Saved state per unit**, hidden in the fx rack group: the slot option under
  its v1 id, and the position `fx_pos_<unit>`. Slot + position restore a rack
  independently of which other plugins are installed. Setting these (PSET
  load) moves an occupant to the first free slot of the chain, or out of the
  rack if the chain is full, so the result does not depend on line order.
- Unit params are added before fx rack, fx sends and fx scenes (the rack
  group needs every unit's slot id), but in the menu they come after: see
  "Param layout".
- **Bypass** is a param of every unit: `fx_<unit>_bypass` in a v2 unit's own
  group, `fx_bypass_<unit>` in the fx rack group for a v1 plugin, whose group
  size is fixed.
- **Sends**: `level` (master tap, so any script can use the send), `tap`
  (pre/post), `return` level, `dest` (pre/post insert), and `to_<other>`
  (level into each other send).
- **Input**: `fx_input_level` and `fx_input_mode` (stereo / mono). Crone still
  mixes the monitor signal after SuperCollider, so the user turns the monitor
  down to hear only the processed input; the mod does not touch it.

### Param layout

v1 plugins add their params in their own way and at their own time: from
their own `script_pre_init` hook (above the script's params), from their own
`script_post_init` hook (above the "fx" separator, in hook-name order), or
from `add_params` when the rack calls it; as one group, as a separator and
loose params, or with many separators (fx_llll has eight), and one mod can add
several effects under one separator (fx_miUGens). Left as added, the menu has
no order a user can predict.

So once every param exists (end of `Core.add_params`), `Core.organize_params`
moves the fx params into one layout:

```
fx                       separator
fx rack >  fx input >  fx sends >  fx sidechain + mod >  fx scenes >
effects                  separator, only when there are effects
bitcrusher >  comb >  delay >  ... >  shallows >  ...    one group per effect, by name
```

K1 + E3 in the params menu jumps between separators, so the rack's own groups
and the effects are each one jump away.

- **Which params are whose.** The rack records the range of params each
  plugin added (`Core.blocks`): `Core.track_hooks`, run from the rack's first
  `script_pre_init` hook, wraps every other mod's `script_pre_init` and
  `script_post_init` callback in norns' hook registry (`core/hook`), and the
  rack records its own `add_params` calls. norns sorts a hook's names once and
  looks each function up as it calls it, so the wrappers run for the current
  script. A range is split at the slot rows the rack made (`<slot id>_pick`);
  a range without one is another mod's (nb voices, say) and is not touched.
- **An effect** runs from the header (separator or group) right before its
  slot row to the next effect's header or the end of the range. The first
  also takes what precedes it in the range, such as a mod-wide separator.
- **Its group** is named after that header, without an "fx " prefix and in
  lower case ("FX COMB" is "comb"); without a header, after the unit. Two
  effects of the same name are named by their unit instead ("miugens
  resonator"). The header itself is dropped. Groups do not nest, so a group
  inside the effect becomes a separator: sections stay visible.
- **Only order changes.** No param is added or removed (bar the replaced
  headers), so ids, values, PSETs and PMAPs are untouched. `params.params`,
  `lookup` and `hidden` are rebuilt; hidden flags travel with the param
  objects. On any error the order is left as added.

### Lifecycle

| Hook | Work |
|---|---|
| `script_pre_init`, first of all hooks (`!fx`) | clear the per-script param bookkeeping, before any v1 plugin adds params from its own `script_pre_init` |
| `system_post_startup`, `script_pre_init` | `/fx/ensure` (idempotent); record which PSET the script reads during `init` |
| `script_post_init` | move the rack behind the engine (`/fx/tail`), add params, restore values, bang fx params, rebuild the params menu |
| `script_post_cleanup` | if persist is off, `/fx/clear` |

Restoring values at `script_post_init`:

- **persist on** (default, "station mode"; "keep rack" on the page): the rack
  is the user's. It keeps running across script changes and the new script's
  fx params take the live values. PSETs neither hold nor change fx values;
  scenes store the rack.
- **persist off**: the rack is the script's. It is cleared at cleanup, and fx
  values are re-read from the PSET the script loaded in `init`.

One rule for who owns the rack, so that a PSET does the same whether it is
read in `init` or loaded later from the menu. It takes two parts:
`Core.sync_save` sets the `save` flag of the fx params, which keeps them out
of PSETs being written, and an instance override of `params.read` hides the fx
ids from the read (`without_fx`), since norns applies whatever a file holds,
saved flag or not. The override stays until cleanup and checks the setting at
each read, so the switch takes effect at once. Only params bound with
`Core.bind` are covered: what a v1 plugin adds without the helper API is in
neither scenes nor the live values, so it stays in PSETs.

Until the fx params are complete (`Core.active`), their actions do nothing. A
v1 plugin that adds its params from `script_pre_init` has them while `init`
runs, and a `params:default()` or `params:bang()` there would otherwise replace
the live values with defaults. The bang after restoring sends every value.

With persist on, the model wins at script start: slot, position, dry/wet and
bypass params are set from it before they are banged. A rack built on the
rack page before any script ran is therefore kept, and counts as live state
even though no param value was ever recorded. With persist off the script's
PSET or the default scene decides, as before.

## Rack page

The mod's menu page (SYSTEM > MODS > fx, `lib/page.lua`) is a second view of
the state the params menu shows, laid out as the rack instead of as groups.
`Page.new(host)` makes an instance: the mod registers one with the menu, and
the fx script (below) has one of its own as its RACK page. The host gives
the instance its redraw, what K2 on the rack list does, and its title.
The params stay the store: PSETs, MIDI mapping and scenes are made of
them. The page reads the model and changes it only through the core
(`set_row`, `swap`, `set_mix`, `set_bypass`) and the params, so the two views
agree.

Rows, in signal order: `input`, the four inserts, then `send a` with its two
slots and `send b` with its two, then `sidechain`, `mod 1`, `scene`,
`save scene...` and the two settings.

| Control | Action |
|---|---|
| E2 | select a row |
| E3 | the row's value: dry/wet of an insert, input or send level, a setting, which rack |
| K3 | bypass an effect; load the rack shown; save a rack |
| K1 + E2 | move the effect within its chain (swaps with the neighbour) |
| K1 + E3 | on a slot, scroll through the effects; releasing K1 loads the one shown. On a level, fine adjustment |
| K1 + K3 | open the row |
| K2 | back |

An opened row is a list of params in place of the rack list, with the meters
still shown: for an effect its bypass and everything in `unit.param_ids`
(dry/wet and its own params), for a send its tap, return, destination and
send-to-send level, for the input its mode. Hidden params are left out, so a
send effect has no dry/wet. An opened effect ends with rows that are not
params: `preset` (E3 picks one of the unit's presets, K3 loads it),
`save preset...` and `copies`, the unit's number of instances. E2 selects, E3 changes, K3 toggles a switch, K2
or K1 + K3 goes back. Params a v1 plugin adds without the helper API are not
in `param_ids` and so not listed.

Fine adjustment is K1 + E3, at 1/20 of a step as in the stock params menu.
There the gesture is hold K3 + E3, because K1 + E3 folds groups; here K3 acts
on press (bypass, switches), so K1 is the modifier. A slot row's K1 + E3 is
taken by loading, so its fine dry/wet is in the opened row. Only controls and
tapers are scaled: a number or option would be left holding a fraction.
Controls without a formatter show five digits while K1 is held, since their
normal two decimals hide most fine steps.

What works without a script: the rack, order, dry/wet and bypass, which are
in the model. Everything else on the page is a param and exists only while a
script runs; those rows are dim and answer "needs a running script". Making
the fx params exist with no script loaded would remove the limit but is not
done: core clears the paramset after the last hook of a script change, and
v1 plugins add their params from script hooks. The fx script is the answer
instead: a script whose only job is the rack.

The `scene` rows use the scenes of `lib/presets.lua`: E3 picks one (marked
`?` until loaded), K3 loads it, `save scene...` asks for a name with the last
scene's name filled in. A scene holds every fx param, so it is
complete: slots, order, sends, input and each effect's values.

Loading an effect is scroll-then-confirm here as well: nothing is loaded
while K1 is held. The menu delivers a long K1 press to a page only after a
delay, so the page also reads `_menu.alt`, the menu's own "K1 is down" state.
That is an internal; without it the page still works but the first steps
after pressing K1 would be taken as unmodified. A K1 press shorter than the
menu's hold time (0.25 s) leaves the menu, as on every menu page, so K1 has
to be held a moment before K3.

### Meters and CPU

Crone's polls belong to the script and are reset when it changes, so the
page has its own path. While anything shows meters (`/fx/meter 1`, `0` when
the last view goes) two synths run in the fx group: one after the input synth writes the
level at the rack's input to a control bus, one at the tail reads that bus,
each send's chain bus and the main bus, and sends all four with `SendReply`
at 15 Hz. sclang adds `avgCPU` and `peakCPU` and forwards the lot to matron's
OSC port (10111) as `/fx/meter in a b out cpuAvg cpuPeak`. Levels are peak
followers over both channels; the page draws them on a 48 dB scale.

On the Lua side `lib/meter.lua` keeps the readings and a set of
subscribers, so the menu page and the fx script can show meters at the same
time without one stopping the other's. `osc.event` is one slot owned by the
script: the meter puts its handler there while it has subscribers, passes
everything but `/fx/meter` to the handler it found, and gives the slot back
when the last subscriber leaves. Each meter message redraws the views, so
there is no timer: the redraw rate is the meter rate, and both stop together.

## The fx script

`fx.lua` at the top of the repository is a norns script (SELECT lists every
`.lua` outside `lib/`), so the mod's directory is also a script: the rack as
a mixing console, for the audio inputs or a sound file, with no other script.
It needs the mod; without it, it says so and does nothing. Its modules are
in `lib/host/`.

- **Pages**: MIX (`console.lua`), RACK (an instance of the rack page) and
  FILE (`player.lua`), switched with E1. MIX is a strip per level: the input,
  the file, each send's level and return, and out, which is crone's engine
  level (LEVELS > engine), the rack's output as crone sees it. K2 on a strip
  is that strip's switch (input mode, play, tap, return, dry monitor), K3
  mutes. A mute is not saved, and all are undone at cleanup: out is global.
- **Script params** are prefixed `fxh_` (the mod's own are `fx_`, and the
  script's sit among them). Play (`fxh_play`) and the mutes
  (`fxh_mute_<strip>`) are binary toggles with `set_save(false)`, for MIDI
  maps: the player and the console set them silently whenever K2, K3, a
  fader move or the end of a file changes the state, so a map always toggles
  from what is true.
- **Engine** `FxPlayer` (`lib/engine/Engine_FxPlayer.sc`, a thin wrapper of
  `lib/FxPlayer.sc`): streams a mono or stereo file with `VDiskIn` onto the
  main bus, at the head of `context.xg`, so the rack processes it like any
  engine. Every start cues a new buffer and starts the synth from the cue's
  completion message; a stop fades the synth out, and the buffer is closed
  and freed when the node ends. A stop that arrives before the cue is read
  is applied when the node starts (NodeWatcher `n_go`). `VDiskIn` loops on its
  refills only, so a cue near the end of a file would be padded with silence
  before the first wrap: when looping, the first fill wraps to the file's
  start itself, one `/b_read` per pass, the last one leaving the file open.
  The engine is in its own directory because `test/run_sc.sh` compiles
  `lib/` without norns, where `CroneEngine` does not exist.
- **Position** is counted in Lua from the clock (the file plays at its own
  rate), so no poll is needed. A seek while playing waits until E2 has rested
  for 0.15 s, since each one reads the file again.
- **Dry monitor**: crone mixes the dry input after the rack. The script mutes
  it with `audio.level_monitor` (not the LEVELS param, so the saved mix is
  untouched) unless the `fxh_dry_monitor` param is on, and sets it back to
  `norns.state.mix.monitor` at cleanup.
- **State**: cleanup, after undoing the mutes, writes the paramset to
  `dust/data/fx/last.pset` and every fx param, in the scene format, to
  `dust/data/fx/last.fxs` (`Presets.save_scene_file`; outside `scenes/`, so
  no scene list shows it). Init reads the PSET, so the core records it as
  the script's PSET and the precedence rules of "Restoring values" apply
  unchanged. With keep rack off that PSET holds the fx values and the scene
  file is not read. With it on the PSET holds only the script's own params,
  so the scene file brings back the rack and its levels: it is loaded from
  `Core.after_restore` (run at the end of `Core.restore`, cleared at
  cleanup) if no rack was live when init ran. That is asked in init, with
  `Core.has_live()`, because by the time the hook runs `Core.restore` may
  have loaded the default scene; a running rack wins. At the first start (no
  PSET) the script also turns the input level up from the hook.
- **Screen**: the RACK page instance is open for the whole script, and its
  meter messages mark the screen dirty. A 15 fps clock draws it through the
  global `redraw`, so textentry can take the screen; fileselect puts the
  script's `redraw` back while its list is shown, so `redraw` does nothing
  while `Player.choosing` is set. While a file plays the clock also moves the
  position, and notices the end of a file that does not loop on any page.

### The tape

Four mono tracks around the rack (`lib/FxTape.sc`, `lib/host/tape.lua`), in
the fx script only: a tape takes a lot of memory, and the script has a screen
and controls for it. The class depends on the rack, not on the script or on
norns, so the mod could offer it later.

- **Signal path**: the play synth runs in a group just before the rack and
  sends each track to the main bus ("rack"), to a private bus ("direct") or
  nowhere. The record synth runs in `FxRack.postGroup` and takes the main bus
  as the rack leaves it; after it, the direct bus joins the main bus. So a
  take holds what went through the rack and none of the tracks that are only
  listened to. The MIX page's out meter is taken before the direct bus joins.
- **Printing in place**: play and record share one position bus and run in
  the same block, so a track played through the rack lands exactly where it
  was, on another track or on itself. Recording a track onto itself is not
  feedback: a sample is read before it is replaced. An effect with a latency
  of its own still shifts the sound by that much.
- **Record modes**: "replace" crossfades into the new sound over 10 ms.
  "add" keeps the old, except on a track that plays through the rack, which
  would be doubled: such a take replaces. A track being replaced is silenced
  on the direct bus, as its new sound is already heard from the rack.
- **Levels**: one track records the mean of both sides, a pair the sides.
  Panning has unity gain at the centre, so a centred track bounced to one
  track keeps its level. Recording to a pair pans it hard left and right.
- **Memory, not disk streaming**: punching, loops and bouncing in place need
  to read and write anywhere. The position is a 32 bit float, exact up to
  2^24 samples: 5:49 at 48 kHz. A 3 minute tape takes about 130 MB, a full
  one 270. norns has no swap, so the Lua side refuses a tape that would leave
  less than 100 MB.
- **Files**: `dust/audio/fx/tapes/<name>/`, tracks as float WAVs, so nothing
  clips on the way. A take is written to `<n>.new.wav` when it ends, checked
  for length, and renamed over the old file, which becomes `<n>.prev.wav`:
  the one level of undo. Undo swaps the two, so undoing twice is redo. A
  blank track has no file. A take on a track that is still being saved is
  refused. `tape.lua` holds the length, the loop and the tracks' mix; these
  params are not in PSETs.
- **One job queue** for all instances does the buffer and disk work. The
  engine is freed before the script's cleanup, so `FxTape.free` ends and
  saves a running take by itself, and the next script's tape waits for that.
- **The stop after a take returns to its start**, once: also when K3 ended the
  take and the tape went on, not after a move, which shows another intent. MIDI
  stops do the same. The position is Lua's, so SC is not asked to seek.
- **MIDI**: every action is a binary param with behaviour "trigger" in the
  group "tape buttons", as norns maps neither trigger params nor notes. They
  call what the keys call, so SC sees no difference. What has two or more
  states has a button that steps through them next to the option itself, since
  a mapped option follows the button back when it is let go. Sliding is put down
  0.6 s after the last press: each move is written to disk.
- **A jump ends a take**, and a short dip (128 samples) hides the loop's
  seam; a loop printed through the rack therefore holds that dip.
- **Pages** (`lib/host/tape_view.lua`): TAPE is the deck, for what is done
  while playing; TRACKS is the tape's mixer, with MIX's gestures; the rest is
  in a menu over the deck. A lane shows a track's recorded parts, which Lua
  keeps from the positions SC reports (about 1/15 s exact), not a waveform:
  that would mean reading the files. Undo swaps them with the audio.
- **Starting on a signal** happens in the synths, not in sclang, whose
  round trip would cost the attack. The record synth opens in the block where
  the main bus passes the threshold and tells the play synth over a bus: a
  stopped tape's play synth is there already, standing still, and starts one
  block later. It must not listen for itself, as ahead of the rack it can hear
  a source that the rack makes quieter or later. Once open it
  stays open. Calling the wait off writes nothing and leaves undo alone.
- **Lift and drop** copy between buffers off the audio thread, so a long clip
  takes no longer than a short one to the ear. The seams, 256 samples outside
  each end, are crossfaded by a synth first; the clip keeps that much of its
  surroundings, so two drops in a row join without a gap. A drop always
  replaces: adding would have to run through a synth in real time. The clip is
  held in memory, not in a file, and outlives a change of tape.
- **E3 passes tracks on its way** to the tape or to editing. The one it rested
  on before that turn stays chosen.
- **Machines** are one DSP with different settings. `lib/host/machines.lua`
  turns machine, calibration and wear into the values of named synth controls
  and SC applies them without knowing the machines. Saturation, bias and the
  record bandwidth are in the record synth, so they are printed; speed errors,
  dropouts, crosstalk, hiss, head bump and playback bandwidth are in the play
  synth. Wear is a control on every machine rather than a machine of its own.
- **The minidisc** shares nothing with tape but the controls' names, so it has
  synth versions of its own (`...Disc`). Its coding is imitated, not done: two
  bands, each rounded in steps that follow its loudness, which gives noise that
  comes and goes with the sound. A real coder works on frames and would be
  late. A skip reads the last frame again, up to 8 times, with every jump
  hidden in a 1 ms dip, and moves no position: nothing slips out of time.
- **Clean stays clean**: each synth exists in a plain and a coloured version
  (`...Tone`, `...Disc`), so an uncoloured tape costs nothing extra and is bit exact.
  Changing between the two while playing restarts the synths and ends a take.
- **Wow without latency**: the place that is read moves around the true one
  instead of a delay line's tap, which would have a mean delay and shift
  whatever is printed. The whole part of the offset goes into the buffer
  index and the fraction into a cubic interpolation done in the synth: far
  into a tape a 32 bit index has no bits left for a fraction. While a track is
  recorded onto itself the offset is faded to zero, as the play head would
  otherwise read what the record head has just replaced.
- **The machines' speed setting changes the sound only**, like a tape format.
  How fast the tape moves is the transport's `speed`.
- **The tempo is the tape's**, not norns': what is recorded does not change
  with the clock. With a grid the tape's tempo is handed to norns, so that the
  effects agree, but never the other way round.
- **Grid lines are worked out from the start of the tape**, not added up, and
  loop points are kept unrounded, so nothing drifts. The grid is Lua's; SC
  knows only the beat, for the click.
- **The click is a function of the position**, not a row of triggers: right
  after a jump, round a loop, at any speed and backwards. It runs after the
  record synth, and so is in no take. Counting in is timed in the record synth,
  through the same gate as starting on a signal, so it is exact to a block.
- **Punching on the grid** is decided in the record synth, which sees the
  position in every sample; what Lua and sclang know of it is up to 1/15 s
  old. A line is a change of the position divided by the grid, so a loop's end
  is one too, at any speed and backwards. A take opens at the line and closes
  ahead of it, so that its fade is over there. SC reports both ends to within a
  block, and Lua puts them on the line.
- **Takes add by default**: a take never destroys, and a loop builds up.
- **Speed and reverse** have synth versions of their own (`...Vari`), used
  when the speed is not 1. At normal speed positions stay whole, and playing,
  recording and printing in place stay sample exact and cheap. Changing speed
  in mid-play swaps the synth, which takes the position over from the old one's
  bus; the way back to normal waits for the next play.
- **A position in two parts.** From 2^23 samples on a 32 bit float has no room
  for a fraction, so whole part and fraction are counted apart (`transport`)
  and go over the bus apart. A tone at 0.7 times the speed is as clean 5:40
  into a tape as at its start.
- **Recording at any speed** (`write`): in each sample the tape passes no, one
  or two places, and each gets the signal interpolated to that moment. Places
  are written a block late, as a slow play head still reads around the place
  that has just been passed. The filter against aliasing on a slow tape is
  late by one place at any speed, which is taken back.
- **Changing the speed during a take** from normal swaps both synths, as only the
  `...Vari` ones can change it. The record synths' fades add up to one, and a take
  that is to end at a line hands that over too. The direction stays: Lua
  draws a take in one direction, so a turn is held back until the take has ended.
  The filters of a slow tape move what is written by one place, so they are in or
  out for the whole life of a record synth: a take whose speed changes goes on in
  one that has them, at any speed.
- **A control that is compared with a position must change in one step**
  (`steady`). In audio-rate maths a control is spread over a block when it
  changes, so a new grid size sweeps over the tape and crosses the position on
  its way.
- **Takes are parts of a lane, not of the sound.** Split and join only change
  the list of parts. A take joins what it overlaps, but not what it only touches.
- **Slide is one edit** (copy, silence, put), so one undo takes it back. While K1
  is held only the picture moves, as each edit writes the track to disk.
- **Merging is done in sclang**, by way of files: the server can add buffers up
  only by playing them, which takes as long as they are.
- **The loop moved by its own length** starts a play synth at the old one's place.
  Its Phasor wraps that into the new loop: the same place within it, to the sample.
- **Saving the mix** (`mixdown`) is done in real time, as the effects are in it. The
  synth that writes sits after the direct tracks and ahead of the click. A loop is
  recorded for two rounds and the second one cut out of the file by the samples at
  which the position jumped back: DiskOut itself starts and stops on blocks. A
  jump, a change of speed or a stop would spoil the file, so Lua holds the first
  two back and a stop calls it off. The file is 32 bit float, which cannot clip.
- **The tape is heard when moved by hand** (`scrub`), by a synth of its own that
  hurries after the place E2 asks for: its speed is the distance left over 0.15 s,
  so single clicks run into one movement. It frees itself once it rests. Only a
  stopped tape does this; a playing one jumps, as before.
- **In editing E3 goes round the tracks to the right**, after a rest of 0.4 s, so
  that a quick turn through the tracks does not run on.
- **Chop and break act on what is read, not on the position**, which runs on. So
  the click, a take and the grid do not notice, and the tape is in time
  afterwards. Chop lets go at the end of a piece, where the jump is in a dip.
- **Input level**: the direct synth, which always runs, also meters the main
  bus just before the direct tracks join: exactly what a take would hold.
- **K3 is record, except on the tape's name**, where it opens the menu. The
  cursor leaves the name whenever the menu closes, and an icon on each side of
  the reels always shows what K2 and K3 do: a K3 that opened the menu again was taken for a take
  that recorded nothing.
- **Erase and rename** go through SC's job queue, as the files are SC's.
  Erase counts as a take, so undo covers it.
- **Reports**: SC sends `/fx/tape/<event>` to matron (position and levels at
  15 Hz, playing, recording, busy, undo, ready, note), received through the
  meters' `osc.event` handler. The page and the MIDI params show what SC
  says, not what was asked.

## Presets

Files are `"id": value` lines, like a PSET.

| What | Where |
|---|---|
| user presets of a unit | `dust/data/fx/presets/<unit>/<name>.fxp` |
| factory presets | `<plugin>/presets/<unit>/<name>.fxp`, read-only; a user preset of the same name wins |
| rack scenes | `dust/data/fx/scenes/<name>.fxs` |

- A unit preset holds the unit's own params and its dry/wet, not its slot.
- A scene holds every fx param: slots, positions, sends and all unit values.
  Loading a scene removes units it does not mention.
- The **fx scenes** params group (id `fx_presets`) has load, save, save as...,
  save as default and delete for scenes, and the same for presets with an
  effect selector. One
  shared group is used because v1 plugin groups have a fixed size.
- The preset and scene named `default` are applied when a script starts.
  Precedence: the live rack (persist on) or the fx values in the PSET the
  script read (persist off) > the rack the script requested > default scene > each unit's default
  preset > built-in defaults.
  Defaults are not re-applied when a unit is placed, so moving a unit never
  discards edits.

## Softcut

Softcut is a JACK client of its own; crone mixes it in after SuperCollider.
To get it into the rack its two outputs are disconnected from `crone:input_3/4`
and connected to `SuperCollider:in_3/4`, where a second `fxInput` synth adds
them to the main bus. The param is `fx_softcut` (to output / through rack) in
the fx input group.

- **The server needs four inputs.** `FxRack.initClass` raises
  `numInputBusChannels` to 4. Crone boots the server from a `StartUp`
  function, and those run after every `initClass`, so the option is set in
  time. The extra inputs are unconnected until the param asks for them.
- **Core puts the routes back.** `Script.clear` calls `audio.routing_default`
  whenever a route was changed through `audio.port_connect`, and then runs the
  `audio_post_restore_default_routing` hook, where the mod patches softcut in
  again. With persist off the routes are returned to default at cleanup
  instead.
- **Older norns.** Everything on the Lua side is behind
  `Core.softcut_available()`, which is false when `audio.port_connect` is
  nil: no `fx_softcut` param, no softcut choice for the sidechain, no hook,
  and `set_softcut` returns at once. The SC side is the same on every
  version; its softcut synth just reads two silent inputs. If the
  `SuperCollider:in_3` port is missing the routes are left alone.

### What softcut records

Crone feeds SuperCollider's output to softcut's input at the
engine-to-softcut level (`audio.level_eng_cut`; the LEVELS param
`cut_input_eng`, 0 dB by default, and many scripts set it to 1). With softcut
in the rack that output contains softcut, so softcut would record itself: in
awake the delay's feedback would exceed 1. Once softcut is on the main bus
it cannot be taken out again, and crone has no softcut-free input other than
the softcut return, so the path is replaced:

- While softcut is in the rack, crone's engine-to-softcut level is held at 0.
- An `fxTap` at the head of the rack group, before the audio inputs and
  softcut join, copies the main bus (the engine alone) to the server's
  outputs 3 and 4 at the level that was asked of crone. Those are connected
  to `softcut:input_1/2`, next to crone's feed, which still carries the adc
  and tape.

So softcut records the engine at the level the script or the user wants,
dry: effects are applied once, when softcut plays through the rack.

Core has no getter for the level. `Core.wrap_eng_cut` replaces
`audio.level_eng_cut` with a function that remembers the value and passes it
to crone or, while softcut is in the rack, to the feed (`/fx/cutfeed`). Every
caller goes through that function: scripts, and the LEVELS param's action.
This is a run-time override of a core function, beyond the param and mod
contracts; the user agreed to it for this purpose (2026-11-15). It is only
installed where softcut routing is available. Until something sets the
level, the saved `norns.state.mix.cut_input_eng` is taken. Switching back to
"to output" hands the remembered level to crone.

"Through rack" is refused unless the wrap is in place and both
`SuperCollider:in_3` and `SuperCollider:out_3` exist: without the feed the
loop would be open. `FxRack.initClass` raises `numOutputBusChannels` to 4 as
well, which moves the hardware input buses from 2, 3 to 4, 5.

### Crone's softcut controls

Crone scales its softcut input (`crone:input_3/4`) by the softcut fader
(`audio.level_cut`, LEVELS "softcut") and takes the reverb send, the
multitape "softcut" source and the softcut meter from that same scaled
signal. Through the rack that input is empty, which was measured on a device
(update 260819) from crone's meters: the fader changed nothing, the softcut
meter read zero and softcut showed on the engine meter.

- **The fader** is wrapped like `level_eng_cut`: `Core.wrap_cut` remembers
  the value, always passes it to crone (whose input is empty while softcut is
  in the rack, and which then has the right level when softcut goes back)
  and, while softcut is in the rack, sends it as the softcut input's level
  (`/fx/softcut`). Until something sets it, `norns.state.mix.cut` is taken.
  Softcut is then scaled by crone's engine level as well.
- **The reverb send** (`rev_cut_input`) cannot be carried over: crone's
  reverb only takes its own inputs, and inside the rack softcut is already
  mixed with the engine. It is left alone rather than hidden: it is a core
  param, and hiding it would mean editing the script's paramset at every
  script start and restoring it. The README says it does nothing then.

## Sidechain, modulation and tempo

Two buses exist for effects to read; nothing in the rack uses them itself.

- **Key bus** (audio, stereo): `fxKey` copies one source to it, chosen by
  `fx_key_source`: off, the rack's input (the main bus after the sources),
  the audio inputs alone, the output of a send's chain (through `InFeedback`,
  so one block late), or softcut. `fx_key_gain` scales it.
- **Control bus**, six channels: the key signal's envelope, the tempo in bpm,
  and four modulation values (`fx_mod_1..4`, plain 0..1 params, so they can be
  MIDI-mapped, saved in racks and set by a script).

A unit reads them with `FxRack.key`, `.env`, `.mod(n)`, `.tempo` and `.beat`
inside its function. These are `In` UGens on bus numbers that arrive as the
controls `fx_key` and `fx_ctl` of every native unit's synth, so a def does
not depend on when the buses were allocated. v1 plugins do not get them.

Tempo: `/fx/tempo` is sent at every `/fx/ensure` and by a clock coroutine
that compares `clock.get_tempo()` twice a second, which covers every clock
source. `clock.tempo_change_handler` is not used: it is one slot that belongs
to the script. Core cancels all clocks when a script ends, after the cleanup
hook, so the coroutine is started again at each script start and the tempo
is not followed while no script is loaded.

## Single-file plugins

sclang compiles every `.sc` file under `dust`, mod or not, so an effect can be
one file with no Lua. `FxUnit.register` takes `specs` (control name ->
`ControlSpec` or anything `asSpec` accepts), `title` and `instances` in its
options; the specs are also the SynthDef's metadata. A control without a
given spec uses the global spec of its name if there is one, else it gets no
param. The default is the function argument's.

The Lua side cannot ask SC for this: `osc.event` belongs to the script. So
sclang writes `dust/data/fx/units.lua` when it starts (and when a unit is
registered later): a Lua table of every native unit, its title, instances
and spec'd params. `Core.load_units_file` reads it at start-up, before every
script and when the rack page opens, and registers the units no mod has
registered (`unit.auto`). A Lua registration of the same name wins, so a
plugin with a `mod.lua` is unchanged. The file is loaded with an empty
environment.

## Multiple instances

A second instance is a unit of its own, named `<name>_2` (up to `_4`), with
its own params (`fx_<name>_2_<id>`), slot, position, dry/wet and bypass, so
PSETs, racks and MIDI maps need nothing new. `unit.base` names the original.

- How many: `Core.settings.instances[name]` (the "copies" row of an opened
  effect on the rack page) > the plugin's `instances` > 1. v1 plugins always
  have one: their SC object holds a single synth.
- Lua makes the copies in `Core.apply_instances`. SC makes its copy when a
  name is first used: `FxUnit.find(\name_2)` clones `\name`, sharing the
  SynthDef. A real unit of that name wins on both sides.
- A new copy is in the model at once and can be placed from the rack page;
  its params are added at the next script start, like everything else.
- Copies share the base's presets: the directory and the ids in the file are
  the base's, translated by position in `param_ids`.

## Script API

`fx.request(spec)` (`lib/fx.lua`), called from a script's `init`, is kept
until the fx params exist and applied in `Core.restore`. The spec lists
effects per chain, with values, or names a scene. Precedence is in
"Presets" above: with persist off the PSET's fx values win, and with it on a
kept rack does, unless the spec says `replace` or the rack is empty. After `init` it is applied at
once. It returns false when the mod is installed but not enabled.

## Testing

- `test/click_test.scd`: boots scsynth, feeds a sine through the insert chain,
  performs place / swap / move / bypass / remove, records the output and fails
  on any sample-to-sample step above a threshold. It also checks the audio
  input, that a feedback send keeps ringing after the source stops, that
  a loop with gain 4 stays bounded, the meter readings, softcut's input, a
  ducker on the sidechain, the mod and tempo buses, two instances of one
  unit, the units file, and the file player: playing, a stop before the cue
  is read, looping from near the end, a jump.
- `test/run.lua`: runs the Lua core against the real norns `paramset` with
  stubbed OSC, covering the rack model, v1 API, PSET write/read, persist,
  the rack page's controls, softcut routing with and without
  `audio.port_connect`, the units file, instances, script requests and the
  fx script's pages, player and saved state.
