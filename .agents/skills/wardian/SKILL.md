---
name: wardian
description: Private headless desktops for testing GUI apps by sight on Linux, without touching the user's real screen, pointer, keyboard, clipboard or speakers. Use whenever a task needs to launch, look at, click, type into, read the widgets of, or listen to a graphical app (Wayland or X11), take screenshots of an app, or run GUI checks in parallel. Use it instead of grim, ydotool, wtype or xdotool, which act on the user's live desktop.
---

# Wardian

`wardian` starts sessions: headless sway desktops that each have their own display, seat
(pointer, keyboard, focus), clipboard, D-Bus session bus, X11 display, audio server and runtime
directory. You launch apps inside one, look at it with screenshots, and drive it with synthetic
input or by widget name. Nothing you do there can reach the user's desktop, and nothing the user
does reaches you. A session starts in well under a second.

If `wardian` tools are available over MCP (`mcp__wardian__*` in Claude Code), prefer them: same
model, fewer round trips, and screenshots come back inline. `references/mcp.md` maps them to the
commands below. Everything else here applies to both.

## Rules

1. Never act on the live desktop. Do not run `grim`, `ydotool`, `wtype`, `xdotool`, `wlrctl`,
   screenshot tools or `hyprctl` dispatchers to test an app. Run such tools inside a session with
   `wardian -s NAME exec -- TOOL ...`, which gives them the session's environment.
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
wardian -s demo key ctrl+shift+t Return F5    # combos, pressed in order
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
clicking: `wardian -s demo sway '[app_id="myapp"] focus'`.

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
stops at the first failing line and names it. Allowed: input, `wait`, `shot`, `windows`, `a11y`,
`sway`, `run`, `kill`, `audio`, `ps`, `logs`, `status`.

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
```

Each takes `--timeout SECS`. A timeout is an error that describes what was there instead.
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
name is free again once its app exits. Session components have logs too: `host`, `sway`, `dbus`, `a11y`, `xwayland`, `pipewire`, `wireplumber`,
`pulse`, `bridge`.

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
wardian start NAME --no-x11 --audio off        # minimal
wardian start NAME --idle 0 --keep             # never time out; keep files after stop
wardian start NAME --layout de                 # keyboard layout for type and key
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
