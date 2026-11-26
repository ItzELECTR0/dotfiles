---
name: wardian
description: Private headless desktops for testing GUI apps by sight on Linux, without touching the user's real screen, pointer, keyboard, clipboard or speakers. Use whenever a task needs to launch, look at, click, type into, read the widgets of, or listen to a graphical app (Wayland or X11), take screenshots of an app, or run GUI checks in parallel. Use it instead of grim, ydotool, wtype or xdotool, which act on the user's live desktop.
---

# Wardian

`wardian` starts sessions: headless desktops (sway unless you pick another) that each have their
own display, seat (pointer, keyboard, focus), clipboard, D-Bus session bus, X11 display, audio
server and runtime directory. You launch apps inside one, look at it with screenshots, and drive it with synthetic
input or by widget name. Nothing you do there can reach the user's desktop, and nothing the user
does reaches you. A session starts in well under a second.

If `wardian` tools are available over MCP (`mcp__wardian__*` in Claude Code), prefer them: same
model, fewer round trips, and screenshots come back inline. `references/mcp.md` maps them to the
commands below. Everything else here applies to both.

## Rules

1. Never act on the live desktop. Do not run `grim`, `ydotool`, `wtype`, `xdotool`, `wlrctl`,
   screenshot tools or `hyprctl` dispatchers to test an app. Run such tools inside a session with
   `wardian -s NAME exec -- TOOL ...`, which gives them the session's environment. Only when the
   user explicitly asks for their real screen, prefix the command with `WARDIAN_LIVE=1` so the
   guard hook lets it through.
2. One session per task, one per parallel agent. Pass `-s NAME` on every command. Your shell
   forgets exported variables between tool calls, so do not rely on `export` or `eval`. Wardian
   never guesses a session: without `-s` it fails and lists what is running.
3. Stop what you start: `wardian stop NAME`. Never stop sessions you did not start; `wardian ls`
   shows everyone's.
4. Sessions are muted for the user. Do not `unmute` unless the user asked to hear the app. To
   check that sound plays, measure it with `audio level`.
5. Coordinates are pixels of a full screenshot of the session. Take a fresh screenshot after
   anything that changes the layout instead of reusing old coordinates.
6. Wait for things (`wait`, `run --wait`, `shot --settle`) instead of sleeping.

## Quick start

```bash
wardian start demo                          # omit the name to get one like teal-flask
wardian -s demo run --wait -- ./target/debug/myapp
wardian -s demo shot                        # prints a PNG path; view it with your image reader
wardian -s demo click 640 400
wardian -s demo type 'hello world'
wardian -s demo key ctrl+s
wardian -s demo shot --settle               # wait for the screen to calm down, then capture
wardian stop demo
```

Build outside the session as usual, then run the binary inside it. `run` uses your current
directory and environment, minus everything that points at the live desktop.

## The loop

Look, act, look. `run --wait` returns once the app's first window maps and prints its id, app,
title and geometry. A mapped window can still be blank while the app initialises: a terminal
shows nothing until its shell has started, and keys sent before that are lost. When in doubt,
screenshot, or wait for proof of readiness such as `wait log myapp 'listening'`.

`shot --settle` and `wait settle` wait until the screen stops changing. Changes smaller than about
64 pixels square (a blinking caret, a small spinner) do not count, so a focused text field still
settles. Settled means nothing is visibly happening, not that the app finished its work.

## Seeing

```bash
wardian -s demo shot                         # full screen, 1:1 with input coordinates
wardian -s demo shot --window myapp          # crop to one window's content
wardian -s demo shot --region 100,200,300,80 # zoom in on small text
wardian -s demo shot --max-width 800         # smaller image, cheaper to look at
wardian -s demo shot --cursor -o /path/x.png # draw the pointer, choose the file
wardian -s demo windows                      # id, app_id, @app, title, geometry, flags
```

A cropped or scaled shot prints how to map back, for example
`session x = 490 + image_x`. Rather than doing that arithmetic, use window-relative input:
`click --window myapp 215 180` clicks 215,180 inside that window's content.

Window patterns: an app_id (`kitty`), the launched app's name (`@myapp`), a title substring
(`title:Save`), `id:5`, `pid:123` or `focused`. Bare words try app_id, then app name, then title.
An ambiguous pattern is an error that lists the candidates.

Keep sessions at or under about 1500 pixels wide (the default is 1280x800). Larger screenshots
get downscaled before a model sees them, and estimated coordinates drift.

## Catching fast things

None of this is needed for an ordinary screenshot. Reach for it when something happens too fast
to look at afterwards: an attack animation, a flash, a tooltip, a transition, a key that should
land on the exact frame something appears.

The screen updates on the compositor's frame clock: 60 Hz by default, so one frame is 16.7 ms.
`start --refresh 144` makes it 6.9 ms, which catches faster animations. Every frame in which
pixels really changed is timestamped to the millisecond. An app that draws faster than the clock
still shows only one frame per tick.

When you trigger the event yourself, put it in one batch. Waits and captures are steps in the same
list as clicks and keys, run by the session host with no round trips in between:

```bash
wardian -s demo batch '[
  {"type":"key","keys":"space","hold_ms":50},
  {"type":"wait_change","region":[400,300,300,200],"timeout_ms":2000},
  {"type":"capture","before_ms":100,"after_ms":400,"max_frames":12}
]'
```

`wait_change` returns on the first frame where the region differs from how it looked when the
step began, and `capture` then centres a filmstrip on that frame: one image of the changed area
from each frame, labelled `#frame +ms` (negative is before the change). The result says how long
after the last input the change appeared (`since_input_ms`), so you also learn the app's input
latency. Steps that watch the screen:

| Step | Does |
| --- | --- |
| `wait_change {region?, min_pixels?, tolerance?}` | Until pixels differ from the start of the step |
| `wait_still {region?, quiet_ms?}` | Until the region has not changed for `quiet_ms` (exact, per pixel) |
| `wait_pixel {x, y, color, gone?}` | Until a pixel is (or stops being) a colour, `#rrggbb` |
| `find_color {color, region?, click?}` | Where a colour is, its centre, and optionally click it |
| `capture {before_ms?, after_ms?, region?, margin?, max_frames?, out?}` | Frames around a moment; `margin` sizes the automatic crop |
| `wait_frames {n}`, `at {ms}` | Wait n frames, or until ms after the batch began |

Any step can take `window` (region relative to that window), `tolerance` (largest per-channel
difference still counted as equal, default 0) and `min_pixels`. A blinking caret changes a few
pixels, so use `min_pixels` or a region that excludes it. If a watch times out the batch stops with
an error instead of carrying on, so a click after `wait_change` never lands on a screen that did
not change. `on_timeout: "continue"` runs the next step anyway; `"stop"` ends the batch quietly.
Default timeout is 5 s.

`key` and `click` take `hold_ms`. Games that poll input once per frame miss a press shorter than a
frame, so hold the key for at least one frame (`"hold_ms": 40`).

For events you cannot trigger or predict, turn on the recorder and look back:

```bash
wardian start game --gpu --record           # or later: wardian -s game rec on
# ... something flashes ...
wardian -s game frames --before 500         # filmstrip of what changed in the last 500 ms
wardian -s game frames --before 500 --out report   # text only: when, where, how many pixels
wardian -s game frames --after 300 --region 400,300,200,100
wardian -s game shot --changed 200          # screenshot cropped to what changed in 200 ms
wardian -s game rec off
```

`frames` crops to the box around whatever changed unless you give `--region` or `--window`.
`--margin PX` sets how much surrounding context that crop gets: 6 by default, larger to see more of
the neighbourhood, negative to crop tighter (`shot --changed 200 --margin 40`). It shows at most
16 changed frames (`--max-frames`, `--max-width` to spend fewer tokens). `--out
files` writes a PNG per frame and an `index.json`; `--out report` costs almost nothing. `--after`
keeps recording forward and works without the recorder. The recorder keeps 3 s by default
(`rec on --seconds`, `--max-mb`) in memory, and only the changed pixels of each frame, so a
screen that changes everywhere every frame fills the limit fast: `rec` shows how much history it
holds. It costs CPU only while on.

## Acting

```bash
wardian -s demo click 300 200                 # left; --button right|middle|back|forward
wardian -s demo click 300 200 --count 2       # double click
wardian -s demo click 300 200 --mods ctrl     # ctrl+click; --mods ctrl,shift
wardian -s demo click                         # click where the pointer already is
wardian -s demo move 300 200                  # hover
wardian -s demo drag 100 100 400 300          # press, glide, release; --ms for the duration
wardian -s demo down && wardian -s demo up    # raw button presses
wardian -s demo scroll 3 --at 640 400         # positive is down; --dx for sideways
wardian -s demo type 'some text'              # - reads the text from stdin
wardian -s demo key ctrl+shift+t Return F5    # combos, pressed in order; --hold MS to keep down
wardian -s demo hold shift                    # stays down across later commands
wardian -s demo release                       # lets go of everything held
```

Newlines in typed text press Return and tabs press Tab. `--delay MS` slows typing for apps that
drop fast input. Key names are xkb keysyms (`Return`, `Escape`, `BackSpace`, `Delete`, `Tab`,
`Left`, `F5`, `Page_Down`, `space`, `a`, `slash`) plus aliases such as `enter`, `esc`, `del`,
`pgup`, `pgdn`. Modifiers: `ctrl`, `shift`, `alt`, `super`, `altgr`. A trailing `+` means the plus
key (`ctrl++`). Modifiers are real key presses, so apps that read raw keys (games, Wine) see them.

`type` uses the session's keyboard layout (by default the user's). If any character is not on it,
nothing is typed and the error names the character. Either start the session with a fitting
`--layout`, or paste: `wardian -s demo exec -- wl-copy 'text'`, then `key ctrl+v`.

Clicking focuses the window under the pointer; moving the pointer does not. To focus without
clicking: `wardian -s demo wm focus myapp` (sway and i3; see Desktops).

Several steps in one call, sharing one connection:

```bash
wardian -s demo do <<'EOF'
click --window myapp 215 180
type 'Ada Lovelace'
key Tab
type 'hunter2'
key Return
wait settle
shot --window myapp
EOF
```

Each line is a normal command without `wardian` and `-s`; `#` starts a comment line. The script
stops at the first failing line and names it. Allowed: input, `wait`, `shot`, `frames`, `rec`,
`batch`, `windows`, `a11y`, `wm`, `compositor`, `run`, `kill`, `audio`, `ps`, `logs`, `status`. A script is one
request per line; `batch` sends a whole JSON list in one request, which is what you want when
timing matters.

## Widgets by name (accessibility)

Pixel positions break when layouts change; accessible names do not. Each session runs its own
AT-SPI registry, and GTK, Qt and Chromium-based apps expose their widget trees.

```bash
wardian -s demo a11y                          # roles, names, states, text of every app
wardian -s demo a11y --app myapp --depth 12
wardian -s demo a11y press 'Save'             # buttons, menu items, tabs, check boxes
wardian -s demo a11y press OK --role button   # narrow by role when names repeat
wardian -s demo a11y set 'Name' 'Ada'         # fill a field found by its name or its label
```

Names match exactly, else as a unique substring, ignoring case. An ambiguous name is an error
that lists the matches. The tree is often cheaper than a screenshot when you only need to know
which buttons exist and whether they are enabled. Electron and Chromium expose page content only
when started with `--force-renderer-accessibility`. Some apps (games, Wine, custom toolkits)
expose nothing; use screenshots and coordinates there. Needs python3 with PyGObject.

## Waiting

```bash
wardian -s demo wait window 'title:Preferences'      # until it maps (default 15 s)
wardian -s demo wait window 'title:Saving' --gone    # until it closes
wardian -s demo wait settle --quiet 500              # until 500 ms without change
wardian -s demo wait exit myapp                      # until it exits; prints how
wardian -s demo wait log myapp 'Server started'      # until its output contains this
wardian -s demo wait ms 300                          # a plain pause, when nothing else fits
wardian -s demo wait change --region 0,0,300,100     # until those pixels differ, frame-exact
wardian -s demo wait pixel 20 30 '#ff0000'           # until a pixel is that colour; --gone
wardian -s demo wait color '#00ff00' --click         # until a colour appears, then click it
```

`wait settle` ignores changes smaller than about 64 pixels square; the exact waits and
`wait_still` count every pixel. Each takes `--timeout SECS`. A timeout is an error that describes what was there instead.
`wait settle` and `run --wait` exit with code 3 when time runs out without anything failing.

## Apps

```bash
wardian -s demo run --wait --name app -- ./myapp --flag    # --name for ps, logs, kill
wardian -s demo run -e RUST_LOG=debug --cwd ~/proj -- cargo run
wardian -s demo run --x11 -- ./myapp        # force GTK, Qt, SDL, Electron onto X11
wardian -s demo run --home fresh -- ./myapp # throwaway HOME for first-run behaviour
wardian -s demo ps                          # running, exited N, or killed by SIGNAL
wardian -s demo logs app -n 100             # combined stdout and stderr; -f follows
wardian -s demo kill app                    # TERM to its process group; --signal KILL, INT
wardian -s demo exec -- wl-paste            # foreground command with the session environment
```

If an app exits before opening a window, `run --wait` prints its exit status and last output.
A default name that is taken gets a suffix (`myapp-2`); a `--name` that is taken is an error. A
name is free again once its app exits. Session components have logs too: `host`, the desktop's
own (`sway`, `wayfire`, `niri`, `i3`, `xfwm4`), `dbus`, `a11y`, `xwayland`, `pipewire`,
`wireplumber`, `pulse`, `bridge`.

## Audio

Every session has its own PipeWire server whose only output is a null sink. Apps play normally,
the user hears nothing, and you can measure it:

```bash
wardian -s demo audio                 # muted or audible, and which streams are playing
wardian -s demo audio level 2         # peak and RMS in dBFS over 2 s, or "silent"
wardian -s demo audio record 5        # also saves a WAV and prints its path
wardian -s demo audio unmute          # only if the user wants to hear it; mute to stop
```

Unmuted, the session shows up in the user's mixer as one stream, `Wardian (NAME)`. Start with
`--audio off` for no audio server at all (apps that need one may complain or fail).

## Parallel work

Sessions are fully independent: separate displays, pointers, clipboards and buses. Give each
agent or subagent its own session, named after what it is for (`login-test`, `settings-a`).
`start` fails if the name is taken; pick another rather than reusing someone else's session.

## Desktops

Sessions run sway unless `start --desktop` picks another, for checking how an app behaves
elsewhere. `wardian doctor` shows which ones this machine has.

| Desktop | What |
| --- | --- |
| `sway` | Tiling Wayland compositor, the default and the lightest |
| `wayfire` | Stacking Wayland compositor |
| `niri` | Scrollable-tiling Wayland compositor |
| `i3` | Tiling X11 window manager on a real X server |
| `xfwm4` | Xfce's stacking X11 window manager on a real X server |

On `i3` and `xfwm4` there is no Wayland at all: every app is a real X11 client, which is the
accurate way to test X11 behaviour. `run --x11` on a Wayland desktop goes through a translation
layer instead. X11 desktops have no `--scale`; set `GDK_SCALE` or `QT_SCALE_FACTOR` on the app for
HiDPI. `xdotool` works there through `exec`.

Window manager steps, on sway and i3 (`--window` defaults to the focused window):

```bash
wardian start wmtest --desktop i3
wardian -s wmtest wm workspace 2                     # switch, creating it if needed
wardian -s wmtest wm workspaces                      # list them
wardian -s wmtest wm move-to-workspace 3 --window myapp
wardian -s wmtest wm focus myapp
wardian -s wmtest wm fullscreen on --window myapp    # on, off or toggle (default)
wardian -s wmtest wm floating on
wardian -s wmtest wm resize 800 600                  # session pixels
wardian -s wmtest wm move 100 50                     # floating windows
wardian -s wmtest wm layout tabbed                   # splith, splitv, tabbed, stacking
wardian -s wmtest wm close --window myapp
```

Anything else goes to the desktop in its own language. You name the desktop, so a command
written for one never reaches another:

```bash
wardian -s demo compositor sway '[app_id="myapp"] focus'   # sway or i3 command
wardian -s demo compositor wayfire window-rules/list-views # IPC method, then optional JSON
wardian -s demo compositor niri action focus-column-right  # arguments of `niri msg`
wardian -s demo compositor niri -- --json windows          # `--` before flags of its own
```

xfwm4 has no command interface; use `exec -- xdotool ...`. niri does not report where tiled
windows are, so `--window` crops and window-relative input fail on them with a hint: float the
window first (`compositor niri action toggle-window-floating --id N`) or use screen coordinates.
niri also uses only the first keyboard layout.

## What is isolated and what is not

Private per session: screen, pointer, keyboard focus, clipboard, D-Bus session bus (single
instance apps start a fresh instance; the user's keyring, notifications and portals are out of
reach), XDG_RUNTIME_DIR, audio, X11 display.

Shared with the user: the filesystem, network, process table and, by default, HOME. An app run
with the real HOME reads and writes the user's real config. Use `--home fresh` (or a directory)
for anything that writes profiles or state: browsers, first-run tests, apps that lock their
profile. `start --home fresh` sets it for the whole session; `run --home` overrides it per app.

The isolation guards against accidents, not hostile code. Do not run untrusted software here.

## Session options

```bash
wardian start NAME --size 1600x900 --scale 2   # HiDPI; coordinates stay in screenshot pixels
wardian start NAME --gpu                       # GPU rendering for games and 3D; default is CPU
wardian start NAME --refresh 144 --record      # faster frame clock; rolling recording from the start
wardian start NAME --no-x11 --audio off        # minimal
wardian start NAME --idle 0 --keep             # never time out; keep files after stop
wardian start NAME --layout de                 # keyboard layout for type and key
wardian start NAME --desktop xfwm4             # another desktop, see Desktops
wardian -s NAME status                         # everything about one session
```

Without `--gpu`, OpenGL and Vulkan still work through llvmpipe, just slowly.

## Lifetime

A session stops itself after 60 idle minutes (`--idle`), or when its `--owner PID` exits. Sessions
started over MCP stop when that conversation ends, unless started with `keep`. `stop` deletes the
session's screenshots and logs unless it was started with `--keep`, so copy anything you want to
show the user first (`shot -o PATH`).

## When something goes wrong

Run `wardian doctor` (`--live` also starts a throwaway session), read
`wardian -s NAME logs host` and the app's log, then see `references/troubleshooting.md`.
App-specific advice (browsers, Electron, Qt, Java, Wine, games, terminals, recording) is in
`references/recipes.md`.

Every command has `--help`, and `--json` before or after the command gives machine-readable
output.
