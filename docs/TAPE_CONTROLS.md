# Tape controls: quick sheet

What every key does on the TAPE and TRACKS pages of the fx script today, what
the OP-1 does for the same job, and what could change to bring the two closer.

To change something, write in the **change to** column, or name the row (`T7`,
`M2`). Empty means: leave it.

## TAPE page

| # | norns | does | on the OP-1 field | change to |
| --- | --- | --- | --- | --- |
| T1 | E1 | change page | tape key | |
| T2 | E2 | move along the tape; line to line with a grid | blue encoder | |
| T3 | E3 | choose the track, or a pair | T1 to T4 | |
| T4 | K2 | play / stop | play, stop | |
| T5 | K2, first stop after a take | also goes back to where the take began | stop stays where it is | |
| T6 | K2 held | to the start of the tape | stop + left (original OP-1) | |
| T7 | K3 | record on / off; starts a stopped tape | hold record, press play | |
| T8 | K1 + E1 | speed, through slow into backwards | gray encoder; reverse is sound key 5 | |
| T9 | K1 + E2 | loop start | shift + ochre encoder | |
| T10 | K1 + E3 | loop end | ochre encoder | |
| T11 | K1 + K2 | loop on / off | sound key 3 | |
| T12 | K1 + K3 | undo; again to redo | tape + left, tape + right | |

E3 has a stop at each end of the tracks:

| # | norns | does | on the OP-1 field | change to |
| --- | --- | --- | --- | --- |
| M1 | E3 left of track 1, then K3 | tape menu | shift + tape, the tape browser | |
| M2 | tape menu, `grid...` | grid from a bar to a quarter beat, tempo, count in, click | shift + stop for the grid; arm, then play for the count in | |
| M3 | E3 right of 3+4, then K2 | lift the loop, or the take under the head | lift | |
| M4 | the same, then K3 | drop, and move to its end | drop | |

In the menu E2 moves, K3 chooses, E3 changes a value and K2 closes.

## TRACKS page

| # | norns | does | on the OP-1 field | change to |
| --- | --- | --- | --- | --- |
| R1 | E2 | choose the track | mixer, T1 to T4 | |
| R2 | E3 | level | mixer | |
| R3 | K1 + E3 | pan | mixer | |
| R4 | K2 | where it plays: off, rack, direct | none: always to the mixer | |
| R5 | K3 | mute | mixer | |

Unused so far: K3 held, K1 + K2 or K3 held, K2 and K3 together, and on TRACKS
K1 + E2, K1 + K2 and K1 + K3.

## What the OP-1 has and we do not

| # | OP-1 field | how it could work here |
| --- | --- | --- |
| N1 | slide a take: shift + blue | K1 + E2 at the edit stop. K1 + E2 stays loop start elsewhere |
| N2 | split: scissors | K1 + K2 at the edit stop, where the tape stands |
| N3 | join: shift + split | K1 + K2 again on a split |
| N4 | lift all: shift + lift; merge drop: shift + drop | tape menu, and MIDI |
| N5 | loop in, loop out: one key each, at the head | today in the tape menu; add MIDI |
| N6 | jump to the previous or next line, also while playing | E2 with a grid does it; add MIDI |
| N7 | shift the loop along by its own length (original OP-1: shift + arrows with the loop on) | MIDI |
| N8 | jump to the end of the last take | MIDI |
| N9 | chop, break | MIDI, held |
| N10 | speed changes during a take | ours come after the take |
| N11 | arm, then move the reels by hand | none planned |

Already alike: overdubbing by default, drop again to repeat, count in, punching in on
the grid, reverse, tape styles.

## MIDI

norns has three keys and the OP-1 has one for each job, so a MIDI
controller is the nearest thing to its workflow. Map in PARAMETERS > MAP > tape.
In the CC column are the numbers the OP-1 field itself uses, where it has one.

| job | param | mappable | OP-1 field's CC |
| --- | --- | --- | --- |
| play / stop | `fxh_tape_play` | yes | 105 play, 104 stop |
| record | `fxh_tape_rec` | yes | |
| track to record | `fxh_tape_target` | yes | |
| loop on / off | `fxh_tape_loop` | yes, by value | 88 |
| loop start, loop end | `fxh_tape_loop_start`, `fxh_tape_loop_end` | yes, as a position | |
| speed, reverse | `fxh_tape_speed`, `fxh_tape_reverse` | yes | |
| record mode, take starts | `fxh_tape_mode`, `fxh_tape_start` | yes | |
| grid, takes, count in, click | `fxh_tape_grid`, `_punch`, `_count`, `_click` | yes | |
| click level | `fxh_tape_click_level` | yes | 81 |
| track level, pan | `fxh_tape_level_1` to `_4`, `fxh_tape_pan_1` to `_4` | yes | 7, 10 on channels 1 to 4 |
| track mute | `fxh_tape_mute_1` to `_4` | yes | 9 on channels 1 to 4 |
| where a track plays | `fxh_tape_return_1` to `_4` | yes | |
| back to start | `fxh_tape_rewind` | **not yet** | 84 |
| undo / redo | `fxh_tape_undo` | **not yet** | |
| lift, copy, drop | `fxh_tape_lift`, `_copy`, `_drop` | **not yet** | |
| erase track | `fxh_tape_erase` | **not yet** | |
| loop in, loop out at the head | none | **not yet** | 86, 87 |
| previous, next line | none | **not yet** | 82, 83 |
| end of the last take | none | **not yet** | 85 |

"Not yet": norns maps no params of the trigger type, which the existing ones
are. They have to become buttons first.

A button for play, record or mute should send its value on press and 0 on release:
each value above 0 switches once.

## Suggested order

1. **MIDI for every job**: the "not yet" rows. No gesture changes.
2. **Slide, split and join** at the edit stop (N1 to N3).
3. **Lift all and merge drop** (N4), then **chop and break** (N9).
4. Whatever is written in the "change to" columns.

Two differences look worth keeping: K2 going back to where the take began (T5),
since one press then plays it, and a track's own route into the rack (R4),
which the OP-1 does not have.

---

Sources for the OP-1: teenage engineering's
[OP-1 field guide](https://teenage.engineering/guides/op-1) and its PDF, and the
[original OP-1's tape chapter](https://teenage.engineering/guides/op-1/original/tape-mode).
