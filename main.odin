package game

import "core:log"
import rl "vendor:raylib"

main :: proc() {
	game: Game
	init_game(&game)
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
	for shape_type in Shape_Type {
		definition := SHAPE_DEFINITIONS[shape_type]
		if definition.spawn_key != .KEY_NULL && rl.IsKeyPressed(definition.spawn_key) {
			add_shape(game, shape_type, rl.GetMousePosition())
		}
	}

	if rl.IsKeyPressed(.BACKSPACE) {
		delete_selected_shapes(game)
	}

	if rl.IsKeyPressed(.ESCAPE) {
		game.attack_move_targeting = false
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
			} else {
				enqueue_selected_command(game, .Attack_Move, target = mouse)
			}
			game.attack_move_targeting = false
		} else {
			game.selecting = true
			game.selection_start = mouse
		}
	}

	if rl.IsMouseButtonReleased(.LEFT) && game.selecting {
		finish_selection(game, rl.GetMousePosition(), rl.GetTime())
	}

	update_control_groups(game)

	if rl.IsMouseButtonPressed(.RIGHT) {
		game.attack_move_targeting = false
		mouse := rl.GetMousePosition()
		enemy_idx := enemy_at(game, mouse, .Player)
		if enemy_idx >= 0 {
			enqueue_selected_command(game, .Attack_Target, target_id = game.shapes[enemy_idx].id)
		} else {
			enqueue_selected_command(game, .Move, target = mouse)
		}
	}

	if game.attack_move_targeting && !has_selected_player_units(game) {
		game.attack_move_targeting = false
	}
}
