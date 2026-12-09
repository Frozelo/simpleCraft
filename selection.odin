package game

import rl "vendor:raylib"

finish_selection :: proc(game: ^Game, end: rl.Vector2, now: f64) {
	dx := end.x - game.selection_start.x
	dy := end.y - game.selection_start.y
	add_mode := rl.IsKeyDown(.LEFT_SHIFT) || rl.IsKeyDown(.RIGHT_SHIFT)
	// Compare squared distances so the threshold does not require a square root.
	if dx * dx + dy * dy > SELECTION_DRAG_THRESHOLD * SELECTION_DRAG_THRESHOLD {
		select_shapes(game, selection_rect(game.selection_start, end), add_mode)
		game.has_last_click = false
	} else {
		select_clicked_shape(game, end, now, add_mode)
	}
	game.selecting = false
}

select_clicked_shape :: proc(game: ^Game, position: rl.Vector2, now: f64, add_mode: bool) {
	index := shape_at(game, position)
	if index < 0 {
		if !add_mode {
			if base_contains_point(game.bases[.Player], position) {
				select_player_base(game)
				return
			}
			clear_selection(game)
			game.bases[.Player].selected = false
			game.has_last_click = false
		}
		return
	}

	game.bases[.Player].selected = false

	shape := game.shapes[index]
	is_double_click :=
		game.has_last_click &&
		index == game.last_click_shape_index &&
		now >= game.last_click_at &&
		now - game.last_click_at <= DOUBLE_CLICK_INTERVAL
	if is_double_click {
		if add_mode {
			add_shapes_of_type(game, shape.shape_type)
		} else {
			select_all_shapes_of_type(game, shape.shape_type)
		}
		game.has_last_click = false
		return
	}

	if add_mode {
		game.shapes[index].selected = true
	} else {
		select_shape(game, index)
	}

	game.last_click_at = now
	game.last_click_shape_index = index
	game.has_last_click = true
}

update_control_groups :: proc(game: ^Game) {
	ctrl := rl.IsKeyDown(.LEFT_CONTROL) || rl.IsKeyDown(.RIGHT_CONTROL)
	for group in Control_Group {
		if !control_group_pressed(group) {
			continue
		}
		if ctrl {
			set_control_group(game, group)
		} else {
			select_control_group(game, group)
		}
	}
}

control_group_pressed :: proc(group: Control_Group) -> bool {
	return(
		rl.IsKeyPressed(CONTROL_GROUP_KEYS[group]) ||
		rl.IsKeyPressed(CONTROL_GROUP_NUMPAD_KEYS[group]) \
	)
}

set_control_group :: proc(game: ^Game, group: Control_Group) {
	clear(&game.groups[group])
	for shape in game.shapes {
		if shape.team != .Player || !shape.selected {
			continue
		}
		append(&game.groups[group], shape.id)
	}
}

select_control_group :: proc(game: ^Game, group: Control_Group) {
	members := game.groups[group][:]
	if len(members) == 0 {
		return
	}

	found := false
	for shape in game.shapes {
		if shape.team == .Player && id_list_contains(members, shape.id) {
			found = true
			break
		}
	}
	if !found {
		return
	}

	for &shape in game.shapes {
		shape.selected = shape.team == .Player && id_list_contains(members, shape.id)
	}
	game.bases[.Player].selected = false
	game.has_last_click = false
}

remove_ids_from_control_groups :: proc(game: ^Game, removed: []u32) {
	if len(removed) == 0 {
		return
	}
	for group in Control_Group {
		remove_ids(&game.groups[group], removed)
	}
}

remove_ids :: proc(members: ^[dynamic]u32, removed: []u32) {
	if len(members) == 0 {
		return
	}

	kept := 0
	for i in 0 ..< len(members) {
		id := members[i]
		if id_list_contains(removed, id) {
			continue
		}
		if kept != i {
			members[kept] = id
		}
		kept += 1
	}
	resize(members, kept)
}

id_list_contains :: proc(ids: []u32, id: u32) -> bool {
	for existing in ids {
		if existing == id {
			return true
		}
	}
	return false
}

select_shapes :: proc(game: ^Game, rect: rl.Rectangle, additive: bool) {
	if !additive {
		game.bases[.Player].selected = false
	}
	for &shape in game.shapes {
		hit := shape.team == .Player && shape_intersects_rect(shape, rect)
		if additive {
			if hit {
				shape.selected = true
				game.bases[.Player].selected = false
			}
		} else {
			shape.selected = hit
		}
	}
}

shape_at :: proc(game: ^Game, position: rl.Vector2) -> int {
	for i := len(game.shapes) - 1; i >= 0; i -= 1 {
		shape := game.shapes[i]
		if shape.team == .Player && shape_contains_point(shape, position) {
			return i
		}
	}
	return -1
}

select_shape :: proc(game: ^Game, index: int) {
	for &shape in game.shapes {
		shape.selected = false
	}
	game.shapes[index].selected = game.shapes[index].team == .Player
}

select_all_shapes_of_type :: proc(game: ^Game, shape_type: Shape_Type) {
	for &shape in game.shapes {
		shape.selected = shape.team == .Player && shape.shape_type == shape_type
	}
}

add_shapes_of_type :: proc(game: ^Game, shape_type: Shape_Type) {
	for &shape in game.shapes {
		if shape.team == .Player && shape.shape_type == shape_type {
			shape.selected = true
		}
	}
}

clear_selection :: proc(game: ^Game) {
	for &shape in game.shapes {
		shape.selected = false
	}
}

has_selected_player_units :: proc(game: ^Game) -> bool {
	for shape in game.shapes {
		if shape.team == .Player && shape.selected && shape.hp > 0 {
			return true
		}
	}
	return false
}

select_player_base :: proc(game: ^Game) {
	if !base_is_alive(game.bases[.Player]) {
		return
	}
	clear_selection(game)
	game.bases[.Player].selected = true
	game.has_last_click = false
	game.attack_move_targeting = false
}
