"""Puts browser items into tracks: at the end of the chain or after the selected device, on the selected track
or on every selected track. Live's newer API calls are used only when present."""


class Loader(object):
    def __init__(self, song, browser):
        self._song = song
        self._browser = browser

    def capabilities(self):
        tracks = list(getattr(self._song, "tracks", []))
        return {
            "move_device": hasattr(self._song, "move_device"),
            "multi_select": any(hasattr(t, "is_part_of_selection") for t in tracks),
        }

    def load(self, items, position="end", all_selected=False, fold=()):
        """Loads `items` in order; `fold` says for each one whether to fold it in the device view. Raises whatever Live raises; the caller turns it into an error reply."""
        song = self._song
        original = song.view.selected_track
        targets = self._selected_tracks() if all_selected else []
        if not targets:
            targets = [original]
        try:
            for track in targets:
                if song.view.selected_track != track:
                    song.view.selected_track = track
                self._load_into(track, items, position, fold)
        finally:
            if song.view.selected_track != original:
                song.view.selected_track = original

    def _selected_tracks(self):
        song = self._song
        everything = list(song.tracks) + list(getattr(song, "return_tracks", []))
        return [t for t in everything if getattr(t, "is_part_of_selection", False)]

    def _load_into(self, track, items, position, fold):
        anchor = track.view.selected_device if position == "after_selected" else None
        can_move = anchor is not None and hasattr(self._song, "move_device")
        for i, item in enumerate(items):
            wants_fold = i < len(fold) and fold[i] is True
            before = (list(track.devices), track.view.selected_device) if wants_fold else None
            self._browser.load_item(item)
            if wants_fold:
                _fold_new(track, *before)
            if not can_move:
                continue
            # Live hands out a new wrapper object per access: compare with ==, never `is`.
            loaded = track.view.selected_device
            devices = list(track.devices)
            if loaded is None or loaded == anchor or anchor not in devices or loaded not in devices:
                continue  # selection didn't move to the new device: leave everything where Live put it
            try:
                self._song.move_device(loaded, track, devices.index(anchor) + 1)
            except Exception:
                continue  # best effort: the device is inserted, just at the end
            anchor = loaded  # the next item of a chain goes behind this one


def _fold_new(track, devices, selected):
    """Folds the device that was just loaded; does nothing when it can't be told for certain."""
    try:
        new = [d for d in track.devices if d not in devices]
        if not new:  # loaded into a rack: it isn't on the track itself, but Live selects it
            current = track.view.selected_device
            if current is not None and current != selected and current not in devices:
                new = [current]
        if len(new) == 1:
            new[0].view.is_collapsed = True
    except Exception:
        pass  # best effort: the device is inserted, just not folded
