#!/usr/bin/env bash
# Repeatable, staging-isolated pre-gzipped slim Web export for Gnome Rangers.
#
# Never mutates tracked *.import files, project.godot, or .godot/imported/ in
# the source checkout. Stages tracked inputs into a temporary staging dir,
# applies gl_compatibility + slimmed texture import settings there, re-imports
# headless, exports the single-threaded "Web" preset, audits index.pck against
# export_presets.cfg exclusions, pre-gzips production index.wasm + index.pck
# (removing raw copies and setting <meta name="gr-gzip-assets" content="1">),
# prints per-file sizes + inline <script> CSP hash, and enforces decimal MB
# wire/unpacked budgets and a clean source tree.
#
# Usage:
#   tools/export_web.sh [--out build/web] [--bench]
#                       [--max-wire-mb 35] [--max-unpacked-mb 65]
#                       [--commit SHA]
#   GODOT_BIN            override the Godot executable (default: pinned godot on PATH)
#   GODOT_TEMPLATES_DIR  override the export templates root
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

require_value() {
	if [ "$1" -lt 2 ] || [ -z "${2:-}" ]; then
		echo "export_web.sh: option $3 requires a non-empty value" >&2
		exit 2
	fi
}

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_ARG="build/web"
BENCH=0
MAX_WIRE_MB="35"
MAX_UNPACKED_MB="65"
COMMIT_ARG="${BUILD_COMMIT:-}"

while [ $# -gt 0 ]; do
	case "$1" in
	--out)
		require_value "$#" "${2:-}" "$1"
		OUT_ARG="$2"
		shift
		;;
	--bench)
		BENCH=1
		;;
	--max-wire-mb)
		require_value "$#" "${2:-}" "$1"
		MAX_WIRE_MB="$2"
		shift
		;;
	--max-unpacked-mb)
		require_value "$#" "${2:-}" "$1"
		MAX_UNPACKED_MB="$2"
		shift
		;;
	--commit)
		require_value "$#" "${2:-}" "$1"
		COMMIT_ARG="$2"
		shift
		;;
	-h | --help)
		sed -n '2,18p' "$0"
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
import fnmatch
import gzip
import hashlib
import math
import os
import pathlib
import re
import shutil
import struct
import sys
import tempfile

BYTES_PER_MB = 1_000_000
BYTES_PER_MIB = 1_048_576
KNOWN_WEB_EXPORT_FILES = frozenset(
    {
        "index.html",
        "index.js",
        "index.wasm",
        "index.wasm.gz",
        "index.pck",
        "index.pck.gz",
        "index.png",
        "index.icon.png",
        "index.apple-touch-icon.png",
        "index.audio.worklet.js",
        "index.audio.position.worklet.js",
        "web_splash.webp",
    }
)


def parse_positive_mb(raw: str, flag: str) -> float:
    text = raw.strip()
    if not text:
        raise RuntimeError(f"{flag} must be a positive finite number (got {raw!r})")
    try:
        val = float(text)
    except ValueError as exc:
        raise RuntimeError(f"{flag} must be a positive finite number (got {raw!r})") from exc
    if not math.isfinite(val) or val <= 0:
        raise RuntimeError(f"{flag} must be a positive finite number (got {raw!r})")
    return val


def is_known_web_export_file(name: str) -> bool:
    return name in KNOWN_WEB_EXPORT_FILES


def canonicalize_target(raw_path: pathlib.Path) -> pathlib.Path:
    abs_path = pathlib.Path(os.path.abspath(str(raw_path)))
    missing_parts: list[str] = []
    cur = abs_path
    while not cur.exists() and not cur.is_symlink():
        parent = cur.parent
        if parent == cur:
            break
        missing_parts.append(cur.name)
        cur = parent
    resolved_base = pathlib.Path(os.path.realpath(str(cur)))
    for part in reversed(missing_parts):
        resolved_base = resolved_base / part
    return resolved_base


def validate_out_dir(repo_root: pathlib.Path, out_path: pathlib.Path) -> pathlib.Path:
    if not str(out_path).strip():
        raise RuntimeError("--out must not be empty")
    if out_path.is_symlink():
        raise RuntimeError(f"refusing symlink export destination: {out_path}")

    repo_real = pathlib.Path(os.path.realpath(str(repo_root)))
    out_real = canonicalize_target(out_path)

    forbidden_exact = {
        pathlib.Path("/"),
        pathlib.Path(os.path.realpath(str(pathlib.Path.home()))),
        pathlib.Path(os.path.realpath("/tmp")),
        pathlib.Path(os.path.realpath(tempfile.gettempdir())),
        repo_real,
    }
    if out_real in forbidden_exact:
        raise RuntimeError(f"refusing unsafe export destination: {out_real}")
    if out_real in repo_real.parents:
        raise RuntimeError(f"refusing export destination that is an ancestor of repo root: {out_real}")

    if repo_real in out_real.parents:
        allowed_roots = (
            repo_real / "build",
            repo_real / "exports",
            repo_real / "out",
        )
        if not any(root in out_real.parents for root in allowed_roots):
            raise RuntimeError(
                f"refusing export destination inside source checkout ({out_real}); "
                "use a subdirectory under build/, exports/, out/, or an external directory"
            )

    if out_real.exists():
        if not out_real.is_dir():
            raise RuntimeError(f"export destination exists and is not a directory: {out_real}")
        unrelated = []
        for entry in sorted(out_real.iterdir()):
            if entry.is_symlink() or not entry.is_file() or not is_known_web_export_file(entry.name):
                unrelated.append(entry.name)
        if unrelated:
            sample = ", ".join(unrelated[:8])
            raise RuntimeError(
                f"refusing to overwrite non-empty destination containing unrelated entries "
                f"({out_real}): {sample}"
            )

    return out_real


def install_export_output(repo_root: pathlib.Path, export_tmp: pathlib.Path, out_path: pathlib.Path) -> None:
    repo_real = pathlib.Path(os.path.realpath(str(repo_root)))
    out_real = validate_out_dir(repo_root, out_path)
    staged_files = []
    for src in sorted(export_tmp.iterdir()):
        if src.is_symlink() or not src.is_file() or not is_known_web_export_file(src.name):
            raise RuntimeError(f"unexpected generated export artifact in staging output: {src}")
        staged_files.append(src)
    out_real.mkdir(parents=True, exist_ok=True)
    existing = list(out_real.iterdir())
    for entry in existing:
        if entry.is_symlink() or not entry.is_file() or not is_known_web_export_file(entry.name):
            raise RuntimeError(f"unexpected entry in export destination during install: {entry}")
    for entry in existing:
        entry.unlink()
    for src in staged_files:
        shutil.copy2(src, out_real / src.name)
    build_root = repo_real / "build"
    if build_root in out_real.parents:
        (build_root / ".gdignore").touch()


def load_gitignore_rules(repo_root: pathlib.Path) -> list[str]:
    gi = repo_root / ".gitignore"
    if not gi.is_file():
        return []
    rules = []
    for raw in gi.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or line.startswith("!"):
            continue
        rules.append(line)
    return rules


def matches_gitignore(rel_posix: str, is_dir: bool, rules: list[str]) -> bool:
    parts = rel_posix.split("/")
    if parts[0] in {".git", ".godot", ".import", "build", "exports", ".venv", ".worktrees", "out"}:
        return True
    if "__pycache__" in parts:
        return True
    if len(parts) >= 3 and parts[0] == "assets" and "work" in parts[1:]:
        return True
    name = parts[-1]
    if name == ".env" or name.startswith(".env."):
        return True
    for rule in rules:
        dir_only = rule.endswith("/")
        pat = rule.rstrip("/")
        anchored = pat.startswith("/")
        pat = pat.lstrip("/")
        if dir_only and not is_dir:
            # Also match descendants of an ignored directory.
            if "**/" in pat:
                suffix = pat.split("**/", 1)[1]
                if suffix in parts[:-1]:
                    return True
            elif anchored:
                if rel_posix.startswith(pat + "/"):
                    return True
            else:
                if pat in parts[:-1]:
                    return True
            continue
        if "**/" in pat:
            prefix, suffix = pat.split("**/", 1)
            if prefix:
                if not rel_posix.startswith(prefix):
                    continue
                rem = rel_posix[len(prefix):]
            else:
                rem = rel_posix
            if any(fnmatch.fnmatchcase(seg, suffix) for seg in rem.split("/")):
                return True
        elif "/" in pat:
            if fnmatch.fnmatchcase(rel_posix, pat):
                return True
        else:
            if fnmatch.fnmatchcase(name, pat) or fnmatch.fnmatchcase(rel_posix, pat):
                return True
    return False


def stage_copy_non_git(repo_root: pathlib.Path, staging_proj: pathlib.Path) -> None:
    rules = load_gitignore_rules(repo_root)
    for dirpath, dirnames, filenames in os.walk(repo_root):
        rel_dir = pathlib.Path(dirpath).relative_to(repo_root)
        rel_dir_posix = "" if rel_dir == pathlib.Path(".") else rel_dir.as_posix()
        kept_dirs = []
        for d in sorted(dirnames):
            rel = f"{rel_dir_posix}/{d}" if rel_dir_posix else d
            if not matches_gitignore(rel, True, rules):
                kept_dirs.append(d)
                (staging_proj / rel).mkdir(parents=True, exist_ok=True)
        dirnames[:] = kept_dirs
        for fname in sorted(filenames):
            rel = f"{rel_dir_posix}/{fname}" if rel_dir_posix else fname
            if matches_gitignore(rel, False, rules):
                continue
            src = pathlib.Path(dirpath) / fname
            dst = staging_proj / rel
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dst)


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


def godot_escape(value: str) -> str:
    return value.replace("\\", "\\\\").replace('"', '\\"')


def resolve_abs_path(raw: str, label: str) -> str:
    if not raw.strip():
        raise RuntimeError(f"{label} must not be empty")
    return str(canonicalize_target(pathlib.Path(raw)))


def set_preset_custom_templates(presets_path: pathlib.Path, release_tpl: str, debug_tpl: str) -> None:
    text = presets_path.read_text(encoding="utf-8")
    abs_release = resolve_abs_path(release_tpl, "custom_template/release")
    abs_debug = resolve_abs_path(debug_tpl, "custom_template/debug") if debug_tpl else ""
    rel_line = f'custom_template/release="{godot_escape(abs_release)}"'
    dbg_line = f'custom_template/debug="{godot_escape(abs_debug)}"'
    if re.search(r'^custom_template/release="[^"]*"$', text, flags=re.MULTILINE):
        text = re.sub(
            r'^custom_template/release="[^"]*"$',
            lambda _: rel_line,
            text,
            count=1,
            flags=re.MULTILINE,
        )
    else:
        text = text.rstrip("\n") + "\n" + rel_line + "\n"
    if abs_debug:
        if re.search(r'^custom_template/debug="[^"]*"$', text, flags=re.MULTILINE):
            text = re.sub(
                r'^custom_template/debug="[^"]*"$',
                lambda _: dbg_line,
                text,
                count=1,
                flags=re.MULTILINE,
            )
        else:
            text = text.rstrip("\n") + "\n" + dbg_line + "\n"
    presets_path.write_text(text, encoding="utf-8")


def prepare_bench(staging: pathlib.Path, commit: str) -> None:
    if not re.fullmatch(r"[0-9a-f]{40}", commit):
        raise RuntimeError(f"invalid --commit SHA: {commit!r}")
    stamp = staging / "tools/web_bench/build_stamp.gd"
    stamp.write_text(
        f'extends RefCounted\n\nconst COMMIT: String = "{commit}"\n',
        encoding="utf-8",
    )
    # Trim staging tests/, tools/capture/, and tools/web_bench/ down to only runtime bench files.
    tests_dir = staging / "tests"
    if tests_dir.is_dir():
        for entry in list(tests_dir.iterdir()):
            if entry.name != "helpers":
                if entry.is_dir():
                    shutil.rmtree(entry)
                else:
                    entry.unlink()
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
            if entry.suffix in {".py", ".sh", ".md"} or entry.name == "__pycache__":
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


def parse_exclude_filters(presets_path: pathlib.Path) -> list[str]:
    text = presets_path.read_text(encoding="utf-8")
    m = re.search(r'^exclude_filter="([^"]*)"$', text, flags=re.MULTILINE)
    if not m:
        raise RuntimeError(f"{presets_path} missing exclude_filter")
    return [p.strip() for p in m.group(1).split(",") if p.strip()]


def path_variants(p: str) -> list[str]:
    variants = [p]
    cur = p
    for suffix in (".remap", ".import", ".uid"):
        if cur.endswith(suffix):
            cur = cur[: -len(suffix)]
            variants.append(cur)
    return variants


def matches_exclude_pattern(p: str, pat: str) -> bool:
    for cand in path_variants(p):
        if "/" in pat:
            if fnmatch.fnmatchcase(cand, pat):
                return True
        else:
            base = pathlib.PurePosixPath(cand).name
            if fnmatch.fnmatchcase(cand, pat) or fnmatch.fnmatchcase(base, pat):
                return True
    return False


def is_work_asset(p: str) -> bool:
    parts = p.split("/")
    return len(parts) >= 3 and parts[0] == "assets" and "work" in parts[1:-1]


def is_bench_allowed(p: str) -> bool:
    for cand in path_variants(p):
        if cand.endswith((".md", ".py", ".sh")):
            return False
    if p.startswith("tests/helpers/"):
        return True
    if p in {
        "tools/capture/perf_summary.gd",
        "tools/capture/perf_summary.gd.uid",
        "tools/capture/perf_summary.gdc",
        "tools/capture/perf_summary.gd.remap",
    }:
        return True
    if p.startswith("tools/web_bench/") and "/__pycache__/" not in p:
        return True
    return False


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


def audit_pck(pck_path: pathlib.Path, presets_path: pathlib.Path, bench: bool) -> None:
    paths = list_pck_paths(pck_path)
    norm = [p.removeprefix("res://") for p in paths]
    exclude_patterns = parse_exclude_filters(presets_path)

    bad = []
    for p in norm:
        if is_work_asset(p):
            bad.append(p)
            continue
        matched = any(matches_exclude_pattern(p, pat) for pat in exclude_patterns)
        if not matched:
            continue
        if bench and is_bench_allowed(p):
            continue
        bad.append(p)

    if bad:
        sample = ", ".join(bad[:10])
        mode = "bench" if bench else "production"
        raise RuntimeError(f"{mode} index.pck contains {len(bad)} forbidden entries: {sample}")

    if bench:
        if (
            "tools/web_bench/web_boot.tscn" not in norm
            and "tools/web_bench/web_boot.tscn.remap" not in norm
        ):
            raise RuntimeError("bench index.pck missing tools/web_bench/web_boot.tscn")
        print(f"export_web.sh: audited bench index.pck ({len(norm)} files, 0 forbidden entries)")
    else:
        print(f"export_web.sh: audited index.pck ({len(norm)} files, 0 forbidden entries)")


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
    presets_path: pathlib.Path,
    splash_src: pathlib.Path,
    bench: bool,
    max_wire_mb: float,
    max_unpacked_mb: float,
) -> None:
    for req in ("index.html", "index.js", "index.wasm", "index.pck"):
        p = export_dir / req
        if not p.is_file() or p.stat().st_size == 0:
            raise RuntimeError(f"missing or empty export file: {p}")

    audit_pck(export_dir / "index.pck", presets_path, bench)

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

    max_wire_bytes = int(max_wire_mb * BYTES_PER_MB)
    max_unpacked_bytes = int(max_unpacked_mb * BYTES_PER_MB)

    print("export_web.sh: output files")
    for p in files:
        sz = p.stat().st_size
        print(
            f"  {sz:12d} bytes  ({sz / BYTES_PER_MB:6.2f} MB / {sz / BYTES_PER_MIB:6.2f} MiB)  {p.name}"
        )
    print(
        f"export_web.sh: wire/on-disk total = {disk_total} bytes "
        f"({disk_total / BYTES_PER_MB:.2f} MB / {disk_total / BYTES_PER_MIB:.2f} MiB; "
        f"limit {max_wire_mb:g} MB = {max_wire_bytes} bytes)"
    )
    print(
        f"export_web.sh: decompressed total = {unpacked_total} bytes "
        f"({unpacked_total / BYTES_PER_MB:.2f} MB / {unpacked_total / BYTES_PER_MIB:.2f} MiB; "
        f"limit {max_unpacked_mb:g} MB = {max_unpacked_bytes} bytes)"
    )
    print(f"export_web.sh: inline script CSP hash = {csp_hash}")

    if not bench:
        for raw_name in ("index.wasm", "index.pck"):
            if (export_dir / raw_name).exists():
                raise RuntimeError(f"raw {raw_name} must not exist in production output")
        for gz_name in ("index.wasm.gz", "index.pck.gz"):
            if not (export_dir / gz_name).is_file():
                raise RuntimeError(f"missing {gz_name} in production output")
        if disk_total > max_wire_bytes:
            raise RuntimeError(
                f"wire/on-disk total {disk_total / BYTES_PER_MB:.2f} MB ({disk_total} bytes) "
                f"exceeds limit {max_wire_mb:g} MB ({max_wire_bytes} bytes)"
            )

    if unpacked_total > max_unpacked_bytes:
        raise RuntimeError(
            f"decompressed total {unpacked_total / BYTES_PER_MB:.2f} MB ({unpacked_total} bytes) "
            f"exceeds limit {max_unpacked_mb:g} MB ({max_unpacked_bytes} bytes)"
        )


cmd = sys.argv[1]
if cmd == "validate":
    parse_positive_mb(sys.argv[2], "--max-wire-mb")
    parse_positive_mb(sys.argv[3], "--max-unpacked-mb")
    commit_arg = sys.argv[4]
    if commit_arg and not re.fullmatch(r"[0-9a-f]{40}", commit_arg):
        raise RuntimeError(f"invalid --commit SHA: {commit_arg!r}")
    validate_out_dir(pathlib.Path(sys.argv[5]), pathlib.Path(sys.argv[6]))
elif cmd == "resolve-path":
    print(resolve_abs_path(sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else "path"))
elif cmd == "manifest":
    print(manifest_hash(pathlib.Path(sys.argv[2])))
elif cmd == "stage-copy":
    stage_copy_non_git(pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3]))
elif cmd == "prepare":
    staging = pathlib.Path(sys.argv[2])
    bench = sys.argv[3] == "1"
    commit = sys.argv[4]
    release_tpl = sys.argv[5]
    debug_tpl = sys.argv[6]
    patch_project_godot(staging / "project.godot", bench)
    slimmed = slim_texture_imports(staging)
    print(f"export_web.sh: slimmed {slimmed} texture .import files in isolated staging")
    set_preset_custom_templates(staging / "export_presets.cfg", release_tpl, debug_tpl)
    if bench:
        prepare_bench(staging, commit)
        print(f"export_web.sh: configured --bench staging at commit {commit}")
elif cmd == "finalize":
    finalize_export(
        pathlib.Path(sys.argv[2]),
        pathlib.Path(sys.argv[3]),
        pathlib.Path(sys.argv[4]),
        sys.argv[5] == "1",
        parse_positive_mb(sys.argv[6], "--max-wire-mb"),
        parse_positive_mb(sys.argv[7], "--max-unpacked-mb"),
    )
elif cmd == "install-out":
    install_export_output(
        pathlib.Path(sys.argv[2]),
        pathlib.Path(sys.argv[3]),
        pathlib.Path(sys.argv[4]),
    )
else:
    raise RuntimeError(f"unknown helper command: {cmd}")
PYEOF

# Validate limits, commit format, and destination BEFORE doing any work.
python3 "$HELPER" validate "$MAX_WIRE_MB" "$MAX_UNPACKED_MB" "$COMMIT_ARG" "$REPO_ROOT" "$OUT_DIR"

# Refuse a dirty git checkout upfront (tracked-only staging must match working tree).
if [ -e "$REPO_ROOT/.git" ]; then
	pre_dirty="$(git -C "$REPO_ROOT" status --porcelain)"
	if [ -n "$pre_dirty" ]; then
		echo "export_web.sh: ERROR — source git working tree is dirty before export:" >&2
		echo "$pre_dirty" >&2
		exit 1
	fi
fi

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

RAW_TEMPLATES_ROOT="${GODOT_TEMPLATES_DIR:-$(default_templates_root)}"
TEMPLATES_ROOT="$(python3 "$HELPER" resolve-path "$RAW_TEMPLATES_ROOT" "GODOT_TEMPLATES_DIR")"
GODOT_TEMPLATES_DIR="$TEMPLATES_ROOT" bash "$REPO_ROOT/tools/get_godot_templates.sh"

WEB_RELEASE_TEMPLATE="$TEMPLATES_ROOT/$VERSION_PREFIX/web_nothreads_release.zip"
WEB_DEBUG_TEMPLATE="$TEMPLATES_ROOT/$VERSION_PREFIX/web_nothreads_debug.zip"
if [ ! -f "$WEB_RELEASE_TEMPLATE" ]; then
	echo "export_web.sh: missing release web template at $WEB_RELEASE_TEMPLATE" >&2
	exit 1
fi
if [ ! -f "$WEB_DEBUG_TEMPLATE" ]; then
	WEB_DEBUG_TEMPLATE=""
fi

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

PRE_MANIFEST="$(python3 "$HELPER" manifest "$REPO_ROOT")"

STAGING_PROJ="$STAGING_DIR/project"
EXPORT_TMP="$STAGING_DIR/export_out"
mkdir -p "$STAGING_PROJ" "$EXPORT_TMP"

if [ -e "$REPO_ROOT/.git" ]; then
	git -C "$REPO_ROOT" archive HEAD | tar -C "$STAGING_PROJ" -xf -
else
	python3 "$HELPER" stage-copy "$REPO_ROOT" "$STAGING_PROJ"
fi

python3 "$HELPER" prepare "$STAGING_PROJ" "$BENCH" "$BENCH_COMMIT" "$WEB_RELEASE_TEMPLATE" "$WEB_DEBUG_TEMPLATE"

echo "export_web.sh: importing staging project..."
"$GODOT" --headless --import --path "$STAGING_PROJ"

echo "export_web.sh: exporting Web release preset..."
"$GODOT" --headless --path "$STAGING_PROJ" --export-release "Web" "$EXPORT_TMP/index.html"

python3 "$HELPER" finalize "$EXPORT_TMP" "$REPO_ROOT/export_presets.cfg" "$REPO_ROOT/tools/web_splash.webp" "$BENCH" "$MAX_WIRE_MB" "$MAX_UNPACKED_MB"

python3 "$HELPER" install-out "$REPO_ROOT" "$EXPORT_TMP" "$OUT_DIR"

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
