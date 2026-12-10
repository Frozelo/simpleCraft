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
	now := rl.GetTime()
	for group in Control_Group {
		if !control_group_pressed(group) {
			continue
		}
		if ctrl {
			set_control_group(game, group)
			game.has_last_group = false
		} else {
			select_control_group(game, group)
			is_double :=
				game.has_last_group &&
				game.last_group_selected == group &&
				now >= game.last_group_at &&
				now - game.last_group_at <= DOUBLE_CLICK_INTERVAL
			if is_double {
				focus_camera_on_control_group(
					game,
					group,
					rl.GetScreenWidth(),
					rl.GetScreenHeight(),
				)
				game.has_last_group = false
			} else {
				game.last_group_at = now
				game.last_group_selected = group
				game.has_last_group = true
			}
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
	game.group_bases[group] = false

	if game.bases[.Player].selected && base_is_alive(game.bases[.Player]) {
		game.group_bases[group] = true
		return
	}

	for shape in game.shapes {
		if shape.team != .Player || !shape.selected {
			continue
		}
		append(&game.groups[group], shape.id)
	}
}

select_control_group :: proc(game: ^Game, group: Control_Group) {
	if game.group_bases[group] {
		if base_is_alive(game.bases[.Player]) {
			select_player_base(game)
		} else {
			game.group_bases[group] = false
		}
		return
	}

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

select_shape_by_id :: proc(game: ^Game, id: u32) {
	for &shape in game.shapes {
		shape.selected = shape.team == .Player && shape.hp > 0 && shape.id == id
	}
	game.bases[.Player].selected = false
	game.has_last_click = false
}

deselect_shape_by_id :: proc(game: ^Game, id: u32) {
	for &shape in game.shapes {
		if shape.id == id {
			shape.selected = false
		}
	}
	game.has_last_click = false
}

filter_selection_to_type :: proc(game: ^Game, shape_type: Shape_Type) {
	for &shape in game.shapes {
		if shape.selected && shape.shape_type != shape_type {
			shape.selected = false
		}
	}
	game.has_last_click = false
}

delete_selection_panel_layout :: proc(layout: ^Selection_Panel_Layout) {
	delete(layout.cards)
	layout.total = 0
	layout.overflow = 0
	layout.panel_rect = {}
}

layout_selection_panel :: proc(
	game: ^Game,
	screen_width, screen_height: i32,
) -> Selection_Panel_Layout {
	layout: Selection_Panel_Layout

	selected_indices: [dynamic]int
	defer delete(selected_indices)
	for shape, i in game.shapes {
		if shape.team == .Player && shape.selected && shape.hp > 0 {
			append(&selected_indices, i)
		}
	}

	layout.total = len(selected_indices)
	if layout.total == 0 {
		return layout
	}

	// Keep cards grouped by Shape_Type and stably ordered by ID so taking damage never shifts cards.
	for i in 1 ..< len(selected_indices) {
		key_idx := selected_indices[i]
		key_shape := game.shapes[key_idx]
		j := i - 1
		for j >= 0 {
			cur_shape := game.shapes[selected_indices[j]]
			should_swap :=
				cur_shape.shape_type > key_shape.shape_type ||
				(cur_shape.shape_type == key_shape.shape_type && cur_shape.id > key_shape.id)
			if !should_swap {
				break
			}
			selected_indices[j + 1] = selected_indices[j]
			j -= 1
		}
		selected_indices[j + 1] = key_idx
	}

	shown := min(layout.total, SELECTION_PANEL_MAX_CARDS)
	layout.overflow = layout.total - shown

	cols := min(shown, SELECTION_PANEL_COLS)
	rows := (shown + SELECTION_PANEL_COLS - 1) / SELECTION_PANEL_COLS

	card_size := f32(SELECTION_PANEL_CARD_SIZE)
	card_gap := f32(SELECTION_PANEL_CARD_GAP)
	pad := f32(SELECTION_PANEL_PAD)
	header_h := f32(SELECTION_PANEL_HEADER_H)
	margin := f32(SELECTION_PANEL_MARGIN)

	grid_w := f32(cols) * card_size + f32(max(0, cols - 1)) * card_gap
	grid_h := f32(rows) * card_size + f32(max(0, rows - 1)) * card_gap
	panel_w := max(grid_w + pad * 2, f32(SELECTION_PANEL_MIN_WIDTH))
	panel_h := pad + header_h + grid_h + pad

	panel_x := (f32(screen_width) - panel_w) * 0.5
	panel_y := f32(screen_height) - margin - panel_h
	layout.panel_rect = {x = panel_x, y = panel_y, width = panel_w, height = panel_h}

	grid_start_x := panel_x + (panel_w - grid_w) * 0.5
	grid_start_y := panel_y + pad + header_h

	reserve(&layout.cards, shown)
	for i in 0 ..< shown {
		shape := game.shapes[selected_indices[i]]
		col := i % SELECTION_PANEL_COLS
		row := i / SELECTION_PANEL_COLS
		cx := grid_start_x + f32(col) * (card_size + card_gap)
		cy := grid_start_y + f32(row) * (card_size + card_gap)
		append(
			&layout.cards,
			Selection_Panel_Card {
				unit_id = shape.id,
				shape_type = shape.shape_type,
				hp = shape.hp,
				max_hp = SHAPE_DEFINITIONS[shape.shape_type].max_hp,
				rect = {x = cx, y = cy, width = card_size, height = card_size},
			},
		)
	}

	return layout
}

// Handles a left click on the bottom selected-units panel. Returns true if the click was consumed.
selection_panel_click :: proc(
	game: ^Game,
	mouse: rl.Vector2,
	screen_width, screen_height: i32,
	shift_held, ctrl_held: bool,
) -> bool {
	layout := layout_selection_panel(game, screen_width, screen_height)
	defer delete_selection_panel_layout(&layout)
	if layout.total == 0 || !rl.CheckCollisionPointRec(mouse, layout.panel_rect) {
		return false
	}

	for card in layout.cards {
		if !rl.CheckCollisionPointRec(mouse, card.rect) {
			continue
		}
		if shift_held {
			deselect_shape_by_id(game, card.unit_id)
		} else if ctrl_held {
			filter_selection_to_type(game, card.shape_type)
		} else {
			select_shape_by_id(game, card.unit_id)
		}
		return true
	}

	// Clicked inside panel padding between cards: consume without clearing unit selection.
	return true
}

layout_production_panel :: proc(
	game: ^Game,
	screen_width, screen_height: i32,
) -> (
	layout: Production_Panel_Layout,
) {
	base := game.bases[.Player]
	if !base_is_alive(base) || !base.selected {
		return layout
	}

	pad: f32 = 10
	card_w: f32 = 98
	card_h: f32 = 68
	card_gap: f32 = 7
	slot_size: f32 = 26
	slot_gap: f32 = 6

	panel_w := pad * 2 + card_w * 4 + card_gap * 3
	panel_h: f32 = 142
	panel_x := f32(screen_width) - panel_w - 12
	panel_y := f32(screen_height) - panel_h - 12

	layout.visible = true
	layout.panel_rect = {x = panel_x, y = panel_y, width = panel_w, height = panel_h}

	specs := [3]struct {
		shape_type: Shape_Type,
		hotkey:     cstring,
	}{
		{.Square, "Q"},
		{.Triangle, "W"},
		{.Circle, "E"},
	}

	cards_y := panel_y + 28
	for spec, i in specs {
		cx := panel_x + pad + f32(i) * (card_w + card_gap)
		layout.buttons[i] = Production_Panel_Button {
			shape_type = spec.shape_type,
			hotkey     = spec.hotkey,
			rect       = {x = cx, y = cards_y, width = card_w, height = card_h},
		}
	}
	layout.tower_btn_rect = {
		x      = panel_x + pad + 3 * (card_w + card_gap),
		y      = cards_y,
		width  = card_w,
		height = card_h,
	}

	queue_y := cards_y + card_h + 10
	for i in 0 ..< MAX_BUILD_QUEUE {
		sx := panel_x + pad + f32(i) * (slot_size + slot_gap)
		layout.slots[i] = {x = sx, y = queue_y, width = slot_size, height = slot_size}
	}

	queue_end_x := panel_x + pad + f32(MAX_BUILD_QUEUE) * slot_size + f32(MAX_BUILD_QUEUE - 1) * slot_gap
	bar_x := queue_end_x + 12
	bar_w := panel_x + panel_w - pad - bar_x
	layout.bar_rect = {x = bar_x, y = queue_y + slot_size - 8, width = bar_w, height = 7}
	return layout
}

// Handles a left click on the bottom-right HQ production panel. Returns true if consumed.
production_panel_click :: proc(
	game: ^Game,
	mouse: rl.Vector2,
	screen_width, screen_height: i32,
) -> bool {
	layout := layout_production_panel(game, screen_width, screen_height)
	if !layout.visible || !rl.CheckCollisionPointRec(mouse, layout.panel_rect) {
		return false
	}

	for btn in layout.buttons {
		if rl.CheckCollisionPointRec(mouse, btn.rect) {
			enqueue_base_command(game, .Player, .Train_Unit, shape_type = btn.shape_type)
			return true
		}
	}

	if rl.CheckCollisionPointRec(mouse, layout.tower_btn_rect) {
		game.attack_move_targeting = false
		game.build_tower_mode = !game.build_tower_mode
		return true
	}

	// Consume clicks on panel background so HQ stays selected.
	return true
}
