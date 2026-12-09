package game

import "core:log"
import rl "vendor:raylib"

main :: proc() {
	game: Game
	reset_match(&game)
	defer delete_game(&game)
	run(&game)
}

run :: proc(game: ^Game) {
	context.logger = log.create_console_logger()
	defer log.destroy_console_logger(context.logger)

	rl.SetConfigFlags({.WINDOW_RESIZABLE})
	rl.InitWindow(WINDOW_WIDTH, WINDOW_HEIGHT, WINDOW_TITLE)
	defer rl.CloseWindow()

	rl.SetTargetFPS(TARGET_FPS)

	for !rl.WindowShouldClose() {
		collect_input(game)
		advance_frame(game, rl.GetFrameTime())

		rl.BeginDrawing()
		rl.ClearBackground(rl.BLACK)
		draw(game)
		rl.EndDrawing()

		free_all(context.temp_allocator)
	}
}

collect_input :: proc(game: ^Game) {
	if rl.IsKeyPressed(.F1) {
		toggle_game_mode(game)
	}
	if rl.IsKeyPressed(.R) {
		reset_match(game)
		return
	}
	if game.mode == .Match && game.match_state != .Playing {
		return
	}

	if game.mode == .Sandbox {
		for shape_type in Shape_Type {
			definition := SHAPE_DEFINITIONS[shape_type]
			if definition.spawn_key != .KEY_NULL && rl.IsKeyPressed(definition.spawn_key) {
				add_shape(game, shape_type, rl.GetMousePosition())
			}
		}

		if rl.IsKeyPressed(.BACKSPACE) {
			delete_selected_shapes(game)
		}
	}

	if rl.IsKeyPressed(.ESCAPE) {
		game.attack_move_targeting = false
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
		game.attack_move_targeting = true
	}

	// Left click either confirms Attack-Move or starts box/click selection.
	if rl.IsMouseButtonPressed(.LEFT) {
		mouse := rl.GetMousePosition()
		if game.attack_move_targeting {
			enemy_idx := enemy_at(game, mouse, .Player)
			if enemy_idx >= 0 {
				enqueue_selected_command(game, .Attack_Target, target_id = game.shapes[enemy_idx].id)
			} else if base_contains_point(game.bases[.AI], mouse) {
				enqueue_selected_command(game, .Attack_Base)
			} else {
				enqueue_selected_command(game, .Attack_Move, target = mouse)
			}
			add_click_marker(game, mouse, .Attack)
			game.attack_move_targeting = false
		} else {
			shift := rl.IsKeyDown(.LEFT_SHIFT) || rl.IsKeyDown(.RIGHT_SHIFT)
			ctrl := rl.IsKeyDown(.LEFT_CONTROL) || rl.IsKeyDown(.RIGHT_CONTROL)
			if !selection_panel_click(
				game,
				mouse,
				rl.GetScreenWidth(),
				rl.GetScreenHeight(),
				shift,
				ctrl,
			) {
				game.selecting = true
				game.selection_start = mouse
			}
		}
	}

	if rl.IsMouseButtonReleased(.LEFT) && game.selecting {
		finish_selection(game, rl.GetMousePosition(), rl.GetTime())
	}

	update_control_groups(game)

	if rl.IsMouseButtonPressed(.RIGHT) {
		game.attack_move_targeting = false
		mouse := rl.GetMousePosition()
		if game.bases[.Player].selected && base_is_alive(game.bases[.Player]) {
			enqueue_base_command(game, .Player, .Set_Rally, target = mouse)
			add_click_marker(game, mouse, .Move)
		} else if has_selected_player_units(game) {
			enemy_idx := enemy_at(game, mouse, .Player)
			if enemy_idx >= 0 {
				enqueue_selected_command(game, .Attack_Target, target_id = game.shapes[enemy_idx].id)
				add_click_marker(game, mouse, .Attack)
			} else if base_contains_point(game.bases[.AI], mouse) {
				enqueue_selected_command(game, .Attack_Base)
				add_click_marker(game, mouse, .Attack)
			} else {
				enqueue_selected_command(game, .Move, target = mouse)
				add_click_marker(game, mouse, .Move)
			}
		}
	}

	if game.attack_move_targeting && !has_selected_player_units(game) {
		game.attack_move_targeting = false
	}
}
