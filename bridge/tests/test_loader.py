import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

from fake_live import FakeItem  # noqa: E402
from fake_song import FakeSong, FakeTrack, LoadingBrowser  # noqa: E402
from ASMbridge.loader import Loader  # noqa: E402


def names(track):
    return [d.name for d in track.devices]


class LoaderTests(unittest.TestCase):
    def test_end_of_chain_by_default(self):
        t = FakeTrack("A", ["EQ", "Comp"])
        song = FakeSong([t])
        Loader(song, LoadingBrowser(song)).load([FakeItem("Lim", "u:l")])
        self.assertEqual(names(t), ["EQ", "Comp", "Lim"])

    def test_after_selected_device_keeps_chain_order(self):
        t = FakeTrack("A", ["EQ", "Comp", "Lim"])
        t.view.selected_device = t.devices[0]
        song = FakeSong([t])
        Loader(song, LoadingBrowser(song)).load([FakeItem("Sat", "u:s"), FakeItem("Verb", "u:v")], position="after_selected")
        self.assertEqual(names(t), ["EQ", "Sat", "Verb", "Comp", "Lim"])

    def test_after_selected_without_move_api_falls_back_to_end(self):
        t = FakeTrack("A", ["EQ", "Comp"])
        t.view.selected_device = t.devices[0]
        song = FakeSong([t], with_move=False)
        Loader(song, LoadingBrowser(song)).load([FakeItem("Sat", "u:s")], position="after_selected")
        self.assertEqual(names(t), ["EQ", "Comp", "Sat"])

    def test_all_selected_tracks_and_selection_restored(self):
        a, b, c = FakeTrack("A", selected=True), FakeTrack("B", selected=False), FakeTrack("C", selected=True)
        song = FakeSong([a, b, c], selected_index=2)
        Loader(song, LoadingBrowser(song)).load([FakeItem("Utility", "u:u")], all_selected=True)
        self.assertEqual((names(a), names(b), names(c)), (["Utility"], [], ["Utility"]))
        self.assertIs(song.view.selected_track, c)

    def test_all_selected_off_loads_only_selected_track(self):
        a, c = FakeTrack("A", selected=True), FakeTrack("C", selected=True)
        song = FakeSong([a, c], selected_index=1)
        Loader(song, LoadingBrowser(song)).load([FakeItem("Utility", "u:u")], all_selected=False)
        self.assertEqual((names(a), names(c)), ([], ["Utility"]))

    def test_capabilities(self):
        song = FakeSong([FakeTrack("A")])
        self.assertEqual(Loader(song, None).capabilities(), {"move_device": True, "multi_select": True})
        song = FakeSong([FakeTrack("A")], with_move=False)
        self.assertFalse(Loader(song, None).capabilities()["move_device"])


def folded(track):
    return [d.name for d in track.devices if d.view.is_collapsed]


class FoldTests(unittest.TestCase):
    def load(self, track, items, browser=None, **options):
        song = FakeSong([track] if not isinstance(track, list) else track)
        Loader(song, browser(song) if browser else LoadingBrowser(song)).load(items, **options)

    def test_no_fold_list_changes_nothing(self):
        t = FakeTrack("A", ["EQ"])
        self.load(t, [FakeItem("Lim", "u:l")])
        self.assertEqual(folded(t), [])

    def test_folds_only_ticked_items(self):
        t = FakeTrack("A", ["EQ"])
        self.load(t, [FakeItem("Sat", "u:s"), FakeItem("Lim", "u:l"), FakeItem("Verb", "u:v")], fold=[False, True])
        self.assertEqual(folded(t), ["Lim"])

    def test_folds_after_moving_behind_selected(self):
        t = FakeTrack("A", ["EQ", "Comp"])
        t.view.selected_device = t.devices[0]
        self.load(t, [FakeItem("Sat", "u:s"), FakeItem("Verb", "u:v")], position="after_selected", fold=[True, False])
        self.assertEqual((names(t), folded(t)), (["EQ", "Sat", "Verb", "Comp"], ["Sat"]))

    def test_folds_on_every_selected_track(self):
        a, b = FakeTrack("A", selected=True), FakeTrack("B", selected=True)
        self.load([a, b], [FakeItem("Sat", "u:s")], all_selected=True, fold=[True])
        self.assertEqual((folded(a), folded(b)), (["Sat"], ["Sat"]))

    def test_nothing_new_on_track_folds_nothing(self):
        class Nothing(object):
            def __init__(self, song):
                pass

            def load_item(self, item):
                pass
        t = FakeTrack("A", ["EQ"])
        t.view.selected_device = t.devices[0]
        self.load(t, [FakeItem("Preset", "u:p")], browser=Nothing, fold=[True])
        self.assertEqual(folded(t), [])

    def test_new_device_that_is_not_selected_is_folded(self):
        class Unselected(LoadingBrowser):
            def load_item(self, item):
                track = self.song.view.selected_track
                before = track.view.selected_device
                LoadingBrowser.load_item(self, item)
                track.view.selected_device = before
        t = FakeTrack("A", ["EQ"])
        t.view.selected_device = t.devices[0]
        self.load(t, [FakeItem("Lim", "u:l")], browser=Unselected, fold=[True])
        self.assertEqual(folded(t), ["Lim"])

    def test_device_loaded_into_a_rack_is_folded(self):
        class IntoRack(LoadingBrowser):
            def load_item(self, item):
                LoadingBrowser.load_item(self, item)
                self.song.view.selected_track.devices.pop()
        t = FakeTrack("A", ["Rack"])
        t.view.selected_device = t.devices[0]
        self.load(t, [FakeItem("Lim", "u:l")], browser=IntoRack, fold=[True])
        self.assertTrue(t.view.selected_device.view.is_collapsed)
        self.assertEqual(folded(t), [])

    def test_fold_error_still_counts_as_loaded(self):
        class NoView(LoadingBrowser):
            def load_item(self, item):
                LoadingBrowser.load_item(self, item)
                del self.song.view.selected_track.devices[-1].view
        t = FakeTrack("A")
        self.load(t, [FakeItem("Lim", "u:l")], browser=NoView, fold=[True])
        self.assertEqual(names(t), ["Lim"])


if __name__ == "__main__":
    unittest.main()
