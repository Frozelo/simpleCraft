# SimpleCraft Sim — Agent Reference

Internal project documentation for working on **SimpleCraft Sim**, a minimalist RTS prototype written in **Odin** using `vendor:raylib` as a thin window/input/render layer.

## Commands

- **Type-check (strict)**: `odin check . -vet`
- **Run**: `odin run .`
- **Test (debug + memory tracking)**: `odin test .`
- **Test (release)**: `odin test . -o:speed`

Build outputs (`bin/`, `/simpleCraft`, `*.o`, `*.obj`, `*.exe`) are gitignored.

## Repository Layout (`package game`)

All source files live in a single `package game`:
- `main.odin` — entry point, window lifecycle (`rl.SetExitKey(.KEY_NULL)`), menu vs. gameplay input routing, and fixed-step frame loop (`main`, `run`, `collect_input`).
- `types.odin` — constants, enums, lookup tables (`SHAPE_DEFINITIONS`, `TEAM_COLOR`, `PALETTE_TEAM_COLORS`, `CONTROL_GROUP_*`), core structs (`Shape`, `Command`, `Projectile`, `Base`, `Control_Point`, `Tile_Map`, `Pathfinder`, `Spatial_Grid`, `Game_Settings`, `Game`), `init_game`, `game_rng`, and `delete_game`.
- `levels.odin` — 3 wide tactical levels (`72 × 34` tiles = `2304 × 1088` px, bases ~1950–2150 px apart): `LEVEL_DEFINITIONS`, `init_level_map`, `init_twin_bridges_map`, `init_crossroads_map`, `level_control_point_positions`, `spawn_level_scenario`, `next_level_id` (`.Arena`, `.Twin_Bridges`, `.Crossroads`).
- `camera.odin` — RTS `rl.Camera2D` (`make_world_camera`, `screen_to_world`, `world_to_screen`, `clamp_camera_pos`, `focus_camera_on`, `focus_camera_on_player_base`, `focus_camera_on_control_group`, `start_camera_pan`, `apply_camera_pan_drag`, `update_camera_input`) and clickable/draggable bottom-left tactical minimap (`layout_minimap`, `minimap_point_to_world`, `minimap_click_pan`, `draw_minimap`).
- `menu.odin` — screen state transitions (`enter_main_menu`, `start_level`, `open_settings`, `toggle_pause`), settings helpers (`default_settings`, `effective_settings`, `ai_difficulty_params`, `game_speed_multiplier`, `starting_energy_amount`, `team_color`, `cycle_setting`), pure responsive layouts (`layout_main_menu_buttons`, `layout_level_select`, `layout_settings`, `layout_pause_menu`, `layout_match_overlay_buttons`), menu input/clicks, and rendering with live tactical minimap previews (`draw_menu`, `draw_level_preview`).
- `commands.odin` — flat-buffer command queue (`enqueue_command`, `enqueue_selected_command`, `enqueue_base_command`, `process_commands`) enforcing `shape.team == cmd.team` for unit commands (`Move`, `Stop`, `Attack_Move`, `Attack_Target`, `Attack_Base`, `Attack_Tower`) and team ownership for base/structure commands (`Train_Unit`, `Set_Rally`, `Build_Tower`).
- `combat.odin` — `O(1)` ID-based target lookup (`rebuild_shape_id_index`, `invalidate_shape_id_index`, `find_shape_index_by_id`, `enemy_at`), `Spatial_Grid`-accelerated aggro lookup (`find_nearest_enemy_in_range`), target/chase/A\* repath state machine (`update_combat_targets`), unit/Tower/Base melee/ranged attacks (`apply_damage`, `update_attacks`), projectile flight/compaction (`advance_projectiles`), and unified death compaction (`remove_dead_shapes`).
- `strategy.odin` — Bases (`init_base`, `base_rect`, `base_is_alive`, `base_contains_point`, `apply_base_damage`, `in_attack_range_of_base`, `update_bases`, `queue_unit_training`, `find_spawn_pos_around_base`, `spawn_unit_unchecked`), Defense Towers (`point_in_team_half`, `team_half_divider_segment`, `validate_tower_placement`, `build_tower`, `apply_tower_damage`, `update_towers`, `remove_dead_towers`), Control Points (`update_control_points`, `count_owned_points`), and economy (`team_income_rate`, `update_economy`).
- `map.odin` — tile grid (`init_tile_map`, `delete_tile_map`, `tile_map_active`, `tile_is_blocked`, `world_to_tile`, `tile_to_world_center`, `shape_overlaps_blocked_tiles`, `push_point_out_of_blocked_tiles`, `init_arena_map`).
- `pathfinding.odin` — zero-alloc stamp-based 8-way A\* with corner-cutting prevention, blocked-goal snapping, LOS waypoint smoothing (`find_path`, `has_line_of_sight`, `assign_unit_path`, `delete_pathfinder`).
- `spatial.odin` — uniform `Spatial_Grid` rebuilt in `O(n)` per tick using preallocated prefix-sum arrays (`rebuild_spatial_grid`, `invalidate_spatial_grid`, `spatial_grid_active`, `spatial_cell_range`, `spatial_query_indices`, `delete_spatial_grid`).
- `match.odin` — match lifecycle (`reset_match`, `spawn_strategy_scenario`, `toggle_game_mode`, `check_match_state`) and click markers (`add_click_marker`, `advance_click_markers`).
- `ai.odin` — strategic AI (`update_ai`) issuing `Train_Unit` and `Attack_Move` commands every `AI_THINK_INTERVAL` (`0.25s`) to contest control points and push Player Base.
- `world.odin` — fixed-step driver (`advance_frame`, `step_simulation`), shape CRUD (`make_shape`, `add_shape`, `add_shape_for_team`, `overlaps_any_shape`, `delete_selected_shapes`), movement/waypoint following & `Spatial_Grid` separation (`move_selected_shapes`, `issue_move_to_indices`, `separate_cluster`, `advance_shapes`, `apply_separation`), and placement notice timers.
- `selection.odin` — click/double-click/box/Shift selection, Base selection (`select_player_base`), StarCraft-style bottom selected-units panel (`layout_selection_panel`, `selection_panel_click`, `select_shape_by_id`, `deselect_shape_by_id`, `filter_selection_to_type`), clickable HQ production panel (`layout_production_panel`, `production_panel_click`), and control groups `1`–`9`.
- `geometry.odin` — point/overlap/rect collision checks, triangle centroid/vertex math, segment crossing, and `selection_rect`.
- `render.odin` — raylib rendering (`draw`, `draw_tile_map`, `draw_control_points`, `draw_bases`, `draw_shape*`, `draw_hp_bar`, `draw_projectiles`, `draw_click_markers`, `draw_attack_cursor`, `draw_strategy_hud`, `draw_mode_hud`, `draw_control_groups*`, `draw_selection_panel`, `draw_notice`, `draw_match_overlay`).
- `visuals.odin` — procedural tactical dummy-object rendering (`unit_display_name`, `draw_tactical_unit`, `draw_tactical_unit_icon`, `draw_tactical_selection_ring`, `draw_tactical_base`, `draw_tactical_control_point`, `draw_tactical_wall_tile`, `draw_tactical_projectile`) for Striker Bots (`.Square`), Heavy Tanks (`.Circle`), Ranger Drones (`.Triangle`), Citadel HQ, Capture Beacons, and 2.5D beveled bunker walls.
- `main_test.odin` — 75 unit & integration tests covering all subsystems, all 3 wide levels (walkability & A\* connectivity), camera/minimap & pan mode math, defense towers (half-map placement, radius targeting, destruction), `O(1)` shape ID index consistency, settings & key rebinding, menu navigation, clickable HQ production cards, building control-group bindings, visual facing/flash state, a 200-unit stress benchmark, and a 600-tick full match test.
- `README.md` — design philosophy, architectural target, performance principles, and phased RTS roadmap.
- `TECH_PLAN.md` — iterative technical plan for Playable Prototype v1.0 (Milestones 0–5 complete; Milestone 6 post-v1.0 backlog).

> Stay in a single `package game` until growth genuinely justifies subpackages (`src/sim`, `src/input`, `src/render`).

## Architecture & Current State

**Architecture**:
`Input / AI -> Command Queue -> Fixed-Step Simulation (60 Hz) -> World State -> Read-Only Renderer`

- Fixed timestep: `SIM_TICK_RATE :: 60`, `FIXED_DT = 1/60`, `advance_frame` accumulator clamped to `MAX_FRAME_DT = 0.1` and `MAX_TICKS_PER_FRAME = 5`.
- Deterministic per-`Game` RNG (`rand.Default_Random_State` via `init_game` / `game_rng`).
- Hot-path efficiency: flat `command_unit_ids`, preallocated `separation_pushes`, inline fixed-size `[MAX_PATH_WAYPOINTS]rl.Vector2` on `Shape`, stamp-reset `Pathfinder`, and `O(n)` `Spatial_Grid` (200 units fight at `< 1 ms/tick`).
- **Completed (Prototype v1.0 + Menu, Levels, Wide Maps/Camera & Tactical Visuals)**: Main Menu (over panoramic overview camera), Pause Menu (`ESC`), Level Select with tactical minimap previews for 3 wide levels (`2304 × 1088` px: `.Arena`, `.Twin_Bridges`, `.Crossroads`), RTS `rl.Camera2D` (Arrow/MMB pan, Mouse Wheel zoom, `Space`/`Home` jump to HQ, double-tap `1`–`9` jump to group/HQ, clickable/draggable bottom-left minimap with RMB/Attack-Move commands), Settings menu (AI Difficulty, Game Speed, Starting Energy, Unit HP Bars, Team Color Palette, Unit Visuals `Tactical`/`Classic`, Tactical Grid, Perf HUD), procedural tactical dummy visuals, full Match mode, click/double-click/box/Shift selection, `1`–`9` control groups (units + HQ building), clickable HQ production cards, melee & ranged combat.
- **Post-v1.0 backlog (Milestone 6)**: Fog of War, decoupling simulation types from `vendor:raylib` (`[2]f32`), command-stream replays.

## Data Model (`types.odin`)

### Enums & Definitions
- `Shape_Type :: enum u16 { Square, Circle, Triangle }` (enum order controls HUD counter order and `dominant_shape_type` tie-breaking).
- `Team :: enum u8 { Player, AI }` — `TEAM_COLOR`: `.Player -> rl.GREEN`, `.AI -> rl.BLUE`.
- `Shape_Geometry :: enum u8 { Square, Circle, Triangle }` — updating geometry requires all 6 switches: `draw_shape`, `draw_shape_icon`, `draw_shape_outline`, `shape_contains_point`, `shapes_overlap`, `shape_intersects_rect`.
- `SHAPE_DEFINITIONS`:
  - `.Square`: size `20`, speed `200`, HP `100`, dmg `15`, range `28` (melee), aggro `140`, cd `0.8s`, cost `50`, build `2.5s`, Sandbox `F2`
  - `.Circle`: size `20`, speed `120`, HP `150`, dmg `18`, range `28` (melee), aggro `140`, cd `1.1s`, cost `80`, build `4.0s`, Sandbox `F3`
  - `.Triangle`: size `25`, speed `150`, HP `60`, dmg `12`, range `160` (ranged, proj `420`), aggro `190`, cd `1.0s`, cost `70`, build `3.5s`, Sandbox `F4`
- `Base`: `{ active, team, pos, hp, max_hp, rally_point, queue, build_timer, selected, hit_flash }` (`BASE_SIZE = 64`, `BASE_MAX_HP = 800`, `MAX_BUILD_QUEUE = 5`).
- `Tower`: `{ id, team, pos, hp, max_hp, attack_timer, facing, hit_flash, attack_flash }` (`TOWER_SIZE = 36`, `TOWER_MAX_HP = 280`, `TOWER_COST = 100`, `TOWER_ATTACK_RANGE = 240`, `TOWER_ATTACK_DAMAGE = 16`, `TOWER_ATTACK_COOLDOWN = 0.75s`, `MAX_TOWERS_PER_TEAM = 6`; restricted to team's half via `point_in_team_half`).
- `Control_Point`: `{ pos, radius, owner, progress }` (`progress` in `[-1, +1]`; `-1 = AI`, `0 = Neutral`, `+1 = Player`; `CAPTURE_RATE = 0.25/s`).
- `Shape`: `pos` is center/centroid; `id` starts at `1`; `hp` initialized to `max_hp` by `make_shape`; `facing` (radians, updated on movement & target tracking) and `attack_flash` (muzzle/strike animation timer); `target_kind` (`.None`, `.Unit`, `.Base`) + `target_id` (`u32`, never index); inline `path: [MAX_PATH_WAYPOINTS]rl.Vector2` (`path_len`, `path_index`, `repath_timer`).

## Controls & Gameplay Behavior

- **Menus & Levels**: Starts in `.Main_Menu` (`enter_main_menu` in `main`) over the selected level preview. `ESC` cancels attack targeting if active, otherwise toggles `.Pause` (freezes simulation) or returns from `.Settings`/`.Level_Select`. `R` restarts the active level; `F1` toggles `.Match` <-> `.Sandbox`. Three playable levels: `Three-Lane Arena` (3 points), `Twin Bridges` (2 bridge chokes, 4 points), `Crossroads Fortress` (diagonal bases, 4-gate central keep, 3 points).
- **Settings** (`Game_Settings` via `effective_settings`): AI Difficulty (`Easy`/`Normal`/`Hard`), Game Speed (`0.75x`/`1.0x`/`1.5x`/`2.0x`), Starting Energy (`80`/`120`/`220`), Unit HP Bars (`Damaged/Sel`/`Always`/`Selected Only`), Team Color Palette (`Classic`/`High Contrast`/`Amber-Violet`), Unit Visuals (`Tactical Units`/`Classic Shapes`), Pan Camera (`Pan_Binding`, default `L-Alt + LMB`, rebindable to any keyboard key or mouse button `MMB`/`RMB`/`Mouse 4`/`Mouse 5`/`Fwd`/`Back`), Tactical Grid (`Off`/`On`), Perf HUD (`On`/`Off`).
- **Sandbox (`.Sandbox` only)**: `F2` (Square/Player), `F3` (Circle/AI), `F4` (Triangle/Player) at cursor (blocked on unit or wall overlap), `Backspace` deletes selected `.Player` shapes.
- **Camera & Minimap**: `Arrow keys`, `MMB drag`, or bound `Pan Camera` (`Key + LMB drag`, direct mouse-button drag for `MMB`/`Mouse 4`/`Mouse 5`, or click-vs-drag `RMB` when bound to `RMB`) to pan; `Mouse Wheel` to zoom (`0.55x`–`1.5x`); `Home` (and `Space` unless bound as Pan Key) centers on Player HQ; double-tap `1`–`9` centers on that control group or bound HQ. Bottom-left minimap supports `LMB` click/drag to jump camera, `RMB` to issue `Move`/`Set_Rally`, and `A` + `LMB` for `Attack_Move`.
- **Selection**: LMB click (topmost `.Player` shape or Player Base), double-click (all `.Player` of same `Shape_Type`), drag (`> 5px` box select), Shift-additive, `1`–`9` / `Ctrl+1`–`9` control groups (works for both player units and Player HQ building, displaying an HQ chip with gold highlight when selected), `B` selects Player Base. Bottom-center selected-units panel displays up to `8×3` (24) cards grouped by `(shape_type, id)` with HP status color & HP bar: `LMB` switches to that unit, `Shift+LMB` removes it from selection, `Ctrl+LMB` filters selection to that type.
- **Base Production & Defense Towers**: When Player Base is selected, `Q` Striker/Square (`50`), `W` Ranger/Triangle (`70`), `E` Tank/Circle (`80`), and `T` Defense Tower (`100`) — via hotkeys or clicking the unit/tower keycap cards in the bottom-right HQ Production panel (`T` also toggles tower build mode anytime). `RMB` sets rally point when HQ is selected, or cancels tower placement mode. Towers can only be built on your half of the map (Voronoi half-plane closer to your HQ, highlighted by the territory divider line during placement; `Shift+LMB` places multiple).
- **Unit Commands**: `RMB` on enemy/enemy Tower/enemy Base -> `Attack_Target`/`Attack_Tower`/`Attack_Base`; `RMB` on ground -> `Move`; `A` + `LMB` -> `Attack_Move` (or `Attack_Target`/`Attack_Tower`/`Attack_Base`); `S` -> `Stop`; `Esc` cancels tower placement or targeting.

## Frame & Tick Order (`run`)

1. **Menu vs. Gameplay input** (once per rendered frame): when `game.screen != .Playing`, `handle_menu_input(game)` runs and `advance_frame` is skipped (simulation frozen); otherwise `collect_input(game)` handles `F1`, `R`, match-end overlay clicks/`ESC`, Sandbox spawn/delete, `Esc` (cancel targeting / pause), `B`, Base `Q/W/E`, `S`, `A`, `LMB` press/release, control groups, `RMB`.
2. **`advance_frame(game, rl.GetFrameTime())`** (only when `game.screen == .Playing`, scaled by `game_speed_multiplier`) steps **`step_simulation(game, FIXED_DT)`**:
   - Frozen in `.Match` when `match_state != .Playing` (only notice & click markers tick).
   - `update_control_points` -> `update_economy` -> `update_bases` -> `update_ai` -> `process_commands` -> `rebuild_spatial_grid` -> `update_combat_targets` -> `advance_shapes` -> `rebuild_spatial_grid` -> `apply_separation` (unit-unit via `Spatial_Grid`, Base & Tower footprints, blocked tiles) -> `update_attacks` -> `update_towers` -> `advance_projectiles` -> `remove_dead_shapes` -> `remove_dead_towers` -> `check_match_state` -> `advance_notice` -> `advance_click_markers` -> `game.tick += 1`.

## Critical Invariants & Gotchas

1. **Team isolation**: All player input checks `shape.team == .Player`; `process_commands` enforces `shape.team == cmd.team`.
2. **IDs vs. array indices**: Control groups, `Command` buffers, `Shape.target_id`, and `Projectile.target_id` store `Shape.id` (`u32`), never array indices. Any compaction (`delete_selected_shapes`, `remove_dead_shapes` when units die) **must** set `game.has_last_click = false` and call `invalidate_spatial_grid(&game.spatial_grid)`.
3. **Spatial Grid & ID Index freshness**: Every mutation to `game.shapes` (`add_shape_for_team`, `spawn_unit_unchecked`, `delete_selected_shapes`, `remove_dead_shapes`, `reset_match`) must call `invalidate_spatial_grid` and `invalidate_shape_id_index` so neither cache ever serves stale entries.
4. **Memory management**:
   - Always free `Game` via `delete_game(&game)` (frees `shapes`, `towers`, `projectiles`, `click_markers`, `bases[t].queue`, `control_points`, `tile_map`, `pathfinder`, `spatial_grid`, `shape_index_by_id`, all 9 `groups`, `commands`, `command_unit_ids`, `separation_pushes`).
   - `Shape.path` is a fixed inline array (zero per-unit heap allocations, leak-free on compaction).
   - `run` calls `free_all(context.temp_allocator)` once per frame; `fmt.ctprintf` strings are frame-temporary only.
5. **Determinism & Testing**:
   - Always pass `game_rng(game)` to `rand.float32`, never use global `rand`.
   - Zero-initialized `Game{}` defaults to `screen == .Playing`, `.Sandbox`, `.Arena`, `bases[t].active = false`, inactive `tile_map`, and `effective_settings` returning default `.Normal`/`1.0x`/`120`/`Classic` so isolated unit tests run without unsolicited AI, bases, walls, menus, or Victory/Defeat freeze.
   - Tests running `step_simulation` must create shapes with `hp > 0` (`make_shape`) and clean up via `defer delete_game(&game)`.
   - Window is resizable (`.WINDOW_RESIZABLE`): HUD always queries `rl.GetScreenWidth()` / `rl.GetScreenHeight()`.

## Workflow & Coding Style

- Standard Odin conventions (`odinfmt`, tabs): `Pascal_Snake_Case` types, `SCREAMING_SNAKE_CASE` constants/tables, `snake_case` procs/vars.
- Keep hot loops cache-friendly and allocation-free; avoid premature ECS or per-unit threads.
- English Conventional Commits (`feat:`, `fix:`, `refactor:`, `test:`, `docs:`, `chore:`).
- Always verify with `odin check . -vet` and `odin test .` after changes; keep `AGENTS.md` and `TECH_PLAN.md` synchronized.
