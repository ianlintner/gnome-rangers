#!/usr/bin/env python3
"""Serves one benchmark export and waits for the fight report of one Chrome run.

The served index.html gets a small probe that counts WebGL program links and posts
`window.__grBench` back here. Exits 0 when the run passes the gates, 1 when it does not,
2 when no report arrives in time.
"""

import functools
import http.server
import subprocess
import sys
import tempfile
import threading

PROBE = b"""<script>
(() => {
  const t0 = performance.now();
  const links = [];
  const proto = WebGL2RenderingContext.prototype;
  const link = proto.linkProgram;
  proto.linkProgram = function (program) {
    links.push(((performance.now() - t0) / 1000).toFixed(1));
    return link.call(this, program);
  };
  let sent = "";
  const post = (text) => fetch("/report", { method: "POST", body: text }).catch(() => {});
  addEventListener("error", (e) => post("error " + e.message));
  setInterval(() => {
    const bench = window.__grBench;
    if (!bench) return;
    const now = bench.status + " " + (bench.row || "");
    if (now === sent) return;
    sent = now;
    const at = ((performance.now() - t0) / 1000).toFixed(1);
    if (bench.status === "done") {
      post("done\\n" + bench.report + "\\nprogram_links_at_s=" + links.join(" "));
    } else {
      post("progress " + at + " links=" + links.length + " " + now);
    }
  }, 500);
})();
</script>
"""

GATES = (("median_fps", 55.0), ("min_1s_fps", 30.0))


class Handler(http.server.SimpleHTTPRequestHandler):
    report = None
    done = threading.Event()
    extensions_map = dict(
        http.server.SimpleHTTPRequestHandler.extensions_map, **{".wasm": "application/wasm"}
    )

    def log_message(self, *args):
        pass

    def do_GET(self):
        if self.path.split("?")[0] in ("/", "/index.html"):
            with open(self.translate_path("/index.html"), "rb") as page:
                body = page.read().replace(b"<head>", b"<head>\n" + PROBE, 1)
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        super().do_GET()

    def do_POST(self):
        text = self.rfile.read(int(self.headers["Content-Length"])).decode("utf-8", "replace")
        self.send_response(204)
        self.end_headers()
        if text.startswith("done\n"):
            Handler.report = text[len("done\n") :]
            Handler.done.set()
        else:
            print(text, flush=True)


def passes(report):
    values = dict(line.split("=", 1) for line in report.splitlines() if "=" in line.split(",")[0])
    failures = []
    if values.get("outcome") != "victory":
        failures.append("outcome=%s" % values.get("outcome"))
    for key, floor in GATES:
        if float(values.get(key, 0.0)) < floor:
            failures.append("%s=%s < %s" % (key, values.get(key), floor))
    if values.get("frames_gt_100ms") != "0":
        failures.append("frames_gt_100ms=%s" % values.get("frames_gt_100ms"))
    return failures


def main():
    chrome_path, bench_dir, act, out_path, timeout = sys.argv[1:6]
    handler = functools.partial(Handler, directory=bench_dir)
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
            arrived = Handler.done.wait(float(timeout))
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
        out.write(Handler.report + "\n")
    failures = passes(Handler.report)
    print("act %s: %s" % (act, "PASS" if not failures else "FAIL " + ", ".join(failures)))
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
