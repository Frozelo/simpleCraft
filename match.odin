package game

import rl "vendor:raylib"

reset_match :: proc(game: ^Game, seed: u64 = DEFAULT_SIM_SEED) {
	clear(&game.shapes)
	clear(&game.projectiles)
	clear(&game.click_markers)
	clear(&game.commands)
	clear(&game.command_unit_ids)
	clear(&game.control_points)
	invalidate_spatial_grid(&game.spatial_grid)
	for team in Team {
		clear(&game.bases[team].queue)
		game.bases[team].active = false
		game.bases[team].selected = false
		game.resources[team] = STARTING_RESOURCES
	}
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
	game.ai_train_cursor = 0
	init_game(game, seed)

	spawn_strategy_scenario(game)
}

spawn_strategy_scenario :: proc(game: ^Game) {
	init_arena_map(&game.tile_map)
	init_base(game, .Player, {110, 360}, {260, 360})
	init_base(game, .AI, {1170, 360}, {1020, 360})

	append(&game.control_points, Control_Point{pos = {640, 145}, radius = CONTROL_POINT_RADIUS})
	append(&game.control_points, Control_Point{pos = {640, 360}, radius = CONTROL_POINT_RADIUS})
	append(&game.control_points, Control_Point{pos = {640, 575}, radius = CONTROL_POINT_RADIUS})

	// Starting vanguard squads in front of each Base.
	player_squares := [3]rl.Vector2{{250, 300}, {250, 360}, {250, 420}}
	for pos in player_squares {
		add_shape_for_team(game, .Square, .Player, pos)
	}
	player_triangles := [2]rl.Vector2{{200, 330}, {200, 390}}
	for pos in player_triangles {
		add_shape_for_team(game, .Triangle, .Player, pos)
	}

	ai_circles := [3]rl.Vector2{{1030, 300}, {1030, 360}, {1030, 420}}
	for pos in ai_circles {
		add_shape_for_team(game, .Circle, .AI, pos)
	}
	ai_triangles := [2]rl.Vector2{{1080, 330}, {1080, 390}}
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

	if has_active_bases(game) {
		if !base_is_alive(game.bases[.AI]) {
			game.match_state = .Victory
		} else if !base_is_alive(game.bases[.Player]) {
			game.match_state = .Defeat
		}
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
