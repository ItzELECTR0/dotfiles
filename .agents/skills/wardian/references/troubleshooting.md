# Troubleshooting

Start with `wardian doctor`. It lists every dependency and what is lost without it. `--live`
also starts a throwaway session, screenshots it and stops it.

Every session keeps logs: `wardian -s NAME logs COMPONENT` for `host`, `sway`, `dbus`, `a11y`,
`xwayland`, `pipewire`, `wireplumber`, `pulse` and `bridge`, plus one per launched app.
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
xwayland-satellite is missing (`status` shows a warning). Check `logs xwayland`.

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

If a Claude Code hook asks about a command such as `grim` or `ydotool`, the command would have
acted on the live desktop. Run it inside a session instead: `wardian -s NAME exec -- grim out.png`.
