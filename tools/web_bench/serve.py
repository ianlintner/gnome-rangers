#!/usr/bin/env python3
"""Serves one benchmark export and waits for the fight report of one Chrome run.

The page is served once, to the address only the launched Chrome is given. It gets a small
probe that counts WebGL program links and WebAudio playback and posts `window.__grBench`
back here. Exits 0 when the run passes the gates, 1 when it does not, 2 when no complete
report arrives in time.
"""

import functools
import hashlib
import http.server
import math
import os
import pathlib
import re
import secrets
import subprocess
import sys
import tempfile
import threading
import urllib.parse

PROBE = b"""<script>
(() => {
  const t0 = performance.now();
  const links = [];
  const sounds = new Map();
  let midFight = 0;
  const fighting = () => window.__grBench && window.__grBench.status === "fighting";
  const proto = WebGL2RenderingContext.prototype;
  const link = proto.linkProgram;
  proto.linkProgram = function (program) {
    links.push(((performance.now() - t0) / 1000).toFixed(1));
    if (fighting()) midFight += 1;
    return link.call(this, program);
  };
  const source = AudioBufferSourceNode.prototype;
  const start = source.start;
  source.start = function (...args) {
    if (fighting() && this.context.state === "running" && this.buffer) {
      const length = this.buffer.duration.toFixed(4);
      sounds.set(length, (sounds.get(length) || 0) + 1);
    }
    return start.apply(this, args);
  };
  let sent = "";
  const post = (text) => fetch("/report/@TOKEN@", { method: "POST", body: text }).catch(() => {});
  addEventListener("error", (e) => post("error " + e.message));
  setInterval(() => {
    const bench = window.__grBench;
    if (!bench) return;
    const now = bench.status + " " + (bench.row || "");
    if (now === sent) return;
    sent = now;
    const at = ((performance.now() - t0) / 1000).toFixed(1);
    if (bench.status === "done") {
      post("done\\n" + bench.report + "\\nlinks_mid_fight=" + midFight +
           "\\nsounds_started=" + [...sounds].map(([s, n]) => s + ":" + n).join(" ") +
           "\\nprogram_links_at_s=" + links.join(" "));
    } else {
      post("progress " + at + " links=" + links.length + " " + now);
    }
  }, 500);
})();
</script>
"""

GATES = (("median_fps", 55.0), ("min_1s_fps", 30.0))
BOSS_LOOPS = {"1": "boss_loop.wav", "2": "skarn_loop.wav"}
## Cues every on-foot fight makes; each must reach the browser's audio output.
REQUIRED_CUES = ("swing", "armour_hit")
## Seconds by which a browser buffer may differ from the game's stream length.
LENGTH_SLACK = 0.002
MAX_REPORT_BYTES = 1 << 20
## Every final report states each of these exactly once.
NUMBERS = ("median_fps", "min_1s_fps")
COUNTS = ("frames_gt_100ms", "links_mid_fight")
TEXTS = (
    "act",
    "outcome",
    "build_commit",
    "boss_loop_played",
    "sounds_registered",
    "sfx_played",
    "sounds_started",
    "program_links_at_s",
)


class Handler(http.server.SimpleHTTPRequestHandler):
    """One run: `launch` opens the page once, `token` names the report address it learns."""

    extensions_map = dict(
        http.server.SimpleHTTPRequestHandler.extensions_map, **{".wasm": "application/wasm"}
    )

    def __init__(self, *args, run, **kwargs):
        self.run = run
        super().__init__(*args, **kwargs)

    def log_message(self, *args):
        pass

    def do_GET(self):
        address = urllib.parse.urlsplit(self.path)
        if address.path not in ("/", "/index.html"):
            super().do_GET()
            return
        launch = urllib.parse.parse_qs(address.query).get("launch", [""])[0]
        if not self.run.claim(launch):
            self.send_error(404)
            return
        with open(self.translate_path("/index.html"), "rb") as page:
            probe = PROBE.replace(b"@TOKEN@", self.run.token.encode())
            body = page.read().replace(b"<head>", b"<head>\n" + probe, 1)
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        if not secrets.compare_digest(self.path.encode(), b"/report/" + self.run.token.encode()):
            self.send_error(404)
            return
        length = self.headers.get("Content-Length", "")
        if not (length.isascii() and length.isdigit() and 0 < int(length) <= MAX_REPORT_BYTES):
            self.send_error(400)
            return
        body = self.rfile.read(int(length))
        if len(body) != int(length):
            self.send_error(400)
            return
        text = body.decode("utf-8", "replace")
        if not text.startswith("done\n"):
            print(text[:300], flush=True)
        else:
            problems = self.run.finish(text[len("done\n") :])
            if problems:
                print("report rejected: " + ", ".join(problems), flush=True)
                self.send_error(400)
                return
        self.send_response(204)
        self.end_headers()


class Run:
    def __init__(self, act):
        self.act = act
        self.launch = secrets.token_urlsafe(24)
        self.token = secrets.token_urlsafe(24)
        self.done = threading.Event()
        self.report = None
        self._claimed = False
        self._lock = threading.Lock()

    def claim(self, launch):
        """True for the first request that knows the launch address, and never again."""
        with self._lock:
            if self._claimed or not secrets.compare_digest(launch.encode(), self.launch.encode()):
                return False
            self._claimed = True
            return True

    def finish(self, report):
        """Keeps the first complete report of this act; returns why `report` is not one."""
        problems = malformed(report, self.act)
        if not problems:
            with self._lock:
                if self.report is None:
                    self.report = report
                    self.done.set()
        return problems


def fields(report):
    """The `key=value` lines of `report`, and the keys that appear more than once."""
    values = {}
    repeated = []
    for line in report.splitlines():
        key, found, value = line.partition("=")
        # Rows are comma separated and the header has spaces; only `key=value` lines count.
        if not found or "," in key or " " in key:
            continue
        if key in values:
            repeated.append(key)
        values[key] = value
    return values, repeated


def _number(text):
    try:
        number = float(text)
    except ValueError:
        return None
    return number if math.isfinite(number) else None


def _pairs(text):
    """`name:number name:number` as a dict, or None when any part is something else."""
    pairs = {}
    for part in text.split():
        name, _, value = part.rpartition(":")
        if not name or _number(value) is None:
            return None
        pairs[name] = float(value)
    return pairs


def malformed(report, act):
    """Why `report` is not a complete report of `act`; empty when it is one."""
    values, repeated = fields(report)
    problems = ["duplicate %s" % key for key in repeated]
    problems += ["no %s" % key for key in NUMBERS + COUNTS + TEXTS if key not in values]
    if problems:
        return problems
    if values["act"] != act:
        problems.append("act=%s, wanted %s" % (values["act"], act))
    problems += ["bad %s" % key for key in NUMBERS if _number(values[key]) is None]
    problems += [
        "bad %s" % key for key in COUNTS if not re.fullmatch(r"[0-9]{1,9}", values[key])
    ]
    if not re.fullmatch(r"[0-9]+/[0-9]+", values["sounds_registered"]):
        problems.append("bad sounds_registered")
    problems += [
        "bad %s" % key for key in ("sfx_played", "sounds_started") if _pairs(values[key]) is None
    ]
    return problems


def passes(report, act, commit=""):
    """The reasons `report` does not pass the gates for `act`; empty when it does."""
    failures = malformed(report, act)
    if failures:
        return failures
    values = fields(report)[0]
    for key, wanted in (
        ("outcome", "victory"),
        ("frames_gt_100ms", "0"),
        ("links_mid_fight", "0"),
        ("boss_loop_played", BOSS_LOOPS[act]),
    ):
        if values[key] != wanted:
            failures.append("%s=%s, wanted %s" % (key, values[key], wanted))
    for key, floor in GATES:
        if float(values[key]) < floor:
            failures.append("%s=%s < %s" % (key, values[key], floor))
    registered, _, total = values["sounds_registered"].partition("/")
    if registered != total or int(total) == 0:
        failures.append("sounds_registered=%s" % values["sounds_registered"])
    # No boot links at all means the probe never saw the renderer.
    if not values["program_links_at_s"].split():
        failures.append("no program link was observed")
    built = values["build_commit"]
    if not re.fullmatch(r"[0-9a-f]{40}", built) or commit not in ("", built):
        failures.append("build_commit=%s, wanted %s" % (built, commit or "a commit"))
    played = _pairs(values["sfx_played"])
    started = [float(length) for length in _pairs(values["sounds_started"])]
    failures += ["cue %s never played" % cue for cue in REQUIRED_CUES if cue not in played]
    failures += [
        "cue %s never started in WebAudio" % cue
        for cue, length in played.items()
        if not any(abs(length - other) <= LENGTH_SLACK for other in started)
    ]
    return failures


def main():
    chrome_path, bench_dir, act, out_path, timeout = sys.argv[1:6]
    commit = sys.argv[6] if len(sys.argv) > 6 else ""
    run = Run(act)
    handler = functools.partial(Handler, run=run, directory=bench_dir)
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    url = "http://127.0.0.1:%d/index.html?fight=1&act=%s&launch=%s" % (
        server.server_address[1],
        act,
        run.launch,
    )
    with open(os.path.join(bench_dir, "index.pck"), "rb") as pack:
        pack_sha256 = hashlib.sha256(pack.read()).hexdigest()
    # A fresh profile per run, so no compiled shader is left over from an earlier one.
    with tempfile.TemporaryDirectory(prefix="gr-web-bench-") as profile:
        # The command line is readable by other users; this file in the private profile is not.
        start = pathlib.Path(profile, "start.html")
        start.write_text("<script>location.replace(%r)</script>" % url, encoding="utf-8")
        chrome = subprocess.Popen(
            [
                chrome_path,
                "--headless=new",
                "--user-data-dir=" + profile,
                "--no-first-run",
                "--no-default-browser-check",
                "--use-angle=metal",
                "--mute-audio",
                "--autoplay-policy=no-user-gesture-required",
                "--disable-frame-rate-limit",
                "--disable-gpu-vsync",
                # Headless keeps room for the browser chrome: this gives a 1280x720 page.
                "--window-size=1280,863",
                start.as_uri(),
            ],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        try:
            arrived = run.done.wait(float(timeout))
        finally:
            chrome.terminate()
            try:
                chrome.wait(20)
            except subprocess.TimeoutExpired:
                chrome.kill()
                chrome.wait()
    server.shutdown()
    if not arrived:
        print("act %s: no complete report within %s s" % (act, timeout))
        return 2
    with open(out_path, "w", encoding="utf-8") as out:
        out.write("%s\npack_sha256=%s\n" % (run.report, pack_sha256))
    failures = passes(run.report, act, commit)
    print("act %s: %s" % (act, "PASS" if not failures else "FAIL " + ", ".join(failures)))
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
