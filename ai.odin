package game

import rl "vendor:raylib"

update_ai :: proc(game: ^Game, dt: f32) {
	if game.mode != .Match || game.match_state != .Playing || dt <= 0 {
		return
	}

	game.ai_think_timer -= dt
	if game.ai_think_timer > 0 {
		return
	}
	game.ai_think_timer = AI_THINK_INTERVAL

	idle_ids: [dynamic]u32
	defer delete(idle_ids)

	centroid := rl.Vector2{}
	for shape in game.shapes {
		if shape.team != .AI || shape.hp <= 0 || shape.order != .Idle || shape.target_id != 0 {
			continue
		}
		append(&idle_ids, shape.id)
		centroid.x += shape.pos.x
		centroid.y += shape.pos.y
	}
	if len(idle_ids) == 0 {
		return
	}

	centroid.x /= f32(len(idle_ids))
	centroid.y /= f32(len(idle_ids))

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
	if !found_target {
		return
	}

	enqueue_command(game, .AI, .Attack_Move, idle_ids[:], target = target_pos)
}
