// Engine of the fx host script: a sound file player (FxPlayer) on the main
// bus, so the rack processes the file like any engine's output, and a
// four-track tape around the rack (FxTape). Kept in a
// directory of its own: test/run_sc.sh compiles lib/ without norns, where
// CroneEngine does not exist.
Engine_FxPlayer : CroneEngine {
	var player, tape, freed = false;

	alloc {
		FxPlayer.addDefs(context.server);
		FxTape.addDefs(context.server);
		context.server.sync;
		player = FxPlayer(context.server, context.out_b.index, context.xg);

		this.addCommand(\open, "s", { |msg| player.open(msg[1].asString) });
		this.addCommand(\play, "f", { |msg| player.play(msg[1].asFloat) });
		this.addCommand(\stop, "", { player.stop });
		this.addCommand(\level, "f", { |msg| player.level = msg[1].asFloat });
		this.addCommand(\loop, "i", { |msg| player.loop = msg[1].asInteger });

		// the tape sits around the rack, so it waits for it; commands that
		// come before that are kept in order by the same queue
		FxRack.do {
			if(freed.not) {
				tape = FxTape(context.server);
				tape.onEvent = { |name ... args|
					if(freed.not) { FxRack.matron.sendMsg("/fx/tape/" ++ name, *args) };
				};
			};
		};
		this.tapeCommand(\tape_open, "sf", { |msg| tape.open(msg[1].asString, msg[2]) });
		this.tapeCommand(\tape_close, "", { tape.close });
		this.tapeCommand(\tape_play, "f", { |msg| tape.play(msg[1]) });
		this.tapeCommand(\tape_scrub, "ff", { |msg| tape.scrub(msg[1], msg[2]) });
		this.tapeCommand(\tape_stop, "", { tape.stop });
		this.tapeCommand(\tape_rec, "iffff", { |msg|
			if(msg[1] > 0) { tape.record(msg[2], if(msg[3] > 0) { msg[3] }, msg[4], msg[5]) } {
				if(msg[5] > 0) { tape.punchOutAt(msg[5]) } { tape.punchOut };
			};
		});
		this.tapeCommand(\tape_arm, "ii", { |msg| tape.arm(msg[1..2].collect(_.asInteger)) });
		this.tapeCommand(\tape_add, "i", { |msg| tape.add = msg[1] });
		this.tapeCommand(\tape_track, "isf", { |msg| tape.setTrack(msg[1], msg[2].asSymbol, msg[3]) });
		this.tapeCommand(\tape_loop, "iff", { |msg| tape.setLoop(msg[1], msg[2], msg[3]) });
		this.tapeCommand(\tape_undo, "", { tape.undo });
		this.tapeCommand(\tape_erase, "ii", { |msg| tape.erase(msg[1..2].collect(_.asInteger)) });
		// a first track of -1 means all four
		this.tapeCommand(\tape_lift, "iiffi", { |msg|
			tape.lift(if(msg[1] < 0) { [1, 2, 3, 4] } { msg[1..2].collect(_.asInteger) }, msg[3], msg[4], msg[5]);
		});
		this.tapeCommand(\tape_drop, "iifi", { |msg| tape.drop(msg[1..2].collect(_.asInteger), msg[3], msg[4] > 0) });
		this.tapeCommand(\tape_slide, "iifff", { |msg| tape.slide(msg[1..2].collect(_.asInteger), msg[3], msg[4], msg[5]) });
		// no path calls it off
		this.tapeCommand(\tape_mix, "sff", { |msg|
			if(msg[1].asString.isEmpty) { tape.cancelMix; tape.stop } { tape.mixdown(msg[1].asString, msg[2], msg[3]) };
		});
		this.tapeCommand(\tape_chop, "if", { |msg| tape.setChop(msg[1], msg[2]) });
		this.tapeCommand(\tape_break, "i", { |msg| tape.break = msg[1] });
		this.tapeCommand(\tape_tone, "sf", { |msg| tape.setTone(msg[1].asSymbol, msg[2]) });
		this.tapeCommand(\tape_colour, "s", { |msg| tape.colour = msg[1].asSymbol });
		this.tapeCommand(\tape_speed, "f", { |msg| tape.speed = msg[1] });
		this.tapeCommand(\tape_tempo, "ff", { |msg| tape.setTempo(msg[1], msg[2]) });
		this.tapeCommand(\tape_click, "if", { |msg| tape.setClick(msg[1], msg[2]) });
		this.tapeCommand(\tape_rename, "s", { |msg| tape.rename(msg[1].asString) });
	}

	tapeCommand { |name, types, f|
		this.addCommand(name, types, { |msg| FxRack.do { if(tape.notNil and: { freed.not }) { f.value(msg) } } });
	}

	// the tape saves a running take before it goes
	free {
		freed = true;
		player !? { player.free };
		tape !? { tape.free };
	}
}
