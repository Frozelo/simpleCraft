package game

import "core:math"
import rl "vendor:raylib"

delete_spatial_grid :: proc(grid: ^Spatial_Grid) {
	delete(grid.offsets)
	delete(grid.counts)
	delete(grid.cursor)
	delete(grid.entries)
	grid.width = 0
	grid.height = 0
	grid.built_len = -1
}

invalidate_spatial_grid :: proc(grid: ^Spatial_Grid) {
	grid.built_len = -1
}

spatial_grid_active :: proc(grid: Spatial_Grid, shape_count: int) -> bool {
	return grid.width > 0 && grid.height > 0 && grid.cell_size > 0 && grid.built_len == shape_count
}

spatial_cell_coords :: proc(grid: Spatial_Grid, pos: rl.Vector2) -> (int, int) {
	cx := clamp(int(math.floor(pos.x / grid.cell_size)), 0, grid.width - 1)
	cy := clamp(int(math.floor(pos.y / grid.cell_size)), 0, grid.height - 1)
	return cx, cy
}

spatial_cell_range :: proc(
	grid: Spatial_Grid,
	center: rl.Vector2,
	radius: f32,
) -> (
	min_cx, max_cx, min_cy, max_cy: int,
) {
	min_cx = clamp(int(math.floor((center.x - radius) / grid.cell_size)), 0, grid.width - 1)
	max_cx = clamp(int(math.floor((center.x + radius) / grid.cell_size)), 0, grid.width - 1)
	min_cy = clamp(int(math.floor((center.y - radius) / grid.cell_size)), 0, grid.height - 1)
	max_cy = clamp(int(math.floor((center.y + radius) / grid.cell_size)), 0, grid.height - 1)
	return
}

// Rebuilds the uniform spatial grid in O(n) using preallocated buffers.
rebuild_spatial_grid :: proc(grid: ^Spatial_Grid, shapes: []Shape, world_w, world_h: f32) {
	grid.cell_size = CELL_SIZE
	grid.world_w = max(world_w, CELL_SIZE)
	grid.world_h = max(world_h, CELL_SIZE)
	grid.width = max(1, int(math.ceil(grid.world_w / CELL_SIZE)))
	grid.height = max(1, int(math.ceil(grid.world_h / CELL_SIZE)))
	grid.built_len = len(shapes)

	num_cells := grid.width * grid.height
	resize(&grid.counts, num_cells)
	resize(&grid.cursor, num_cells)
	resize(&grid.offsets, num_cells + 1)
	resize(&grid.entries, len(shapes))

	for i in 0 ..< num_cells {
		grid.counts[i] = 0
	}

	for shape in shapes {
		cx, cy := spatial_cell_coords(grid^, shape.pos)
		grid.counts[cy * grid.width + cx] += 1
	}

	running := 0
	for i in 0 ..< num_cells {
		grid.offsets[i] = running
		grid.cursor[i] = running
		running += grid.counts[i]
	}
	grid.offsets[num_cells] = running

	for shape, i in shapes {
		cx, cy := spatial_cell_coords(grid^, shape.pos)
		cell := cy * grid.width + cx
		dst := grid.cursor[cell]
		grid.entries[dst] = i
		grid.cursor[cell] = dst + 1
	}
}

spatial_query_indices :: proc(
	grid: Spatial_Grid,
	center: rl.Vector2,
	radius: f32,
	out: ^[dynamic]int,
) {
	clear(out)
	if grid.width <= 0 || grid.height <= 0 || len(grid.entries) == 0 {
		return
	}

	min_cx, max_cx, min_cy, max_cy := spatial_cell_range(grid, center, radius)
	for cy in min_cy ..= max_cy {
		row := cy * grid.width
		for cx in min_cx ..= max_cx {
			cell := row + cx
			start := grid.offsets[cell]
			end := grid.offsets[cell + 1]
			for idx in grid.entries[start:end] {
				append(out, idx)
			}
		}
	}
}
