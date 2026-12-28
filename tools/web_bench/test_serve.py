"""Report intake and gates of serve.py. Run: python3 -m unittest discover -s tools/web_bench"""

import functools
import http.server
import threading
import unittest
import urllib.error
import urllib.request

import serve

GOOD = "\n".join(
    [
        "run act=1 seed=1 adapter=x viewport=(1280, 720)",
        "row,4.0,60.0",
        "act=1",
        "outcome=victory",
        "median_fps=60.00",
        "min_1s_fps=30.00",
        "sounds_registered=16/16",
        "boss_loop_played=boss_loop.wav",
        "frames_gt_100ms=0",
        "links_mid_fight=0",
        "program_links_at_s=0.3 1.5",
    ]
)


class Gates(unittest.TestCase):
    def test_a_complete_report_passes(self):
        self.assertEqual(serve.passes(GOOD, "1"), [])

    def test_bad_reports_fail_without_raising(self):
        for old, new in (
            ("act=1\n", "act=2\n"),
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
        ):
            with self.subTest(new=new):
                self.assertNotEqual(serve.passes(GOOD.replace(old, new), "1"), [])


class Intake(unittest.TestCase):
    def setUp(self):
        self.run_state = serve.Run()
        handler = functools.partial(serve.Handler, run=self.run_state, directory=".")
        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)

    def post(self, path, body, headers=None):
        url = "http://127.0.0.1:%d%s" % (self.server.server_address[1], path)
        request = urllib.request.Request(url, data=body, headers=headers or {}, method="POST")
        try:
            return urllib.request.urlopen(request, timeout=5).status
        except urllib.error.HTTPError as error:
            return error.code

    def test_only_the_run_address_takes_a_report(self):
        for path in ("/report", "/report/", "/report/guess", "/"):
            self.assertEqual(self.post(path, b"done\nx"), 404)
        self.assertIsNone(self.run_state.report)

    def test_the_length_is_checked(self):
        path = "/report/" + self.run_state.token
        for length in ("-1", "abc", str(serve.MAX_REPORT_BYTES + 1)):
            self.assertEqual(self.post(path, b"done\nx", {"Content-Length": length}), 400)
        self.assertIsNone(self.run_state.report)

    def test_the_first_report_is_kept(self):
        path = "/report/" + self.run_state.token
        self.assertEqual(self.post(path, b"done\nfirst"), 204)
        self.assertEqual(self.post(path, b"done\nsecond"), 204)
        self.assertTrue(self.run_state.done.wait(5))
        self.assertEqual(self.run_state.report, "first")


if __name__ == "__main__":
    unittest.main()
