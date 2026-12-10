package game

import "core:math"
import rl "vendor:raylib"

init_tile_map :: proc(m: ^Tile_Map, width, height: int) {
	m.width = width
	m.height = height
	resize(&m.blocked, width * height)
	for i in 0 ..< len(m.blocked) {
		m.blocked[i] = false
	}
}

delete_tile_map :: proc(m: ^Tile_Map) {
	delete(m.blocked)
	m.width = 0
	m.height = 0
}

tile_map_active :: proc(m: Tile_Map) -> bool {
	return m.width > 0 && m.height > 0 && len(m.blocked) == m.width * m.height
}

tile_in_bounds :: proc(m: Tile_Map, tx, ty: int) -> bool {
	return tx >= 0 && tx < m.width && ty >= 0 && ty < m.height
}

tile_index :: proc(m: Tile_Map, tx, ty: int) -> int {
	return ty * m.width + tx
}

tile_is_blocked :: proc(m: Tile_Map, tx, ty: int) -> bool {
	if !tile_in_bounds(m, tx, ty) {
		return true
	}
	return m.blocked[tile_index(m, tx, ty)]
}

set_tile_blocked :: proc(m: ^Tile_Map, tx, ty: int, blocked: bool) {
	if !tile_in_bounds(m^, tx, ty) {
		return
	}
	m.blocked[tile_index(m^, tx, ty)] = blocked
}

set_tile_rect_blocked :: proc(m: ^Tile_Map, x0, y0, x1, y1: int, blocked: bool) {
	for ty in y0 ..= y1 {
		for tx in x0 ..= x1 {
			set_tile_blocked(m, tx, ty, blocked)
		}
	}
}

world_to_tile :: proc(pos: rl.Vector2) -> (int, int) {
	return int(math.floor(pos.x / TILE_SIZE)), int(math.floor(pos.y / TILE_SIZE))
}

tile_to_world_center :: proc(tx, ty: int) -> rl.Vector2 {
	return {(f32(tx) + 0.5) * TILE_SIZE, (f32(ty) + 0.5) * TILE_SIZE}
}

tile_rect :: proc(tx, ty: int) -> rl.Rectangle {
	return {x = f32(tx) * TILE_SIZE, y = f32(ty) * TILE_SIZE, width = TILE_SIZE, height = TILE_SIZE}
}

point_in_blocked_tile :: proc(m: Tile_Map, pos: rl.Vector2) -> bool {
	if !tile_map_active(m) {
		return false
	}
	tx, ty := world_to_tile(pos)
	return tile_is_blocked(m, tx, ty)
}

shape_overlaps_blocked_tiles :: proc(m: Tile_Map, shape: Shape) -> bool {
	if !tile_map_active(m) {
		return false
	}
	half := SHAPE_DEFINITIONS[shape.shape_type].size * 0.5 + 1
	min_tx, min_ty := world_to_tile({shape.pos.x - half, shape.pos.y - half})
	max_tx, max_ty := world_to_tile({shape.pos.x + half, shape.pos.y + half})
	for ty in min_ty ..= max_ty {
		for tx in min_tx ..= max_tx {
			if !tile_is_blocked(m, tx, ty) {
				continue
			}
			if !tile_in_bounds(m, tx, ty) {
				return true
			}
			if shape_intersects_rect(shape, tile_rect(tx, ty)) {
				return true
			}
		}
	}
	return false
}

push_point_out_of_blocked_tiles :: proc(m: Tile_Map, pos: rl.Vector2, radius: f32) -> rl.Vector2 {
	if !tile_map_active(m) {
		return pos
	}

	p := pos
	max_x := f32(m.width) * TILE_SIZE - radius
	max_y := f32(m.height) * TILE_SIZE - radius
	p.x = clamp(p.x, radius, max(radius, max_x))
	p.y = clamp(p.y, radius, max(radius, max_y))

	cx, cy := world_to_tile(p)
	for ty in cy - 1 ..= cy + 1 {
		for tx in cx - 1 ..= cx + 1 {
			if !tile_in_bounds(m, tx, ty) || !m.blocked[tile_index(m, tx, ty)] {
				continue
			}
			r := tile_rect(tx, ty)
			closest_x := clamp(p.x, r.x, r.x + r.width)
			closest_y := clamp(p.y, r.y, r.y + r.height)
			dx := p.x - closest_x
			dy := p.y - closest_y
			dist_sq := dx * dx + dy * dy
			if dist_sq >= radius * radius {
				continue
			}
			if dist_sq < 1e-8 {
				// Center is inside the tile; push out along the shortest axis to an edge.
				left := p.x - r.x
				right := (r.x + r.width) - p.x
				top := p.y - r.y
				bottom := (r.y + r.height) - p.y
				m_edge := min(min(left, right), min(top, bottom))
				if m_edge == left {
					p.x = r.x - radius
				} else if m_edge == right {
					p.x = r.x + r.width + radius
				} else if m_edge == top {
					p.y = r.y - radius
				} else {
					p.y = r.y + r.height + radius
				}
			} else {
				dist := math.sqrt(dist_sq)
				push := radius - dist
				p.x += dx / dist * push
				p.y += dy / dist * push
			}
		}
	}

	p.x = clamp(p.x, radius, max(radius, max_x))
	p.y = clamp(p.y, radius, max(radius, max_y))
	return p
}

// Wide symmetrical 3-lane arena with flanking cover walls around the 3 control points.
init_arena_map :: proc(m: ^Tile_Map) {
	init_tile_map(m, MAP_DEFAULT_WIDTH, MAP_DEFAULT_HEIGHT)

	// West and East lane cover bastions (x = 20..22 and x = 49..51).
	set_tile_rect_blocked(m, 20, 6, 22, 11, true)
	set_tile_rect_blocked(m, 49, 6, 51, 11, true)
	set_tile_rect_blocked(m, 20, 22, 22, 27, true)
	set_tile_rect_blocked(m, 49, 22, 51, 27, true)

	// Outer flank pillars along the north and south corridors.
	set_tile_rect_blocked(m, 27, 3, 28, 4, true)
	set_tile_rect_blocked(m, 43, 3, 44, 4, true)
	set_tile_rect_blocked(m, 27, 29, 28, 30, true)
	set_tile_rect_blocked(m, 43, 29, 44, 30, true)

	// Center lane dividers between top/mid and mid/bottom control points.
	set_tile_rect_blocked(m, 35, 10, 36, 12, true)
	set_tile_rect_blocked(m, 35, 21, 36, 23, true)
}
