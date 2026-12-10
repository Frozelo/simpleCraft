# Changelog

All notable changes to **SimpleCraft Sim** are documented in this file.

## [0.1.0] - 2026-12-10

First playable release of **SimpleCraft Sim** — a minimalist RTS prototype written in Odin + `vendor:raylib`.

### Added
- **Main Menu, Pause Menu (`ESC`), and Level Select**:
  - Live panoramic overview camera behind the menu and miniature tactical map previews in Level Select.
  - Victory / Defeat overlay with clickable `Restart`, `Next Level`, and `Main Menu` buttons.
- **3 Wide Tactical Levels** (`72 × 34` tiles / `2304 × 1088` px, bases ~1950–2150 px apart):
  - `Three-Lane Arena` — symmetrical 3-lane valley with 3 control points.
  - `Twin Bridges` — split canyon with 2 bridge choke points and 4 control points.
  - `Crossroads Fortress` — opposite corner bases fighting over a 4-gate central citadel.
- **RTS Camera & Tactical Minimap**:
  - `rl.Camera2D` with Arrow-key & MMB-drag panning, mouse-wheel zoom (`0.55x`–`1.5x`), `Space`/`Home` jump to HQ, and double-tap `1`–`9` camera jump to control groups or bound HQ.
  - Clickable/draggable bottom-left minimap supporting `LMB` camera pan, `RMB` Move/Rally commands, and `A` + `LMB` Attack-Move commands.
- **Settings Menu** (accessible from Main Menu and Pause Menu):
  - AI Difficulty (`Easy` / `Normal` / `Hard`), Game Speed (`0.75x` / `1.0x` / `1.5x` / `2.0x`), Starting Energy (`80` / `120` / `220`), Unit HP Bars mode, Team Color Palettes (`Classic`, `High Contrast`, `Amber / Violet`), Unit Visuals (`Tactical Units` / `Classic Shapes`), Tactical Grid, and Perf HUD toggle.
- **Procedural Tactical Dummy Visuals**:
  - Striker Bots (`.Square`), Heavy Tanks (`.Circle`), and Ranger Drones (`.Triangle`) with directional facing, attack animations/muzzle flashes, projectile tracers, and tactical selection rings.
  - Stylized HQ Citadel with pulsing core & active production ring, Capture Beacons with radial progress arcs, and 2.5D beveled bunker walls.
- **RTS Controls, Macro & Simulation Core**:
  - Fixed-step 60 Hz deterministic simulation, flat-buffer `Command` queue, 8-way A\* pathfinding with LOS smoothing, `O(n)` `Spatial_Grid` separation & aggro (200 units at `< 1 ms/tick`).
  - HQ production panel with unit icons, styled `Q`/`W`/`E` keycap shortcuts, mouse-click ordering, build queue, and rally points.
  - Control groups `1`–`9` (`Ctrl+1`–`9` to bind) supporting both unit squads and Player HQ building.
  - StarCraft-style bottom selected-units panel (`LMB`, `Shift+LMB`, `Ctrl+LMB`).
  - `F1` Sandbox mode toggle (`F2`/`F3`/`F4` spawn, `Backspace` delete).
  - 70 unit & integration tests passing with memory tracking (`odin test .` and `odin test . -o:speed`).
