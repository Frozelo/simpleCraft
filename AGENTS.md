# SimpleCraft Sim — Agent Reference

Internal project documentation for working on **SimpleCraft Sim**, a minimalist RTS simulation sandbox written in **Odin** using `vendor:raylib` as a thin window/input/render layer.

## Commands

- **Type-check**: `odin check .`
- **Run**: `odin run .`
- **Test**: `odin test .`

Build outputs (`bin/`, `/simpleCraft`, `*.o`, `*.obj`, `*.exe`) are gitignored.

## Repository Layout

All source files live in a single `package game`:
- `main.odin` — entry point, window lifecycle, and frame loop (`main`, `run`, `update`).
- `types.odin` — constants, enums, lookup tables (`SHAPE_DEFINITIONS`, `TEAM_COLOR`, `CONTROL_GROUP_*`), core structs (`Shape`, `Game`, HUD chip structs), and `delete_game`.
- `world.odin` — shape spawning/overlap checks/deletion (`add_shape`, `overlaps_any_shape`, `delete_selected_shapes`), movement & destination clustering (`move_selected_shapes`, `separate_cluster`, `advance_shapes`), and placement notice timers (`advance_notice`, `show_placement_notice`).
- `selection.odin` — click/double-click/box selection (`finish_selection`, `select_clicked_shape`, `select_shapes`, `shape_at`, `select_*`, `clear_selection`) and control groups (`update_control_groups`, `set_control_group`, `select_control_group`, `remove_ids*`, `id_list_contains`).
- `geometry.odin` — point/overlap/rect collision checks, triangle centroid/vertex math, segment crossing, and `selection_rect`.
- `render.odin` — raylib rendering (`draw`, `draw_shape`, `draw_shape_outline`), HUD stats, control group chips (`dominant_shape_type`, `control_group_entries`, `layout_control_group_chips`, `draw_control_groups*`, `draw_shape_icon`), and placement notice (`draw_notice`, `notice_alpha`).
- `main_test.odin` — unit tests (`@(test)` in `package game`) covering placement, overlap/geometry, selection, Shift-additive selection, double-click tracking, control groups, HUD chip layout, movement, and deletion/compaction.
- `README.md` — design philosophy, architectural target, performance principles, and phased RTS roadmap.
- `TECH_PLAN.md` — active iterative technical plan for Playable Prototype v1.0 (Milestones 0–6, structs, invariants, test checklists, and review DoD).

> Stay in a single `package game` until growth genuinely justifies subpackages (`src/sim`, `src/input`, `src/render`).

## Architecture & Current State vs. Roadmap

**Target architecture** (`README.md`):
`Input -> Commands -> Fixed-Step Simulation -> World State -> Renderer` (simulation as source of truth, renderer read-only, no premature ECS or per-unit threads).

**Current implementation**:
- Single `Game` struct updated with variable `dt := rl.GetFrameTime()` at `TARGET_FPS :: 60`.
- Simulation and tests still use `rl.Vector2`, `rl.Rectangle`, `rl.Color`, `rl.KeyboardKey`, and `rl.CheckCollision*` / `rl.Vector2Distance` directly; avoid expanding raylib coupling into new pure logic where plain `[2]f32` or pure math works cleanly.
- **Implemented**: window/loop, 3 unit/shape types, 2 teams (`Player`, `AI`), non-overlapping placement with fading notice, click/double-click/box selection, Shift-additive selection, `1`–`9` control groups with wrapping HUD chips & dominant-type icons, group movement with destination cluster separation, deletion with array compaction and group ID cleanup.
- **Upcoming roadmap items**: explicit `Command` queue (Phase 4), fixed-timestep loop, spatial partitioning (Phase 6), runtime separation/steering (Phase 7), tile map (Phase 8), A* pathfinding (Phase 9), local avoidance (Phase 10).

## Data Model (`types.odin`)

### Enums & Definitions
- `Shape_Type :: enum u16 { Square, Circle, Triangle }`
  - Enum order controls HUD counter row order and tie-breaking in `dominant_shape_type` (earlier enum value wins).
- `Team :: enum u8 { Player, AI }` — `TEAM_COLOR` maps `.Player -> rl.GREEN`, `.AI -> rl.BLUE`.
- `Shape_Geometry :: enum u8 { Square, Circle, Triangle }`
- `Control_Group :: enum u8 { One .. Nine }` — mapped via `CONTROL_GROUP_KEYS`, `CONTROL_GROUP_NUMPAD_KEYS`, and `CONTROL_GROUP_LABEL`.
- `SHAPE_DEFINITIONS: [Shape_Type]Shape_Definition`:
  - `.Square`: `"Squares"`, size `20`, speed `200`, team `.Player`, key `S`
  - `.Circle`: `"Circles"`, size `20`, speed `120`, team `.AI`, key `C`
  - `.Triangle`: `"Triangles"`, size `25`, speed `150`, team `.Player`, key `T`

When adding a new `Shape_Type`, add an entry to `SHAPE_DEFINITIONS`. If introducing a new `Shape_Geometry`, update all 6 geometry switches: `draw_shape`, `draw_shape_icon`, `draw_shape_outline`, `shape_contains_point`, `shapes_overlap`, and `shape_intersects_rect`.

### Core Structs
- `Shape`: `{ id: u32, shape_type, team, pos, target, selected, is_moving }`.
  - `pos` is always the shape's **center** (centroid for triangles).
  - `id` starts at `1` via `game.next_shape_id += 1` in `add_shape`.
- `Game`:
  - `shapes: [dynamic]Shape`
  - `groups: [Control_Group][dynamic]u32` — stores `Shape.id`, **never** array indices.
  - `next_shape_id: u32`
  - `selection_start: rl.Vector2`, `selecting: bool`
  - `last_click_at: f64`, `last_click_shape_index: int`, `has_last_click: bool`
  - `notice_remaining: f32`

## Controls & Gameplay Behavior

- **Spawn**: `S` (Square/Player), `C` (Circle/AI), `T` (Triangle/Player) at cursor. Blocked if `overlaps_any_shape` is true, triggering `"Cannot place shape here"` notice (`NOTICE_DURATION = 2.0s`, fades linearly over final `NOTICE_FADE = 1.2s`).
- **Select (LMB)**:
  - Drag distance `> SELECTION_DRAG_THRESHOLD` (`5.0`, compared squared) -> box selection (`select_shapes`), resets `has_last_click`. While dragging, candidate `.Player` shapes get an `rl.ORANGE` preview outline; selected `.Player` shapes get `rl.GOLD`.
  - Click (`<= 5.0`) -> `select_clicked_shape` picks the topmost (highest index) `.Player` shape via `shape_at`.
  - Double-click on the same shape index within `DOUBLE_CLICK_INTERVAL` (`0.35s`) -> selects all `.Player` shapes of that `Shape_Type` (tracks moving shapes by index).
  - Empty click clears selection unless Shift is held.
  - **Shift** (`LEFT_SHIFT` / `RIGHT_SHIFT`) enables `add_mode` for click, double-click, and box selection without clearing existing selection.
- **Control Groups**:
  - `Ctrl + 1..9` (or numpad `KP_1..KP_9`): `set_control_group` replaces the group with selected `.Player` IDs (empties group if none selected).
  - `1..9` (or numpad): `select_control_group` replaces selection with group members **only if** the group is non-empty and at least one `.Player` member still exists; otherwise leaves current selection and `has_last_click` unchanged.
- **Move (RMB)**:
  - `move_selected_shapes` collects selected `.Player` indices, seeds targets around the click with random jitter (`CLUSTER_JITTER = 4`), runs `CLUSTER_PASSES = 15` pairwise separation passes (`separate_cluster`, minimum distance `(size_a + size_b) / 2 + CLUSTER_GAP`), then shifts all targets so their average equals the click point.
  - `advance_shapes(game, dt)` moves moving `.Player` shapes linearly at `move_speed * dt` and snaps to `target` when `distance <= step`. No in-transit collision/avoidance yet.
- **Delete (`Backspace`)**:
  - `delete_selected_shapes` compacts `game.shapes` in-place preserving survivor order, clears `has_last_click`, and removes deleted IDs from all control groups.

## Geometry & HUD Details

- **Coordinate system**: Y-down screen space.
- **Equilateral triangle** (`triangle_vertices`): side length `size`, centroid at `pos`, `v1` top (`y - 2h/3`), `v2` bottom-left, `v3` bottom-right (counter-clockwise in Y-down space as required by `rl.DrawTriangle`).
- **Overlap semantics**:
  - Squares touching edges (`CheckCollisionRecs`) and touching/collinear polygon edges (`segments_cross`) are **not** overlapping.
  - Circles (`CheckCollisionCircles`) and triangle-circle (`<= radius`) treat boundary contact as overlapping.
  - `triangles_overlap` checks vertices-in-triangle, centroids-in-triangle (for coincident triangles), and strict edge crossings.
- **HUD**:
  - Window is resizable (`rl.SetConfigFlags({.WINDOW_RESIZABLE})`); all HUD layout must query `rl.GetScreenWidth()` / `rl.GetScreenHeight()`, never hardcode `WINDOW_WIDTH` / `WINDOW_HEIGHT`.
  - Top-left: `Selected`, `PreSelected`, counts per `Shape_Type`, `Player`, `Enemy`.
  - Bottom-left: non-empty control group chips laid out by `layout_control_group_chips`, wrapping upward into rows before `reserved_right = notice_x - CONTROL_GROUP_HUD_GAP` so chips never collide with the bottom-center placement notice.

## Frame Update Order (`update`)

Exact per-frame sequence in `update(game, dt)`:
1. Spawn (`S`, `C`, `T`)
2. Delete (`Backspace`)
3. LMB press (`selecting = true`)
4. LMB release (`finish_selection`)
5. Control groups (`Ctrl+1..9` / `1..9`)
6. Move (`RMB`)
7. `advance_shapes(game, dt)`
8. `advance_notice(game, dt)`

Keep this order in mind when adding hotkeys or migrating to the `Command` queue (Milestone 1).

## Known Tech Debt & Performance Notes

- **Non-deterministic RNG**: `move_selected_shapes` and `separate_cluster` currently use global `rand.float32()`. Planned fix in Milestone 1: store `rand.Default_Random_State` in `Game`.
- **Algorithmic hotspots (before Milestone 5 `Spatial_Grid`)**: `overlaps_any_shape` is `O(n)`, `separate_cluster` is `O(k² · CLUSTER_PASSES)`, and `select_control_group` / `dominant_shape_type` scan `O(shapes · group_size)`.
- **HUD allocations**: `draw_control_groups` currently allocates temporary slices per frame with `defer delete(...)`; prefer preallocated/reused buffers or `context.temp_allocator` for new frame-temporary data.

## Critical Invariants & Gotchas

1. **Player-only control invariant**: Every selection, movement, control-group, and deletion path must check `shape.team == .Player`. Even if an `.AI` shape somehow has `selected = true`, commands and deletion must ignore it.
2. **IDs vs. array indices**:
   - Control groups store `Shape.id` (`u32`).
   - Double-click tracking uses `last_click_shape_index` (`int`). Any operation that deletes, compacts, or reorders `game.shapes` **must** set `game.has_last_click = false`.
3. **Memory management**:
   - Always clean up `Game` via `delete_game(&game)` (frees `shapes` and all 9 `groups` arrays).
   - `run` calls `free_all(context.temp_allocator)` once per frame; `fmt.ctprintf` strings are frame-temporary only.
   - Avoid adding per-unit per-tick heap allocations on the simulation hot path (prefer preallocated/reused buffers or `context.temp_allocator`). Note: `draw_control_groups` currently allocates temporary slices per frame with `defer delete(...)`.
4. **Testing without a window (`main_test.odin`)**:
   - Keep simulation, selection, notice, geometry, and HUD layout procedures callable without `rl.InitWindow` (`update` input polling and `draw` are not directly unit-tested).
   - `finish_selection` queries `rl.IsKeyDown` for Shift (returns `false` headless); tests use the `release_selection` helper for non-Shift flows, and call `select_shapes` / `select_clicked_shape` directly with `add_mode = true` for Shift tests.
   - Tests that touch `game.groups` must use `defer delete_game(&game)`.

## Code Map (`package game`)

- **`main.odin`**: `main`, `run`, `update`
- **`types.odin`**: constants, enums, key/label/color tables, `SHAPE_DEFINITIONS`, `Shape`, `Game`, `delete_game`
- **`world.odin`**: `advance_notice`, `show_placement_notice`, `add_shape`, `overlaps_any_shape`, `delete_selected_shapes`, `move_selected_shapes`, `separate_cluster`, `advance_shapes`
- **`selection.odin`**: `finish_selection`, `select_clicked_shape`, `update_control_groups`, `control_group_pressed`, `set_control_group`, `select_control_group`, `remove_ids_from_control_groups`, `remove_ids`, `id_list_contains`, `select_shapes`, `shape_at`, `select_shape`, `select_all_shapes_of_type`, `add_shapes_of_type`, `clear_selection`
- **`geometry.odin`**: `shape_contains_point`, `shapes_overlap`, `shape_intersects_rect`, `triangle_*`, `rect_corners`, `segments_cross`, `cross`, `point_segment_distance`, `square_rect`, `selection_rect`
- **`render.odin`**: `draw`, `dominant_shape_type`, `control_group_entries`, `layout_control_group_chips`, `draw_control_groups`, `draw_control_group_chip`, `draw_shape_icon`, `draw_notice`, `notice_alpha`, `draw_shape`, `draw_shape_outline`

## Workflow & Coding Style

- Follow standard Odin conventions (`odinfmt`, tabs): `Pascal_Snake_Case` for types, `SCREAMING_SNAKE_CASE` for constants and global tables, `snake_case` for procedures and variables.
- Keep simulation loops simple, cache-friendly, and deterministic where practical; avoid speculative abstractions, ECS, or per-unit threading.
- Commit messages follow English Conventional Commits (`feat:`, `fix:`, `refactor:`, `chore:`).
- After changes, run `odin check .` and `odin test .`, and add unit tests in `main_test.odin` alongside behavioral changes.
- Keep `AGENTS.md` and `TECH_PLAN.md` updated whenever file structure, core types, controls, invariants, or milestone progress change.
