package game

import rl "vendor:raylib"

AI_BUILD_CYCLE := [5]Shape_Type{.Circle, .Triangle, .Square, .Triangle, .Circle}

update_ai :: proc(game: ^Game, dt: f32) {
	if game.mode != .Match || game.match_state != .Playing || dt <= 0 {
		return
	}

	params := ai_difficulty_params(effective_settings(game).ai_difficulty)
	game.ai_think_timer -= dt
	if game.ai_think_timer > 0 {
		return
	}
	game.ai_think_timer = params.think_interval

	// Macro: queue units at AI base when affordable, and fortify AI half with towers when ahead on economy.
	ai_base := game.bases[.AI]
	if base_is_alive(ai_base) && len(ai_base.queue) < params.queue_cap {
		next_type := AI_BUILD_CYCLE[game.ai_train_cursor % len(AI_BUILD_CYCLE)]
		if game.resources[.AI] >= f32(SHAPE_DEFINITIONS[next_type].cost) {
			enqueue_base_command(game, .AI, .Train_Unit, shape_type = next_type)
			game.ai_train_cursor += 1
		}
	}

	idle_ids: [dynamic]u32
	defer delete(idle_ids)

	total_ai_units := 0
	centroid := rl.Vector2{}
	for shape in game.shapes {
		if shape.team != .AI || shape.hp <= 0 {
			continue
		}
		total_ai_units += 1
		if shape.order != .Idle || shape.target_kind != .None {
			continue
		}
		append(&idle_ids, shape.id)
		centroid.x += shape.pos.x
		centroid.y += shape.pos.y
	}

	// Build defensive towers on AI's own half once an army is established.
	max_ai_towers := 1
	switch effective_settings(game).ai_difficulty {
	case .Easy:
		max_ai_towers = 1
	case .Normal:
		max_ai_towers = 2
	case .Hard:
		max_ai_towers = 3
	}
	if base_is_alive(ai_base) &&
	   total_ai_units >= 5 &&
	   count_team_towers(game, .AI) < max_ai_towers &&
	   game.resources[.AI] >= f32(TOWER_COST + 50) {
		world_w, world_h := map_world_size(game)
		dir_x := world_w * 0.5 - ai_base.pos.x
		dir_y := world_h * 0.5 - ai_base.pos.y
		candidates := [3]rl.Vector2 {
			{ai_base.pos.x + dir_x * 0.34, ai_base.pos.y + dir_y * 0.34 - 130},
			{ai_base.pos.x + dir_x * 0.34, ai_base.pos.y + dir_y * 0.34 + 130},
			{ai_base.pos.x + dir_x * 0.52, ai_base.pos.y + dir_y * 0.52},
		}
		for pos in candidates {
			if can_place_tower(game, .AI, pos) {
				enqueue_base_command(game, .AI, .Build_Tower, target = pos)
				break
			}
		}
	}

	if len(idle_ids) == 0 {
		return
	}

	centroid.x /= f32(len(idle_ids))
	centroid.y /= f32(len(idle_ids))

	// Strategic mode: contest control points, then push Player Base with a strike force.
	if len(game.control_points) > 0 {
		ai_points := count_owned_points(game, .AI)
		majority_points := len(game.control_points) / 2 + 1
		should_push_base :=
			base_is_alive(game.bases[.Player]) &&
			(total_ai_units >= params.push_units || ai_points >= majority_points || ai_points == len(game.control_points))
		if should_push_base {
			enqueue_command(game, .AI, .Attack_Move, idle_ids[:], target = game.bases[.Player].pos)
			return
		}

		best_cp_pos: rl.Vector2
		found_cp := false
		best_dist_sq: f32 = 0
		for cp in game.control_points {
			if cp.owner == .AI {
				continue
			}
			dx := cp.pos.x - centroid.x
			dy := cp.pos.y - centroid.y
			dist_sq := dx * dx + dy * dy
			if !found_cp || dist_sq < best_dist_sq {
				found_cp = true
				best_dist_sq = dist_sq
				best_cp_pos = cp.pos
			}
		}
		if found_cp {
			enqueue_command(game, .AI, .Attack_Move, idle_ids[:], target = best_cp_pos)
			return
		}
	}

	// Fallback / pure skirmish: attack-move toward nearest Player unit or Base.
	target_pos: rl.Vector2
	found_target := false
	best_dist_sq: f32 = 0
	for shape in game.shapes {
		if shape.team != .Player || shape.hp <= 0 {
			continue
		}
		dx := shape.pos.x - centroid.x
		dy := shape.pos.y - centroid.y
		dist_sq := dx * dx + dy * dy
		if !found_target || dist_sq < best_dist_sq {
			found_target = true
			best_dist_sq = dist_sq
			target_pos = shape.pos
		}
	}
	if !found_target && base_is_alive(game.bases[.Player]) {
		found_target = true
		target_pos = game.bases[.Player].pos
	}
	if !found_target {
		return
	}

	enqueue_command(game, .AI, .Attack_Move, idle_ids[:], target = target_pos)
}
