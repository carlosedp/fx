// A four-track tape for the fx host script. The tape is held in memory, one
// mono buffer per track, and kept on disk as <dir>/1.wav to 4.wav.
//
// Node order, around the rack (see FxRack):
//
//   head   the play synth: each track goes to the main bus, ahead of the
//          rack, or to a private bus that bypasses it
//   (rack)
//   FxRack.postGroup
//          the record synth: takes the main bus as the rack leaves it
//          the direct synth: adds the private bus to the main bus
//          the click, while there is one: heard, but in no take
//
// So a take holds what went through the rack and nothing of the tracks that
// are only listened to. Play and record share one sample position, written to
// a bus by the play synth, and a block runs from head to post: a track played
// through the rack and recorded again, also onto itself, stays aligned.
//
// Files are written after each take: to a new file first, which then replaces
// the old one, and the old one is kept for undo. All disk and buffer work
// goes through one queue shared by every instance, so a tape that is still
// being saved when its script ends is complete before the next one opens it.
FxTape {
	classvar <maxFrames = 16777216;   // whole numbers in a 32 bit float: 5:49
	classvar <seam = 256;   // samples of crossfade on each side of a dropped clip
	classvar jobs, worker;
	var <server, <dir, <bufs, <frames = 0;
	var <levels, <pans, <returns;     // per track; returns: 0 off, 1 rack, 2 direct
	var <loop = 0, <loopStart = 0, <loopEnd = 0;   // in frames
	var <armed, <add = 0;
	var <playing = false, <recording = false, <position = 0;
	var <waiting = false;             // armed: a take starts with the first sound
	var <undoTracks;
	var <colour = \none, tone;       // see defName; tone: control name -> value
	var <clip, <clipFrames = 0, editing = false;   // clip: a buffer per track
	var <>onEvent;                    // function of (event, value ...)
	var <>fade = 0.02, <>punch = 0.01;
	var <>mixTail = 10;               // how long a mix waits for the effects at most, in seconds
	var posBus, directBus, head, directSynth, playSynth, recSynth, recTracks, recSoft = false, scrubSynth;
	var <speed = 1;                   // -2 to 2, never slower than a quarter
	var vari = false;                 // is the play synth one that can change speed?
	var clickSynth, <click = 0, beat = 24000, bar = 4, clickAmp = 0.25;   // beat: in frames
	var chop = 0, chopSize = 6000, cut = 0;   // see chopped; chopSize: in frames
	var takeLine = 0, takeUntil = 0;  // a take that is to end at a line: see punchOutAt
	var <mixing = false, mixSynth, mixBuf, mixPath, mixOver = false, mixLoop;   // see mixdown
	var clipTracks;                   // where the clip came from
	var slot = 0, dirty, responder, mixResponder, inputResponder, startResponder;

	*initClass { jobs = List.new }

	// run f, which may wait, after everything asked for before it
	*job { |f|
		jobs.add(f);
		if(worker.isNil) {
			worker = fork {
				while { jobs.notEmpty } {
					try { jobs.removeAt(0).value } { |err| err.reportError };
				};
				worker = nil;
			};
		};
	}

	*addDefs { |server|
		// each in three versions: clean, and coloured by a tape machine or by a
		// disc recorder (see tone); and each of these for normal speed and for
		// any (vari): at normal speed positions are whole numbers, and what is
		// played and recorded is exact
		[[\none, \tape, \disc], [false, true]].allTuples.do { |version|
		var colour = version[0], vari = version[1];
		SynthDef(this.defName(\fxTapePlay, colour, vari), { |out, direct, pos, start, frames, loop = 0, lo = 0, hi = 1, gate = 1, fade = 0.02,
			wait = 0|
			var env = EnvGen.kr(Env.asr(fade, 1, fade, \sine), gate, doneAction: 2);
			// Phasor begins at its lower bound and an Impulse at time zero is
			// no edge to it, so it is sent to `start` two samples in
			var go = Sweep.ar(0, SampleRate.ir) > 1.5;
			// waiting for a signal, the tape stands still until the record synth
			// has heard it; its word arrives here one block late. This synth must
			// not listen for itself: ahead of the rack it can hear a source that
			// the rack makes quieter or later.
			var run = max(1 - wait, SetResetFF.ar(InFeedback.ar(pos + 1) > 0.5));
			var end = Select.kr(loop, [frames, hi]);
			var move = if(vari) { this.transport(go, run, loop, lo, hi, start) } {
				[Phasor.ar(go, K2A.ar(1) * run, lo * loop, Select.kr(loop, [1e9, hi]), start), 0, 1]
			};
			var ph = move[0], f = move[1], step = move[2];
			// a short dip hides the jump at the loop's ends and the tape's end
			var edge = ((end - ph) / 128).clip(0, 1) * max((1 - loop) * if(vari) { step >= 0 } { 1 }, ((ph - (lo * loop)) / 128).clip(0, 1));
			var heard = this.chopped(ph, go);
			var sig = switch(colour,
				\tape, { this.reproduce(\bufs.ir(0 ! 4), heard[0], f) },
				\disc, { this.decode(\bufs.ir(0 ! 4), heard[0], if(vari) { f }) },
				{ this.read(\bufs.ir(0 ! 4), heard[0], if(vari) { f }) }
			) * heard[1] * (1 - Lag.kr(\cut.kr(0), 0.01));
			var ended = max(A2K.kr(ph) >= end, if(vari) {
				// not before `go` has put it at its start
				(A2K.kr(ph) <= 0) * (A2K.kr(step) < 0) * A2K.kr(go)
			} { 0 }) * (1 - loop);
			sig = sig * edge * env * Slew.ar(run, 300, 300) * Lag.kr(\level.kr(1 ! 4), 0.03);
			ReplaceOut.ar(pos, ph);
			if(vari) { ReplaceOut.ar(pos + 2, [f, step]) };
			this.send(sig, out, direct);
			// no report before the position has jumped to its start
			SendReply.kr((Impulse.kr(15) * A2K.kr(go)) + (HPZ1.kr(ended) > 0) + (HPZ1.kr(gate) < 0), '/fxTape',
				[A2K.kr(ph), ended] ++ A2K.kr(Amplitude.ar(sig, 0.005, 0.3)));
		}).send(server);

		// The tape moved by hand: it hurries after `target`, the faster the further
		// it is, and is heard at the speed that gives. It goes when it has rested.
		if(vari) {
			SynthDef(this.defName(\fxTapeScrub, colour), { |out, direct, start, target, frames, gate = 1|
				var time = Sweep.ar(0, SampleRate.ir), go = time > 1.5;
				var from = LocalIn.kr(1);
				// two blocks until the way back has a place in it
				var rate = ((target - from) / (0.15 * SampleRate.ir)).clip(-64, 64) * (A2K.kr(time) > (ControlDur.ir * SampleRate.ir * 2));
				var speed = Lag.kr(rate, 0.05);
				var move = this.counted(K2A.ar(speed), go, -1e6, 1e9, start), ph = move[0], f = move[1];
				var sig = switch(colour,
					\tape, { this.reproduce(\bufs.ir(0 ! 4), ph, f) },
					\disc, { this.decode(\bufs.ir(0 ! 4), ph, f) },
					{ this.read(\bufs.ir(0 ! 4), ph, f) }
				);
				// silent when it stands, and softer when it rushes
				var loud = Lag.kr((speed.abs * 6).min(1) * speed.abs.max(1).reciprocal.sqrt, 0.01);
				var moves = Line.kr(1, 0, 0.3) + LagUD.kr(speed.abs > 0.005, 0, 0.3) > 0.01;
				LocalOut.kr(A2K.kr(ph));
				sig = sig * loud * Lag.kr(\level.kr(1 ! 4), 0.03) * (ph >= 0) * (ph < frames);
				this.send(sig * EnvGen.kr(Env.asr(0.005, 1, 0.02), gate * moves, doneAction: 2), out, direct);
			}).send(server);
		};

		[1, 2].do { |n|
			SynthDef(this.defName("fxTapeRec" ++ n, colour, vari), { |in, pos, frames, add = 0, gate = 1, fade = 0.01,
				wait = 0, thresh = 0.01, count = 0, unit = 0, online = 0, until = 0, soft = 0|
				var ph = In.ar(pos);
				// Lines of the grid lie `unit` samples apart. With `online` the take
				// begins at the next one, and once `until` is set it ends at the next
				// one, early enough for its fade to be over there. The end of a loop
				// counts as a line.
				var ahead = ((fade * SampleRate.ir) + (ControlDur.ir * SampleRate.ir)) * if(vari) { In.ar(pos + 3) } { 1 };
				// a play synth that starts with this one needs a moment to get to its place
				var placed = Sweep.ar(0, SampleRate.ir) > 8;
				var size = this.steady(unit.max(1));
				var crossed = { |place| (HPZ1.ar((place / size).floor).abs > 0) * (unit > 0) * placed };
				// `until` counts from after a new size: that is no line crossed
				var open = gate * (1 - A2K.kr(SetResetFF.ar(crossed.(ph + ahead) * Delay2.ar(this.steady(until)))));
				var env = EnvGen.ar(Env.asr(fade, 1, fade, \lin), open, doneAction: if(vari) { 0 } { 2 }) * (ph < frames);
				var step = if(vari) { In.ar(pos + 3) } { 1 };
				var sig = In.ar(in, 2);
				// a count in is `count` samples long and ends the wait by itself
				var counted = (count > 0) * (Sweep.ar(0, SampleRate.ir) >= count);
				var run = max(1 - wait, SetResetFF.ar(FxTape.over(sig, thresh).max(counted).max(crossed.(ph) * online)));
				Out.ar(pos + 1, run * wait);
				env = env * Slew.ar(run, 300, 300);
				SendReply.kr(HPZ1.kr(A2K.kr(run)) * wait > 0, '/fxTapeStart', [0, A2K.kr(ph)]);
				// where the take ends, its fade included
				SendReply.kr(HPZ1.kr(open) < 0, '/fxTapeStart', [1, A2K.kr(ph) + (fade * SampleRate.ir * if(vari) { A2K.kr(step) } { 1 })]);
				if(n == 1) { sig = [sig.sum * 0.5] };
				sig = switch(colour, \tape, { this.magnetise(sig) }, \disc, { this.encode(sig) }, { sig });
				if(vari) {
					this.write(\bufs.ir(0 ! n).asArray, sig, ph, In.ar(pos + 2), step, env, Lag.kr(add, 0.02), soft);
					// what is written comes a little late: see write
					EnvGen.kr(Env.asr(0, 1, fade + 0.01), open, doneAction: 2);
				} {
				\bufs.ir(0 ! n).asArray.do { |b, i|
					var old = BufRd.ar(1, b, ph, 0, 1);
					BufWr.ar((old * (1 - (env * (1 - Lag.kr(add, 0.02))))) + (sig[i] * env), b, ph, 0);
				};
				};
			}).send(server);
		};
		};

		// The two seams around a piece of tape that is replaced: from what is on
		// the track into the clip, and back. The clip buffer has a seam's worth
		// of its surroundings on both sides. Past its seam each side writes what
		// belongs there anyway, so it does not matter in which block it ends.
		SynthDef(\fxTapeSeam, { |track, clip, at, size, has = 1|
			var i = Phasor.ar(0, 1, 0, 1e9), n = seam;
			var up = (i / n).clip(0, 1);
			[[at - n, 0, up], [at + size, n + size, 1 - up]].do { |x|
				var old = BufRd.ar(1, track, x[0] + i, 0, 1);
				var new = BufRd.ar(1, clip, x[1] + i, 0, 1) * has;
				BufWr.ar((old * (1 - x[2])) + (new * x[2]), track, x[0] + i, 0);
			};
			FreeSelf.kr(A2K.kr(i) >= n);
		}).send(server);

		// Its sound is worked out from where the tape is, not triggered: so it
		// is right after a jump, at any speed and backwards. Before that, while
		// the tape stands, it counts in by its own clock.
		SynthDef(\fxTapeClick, { |out, pos, on = 0, amp = 0.25, beat = 24000, bar = 4, count = 0, speed = 1, gate = 1|
			var ph = In.ar(pos), step = In.ar(pos + 3), f = In.ar(pos + 2);
			var back = (step < 0) + ((step.abs < 1e-6) * (speed < 0));
			// the bus has no step while the tape runs at normal speed
			var rate = step.abs + (step.abs < 1e-6);
			// a slow tape stays on a place for up to four samples
			var moving = (LagUD.ar(HPZ1.ar(ph).abs > 0, 0, 0.0005) > 0.01) * on;
			var t = Sweep.ar(0, SampleRate.ir), counting = t < count;
			var last = (ph / beat).floor;
			var into = ph - (last * beat) + f;
			var length = beat / speed.abs, number = (t / length).floor;
			var tick = { |since, n|
				var s = since.max(0) / SampleRate.ir;
				SinOsc.ar(0, (2pi * s * Select.ar((n % bar) < 0.5, [K2A.ar(1000), K2A.ar(1600)])).wrap(0, 2pi))
					* (1 - (s / 0.03)).max(0).squared
			};
			var sig = (tick.(t - (number * length), number) * counting)
				+ (tick.(((into * (1 - back)) + ((beat - into) * back)) / rate, last + back) * moving * (1 - counting));
			Out.ar(out, (sig * amp * EnvGen.kr(Env.asr(0.002, 1, 0.005), gate, doneAction: 2)) ! 2);
		}).send(server);

		// What is heard, to disk (mixdown). It says at which samples the tape came
		// round its loop, or that it has reached the end; then it goes on until
		// the effects have died away.
		SynthDef(\fxTapeMix, { |in, pos, buf, lo = 0, hi = 1, loop = 0, back = 0, over = 0, gate = 1, most = 10|
			var sig = In.ar(in, 2), ph = In.ar(pos), t = Sweep.ar(0, SampleRate.ir);
			var placed = t > 8;
			var round = (HPZ1.ar(ph) * (1 - (back * 2)) < -256) * placed * loop;
			var rounds = PulseCount.ar(round);
			var ended = SetResetFF.ar(Select.ar(K2A.ar(back), [ph >= hi, ph <= lo]) * placed * (1 - loop)) + K2A.ar(over) > 0;
			// a Sweep runs from the start: nothing counts before the end
			var since = Sweep.ar(ended) * ended, quiet = DetectSilence.ar(sig.abs.sum + (1 - ended), 0.001, 0.5);
			var done = (since > most) + (ended * quiet) + (rounds > 1.5) + K2A.ar(1 - gate) > 0;
			DiskOut.ar(buf, sig * (1 - ((since / most - 0.8) * 5).clip(0, 1)));
			SendReply.kr(HPZ1.kr(A2K.kr(ended)) > 0, '/fxTapeMix', [0, 0, 0]);
			// a moment later, so that the last block has the second place in it
			SendReply.kr(HPZ1.kr(DelayN.kr(A2K.kr(done), 0.05, 0.05)) > 0, '/fxTapeMix',
				[1, A2K.kr(Latch.ar(t, rounds > 0.5)), A2K.kr(Latch.ar(t, rounds > 1.5))]);
		}).send(server);

		// It also meters what a take would hold, before the direct tracks join:
		// left, right and, for a single track, the mean of both.
		SynthDef(\fxTapeDirect, { |in, out|
			var sig = In.ar(out, 2);
			SendReply.kr(Impulse.kr(15), '/fxTapeInput',
				A2K.kr(Amplitude.ar(sig ++ [sig.sum * 0.5], 0.005, 0.3)));
			Out.ar(out, In.ar(in, 2));
		}).send(server);
	}

	*defName { |name, colour, vari = false|
		^(name ++ (tape: "Tone", disc: "Disc").atFail(colour, "") ++ if(vari) { "Vari" } { "" }).asSymbol
	}

	// The tape moving at any speed, also backwards: the whole part of the
	// position, its fraction, and the step from the last sample to this one.
	// Two counters: far into a tape a 32 bit position has no bits left for a
	// fraction. The first one wraps between 0 and 1, and the second counts its
	// wraps, a sample later.
	*transport { |go, run, loop, lo, hi, start|
		var rate = K2A.ar(VarLag.kr(\speed.kr(1), 0.15, start: \speedFrom.ir(1))) * run;
		// taking over from a synth that plays, at the place where that one is
		var from = \from.ir(-1);
		var at = Select.kr(from >= 0, [start, A2K.kr(In.ar(from.max(0))) + 2]);
		^this.counted(rate, go, Select.kr(loop, [-1e6, lo]), Select.kr(loop, [1e9, hi]), at);
	}

	*counted { |rate, go, lo, hi, at|
		var f = Phasor.ar(DC.ar(0), rate, 0, 1);
		var last = Delay1.ar(f);
		var wraps = (Delay1.ar(rate) - (f - last)).round;
		^[Phasor.ar(go, wraps, lo, hi, at), last, Delay1.ar(Delay1.ar(rate))];
	}

	// Four tracks to the rack and past it, where \toRack and \toDirect say. Unity
	// gain at the centre, so a centred track bounced to one track (the mean of
	// both sides) keeps its level.
	*send { |sig, out, direct|
		var pan = Lag.kr(\pan.kr(0 ! 4), 0.03);
		[[out, \toRack], [direct, \toDirect]].do { |x|
			var s = sig * Lag.kr(NamedControl.kr(x[1], 0 ! 4), 0.02);
			Out.ar(x[0], [(s * (1 - pan).min(1)).sum, (s * (1 + pan).min(1)).sum]);
		};
	}

	// A control at audio rate that changes in one step, a block late. Otherwise a
	// change is spread over a block: a new grid would sweep over the tape and cross
	// its place many times.
	*steady { |x| ^Latch.ar(K2A.ar(x), Impulse.ar(ControlRate.ir)) }

	// Chop: while it is held, the piece of tape under the head repeats, between
	// lines \chopSize samples apart. Only what is read stays behind. The
	// position itself runs on, and with it the click and a take, so afterwards the
	// tape is where it would have been. It lets go at the next line, where the
	// jump is hidden in the same short dip as every repeat.
	*chopped { |ph, go|
		var size = this.steady(\chopSize.kr(6000).max(256)), held = this.steady(\chop.kr(0)) * go;
		// counted from the line before the place where it was pressed, so that the
		// size can change meanwhile
		var into = ph - Latch.ar(((ph / size).floor * size).round, held);
		var cell = (into / size).floor;
		var on = SetResetFF.ar(held, (HPZ1.ar(cell).abs > 0) * (held < 0.5));
		var behind = (cell * size).round * on, dip, near;
		into = into - (cell * size);
		dip = (into / 96).clip(0, 1) * ((size - into) / 96).clip(0, 1);
		// a little longer than `on`, for the way out of the last dip
		near = LagUD.ar(on, 0, 0.01) > 0.01;
		^[ph - behind, 1 - (near * (1 - dip))]
	}

	// four-point weights for a place f after the second point
	*weights { |f|
		^[
			f * ((f * (1 - (f * 0.5))) - 0.5),
			1 + (f * f * ((f * 1.5) - 2.5)),
			f * (0.5 + (f * (2 - (f * 1.5)))),
			f * f * ((f * 0.5) - 0.5)
		];
	}

	// at a whole position, or with a fraction on top
	*read { |bufs, at, f|
		var weights = f !? { this.weights(f) };
		^bufs.collect { |b|
			if(f.isNil) { BufRd.ar(1, b, at, 0, 1) } {
				weights.collect { |w, i| BufRd.ar(1, b, at + (i - 1), 0, 1) * w }.sum;
			};
		};
	}

	// Record at any speed up to 2: every place the tape has passed since the
	// last sample, none, one or two, gets the signal as it was at that moment.
	*write { |bufs, sig, ph, f, step, env, add, soft|
		var size = step.abs.max(0.001), back = step < 0;
		var passed = (step - (f - Delay1.ar(f))).round.abs;
		var since = (back * (1 - f)) + ((1 - back) * f);
		// All of it a block late: on a slow tape the play head would otherwise
		// still be reading around the place that has just been replaced.
		var late = { |x| DelayN.ar(x, 0.02, ControlDur.ir + (0.5 * SampleDur.ir)) };
		// as soon as there is something in those delays and the position is set:
		// the fade has only just begun then, and the take starts without a step
		var ready = Sweep.ar(0, SampleRate.ir) > (ControlDur.ir * SampleRate.ir + 6);
		var e, i1, i2, one, two, place;
		// A slow tape holds less treble. These filters are late by one place on
		// the tape at any speed (0.225 / cut seconds each), so what they let
		// through belongs one place back. With `soft` they are in: that must not
		// change during a take, as a place would be missed; see startRec.
		var slow = A2K.kr(size), cut = (slow * 0.45 * SampleRate.ir).min(20000);
		var ahead = back * 2 - 1;
		var first = ph + back + (soft * ahead), second = first + ahead;
		sig = sig.collect { |x| Select.ar(K2A.ar(soft), [x, LPF.ar(LPF.ar(x, cut), cut)]) };
		e = late.(env) * ready;
		passed = late.(passed) * ready;
		one = max(passed > 0.5, Impulse.ar(0));
		two = passed > 1.5;
		i1 = Select.ar(ready, [ph.max(0), late.(first)]);
		i2 = late.(second);
		place = Gate.ar(i1, one);
		bufs.do { |b, i|
			var was = Delay1.ar(sig[i]);
			var mix = [[i1, 0], [i2, 1]].collect { |x|
				var new = late.(sig[i] - ((sig[i] - was) * ((since + x[1]) / size).clip(0, 1)));
				(BufRd.ar(1, b, x[0], 0, 1) * (1 - (e * (1 - add)))) + (new * e);
			};
			// between two places the last one is written again, unchanged
			var held = Gate.ar(mix[0], one);
			BufWr.ar(held, b, place, 0);
			BufWr.ar(Select.ar(two, [held, mix[1]]), b, Select.ar(two, [place, i2]), 0);
		};
	}

	// What a machine does is set by named controls, sent as they are by the
	// Lua side (machines.lua), which knows the machines and their calibration.
	//
	// Playback, not on the tape itself: speed errors, dropouts, crosstalk,
	// hiss, head bump and bandwidth.
	*reproduce { |bufs, ph, f = 0|
		// Speed errors move the place that is read, in samples around the true
		// one, rather than a delay line's tap: nothing is late, and nothing is
		// missing when the tape starts. The whole part goes into the index and
		// the fraction into the interpolation, as an index of some millions has
		// no bits left for a fraction.
		var wow = (SinOsc.kr(0.55 + LFNoise2.kr(0.2, 0.1), 0, 0.7) + LFNoise2.kr(0.9, 0.5)) * \wow.kr(0);
		var flutter = (SinOsc.kr(7.1, 0, 0.6) + SinOsc.kr(11.3, 0, 0.25) + LFNoise2.kr(18, 0.3)) * \flutter.kr(0);
		// still: see FxTape.printing
		var off = K2A.ar((wow + flutter) * (1 - Lag.kr(\still.kr(0), 0.02))) + f;
		var whole = off.floor;
		var sig = this.read(bufs, ph + whole, off - whole);
		sig = sig * (1 - (Decay2.kr(Dust.kr(\drops.kr(0) ! 4), 0.008, 0.07) * 1.2).min(0.9));
		sig = sig + ([sig[1], sig[0] + sig[2], sig[1] + sig[3], sig[2]] * \xtalk.kr(0));
		sig = sig + WhiteNoise.ar(\hiss.kr(0) ! 4);
		sig = BPeakEQ.ar(sig, \bumpFreq.kr(60), 1.2, \bump.kr(0));
		^LPF.ar(sig, \playLp.kr(20000));
	}

	// Recording, which stays on the tape: level, saturation between a treble
	// boost and its inverse, bias and bandwidth. Quiet sounds keep their level.
	*magnetise { |sig|
		var gain = \recGain.kr(1), drive = \drive.kr(0.5), bend = \asym.kr(0).tanh;
		var emph = \emph.kr(0);
		sig = BHiShelf.ar(sig * gain, 5000, 1, emph);
		sig = ((sig * drive + \asym.kr(0)).tanh - bend) / (drive * (1 - bend.squared));
		sig = BHiShelf.ar(sig, 5000, 1, \tilt.kr(0) - emph) / gain;
		^LPF.ar(HPF.ar(sig, \low.kr(15)), \recLp.kr(20000));
	}

	// A disc plays what is on it, except where it cannot be read: then the last
	// frame repeats, as the player has nothing else. All tracks skip together:
	// there is one laser.
	*decode { |bufs, ph, f|
		var frame = 2048, fade = 48;
		// longer than the longest skip; no other one starts meanwhile
		var busy = Trig1.ar(Dust.ar(\skips.kr(0)) * (1 - \still.kr(0)), 0.5);
		var count = Latch.ar(LFNoise0.ar(20).range(1, \stuck.kr(3)).round, busy);
		var t = Sweep.ar(busy, SampleRate.ir) - fade;
		// still: a track that is printed onto itself must be read as it is, also
		// when that begins in the middle of a skip
		var skipping = busy * (\still.kr(0) < 0.5);
		var inside = skipping * (t >= 0) * (t < (count * frame));
		// every jump is hidden in a short dip
		var dip = ((t - t.round(frame)).abs / fade).min(1);
		var near = skipping * (t < (count * frame + fade));
		var at = ph - (inside * ((t / frame).floor + 1) * frame);
		^this.read(bufs, at, f) * (1 - (near * (1 - dip)));
	}

	// Recording to disc: a hard ceiling, and lossy coding, imitated by what it
	// does to the ear: two bands, each as coarse as its own loudness hides.
	*encode { |sig|
		var gain = \recGain.kr(1), low;
		sig = LPF.ar(LPF.ar((sig * gain).clip2(1), \recLp.kr(16000)), \recLp.kr(16000));
		low = LPF.ar(sig, 3500);
		^([[low, \coarse.kr(0.02)], [sig - low, \coarseHigh.kr(0.1)]].collect { |band|
			band[0].round((Amplitude.ar(band[0], 0.001, 0.05) * band[1]).max(1e-6));
		}.sum / gain);
	}

	// is either side of a stereo signal louder than thresh?
	*over { |sig, thresh| ^max(sig[0].abs, sig[1].abs) > thresh }

	// The rack must be running: see FxRack.do.
	*new { |server| ^super.newCopyArgs(server).init }

	init {
		levels = 1 ! 4;
		pans = 0 ! 4;
		returns = 2 ! 4;
		tone = IdentityDictionary.new;
		armed = [];
		dirty = [];
		// two slots: position, the record synth's word to start, and for vari
		// the position's fraction and the step
		posBus = Bus.audio(server, 8);
		directBus = Bus.audio(server, 2);
		head = Group.new(FxRack.group, \addBefore);
		directSynth = Synth.new(\fxTapeDirect, [\in, directBus, \out, FxRack.mainBus],
			FxRack.postGroup, \addToTail);
		responder = OSCFunc({ |msg|
			if(playSynth.notNil and: { msg[1] == playSynth.nodeID }) {
				position = msg[3].clip(0, frames);
				this.event(\pos, position / server.sampleRate, *msg[5..8]);
				if(msg[4] > 0) {
					// the end of the tape is the end of a mix, not its cancelling
					if(mixing and: { mixSynth.notNil }) { mixOver = true; mixSynth.set(\over, 1) };
					this.stop; position = 0; this.event(\pos, 0, 0, 0, 0, 0) };
			};
		}, '/fxTape', server.addr);
		startResponder = OSCFunc({ |msg|
			if(recSynth.notNil and: { msg[1] == recSynth.nodeID }) {
				if(msg[3] == 0) { this.started(msg[4]) } {
					if(recording) { this.punchOut };
					this.event(\punched, msg[4].clip(0, frames) / server.sampleRate);
				};
			};
		}, '/fxTapeStart', server.addr);
		mixResponder = OSCFunc({ |msg|
			if(mixSynth.notNil and: { msg[1] == mixSynth.nodeID }) {
				if(msg[3] == 0) { mixOver = true; this.stop } { this.mixDone(msg[4], msg[5]) };
			};
		}, '/fxTapeMix', server.addr);
		inputResponder = OSCFunc({ |msg|
			if(msg[1] == directSynth.nodeID) { this.event(\input, *msg[3..5]) };
		}, '/fxTapeInput', server.addr);
	}

	event { |name ... args| onEvent.value(name, *args) }

	isOpen { ^bufs.notNil }

	path { |track, suffix = ""| ^dir +/+ (track.asString ++ suffix ++ ".wav") }

	// Load the tape in a directory, which must exist; tracks without a file
	// are blank.
	open { |argDir, seconds|
		this.stop;
		this.class.job {
			this.finish;
			dir = argDir.standardizePath;
			frames = (seconds * server.sampleRate).round.asInteger.clip(1, maxFrames);
			position = 0;
			undoTracks = nil;
			bufs = 4.collect { Buffer.alloc(server, frames, 1) };
			server.sync;
			bufs.do { |b, i| this.fill(b, i + 1) };
			server.sync;
			this.setLoop(loop, 0, frames / server.sampleRate);
			this.event(\undo, 0);
			this.event(\ready, 1, dir);
		};
	}

	close {
		this.stop;
		this.class.job { this.finish; this.event(\ready, 0, dir ? "") };
	}

	// the track's file into its buffer, or silence
	fill { |buf, track|
		if(File.exists(this.path(track))) {
			buf.read(this.path(track), 0, frames, 0, false);
		} {
			buf.zero;
		};
	}

	// in a job: let a take end, save it, and give the memory back
	finish {
		var old = bufs;
		this.settle;
		this.save;
		bufs = nil;
		if(old.notNil) {
			(fade * 2 + 0.03).wait;
			old.do(_.free);
			server.sync;
		};
	}

	settle {
		var tries = 0;
		while { recSynth.notNil and: { tries < 100 } } { 0.01.wait; tries = tries + 1 };
	}

	// thresh: stand still until the main bus is louder than this
	// from: the speed at which the tape plays already; the new synth goes on
	// from the very place
	// count: samples of click before a take
	// keep: a take goes on; see handOver
	play { |seconds, thresh, from, count = 0, keep = false|
		var start, old = playSynth, oldBus = this.slotBus;
		if(bufs.isNil) { ^this };
		this.cancelMix;
		this.endScrub;
		start = (seconds !? { (seconds * server.sampleRate).round } ? position).clip(0, frames - 1);
		if(loop > 0 and: { (start < loopStart) or: { start >= loopEnd } }) {
			start = if(speed < 0) { loopEnd - 1 } { loopStart };
		};
		if(keep.not) { this.punchOut };
		vari = speed != 1 or: { from.notNil };
		position = start;
		// its own position bus: a synth still fading out keeps the other one
		slot = 1 - slot;
		server.makeBundle(nil, {
			old !? { old.set(\gate, 0) };
			playSynth = Synth.new(this.class.defName(\fxTapePlay, colour, vari), [
				\out, FxRack.mainBus, \direct, directBus, \pos, this.slotBus,
				\speed, speed, \speedFrom, from ? speed, \from, if(from.notNil) { oldBus } { -1 },
				\bufs, bufs.collect(_.bufnum), \start, start, \frames, frames,
				\loop, loop, \lo, loopStart, \hi, loopEnd, \fade, fade,
				\level, levels, \pan, pans,
				\wait, thresh.notNil.binaryValue,
				\chop, chop, \chopSize, chopSize, \cut, cut
			] ++ this.routes ++ tone.asPairs, head, \addToTail);
			this.stopClick;
			if(click > 0 or: { count > 0 }) { this.startClick(count) };
		});
		if(thresh.isNil) { playing = true; this.event(\playing, 1) };
	}

	// Move a stopped tape by hand, in seconds, and hear it.
	scrub { |from, to|
		var sr = server.sampleRate, synth;
		if(bufs.isNil or: { playing } or: { recording } or: { waiting } or: { mixing }) { ^this };
		to = (to * sr).round.clip(0, frames - 1);
		if(scrubSynth.notNil) { ^scrubSynth.set(\target, to) };
		synth = Synth.new(this.class.defName(\fxTapeScrub, colour), [
			\out, FxRack.mainBus, \direct, directBus, \bufs, bufs.collect(_.bufnum), \frames, frames,
			\start, (from * sr).round.clip(0, frames - 1), \target, to, \level, levels, \pan, pans
		] ++ this.routes ++ tone.asPairs, head, \addToTail);
		scrubSynth = synth;
		synth.onFree { if(scrubSynth === synth) { scrubSynth = nil } };
	}

	endScrub {
		scrubSynth !? { scrubSynth.set(\gate, 0) };
		scrubSynth = nil;
	}

	startClick { |count = 0|
		clickSynth = Synth.new(\fxTapeClick, [
			\out, FxRack.mainBus, \pos, this.slotBus, \on, click, \amp, clickAmp,
			\beat, beat, \bar, bar, \count, count, \speed, speed
		], FxRack.postGroup, \addToTail);
	}

	stopClick {
		clickSynth !? { clickSynth.set(\gate, 0) };
		clickSynth = nil;
	}

	// The beat of what is on the tape, for the click and counting in.
	setTempo { |bpm, beats|
		beat = 60 / bpm.clip(10, 400) * server.sampleRate;
		bar = beats.max(1);
		clickSynth !? { clickSynth.set(\beat, beat, \bar, bar) };
	}

	// on: also while the tape runs, not only when counting in
	setClick { |on, amp|
		click = on.asInteger.clip(0, 1);
		clickAmp = amp;
		if(clickSynth.notNil) { clickSynth.set(\on, click, \amp, clickAmp) } {
			if(playing and: { click > 0 }) { this.startClick };
		};
	}

	slotBus { ^posBus.index + (slot * 4) }

	// 1 is normal, below 0 is backwards. It can change during a take, but the
	// direction cannot.
	speed_ { |value|
		var was = speed;
		value = value.sign * value.abs.clip(0.25, 2);
		if(mixing) { ^this };
		if((recording and: { value.sign != speed.sign }) or: { waiting } or: { value == speed } or: { value == 0 }) { ^this };
		speed = value;
		if(playing) {
			case { recording and: { (vari and: { recSoft }).not } } { this.handOver(was) }
				{ vari } { playSynth.set(\speed, speed) }
				{ this.play(from: was) };
		};
	}

	// A take goes on at another speed. The synths for normal speed cannot change
	// it, so both make way for others; and a record synth without the filters for
	// a slow tape makes way for one with them. The fades add up to one.
	handOver { |was|
		var old = recSynth;
		server.makeBundle(nil, {
			if(vari.not) { this.play(from: was, keep: true) } { playSynth.set(\speed, speed) };
			old !? { old.set(\gate, 0) };
			this.startRec([\wait, 0, \unit, takeLine * server.sampleRate, \until, takeUntil], true);
			this.reroute;
		});
	}

	// soft: with the filters for a slow tape, whatever the speed
	startRec { |args, soft = false|
		var synth = Synth.new(this.class.defName("fxTapeRec" ++ recTracks.size, colour, vari), [
			\in, FxRack.mainBus, \pos, this.slotBus, \frames, frames,
			\bufs, recTracks.collect { |t| bufs[t - 1].bufnum }, \add, this.adding, \fade, punch,
			\soft, (soft or: { speed.abs < 0.99 }).binaryValue
		] ++ args ++ tone.asPairs, directSynth, \addBefore);
		recSoft = soft or: { speed.abs < 0.99 };
		recSynth = synth;
		synth.onFree { if(recSynth === synth) { recSynth = nil } };
	}

	// Break: the tape is silent and runs on, so that it comes back in time.
	break_ { |on|
		cut = on.asInteger.clip(0, 1);
		playSynth !? { playSynth.set(\cut, cut) };
	}

	// size: of the piece that repeats, in seconds
	setChop { |on, size|
		chop = on.asInteger.clip(0, 1);
		chopSize = size * server.sampleRate;
		playSynth !? { playSynth.set(\chop, chop, \chopSize, chopSize) };
	}

	stop {
		this.endScrub;
		if(mixOver.not) { this.cancelMix };
		this.punchOut;
		this.stopClick;
		playSynth !? { playSynth.set(\gate, 0) };
		playSynth = nil;
		if(playing) { playing = false; this.event(\playing, 0) };
	}

	// Record onto the armed tracks from here; stopped, the tape starts, at
	// `seconds` if given. With a threshold the take waits for a signal louder
	// than that, and a stopped tape waits with it. With `count` a stopped tape
	// waits for that many beats of click instead. With `line`, in seconds, a take
	// on a running tape begins at the next line of a grid of that size.
	record { |seconds, thresh, count = 0, line = 0|
		if(bufs.isNil or: { recording } or: { waiting } or: { mixing }) { ^this };
		if(armed.isEmpty) { ^this.event(\note, "no track armed") };
		if(editing or: { recSynth.notNil } or: { dirty.any { |t| armed.includes(t) } }) {
			^this.event(\note, "still saving");
		};
		count = if(playing) { 0 } { (count * beat / speed.abs).round };
		if(playing.not or: { thresh.notNil }) { line = 0 };
		if(count > 0 or: { line > 0 }) { thresh = 1e9 };
		server.makeBundle(nil, {
			if(playing.not) { this.play(seconds, thresh, count: count) };
			recTracks = armed;
			recording = thresh.isNil;
			waiting = thresh.notNil;
			takeLine = line;
			takeUntil = 0;
			this.startRec([
				\wait, thresh.notNil.binaryValue, \thresh, thresh ? 1, \count, count,
				\unit, line * server.sampleRate, \online, (line > 0).binaryValue
			]);
			this.reroute;
		});
		if(waiting) { this.event(\waiting, 1) } { this.event(\recording, 1, position / server.sampleRate) };
	}

	// the signal a take was waiting for has come
	started { |pos|
		if(waiting) {
			waiting = false;
			recording = true;
			position = pos;
			if(playing.not) { playing = true; this.event(\playing, 1) };
			this.reroute;
			this.event(\recording, 1, position / server.sampleRate);
			this.event(\waiting, 0);
		} {
			// it came just as the wait was called off: a trace may be on tape
			dirty = dirty.union(recTracks);
			this.class.job { this.settle; this.save };
		};
	}

	// call off a take that is still waiting: nothing has been recorded
	disarm {
		waiting = false;
		recSynth !? { recSynth.set(\gate, 0) };
		if(playing.not) {
			this.stopClick;
			playSynth !? { playSynth.set(\gate, 0) };
			playSynth = nil;
		};
		this.event(\waiting, 0);
	}

	// end the take at the next line; see record
	punchOutAt { |line|
		if(recording and: { recSynth.notNil }) {
			takeLine = line;
			takeUntil = 1;
			recSynth.set(\unit, line * server.sampleRate, \until, 1);
		} { this.punchOut };
	}

	punchOut {
		if(waiting) { ^this.disarm };
		if(recording.not) { ^this };
		recording = false;
		// gone already if it has ended by itself, at a line
		recSynth !? { recSynth.set(\gate, 0) };
		dirty = dirty.union(recTracks);
		this.reroute;
		this.event(\recording, 0);
		this.class.job { this.settle; this.save };
	}

	// in a job: write the tracks changed by a take
	save {
		var tracks = dirty, ok;
		if(tracks.isEmpty or: { bufs.isNil }) { ^this };
		this.event(\busy, 1);
		tracks.do { |t| bufs[t - 1].write(this.path(t, ".new"), "wav", "float") };
		server.sync;
		// a full disk leaves a short file: keep the old one then
		ok = tracks.every { |t|
			var new = this.path(t, ".new");
			File.exists(new) and: { File.fileSize(new) >= (frames * 4) };
		};
		if(ok) {
			tracks.do { |t|
				this.move(this.path(t), this.path(t, ".prev"));
				this.move(this.path(t, ".new"), this.path(t));
			};
			undoTracks = tracks;
			this.event(\undo, 1);
		} {
			tracks.do { |t| File.delete(this.path(t, ".new")) };
			this.event(\note, "could not save: disk full?");
		};
		dirty = dirty.difference(tracks);
		this.event(\busy, 0);
	}

	// rename; without a source the target goes away
	move { |from, to|
		if(File.exists(from)) {
			("mv -f" + from.shellQuote + to.shellQuote).systemCmd;
		} {
			if(File.exists(to)) { File.delete(to) };
		};
	}

	// Swap the last take with what it replaced; a second undo brings it back.
	undo {
		if(recording) { ^this };
		this.class.job {
			if(bufs.notNil and: { undoTracks.notNil }) {
				this.event(\busy, 1);
				undoTracks.do { |t|
					this.move(this.path(t), this.path(t, ".swap"));
					this.move(this.path(t, ".prev"), this.path(t));
					this.move(this.path(t, ".swap"), this.path(t, ".prev"));
					this.fill(bufs[t - 1], t);
				};
				server.sync;
				this.event(\busy, 0);
			};
		};
	}

	// Blank tracks, as a take of its own: undo brings them back.
	erase { |tracks|
		tracks = this.valid(tracks);
		if(recording or: { tracks.isEmpty }) { ^this };
		this.class.job {
			this.settle;
			this.save;
			if(bufs.notNil) {
				tracks.do { |t|
					this.move(this.path(t), this.path(t, ".prev"));
					bufs[t - 1].zero;
				};
				server.sync;
				undoTracks = tracks;
				this.event(\undo, 1);
			};
		};
	}

	// Take a piece of one, two or all tracks into the clip, in seconds; cut leaves
	// silence behind. The clip stays when another tape is opened.
	lift { |tracks, from, to, cut = 1|
		var at = (from * server.sampleRate).round.asInteger.clip(0, frames - 1);
		var size = (to * server.sampleRate).round.asInteger.clip(at, frames) - at;
		tracks = this.valid(tracks, 4);
		if(tracks.isEmpty or: { size < seam }) { ^this };
		this.edit {
			var old = clip;
			clip = this.copy(tracks, at, size);
			clipFrames = size;
			clipTracks = tracks;
			old.do(_.free);
			server.sync;
			this.event(\clip, size / server.sampleRate, clip.size);
			if(cut > 0) {
				this.replace(tracks, at, size);
				dirty = tracks;
				this.save;
			};
		};
	}

	// in a job: pieces of tracks in buffers of their own, with their surroundings
	copy { |tracks, at, size|
		var start = (at - seam).max(0);
		var out = tracks.collect { Buffer.alloc(server, size + (seam * 2), 1) };
		server.sync;
		tracks.do { |t, i|
			bufs[t - 1].copyData(out[i], start - at + seam, start, (at + size + seam).min(frames) - start);
		};
		^out
	}

	// Move a piece of tracks to another place, in seconds, as one change.
	slide { |tracks, from, to, dest|
		var sr = server.sampleRate;
		var at = (from * sr).round.asInteger.clip(0, frames - 1);
		var size = (to * sr).round.asInteger.clip(at, frames) - at;
		dest = (dest * sr).round.asInteger.clip(0, frames - size);
		tracks = this.valid(tracks);
		if(tracks.isEmpty or: { size < seam } or: { dest == at }) { ^this };
		this.edit {
			var piece = this.copy(tracks, at, size);
			this.replace(tracks, at, size);
			this.replace(tracks, dest, size, piece);
			piece.do(_.free);
			dirty = tracks;
			this.save;
		};
	}

	// Put the clip on tape. One track's clip fills both of a pair, and that of all
	// tracks goes back to all. With merge its tracks are mixed onto the given
	// ones instead, with the levels and pans they have.
	drop { |tracks, at, merge = false|
		tracks = this.valid(tracks);
		if(clip.notNil and: { clip.size == 4 } and: { merge.not }) { tracks = [1, 2, 3, 4] };
		at = (at * server.sampleRate).round.asInteger.clip(0, frames - 1);
		if(clip.isNil or: { tracks.isEmpty }) { ^this };
		merge = merge and: { clip.size > tracks.size };
		if(clip.size > tracks.size and: { merge.not }) { ^this.event(\note, "clip is stereo: 1+2, 3+4") };
		this.edit {
			var mixed = if(merge) { this.mix(tracks.size) } { clip };
			if(mixed.notNil) {
				this.replace(tracks, at, clipFrames.min(frames - at), mixed);
				if(merge) { mixed.do(_.free) };
				dirty = tracks;
				this.save;
			};
		};
	}

	// In a job: the clip's tracks mixed to one or two buffers, or nil. The server
	// has no way to add buffers up but to play them, which takes as long as they
	// are; so it is done here, by way of files.
	mix { |n|
		var ins = clip.collect { |b, i| this.path("clip" ++ i) }, outs = n.collect { |k| this.path("mix" ++ k) };
		var gains = clipTracks.collect { |t|
			var sides = [(1 - pans[t - 1]).min(1), (1 + pans[t - 1]).min(1)] * levels[t - 1];
			if(n == 1) { [sides.mean] } { sides };
		};
		var size = clipFrames + (seam * 2), chunk = 65536, files, done, ok, mixed;
		protect {
			clip.do { |b, i| b.write(ins[i], "wav", "float") };
			server.sync;
			files = ins.collect { |p| SoundFile.openRead(p) };
			ok = files.every { |f| f.notNil and: { f.numFrames == size } };
			if(ok) {
				done = outs.collect { |p|
					SoundFile(p).headerFormat_("WAV").sampleFormat_("float").numChannels_(1).sampleRate_(server.sampleRate)
				};
				ok = done.collect(_.openWrite).every { |x| x };
			};
			if(ok) {
				(0, chunk .. size - 1).do { |from|
					var data = files.collect { |f|
						var d = Signal.newClear((size - from).min(chunk));
						f.readData(d);
						d
					};
					done.do { |f, k|
						var sum = Signal.newClear(data[0].size);
						data.do { |d, i| sum = sum + (d * gains[i][k]) };
						f.writeData(sum);
					};
					0.001.wait;
				};
				done.do(_.close);
				ok = outs.every { |p| File.fileSize(p) >= (size * 4) };
			};
			files.do { |f| f !? { f.close } };
			if(ok) {
				mixed = outs.collect { |p| Buffer.read(server, p) };
				server.sync;
			} { this.event(\note, "could not merge: disk full?") };
		} { (ins ++ outs).do { |p| if(File.exists(p)) { File.delete(p) } } };
		^mixed
	}

	// in the queue, with takes held off
	edit { |f|
		if(bufs.isNil or: { recording } or: { mixing }) { ^this };
		this.punchOut;
		editing = true;
		this.class.job {
			this.settle;
			this.save;
			this.event(\busy, 1);
			protect { if(bufs.notNil) { f.value } } {
				editing = false;
				this.event(\busy, 0);
			};
		};
	}

	// In a job: put buffers made by copy on tracks, or silence. The seams go
	// first, as they need what is there, then the inside.
	replace { |tracks, at, size, source|
		var left = tracks.size;
		tracks.do { |t, i|
			Synth.new(\fxTapeSeam, [
				\track, bufs[t - 1], \clip, if(source.notNil) { source.wrapAt(i) } { bufs[t - 1] },
				\at, at, \size, size, \has, source.notNil.binaryValue
			], head, \addToHead).onFree { left = left - 1 };
		};
		while { left > 0 } { 0.005.wait };
		tracks.do { |t, i|
			if(source.notNil) {
				source.wrapAt(i).copyData(bufs[t - 1], at, seam, size);
			} {
				// b_fill runs in the audio thread: a little at a time
				(0, 16384 .. size - 1).do { |n|
					server.sendMsg("/b_fill", bufs[t - 1].bufnum, at + n, (size - n).min(16384), 0);
					server.sync;
				};
			};
		};
		server.sync;
	}

	// Play the tape from one place to another, in seconds, and save what is heard
	// as a stereo file: the tracks with their mix, and whatever else goes through
	// the rack, but not the click. With the loop on, the tape goes round twice and
	// the second time is saved, to the sample: so echoes of the end are in the
	// beginning, and the file can loop. Otherwise it ends when the effects do.
	mixdown { |path, from, to|
		if(bufs.isNil or: { recording } or: { waiting } or: { editing } or: { mixing }) { ^this };
		mixing = true;
		mixPath = path;
		mixLoop = loop > 0;
		this.event(\mixing, 1);
		this.class.job {
			var buf, was = fade, sr = server.sampleRate;
			this.settle;
			this.save;
			// it may have been called off meanwhile
			if(mixing and: { bufs.notNil }) {
				buf = Buffer.alloc(server, 65536, 2);
				server.sync;
				buf.write(path ++ ".part", "wav", "float", 0, 0, true);
				server.sync;
				server.makeBundle(nil, {
					mixing = false;   // or play would call it off
					fade = 0.003;     // the first sound keeps its attack
					this.play(if(speed < 0) { to } { from });
					fade = was;
					mixing = true;
					mixOver = false;
					mixSynth = Synth.new(\fxTapeMix, [
						\in, FxRack.mainBus, \pos, this.slotBus, \buf, buf, \lo, from * sr, \hi, (to * sr).min(frames),
						\loop, mixLoop.binaryValue, \back, (speed < 0).binaryValue, \most, mixTail
					], directSynth, \addAfter);
				});
				mixBuf = buf;
			};
		};
	}

	// the file is complete; a loop still has to be cut out of it
	mixDone { |start, end|
		var path = mixPath, buf = mixBuf, looped = mixLoop, ok = false;
		mixBuf = nil;
		mixSynth.free;
		mixSynth = nil;
		mixing = false;
		mixOver = false;
		if(looped) { this.stop };
		this.class.job {
			var part = path ++ ".part", file;
			buf.close;
			buf.free;
			server.sync;
			protect {
				file = SoundFile.openRead(part);
				if(file.notNil and: { file.numFrames > 0 }) {
					if(looped) { ok = this.cutOut(file, path, start.asInteger, (end - start).asInteger) } {
						this.move(part, path);
						ok = File.exists(path);
					};
					file.close;
				};
			} { if(File.exists(part)) { File.delete(part) } };
			if(ok) { this.event(\mixed, path) } { this.event(\note, "could not save the mix") };
			this.event(\mixing, 0);
		};
	}

	// in a job: some frames of a stereo file to a file of their own
	cutOut { |file, path, start, size|
		var out = SoundFile(path).headerFormat_("WAV").sampleFormat_("float").numChannels_(2).sampleRate_(server.sampleRate);
		if(size < 1 or: { file.numFrames < (start + size) } or: { out.openWrite.not }) { ^false };
		file.seek(start, 0);
		(0, 32768 .. size - 1).do { |at|
			var data = FloatArray.newClear((size - at).min(32768) * 2);
			file.readData(data);
			out.writeData(data);
			0.001.wait;
		};
		out.close;
		if(File.fileSize(path) < (size * 8)) { File.delete(path); ^false };
		^true
	}

	cancelMix {
		var path = mixPath, buf = mixBuf;
		if(mixing.not) { ^this };
		mixing = false;
		mixOver = false;
		mixSynth !? { mixSynth.free };
		mixSynth = nil;
		mixBuf = nil;
		this.class.job {
			buf !? { buf.close; buf.free };
			server.sync;
			if(File.exists(path ++ ".part")) { File.delete(path ++ ".part") };
		};
		this.event(\mixing, 0);
	}

	// Move the tape to another directory, which must not exist.
	rename { |argDir|
		this.class.job {
			this.settle;
			this.save;
			if(bufs.notNil and: { File.exists(argDir).not }) {
				this.move(dir, argDir);
				dir = argDir;
				this.event(\renamed, dir);
			};
		};
	}

	valid { |tracks, most = 2| ^tracks.select { |t| t.inclusivelyBetween(1, 4) }.asSet.asArray.sort.keep(most) }

	arm { |tracks| armed = this.valid(tracks) }

	add_ { |value| add = value.asInteger.clip(0, 1); this.reroute }

	// Adding to a track that plays through the rack would double it, so such
	// a take always replaces.
	adding { ^if(this.printing) { 0 } { add } }

	// Is a track recorded onto itself through the rack? Then the tape has to
	// run true: with speed errors the play head would at times fall behind the
	// record head and pick up what has just been replaced.
	printing { ^recTracks.notNil and: { recTracks.any { |t| returns[t - 1] == 1 } } }

	// a control of the machine; see *reproduce and *magnetise
	setTone { |key, value|
		tone[key] = value;
		playSynth !? { playSynth.set(key, value) };
		recSynth !? { recSynth.set(key, value) };
	}

	colour_ { |kind|
		if(kind == colour) { ^this };
		colour = kind;
		// the other version of the synth takes over, which ends a take
		if(playing) { this.play };
	}

	routes {
		// a track being replaced is heard as it is recorded, not as it was
		var hush = if(recording and: { this.adding == 0 }) { recTracks } { [] };
		^[
			\still, ((recording or: { waiting }) and: { this.printing }).binaryValue,
			\toRack, returns.collect { |r| (r == 1).binaryValue },
			\toDirect, returns.collect { |r, i| ((r == 2) and: { hush.includes(i + 1).not }).binaryValue }
		];
	}

	reroute {
		playSynth !? { playSynth.set(*this.routes) };
		if(recording) { recSynth !? { recSynth.set(\add, this.adding) } };
	}

	setTrack { |track, key, value|
		var i = track.asInteger.clip(1, 4) - 1;
		switch(key,
			\level, { levels[i] = value; playSynth !? { playSynth.set(\level, levels) } },
			\pan, { pans[i] = value.clip(-1, 1); playSynth !? { playSynth.set(\pan, pans) } },
			\return, { returns[i] = value.asInteger.clip(0, 2); this.reroute }
		);
	}

	// start and end in seconds
	setLoop { |on, start, end|
		var sr = server.sampleRate, was = [loopStart, loopEnd - loopStart], along;
		loop = on.asInteger.clip(0, 1);
		loopStart = (start * sr).round.clip(0, (frames - 2048).max(0));
		loopEnd = (end * sr).round.clip(loopStart + 2048, frames.max(loopStart + 2048));
		// Moved by its own length, or several: the tape goes on at the same place
		// within the loop. The new synth begins where the old one is, and its
		// Phasor wraps that into the new loop.
		along = (loopStart - was[0]) / was[1].max(1);
		along = along.round != 0 and: { (loopEnd - loopStart - was[1]).abs < 3 }
			and: { ((along - along.round) * was[1]).abs < 3 } and: { recording.not } and: { waiting.not };
		if(playing) {
			if(loop > 0 and: { along } and: { position >= was[0] } and: { position < was.sum }) { ^this.play(from: speed) };
			if(loop > 0 and: { (position < loopStart) or: { position >= loopEnd } }) {
				this.play(loopStart / sr);
			} {
				playSynth.set(\lo, loopStart, \hi, loopEnd, \loop, loop);
			};
		};
	}

	free {
		this.stop;
		this.class.job {
			this.finish;
			this.stopClick;
			clip.do(_.free);
			responder.free;
			inputResponder.free;
			mixResponder.free;
			startResponder.free;
			directSynth.free;
			head.free;
			posBus.free;
			directBus.free;
		};
	}
}
