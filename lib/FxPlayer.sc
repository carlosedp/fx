// A sound file player for the fx host script: streams a mono or stereo
// file from disk onto a stereo bus, where the rack processes it like any
// engine. Engine_FxPlayer (lib/engine) drives it on norns; this class has no
// norns dependency so the click test can use it.
//
// Every start cues a fresh buffer at the start position and begins the synth
// once the cue is read; a stop fades the synth out and frees its buffer
// afterwards. Seeking is a stop and a start, so it crossfades.
FxPlayer {
	classvar <bufferFrames = 65536;
	var <server, <out, <target;
	var <path, <numFrames = 0, <sampleRate = 48000, <numChannels = 0;
	var <level = 1, <loop = 1, <fade = 0.02;
	var synth, stopper;

	*new { |server, out = 0, target|
		^super.newCopyArgs(server, out, target ?? { server.defaultGroup });
	}

	*defName { |channels| ^("fxPlayer" ++ channels).asSymbol }

	*addDefs { |server|
		[1, 2].do { |n|
			SynthDef(this.defName(n), { |out, buf, rate = 1, loop = 1, level = 1, gate = 1, fade = 0.02|
				var env = EnvGen.kr(Env.asr(fade, 1, fade, \sine), gate, doneAction: 2);
				var sig = VDiskIn.ar(n, buf, rate, loop);
				if(n == 1) { sig = sig ! 2 };
				Out.ar(out, sig * env * Lag.kr(level, 0.05));
			}).send(server);
		};
	}

	duration { ^if(sampleRate > 0) { numFrames / sampleRate } { 0 } }

	isPlaying { ^synth.notNil }

	// Read the file's header. Returns false for a file that cannot be read or
	// has more than two channels.
	open { |argPath|
		var file = SoundFile.openRead(argPath.standardizePath);
		var channels;
		if(file.isNil) { ("fx player: cannot open " ++ argPath).warn; ^false };
		channels = file.numChannels;
		if(channels < 1 or: { channels > 2 }) {
			file.close;
			("fx player: only mono and stereo files: " ++ argPath).warn;
			^false
		};
		this.stop;
		numFrames = file.numFrames;
		sampleRate = file.sampleRate;
		numChannels = channels;
		path = file.path;
		file.close;
		^true
	}

	// Start at a position in seconds; playing already, it jumps there.
	play { |seconds = 0|
		var start, buf, node, started = false, stopped = false;
		if(path.isNil) { ^this };
		this.stop;
		start = (seconds * sampleRate).round.asInteger.clip(0, (numFrames - 1).max(0));
		node = Synth.basicNew(this.class.defName(numChannels), server);
		// the node starts once the cue is read; a stop before then is applied
		// when it does
		NodeWatcher.register(node, true);
		node.addDependant { |n, what|
			switch(what,
				\n_go, {
					started = true;
					// what changed while the cue was read
					n.set(\level, level, \loop, loop, \gate, if(stopped) { 0 } { 1 });
				},
				\n_end, { n.releaseDependants; this.freeBuffer(buf) }
			);
		};
		buf = Buffer.new(server, bufferFrames, numChannels);
		server.listSendMsg(buf.allocMsg(this.cueMsg(buf, start, node.newMsg(target, [
			\out, out, \buf, buf.bufnum, \rate, sampleRate / server.sampleRate,
			\loop, loop, \level, level, \fade, fade
		], \addToHead))));
		synth = node;
		stopper = { stopped = true; if(started) { node.set(\gate, 0) } };
	}

	// The messages that fill a stream buffer from `start`, then send `then`.
	// VDiskIn loops only on its refills: a plain cue near the end of the file
	// would be padded with silence before the first wrap. Looping, the first
	// fill therefore wraps to the file's start itself, with one read per
	// pass; the last read leaves the file open where the refills go on.
	cueMsg { |buf, start, then|
		var reads = List.new, pos = start, filled = 0, n, msg = then;
		while { filled < bufferFrames and: { reads.size < 8 } } {
			n = if(loop > 0) { (numFrames - pos).min(bufferFrames - filled) } { bufferFrames - filled };
			reads.add([pos, n, filled]);
			filled = filled + n;
			pos = pos + n;
			if(pos >= numFrames) { if(loop > 0) { pos = 0 } { filled = bufferFrames } };
		};
		reads.reverseDo { |r, i|
			msg = ["/b_read", buf.bufnum, path, r[0], r[1], r[2], (i == 0).binaryValue, msg];
		};
		^msg
	}

	stop {
		stopper.value;
		stopper = nil;
		synth = nil;
	}

	freeBuffer { |buf|
		server.sendBundle(nil, buf.closeMsg, buf.freeMsg);
	}

	level_ { |value|
		level = value;
		if(synth.notNil and: { synth.isPlaying }) { synth.set(\level, value) };
	}

	loop_ { |value|
		loop = value.asInteger.clip(0, 1);
		if(synth.notNil and: { synth.isPlaying }) { synth.set(\loop, loop) };
	}

	free { this.stop }
}
