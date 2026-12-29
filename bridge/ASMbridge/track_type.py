"""Which kind of track is selected in Live; the app opens the category assigned to it."""


def track_type(song):
    """'audio', 'midi', 'group', 'return', 'master', or None when it can't be told."""
    try:
        track = song.view.selected_track
        if track is None:
            return None
        # Live hands out a new wrapper object per access: compare with ==, never `is`.
        if track == song.master_track:
            return "master"
        if track in list(song.return_tracks):
            return "return"
        if getattr(track, "is_foldable", False):
            return "group"
        return "midi" if track.has_midi_input else "audio"
    except Exception:  # Live raises plain RuntimeErrors, e.g. while a set is loading
        return None


def has_instrument(song):
    """True when the selected track is a MIDI track with an instrument on it: only then does it put out audio."""
    try:
        return track_type(song) == "midi" and bool(song.view.selected_track.has_audio_output)
    except Exception:
        return False


class TrackWatcher(object):
    """Turns the selected track into an event line, once per change."""

    def __init__(self, song):
        self._song = song
        self._last = None

    def poll(self):
        now = (track_type(self._song), has_instrument(self._song))
        if now == self._last:
            return None
        self._last = now
        return {"event": "track", "type": now[0], "instrument": now[1]}
