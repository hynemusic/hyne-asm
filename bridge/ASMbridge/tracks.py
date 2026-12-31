"""Track templates: creates a track with name, colour, plugins and send levels, and reads one to save it."""

import re

from .track_type import track_type

PLUGIN_CLASSES = ("PluginDevice", "AuPluginDevice")


class TrackError(Exception):
    pass


def new_track(song, loader, items, kind, name=None, color=None, sends=(), fold=()):
    """Creates the track right of the selected one (at the end when a return or the master is selected) and selects
    it. In Live it is one step to undo, where Live lets scripts say so."""
    if kind not in ("midi", "audio", "return"):
        raise TrackError("unknown_kind")
    _undo_step(song, "begin_undo_step")
    try:
        try:
            track = _create(song, kind)
        except Exception as e:  # e.g. the track limit of Live Lite
            raise TrackError("create_failed: %s" % e)
        song.view.selected_track = track
        if isinstance(name, str) and name:
            _try_set(track, "name", name)
        if isinstance(color, int) and not isinstance(color, bool):
            _try_set(track, "color", color)  # Live takes the nearest colour of its palette
        if kind != "return":
            _set_sends(song, track, sends)
        if items:
            try:
                loader.load(items, fold=fold)
            except Exception as e:
                raise TrackError("load_failed: %s" % e)
    finally:
        _undo_step(song, "end_undo_step")


def read_track(song):
    """The selected track as a template. Live names the devices, but not their presets or settings."""
    kind = track_type(song)
    if kind not in ("midi", "audio", "return"):
        raise TrackError("unknown_kind")
    track = song.view.selected_track
    levels = [] if kind == "return" else list(track.mixer_device.sends)
    sends = [{"name": send_name(r.name), "level": round(float(p.value), 3)}
             for r, p in zip(song.return_tracks, levels) if p.value > p.min]
    return {"name": track.name, "kind": kind, "color": getattr(track, "color", None), "sends": sends,
            "devices": [{"name": d.name, "device": getattr(d, "class_display_name", ""),
                         "plugin": getattr(d, "class_name", "") in PLUGIN_CLASSES} for d in track.devices]}


def send_name(name):
    """Return tracks are called "A-Reverb" in Live; the letter only says where the track sits."""
    return re.sub(r"^[A-L][- ]+(?=\S)", "", name)


def _create(song, kind):
    if kind == "return":
        song.create_return_track()
        return list(song.return_tracks)[-1]
    tracks, selected = list(song.tracks), song.view.selected_track
    index = tracks.index(selected) + 1 if selected in tracks else len(tracks)
    (song.create_midi_track if kind == "midi" else song.create_audio_track)(index)
    return list(song.tracks)[index]


def _set_sends(song, track, sends):
    wanted = {}
    for s in sends if isinstance(sends, list) else ():
        if isinstance(s, dict) and isinstance(s.get("name"), str) and isinstance(s.get("level"), (int, float)):
            wanted[send_name(s["name"]).lower()] = float(s["level"])
    if not wanted:
        return
    for ret, param in zip(song.return_tracks, track.mixer_device.sends):
        level = wanted.get(send_name(ret.name).lower())
        if level is not None:
            _try_set(param, "value", max(param.min, min(param.max, level)))


def _try_set(target, attr, value):
    try:
        setattr(target, attr, value)
    except Exception:
        pass  # best effort: the track is there, just without this


def _undo_step(song, call):
    try:
        getattr(song, call)()
    except Exception:
        pass  # not in this Live version: several steps to undo
