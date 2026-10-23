# Wardian over MCP

The MCP server (`wardian mcp`) drives the same sessions as the CLI. Tool names here are bare; a
harness shows them prefixed, for example `mcp__wardian__screenshot` in Claude Code.

| Tool | CLI equivalent | Notes |
| --- | --- | --- |
| `start` | `start` | Returns the session name. `keep: true` lets it outlive the conversation. |
| `stop` | `stop` | |
| `sessions` | `ls` | Everyone's sessions, with who started them. |
| `launch` | `run --wait` | Waits for the first window and returns a screenshot by default. |
| `screenshot` | `shot --settle` | Returns the image inline and saves it to a file. |
| `input` | input commands, `do` | A batch of actions, optionally followed by a screenshot. |
| `windows` | `windows` | |
| `wait` | `wait` | `for`: window, window_gone, settle, exit, log. |
| `a11y` | `a11y` | `action`: tree, press, set. |
| `apps`, `kill`, `logs` | `ps`, `kill`, `logs` | |
| `audio` | `audio` | `action`: status, mute, unmute, record, level. |
| `exec` | `exec` | Runs to completion; returns exit code, stdout and stderr. |
| `sway` | `sway` | |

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
```

A click without x and y clicks where the pointer is. Unknown fields are rejected, so a typo fails
loudly instead of clicking the wrong thing. The whole batch is checked (keys, characters, window
patterns) before anything runs, so a bad batch has no half-done effects.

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
  session, never the desktop), `swaymsg`. Long-running tools such as `wf-recorder` belong in
  `launch` instead, stopped with `kill` and `signal: "INT"`.
- `audio` with `action: "level"` to prove an app makes sound without anyone hearing it.

## Lifetimes

Sessions started over MCP record the server as their owner. When the conversation ends, or the
server dies, they stop. `keep: true` opts out; then stop them yourself, or they stop after
`idle_minutes` without tool calls (default 60).
