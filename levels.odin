package game

import rl "vendor:raylib"

Level_Definition :: struct {
	id:          Level_Id,
	name:        string,
	subtitle:    string,
	description: string,
	player_base: rl.Vector2,
	ai_base:     rl.Vector2,
	point_count: int,
}

LEVEL_DEFINITIONS := [Level_Id]Level_Definition {
	.Arena = {
		id          = .Arena,
		name        = "Three-Lane Arena",
		subtitle    = "Balanced Classic",
		description = "Wide 3-lane valley, 3 control points, deep flanks.",
		player_base = {176, 544},
		ai_base     = {2128, 544},
		point_count = 3,
	},
	.Twin_Bridges = {
		id          = .Twin_Bridges,
		name        = "Twin Bridges",
		subtitle    = "Choke-Point Siege",
		description = "Wide canyon split with 2 bridges and 4 points.",
		player_base = {176, 544},
		ai_base     = {2128, 544},
		point_count = 4,
	},
	.Crossroads = {
		id          = .Crossroads,
		name        = "Crossroads Fortress",
		subtitle    = "Diagonal Citadel",
		description = "Far corner bases fighting over a 4-gate central keep.",
		player_base = {192, 896},
		ai_base     = {2112, 192},
		point_count = 3,
	},
}

// Wide fortified canyon with two bridge crossings and flanking staging bastions.
init_twin_bridges_map :: proc(m: ^Tile_Map) {
	init_tile_map(m, MAP_DEFAULT_WIDTH, MAP_DEFAULT_HEIGHT)

	// Central vertical canyon split leaving North (y = 6..10) and South (y = 23..27) bridges.
	set_tile_rect_blocked(m, 34, 0, 37, 5, true)
	set_tile_rect_blocked(m, 34, 11, 37, 22, true)
	set_tile_rect_blocked(m, 34, 28, 37, 33, true)

	// West and East staging cover walls.
	set_tile_rect_blocked(m, 16, 13, 18, 20, true)
	set_tile_rect_blocked(m, 53, 13, 55, 20, true)

	// Bridge approach bunkers.
	set_tile_rect_blocked(m, 25, 2, 26, 4, true)
	set_tile_rect_blocked(m, 45, 2, 46, 4, true)
	set_tile_rect_blocked(m, 25, 29, 26, 31, true)
	set_tile_rect_blocked(m, 45, 29, 46, 31, true)
}

// Wide diagonal corner map with a walled 4-gate central citadel and flank ridges.
init_crossroads_map :: proc(m: ^Tile_Map) {
	init_tile_map(m, MAP_DEFAULT_WIDTH, MAP_DEFAULT_HEIGHT)

	// Central citadel 4 corner brackets around center (x = 28..43, y = 10..23).
	set_tile_rect_blocked(m, 28, 10, 32, 11, true)
	set_tile_rect_blocked(m, 28, 10, 29, 14, true)

	set_tile_rect_blocked(m, 39, 10, 43, 11, true)
	set_tile_rect_blocked(m, 42, 10, 43, 14, true)

	set_tile_rect_blocked(m, 28, 22, 32, 23, true)
	set_tile_rect_blocked(m, 28, 19, 29, 23, true)

	set_tile_rect_blocked(m, 39, 22, 43, 23, true)
	set_tile_rect_blocked(m, 42, 19, 43, 23, true)

	// Diagonal flank cover walls.
	set_tile_rect_blocked(m, 12, 16, 15, 18, true)
	set_tile_rect_blocked(m, 56, 15, 59, 17, true)
	set_tile_rect_blocked(m, 21, 5, 23, 7, true)
	set_tile_rect_blocked(m, 48, 26, 50, 28, true)
}

init_level_map :: proc(m: ^Tile_Map, level: Level_Id) {
	switch level {
	case .Arena:
		init_arena_map(m)
	case .Twin_Bridges:
		init_twin_bridges_map(m)
	case .Crossroads:
		init_crossroads_map(m)
	}
}

level_control_point_positions :: proc(level: Level_Id) -> ([4]rl.Vector2, int) {
	switch level {
	case .Arena:
		return {{1152, 208}, {1152, 544}, {1152, 880}, {}}, 3
	case .Twin_Bridges:
		return {{832, 544}, {1472, 544}, {1152, 272}, {1152, 816}}, 4
	case .Crossroads:
		return {{1152, 544}, {384, 240}, {1920, 848}, {}}, 3
	}
	return {}, 0
}

spawn_level_scenario :: proc(game: ^Game, level: Level_Id) {
	init_level_map(&game.tile_map, level)

	cp_positions, cp_count := level_control_point_positions(level)
	for i in 0 ..< cp_count {
		append(&game.control_points, Control_Point{pos = cp_positions[i], radius = CONTROL_POINT_RADIUS})
	}

	switch level {
	case .Arena:
		init_base(game, .Player, {176, 544}, {360, 544})
		init_base(game, .AI, {2128, 544}, {1944, 544})

		player_squares := [3]rl.Vector2{{336, 480}, {336, 544}, {336, 608}}
		for pos in player_squares {
			add_shape_for_team(game, .Square, .Player, pos)
		}
		player_triangles := [2]rl.Vector2{{280, 512}, {280, 576}}
		for pos in player_triangles {
			add_shape_for_team(game, .Triangle, .Player, pos)
		}

		ai_circles := [3]rl.Vector2{{1968, 480}, {1968, 544}, {1968, 608}}
		for pos in ai_circles {
			add_shape_for_team(game, .Circle, .AI, pos)
		}
		ai_triangles := [2]rl.Vector2{{2024, 512}, {2024, 576}}
		for pos in ai_triangles {
			add_shape_for_team(game, .Triangle, .AI, pos)
		}

	case .Twin_Bridges:
		init_base(game, .Player, {176, 544}, {348, 544})
		init_base(game, .AI, {2128, 544}, {1956, 544})

		player_squares := [2]rl.Vector2{{320, 480}, {320, 608}}
		for pos in player_squares {
			add_shape_for_team(game, .Square, .Player, pos)
		}
		add_shape_for_team(game, .Circle, .Player, {348, 544})
		player_triangles := [3]rl.Vector2{{272, 472}, {272, 544}, {272, 616}}
		for pos in player_triangles {
			add_shape_for_team(game, .Triangle, .Player, pos)
		}

		ai_circles := [2]rl.Vector2{{1984, 480}, {1984, 608}}
		for pos in ai_circles {
			add_shape_for_team(game, .Circle, .AI, pos)
		}
		add_shape_for_team(game, .Square, .AI, {1956, 544})
		ai_triangles := [3]rl.Vector2{{2032, 472}, {2032, 544}, {2032, 616}}
		for pos in ai_triangles {
			add_shape_for_team(game, .Triangle, .AI, pos)
		}

	case .Crossroads:
		init_base(game, .Player, {192, 896}, {368, 768})
		init_base(game, .AI, {2112, 192}, {1936, 320})

		player_squares := [3]rl.Vector2{{340, 816}, {376, 848}, {304, 784}}
		for pos in player_squares {
			add_shape_for_team(game, .Square, .Player, pos)
		}
		player_circles := [2]rl.Vector2{{364, 768}, {400, 800}}
		for pos in player_circles {
			add_shape_for_team(game, .Circle, .Player, pos)
		}
		player_triangles := [2]rl.Vector2{{260, 772}, {316, 868}}
		for pos in player_triangles {
			add_shape_for_team(game, .Triangle, .Player, pos)
		}

		ai_circles := [3]rl.Vector2{{1964, 272}, {1928, 240}, {2000, 304}}
		for pos in ai_circles {
			add_shape_for_team(game, .Circle, .AI, pos)
		}
		ai_squares := [2]rl.Vector2{{1940, 320}, {1904, 288}}
		for pos in ai_squares {
			add_shape_for_team(game, .Square, .AI, pos)
		}
		ai_triangles := [2]rl.Vector2{{2044, 316}, {1988, 220}}
		for pos in ai_triangles {
			add_shape_for_team(game, .Triangle, .AI, pos)
		}
	}
}

next_level_id :: proc(level: Level_Id) -> (Level_Id, bool) {
	switch level {
	case .Arena:
		return .Twin_Bridges, true
	case .Twin_Bridges:
		return .Crossroads, true
	case .Crossroads:
		return .Arena, false
	}
	return .Arena, false
}
