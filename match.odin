package game

import rl "vendor:raylib"

reset_match :: proc(game: ^Game, seed: u64 = DEFAULT_SIM_SEED) {
	clear(&game.shapes)
	clear(&game.projectiles)
	clear(&game.click_markers)
	clear(&game.commands)
	clear(&game.command_unit_ids)
	for group in Control_Group {
		clear(&game.groups[group])
	}

	game.next_shape_id = 0
	game.tick = 0
	game.sim_accumulator = 0
	game.selection_start = {}
	game.selecting = false
	game.attack_move_targeting = false
	game.last_click_at = 0
	game.last_click_shape_index = 0
	game.has_last_click = false
	game.notice_remaining = 0
	game.mode = .Match
	game.match_state = .Playing
	game.ai_think_timer = AI_THINK_INTERVAL
	init_game(game, seed)

	spawn_skirmish_scenario(game)
}

spawn_skirmish_scenario :: proc(game: ^Game) {
	// Player army (left): 4 fast melee Squares in front + 3 ranged Triangles behind.
	player_squares := [4]rl.Vector2{{300, 270}, {300, 330}, {300, 390}, {300, 450}}
	for pos in player_squares {
		add_shape_for_team(game, .Square, .Player, pos)
	}
	player_triangles := [3]rl.Vector2{{230, 300}, {230, 360}, {230, 420}}
	for pos in player_triangles {
		add_shape_for_team(game, .Triangle, .Player, pos)
	}

	// AI army (right): 4 heavy melee Circles in front + 2 ranged Triangles behind.
	ai_circles := [4]rl.Vector2{{980, 270}, {980, 330}, {980, 390}, {980, 450}}
	for pos in ai_circles {
		add_shape_for_team(game, .Circle, .AI, pos)
	}
	ai_triangles := [2]rl.Vector2{{1050, 330}, {1050, 390}}
	for pos in ai_triangles {
		add_shape_for_team(game, .Triangle, .AI, pos)
	}
}

toggle_game_mode :: proc(game: ^Game) {
	game.attack_move_targeting = false
	if game.mode == .Match {
		game.mode = .Sandbox
		game.match_state = .Playing
	} else {
		game.mode = .Match
		game.match_state = .Playing
		game.ai_think_timer = AI_THINK_INTERVAL
		check_match_state(game)
	}
}

check_match_state :: proc(game: ^Game) {
	if game.mode != .Match || game.match_state != .Playing {
		return
	}

	player_alive := 0
	ai_alive := 0
	for shape in game.shapes {
		if shape.hp <= 0 {
			continue
		}
		if shape.team == .Player {
			player_alive += 1
		} else {
			ai_alive += 1
		}
	}

	if ai_alive == 0 {
		game.match_state = .Victory
	} else if player_alive == 0 {
		game.match_state = .Defeat
	}
}

add_click_marker :: proc(game: ^Game, pos: rl.Vector2, kind: Click_Marker_Kind) {
	append(&game.click_markers, Click_Marker{pos = pos, kind = kind, remaining = CLICK_MARKER_DURATION})
}

advance_click_markers :: proc(game: ^Game, dt: f32) {
	if dt <= 0 || len(game.click_markers) == 0 {
		return
	}

	kept := 0
	for marker in game.click_markers {
		remaining := marker.remaining - dt
		if remaining <= 0 {
			continue
		}
		updated := marker
		updated.remaining = remaining
		game.click_markers[kept] = updated
		kept += 1
	}
	resize(&game.click_markers, kept)
}
