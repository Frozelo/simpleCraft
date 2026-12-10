package game

import rl "vendor:raylib"

camera_zoom_clamped :: proc(zoom: f32) -> f32 {
	if zoom <= 0 {
		return 1.0
	}
	return clamp(zoom, CAMERA_MIN_ZOOM, CAMERA_MAX_ZOOM)
}

clamp_camera_pos :: proc(game: ^Game, pos: rl.Vector2, zoom: f32, screen_w, screen_h: i32) -> rl.Vector2 {
	world_w, world_h := map_world_size(game)
	z := camera_zoom_clamped(zoom)
	half_w := (f32(screen_w) * 0.5) / z
	half_h := (f32(screen_h) * 0.5) / z

	out := pos
	if half_w * 2 >= world_w {
		out.x = world_w * 0.5
	} else {
		out.x = clamp(out.x, half_w, world_w - half_w)
	}
	if half_h * 2 >= world_h {
		out.y = world_h * 0.5
	} else {
		out.y = clamp(out.y, half_h, world_h - half_h)
	}
	return out
}

is_menu_overview_camera :: proc(game: ^Game) -> bool {
	if game.screen == .Main_Menu {
		return true
	}
	if (game.screen == .Level_Select || game.screen == .Settings) && game.settings_return != .Pause {
		return true
	}
	return false
}

make_world_camera :: proc(game: ^Game, screen_w, screen_h: i32) -> rl.Camera2D {
	if !game.camera.initialized {
		return rl.Camera2D{zoom = 1.0}
	}

	world_w, world_h := map_world_size(game)
	if is_menu_overview_camera(game) {
		fit_x := f32(screen_w) / max(world_w, f32(1))
		fit_y := f32(screen_h) / max(world_h, f32(1))
		fit_zoom := min(fit_x, fit_y) * 0.96
		return rl.Camera2D {
			offset = {f32(screen_w) * 0.5, f32(screen_h) * 0.5},
			target = {world_w * 0.5, world_h * 0.5},
			zoom   = max(fit_zoom, 0.25),
		}
	}

	z := camera_zoom_clamped(game.camera.zoom)
	clamped := clamp_camera_pos(game, game.camera.pos, z, screen_w, screen_h)
	return rl.Camera2D {
		offset = {f32(screen_w) * 0.5, f32(screen_h) * 0.5},
		target = clamped,
		zoom   = z,
	}
}

screen_to_world :: proc(game: ^Game, screen_pos: rl.Vector2, screen_w, screen_h: i32) -> rl.Vector2 {
	cam := make_world_camera(game, screen_w, screen_h)
	return {
		(screen_pos.x - cam.offset.x) / cam.zoom + cam.target.x,
		(screen_pos.y - cam.offset.y) / cam.zoom + cam.target.y,
	}
}

world_to_screen :: proc(game: ^Game, world_pos: rl.Vector2, screen_w, screen_h: i32) -> rl.Vector2 {
	cam := make_world_camera(game, screen_w, screen_h)
	return {
		(world_pos.x - cam.target.x) * cam.zoom + cam.offset.x,
		(world_pos.y - cam.target.y) * cam.zoom + cam.offset.y,
	}
}

camera_world_viewport :: proc(game: ^Game, screen_w, screen_h: i32) -> rl.Rectangle {
	cam := make_world_camera(game, screen_w, screen_h)
	view_w := f32(screen_w) / cam.zoom
	view_h := f32(screen_h) / cam.zoom
	return {
		x      = cam.target.x - cam.offset.x / cam.zoom,
		y      = cam.target.y - cam.offset.y / cam.zoom,
		width  = view_w,
		height = view_h,
	}
}

focus_camera_on :: proc(game: ^Game, world_pos: rl.Vector2, screen_w: i32 = WINDOW_WIDTH, screen_h: i32 = WINDOW_HEIGHT) {
	if !game.camera.initialized {
		game.camera.zoom = 1.0
		game.camera.initialized = true
	}
	game.camera.zoom = camera_zoom_clamped(game.camera.zoom)
	game.camera.pos = clamp_camera_pos(game, world_pos, game.camera.zoom, screen_w, screen_h)
}

focus_camera_on_player_base :: proc(game: ^Game, screen_w: i32 = WINDOW_WIDTH, screen_h: i32 = WINDOW_HEIGHT) {
	world_w, world_h := map_world_size(game)
	target := rl.Vector2{world_w * 0.5, world_h * 0.5}
	if base_is_alive(game.bases[.Player]) {
		// Bias slightly toward the battlefield center so the starting vanguard is visible too.
		base_pos := game.bases[.Player].pos
		target = {
			base_pos.x + (world_w * 0.5 - base_pos.x) * 0.28,
			base_pos.y + (world_h * 0.5 - base_pos.y) * 0.2,
		}
	}
	if !game.camera.initialized {
		game.camera.zoom = 1.0
		game.camera.initialized = true
	}
	game.camera.pos = clamp_camera_pos(game, target, game.camera.zoom, screen_w, screen_h)
}

focus_camera_on_control_group :: proc(
	game: ^Game,
	group: Control_Group,
	screen_w: i32 = WINDOW_WIDTH,
	screen_h: i32 = WINDOW_HEIGHT,
) -> bool {
	if game.group_bases[group] && base_is_alive(game.bases[.Player]) {
		focus_camera_on(game, game.bases[.Player].pos, screen_w, screen_h)
		return true
	}

	members := game.groups[group][:]
	if len(members) == 0 {
		return false
	}

	sum := rl.Vector2{}
	count := 0
	for shape in game.shapes {
		if shape.team == .Player && shape.hp > 0 && id_list_contains(members, shape.id) {
			sum.x += shape.pos.x
			sum.y += shape.pos.y
			count += 1
		}
	}
	if count == 0 {
		return false
	}
	focus_camera_on(game, {sum.x / f32(count), sum.y / f32(count)}, screen_w, screen_h)
	return true
}

start_camera_pan :: proc(
	game: ^Game,
	mouse: rl.Vector2,
	button: rl.MouseButton,
	screen_w, screen_h: i32,
) {
	game.camera.panning = true
	game.camera.pan_button = button
	game.camera.pan_anchor = screen_to_world(game, mouse, screen_w, screen_h)
}

apply_camera_pan_drag :: proc(game: ^Game, mouse: rl.Vector2, screen_w, screen_h: i32) {
	if !game.camera.panning {
		return
	}
	cur_world := screen_to_world(game, mouse, screen_w, screen_h)
	game.camera.pos.x += game.camera.pan_anchor.x - cur_world.x
	game.camera.pos.y += game.camera.pan_anchor.y - cur_world.y
	game.camera.pos = clamp_camera_pos(game, game.camera.pos, game.camera.zoom, screen_w, screen_h)
	// Re-sync anchor after clamping so hitting a map edge never creates drag dead-zone lag.
	game.camera.pan_anchor = screen_to_world(game, mouse, screen_w, screen_h)
}

update_camera_input :: proc(game: ^Game, dt: f32) {
	game.camera.rmb_click_released = false
	if !game.camera.initialized || dt <= 0 {
		return
	}

	screen_w := rl.GetScreenWidth()
	screen_h := rl.GetScreenHeight()
	pan_binding := effective_settings(game).pan_binding
	pan_key_down :=
		pan_binding.kind == .Key &&
		pan_binding.key != .KEY_NULL &&
		rl.IsKeyDown(pan_binding.key)
	rmb_pan_enabled := pan_binding.kind == .Mouse && pan_binding.mouse == .RIGHT

	// Jump back to Player HQ with Space (unless bound as Pan Key) or Home.
	space_is_pan := pan_binding.kind == .Key && pan_binding.key == .SPACE
	if rl.IsKeyPressed(.HOME) || (!space_is_pan && rl.IsKeyPressed(.SPACE)) {
		focus_camera_on_player_base(game, screen_w, screen_h)
	}

	// Arrow-key smooth panning (WASD stays free for RTS unit/production hotkeys).
	pan_x: f32 = 0
	pan_y: f32 = 0
	if rl.IsKeyDown(.LEFT) {
		pan_x -= 1
	}
	if rl.IsKeyDown(.RIGHT) {
		pan_x += 1
	}
	if rl.IsKeyDown(.UP) {
		pan_y -= 1
	}
	if rl.IsKeyDown(.DOWN) {
		pan_y += 1
	}
	if pan_x != 0 || pan_y != 0 {
		speed := (CAMERA_PAN_SPEED / camera_zoom_clamped(game.camera.zoom)) * dt
		game.camera.pos.x += pan_x * speed
		game.camera.pos.y += pan_y * speed
	}

	// Pan mode drag: MMB, bound mouse button (e.g. Mouse 4/5 or RMB drag), or (Pan Key + LMB).
	mouse := rl.GetMousePosition()
	minimap := layout_minimap(game, screen_w, screen_h)
	over_minimap := minimap.visible && rl.CheckCollisionPointRec(mouse, minimap.panel_rect)

	if !game.camera.panning && !game.selecting && !game.minimap_dragging {
		if rl.IsMouseButtonPressed(.MIDDLE) {
			start_camera_pan(game, mouse, .MIDDLE, screen_w, screen_h)
		} else if pan_binding.kind == .Mouse &&
		   pan_binding.mouse != .LEFT &&
		   pan_binding.mouse != .RIGHT &&
		   rl.IsMouseButtonPressed(pan_binding.mouse) {
			start_camera_pan(game, mouse, pan_binding.mouse, screen_w, screen_h)
		} else if pan_key_down && rl.IsMouseButtonPressed(.LEFT) {
			start_camera_pan(game, mouse, .LEFT, screen_w, screen_h)
		} else if rmb_pan_enabled &&
		   !game.build_tower_mode &&
		   !over_minimap &&
		   rl.IsMouseButtonPressed(.RIGHT) {
			game.camera.rmb_pan_pending = true
			game.camera.rmb_press_screen = mouse
			game.camera.pan_anchor = screen_to_world(game, mouse, screen_w, screen_h)
		}
	}

	if game.camera.rmb_pan_pending {
		if !rmb_pan_enabled || game.build_tower_mode {
			game.camera.rmb_pan_pending = false
		} else if rl.IsMouseButtonDown(.RIGHT) {
			dx := mouse.x - game.camera.rmb_press_screen.x
			dy := mouse.y - game.camera.rmb_press_screen.y
			if dx * dx + dy * dy > SELECTION_DRAG_THRESHOLD * SELECTION_DRAG_THRESHOLD {
				game.camera.rmb_pan_pending = false
				game.camera.panning = true
				game.camera.pan_button = .RIGHT
				apply_camera_pan_drag(game, mouse, screen_w, screen_h)
			}
		} else {
			game.camera.rmb_pan_pending = false
			game.camera.rmb_click_released = true
		}
	}

	if game.camera.panning {
		if rl.IsMouseButtonDown(game.camera.pan_button) {
			apply_camera_pan_drag(game, mouse, screen_w, screen_h)
		} else {
			game.camera.panning = false
		}
	}

	// Mouse wheel zoom toward cursor.
	wheel := rl.GetMouseWheelMove()
	if wheel != 0 {
		before := screen_to_world(game, mouse, screen_w, screen_h)
		game.camera.zoom = camera_zoom_clamped(game.camera.zoom + wheel * CAMERA_ZOOM_STEP)
		game.camera.pos = clamp_camera_pos(game, game.camera.pos, game.camera.zoom, screen_w, screen_h)
		after := screen_to_world(game, mouse, screen_w, screen_h)
		game.camera.pos.x += before.x - after.x
		game.camera.pos.y += before.y - after.y
		if game.camera.panning {
			game.camera.pan_anchor = screen_to_world(game, mouse, screen_w, screen_h)
		}
	}

	game.camera.pos = clamp_camera_pos(game, game.camera.pos, game.camera.zoom, screen_w, screen_h)

	if game.camera.panning {
		rl.SetMouseCursor(.RESIZE_ALL)
	} else if pan_key_down {
		rl.SetMouseCursor(.POINTING_HAND)
	} else {
		rl.SetMouseCursor(.DEFAULT)
	}
}

layout_minimap :: proc(game: ^Game, screen_w, screen_h: i32) -> (layout: Minimap_Layout) {
	if !tile_map_active(game.tile_map) {
		return layout
	}
	world_w, world_h := map_world_size(game)
	if world_w <= 0 || world_h <= 0 {
		return layout
	}

	map_w := min(MINIMAP_WIDTH, f32(screen_w) * 0.24)
	map_h := map_w * (world_h / world_w)
	if map_h > MINIMAP_HEIGHT {
		map_h = MINIMAP_HEIGHT
		map_w = map_h * (world_w / world_h)
	}

	panel_w := map_w + MINIMAP_PAD * 2
	panel_h := map_h + MINIMAP_PAD * 2
	panel_x := MINIMAP_MARGIN
	panel_y := f32(screen_h) - MINIMAP_MARGIN - panel_h

	layout.visible = true
	layout.panel_rect = {x = panel_x, y = panel_y, width = panel_w, height = panel_h}
	layout.map_rect = {
		x      = panel_x + MINIMAP_PAD,
		y      = panel_y + MINIMAP_PAD,
		width  = map_w,
		height = map_h,
	}
	return layout
}

minimap_point_to_world :: proc(
	game: ^Game,
	layout: Minimap_Layout,
	screen_pos: rl.Vector2,
) -> rl.Vector2 {
	world_w, world_h := map_world_size(game)
	u := clamp((screen_pos.x - layout.map_rect.x) / max(layout.map_rect.width, f32(1)), 0, 1)
	v := clamp((screen_pos.y - layout.map_rect.y) / max(layout.map_rect.height, f32(1)), 0, 1)
	return {u * world_w, v * world_h}
}

minimap_click_pan :: proc(
	game: ^Game,
	mouse: rl.Vector2,
	screen_w, screen_h: i32,
) -> bool {
	layout := layout_minimap(game, screen_w, screen_h)
	if !layout.visible || !rl.CheckCollisionPointRec(mouse, layout.panel_rect) {
		return false
	}
	target := minimap_point_to_world(game, layout, mouse)
	focus_camera_on(game, target, screen_w, screen_h)
	return true
}

draw_minimap :: proc(game: ^Game) {
	screen_w := rl.GetScreenWidth()
	screen_h := rl.GetScreenHeight()
	layout := layout_minimap(game, screen_w, screen_h)
	if !layout.visible {
		return
	}

	rl.DrawRectangleRounded(layout.panel_rect, 0.08, 6, {20, 22, 30, 240})
	rl.DrawRectangleRoundedLinesEx(layout.panel_rect, 0.08, 6, 1.5, {76, 84, 104, 230})
	rl.DrawRectangleRec(layout.map_rect, {13, 15, 21, 255})

	m := game.tile_map
	world_w, world_h := map_world_size(game)
	sx := layout.map_rect.width / world_w
	sy := layout.map_rect.height / world_h
	tile_w := TILE_SIZE * sx
	tile_h := TILE_SIZE * sy

	// Blocked walls.
	for ty in 0 ..< m.height {
		for tx in 0 ..< m.width {
			if !m.blocked[tile_index(m, tx, ty)] {
				continue
			}
			rl.DrawRectangleRec(
				{
					x      = layout.map_rect.x + f32(tx) * tile_w,
					y      = layout.map_rect.y + f32(ty) * tile_h,
					width  = max(1, tile_w + 0.5),
					height = max(1, tile_h + 0.5),
				},
				{68, 76, 94, 255},
			)
		}
	}

	player_col := team_color(game, .Player)
	ai_col := team_color(game, .AI)

	// Control points.
	for cp in game.control_points {
		cx := layout.map_rect.x + cp.pos.x * sx
		cy := layout.map_rect.y + cp.pos.y * sy
		col := rl.Color{165, 175, 195, 220}
		switch cp.owner {
		case .Player:
			col = player_col
		case .AI:
			col = ai_col
		case .Neutral:
		}
		rl.DrawCircleLinesV({cx, cy}, max(f32(3.5), cp.radius * min(sx, sy)), col)
		rl.DrawCircleV({cx, cy}, 2.0, col)
	}

	// Bases.
	for team in Team {
		base := game.bases[team]
		if !base_is_alive(base) {
			continue
		}
		bx := layout.map_rect.x + base.pos.x * sx
		by := layout.map_rect.y + base.pos.y * sy
		b_sz := max(f32(6.5), BASE_SIZE * min(sx, sy))
		col := player_col if team == .Player else ai_col
		rl.DrawRectangleRec(square_rect({bx, by}, b_sz), col)
		rl.DrawRectangleLinesEx(square_rect({bx, by}, b_sz), 1, rl.WHITE)
	}

	// Towers.
	for tower in game.towers {
		if !tower_is_alive(tower) {
			continue
		}
		tx := layout.map_rect.x + tower.pos.x * sx
		ty := layout.map_rect.y + tower.pos.y * sy
		col := player_col if tower.team == .Player else ai_col
		rl.DrawPoly({tx, ty}, 4, 3.6, 0, col)
		rl.DrawPolyLinesEx({tx, ty}, 4, 3.6, 0, 1.0, rl.WHITE)
	}

	// Units.
	for shape in game.shapes {
		if shape.hp <= 0 {
			continue
		}
		ux := layout.map_rect.x + shape.pos.x * sx
		uy := layout.map_rect.y + shape.pos.y * sy
		col := player_col if shape.team == .Player else ai_col
		if shape.team == .Player && shape.selected {
			rl.DrawRectangleRec({ux - 2, uy - 2, 4, 4}, rl.GOLD)
		} else {
			rl.DrawRectangleRec({ux - 1.5, uy - 1.5, 3, 3}, col)
		}
	}

	// Camera viewport rectangle.
	view := camera_world_viewport(game, screen_w, screen_h)
	vx0 := clamp(layout.map_rect.x + view.x * sx, layout.map_rect.x, layout.map_rect.x + layout.map_rect.width)
	vy0 := clamp(layout.map_rect.y + view.y * sy, layout.map_rect.y, layout.map_rect.y + layout.map_rect.height)
	vx1 := clamp(
		layout.map_rect.x + (view.x + view.width) * sx,
		layout.map_rect.x,
		layout.map_rect.x + layout.map_rect.width,
	)
	vy1 := clamp(
		layout.map_rect.y + (view.y + view.height) * sy,
		layout.map_rect.y,
		layout.map_rect.y + layout.map_rect.height,
	)
	rl.DrawRectangleLinesEx({vx0, vy0, max(2, vx1 - vx0), max(2, vy1 - vy0)}, 1.4, rl.RAYWHITE)
}
