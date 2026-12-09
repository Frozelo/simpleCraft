# SimpleCraft Sim — Agent Reference

Internal project documentation for working on **SimpleCraft Sim**, a minimalist RTS simulation sandbox written in **Odin** using `vendor:raylib` as a thin window/input/render layer.

## Commands

- **Type-check**: `odin check .`
- **Run**: `odin run .`
- **Test**: `odin test .`

Build outputs (`bin/`, `/simpleCraft`, `*.o`, `*.obj`, `*.exe`) are gitignored.

## Repository Layout

All source files live in a single `package game`:
- `main.odin` — entry point, window lifecycle, input collection, and fixed-step frame loop (`main`, `run`, `collect_input`).
- `types.odin` — constants, enums, lookup tables (`SHAPE_DEFINITIONS`, `TEAM_COLOR`, `CONTROL_GROUP_*`), core structs (`Shape`, `Command`, `Projectile`, `Game`, HUD chip structs), `init_game`, `game_rng`, and `delete_game`.
- `commands.odin` — flat-buffer command queue (`enqueue_command`, `enqueue_selected_command`, `process_commands`) enforcing `shape.team == cmd.team` for `Move`, `Stop`, `Attack_Move`, and `Attack_Target`.
- `combat.odin` — ID-based target lookup (`find_shape_index_by_id`, `enemy_at`), aggro/chase/attack-move state machine (`update_combat_targets`), melee & ranged attacks (`apply_damage`, `update_attacks`), projectile flight/compaction (`advance_projectiles`), and unified death compaction (`remove_dead_shapes`).
- `world.odin` — fixed-step driver (`advance_frame`, `step_simulation`), shape spawning/overlap checks/deletion (`make_shape`, `add_shape`, `add_shape_for_team`, `overlaps_any_shape`, `delete_selected_shapes`), movement, cluster & runtime separation (`move_selected_shapes`, `issue_move_to_indices`, `separate_cluster`, `advance_shapes`, `apply_separation`), and placement notice timers (`advance_notice`, `show_placement_notice`).
- `selection.odin` — click/double-click/box selection (`finish_selection`, `select_clicked_shape`, `select_shapes`, `shape_at`, `select_*`, `clear_selection`, `has_selected_player_units`) and control groups (`update_control_groups`, `set_control_group`, `select_control_group`, `remove_ids*`, `id_list_contains`).
- `geometry.odin` — point/overlap/rect collision checks, triangle centroid/vertex math, segment crossing, and `selection_rect`.
- `render.odin` — raylib rendering (`draw`, `draw_shape`, `draw_shape_outline`, `draw_hp_bar`, `draw_projectiles`, `draw_attack_cursor`), HUD stats, control group chips (`dominant_shape_type`, `control_group_entries`, `layout_control_group_chips`, `draw_control_groups*`, `draw_shape_icon`), and placement notice (`draw_notice`, `notice_alpha`).
- `main_test.odin` — unit tests (`@(test)` in `package game`) covering placement, overlap/geometry, selection, Shift-additive selection, double-click tracking, control groups, HUD chip layout, fixed timestep, deterministic RNG, command queue & team isolation, movement, runtime separation, combat/projectiles/Attack-Move/death cleanup, and deletion/compaction.
- `README.md` — design philosophy, architectural target, performance principles, and phased RTS roadmap.
- `TECH_PLAN.md` — active iterative technical plan for Playable Prototype v1.0 (Milestones 0–6, structs, invariants, test checklists, and review DoD).

> Stay in a single `package game` until growth genuinely justifies subpackages (`src/sim`, `src/input`, `src/render`).

## Architecture & Current State vs. Roadmap

**Target architecture** (`README.md`):
`Input -> Commands -> Fixed-Step Simulation -> World State -> Renderer` (simulation as source of truth, renderer read-only, no premature ECS or per-unit threads).

**Current implementation**:
- Single `Game` struct stepped via fixed timestep (`SIM_TICK_RATE :: 60`, `FIXED_DT = 1/60`, `advance_frame` accumulator clamped to `MAX_FRAME_DT = 0.1` and `MAX_TICKS_PER_FRAME = 5`).
- Flat-buffer `Command` queue (`commands` + `command_unit_ids`) separates input/AI intent from simulation execution (`Move`, `Stop`, `Attack_Move`, `Attack_Target`).
- Deterministic per-`Game` RNG (`rand.Default_Random_State` via `init_game` / `game_rng`).
- Simulation and tests still use `rl.Vector2`, `rl.Rectangle`, `rl.Color`, `rl.KeyboardKey`, and `rl.CheckCollision*` / `rl.Vector2Distance` directly; avoid expanding raylib coupling into new pure logic where plain `[2]f32` or pure math works cleanly.
- **Implemented**: window/fixed-step loop, 3 unit/shape roles, 2 teams (`Player`, `AI`), non-overlapping placement with fading notice, click/double-click/box selection, Shift-additive selection, `1`–`9` control groups with wrapping HUD chips & dominant-type icons, `Command` queue (`Move`, `Stop`, `Attack_Move`, `Attack_Target`), group movement with destination cluster separation + runtime unit separation, melee & ranged combat with HP bars/projectiles/hit-flash/auto-aggro, deletion/death compaction with group ID cleanup.
- **Upcoming roadmap items**: skirmish mode, Sandbox toggle & basic AI (Milestone 3), bases/control points/production (Milestone 4), tile map + A* + `Spatial_Grid` (Milestone 5).

## Data Model (`types.odin`)

### Enums & Definitions
- `Shape_Type :: enum u16 { Square, Circle, Triangle }`
  - Enum order controls HUD counter row order and tie-breaking in `dominant_shape_type` (earlier enum value wins).
- `Team :: enum u8 { Player, AI }` — `TEAM_COLOR` maps `.Player -> rl.GREEN`, `.AI -> rl.BLUE`.
- `Shape_Geometry :: enum u8 { Square, Circle, Triangle }`
- `Control_Group :: enum u8 { One .. Nine }` — mapped via `CONTROL_GROUP_KEYS`, `CONTROL_GROUP_NUMPAD_KEYS`, and `CONTROL_GROUP_LABEL`.
- `SHAPE_DEFINITIONS: [Shape_Type]Shape_Definition`:
  - `.Square`: `"Squares"`, size `20`, speed `200`, HP `100`, dmg `15`, range `28` (melee), aggro `140`, cd `0.8s`, team `.Player`, key `S`
  - `.Circle`: `"Circles"`, size `20`, speed `120`, HP `150`, dmg `18`, range `28` (melee), aggro `140`, cd `1.1s`, team `.AI`, key `C`
  - `.Triangle`: `"Triangles"`, size `25`, speed `150`, HP `60`, dmg `12`, range `160` (ranged, proj speed `420`), aggro `190`, cd `1.0s`, team `.Player`, key `T`

When adding a new `Shape_Type`, add an entry to `SHAPE_DEFINITIONS`. If introducing a new `Shape_Geometry`, update all 6 geometry switches: `draw_shape`, `draw_shape_icon`, `draw_shape_outline`, `shape_contains_point`, `shapes_overlap`, and `shape_intersects_rect`.

### Core Structs
- `Shape`: `{ id: u32, shape_type, team, pos, target, selected, is_moving, hp, attack_timer, order, order_target, target_id, hit_flash }`.
  - `pos` is always the shape's **center** (centroid for triangles).
  - `id` starts at `1` via `game.next_shape_id += 1` in `add_shape_for_team`.
  - `hp` is initialized to `SHAPE_DEFINITIONS[shape_type].max_hp` by `make_shape`; shapes with `hp <= 0` are removed by `remove_dead_shapes` each tick.
- `Projectile`: `{ team, pos, target_id, last_target_pos, speed, damage, alive }` — tracks target by `Shape.id`, falling back to `last_target_pos` if the target dies mid-flight.
- `Game`:
  - `shapes: [dynamic]Shape`, `projectiles: [dynamic]Projectile`
  - `groups: [Control_Group][dynamic]u32` — stores `Shape.id`, **never** array indices.
  - `next_shape_id: u32`, `tick: u64`, `sim_accumulator: f32`
  - `rng: rand.Default_Random_State`, `rng_initialized: bool` (use `game_rng(game)` — never call global `rand.float32()` without a generator).
  - `commands: [dynamic]Command`, `command_unit_ids: [dynamic]u32` — flat command buffer cleared at the end of `process_commands`.
  - `separation_pushes: [dynamic]rl.Vector2` — reusable scratch buffer for `apply_separation`.
  - `selection_start: rl.Vector2`, `selecting: bool`, `attack_move_targeting: bool`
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
- **Move & Combat (`RMB`, `A` + `LMB`, `Esc`)**:
  - `RMB` on an enemy enqueues `.Attack_Target`; `RMB` on ground enqueues `.Move` (ignores enemies until arrival, then transitions to `.Idle`).
  - `A` (with selected player units) enters `attack_move_targeting` (red crosshair); `LMB` enqueues `.Attack_Move` (or `.Attack_Target` on enemy), `RMB` or `Esc` cancels.
  - `process_commands` resolves matching `shape.team == cmd.team` indices; `.Move` and `.Attack_Move` use `issue_move_to_indices` (cluster separation `CLUSTER_JITTER = 4`, `CLUSTER_PASSES = 15`, `CLUSTER_GAP = 2`).
  - `advance_shapes(game, dt)` moves any shape with `is_moving == true` linearly at `move_speed * dt` and snaps to `target` when `distance <= max(step, ARRIVAL_EPSILON)`.
  - `apply_separation(game, dt)` softly pushes overlapping units apart up to `SEPARATION_STRENGTH * dt` (`SEPARATION_GAP = 2.0`), handling coincident centers deterministically via `game_rng`.
  - `update_combat_targets` handles auto-aggro (`.Idle` / `.Attack_Move`), chase (`.Attack_Target`), and resuming `.Attack_Move` after killing enemies. `update_attacks` / `advance_projectiles` handle melee hits and ranged projectiles; `remove_dead_shapes` compacts dead units (`hp <= 0`), resets `has_last_click`, and cleans control groups.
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

## Frame & Tick Order (`run`)

1. **`collect_input(game)`** (once per rendered frame):
   - Spawn (`S`, `C`, `T`)
   - Delete (`Backspace`)
   - Attack-Move targeting (`A` / `Esc`)
   - LMB press (confirm `Attack_Move`/`Attack_Target` if targeting, else `selecting = true`)
   - LMB release (`finish_selection`)
   - Control groups (`Ctrl+1..9` / `1..9`)
   - RMB (`Attack_Target` on enemy, else `Move`)
2. **`advance_frame(game, rl.GetFrameTime())`** steps **`step_simulation(game, FIXED_DT)`**:
   - `process_commands(game)`
   - `update_combat_targets(game)`
   - `advance_shapes(game, dt)`
   - `apply_separation(game, dt)`
   - `update_attacks(game, dt)`
   - `advance_projectiles(game, dt)`
   - `remove_dead_shapes(game)`
   - `advance_notice(game, dt)`
   - `game.tick += 1`

## Known Tech Debt & Performance Notes

- **Algorithmic hotspots (before Milestone 5 `Spatial_Grid`)**: `overlaps_any_shape` is `O(n)`, `apply_separation` is `O(n²)`, `separate_cluster` is `O(k² · CLUSTER_PASSES)`, and `select_control_group` / `dominant_shape_type` / `process_commands` scan `O(shapes · ids)`.
- **HUD allocations**: `draw_control_groups` currently allocates temporary slices per frame with `defer delete(...)`; prefer preallocated/reused buffers or `context.temp_allocator` for new frame-temporary data.

## Critical Invariants & Gotchas

1. **Team isolation invariant**:
   - All player input paths (selection, control groups, deletion, `enqueue_selected_command`) must check `shape.team == .Player`.
   - `process_commands` enforces `shape.team == cmd.team`, so `.Player` commands never affect `.AI` units and `.AI` commands never affect `.Player` units.
   - `advance_shapes` moves any unit with `is_moving == true` (so `.AI` commands can move `.AI` units while player input can never set `is_moving` on `.AI`).
2. **IDs vs. array indices**:
   - Control groups, `Command` buffers, `Shape.target_id`, and `Projectile.target_id` store `Shape.id` (`u32`) — never array indices.
   - Double-click tracking uses `last_click_shape_index` (`int`). Any operation that deletes, compacts, or reorders `game.shapes` (`delete_selected_shapes`, `remove_dead_shapes` when units die) **must** set `game.has_last_click = false`.
3. **Memory management**:
   - Always clean up `Game` via `delete_game(&game)` (frees `shapes`, `projectiles`, all 9 `groups`, `commands`, `command_unit_ids`, and `separation_pushes`).
   - `run` calls `free_all(context.temp_allocator)` once per frame; `fmt.ctprintf` strings are frame-temporary only.
   - Avoid adding per-unit per-tick heap allocations on the simulation hot path (prefer preallocated/reused buffers on `Game` or `context.temp_allocator`).
4. **Determinism**:
   - Never call global `rand.float32()` in simulation code; always pass `game_rng(game)`.
5. **Testing without a window (`main_test.odin`)**:
   - Keep simulation, combat, selection, command, notice, geometry, and HUD layout procedures callable without `rl.InitWindow` (`collect_input` and `draw` are not directly unit-tested).
   - `finish_selection` queries `rl.IsKeyDown` for Shift (returns `false` headless); tests use the `release_selection` helper for non-Shift flows, and call `select_shapes` / `select_clicked_shape` directly with `add_mode = true` for Shift tests.
   - Tests that run `step_simulation` or `advance_frame` must initialize shapes with `hp > 0` (use `make_shape`) so `remove_dead_shapes` does not cull them on tick 1, and must use `defer delete_game(&game)`.

## Code Map (`package game`)

- **`main.odin`**: `main`, `run`, `collect_input`
- **`types.odin`**: constants, enums, key/label/color tables, `SHAPE_DEFINITIONS`, `Shape`, `Command`, `Projectile`, `Game`, `init_game`, `game_rng`, `delete_game`
- **`commands.odin`**: `enqueue_command`, `enqueue_selected_command`, `process_commands`
- **`combat.odin`**: `find_shape_index_by_id`, `enemy_at`, `in_attack_range`, `find_nearest_enemy_in_range`, `update_combat_targets`, `apply_damage`, `update_attacks`, `advance_projectiles`, `remove_dead_shapes`
- **`world.odin`**: `advance_frame`, `step_simulation`, `advance_notice`, `show_placement_notice`, `make_shape`, `add_shape`, `add_shape_for_team`, `overlaps_any_shape`, `delete_selected_shapes`, `move_selected_shapes`, `issue_move_to_indices`, `separate_cluster`, `advance_shapes`, `apply_separation`
- **`selection.odin`**: `finish_selection`, `select_clicked_shape`, `update_control_groups`, `control_group_pressed`, `set_control_group`, `select_control_group`, `remove_ids_from_control_groups`, `remove_ids`, `id_list_contains`, `select_shapes`, `shape_at`, `select_shape`, `select_all_shapes_of_type`, `add_shapes_of_type`, `clear_selection`, `has_selected_player_units`
- **`geometry.odin`**: `shape_contains_point`, `shapes_overlap`, `shape_intersects_rect`, `triangle_*`, `rect_corners`, `segments_cross`, `cross`, `point_segment_distance`, `square_rect`, `selection_rect`
- **`render.odin`**: `draw`, `dominant_shape_type`, `control_group_entries`, `layout_control_group_chips`, `draw_control_groups`, `draw_control_group_chip`, `draw_shape_icon`, `draw_notice`, `notice_alpha`, `draw_shape`, `draw_shape_outline`, `draw_hp_bar`, `draw_projectiles`, `draw_attack_cursor`

## Workflow & Coding Style

- Follow standard Odin conventions (`odinfmt`, tabs): `Pascal_Snake_Case` for types, `SCREAMING_SNAKE_CASE` for constants and global tables, `snake_case` for procedures and variables.
- Keep simulation loops simple, cache-friendly, and deterministic where practical; avoid speculative abstractions, ECS, or per-unit threading.
- Commit messages follow English Conventional Commits (`feat:`, `fix:`, `refactor:`, `chore:`).
- After changes, run `odin check .` and `odin test .`, and add unit tests in `main_test.odin` alongside behavioral changes.
- Keep `AGENTS.md` and `TECH_PLAN.md` updated whenever file structure, core types, controls, invariants, or milestone progress change.
