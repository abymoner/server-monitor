# HANDOFF — Server Monitor

Notes for developers/agents continuing this project.

## Stack decisions

| Decision | Choice | Why |
|---|---|---|
| Language/UI | Swift + AppKit, no SwiftUI | Lightest native option; SwiftUI adds runtime weight |
| No Xcode | `swiftc` from Command Line Tools + hand-built `.app` bundle + `Info.plist` | Brief forbids full Xcode; CLT is enough |
| No Dock icon | `LSUIElement` in Info.plist + `setActivationPolicy(.accessory)` | Belt-and-braces accessory app |
| Tray menu | `NSStatusItem` + `NSMenu` rebuilt on `menuWillOpen` | iStat-style dropdown; no polling timer → idle-cheap |
| Detection | `lsof -iTCP -sTCP:LISTEN` + `ps` (pcpu/rss/command) | Read-only, no deps, ~2 subprocesses/refresh |
| Type icons | Bundled 32x32 PNG per `ServerType.iconName`, rasterized from the per-type SVG at build time (`scripts/make_icons.swift`); generic `server-svgrepo-com.png` fallback; SF Symbols only if the file is missing | Menu rows need a bitmap rep (an SVG-only NSImage can render blank); SVG stays the source of truth in `resources/` |
| Tray glyph | Programmatic template `NSImage` (StatusIcon.swift) | No asset files, auto light/dark tinting |
| Kill safety | `NSAlert` confirmation → SIGTERM → SIGKILL after 2.5 s | User requirement |
| Launch at Login | `SMAppService.mainApp` (macOS 13+) | Official API; needs ad-hoc signed stable bundle |
| Signing | ad-hoc (`codesign -s -`) in build.sh | Required for SMAppService; redistribute with real cert |

## Task list

- [x] **Task 1 — Scaffold & build**: `build.sh` compiles `Sources/*.swift` with
  `swiftc -O` targeting macOS 13, assembles `build/ServerMonitor.app`
  (Info.plist with `LSUIElement`), ad-hoc signs.
- [x] **Task 2 — Detection engine**: `Sources/ServerScanner.swift` — lsof parse
  (pid → ports), batched ps for CPU/RSS/command, `ServerType.classify` from
  command line, sorted by port. Skips pid ≤ 1 and own pid.
- [x] **Task 3 — Tray UI**: `Sources/AppDelegate.swift` + `Sources/StatusIcon.swift` —
  status item, menu rebuilt on open, per-server rows (icon, bold type,
  ports, CPU/RAM), submenu per server.
- [x] **Task 4 — Actions**: open-in-browser (per port, via `NSWorkspace`),
  kill **with confirmation alert** (SIGTERM then SIGKILL fallback),
  Launch at Login toggle (SMAppService), Refresh, Quit.
- [x] **Task 5 — Test mode**: `--scan` CLI flag prints detected servers,
  exits without GUI (used for headless verification).
- [x] **Task 6 — Docs**: README.md (user) + HANDOFF.md (this file).
- [x] **Task 7 — About popup**: "About Server Monitor" menu item → NSAlert
  with title, tagline, author/year/version. Same activate-then-modal pattern
  as the kill confirmation (accessory app needs foreground for visible alerts).
  `StatusIcon.make(size:)` was parameterized for scalable glyph drawing.
- [x] **Task 10 — Custom app icon**: `resources/server-svgrepo-com.svg` is
  rasterized at build time by `scripts/make_icns.swift` (NSImage loads SVG
  natively → crisp at every size) into a standard `.iconset`, packed with
  `iconutil` into `Contents/Resources/ServerMonitor.icns` +
  `CFBundleIconFile` in Info.plist. The About popup uses the same icon.
  If Finder shows a stale/generic icon, touch the bundle or restart Finder.
  (The same SVG is also rasterized to a 32x32 PNG by `scripts/make_icons.swift`
  for the generic server row icon — the two scripts share the SVG source but
  produce different bundles: `.icns` for the app, `.png` for menu rows.)
- [x] **Task 9 — Page titles in submenu**: for node/python/apache/nginx, the
  submenu's first item shows the HTML `<title>` of `http://localhost:port`.
  Fetched lazily when the menu is built, `URLSession` (ephemeral, 2 s timeout),
  regex `(?is)<title[^>]*>(.*?)</title>`, whitespace-collapsed + 80-char cap,
  cached per port for 60 s (`titleCache`, `titleTTL`). Failures show
  "Page: (no title)"; non-HTTP types get no such item. Item title updates
  live while the menu is open.
- [x] **Task 8 — SVG icons + ordering**: `resources/*` (Node, Python, Bun,
  Deno, Java, Apache, Nginx, database) are rasterized to 32x32 PNGs at build
  time (`scripts/make_icons.swift`) and loaded per `ServerType.iconName`
  (SF Symbol fallback kept). The SVGs stay the source of truth in
  `resources/` (deno uses `Deno_Logo_2024.svg`); only the PNGs ship in the
  bundle (see the #6 fix below for why). Sorting is now
  `type.sortOrder` (Node 0, Python 1, Apache 2, Nginx 3, MySQL 4, others 5),
  then port, then pid. Database icon also used for PostgreSQL/Redis.
- [x] **Server-row icons rendered from PNG** (Refs #6): menu rows used to load
  the SVG directly (`NSImage(contentsOf:)`), which yields an SVG-only image
  with no bitmap rep — it can render blank in some drawing contexts.
  `build.sh` now runs
  `scripts/make_icons.swift` (rasterizes every `resources/*.svg` to a 32x32
  PNG next to the SVG, same bitmap-rep path as `make_icns.swift`), the app
  loads the bundled PNGs, and the SVGs are no longer copied into the bundle.
  The generated PNGs are committed so the source of truth and the shipped
  bytes stay in sync; re-run `./build.sh` after editing an SVG. SF Symbols
  (`symbolName`) remain the last-resort fallback.
- [x] **Generic fallback icon for every server type** (Refs #5): every row
  starts with the icon of its server type from `resources/`. Types without a
  dedicated SVG (ruby, php, docker, unknown, …) fall back to the generic
  `server-svgrepo-com` (SVG source, PNG shipped); SF Symbols (`symbolName`)
  remain only as a last resort if the generic file is missing from the
  bundle. `ServerType.iconName` is now non-optional and its switch is
  exhaustive (no `default`), so a new `ServerType` case must pick an icon at
  compile time.
- [x] **GitHub repo link in About dialog** (Refs #2): the "About Server Monitor"
  alert gained a first button **GitHub Repository** (plus the usual Close).
  Clicking it opens `https://github.com/abymoner/server-monitor` via
  `NSWorkspace.shared.open`. Same activate-then-modal pattern as the other
  alerts (accessory app needs foreground for visible alerts). Note: the repo
  previously did not build — `terminate(pid:)` used `_signal.kill(pid, SIGTERM)`
  which the current toolchain cannot resolve even with `import Darwin`;
  changed to plain `kill(pid, SIGTERM)` (POSIX, same semantics).
- [x] **DMG installer** (Refs #3): `scripts/make_dmg.sh` (called by
  `build.sh`) packages `build/ServerMonitor.app` into
  `build/ServerMonitor-1.0.0.dmg` with `hdiutil create -format UDRW`
  (read-write; zero extra dependencies) — layout: the app + an `Applications`
  symlink so users can drag-install, then verifies it mounts with the
  expected layout, runs `SetFile -a C` on the mount, detaches (which commits
  the container bit into the image), strips the xattrs the detach leaves on
  the file, and ad-hoc signs the DMG (`codesign -s -`). Stages the app icon
  as `.VolumeIcon.icns` in the DMG root so Finder shows the app icon on the
  mounted volume (Refs #7). UDRW is required because `SetFile -a C` fails
  with error `-61` (Write Permissions Error) on read-only UDZO images, so the
  container bit is never set and Finder keeps the generic disk icon; on UDRW
  the write succeeds and the custom icon persists into the final `.dmg`.
- [x] **Server count badge on the tray icon** (Refs #1): the detected server
  count is shown as the status item **title** next to the glyph
  (`button.title = " \(count)"`, `imagePosition = .imageLeading`,
  `monospacedDigitSystemFont(ofSize: 13, weight: .semibold)`), like the
  reference menu-bar apps that show a large number beside their icon.
  Updated in `rebuildMenu` (app launch + every menu open), which is the only
  place the scanner runs — no polling timer, no extra subprocess calls. The
  title is hidden when 0 servers are detected. The menu bar tints the title
  like the glyph, so the digits stay crisp and legible at true menu-bar size
  in light and dark mode, with no size limit. (An earlier iteration drew the
  count into the glyph image as a tiny corner bubble; the owner found it
  illegible at real size — see the gotcha below about template images.)

## Build & test

```bash
./build.sh             # builds build/ServerMonitor.app + build/ServerMonitor-1.0.0.dmg
build/ServerMonitor.app/Contents/MacOS/ServerMonitor --scan   # headless check
open build/ServerMonitor.app                                  # run for real
```

Test detection with: `python3 -m http.server 8123 &` then `--scan`.

## Architecture

```
Sources/
  main.swift           entry point; --scan mode; accessory policy; app.run()
  ServerScanner.swift  ServerType (names, SF Symbols, classify) + ServerInfo + lsof/ps scan
  AppDelegate.swift    NSStatusItem menu, rebuild-on-open, open/kill/login actions
  StatusIcon.swift     programmatic template menu-bar glyph
build.sh               swiftc → .app bundle → ad-hoc codesign → scripts/make_dmg.sh
scripts/make_icons.swift  resources/*.svg → 32x32 PNGs next to the SVGs (menu-row icons)
scripts/make_dmg.sh    .app → staging (app + Applications symlink) → hdiutil UDRW → SetFile -a C → detach → strip xattrs → ad-hoc sign → mount-verify
```

## Gotchas / things to know

- Menu is **only rebuilt when opened** (`menuWillOpen`). There is no polling
  timer — intentional, for low RAM/CPU. If live-updating-while-open is ever
  wanted, add a timer that calls `rebuildMenu()` only while `menu` has a
  superitem/open state, and be aware rebuilding closes an open menu.
- `NSApp.activate` is used before alert modals so confirmation dialogs are
  visible for an accessory app; activation policy is restored to `.accessory`
  right after.
- `lsof` output parsing assumes whitespace-split columns and port after the
  last `:` (handles `*:3000`, `127.0.0.1:5173`, `[::1]:8080`). Header line is
  dropped implicitly (its PID field isn't an integer).
- Multi-port processes produce one row with multiple ports and one Open item
  per port.
- **Master/worker dedup**: apache/nginx fork workers that inherit the listening
  socket, so lsof reports many PIDs per port. The scanner fetches `ppid` from
  ps and drops any child whose parent also listens on a shared port (fixpoint
  loop), keeping one row per service (the master). Killing the master takes
  the workers down with it.
- Kill uses POSIX `kill(pid, sig)`; SIGKILL escalation only if `kill(pid,0)`
  still succeeds after 2.5 s.
- Launch at Login registers the **app bundle path** — moving/deleting the
  bundle silently removes the login item.
- Only TCP listeners. Unix-socket dev servers (e.g. some gunicorn setups) are
  not detected.
- `_signal.kill(pid, sig)` does not compile on recent Swift toolchains even
  with `import Darwin` (symbol no longer resolvable). Use the POSIX global
  `kill(pid, sig)` from Darwin instead — same semantics, always works.
- System daemons under `/usr/libexec/` and `/System/Library/` are filtered
  out of the list (rapportd, ControlCenter, …); app servers under
  `/Applications` and user-run processes are kept.
- **Template images tint everything opaque**: macOS renders every opaque pixel
  of a template `NSImage` as the menu-bar tint color, so anything drawn *into*
  the glyph image in two colors (dark circle + light digits) collapses into one
  blob, and small drawn digits become illegible at the 18pt menu-bar size.
  Numeric status is therefore shown as the status item **title** next to the
  glyph (the menu bar tints the title like the glyph), not drawn into the image.
- **DMG packaging (`scripts/make_dmg.sh`)**: `hdiutil create -srcfolder`
  copies the staging tree, so the app's extended attributes/ACLs never
  leak into the image (`xattr -cr` on the staging dir before). The DMG is
  **UDRW (read-write)** and ad-hoc signed; the app inside keeps its own
  signature. UDRW is a hard requirement for the custom volume icon: the
  script stages the app icon as a hidden `.VolumeIcon.icns` in the DMG root
  and runs `SetFile -a C` on the mounted volume to mark it as a container so
  Finder reads the custom icon — but on read-only UDZO images `SetFile -a C`
  fails with error `-61` (Write Permissions Error), the container bit is
  never set, and Finder shows the generic disk icon. On UDRW the write
  succeeds and UDRW commits the change back into the `.dmg` file when the
  volume is detached, so the final image carries the icon (verified: the
  mounted DMG shows the ServerMonitor icon in the Finder window title bar,
  the sidebar/status entry, and on the Desktop). Ordering note: `codesign`
  must run **after** detach (UDRW rewrites the file on detach, so an earlier
  signature would cover stale bytes) and **after** `xattr -c` on the `.dmg`
  file (detach/SetFile leave `com.apple.FinderInfo`/`com.apple.macl`/
  `com.apple.provenance` xattrs that codesign rejects with "resource fork,
  Finder information, or similar detritus not allowed"). `hdiutil`
  prints a deprecation warning on recent macOS (suggests `diskutil image
  create/attach`); it's harmless and the script still works. Verification:
  after attach, the mount point is parsed out of `hdiutil attach -plist`
  with sed (plutil's `raw` output has no `-` stdout target on this macOS),
  then the app dir + Applications symlink + `.VolumeIcon.icns` are asserted
  before detach. If a mount fails to detach (e.g. killed mid-run), leftover
  `/Volumes/ServerMonitor*` volumes can accumulate — detach them with
  `hdiutil detach` / `diskutil eject`.
- **NSImage handler contexts are flipped**: an `NSImage(size:flipped:drawingHandler:)`
  renders its handler output flipped, so bitmap pixels drawn inside the handler
  have their rows reversed relative to the canvas (map `canvasY = height - 1 - y`).
  Also, `lockFocus` can produce an `NSCGImageSnapshotRep` (no pixel buffer) —
  build bitmaps with an explicit `NSBitmapImageRep` instead.
- **SVG-only NSImages can render blank in menus**: an `NSImage` loaded straight
  from an `.svg` file has only an `_NSSVGImageRep` (no bitmap rep). Menu-row
  drawing can then render nothing even though the image is valid. Fix:
  rasterize to PNG at build time (`scripts/make_icons.swift`, same approach as
  `make_icns.swift`) and load the PNG — the bitmap rep is always present. Keep
  the SVGs in `resources/` as the source of truth; the generated PNGs are
  committed, so re-run `./build.sh` after editing an SVG to refresh them.
  Note: on the owner's machine (macOS 27.3, build 26C62) AppKit renders *no*
  `NSMenuItem.image` at all — even plain SF Symbols and system menus show no
  icons — so the PNG fix cannot be visually verified there; the pipeline was
  verified headlessly instead (every bundled PNG loads and draws non-blank
  pixels in the row's drawing context). Window images render normally.

## Suggested next steps (not yet done)

- Optional periodic auto-refresh while menu is open (currently on-open only)
- Filter/hide-list preference (e.g. ignore system daemons)
- HTTPS port detection hint (443/8443 → open with https://)
- Proper signing certificate + notarization for distribution
- Unit tests for lsof/ps parsing (feed fixture strings)