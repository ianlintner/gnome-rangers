#!/usr/bin/env bash
# Stage one commit, not the working tree, as a browser benchmark project, so that the report
# of its export names the code it ran. Add an export preset and export from <dir>.
#
# Usage: tools/web_bench/stage.sh <empty-dir> [commit]
set -euo pipefail

if [ $# -lt 1 ]; then
	echo "usage: stage.sh <empty-dir> [commit]" >&2
	exit 2
fi
dir="$1"
commit="$(git rev-parse --verify "${2:-HEAD}^{commit}")"
mkdir -p "$dir"
if [ -n "$(ls -A "$dir")" ]; then
	echo "stage.sh: $dir is not empty" >&2
	exit 2
fi
git -C "$(git rev-parse --show-toplevel)" archive "$commit" | tar -x -C "$dir"
printf 'extends RefCounted\n\nconst COMMIT: String = "%s"\n' "$commit" \
	>"$dir/tools/web_bench/build_stamp.gd"
sed \
	-e 's#^run/main_scene=.*#run/main_scene="res://tools/web_bench/web_boot.tscn"#' \
	-e 's#^renderer/rendering_method="forward_plus"#&\
renderer/rendering_method.web="gl_compatibility"#' \
	"$dir/project.godot" >"$dir/project.godot.staged"
mv "$dir/project.godot.staged" "$dir/project.godot"
echo "staged $commit in $dir"
