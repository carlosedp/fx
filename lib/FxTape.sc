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
	classvar jobs, worker;
	var <server, <dir, <bufs, <frames = 0;
	var <levels, <pans, <returns;     // per track; returns: 0 off, 1 rack, 2 direct
	var <loop = 0, <loopStart = 0, <loopEnd = 0;   // in frames
	var <armed, <add = 0;
	var <playing = false, <recording = false, <position = 0;
	var <undoTracks;
	var <>onEvent;                    // function of (event, value ...)
	var <>fade = 0.02, <>punch = 0.01;
	var posBus, directBus, head, directSynth, playSynth, recSynth, recTracks;
	var slot = 0, dirty, responder, inputResponder;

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
		SynthDef(\fxTapePlay, { |out, direct, pos, start, frames, loop = 0, lo = 0, hi = 1, gate = 1, fade = 0.02|
			var env = EnvGen.kr(Env.asr(fade, 1, fade, \sine), gate, doneAction: 2);
			// Phasor begins at its lower bound and an Impulse at time zero is
			// no edge to it, so it is sent to `start` two samples in
			var go = Sweep.ar(0, SampleRate.ir) > 1.5;
			var end = Select.kr(loop, [frames, hi]);
			var ph = Phasor.ar(go, 1, lo * loop, Select.kr(loop, [1e9, hi]), start);
			// a short dip hides the jump at the loop's ends and the tape's end
			var edge = ((end - ph) / 128).clip(0, 1) * max(1 - loop, ((ph - lo) / 128).clip(0, 1));
			var sig = \bufs.ir(0 ! 4).collect { |b| BufRd.ar(1, b, ph, 0, 1) };
			var pan = Lag.kr(\pan.kr(0 ! 4), 0.03);
			var ended = A2K.kr(ph) >= end * (1 - loop);
			sig = sig * edge * env * Lag.kr(\level.kr(1 ! 4), 0.03);
			ReplaceOut.ar(pos, ph);
			// unity gain at the centre, so a centred track bounced to one
			// track (the mean of both sides) keeps its level
			[[out, \toRack], [direct, \toDirect]].do { |x|
				var s = sig * Lag.kr(NamedControl.kr(x[1], 0 ! 4), 0.02);
				Out.ar(x[0], [(s * (1 - pan).min(1)).sum, (s * (1 + pan).min(1)).sum]);
			};
			SendReply.kr(Impulse.kr(15) + (HPZ1.kr(ended) > 0) + (HPZ1.kr(gate) < 0), '/fxTape',
				[A2K.kr(ph), ended] ++ A2K.kr(Amplitude.ar(sig, 0.005, 0.3)));
		}).send(server);

		[1, 2].do { |n|
			SynthDef("fxTapeRec" ++ n, { |in, pos, frames, add = 0, gate = 1, fade = 0.01|
				var ph = In.ar(pos);
				var env = EnvGen.ar(Env.asr(fade, 1, fade, \lin), gate, doneAction: 2) * (ph < frames);
				var sig = In.ar(in, 2);
				if(n == 1) { sig = [sig.sum * 0.5] };
				\bufs.ir(0 ! n).asArray.do { |b, i|
					var old = BufRd.ar(1, b, ph, 0, 1);
					BufWr.ar((old * (1 - (env * (1 - Lag.kr(add, 0.02))))) + (sig[i] * env), b, ph, 0);
				};
			}).send(server);
		};

		// It also meters what a take would hold, before the direct tracks join:
		// left, right and, for a single track, the mean of both.
		SynthDef(\fxTapeDirect, { |in, out|
			var sig = In.ar(out, 2);
			SendReply.kr(Impulse.kr(15), '/fxTapeInput',
				A2K.kr(Amplitude.ar(sig ++ [sig.sum * 0.5], 0.005, 0.3)));
			Out.ar(out, In.ar(in, 2));
		}).send(server);
	}

	// The rack must be running: see FxRack.do.
	*new { |server| ^super.newCopyArgs(server).init }

	init {
		levels = 1 ! 4;
		pans = 0 ! 4;
		returns = 2 ! 4;
		armed = [];
		dirty = [];
		posBus = Bus.audio(server, 2);
		directBus = Bus.audio(server, 2);
		head = Group.new(FxRack.group, \addBefore);
		directSynth = Synth.new(\fxTapeDirect, [\in, directBus, \out, FxRack.mainBus],
			FxRack.postGroup, \addToTail);
		responder = OSCFunc({ |msg|
			if(playSynth.notNil and: { msg[1] == playSynth.nodeID }) {
				position = msg[3].min(frames);
				this.event(\pos, position / server.sampleRate, *msg[5..8]);
				if(msg[4] > 0) { this.stop; position = 0; this.event(\pos, 0, 0, 0, 0, 0) };
			};
		}, '/fxTape', server.addr);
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

	play { |seconds|
		var start, old = playSynth;
		if(bufs.isNil) { ^this };
		start = (seconds !? { (seconds * server.sampleRate).round } ? position).clip(0, frames - 1);
		if(loop > 0 and: { (start < loopStart) or: { start >= loopEnd } }) { start = loopStart };
		this.punchOut;
		position = start;
		// its own position bus: a synth still fading out keeps the other one
		slot = 1 - slot;
		server.makeBundle(nil, {
			old !? { old.set(\gate, 0) };
			playSynth = Synth.new(\fxTapePlay, [
				\out, FxRack.mainBus, \direct, directBus, \pos, posBus.index + slot,
				\bufs, bufs.collect(_.bufnum), \start, start, \frames, frames,
				\loop, loop, \lo, loopStart, \hi, loopEnd, \fade, fade,
				\level, levels, \pan, pans
			] ++ this.routes, head, \addToTail);
		});
		playing = true;
		this.event(\playing, 1);
	}

	stop {
		this.punchOut;
		playSynth !? { playSynth.set(\gate, 0) };
		playSynth = nil;
		if(playing) { playing = false; this.event(\playing, 0) };
	}

	// Record onto the armed tracks from here; stopped, the tape starts, at
	// `seconds` if given.
	record { |seconds|
		var synth;
		if(bufs.isNil or: { recording }) { ^this };
		if(armed.isEmpty) { ^this.event(\note, "no track armed") };
		if(recSynth.notNil or: { dirty.any { |t| armed.includes(t) } }) {
			^this.event(\note, "still saving");
		};
		server.makeBundle(nil, {
			if(playing.not) { this.play(seconds) };
			recTracks = armed;
			recording = true;
			synth = Synth.new("fxTapeRec" ++ recTracks.size, [
				\in, FxRack.mainBus, \pos, posBus.index + slot, \frames, frames,
				\bufs, recTracks.collect { |t| bufs[t - 1].bufnum }, \add, this.adding, \fade, punch
			], directSynth, \addBefore);
			this.reroute;
		});
		recSynth = synth;
		synth.onFree {
			if(recSynth === synth) { recSynth = nil };
		};
		this.event(\recording, 1, position / server.sampleRate);
	}

	punchOut {
		if(recording.not) { ^this };
		recording = false;
		if(recSynth.isNil) { ^this };
		recSynth.set(\gate, 0);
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

	valid { |tracks| ^tracks.select { |t| t.inclusivelyBetween(1, 4) }.asSet.asArray.sort.keep(2) }

	arm { |tracks| armed = this.valid(tracks) }

	add_ { |value| add = value.asInteger.clip(0, 1); this.reroute }

	// Adding to a track that plays through the rack would double it, so such
	// a take always replaces.
	adding {
		^if(recTracks.notNil and: { recTracks.any { |t| returns[t - 1] == 1 } }) { 0 } { add };
	}

	routes {
		// a track being replaced is heard as it is recorded, not as it was
		var hush = if(recording and: { this.adding == 0 }) { recTracks } { [] };
		^[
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
		var sr = server.sampleRate;
		loop = on.asInteger.clip(0, 1);
		loopStart = (start * sr).round.clip(0, (frames - 2048).max(0));
		loopEnd = (end * sr).round.clip(loopStart + 2048, frames.max(loopStart + 2048));
		if(playing) {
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
			responder.free;
			inputResponder.free;
			directSynth.free;
			head.free;
			posBus.free;
			directBus.free;
		};
	}
}
