#!/usr/bin/env bash
# Repeatable, staging-isolated pre-gzipped slim Web export for Gnome Rangers.
#
# Never mutates tracked *.import files, project.godot, or .godot/imported/ in
# the source checkout. Copies the clean repo into a temporary staging dir,
# applies gl_compatibility + slimmed texture import settings there, re-imports
# headless, exports the single-threaded "Web" preset, audits index.pck contents,
# pre-gzips production index.wasm + index.pck (removing raw copies and setting
# <meta name="gr-gzip-assets" content="1">), prints per-file sizes + inline
# <script> CSP hash, and enforces wire/unpacked budgets and a clean source tree.
#
# Usage:
#   tools/export_web.sh [--out build/web] [--bench]
#                       [--max-wire-mb 35] [--max-unpacked-mb 65]
#                       [--commit SHA]
#   GODOT_BIN  override the Godot executable (default: pinned godot on PATH)
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_ARG="build/web"
BENCH=0
MAX_WIRE_MB=35
MAX_UNPACKED_MB=65
COMMIT_ARG="${BUILD_COMMIT:-}"

while [ $# -gt 0 ]; do
	case "$1" in
	--out)
		OUT_ARG="$2"
		shift
		;;
	--bench)
		BENCH=1
		;;
	--max-wire-mb)
		MAX_WIRE_MB="$2"
		shift
		;;
	--max-unpacked-mb)
		MAX_UNPACKED_MB="$2"
		shift
		;;
	--commit)
		COMMIT_ARG="$2"
		shift
		;;
	-h | --help)
		sed -n '2,17p' "$0"
		exit 0
		;;
	*)
		echo "export_web.sh: unknown argument: $1" >&2
		exit 2
		;;
	esac
	shift
done

case "$OUT_ARG" in
/*) OUT_DIR="$OUT_ARG" ;;
*) OUT_DIR="$REPO_ROOT/$OUT_ARG" ;;
esac

export PATH="$HOME/.local/bin:/cache/godot:$PATH"
VERSION_TAG="$(tr -d '[:space:]' <"$REPO_ROOT/tools/godot-version.txt")"
VERSION_PREFIX="${VERSION_TAG%-*}.${VERSION_TAG##*-}"

GODOT="${GODOT_BIN:-}"
if [ -z "$GODOT" ]; then
	if command -v godot >/dev/null 2>&1; then
		candidate="$(command -v godot)"
		if [[ "$("$candidate" --version 2>/dev/null || true)" == "$VERSION_PREFIX"* ]]; then
			GODOT="$candidate"
		fi
	fi
fi
if [ -z "$GODOT" ]; then
	bash "$REPO_ROOT/tools/get_godot.sh"
	GODOT="$HOME/.local/bin/godot"
fi

actual_godot_ver="$("$GODOT" --version 2>/dev/null || true)"
if [[ "$actual_godot_ver" != "$VERSION_PREFIX"* ]]; then
	echo "export_web.sh: Godot $actual_godot_ver does not match pinned $VERSION_TAG" >&2
	exit 1
fi
echo "export_web.sh: using $GODOT ($actual_godot_ver)"

bash "$REPO_ROOT/tools/get_godot_templates.sh"

# Resolve commit SHA for --bench build_stamp.gd before leaving REPO_ROOT.
BENCH_COMMIT="$COMMIT_ARG"
if [ "$BENCH" -eq 1 ] && [ -z "$BENCH_COMMIT" ]; then
	if [ -e "$REPO_ROOT/.git" ]; then
		BENCH_COMMIT="$(git -C "$REPO_ROOT" rev-parse --verify HEAD^{commit} 2>/dev/null || true)"
	fi
	if [ -z "$BENCH_COMMIT" ]; then
		echo "export_web.sh: --bench requires a git checkout or --commit <40-hex-sha>" >&2
		exit 1
	fi
fi

STAGING_DIR="$(mktemp -d "${TMPDIR:-/tmp}/gr-web-stage-XXXXXX")"
cleanup() {
	if [ -n "${STAGING_DIR:-}" ] && [ -d "$STAGING_DIR" ]; then
		rm -r -- "$STAGING_DIR"
	fi
}
trap cleanup EXIT

HELPER="$STAGING_DIR/.export_helper.py"
cat >"$HELPER" <<'PYEOF'
import base64
import gzip
import hashlib
import os
import pathlib
import re
import shutil
import struct
import sys


def manifest_hash(root: pathlib.Path) -> str:
    h = hashlib.sha256()
    candidates = [root / "project.godot", root / "export_presets.cfg"]
    for p in sorted(root.rglob("*.import")):
        if any(part in {".git", ".godot", "build", "exports", ".worktrees"} for part in p.parts):
            continue
        candidates.append(p)
    for p in candidates:
        if p.is_file():
            rel = p.relative_to(root).as_posix()
            h.update(rel.encode("utf-8"))
            h.update(b"\0")
            h.update(p.read_bytes())
            h.update(b"\0")
    return h.hexdigest()


def patch_project_godot(path: pathlib.Path, bench: bool) -> None:
    lines = path.read_text(encoding="utf-8").splitlines(keepends=True)
    out = []
    section = ""
    rendering_has_web = False
    rendering_has_method = False
    app_replaced_main = False

    def flush_rendering_missing():
        nonlocal rendering_has_web, rendering_has_method
        if section == "rendering":
            if not rendering_has_method:
                out.append('renderer/rendering_method="gl_compatibility"\n')
                rendering_has_method = True
            if not rendering_has_web:
                out.append('renderer/rendering_method.web="gl_compatibility"\n')
                rendering_has_web = True

    for line in lines:
        stripped = line.strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            flush_rendering_missing()
            section = stripped[1:-1]
            out.append(line)
            continue

        if section == "rendering":
            if stripped.startswith("renderer/rendering_method="):
                out.append('renderer/rendering_method="gl_compatibility"\n')
                rendering_has_method = True
                continue
            if stripped.startswith("renderer/rendering_method.web="):
                out.append('renderer/rendering_method.web="gl_compatibility"\n')
                rendering_has_web = True
                continue
        elif bench and section == "application":
            if stripped.startswith("run/main_scene="):
                out.append('run/main_scene="res://tools/web_bench/web_boot.tscn"\n')
                app_replaced_main = True
                continue

        out.append(line)

    flush_rendering_missing()
    if bench and not app_replaced_main:
        raise RuntimeError("project.godot [application] missing run/main_scene")
    path.write_text("".join(out), encoding="utf-8")


def slim_texture_imports(staging: pathlib.Path) -> int:
    count = 0
    for imp in sorted(staging.rglob("*.import")):
        text = imp.read_text(encoding="utf-8")
        if 'importer="texture"' not in text:
            continue
        lines = text.splitlines(keepends=True)
        new_lines = []
        changed = False
        for line in lines:
            if line.startswith("compress/mode="):
                if line.strip() != "compress/mode=1":
                    line = "compress/mode=1\n"
                    changed = True
            elif line.startswith("compress/lossy_quality="):
                if line.strip() != "compress/lossy_quality=0.8":
                    line = "compress/lossy_quality=0.8\n"
                    changed = True
            elif line.startswith("process/size_limit="):
                val_str = line.split("=", 1)[1].strip()
                try:
                    val = int(val_str)
                except ValueError:
                    val = 0
                if val == 0 or val > 1024:
                    line = "process/size_limit=1024\n"
                    changed = True
            new_lines.append(line)
        if changed:
            imp.write_text("".join(new_lines), encoding="utf-8")
        count += 1
    return count


def prepare_bench(staging: pathlib.Path, commit: str) -> None:
    if not re.fullmatch(r"[0-9a-f]{40}", commit):
        raise RuntimeError(f"invalid --commit SHA: {commit!r}")
    stamp = staging / "tools/web_bench/build_stamp.gd"
    stamp.write_text(
        f'extends RefCounted\n\nconst COMMIT: String = "{commit}"\n',
        encoding="utf-8",
    )
    # Trim staging tools/capture and tools/web_bench down to only runtime bench scripts.
    capture_dir = staging / "tools/capture"
    if capture_dir.is_dir():
        for entry in list(capture_dir.iterdir()):
            if entry.name not in {"perf_summary.gd", "perf_summary.gd.uid"}:
                if entry.is_dir():
                    shutil.rmtree(entry)
                else:
                    entry.unlink()
    bench_dir = staging / "tools/web_bench"
    if bench_dir.is_dir():
        for entry in list(bench_dir.iterdir()):
            if entry.suffix in {".py", ".sh"} or entry.name == "__pycache__":
                if entry.is_dir():
                    shutil.rmtree(entry)
                else:
                    entry.unlink()

    presets_path = staging / "export_presets.cfg"
    text = presets_path.read_text(encoding="utf-8")
    m = re.search(r'^exclude_filter="([^"]*)"$', text, flags=re.MULTILINE)
    if not m:
        raise RuntimeError("export_presets.cfg missing exclude_filter")
    parts = [p.strip() for p in m.group(1).split(",") if p.strip()]
    relaxed = []
    for p in parts:
        if p == "tests/*":
            relaxed.extend(["tests/unit/*", "tests/integration/*"])
        elif p in {"tools/capture/*", "tools/web_bench/*"}:
            continue
        else:
            relaxed.append(p)
    new_line = 'exclude_filter="' + ", ".join(relaxed) + '"'
    text = text[: m.start()] + new_line + text[m.end() :]
    presets_path.write_text(text, encoding="utf-8")


def list_pck_paths(pck_path: pathlib.Path) -> list[str]:
    with pck_path.open("rb") as f:
        magic = f.read(4)
        if magic != b"GDPC":
            raise RuntimeError(f"not a Godot PCK file: {pck_path} (magic={magic!r})")
        pack_version, _maj, _min, _pat, flags = struct.unpack("<5I", f.read(20))
        if flags & 1:
            raise RuntimeError("encrypted PCK directory not supported")
        _file_base = struct.unpack("<Q", f.read(8))[0]
        if pack_version >= 3:
            dir_base = struct.unpack("<Q", f.read(8))[0]
            f.seek(dir_base)
        else:
            f.read(64)  # reserved[16]
        file_count = struct.unpack("<I", f.read(4))[0]
        paths = []
        for _ in range(file_count):
            path_len = struct.unpack("<I", f.read(4))[0]
            raw = f.read(path_len)
            path = raw.rstrip(b"\x00").decode("utf-8", errors="replace")
            f.read(8 + 8 + 16 + 4)  # offset, size, md5, flags
            paths.append(path)
        return paths


def audit_pck(pck_path: pathlib.Path, bench: bool) -> None:
    paths = list_pck_paths(pck_path)
    norm = [p.removeprefix("res://") for p in paths]
    if not bench:
        forbidden_prefixes = (
            "tests/",
            "tools/web_bench/",
            "addons/gut/",
            "docs/",
            "captures/",
            "levels/sandbox/",
        )
        bad = [
            p
            for p in norm
            if p.startswith(forbidden_prefixes)
            or re.match(r"^assets/characters/[^/]+/source/", p)
        ]
        if bad:
            sample = ", ".join(bad[:10])
            raise RuntimeError(
                f"production index.pck contains {len(bad)} forbidden entries: {sample}"
            )
        print(f"export_web.sh: audited index.pck ({len(norm)} files, 0 forbidden entries)")
    else:
        bad = [p for p in norm if p.startswith(("tests/unit/", "tests/integration/", "addons/gut/"))]
        if bad:
            raise RuntimeError(f"bench index.pck contains forbidden test entries: {bad[:5]}")
        if (
            "tools/web_bench/web_boot.tscn" not in norm
            and "tools/web_bench/web_boot.tscn.remap" not in norm
        ):
            raise RuntimeError("bench index.pck missing tools/web_bench/web_boot.tscn")
        print(f"export_web.sh: audited bench index.pck ({len(norm)} files)")


def gzip_deterministic(src: pathlib.Path, dst: pathlib.Path) -> None:
    data = src.read_bytes()
    with dst.open("wb") as raw_out:
        with gzip.GzipFile(filename="", mode="wb", fileobj=raw_out, compresslevel=9, mtime=0) as gz:
            gz.write(data)


def extract_inline_script_hashes(html_text: str) -> list[str]:
    hashes = []
    for m in re.finditer(r"<script([^>]*)>([\s\S]*?)</script>", html_text, flags=re.IGNORECASE):
        attrs, body = m.group(1), m.group(2)
        if re.search(r"\bsrc\s*=", attrs, flags=re.IGNORECASE):
            continue
        digest = base64.b64encode(hashlib.sha256(body.encode("utf-8")).digest()).decode("ascii")
        hashes.append(f"'sha256-{digest}'")
    return hashes


def finalize_export(
    export_dir: pathlib.Path,
    splash_src: pathlib.Path,
    bench: bool,
    max_wire_mb: float,
    max_unpacked_mb: float,
) -> None:
    for req in ("index.html", "index.js", "index.wasm", "index.pck"):
        p = export_dir / req
        if not p.is_file() or p.stat().st_size == 0:
            raise RuntimeError(f"missing or empty export file: {p}")

    audit_pck(export_dir / "index.pck", bench)

    if not splash_src.is_file():
        raise RuntimeError(f"missing splash image: {splash_src}")
    shutil.copy2(splash_src, export_dir / "web_splash.webp")

    unpacked_total = sum(p.stat().st_size for p in export_dir.iterdir() if p.is_file())

    html_path = export_dir / "index.html"
    html_text = html_path.read_text(encoding="utf-8")

    if not bench:
        for asset in ("index.wasm", "index.pck"):
            src = export_dir / asset
            dst = export_dir / (asset + ".gz")
            gzip_deterministic(src, dst)
            src.unlink()

        target_meta = '<meta name="gr-gzip-assets" content="0">'
        flipped_meta = '<meta name="gr-gzip-assets" content="1">'
        if target_meta not in html_text:
            raise RuntimeError("index.html missing expected gr-gzip-assets meta tag")
        html_text = html_text.replace(target_meta, flipped_meta, 1)
        html_path.write_text(html_text, encoding="utf-8")

    hashes = extract_inline_script_hashes(html_text)
    if len(hashes) != 1:
        raise RuntimeError(f"expected exactly 1 inline <script> in index.html, found {len(hashes)}")
    csp_hash = hashes[0]

    files = sorted((p for p in export_dir.iterdir() if p.is_file()), key=lambda p: p.name)
    disk_total = sum(p.stat().st_size for p in files)

    print("export_web.sh: output files")
    for p in files:
        sz = p.stat().st_size
        print(f"  {sz:12d} bytes  ({sz / 1048576:6.2f} MiB)  {p.name}")
    print(
        f"export_web.sh: wire/on-disk total = {disk_total} bytes "
        f"({disk_total / 1048576:.2f} MiB / {disk_total / 1000000:.2f} MB)"
    )
    print(
        f"export_web.sh: decompressed total = {unpacked_total} bytes "
        f"({unpacked_total / 1048576:.2f} MiB / {unpacked_total / 1000000:.2f} MB)"
    )
    print(f"export_web.sh: inline script CSP hash = {csp_hash}")

    max_wire_bytes = int(max_wire_mb * 1048576)
    max_unpacked_bytes = int(max_unpacked_mb * 1048576)

    if not bench:
        for raw_name in ("index.wasm", "index.pck"):
            if (export_dir / raw_name).exists():
                raise RuntimeError(f"raw {raw_name} must not exist in production output")
        for gz_name in ("index.wasm.gz", "index.pck.gz"):
            if not (export_dir / gz_name).is_file():
                raise RuntimeError(f"missing {gz_name} in production output")
        if disk_total > max_wire_bytes:
            raise RuntimeError(
                f"wire/on-disk total {disk_total / 1048576:.2f} MiB exceeds limit {max_wire_mb} MiB"
            )

    if unpacked_total > max_unpacked_bytes:
        raise RuntimeError(
            f"decompressed total {unpacked_total / 1048576:.2f} MiB exceeds limit {max_unpacked_mb} MiB"
        )


cmd = sys.argv[1]
if cmd == "manifest":
    print(manifest_hash(pathlib.Path(sys.argv[2])))
elif cmd == "prepare":
    staging = pathlib.Path(sys.argv[2])
    bench = sys.argv[3] == "1"
    commit = sys.argv[4]
    patch_project_godot(staging / "project.godot", bench)
    slimmed = slim_texture_imports(staging)
    print(f"export_web.sh: slimmed {slimmed} texture .import files in isolated staging")
    if bench:
        prepare_bench(staging, commit)
        print(f"export_web.sh: configured --bench staging at commit {commit}")
elif cmd == "finalize":
    finalize_export(
        pathlib.Path(sys.argv[2]),
        pathlib.Path(sys.argv[3]),
        sys.argv[4] == "1",
        float(sys.argv[5]),
        float(sys.argv[6]),
    )
else:
    raise RuntimeError(f"unknown helper command: {cmd}")
PYEOF

PRE_MANIFEST="$(python3 "$HELPER" manifest "$REPO_ROOT")"

STAGING_PROJ="$STAGING_DIR/project"
EXPORT_TMP="$STAGING_DIR/export_out"
mkdir -p "$STAGING_PROJ" "$EXPORT_TMP"

tar -C "$REPO_ROOT" \
	--exclude='./.git' \
	--exclude='./.godot' \
	--exclude='./build' \
	--exclude='./exports' \
	--exclude='./.venv' \
	--exclude='./.worktrees' \
	--exclude='./out' \
	--exclude='./tools/capture/out' \
	-cf - . | tar -C "$STAGING_PROJ" -xf -

python3 "$HELPER" prepare "$STAGING_PROJ" "$BENCH" "$BENCH_COMMIT"

echo "export_web.sh: importing staging project..."
"$GODOT" --headless --import --path "$STAGING_PROJ"

echo "export_web.sh: exporting Web release preset..."
"$GODOT" --headless --path "$STAGING_PROJ" --export-release "Web" "$EXPORT_TMP/index.html"

python3 "$HELPER" finalize "$EXPORT_TMP" "$REPO_ROOT/tools/web_splash.webp" "$BENCH" "$MAX_WIRE_MB" "$MAX_UNPACKED_MB"

mkdir -p "$(dirname "$OUT_DIR")"
if [ -d "$OUT_DIR" ]; then
	rm -r -- "$OUT_DIR"
fi
mkdir -p "$OUT_DIR"
cp -R "$EXPORT_TMP"/. "$OUT_DIR"/
case "$OUT_DIR" in
"$REPO_ROOT/build"/*)
	: >"$REPO_ROOT/build/.gdignore"
	;;
esac

POST_MANIFEST="$(python3 "$HELPER" manifest "$REPO_ROOT")"
if [ "$PRE_MANIFEST" != "$POST_MANIFEST" ]; then
	echo "export_web.sh: ERROR — source project.godot / *.import files changed during export" >&2
	exit 1
fi

if [ -e "$REPO_ROOT/.git" ]; then
	dirty="$(git -C "$REPO_ROOT" status --porcelain)"
	if [ -n "$dirty" ]; then
		echo "export_web.sh: ERROR — source git working tree is dirty:" >&2
		echo "$dirty" >&2
		exit 1
	fi
fi

echo "export_web.sh: OK -> $OUT_DIR/index.html"
