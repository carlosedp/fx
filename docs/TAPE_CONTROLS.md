# Tape controls: quick reference

This is a quick guide to the TAPE and TRACKS pages in fx. It shows each norns
control beside the closest OP-1 tape action.

## TAPE page

The first column is the OP-1 action. The second is the fx control. The third is
what happens in fx.

| OP-1 action                                    | fx control                       | What happens in fx                                                                             |
| ---------------------------------------------- | -------------------------------- | ---------------------------------------------------------------------------------------------- |
| press the tape key                             | E1 to TAPE page                  | change page                                                                                    |
| turn the blue encoder                          | E2                               | move along the tape. You hear it if the tape is stopped. With a grid on, it moves line to line |
| select a track with T1 to T4                   | E3                               | choose a track, or a pair                                                                      |
| press play or stop                             | K2                               | play / stop                                                                                    |
| press stop after a take (the tape stays there) | K2                               | the first stop after a take returns to where it began                                          |
| press stop + left (original OP-1)              | hold K2                          | return to the start of the tape                                                                |
| press stop + right (original OP-1)             | hold K2 at the start of the tape | go to the end of the last take                                                                 |
| hold record, then press play                   | K3                               | record on / off. It also starts the tape if it is stopped                                      |
| turn the gray encoder, or press sound key 5    | K1 + E1                          | tape speed. Negative values play in reverse. It also works during a take                       |
| shift + turn the ochre encoder                 | K1 + E2                          | set loop start                                                                                 |
| turn the ochre encoder                         | K1 + E3                          | set loop end                                                                                   |
| press sound key 3                              | K1 + K2                          | toggle loop on / off                                                                           |
| tape + left / tape + right                     | K1 + K3                          | undo the last take. Press again to redo it (1 level of undo)                                   |

In Edit, K1 + E2, K1 + E3 and K1 + K2 do different jobs. See the next section.

### Beyond the tracks: the tape menu and editing

E3 selects more than a track. Turn it through this sequence:

```txt
tape menu < 1 - 2 - 3 - 4 - 1+2 - 3+4 > Edit
```

The middle positions select a track or a pair. There, K2 plays or stops, and K3
starts or stops a take. The two end positions give the keys different jobs:

- **Tape menu:** turn E3 left past track 1 until the tape name is selected.
  K3 opens the menu. K2 still plays or stops.
- **Edit:** turn E3 right past 3+4. K2 lifts and K3 drops the selection. The top line
  shows which track or pair you are editing, for example `edit 2`.

To edit a different track, wait briefly in Edit and keep turning E3 to the right.
It moves through 1, 2, 3, 4, 1+2 and 3+4, then starts again at 1.

To leave Edit, turn E3 to the left. The keys then play and record again.

| OP-1 action                                                   | fx control                                | What happens in fx                                                |
| ------------------------------------------------------------- | ----------------------------------------- | ----------------------------------------------------------------- |
| press shift + tape for the tape browser                       | E3 to the tape menu, then K3              | open the tape menu                                                |
| press lift                                                    | E3 to Edit, then K2                       | lift the loop if it is on, or the take under the head             |
| press drop                                                    | E3 to Edit, then K3                       | drop what was lifted, then move to its end                        |
| press the scissors to split                                   | E3 to Edit, then K1 + K2                  | split the take under the head in two                              |
| press shift + split to join                                   | the same, on a split or between two takes | join the takes on either side                                     |
| shift + turn the blue encoder to slide a take                 | E3 to Edit, then K1 + E2                  | slide the take under the head. It stays there when you release K1 |
| with the loop on, press shift + left or right (original OP-1) | E3 to Edit, then K1 + E3                  | move the loop along by its own length, without losing time        |

In the tape menu, E2 moves between the rows. K3 chooses or applies a row, and E3
changes its value. K2 closes the menu. The menu also has the grid, and the tools
that work on all four tracks:

| OP-1 action                                                    | fx control                           | What happens in fx                                                                             |
| -------------------------------------------------------------- | ------------------------------------ | ---------------------------------------------------------------------------------------------- |
| press shift + stop for the grid. Arm, then play for a count-in | `grid...` in the tape menu           | set the grid (bar to quarter beat), tempo, count-in and click                                  |
| press loop in or loop out to set it at the head                | `loop starts here`, `loop ends here` | set that loop point where the tape is                                                          |
| none found for the tape. The sampler has a threshold           | `take starts`: `on signal`           | K3 waits, and recording starts at the first sound louder than `signal level`                   |
| press shift + lift to lift all tracks                          | `lift all tracks`                    | lift the same piece from all four tracks. K3 in Edit puts it back on all four                  |
| press shift + drop to merge them onto one                      | `merge drop on ...`                  | mix what was lifted onto the chosen track or pair, with the levels and pans on TRACKS          |
| record the tape to an album                                    | `save mix as file`                   | play the tape and save what you hear as a stereo WAV. With the loop on, it saves only the loop |

## TRACKS page

| OP-1 mixer action                            | fx control   | What happens in fx                                                                      |
| -------------------------------------------- | ------------ | --------------------------------------------------------------------------------------- |
| select track with T1 to T4                   | E2           | choose the track                                                                        |
| adjust level                                 | E3           | set level                                                                               |
| adjust pan                                   | K1 + E3      | set pan                                                                                 |
| no equivalent. Tracks always go to the mixer | K2           | choose route: off, rack or direct                                                       |
| mute                                         | K3           | toggle mute                                                                             |
| break                                        | hold K1 + K2 | silence the tape while you hold it. The tape continues to run, so it comes back in time |
| chop                                         | hold K1 + K3 | repeat a short piece while you hold it                                                  |
| no equivalent in the manual                  | K1 + E2      | set the length of that piece, from one beat to an eighth of a beat                      |

Two gestures have no job yet: hold K3, or press K2 and K3 together.

## What the OP-1 has and fx does not

| OP-1 action                                                                 | How it could work in fx                                     |
| --------------------------------------------------------------------------- | ----------------------------------------------------------- |
| press shift + left or right to jump between grid lines, also while playing  | E2 does this with a grid. The MIDI buttons below also do it |
| arm recording, then move the reels by hand                                  | not planned                                                 |
| store mixer settings on memo 1 and 2 and recall them while you hold the key | not planned yet                                             |

Some parts work the same on both. Overdubs add to a track, and another drop
repeats the clip. Both also have count-in, reverse and tape styles.

You can change speed during a take, but not direction. If you reverse the tape
while it records, it turns around when the take ends.

## MIDI

The OP-1 has a key for almost every job, but norns has only three keys. A MIDI
controller is the easiest way to make the workflow feel similar. Every action you can do
to the tape has a param that you can map under PARAMETERS > MAP. The one exception is
managing tapes: you load, make, rename and delete them on the norns itself.

The last column of each table shows the CC number on the OP-1 field, if it has one for
the job.

### Buttons

The buttons are in the group **tape buttons**. A button works from any page.

| button                           | param                                | what it does                                                             | OP-1 field's CC    |
| -------------------------------- | ------------------------------------ | ------------------------------------------------------------------------ | ------------------ |
| play / stop                      | `fxh_tape_play`                      | press to play, press again to stop                                       | 105 play, 104 stop |
| record                           | `fxh_tape_rec`                       | press to start a take, press again to end it                             |                    |
| record to 1, 2, 3, 4, 1+2, 3+4   | `fxh_tape_pick_1` to `_6`            | choose the track or pair                                                 |                    |
| back to start                    | `fxh_tape_rewind`                    | go to the start of the tape                                              | 84                 |
| end of last take                 | `fxh_tape_last`                      | go to the end of the last take                                           | 85                 |
| previous line, next line         | `fxh_tape_prev`, `_next`             | jump along the grid, also while playing. Without a grid, jump one second | 82, 83             |
| forwards / backwards             | `fxh_tape_turn`                      | turn the tape around                                                     |                    |
| loop on / off                    | `fxh_tape_loop_flip`                 | press to turn the loop on, press again to turn it off                    | 88                 |
| loop starts here, loop ends here | `fxh_tape_loop_in`, `_loop_out`      | set that loop point where the tape is                                    | 86, 87             |
| move loop back, move loop on     | `fxh_tape_loop_prev`, `_loop_next`   | move the loop by its own length                                          |                    |
| lift, copy, drop                 | `fxh_tape_lift`, `_copy`, `_drop`    | the same as in Edit and the tape menu                                    |                    |
| lift all tracks, merge drop      | `fxh_tape_lift_all`, `_merge`        | the same as in the tape menu                                             |                    |
| split / join                     | `fxh_tape_split`                     | split the take under the head, or join two                               |                    |
| slide take back, slide take on   | `fxh_tape_slide_prev`, `_slide_next` | move the take under the head one step for each press                     |                    |
| undo / redo                      | `fxh_tape_undo`                      | undo the last thing you did. Press again to redo it                      |                    |
| erase track                      | `fxh_tape_erase`                     | erase the chosen track or pair. Undo brings it back                      |                    |
| save mix as file                 | `fxh_tape_save_mix`                  | save the mix, or the loop if it is on                                    |                    |
| chop, break                      | `fxh_tape_chop`, `_break`            | works for as long as you hold the button                                 |                    |

Set the buttons on your controller to momentary. They should send a value when you press
them, and 0 when you release them. norns can map only controllers (CC), so buttons and
pads that send notes do not work here.

The slide buttons move the take on the screen first. The tape itself changes about half
a second after your last press.

### Knobs and faders

The settings are in the group **tape**. A knob or fader sweeps through all the values.

| setting                      | param                                                | OP-1 field's CC          |
| ---------------------------- | ---------------------------------------------------- | ------------------------ |
| track level, pan             | `fxh_tape_level_1` to `_4`, `fxh_tape_pan_1` to `_4` | 7, 10 on channels 1 to 4 |
| track mute (a button)        | `fxh_tape_mute_1` to `_4`                            | 9 on channels 1 to 4     |
| where a track plays          | `fxh_tape_return_1` to `_4`                          |                          |
| speed                        | `fxh_tape_speed`                                     |                          |
| loop start, loop end         | `fxh_tape_loop_start`, `_loop_end`                   |                          |
| chop size                    | `fxh_tape_chop_size`                                 |                          |
| click level                  | `fxh_tape_click_level`                               | 81                       |
| grid, takes, count in, click | `fxh_tape_grid`, `_punch`, `_count`, `_click`        |                          |
| record mode, take starts     | `fxh_tape_mode`, `_start`                            |                          |
| hear the tape when moving it | `fxh_tape_scrub`                                     |                          |

This group also has loop, reverse and the track to record. Use the buttons above for
those. If you map a button to one of these settings, the setting goes back to its first
value as soon as you release the button.

## Worth knowing

fx does two things differently from the OP-1 on purpose:

- K2 goes back to where the take began, so one more press plays the take.
- You can send each track back through the rack. The OP-1 cannot do this.

---

Sources for the OP-1: teenage engineering's
[OP-1 field guide](https://teenage.engineering/guides/op-1) and its PDF, and the
[original OP-1's tape chapter](https://teenage.engineering/guides/op-1/original/tape-mode).
