# Recipes

Per-toolkit and per-task advice. Entries marked "verified" were run end to end in a Wardian
session; the rest is advice that follows from how sessions work.

Examples use `-s demo`; use your own session name.

## GTK (verified with zenity, Thunar)

GTK apps pick Wayland and expose a full accessibility tree.

```bash
wardian -s demo run --wait --name form -- zenity --forms --add-entry Name --add-password Secret
wardian -s demo a11y set Name 'Ada Lovelace'
wardian -s demo a11y set Secret hunter2
wardian -s demo a11y press OK --role button
wardian -s demo wait exit form          # zenity prints the values to its log
wardian -s demo logs form
```

Single-instance apps such as Thunar or Nautilus start a fresh copy, because the session has its
own D-Bus bus. GTK4 apps show a fading caret in focused fields; `--settle` ignores it.

## Qt (verified with qt6ct)

Qt picks Wayland when `qt6-wayland` / `qt5-wayland` is installed, else falls back to X11.
Wardian sets `QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1`, so Qt widgets appear in `a11y`.

## Electron and Chromium (verified with electron)

```bash
wardian -s demo run --wait --name app -- electron --force-renderer-accessibility ./my-app
wardian -s demo a11y --app app --depth 20
```

Without `--force-renderer-accessibility`, `a11y` shows the window frame but not the page.
Add `--ozone-platform=wayland` or use `run --x11` to pin the backend if an app picks the wrong one.

Chromium-based browsers (advice) need their own profile: `--home fresh`, or `--user-data-dir=DIR`.
With the user's profile they find the user's running browser through the profile's singleton
socket and hand the URL over, which opens a tab on the live desktop instead of a window here.

## Firefox (advice)

Use `--home fresh` (or `--profile DIR --no-remote`). With the real HOME and the user's Firefox
running, the profile is locked and Firefox refuses to start or hands off to the running copy.
Expect a first-run page; dismiss it with `a11y press` or a click.

## Java Swing and other X11-only apps (verified with Swing)

X11 apps run on the session's own X display through xwayland-satellite. Their windows belong to
the satellite process, so `@name` does not find them; match by app_id (the WM_CLASS) or title:

```bash
wardian -s demo run --wait --name swing -- java Hello.java
# window id:5 com-sun-tools-javac-launcher-SourceLauncher "Swing test" at 2,27 1276x771
wardian -s demo click --window 'title:Swing test' 100 80
```

`run --wait` still detects the new window. Swing exposes no AT-SPI tree unless the Java ATK
wrapper is installed and enabled; plan on screenshots and coordinates. Wardian input reaches X11
windows like any other, so there is no need for `xdotool`.

To test under a real X11 window manager instead, start the session with `--desktop i3` or
`--desktop xfwm4`. Every app is then a plain X11 client and `@name` finds its windows.

## Terminals and TUIs (verified with kitty)

A terminal window maps before its shell is ready, and keys typed into a blank terminal are lost.
Wait until the prompt is visible (`shot --settle`) before typing. To read the text rather than
screenshot it, start kitty with a control socket inside the session's runtime directory:

```bash
wardian -s demo run --wait --name term -- kitty -o allow_remote_control=socket-only \
  --listen-on 'unix:${XDG_RUNTIME_DIR}/term.sock' sh
wardian -s demo shot --settle >/dev/null
wardian -s demo type $'echo hello\n'
wardian -s demo exec -- sh -c 'kitty @ --to "unix:$XDG_RUNTIME_DIR/term.sock" get-text'
```

`exec` gives the inner shell the session's `XDG_RUNTIME_DIR`, so the socket path resolves there.
Keep the single quotes so your own shell does not expand the variable first.

## OpenGL, Vulkan and games (verified with vkcube)

Sessions render on the CPU by default; GL and Vulkan work through llvmpipe and are slow but fine
for UI checks. Start with `--gpu` for anything heavy:

```bash
wardian start game --gpu
wardian -s game run --wait -- vkcube
```

Hold keys for movement (`hold w`, `wait ms 800`, `release`). Modifiers are real key presses.
Pointer input is absolute; games that capture the mouse for mouse-look may ignore it.

Games poll input once per frame, so a bare `key` tap (a couple of milliseconds) can be missed
entirely. Use `key --hold 40` (MCP: `hold_ms`), at least one frame long. To study something too
fast to screenshot, such as an attack or a hit flash, start with `--gpu --refresh 144`, then press
the key and capture in one batch:

```bash
wardian -s game batch '[
  {"type":"key","keys":"j","hold_ms":40},
  {"type":"wait_change","region":[500,300,400,300],"min_pixels":50,"timeout_ms":3000},
  {"type":"capture","before_ms":50,"after_ms":600,"max_frames":16,"max_width":1400}
]'
```

The result lists each frame's time and how many pixels changed, and says how long after the key
the first change appeared. Raise `min_pixels` or shrink the region so idle animation (a waving
flag, a blinking cursor) does not fire the wait early.

## Wine (advice)

Never use the user's existing prefixes: they hold real installs and saves, and a second
`wineserver` on the same prefix interferes with whatever the user is running. Use a throwaway
prefix, and expect the first start to take a while:

```bash
P=$(mktemp -d)
wardian -s demo run --name setup -e WINEPREFIX=$P -- wineboot -i
wardian -s demo wait exit setup --timeout 180
wardian -s demo run --wait 60 --name app -e WINEPREFIX=$P -- wine ./app.exe
```

Wine windows show up through X11 unless Wine is built with its Wayland driver enabled. Wine apps
expose no accessibility tree.

## Clipboard (verified)

Each session has its own clipboard, separate from the user's.

```bash
wardian -s demo exec -- wl-copy 'text to paste'
wardian -s demo key ctrl+v
wardian -s demo key ctrl+a ctrl+c
wardian -s demo exec -- wl-paste
```

Pasting is also the way to enter characters that are not on the session's keyboard layout.

## Checking sound (verified with mpv)

```bash
wardian -s demo run --name player -- mpv --no-video ./tone.wav
wardian -s demo wait ms 500
wardian -s demo audio              # lists the stream
wardian -s demo audio level 1      # e.g. peak -60.2 dBFS; "silent" if nothing plays
```

## Screen recording (verified with wf-recorder)

Recorders run inside the session like any other app, and capture only the session:

```bash
wardian -s demo run --name rec -- wf-recorder -f "$PWD/demo.mp4"
# ... drive the app ...
wardian -s demo kill rec --signal INT   # INT lets it finish the file
wardian -s demo wait exit rec
```

For something that only lasts a few frames, `frames` is better than a video: it gives you the
frames themselves, labelled in milliseconds, as one image.

For a single still with exact pixels, `shot` is better than `exec -- grim`, though both capture
the session and never the desktop.

## First-run and clean-state tests

`--home fresh` gives apps an empty HOME, with the XDG config, data, cache and state variables
pointing inside it, that is deleted on stop.
Toolchains stay reachable: `CARGO_HOME` and `RUSTUP_HOME` keep pointing at the real ones.

```bash
wardian start clean --home fresh
wardian -s clean run --wait -- ./target/debug/myapp
```

To reuse a prepared home across sessions, pass a directory: `--home ~/tmp/myapp-home`.

## HiDPI

```bash
wardian start hi --size 1280x800 --scale 2
```

Apps render at twice the density into the same 1280x800 pixel screen. Screenshots, window
geometry and input coordinates all stay in those pixels, so nothing about the loop changes.

## Servers with a GUI client

```bash
wardian -s demo run --name api -- cargo run --bin server
wardian -s demo wait log api 'listening on'
wardian -s demo run --wait --name ui -- ./target/debug/client
```

`run` without `--wait` returns immediately; `wait log` is the readiness check.
