"""Live's own presets: the ones that ship with Live and its Packs, listed under each device in the browser.

There are thousands of them, and every browser node costs a call into Live on its main thread. So they are read
only when an app asks for them, a few milliseconds per tick, and Live keeps running meanwhile. Presets inside
plugins stay out: they can outnumber the plugins a hundred to one."""
import time

from .browser_index import PRESET_MARKER, display_name, preset_format

DEVICE_ROOTS = ("instruments", "audio_effects", "midi_effects")
SOURCE = "live_presets"
# Upper bound on browser nodes visited, like MAX_PRESET_NODES for the user's own presets.
MAX_NODES = 40000
# Work per tick (Live calls update_display about every 100 ms).
STEP_SECONDS = 0.008


def _file_id(uri):
    """The part of a preset's URI that names the file; the same file can sit at several places in the browser."""
    return uri.rsplit(PRESET_MARKER, 1)[1] if PRESET_MARKER in uri else uri


class LivePresets(object):
    def __init__(self, browser, index, clock=time.time, log=None):
        self._browser = browser
        self._index = index
        self._clock = clock
        self._log = log
        self._by_uri = {}
        self._items = None
        self._walk = None
        self._waiting = []

    def request(self, reply_to, refresh=False):
        """Registers who wants the list. They get it from `poll`: at once if it was read before, else when it is done.
        A request during a running walk waits for that walk."""
        self._waiting.append(reply_to)
        if self._walk is None and (refresh or self._items is None):
            self._start()

    def poll(self, budget=STEP_SECONDS):
        """Reads on for `budget` seconds. Returns (who waits, items) once there is something to hand out, else None."""
        if self._walk is not None and not self._step(budget):
            return None
        if not self._waiting:
            return None
        waiting, self._waiting = self._waiting, []
        return waiting, self._items or []

    def find(self, uri):
        """The browser item for a preset. After a restart of Live nothing is read yet: then only the preset's own
        device is searched, which its URI starts with."""
        item = self._by_uri.get(uri)
        if item is not None or PRESET_MARKER not in uri:
            return item
        for root in DEVICE_ROOTS:
            for device in self._devices(root):
                if device is None or not uri.startswith(device.uri + ":"):
                    continue
                for node, _ in self._presets(device):
                    if node is not None and node.uri == uri:
                        self._by_uri[uri] = node
                        return node
        return None

    def _start(self):
        self._found = []
        self._found_uris = {}
        self._started = self._clock()
        self._work = self._longest = 0.0
        self._walk = self._read_all()

    def _step(self, budget):
        """True when the walk is finished."""
        begin = self._clock()
        done = False
        try:
            while self._clock() - begin < budget:
                next(self._walk)
        except StopIteration:
            done = True
        except Exception as e:  # Live raises plain RuntimeErrors, e.g. when the browser changes under the walk
            done = True
            self._say("Live presets: stopped early: %s" % e)
        spent = self._clock() - begin
        self._work += spent
        self._longest = max(self._longest, spent)
        if done:
            self._walk = None
            self._items, self._by_uri = self._found, self._found_uris
            self._say("Live presets: %d read in %.1f s (%.2f s of work, longest step %.0f ms)" % (
                len(self._items), self._clock() - self._started, self._work, self._longest * 1000))
        return done

    def _say(self, text):
        if self._log is not None:
            self._log(text)

    def _read_all(self):
        """Yields after every browser node, so the caller can stop there."""
        own = set(_file_id(i["uri"]) for i in self._index.items() if i["source"] in ("user_library", "user_folders"))
        yield
        seen = set()
        nodes = 0
        for root in DEVICE_ROOTS:
            for device in self._devices(root):
                yield
                if device is None:
                    continue
                for node, path in self._presets(device):
                    nodes += 1
                    if nodes > MAX_NODES:
                        return
                    if node is not None:
                        uri = node.uri
                        file_id = _file_id(uri)
                        if file_id not in own and file_id not in seen:
                            seen.add(file_id)
                            fmt = preset_format(node.name, uri)
                            self._found.append({"uri": uri, "name": display_name(node.name, fmt), "source": SOURCE,
                                                "path": path, "format": fmt})
                            self._found_uris[uri] = node
                    yield

    def _devices(self, root):
        """Live's devices below a root; None for every other node passed on the way."""
        top = getattr(self._browser, root, None)
        stack = [top] if top is not None else []
        while stack:
            for child in stack.pop().children:
                if child.is_loadable:
                    # A Max for Live device or a preset here is a file of its own, not one of Live's devices.
                    yield child if PRESET_MARKER not in child.uri else None
                else:
                    if child.is_folder:
                        stack.append(child)
                    yield None

    @staticmethod
    def _presets(device):
        """(preset, path) below a device, the path starting with the device; (None, None) for other nodes."""
        stack = [(device, [device.name])]
        while stack:
            node, path = stack.pop()
            for child in node.children:
                if child.is_loadable and preset_format(child.name, child.uri) is not None:
                    yield child, path
                else:
                    if child.is_folder:
                        stack.append((child, path + [child.name]))
                    yield None, None
