import json
import os
import socket
import sys
import time
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

from fake_song import FakeSong, FakeTrack  # noqa: E402
from ASMbridge.protocol import handle_request  # noqa: E402
from ASMbridge.server import LineServer  # noqa: E402
from ASMbridge.track_type import TrackWatcher, track_type  # noqa: E402


def make_song():
    midi, audio, group, ret = (FakeTrack(n) for n in ("Midi", "Audio", "Group", "A-Return"))
    midi.has_midi_input = True
    audio.has_midi_input = False
    group.has_midi_input = False
    group.is_foldable = True
    song = FakeSong([midi, audio, group])
    song.return_tracks = [ret]
    return song


class TrackTypeTests(unittest.TestCase):
    def test_every_kind(self):
        song = make_song()
        expected = list(zip(song.tracks, ("midi", "audio", "group")))
        expected += [(song.return_tracks[0], "return"), (song.master_track, "master"), (None, None)]
        for track, kind in expected:
            song.view.selected_track = track
            self.assertEqual(track_type(song), kind)

    def test_unreadable_track_is_none(self):
        song = make_song()
        song.view.selected_track = object()
        self.assertIsNone(track_type(song))

    def test_watcher_reports_changes_only(self):
        song = make_song()
        watcher = TrackWatcher(song)
        self.assertEqual(watcher.poll(), {"event": "track", "type": "midi", "instrument": False})
        self.assertIsNone(watcher.poll())
        song.view.selected_track = song.master_track
        self.assertEqual(watcher.poll(), {"event": "track", "type": "master", "instrument": False})

    def test_instrument_on_a_midi_track(self):
        song = make_song()
        midi, audio = song.tracks[:2]
        midi.has_audio_output = False
        audio.has_audio_output = True
        watcher = TrackWatcher(song)
        self.assertEqual(watcher.poll(), {"event": "track", "type": "midi", "instrument": False})
        midi.has_audio_output = True  # an instrument was put on the track, the selection stayed
        self.assertEqual(watcher.poll(), {"event": "track", "type": "midi", "instrument": True})
        self.assertIsNone(watcher.poll())
        self.assertIs(handle_request({"id": 1, "cmd": "hello"}, None, None, "12", song=song)["result"]["track_instrument"], True)
        song.view.selected_track = audio  # audio tracks always put out audio
        self.assertEqual(watcher.poll(), {"event": "track", "type": "audio", "instrument": False})

    def test_hello_tells_the_kind(self):
        r = handle_request({"id": 1, "cmd": "hello"}, None, None, "12", song=make_song())
        self.assertEqual(r["result"]["track_type"], "midi")

    def test_broadcast_reaches_every_client(self):
        server = LineServer("127.0.0.1", 0)
        clients = [socket.create_connection(("127.0.0.1", server.port), 2) for _ in range(2)]
        try:
            end = time.time() + 2
            while len(server._buffers) < 2 and time.time() < end:
                server.poll()
            server.broadcast({"event": "track", "type": "midi"})
            for c in clients:
                self.assertEqual(json.loads(c.recv(1000).decode()), {"event": "track", "type": "midi"})
        finally:
            for c in clients:
                c.close()
            server.close()


if __name__ == "__main__":
    unittest.main()
