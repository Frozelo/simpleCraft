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
	invalidate_shape_id_index(game)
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

Tower_Placement_Error :: enum u8 {
	Ok,
	Base_Dead,
	Enemy_Half,
	Out_Of_Bounds,
	Limit_Reached,
	Low_Energy,
	Blocked_Tile,
	Overlaps_Structure,
	Overlaps_Unit,
}

tower_rect :: proc(tower: Tower) -> rl.Rectangle {
	return square_rect(tower.pos, TOWER_SIZE)
}

tower_is_alive :: proc(tower: Tower) -> bool {
	return tower.hp > 0
}

tower_contains_point :: proc(tower: Tower, point: rl.Vector2) -> bool {
	return tower_is_alive(tower) && rl.CheckCollisionPointRec(point, tower_rect(tower))
}

find_tower_index_by_id :: proc(game: ^Game, id: u32) -> (int, bool) {
	if id == 0 {
		return -1, false
	}
	for tower, i in game.towers {
		if tower.id == id && tower.hp > 0 {
			return i, true
		}
	}
	return -1, false
}

enemy_tower_at :: proc(game: ^Game, position: rl.Vector2, attacker_team: Team) -> int {
	for i := len(game.towers) - 1; i >= 0; i -= 1 {
		tower := game.towers[i]
		if tower.team != attacker_team && tower_contains_point(tower, position) {
			return i
		}
	}
	return -1
}

count_team_towers :: proc(game: ^Game, team: Team) -> int {
	total := 0
	for tower in game.towers {
		if tower.team == team && tower.hp > 0 {
			total += 1
		}
	}
	return total
}

point_in_team_half :: proc(game: ^Game, team: Team, pos: rl.Vector2) -> bool {
	if game.bases[.Player].active && game.bases[.AI].active {
		my_base := game.bases[team].pos
		foe_base := game.bases[enemy_team(team)].pos
		dx_my := pos.x - my_base.x
		dy_my := pos.y - my_base.y
		dx_foe := pos.x - foe_base.x
		dy_foe := pos.y - foe_base.y
		return dx_my * dx_my + dy_my * dy_my <= dx_foe * dx_foe + dy_foe * dy_foe
	}

	world_w, _ := map_world_size(game)
	mid_x := world_w * 0.5
	if team == .Player {
		return pos.x <= mid_x
	}
	return pos.x >= mid_x
}

// Returns the two map-edge endpoints of the territory midline separating Player and AI halves.
team_half_divider_segment :: proc(game: ^Game) -> (rl.Vector2, rl.Vector2) {
	world_w, world_h := map_world_size(game)
	if !game.bases[.Player].active || !game.bases[.AI].active {
		return {world_w * 0.5, 0}, {world_w * 0.5, world_h}
	}

	p := game.bases[.Player].pos
	a := game.bases[.AI].pos
	nx := a.x - p.x
	ny := a.y - p.y
	if abs(ny) < 1e-3 {
		mid_x := (p.x + a.x) * 0.5
		return {mid_x, 0}, {mid_x, world_h}
	}
	if abs(nx) < 1e-3 {
		mid_y := (p.y + a.y) * 0.5
		return {0, mid_y}, {world_w, mid_y}
	}

	mid := rl.Vector2{(p.x + a.x) * 0.5, (p.y + a.y) * 0.5}
	// Perpendicular bisector: nx * (x - mid.x) + ny * (y - mid.y) = 0.
	pts: [4]rl.Vector2
	count := 0

	// Intersect with x = 0 and x = world_w.
	for x_edge in ([2]f32{0, world_w}) {
		y := mid.y - (nx / ny) * (x_edge - mid.x)
		if y >= -1e-2 && y <= world_h + 1e-2 && count < 4 {
			pts[count] = {x_edge, clamp(y, 0, world_h)}
			count += 1
		}
	}
	// Intersect with y = 0 and y = world_h.
	for y_edge in ([2]f32{0, world_h}) {
		x := mid.x - (ny / nx) * (y_edge - mid.y)
		if x > 1e-2 && x < world_w - 1e-2 && count < 4 {
			pts[count] = {clamp(x, 0, world_w), y_edge}
			count += 1
		}
	}

	if count >= 2 {
		return pts[0], pts[1]
	}
	return {world_w * 0.5, 0}, {world_w * 0.5, world_h}
}

tower_overlaps_blocked_tiles :: proc(m: Tile_Map, pos: rl.Vector2) -> bool {
	if !tile_map_active(m) {
		return false
	}
	half := TOWER_SIZE * 0.5 + 1.0
	rect := square_rect(pos, TOWER_SIZE + 2.0)
	min_tx, min_ty := world_to_tile({pos.x - half, pos.y - half})
	max_tx, max_ty := world_to_tile({pos.x + half, pos.y + half})
	for ty in min_ty ..= max_ty {
		for tx in min_tx ..= max_tx {
			if !tile_is_blocked(m, tx, ty) {
				continue
			}
			if !tile_in_bounds(m, tx, ty) {
				return true
			}
			if rl.CheckCollisionRecs(rect, tile_rect(tx, ty)) {
				return true
			}
		}
	}
	return false
}

validate_tower_placement :: proc(game: ^Game, team: Team, pos: rl.Vector2) -> Tower_Placement_Error {
	if has_active_bases(game) && !base_is_alive(game.bases[team]) {
		return .Base_Dead
	}

	world_w, world_h := map_world_size(game)
	half := TOWER_SIZE * 0.5
	if pos.x < half || pos.x > world_w - half || pos.y < half || pos.y > world_h - half {
		return .Out_Of_Bounds
	}

	if !point_in_team_half(game, team, pos) {
		return .Enemy_Half
	}

	if count_team_towers(game, team) >= MAX_TOWERS_PER_TEAM {
		return .Limit_Reached
	}

	if game.mode == .Match && game.resources[team] < f32(TOWER_COST) {
		return .Low_Energy
	}

	if tower_overlaps_blocked_tiles(game.tile_map, pos) {
		return .Blocked_Tile
	}

	// Keep clear of bases.
	for t in Team {
		base := game.bases[t]
		if !base_is_alive(base) {
			continue
		}
		min_dist := BASE_SIZE * 0.5 + half + 8.0
		dx := pos.x - base.pos.x
		dy := pos.y - base.pos.y
		if dx * dx + dy * dy < min_dist * min_dist {
			return .Overlaps_Structure
		}
	}

	// Keep clear of control point beacon cores.
	for cp in game.control_points {
		min_dist := f32(22.0) + half
		dx := pos.x - cp.pos.x
		dy := pos.y - cp.pos.y
		if dx * dx + dy * dy < min_dist * min_dist {
			return .Overlaps_Structure
		}
	}

	// Keep clear of existing towers.
	for existing in game.towers {
		if existing.hp <= 0 {
			continue
		}
		min_dist := TOWER_SIZE + 8.0
		dx := pos.x - existing.pos.x
		dy := pos.y - existing.pos.y
		if dx * dx + dy * dy < min_dist * min_dist {
			return .Overlaps_Structure
		}
	}

	// Keep clear of living units.
	for shape in game.shapes {
		if shape.hp <= 0 {
			continue
		}
		min_dist := SHAPE_DEFINITIONS[shape.shape_type].size * 0.5 + half + 2.0
		dx := pos.x - shape.pos.x
		dy := pos.y - shape.pos.y
		if dx * dx + dy * dy < min_dist * min_dist {
			return .Overlaps_Unit
		}
	}

	return .Ok
}

can_place_tower :: proc(game: ^Game, team: Team, pos: rl.Vector2) -> bool {
	return validate_tower_placement(game, team, pos) == .Ok
}

tower_placement_error_text :: proc(err: Tower_Placement_Error) -> string {
	switch err {
	case .Ok:
		return ""
	case .Base_Dead:
		return "HQ destroyed"
	case .Enemy_Half:
		return "Towers can only be built on your half"
	case .Out_Of_Bounds:
		return "Out of map bounds"
	case .Limit_Reached:
		return "Tower limit reached (6 max)"
	case .Low_Energy:
		return "Not enough Energy (100 required)"
	case .Blocked_Tile:
		return "Blocked by wall"
	case .Overlaps_Structure:
		return "Too close to another structure"
	case .Overlaps_Unit:
		return "Blocked by unit"
	}
	return PLACEMENT_BLOCKED_TEXT
}

build_tower :: proc(game: ^Game, team: Team, pos: rl.Vector2) -> (u32, bool) {
	err := validate_tower_placement(game, team, pos)
	if err != .Ok {
		if team == .Player {
			show_notice(game, tower_placement_error_text(err))
		}
		return 0, false
	}

	if game.mode == .Match {
		game.resources[team] -= f32(TOWER_COST)
	}

	game.next_tower_id += 1
	tower := Tower {
		id     = game.next_tower_id,
		team   = team,
		pos    = pos,
		hp     = TOWER_MAX_HP,
		max_hp = TOWER_MAX_HP,
		facing = 0 if team == .Player else math.PI,
	}
	append(&game.towers, tower)
	return tower.id, true
}

apply_tower_damage :: proc(tower: ^Tower, damage: f32) {
	if !tower_is_alive(tower^) || damage <= 0 {
		return
	}
	tower.hp = max(0, tower.hp - damage)
	tower.hit_flash = HIT_FLASH_DURATION
}

in_attack_range_of_tower :: proc(attacker: Shape, tower: Tower) -> bool {
	if !tower_is_alive(tower) {
		return false
	}
	reach := SHAPE_DEFINITIONS[attacker.shape_type].attack_range + TOWER_SIZE * 0.5
	dx := tower.pos.x - attacker.pos.x
	dy := tower.pos.y - attacker.pos.y
	return dx * dx + dy * dy <= reach * reach
}

find_nearest_enemy_tower_in_range :: proc(
	game: ^Game,
	pos: rl.Vector2,
	attacker_team: Team,
	max_range: f32,
) -> (u32, bool) {
	best_id: u32 = 0
	best_dist_sq: f32 = 0
	for tower in game.towers {
		if tower.team == attacker_team || tower.hp <= 0 {
			continue
		}
		reach := max_range + TOWER_SIZE * 0.5
		dx := tower.pos.x - pos.x
		dy := tower.pos.y - pos.y
		dist_sq := dx * dx + dy * dy
		if dist_sq <= reach * reach {
			if best_id == 0 || dist_sq < best_dist_sq || (dist_sq == best_dist_sq && tower.id < best_id) {
				best_dist_sq = dist_sq
				best_id = tower.id
			}
		}
	}
	return best_id, best_id != 0
}

find_nearest_enemy_unit_from_point :: proc(
	game: ^Game,
	pos: rl.Vector2,
	attacker_team: Team,
	max_range: f32,
) -> (int, bool) {
	best_idx := -1
	best_id: u32 = 0
	best_dist_sq := max_range * max_range

	if spatial_grid_active(game.spatial_grid, len(game.shapes)) {
		min_cx, max_cx, min_cy, max_cy := spatial_cell_range(game.spatial_grid, pos, max_range)
		for cy in min_cy ..= max_cy {
			row := cy * game.spatial_grid.width
			for cx in min_cx ..= max_cx {
				cell := row + cx
				start := game.spatial_grid.offsets[cell]
				end := game.spatial_grid.offsets[cell + 1]
				for idx in game.spatial_grid.entries[start:end] {
					other := game.shapes[idx]
					if other.team == attacker_team || other.hp <= 0 {
						continue
					}
					dx := other.pos.x - pos.x
					dy := other.pos.y - pos.y
					dist_sq := dx * dx + dy * dy
					if dist_sq <= best_dist_sq {
						if best_idx < 0 || dist_sq < best_dist_sq || (dist_sq == best_dist_sq && other.id < best_id) {
							best_dist_sq = dist_sq
							best_id = other.id
							best_idx = idx
						}
					}
				}
			}
		}
		return best_idx, best_idx >= 0
	}

	for other, idx in game.shapes {
		if other.team == attacker_team || other.hp <= 0 {
			continue
		}
		dx := other.pos.x - pos.x
		dy := other.pos.y - pos.y
		dist_sq := dx * dx + dy * dy
		if dist_sq <= best_dist_sq {
			if best_idx < 0 || dist_sq < best_dist_sq || (dist_sq == best_dist_sq && other.id < best_id) {
				best_dist_sq = dist_sq
				best_id = other.id
				best_idx = idx
			}
		}
	}
	return best_idx, best_idx >= 0
}

update_towers :: proc(game: ^Game, dt: f32) {
	if dt <= 0 || len(game.towers) == 0 {
		return
	}

	for &tower in game.towers {
		if tower.attack_timer > 0 {
			tower.attack_timer = max(0, tower.attack_timer - dt)
		}
		if tower.hit_flash > 0 {
			tower.hit_flash = max(0, tower.hit_flash - dt)
		}
		if tower.attack_flash > 0 {
			tower.attack_flash = max(0, tower.attack_flash - dt)
		}
		if tower.hp <= 0 {
			continue
		}

		target_idx, found := find_nearest_enemy_unit_from_point(
			game,
			tower.pos,
			tower.team,
			TOWER_ATTACK_RANGE,
		)
		if !found {
			continue
		}

		tpos := game.shapes[target_idx].pos
		if tpos != tower.pos {
			tower.facing = math.atan2(tpos.y - tower.pos.y, tpos.x - tower.pos.x)
		}
		if tower.attack_timer > 0 {
			continue
		}

		tower.attack_timer = TOWER_ATTACK_COOLDOWN
		tower.attack_flash = ATTACK_FLASH_DURATION
		append(
			&game.projectiles,
			Projectile {
				team            = tower.team,
				pos             = tower.pos,
				prev_pos        = tower.pos,
				target_kind     = .Unit,
				target_id       = game.shapes[target_idx].id,
				last_target_pos = tpos,
				speed           = TOWER_PROJECTILE_SPEED,
				damage          = TOWER_ATTACK_DAMAGE,
				alive           = true,
			},
		)
	}
}

remove_dead_towers :: proc(game: ^Game) {
	if len(game.towers) == 0 {
		return
	}
	kept := 0
	for tower, i in game.towers {
		if tower.hp <= 0 {
			continue
		}
		if kept != i {
			game.towers[kept] = tower
		}
		kept += 1
	}
	resize(&game.towers, kept)
}
