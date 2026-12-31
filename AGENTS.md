# AGENTS.md

## Issues and workflow

- Open a GitHub issue for every workstream task, and reference its number in commit messages (`Refs #N`).
- Prefix issue titles with a type: `feat:`, `fix:`, `improve:`, `docs:`, etc.
- Before closing an issue, tick every checkbox in its body.
- Close an issue only after the work is pushed and the owner has approved.
- The `tasks/` folder (workstream task plans) exists only on `dev`, never on `main`.
- When finishing a task, review whether any important, reusable knowledge emerged — workflow rules, environment gotchas, or project conventions — and add it to this file if it belongs here. Keep entries short and do not duplicate existing rules.

## Project

ServerMonitor — a native macOS menu bar app that lists running dev servers (Node, Python, Bun, Deno, Java, Apache, Nginx, MySQL, PostgreSQL, Redis, …) with URL:port and CPU/RAM, plus open-in-browser and kill actions. Pure Swift + AppKit, no SwiftUI, no dependencies. Lives only in the tray (`LSUIElement`, no Dock icon, no window).

- Built without full Xcode: `./build.sh` compiles `Sources/*.swift` with `swiftc -O` and assembles `build/ServerMonitor.app` (ad-hoc signed).
- Code map: `Sources/main.swift` (entry, `--scan` headless mode), `Sources/ServerScanner.swift` (lsof/ps detection, type classification, sorting), `Sources/AppDelegate.swift` (tray menu, actions), `Sources/StatusIcon.swift` (menu-bar glyph).
- `resources/` holds the per-type SVG icons and the app icon; `scripts/make_icns.swift` rasterizes the app icon and `scripts/make_icons.swift` rasterizes the per-type icons to 32x32 PNGs at build time (menu rows need a bitmap rep — an SVG-only NSImage can render blank).
- `README.md` is for users, `HANDOFF.md` for developers/agents (stack decisions, gotchas, next steps), `BRIEF.md` is the original product brief.

## Environment gotchas

- Requires macOS 13+ and Xcode Command Line Tools only (`xcode-select --install`); full Xcode is forbidden by the brief.
- Synthetic input is blocked in this environment: `CGPreflightPostEventAccess` is false (no Accessibility trust), so `CGEvent` clicks post but are silently dropped and AppleScript/private AX APIs fail (-1719 / -25211). Open menus and click tray items by hand for visual evidence; screen capture (`screencapture`) still works.
- Detection is read-only (`lsof` + `ps`), TCP listeners only; apache/nginx fork workers are deduped into their master process row.
- The app is an accessory (`NSApp.activate` is needed before any alert modal, then the `.accessory` policy is restored).
- Launch at Login uses `SMAppService` and registers the app bundle path — moving or deleting `build/ServerMonitor.app` silently removes the login item.
- If Finder shows a stale/generic app icon, touch the bundle or restart Finder.
- macOS 27.3 (build 26C62): AppKit does not render any icon in menus (`NSMenuItem.image` is ignored, including in system menus); window images render normally. Do not hunt for an app bug when menu icons are missing.

## Project conventions

- Keep the footprint tiny: menu rebuilt only on open, no polling timer, ~2 subprocess calls per refresh.
- New server types: add a signature in `ServerType.classify` + a `sortOrder` in `Sources/ServerScanner.swift`, drop the SVG in `resources/` (the build rasterizes it to PNG), and pick its icon file in `ServerType.iconName`.
- Kill actions always confirm first (SIGTERM, then SIGKILL after 2.5 s); never kill without the confirmation alert.
- Update `README.md` and `HANDOFF.md` whenever a task changes user-visible behavior or dev knowledge (BRIEF.md workflow).
- Verify changes headlessly when possible: `./build.sh` then `build/ServerMonitor.app/Contents/MacOS/ServerMonitor --scan` (test with e.g. `python3 -m http.server 8123 &`).

## Release procedure

- No formal release process yet. For local use: `./build.sh` produces and ad-hoc-signs `build/ServerMonitor.app` (v1.0.0, bundle id `com.local.server-monitor`).
- For redistribution: re-sign with a real certificate and notarize (see HANDOFF.md "Suggested next steps").
