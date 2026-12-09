package game

import "core:log"
import "core:math"
import "core:math/rand"
import rl "vendor:raylib"

advance_frame :: proc(game: ^Game, frame_dt: f32) -> int {
	if frame_dt <= 0 {
		return 0
	}

	game.sim_accumulator += min(frame_dt, MAX_FRAME_DT)
	ticks := 0
	for game.sim_accumulator >= FIXED_DT && ticks < MAX_TICKS_PER_FRAME {
		step_simulation(game, FIXED_DT)
		game.sim_accumulator -= FIXED_DT
		ticks += 1
	}
	if ticks == MAX_TICKS_PER_FRAME && game.sim_accumulator >= FIXED_DT {
		// Drop excess backlog after hitting the per-frame cap to avoid a spiral of death.
		game.sim_accumulator = 0
	}
	return ticks
}

step_simulation :: proc(game: ^Game, dt: f32) {
	if game.mode == .Match && game.match_state != .Playing {
		advance_notice(game, dt)
		advance_click_markers(game, dt)
		return
	}

	update_control_points(game, dt)
	update_economy(game, dt)
	update_bases(game, dt)
	update_ai(game, dt)
	process_commands(game)
	update_combat_targets(game)
	advance_shapes(game, dt)
	apply_separation(game, dt)
	update_attacks(game, dt)
	advance_projectiles(game, dt)
	remove_dead_shapes(game)
	check_match_state(game)
	advance_notice(game, dt)
	advance_click_markers(game, dt)
	game.tick += 1
}

advance_notice :: proc(game: ^Game, dt: f32) {
	if dt <= 0 || game.notice_remaining <= 0 {
		return
	}
	game.notice_remaining = max(0, game.notice_remaining - dt)
}

show_placement_notice :: proc(game: ^Game) {
	game.notice_remaining = NOTICE_DURATION
}

make_shape :: proc(
	shape_type: Shape_Type,
	team: Team,
	position: rl.Vector2,
	id: u32 = 0,
) -> Shape {
	definition := SHAPE_DEFINITIONS[shape_type]
	return Shape {
		id         = id,
		shape_type = shape_type,
		team       = team,
		pos        = position,
		hp         = definition.max_hp,
	}
}

add_shape :: proc(game: ^Game, shape_type: Shape_Type, position: rl.Vector2) -> bool {
	return add_shape_for_team(
		game,
		shape_type,
		SHAPE_DEFINITIONS[shape_type].default_team,
		position,
	)
}

add_shape_for_team :: proc(
	game: ^Game,
	shape_type: Shape_Type,
	team: Team,
	position: rl.Vector2,
) -> bool {
	shape := make_shape(shape_type, team, position)
	if overlaps_any_shape(game, shape) {
		show_placement_notice(game)
		log.infof("shape placement blocked type=%v x=%v y=%v", shape_type, position.x, position.y)
		return false
	}

	game.next_shape_id += 1
	shape.id = game.next_shape_id
	append(&game.shapes, shape)
	log.infof(
		"shape created id=%v type=%v team=%v x=%v y=%v",
		shape.id,
		shape_type,
		team,
		position.x,
		position.y,
	)
	return true
}

overlaps_any_shape :: proc(game: ^Game, candidate: Shape) -> bool {
	for existing in game.shapes {
		if shapes_overlap(candidate, existing) {
			return true
		}
	}
	return false
}

delete_selected_shapes :: proc(game: ^Game) {
	removed: [dynamic]u32
	defer delete(removed)

	kept := 0
	for shape, i in game.shapes {
		if shape.team == .Player && shape.selected {
			append(&removed, shape.id)
			continue
		}
		if kept != i {
			game.shapes[kept] = shape
		}
		kept += 1
	}
	resize(&game.shapes, kept)
	// Compaction can change indices used to recognize a double click.
	game.has_last_click = false
	remove_ids_from_control_groups(game, removed[:])
}

move_selected_shapes :: proc(game: ^Game, click: rl.Vector2) {
	indices: [dynamic]int
	defer delete(indices)

	for shape, i in game.shapes {
		if shape.team != .Player || !shape.selected {
			continue
		}
		append(&indices, i)
	}
	issue_move_to_indices(game, indices[:], click)
}

issue_move_to_indices :: proc(game: ^Game, indices: []int, click: rl.Vector2) {
	if len(indices) == 0 {
		return
	}

	targets := make([]rl.Vector2, len(indices))
	defer delete(targets)

	gen := game_rng(game)
	for i in 0 ..< len(indices) {
		angle := rand.float32(gen) * math.TAU
		length := rand.float32(gen) * CLUSTER_JITTER
		targets[i] = {click.x + math.cos(angle) * length, click.y + math.sin(angle) * length}
	}

	for _ in 0 ..< CLUSTER_PASSES {
		separate_cluster(game, indices, targets)
	}

	center := rl.Vector2{}
	for point in targets {
		center.x += point.x
		center.y += point.y
	}
	center.x /= f32(len(targets))
	center.y /= f32(len(targets))

	for index, i in indices {
		shape := &game.shapes[index]
		shape.target = {targets[i].x + (click.x - center.x), targets[i].y + (click.y - center.y)}
		shape.is_moving = shape.pos != shape.target
		shape.order = .Move if shape.is_moving else .Idle
		shape.order_target = shape.target
		shape.target_kind = .None
		shape.target_id = 0
	}
}

separate_cluster :: proc(game: ^Game, indices: []int, targets: []rl.Vector2) {
	for a in 0 ..< len(indices) {
		for b in a + 1 ..< len(indices) {
			size_a := SHAPE_DEFINITIONS[game.shapes[indices[a]].shape_type].size
			size_b := SHAPE_DEFINITIONS[game.shapes[indices[b]].shape_type].size
			min_dist := (size_a + size_b) / 2 + CLUSTER_GAP

			dx := targets[b].x - targets[a].x
			dy := targets[b].y - targets[a].y
			dist := math.sqrt(dx * dx + dy * dy)
			if dist >= min_dist {
				continue
			}

			if dist == 0 {
				angle := rand.float32(game_rng(game)) * math.TAU
				dx = math.cos(angle)
				dy = math.sin(angle)
				dist = 1
			}

			push := (min_dist - dist) / 2
			ux := dx / dist * push
			uy := dy / dist * push
			targets[a].x -= ux
			targets[a].y -= uy
			targets[b].x += ux
			targets[b].y += uy
		}
	}
}

advance_shapes :: proc(game: ^Game, dt: f32) {
	if dt <= 0 {
		return
	}

	for &shape in game.shapes {
		if !shape.is_moving {
			continue
		}

		step := SHAPE_DEFINITIONS[shape.shape_type].move_speed * dt

		dx := shape.target.x - shape.pos.x
		dy := shape.target.y - shape.pos.y
		distance := rl.Vector2Distance(shape.pos, shape.target)
		if distance <= max(step, ARRIVAL_EPSILON) {
			shape.pos = shape.target
			shape.is_moving = false
			continue
		}

		shape.pos.x += dx / distance * step
		shape.pos.y += dy / distance * step
	}
}

apply_separation :: proc(game: ^Game, dt: f32) {
	n := len(game.shapes)
	if dt <= 0 || n < 2 {
		return
	}

	resize(&game.separation_pushes, n)
	for i in 0 ..< n {
		game.separation_pushes[i] = {}
	}

	max_push := SEPARATION_STRENGTH * dt
	for a in 0 ..< n {
		size_a := SHAPE_DEFINITIONS[game.shapes[a].shape_type].size
		pos_a := game.shapes[a].pos
		for b in a + 1 ..< n {
			size_b := SHAPE_DEFINITIONS[game.shapes[b].shape_type].size
			min_dist := (size_a + size_b) / 2 + SEPARATION_GAP

			dx := game.shapes[b].pos.x - pos_a.x
			dy := game.shapes[b].pos.y - pos_a.y
			dist_sq := dx * dx + dy * dy
			if dist_sq >= min_dist * min_dist {
				continue
			}

			nx, ny, dist: f32
			if dist_sq < 1e-8 {
				angle := rand.float32(game_rng(game)) * math.TAU
				nx = math.cos(angle)
				ny = math.sin(angle)
				dist = 0
			} else {
				dist = math.sqrt(dist_sq)
				nx = dx / dist
				ny = dy / dist
			}

			push := min((min_dist - dist) * 0.5, max_push)
			game.separation_pushes[a].x -= nx * push
			game.separation_pushes[a].y -= ny * push
			game.separation_pushes[b].x += nx * push
			game.separation_pushes[b].y += ny * push
		}
	}

	max_push_sq := max_push * max_push
	for i in 0 ..< n {
		p := game.separation_pushes[i]
		mag_sq := p.x * p.x + p.y * p.y
		if mag_sq > max_push_sq {
			scale := max_push / math.sqrt(mag_sq)
			p.x *= scale
			p.y *= scale
		}
		game.shapes[i].pos.x += p.x
		game.shapes[i].pos.y += p.y
	}

	// Keep units outside active Base footprints.
	for team in Team {
		base := game.bases[team]
		if !base_is_alive(base) {
			continue
		}
		for &shape in game.shapes {
			min_dist := BASE_SIZE * 0.5 + SHAPE_DEFINITIONS[shape.shape_type].size * 0.5 + SEPARATION_GAP
			dx := shape.pos.x - base.pos.x
			dy := shape.pos.y - base.pos.y
			dist_sq := dx * dx + dy * dy
			if dist_sq >= min_dist * min_dist {
				continue
			}
			if dist_sq < 1e-8 {
				shape.pos.x += min_dist
			} else {
				dist := math.sqrt(dist_sq)
				push := min_dist - dist
				shape.pos.x += dx / dist * push
				shape.pos.y += dy / dist * push
			}
		}
	}
}
