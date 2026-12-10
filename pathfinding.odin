package game

import "core:math"
import rl "vendor:raylib"

delete_pathfinder :: proc(pf: ^Pathfinder) {
	delete(pf.g_score)
	delete(pf.came_from)
	delete(pf.visited_stamp)
	delete(pf.closed_stamp)
	delete(pf.open_heap)
	delete(pf.raw_tiles)
	pf.current_stamp = 0
}

ensure_pathfinder_capacity :: proc(pf: ^Pathfinder, tile_count: int) {
	if len(pf.g_score) < tile_count {
		resize(&pf.g_score, tile_count)
		resize(&pf.came_from, tile_count)
		resize(&pf.visited_stamp, tile_count)
		resize(&pf.closed_stamp, tile_count)
	}
}

next_pathfinder_stamp :: proc(pf: ^Pathfinder) -> u32 {
	pf.current_stamp += 1
	if pf.current_stamp == 0 {
		for i in 0 ..< len(pf.visited_stamp) {
			pf.visited_stamp[i] = 0
			pf.closed_stamp[i] = 0
		}
		pf.current_stamp = 1
	}
	return pf.current_stamp
}

heap_push :: proc(heap: ^[dynamic]Path_Node, node: Path_Node) {
	append(heap, node)
	idx := len(heap) - 1
	for idx > 0 {
		parent := (idx - 1) / 2
		if heap[parent].f_score <= heap[idx].f_score {
			break
		}
		heap[parent], heap[idx] = heap[idx], heap[parent]
		idx = parent
	}
}

heap_pop :: proc(heap: ^[dynamic]Path_Node) -> Path_Node {
	top := heap[0]
	last := len(heap) - 1
	heap[0] = heap[last]
	resize(heap, last)

	idx := 0
	for {
		left := idx * 2 + 1
		right := left + 1
		smallest := idx
		if left < last && heap[left].f_score < heap[smallest].f_score {
			smallest = left
		}
		if right < last && heap[right].f_score < heap[smallest].f_score {
			smallest = right
		}
		if smallest == idx {
			break
		}
		heap[idx], heap[smallest] = heap[smallest], heap[idx]
		idx = smallest
	}
	return top
}

octile_heuristic :: proc(ax, ay, bx, by: int) -> f32 {
	dx := f32(abs(bx - ax))
	dy := f32(abs(by - ay))
	return max(dx, dy) + (f32(math.SQRT_TWO) - 1.0) * min(dx, dy)
}

find_nearest_walkable_tile :: proc(m: Tile_Map, start_tx, start_ty: int) -> (int, int, bool) {
	tx := clamp(start_tx, 0, m.width - 1)
	ty := clamp(start_ty, 0, m.height - 1)
	if !tile_is_blocked(m, tx, ty) {
		return tx, ty, true
	}

	max_radius := max(m.width, m.height)
	for r in 1 ..= max_radius {
		best_tx, best_ty := -1, -1
		best_dist_sq := max(int)
		for dy in -r ..= r {
			for dx in -r ..= r {
				if abs(dx) != r && abs(dy) != r {
					continue
				}
				nx := tx + dx
				ny := ty + dy
				if !tile_in_bounds(m, nx, ny) || tile_is_blocked(m, nx, ny) {
					continue
				}
				d2 := dx * dx + dy * dy
				if d2 < best_dist_sq {
					best_dist_sq = d2
					best_tx = nx
					best_ty = ny
				}
			}
		}
		if best_tx >= 0 {
			return best_tx, best_ty, true
		}
	}
	return 0, 0, false
}

has_line_of_sight :: proc(m: Tile_Map, a, b: rl.Vector2, clearance: f32 = 13.0) -> bool {
	if !tile_map_active(m) {
		return true
	}

	dx := b.x - a.x
	dy := b.y - a.y
	dist := math.sqrt(dx * dx + dy * dy)
	if dist < 1e-4 {
		return !point_in_blocked_tile(m, a)
	}

	nx := -dy / dist * clearance
	ny := dx / dist * clearance
	step := TILE_SIZE * 0.25
	samples := max(1, int(math.ceil(dist / step)))
	for s in 0 ..= samples {
		t := f32(s) / f32(samples)
		px := a.x + dx * t
		py := a.y + dy * t
		if point_in_blocked_tile(m, {px, py}) ||
		   point_in_blocked_tile(m, {px + nx, py + ny}) ||
		   point_in_blocked_tile(m, {px - nx, py - ny}) {
			return false
		}
	}
	return true
}

// Finds an 8-directional A* path with corner-cutting prevention and LOS smoothing.
// Writes waypoints into out_waypoints and returns the count (0 if unreachable).
find_path :: proc(
	pf: ^Pathfinder,
	m: Tile_Map,
	start_pos, goal_pos: rl.Vector2,
	out_waypoints: ^[MAX_PATH_WAYPOINTS]rl.Vector2,
) -> int {
	if !tile_map_active(m) {
		out_waypoints[0] = goal_pos
		return 1
	}

	start_tx, start_ty := world_to_tile(start_pos)
	sx, sy, s_ok := find_nearest_walkable_tile(m, start_tx, start_ty)
	if !s_ok {
		return 0
	}

	goal_tx, goal_ty := world_to_tile(goal_pos)
	goal_was_blocked := tile_is_blocked(m, goal_tx, goal_ty)
	gx, gy, g_ok := find_nearest_walkable_tile(m, goal_tx, goal_ty)
	if !g_ok {
		return 0
	}

	resolved_goal := tile_to_world_center(gx, gy) if goal_was_blocked else goal_pos
	if (sx == gx && sy == gy) || has_line_of_sight(m, start_pos, resolved_goal) {
		out_waypoints[0] = resolved_goal
		return 1
	}

	tile_count := m.width * m.height
	ensure_pathfinder_capacity(pf, tile_count)
	stamp := next_pathfinder_stamp(pf)
	clear(&pf.open_heap)
	clear(&pf.raw_tiles)

	start_idx := i32(tile_index(m, sx, sy))
	goal_idx := i32(tile_index(m, gx, gy))

	pf.visited_stamp[start_idx] = stamp
	pf.g_score[start_idx] = 0
	pf.came_from[start_idx] = -1
	heap_push(&pf.open_heap, Path_Node{tile = start_idx, f_score = octile_heuristic(sx, sy, gx, gy)})

	DIRS := [8][2]int {
		{1, 0},
		{-1, 0},
		{0, 1},
		{0, -1},
		{1, 1},
		{1, -1},
		{-1, 1},
		{-1, -1},
	}

	found := false
	for len(pf.open_heap) > 0 {
		current := heap_pop(&pf.open_heap)
		ci := current.tile
		if pf.closed_stamp[ci] == stamp {
			continue
		}
		pf.closed_stamp[ci] = stamp
		if ci == goal_idx {
			found = true
			break
		}

		cx := int(ci) % m.width
		cy := int(ci) / m.width
		cur_g := pf.g_score[ci]

		for d in DIRS {
			nx := cx + d[0]
			ny := cy + d[1]
			if !tile_in_bounds(m, nx, ny) || tile_is_blocked(m, nx, ny) {
				continue
			}
			// Prevent diagonal corner cutting around blocked corners.
			if d[0] != 0 && d[1] != 0 {
				if tile_is_blocked(m, cx + d[0], cy) || tile_is_blocked(m, cx, cy + d[1]) {
					continue
				}
			}

			ni := i32(tile_index(m, nx, ny))
			if pf.closed_stamp[ni] == stamp {
				continue
			}

			step_cost: f32 = f32(math.SQRT_TWO) if (d[0] != 0 && d[1] != 0) else 1.0
			tentative_g := cur_g + step_cost
			if pf.visited_stamp[ni] != stamp || tentative_g < pf.g_score[ni] {
				pf.visited_stamp[ni] = stamp
				pf.g_score[ni] = tentative_g
				pf.came_from[ni] = ci
				f := tentative_g + octile_heuristic(nx, ny, gx, gy)
				heap_push(&pf.open_heap, Path_Node{tile = ni, f_score = f})
			}
		}
	}

	if !found {
		return 0
	}

	// Reconstruct tile indices in reverse (goal -> start), then reverse in-place.
	cur := goal_idx
	for cur != -1 && cur != start_idx {
		append(&pf.raw_tiles, cur)
		cur = pf.came_from[cur]
	}
	for i := 0; i < len(pf.raw_tiles) / 2; i += 1 {
		j := len(pf.raw_tiles) - 1 - i
		pf.raw_tiles[i], pf.raw_tiles[j] = pf.raw_tiles[j], pf.raw_tiles[i]
	}

	// Simplify waypoints using reverse line-of-sight probing (stop at first visible furthest tile).
	count := 0
	anchor := start_pos
	idx := 0
	for idx < len(pf.raw_tiles) && count < MAX_PATH_WAYPOINTS {
		furthest := idx
		for probe := len(pf.raw_tiles) - 1; probe > idx; probe -= 1 {
			pt := tile_to_world_center(
				int(pf.raw_tiles[probe]) % m.width,
				int(pf.raw_tiles[probe]) / m.width,
			)
			if probe == len(pf.raw_tiles) - 1 {
				pt = resolved_goal
			}
			if has_line_of_sight(m, anchor, pt) {
				furthest = probe
				break
			}
		}

		wp := tile_to_world_center(
			int(pf.raw_tiles[furthest]) % m.width,
			int(pf.raw_tiles[furthest]) / m.width,
		)
		if furthest == len(pf.raw_tiles) - 1 {
			wp = resolved_goal
		}
		out_waypoints[count] = wp
		count += 1
		anchor = wp
		idx = furthest + 1
	}

	return count
}

assign_unit_path :: proc(game: ^Game, shape: ^Shape, destination: rl.Vector2) -> bool {
	if !tile_map_active(game.tile_map) {
		shape.path[0] = destination
		shape.path_len = 1
		shape.path_index = 0
		shape.target = destination
		shape.is_moving = shape.pos != destination
		return true
	}

	count := find_path(&game.pathfinder, game.tile_map, shape.pos, destination, &shape.path)
	if count == 0 {
		shape.path_len = 0
		shape.path_index = 0
		shape.target = shape.pos
		shape.is_moving = false
		return false
	}

	shape.path_len = u8(count)
	shape.path_index = 0
	shape.target = shape.path[0]
	shape.is_moving = rl.Vector2Distance(shape.pos, shape.target) > ARRIVAL_EPSILON || count > 1
	return true
}
