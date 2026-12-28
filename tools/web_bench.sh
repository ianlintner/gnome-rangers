#!/usr/bin/env bash
# Run both scripted fights of a browser benchmark export in real Chrome on a Mac and gate the
# frame times. Exits non-zero unless both acts are won, median_fps >= 55, min_1s_fps >= 30, no
# frame took more than 100 ms, no shader was linked mid-fight, every sound was in WebAudio
# before it and every one-shot the fight played was started by the browser's audio output.
#
# The export must be of a project staged by tools/web_bench/stage.sh (benchmark main scene,
# gl_compatibility renderer, commit stamp). Headless Linux numbers mean nothing here.
#
# Usage: tools/web_bench.sh [--bench-dir build/web-bench] [--out build/web-bench-logs]
#                           [--commit SHA]   fail unless the export was staged from SHA
#   CHROME            Chrome binary (default: the macOS application)
#   WEB_BENCH_TIMEOUT seconds to wait for one fight's report (default 600)
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BENCH_DIR="build/web-bench"
OUT_DIR="build/web-bench-logs"
COMMIT=""
CHROME="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
TIMEOUT="${WEB_BENCH_TIMEOUT:-600}"

while [ $# -gt 0 ]; do
	case "$1" in
	--bench-dir)
		BENCH_DIR="$2"
		shift
		;;
	--out)
		OUT_DIR="$2"
		shift
		;;
	--commit)
		COMMIT="$2"
		shift
		;;
	-h | --help)
		sed -n '2,14p' "$0"
		exit 0
		;;
	*)
		echo "web_bench.sh: unknown argument: $1" >&2
		exit 2
		;;
	esac
	shift
done

if [ ! -f "$BENCH_DIR/index.html" ]; then
	echo "web_bench.sh: no export at $BENCH_DIR/index.html" >&2
	exit 2
fi
if [ ! -x "$CHROME" ]; then
	echo "web_bench.sh: Chrome not found at $CHROME" >&2
	exit 2
fi
mkdir -p "$OUT_DIR"

status=0
for act in 1 2; do
	python3 "$SCRIPT_DIR/web_bench/serve.py" "$CHROME" "$BENCH_DIR" "$act" \
		"$OUT_DIR/act${act}_post.txt" "$TIMEOUT" "$COMMIT" || status=1
done
exit "$status"
