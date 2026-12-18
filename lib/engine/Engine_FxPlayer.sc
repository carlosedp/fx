// Engine of the fx host script: a sound file player (FxPlayer) on the main
// bus, so the rack processes the file like any engine's output. Kept in a
// directory of its own: test/run_sc.sh compiles lib/ without norns, where
// CroneEngine does not exist.
Engine_FxPlayer : CroneEngine {
	var player;

	alloc {
		FxPlayer.addDefs(context.server);
		context.server.sync;
		player = FxPlayer(context.server, context.out_b.index, context.xg);

		this.addCommand(\open, "s", { |msg| player.open(msg[1].asString) });
		this.addCommand(\play, "f", { |msg| player.play(msg[1].asFloat) });
		this.addCommand(\stop, "", { player.stop });
		this.addCommand(\level, "f", { |msg| player.level = msg[1].asFloat });
		this.addCommand(\loop, "i", { |msg| player.loop = msg[1].asInteger });
	}

	free {
		player !? { player.free };
	}
}
