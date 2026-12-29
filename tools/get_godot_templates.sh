#!/usr/bin/env bash
# Install the Godot Web export templates this repository is pinned to.
#
# Reads tools/godot-version.txt (e.g. "4.7.2-stable"), downloads
# Godot_v<tag>_export_templates.tpz from github.com/godotengine/godot-builds,
# verifies it against the committed SHA512 digest below, and unpacks the web
# export templates into Godot's platform export_templates/<num>.<channel>
# directory (Linux: ${XDG_DATA_HOME:-~/.local/share}/godot/export_templates;
# macOS: ~/Library/Application Support/Godot/export_templates) without
# removing any existing desktop or mobile templates. Idempotent: skips
# downloading when already installed.
#
# Usage: tools/get_godot_templates.sh [--force]
#   GODOT_TEMPLATES_DIR  override the templates root
#   GODOT_CACHE_DIR      override the download cache
#                        (default ${XDG_CACHE_HOME:-~/.cache}/gnome-rangers/godot)
set -euo pipefail

default_templates_root() {
	case "$(uname -s)" in
	Darwin)
		printf '%s\n' "$HOME/Library/Application Support/Godot/export_templates"
		;;
	*)
		printf '%s\n' "${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates"
		;;
	esac
}

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION_FILE="$REPO_ROOT/tools/godot-version.txt"
TEMPLATES_ROOT="${GODOT_TEMPLATES_DIR:-$(default_templates_root)}"
CACHE_DIR="${GODOT_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/gnome-rangers/godot}"
FORCE=0

# Committed SHA512 digest from github.com/godotengine/godot-builds 4.7.2-stable SHA512-SUMS.txt
PINNED_TAG="4.7.2-stable"
PINNED_SHA512="ca4d71c4d7b81dfc15d1a98baa07534aa95b03fdda78a0075b06672e1648d2e5f40980c9adc28d23e1b92e732ee7bf3461997aa804af74ec2fcd7a93ccb84079"

while [ $# -gt 0 ]; do
	case "$1" in
	--force) FORCE=1 ;;
	-h | --help)
		sed -n '2,15p' "$0"
		exit 0
		;;
	*)
		echo "get_godot_templates.sh: unknown argument: $1" >&2
		exit 2
		;;
	esac
	shift
done

if [ ! -f "$VERSION_FILE" ]; then
	echo "get_godot_templates.sh: missing $VERSION_FILE" >&2
	exit 1
fi

TAG="$(tr -d '[:space:]' <"$VERSION_FILE")"
if [ "$TAG" != "$PINNED_TAG" ]; then
	echo "get_godot_templates.sh: version $TAG does not match pinned SHA512 tag $PINNED_TAG" >&2
	echo "Update PINNED_TAG and PINNED_SHA512 in tools/get_godot_templates.sh." >&2
	exit 1
fi

NUM="${TAG%-*}"
CHANNEL="${TAG##*-}"
VER_DOT="$NUM.$CHANNEL"
DEST="$TEMPLATES_ROOT/$VER_DOT"
ASSET="Godot_v${TAG}_export_templates.tpz"
URL="https://github.com/godotengine/godot-builds/releases/download/${TAG}/${ASSET}"

if [ "$FORCE" -eq 0 ] && [ -f "$DEST/web_nothreads_release.zip" ] && [ -f "$DEST/web_nothreads_debug.zip" ] && [ -f "$DEST/version.txt" ]; then
	installed_ver="$(tr -d '[:space:]' <"$DEST/version.txt")"
	if [ "$installed_ver" = "$VER_DOT" ]; then
		echo "export templates $installed_ver already installed at $DEST (pinned $TAG)"
		exit 0
	fi
fi

sha512_file() {
	if command -v sha512sum >/dev/null 2>&1; then
		sha512sum "$1" | awk '{print $1}'
	elif command -v shasum >/dev/null 2>&1; then
		shasum -a 512 "$1" | awk '{print $1}'
	else
		python3 -c 'import hashlib, sys; print(hashlib.sha512(open(sys.argv[1], "rb").read()).hexdigest())' "$1"
	fi
}

echo "get_godot_templates.sh: installing web export templates $TAG into $DEST"
mkdir -p "$CACHE_DIR" "$TEMPLATES_ROOT"

tpz_path="$CACHE_DIR/$ASSET"
if [ "$FORCE" -eq 0 ] && [ ! -s "$tpz_path" ] && [ -s "/cache/godot-templates-dl/$ASSET" ]; then
	tpz_path="/cache/godot-templates-dl/$ASSET"
	echo "get_godot_templates.sh: using cached $tpz_path"
elif [ "$FORCE" -ne 0 ] || [ ! -s "$tpz_path" ]; then
	echo "get_godot_templates.sh: downloading $URL"
	curl --fail --location --silent --show-error --retry 3 --output "$tpz_path.part" "$URL"
	mv "$tpz_path.part" "$tpz_path"
fi

actual="$(sha512_file "$tpz_path")"
if [ "$actual" != "$PINNED_SHA512" ]; then
	echo "get_godot_templates.sh: SHA512 mismatch for $tpz_path" >&2
	echo "  expected $PINNED_SHA512" >&2
	echo "  actual   $actual" >&2
	exit 1
fi
echo "get_godot_templates.sh: SHA512 verified for $ASSET"

tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/gr-godot-tpl-XXXXXX")"
cleanup() {
	if [ -n "${tmp_dir:-}" ] && [ -d "$tmp_dir" ]; then
		rm -r -- "$tmp_dir"
	fi
}
trap cleanup EXIT

unzip -o -q "$tpz_path" 'templates/version.txt' 'templates/web_*' -d "$tmp_dir"

if [ ! -f "$tmp_dir/templates/web_nothreads_release.zip" ] || [ ! -f "$tmp_dir/templates/version.txt" ]; then
	echo "get_godot_templates.sh: $ASSET missing expected web templates" >&2
	exit 1
fi

# Install/update only web_* templates and version.txt, preserving any existing
# desktop or mobile templates already in $DEST.
mkdir -p "$DEST"
for src in "$tmp_dir/templates"/web_* "$tmp_dir/templates/version.txt"; do
	[ -e "$src" ] || continue
	base="$(basename "$src")"
	cp -f -- "$src" "$DEST/$base.tmp.$$"
	mv -f -- "$DEST/$base.tmp.$$" "$DEST/$base"
done
echo "get_godot_templates.sh: installed $(tr -d '[:space:]' <"$DEST/version.txt") at $DEST"
