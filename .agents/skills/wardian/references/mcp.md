# Wardian over MCP

The MCP server (`wardian mcp`) drives the same sessions as the CLI. Tool names here are bare; a
harness shows them prefixed, for example `mcp__wardian__screenshot` in Claude Code.

| Tool | CLI equivalent | Notes |
| --- | --- | --- |
| `start` | `start` | Returns the session name. `keep: true` lets it outlive the conversation. `desktop` picks sway (default), wayfire, niri, i3 or xfwm4. |
| `stop` | `stop` | |
| `sessions` | `ls` | Everyone's sessions, with who started them. |
| `launch` | `run --wait` | Waits for the first window and returns a screenshot by default. |
| `screenshot` | `shot --settle` | Returns the image inline and saves it to a file. |
| `input` | input commands, `do`, `batch` | A batch of actions, optionally followed by a screenshot. Includes the steps that watch the screen. |
| `frames` | `frames` | Filmstrip, frame files or a text report of what changed recently. |
| `recorder` | `rec` | `action`: on, off, status. Only needed to replay moments you did not trigger. |
| `windows` | `windows` | |
| `wait` | `wait` | `for`: window, window_gone, settle, exit, log. |
| `a11y` | `a11y` | `action`: tree, press, set. |
| `apps`, `kill`, `logs` | `ps`, `kill`, `logs` | |
| `audio` | `audio` | `action`: status, mute, unmute, record, level. |
| `exec` | `exec` | Runs to completion; returns exit code, stdout and stderr. |
| `wm` | `wm` | A batch of window-manager steps on sway and i3, optionally followed by a screenshot. |
| `compositor` | `compositor` | `compositor` names the session's desktop. sway, i3 and wayfire take one string as written; niri takes `niri msg` arguments. |

`session` may be omitted only while this conversation owns exactly one session. Parallel
subagents share one MCP connection, so each must pass its own session name.

## The efficient loop

1. `start` once.
2. `launch` the app. Its result already includes a screenshot of the new window.
3. `input` with every action you can plan from that screenshot, plus `screenshot: true`.
4. Repeat step 3 until done, then `stop`.

```json
{"session": "demo", "screenshot": true, "window": "@myapp", "actions": [
  {"type": "click", "x": 215, "y": 180, "window": "@myapp"},
  {"type": "type", "text": "Ada Lovelace"},
  {"type": "key", "keys": "Tab"},
  {"type": "type", "text": "hunter2\n"}
]}
```

The top-level `window` crops the returned screenshot; an action's `window` makes its x and y
relative to that window's content.

Action shapes:

```json
{"type": "move", "x": 10, "y": 20}
{"type": "click", "x": 10, "y": 20, "button": "right", "count": 2, "modifiers": ["ctrl"]}
{"type": "down", "button": "left"}
{"type": "up", "button": "left"}
{"type": "drag", "from": [10, 20], "to": [300, 400], "duration_ms": 300}
{"type": "scroll", "dy": 3, "dx": 0, "x": 640, "y": 400}
{"type": "type", "text": "hello\n"}
{"type": "key", "keys": "ctrl+s Return"}
{"type": "hold", "keys": ["shift"]}
{"type": "release"}
{"type": "wait", "ms": 200}
{"type": "key", "keys": "space", "hold_ms": 50}
```

Steps that watch the screen (they report exact frame times; see "Catching fast things" in the
skill):

```json
{"type": "wait_change", "region": [400, 300, 300, 200], "timeout_ms": 2000}
{"type": "wait_still", "quiet_ms": 300}
{"type": "wait_pixel", "x": 20, "y": 30, "color": "#ff0000", "gone": false}
{"type": "find_color", "color": "#00ff00", "region": [0, 0, 640, 400], "click": "left"}
{"type": "capture", "before_ms": 100, "after_ms": 400, "max_frames": 12, "out": ["filmstrip"]}
{"type": "wait_frames", "n": 3}
{"type": "at", "ms": 500}
```

`capture` filmstrips come back as images in the same result. `on_timeout` is `fail` (default,
aborts the batch), `continue` or `stop`.

A click without x and y clicks where the pointer is. Unknown fields are rejected, so a typo fails
loudly instead of clicking the wrong thing. The whole batch is checked (keys, characters, window
patterns) before anything runs, so a bad batch has no half-done effects.

## Window manager steps

On sway and i3 sessions `wm` takes a list of steps, run in order, stopping at the first failure.
`window` is a pattern as in `windows` and defaults to the focused window (`focus` needs one).

```json
{"session": "demo", "screenshot": true, "actions": [
  {"type": "workspace", "name": "2"},
  {"type": "move_to_workspace", "workspace": "3", "window": "@myapp"},
  {"type": "fullscreen", "state": "on", "window": "@myapp"},
  {"type": "floating", "state": "toggle"},
  {"type": "resize", "width": 800, "height": 600},
  {"type": "move", "x": 100, "y": 50},
  {"type": "layout", "mode": "tabbed"},
  {"type": "focus", "window": "kitty"},
  {"type": "close"},
  {"type": "workspaces"}
]}
```

Other desktops take `compositor` instead.

## Fast events

`input` with `wait_change` then `capture` catches anything you trigger yourself, in one call and
without the recorder. For things you did not trigger, `recorder` `on` (or `start` with
`record: true`), then `frames` with `before_ms`. `screenshot` with `changed_within_ms` crops to
what just changed. Both, and `capture` steps, take `margin` (default 6) to make the automatic
crop larger or, when negative, tighter. `frames` with `out: "report"` is text only and nearly free. `start` with
`refresh: 144` makes frames 6.9 ms apart instead of 16.7 ms.

## Images and tokens

Screenshots are PNG by default and 1:1 with input coordinates. To save context, crop with
`window` or `region` (`[x, y, width, height]`), shrink with `max_width`, or use
`format: "jpeg"`. A cropped or scaled result says how to map image pixels back to session
coordinates. `a11y` with the default `tree` action is often cheaper than a screenshot when you
only need to know which widgets exist and their state.

## Other tools at a glance

- `launch` with `wait_for_window: false` for servers and CLI programs, then `wait` with
  `for: "log"` for their readiness line.
- `exec` for one-off tools that must see the session: `wl-copy`, `wl-paste`, `grim` (captures the
  session, never the desktop), `swaymsg` or `i3-msg` on those desktops. Long-running tools such as `wf-recorder` belong in
  `launch` instead, stopped with `kill` and `signal: "INT"`.
- `audio` with `action: "level"` to prove an app makes sound without anyone hearing it.

## Lifetimes

Sessions started over MCP record the server as their owner. When the conversation ends, or the
server dies, they stop. `keep: true` opts out; then stop them yourself, or they stop after
`idle_minutes` without tool calls (default 60).
