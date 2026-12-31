# Server Monitor

A very light native macOS menu bar app that shows the servers you're running
(Node.js, Python, Nginx, Apache, MySQL, PostgreSQL, Redis, and more) — with
their URL:port, CPU/RAM usage, and one-click actions to open them in a browser
or kill them.

- Lives only in the **system tray** — no Dock icon, no window.
- Tiny footprint: pure AppKit + Swift, ~2 subprocess calls per refresh, no background timer when idle.
- Built **without full Xcode** — only the free Command Line Tools (`swiftc`) are needed.

## Requirements

- macOS 13 (Ventura) or newer
- To build: Xcode Command Line Tools only (`xcode-select --install`)

## Install

The easiest way is the DMG (built by `./build.sh` as
`build/ServerMonitor-1.0.0.dmg`):

1. Double-click the DMG to mount it. The DMG carries the app icon as a
   hidden `.VolumeIcon.icns` and requests a custom volume icon via
   `SetFile -a C` (Refs #7). On some macOS configurations Finder may still
   show the generic volume icon; the icon file is present and the request is
   best-effort.
2. Drag **ServerMonitor** onto the **Applications** alias.
3. Eject the DMG and launch Server Monitor from Launchpad or
   `/Applications/Server Monitor.app`.

The app is ad-hoc signed: on first launch macOS may ask you to confirm
(it's not notarized). Right-click → Open once to allow it.

## Build & Run

```bash
./build.sh          # compiles build/ServerMonitor.app and packages build/ServerMonitor-1.0.0.dmg
open build/ServerMonitor.app
```

The icon (a small server-rack glyph) appears in the menu bar next to the
number of detected servers (hidden when none are running). Click it to see
your running servers, iStat-Menu style.

Headless test mode (no GUI, prints what the scanner sees):

```bash
build/ServerMonitor.app/Contents/MacOS/ServerMonitor --scan
```

## Using the app

Click the tray icon to open the list. Each server row shows:

- **Icon + type** — bundled icons for Node.js, Python, Bun, Deno, Java,
  Apache, Nginx and databases (MySQL/PostgreSQL/Redis); everything else gets
  the generic server icon (rasterized from SVG at build time; SF Symbols only
  if that file is missing)
- **Ordered list** — Node, Python, Apache, Nginx, MySQL first, everything else after
- **URL:port** — e.g. `localhost:3000`
- **CPU % and RAM usage**

Open a server's submenu to:

- **Page: …** — the HTML `<title>` of the page served at that address
  (Node/Python/Apache/Nginx only; fetched on demand, cached 60 s)
- **Open localhost:PORT in Browser** — one entry per listening port
- **Kill Server (PID …)** — asks for confirmation first, sends SIGTERM,
  escalates to SIGKILL after 2.5 s if the process is still alive

Menu extras:

- **Launch at Login** — toggles auto-start via the official macOS login-item API
- **Refresh Now** (⌘R) — re-scan immediately (the list also refreshes every time you open it)
- **About Server Monitor** — credits popup with the app icon (Abym, 2026, v1.0)
  and a **GitHub Repository** button that opens the project repo in your browser

The app bundle carries a custom icon generated from `resources/server-svgrepo-com.svg`.
- **Quit** (⌘Q)

## How it works

Detection uses two cheap system calls per refresh:

1. `lsof -nP -iTCP -sTCP:LISTEN` → every process listening on a TCP port
2. `ps -p <pids> -o pid,pcpu,rss,command` → CPU, memory and command line

The command line is matched against known server signatures to pick the type
and icon. Each type's SVG icon is rasterized to a 32x32 PNG at build time and
bundled as such — a real bitmap rep, so menu rows always draw it (an SVG-only
NSImage can render blank in some contexts). Nothing is installed on your
servers — it's read-only observation plus explicit, confirmed kill actions.

The tray icon carries the current server count next to the glyph. It is
refreshed whenever the menu is rebuilt (i.e. each time you open it or hit
Refresh Now), so no background timer or extra system calls are needed.

## Notes & limitations

- Only TCP listeners are shown (UDP/Unix sockets are not).
- macOS system daemons (e.g. ControlCenter, rapportd) are filtered out; only
  your app/dev servers are listed.
- Forking servers (Apache, nginx) are shown once per service — worker
  processes are merged into their master process row.
- URLs are opened as `http://localhost:<port>` — HTTPS servers will need the
  browser to handle the protocol mismatch.
- Ad-hoc code signing is used; if you redistribute, re-sign or use your own
  certificate (Launch at Login requires a stable app location).