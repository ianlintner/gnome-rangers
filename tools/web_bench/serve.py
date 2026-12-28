#!/usr/bin/env python3
"""Serves one benchmark export and waits for the fight report of one Chrome run.

The served index.html gets a small probe that counts WebGL program links and posts
`window.__grBench` back here. Exits 0 when the run passes the gates, 1 when it does not,
2 when no report arrives in time.
"""

import functools
import http.server
import math
import secrets
import subprocess
import sys
import tempfile
import threading

PROBE = b"""<script>
(() => {
  const t0 = performance.now();
  const links = [];
  let midFight = 0;
  const proto = WebGL2RenderingContext.prototype;
  const link = proto.linkProgram;
  proto.linkProgram = function (program) {
    links.push(((performance.now() - t0) / 1000).toFixed(1));
    if (window.__grBench && window.__grBench.status === "fighting") midFight += 1;
    return link.call(this, program);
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
MAX_REPORT_BYTES = 1 << 20


class Handler(http.server.SimpleHTTPRequestHandler):
    """One run: `token` names the report address only the served page learns."""

    extensions_map = dict(
        http.server.SimpleHTTPRequestHandler.extensions_map, **{".wasm": "application/wasm"}
    )

    def __init__(self, *args, run, **kwargs):
        self.run = run
        super().__init__(*args, **kwargs)

    def log_message(self, *args):
        pass

    def do_GET(self):
        if self.path.split("?")[0] in ("/", "/index.html"):
            with open(self.translate_path("/index.html"), "rb") as page:
                probe = PROBE.replace(b"@TOKEN@", self.run.token.encode())
                body = page.read().replace(b"<head>", b"<head>\n" + probe, 1)
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        super().do_GET()

    def do_POST(self):
        if not secrets.compare_digest(self.path.encode(), b"/report/" + self.run.token.encode()):
            self.send_error(404)
            return
        length = self.headers.get("Content-Length", "")
        if not (length.isascii() and length.isdigit() and 0 < int(length) <= MAX_REPORT_BYTES):
            self.send_error(400)
            return
        text = self.rfile.read(int(length)).decode("utf-8", "replace")
        self.send_response(204)
        self.end_headers()
        if not text.startswith("done\n"):
            print(text[:300], flush=True)
        else:
            self.run.finish(text[len("done\n") :])


class Run:
    def __init__(self):
        self.token = secrets.token_urlsafe(24)
        self.done = threading.Event()
        self.report = None
        self._lock = threading.Lock()

    def finish(self, report):
        """Keeps the first final report; later ones change nothing."""
        with self._lock:
            if self.report is None:
                self.report = report
                self.done.set()


def passes(report, act):
    """The reasons `report` does not pass the gates for `act`; empty when it does."""
    values = {}
    failures = []
    for line in report.splitlines():
        key, found, value = line.partition("=")
        # Rows are comma separated and the header has spaces; only `key=value` lines count.
        if not found or "," in key or " " in key:
            continue
        if key in values:
            failures.append("duplicate %s" % key)
        values[key] = value
    for key, wanted in (
        ("act", act),
        ("outcome", "victory"),
        ("frames_gt_100ms", "0"),
        ("links_mid_fight", "0"),
        ("boss_loop_played", BOSS_LOOPS[act]),
    ):
        if values.get(key) != wanted:
            failures.append("%s=%s, wanted %s" % (key, values.get(key), wanted))
    for key, floor in GATES:
        try:
            number = float(values.get(key, ""))
        except ValueError:
            number = math.nan
        if not (math.isfinite(number) and number >= floor):
            failures.append("%s=%s < %s" % (key, values.get(key), floor))
    registered, _, total = values.get("sounds_registered", "").partition("/")
    if not (registered.isdigit() and registered == total and registered != "0"):
        failures.append("sounds_registered=%s" % values.get("sounds_registered"))
    return failures


def main():
    chrome_path, bench_dir, act, out_path, timeout = sys.argv[1:6]
    run = Run()
    handler = functools.partial(Handler, run=run, directory=bench_dir)
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    url = "http://127.0.0.1:%d/index.html?fight=1&act=%s" % (server.server_address[1], act)
    # A fresh profile per run, so no compiled shader is left over from an earlier one.
    with tempfile.TemporaryDirectory(prefix="gr-web-bench-") as profile:
        chrome = subprocess.Popen(
            [
                chrome_path,
                "--headless=new",
                "--user-data-dir=" + profile,
                "--no-first-run",
                "--no-default-browser-check",
                "--use-angle=metal",
                "--mute-audio",
                "--disable-frame-rate-limit",
                "--disable-gpu-vsync",
                # Headless keeps room for the browser chrome: this gives a 1280x720 page.
                "--window-size=1280,863",
                url,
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
        print("act %s: no report within %s s" % (act, timeout))
        return 2
    with open(out_path, "w", encoding="utf-8") as out:
        out.write(run.report + "\n")
    failures = passes(run.report, act)
    print("act %s: %s" % (act, "PASS" if not failures else "FAIL " + ", ".join(failures)))
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
