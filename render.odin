package game

import "core:fmt"
import rl "vendor:raylib"

draw :: proc(game: ^Game) {
	settings := effective_settings(game)
	tactical := settings.visual_style == .Tactical
	screen_w := rl.GetScreenWidth()
	screen_h := rl.GetScreenHeight()
	cam := make_world_camera(game, screen_w, screen_h)
	world_w, world_h := map_world_size(game)

	show_hud := game.screen == .Playing || game.screen == .Pause

	rl.BeginMode2D(cam)
	floor_col := rl.Color{16, 19, 26, 255} if tactical else rl.Color{8, 8, 12, 255}
	rl.DrawRectangleRec({0, 0, world_w, world_h}, floor_col)
	rl.DrawRectangleLinesEx({0, 0, world_w, world_h}, 2.0 / cam.zoom, {54, 62, 78, 220})

	draw_tile_map(game)
	draw_control_points(game)
	draw_click_markers(game)
	draw_bases(game)
	world_mouse := screen_to_world(game, rl.GetMousePosition(), screen_w, screen_h)
	draw_towers(game, world_mouse)

	selection: rl.Rectangle
	if show_hud && game.selecting {
		selection = selection_rect(game.selection_start, world_mouse)
		rl.DrawRectangleRec(selection, rl.Fade(rl.SKYBLUE, 0.2))
	}

	selected := 0
	pre_selected := 0
	player_count := 0
	enemy_count := 0
	counts: [Shape_Type]int
	for shape in game.shapes {
		counts[shape.shape_type] += 1

		color := team_color(game, shape.team)
		if shape.team == .Player {
			player_count += 1
		} else {
			enemy_count += 1
		}
		if shape.team == .Player && shape.selected {
			selected += 1
		}
		preview :=
			show_hud &&
			game.selecting &&
			shape.team == .Player &&
			shape_intersects_rect(shape, selection)
		if preview {
			pre_selected += 1
		}

		if tactical {
			if preview {
				draw_tactical_selection_ring(shape, rl.ORANGE)
			} else if show_hud && shape.team == .Player && shape.selected {
				draw_tactical_selection_ring(shape, rl.GOLD)
			}
			draw_tactical_unit(shape, color)
		} else {
			draw_color := rl.WHITE if shape.hit_flash > 0 else color
			draw_shape(shape, draw_color)
			if preview {
				draw_shape_outline(shape, rl.ORANGE)
			} else if show_hud && shape.team == .Player && shape.selected {
				draw_shape_outline(shape, rl.GOLD)
			}
		}

		def := SHAPE_DEFINITIONS[shape.shape_type]
		show_hp := false
		switch settings.hp_bar_mode {
		case .Damaged_Or_Selected:
			show_hp = shape.hp < def.max_hp || (shape.team == .Player && shape.selected)
		case .Always:
			show_hp = true
		case .Selected_Only:
			show_hp = shape.team == .Player && shape.selected
		}
		if show_hud && show_hp {
			draw_hp_bar(shape)
		}
	}

	draw_projectiles(game)

	if show_hud && game.build_tower_mode {
		draw_tower_placement_preview(game, world_mouse, cam.zoom)
	}
	if show_hud && game.selecting {
		rl.DrawRectangleLinesEx(selection, 1.0 / cam.zoom, rl.SKYBLUE)
	}
	rl.EndMode2D()

	if show_hud {
		if game.attack_move_targeting {
			draw_attack_cursor(rl.GetMousePosition())
		}

		for shape_type in Shape_Type {
			rl.DrawText(
				fmt.ctprintf("%s: %d", unit_display_name(game, shape_type, plural = true), counts[shape_type]),
				10,
				i32(50 + 20 * int(shape_type)),
				20,
				rl.LIGHTGRAY,
			)
		}

		rl.DrawText(
			fmt.ctprintf("Player: %d", player_count),
			10,
			i32(50 + 20 * len(Shape_Type)),
			20,
			team_color(game, .Player),
		)
		rl.DrawText(
			fmt.ctprintf("Enemy: %d", enemy_count),
			10,
			i32(70 + 20 * len(Shape_Type)),
			20,
			team_color(game, .AI),
		)
		rl.DrawText(fmt.ctprintf("Selected: %d", selected), 10, 10, 20, team_color(game, .Player))
		rl.DrawText(fmt.ctprintf("PreSelected: %d", pre_selected), 10, 30, 20, rl.GRAY)
		draw_strategy_hud(game)
		draw_mode_hud(game)
		draw_minimap(game)
		draw_control_groups(game)
		draw_selection_panel(game)
		draw_notice(game)
		draw_match_overlay(game)
	}

	draw_menu(game)
}

dominant_shape_type :: proc(game: ^Game, ids: []u32) -> (result: Shape_Type, ok: bool) {
	counts: [Shape_Type]int
	for shape in game.shapes {
		if !id_list_contains(ids, shape.id) {
			continue
		}
		counts[shape.shape_type] += 1
	}

	best: Shape_Type
	best_count := 0

	for shape_type in Shape_Type {
		if counts[shape_type] > best_count {
			best = shape_type
			best_count = counts[shape_type]
		}
	}

	return best, best_count > 0
}

control_group_entries :: proc(game: ^Game) -> [dynamic]Control_Group_Entry {
	entries: [dynamic]Control_Group_Entry
	player_base_alive := base_is_alive(game.bases[.Player])
	for group in Control_Group {
		if game.group_bases[group] && player_base_alive {
			append(&entries, Control_Group_Entry{group = group, count = 1, has_base = true})
			continue
		}
		count := len(game.groups[group])
		if count == 0 {
			continue
		}
		append(&entries, Control_Group_Entry{group = group, count = count})
	}
	return entries
}

layout_control_group_chips :: proc(
	entries: []Control_Group_Entry,
	widths: []i32,
	screen_width, screen_height, reserved_right: i32,
) -> [dynamic]Control_Group_Chip {
	chips: [dynamic]Control_Group_Chip
	if len(entries) == 0 || len(widths) != len(entries) {
		return chips
	}

	margin := i32(CONTROL_GROUP_HUD_MARGIN)
	gap := i32(CONTROL_GROUP_HUD_GAP)
	height := i32(CONTROL_GROUP_HUD_CHIP_HEIGHT)
	limit := reserved_right
	if screen_width - margin < limit {
		limit = screen_width - margin
	}

	x := margin
	y := screen_height - margin - height
	for entry, i in entries {
		width := widths[i]
		if x > margin && x + width > limit {
			x = margin
			y -= height + gap
		}
		append(
			&chips,
			Control_Group_Chip {
				group = entry.group,
				count = entry.count,
				has_base = entry.has_base,
				x = x,
				y = y,
				width = width,
				height = height,
			},
		)
		x += width + gap
	}
	return chips
}

draw_control_groups :: proc(game: ^Game) {
	entries := control_group_entries(game)
	defer delete(entries)
	if len(entries) == 0 {
		return
	}

	widths := make([]i32, len(entries))
	defer delete(widths)
	keys := make([]cstring, len(entries))
	defer delete(keys)
	counts := make([]cstring, len(entries))
	defer delete(counts)
	pad := i32(CONTROL_GROUP_HUD_PAD)
	for entry, i in entries {
		keys[i] = fmt.ctprintf("%s", CONTROL_GROUP_LABEL[entry.group])
		counts[i] = "HQ" if entry.has_base else fmt.ctprintf("%d", entry.count)
		mark_width := rl.MeasureText(keys[i], CONTROL_GROUP_HUD_KEY_MARK)
		count_width := rl.MeasureText(counts[i], CONTROL_GROUP_HUD_COUNT_FONT)
		content := mark_width + 4 + CONTROL_GROUP_HUD_ICON
		widths[i] = max(content, count_width) + pad * 2
		if widths[i] < CONTROL_GROUP_HUD_MIN_WIDTH {
			widths[i] = CONTROL_GROUP_HUD_MIN_WIDTH
		}
	}

	screen_width := rl.GetScreenWidth()
	screen_height := rl.GetScreenHeight()
	notice_width := rl.MeasureText(fmt.ctprintf("%s", PLACEMENT_BLOCKED_TEXT), 20)
	// Stop short of the centered placement notice, bottom selected-units panel, and HQ panel.
	reserved_edge := (screen_width - notice_width) / 2
	sel_layout := layout_selection_panel(game, screen_width, screen_height)
	defer delete_selection_panel_layout(&sel_layout)
	if sel_layout.total > 0 {
		reserved_edge = min(reserved_edge, i32(sel_layout.panel_rect.x))
	}
	prod_layout := layout_production_panel(game, screen_width, screen_height)
	if prod_layout.visible {
		reserved_edge = min(reserved_edge, i32(prod_layout.panel_rect.x))
	}
	chips_bottom := screen_height
	minimap := layout_minimap(game, screen_width, screen_height)
	if minimap.visible {
		chips_bottom = i32(minimap.panel_rect.y)
	}
	chips := layout_control_group_chips(
		entries[:],
		widths,
		screen_width,
		chips_bottom,
		reserved_edge - CONTROL_GROUP_HUD_GAP,
	)
	defer delete(chips)

	player_color := team_color(game, .Player)
	tactical := effective_settings(game).visual_style == .Tactical
	base_selected := game.bases[.Player].selected && base_is_alive(game.bases[.Player])
	for chip, i in chips {
		shape_type, has_shape := dominant_shape_type(game, game.groups[chip.group][:])
		draw_control_group_chip(
			chip,
			keys[i],
			counts[i],
			shape_type,
			has_shape,
			player_color,
			tactical,
			chip.has_base && base_selected,
		)
	}
}

draw_control_group_chip :: proc(
	chip: Control_Group_Chip,
	key, count: cstring,
	shape_type: Shape_Type,
	has_shape: bool,
	icon_color: rl.Color,
	tactical: bool,
	highlighted: bool,
) {
	chip_rect := rl.Rectangle {
		x      = f32(chip.x),
		y      = f32(chip.y),
		width  = f32(chip.width),
		height = f32(chip.height),
	}
	rl.DrawRectangleRounded(chip_rect, 0.2, 6, {44, 46, 58, 245} if highlighted else {36, 36, 42, 235})
	if highlighted {
		rl.DrawRectangleRoundedLinesEx(chip_rect, 0.2, 6, 1.4, rl.GOLD)
	}

	key_y := chip.y + CONTROL_GROUP_HUD_PAD
	rl.DrawText(
		key,
		chip.x + CONTROL_GROUP_HUD_PAD,
		key_y,
		CONTROL_GROUP_HUD_KEY_MARK,
		rl.GOLD if highlighted else rl.GRAY,
	)

	mark_width := rl.MeasureText(key, CONTROL_GROUP_HUD_KEY_MARK)
	center := rl.Vector2 {
		f32(chip.x + CONTROL_GROUP_HUD_PAD + mark_width + 4) + f32(CONTROL_GROUP_HUD_ICON) / 2,
		f32(key_y) + f32(CONTROL_GROUP_HUD_KEY_FONT) / 2,
	}
	if chip.has_base {
		if tactical {
			draw_tactical_base_icon(center, f32(CONTROL_GROUP_HUD_ICON), icon_color)
		} else {
			rl.DrawRectangleRec(square_rect(center, f32(CONTROL_GROUP_HUD_ICON)), rl.Fade(icon_color, 0.4))
			rl.DrawRectangleLinesEx(square_rect(center, f32(CONTROL_GROUP_HUD_ICON)), 1.5, icon_color)
		}
	} else if has_shape {
		if tactical {
			draw_tactical_unit_icon(center, shape_type, f32(CONTROL_GROUP_HUD_ICON), icon_color)
		} else {
			draw_shape_icon(center, shape_type, f32(CONTROL_GROUP_HUD_ICON), icon_color)
		}
	}

	count_width := rl.MeasureText(count, CONTROL_GROUP_HUD_COUNT_FONT)
	count_x := chip.x + (chip.width - count_width) / 2
	count_y := key_y + CONTROL_GROUP_HUD_KEY_FONT + CONTROL_GROUP_HUD_LINE_GAP
	label_col := rl.GOLD if chip.has_base else rl.GRAY
	rl.DrawText(count, count_x, count_y, CONTROL_GROUP_HUD_COUNT_FONT, label_col)
}

draw_shape_icon :: proc(center: rl.Vector2, shape_type: Shape_Type, size: f32, color: rl.Color) {
	switch SHAPE_DEFINITIONS[shape_type].geometry {
	case .Square:
		rl.DrawRectangleRec(square_rect(center, size), color)
	case .Circle:
		rl.DrawCircleV(center, size / 2, color)
	case .Triangle:
		v1, v2, v3 := triangle_vertices(center, size)
		rl.DrawTriangle(v1, v2, v3, color)
	}
}

draw_notice :: proc(game: ^Game) {
	alpha := notice_alpha(game.notice_remaining)
	if alpha <= 0 {
		return
	}

	screen_width := rl.GetScreenWidth()
	screen_height := rl.GetScreenHeight()
	msg := game.notice_text if len(game.notice_text) > 0 else PLACEMENT_BLOCKED_TEXT
	text := fmt.ctprintf("%s", msg)
	font_size: i32 = 20
	width := rl.MeasureText(text, font_size)
	x := (screen_width - width) / 2
	y := screen_height - font_size - 24

	sel_layout := layout_selection_panel(game, screen_width, screen_height)
	defer delete_selection_panel_layout(&sel_layout)
	if sel_layout.total > 0 {
		y = min(y, i32(sel_layout.panel_rect.y) - font_size - 10)
	}

	rl.DrawText(text, x, y, font_size, rl.Fade(rl.RED, alpha))
}

hp_status_color :: proc(ratio: f32) -> rl.Color {
	if ratio <= 0.25 {
		return rl.RED
	}
	if ratio <= 0.5 {
		return rl.YELLOW
	}
	return rl.GREEN
}

draw_selection_panel :: proc(game: ^Game) {
	screen_width := rl.GetScreenWidth()
	screen_height := rl.GetScreenHeight()
	layout := layout_selection_panel(game, screen_width, screen_height)
	defer delete_selection_panel_layout(&layout)
	if layout.total == 0 {
		return
	}

	rl.DrawRectangleRounded(layout.panel_rect, 0.12, 6, {22, 24, 30, 232})
	rl.DrawRectangleRoundedLinesEx(layout.panel_rect, 0.12, 6, 1.5, {70, 76, 92, 220})

	header_text: cstring
	if layout.total == 1 {
		card := layout.cards[0]
		header_text = fmt.ctprintf(
			"%s  %d/%d",
			unit_display_name(game, card.shape_type),
			int(card.hp),
			int(card.max_hp),
		)
	} else if layout.overflow > 0 {
		header_text = fmt.ctprintf("Units: %d (+%d)", layout.total, layout.overflow)
	} else {
		header_text = fmt.ctprintf("Units: %d", layout.total)
	}
	header_font: i32 = 13
	header_w := rl.MeasureText(header_text, header_font)
	header_x := i32(layout.panel_rect.x) + (i32(layout.panel_rect.width) - header_w) / 2
	header_y := i32(layout.panel_rect.y) + SELECTION_PANEL_PAD + 1
	rl.DrawText(header_text, header_x, header_y, header_font, rl.LIGHTGRAY)

	tactical := effective_settings(game).visual_style == .Tactical
	mouse := rl.GetMousePosition()
	for card in layout.cards {
		hovered := rl.CheckCollisionPointRec(mouse, card.rect)
		bg := rl.Color{48, 52, 66, 250} if hovered else rl.Color{32, 34, 42, 240}
		border := rl.GOLD if hovered else rl.Color{66, 70, 84, 220}

		rl.DrawRectangleRounded(card.rect, 0.16, 4, bg)
		rl.DrawRectangleRoundedLinesEx(card.rect, 0.16, 4, 1.5 if hovered else 1.0, border)

		ratio := clamp(card.hp / card.max_hp, 0, 1) if card.max_hp > 0 else f32(0)
		status_color := hp_status_color(ratio)

		icon_center := rl.Vector2 {
			card.rect.x + card.rect.width * 0.5,
			card.rect.y + 16,
		}
		if tactical {
			draw_tactical_unit_icon(icon_center, card.shape_type, 19, status_color)
		} else {
			draw_shape_icon(icon_center, card.shape_type, 18, status_color)
		}

		bar_x := card.rect.x + 4
		bar_y := card.rect.y + card.rect.height - 9
		bar_w := card.rect.width - 8
		bar_h: f32 = 5
		rl.DrawRectangleRec({bar_x, bar_y, bar_w, bar_h}, {18, 18, 22, 230})
		rl.DrawRectangleRec({bar_x, bar_y, bar_w * ratio, bar_h}, status_color)
	}
}

notice_alpha :: proc(remaining: f32) -> f32 {
	if remaining <= 0 {
		return 0
	}
	if remaining >= NOTICE_FADE {
		return 1
	}
	return remaining / NOTICE_FADE
}

draw_shape :: proc(shape: Shape, color: rl.Color) {
	definition := SHAPE_DEFINITIONS[shape.shape_type]
	switch definition.geometry {
	case .Square:
		rl.DrawRectangleRec(square_rect(shape.pos, definition.size), color)
	case .Circle:
		rl.DrawCircleV(shape.pos, definition.size / 2, color)
	case .Triangle:
		v1, v2, v3 := triangle_vertices(shape.pos, definition.size)
		rl.DrawTriangle(v1, v2, v3, color)
	}
}

draw_shape_outline :: proc(shape: Shape, color: rl.Color) {
	definition := SHAPE_DEFINITIONS[shape.shape_type]
	switch definition.geometry {
	case .Square:
		rl.DrawRectangleLinesEx(square_rect(shape.pos, definition.size + 4), 2, color)
	case .Circle:
		rl.DrawCircleLinesV(shape.pos, definition.size / 2 + 3, color)
	case .Triangle:
		v1, v2, v3 := triangle_vertices(shape.pos, definition.size + 4)
		rl.DrawTriangleLines(v1, v2, v3, color)
	}
}

draw_hp_bar :: proc(shape: Shape) {
	def := SHAPE_DEFINITIONS[shape.shape_type]
	if def.max_hp <= 0 {
		return
	}

	ratio := clamp(shape.hp / def.max_hp, 0, 1)
	width := max(def.size, f32(22))
	x := shape.pos.x - width / 2
	y := shape.pos.y - def.size / 2 - HP_BAR_OFFSET_Y - HP_BAR_HEIGHT

	rl.DrawRectangleRec({x = x - 1, y = y - 1, width = width + 2, height = HP_BAR_HEIGHT + 2}, {20, 20, 24, 210})
	rl.DrawRectangleRec({x = x, y = y, width = width * ratio, height = HP_BAR_HEIGHT}, hp_status_color(ratio))
}

draw_projectiles :: proc(game: ^Game) {
	tactical := effective_settings(game).visual_style == .Tactical
	for proj in game.projectiles {
		if !proj.alive {
			continue
		}
		col := team_color(game, proj.team)
		if tactical {
			draw_tactical_projectile(proj, col)
		} else {
			rl.DrawCircleV(proj.pos, PROJECTILE_RADIUS, col)
			rl.DrawCircleV(proj.pos, PROJECTILE_RADIUS * 0.45, rl.WHITE)
		}
	}
}

draw_attack_cursor :: proc(pos: rl.Vector2) {
	arm: f32 = 10
	rl.DrawCircleLinesV(pos, 7, rl.RED)
	rl.DrawLineV({pos.x - arm, pos.y}, {pos.x + arm, pos.y}, rl.RED)
	rl.DrawLineV({pos.x, pos.y - arm}, {pos.x, pos.y + arm}, rl.RED)
}

draw_click_markers :: proc(game: ^Game) {
	for marker in game.click_markers {
		if marker.remaining <= 0 {
			continue
		}
		progress := clamp(marker.remaining / CLICK_MARKER_DURATION, 0, 1)
		radius := 4 + (CLICK_MARKER_MAX_RADIUS - 4) * progress
		color := rl.GREEN if marker.kind == .Move else rl.RED
		rl.DrawCircleLinesV(marker.pos, radius, rl.Fade(color, progress))
	}
}

draw_mode_hud :: proc(game: ^Game) {
	screen_width := rl.GetScreenWidth()
	margin: i32 = 12
	settings := effective_settings(game)

	mode_label: cstring = "MATCH" if game.mode == .Match else "SANDBOX"
	mode_text := fmt.ctprintf("%s  |  %s", LEVEL_DEFINITIONS[game.active_level].name, mode_label)
	mode_color := rl.GOLD if game.mode == .Match else rl.SKYBLUE
	mode_width := rl.MeasureText(mode_text, 18)
	rl.DrawText(mode_text, screen_width - mode_width - margin, 10, 18, mode_color)

	controls_text := fmt.ctprintf(
		"ESC: Menu | %s / Arrows: Pan | Wheel: Zoom",
		pan_binding_hud_hint(settings.pan_binding),
	)
	controls_width := rl.MeasureText(controls_text, 14)
	rl.DrawText(controls_text, screen_width - controls_width - margin, 34, 14, rl.LIGHTGRAY)

	cmd_text: cstring = "F1: Mode | R: Restart | B: Base | T: Tower | A: Atk | S: Stop"
	cmd_width := rl.MeasureText(cmd_text, 14)
	rl.DrawText(cmd_text, screen_width - cmd_width - margin, 52, 14, rl.GRAY)

	if game.mode == .Sandbox {
		spawn_text: cstring =
			"Spawn: F2 Striker | F3 Tank (AI) | F4 Ranger | Backspace: Del" if settings.visual_style == .Tactical else "Spawn: F2 Square | F3 Circle (AI) | F4 Triangle | Backspace: Del"
		spawn_width := rl.MeasureText(spawn_text, 14)
		rl.DrawText(spawn_text, screen_width - spawn_width - margin, 70, 14, rl.GRAY)
	}

	if settings.show_perf_hud {
		perf_text := fmt.ctprintf("FPS: %d | Sim: %.2f ms", rl.GetFPS(), game.last_sim_tick_ms)
		perf_y: i32 = 88 if game.mode == .Sandbox else 70
		perf_width := rl.MeasureText(perf_text, 14)
		rl.DrawText(perf_text, screen_width - perf_width - margin, perf_y, 14, rl.DARKGRAY)
	}
}

draw_match_overlay :: proc(game: ^Game) {
	if game.mode != .Match || game.match_state == .Playing {
		return
	}

	screen_width := rl.GetScreenWidth()
	screen_height := rl.GetScreenHeight()
	rl.DrawRectangle(0, 0, screen_width, screen_height, {0, 0, 0, 150})

	title: cstring = "VICTORY" if game.match_state == .Victory else "DEFEAT"
	title_color := rl.GREEN if game.match_state == .Victory else rl.RED
	title_size: i32 = 56
	title_width := rl.MeasureText(title, title_size)
	title_x := (screen_width - title_width) / 2
	title_y := screen_height / 2 - title_size - 16
	rl.DrawText(title, title_x, title_y, title_size, title_color)

	hint: cstring = "Press R to Restart  |  F1 for Sandbox  |  ESC for Menu"
	hint_size: i32 = 18
	hint_width := rl.MeasureText(hint, hint_size)
	hint_x := (screen_width - hint_width) / 2
	hint_y := title_y + title_size + 14
	rl.DrawText(hint, hint_x, hint_y, hint_size, rl.RAYWHITE)

	mouse := rl.GetMousePosition()
	buttons, count := layout_match_overlay_buttons(game, screen_width, screen_height)
	for i in 0 ..< count {
		draw_menu_button(buttons[i], mouse)
	}
}

draw_tile_map :: proc(game: ^Game) {
	m := game.tile_map
	if !tile_map_active(m) {
		return
	}

	if effective_settings(game).show_grid {
		grid_color := rl.Color{24, 28, 36, 255}
		world_w := f32(m.width) * TILE_SIZE
		world_h := f32(m.height) * TILE_SIZE
		for tx in 0 ..= m.width {
			x := f32(tx) * TILE_SIZE
			rl.DrawLineV({x, 0}, {x, world_h}, grid_color)
		}
		for ty in 0 ..= m.height {
			y := f32(ty) * TILE_SIZE
			rl.DrawLineV({0, y}, {world_w, y}, grid_color)
		}
	}

	tactical := effective_settings(game).visual_style == .Tactical
	for ty in 0 ..< m.height {
		for tx in 0 ..< m.width {
			if !m.blocked[tile_index(m, tx, ty)] {
				continue
			}
			if tactical {
				draw_tactical_wall_tile(tx, ty)
			} else {
				r := tile_rect(tx, ty)
				rl.DrawRectangleRec(r, {48, 54, 66, 255})
				rl.DrawRectangleLinesEx(r, 1, {74, 84, 102, 255})
			}
		}
	}
}

draw_control_points :: proc(game: ^Game) {
	player_col := team_color(game, .Player)
	ai_col := team_color(game, .AI)
	tactical := effective_settings(game).visual_style == .Tactical
	sim_time := f32(game.tick) * FIXED_DT

	for cp in game.control_points {
		if tactical {
			draw_tactical_control_point(cp, player_col, ai_col, sim_time)
			continue
		}

		owner_color := rl.GRAY
		switch cp.owner {
		case .Player:
			owner_color = player_col
		case .AI:
			owner_color = ai_col
		case .Neutral:
			owner_color = rl.GRAY
		}

		rl.DrawCircleV(cp.pos, cp.radius, rl.Fade(owner_color, 0.12))
		rl.DrawCircleLinesV(cp.pos, cp.radius, rl.Fade(owner_color, 0.75))

		if cp.progress != 0 {
			prog_color := player_col if cp.progress > 0 else ai_col
			prog_radius := cp.radius * abs(cp.progress)
			rl.DrawCircleLinesV(cp.pos, prog_radius, rl.Fade(prog_color, 0.9))
		}
		rl.DrawCircleV(cp.pos, 5, owner_color)
	}
}

draw_bases :: proc(game: ^Game) {
	tactical := effective_settings(game).visual_style == .Tactical
	sim_time := f32(game.tick) * FIXED_DT

	for team in Team {
		base := game.bases[team]
		if !base_is_alive(base) {
			continue
		}

		if tactical {
			draw_tactical_base(base, team_color(game, team), sim_time)
			continue
		}

		rect := base_rect(base)
		color := rl.WHITE if base.hit_flash > 0 else team_color(game, team)
		rl.DrawRectangleRec(rect, rl.Fade(color, 0.35))
		rl.DrawRectangleLinesEx(rect, 3, color)

		inner := square_rect(base.pos, BASE_SIZE * 0.5)
		rl.DrawRectangleRec(inner, color)
		hq_text: cstring = "HQ"
		hq_w := rl.MeasureText(hq_text, 16)
		rl.DrawText(hq_text, i32(base.pos.x) - hq_w / 2, i32(base.pos.y) - 8, 16, rl.BLACK)

		if team == .Player && base.selected {
			rl.DrawRectangleLinesEx(square_rect(base.pos, BASE_SIZE + 8), 2, rl.GOLD)
			rl.DrawLineV(base.pos, base.rally_point, rl.Fade(rl.GOLD, 0.6))
			rl.DrawCircleLinesV(base.rally_point, 7, rl.GOLD)
			rl.DrawCircleV(base.rally_point, 2.5, rl.GOLD)
		}

		// Base HP bar
		ratio := clamp(base.hp / base.max_hp, 0, 1)
		bar_w := BASE_SIZE + 12
		bar_h: f32 = 6
		bar_x := base.pos.x - bar_w / 2
		bar_y := base.pos.y - BASE_SIZE / 2 - 14
		rl.DrawRectangleRec({bar_x - 1, bar_y - 1, bar_w + 2, bar_h + 2}, {20, 20, 24, 220})
		fill_color := rl.GREEN if ratio > 0.5 else (rl.YELLOW if ratio > 0.25 else rl.RED)
		rl.DrawRectangleRec({bar_x, bar_y, bar_w * ratio, bar_h}, fill_color)
	}
}

draw_towers :: proc(game: ^Game, world_mouse: rl.Vector2) {
	tactical := effective_settings(game).visual_style == .Tactical
	for tower in game.towers {
		if !tower_is_alive(tower) {
			continue
		}
		col := team_color(game, tower.team)
		hovered := tower_contains_point(tower, world_mouse)
		if tactical {
			draw_tactical_tower(tower, col, hovered)
			continue
		}

		if hovered {
			rl.DrawCircleLinesV(tower.pos, TOWER_ATTACK_RANGE, rl.Fade(col, 0.45))
		}
		draw_col := rl.WHITE if tower.hit_flash > 0 else col
		rl.DrawPoly(tower.pos, 8, TOWER_SIZE * 0.48, 22.5, rl.Fade(draw_col, 0.35))
		rl.DrawPolyLinesEx(tower.pos, 8, TOWER_SIZE * 0.48, 22.5, 2.5, draw_col)
		tip := local_to_world(tower.pos, tower.facing, TOWER_SIZE * 0.52, 0)
		rl.DrawLineEx(tower.pos, tip, 3.0, draw_col)
		rl.DrawCircleV(tower.pos, 5, draw_col)

		if tower.hp < tower.max_hp || hovered {
			ratio := clamp(tower.hp / tower.max_hp, 0, 1)
			bar_w := TOWER_SIZE + 8
			bar_h: f32 = 5
			bar_x := tower.pos.x - bar_w * 0.5
			bar_y := tower.pos.y - TOWER_SIZE * 0.5 - 11
			rl.DrawRectangleRec({bar_x - 1, bar_y - 1, bar_w + 2, bar_h + 2}, {20, 20, 24, 220})
			rl.DrawRectangleRec({bar_x, bar_y, bar_w * ratio, bar_h}, hp_status_color(ratio))
		}
	}
}

draw_tower_placement_preview :: proc(game: ^Game, world_mouse: rl.Vector2, cam_zoom: f32) {
	// Draw the half-map territory divider line so the player clearly sees their build zone.
	p0, p1 := team_half_divider_segment(game)
	player_col := team_color(game, .Player)
	line_w := max(f32(1.5), 2.5 / max(cam_zoom, 0.25))
	rl.DrawLineEx(p0, p1, line_w * 2.4, rl.Fade(player_col, 0.14))
	rl.DrawLineEx(p0, p1, line_w, rl.Fade(player_col, 0.65))

	err := validate_tower_placement(game, .Player, world_mouse)
	valid := err == .Ok
	ghost_col := player_col if valid else rl.Color{235, 72, 72, 255}

	rl.DrawCircleV(world_mouse, TOWER_ATTACK_RANGE, rl.Fade(ghost_col, 0.08))
	rl.DrawCircleLinesV(world_mouse, TOWER_ATTACK_RANGE, rl.Fade(ghost_col, 0.65))
	rl.DrawPoly(world_mouse, 8, TOWER_SIZE * 0.46, 22.5, rl.Fade(ghost_col, 0.28))
	rl.DrawPolyLinesEx(world_mouse, 8, TOWER_SIZE * 0.46, 22.5, 2.0, rl.Fade(ghost_col, 0.92))
	rl.DrawCircleV(world_mouse, 6, rl.Fade(ghost_col, 0.85))

	label: cstring =
		fmt.ctprintf("Build Tower (%d)  [LMB] Place  [RMB/ESC] Cancel", TOWER_COST) if valid else fmt.ctprintf("%s", tower_placement_error_text(err))
	font_sz: i32 = 14
	tw := rl.MeasureText(label, font_sz)
	lx := i32(world_mouse.x) - tw / 2
	ly := i32(world_mouse.y - TOWER_SIZE * 0.5) - 26
	rl.DrawRectangleRounded({f32(lx - 6), f32(ly - 3), f32(tw + 12), 20}, 0.25, 4, {16, 18, 26, 215})
	rl.DrawText(label, lx, ly, font_sz, rl.RAYWHITE if valid else rl.Color{255, 130, 130, 255})
}

draw_strategy_hud :: proc(game: ^Game) {
	if !has_active_bases(game) {
		return
	}

	screen_width := rl.GetScreenWidth()
	screen_height := rl.GetScreenHeight()

	res := int(game.resources[.Player])
	inc := int(team_income_rate(game, .Player))
	p_pts := count_owned_points(game, .Player)
	ai_pts := count_owned_points(game, .AI)
	p_hp := int(game.bases[.Player].hp)
	ai_hp := int(game.bases[.AI].hp)

	top_text := fmt.ctprintf(
		"Energy: %d (+%d/s)  |  Points: %d : %d  |  HQ: %d vs %d",
		res,
		inc,
		p_pts,
		ai_pts,
		p_hp,
		ai_hp,
	)
	top_w := rl.MeasureText(top_text, 18)
	top_x := (screen_width - top_w) / 2
	rl.DrawRectangleRounded({f32(top_x - 10), 6, f32(top_w + 20), 28}, 0.25, 6, {24, 24, 30, 220})
	rl.DrawText(top_text, top_x, 11, 18, rl.RAYWHITE)

	// Player Base production panel (bottom-right) when selected.
	layout := layout_production_panel(game, screen_width, screen_height)
	if !layout.visible {
		return
	}
	base := game.bases[.Player]
	tactical := effective_settings(game).visual_style == .Tactical
	player_col := team_color(game, .Player)
	mouse := rl.GetMousePosition()

	rl.DrawRectangleRounded(layout.panel_rect, 0.1, 6, {22, 24, 32, 240})
	rl.DrawRectangleRoundedLinesEx(layout.panel_rect, 0.1, 6, 1.5, {72, 80, 98, 225})

	// Header row: title left, rally hint right.
	rl.DrawText(
		"HQ PRODUCTION",
		i32(layout.panel_rect.x) + 10,
		i32(layout.panel_rect.y) + 8,
		13,
		rl.GOLD,
	)
	rally_hint: cstring = "[RMB] Set Rally"
	rally_w := rl.MeasureText(rally_hint, 12)
	rl.DrawText(
		rally_hint,
		i32(layout.panel_rect.x + layout.panel_rect.width) - rally_w - 10,
		i32(layout.panel_rect.y) + 9,
		12,
		rl.GRAY,
	)

	queue_full := len(base.queue) >= MAX_BUILD_QUEUE
	for btn in layout.buttons {
		def := SHAPE_DEFINITIONS[btn.shape_type]
		affordable := game.resources[.Player] >= f32(def.cost) && !queue_full
		hovered := rl.CheckCollisionPointRec(mouse, btn.rect)

		card_bg: rl.Color
		card_border: rl.Color
		if !affordable {
			card_bg = {28, 30, 38, 225}
			card_border = {54, 58, 70, 200}
		} else if hovered {
			card_bg = {46, 52, 68, 250}
			card_border = rl.GOLD
		} else {
			card_bg = {33, 37, 48, 242}
			card_border = {74, 82, 102, 225}
		}
		rl.DrawRectangleRounded(btn.rect, 0.14, 5, card_bg)
		rl.DrawRectangleRoundedLinesEx(btn.rect, 0.14, 5, 1.5 if hovered && affordable else 1.0, card_border)

		// Recessed icon well on the left side of the card.
		icon_well := rl.Rectangle{btn.rect.x + 8, btn.rect.y + 7, 38, 36}
		rl.DrawRectangleRounded(icon_well, 0.2, 4, {20, 23, 30, 235})
		rl.DrawRectangleRoundedLinesEx(icon_well, 0.2, 4, 1, {52, 58, 74, 210})

		icon_center := rl.Vector2{icon_well.x + icon_well.width * 0.5, icon_well.y + icon_well.height * 0.5}
		icon_col := player_col if affordable else rl.Fade(player_col, 0.42)
		if tactical {
			draw_tactical_unit_icon(icon_center, btn.shape_type, 23, icon_col)
		} else {
			draw_shape_icon(icon_center, btn.shape_type, 19, icon_col)
		}

		// Styled 3D keycap shortcut badge directly next to the unit icon.
		key_w: f32 = 28
		key_h: f32 = 26
		key_x := icon_well.x + icon_well.width + 10
		key_y := icon_well.y + (icon_well.height - key_h) * 0.5 - 1
		key_shadow := rl.Rectangle{key_x, key_y + 3, key_w, key_h}
		key_cap := rl.Rectangle{key_x, key_y, key_w, key_h}
		rl.DrawRectangleRounded(key_shadow, 0.28, 4, {14, 16, 22, 245})
		cap_bg := rl.Color{66, 74, 96, 255} if (hovered && affordable) else rl.Color{46, 52, 66, 250}
		cap_border := rl.GOLD if (hovered && affordable) else (rl.Color{116, 128, 156, 240} if affordable else rl.Color{62, 66, 80, 210})
		rl.DrawRectangleRounded(key_cap, 0.28, 4, cap_bg)
		rl.DrawRectangleRoundedLinesEx(key_cap, 0.28, 4, 1.2, cap_border)

		key_font: i32 = 16
		kw := rl.MeasureText(btn.hotkey, key_font)
		kx := i32(key_cap.x) + (i32(key_cap.width) - kw) / 2
		ky := i32(key_cap.y) + (i32(key_cap.height) - key_font) / 2
		key_text_col := rl.GOLD if affordable else rl.GRAY
		rl.DrawText(btn.hotkey, kx, ky, key_font, key_text_col)

		// Unit name (bottom-left) and Energy cost (bottom-right).
		name_text := fmt.ctprintf("%s", unit_display_name(game, btn.shape_type))
		name_col := rl.RAYWHITE if affordable else rl.GRAY
		rl.DrawText(name_text, i32(btn.rect.x) + 8, i32(btn.rect.y) + 49, 13, name_col)

		cost_text := fmt.ctprintf("%d", def.cost)
		cost_w := rl.MeasureText(cost_text, 13)
		cost_col := rl.Color{120, 230, 150, 255} if affordable else rl.Color{215, 90, 90, 220}
		rl.DrawText(
			cost_text,
			i32(btn.rect.x + btn.rect.width) - cost_w - 8,
			i32(btn.rect.y) + 49,
			13,
			cost_col,
		)
	}

	// Fourth card: [T] Defense Tower placement button.
	{
		t_rect := layout.tower_btn_rect
		t_count := count_team_towers(game, .Player)
		t_affordable := (game.mode != .Match || game.resources[.Player] >= f32(TOWER_COST)) && t_count < MAX_TOWERS_PER_TEAM
		t_hovered := rl.CheckCollisionPointRec(mouse, t_rect)
		t_active := game.build_tower_mode

		card_bg: rl.Color
		card_border: rl.Color
		if t_active {
			card_bg = {52, 62, 78, 252}
			card_border = rl.GOLD
		} else if !t_affordable {
			card_bg = {28, 30, 38, 225}
			card_border = {54, 58, 70, 200}
		} else if t_hovered {
			card_bg = {46, 52, 68, 250}
			card_border = rl.GOLD
		} else {
			card_bg = {33, 37, 48, 242}
			card_border = {74, 82, 102, 225}
		}
		rl.DrawRectangleRounded(t_rect, 0.14, 5, card_bg)
		rl.DrawRectangleRoundedLinesEx(t_rect, 0.14, 5, 1.5 if (t_active || (t_hovered && t_affordable)) else 1.0, card_border)

		icon_well := rl.Rectangle{t_rect.x + 8, t_rect.y + 7, 38, 36}
		rl.DrawRectangleRounded(icon_well, 0.2, 4, {20, 23, 30, 235})
		rl.DrawRectangleRoundedLinesEx(icon_well, 0.2, 4, 1, {52, 58, 74, 210})
		icon_center := rl.Vector2{icon_well.x + icon_well.width * 0.5, icon_well.y + icon_well.height * 0.5}
		icon_col := player_col if t_affordable else rl.Fade(player_col, 0.42)
		if tactical {
			draw_tactical_tower_icon(icon_center, 22, icon_col)
		} else {
			rl.DrawPoly(icon_center, 8, 9, 22.5, icon_col)
		}

		key_w: f32 = 28
		key_h: f32 = 26
		key_x := icon_well.x + icon_well.width + 10
		key_y := icon_well.y + (icon_well.height - key_h) * 0.5 - 1
		rl.DrawRectangleRounded({key_x, key_y + 3, key_w, key_h}, 0.28, 4, {14, 16, 22, 245})
		cap_bg := rl.Color{74, 84, 108, 255} if (t_active || (t_hovered && t_affordable)) else rl.Color{46, 52, 66, 250}
		cap_border := rl.GOLD if (t_active || (t_hovered && t_affordable)) else (rl.Color{116, 128, 156, 240} if t_affordable else rl.Color{62, 66, 80, 210})
		rl.DrawRectangleRounded({key_x, key_y, key_w, key_h}, 0.28, 4, cap_bg)
		rl.DrawRectangleRoundedLinesEx({key_x, key_y, key_w, key_h}, 0.28, 4, 1.2, cap_border)

		t_key: cstring = "T"
		kw := rl.MeasureText(t_key, 16)
		rl.DrawText(t_key, i32(key_x) + (i32(key_w) - kw) / 2, i32(key_y) + (i32(key_h) - 16) / 2, 16, rl.GOLD if (t_affordable || t_active) else rl.GRAY)

		rl.DrawText("Tower", i32(t_rect.x) + 8, i32(t_rect.y) + 49, 13, rl.RAYWHITE if t_affordable else rl.GRAY)
		cost_text := fmt.ctprintf("%d", TOWER_COST)
		cost_w := rl.MeasureText(cost_text, 13)
		cost_col := rl.Color{120, 230, 150, 255} if t_affordable else rl.Color{215, 90, 90, 220}
		rl.DrawText(cost_text, i32(t_rect.x + t_rect.width) - cost_w - 8, i32(t_rect.y) + 49, 13, cost_col)
	}

	// Build queue slots + progress bar.
	for i in 0 ..< MAX_BUILD_QUEUE {
		slot := layout.slots[i]
		active_slot := i == 0 && len(base.queue) > 0
		rl.DrawRectangleRounded(slot, 0.2, 4, {34, 38, 48, 245})
		rl.DrawRectangleRoundedLinesEx(
			slot,
			0.2,
			4,
			1.4 if active_slot else 1.0,
			rl.GOLD if active_slot else rl.Color{58, 64, 80, 220},
		)
		if i < len(base.queue) {
			center := rl.Vector2{slot.x + slot.width * 0.5, slot.y + slot.height * 0.5}
			if tactical {
				draw_tactical_unit_icon(center, base.queue[i], 16, player_col)
			} else {
				draw_shape_icon(center, base.queue[i], 13, player_col)
			}
		}
	}

	if len(base.queue) > 0 {
		total_time := SHAPE_DEFINITIONS[base.queue[0]].build_time
		progress := clamp(1.0 - base.build_timer / total_time, 0, 1)
		status := fmt.ctprintf(
			"%s  %.1fs",
			unit_display_name(game, base.queue[0]),
			max(f32(0), base.build_timer),
		)
		rl.DrawText(status, i32(layout.bar_rect.x), i32(layout.bar_rect.y) - 16, 12, rl.LIGHTGRAY)
		rl.DrawRectangleRounded(layout.bar_rect, 0.4, 4, {36, 40, 52, 245})
		fill := rl.Rectangle {
			x      = layout.bar_rect.x,
			y      = layout.bar_rect.y,
			width  = layout.bar_rect.width * progress,
			height = layout.bar_rect.height,
		}
		if fill.width > 0 {
			rl.DrawRectangleRounded(fill, 0.4, 4, player_col)
		}
	} else {
		rl.DrawText("Queue empty", i32(layout.bar_rect.x), i32(layout.bar_rect.y) - 12, 12, rl.GRAY)
	}
}
