// The rest of the tape (FxTape): slide, lift all and merge, chop and break, moving
// the loop along, and the speed during a take. On a server of its own port, so it
// can run next to tape_test.
//
//   test/run_sc.sh tape_edit_test
(
var failures = List.new;
var check = { |label, cond|
	if(cond.not) { failures.add(label) };
	("  " ++ if(cond) { "ok   " } { "FAIL " } ++ label).postln;
	FxRack.server.sync;
};

"SC_JACK_DEFAULT_INPUTS".setenv("");   // local
"SC_JACK_DEFAULT_OUTPUTS".setenv("");   // local
if("which pw-jack > /dev/null".systemCmd == 0) { Server.program = "exec pw-jack scsynth" } { Server.program = "exec scsynth" };   // local
Server.default = Server(\edit, NetAddr("127.0.0.1", 57190));   // local
Server.default.options.sampleRate = 48000;   // local

SystemClock.sched(80, { "TAPE EDIT FAILED: timed out".postln; 1.exit });   // local
fork { try {
	var s, tape, dir, events = List.new, a, b, c, d, x, y, src, ramp, capBuf;
	var grab = { |buf| var data; buf.loadToFloatArray(action: { |arr| data = arr }); data };
	var track = { |i| grab.(tape.bufs[i - 1]) };
	var peak = { |arr, from = 0, to| arr.copyRange(from, to ? (arr.size - 1)).abs.maxItem };
	var settle = { 0.1.wait; s.sync; while { events.reverse.detect({ |e| e[0] == \busy }) == [\busy, 1] } { 0.02.wait }; 0.05.wait };
	var maxStep = { |arr| arr.differentiate.drop(1).abs.maxItem };
	// put a signal on a track, as if it had been recorded there
	// (through a file: WSL drops large packets)
	var fill = { |t, f|
		var done = false;
		tape.bufs[t - 1].loadCollection(FloatArray.fill(96000, f), action: { done = true });
		while { done.not } { 0.01.wait };
		s.sync;
	};
	// the main bus behind the rack, left side
	var capture = { |secs, during|
		var buf = Buffer.alloc(s, secs * 48000, 2);
		s.sync;
		Synth(\editCap, [\buf, buf], RootNode(s), \addToTail);
		during.value;
		(secs + 0.1).wait;
		d = grab.(buf).clump(2).flop[0].as(FloatArray);
		buf.free;
		d
	};
	var ups = { |arr| var n = 0; (1..arr.size - 1).do { |i| if(arr[i - 1] <= 0 and: { arr[i] > 0 }) { n = n + 1 } }; n };

	Server.default.bootSync;   // local
	FxRack.ensure;
	while { FxRack.ready.not } { 0.1.wait };
	s = FxRack.server;
	FxTape.addDefs(s);
	SynthDef(\editSrc, { |out, gate = 1, amp = 0.2, freq = 1000|
		Out.ar(out, SinOsc.ar(freq, 0, amp) ! 2 * EnvGen.kr(Env.asr(0.02, 1, 0.02, \sine), gate, doneAction: 2));
	}).send(s);
	SynthDef(\editEcho, { var x = In.ar(0, 2); ReplaceOut.ar(0, x + (DelayN.ar(x, 0.5, 0.3) * 0.5)) }).send(s);
	SynthDef(\editCap, { |buf| RecordBuf.ar(In.ar(0, 2), buf, loop: 0, doneAction: 2) }).send(s);
	s.sync;
	dir = Platform.defaultTempDir +/+ "fx tape edit's test";
	("rm -rf" + dir.shellQuote).systemCmd;
	File.mkdir(dir);
	tape = FxTape(s);
	tape.onEvent = { |...e| events.add(e) };
	tape.open(dir, 2);
	settle.();

	// slide: a take from 0.5 to 1.0 goes on by 0.1, over a part of itself
	ramp = { |i| if(i.inclusivelyBetween(24000, 47999)) { (i - 24000 + 1) / 48000 } { 0 } };
	fill.(1, ramp); fill.(2, { 0.25 });
	tape.slide([1], 0.5, 1.0, 0.6);
	settle.();
	a = track.(1);
	x = (29100..52500).collect { |i| (a[i] - ramp.(i - 4800)).abs }.maxItem;
	check.("slide moves a take, sample for sample (error %)".format(x), x < 1e-6);
	check.("and leaves silence behind it and nothing else changed",
		peak.(a, 0, 28500) == 0 and: { peak.(a, 53100, 95999) == 0 } and: { track.(2).every { |v| v == 0.25 } });
	tape.undo;
	settle.();
	check.("one undo takes it all back", peak.(track.(1), 0, 95999) == 0);   // the file before: blank

	// all four tracks at once
	[0.1, 0.2, 0.3, 0.4].do { |v, i| fill.(i + 1, { v }) };
	tape.lift([1, 2, 3, 4], 0.5, 1.0);
	settle.();
	check.("lift all takes four tracks", tape.clip.size == 4 and: { (1..4).every { |t| peak.(track.(t), 24000, 47999) == 0 } });
	tape.drop([1], 1.2);
	settle.();
	x = (1..4).collect { |t| track.(t).copyRange(58000, 81000) };
	check.("and drop puts them back on all four", x.every { |t, i| (t.minItem - ((i + 1) / 10)).abs < 1e-6 and: { (t.maxItem - ((i + 1) / 10)).abs < 1e-6 } });

	// merged: levels and pans count
	tape.setTrack(1, \pan, -1); tape.setTrack(2, \pan, 1); tape.setTrack(3, \level, 0.5); tape.setTrack(4, \level, 0);
	tape.drop([3, 4], 0.5, true);
	settle.();
	x = [track.(3)[36000], track.(4)[36000]];
	check.("merge drop mixes them onto a pair (left %, right %)".format(*x.round(0.001)), (x[0] - 0.25).abs < 1e-5 and: { (x[1] - 0.35).abs < 1e-5 });
	tape.drop([1], 0.5, true);
	settle.();
	x = track.(1);
	check.("or onto one track (%)".format(x[36000].round(0.001)), (x[36000] - 0.3).abs < 1e-5 and: { (x[10000] - 0.1).abs < 1e-6 });
	check.("leaving no files behind", (dir +/+ "*").pathMatch.every { |p| p.contains("clip").not and: { p.contains("mix").not } });
	4.do { |i| tape.setTrack(i + 1, \pan, 0); tape.setTrack(i + 1, \level, 1) };

	// chop: a tone that is higher in every tenth of a second
	(2..4).do { |t| fill.(t, { 0 }) };
	fill.(1, { |i| sin(2pi * i * (i div: 4800 + 1) * 200 / 48000) * 0.3 });
	d = capture.(1, { tape.play(0); 0.25.wait; tape.setChop(1, 0.1); 0.4.wait; tape.setChop(0, 0.1) });
	tape.stop;
	x = (0..8).collect { |i| (ups.(d.copyRange(i * 4800, i * 4800 + 4799)) / 20).round(0.1) };
	y = x.round;
	check.("chop repeats a piece and lets go in time (%)".format(x), y.occurrencesOf(3) >= 4 and: { y[8] >= 8 } and: { y.includes(4).not });
	check.("without a click (step %)".format(maxStep.(d).round(0.001)), maxStep.(d) < 0.1);
	tape.speed = -1;
	d = capture.(0.8, { tape.play(1); 0.2.wait; tape.setChop(1, 0.1); 0.3.wait; tape.setChop(0, 0.1) });
	tape.stop;
	x = (0..7).collect { |i| (ups.(d.copyRange(i * 4800, i * 4800 + 4799)) / 20).round };
	check.("backwards too (%)".format(x), x.occurrencesOf(9) >= 4 and: { x.last <= 4 } and: { x.includes(7).not });
	tape.speed = 1;

	// moved by hand
	fill.(1, { |i| sin(2pi * i * 1000 / 48000) * 0.3 });
	[[0.5, 0.75], [0.75, 0.5], [0.2, 1.9]].do { |p|
		d = capture.(2, { 0.1.wait; tape.scrub(p[0], p[1]) });
		x = ups.(d.select { |v| v.abs > 1e-5 });
		check.("moved from % to % s it is heard, all the way (% ups, peak %) and then silent".format(p[0], p[1], x, peak.(d).round(0.01)),
			(x - ((p[1] - p[0]).abs * 1000)).abs < 15 and: { peak.(d) > 0.05 } and: { peak.(d, 88000) < 0.0001 });
	};
	d = capture.(1.2, { 0.1.wait; 6.do { |i| tape.scrub(i * 0.05 + 0.5, i + 1 * 0.05 + 0.5); 0.1.wait } });
	x = (2..5).collect { |i| ups.(d.copyRange(i * 4800, i * 4800 + 4799)) };
	check.("clicks of an encoder make one movement at their speed (% ups, step %)".format(x, maxStep.(d).round(0.001)),
		x.every { |n| n.inclusivelyBetween(30, 65) } and: { maxStep.(d) < 0.06 });
	tape.scrub(0.5, 1.5);
	0.05.wait;
	tape.play(0);
	x = tape.playing;
	tape.scrub(0.5, 1);
	0.1.wait;
	check.("playing ends it", x and: { tape.playing } and: { tape.position < 9600 });
	tape.stop;

	// break
	d = capture.(0.8, { tape.play(0); 0.2.wait; tape.break = 1; 0.3.wait; tape.break = 0 });
	tape.stop;
	check.("break is silent, and the tape runs on (% ups after)".format(ups.(d.copyRange(28800, 33599))),
		peak.(d, 14400, 20000) < 0.001 and: { peak.(d, 28800, 33599) > 0.25 } and: { ups.(d.copyRange(28800, 33599)) >= 100 });

	// the loop moved along by its length: same place within it
	fill.(1, { |i| i / 96000 });
	tape.setLoop(1, 0.4, 0.8);
	d = capture.(0.9, { tape.play(0.4); 0.25.wait; tape.setLoop(1, 0.8, 1.2) });
	x = d.detectIndex { |v, i| i > 4800 and: { v >= 0.42 } };
	y = d[x + 2000] - d[x - 2000];
	check.("the loop moves along, in step (jump of % s)".format((y * 2 - (4000 / 48000)).round(0.0001)), (y * 2 - (4000 / 48000) - 0.4).abs < 0.0002);
	check.("and goes round there", d.copyRange(x + 2000, d.size - 2000).maxItem < 0.6001 and: { tape.playing });
	tape.stop;
	tape.setLoop(0, 0, 2);

	// the mix as a file
	x = { |name| var f = SoundFile.openRead(dir +/+ name), a; if(f.isNil) { nil } { a = FloatArray.newClear(f.numFrames * 2); f.readData(a); f.close; a.clump(2).flop.collect(_.as(FloatArray)) } };
	(1..4).do { |t| fill.(t, { 0 }) };
	fill.(1, { |i| if(i.inclusivelyBetween(24000, 47999)) { 0.5 } { 0 } });
	fill.(2, { |i| if(i.inclusivelyBetween(24000, 47999)) { 0.25 } { 0 } });
	tape.setTrack(1, \pan, -1); tape.setTrack(2, \pan, 1); tape.setTrack(2, \level, 0.5);
	tape.setClick(1, 0.5);
	b = Synth(\editEcho, [], FxRack.insertGroup);   // 0.3 s late: a tail
	tape.setTrack(1, \return, 1);
	tape.mixdown(dir +/+ "mix.wav", 0.5, 1);
	2.wait;
	settle.();
	a = x.("mix.wav");
	check.("a mix is saved (% s), and the tape has stopped".format(a !? { (a[0].size / 48000).round(0.01) }),
		a.notNil and: { events.any { |e| e == [\mixed, dir +/+ "mix.wav"] } } and: { tape.mixing.not } and: { tape.playing.not });
	check.("it has the levels and pans, and not the click", (a[0][10000] - 0.5).abs < 0.001 and: { (a[1][10000] - 0.125).abs < 0.001 }
		and: { peak.(a[1], 0, 23000) < 0.13 });
	check.("and the tail of the effects, to its end", (peak.(a[0], 26000, 36000) - 0.25).abs < 0.001 and: { a[0].size > 50000 } and: { peak.(a[0], 40000, a[0].size - 1) < 0.001 });
	check.("with nothing left over", (dir +/+ "*.part").pathMatch.isEmpty);

	// longer than the tail may be: that limit counts from the end of the tape
	tape.mixTail = 1;
	(1..4).do { |t| fill.(t, { 0.3 }) };
	tape.setTrack(1, \return, 2);
	tape.mixdown(dir +/+ "long.wav", 0, 1.8);
	2.9.wait;
	settle.();
	a = x.("long.wav");
	y = (4800..85000).collect { |i| a[0][i] };
	check.("a mix longer than the longest tail is whole (% s, % to %)".format((a[0].size / 48000).round(0.01), y.minItem.round(0.001), y.maxItem.round(0.001)),
		a[0].size > 86400 and: { (y.maxItem - y.minItem) < 0.001 });
	tape.mixTail = 10;
	tape.setTrack(1, \return, 1);
	(1..4).do { |t| fill.(t, { 0 }) };

	// a loop: exactly as long, and with the echo of its end in its beginning
	fill.(1, { |i| i / 192000 }); fill.(2, { 0 });
	[[1, 24000], [0.5, 48000], [-1, 24000]].do { |p|
		tape.speed = p[0];
		tape.setLoop(1, 0.5, 1);
		tape.mixdown(dir +/+ "loop.wav", 0.5, 1);
		(1.4 / p[0].abs + 0.3).wait;
		settle.();
		a = x.("loop.wav");
		y = [0.25, 0.75].collect { |v| // dry plus half of what was there 0.3 s before
			var at = (v * p[1]).asInteger, was = (at - 14400).wrap(0, p[1] - 1);
			var place = { |n| if(p[0] > 0) { n * p[0] } { 24000 - n } + 24000 / 192000 };
			(a[0][at] - place.(at) - (place.(was) / 2)).abs };
		check.("at speed % a loop is saved to the sample (% frames, error %)".format(p[0], a[0].size, y.maxItem.round(1e-5)),
			a[0].size == p[1] and: { y.maxItem < 0.0002 } and: { tape.playing.not });
		File.delete(dir +/+ "loop.wav");
	};
	tape.speed = 1;
	tape.setLoop(0, 0, 2);

	// the end of the tape, and calling it off
	tape.mixdown(dir +/+ "end.wav", 1.5, 2);
	1.9.wait;
	settle.();
	a = x.("end.wav");
	check.("a mix up to the end of the tape ends too", a.notNil and: { a[0].size > 38000 } and: { tape.mixing.not });
	tape.mixdown(dir +/+ "off.wav", 0, 2);
	0.4.wait;
	x = tape.mixing;
	tape.stop;
	settle.();
	check.("stopping calls it off", x and: { tape.mixing.not } and: { (dir +/+ "off.wav*").pathMatch.isEmpty } and: { events.last == [\mixing, 0] or: { events.last[0] == \input } });
	tape.setClick(0, 0.5);
	b.free;
	2.do { |i| tape.setTrack(i + 1, \pan, 0); tape.setTrack(i + 1, \level, 1); tape.setTrack(i + 1, \return, 2) };

	// speed during a take
	[0, 1].do { |add|
		(1..4).do { |t| fill.(t, { 0 }) };
		tape.arm([2]);
		tape.add = add;
		src = Synth(\editSrc, [], FxRack.group, \addBefore);
		0.1.wait;
		tape.play(0);
		tape.record;
		0.4.wait;
		tape.speed = 0.5;
		x = tape.recording;
		0.6.wait;
		tape.speed = -1;
		x = x and: { tape.recording } and: { tape.speed == 0.5 };
		tape.punchOut;
		tape.stop;
		tape.speed = 1;
		settle.();
		src.set(\gate, 0);
		a = track.(2);
		b = a.size - a.reverse.detectIndex { |v| v.abs > 0.0005 };
		y = [ups.(a.copyRange(4800, 14399)), ups.(a.copyRange(b - 9600, b - 1))];
		c = (4800..b - 2400).clump(96).collect { |r| peak.(a, r.first, r.last) };
		check.("add %: the speed changes during a take (% then % ups, least level %)".format(add, y[0], y[1], c.minItem.round(0.01)),
			x and: { (y[0] - 200).abs < 4 } and: { (y[1] - 400).abs < 12 } and: { c.minItem > 0.13 } and: { c.maxItem < 0.22 });
		// one tone of 1 kHz at half speed moves 0.052 a sample at most
		check.("in one piece (step %)".format(maxStep.(a).round(0.001)), maxStep.(a) < 0.07);
	};
	tape.punchOut;

	// past normal speed and back, in one take: a slow tone shows any seam
	[0, 1].do { |add|
		fill.(2, { 0 });
		tape.add = add;
		src = Synth(\editSrc, [\freq, 200], FxRack.group, \addBefore);
		0.1.wait;
		tape.play(0);
		tape.record;
		0.15.wait;
		[0.6, 1.5, 0.7, 1].do { |v| tape.speed = v; 0.25.wait };
		tape.punchOut;
		tape.stop;
		tape.speed = 1;
		settle.();
		src.set(\gate, 0);
		a = track.(2);
		// 200 Hz at 0.6 times the speed: 0.0088 a sample
		check.("add %: the speed goes through normal without a click (step %)".format(add, maxStep.(a).round(0.0001)), peak.(a) > 0.19 and: { maxStep.(a) < 0.011 });
	};

	// and a take that is to end on a line still does
	src = Synth(\editSrc, [], FxRack.group, \addBefore);
	fill.(2, { 0 });
	tape.play(0);
	tape.record;
	0.2.wait;
	tape.punchOutAt(0.5);
	s.sync;
	tape.speed = 0.7;
	0.7.wait;
	x = tape.recording.not;
	tape.stop;
	tape.speed = 1;
	settle.();
	a = track.(2);
	b = a.size - a.reverse.detectIndex { |v| v.abs > 0.0005 };
	check.("a take that is waiting for its line ends there at the new speed (%)".format(b), x and: { (b - 24000).abs < 300 });
	src.set(\gate, 0);
	tape.free;
	0.3.wait;
	check.("nothing complained", events.every { |e| e[0] != \note });
	("rm -rf" + dir.shellQuote).systemCmd;

	if(failures.isEmpty) { "TAPE EDIT PASS".postln } { ("TAPE EDIT FAILED: " ++ failures.size).postln };
	s.quit;   // local
	0.5.wait;   // local
	(if(failures.isEmpty) { 0 } { 1 }).exit;   // local
} { |err| err.reportError;
	"TAPE EDIT FAILED: error".postln;
	1.exit   // local
} };
)
