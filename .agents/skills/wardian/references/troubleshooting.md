# Troubleshooting

Start with `wardian doctor`. It lists every dependency and what is lost without it. `--live`
also starts a throwaway session, screenshots it and stops it.

Every session keeps logs: `wardian -s NAME logs COMPONENT` for `host`, the desktop's own
(`sway`, `wayfire`, `niri`, `i3`, `xfwm4`; nested desktops and X11 ones also have `sway` for the
screen underneath), `dbus`, `a11y`, `xwayland`, `pipewire`, `wireplumber`, `pulse` and `bridge`,
plus one per launched app.
`wardian -s NAME status` shows warnings collected since start.

## Sessions

**"no session given; pass -s NAME".** Every command needs `-s NAME` (or `WARDIAN_SESSION` in the
same command). Exports do not survive between tool calls.

**"session 'x' already exists".** Someone else's session, or one you forgot. Pick another name.
Stop it only if it is yours.

**"session 'x' is dead".** Its host died (crash, reboot, killed unit). `wardian stop x` cleans up
what is left.

**Start fails.** The error includes the host's last log lines. Common causes: sway missing or
broken (`doctor`), a runtime directory path so long that sockets do not fit (doctor says so; set
`WARDIAN_RUNTIME_DIR` to a short directory), or a sandbox that blocks `systemd-run` (set
`WARDIAN_NO_SYSTEMD=1` to start the host as a detached process instead).

**The session disappeared.** It stopped after its idle timeout (default 60 minutes without
commands), its `--owner` process exited, or the MCP conversation that started it ended. Restart
it; use `--idle 0` or MCP `keep` when it must live longer.

**Screenshots and logs are gone.** `stop` deletes them unless the session was started with
`--keep`. Save shots elsewhere with `shot -o PATH` before stopping.

## Apps

**`run --wait` exits 3 with no window.** The app is still starting (raise the timeout:
`--wait 60`), opened no window (a tray app, a CLI program), or handed off to an existing instance.
Check `ps` and `logs APP`. If it exited, `run --wait` already printed its status and last output.

**The app opened on the user's desktop, or in their running copy.** Apps that find their running
instance through a file under HOME (browser profile locks and singleton sockets, some editors)
bypass the private bus. Run them with `--home fresh` or their own profile flag. Report this to the
user if it happened.

**The app reads or changes the user's config.** That is the real HOME at work. Use
`--home fresh` or `--home DIR`.

**"cannot open display" or X11 apps fail.** The session has no X11: started with `--no-x11`, or
xwayland-satellite is missing (`status` shows a warning). Check `logs xwayland`. "Authorization
required" means the app lost `XAUTHORITY`: run it with `run` or `exec`, which set it, rather than
pointing it at the display by hand.

**"the X desktop needs ..., which is not installed".** That desktop's packages are missing.
`wardian doctor` lists every desktop and what it still needs; ask the user to install them.

**niri: "does not report where its tiled windows are".** `--window` crops and window-relative
input need a position. Float the window (`compositor niri action toggle-window-floating --id N`)
or use full-screenshot coordinates.

**`compositor` says the session runs something else.** Commands name the desktop on purpose.
`status` shows which one the session runs; `wm` works the same on sway and i3.

**A Wayland app picked X11 or the other way round.** Force X11 with `run --x11`. For Wayland,
pass the toolkit's own switch (`--ozone-platform=wayland`, `QT_QPA_PLATFORM=wayland`,
`GDK_BACKEND=wayland`) through `-e`.

**GTK apps take several seconds to open a window.** The accessibility registry is not running;
check `logs a11y` and `doctor`. Without at-spi2-core installed this does not happen.

**The window is black or frozen in screenshots.** Heavy GL or Vulkan on the CPU renderer is slow.
Wait longer, or start the session with `--gpu`. With `--gpu`, check `logs sway` for renderer
errors.

## Input

**Typed text went missing.** The app was not ready (terminals before their shell started, apps
still loading) or another window had focus. Screenshot first, click into the field, and wait for
proof of readiness. For apps that drop fast input, add `--delay 20` (MCP: `delay_ms`).

**"nothing typed: no key on this layout produces ...".** Start the session with a layout that
has the character (`--layout de`), or paste it: `exec -- wl-copy 'text'` then `key ctrl+v`.

**Clicks land in the wrong place.** Coordinates came from a cropped or scaled screenshot without
mapping back, or the layout moved since the screenshot. Take a full screenshot, or use
`--window PATTERN` so coordinates are relative to that window.

**A modifier seems stuck.** Something was held and not released: `release` with no arguments lets
go of everything. `status` shows what is held.

**"'x' matches 2 windows; pick one with id:N".** Narrow it: `title:...`, `id:N` from
`windows`, or `@name` for the app you launched.

## Fast events and the recorder

**"the recorder is off, so nothing was recorded".** `frames` can only replay what was recorded.
Turn on `rec on` (or `start --record`) before the event, or use a `capture` step inside an
`input` batch, which arms the recorder itself. `frames --after MS` records forward without it.

**A wait step fired on the very first frame.** Something in the region animates (a caret, a
clock, a spinner). Narrow the region, or raise `min_pixels` or `tolerance`.

**"nothing changed in region ... within N ms".** The wait timed out and aborted the batch on
purpose. Either the app did not react (check it has focus; `hold_ms` for games that poll input),
the region is wrong, or it needs more time. `on_timeout: "continue"` carries on regardless.

**A filmstrip shows fewer frames than expected.** The compositor delivers one frame per tick (16.7
ms at 60 Hz), and an app that draws faster shows only the last one. Start with `--refresh 144`.
`frames` says when it shows only some of the changed frames; raise `--max-frames`.

**`rec` shows little history.** The recorder keeps changed pixels only, under a memory limit
(`rec on --max-mb`, default 512). A screen that changes everywhere every frame fills it quickly.

## Accessibility

**`a11y` shows nothing for the app.** The toolkit exposes nothing (games, Wine, many custom
toolkits, Swing without the ATK wrapper), the app is still starting, or for Electron and Chromium
it lacks `--force-renderer-accessibility`. Fall back to screenshots and coordinates.

**"'Save' matches 3 widgets".** Narrow with `--role button`, `--app NAME`, or use a longer name.

**`a11y` fails to start.** Needs python3 with PyGObject and at-spi2-core; `doctor` checks both.

## Audio

**`audio level` says silent while the app plays.** The stream may be paused (`audio` shows it), the
app may be using a sound API without a PipeWire or PulseAudio route, or the session was started
with `--audio off`. Check `logs pipewire` and `logs pulse`.

**"has no audio server".** Started with `--audio off`, or PipeWire failed (`status` warning).

**The user hears a session.** Only `unmute` or `--audio audible` does that. `wardian -s NAME
audio mute` stops it at once. Never leave a session unmuted.

## MCP

**The tools do not show up.** Run `wardian setup`, then restart the agent. In Claude Code,
`claude mcp list` should list `wardian`. The server is `wardian mcp` on stdio.

**"pass `session`".** The conversation owns several sessions, or none; name the one you mean.

## The guard hook

"Blocked by the Wardian guard" means the command would have captured or driven the user's live
desktop. Pick the case that fits:

- Testing an app: use a session instead, `wardian -s NAME shot` or
  `wardian -s NAME exec -- grim out.png`.
- Working with your own private X server or compositor (Xvfb, Xephyr, a nested sway): set
  `DISPLAY` or `WAYLAND_DISPLAY` to it in the same command, such as `DISPLAY=:99 xdotool key a`.
  An `export` earlier in the command, or a sourced file that exports it, works too.
- The user explicitly asked for their real screen or allowed using their desktop: rerun the same
  command prefixed with `WARDIAN_LIVE=1`.

Read-only queries (`xdotool search`, `--help`) and text that only mentions a tool (here-document
bodies, quoted strings, comments) are never blocked.
