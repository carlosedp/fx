# fx

A send and insert effects rack for norns that works with any script. You place
SuperCollider effects in a serial insert chain on the engine output, or in one
of two send chains.

This is v2, written for norns 3.x. It replaces v1 in `dust/code/fx`. Do not
keep both installed. v1 plugins and v1-aware engines continue to work. To route
softcut through the rack, the mod uses the audio routing functions of 3.x. On
a norns without these functions, softcut routing is not available.

User manual: [MANUAL.md](MANUAL.md). Design notes: [docs/DESIGN.md](docs/DESIGN.md).

## Signal flow

The diagram shows everything the rack can route. Names in `[brackets]` are
params. The main bus is SuperCollider's output, where the engine of any script
plays.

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

The diagram has these results:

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
runs after it. The rack mutes an empty send. When you remove an effect, its
tail rings out before the rack frees its node.

## Using it

Enable the mod and its effect plugins under SYSTEM > MODS, then restart. Every
script then has these groups at the end of its params menu:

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

### The fx script

The mod also installs a script, **fx** in SELECT, that makes the rack a mixing
console. Use it to process the norns inputs or a sound file with no other
script. The mod must be enabled. E1 switches between three pages.

**MIX** has a strip for each level in the rack, with the rack's meters:

![MIX: console strips with faders and meters, a file playing](docs/img/fx-mix.png)

| strip | fader (E3) | K2 |
|---|---|---|
| in | the audio inputs into the rack | stereo / mono (mono sums both inputs: one guitar on input 1 reaches both sides) |
| file | the file player | play / stop |
| snd, ret (a, b) | a send's level and its return | where it taps / where it returns: pre or post insert |
| out | the rack's output, which is LEVELS > engine | the dry input monitor on / off |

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
Save them on the device from **fx scenes**, then copy them from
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
