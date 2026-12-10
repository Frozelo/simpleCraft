package game

import "core:math"
import "core:math/rand"
import "core:testing"
import "core:time"
import rl "vendor:raylib"

@(test)
test_add_shape :: proc(t: ^testing.T) {
	game: Game
	defer delete(game.shapes)

	square_pos := rl.Vector2{12, 34}
	circle_pos := rl.Vector2{56, 78}
	add_shape(&game, .Square, square_pos)
	add_shape(&game, .Circle, circle_pos)

	if !testing.expect_value(t, len(game.shapes), 2) {
		return
	}
	testing.expect_value(t, game.shapes[0].shape_type, Shape_Type.Square)
	testing.expect_value(t, game.shapes[0].team, Team.Player)
	testing.expect_value(t, game.shapes[0].pos, square_pos)
	testing.expect_value(t, game.shapes[1].shape_type, Shape_Type.Circle)
	testing.expect_value(t, game.shapes[1].team, Team.AI)
	testing.expect_value(t, game.shapes[1].pos, circle_pos)
}

@(test)
test_add_shape_rejects_overlap :: proc(t: ^testing.T) {
	game: Game
	defer delete(game.shapes)

	add_shape(&game, .Square, {0, 0})
	add_shape(&game, .Square, {10, 0})
	add_shape(&game, .Circle, {0, 0})
	testing.expect_value(t, len(game.shapes), 1)

	// Squares of size 20 that only share an edge do not overlap.
	add_shape(&game, .Square, {20, 0})
	testing.expect_value(t, len(game.shapes), 2)

	add_shape(&game, .Circle, {100, 0})
	testing.expect_value(t, len(game.shapes), 3)
	testing.expect_value(t, game.notice_remaining, NOTICE_DURATION)
}

@(test)
test_placement_notice_fades_out :: proc(t: ^testing.T) {
	game: Game
	defer delete(game.shapes)

	add_shape(&game, .Square, {0, 0})
	add_shape(&game, .Square, {0, 0})
	testing.expect_value(t, notice_alpha(game.notice_remaining), f32(1))

	advance_notice(&game, NOTICE_DURATION - NOTICE_FADE)
	testing.expect_value(t, notice_alpha(game.notice_remaining), f32(1))

	advance_notice(&game, NOTICE_FADE / 2)
	testing.expect_value(t, notice_alpha(game.notice_remaining), f32(0.5))

	advance_notice(&game, NOTICE_FADE)
	testing.expect_value(t, game.notice_remaining, f32(0))
	testing.expect_value(t, notice_alpha(game.notice_remaining), f32(0))
}

@(test)
test_shapes_overlap :: proc(t: ^testing.T) {
	square :: proc(pos: rl.Vector2) -> Shape {
		return {shape_type = .Square, pos = pos}
	}
	circle :: proc(pos: rl.Vector2) -> Shape {
		return {shape_type = .Circle, pos = pos}
	}

	testing.expect(t, shapes_overlap(square({0, 0}), square({10, 0})))
	testing.expect(t, !shapes_overlap(square({0, 0}), square({20, 0})))
	testing.expect(t, shapes_overlap(circle({0, 0}), circle({20, 0})))
	testing.expect(t, !shapes_overlap(circle({0, 0}), circle({21, 0})))
	testing.expect(t, shapes_overlap(square({0, 0}), circle({15, 0})))
	testing.expect(t, shapes_overlap(circle({15, 0}), square({0, 0})))
	testing.expect(t, !shapes_overlap(square({0, 0}), circle({30, 0})))
}

@(test)
test_team_color :: proc(t: ^testing.T) {
	testing.expect_value(t, TEAM_COLOR[.Player], rl.GREEN)
	testing.expect_value(t, TEAM_COLOR[.AI], rl.BLUE)
}

@(test)
test_shape_geometry :: proc(t: ^testing.T) {
	position := rl.Vector2{20, 20}
	corner := rl.Vector2{29, 29}
	testing.expect(
		t,
		shape_contains_point(Shape{shape_type = .Square, pos = position}, corner),
		"square should contain a point near its corner",
	)
	testing.expect(
		t,
		!shape_contains_point(Shape{shape_type = .Circle, pos = position}, corner),
		"circle should not contain a point outside its radius",
	)
	testing.expect(
		t,
		shape_contains_point(Shape{shape_type = .Triangle, pos = position}, position),
		"triangle should contain its center",
	)
}

@(test)
test_triangle_vertices_from_center :: proc(t: ^testing.T) {
	center := rl.Vector2{40, 50}
	size: f32 = 30
	v1, v2, v3 := triangle_vertices(center, size)

	centroid := rl.Vector2 {
		(v1.x + v2.x + v3.x) / 3,
		(v1.y + v2.y + v3.y) / 3,
	}
	testing.expect(t, abs(centroid.x - center.x) < 0.001)
	testing.expect(t, abs(centroid.y - center.y) < 0.001)
	testing.expect(t, abs(rl.Vector2Distance(v1, v2) - size) < 0.001)
	testing.expect(t, abs(rl.Vector2Distance(v2, v3) - size) < 0.001)
	testing.expect(t, abs(rl.Vector2Distance(v3, v1) - size) < 0.001)
	testing.expect(t, v1.y < center.y, "top vertex is above the center")
	testing.expect(t, v2.x < center.x)
	testing.expect(t, v3.x > center.x)
}

@(test)
test_triangle_overlap :: proc(t: ^testing.T) {
	triangle :: proc(pos: rl.Vector2) -> Shape {
		return {shape_type = .Triangle, pos = pos}
	}
	square :: proc(pos: rl.Vector2) -> Shape {
		return {shape_type = .Square, pos = pos}
	}

	testing.expect(t, shapes_overlap(triangle({0, 0}), triangle({0, 0})))
	testing.expect(t, !shapes_overlap(triangle({0, 0}), triangle({80, 0})))
	testing.expect(t, shapes_overlap(triangle({0, 0}), square({0, 0})))
	testing.expect(t, shapes_overlap(square({0, 0}), triangle({0, 0})))
	testing.expect(t, !shapes_overlap(square({0, 0}), triangle({80, 0})))
}

@(test)
test_click_selects_topmost_shape_and_empty_click_clears_selection :: proc(t: ^testing.T) {
	position := rl.Vector2{25, 25}
	game := Game {
		shapes = make([dynamic]Shape, 2),
	}
	defer delete(game.shapes)
	game.shapes[0] = {shape_type = .Square, team = .Player, pos = position}
	game.shapes[1] = {shape_type = .Circle, team = .Player, pos = position}

	release_selection(&game, position, position, 1)
	testing.expect(t, !game.shapes[0].selected)
	testing.expect(t, game.shapes[1].selected)
	testing.expect(t, game.has_last_click)
	testing.expect(t, !game.selecting)

	empty := rl.Vector2{100, 100}
	release_selection(&game, empty, empty, 2)
	testing.expect(t, !game.shapes[0].selected)
	testing.expect(t, !game.shapes[1].selected)
	testing.expect(t, !game.has_last_click)
}

@(test)
test_enemy_shapes_cannot_be_selected_moved_or_deleted :: proc(t: ^testing.T) {
	position := rl.Vector2{20, 20}
	game := Game {
		shapes = make([dynamic]Shape, 3),
	}
	defer delete(game.shapes)
	game.shapes[0] = {shape_type = .Square, team = .Player, pos = position}
	game.shapes[1] = {shape_type = .Circle, team = .AI, pos = position}
	game.shapes[2] = {shape_type = .Square, team = .AI, pos = {60, 60}}

	release_selection(&game, position, position, 1)
	testing.expect(t, game.shapes[0].selected)
	testing.expect(t, !game.shapes[1].selected)

	select_shapes(&game, {x = 0, y = 0, width = 100, height = 100}, false)
	testing.expect(t, game.shapes[0].selected)
	testing.expect(t, !game.shapes[1].selected)
	testing.expect(t, !game.shapes[2].selected)

	select_all_shapes_of_type(&game, .Square)
	testing.expect(t, game.shapes[0].selected)
	testing.expect(t, !game.shapes[2].selected)

	// Even inconsistent selection state must not allow commands to affect an enemy.
	game.shapes[1].selected = true
	game.shapes[2].selected = true
	target := rl.Vector2{100, 100}
	move_selected_shapes(&game, target)
	advance_shapes(&game, 0.25)
	testing.expect_value(t, game.shapes[1].target, rl.Vector2{})
	testing.expect_value(t, game.shapes[1].pos, position)
	testing.expect_value(t, game.shapes[2].target, rl.Vector2{})
	testing.expect_value(t, game.shapes[2].pos, rl.Vector2{60, 60})

	delete_selected_shapes(&game)
	if !testing.expect_value(t, len(game.shapes), 2) {
		return
	}
	testing.expect_value(t, game.shapes[0].team, Team.AI)
	testing.expect_value(t, game.shapes[1].team, Team.AI)
}

@(test)
test_double_click_selects_all_shapes_of_same_type :: proc(t: ^testing.T) {
	position := rl.Vector2{20, 20}
	game := Game {
		shapes = make([dynamic]Shape, 3),
	}
	defer delete(game.shapes)
	game.shapes[0] = {shape_type = .Square, team = .Player, pos = position}
	game.shapes[1] = {shape_type = .Square, team = .Player, pos = {60, 60}}
	game.shapes[2] = {shape_type = .Circle, team = .AI, pos = {100, 100}}

	release_selection(&game, position, position, 1)
	release_selection(&game, position, position, 1 + DOUBLE_CLICK_INTERVAL / 2)
	testing.expect(t, game.shapes[0].selected)
	testing.expect(t, game.shapes[1].selected)
	testing.expect(t, !game.shapes[2].selected)
	testing.expect(t, !game.has_last_click)

	release_selection(&game, position, position, 2)
	testing.expect(t, game.has_last_click)
	testing.expect(t, !game.shapes[1].selected)
}

@(test)
test_drag_selects_intersecting_shapes_and_resets_click :: proc(t: ^testing.T) {
	game := Game {
		shapes = make([dynamic]Shape, 3),
		has_last_click = true,
	}
	defer delete(game.shapes)
	game.shapes[0] = {shape_type = .Square, team = .Player, pos = {20, 20}}
	game.shapes[1] = {shape_type = .Circle, team = .Player, pos = {45, 45}}
	game.shapes[2] = {shape_type = .Square, team = .Player, pos = {100, 100}, selected = true}

	release_selection(&game, {50, 50}, {10, 10}, 1)
	testing.expect(t, game.shapes[0].selected)
	testing.expect(t, game.shapes[1].selected)
	testing.expect(t, !game.shapes[2].selected)
	testing.expect(t, !game.has_last_click)
	testing.expect(t, !game.selecting)
}

@(test)
test_movement_at_threshold_remains_click :: proc(t: ^testing.T) {
	game := Game {
		shapes = make([dynamic]Shape, 1),
	}
	defer delete(game.shapes)
	game.shapes[0] = {shape_type = .Square, team = .Player, pos = {10, 10}}

	release_selection(&game, {10, 10}, {15, 10}, 1)
	testing.expect(t, game.shapes[0].selected)
	testing.expect(t, game.has_last_click)
}

@(test)
test_delete_selected_shapes :: proc(t: ^testing.T) {
	kept := Shape{shape_type = .Circle, team = .Player, pos = {30, 30}}
	game := Game {
		shapes = make([dynamic]Shape, 3),
		has_last_click = true,
	}
	defer delete(game.shapes)
	game.shapes[0] = {shape_type = .Square, team = .Player, selected = true}
	game.shapes[1] = kept
	game.shapes[2] = {shape_type = .Circle, team = .Player, selected = true}

	delete_selected_shapes(&game)
	if !testing.expect_value(t, len(game.shapes), 1) {
		return
	}
	testing.expect_value(t, game.shapes[0], kept)
	testing.expect(t, !game.has_last_click)
}

@(test)
test_move_selected_shapes_sets_individual_targets :: proc(t: ^testing.T) {
	game := Game {
		shapes = make([dynamic]Shape, 3),
	}
	defer delete(game.shapes)
	game.shapes[0] = {shape_type = .Square, team = .Player, pos = {10, 0}, selected = true}
	game.shapes[1] = {shape_type = .Circle, team = .Player, pos = {20, 0}, selected = true}
	game.shapes[2] = {shape_type = .Square, team = .Player, pos = {30, 0}}

	click := rl.Vector2{100, 50}
	move_selected_shapes(&game, click)

	center := rl.Vector2{}
	for i in 0 ..< 2 {
		center.x += game.shapes[i].target.x
		center.y += game.shapes[i].target.y
		testing.expect(t, game.shapes[i].is_moving)
		testing.expect_value(t, game.shapes[i].pos.x, f32((i + 1) * 10))
	}
	center.x /= 2
	center.y /= 2
	testing.expect(t, abs(center.x - click.x) < 0.01)
	testing.expect(t, abs(center.y - click.y) < 0.01)

	min_dist := (SHAPE_DEFINITIONS[.Square].size + SHAPE_DEFINITIONS[.Circle].size) / 2 + CLUSTER_GAP
	dist := rl.Vector2Distance(game.shapes[0].target, game.shapes[1].target)
	testing.expect(t, dist + 0.01 >= min_dist)
	testing.expect_value(t, game.shapes[2].target, rl.Vector2{})
	testing.expect(t, !game.shapes[2].is_moving)

	kept_target := game.shapes[0].target
	other_target := game.shapes[1].target
	game.shapes[0].selected = false
	game.shapes[1].selected = false
	move_selected_shapes(&game, {200, 0})
	testing.expect_value(t, game.shapes[0].target, kept_target)
	testing.expect_value(t, game.shapes[1].target, other_target)

	game.shapes[1].selected = true
	new_click := rl.Vector2{200, 0}
	move_selected_shapes(&game, new_click)
	testing.expect_value(t, game.shapes[0].target, kept_target)
	testing.expect_value(t, game.shapes[1].target, new_click)
}

@(test)
test_advance_shapes_uses_frame_time_and_stops_at_target :: proc(t: ^testing.T) {
	game := Game {
		shapes = make([dynamic]Shape, 1),
	}
	defer delete(game.shapes)
	game.shapes[0] = {shape_type = .Square, team = .Player, target = {200, 0}, is_moving = true}

	advance_shapes(&game, 0.25)
	testing.expect_value(t, game.shapes[0].pos, rl.Vector2{50, 0})
	testing.expect(t, game.shapes[0].is_moving)

	advance_shapes(&game, 0.5)
	testing.expect_value(t, game.shapes[0].pos, rl.Vector2{150, 0})
	testing.expect(t, game.shapes[0].is_moving)

	advance_shapes(&game, 1)
	testing.expect_value(t, game.shapes[0].pos, game.shapes[0].target)
	testing.expect(t, !game.shapes[0].is_moving)

	advance_shapes(&game, 1)
	testing.expect_value(t, game.shapes[0].pos, game.shapes[0].target)
}

@(test)
test_advance_shapes_has_same_speed_diagonally :: proc(t: ^testing.T) {
	game := Game {
		shapes = make([dynamic]Shape, 1),
	}
	defer delete(game.shapes)
	game.shapes[0] = {shape_type = .Circle, team = .Player, target = {72, 96}, is_moving = true}

	advance_shapes(&game, 0.5)
	testing.expect_value(t, game.shapes[0].pos, rl.Vector2{36, 48})
	testing.expect(t, game.shapes[0].is_moving)
}

@(test)
test_move_selected_shape_to_its_current_position_stops_it :: proc(t: ^testing.T) {
	position := rl.Vector2{10, 20}
	game := Game {
		shapes = make([dynamic]Shape, 1),
	}
	defer delete(game.shapes)
	game.shapes[0] = {
		team = .Player,
		pos = position,
		target = {100, 0},
		selected = true,
		is_moving = true,
	}

	move_selected_shapes(&game, position)
	testing.expect_value(t, game.shapes[0].pos, position)
	testing.expect_value(t, game.shapes[0].target, position)
	testing.expect(t, !game.shapes[0].is_moving)
}

@(test)
test_selection_rect_for_click_uses_cursor_point :: proc(t: ^testing.T) {
	position := rl.Vector2{12, 34}
	rect := selection_rect(position, position)
	testing.expect_value(t, rect.x, position.x)
	testing.expect_value(t, rect.y, position.y)
	testing.expect_value(t, rect.width, f32(1))
	testing.expect_value(t, rect.height, f32(1))
}

@(test)
test_double_click_tracks_moving_shape :: proc(t: ^testing.T) {
	game := Game{shapes = make([dynamic]Shape, 2)}
	defer delete(game.shapes)
	game.shapes[0] = {
		team = .Player,
		pos = {20, 20},
		target = {200, 20},
		is_moving = true,
	}
	game.shapes[1] = {team = .Player, pos = {100, 100}}

	select_clicked_shape(&game, game.shapes[0].pos, 1, false)
	advance_shapes(&game, 0.1)
	select_clicked_shape(&game, game.shapes[0].pos, 1.1, false)
	testing.expect(t, game.shapes[1].selected, "double click should track the same moving shape")
}

@(test)
test_clicking_different_shape_at_same_position_is_not_double_click :: proc(t: ^testing.T) {
	game := Game{shapes = make([dynamic]Shape, 2)}
	defer delete(game.shapes)
	game.shapes[0] = {team = .Player, pos = {20, 20}}
	game.shapes[1] = {team = .Player, pos = {100, 100}}

	select_clicked_shape(&game, {20, 20}, 1, false)
	game.shapes[0].pos = {60, 60}
	game.shapes[1].pos = {20, 20}
	select_clicked_shape(&game, {20, 20}, 1.1, false)
	testing.expect(t, !game.shapes[0].selected)
	testing.expect(t, game.shapes[1].selected)
	testing.expect(t, game.has_last_click)
}

@(test)
test_delete_selected_shapes_preserves_survivor_order :: proc(t: ^testing.T) {
	game := Game{shapes = make([dynamic]Shape, 6)}
	defer delete(game.shapes)
	for &shape, i in game.shapes {
		shape = {team = .Player, pos = {f32(i), 0}, selected = i % 2 == 0}
	}
	game.shapes[2].team = .AI
	kept := [4]Shape{game.shapes[1], game.shapes[2], game.shapes[3], game.shapes[5]}

	delete_selected_shapes(&game)
	if !testing.expect_value(t, len(game.shapes), len(kept)) {
		return
	}
	for shape, i in game.shapes {
		testing.expect_value(t, shape, kept[i])
	}
	clear_selection(&game)
	delete_selected_shapes(&game)
	testing.expect_value(t, len(game.shapes), len(kept))

	for &shape in game.shapes {
		shape.team = .Player
		shape.selected = true
	}
	delete_selected_shapes(&game)
	testing.expect_value(t, len(game.shapes), 0)
	delete_selected_shapes(&game)
	testing.expect_value(t, len(game.shapes), 0)
}

@(test)
test_add_shape_assigns_ids_in_creation_order :: proc(t: ^testing.T) {
	game: Game
	defer delete_game(&game)

	add_shape(&game, .Square, {0, 0})
	add_shape(&game, .Square, {0, 0})
	add_shape(&game, .Circle, {100, 0})

	if !testing.expect_value(t, len(game.shapes), 2) {
		return
	}
	testing.expect_value(t, game.shapes[0].id, u32(1))
	testing.expect_value(t, game.shapes[1].id, u32(2))
	testing.expect_value(t, game.next_shape_id, u32(2))
}

@(test)
test_set_control_group_replaces_members_with_selection :: proc(t: ^testing.T) {
	game := Game {
		shapes = make([dynamic]Shape, 4),
	}
	defer delete_game(&game)
	game.shapes[0] = {id = 1, team = .Player, selected = true}
	game.shapes[1] = {id = 2, team = .AI, selected = true}
	game.shapes[2] = {id = 3, team = .Player}
	game.shapes[3] = {id = 4, team = .Player, selected = true}

	set_control_group(&game, .One)
	set_control_group(&game, .Two)
	if !testing.expect_value(t, len(game.groups[.One]), 2) {
		return
	}
	testing.expect_value(t, game.groups[.One][0], u32(1))
	testing.expect_value(t, game.groups[.One][1], u32(4))

	clear_selection(&game)
	game.shapes[2].selected = true
	set_control_group(&game, .One)
	if !testing.expect_value(t, len(game.groups[.One]), 1) {
		return
	}
	testing.expect_value(t, game.groups[.One][0], u32(3))
	testing.expect_value(t, len(game.groups[.Two]), 2)
	testing.expect_value(t, game.groups[.Two][0], u32(1))
	testing.expect_value(t, game.groups[.Two][1], u32(4))

	clear_selection(&game)
	set_control_group(&game, .One)
	testing.expect_value(t, len(game.groups[.One]), 0)
	testing.expect_value(t, len(game.groups[.Two]), 2)
}

@(test)
test_shift_selection_adds_without_clearing :: proc(t: ^testing.T) {
	game := Game {
		shapes = make([dynamic]Shape, 4),
	}
	defer delete(game.shapes)
	game.shapes[0] = {shape_type = .Square, team = .Player, pos = {20, 20}, selected = true}
	game.shapes[1] = {shape_type = .Circle, team = .Player, pos = {80, 20}}
	game.shapes[2] = {shape_type = .Square, team = .Player, pos = {200, 20}}
	game.shapes[3] = {shape_type = .Circle, team = .AI, pos = {80, 20}}

	select_shapes(&game, {x = 60, y = 0, width = 40, height = 40}, true)
	testing.expect(t, game.shapes[0].selected)
	testing.expect(t, game.shapes[1].selected)
	testing.expect(t, !game.shapes[2].selected)
	testing.expect(t, !game.shapes[3].selected)

	select_clicked_shape(&game, {200, 20}, 1, true)
	testing.expect(t, game.shapes[0].selected)
	testing.expect(t, game.shapes[2].selected)

	select_clicked_shape(&game, {0, 0}, 2, true)
	testing.expect(t, game.shapes[0].selected)

	select_shapes(&game, {x = 60, y = 0, width = 40, height = 40}, false)
	testing.expect(t, !game.shapes[0].selected)
	testing.expect(t, game.shapes[1].selected)
	testing.expect(t, !game.shapes[2].selected)
}

@(test)
test_shift_double_click_adds_same_type :: proc(t: ^testing.T) {
	game := Game {
		shapes = make([dynamic]Shape, 3),
	}
	defer delete(game.shapes)
	game.shapes[0] = {shape_type = .Square, team = .Player, pos = {20, 20}}
	game.shapes[1] = {shape_type = .Square, team = .Player, pos = {80, 20}}
	game.shapes[2] = {shape_type = .Circle, team = .Player, pos = {140, 20}, selected = true}

	select_clicked_shape(&game, {20, 20}, 1, true)
	select_clicked_shape(&game, {20, 20}, 1.1, true)
	testing.expect(t, game.shapes[0].selected)
	testing.expect(t, game.shapes[1].selected)
	testing.expect(t, game.shapes[2].selected)
	testing.expect(t, !game.has_last_click)
}

@(test)
test_select_control_group_replaces_selection :: proc(t: ^testing.T) {
	game := Game {
		shapes         = make([dynamic]Shape, 3),
		has_last_click = true,
	}
	defer delete_game(&game)
	game.shapes[0] = {id = 1, team = .Player}
	game.shapes[1] = {id = 2, team = .Player, selected = true}
	game.shapes[2] = {id = 3, team = .Player, selected = true}
	append(&game.groups[.Four], 1)
	append(&game.groups[.Four], 3)

	select_control_group(&game, .Four)
	testing.expect(t, game.shapes[0].selected)
	testing.expect(t, !game.shapes[1].selected)
	testing.expect(t, game.shapes[2].selected)
	testing.expect(t, !game.has_last_click)

	game.shapes[1].selected = true
	game.has_last_click = true
	select_control_group(&game, .Nine)
	testing.expect(t, game.shapes[1].selected)
	testing.expect(t, game.has_last_click)
}

@(test)
test_delete_selected_shape_drops_its_id_from_every_control_group :: proc(t: ^testing.T) {
	game := Game {
		shapes = make([dynamic]Shape, 3),
	}
	defer delete_game(&game)
	game.shapes[0] = {id = 1, team = .Player, selected = true}
	game.shapes[1] = {id = 2, team = .Player, selected = true}
	game.shapes[2] = {id = 3, team = .Player}
	set_control_group(&game, .One)
	set_control_group(&game, .Two)

	game.shapes[0].selected = false
	delete_selected_shapes(&game)

	if !testing.expect_value(t, len(game.shapes), 2) {
		return
	}
	testing.expect_value(t, game.shapes[0].id, u32(1))
	testing.expect_value(t, game.shapes[1].id, u32(3))
	for group in Control_Group {
		if group == .One || group == .Two {
			testing.expect_value(t, len(game.groups[group]), 1)
			testing.expect_value(t, game.groups[group][0], u32(1))
			continue
		}
		testing.expect_value(t, len(game.groups[group]), 0)
	}

	select_control_group(&game, .One)
	testing.expect(t, game.shapes[0].selected)
	testing.expect(t, !game.shapes[1].selected)
}

@(test)
test_control_group_entries_skip_empty_groups :: proc(t: ^testing.T) {
	game: Game
	defer delete_game(&game)
	append(&game.groups[.Three], 1)
	append(&game.groups[.One], 7, 8)
	append(&game.groups[.Nine], 4)

	entries := control_group_entries(&game)
	defer delete(entries)
	if !testing.expect_value(t, len(entries), 3) {
		return
	}
	testing.expect_value(t, entries[0].group, Control_Group.One)
	testing.expect_value(t, entries[0].count, 2)
	testing.expect_value(t, entries[1].group, Control_Group.Three)
	testing.expect_value(t, entries[1].count, 1)
	testing.expect_value(t, entries[2].group, Control_Group.Nine)
	testing.expect_value(t, entries[2].count, 1)
}

@(test)
test_control_group_chips_wrap_before_reserved_edge :: proc(t: ^testing.T) {
	entries := []Control_Group_Entry {
		{group = .One, count = 4},
		{group = .Two, count = 1},
		{group = .Nine, count = 12},
	}
	widths := []i32{30, 30, 30}
	screen_height: i32 = 200
	reserved_right: i32 = 100

	chips := layout_control_group_chips(entries, widths, 1280, screen_height, reserved_right)
	defer delete(chips)
	if !testing.expect_value(t, len(chips), 3) {
		return
	}

	y0 := screen_height - CONTROL_GROUP_HUD_MARGIN - CONTROL_GROUP_HUD_CHIP_HEIGHT
	testing.expect_value(t, chips[0].x, i32(CONTROL_GROUP_HUD_MARGIN))
	testing.expect_value(t, chips[0].y, y0)
	testing.expect_value(t, chips[0].height, i32(CONTROL_GROUP_HUD_CHIP_HEIGHT))
	testing.expect_value(t, chips[1].y, y0)
	testing.expect(t, chips[1].x > chips[0].x)
	testing.expect_value(t, chips[2].x, i32(CONTROL_GROUP_HUD_MARGIN))
	testing.expect_value(
		t,
		chips[2].y,
		y0 - CONTROL_GROUP_HUD_CHIP_HEIGHT - CONTROL_GROUP_HUD_GAP,
	)

	for chip in chips[:2] {
		testing.expect(t, chip.x + chip.width <= reserved_right)
	}
}

@(test)
test_dominant_shape_type_picks_the_most_common_member :: proc(t: ^testing.T) {
	game := Game {
		shapes = make([dynamic]Shape, 4),
	}
	defer delete_game(&game)
	game.shapes[0] = {id = 1, shape_type = .Square}
	game.shapes[1] = {id = 2, shape_type = .Circle}
	game.shapes[2] = {id = 3, shape_type = .Square}
	game.shapes[3] = {id = 4, shape_type = .Triangle}
	append(&game.groups[.One], 1, 2, 3, 4)
	append(&game.groups[.Two], 2, 4)

	shape_type, ok := dominant_shape_type(&game, game.groups[.One][:])
	testing.expect(t, ok)
	testing.expect_value(t, shape_type, Shape_Type.Square)

	shape_type, ok = dominant_shape_type(&game, game.groups[.Two][:])
	testing.expect(t, ok)
	testing.expect_value(t, shape_type, Shape_Type.Circle)

	// Equal counts keep the earlier Shape_Type.
	append(&game.groups[.Three], 2, 4)
	game.shapes[1].shape_type = .Square
	shape_type, ok = dominant_shape_type(&game, game.groups[.Three][:])
	testing.expect(t, ok)
	testing.expect_value(t, shape_type, Shape_Type.Square)

	shape_type, ok = dominant_shape_type(&game, game.groups[.Nine][:])
	testing.expect(t, !ok)
	testing.expect_value(t, shape_type, Shape_Type.Square)
}

@(test)
test_fixed_timestep_accumulator_clamps_and_steps :: proc(t: ^testing.T) {
	game: Game
	init_game(&game)
	defer delete_game(&game)

	unit := make_shape(.Square, .Player, {}, id = 1)
	unit.target = {600, 0}
	unit.is_moving = true
	unit.order = .Move
	append(&game.shapes, unit)

	testing.expect_value(t, advance_frame(&game, 0), 0)
	testing.expect_value(t, game.tick, u64(0))

	// Half a tick stays in the accumulator without stepping yet.
	testing.expect_value(t, advance_frame(&game, FIXED_DT * 0.5), 0)
	testing.expect_value(t, game.tick, u64(0))

	// Completing the tick executes exactly one fixed step.
	testing.expect_value(t, advance_frame(&game, FIXED_DT * 0.6), 1)
	testing.expect_value(t, game.tick, u64(1))
	expected_x := SHAPE_DEFINITIONS[.Square].move_speed * FIXED_DT
	testing.expect(t, abs(game.shapes[0].pos.x - expected_x) < 0.001)

	// Huge frame spike is clamped and capped at MAX_TICKS_PER_FRAME.
	ticks := advance_frame(&game, 5.0)
	testing.expect_value(t, ticks, MAX_TICKS_PER_FRAME)
	testing.expect_value(t, game.tick, u64(1 + MAX_TICKS_PER_FRAME))
	testing.expect(t, game.sim_accumulator < FIXED_DT)
}

@(test)
test_move_cluster_is_deterministic_for_same_seed :: proc(t: ^testing.T) {
	run_with_seed :: proc(seed: u64) -> [3]rl.Vector2 {
		game: Game
		init_game(&game, seed)
		defer delete_game(&game)

		append(&game.shapes, Shape{id = 1, shape_type = .Square, team = .Player, pos = {10, 10}, selected = true})
		append(&game.shapes, Shape{id = 2, shape_type = .Triangle, team = .Player, pos = {40, 10}, selected = true})
		append(&game.shapes, Shape{id = 3, shape_type = .Circle, team = .Player, pos = {70, 10}, selected = true})

		move_selected_shapes(&game, {200, 150})
		return {game.shapes[0].target, game.shapes[1].target, game.shapes[2].target}
	}

	first := run_with_seed(42)
	second := run_with_seed(42)
	different := run_with_seed(99)

	for i in 0 ..< len(first) {
		testing.expect_value(t, first[i], second[i])
	}
	testing.expect(t, first[0] != different[0] || first[1] != different[1] || first[2] != different[2])
}

@(test)
test_command_queue_executes_move_and_stop :: proc(t: ^testing.T) {
	game: Game
	init_game(&game)
	defer delete_game(&game)

	unit_a := make_shape(.Square, .Player, {10, 10}, id = 1)
	unit_a.selected = true
	unit_b := make_shape(.Square, .Player, {60, 10}, id = 2)
	append(&game.shapes, unit_a, unit_b)

	enqueue_selected_command(&game, .Move, {210, 10})
	testing.expect_value(t, len(game.commands), 1)
	testing.expect_value(t, len(game.command_unit_ids), 1)

	step_simulation(&game, FIXED_DT)
	testing.expect_value(t, len(game.commands), 0)
	testing.expect_value(t, len(game.command_unit_ids), 0)
	testing.expect(t, game.shapes[0].is_moving)
	testing.expect(t, game.shapes[0].pos.x > 10)
	testing.expect(t, !game.shapes[1].is_moving)

	pos_before_stop := game.shapes[0].pos
	enqueue_selected_command(&game, .Stop)
	step_simulation(&game, FIXED_DT)
	testing.expect(t, !game.shapes[0].is_moving)
	testing.expect_value(t, game.shapes[0].pos, pos_before_stop)
	testing.expect_value(t, game.shapes[0].target, pos_before_stop)
}

@(test)
test_command_enforces_team_isolation :: proc(t: ^testing.T) {
	game: Game
	init_game(&game)
	defer delete_game(&game)

	append(&game.shapes, make_shape(.Square, .Player, {10, 10}, id = 1))
	append(&game.shapes, make_shape(.Circle, .AI, {400, 10}, id = 2))

	// A Player command listing an AI id must only move the Player unit.
	enqueue_command(&game, .Player, .Move, []u32{1, 2}, {200, 10})
	step_simulation(&game, FIXED_DT)
	testing.expect(t, game.shapes[0].is_moving)
	testing.expect(t, !game.shapes[1].is_moving)
	testing.expect_value(t, game.shapes[1].pos, rl.Vector2{400, 10})

	// An AI command listing a Player id must only move the AI unit.
	enqueue_command(&game, .AI, .Move, []u32{1, 2}, {600, 10})
	step_simulation(&game, FIXED_DT)
	testing.expect(t, game.shapes[1].is_moving)
	testing.expect(t, game.shapes[1].pos.x > 400)
}

@(test)
test_runtime_separation_pushes_overlapping_units_apart :: proc(t: ^testing.T) {
	game: Game
	init_game(&game, 7)
	defer delete_game(&game)

	// Two coincident squares and a third closely overlapping square.
	append(&game.shapes, make_shape(.Square, .Player, {100, 100}, id = 1))
	append(&game.shapes, make_shape(.Square, .Player, {100, 100}, id = 2))
	append(&game.shapes, make_shape(.Square, .Player, {105, 100}, id = 3))

	for _ in 0 ..< 30 {
		step_simulation(&game, FIXED_DT)
	}

	min_dist := SHAPE_DEFINITIONS[.Square].size + SEPARATION_GAP
	for shape in game.shapes {
		testing.expect(t, !math.is_nan(shape.pos.x) && !math.is_nan(shape.pos.y))
	}
	for a in 0 ..< len(game.shapes) {
		for b in a + 1 ..< len(game.shapes) {
			dist := rl.Vector2Distance(game.shapes[a].pos, game.shapes[b].pos)
			testing.expect(t, dist + 0.05 >= min_dist)
		}
	}
}

@(test)
test_melee_unit_damages_and_kills_enemy :: proc(t: ^testing.T) {
	game: Game
	init_game(&game)
	defer delete_game(&game)

	attacker := make_shape(.Square, .Player, {100, 100}, id = 1)
	enemy := make_shape(.Triangle, .AI, {124, 100}, id = 2)
	enemy.hp = 25 // Dies in 2 Square hits (15 damage each).
	enemy.attack_timer = 10 // Keep enemy from killing attacker during test.
	append(&game.shapes, attacker, enemy)

	enqueue_command(&game, .Player, .Attack_Target, []u32{1}, target_id = 2)
	step_simulation(&game, FIXED_DT)
	if !testing.expect_value(t, len(game.shapes), 2) {
		return
	}
	testing.expect_value(t, game.shapes[1].hp, f32(10))
	testing.expect(t, game.shapes[1].hit_flash > 0)
	testing.expect(t, game.shapes[0].attack_timer > 0)

	// Next tick is still on cooldown: no extra damage.
	step_simulation(&game, FIXED_DT)
	testing.expect_value(t, game.shapes[1].hp, f32(10))

	// Step through cooldown (~0.8s = 48 ticks) until second strike kills enemy.
	for _ in 0 ..< 55 {
		step_simulation(&game, FIXED_DT)
	}
	if !testing.expect_value(t, len(game.shapes), 1) {
		return
	}
	testing.expect_value(t, game.shapes[0].id, u32(1))
	testing.expect_value(t, game.shapes[0].order, Unit_Order.Idle)
	testing.expect_value(t, game.shapes[0].target_id, u32(0))
}

@(test)
test_ranged_unit_fires_projectile_and_deals_damage :: proc(t: ^testing.T) {
	game: Game
	init_game(&game)
	defer delete_game(&game)

	shooter := make_shape(.Triangle, .Player, {100, 100}, id = 1)
	enemy := make_shape(.Circle, .AI, {200, 100}, id = 2)
	append(&game.shapes, shooter, enemy)

	enqueue_command(&game, .Player, .Attack_Target, []u32{1}, target_id = 2)
	step_simulation(&game, FIXED_DT)
	testing.expect_value(t, len(game.projectiles), 1)
	testing.expect_value(t, game.shapes[1].hp, SHAPE_DEFINITIONS[.Circle].max_hp)

	// Advance ~0.3s (distance 100 / speed 420 = ~0.24s) for impact.
	for _ in 0 ..< 20 {
		step_simulation(&game, FIXED_DT)
	}
	testing.expect_value(t, len(game.projectiles), 0)
	expected_hp := SHAPE_DEFINITIONS[.Circle].max_hp - SHAPE_DEFINITIONS[.Triangle].attack_damage
	testing.expect_value(t, game.shapes[1].hp, expected_hp)
}

@(test)
test_move_order_ignores_enemies_while_attack_move_engages :: proc(t: ^testing.T) {
	// Pure Move ignores nearby enemy while moving.
	{
		game: Game
		init_game(&game)
		defer delete_game(&game)

		mover := make_shape(.Triangle, .Player, {100, 100}, id = 1)
		enemy := make_shape(.Circle, .AI, {180, 100}, id = 2)
		append(&game.shapes, mover, enemy)

		enqueue_command(&game, .Player, .Move, []u32{1}, {400, 100})
		for _ in 0 ..< 10 {
			step_simulation(&game, FIXED_DT)
		}
		testing.expect_value(t, game.shapes[0].order, Unit_Order.Move)
		testing.expect_value(t, game.shapes[0].target_id, u32(0))
		testing.expect_value(t, len(game.projectiles), 0)
		testing.expect_value(t, game.shapes[1].hp, SHAPE_DEFINITIONS[.Circle].max_hp)
	}

	// Attack_Move acquires enemy in aggro_range and fires.
	{
		game: Game
		init_game(&game)
		defer delete_game(&game)

		attacker := make_shape(.Triangle, .Player, {100, 100}, id = 1)
		enemy := make_shape(.Circle, .AI, {180, 100}, id = 2)
		append(&game.shapes, attacker, enemy)

		enqueue_command(&game, .Player, .Attack_Move, []u32{1}, {400, 100})
		step_simulation(&game, FIXED_DT)
		testing.expect_value(t, game.shapes[0].order, Unit_Order.Attack_Move)
		testing.expect_value(t, game.shapes[0].target_id, u32(2))
		testing.expect_value(t, len(game.projectiles), 1)
	}
}

@(test)
test_attack_move_resumes_to_destination_after_enemy_dies :: proc(t: ^testing.T) {
	game: Game
	init_game(&game)
	defer delete_game(&game)

	attacker := make_shape(.Triangle, .Player, {100, 100}, id = 1)
	enemy := make_shape(.Circle, .AI, {190, 100}, id = 2)
	enemy.hp = 10 // Dies in 1 Triangle shot (12 damage).
	append(&game.shapes, attacker, enemy)

	dest := rl.Vector2{350, 100}
	enqueue_command(&game, .Player, .Attack_Move, []u32{1}, dest)

	// Run enough ticks to shoot, kill enemy, and finish marching to dest.
	for _ in 0 ..< 160 {
		step_simulation(&game, FIXED_DT)
	}
	if !testing.expect_value(t, len(game.shapes), 1) {
		return
	}
	testing.expect_value(t, game.shapes[0].id, u32(1))
	testing.expect(t, rl.Vector2Distance(game.shapes[0].pos, dest) <= ARRIVAL_EPSILON)
	testing.expect_value(t, game.shapes[0].order, Unit_Order.Idle)
	testing.expect(t, !game.shapes[0].is_moving)
}

@(test)
test_dead_unit_removed_from_shapes_and_control_groups :: proc(t: ^testing.T) {
	game: Game
	init_game(&game)
	defer delete_game(&game)

	a := make_shape(.Square, .Player, {50, 50}, id = 1)
	b := make_shape(.Square, .Player, {120, 50}, id = 2)
	a.selected = true
	b.selected = true
	append(&game.shapes, a, b)
	set_control_group(&game, .One)
	game.has_last_click = true

	apply_damage(&game.shapes[0], 999)
	remove_dead_shapes(&game)

	if !testing.expect_value(t, len(game.shapes), 1) {
		return
	}
	testing.expect_value(t, game.shapes[0].id, u32(2))
	testing.expect(t, !game.has_last_click)
	if !testing.expect_value(t, len(game.groups[.One]), 1) {
		return
	}
	testing.expect_value(t, game.groups[.One][0], u32(2))
}

@(test)
test_projectile_cleanup_when_target_dies_mid_flight :: proc(t: ^testing.T) {
	game: Game
	init_game(&game)
	defer delete_game(&game)

	shooter := make_shape(.Triangle, .Player, {100, 100}, id = 1)
	doomed := make_shape(.Circle, .AI, {220, 100}, id = 2)
	bystander := make_shape(.Circle, .AI, {500, 100}, id = 3)
	append(&game.shapes, shooter, doomed, bystander)

	enqueue_command(&game, .Player, .Attack_Target, []u32{1}, target_id = 2)
	step_simulation(&game, FIXED_DT)
	if !testing.expect_value(t, len(game.projectiles), 1) {
		return
	}

	// Kill target id=2 mid-flight so bystander id=3 shifts into index 1.
	apply_damage(&game.shapes[1], 999)
	remove_dead_shapes(&game)
	if !testing.expect_value(t, len(game.shapes), 2) {
		return
	}
	testing.expect_value(t, game.shapes[1].id, u32(3))

	for _ in 0 ..< 30 {
		step_simulation(&game, FIXED_DT)
	}
	testing.expect_value(t, len(game.projectiles), 0)
	testing.expect_value(t, game.shapes[1].hp, SHAPE_DEFINITIONS[.Circle].max_hp)
}

@(test)
test_reset_match_clears_state_and_spawns_both_teams :: proc(t: ^testing.T) {
	game: Game
	defer delete_game(&game)

	// Pollute state before resetting.
	add_shape(&game, .Square, {50, 50})
	game.shapes[0].selected = true
	set_control_group(&game, .One)
	append(&game.projectiles, Projectile{team = .Player, alive = true})
	add_click_marker(&game, {10, 10}, .Move)
	game.tick = 123
	game.has_last_click = true
	game.attack_move_targeting = true
	game.match_state = .Defeat

	reset_match(&game)

	testing.expect_value(t, game.mode, Game_Mode.Match)
	testing.expect_value(t, game.match_state, Match_State.Playing)
	testing.expect_value(t, game.tick, u64(0))
	testing.expect_value(t, len(game.projectiles), 0)
	testing.expect_value(t, len(game.click_markers), 0)
	testing.expect_value(t, len(game.commands), 0)
	testing.expect_value(t, len(game.groups[.One]), 0)
	testing.expect(t, !game.has_last_click)
	testing.expect(t, !game.attack_move_targeting)

	player_count := 0
	ai_count := 0
	for shape in game.shapes {
		testing.expect(t, shape.hp > 0)
		if shape.team == .Player {
			player_count += 1
		} else {
			ai_count += 1
		}
	}
	testing.expect_value(t, player_count, 5)
	testing.expect_value(t, ai_count, 5)
	testing.expect_value(t, game.next_shape_id, u32(10))
	testing.expect(t, base_is_alive(game.bases[.Player]))
	testing.expect(t, base_is_alive(game.bases[.AI]))
	testing.expect_value(t, len(game.control_points), 3)
	testing.expect_value(t, game.resources[.Player], STARTING_RESOURCES)
	testing.expect_value(t, game.resources[.AI], STARTING_RESOURCES)
}

@(test)
test_ai_issues_attack_move_command_only_for_ai_units :: proc(t: ^testing.T) {
	game: Game
	init_game(&game)
	defer delete_game(&game)

	game.mode = .Match
	game.match_state = .Playing
	game.ai_think_timer = AI_THINK_INTERVAL

	append(&game.shapes, make_shape(.Square, .Player, {100, 100}, id = 1))
	append(&game.shapes, make_shape(.Circle, .AI, {500, 100}, id = 2))
	append(&game.shapes, make_shape(.Triangle, .AI, {540, 100}, id = 3))

	update_ai(&game, AI_THINK_INTERVAL)
	if !testing.expect_value(t, len(game.commands), 1) {
		return
	}
	cmd := game.commands[0]
	testing.expect_value(t, cmd.team, Team.AI)
	testing.expect_value(t, cmd.kind, Command_Kind.Attack_Move)
	ids := game.command_unit_ids[cmd.unit_start : cmd.unit_start + cmd.unit_count]
	testing.expect_value(t, len(ids), 2)
	testing.expect(t, !id_list_contains(ids, 1))
	testing.expect(t, id_list_contains(ids, 2))
	testing.expect(t, id_list_contains(ids, 3))

	step_simulation(&game, FIXED_DT)
	testing.expect_value(t, game.shapes[0].order, Unit_Order.Idle)
	testing.expect_value(t, game.shapes[1].order, Unit_Order.Attack_Move)
	testing.expect_value(t, game.shapes[2].order, Unit_Order.Attack_Move)
	testing.expect(t, game.shapes[1].pos.x < 500)
}

@(test)
test_match_state_transitions_to_victory_and_defeat :: proc(t: ^testing.T) {
	// Victory when all AI units die; simulation freezes afterward.
	{
		game: Game
		init_game(&game)
		defer delete_game(&game)
		game.mode = .Match
		game.match_state = .Playing
		append(&game.shapes, make_shape(.Square, .Player, {100, 100}, id = 1))
		append(&game.shapes, make_shape(.Circle, .AI, {500, 100}, id = 2))

		apply_damage(&game.shapes[1], 999)
		step_simulation(&game, FIXED_DT)
		testing.expect_value(t, game.match_state, Match_State.Victory)
		tick_at_victory := game.tick

		step_simulation(&game, FIXED_DT)
		testing.expect_value(t, game.tick, tick_at_victory)
	}

	// Defeat when all Player units die.
	{
		game: Game
		init_game(&game)
		defer delete_game(&game)
		game.mode = .Match
		game.match_state = .Playing
		append(&game.shapes, make_shape(.Square, .Player, {100, 100}, id = 1))
		append(&game.shapes, make_shape(.Circle, .AI, {500, 100}, id = 2))

		apply_damage(&game.shapes[0], 999)
		step_simulation(&game, FIXED_DT)
		testing.expect_value(t, game.match_state, Match_State.Defeat)
	}
}

@(test)
test_sandbox_mode_does_not_end_match :: proc(t: ^testing.T) {
	game: Game
	reset_match(&game)
	defer delete_game(&game)

	toggle_game_mode(&game)
	testing.expect_value(t, game.mode, Game_Mode.Sandbox)
	testing.expect_value(t, game.match_state, Match_State.Playing)

	// Eliminate all AI units in Sandbox mode.
	for &shape in game.shapes {
		if shape.team == .AI {
			apply_damage(&shape, 999)
		}
	}
	add_click_marker(&game, {100, 100}, .Move)
	step_simulation(&game, FIXED_DT)
	testing.expect_value(t, game.match_state, Match_State.Playing)
	testing.expect_value(t, game.tick, u64(1))
	testing.expect_value(t, len(game.click_markers), 1)

	advance_click_markers(&game, CLICK_MARKER_DURATION)
	testing.expect_value(t, len(game.click_markers), 0)
}

@(test)
test_control_point_capture_and_contested_freeze :: proc(t: ^testing.T) {
	game: Game
	init_game(&game)
	defer delete_game(&game)

	append(&game.control_points, Control_Point{pos = {300, 300}, radius = CONTROL_POINT_RADIUS})
	append(&game.shapes, make_shape(.Square, .Player, {300, 300}, id = 1))

	// 2 seconds of Player presence advances progress to +0.5 (still Neutral).
	update_control_points(&game, 2.0)
	testing.expect(t, abs(game.control_points[0].progress - 0.5) < 0.001)
	testing.expect_value(t, game.control_points[0].owner, Control_Owner.Neutral)

	// Another 2 seconds completes capture to Player.
	update_control_points(&game, 2.0)
	testing.expect_value(t, game.control_points[0].progress, f32(1.0))
	testing.expect_value(t, game.control_points[0].owner, Control_Owner.Player)

	// Contested (Player + AI inside) freezes progress.
	append(&game.shapes, make_shape(.Circle, .AI, {310, 300}, id = 2))
	update_control_points(&game, 3.0)
	testing.expect_value(t, game.control_points[0].progress, f32(1.0))
	testing.expect_value(t, game.control_points[0].owner, Control_Owner.Player)

	// Remove Player: AI neutralizes after 4s and captures after 8s.
	game.shapes[0].hp = 0
	update_control_points(&game, 4.0)
	testing.expect_value(t, game.control_points[0].progress, f32(0.0))
	testing.expect_value(t, game.control_points[0].owner, Control_Owner.Neutral)
	update_control_points(&game, 4.0)
	testing.expect_value(t, game.control_points[0].progress, f32(-1.0))
	testing.expect_value(t, game.control_points[0].owner, Control_Owner.AI)
}

@(test)
test_economy_income_scales_with_owned_points :: proc(t: ^testing.T) {
	game: Game
	init_game(&game)
	defer delete_game(&game)

	init_base(&game, .Player, {100, 360}, {220, 360})
	init_base(&game, .AI, {1180, 360}, {1060, 360})
	append(&game.control_points, Control_Point{pos = {640, 200}, radius = CONTROL_POINT_RADIUS, owner = .Player})
	append(&game.control_points, Control_Point{pos = {640, 360}, radius = CONTROL_POINT_RADIUS, owner = .Player})
	append(&game.control_points, Control_Point{pos = {640, 520}, radius = CONTROL_POINT_RADIUS, owner = .Neutral})

	update_economy(&game, 2.0)
	expected_player := (BASE_INCOME_PER_SEC + 2 * POINT_INCOME_PER_SEC) * 2.0
	expected_ai := BASE_INCOME_PER_SEC * 2.0
	testing.expect(t, abs(game.resources[.Player] - expected_player) < 0.001)
	testing.expect(t, abs(game.resources[.AI] - expected_ai) < 0.001)
}

@(test)
test_train_unit_deducts_cost_queues_and_spawns_to_rally :: proc(t: ^testing.T) {
	game: Game
	init_game(&game)
	defer delete_game(&game)

	rally := rl.Vector2{320, 360}
	init_base(&game, .Player, {100, 360}, rally)
	game.resources[.Player] = 100

	enqueue_base_command(&game, .Player, .Train_Unit, shape_type = .Square)
	step_simulation(&game, FIXED_DT)
	testing.expect(t, game.resources[.Player] < 51) // 100 - 50 + 1 tick of income
	testing.expect_value(t, len(game.bases[.Player].queue), 1)
	testing.expect_value(t, len(game.shapes), 0)

	// Step through Square build time (2.5s = 150 ticks) + a few movement ticks.
	for _ in 0 ..< 160 {
		step_simulation(&game, FIXED_DT)
	}
	testing.expect_value(t, len(game.bases[.Player].queue), 0)
	if !testing.expect_value(t, len(game.shapes), 1) {
		return
	}
	testing.expect_value(t, game.shapes[0].shape_type, Shape_Type.Square)
	testing.expect_value(t, game.shapes[0].team, Team.Player)
	testing.expect_value(t, game.shapes[0].order, Unit_Order.Attack_Move)
	testing.expect_value(t, game.shapes[0].order_target, rally)
}

@(test)
test_train_unit_rejected_when_insufficient_resources_or_queue_full :: proc(t: ^testing.T) {
	game: Game
	init_game(&game)
	defer delete_game(&game)

	init_base(&game, .Player, {100, 360}, {220, 360})
	game.resources[.Player] = 20
	testing.expect(t, !queue_unit_training(&game, .Player, .Square))
	testing.expect_value(t, len(game.bases[.Player].queue), 0)

	game.resources[.Player] = 1000
	for _ in 0 ..< MAX_BUILD_QUEUE {
		testing.expect(t, queue_unit_training(&game, .Player, .Square))
	}
	testing.expect_value(t, len(game.bases[.Player].queue), MAX_BUILD_QUEUE)
	testing.expect(t, !queue_unit_training(&game, .Player, .Square))
}

@(test)
test_destroying_enemy_base_triggers_victory :: proc(t: ^testing.T) {
	game: Game
	init_game(&game)
	defer delete_game(&game)

	game.mode = .Match
	game.match_state = .Playing
	init_base(&game, .Player, {100, 360}, {200, 360})
	init_base(&game, .AI, {500, 360}, {400, 360})
	game.bases[.AI].hp = 20 // Dies in 2 Square melee hits (15 dmg each).

	append(&game.shapes, make_shape(.Square, .Player, {450, 360}, id = 1))
	enqueue_command(&game, .Player, .Attack_Base, []u32{1})

	for _ in 0 ..< 70 {
		step_simulation(&game, FIXED_DT)
		if game.match_state == .Victory {
			break
		}
	}
	testing.expect_value(t, game.bases[.AI].hp, f32(0))
	testing.expect_value(t, game.match_state, Match_State.Victory)
}

@(test)
test_strategic_ai_trains_units_and_targets_points :: proc(t: ^testing.T) {
	game: Game
	reset_match(&game)
	defer delete_game(&game)

	// Trigger one AI think cycle.
	update_ai(&game, AI_THINK_INTERVAL)

	has_train := false
	has_attack_move := false
	for cmd in game.commands {
		testing.expect_value(t, cmd.team, Team.AI)
		if cmd.kind == .Train_Unit {
			has_train = true
		}
		if cmd.kind == .Attack_Move {
			has_attack_move = true
			// Should target one of the neutral control points on the center line.
			testing.expect_value(t, cmd.target.x, game.control_points[0].pos.x)
		}
	}
	testing.expect(t, has_train)
	testing.expect(t, has_attack_move)
}

@(test)
test_astar_finds_path_around_wall :: proc(t: ^testing.T) {
	game: Game
	init_game(&game)
	defer delete_game(&game)

	init_tile_map(&game.tile_map, 20, 15)
	set_tile_rect_blocked(&game.tile_map, 10, 2, 10, 12, true)

	start := tile_to_world_center(5, 7)
	goal := tile_to_world_center(15, 7)

	waypoints: [MAX_PATH_WAYPOINTS]rl.Vector2
	count := find_path(&game.pathfinder, game.tile_map, start, goal, &waypoints)
	testing.expect(t, count > 1)
	if count == 0 {
		return
	}
	for i in 0 ..< count {
		testing.expect(t, !point_in_blocked_tile(game.tile_map, waypoints[i]))
	}
	testing.expect(t, rl.Vector2Distance(waypoints[count - 1], goal) < 0.01)

	// Verify a real unit walks around the wall to the goal without entering any blocked tile.
	append(&game.shapes, make_shape(.Square, .Player, start, id = 1))
	enqueue_command(&game, .Player, .Move, []u32{1}, goal)
	for _ in 0 ..< 300 {
		step_simulation(&game, FIXED_DT)
		testing.expect(t, !point_in_blocked_tile(game.tile_map, game.shapes[0].pos))
	}
	testing.expect(t, rl.Vector2Distance(game.shapes[0].pos, goal) <= ARRIVAL_EPSILON + 2)
}

@(test)
test_astar_prevents_diagonal_corner_cutting :: proc(t: ^testing.T) {
	game: Game
	init_game(&game)
	defer delete_game(&game)

	init_tile_map(&game.tile_map, 5, 5)
	// Full diagonal barrier: only diagonal corner-cutting could cross it.
	set_tile_blocked(&game.tile_map, 0, 3, true)
	set_tile_blocked(&game.tile_map, 1, 2, true)
	set_tile_blocked(&game.tile_map, 2, 1, true)
	set_tile_blocked(&game.tile_map, 3, 0, true)

	start := tile_to_world_center(0, 0)
	goal := tile_to_world_center(4, 4)
	waypoints: [MAX_PATH_WAYPOINTS]rl.Vector2

	count := find_path(&game.pathfinder, game.tile_map, start, goal, &waypoints)
	testing.expect_value(t, count, 0)

	// Opening one tile breaks the barrier and allows a valid path.
	set_tile_blocked(&game.tile_map, 1, 2, false)
	count = find_path(&game.pathfinder, game.tile_map, start, goal, &waypoints)
	testing.expect(t, count > 0)
}

@(test)
test_astar_handles_unreachable_and_blocked_goal :: proc(t: ^testing.T) {
	game: Game
	init_game(&game)
	defer delete_game(&game)

	init_tile_map(&game.tile_map, 10, 10)
	// Completely box in tile (1, 1).
	set_tile_rect_blocked(&game.tile_map, 0, 0, 2, 2, true)
	set_tile_blocked(&game.tile_map, 1, 1, false)

	waypoints: [MAX_PATH_WAYPOINTS]rl.Vector2
	unreachable := find_path(
		&game.pathfinder,
		game.tile_map,
		tile_to_world_center(1, 1),
		tile_to_world_center(8, 8),
		&waypoints,
	)
	testing.expect_value(t, unreachable, 0)

	// Blocked goal on open map snaps cleanly to the nearest walkable neighbor.
	init_tile_map(&game.tile_map, 10, 10)
	set_tile_blocked(&game.tile_map, 5, 5, true)
	count := find_path(
		&game.pathfinder,
		game.tile_map,
		tile_to_world_center(1, 5),
		tile_to_world_center(5, 5),
		&waypoints,
	)
	testing.expect(t, count > 0)
	if count > 0 {
		testing.expect(t, !point_in_blocked_tile(game.tile_map, waypoints[count - 1]))
	}
}

@(test)
test_spatial_grid_matches_bruteforce_neighbors :: proc(t: ^testing.T) {
	game: Game
	init_game(&game, 12345)
	defer delete_game(&game)

	gen := game_rng(&game)
	for i in 0 ..< 60 {
		team: Team = .Player if i % 2 == 0 else .AI
		pos := rl.Vector2 {
			rand.float32(gen) * 1400 - 60, // intentionally includes out-of-bounds edges
			rand.float32(gen) * 840 - 60,
		}
		append(&game.shapes, make_shape(.Square, team, pos, id = u32(i + 1)))
	}

	rebuild_spatial_grid(&game.spatial_grid, game.shapes[:], f32(WINDOW_WIDTH), f32(WINDOW_HEIGHT))

	// 1. Spatial query returns a superset containing every brute-force neighbor in radius.
	query_out: [dynamic]int
	defer delete(query_out)
	radii := [3]f32{40, 140, 220}
	for radius in radii {
		for idx in 0 ..< 15 {
			center := game.shapes[idx].pos
			spatial_query_indices(game.spatial_grid, center, radius, &query_out)
			for other, j in game.shapes {
				if rl.Vector2Distance(center, other.pos) <= radius {
					found := false
					for q in query_out {
						if q == j {
							found = true
							break
						}
					}
					testing.expect(t, found)
				}
			}
		}
	}

	// 2. find_nearest_enemy_in_range with Spatial_Grid matches brute-force scan exactly.
	for i in 0 ..< len(game.shapes) {
		grid_id, grid_ok := find_nearest_enemy_in_range(&game, i, 190)

		saved_len := game.spatial_grid.built_len
		game.spatial_grid.built_len = -1
		brute_id, brute_ok := find_nearest_enemy_in_range(&game, i, 190)
		game.spatial_grid.built_len = saved_len

		testing.expect_value(t, grid_ok, brute_ok)
		testing.expect_value(t, grid_id, brute_id)
	}
}

@(test)
test_separation_keeps_units_outside_blocked_tiles :: proc(t: ^testing.T) {
	game: Game
	init_game(&game, 11)
	defer delete_game(&game)

	init_tile_map(&game.tile_map, 10, 10)
	set_tile_rect_blocked(&game.tile_map, 5, 0, 5, 9, true)

	// Place overlapping units directly against and slightly inside the wall border (x = 160).
	wall_edge := f32(5) * TILE_SIZE
	append(&game.shapes, make_shape(.Square, .Player, {wall_edge - 4, 160}, id = 1))
	append(&game.shapes, make_shape(.Square, .Player, {wall_edge - 8, 160}, id = 2))
	append(&game.shapes, make_shape(.Square, .Player, {wall_edge - 8, 162}, id = 3))
	append(&game.shapes, make_shape(.Square, .Player, {wall_edge - 10, 158}, id = 4))

	for _ in 0 ..< 30 {
		step_simulation(&game, FIXED_DT)
	}

	for shape in game.shapes {
		testing.expect(t, !math.is_nan(shape.pos.x) && !math.is_nan(shape.pos.y))
		testing.expect(t, !point_in_blocked_tile(game.tile_map, shape.pos))
		testing.expect(t, !shape_overlaps_blocked_tiles(game.tile_map, shape))
	}
}

@(test)
test_200_units_simulation_step_stability :: proc(t: ^testing.T) {
	game: Game
	init_game(&game, 777)
	defer delete_game(&game)

	init_arena_map(&game.tile_map)
	types := [3]Shape_Type{.Square, .Triangle, .Circle}

	// Spawn 100 Player units on the left and 100 AI units on the right.
	player_ids: [dynamic]u32
	ai_ids: [dynamic]u32
	defer delete(player_ids)
	defer delete(ai_ids)

	for i in 0 ..< 100 {
		col := i % 5
		row := i / 5
		p_pos := rl.Vector2{80 + f32(col) * 28, 120 + f32(row) * 40}
		a_pos := rl.Vector2{2060 + f32(col) * 28, 120 + f32(row) * 40}
		p_id := spawn_unit_unchecked(&game, types[i % 3], .Player, p_pos)
		a_id := spawn_unit_unchecked(&game, types[i % 3], .AI, a_pos)
		append(&player_ids, p_id)
		append(&ai_ids, a_id)
	}
	testing.expect_value(t, len(game.shapes), 200)

	center := rl.Vector2{f32(MAP_DEFAULT_WIDTH) * TILE_SIZE * 0.5, f32(MAP_DEFAULT_HEIGHT) * TILE_SIZE * 0.5}
	enqueue_command(&game, .Player, .Attack_Move, player_ids[:], target = center)
	enqueue_command(&game, .AI, .Attack_Move, ai_ids[:], target = center)

	start_tick := time.tick_now()
	for _ in 0 ..< 120 {
		step_simulation(&game, FIXED_DT)
	}
	total_ms := time.duration_milliseconds(time.tick_since(start_tick))
	avg_ms := total_ms / 120.0

	// Even in unoptimized debug test mode, average tick stays well below 60 FPS frame budget.
	testing.expect(t, avg_ms < 16.0)
	for shape in game.shapes {
		testing.expect(t, !math.is_nan(shape.pos.x) && !math.is_nan(shape.pos.y))
		testing.expect(t, !point_in_blocked_tile(game.tile_map, shape.pos))
	}
}

@(test)
test_full_match_simulation_runs_without_errors_or_leaks :: proc(t: ^testing.T) {
	game: Game
	reset_match(&game, 2026)
	defer delete_game(&game)

	testing.expect(t, tile_map_active(game.tile_map))

	// Simulate player attacking center control point and training reinforcements while AI plays.
	player_ids: [dynamic]u32
	defer delete(player_ids)
	for shape in game.shapes {
		if shape.team == .Player {
			append(&player_ids, shape.id)
		}
	}
	enqueue_command(&game, .Player, .Attack_Move, player_ids[:], target = game.control_points[1].pos)
	enqueue_base_command(&game, .Player, .Train_Unit, shape_type = .Square)
	enqueue_base_command(&game, .Player, .Train_Unit, shape_type = .Triangle)

	for _ in 0 ..< 600 {
		step_simulation(&game, FIXED_DT)
	}

	// Verify invariants across all surviving units, projectiles, bases, and control points.
	for shape in game.shapes {
		testing.expect(t, shape.hp > 0)
		testing.expect(t, !math.is_nan(shape.pos.x) && !math.is_nan(shape.pos.y))
		testing.expect(t, !point_in_blocked_tile(game.tile_map, shape.pos))
	}
	for cp in game.control_points {
		testing.expect(t, cp.progress >= -1.0 && cp.progress <= 1.0)
	}
	testing.expect(t, game.resources[.Player] >= 0)
	testing.expect(t, game.resources[.AI] >= 0)
	testing.expect(t, game.next_shape_id > 10) // Both sides trained reinforcements.
}

@(test)
test_selection_panel_layout_groups_by_type_and_caps_at_max_cards :: proc(t: ^testing.T) {
	game: Game
	init_game(&game)
	defer delete_game(&game)

	tri := make_shape(.Triangle, .Player, {100, 100}, id = 5)
	tri.selected = true
	tri.hp = 30
	sq2 := make_shape(.Square, .Player, {140, 100}, id = 4)
	sq2.selected = true
	sq1 := make_shape(.Square, .Player, {180, 100}, id = 2)
	sq1.selected = true
	sq1.hp = 75
	unselected := make_shape(.Circle, .Player, {220, 100}, id = 3)
	enemy := make_shape(.Circle, .AI, {260, 100}, id = 1)
	enemy.selected = true // Must never appear in the player panel.
	append(&game.shapes, tri, sq2, sq1, unselected, enemy)

	layout := layout_selection_panel(&game, 1280, 720)
	defer delete_selection_panel_layout(&layout)

	testing.expect_value(t, layout.total, 3)
	testing.expect_value(t, layout.overflow, 0)
	if !testing.expect_value(t, len(layout.cards), 3) {
		return
	}
	// Ordered by (shape_type, id): Square#2, Square#4, Triangle#5.
	testing.expect_value(t, layout.cards[0].unit_id, u32(2))
	testing.expect_value(t, layout.cards[0].hp, f32(75))
	testing.expect_value(t, layout.cards[1].unit_id, u32(4))
	testing.expect_value(t, layout.cards[2].unit_id, u32(5))
	testing.expect_value(t, layout.cards[2].hp, f32(30))

	// Overflow cap at SELECTION_PANEL_MAX_CARDS (24).
	for i in 0 ..< 25 {
		u := make_shape(.Square, .Player, {f32(300 + i * 25), 200}, id = u32(10 + i))
		u.selected = true
		append(&game.shapes, u)
	}
	big := layout_selection_panel(&game, 1280, 720)
	defer delete_selection_panel_layout(&big)
	testing.expect_value(t, big.total, 28)
	testing.expect_value(t, len(big.cards), SELECTION_PANEL_MAX_CARDS)
	testing.expect_value(t, big.overflow, 4)
}

@(test)
test_selection_panel_click_switches_to_clicked_unit :: proc(t: ^testing.T) {
	game: Game
	init_game(&game)
	defer delete_game(&game)

	a := make_shape(.Square, .Player, {100, 100}, id = 1)
	b := make_shape(.Square, .Player, {140, 100}, id = 2)
	c := make_shape(.Triangle, .Player, {180, 100}, id = 3)
	a.selected = true
	b.selected = true
	c.selected = true
	append(&game.shapes, a, b, c)
	game.has_last_click = true

	layout := layout_selection_panel(&game, 1280, 720)
	defer delete_selection_panel_layout(&layout)
	if !testing.expect_value(t, len(layout.cards), 3) {
		return
	}

	// Click outside panel is not consumed and keeps current selection.
	testing.expect(t, !selection_panel_click(&game, {10, 10}, 1280, 720, false, false))
	testing.expect(t, game.shapes[0].selected && game.shapes[1].selected && game.shapes[2].selected)

	// Click on panel header/padding is consumed without clearing selection.
	pad_point := rl.Vector2{layout.panel_rect.x + 4, layout.panel_rect.y + 4}
	testing.expect(t, selection_panel_click(&game, pad_point, 1280, 720, false, false))
	testing.expect(t, game.shapes[0].selected && game.shapes[1].selected && game.shapes[2].selected)

	// Click on second card switches selection exclusively to unit id=2.
	card_rect := layout.cards[1].rect
	card_center := rl.Vector2{card_rect.x + card_rect.width * 0.5, card_rect.y + card_rect.height * 0.5}
	testing.expect(t, selection_panel_click(&game, card_center, 1280, 720, false, false))
	testing.expect(t, !game.shapes[0].selected)
	testing.expect(t, game.shapes[1].selected)
	testing.expect(t, !game.shapes[2].selected)
	testing.expect(t, !game.has_last_click)
}

@(test)
test_selection_panel_shift_and_ctrl_clicks :: proc(t: ^testing.T) {
	game: Game
	init_game(&game)
	defer delete_game(&game)

	a := make_shape(.Square, .Player, {100, 100}, id = 1)
	b := make_shape(.Square, .Player, {140, 100}, id = 2)
	c := make_shape(.Triangle, .Player, {180, 100}, id = 3)
	a.selected = true
	b.selected = true
	c.selected = true
	append(&game.shapes, a, b, c)

	layout := layout_selection_panel(&game, 1280, 720)
	defer delete_selection_panel_layout(&layout)

	// Shift+click on card 0 (Square#1) removes only Square#1.
	c0 := layout.cards[0].rect
	testing.expect(
		t,
		selection_panel_click(&game, {c0.x + 10, c0.y + 10}, 1280, 720, true, false),
	)
	testing.expect(t, !game.shapes[0].selected)
	testing.expect(t, game.shapes[1].selected)
	testing.expect(t, game.shapes[2].selected)

	// Re-select Square#1 and Ctrl+click on Square card to filter selection to Squares only.
	game.shapes[0].selected = true
	testing.expect(
		t,
		selection_panel_click(&game, {c0.x + 10, c0.y + 10}, 1280, 720, false, true),
	)
	testing.expect(t, game.shapes[0].selected)
	testing.expect(t, game.shapes[1].selected)
	testing.expect(t, !game.shapes[2].selected)
}

@(test)
test_all_levels_spawn_valid_and_connected :: proc(t: ^testing.T) {
	game: Game
	defer delete_game(&game)

	for level in Level_Id {
		start_level(&game, level, .Match)
		testing.expect_value(t, game.active_level, level)
		testing.expect_value(t, game.screen, Screen_State.Playing)
		testing.expect(t, base_is_alive(game.bases[.Player]), "player base should be alive")
		testing.expect(t, base_is_alive(game.bases[.AI]), "AI base should be alive")
		testing.expect(
			t,
			!point_in_blocked_tile(game.tile_map, game.bases[.Player].pos),
			"player base should not be in a wall",
		)
		testing.expect(
			t,
			!point_in_blocked_tile(game.tile_map, game.bases[.AI].pos),
			"AI base should not be in a wall",
		)
		testing.expect_value(t, len(game.control_points), LEVEL_DEFINITIONS[level].point_count)

		player_units := 0
		ai_units := 0
		for shape in game.shapes {
			testing.expect(
				t,
				!shape_overlaps_blocked_tiles(game.tile_map, shape),
				"starting unit should not overlap blocked tiles",
			)
			if shape.team == .Player {
				player_units += 1
			} else {
				ai_units += 1
			}
		}
		testing.expect(t, player_units >= 5, "level should spawn player squad")
		testing.expect(t, ai_units >= 5, "level should spawn AI squad")

		waypoints: [MAX_PATH_WAYPOINTS]rl.Vector2
		for cp in game.control_points {
			testing.expect(
				t,
				!point_in_blocked_tile(game.tile_map, cp.pos),
				"control point should sit on a walkable tile",
			)
			path_len := find_path(
				&game.pathfinder,
				game.tile_map,
				game.bases[.Player].rally_point,
				cp.pos,
				&waypoints,
			)
			testing.expect(t, path_len > 0, "player rally should reach every control point")
		}

		cross_len := find_path(
			&game.pathfinder,
			game.tile_map,
			game.bases[.Player].rally_point,
			game.bases[.AI].rally_point,
			&waypoints,
		)
		testing.expect(t, cross_len > 0, "player rally should reach AI rally")

		for _ in 0 ..< 60 {
			step_simulation(&game, FIXED_DT)
		}
		for shape in game.shapes {
			testing.expect(
				t,
				!math.is_nan(shape.pos.x) && !math.is_nan(shape.pos.y),
				"unit positions should stay finite",
			)
		}
	}
}

@(test)
test_settings_affect_economy_speed_and_starting_energy :: proc(t: ^testing.T) {
	game: Game
	defer delete_game(&game)

	start_level(&game, .Arena, .Match)
	normal_ai_income := team_income_rate(&game, .AI)
	normal_player_income := team_income_rate(&game, .Player)

	game.settings.ai_difficulty = .Easy
	easy_ai_income := team_income_rate(&game, .AI)
	testing.expect(t, easy_ai_income < normal_ai_income, "Easy AI should earn less than Normal")
	testing.expect_value(t, team_income_rate(&game, .Player), normal_player_income)

	game.settings.ai_difficulty = .Hard
	hard_ai_income := team_income_rate(&game, .AI)
	testing.expect(t, hard_ai_income > normal_ai_income, "Hard AI should earn more than Normal")

	game.settings.starting_energy = .High
	reset_match(&game)
	testing.expect_value(t, game.resources[.Player], f32(220))
	testing.expect_value(t, game.resources[.AI], f32(220))

	game.settings.starting_energy = .Low
	reset_match(&game)
	testing.expect_value(t, game.resources[.Player], f32(80))

	game.settings.game_speed = .Normal
	normal_ticks := advance_frame(&game, FIXED_DT * 2)
	testing.expect_value(t, normal_ticks, 2)

	game.settings.game_speed = .Very_Fast
	fast_ticks := advance_frame(&game, FIXED_DT * 2)
	testing.expect_value(t, fast_ticks, 4)

	game.settings.color_palette = .High_Contrast
	testing.expect_value(t, team_color(&game, .Player), PALETTE_TEAM_COLORS[.High_Contrast][.Player])
	testing.expect_value(t, team_color(&game, .AI), PALETTE_TEAM_COLORS[.High_Contrast][.AI])
}

@(test)
test_menu_navigation_and_simulation_freeze :: proc(t: ^testing.T) {
	game: Game
	defer delete_game(&game)

	enter_main_menu(&game)
	testing.expect_value(t, game.screen, Screen_State.Main_Menu)
	testing.expect_value(t, advance_frame(&game, FIXED_DT * 3), 0)
	testing.expect_value(t, game.tick, u64(0))

	rect_center :: proc(r: rl.Rectangle) -> rl.Vector2 {
		return {r.x + r.width * 0.5, r.y + r.height * 0.5}
	}

	// Click "SELECT LEVEL" on Main Menu.
	_, main_btns := layout_main_menu_buttons(1280, 720)
	testing.expect(t, handle_menu_click(&game, rect_center(main_btns[1].rect), 1280, 720))
	testing.expect_value(t, game.screen, Screen_State.Level_Select)

	// Pick Twin Bridges card, then click "PLAY LEVEL".
	_, cards, lvl_btns := layout_level_select(1280, 720)
	testing.expect(t, handle_menu_click(&game, rect_center(cards[1].rect), 1280, 720))
	testing.expect_value(t, game.selected_level, Level_Id.Twin_Bridges)
	testing.expect(t, handle_menu_click(&game, rect_center(lvl_btns[2].rect), 1280, 720))
	testing.expect_value(t, game.screen, Screen_State.Playing)
	testing.expect_value(t, game.active_level, Level_Id.Twin_Bridges)
	testing.expect_value(t, advance_frame(&game, FIXED_DT * 2), 2)

	// Pause freezes simulation; open Settings, cycle AI Difficulty, reset defaults, go back.
	toggle_pause(&game)
	testing.expect_value(t, game.screen, Screen_State.Pause)
	testing.expect_value(t, advance_frame(&game, FIXED_DT * 2), 0)

	_, pause_btns := layout_pause_menu(1280, 720)
	testing.expect(t, handle_menu_click(&game, rect_center(pause_btns[3].rect), 1280, 720))
	testing.expect_value(t, game.screen, Screen_State.Settings)

	_, rows, set_btns := layout_settings(1280, 720)
	testing.expect(t, handle_menu_click(&game, rect_center(rows[0].next_rect), 1280, 720))
	testing.expect_value(t, game.settings.ai_difficulty, AI_Difficulty.Hard)
	testing.expect(t, handle_menu_click(&game, rect_center(set_btns[0].rect), 1280, 720))
	testing.expect_value(t, game.settings.ai_difficulty, AI_Difficulty.Normal)
	testing.expect(t, handle_menu_click(&game, rect_center(set_btns[1].rect), 1280, 720))
	testing.expect_value(t, game.screen, Screen_State.Pause)

	// Previewing another level from Pause and clicking Back keeps active level intact.
	testing.expect(t, handle_menu_click(&game, rect_center(pause_btns[2].rect), 1280, 720))
	testing.expect_value(t, game.screen, Screen_State.Level_Select)
	testing.expect(t, handle_menu_click(&game, rect_center(cards[2].rect), 1280, 720))
	testing.expect_value(t, game.selected_level, Level_Id.Crossroads)
	testing.expect(t, handle_menu_click(&game, rect_center(lvl_btns[0].rect), 1280, 720))
	testing.expect_value(t, game.screen, Screen_State.Pause)
	testing.expect_value(t, game.selected_level, Level_Id.Twin_Bridges)
	testing.expect_value(t, game.active_level, Level_Id.Twin_Bridges)
}

@(test)
test_victory_overlay_next_level_button :: proc(t: ^testing.T) {
	game: Game
	defer delete_game(&game)

	start_level(&game, .Arena, .Match)
	game.match_state = .Victory

	btns, count := layout_match_overlay_buttons(&game, 1280, 720)
	testing.expect_value(t, count, 3)
	testing.expect_value(t, btns[1].action, Menu_Action.Next_Level)

	next_center := rl.Vector2 {
		btns[1].rect.x + btns[1].rect.width * 0.5,
		btns[1].rect.y + btns[1].rect.height * 0.5,
	}
	testing.expect(t, handle_menu_click(&game, next_center, 1280, 720))
	testing.expect_value(t, game.active_level, Level_Id.Twin_Bridges)
	testing.expect_value(t, game.match_state, Match_State.Playing)

	start_level(&game, .Crossroads, .Match)
	game.match_state = .Victory
	_, last_count := layout_match_overlay_buttons(&game, 1280, 720)
	testing.expect_value(t, last_count, 2)
}

@(test)
test_unit_facing_attack_flash_and_visual_style :: proc(t: ^testing.T) {
	game: Game
	init_game(&game)
	defer delete_game(&game)

	// Default visual style is Tactical with role-based dummy names; toggling switches to Classic.
	testing.expect_value(t, effective_settings(&game).visual_style, Visual_Style.Tactical)
	testing.expect_value(t, unit_display_name(&game, .Square), "Striker")
	testing.expect_value(t, unit_display_name(&game, .Circle), "Tank")
	testing.expect_value(t, unit_display_name(&game, .Triangle), "Ranger")

	cycle_setting(&game, .Visual_Style, 1)
	testing.expect_value(t, game.settings.visual_style, Visual_Style.Classic)
	testing.expect_value(t, unit_display_name(&game, .Square), "Square")
	testing.expect_value(t, unit_display_name(&game, .Triangle, plural = true), "Triangles")

	// Player spawns facing right (0), AI spawns facing left (PI).
	ranger := make_shape(.Triangle, .Player, {100, 100}, id = 1)
	enemy := make_shape(.Circle, .AI, {100, 200}, id = 2)
	testing.expect(t, abs(ranger.facing) < 1e-4, "player unit should start facing right")
	testing.expect(t, abs(enemy.facing - math.PI) < 1e-4, "AI unit should start facing left")

	// Moving downward rotates facing to +PI/2.
	ranger.target = {100, 140}
	ranger.is_moving = true
	append(&game.shapes, ranger, enemy)
	advance_shapes(&game, FIXED_DT)
	testing.expect(
		t,
		abs(game.shapes[0].facing - math.PI * 0.5) < 1e-3,
		"unit facing should follow movement direction",
	)

	// Firing at an enemy above rotates facing to -PI/2, triggers attack_flash, and sets projectile prev_pos.
	game.shapes[0].is_moving = false
	game.shapes[0].pos = {200, 200}
	game.shapes[1].pos = {200, 100}
	game.shapes[0].order = .Attack_Target
	game.shapes[0].target_kind = .Unit
	game.shapes[0].target_id = 2

	update_attacks(&game, FIXED_DT)
	testing.expect(
		t,
		abs(game.shapes[0].facing + math.PI * 0.5) < 1e-3,
		"unit facing should turn toward target when attacking",
	)
	testing.expect_value(t, game.shapes[0].attack_flash, ATTACK_FLASH_DURATION)
	if !testing.expect_value(t, len(game.projectiles), 1) {
		return
	}
	testing.expect_value(t, game.projectiles[0].prev_pos, game.shapes[0].pos)

	// Stepping projectile moves pos while retaining prev_pos for tracer rendering, and attack_flash decays.
	advance_projectiles(&game, FIXED_DT)
	testing.expect(t, game.projectiles[0].pos.y < game.projectiles[0].prev_pos.y)
	update_attacks(&game, ATTACK_FLASH_DURATION)
	testing.expect_value(t, game.shapes[0].attack_flash, f32(0))
}

@(test)
test_production_panel_layout_and_clicks :: proc(t: ^testing.T) {
	game: Game
	defer delete_game(&game)

	start_level(&game, .Arena, .Match)
	game.resources[.Player] = 300

	// Hidden until Player Base is selected.
	hidden := layout_production_panel(&game, 1280, 720)
	testing.expect(t, !hidden.visible)

	select_player_base(&game)
	layout := layout_production_panel(&game, 1280, 720)
	if !testing.expect(t, layout.visible) {
		return
	}
	testing.expect_value(t, layout.buttons[0].shape_type, Shape_Type.Square)
	testing.expect_value(t, layout.buttons[0].hotkey, cstring("Q"))
	testing.expect_value(t, layout.buttons[1].shape_type, Shape_Type.Triangle)
	testing.expect_value(t, layout.buttons[1].hotkey, cstring("W"))
	testing.expect_value(t, layout.buttons[2].shape_type, Shape_Type.Circle)
	testing.expect_value(t, layout.buttons[2].hotkey, cstring("E"))

	// Click outside panel is not consumed.
	testing.expect(t, !production_panel_click(&game, {20, 20}, 1280, 720))

	// Click panel header padding is consumed without queuing a unit.
	pad_pt := rl.Vector2{layout.panel_rect.x + 6, layout.panel_rect.y + 6}
	testing.expect(t, production_panel_click(&game, pad_pt, 1280, 720))
	testing.expect_value(t, len(game.commands), 0)

	// Click Ranger (W) card queues Train_Unit(.Triangle) and builds on next tick.
	w_rect := layout.buttons[1].rect
	w_center := rl.Vector2{w_rect.x + w_rect.width * 0.5, w_rect.y + w_rect.height * 0.5}
	testing.expect(t, production_panel_click(&game, w_center, 1280, 720))
	step_simulation(&game, FIXED_DT)
	if !testing.expect_value(t, len(game.bases[.Player].queue), 1) {
		return
	}
	testing.expect_value(t, game.bases[.Player].queue[0], Shape_Type.Triangle)
}

@(test)
test_control_group_can_bind_and_select_player_base :: proc(t: ^testing.T) {
	game: Game
	defer delete_game(&game)

	start_level(&game, .Arena, .Match)
	select_player_base(&game)
	set_control_group(&game, .Four)

	testing.expect(t, game.group_bases[.Four], "group 4 should bind player base")
	testing.expect_value(t, len(game.groups[.Four]), 0)

	entries := control_group_entries(&game)
	defer delete(entries)
	if !testing.expect_value(t, len(entries), 1) {
		return
	}
	testing.expect_value(t, entries[0].group, Control_Group.Four)
	testing.expect(t, entries[0].has_base)

	// Select a player unit, then recall group 4 to switch back to HQ.
	select_shape(&game, 0)
	game.bases[.Player].selected = false
	testing.expect(t, game.shapes[0].selected)
	testing.expect(t, !game.bases[.Player].selected)

	select_control_group(&game, .Four)
	testing.expect(t, game.bases[.Player].selected, "recalling group 4 should select player base")
	testing.expect(t, !game.shapes[0].selected, "recalling base group should deselect units")

	// Overwriting group 4 with units clears base binding.
	select_shape(&game, 0)
	game.bases[.Player].selected = false
	set_control_group(&game, .Four)
	testing.expect(t, !game.group_bases[.Four])
	testing.expect_value(t, len(game.groups[.Four]), 1)

	// Rebind base to group 5, destroy base, verify binding clears cleanly.
	select_player_base(&game)
	set_control_group(&game, .Five)
	testing.expect(t, game.group_bases[.Five])

	apply_base_damage(&game.bases[.Player], BASE_MAX_HP)
	update_bases(&game, FIXED_DT)
	testing.expect(t, !game.group_bases[.Five], "destroyed base should clear group bindings")

	entries_after := control_group_entries(&game)
	defer delete(entries_after)
	for e in entries_after {
		testing.expect(t, !e.has_base, "destroyed base should not appear in HUD chips")
	}

	// Resetting match also clears base bindings.
	start_level(&game, .Arena, .Match)
	select_player_base(&game)
	set_control_group(&game, .Six)
	reset_match(&game)
	testing.expect(t, !game.group_bases[.Six])
}

@(test)
test_camera_minimap_and_wide_map_spacing :: proc(t: ^testing.T) {
	game: Game
	defer delete_game(&game)

	for level in Level_Id {
		start_level(&game, level, .Match)
		world_w, world_h := map_world_size(&game)
		testing.expect(t, world_w >= 2000, "map should be wider than a single viewport")
		testing.expect(t, world_h >= 1000, "map should have vertical room for flanking")
		base_dist := rl.Vector2Distance(game.bases[.Player].pos, game.bases[.AI].pos)
		testing.expect(t, base_dist >= 1800, "player and AI bases should be far apart")
	}

	start_level(&game, .Arena, .Match)
	game.camera.zoom = 1.25
	focus_camera_on(&game, {1200, 600}, 1280, 720)

	// Screen <-> World roundtrip.
	sample_screen := rl.Vector2{410, 295}
	w := screen_to_world(&game, sample_screen, 1280, 720)
	back := world_to_screen(&game, w, 1280, 720)
	testing.expect(t, abs(back.x - sample_screen.x) < 1e-2)
	testing.expect(t, abs(back.y - sample_screen.y) < 1e-2)

	// Camera clamps inside world bounds.
	focus_camera_on(&game, {-500, -500}, 1280, 720)
	view := camera_world_viewport(&game, 1280, 720)
	testing.expect(t, view.x >= -1e-2 && view.y >= -1e-2)

	// Clicking right edge of minimap pans camera toward AI side of map.
	mm := layout_minimap(&game, 1280, 720)
	if !testing.expect(t, mm.visible) {
		return
	}
	right_pt := rl.Vector2{mm.map_rect.x + mm.map_rect.width - 4, mm.map_rect.y + mm.map_rect.height * 0.5}
	testing.expect(t, minimap_click_pan(&game, right_pt, 1280, 720))
	testing.expect(t, game.camera.pos.x > 1400, "minimap right-side click should pan east")

	// Double-tap / focus on bound HQ control group jumps camera back to Player Base.
	select_player_base(&game)
	set_control_group(&game, .Four)
	testing.expect(t, focus_camera_on_control_group(&game, .Four, 1280, 720))
	testing.expect(t, game.camera.pos.x < 900, "focusing HQ group should jump camera west")
}

@(test)
test_tower_placement_restricted_to_team_half_and_rules :: proc(t: ^testing.T) {
	game: Game
	defer delete_game(&game)

	// Horizontal half split on Three-Lane Arena.
	start_level(&game, .Arena, .Match)
	game.resources[.Player] = 300
	game.resources[.AI] = 300

	testing.expect_value(t, validate_tower_placement(&game, .Player, {1500, 544}), Tower_Placement_Error.Enemy_Half)
	testing.expect_value(t, validate_tower_placement(&game, .AI, {500, 544}), Tower_Placement_Error.Enemy_Half)

	// Blocked wall tile rejected (x = 20..22, y = 6..11 -> tile (21, 8) center = (688, 272)).
	testing.expect_value(t, validate_tower_placement(&game, .Player, {688, 272}), Tower_Placement_Error.Blocked_Tile)

	// Valid placement on own half deducts TOWER_COST and spawns tower via Command Queue.
	enqueue_base_command(&game, .Player, .Build_Tower, target = {520, 420})
	step_simulation(&game, FIXED_DT)
	testing.expect_value(t, count_team_towers(&game, .Player), 1)
	testing.expect(t, game.resources[.Player] < 210, "building tower should deduct TOWER_COST")

	// Low energy rejected in Match mode.
	game.resources[.Player] = 50
	testing.expect_value(t, validate_tower_placement(&game, .Player, {520, 660}), Tower_Placement_Error.Low_Energy)

	// Diagonal half split on Crossroads Fortress (Player bottom-left, AI top-right).
	start_level(&game, .Crossroads, .Match)
	game.resources[.Player] = 200
	game.resources[.AI] = 200
	testing.expect_value(t, validate_tower_placement(&game, .Player, {500, 820}), Tower_Placement_Error.Ok)
	testing.expect_value(t, validate_tower_placement(&game, .Player, {1780, 280}), Tower_Placement_Error.Enemy_Half)
	testing.expect_value(t, validate_tower_placement(&game, .AI, {1780, 280}), Tower_Placement_Error.Ok)
	testing.expect_value(t, validate_tower_placement(&game, .AI, {500, 820}), Tower_Placement_Error.Enemy_Half)

	// Clicking [T] Tower card in HQ production panel toggles build_tower_mode.
	select_player_base(&game)
	layout := layout_production_panel(&game, 1280, 720)
	t_center := rl.Vector2 {
		layout.tower_btn_rect.x + layout.tower_btn_rect.width * 0.5,
		layout.tower_btn_rect.y + layout.tower_btn_rect.height * 0.5,
	}
	testing.expect(t, production_panel_click(&game, t_center, 1280, 720))
	testing.expect(t, game.build_tower_mode)
	testing.expect(t, production_panel_click(&game, t_center, 1280, 720))
	testing.expect(t, !game.build_tower_mode)
}

@(test)
test_tower_fires_at_enemies_in_radius_and_ignores_out_of_range :: proc(t: ^testing.T) {
	game: Game
	init_game(&game)
	defer delete_game(&game)

	game.mode = .Sandbox
	tower_id, ok := build_tower(&game, .Player, {300, 300})
	testing.expect(t, ok && tower_id == 1)

	// Friendly unit inside radius and enemy outside radius should not trigger fire.
	ally := make_shape(.Square, .Player, {360, 300}, id = 1)
	far_enemy := make_shape(.Circle, .AI, {300 + TOWER_ATTACK_RANGE + 50, 300}, id = 2)
	append(&game.shapes, ally, far_enemy)

	update_towers(&game, FIXED_DT)
	testing.expect_value(t, len(game.projectiles), 0)

	// Move enemy inside TOWER_ATTACK_RANGE: tower aims, flashes, fires, and deals damage on impact.
	game.shapes[1].pos = {300, 300 + 160}
	update_towers(&game, FIXED_DT)
	if !testing.expect_value(t, len(game.projectiles), 1) {
		return
	}
	testing.expect(t, abs(game.towers[0].facing - math.PI * 0.5) < 1e-3, "tower should aim down at enemy")
	testing.expect_value(t, game.towers[0].attack_flash, ATTACK_FLASH_DURATION)

	start_hp := game.shapes[1].hp
	for _ in 0 ..< 40 {
		advance_projectiles(&game, FIXED_DT)
	}
	testing.expect_value(t, game.shapes[1].hp, start_hp - TOWER_ATTACK_DAMAGE)
}

@(test)
test_units_can_attack_and_destroy_enemy_tower :: proc(t: ^testing.T) {
	game: Game
	init_game(&game)
	defer delete_game(&game)

	game.mode = .Sandbox
	tower_id, ok := build_tower(&game, .AI, {900, 300})
	testing.expect(t, ok && tower_id == 1)

	u1 := make_shape(.Circle, .Player, {860, 280}, id = 1)
	u2 := make_shape(.Circle, .Player, {860, 320}, id = 2)
	u3 := make_shape(.Square, .Player, {840, 300}, id = 3)
	u4 := make_shape(.Triangle, .Player, {790, 300}, id = 4)
	u1.selected = true
	u2.selected = true
	u3.selected = true
	u4.selected = true
	append(&game.shapes, u1, u2, u3, u4)

	enqueue_selected_command(&game, .Attack_Tower, target_id = tower_id)
	for _ in 0 ..< 600 {
		step_simulation(&game, FIXED_DT)
		if len(game.towers) == 0 {
			break
		}
	}
	testing.expect_value(t, len(game.towers), 0)
	// Let any in-flight projectiles toward the destroyed tower finish cleanly without errors.
	for _ in 0 ..< 40 {
		step_simulation(&game, FIXED_DT)
	}
	testing.expect_value(t, len(game.projectiles), 0)
}

@(test)
test_shape_id_index_stays_consistent_across_mutations :: proc(t: ^testing.T) {
	game: Game
	init_game(&game)
	defer delete_game(&game)

	a := make_shape(.Square, .Player, {100, 100}, id = 10)
	b := make_shape(.Triangle, .AI, {200, 100}, id = 25)
	c := make_shape(.Circle, .Player, {300, 100}, id = 42)
	append(&game.shapes, a, b, c)

	// Build O(1) index and verify lookups.
	rebuild_shape_id_index(&game)
	testing.expect(t, game.shape_index_valid)
	idx_b, ok_b := find_shape_index_by_id(&game, 25)
	testing.expect(t, ok_b && idx_b == 1)
	idx_c, ok_c := find_shape_index_by_id(&game, 42)
	testing.expect(t, ok_c && idx_c == 2)
	_, ok_missing := find_shape_index_by_id(&game, 999)
	testing.expect(t, !ok_missing)

	// Kill shape #10 (index 0) and compact: shapes #25 and #42 shift left to indices 0 and 1.
	game.shapes[0].hp = 0
	_, ok_dead := find_shape_index_by_id(&game, 10)
	testing.expect(t, !ok_dead, "dead unit should not be returned by default")
	idx_dead, ok_dead_any := find_shape_index_by_id(&game, 10, include_dead = true)
	testing.expect(t, ok_dead_any && idx_dead == 0)

	remove_dead_shapes(&game)
	testing.expect(t, !game.shape_index_valid, "compaction must invalidate cached ID index")

	// Even before next tick's rebuild, fallback scan finds shifted units accurately.
	idx_c_after, ok_c_after := find_shape_index_by_id(&game, 42)
	testing.expect(t, ok_c_after && idx_c_after == 1)

	// After rebuild, O(1) map points to the new compacted indices.
	rebuild_shape_id_index(&game)
	testing.expect(t, game.shape_index_valid)
	idx_b_rebuilt, ok_b_rebuilt := find_shape_index_by_id(&game, 25)
	testing.expect(t, ok_b_rebuilt && idx_b_rebuilt == 0)
	idx_c_rebuilt, ok_c_rebuilt := find_shape_index_by_id(&game, 42)
	testing.expect(t, ok_c_rebuilt && idx_c_rebuilt == 1)
	_, ok_removed := find_shape_index_by_id(&game, 10)
	testing.expect(t, !ok_removed)
}

@(test)
test_pan_mode_drag_and_key_rebind :: proc(t: ^testing.T) {
	game: Game
	defer delete_game(&game)

	// Default pan binding is Left Alt (+ LMB).
	default_pan := effective_settings(&game).pan_binding
	testing.expect_value(t, default_pan.kind, Pan_Input_Kind.Key)
	testing.expect_value(t, default_pan.key, rl.KeyboardKey.LEFT_ALT)

	// Open Settings and click Pan Camera value pill to enter rebind mode.
	enter_main_menu(&game)
	open_settings(&game, .Main_Menu)
	_, rows, set_btns := layout_settings(1280, 720)

	pan_row_idx := -1
	for row, i in rows {
		if row.id == .Pan_Key {
			pan_row_idx = i
			break
		}
	}
	if !testing.expect(t, pan_row_idx >= 0, "Settings should contain Pan_Key row") {
		return
	}
	pan_row := rows[pan_row_idx]
	val_center := rl.Vector2 {
		pan_row.value_rect.x + pan_row.value_rect.width * 0.5,
		pan_row.value_rect.y + pan_row.value_rect.height * 0.5,
	}
	testing.expect(t, handle_menu_click(&game, val_center, 1280, 720))
	testing.expect(t, game.rebinding_pan_key)

	// Pressing ESC cancels rebind without modifying the bound input.
	testing.expect(t, apply_pan_key_rebind(&game, .ESCAPE))
	testing.expect(t, !game.rebinding_pan_key)
	testing.expect_value(t, game.settings.pan_binding.kind, Pan_Input_Kind.Key)
	testing.expect_value(t, game.settings.pan_binding.key, rl.KeyboardKey.LEFT_ALT)

	// Re-enter rebind mode and bind keyboard Space.
	testing.expect(t, handle_menu_click(&game, val_center, 1280, 720))
	testing.expect(t, apply_pan_key_rebind(&game, .SPACE))
	testing.expect(t, !game.rebinding_pan_key)
	testing.expect_value(t, game.settings.pan_binding.kind, Pan_Input_Kind.Key)
	testing.expect_value(t, game.settings.pan_binding.key, rl.KeyboardKey.SPACE)

	// Re-enter rebind mode and bind Mouse 4 (.SIDE); LMB is rejected.
	testing.expect(t, handle_menu_click(&game, val_center, 1280, 720))
	testing.expect(t, !apply_pan_mouse_rebind(&game, .LEFT))
	testing.expect(t, game.rebinding_pan_key)
	testing.expect(t, apply_pan_mouse_rebind(&game, .SIDE))
	testing.expect(t, !game.rebinding_pan_key)
	testing.expect_value(t, game.settings.pan_binding.kind, Pan_Input_Kind.Mouse)
	testing.expect_value(t, game.settings.pan_binding.mouse, rl.MouseButton.SIDE)
	testing.expect_value(t, pan_binding_label(game.settings.pan_binding), cstring("Mouse 4"))

	// Bind RMB (.RIGHT) as mouse pan button.
	testing.expect(t, handle_menu_click(&game, val_center, 1280, 720))
	testing.expect(t, apply_pan_mouse_rebind(&game, .RIGHT))
	testing.expect_value(t, game.settings.pan_binding.kind, Pan_Input_Kind.Mouse)
	testing.expect_value(t, game.settings.pan_binding.mouse, rl.MouseButton.RIGHT)

	// Reset Defaults restores Left Alt (+ LMB).
	reset_center := rl.Vector2 {
		set_btns[0].rect.x + set_btns[0].rect.width * 0.5,
		set_btns[0].rect.y + set_btns[0].rect.height * 0.5,
	}
	testing.expect(t, handle_menu_click(&game, reset_center, 1280, 720))
	testing.expect_value(t, game.settings.pan_binding.kind, Pan_Input_Kind.Key)
	testing.expect_value(t, game.settings.pan_binding.key, rl.KeyboardKey.LEFT_ALT)

	// Pan drag math: dragging mouse +100px right at 0.8x zoom moves camera -125 world px left,
	// keeping the grabbed world point glued under the cursor.
	start_level(&game, .Arena, .Match)
	game.camera.zoom = 0.8
	focus_camera_on(&game, {1152, 544}, 1280, 720)
	start_cam_x := game.camera.pos.x
	grab_screen := rl.Vector2{600, 360}
	grab_world := screen_to_world(&game, grab_screen, 1280, 720)

	start_camera_pan(&game, grab_screen, .LEFT, 1280, 720)
	testing.expect(t, game.camera.panning)
	testing.expect_value(t, game.camera.pan_button, rl.MouseButton.LEFT)

	drag_screen := rl.Vector2{700, 360}
	apply_camera_pan_drag(&game, drag_screen, 1280, 720)
	testing.expect(t, abs((game.camera.pos.x - start_cam_x) - (-125.0)) < 1e-2)
	world_under_cursor := screen_to_world(&game, drag_screen, 1280, 720)
	testing.expect(t, abs(world_under_cursor.x - grab_world.x) < 1e-2)
	testing.expect(t, abs(world_under_cursor.y - grab_world.y) < 1e-2)
}

release_selection :: proc(game: ^Game, start, end: rl.Vector2, now: f64) {
	game.selection_start = start
	game.selecting = true
	finish_selection(game, end, now)
}
