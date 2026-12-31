# HYNE Ableton Shortcuts Manager (HYNE ASM)

Insert plugins, presets and Live commands in seconds. Free and open source, for Ableton Live 12 on Mac and Windows.

- **Double right-click** in Live opens your own menu. Prefer another click or a key? Change it in the settings.
- **Ctrl+Space** opens the quick search.

## Download

| | Download | You need |
|---|---|---|
| **Mac** | **[HYNE ASM for Mac (.dmg)](https://github.com/hynemusic/hyne-asm/releases/latest)** v1.4.0 | macOS 13 or later, Ableton Live 12 |
| **Windows** | **[HYNE ASM for Windows (.exe)](https://github.com/hynemusic/hyne-asm/releases/tag/win-v1.4.0)** v1.4.0 | Windows 10 or 11 (64-bit), Ableton Live 12 |

## What it does

### Right-click panel

Your plugins, presets and folders, sorted the way you like. Show them as pads or as a list, with your own colours and icons.

<img width="2000" height="400" alt="The panel that opens with a double right-click" src="https://github.com/user-attachments/assets/be17d8a1-90be-4a65-bc95-2fe0d95668f9" />

### Click to open plugins

Click the big X-Y field of a plugin to open or close its window.

<img width="2000" height="400" alt="Click the X-Y field of a plugin to open or close its window" src="docs/readme/click-to-open.png" />

### Quick search

Press Ctrl+Space, type a few letters, press Enter. Press Space twice in the empty search to look through your Live sets
instead.

<img width="2000" height="400" alt="The quick search" src="https://github.com/user-attachments/assets/6a139f21-c309-42a2-b1af-ecd53e8674f6" />

### Settings

Drag plugins into categories, choose a layout, set your shortcuts. The search field at the top left finds any setting. You can export your menu and import it on another
computer, also between Mac and Windows, or share it with friends as a link (Settings → Profiles).

<img width="2000" height="500" alt="The settings window" src="https://github.com/user-attachments/assets/e9fa819a-34e4-44cc-87e1-5de22c9f9f05" />

## Install

### Mac

1. Download the `.dmg`, open it and drag the app into **Applications**.
2. Open the app. macOS blocks it the first time, so allow it once:
   - **macOS 15 or later:** System Settings → Privacy & Security → scroll down → **Open Anyway**.
   - **macOS 13 or 14:** right-click the app → **Open** → **Open**.
3. Follow the welcome window. It helps you connect Live and allow the clicks (needed for the double right-click and the
   shortcuts):
   - **macOS 27.3 or later:** System Settings → Privacy & Security → **System & App Protection Override** → **+** → choose
     HYNE Ableton Shortcuts Manager → the grey button **Override System Protections**. With “Choose Apps” the clicks don't
     arrive. macOS shows a strong warning here, because the permission is a broad one. HYNE ASM only uses it for your clicks
     and shortcuts and to open and close plugin windows in Live. The code is open, so you can check.
   - **Before 27.3:** System Settings → Privacy & Security → **Accessibility** → switch on HYNE Ableton Shortcuts Manager.

### Windows

1. Download the `.exe` and start it. If Windows shows a warning, click **More info → Run anyway**.
2. Click **Install**. If Microsoft's .NET Desktop Runtime is missing, the setup installs it too.
3. Follow the welcome window. It helps you connect Live.

The app sits in the taskbar next to the clock, maybe behind the **^** arrow.

### Connect Live

The welcome window guides you through this:

1. Click **Install**. Or do it by hand: **Show ASMbridge to copy**, then **Open “Remote Scripts”**, and copy the
   ASMbridge folder in there.
2. Restart Live.
3. In Live's settings, open **Link, Tempo & MIDI** and choose **ASMbridge** as the Control Surface. Leave Input and
   Output on None.

<img width="2000" height="400" alt="Choosing ASMbridge as the Control Surface in Live" src="https://github.com/user-attachments/assets/cc9a51f0-1898-481a-88d7-b1cc7ff7cd3c" />

**ASMbridge isn't in the list?**

- Quit Live completely and open it again. Live only looks for new scripts when it starts.
- Open HYNE ASM's settings → **Connection** → **Show the steps**. It shows the folder ASMbridge goes into. That folder has to be inside your User
  Library (Live → Settings → Library). Click **Reinstall**, then restart Live.
- Or copy it by hand: click **Show ASMbridge to copy** and put the folder into `Remote Scripts` in your User Library.
  The app finds it by itself after Live restarts.

**The double right-click does nothing?** (Mac)

- Open HYNE ASM's settings → **Connection**. It shows whether your clicks arrive.
- No clicks? Remove HYNE ASM from the permission list with **−**, add it again as described above, and reopen the app.
- On a trackpad, try switching off **Smart zoom** (System Settings → Trackpad → Scroll & Zoom).

### Update

The app looks for a new version once a day and tells you in its menu and settings. Click **Update Now** on the
**Connection** page. Your settings stay. If they then say **Update the Live script**, click it and restart Live.

No **Update Now** button? Your version is older: download the new one and install it over the old one.

## Feedback

Ideas and bugs are welcome in the
[Reddit thread](https://www.reddit.com/r/ableton/comments/1y0o0ar/i_built_an_opensource_ableton_shortcut_manager/).
I want to shape the app further with you <3

## Uninstall

**Mac:** quit the app, move it to the Trash and delete `~/Library/Application Support/HYNE ASM` (your menu and settings).

**Windows:** uninstall HYNE ASM in Windows Settings → Apps and delete `%APPDATA%\HYNE ASM` (your menu and settings).

**Live:** set the Control Surface back to None and delete the `ASMbridge` folder in your User Library under
`Remote Scripts`.

## Changelog

### 1.4.0

After updating, click **Update** on the Connection page of the settings and restart Live.

- **Track templates:** one click creates a track with its name, colour, sends and plugins. Make one in the settings →
  **Library**, or select a track in Live and choose **Save Selected Track as Template** in the app's menu.
- **Share your menu as a link:** the whole menu under **Profiles**, or right-click a single category. Whoever opens the link
  sees what's in it and which plugins they don't have, before anything changes.
- **Updates in the app:** it looks once a day, shows what's new and installs it with one click. You can switch that off.
- **Insert folded, keep the window closed:** right-click a plugin, folder or category in the settings and switch on **Insert
  Folded** or **Keep Plugin Window Closed**. In a chain, every plugin has its own switches. Without them, nothing changes.
- **Clearer right-click menus in the settings:** colours to pick directly, and the menu stays open while you switch things on.
- **Search your Live sets:** choose your project folders in the settings → **Search & Projects**. Then press Space twice in
  the empty quick search, or set a shortcut that goes straight there. You can change what to type.
- **Tidier settings:** eight pages sorted by what you want to do, and a search field that finds any setting and shows you
  where it is.

### 1.3.9

- **Open the menu your way:** settings → **Shortcuts** → **Open the Menu**. Choose a double or triple right-click,
  ⌥/Alt + right-click, the middle mouse button, a side button, your own key, or turn the click off.
- **Fix:** the menu could open after a single right-click when the mouse reported that click twice, or when you right-clicked
  two different places in quick succession.

### 1.3.8

- **Instrument already there?** If a category opens by itself on MIDI tracks, a MIDI track that already has an instrument now
  opens **Favorites** instead. Prefer another category? Right-click it in the settings → **Open Automatically For** → **MIDI
  tracks with an instrument**. After updating, click **Update** on the Install page and restart Live.

### 1.3.7

- **Fix:** if you moved Live's User Library, the Mac app put the Live script in the wrong folder, so ASMbridge never showed
  up in Live. It now goes where your library really is.
- **macOS 27.3:** Apple moved the permission the double right-click needs. The app now shows the right steps and tells you
  when no clicks arrive.
- **Fix:** the double right-click works right after you switch to Live, and comes back when you allow the app again.
- **New Install page** in the settings: install, update or reinstall the Live script, see its folder, and get
  help when something doesn't work.
- **ASMbridge by hand:** the welcome window and the Install page show you the folder to copy and open the place it goes.

### 1.3.6

- **Much lighter:** on the Mac, the app needs almost no processor time while it waits in the background.
- **Faster:** searching, typing in the panel and opening the settings.
- **Version number** at the bottom left of the settings.

### 1.3.5

After this update, install the Live script again (HYNE ASM menu → **Install Live Script …**) and
restart Live.

- **Live's own presets** are in the search and the Library. You can hide them in Settings → Behavior.
- **Categories per track type:** the panel can open a different category on audio, MIDI, group, return and master tracks.
- **Separator lines** in categories and folders, with or without text.
- **Search by manufacturer:** “fabfilter” finds all FabFilter plugins.
- **Edit your search text** with the arrow keys or the mouse.
- **Drag and drop:** plugins land exactly where you drop them in the Library.
- **Fix:** the shortcuts work right after you switch back to Live.

### 1.3.0

- **Customize page:** pads or lists, pages or scrolling, up to 40 entries per column, adjustable height and width.
- **LES mode:** only your Favorites, as one long list.
- **Colours:** colour picker, palettes, your own theme colours and an editable colour menu.
- **Icons:** 43 new ones, plus your own icons and icon packs. Categories can have an icon and a colour.
- **Short forms in the search:** “c1” also finds “Console 1”.
- **Fixes:** a crash in the LES layout (Mac), settings jumping to the top (Windows).

### 1.2.2

- Big plugin libraries load much faster.
- Copy, cut and paste in the Library, also between categories.
- Folders open more reliably, and on Windows you can drop plugins onto them.

### 1.2.1

- See which folders Live reads your plugins from (wrench in Settings → Library).

### 1.2

- Click the X-Y field to open a plugin. Shift-click several plugins to open them all.
- A shortcut to open all plugin windows of a track.

### 1.1 (Windows)

- One small setup instead of a big zip file.

### 1.0

- First release.

## For developers

How to build, test and release: [docs/development.md](docs/development.md).

## License

MIT, see [LICENSE](LICENSE).
