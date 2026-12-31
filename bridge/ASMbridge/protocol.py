from .actions import ActionError, run_action
from .track_type import has_instrument, track_type
from .tracks import TrackError, new_track, read_track

# 5: the plugin list skips the presets under plugins and devices (fast with big libraries).
# 6: tells which kind of track is selected (in "hello", then as an event line without id on every change).
# 7: lists the presets that ship with Live ("live_presets"), read in small steps.
# 8: also tells whether the selected MIDI track has an instrument ("instrument" next to the kind of track).
# 9: folds the devices ticked in "fold" right after loading them.
# 10: creates a track from a template ("new_track") and reads the selected one ("read_track").
SCRIPT_VERSION = "10"

# Returned instead of a reply when the answer follows later.
LATER = object()


def _reply(req_id, ok, result=None, error=None):
    return {"id": req_id, "ok": ok, "result": result, "error": error}


def handle_request(req, index, browser, live_version, loader=None, song=None, live_presets=None, reply_to=None):
    if not isinstance(req, dict) or "cmd" not in req:
        return _reply(req.get("id") if isinstance(req, dict) else None, False, error="bad_request")
    req_id, cmd = req.get("id"), req["cmd"]
    if cmd == "hello":
        result = {"script_version": SCRIPT_VERSION, "live_version": live_version}
        if loader is not None:
            result["capabilities"] = loader.capabilities()
        if song is not None:
            result["track_type"] = track_type(song)
            result["track_instrument"] = has_instrument(song)
        return _reply(req_id, True, result)
    if cmd == "list":
        return _reply(req_id, True, {"items": index.items(refresh=bool(req.get("refresh")))})
    if cmd == "live_presets":
        if live_presets is None:
            return _reply(req_id, False, error="unknown_cmd")
        live_presets.request((reply_to, req_id), refresh=bool(req.get("refresh")))
        return LATER
    if cmd == "load":
        return _load(req, req_id, index, browser, loader, live_presets)
    if cmd == "action":
        if song is None:
            return _reply(req_id, False, error="unknown_cmd")
        try:
            run_action(song, req.get("name"), req.get("value"), req.get("value2"))
        except ActionError as e:
            return _reply(req_id, False, error=str(e))
        except Exception as e:  # Live raises plain RuntimeErrors
            return _reply(req_id, False, error="action_failed: %s" % e)
        return _reply(req_id, True)
    if cmd in ("new_track", "read_track") and song is not None and loader is not None:
        try:
            if cmd == "read_track":
                return _reply(req_id, True, read_track(song))
            items, missing = _find(req.get("uris") or [], index, live_presets)
            if missing:
                return _reply(req_id, False, error="not_found: %s" % missing)
            new_track(song, loader, items, req.get("kind"), name=req.get("name"), color=req.get("color"),
                      sends=req.get("sends"), fold=_fold(req))
        except TrackError as e:
            return _reply(req_id, False, error=str(e))
        except Exception as e:  # Live raises plain RuntimeErrors
            return _reply(req_id, False, error="track_failed: %s" % e)
        return _reply(req_id, True)
    if cmd == "browse":
        children = index.browse(req.get("path") or [])
        if children is None:
            return _reply(req_id, False, error="not_found")
        return _reply(req_id, True, {"children": children})
    return _reply(req_id, False, error="unknown_cmd")


def poll_live_presets(live_presets):
    """One step of reading Live's presets: (who asked, reply) pairs to send now."""
    result = live_presets.poll()
    if result is None:
        return []
    waiting, items = result
    return [(reply_to, _reply(req_id, True, {"items": items})) for reply_to, req_id in waiting]


def _fold(req):
    return req["fold"] if isinstance(req.get("fold"), list) else ()


def _find(uris, index, live_presets):
    """The browser items for `uris`, and the first URI that isn't there (None = all found)."""
    items = []
    for uri in uris:
        # Live's presets before `index.find`, which walks the whole browser for a URI it doesn't know.
        item = index.known(uri)
        if item is None and live_presets is not None:
            item = live_presets.find(uri)
        if item is None:
            item = index.find(uri)
        if item is None:
            return [], uri
        items.append(item)
    return items, None


def _load(req, req_id, index, browser, loader, live_presets=None):
    """`uri` (one item, the original request) or `uris` (a chain, loaded in order). Every item is looked up first,
    so a chain with a missing item loads nothing."""
    uris = req.get("uris") or ([req.get("uri")] if req.get("uri") else [])
    items, missing = _find(uris, index, live_presets)
    if missing:
        return _reply(req_id, False, error="not_found" if len(uris) == 1 else "not_found: %s" % missing)
    if not items:
        return _reply(req_id, False, error="not_found")
    try:
        if loader is not None:
            loader.load(items, position=req.get("position") or "end", all_selected=bool(req.get("all_selected")),
                        fold=_fold(req))
        else:
            for item in items:
                browser.load_item(item)
    except Exception as e:  # Live raises plain RuntimeErrors
        return _reply(req_id, False, error="load_failed: %s" % e)
    return _reply(req_id, True)
