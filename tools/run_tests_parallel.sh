#!/usr/bin/env bash
# The full suite split over several Godot processes, for local use (CI and single tests: run_tests.sh).
# Usage: tools/run_tests_parallel.sh [workers=4]
# Every test script is its own job with a private user:// folder and, on Linux as root, a private
# network, so saves and ports never collide. Exit code is non-zero if any script fails.
set -uo pipefail
cd "$(dirname "$0")/.."
export GODOT="${GODOT:-godot}"
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
OUT="$(mktemp -d)"
export OUT
run_one() {
	local name dir net=()
	name="$(basename "$1" .gd)"
	dir="$(dirname "$1")"
	mkdir -p "$OUT/$name.home"
	if command -v python3 >/dev/null && unshare -n true 2>/dev/null; then net=(unshare -n python3 -c 'import fcntl,os,socket,struct,sys; fcntl.ioctl(socket.socket(),0x8914,struct.pack("16sh",b"lo",1)); os.execvp(sys.argv[1],sys.argv[1:])'); fi
	# Windows (Git Bash) keeps user:// under APPDATA instead.
	if command -v cygpath >/dev/null; then export APPDATA; APPDATA="$(cygpath -w "$OUT/$name.home")"; fi
	XDG_DATA_HOME="$OUT/$name.home" "${net[@]}" "$GODOT" --headless --path . -s addons/gut/gut_cmdln.gd \
		-gconfig= -gdir="res://$dir" -ginclude_subdirs -gprefix="$name" -gsuffix=.gd -gexit >"$OUT/$name.log" 2>&1
	local code=$?
	# GUT ends every completed run with totals; without them the process crashed or found nothing.
	if [ $code -ne 0 ] || ! grep -aq "^Passing Tests" "$OUT/$name.log" || grep -aq "^Failing Tests" "$OUT/$name.log"; then
		echo "$name" >>"$OUT/failed"
	fi
	rm -rf "$OUT/$name.home"
}
export -f run_one
# Biggest files first keeps the workers evenly loaded.
find tests -name 'test_*.gd' -printf '%s %p\n' | sort -rn | cut -d' ' -f2 | xargs -P "${1:-4}" -I{} bash -c 'run_one {}'
cat "$OUT"/*.log | awk '/^Passing Tests/{p+=$3} /^Failing Tests/{f+=$3} /^(Risky|Pending)/{r+=$NF} END{printf "Passing %d  Failing %d  Risky/Pending %d\n",p,f,r}'
grep -ahE "SCRIPT ERROR|Parse Error" "$OUT"/*.log | sort | uniq -c | head -20
if [ -f "$OUT/failed" ]; then
	echo "FAILED scripts (logs in $OUT):"
	cat "$OUT/failed"
	exit 1
fi
echo "All test scripts passed."
rm -rf "$OUT"
