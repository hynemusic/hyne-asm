import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

from fake_live import FakeBrowser, FakeItem  # noqa: E402
from fake_song import FakeParameter, FakeSong, FakeTrack, LoadingBrowser  # noqa: E402
from ASMbridge.browser_index import BrowserIndex  # noqa: E402
from ASMbridge.loader import Loader  # noqa: E402
from ASMbridge.protocol import handle_request  # noqa: E402


class TrackTests(unittest.TestCase):
    def setUp(self):
        self.a, self.b = FakeTrack("A"), FakeTrack("B")
        self.song = FakeSong([self.a, self.b])
        self.song.return_tracks = [FakeTrack("A-Reverb"), FakeTrack("B-Delay")]
        self.index = BrowserIndex(FakeBrowser(audio_effects=[FakeItem("Comp", "u:c"), FakeItem("Lim", "u:l")]))
        self.browser = LoadingBrowser(self.song)

    def call(self, **req):
        return handle_request(dict(req, id=1), self.index, None, "12.4", loader=Loader(self.song, self.browser), song=self.song)

    def test_creates_the_track_right_of_the_selected_one(self):
        r = self.call(cmd="new_track", kind="audio", name="Vocal", color=0xFF94A6, uris=["u:c", "u:l"], fold=[False, True],
                      sends=[{"name": "Reverb", "level": 0.5}, {"name": "Chorus", "level": 1}])
        self.assertTrue(r["ok"], r)
        self.assertEqual([t.name for t in self.song.tracks], ["A", "Vocal", "B"])
        t = self.song.tracks[1]
        self.assertIs(self.song.view.selected_track, t)
        self.assertEqual([d.name for d in t.devices], ["Comp", "Lim"])
        self.assertEqual([d.view.is_collapsed for d in t.devices], [False, True])
        self.assertEqual(t.color, 0xFF94A6)
        self.assertEqual([p.value for p in t.mixer_device.sends], [0.5, 0.0])
        self.assertEqual(self.song.calls, [("begin_undo_step",), ("create_audio_track", 1), ("end_undo_step",)])

    def test_without_plugins_and_colour(self):
        r = self.call(cmd="new_track", kind="midi", name="Keys")
        self.assertTrue(r["ok"], r)
        self.assertEqual(self.song.tracks[1].name, "Keys")
        self.assertIsNone(self.song.tracks[1].color)

    def test_goes_to_the_end_when_a_return_is_selected(self):
        self.song.view.selected_track = self.song.return_tracks[0]
        self.assertTrue(self.call(cmd="new_track", kind="midi", name="Keys")["ok"])
        self.assertEqual([t.name for t in self.song.tracks], ["A", "B", "Keys"])

    def test_return_track(self):
        self.assertTrue(self.call(cmd="new_track", kind="return", name="Space", uris=["u:c"], sends=[{"name": "Reverb", "level": 1}])["ok"])
        t = self.song.return_tracks[-1]
        self.assertEqual((t.name, [d.name for d in t.devices]), ("Space", ["Comp"]))
        self.assertEqual([p.value for p in t.mixer_device.sends], [0.0, 0.0])

    def test_missing_plugin_or_kind_creates_nothing(self):
        r = self.call(cmd="new_track", kind="midi", name="X", uris=["u:c", "u:nope"])
        self.assertEqual((r["ok"], r["error"]), (False, "not_found: u:nope"))
        r = self.call(cmd="new_track", kind="group", name="X")
        self.assertEqual((r["ok"], r["error"]), (False, "unknown_kind"))
        self.assertEqual(len(self.song.tracks), 2)

    def test_damaged_values_are_skipped(self):
        r = self.call(cmd="new_track", kind="midi", name=None, color="red", sends=[1, {"name": "Delay"}, {"name": "Reverb", "level": 7}])
        self.assertTrue(r["ok"], r)
        self.assertEqual([p.value for p in self.song.tracks[1].mixer_device.sends], [1.0, 0.0])

    def test_undo_step_ends_when_loading_fails(self):
        def boom(item):
            raise RuntimeError("no")
        self.browser.load_item = boom
        r = self.call(cmd="new_track", kind="midi", name="X", uris=["u:c"])
        self.assertEqual((r["ok"], r["error"]), (False, "load_failed: no"))
        self.assertEqual(self.song.calls[-1], ("end_undo_step",))

    def test_track_limit(self):
        def full(index):
            raise RuntimeError("limit")
        self.song.create_midi_track = full
        r = self.call(cmd="new_track", kind="midi", name="X")
        self.assertEqual((r["ok"], r["error"]), (False, "create_failed: limit"))

    def test_reads_the_selected_track(self):
        t = FakeTrack("Vocal", ["Pro-Q 4", "Warm Glue"])
        t.color = 123
        t.has_midi_input = False
        t.has_audio_input = True
        t.devices[0].class_name = "PluginDevice"
        t.devices[1].class_name, t.devices[1].class_display_name = "GlueCompressor", "Glue Compressor"
        t.mixer_device.sends = [FakeParameter(0.25), FakeParameter(0.0)]
        self.song.tracks.append(t)
        self.song.view.selected_track = t
        self.assertEqual(self.call(cmd="read_track")["result"], {
            "name": "Vocal", "kind": "audio", "color": 123,
            "sends": [{"name": "Reverb", "level": 0.25}],
            "devices": [{"name": "Pro-Q 4", "device": "", "plugin": True},
                        {"name": "Warm Glue", "device": "Glue Compressor", "plugin": False}]})

    def test_group_and_master_cant_be_templates(self):
        self.song.view.selected_track = self.song.master_track
        self.assertEqual(self.call(cmd="read_track")["error"], "unknown_kind")
        self.a.is_foldable = True
        self.song.view.selected_track = self.a
        self.assertEqual(self.call(cmd="read_track")["error"], "unknown_kind")


if __name__ == "__main__":
    unittest.main()
