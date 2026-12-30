import io
import json
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import extract_layout_shots as els


class TestExtractLayoutShots(unittest.TestCase):
    def test_parse_shot_name(self) -> None:
        self.assertEqual(
            els.parse_shot_name("flutter: ECHO_SIM_SHOT: 09_landscape_fullscreen_visible.png\n"),
            "09_landscape_fullscreen_visible.png",
        )
        self.assertIsNone(els.parse_shot_name("flutter: ECHO_SIM_SHOT: ../evil.png\n"))
        self.assertIsNone(els.parse_shot_name("flutter: normal log line\n"))

    def test_parse_duration_and_end_anchored_offset(self) -> None:
        dur = els.parse_ffmpeg_duration_sec("  Duration: 00:00:52.34, start: 0.000000, bitrate: 600 kb/s")
        self.assertAlmostEqual(dur, 52.34, places=2)
        # Recorder started 3s late: wall elapsed 55s -> video duration 52s.
        # Shot at start+47s (stop-8s) must land at 52-8 = 44.0s (NOT 47.0s!).
        off = els.compute_video_offset_sec(
            shot_epoch=1047.0,
            rec_start_epoch=1000.0,
            rec_stop_epoch=1055.0,
            video_duration_sec=52.0,
        )
        self.assertAlmostEqual(off, 44.0, places=3)
        # Clamps safely at [0, dur - 0.1]
        self.assertEqual(
            els.compute_video_offset_sec(
                shot_epoch=990.0,
                rec_start_epoch=1000.0,
                rec_stop_epoch=1055.0,
                video_duration_sec=52.0,
            ),
            0.0,
        )
        self.assertEqual(
            els.compute_video_offset_sec(
                shot_epoch=1060.0,
                rec_start_epoch=1000.0,
                rec_stop_epoch=1055.0,
                video_duration_sec=52.0,
            ),
            51.9,
        )

    def test_watch_stream_records_timestamps_and_calls_hooks_without_lag(self) -> None:
        ticks = iter([100.0, 105.2, 112.5, 114.7, 120.0])
        cmds = []
        inp = io.StringIO(
            "flutter: ECHO_SIM_REC_START\n"
            "flutter: ECHO_SIM_SHOT: 01_portrait_3line_bilingual.png\n"
            "flutter: ECHO_SIM_SHOT: 09_landscape_fullscreen_visible.png\n"
            "flutter: ECHO_SIM_SHOT: 10_landscape_fullscreen_hidden.png\n"
            "flutter: ECHO_SIM_REC_STOP\n"
        )
        out = io.StringIO()
        with tempfile.TemporaryDirectory() as tmp:
            meta_path = os.path.join(tmp, "meta.json")
            meta = els.watch_stream(
                meta_json_path=meta_path,
                start_cmd="start_rec",
                stop_cmd="stop_rec",
                in_stream=inp,
                out_stream=out,
                clock=lambda: next(ticks),
                shell_runner=lambda c: cmds.append(c) or 0,
            )
            self.assertEqual(cmds, ["start_rec", "stop_rec"])
            self.assertEqual(meta["rec_start_epoch"], 100.0)
            self.assertEqual(meta["rec_stop_epoch"], 120.0)
            self.assertEqual(len(meta["shots"]), 3)
            self.assertEqual(meta["shots"][1]["name"], "09_landscape_fullscreen_visible.png")
            self.assertEqual(meta["shots"][1]["epoch"], 112.5)
            with open(meta_path, encoding="utf-8") as fh:
                loaded = json.load(fh)
            self.assertEqual(loaded, meta)
            self.assertEqual(out.getvalue().count("ECHO_SIM_SHOT:"), 3)


if __name__ == "__main__":
    unittest.main()
