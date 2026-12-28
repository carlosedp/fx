# Working on fx

Handoff notes for whoever picks this up next, human or agent.

**Keep this file current.** Before ending a session that changed the code,
update "Where things stand" and "Next" below, and add anything to "Things
that will bite you" that cost you time. Remove entries that are no longer
true. Design decisions and their reasons belong in `docs/DESIGN.md`, user-facing
behaviour in `README.md`; this file is only what you need to resume work.

## What this is

A norns mod: a rack of SuperCollider effects (serial inserts and two send
chains) that works with any script. This is v2, a rewrite; it is on `main`.
Branches: `fx-script` is PR 3 to vehka's `v2`; `tape` holds only the tape, on
top of `fx-script`, and becomes the next PR. Tape work is committed on `tape`
and merged into `main`, never the other way: `main` has commits that are not
for vehka. This repo is `glassgarden/fx` on GitHub. The URL in the README, the
manual's install line and the header of `fx.lua` is `glassgarden/fx` on `main`
and `vehka/fx` on `fx-script` and `tape`; keep it so when merging.
It targets norns 3.x and replaces v1 in `dust/code/fx`. On older versions
(no `audio.port_connect`) only softcut routing is skipped; keep it that way.

Read `docs/DESIGN.md` first. It has the signal model, the node tree, the Lua
model and the precedence rules for restoring values.

## Where things stand

The plan in the design is implemented. Lua test and click test cover all of
it; on hardware it has been checked to different depths:

1. SC core: in-place chains, wrapper with fades/tails/NaN guard, bundled graph
   changes, v1 plugin compatibility (`lib/FxRack.sc`, `FxUnit.sc`, `FxLegacy.sc`).
   Checked on hardware.
2. Lua core: registry, rack model, params, PSET restore, persist across
   scripts, settings page (`lib/core.lua`, `fx.lua`, `mod.lua`). Checked on
   hardware, except start-up restore from a script's own PSET (persist off).
3. Presets: per-effect presets, rack scenes, defaults (`lib/presets.lua`).
4. Menu UX: rack rows and effect slot rows are scroll-with-E3, apply-with-K3
   (`lib/chooser.lua`).
5. Routing: audio inputs as a source (`fx_input_*`), send-to-send
   (`fx_send_a_to_b`, `fx_send_b_to_a`), feedback routing through the send
   inlets (`FxSend`, `\fxInlet`). Checked on hardware, by ear as well: node
   tree, CPU (about 17% under awake with two v1 effects), xruns.
6. Rack page (`lib/page.lua`): slots, order, bypass, dry/wet, meters, CPU,
   settings rows; K1 + K3 opens a row (an effect's params, a send's or the
   input's routing); rows for input and send levels and for loading and
   saving racks. Driven over the REPL and checked by screenshot on hardware;
   the opened-row view and the "save scene..." name entry only partly.
7. Step 6: softcut as a source, sidechain and modulation buses, tempo,
   single-file plugins through `dust/data/fx/units.lua`, multiple instances
   ("copies"), `fx.request`. See the sections of those names in the design.
   The README has a signal graph of the whole rack; keep it in step with
   routing changes.

   On hardware: start-up (four server inputs, `units.lua` written before the
   mods' start-up hook, v1 plugins register), `fx_softcut` repatching and
   restoring after a script change, tempo reaching `FxRack.bpm`. Softcut's
   dry feed was measured with awake (softcut delay at feedback 0.75,
   engine-to-softcut 1, output muted, levels read from control buses): with a
   steady 0.1 tone the feed carried 0.097 and softcut settled at 0.109; with
   crone's own engine-to-softcut path reopened by hand the noise floor grew
   twentyfold in 9 s, which is the loop the feed replaces. Crone's softcut
   controls through the rack were measured from crone's meters: see "Crone's
   softcut controls" in the design. The softcut fader wrap (`Core.wrap_cut`)
   is Lua-tested only.

8. Param layout (`Core.organize_params`, `Core.track_hooks`): every effect is
   one group, sorted by name, after the rack's groups; see "Param layout" in
   the design. Lua-tested, and run offline against the 18 v1 plugins of one
   device (bitcrusher, comb, delay, delayyy, distortion, dverb, filter,
   grains, koro, llll, miUGens, pete, reflex, rele, resonator, shimmer,
   spring, tanh): all land in groups of their own. Not yet seen on hardware.

v1 plugins that add params from `script_pre_init` (fx_comb,
fixed-filter-banking-crisis) were checked with both real plugins on desktop
norns: params added once, values kept over a script reload. The user has also
tried fixed-filter-banking-crisis there and reports that it works. Not yet on
a device.

Not verified on hardware: softcut through the rack by ear and whether
repatching clicks; the sidechain, mod buses and copies (they need a native
unit); a unit from the units file; `fx.request`; the rack page with the
physical keys and encoders, above all the K1-hold gestures and the meters in
motion.

   Fine adjustment on the rack page is K1 + E3 (see "Rack page" in the design).
   Lua-tested, not yet on hardware.

9. Who owns the rack (branch `scenes-own-the-rack`): with "keep rack" on,
   PSETs neither hold nor change fx values, with it off they do; see
   "Restoring values" in the design. Saved racks are called scenes everywhere.
   Lua-tested, not yet on hardware.

10. The fx script (`fx.lua`, `lib/host/`, engine `FxPlayer`): the rack as a
    mixing console for the audio inputs or a sound file. MIX, RACK and FILE
    pages. Saved state: the script's params in `dust/data/fx/last.pset`, the
    rack in `dust/data/fx/last.fxs`, loaded with keep rack on when no rack
    is live (see "The fx script" in the design). Its RACK page is an
    instance of the rack page (`Page.new`), and the meters are a shared
    module (`lib/meter.lua`).

11. The tape, all four stages (branch `tape`; `lib/FxTape.sc`,
    `lib/host/tape.lua`, `tape_view.lua`, TAPE and TRACKS pages): four tracks, direct and rack returns,
    replace and add, undo, tapes on disk. See "The tape" in the design. The
    tape test passes locally and on a Pi 3B, and the script was driven there
    over the REPL (3 min tape: 130 MB, saved in 0.5 s, CPU +1 point, no
    xruns). Stage 2 (deck, lanes, loop points,
    TRACKS, tape menu, erase, rename) was driven there too. Not yet judged by
    ear, nor K1 gestures and held K2 tried by hand.

## Next

The four agreed stages of the tape are done; what is open is in the list below.
The machines run on a Pi 3B without xruns: a tape machine costs about 4 points
of CPU on playback and 6.5 with recording on top of a clean tape, the minidisc
about 2 and 3, any speed but normal about 4 and 8. The values in `lib/host/machines.lua` were chosen on paper and
have not been judged by ear.

What is left is hardware. Check the items above on a device (`test/run.lua`
uses `page.select(label)`; on the device it is
`_menu.m["fx"].select("send a")` and so on) and ask the user how the page
feels in the hand. No effect that uses the sidechain, mod or tempo buses
exists outside the click test; one is needed to hear them.

Smaller open items:

- Tapes recorded before 2026-12-25 can show a take reaching to the end of the
  tape, when it began away from 0 with the tape stopped: the lanes were drawn
  from a false first position. The audio is right; only `spans` is not.
- The user wants the tape's workflow as near to the OP-1's as it can be.
  `docs/TAPE_CONTROLS.md` sets the two side by side; keep it in step with the keys.
  Slide, split, join, lift all, merge drop, moving the loop, chop, break, saving the
  mix as a file and speed
  changes during a take were added on 2026-12-25 and run on
  a Pi 3B on 2026-12-26, driven over the REPL with the output muted: no xruns; CPU
  16% stopped, 1.3 points more than before on playback (chop); 40 s of all tracks
  merged in 1.4 s; a mix of 14 s complete and without clicks. On 2026-12-28 every
  tape button was pressed there with CC messages through norns' own handler, and a
  mix of 3 minutes from a 5:49 tape was whole: no clicks, no xruns. Not yet judged by
  ear or hand, nor tried with a real controller. The same goes for the scrub on E2 (its
  smoothing is the 0.15 s and 0.05 s in `fxTapeScrub`).
- The user finds clipped wording hard to read: user docs are in full, plain
  sentences, with terms explained before they are used.
- Crone's REVERB "input softcut" does nothing while softcut is in the rack
  (documented, not hidden; see the design).
- Scenes saved before step 4 do not mention the input and send-to-send
  params, and those from before step 6 not the softcut, sidechain and mod
  params, so loading one leaves those as they are.
- The tempo is not followed while no script is loaded.
- Spec'd params are controls only: no options or switches without Lua.
- A copy removed while a script runs leaves its params in the menu until the
  next script; they do nothing.
- The sidechain source switches without a fade.
- Rack page ideas not done: moving an effect between chains with K1 + E2,
  clipping hold on the meters, per-effect presets on the page, K1 + K2 (free).
- The menu page's param rows need a running script; the fx script is the
  way to have one that does nothing else.
- The fx script's player has no speed or pitch control and no waveform; the
  position is estimated in Lua, not read from SC.
- If matron restarts on its own while the page is open, SC keeps sending
  meter messages until the page is opened and closed again.
- Params a v1 plugin sets up without the helper API (e.g. `fx_resonator`'s
  note and model) are not in presets or the live state.
- Factory preset lookup fails if a plugin writes `return fx.register{...}` as
  a tail call; `plugin_dir` can be passed explicitly.

## Testing

```
lua5.3 test/run.lua [path/to/norns/lua]   # Lua core against the real paramset
test/run_sc.sh [click_test|tape_test|tape_edit_test]   # audio tests, local scsynth; all by default
```

All must pass before committing. `tape_edit_test` has a server of its own and can
run next to one of the others. `run.lua` defaults to `~/git/norns/lua`.
It needs Lua 5.3 exactly: norns' `util` calls `math.pow`, which 5.4 and 5.5
no longer have (`make generic` of the 5.3.6 source works where no package
exists). `run_sc.sh` needs sclang, scsynth and JACK (pipewire-jack works); it
does not connect to the speakers. Without
`pw-jack` it uses plain scsynth, for which `jackd -r -d dummy` is enough, also
under WSL. WSL drops loopback UDP packets above about 1470 bytes, so the
runner sends defs through files; anything else large sent to scsynth is lost.

### On the device

Ask the user which device to use and its address. SSH as `we`.

```
rsync -a --delete --exclude .git ./ we@<ip>:dust/code/fx/
test/repl.py --host <ip> '_norns.reset()'                      # restart matron + sclang
test/repl.py --host <ip> --wait 14 'norns.script.load("code/awake/awake.lua")'
test/repl.py --host <ip> 'print(require("fx/lib/core").rack.insert[1])'
test/repl.py --host <ip> --sc 'Crone.server.queryAllNodes;'
ssh we@<ip> 'journalctl -u norns-main -n 80 --no-pager'        # also norns-sclang, norns-jack
```

- A restart is needed after any change: `.sc` classes are compiled at boot,
  and the Lua modules are cached by `require` and shared with the plugin mods.
- Menus can be driven with `_menu.set_page("PARAMS")`, `_menu.set_mode(true)`,
  `_menu.enc(n, d)`, `_menu.key(n, z)`, and captured with
  `_norns.screen_export_screenshot("/tmp/x.png")`. The rack page is
  `_menu.set_page("fx")`; call `_menu.m["fx"].key(n, z)` and `.enc(n, d)`
  directly, since K1 does not go through `_menu.key`.
- A known signal for the meters, from the sclang REPL:
  `~t = { Out.ar(0, SinOsc.ar(330, 0, 0.1) ! 2) }.play(target: Crone.context.xg);`
  then `~t.free;`.
- For multi-line code, copy a file to `/tmp` and `dofile` / `.load` it.
- The tape test can run there too: drop its lines marked `local`
  (`grep -v '// local'`), mute with `audio.level_dac(0)`, load it.
- The click test can run inside the device's sclang: take
  `test/click_test.scd`, remove the server boot/quit/exit lines, and load it.
  It plays a test tone on the outputs; free `testSrc` and any `testHard`
  node afterwards.
- Tell the user before restarting or making sound on their device. Leave
  the rack empty and the fx params neutral when done, above all the send
  levels of any feedback patch.
- `repl.py` needs `websocket-client`: `python3 -m venv <dir outside the repo>`
  and `pip install websocket-client`, then run it with that venv's python.
- Before installing over v1 on a device, back up its `dust/code/fx` and
  mod list outside the SC search paths (`~`, not under `dust/`).
- A silent way to measure crone's mixer: wrap `_norns.vu` (it gets input,
  output, engine, monitor, softcut and tape peaks, 0 to 64) and mute the
  output; the meters read before the output level. Put `_norns.vu` back.

## Conventions

- Commit messages: no AI attribution or tool-specific trailers.
- Commit when a step is done and tested; do not push unless asked.
- The user wants norns core left unpatched: use the param and mod contracts.

## Things that will bite you

- **Two definitions of `FxBase`/`FxSetup` stop sclang compiling**, which means
  no audio at all. Never leave a second copy of fx, or a `.sc` test class,
  under `dust/`. The test plugin is `test/FxTestLegacy.sc.txt` for this reason.
- **v1 plugins are not uniform.** Some add their own params from
  `script_pre_init` (fx_comb, fixed-filter-banking-crisis), some from
  `script_post_init`, some use separators instead of groups, some send OSC to
  their own `<subpath>/set`, and `fx_resonator` overrides `listenOSC` and
  touches `syn` directly. `add_slot` must add exactly two params or v1 group
  sizes break. Check a change against the plugins on the device, not only
  the test plugin. `Core.organize_params` reshapes all of them into one group
  per effect (see "Param layout" in the design); a plugin that adds params
  from a hook other than `script_pre_init`/`script_post_init`, or outside a
  hook, is not tracked and stays where it put them.
- **Engines written against v1 internals may ask for `FxSetup.insertInput`**
  (a modified Sines does). Keep that compatibility getter returning nil: such
  an engine then disables its old extra insert feed. Returning the main bus
  instead would double its dry signal.
- **Params added with the helpers are inert until `Core.active`** (see
  "Restoring values" in the design), so a value set inside a v1 `add_params`
  reaches SC only through the bang in `Core.restore`.
- **Param actions only fire on change.** Anything restored from a PSET must
  give the same result whatever the line order and whatever was loaded
  before; that is why slot/position params move occupants instead of
  dropping them, while rack rows (applied by hand) replace.
- **norns applies whatever a PSET holds, `save` flag or not.** Keeping the
  rack out of PSETs takes both the flag (`Core.sync_save`) and the
  `params.read` override, which stays in place until cleanup. Change the
  setting with `Core.set_persist`, not by writing `Core.settings.persist`.
- **The stock params menu applies option params on every encoder step.** Use
  `Chooser` for anything that loads or moves an effect.
- **Rack row option lists depend on what is installed**, so rack rows are
  never saved; the per-unit slot and position are.
- **A send's chain is fed through `InFeedback` from `inBus`**, not from the
  tap directly. Anything new that feeds a send writes to `inBus`; only
  cooperating engines write to the chain bus.
- **A PSET with a post tap and a pre return was a plain post return before
  step 4** and is now a feedback loop.
- **Pre tap with pre return is not a loop**: the return lands after the tap
  point. Feedback needs a post tap with a pre return, or both send-to-send
  levels with an effect on each send.
- **A long K1 press reaches a menu page late.** `_menu.alt` is true from the
  moment K1 goes down, `key(1, 1)` arrives after the long-press timer, and a
  short press never arrives: it leaves the menu. The page reads `_menu.alt`.
- **The node tree dump does not list the children of a paused group**, so a
  bypassed v1 unit looks like an empty group. Its synths are still there.
- **A restart can take two minutes** when some process holds up the stop of
  `norns-main` until systemd kills it after 90 s. Poll the REPL until it
  answers instead of sleeping a fixed time.
- **A Phasor stands at its lower bound until `go`**, so nothing in the play
  synth may act on the position in its first block: a report or an end check
  there takes the tape to be at 0.
- **A changed control is a ramp in audio-rate maths**, one block long. Use
  `FxTape.steady` before `floor` or a comparison.
- **norns maps no trigger params to MIDI**, only CCs onto `add_binary` with
  behaviour "trigger", whose action gets a 1: wrap functions that take an
  argument. An option mapped to a button falls back when the button is let go.
  New actions of the tape go in `BUTTONS` in `lib/host/tape.lua`.
- **`clock.resume` "thread expected" in the log is norns' own and harmless**: a
  script's clocks are cancelled while wake-ups for them are already queued. Seen
  when a script is cleared or norns restarts.
- **A Sweep counts from the start of the synth**, not from its first trigger.
- **The test tape is 2 s long**: what takes longer does not show there. A mix that
  stopped after 10 s passed every test. Try long things on the device.
- **Constants fold to booleans in SynthDefs**: `1 >= 0` is `true`, not a UGen,
  and cannot be multiplied.
- **An engine can put nodes after the rack.** Sines adds its output stage
  with `addToTail` and no target, which lands in the root group behind the
  rack. `/fx/tail` at `script_post_init` moves the rack to the tail; if a
  script is not processed, look at the node order first. The click test
  covers the fix; it has not run on hardware yet.
- **A classvar getter and a class method of the same name do not compile**
  (`classvar <tempo` with `*tempo`), and that is the no-audio failure above.
- **FxRack raises the server's inputs and outputs to 4 each, for every
  script.** Hardware inputs are then buses 4 to 7 and private buses start at
  8; an engine with hard-coded bus numbers would notice. None of 311 `.sc`
  files in a script archive has any.
- **`audio.level_eng_cut` and `audio.level_cut` are wrapped by the mod** (see
  "What softcut records" and "Crone's softcut controls" in the design). With
  softcut in the rack, crone's real engine-to-softcut level is 0 and must
  stay 0: never call `Core.eng_cut_original` with anything else then.
- **`audio.port_connect` marks the routing as altered**, so core resets every
  route at the next script change and calls the restore hook. A route made
  inside that hook does not set the mark again.
- **Do not `clock.cancel` a coroutine id kept across a script change**: core
  has already cancelled it and the id may now be the script's.
- **SC dictionary `put` returns the dictionary**, so
  `x = d[k] ?? { d[k] = v }` does not give you `v`.
- **Mod load order is not alphabetical**, and `system_post_startup` can run
  before sclang listens; `/fx/ensure` is sent again at every `script_pre_init`.
- **`lib/engine/` is excluded from `run_sc.sh`**: an engine subclasses norns'
  `CroneEngine`, which a plain sclang does not have. Keep engine classes
  there and their logic in a class of its own in `lib/` (as `FxPlayer`).
- **norns frees the engine before the script's `cleanup` runs**: no engine
  commands in cleanup.
- **The fx script shares `dust/data/fx/` with the mod** (its
  `norns.state.data`): its PSETs and `last.pset` sit next to settings,
  presets and scenes.
- **fileselect in play mode puts the script's `redraw` back.** It sets
  `redraw = norns.none`, then calls `norns.menu.init()`, which restores
  `norns.script.redraw`: a script drawing on a timer paints over the file
  list. The fx script checks `Player.choosing` in `redraw`. textentry sets
  its no-op after `menu.init` and is not affected.
- **Driving the fx script over the REPL: `enc(1, d)` moves one page per
  call**, whatever `d` is, and K3 on RACK toggles bypass. Check the page
  before sending keys, and do not send input while the user is playing.
- **A slow sclang routine shortens its next waits.** Comparing long arrays on
  a Pi takes seconds, and the routine then catches up. `server.sync` first.
- **A screenshot right after `redraw` can catch half a frame.** Sleep 0.2 s
  before `screen_export_screenshot`.
- **`util.make_dir` does not quote its path**: a name with a space makes two
  directories.
- **Engine commands for the tape go through `FxRack.do`**: the engine can be
  up before the rack is.
- **Closing the last SSH session can break JACK.** logind's `RemoveIPC` (on by
  default) then deletes the semaphores and shared memory of user `we`. What
  runs goes on, but the next `_norns.reset()` leaves norns-main in
  `start-limit-hit`, as nothing can connect to JACK. Keep one session open
  (`ssh -fN -M -S <socket>`) and pass its socket to every ssh, scp and rsync.
  At the end restart norns-jack, norns-sclang and norns-main from a
  `systemd-run --on-active` timer that fires after the logout. `loginctl
  enable-linger we` prevents it; the user's own norns has it since 2026-12-24.
- **What the main bus holds depends on who asks when**: ahead of the rack a
  synth hears sources that have already run in this block, before any effect.
- **Loading a script before the engine list is there hangs it**: the engine
  stays `is_loading` and init never runs. Wait until `#engine.names > 0`.
- **xruns at restart and script load are normal on some devices.** Judge a
  change by the per-minute count in `journalctl -u norns-jack` while idle and
  while exercising the rack.
