package game

import "core:math"
import rl "vendor:raylib"

enemy_team :: proc(team: Team) -> Team {
	return .AI if team == .Player else .Player
}

base_rect :: proc(base: Base) -> rl.Rectangle {
	return square_rect(base.pos, BASE_SIZE)
}

base_is_alive :: proc(base: Base) -> bool {
	return base.active && base.hp > 0
}

base_contains_point :: proc(base: Base, point: rl.Vector2) -> bool {
	return base_is_alive(base) && rl.CheckCollisionPointRec(point, base_rect(base))
}

has_active_bases :: proc(game: ^Game) -> bool {
	return game.bases[.Player].active || game.bases[.AI].active
}

init_base :: proc(game: ^Game, team: Team, pos, rally_point: rl.Vector2) {
	clear(&game.bases[team].queue)
	game.bases[team].active = true
	game.bases[team].team = team
	game.bases[team].pos = pos
	game.bases[team].hp = BASE_MAX_HP
	game.bases[team].max_hp = BASE_MAX_HP
	game.bases[team].rally_point = rally_point
	game.bases[team].build_timer = 0
	game.bases[team].selected = false
	game.bases[team].hit_flash = 0
}

apply_base_damage :: proc(base: ^Base, damage: f32) {
	if !base_is_alive(base^) || damage <= 0 {
		return
	}
	base.hp = max(0, base.hp - damage)
	base.hit_flash = HIT_FLASH_DURATION
}

in_attack_range_of_base :: proc(attacker: Shape, base: Base) -> bool {
	if !base_is_alive(base) {
		return false
	}
	reach := SHAPE_DEFINITIONS[attacker.shape_type].attack_range + BASE_SIZE * 0.5
	dx := base.pos.x - attacker.pos.x
	dy := base.pos.y - attacker.pos.y
	return dx * dx + dy * dy <= reach * reach
}

count_owned_points :: proc(game: ^Game, team: Team) -> int {
	want: Control_Owner = .Player if team == .Player else .AI
	total := 0
	for cp in game.control_points {
		if cp.owner == want {
			total += 1
		}
	}
	return total
}

team_income_rate :: proc(game: ^Game, team: Team) -> f32 {
	if !base_is_alive(game.bases[team]) {
		return 0
	}
	rate := BASE_INCOME_PER_SEC + f32(count_owned_points(game, team)) * POINT_INCOME_PER_SEC
	if team == .AI {
		rate *= ai_difficulty_params(effective_settings(game).ai_difficulty).income_mult
	}
	return rate
}

update_control_points :: proc(game: ^Game, dt: f32) {
	if dt <= 0 || len(game.control_points) == 0 {
		return
	}

	for &cp in game.control_points {
		radius_sq := cp.radius * cp.radius
		player_in := 0
		ai_in := 0
		for shape in game.shapes {
			if shape.hp <= 0 {
				continue
			}
			dx := shape.pos.x - cp.pos.x
			dy := shape.pos.y - cp.pos.y
			if dx * dx + dy * dy > radius_sq {
				continue
			}
			if shape.team == .Player {
				player_in += 1
			} else {
				ai_in += 1
			}
		}

		// Contested or empty points keep their current progress.
		if (player_in > 0 && ai_in > 0) || (player_in == 0 && ai_in == 0) {
			continue
		}

		prev := cp.progress
		if player_in > 0 {
			cp.progress = min(1.0, cp.progress + CAPTURE_RATE * dt)
			if prev < 0 && cp.progress >= 0 {
				cp.owner = .Neutral
			}
			if cp.progress >= 1.0 {
				cp.owner = .Player
			}
		} else {
			cp.progress = max(-1.0, cp.progress - CAPTURE_RATE * dt)
			if prev > 0 && cp.progress <= 0 {
				cp.owner = .Neutral
			}
			if cp.progress <= -1.0 {
				cp.owner = .AI
			}
		}
	}
}

update_economy :: proc(game: ^Game, dt: f32) {
	if dt <= 0 || !has_active_bases(game) {
		return
	}
	for team in Team {
		game.resources[team] += team_income_rate(game, team) * dt
	}
}

queue_unit_training :: proc(game: ^Game, team: Team, shape_type: Shape_Type) -> bool {
	base := &game.bases[team]
	if !base_is_alive(base^) || len(base.queue) >= MAX_BUILD_QUEUE {
		return false
	}

	def := SHAPE_DEFINITIONS[shape_type]
	cost := f32(def.cost)
	if game.resources[team] < cost {
		return false
	}

	game.resources[team] -= cost
	if len(base.queue) == 0 {
		base.build_timer = def.build_time
	}
	append(&base.queue, shape_type)
	return true
}

find_spawn_pos_around_base :: proc(
	game: ^Game,
	base: Base,
	shape_type: Shape_Type,
) -> rl.Vector2 {
	def := SHAPE_DEFINITIONS[shape_type]
	base_angle := math.atan2(base.rally_point.y - base.pos.y, base.rally_point.x - base.pos.x)
	start_radius := BASE_SIZE * 0.5 + def.size * 0.5 + 8

	for ring in 0 ..< 4 {
		radius := start_radius + f32(ring) * (def.size + 8)
		for step in 0 ..< 16 {
			// Alternate positive and negative offsets around the rally direction.
			offset_idx := (step + 1) / 2
			sign: f32 = 1 if step % 2 == 0 else -1
			angle := base_angle + sign * f32(offset_idx) * (math.TAU / 16.0)
			candidate_pos := rl.Vector2 {
				base.pos.x + math.cos(angle) * radius,
				base.pos.y + math.sin(angle) * radius,
			}
			candidate := make_shape(shape_type, base.team, candidate_pos)
			if !overlaps_any_shape(game, candidate) && !shape_overlaps_blocked_tiles(game.tile_map, candidate) {
				return candidate_pos
			}
		}
	}

	// Fallback if all rings are crowded: keep walkable and in-bounds; separation will resolve overlap.
	fallback := rl.Vector2 {
		base.pos.x + math.cos(base_angle) * start_radius,
		base.pos.y + math.sin(base_angle) * start_radius,
	}
	return push_point_out_of_blocked_tiles(game.tile_map, fallback, def.size * 0.5 + 1.0)
}

spawn_unit_unchecked :: proc(
	game: ^Game,
	shape_type: Shape_Type,
	team: Team,
	position: rl.Vector2,
) -> u32 {
	shape := make_shape(shape_type, team, position)
	game.next_shape_id += 1
	shape.id = game.next_shape_id
	append(&game.shapes, shape)
	invalidate_spatial_grid(&game.spatial_grid)
	return shape.id
}

update_bases :: proc(game: ^Game, dt: f32) {
	if dt <= 0 {
		return
	}

	if !base_is_alive(game.bases[.Player]) {
		for group in Control_Group {
			game.group_bases[group] = false
		}
	}

	for team in Team {
		base := &game.bases[team]
		if base.hit_flash > 0 {
			base.hit_flash = max(0, base.hit_flash - dt)
		}
		if !base_is_alive(base^) || len(base.queue) == 0 {
			continue
		}

		base.build_timer -= dt
		if base.build_timer > 0 {
			continue
		}

		unit_type := base.queue[0]
		ordered_remove(&base.queue, 0)
		spawn_pos := find_spawn_pos_around_base(game, base^, unit_type)
		unit_id := spawn_unit_unchecked(game, unit_type, team, spawn_pos)
		enqueue_command(game, team, .Attack_Move, []u32{unit_id}, target = base.rally_point)

		if len(base.queue) > 0 {
			base.build_timer = SHAPE_DEFINITIONS[base.queue[0]].build_time
		} else {
			base.build_timer = 0
		}
	}
}
