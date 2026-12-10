package game

import "core:math"
import rl "vendor:raylib"

rebuild_shape_id_index :: proc(game: ^Game) {
	clear(&game.shape_index_by_id)
	if cap(game.shape_index_by_id) < len(game.shapes) {
		reserve(&game.shape_index_by_id, len(game.shapes))
	}
	for shape, i in game.shapes {
		if shape.id != 0 {
			game.shape_index_by_id[shape.id] = i
		}
	}
	game.shape_index_valid = true
	game.shape_index_len = len(game.shapes)
}

invalidate_shape_id_index :: proc(game: ^Game) {
	game.shape_index_valid = false
	game.shape_index_len = -1
}

find_shape_index_by_id :: proc(game: ^Game, id: u32, include_dead: bool = false) -> (int, bool) {
	if id == 0 {
		return -1, false
	}

	if game.shape_index_valid && game.shape_index_len == len(game.shapes) {
		idx, ok := game.shape_index_by_id[id]
		if !ok || idx < 0 || idx >= len(game.shapes) {
			return -1, false
		}
		shape := game.shapes[idx]
		if shape.id == id && (include_dead || shape.hp > 0) {
			return idx, true
		}
		return -1, false
	}

	for shape, i in game.shapes {
		if shape.id == id && (include_dead || shape.hp > 0) {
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

	if spatial_grid_active(game.spatial_grid, len(game.shapes)) {
		min_cx, max_cx, min_cy, max_cy := spatial_cell_range(game.spatial_grid, unit.pos, max_range)
		for cy in min_cy ..= max_cy {
			row := cy * game.spatial_grid.width
			for cx in min_cx ..= max_cx {
				cell := row + cx
				start := game.spatial_grid.offsets[cell]
				end := game.spatial_grid.offsets[cell + 1]
				for i in game.spatial_grid.entries[start:end] {
					other := game.shapes[i]
					if i == unit_index || other.team == unit.team || other.hp <= 0 {
						continue
					}
					dx := other.pos.x - unit.pos.x
					dy := other.pos.y - unit.pos.y
					dist_sq := dx * dx + dy * dy
					if dist_sq <= best_dist_sq {
						if best_id == 0 || dist_sq < best_dist_sq || (dist_sq == best_dist_sq && other.id < best_id) {
							best_dist_sq = dist_sq
							best_id = other.id
						}
					}
				}
			}
		}
		return best_id, best_id != 0
	}

	for other, i in game.shapes {
		if i == unit_index || other.team == unit.team || other.hp <= 0 {
			continue
		}
		dx := other.pos.x - unit.pos.x
		dy := other.pos.y - unit.pos.y
		dist_sq := dx * dx + dy * dy
		if dist_sq <= best_dist_sq {
			if best_id == 0 || dist_sq < best_dist_sq || (dist_sq == best_dist_sq && other.id < best_id) {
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
			shape.target_kind = .None
			shape.target_id = 0
			if !shape.is_moving {
				shape.order = .Idle
			}
			continue
		}

		def := SHAPE_DEFINITIONS[shape.shape_type]
		foe_team := enemy_team(shape.team)

		// Validate existing target reference.
		switch shape.target_kind {
		case .Unit:
			target_idx, ok := find_shape_index_by_id(game, shape.target_id)
			if !ok || game.shapes[target_idx].team == shape.team {
				shape.target_kind = .None
				shape.target_id = 0
			} else if shape.order != .Attack_Target {
				dx := game.shapes[target_idx].pos.x - shape.pos.x
				dy := game.shapes[target_idx].pos.y - shape.pos.y
				if dx * dx + dy * dy > def.aggro_range * def.aggro_range {
					shape.target_kind = .None
					shape.target_id = 0
				}
			}
		case .Base:
			foe_base := game.bases[foe_team]
			if !base_is_alive(foe_base) {
				shape.target_kind = .None
				shape.target_id = 0
			} else if shape.order != .Attack_Target {
				aggro_base := def.aggro_range + BASE_SIZE * 0.5
				dx := foe_base.pos.x - shape.pos.x
				dy := foe_base.pos.y - shape.pos.y
				if dx * dx + dy * dy > aggro_base * aggro_base {
					shape.target_kind = .None
				} else if enemy_id, found := find_nearest_enemy_in_range(game, i, def.aggro_range); found {
					// Prioritize nearby enemy units over enemy buildings unless explicitly ordered.
					shape.target_kind = .Unit
					shape.target_id = enemy_id
				}
			}
		case .Tower:
			tower_idx, ok := find_tower_index_by_id(game, shape.target_id)
			if !ok || game.towers[tower_idx].team == shape.team {
				shape.target_kind = .None
				shape.target_id = 0
			} else if shape.order != .Attack_Target {
				aggro_tower := def.aggro_range + TOWER_SIZE * 0.5
				dx := game.towers[tower_idx].pos.x - shape.pos.x
				dy := game.towers[tower_idx].pos.y - shape.pos.y
				if dx * dx + dy * dy > aggro_tower * aggro_tower {
					shape.target_kind = .None
					shape.target_id = 0
				} else if enemy_id, found := find_nearest_enemy_in_range(game, i, def.aggro_range); found {
					shape.target_kind = .Unit
					shape.target_id = enemy_id
				}
			}
		case .None:
			shape.target_id = 0
		}

		// Auto-acquire nearest enemy unit, enemy tower, or enemy base inside aggro range.
		if shape.target_kind == .None && (shape.order == .Idle || shape.order == .Attack_Move) {
			if enemy_id, found := find_nearest_enemy_in_range(game, i, def.aggro_range); found {
				shape.target_kind = .Unit
				shape.target_id = enemy_id
			} else if tower_id, found_tower := find_nearest_enemy_tower_in_range(
				game,
				shape.pos,
				shape.team,
				def.aggro_range,
			); found_tower {
				shape.target_kind = .Tower
				shape.target_id = tower_id
			} else {
				foe_base := game.bases[foe_team]
				if base_is_alive(foe_base) {
					aggro_base := def.aggro_range + BASE_SIZE * 0.5
					dx := foe_base.pos.x - shape.pos.x
					dy := foe_base.pos.y - shape.pos.y
					if dx * dx + dy * dy <= aggro_base * aggro_base {
						shape.target_kind = .Base
						shape.target_id = 0
					}
				}
			}
		}

		if shape.target_kind == .Unit {
			target_idx, ok := find_shape_index_by_id(game, shape.target_id)
			if ok {
				target := game.shapes[target_idx]
				if in_attack_range(shape^, target) {
					shape.target = shape.pos
					shape.path_len = 0
					shape.path_index = 0
					shape.is_moving = false
				} else if !tile_map_active(game.tile_map) || has_line_of_sight(game.tile_map, shape.pos, target.pos) {
					shape.target = target.pos
					shape.path_len = 0
					shape.path_index = 0
					shape.is_moving = true
				} else if shape.path_len == 0 || shape.repath_timer <= 0 {
					assign_unit_path(game, shape, target.pos)
					shape.repath_timer = REPATH_INTERVAL
				}
				continue
			}
			shape.target_kind = .None
			shape.target_id = 0
		} else if shape.target_kind == .Tower {
			tower_idx, ok := find_tower_index_by_id(game, shape.target_id)
			if ok {
				foe_tower := game.towers[tower_idx]
				if in_attack_range_of_tower(shape^, foe_tower) {
					shape.target = shape.pos
					shape.path_len = 0
					shape.path_index = 0
					shape.is_moving = false
				} else if !tile_map_active(game.tile_map) || has_line_of_sight(game.tile_map, shape.pos, foe_tower.pos) {
					shape.target = foe_tower.pos
					shape.path_len = 0
					shape.path_index = 0
					shape.is_moving = true
				} else if shape.path_len == 0 || shape.repath_timer <= 0 {
					assign_unit_path(game, shape, foe_tower.pos)
					shape.repath_timer = REPATH_INTERVAL
				}
				continue
			}
			shape.target_kind = .None
			shape.target_id = 0
		} else if shape.target_kind == .Base {
			foe_base := game.bases[foe_team]
			if base_is_alive(foe_base) {
				if in_attack_range_of_base(shape^, foe_base) {
					shape.target = shape.pos
					shape.path_len = 0
					shape.path_index = 0
					shape.is_moving = false
				} else if !tile_map_active(game.tile_map) || has_line_of_sight(game.tile_map, shape.pos, foe_base.pos) {
					shape.target = foe_base.pos
					shape.path_len = 0
					shape.path_index = 0
					shape.is_moving = true
				} else if shape.path_len == 0 || shape.repath_timer <= 0 {
					assign_unit_path(game, shape, foe_base.pos)
					shape.repath_timer = REPATH_INTERVAL
				}
				continue
			}
			shape.target_kind = .None
		}

		switch shape.order {
		case .Attack_Move:
			if rl.Vector2Distance(shape.pos, shape.order_target) <= ARRIVAL_EPSILON {
				shape.pos = shape.order_target
				shape.target = shape.order_target
				shape.path_len = 0
				shape.path_index = 0
				shape.is_moving = false
				shape.order = .Idle
			} else if !shape.is_moving {
				assign_unit_path(game, shape, shape.order_target)
			}
		case .Attack_Target:
			shape.target = shape.pos
			shape.path_len = 0
			shape.path_index = 0
			shape.is_moving = false
			shape.order = .Idle
		case .Idle:
			if shape.is_moving {
				shape.target = shape.pos
				shape.path_len = 0
				shape.path_index = 0
				shape.is_moving = false
			}
		case .Move:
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
		if shape.attack_flash > 0 {
			shape.attack_flash = max(0, shape.attack_flash - dt)
		}
		if shape.hp <= 0 || shape.target_kind == .None {
			continue
		}

		def := SHAPE_DEFINITIONS[shape.shape_type]
		switch shape.target_kind {
		case .Unit:
			target_idx, ok := find_shape_index_by_id(game, shape.target_id)
			if !ok || game.shapes[target_idx].team == shape.team {
				continue
			}
			if !in_attack_range(shape^, game.shapes[target_idx]) {
				continue
			}
			tpos := game.shapes[target_idx].pos
			if tpos != shape.pos {
				shape.facing = math.atan2(tpos.y - shape.pos.y, tpos.x - shape.pos.x)
			}
			if shape.attack_timer > 0 {
				continue
			}

			shape.attack_timer = def.attack_cooldown
			shape.attack_flash = ATTACK_FLASH_DURATION
			if def.projectile_speed <= 0 {
				apply_damage(&game.shapes[target_idx], def.attack_damage)
			} else {
				append(
					&game.projectiles,
					Projectile {
						team = shape.team,
						pos = shape.pos,
						prev_pos = shape.pos,
						target_kind = .Unit,
						target_id = shape.target_id,
						last_target_pos = tpos,
						speed = def.projectile_speed,
						damage = def.attack_damage,
						alive = true,
					},
				)
			}
		case .Base:
			foe_team := enemy_team(shape.team)
			foe_base := &game.bases[foe_team]
			if !in_attack_range_of_base(shape^, foe_base^) {
				continue
			}
			if foe_base.pos != shape.pos {
				shape.facing = math.atan2(foe_base.pos.y - shape.pos.y, foe_base.pos.x - shape.pos.x)
			}
			if shape.attack_timer > 0 {
				continue
			}

			shape.attack_timer = def.attack_cooldown
			shape.attack_flash = ATTACK_FLASH_DURATION
			if def.projectile_speed <= 0 {
				apply_base_damage(foe_base, def.attack_damage)
			} else {
				append(
					&game.projectiles,
					Projectile {
						team = shape.team,
						pos = shape.pos,
						prev_pos = shape.pos,
						target_kind = .Base,
						target_base = foe_team,
						last_target_pos = foe_base.pos,
						speed = def.projectile_speed,
						damage = def.attack_damage,
						alive = true,
					},
				)
			}
		case .Tower:
			tower_idx, ok := find_tower_index_by_id(game, shape.target_id)
			if !ok || game.towers[tower_idx].team == shape.team {
				continue
			}
			foe_tower := &game.towers[tower_idx]
			if !in_attack_range_of_tower(shape^, foe_tower^) {
				continue
			}
			if foe_tower.pos != shape.pos {
				shape.facing = math.atan2(foe_tower.pos.y - shape.pos.y, foe_tower.pos.x - shape.pos.x)
			}
			if shape.attack_timer > 0 {
				continue
			}

			shape.attack_timer = def.attack_cooldown
			shape.attack_flash = ATTACK_FLASH_DURATION
			if def.projectile_speed <= 0 {
				apply_tower_damage(foe_tower, def.attack_damage)
			} else {
				append(
					&game.projectiles,
					Projectile {
						team = shape.team,
						pos = shape.pos,
						prev_pos = shape.pos,
						target_kind = .Tower,
						target_id = shape.target_id,
						last_target_pos = foe_tower.pos,
						speed = def.projectile_speed,
						damage = def.attack_damage,
						alive = true,
					},
				)
			}
		case .None:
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

		target_idx := -1
		tower_idx := -1
		valid_unit := false
		valid_base := false
		valid_tower := false

		if proj.target_kind == .Base {
			foe_base := game.bases[proj.target_base]
			if base_is_alive(foe_base) && proj.target_base != proj.team {
				valid_base = true
				proj.last_target_pos = foe_base.pos
			}
		} else if proj.target_kind == .Tower {
			idx, has_tower := find_tower_index_by_id(game, proj.target_id)
			if has_tower && game.towers[idx].team != proj.team {
				tower_idx = idx
				valid_tower = true
				proj.last_target_pos = game.towers[idx].pos
			}
		} else {
			idx, has_target := find_shape_index_by_id(game, proj.target_id)
			if has_target && game.shapes[idx].team != proj.team {
				target_idx = idx
				valid_unit = true
				proj.last_target_pos = game.shapes[idx].pos
			}
		}

		proj.prev_pos = proj.pos
		step := proj.speed * dt
		dx := proj.last_target_pos.x - proj.pos.x
		dy := proj.last_target_pos.y - proj.pos.y
		distance := rl.Vector2Distance(proj.pos, proj.last_target_pos)
		if distance <= step {
			proj.pos = proj.last_target_pos
			if valid_base {
				apply_base_damage(&game.bases[proj.target_base], proj.damage)
			} else if valid_tower {
				apply_tower_damage(&game.towers[tower_idx], proj.damage)
			} else if valid_unit {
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
	invalidate_spatial_grid(&game.spatial_grid)
	invalidate_shape_id_index(game)
	// Compaction can change indices used to recognize a double click.
	game.has_last_click = false
	remove_ids_from_control_groups(game, removed[:])
}
