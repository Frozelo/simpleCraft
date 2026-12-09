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

	// Start tracking a selection when the left mouse button is pressed.
	if rl.IsMouseButtonPressed(.LEFT) {
		game.selecting = true
		game.selection_start = rl.GetMousePosition()
	}

	if rl.IsMouseButtonReleased(.LEFT) && game.selecting {
		finish_selection(game, rl.GetMousePosition(), rl.GetTime())
	}

	update_control_groups(game)

	if rl.IsMouseButtonPressed(.RIGHT) {
		enqueue_selected_command(game, .Move, rl.GetMousePosition())
	}
}
