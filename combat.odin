package game

import rl "vendor:raylib"

find_shape_index_by_id :: proc(game: ^Game, id: u32) -> (int, bool) {
	if id == 0 {
		return -1, false
	}
	for shape, i in game.shapes {
		if shape.id == id && shape.hp > 0 {
			return i, true
		}
	}
	return -1, false
}

enemy_at :: proc(game: ^Game, position: rl.Vector2, attacker_team: Team) -> int {
	for i := len(game.shapes) - 1; i >= 0; i -= 1 {
		shape := game.shapes[i]
		if shape.team != attacker_team && shape.hp > 0 && shape_contains_point(shape, position) {
			return i
		}
	}
	return -1
}

in_attack_range :: proc(attacker, target: Shape) -> bool {
	range := SHAPE_DEFINITIONS[attacker.shape_type].attack_range
	dx := target.pos.x - attacker.pos.x
	dy := target.pos.y - attacker.pos.y
	return dx * dx + dy * dy <= range * range
}

find_nearest_enemy_in_range :: proc(game: ^Game, unit_index: int, max_range: f32) -> (u32, bool) {
	unit := game.shapes[unit_index]
	best_id: u32 = 0
	best_dist_sq := max_range * max_range

	for other, i in game.shapes {
		if i == unit_index || other.team == unit.team || other.hp <= 0 {
			continue
		}
		dx := other.pos.x - unit.pos.x
		dy := other.pos.y - unit.pos.y
		dist_sq := dx * dx + dy * dy
		if dist_sq <= best_dist_sq {
			if best_id == 0 || dist_sq < best_dist_sq {
				best_dist_sq = dist_sq
				best_id = other.id
			}
		}
	}

	return best_id, best_id != 0
}

update_combat_targets :: proc(game: ^Game) {
	for i in 0 ..< len(game.shapes) {
		shape := &game.shapes[i]
		if shape.hp <= 0 {
			continue
		}

		// Pure Move ignores enemies until arrival, then transitions to Idle to defend itself.
		if shape.order == .Move {
			shape.target_id = 0
			if !shape.is_moving {
				shape.order = .Idle
			}
			continue
		}

		def := SHAPE_DEFINITIONS[shape.shape_type]

		// Validate existing target reference by ID.
		if shape.target_id != 0 {
			target_idx, ok := find_shape_index_by_id(game, shape.target_id)
			if !ok || game.shapes[target_idx].team == shape.team {
				shape.target_id = 0
			} else if shape.order != .Attack_Target {
				dx := game.shapes[target_idx].pos.x - shape.pos.x
				dy := game.shapes[target_idx].pos.y - shape.pos.y
				if dx * dx + dy * dy > def.aggro_range * def.aggro_range {
					shape.target_id = 0
				}
			}
		}

		// Auto-acquire nearest enemy inside aggro range for Idle and Attack_Move.
		if shape.target_id == 0 && (shape.order == .Idle || shape.order == .Attack_Move) {
			if enemy_id, found := find_nearest_enemy_in_range(game, i, def.aggro_range); found {
				shape.target_id = enemy_id
			}
		}

		if shape.target_id != 0 {
			target_idx, ok := find_shape_index_by_id(game, shape.target_id)
			if ok {
				target := game.shapes[target_idx]
				if in_attack_range(shape^, target) {
					shape.target = shape.pos
					shape.is_moving = false
				} else {
					shape.target = target.pos
					shape.is_moving = true
				}
				continue
			}
			shape.target_id = 0
		}

		switch shape.order {
		case .Attack_Move:
			if rl.Vector2Distance(shape.pos, shape.order_target) <= ARRIVAL_EPSILON {
				shape.pos = shape.order_target
				shape.target = shape.order_target
				shape.is_moving = false
				shape.order = .Idle
			} else {
				shape.target = shape.order_target
				shape.is_moving = true
			}
		case .Attack_Target:
			shape.target = shape.pos
			shape.is_moving = false
			shape.order = .Idle
		case .Idle, .Move:
		}
	}
}

apply_damage :: proc(target: ^Shape, damage: f32) {
	if damage <= 0 || target.hp <= 0 {
		return
	}
	target.hp = max(0, target.hp - damage)
	target.hit_flash = HIT_FLASH_DURATION
}

update_attacks :: proc(game: ^Game, dt: f32) {
	if dt <= 0 {
		return
	}

	for i in 0 ..< len(game.shapes) {
		shape := &game.shapes[i]
		if shape.attack_timer > 0 {
			shape.attack_timer = max(0, shape.attack_timer - dt)
		}
		if shape.hit_flash > 0 {
			shape.hit_flash = max(0, shape.hit_flash - dt)
		}
		if shape.hp <= 0 || shape.target_id == 0 || shape.attack_timer > 0 {
			continue
		}

		target_idx, ok := find_shape_index_by_id(game, shape.target_id)
		if !ok || game.shapes[target_idx].team == shape.team {
			continue
		}
		if !in_attack_range(shape^, game.shapes[target_idx]) {
			continue
		}

		def := SHAPE_DEFINITIONS[shape.shape_type]
		shape.attack_timer = def.attack_cooldown
		if def.projectile_speed <= 0 {
			apply_damage(&game.shapes[target_idx], def.attack_damage)
		} else {
			append(
				&game.projectiles,
				Projectile {
					team = shape.team,
					pos = shape.pos,
					target_id = shape.target_id,
					last_target_pos = game.shapes[target_idx].pos,
					speed = def.projectile_speed,
					damage = def.attack_damage,
					alive = true,
				},
			)
		}
	}
}

advance_projectiles :: proc(game: ^Game, dt: f32) {
	if dt <= 0 || len(game.projectiles) == 0 {
		return
	}

	for &proj in game.projectiles {
		if !proj.alive {
			continue
		}

		target_idx, has_target := find_shape_index_by_id(game, proj.target_id)
		valid_enemy := has_target && game.shapes[target_idx].team != proj.team
		if valid_enemy {
			proj.last_target_pos = game.shapes[target_idx].pos
		}

		step := proj.speed * dt
		dx := proj.last_target_pos.x - proj.pos.x
		dy := proj.last_target_pos.y - proj.pos.y
		distance := rl.Vector2Distance(proj.pos, proj.last_target_pos)
		if distance <= step {
			proj.pos = proj.last_target_pos
			if valid_enemy {
				apply_damage(&game.shapes[target_idx], proj.damage)
			}
			proj.alive = false
			continue
		}

		proj.pos.x += dx / distance * step
		proj.pos.y += dy / distance * step
	}

	kept := 0
	for proj, i in game.projectiles {
		if !proj.alive {
			continue
		}
		if kept != i {
			game.projectiles[kept] = proj
		}
		kept += 1
	}
	resize(&game.projectiles, kept)
}

remove_dead_shapes :: proc(game: ^Game) {
	removed: [dynamic]u32
	defer delete(removed)

	kept := 0
	for shape, i in game.shapes {
		if shape.hp <= 0 {
			append(&removed, shape.id)
			continue
		}
		if kept != i {
			game.shapes[kept] = shape
		}
		kept += 1
	}
	if len(removed) == 0 {
		return
	}

	resize(&game.shapes, kept)
	// Compaction can change indices used to recognize a double click.
	game.has_last_click = false
	remove_ids_from_control_groups(game, removed[:])
}
