#!/usr/bin/env bash
# Full-fight perf log: real on-foot Grukk fight at 1280x720 on the LIVE Vulkan display.
# Never use xvfb/lavapipe here -- only this host's Radeon numbers are valid perf evidence.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

tier="dev"
factor="1"
out=""
while [ $# -gt 0 ]; do
	case "$1" in
		--tier)
			tier="${2:-}"
			shift 2
			;;
		--factor)
			factor="${2:-}"
			shift 2
			;;
		--out)
			out="${2:-}"
			shift 2
			;;
		-h|--help)
			echo "usage: $0 [--tier dev|high] [--factor N] [--out PATH]"
			echo "  factor 1 is real time; >1 only shortens the wall-clock run"
			echo "  factor >1 is smoke-only: faster game time distorts fps, never use it for acceptance"
			exit 0
			;;
		*)
			echo "fight_perf.sh: unknown argument $1" >&2
			exit 2
			;;
	esac
done
if [ "$tier" != "dev" ] && [ "$tier" != "high" ]; then
	echo "fight_perf.sh: --tier must be dev or high" >&2
	exit 2
fi
if ! printf '%s' "$factor" | grep -Eq '^[0-9]+([.][0-9]+)?$'; then
	echo "fight_perf.sh: --factor must be a positive number" >&2
	exit 2
fi
[ -n "$out" ] || out="docs/perf/final_fight_${tier}.txt"

if [ -z "${DISPLAY:-}" ] && [ -z "${WAYLAND_DISPLAY:-}" ]; then
	echo "fight_perf.sh: no live display available; lavapipe numbers are not valid perf evidence" >&2
	exit 3
fi
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"

godot --path . --resolution 1280x720 --rendering-driver vulkan \
	res://tools/capture/fight_perf.tscn -- \
	--tier "$tier" --factor "$factor" --out "$out"
