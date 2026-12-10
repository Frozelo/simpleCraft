package game

import "core:log"
import rl "vendor:raylib"

main :: proc() {
	game: Game
	enter_main_menu(&game)
	defer delete_game(&game)
	run(&game)
}

run :: proc(game: ^Game) {
	context.logger = log.create_console_logger()
	defer log.destroy_console_logger(context.logger)

	rl.SetConfigFlags({.WINDOW_RESIZABLE})
	rl.InitWindow(WINDOW_WIDTH, WINDOW_HEIGHT, WINDOW_TITLE)
	defer rl.CloseWindow()

	rl.SetExitKey(.KEY_NULL)
	rl.SetTargetFPS(TARGET_FPS)

	for !rl.WindowShouldClose() && !game.should_quit {
		frame_dt := rl.GetFrameTime()
		if game.screen != .Playing {
			rl.SetMouseCursor(.DEFAULT)
			handle_menu_input(game)
		} else {
			update_camera_input(game, frame_dt)
			collect_input(game)
			advance_frame(game, frame_dt)
		}

		rl.BeginDrawing()
		bg := rl.Color{10, 12, 17, 255} if effective_settings(game).visual_style == .Tactical else rl.BLACK
		rl.ClearBackground(bg)
		draw(game)
		rl.EndDrawing()

		free_all(context.temp_allocator)
	}
}

collect_input :: proc(game: ^Game) {
	screen_w := rl.GetScreenWidth()
	screen_h := rl.GetScreenHeight()
	mouse := rl.GetMousePosition()
	world_mouse := screen_to_world(game, mouse, screen_w, screen_h)

	if rl.IsKeyPressed(.F1) {
		toggle_game_mode(game)
	}
	if rl.IsKeyPressed(.R) {
		reset_match(game)
		return
	}
	if game.mode == .Match && game.match_state != .Playing {
		if rl.IsKeyPressed(.ESCAPE) {
			enter_main_menu(game)
			return
		}
		if rl.IsMouseButtonPressed(.LEFT) {
			handle_menu_click(game, mouse, screen_w, screen_h)
		}
		return
	}

	if game.mode == .Sandbox {
		for shape_type in Shape_Type {
			definition := SHAPE_DEFINITIONS[shape_type]
			if definition.spawn_key != .KEY_NULL && rl.IsKeyPressed(definition.spawn_key) {
				add_shape(game, shape_type, world_mouse)
			}
		}

		if rl.IsKeyPressed(.BACKSPACE) {
			delete_selected_shapes(game)
		}
	}

	if rl.IsKeyPressed(.ESCAPE) {
		if game.build_tower_mode {
			game.build_tower_mode = false
		} else if game.attack_move_targeting {
			game.attack_move_targeting = false
		} else {
			toggle_pause(game)
			return
		}
	}
	if rl.IsKeyPressed(.T) && (!has_active_bases(game) || base_is_alive(game.bases[.Player])) {
		game.attack_move_targeting = false
		game.build_tower_mode = !game.build_tower_mode
	}
	if rl.IsKeyPressed(.B) && base_is_alive(game.bases[.Player]) {
		select_player_base(game)
	}
	if game.bases[.Player].selected && base_is_alive(game.bases[.Player]) {
		if rl.IsKeyPressed(.Q) {
			enqueue_base_command(game, .Player, .Train_Unit, shape_type = .Square)
		}
		if rl.IsKeyPressed(.W) {
			enqueue_base_command(game, .Player, .Train_Unit, shape_type = .Triangle)
		}
		if rl.IsKeyPressed(.E) {
			enqueue_base_command(game, .Player, .Train_Unit, shape_type = .Circle)
		}
	}
	if rl.IsKeyPressed(.S) && has_selected_player_units(game) {
		game.attack_move_targeting = false
		enqueue_selected_command(game, .Stop)
	}
	if rl.IsKeyPressed(.A) && has_selected_player_units(game) {
		game.build_tower_mode = false
		game.attack_move_targeting = true
	}

	minimap := layout_minimap(game, screen_w, screen_h)
	if game.minimap_dragging {
		if rl.IsMouseButtonDown(.LEFT) && minimap.visible {
			focus_camera_on(game, minimap_point_to_world(game, minimap, mouse), screen_w, screen_h)
		} else {
			game.minimap_dragging = false
		}
	}

	// Left click handles minimap, Tower build placement, Attack-Move confirmation, UI panels, or world selection.
	if rl.IsMouseButtonPressed(.LEFT) && !game.camera.panning {
		shift := rl.IsKeyDown(.LEFT_SHIFT) || rl.IsKeyDown(.RIGHT_SHIFT)
		ctrl := rl.IsKeyDown(.LEFT_CONTROL) || rl.IsKeyDown(.RIGHT_CONTROL)
		if minimap.visible && rl.CheckCollisionPointRec(mouse, minimap.panel_rect) {
			target_world := minimap_point_to_world(game, minimap, mouse)
			if game.attack_move_targeting {
				enqueue_selected_command(game, .Attack_Move, target = target_world)
				add_click_marker(game, target_world, .Attack)
				game.attack_move_targeting = false
			} else {
				focus_camera_on(game, target_world, screen_w, screen_h)
				game.minimap_dragging = true
			}
		} else if game.build_tower_mode {
			if !production_panel_click(game, mouse, screen_w, screen_h) &&
			   !selection_panel_click(game, mouse, screen_w, screen_h, shift, ctrl) {
				valid := can_place_tower(game, .Player, world_mouse)
				enqueue_base_command(game, .Player, .Build_Tower, target = world_mouse)
				if valid {
					add_click_marker(game, world_mouse, .Move)
					if !shift {
						game.build_tower_mode = false
					}
				}
			}
		} else if game.attack_move_targeting {
			enemy_idx := enemy_at(game, world_mouse, .Player)
			tower_idx := enemy_tower_at(game, world_mouse, .Player)
			if enemy_idx >= 0 {
				enqueue_selected_command(game, .Attack_Target, target_id = game.shapes[enemy_idx].id)
			} else if tower_idx >= 0 {
				enqueue_selected_command(game, .Attack_Tower, target_id = game.towers[tower_idx].id)
			} else if base_contains_point(game.bases[.AI], world_mouse) {
				enqueue_selected_command(game, .Attack_Base)
			} else {
				enqueue_selected_command(game, .Attack_Move, target = world_mouse)
			}
			add_click_marker(game, world_mouse, .Attack)
			game.attack_move_targeting = false
		} else {
			if !selection_panel_click(game, mouse, screen_w, screen_h, shift, ctrl) &&
			   !production_panel_click(game, mouse, screen_w, screen_h) {
				game.selecting = true
				game.selection_start = world_mouse
			}
		}
	}

	if rl.IsMouseButtonReleased(.LEFT) && game.selecting {
		finish_selection(game, world_mouse, rl.GetTime())
	}

	update_control_groups(game)

	pan_binding := effective_settings(game).pan_binding
	rmb_pan_enabled := pan_binding.kind == .Mouse && pan_binding.mouse == .RIGHT
	over_minimap := minimap.visible && rl.CheckCollisionPointRec(mouse, minimap.panel_rect)

	if game.build_tower_mode && rl.IsMouseButtonPressed(.RIGHT) {
		game.build_tower_mode = false
		return
	}

	rmb_command :=
		(game.camera.rmb_click_released || (over_minimap && rl.IsMouseButtonPressed(.RIGHT))) if rmb_pan_enabled else rl.IsMouseButtonPressed(.RIGHT)
	if rmb_command && !game.camera.panning {
		game.attack_move_targeting = false
		if over_minimap {
			target_world := minimap_point_to_world(game, minimap, mouse)
			if game.bases[.Player].selected && base_is_alive(game.bases[.Player]) {
				enqueue_base_command(game, .Player, .Set_Rally, target = target_world)
				add_click_marker(game, target_world, .Move)
			} else if has_selected_player_units(game) {
				enqueue_selected_command(game, .Move, target = target_world)
				add_click_marker(game, target_world, .Move)
			}
		} else if game.bases[.Player].selected && base_is_alive(game.bases[.Player]) {
			enqueue_base_command(game, .Player, .Set_Rally, target = world_mouse)
			add_click_marker(game, world_mouse, .Move)
		} else if has_selected_player_units(game) {
			enemy_idx := enemy_at(game, world_mouse, .Player)
			tower_idx := enemy_tower_at(game, world_mouse, .Player)
			if enemy_idx >= 0 {
				enqueue_selected_command(game, .Attack_Target, target_id = game.shapes[enemy_idx].id)
				add_click_marker(game, world_mouse, .Attack)
			} else if tower_idx >= 0 {
				enqueue_selected_command(game, .Attack_Tower, target_id = game.towers[tower_idx].id)
				add_click_marker(game, world_mouse, .Attack)
			} else if base_contains_point(game.bases[.AI], world_mouse) {
				enqueue_selected_command(game, .Attack_Base)
				add_click_marker(game, world_mouse, .Attack)
			} else {
				enqueue_selected_command(game, .Move, target = world_mouse)
				add_click_marker(game, world_mouse, .Move)
			}
		}
	}

	if game.attack_move_targeting && !has_selected_player_units(game) {
		game.attack_move_targeting = false
	}
}
