package game

import rl "vendor:raylib"

reset_match :: proc(game: ^Game, seed: u64 = DEFAULT_SIM_SEED) {
	clear(&game.shapes)
	clear(&game.towers)
	clear(&game.projectiles)
	clear(&game.click_markers)
	clear(&game.commands)
	clear(&game.command_unit_ids)
	clear(&game.control_points)
	invalidate_spatial_grid(&game.spatial_grid)
	invalidate_shape_id_index(game)
	settings := effective_settings(game)
	start_res := starting_energy_amount(settings.starting_energy)
	ai_params := ai_difficulty_params(settings.ai_difficulty)
	for team in Team {
		clear(&game.bases[team].queue)
		game.bases[team].active = false
		game.bases[team].selected = false
		game.resources[team] = start_res
	}
	for group in Control_Group {
		clear(&game.groups[group])
		game.group_bases[group] = false
	}

	game.next_shape_id = 0
	game.next_tower_id = 0
	game.tick = 0
	game.sim_accumulator = 0
	game.selection_start = {}
	game.selecting = false
	game.attack_move_targeting = false
	game.build_tower_mode = false
	game.last_click_at = 0
	game.last_click_shape_index = 0
	game.has_last_click = false
	game.last_group_at = 0
	game.has_last_group = false
	game.minimap_dragging = false
	game.camera.panning = false
	game.camera.rmb_pan_pending = false
	game.camera.rmb_click_released = false
	game.notice_remaining = 0
	game.notice_text = ""
	game.mode = .Match
	game.match_state = .Playing
	game.active_level = game.selected_level
	game.ai_think_timer = ai_params.think_interval
	game.ai_train_cursor = 0
	init_game(game, seed)

	spawn_strategy_scenario(game)
	game.camera.zoom = 1.0
	game.camera.initialized = true
	focus_camera_on_player_base(game)
}

spawn_strategy_scenario :: proc(game: ^Game) {
	spawn_level_scenario(game, game.selected_level)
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
