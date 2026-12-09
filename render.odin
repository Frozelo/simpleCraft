package game

import "core:fmt"
import rl "vendor:raylib"

draw :: proc(game: ^Game) {
	draw_tile_map(game)
	draw_control_points(game)
	draw_click_markers(game)
	draw_bases(game)

	selection: rl.Rectangle
	if game.selecting {
		selection = selection_rect(game.selection_start, rl.GetMousePosition())
		rl.DrawRectangleRec(selection, rl.Fade(rl.SKYBLUE, 0.2))
	}

	selected := 0
	pre_selected := 0
	player_count := 0
	enemy_count := 0
	counts: [Shape_Type]int
	for shape in game.shapes {
		counts[shape.shape_type] += 1

		color := TEAM_COLOR[shape.team]
		if shape.team == .Player {
			player_count += 1
		} else {
			enemy_count += 1
		}
		if shape.team == .Player && shape.selected {
			selected += 1
		}
		preview :=
			game.selecting && shape.team == .Player && shape_intersects_rect(shape, selection)
		if preview {
			pre_selected += 1
		}

		draw_color := rl.WHITE if shape.hit_flash > 0 else color
		draw_shape(shape, draw_color)
		if preview {
			draw_shape_outline(shape, rl.ORANGE)
		} else if shape.team == .Player && shape.selected {
			draw_shape_outline(shape, rl.GOLD)
		}

		def := SHAPE_DEFINITIONS[shape.shape_type]
		if shape.hp < def.max_hp || (shape.team == .Player && shape.selected) {
			draw_hp_bar(shape)
		}
	}

	draw_projectiles(game)

	if game.selecting {
		rl.DrawRectangleLinesEx(selection, 1, rl.SKYBLUE)
	}
	if game.attack_move_targeting {
		draw_attack_cursor(rl.GetMousePosition())
	}

	for shape_type in Shape_Type {
		definition := SHAPE_DEFINITIONS[shape_type]
		rl.DrawText(
			fmt.ctprintf("%s: %d", definition.name, counts[shape_type]),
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
		TEAM_COLOR[.Player],
	)
	rl.DrawText(
		fmt.ctprintf("Enemy: %d", enemy_count),
		10,
		i32(70 + 20 * len(Shape_Type)),
		20,
		TEAM_COLOR[.AI],
	)
	rl.DrawText(fmt.ctprintf("Selected: %d", selected), 10, 10, 20, rl.GREEN)
	rl.DrawText(fmt.ctprintf("PreSelected: %d", pre_selected), 10, 30, 20, rl.GRAY)
	draw_strategy_hud(game)
	draw_mode_hud(game)
	draw_control_groups(game)
	draw_selection_panel(game)
	draw_notice(game)
	draw_match_overlay(game)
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
	for group in Control_Group {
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
		counts[i] = fmt.ctprintf("%d", entry.count)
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
	// Stop short of the centered placement notice and the bottom selected-units panel.
	reserved_edge := (screen_width - notice_width) / 2
	sel_layout := layout_selection_panel(game, screen_width, screen_height)
	defer delete_selection_panel_layout(&sel_layout)
	if sel_layout.total > 0 {
		reserved_edge = min(reserved_edge, i32(sel_layout.panel_rect.x))
	}
	chips := layout_control_group_chips(
		entries[:],
		widths,
		screen_width,
		screen_height,
		reserved_edge - CONTROL_GROUP_HUD_GAP,
	)
	defer delete(chips)

	for chip, i in chips {
		shape_type, has_shape := dominant_shape_type(game, game.groups[chip.group][:])
		draw_control_group_chip(chip, keys[i], counts[i], shape_type, has_shape)
	}
}

draw_control_group_chip :: proc(
	chip: Control_Group_Chip,
	key, count: cstring,
	shape_type: Shape_Type,
	has_shape: bool,
) {
	rl.DrawRectangleRounded(
		{x = f32(chip.x), y = f32(chip.y), width = f32(chip.width), height = f32(chip.height)},
		0.2,
		6,
		{36, 36, 42, 235},
	)

	key_y := chip.y + CONTROL_GROUP_HUD_PAD
	rl.DrawText(key, chip.x + CONTROL_GROUP_HUD_PAD, key_y, CONTROL_GROUP_HUD_KEY_MARK, rl.GRAY)

	if has_shape {
		mark_width := rl.MeasureText(key, CONTROL_GROUP_HUD_KEY_MARK)
		center := rl.Vector2 {
			f32(chip.x + CONTROL_GROUP_HUD_PAD + mark_width + 4) + f32(CONTROL_GROUP_HUD_ICON) / 2,
			f32(key_y) + f32(CONTROL_GROUP_HUD_KEY_FONT) / 2,
		}
		draw_shape_icon(center, shape_type, f32(CONTROL_GROUP_HUD_ICON), TEAM_COLOR[.Player])
	}

	count_width := rl.MeasureText(count, CONTROL_GROUP_HUD_COUNT_FONT)
	count_x := chip.x + (chip.width - count_width) / 2
	count_y := key_y + CONTROL_GROUP_HUD_KEY_FONT + CONTROL_GROUP_HUD_LINE_GAP
	rl.DrawText(count, count_x, count_y, CONTROL_GROUP_HUD_COUNT_FONT, rl.GRAY)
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
	text := fmt.ctprintf("%s", PLACEMENT_BLOCKED_TEXT)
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
		header_text = fmt.ctprintf("%v  %d/%d", card.shape_type, int(card.hp), int(card.max_hp))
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
		draw_shape_icon(icon_center, card.shape_type, 18, status_color)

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
	for proj in game.projectiles {
		if !proj.alive {
			continue
		}
		rl.DrawCircleV(proj.pos, PROJECTILE_RADIUS, TEAM_COLOR[proj.team])
		rl.DrawCircleV(proj.pos, PROJECTILE_RADIUS * 0.45, rl.WHITE)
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

	mode_text: cstring = "Mode: MATCH" if game.mode == .Match else "Mode: SANDBOX"
	mode_color := rl.GOLD if game.mode == .Match else rl.SKYBLUE
	mode_width := rl.MeasureText(mode_text, 20)
	rl.DrawText(mode_text, screen_width - mode_width - margin, 10, 20, mode_color)

	controls_text: cstring = "F1: Mode | R: Restart | B: Base | A: Attack | S: Stop"
	controls_width := rl.MeasureText(controls_text, 16)
	rl.DrawText(controls_text, screen_width - controls_width - margin, 34, 16, rl.LIGHTGRAY)

	if game.mode == .Sandbox {
		spawn_text: cstring = "Spawn: F2 Square | F3 Circle (AI) | F4 Triangle | Backspace: Del"
		spawn_width := rl.MeasureText(spawn_text, 14)
		rl.DrawText(spawn_text, screen_width - spawn_width - margin, 54, 14, rl.GRAY)
	}

	perf_text := fmt.ctprintf("FPS: %d | Sim: %.2f ms", rl.GetFPS(), game.last_sim_tick_ms)
	perf_y: i32 = 72 if game.mode == .Sandbox else 54
	perf_width := rl.MeasureText(perf_text, 14)
	rl.DrawText(perf_text, screen_width - perf_width - margin, perf_y, 14, rl.DARKGRAY)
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
	title_y := screen_height / 2 - title_size
	rl.DrawText(title, title_x, title_y, title_size, title_color)

	hint: cstring = "Press R to Restart  |  F1 for Sandbox"
	hint_size: i32 = 22
	hint_width := rl.MeasureText(hint, hint_size)
	hint_x := (screen_width - hint_width) / 2
	hint_y := title_y + title_size + 16
	rl.DrawText(hint, hint_x, hint_y, hint_size, rl.RAYWHITE)
}

draw_tile_map :: proc(game: ^Game) {
	m := game.tile_map
	if !tile_map_active(m) {
		return
	}

	for ty in 0 ..< m.height {
		for tx in 0 ..< m.width {
			if !m.blocked[tile_index(m, tx, ty)] {
				continue
			}
			r := tile_rect(tx, ty)
			rl.DrawRectangleRec(r, {48, 54, 66, 255})
			rl.DrawRectangleLinesEx(r, 1, {74, 84, 102, 255})
		}
	}
}

draw_control_points :: proc(game: ^Game) {
	for cp in game.control_points {
		owner_color := rl.GRAY
		switch cp.owner {
		case .Player:
			owner_color = TEAM_COLOR[.Player]
		case .AI:
			owner_color = TEAM_COLOR[.AI]
		case .Neutral:
			owner_color = rl.GRAY
		}

		rl.DrawCircleV(cp.pos, cp.radius, rl.Fade(owner_color, 0.12))
		rl.DrawCircleLinesV(cp.pos, cp.radius, rl.Fade(owner_color, 0.75))

		if cp.progress != 0 {
			prog_color := TEAM_COLOR[.Player] if cp.progress > 0 else TEAM_COLOR[.AI]
			prog_radius := cp.radius * abs(cp.progress)
			rl.DrawCircleLinesV(cp.pos, prog_radius, rl.Fade(prog_color, 0.9))
		}
		rl.DrawCircleV(cp.pos, 5, owner_color)
	}
}

draw_bases :: proc(game: ^Game) {
	for team in Team {
		base := game.bases[team]
		if !base_is_alive(base) {
			continue
		}

		rect := base_rect(base)
		color := rl.WHITE if base.hit_flash > 0 else TEAM_COLOR[team]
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
	base := game.bases[.Player]
	if !base_is_alive(base) || !base.selected {
		return
	}

	panel_w: i32 = 340
	panel_h: i32 = 76
	panel_x := screen_width - panel_w - 12
	panel_y := screen_height - panel_h - 12
	rl.DrawRectangleRounded(
		{f32(panel_x), f32(panel_y), f32(panel_w), f32(panel_h)},
		0.15,
		6,
		{28, 28, 36, 235},
	)
	rl.DrawText("HQ  [Q] Sq 50  [W] Tr 70  [E] Ci 80  [RMB] Rally", panel_x + 10, panel_y + 8, 13, rl.GOLD)

	slot_size: i32 = 28
	slot_gap: i32 = 6
	for i in 0 ..< MAX_BUILD_QUEUE {
		sx := panel_x + 10 + i32(i) * (slot_size + slot_gap)
		sy := panel_y + 28
		rl.DrawRectangle(sx, sy, slot_size, slot_size, {45, 45, 56, 255})
		if i < len(base.queue) {
			center := rl.Vector2{f32(sx + slot_size / 2), f32(sy + slot_size / 2)}
			draw_shape_icon(center, base.queue[i], 14, TEAM_COLOR[.Player])
		}
	}

	if len(base.queue) > 0 {
		total_time := SHAPE_DEFINITIONS[base.queue[0]].build_time
		progress := clamp(1.0 - base.build_timer / total_time, 0, 1)
		bar_x := f32(panel_x + 10)
		bar_y := f32(panel_y + 62)
		bar_w := f32(panel_w - 20)
		rl.DrawRectangleRec({bar_x, bar_y, bar_w, 6}, {45, 45, 56, 255})
		rl.DrawRectangleRec({bar_x, bar_y, bar_w * progress, 6}, rl.GREEN)
	}
}
