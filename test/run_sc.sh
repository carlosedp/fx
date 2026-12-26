#!/bin/sh
# Compiles the fx classes into a scratch sclang and runs the click test and the
# tape tests, or only the ones named: test/run_sc.sh tape_test
# Needs sclang, scsynth and a JACK server (pipewire-jack is enough, and so is
# jackd -d dummy).
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
# lib/engine needs norns (CroneEngine) and is left out.
# the test plugin is not a .sc file in the repo, so norns does not compile it
cp "$here/FxTestLegacy.sc.txt" "$work/FxTestLegacy.sc"
# defs go to the server through files: WSL drops loopback UDP packets above
# about 1470 bytes, and with them every larger def
mkdir "$work/defs"
cat > "$work/DefsByFile.sc" <<EOF
+ SynthDef {
	doSend { |server, completionMsg|
		this.writeDefFile("$work/defs");
		server.sendMsg("/d_load", "$work/defs/" ++ name ++ ".scsyndef", completionMsg);
	}
}
EOF
cat > "$work/conf.yaml" <<EOF
includePaths:
    - $here/../lib
    - $work
excludePaths:
    - $here/../lib/engine
postInlineWarnings: false
EOF
status=0
for t in ${@:-click_test tape_test tape_edit_test}; do
  QT_QPA_PLATFORM=offscreen timeout 120 sclang -l "$work/conf.yaml" "$here/$t.scd" || status=1
done
rm -rf "$work"
exit $status
