"""Report intake and gates of serve.py. Run: python3 -m unittest discover -s tools/web_bench"""

import functools
import http.server
import pathlib
import tempfile
import threading
import unittest
import urllib.error
import urllib.request

import serve

COMMIT = "0123456789abcdef0123456789abcdef01234567"
GOOD = "\n".join(
    [
        "run act=1 seed=1 adapter=x viewport=(1280, 720)",
        "row,4.0,60.0",
        "act=1",
        "build_commit=" + COMMIT,
        "outcome=victory",
        "median_fps=60.00",
        "min_1s_fps=30.00",
        "sounds_registered=16/16",
        "boss_loop_played=boss_loop.wav",
        "sfx_played=armour_hit:0.2500 swing:0.1800",
        "frames_gt_100ms=0",
        "links_mid_fight=0",
        "sounds_started=0.1800:40 0.2500:12 8.0000:1",
        "program_links_at_s=0.3 1.5",
    ]
)


class Gates(unittest.TestCase):
    def test_a_complete_report_passes(self):
        self.assertEqual(serve.passes(GOOD, "1"), [])
        self.assertEqual(serve.passes(GOOD, "1", COMMIT), [])

    def test_another_commit_fails(self):
        self.assertNotEqual(serve.passes(GOOD, "1", "f" * 40), [])

    def test_bad_reports_fail_without_raising(self):
        for old, new in (
            ("act=1\n", "act=2\n"),
            (COMMIT, "unstamped"),
            ("min_1s_fps=30.00", "min_1s_fps=29.99"),
            ("min_1s_fps=30.00", "min_1s_fps=nan"),
            ("median_fps=60.00", "median_fps=inf"),
            ("median_fps=60.00", "median_fps=fast"),
            ("median_fps=60.00\n", ""),
            ("outcome=victory", "outcome=timeout\noutcome=victory"),
            ("16/16", "15/16"),
            ("16/16", "0/0"),
            ("boss_loop_played=boss_loop.wav", "boss_loop_played=none"),
            ("frames_gt_100ms=0", "frames_gt_100ms=1"),
            ("links_mid_fight=0", "links_mid_fight=1"),
            ("program_links_at_s=0.3 1.5", "program_links_at_s="),
            (" swing:0.1800", ""),
            ("0.1800:40 ", ""),
            ("sfx_played=armour_hit:0.2500", "sfx_played=armour_hit"),
        ):
            with self.subTest(new=new):
                self.assertNotEqual(serve.passes(GOOD.replace(old, new), "1"), [])


class Intake(unittest.TestCase):
    def setUp(self):
        self.run_state = serve.Run("1")
        site = tempfile.TemporaryDirectory()
        self.addCleanup(site.cleanup)
        pathlib.Path(site.name, "index.html").write_text("<head></head>", encoding="utf-8")
        handler = functools.partial(serve.Handler, run=self.run_state, directory=site.name)
        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)

    def send(self, path, body=None, headers=None):
        url = "http://127.0.0.1:%d%s" % (self.server.server_address[1], path)
        request = urllib.request.Request(url, data=body, headers=headers or {})
        try:
            with urllib.request.urlopen(request, timeout=5) as response:
                return response.status, response.read()
        except urllib.error.HTTPError as error:
            return error.code, error.read()

    def post(self, path, body, headers=None):
        return self.send(path, body, headers)[0]

    def test_only_the_launch_address_gets_the_token(self):
        token = self.run_state.token.encode()
        for path in ("/", "/index.html", "/index.html?fight=1&launch=guess"):
            status, body = self.send(path)
            self.assertEqual(status, 404)
            self.assertNotIn(token, body)
        for path in ("//index.html", "/./index.html", "/%69ndex.html"):
            self.assertNotIn(token, self.send(path)[1])

    def test_the_launch_address_works_once(self):
        path = "/index.html?fight=1&launch=" + self.run_state.launch
        status, body = self.send(path)
        self.assertEqual(status, 200)
        self.assertIn(self.run_state.token.encode(), body)
        self.assertEqual(self.send(path)[0], 404)

    def test_only_the_run_address_takes_a_report(self):
        for path in ("/report", "/report/", "/report/guess", "/"):
            self.assertEqual(self.post(path, b"done\nx"), 404)
        self.assertIsNone(self.run_state.report)

    def test_the_length_is_checked(self):
        path = "/report/" + self.run_state.token
        for length in ("-1", "abc", str(serve.MAX_REPORT_BYTES + 1)):
            self.assertEqual(self.post(path, b"done\nx", {"Content-Length": length}), 400)
        self.assertIsNone(self.run_state.report)

    def test_a_rejected_report_leaves_the_slot_free(self):
        path = "/report/" + self.run_state.token
        for bad in ("first", GOOD.replace("act=1\n", "act=2\n"), GOOD + "\nact=1"):
            self.assertEqual(self.post(path, ("done\n" + bad).encode()), 400)
        self.assertFalse(self.run_state.done.is_set())
        self.assertEqual(self.post(path, ("done\n" + GOOD).encode()), 204)
        self.assertEqual(self.run_state.report, GOOD)

    def test_the_first_complete_report_is_kept(self):
        path = "/report/" + self.run_state.token
        later = GOOD.replace("median_fps=60.00", "median_fps=99.00")
        for report in (GOOD, later):
            self.assertEqual(self.post(path, ("done\n" + report).encode()), 204)
        self.assertEqual(self.run_state.report, GOOD)


if __name__ == "__main__":
    unittest.main()
