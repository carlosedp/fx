// The four-track tape of the fx host script (FxTape), checked in its buffers
// sample by sample: what a take holds, that printing a track through the rack
// keeps its place, undo, loops, and what is on disk afterwards.
//
//   test/run_sc.sh tape_test
//
// On a device, load it into the running sclang after removing the lines
// marked "local"; it plays a quiet test tone.
(
var failures = List.new;
// Comparing whole tracks takes seconds on a norns, and a routine that is late
// shortens its next waits to catch up; an answer from the server ends that.
var check = { |label, cond|
	if(cond.not) { failures.add(label) };
	("  " ++ if(cond) { "ok   " } { "FAIL " } ++ label).postln;
	FxRack.server.sync;
};

"SC_JACK_DEFAULT_INPUTS".setenv("");   // local
"SC_JACK_DEFAULT_OUTPUTS".setenv("");   // local
if("which pw-jack > /dev/null".systemCmd == 0) { Server.program = "exec pw-jack scsynth" } { Server.program = "exec scsynth" };   // local
Server.default.options.sampleRate = 48000;   // local


// a step that never answers must not hold up the run
SystemClock.sched(110, { "TAPE FAILED: timed out".postln; 1.exit });   // local
fork { try {
	var s, tape, dir, src, half, events = List.new, a, b, c, d, x, y, cap, capBuf, first;
	var grab = { |buf| var data; buf.loadToFloatArray(action: { |arr| data = arr }); data };   // inline, in a routine
	var track = { |i| grab.(tape.bufs[i - 1]) };
	var peak = { |arr, from = 0, to| arr.copyRange(from, to ? (arr.size - 1)).abs.maxItem };
	var settle = { 0.1.wait; s.sync; while { events.reverse.detect({ |e| e[0] == \busy }) == [\busy, 1] } { 0.02.wait }; 0.05.wait };
	var last = { |name| events.reverse.detect { |e| e[0] == name } };
	// largest difference of y from gain * x, away from the take's edges
	var differs = { |x, y, gain, from, to| (from..to).collect { |i| (y[i] - (x[i] * gain)).abs }.maxItem };
	var maxStep = { |arr| var m = 0; (1..arr.size - 1).do { |i| m = max(m, (arr[i] - arr[i - 1]).abs) }; m };

	Server.default.bootSync;   // local
	FxRack.ensure;
	while { FxRack.ready.not } { 0.1.wait };
	s = FxRack.server;
	FxTape.addDefs(s);
	SynthDef(\tapeSrc, { |out, gate = 1, amp = 0.2, freq = 220|
		Out.ar(out, SinOsc.ar([freq, freq * 1.5], 0, amp) * EnvGen.kr(Env.asr(0.02, 1, 0.02, \sine), gate, doneAction: 2));
	}).send(s);
	// stands in for an effect in the rack
	SynthDef(\tapeHalf, { ReplaceOut.ar(0, In.ar(0, 2) * 0.5) }).send(s);
	SynthDef(\tapeLate, { ReplaceOut.ar(0, In.ar(0, 2) * (Sweep.ar(0, 1) > 0.4)) }).send(s);
	SynthDef(\tapeCap, { |buf| RecordBuf.ar(In.ar(0, 2), buf, loop: 0, doneAction: 2) }).send(s);
	s.sync;

	dir = Platform.defaultTempDir +/+ "fx tape's test";
	("rm -rf" + dir.shellQuote).systemCmd;
	File.mkdir(dir);
	tape = FxTape(s);
	tape.onEvent = { |...e| events.add(e) };
	tape.open(dir, 2);
	settle.();
	check.("a blank tape opens", tape.isOpen and: { tape.frames == 96000 } and: { peak.(track.(1)) == 0 });

	tape.record;
	check.("with no track armed it does not record", tape.recording.not and: { last.(\note).notNil });

	// a single track takes the mean of both sides, a pair the sides
	src = Synth(\tapeSrc, [], FxRack.group, \addBefore);
	0.5.wait;
	x = last.(\input);
	check.("the input is metered with the tape stopped (left %, right %, mean %)".format(*x[1..3].round(0.01)),
		(x[1] - 0.2).abs < 0.03 and: { (x[2] - 0.2).abs < 0.03 } and: { x[3] > 0.1 });
	tape.arm([1]);
	tape.record;
	check.("record starts the tape", tape.playing and: { tape.recording });
	0.6.wait;
	tape.punchOut;
	0.3.wait;
	check.("a punch-out leaves it playing", tape.playing and: { tape.recording.not });
	settle.();
	tape.stop;
	a = track.(1);
	x = a.size - 1 - a.reverse.detectIndex { |v| v != 0 };
	check.("a take is on its track only (peak %, % s)".format(peak.(a).round(0.01), (x / 48000).round(0.01)),
		(peak.(a) > 0.15) and: { (x - 28800).abs < 6000 } and: { peak.(track.(2)) == 0 });
	check.("with smooth edges", maxStep.(a) < 0.02);
	check.("and in a file of its own, with none left over", File.exists(dir +/+ "1.wav") and: { File.exists(dir +/+ "1.new.wav").not }
		and: { File.exists(dir +/+ "2.wav").not });
	x = SoundFile.openRead(dir +/+ "1.wav");
	check.("a mono file of the tape's length", x.numChannels == 1 and: { x.numFrames == 96000 });
	x.close;

	tape.play(0);
	tape.arm([1, 2]);
	tape.record;
	1.wait;
	tape.stop;
	settle.();
	a = track.(1); b = track.(2);
	check.("a pair records in stereo", (peak.(a) - 0.2).abs < 0.01 and: { (peak.(b) - 0.2).abs < 0.01 }
		and: { differs.(a, b, 1, 10000, 20000) > 0.1 });
	src.set(\gate, 0);
	0.1.wait;

	// print track 1 onto itself through the rack
	half = Synth(\tapeHalf, [], FxRack.insertGroup);
	tape.setTrack(1, \return, 1);
	tape.setTrack(2, \return, 0);
	tape.arm([1]);
	tape.play(0);
	0.1.wait;
	tape.record;
	0.5.wait;
	tape.punchOut;
	settle.();
	tape.stop;
	c = track.(1);
	x = differs.(a, c, 0.5, 10000, 24000);
	check.("printing a track onto itself applies the rack and keeps its place (error %)".format(x.round(1e-7)), x < 1e-5);
	check.("outside the take nothing changed", differs.(a, c, 1, 0, 3000) == 0 and: { differs.(a, c, 1, 40000, 95999) == 0 });
	check.("nor on the other track", differs.(b, track.(2), 1, 0, 95999) == 0);

	tape.undo;
	settle.();
	check.("undo brings the track back", differs.(a, track.(1), 1, 0, 95999) == 0);
	tape.undo;
	settle.();
	check.("and a second undo the take", differs.(c, track.(1), 1, 0, 95999) == 0);
	tape.undo;
	settle.();

	// 1 + 2 through the rack to 3 + 4
	tape.setTrack(2, \return, 1);
	tape.setTrack(1, \pan, -1);
	tape.setTrack(2, \pan, 1);
	tape.arm([3, 4]);
	tape.play(0);
	0.1.wait;
	tape.record;
	0.5.wait;
	tape.stop;
	settle.();
	x = differs.(a, track.(3), 0.5, 10000, 24000);
	y = differs.(b, track.(4), 0.5, 10000, 24000);
	check.("1 + 2 through the rack to 3 + 4 keeps the sides apart (errors %, %)".format(x.round(1e-7), y.round(1e-7)), max(x, y) < 1e-5);
	tape.undo;
	settle.();
	check.("undoing the first take of a track leaves it blank", peak.(track.(3)) == 0 and: { File.exists(dir +/+ "3.wav").not });
	half.free;

	tape.erase([1]);
	settle.();
	check.("erase blanks a track, file and all", peak.(track.(1)) == 0 and: { File.exists(dir +/+ "1.wav").not });
	tape.undo;
	settle.();
	check.("and undo brings it back", differs.(a, track.(1), 1, 0, 95999) == 0 and: { File.exists(dir +/+ "1.wav") });
	("rm -rf" + (dir ++ " 2").shellQuote).systemCmd;
	tape.rename(dir ++ " 2");
	settle.();
	check.("a renamed tape takes its files along", tape.dir == (dir ++ " 2") and: { File.exists(dir ++ " 2/1.wav") }
		and: { File.exists(dir).not } and: { last.(\renamed).notNil });
	tape.rename(dir);
	settle.();

	// lift a piece of 1 + 2, and drop it elsewhere
	tape.lift([1, 2], 0.2, 0.4);
	settle.();
	c = track.(1);
	check.("lift leaves silence behind and the rest alone", peak.(c, 9600, 19199) == 0
		and: { differs.(a, c, 1, 0, 9600 - 257) == 0 } and: { differs.(a, c, 1, 19200 + 257, 95999) == 0 });
	check.("without clicks at the cuts (step %)".format(maxStep.(c).round(0.001)), maxStep.(c) < 0.02);
	tape.drop([3, 4], 1);
	settle.();
	c = track.(3); d = track.(4);
	x = (0..9599).collect { |i| max((c[48000 + i] - a[9600 + i]).abs, (d[48000 + i] - b[9600 + i]).abs) }.maxItem;
	check.("drop puts it on other tracks, sample for sample (error %)".format(x), x == 0 and: { peak.(c, 0, 47700) == 0 });
	tape.drop([3, 4], 1.2);
	settle.();
	c = track.(3);
	check.("a second one joins it without a gap or a click (step %)".format(maxStep.(c).round(0.001)), maxStep.(c) < 0.03
		and: { peak.(c, 57600 - 220, 57600) > 0.02 });
	tape.undo;
	settle.();
	check.("undo takes back one drop", peak.(track.(3), 57600 + 257, 95999) == 0 and: { peak.(track.(3), 48000, 57599) > 0.1 });
	tape.drop([1], 0);
	0.05.wait;
	check.("a stereo clip does not go on one track", last.(\note)[1].asString.contains("stereo"));
	tape.lift([3], 1.05, 1.1, 0);
	settle.();
	check.("a copy leaves the tape as it was", tape.clip.size == 1 and: { peak.(track.(3), 48000, 57599) > 0.1 });
	tape.drop([3, 4], 1.95);
	settle.();
	check.("one track's clip fills a pair, cut off at the end of the tape", peak.(track.(3), 93800, 95999) > 0.05
		and: { differs.(track.(3), track.(4), 1, 93600, 95999) == 0 });
	tape.erase([3, 4]);
	tape.lift([1, 2], 0.2, 0.21, 0);
	tape.erase([1, 2]);
	settle.();
	// as before for what follows
	tape.undo;
	settle.();
	a = track.(1);

	// a direct track is heard but not recorded
	[1, 2].do { |t| tape.setTrack(t, \return, 2) };
	capBuf = Buffer.alloc(s, 48000, 2);
	s.sync;
	tape.arm([3]);
	tape.play(0);
	cap = Synth(\tapeCap, [\buf, capBuf], FxRack.group, \addAfter);
	0.1.wait;
	tape.record;
	0.2.wait;
	tape.play(0.5);   // a jump: ends the take
	check.("a jump ends the take", tape.recording.not and: { tape.playing });
	0.3.wait;
	tape.stop;
	0.6.wait;
	settle.();
	d = grab.(capBuf).clump(2).flop[0];
	check.("a direct track is heard (peak %) but not recorded (peak %)".format(peak.(d).round(0.01), peak.(track.(3)).round(1e-6)),
		(peak.(d) - 0.2).abs < 0.02 and: { peak.(track.(3)) < 1e-6 });
	check.("nor in the input meter", last.(\input)[1] < 0.001);
	check.("play, jump and stop do not click (step %)".format(maxStep.(d).round(0.001)), maxStep.(d) < 0.02);
	capBuf.free;

	// a take that waits for a signal
	tape.arm([3]);
	tape.record(0.3, 0.05);
	0.3.wait;
	check.("armed, the tape stands still and records nothing", tape.waiting and: { tape.playing.not } and: { tape.recording.not }
		and: { tape.position == 14400 });
	tape.punchOut;
	0.1.wait;
	check.("and can be called off", tape.waiting.not and: { peak.(track.(3)) == 0 } and: { last.(\busy) == [\busy, 0] });
	tape.record(0.3, 0.05);
	0.3.wait;
	src = Synth(\tapeSrc, [], FxRack.group, \addBefore);
	0.4.wait;
	check.("a signal starts it", tape.waiting.not and: { tape.playing } and: { tape.recording });
	tape.stop;
	src.set(\gate, 0);
	settle.();
	d = track.(3);
	x = d.detectIndex { |v| v.abs > 0.02 } - 14400;
	check.("from where the tape stood, on the first sound (% samples in)".format(x), (x >= 0) and: { x < 480 }
		and: { peak.(d, 0, 14399) == 0 });
	// the source fades out longer than the take, so its last sample is the take's
	x = (last.(\punched)[1] * 48000) - (d.size - 1 - d.reverse.detectIndex { |v| v.abs > 1e-7 });
	check.("and tells exactly where it ended (off by % samples)".format(x.round), x.abs < 200);
	tape.undo;
	settle.();
	// the source comes before the tape's own synths, and the rack holds it back
	tape.record(0.3, 0.05);
	0.2.wait;
	x = Synth(\tapeLate, [], FxRack.postGroup, \addBefore);
	src = Synth(\tapeSrc, [], RootNode(s), \addToHead);
	0.7.wait;
	tape.stop;
	src.set(\gate, 0);
	x.free;
	settle.();
	x = (track.(3).detectIndex { |v| v.abs > 0.02 } ? 0) - 14400;
	check.("a sound the rack holds back does not start the tape early (% samples in)".format(x), (x >= 0) and: { x < 480 });
	tape.undo;
	settle.();
	tape.play(0);
	tape.record(nil, 0.05);
	0.3.wait;
	check.("a tape that plays goes on while the take waits", tape.playing and: { tape.waiting });
	src = Synth(\tapeSrc, [], FxRack.group, \addBefore);
	0.3.wait;
	tape.stop;
	src.set(\gate, 0);
	settle.();
	d = track.(3);
	x = d.detectIndex { |v| v.abs > 0.02 };
	check.("and punches in with the sound (at % s)".format((x / 48000).round(0.01)), (x - 14400).abs < 4800);
	tape.undo;
	settle.();

	// adding keeps what was there
	src = Synth(\tapeSrc, [\amp, 0.1, \freq, 330], FxRack.group, \addBefore);
	0.1.wait;
	tape.arm([1, 2]);
	tape.add = 1;
	tape.play(0);
	0.1.wait;
	tape.record;
	0.5.wait;
	tape.stop;
	settle.();
	c = track.(1);
	check.("add keeps the old sound under the new (peak %)".format(peak.(c, 10000, 24000).round(0.01)),
		(peak.(c, 10000, 24000) - 0.3).abs < 0.03);
	tape.undo;
	settle.();
	tape.add = 0;

	// machines: a quiet tone keeps its level, a loud one is squashed
	src.set(\gate, 0);
	tape.colour = \tape;
	[\drive, 1.5, \asym, 0.1, \emph, 4, \recLp, 15000, \low, 30].pairsDo { |k, v| tape.setTone(k, v) };
	x = [0.02, 0.8].collect { |amp|
		src = Synth(\tapeSrc, [\amp, amp, \freq, 330], FxRack.group, \addBefore);
		tape.arm([3, 4]);
		tape.play(0);
		tape.record;
		0.5.wait;
		tape.stop;
		src.set(\gate, 0);
		settle.();
		c = track.(3);
		peak.(c, 9600, 19200) / amp;
	};
	check.("a machine keeps quiet sounds (%) and saturates loud ones (%)".format(*x.round(0.01)),
		(x[0] - 1).abs < 0.12 and: { x[1] < 0.8 });
	check.("without clicks (step %)".format(maxStep.(c).round(0.001)), maxStep.(c) < 0.08);
	tape.setTrack(3, \return, 1);
	tape.setTrack(4, \return, 0);
	// what the tape plays, by bouncing it to track 1 with a clean record side
	y = { |...pairs|
		pairs.pairsDo { |k, v| tape.setTone(k, v) };
		[\drive, 0.01, \asym, 0, \emph, 0, \recLp, 20000, \low, 5].pairsDo { |k, v| tape.setTone(k, v) };
		tape.arm([1]);
		tape.play(0);
		tape.record;
		0.5.wait;
		tape.stop;
		settle.();
		track.(1);
	};
	d = y.();
	x = differs.(c, d, 1, 9600, 19200);
	check.("a machine with everything at zero plays the tape in place (error %)".format(x.round(0.001)), x < 0.09);
	first = y.(\wow, 40, \flutter, 2);
	x = differs.(d, first, 1, 4800, 19200);
	check.("wow moves it about (difference %)".format(x.round(0.01)), x > 0.1 and: { maxStep.(first) < 0.08 });
	tape.arm([3]);
	tape.play(0);
	0.1.wait;
	tape.record;
	0.4.wait;
	tape.stop;
	settle.();
	x = differs.(c, track.(3), 1, 9600, 19200);
	check.("but not a track that is printed onto itself (error %)".format(x.round(0.001)), x < 0.09);
	tape.setTrack(3, \return, 0);
	tape.setTrack(4, \return, 0);
	tape.erase([2]);
	settle.();
	tape.setTrack(2, \return, 1);
	first = y.(\wow, 0, \flutter, 0, \hiss, 0.01);
	check.("a blank track hisses (peak %)".format(peak.(first, 9600, 19200).round(0.001)),
		(peak.(first, 9600, 19200) > 0.001) and: { peak.(first, 9600, 19200) < 0.02 });
	[1, 2, 3, 4].do { |t| tape.setTrack(t, \return, 2) };
	tape.setTone(\hiss, 0);

	// the disc: coded on recording, and it skips
	src = Synth(\tapeSrc, [\freq, 330], FxRack.group, \addBefore);
	tape.colour = \disc;
	tape.arm([3, 4]);
	tape.play(0);
	tape.record;
	0.5.wait;
	tape.stop;
	settle.();
	c = track.(3);
	check.("the disc keeps the level (peak %) and does not click (step %)".format(peak.(c, 9600, 19200).round(0.001), maxStep.(c).round(0.001)),
		(peak.(c, 9600, 19200) - 0.2).abs < 0.02 and: { maxStep.(c) < 0.03 });
	src.set(\amp, 0.8);
	tape.setTone(\recGain, 4);
	tape.play(0);
	tape.record;
	0.5.wait;
	tape.stop;
	src.set(\gate, 0);
	settle.();
	x = peak.(track.(3), 9600, 19200);
	check.("but it has a hard ceiling (%)".format(x.round(0.01)), x < 0.32);
	tape.undo;
	settle.();
	tape.setTone(\recGain, 1);
	tape.setTrack(3, \return, 1);
	tape.setTrack(4, \return, 0);
	y = {
		[\coarse, 0, \coarseHigh, 0, \recLp, 20000].pairsDo { |k, v| tape.setTone(k, v) };
		tape.arm([1]);
		tape.play(0);
		tape.record;
		0.5.wait;
		tape.stop;
		settle.();
		track.(1);
	};
	x = differs.(c, y.(), 1, 9600, 19200);
	check.("a good disc plays in place (error %)".format(x.round(0.001)), x < 0.05);
	tape.setTone(\skips, 30);
	d = y.();
	// no skip is over before 1000, and one ends the search for others for 0.5 s
	x = differs.(c, d, 1, 1000, 19200);
	check.("a bad one skips (difference %) without clicks (step %, peak %, whole track %)".format(x.round(0.01), maxStep.(d).round(0.001),
		peak.(d, 0, 19200).round(0.001), peak.(d).round(0.001)),
		x > 0.1 and: { maxStep.(d) < 0.03 } and: { peak.(d, 0, 19200) < 0.22 });
	// a skip is under way when the take begins
	tape.setTone(\skips, 1000);
	tape.setTone(\stuck, 8);
	tape.arm([3]);
	tape.play(0);
	0.1.wait;
	tape.record;
	0.4.wait;
	tape.stop;
	settle.();
	x = differs.(c, track.(3), 1, 9600, 19200);
	check.("but not on a track that is printed onto itself (error %)".format(x.round(0.001)), x < 0.05);
	[3, 4].do { |t| tape.setTrack(t, \return, 2) };
	tape.colour = \none;
	src = Synth(\tapeSrc, [\amp, 0.1, \freq, 330], FxRack.group, \addBefore);

	// speed: what is where, by counting how often a tone goes up through zero
	src.set(\gate, 0);
	[1, 2, 3, 4].do { |t| tape.setTrack(t, \return, 0) };
	first = { |arr, from, to| var n = 0; (from..to).do { |i| if((arr[i] <= 0) and: { arr[i + 1] > 0 }) { n = n + 1 } }; n / (to - from + 1) * 48000 };
	c = FloatArray.fill(96000, { |i| sin(i * 2pi * 240 / 48000) * (0.05 + (i / 96000 * 0.15)) });   // 240 Hz, getting louder
	tape.bufs[2].loadCollection(c);
	s.sync;
	y = { |speed, at, secs|   // print track 3 to track 1 at a speed
		tape.stop;
		settle.();
		tape.bufs[0].zero;
		tape.speed = speed;
		tape.setTrack(3, \return, 1);
		tape.arm([1]);
		tape.play(at);
		tape.record;
		secs.wait;
		tape.stop;
		settle.();
		tape.setTrack(3, \return, 0);
		track.(1);
	};
	[[0.5, 0, 0.8], [1.7, 0, 0.6], [-1, 1.5, 0.6], [-0.6, 1.5, 0.95], [2, 0, 0.5]].do { |x|
		var from = if(x[0] > 0) { 4800 } { 48000 }, to = if(x[0] > 0) { 14400 } { 62400 }, e;
		d = y.(*x);
		e = differs.(c, d, 1, from, to);
		check.("at speed % a track is printed where it was (error %, step %)".format(x[0], e.round(0.0001), maxStep.(d).round(0.001)),
			(e < 0.002) and: { maxStep.(d) < 0.02 });
	};
	tape.speed = 0.5;
	src = Synth(\tapeSrc, [\freq, 240], FxRack.group, \addBefore);
	tape.arm([1, 2]);
	tape.play(0);
	tape.record;
	0.6.wait;
	src.set(\gate, 0);
	tape.stop;
	settle.();
	x = track.(1);
	check.("a take at half speed holds twice the pitch (% ups)".format(first.(x, 2400, 11999).round), (first.(x, 2400, 11999) - 480).abs < 25);
	tape.speed = 1;
	tape.setTrack(3, \return, 1);
	capBuf = Buffer.alloc(s, 48000, 2);
	s.sync;
	tape.play(0.1);
	0.05.wait;
	cap = Synth(\tapeCap, [\buf, capBuf], FxRack.postGroup, \addToTail);
	0.2.wait;
	tape.speed = 0.5;
	0.3.wait;
	tape.speed = -1;
	0.35.wait;
	x = tape.position;
	0.2.wait;
	tape.stop;
	s.sync;
	d = grab.(capBuf).clump(2).collect(_[0]);
	check.("the speed changes while it plays without a click (step %), pitch % then %".format(maxStep.(d.copyRange(1000, 47000)).round(0.001),
		first.(d, 1000, 8000).round, first.(d, 18000, 23000).round),
		(maxStep.(d.copyRange(1000, 47000)) < 0.012) and: { (first.(d, 1000, 8000) - 240).abs < 12 } and: { (first.(d, 18000, 23000) - 120).abs < 15 });
	check.("and it runs backwards", tape.position < x);
	tape.play(0.2);
	0.5.wait;
	check.("to the start, where it stops", tape.playing.not and: { tape.position == 0 });
	capBuf.free;
	tape.speed = 1;
	tape.setTrack(3, \return, 0);
	[1, 2, 3, 4].do { |t| tape.setTrack(t, \return, 2) };
	src = Synth(\tapeSrc, [\amp, 0.1, \freq, 330], FxRack.group, \addBefore);

	// every report counts: Lua draws a take from them
	[1, 0.5, -1].do { |speed|
		tape.speed = speed;
		y = events.size;
		tape.play(1);
		0.2.wait;
		tape.stop;
		0.05.wait;
		x = events.copyToEnd(y).select { |e| e[0] == \pos }.collect(_[1]);
		check.("at speed % no position is reported from before the start (% to %)".format(speed, x.minItem.round(0.01), x.maxItem.round(0.01)),
			x.notEmpty and: { if(speed > 0) { x.minItem >= 1 } { x.maxItem <= 1 and: { x.minItem > 0.7 } } });
	};
	tape.speed = 1;

	// click and count in: 0.15 s to the beat, 3 to the bar
	src.set(\gate, 0);
	settle.();
	tape.erase([1, 2]);
	settle.();
	tape.setTempo(400, 3);
	tape.setClick(0, 0.5);
	capBuf = Buffer.alloc(s, 96000, 2);
	s.sync;
	// where clicks begin in what is heard: loud after 50 ms of silence
	first = { |arr| var out = List.new, quiet = 0; arr.do { |v, i| if(v.abs > 0.01) { if(quiet > 2400) { out.add(i) }; quiet = 0 } { quiet = quiet + 1 } }; out };
	tape.arm([1]);
	cap = Synth(\tapeCap, [\buf, capBuf], RootNode(s), \addToTail);
	s.sync;
	tape.record(0.3, nil, 3);
	check.("counting in, the tape stands still", tape.waiting and: { tape.playing.not });
	0.2.wait;
	src = Synth(\tapeSrc, [\amp, 0.2, \freq, 330], FxRack.group, \addBefore);
	0.6.wait;
	x = tape.recording;
	tape.stop;
	src.set(\gate, 0);
	settle.();
	d = track.(1);
	y = d.detectIndex { |v| v.abs > 0.0001 };
	check.("then the take runs from where it stood (from %)".format(y), x and: { (y - 14400).abs < 300 } and: { peak.(d, 0, 14300) == 0 });
	cap.free;
	[1, 2, 3, 4].do { |t| tape.setTrack(t, \return, 0) };
	// the click on, and nothing else to hear; from a bar's first beat
	tape.erase([1]);
	settle.();
	0.5.wait;
	capBuf.zero;
	tape.setClick(1, 0.5);
	s.sync;
	cap = Synth(\tapeCap, [\buf, capBuf], RootNode(s), \addToTail);
	s.sync;
	0.06.wait;
	tape.record(0.45, nil, 3);
	1.1.wait;
	tape.stop;
	settle.();
	check.("the click is in no take (peak %)".format(peak.(track.(1))), peak.(track.(1)) == 0);
	d = grab.(capBuf).clump(2).collect(_[0]);
	x = first.(d);
	y = x.differentiate.drop(1);
	check.("count and click are one even beat (%)".format(y), (x.size >= 6) and: { y.every { |v| (v - 7200).abs < 200 } });
	// the first of a bar is higher: count its ups
	y = x.keep(6).collect { |i| var n = 0; (i..i + 480).do { |k| if((d[k] <= 0) and: { d[k + 1] > 0 }) { n = n + 1 } }; n };
	check.("with every third one higher (%)".format(y), (y[0] > (y[1] + 3)) and: { y[3] > (y[4] + 3) } and: { y[0] == y[3] });
	cap.free;
	capBuf.zero;
	s.sync;
	0.3.wait;
	tape.speed = -0.5;
	cap = Synth(\tapeCap, [\buf, capBuf], RootNode(s), \addToTail);
	s.sync;
	0.06.wait;
	tape.play(1.2);
	1.3.wait;
	tape.stop;
	s.sync;
	y = first.(grab.(capBuf).clump(2).collect(_[0])).differentiate.drop(1);
	check.("at half speed backwards it takes twice as long (%)".format(y), (y.size >= 2) and: { y.every { |v| (v - 14400).abs < 200 } });
	tape.speed = 1;
	[1, 2, 3, 4].do { |t| tape.setTrack(t, \return, 2) };
	tape.setClick(0, 0.5);

	// punching in and out on lines 0.15 s apart
	src = Synth(\tapeSrc, [\amp, 0.2, \freq, 3000], FxRack.group, \addBefore);
	[[1, 0], [-1, 1.9], [0.7, 0]].do { |p|
		tape.speed = p[0];
		tape.erase([1]);
		settle.();
		tape.arm([1]);
		tape.play(p[1]);
		0.2.wait;
		tape.record(nil, nil, 0, 0.15);
		x = tape.waiting;
		0.35.wait;
		x = x and: { tape.recording };
		tape.punchOutAt(0.15);
		s.sync;
		x = x and: { tape.recording };
		0.3.wait;
		x = x and: { tape.recording.not } and: { tape.playing };
		tape.stop;
		settle.();
		d = track.(1);
		y = [d.detectIndex { |v| v.abs > 0.0005 }, d.size - 1 - d.reverse.detectIndex { |v| v.abs > 0.0005 }] / 7200;
		check.("at speed % a take begins and ends on lines (%)".format(p[0], y.round(0.001)),
			x and: { y.every { |v| (v - v.round).abs < 0.03 } } and: { y[1].round > y[0].round });
	};
	tape.speed = 1;
	// round a loop, each pass a layer: its seam stays clean
	tape.erase([1]);
	settle.();
	tape.setLoop(1, 0.3, 0.9);
	tape.play(0.3);
	0.1.wait;
	tape.record(nil, nil, 0, 0.6);
	0.8.wait;
	x = tape.recording;
	tape.punchOutAt(0.6);
	0.7.wait;
	check.("a take of one loop ends by itself", x and: { tape.recording.not } and: { tape.playing });
	tape.stop;
	settle.();
	tape.setLoop(0, 0, 2);
	d = track.(1);
	y = [d.detectIndex { |v| v.abs > 0.0005 }, d.size - 1 - d.reverse.detectIndex { |v| v.abs > 0.0005 }];
	check.("filling the loop and nothing else (% to %)".format(*y), (y[0] - 14400).abs < 200 and: { (y[1] - 43200).abs < 200 });
	src.set(\gate, 0);
	tape.erase([1]);
	settle.();
	capBuf.free;
	src = Synth(\tapeSrc, [\amp, 0.1, \freq, 330], FxRack.group, \addBefore);

	tape.setLoop(1, 0.5, 0.8);
	tape.play(0);
	0.75.wait;
	check.("a loop holds the position inside it (at %)".format((tape.position / 48000).round(0.01)),
		tape.playing and: { tape.position >= 24000 } and: { tape.position < 38400 });
	tape.setLoop(0, 0, 2);
	tape.play(1.8);
	0.4.wait;
	check.("without a loop it stops at the end and goes back", tape.playing.not and: { tape.position == 0 } and: { last.(\playing) == [\playing, 0] });

	// recording up to the end, then a script that ends during a take
	tape.arm([4]);
	tape.play(1.6);
	tape.record;
	0.6.wait;
	settle.();
	check.("the end of the tape ends the take", tape.recording.not and: { peak.(track.(4)) > 0.09 });
	tape.arm([3]);
	tape.play(0);
	tape.record;
	0.4.wait;
	first = track.(1);
	tape.free;
	tape = FxTape(s);
	tape.onEvent = { |...e| events.add(e) };
	tape.open(dir, 2);
	1.wait;
	settle.();
	check.("a take running when the tape is freed is saved, and the next one loads it (peak %)".format(peak.(track.(3)).round(0.01)),
		(peak.(track.(3)) > 0.09) and: { differs.(first, track.(1), 1, 0, 95999) == 0 });
	src.set(\gate, 0);
	tape.free;
	0.5.wait;
	x = events.select { |e| e[0] == \note }.size;
	check.("nothing complained along the way", x == 2);
	("rm -rf" + dir.shellQuote).systemCmd;

	if(failures.isEmpty) { "TAPE PASS".postln } { ("TAPE FAILED: " ++ failures.size).postln };
	s.quit;   // local
	0.5.wait;   // local
	(if(failures.isEmpty) { 0 } { 1 }).exit;   // local
} { |err| err.reportError;
	"TAPE FAILED: error".postln;
	1.exit   // local
} };
)
