# Tape controls: quick reference

This sheet explains what the controls do on the TAPE and TRACKS pages of the
fx script, how they compare with the tape workflow of the OP-1, and what could
bring the two closer.

## TAPE page

The first column shows the OP-1 action, followed by its fx equivalent in the second column. The last
column describes what happens in fx, including differences from the OP-1.

| OP-1 action                                    | fx control                       | What happens in fx                                         |
| ---------------------------------------------- | -------------------------------- | ---------------------------------------------------------- |
| press the tape key                             | E1                               | change page                                                |
| turn the blue encoder                          | E2                               | move along the tape; with a grid, move line to line        |
| select a track with T1 to T4                   | E3                               | choose a track, or a pair                                  |
| press play or stop                             | K2                               | play / stop                                                |
| press stop after a take (the tape stays there) | K2                               | the first stop after a take returns to where it began      |
| press stop + left (original OP-1)              | hold K2                          | return to the start of the tape                            |
| press stop + right (original OP-1)             | hold K2 at the start of the tape | go to the end of the last take                             |
| hold record, then press play                   | K3                               | record on / off; also starts a stopped tape                |
| turn gray encoder; reverse is sound key 5      | K1 + E1                          | set speed, through slow into backwards; also during a take |
| shift + turn the ochre encoder                 | K1 + E2                          | set loop start                                             |
| turn the ochre encoder                         | K1 + E3                          | set loop end                                               |
| press sound key 3                              | K1 + K2                          | toggle loop on / off                                       |
| tape + left / tape + right                     | K1 + K3                          | undo the last take; press again to redo                    |

### Beyond the tracks: the tape menu and editing

E3 does more than choose a track. It moves through this list, one step at a time:

```
tape menu < 1 - 2 - 3 - 4 - 1+2 - 3+4 > edit
```

While a track or a pair is chosen, K2 plays and K3 records. At the two ends of the
list the keys do something else:

- **Tape menu:** turn E3 left past track 1, until the tape's name lights up. K3 now
  opens the menu. K2 still plays.
- **Edit:** turn E3 right past 3+4. K2 now lifts and K3 drops, on the track or pair
  you had chosen before.

Turn E3 back to the tracks to play and record as usual.

| OP-1 action                                                   | fx control                                | What happens in fx                                                  |
| ------------------------------------------------------------- | ----------------------------------------- | ------------------------------------------------------------------- |
| press shift + tape for the tape browser                       | E3 to the tape menu, then K3              | open the tape menu                                                  |
| press lift                                                    | E3 to edit, then K2                       | lift the loop if it is on, or the take under the head               |
| press drop                                                    | E3 to edit, then K3                       | drop what was lifted, then move to its end                          |
| press the scissors to split                                   | E3 to edit, then K1 + K2                  | split the take under the head in two                                |
| press shift + split to join                                   | the same, on a split or between two takes | join the takes on either side                                       |
| shift + turn the blue encoder to slide a take                 | E3 to edit, then K1 + E2                  | slide the take under the head; it stays there when you let go of K1 |
| with the loop on, press shift + left or right (original OP-1) | E3 to edit, then K1 + E3                  | move the loop along by its own length, without losing time          |

Inside the tape menu, E2 moves between rows, K3 chooses, E3 changes a value and K2
closes the menu. The grid is in there too, and so are the edits for all tracks at once:

| OP-1 action                                                    | fx control                           | What happens in fx                                                                    |
| -------------------------------------------------------------- | ------------------------------------ | ------------------------------------------------------------------------------------- |
| press shift + stop for the grid; arm, then play for a count-in | `grid...` in the tape menu           | set the grid (bar to quarter beat), tempo, count-in and click                         |
| press loop in or loop out to set it at the head                | `loop starts here`, `loop ends here` | set that loop point where the tape is                                                 |
| press shift + lift to lift all tracks                          | `lift all tracks`                    | lift the same piece from all four tracks; K3 in edit puts it back on all four         |
| press shift + drop to merge them onto one                      | `merge drop on ...`                  | mix what was lifted onto the chosen track or pair, with the levels and pans on TRACKS |
| record the tape to an album                                    | `save mix as file`                   | play the tape and save what you hear as a stereo WAV; with the loop on, only the loop |

## TRACKS page

| OP-1 mixer action              | fx control   | What happens in fx                                                             |
| ------------------------------ | ------------ | ------------------------------------------------------------------------------ |
| select track with T1 to T4     | E2           | choose the track                                                               |
| adjust level                   | E3           | set level                                                                      |
| adjust pan                     | K1 + E3      | set pan                                                                        |
| no equivalent; always to mixer | K2           | choose route: off, rack or direct                                              |
| mute                           | K3           | toggle mute                                                                    |
| break                          | hold K1 + K2 | silence the tape while you hold it; it keeps running, so it comes back in time |
| chop                           | hold K1 + K3 | repeat a short piece while you hold it                                         |
| no equivalent in the manual    | K1 + E2      | set the length of that piece, from one beat to an eighth of a beat             |

These are still free: holding K3, and pressing K2 and K3 together.

## What the OP-1 has and we don't

| OP-1 action                                                                 | How it could work in fx                                             |
| --------------------------------------------------------------------------- | ------------------------------------------------------------------- |
| press shift + left or right to jump between grid lines, also while playing  | E2 already does this with a grid; MIDI buttons will make it quicker |
| arm recording, then move the reels by hand                                  | not planned                                                         |
| store mixer settings on memo 1 and 2 and recall them while you hold the key | not planned yet                                                     |

Some things already work alike: takes add to what is on the track, dropping again
repeats the clip, and both have count-in, reverse and tape styles.

The speed can change during a take, but the direction can't: if you reverse the tape
while recording, it turns around when the take has ended.

## MIDI

The OP-1 has a key for almost every job and norns only has three, so a MIDI controller
is the best way to get close to its workflow. You can map one in
PARAMETERS > MAP > tape. The last column shows the CC number the OP-1 field uses for
the same job, if it has one.

| job                                                     | param                                                | mappable             | OP-1 field's CC          |
| ------------------------------------------------------- | ---------------------------------------------------- | -------------------- | ------------------------ |
| play / stop                                             | `fxh_tape_play`                                      | yes                  | 105 play, 104 stop       |
| record                                                  | `fxh_tape_rec`                                       | yes                  |                          |
| track to record                                         | `fxh_tape_target`                                    | yes                  |                          |
| loop on / off                                           | `fxh_tape_loop`                                      | yes, by value        | 88                       |
| loop start, loop end                                    | `fxh_tape_loop_start`, `fxh_tape_loop_end`           | yes, as a position   |                          |
| speed, reverse                                          | `fxh_tape_speed`, `fxh_tape_reverse`                 | yes                  |                          |
| record mode, take starts                                | `fxh_tape_mode`, `fxh_tape_start`                    | yes                  |                          |
| grid, takes, count in, click                            | `fxh_tape_grid`, `_punch`, `_count`, `_click`        | yes                  |                          |
| click level                                             | `fxh_tape_click_level`                               | yes                  | 81                       |
| track level, pan                                        | `fxh_tape_level_1` to `_4`, `fxh_tape_pan_1` to `_4` | yes                  | 7, 10 on channels 1 to 4 |
| track mute                                              | `fxh_tape_mute_1` to `_4`                            | yes                  | 9 on channels 1 to 4     |
| where a track plays                                     | `fxh_tape_return_1` to `_4`                          | yes                  |                          |
| chop, break                                             | `fxh_tape_chop`, `fxh_tape_break`                    | yes, hold the button |                          |
| chop size                                               | `fxh_tape_chop_size`                                 | yes                  |                          |
| back to start                                           | `fxh_tape_rewind`                                    | **not yet**          | 84                       |
| undo / redo                                             | `fxh_tape_undo`                                      | **not yet**          |                          |
| lift, copy, drop                                        | `fxh_tape_lift`, `_copy`, `_drop`                    | **not yet**          |                          |
| split / join, lift all, merge drop, move the loop along | none                                                 | **not yet**          |                          |
| erase track                                             | `fxh_tape_erase`                                     | **not yet**          |                          |
| loop in, loop out at the head                           | none                                                 | **not yet**          | 86, 87                   |
| previous, next line                                     | none                                                 | **not yet**          | 82, 83                   |
| end of the last take                                    | none                                                 | **not yet**          | 85                       |

norns can't map the "not yet" rows. Some use a type of param that norns doesn't map,
so we need to turn them into buttons first. The ones marked "none" don't have a param
at all yet.

For play, record and mute, set your MIDI button to send a value when pressed and 0
when released. Every value above 0 switches them once.

## What comes next

Slide, split, join, lift all, merge drop, moving the loop, chop and break are done.
What is left is MIDI: making every "not yet" row mappable. None of the controls above
have to change for that.

Two differences from the OP-1 are worth keeping. K2 goes back to where the take began,
so one more press plays it. And each track can be sent back through the rack, which
the OP-1 can't do.

---

Sources for the OP-1: teenage engineering's
[OP-1 field guide](https://teenage.engineering/guides/op-1) and its PDF, and the
[original OP-1's tape chapter](https://teenage.engineering/guides/op-1/original/tape-mode).
