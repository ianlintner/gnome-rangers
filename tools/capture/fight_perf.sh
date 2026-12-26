#!/usr/bin/env bash
# Full-fight perf log: real on-foot Grukk (act 1) or Skarn (act 2) fight at 1280x720 on the LIVE Vulkan display.
# Needs a real GPU: the harness exits 4 on a software renderer, 5 when the fight is not won and
# 6 when the log cannot be written.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

act="1"
tier="dev"
factor="1"
out=""
while [ $# -gt 0 ]; do
	case "$1" in
		--act|--tier|--factor|--out)
			if [ $# -lt 2 ]; then
				echo "fight_perf.sh: $1 needs a value" >&2
				exit 2
			fi
			;;
	esac
	case "$1" in
		--act)
			act="${2:-}"
			shift 2
			;;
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
			echo "usage: $0 [--act 1|2] [--tier dev|high] [--factor N] [--out PATH]"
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
if [ "$act" != "1" ] && [ "$act" != "2" ]; then
	echo "fight_perf.sh: --act must be 1 or 2" >&2
	exit 2
fi
if [ "$tier" != "dev" ] && [ "$tier" != "high" ]; then
	echo "fight_perf.sh: --tier must be dev or high" >&2
	exit 2
fi
if ! printf '%s' "$factor" | grep -Eq '^[0-9]+([.][0-9]+)?$' \
	|| printf '%s' "$factor" | grep -Eq '^0+([.]0+)?$'; then
	echo "fight_perf.sh: --factor must be a positive number" >&2
	exit 2
fi
name="final_fight"
[ "$act" = "2" ] && name="briar_fight"
[ -n "$out" ] || out="docs/perf/${name}_${tier}.txt"

if [ -z "${DISPLAY:-}" ] && [ -z "${WAYLAND_DISPLAY:-}" ]; then
	echo "fight_perf.sh: no live display available; lavapipe numbers are not valid perf evidence" >&2
	exit 3
fi
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"

godot --path . --resolution 1280x720 --rendering-driver vulkan \
	res://tools/capture/fight_perf.tscn -- \
	--act "$act" --tier "$tier" --factor "$factor" --out "$out"
