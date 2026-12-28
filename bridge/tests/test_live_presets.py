import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

from fake_live import FakeBrowser, FakeItem, folder  # noqa: E402
from ASMbridge.browser_index import BrowserIndex  # noqa: E402
from ASMbridge.live_presets import LivePresets  # noqa: E402
from ASMbridge.protocol import LATER, handle_request, poll_live_presets  # noqa: E402

WARM = "query:AudioFx#Saturator:FileId_11"


class CountingItem(FakeItem):
    opened = []

    @property
    def children(self):
        CountingItem.opened.append(self.name)
        return self._children

    @children.setter
    def children(self, value):
        self._children = value


def sample():
    saturator = CountingItem("Saturator", "query:AudioFx#Saturator", is_folder=True, children=[
        FakeItem("Warm Up Highs.adv", WARM),
        folder("Bass", "query:AudioFx#Saturator:Bass", [FakeItem("Sub.adv", "query:AudioFx#Saturator:Bass:FileId_12")]),
        FakeItem("Mine.adv", "query:AudioFx#Saturator:FileId_90"),
    ])
    rack = CountingItem("Audio Effect Rack", "query:AudioFx#Audio%20Effect%20Rack", is_folder=True, children=[
        FakeItem("Wide.adg", "query:AudioFx#Audio%20Effect%20Rack:FileId_13"),
        FakeItem("Warm Up Highs.adv", "query:AudioFx#Audio%20Effect%20Rack:FileId_11"),
    ])
    m4l = CountingItem("LFO", "query:AudioFx#LFO:FileId_50", is_folder=True, children=[FakeItem("X.adv", "x:FileId_51")])
    serum = CountingItem("Serum", "query:Plugins#Serum", is_folder=True, children=[FakeItem("A.vstpreset", "p:FileId_60")])
    return FakeBrowser(plugins=[serum], audio_effects=[folder("Drive", "query:AudioFx#Drive", [saturator]), rack, m4l],
                       user_library=[FakeItem("Mine.adv", "query:UserLibrary#Mine.adv:FileId_90")])


class Clock(object):
    """Every look at the clock takes a millisecond."""

    def __init__(self):
        self.now = 0.0

    def __call__(self):
        self.now += 0.001
        return self.now


class LivePresetTests(unittest.TestCase):
    def setUp(self):
        CountingItem.opened = []
        self.browser = sample()
        self.index = BrowserIndex(self.browser)
        self.log = []
        self.presets = LivePresets(self.browser, self.index, clock=Clock(), log=self.log.append)

    def finish(self, budget=1):
        for _ in range(1000):
            result = self.presets.poll(budget)
            if result is not None:
                return result
        self.fail("never finished")

    def test_lists_the_presets_of_lives_devices(self):
        self.presets.request("a")
        waiting, items = self.finish()
        self.assertEqual(waiting, ["a"])
        self.assertEqual(sorted((i["name"], i["path"], i["format"]) for i in items), [
            ("Sub", ["Saturator", "Bass"], "adv"), ("Warm Up Highs", ["Audio Effect Rack"], "adv"),
            ("Wide", ["Audio Effect Rack"], "adg")])
        self.assertEqual({i["source"] for i in items}, {"live_presets"})

    def test_plugins_and_max_devices_are_not_opened(self):
        self.presets.request("a")
        self.finish()
        self.assertNotIn("Serum", CountingItem.opened)
        self.assertNotIn("LFO", CountingItem.opened)

    def test_nothing_is_read_until_asked(self):
        self.index.items()
        self.assertIsNone(self.presets.poll())
        self.assertEqual(CountingItem.opened, [])

    def test_reads_in_small_steps_and_answers_everybody(self):
        self.presets.request("a")
        self.assertIsNone(self.presets.poll(0.002))
        self.presets.request("b", refresh=True)  # joins the running walk
        waiting, items = self.finish(0.002)
        self.assertEqual((waiting, len(items)), (["a", "b"], 3))
        self.assertIn("3 read", self.log[0])
        CountingItem.opened = []
        self.presets.request("c")
        self.assertEqual(self.presets.poll(), (["c"], items))
        self.assertEqual(CountingItem.opened, [])  # from the last walk

    def test_refresh_reads_again(self):
        self.presets.request("a")
        self.finish()
        self.browser.audio_effects.children[1]._children.append(FakeItem("New.adg", "n:FileId_70"))
        self.presets.request("a", refresh=True)
        self.assertEqual(len(self.finish()[1]), 4)

    def test_error_in_live_hands_out_what_was_read(self):
        class Broken(FakeItem):
            @property
            def children(self):
                raise RuntimeError("browser changed")

            @children.setter
            def children(self, value):
                pass

        self.browser.audio_effects.children.append(Broken("Bad", "query:AudioFx#Bad", is_folder=True))
        self.presets.request("a")
        self.assertEqual(self.finish()[0], ["a"])
        self.assertIn("browser changed", self.log[0])

    def test_find_before_the_first_walk_opens_only_that_device(self):
        self.assertEqual(self.presets.find(WARM).name, "Warm Up Highs.adv")
        self.assertEqual(CountingItem.opened, ["Saturator"])
        self.assertIsNone(self.presets.find("query:AudioFx#Saturator:FileId_404"))
        self.assertIsNone(self.presets.find("query:AudioFx#EQ%20Eight"))

    def test_protocol(self):
        def ask(req, presets):
            return handle_request(req, self.index, self.browser, "12", live_presets=presets, reply_to="conn")

        self.assertEqual(ask({"id": 1, "cmd": "live_presets"}, None)["error"], "unknown_cmd")
        self.assertIs(ask({"id": 2, "cmd": "live_presets"}, self.presets), LATER)
        sent = []
        while not sent:
            sent = poll_live_presets(self.presets)
        self.assertEqual((sent[0][0], sent[0][1]["id"], sent[0][1]["ok"], len(sent[0][1]["result"]["items"])), ("conn", 2, True, 3))
        self.assertTrue(ask({"id": 3, "cmd": "load", "uri": WARM}, self.presets)["ok"])
        self.assertEqual([i.uri for i in self.browser.loaded], [WARM])


if __name__ == "__main__":
    unittest.main()
