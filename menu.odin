package game

import "core:fmt"
import rl "vendor:raylib"

Menu_Action :: enum u8 {
	None,
	Play,
	Level_Select,
	Sandbox,
	Settings,
	Quit,
	Resume,
	Restart,
	Main_Menu,
	Back,
	Reset_Defaults,
	Launch_Level_Match,
	Launch_Level_Sandbox,
	Next_Level,
}

Setting_Id :: enum u8 {
	AI_Difficulty,
	Game_Speed,
	Starting_Energy,
	HP_Bar_Mode,
	Color_Palette,
	Visual_Style,
	Pan_Key,
	Show_Grid,
	Show_Perf_HUD,
}

PAN_BINDING_PRESETS := [7]Pan_Binding {
	{kind = .Key, key = .LEFT_ALT},
	{kind = .Key, key = .SPACE},
	{kind = .Key, key = .LEFT_CONTROL},
	{kind = .Mouse, mouse = .MIDDLE},
	{kind = .Mouse, mouse = .SIDE},
	{kind = .Mouse, mouse = .EXTRA},
	{kind = .Mouse, mouse = .RIGHT},
}

Menu_Button :: struct {
	rect:   rl.Rectangle,
	label:  cstring,
	action: Menu_Action,
	accent: bool,
}

Level_Card :: struct {
	level:        Level_Id,
	rect:         rl.Rectangle,
	preview_rect: rl.Rectangle,
}

Settings_Row_Layout :: struct {
	id:         Setting_Id,
	row_rect:   rl.Rectangle,
	prev_rect:  rl.Rectangle,
	value_rect: rl.Rectangle,
	next_rect:  rl.Rectangle,
}

AI_Difficulty_Params :: struct {
	think_interval: f32,
	income_mult:    f32,
	queue_cap:      int,
	push_units:     int,
}

default_settings :: proc() -> Game_Settings {
	return Game_Settings {
		ai_difficulty   = .Normal,
		game_speed      = .Normal,
		starting_energy = .Standard,
		hp_bar_mode     = .Damaged_Or_Selected,
		color_palette   = .Classic,
		visual_style    = .Tactical,
		pan_binding     = {kind = .Key, key = .LEFT_ALT},
		show_grid       = false,
		show_perf_hud   = true,
	}
}

ensure_settings :: proc(game: ^Game) {
	if !game.settings_initialized {
		game.settings = default_settings()
		game.settings_initialized = true
	}
}

effective_settings :: proc(game: ^Game) -> Game_Settings {
	if !game.settings_initialized {
		return default_settings()
	}
	return game.settings
}

game_speed_multiplier :: proc(speed: Game_Speed) -> f32 {
	switch speed {
	case .Slow:
		return 0.75
	case .Normal:
		return 1.0
	case .Fast:
		return 1.5
	case .Very_Fast:
		return 2.0
	}
	return 1.0
}

starting_energy_amount :: proc(preset: Starting_Energy) -> f32 {
	switch preset {
	case .Low:
		return 80.0
	case .Standard:
		return STARTING_RESOURCES
	case .High:
		return 220.0
	}
	return STARTING_RESOURCES
}

ai_difficulty_params :: proc(diff: AI_Difficulty) -> AI_Difficulty_Params {
	switch diff {
	case .Easy:
		return {think_interval = 0.45, income_mult = 0.75, queue_cap = 1, push_units = 8}
	case .Normal:
		return {think_interval = AI_THINK_INTERVAL, income_mult = 1.0, queue_cap = 2, push_units = 6}
	case .Hard:
		return {think_interval = 0.15, income_mult = 1.3, queue_cap = 3, push_units = 5}
	}
	return {think_interval = AI_THINK_INTERVAL, income_mult = 1.0, queue_cap = 2, push_units = 6}
}

team_color :: proc(game: ^Game, team: Team) -> rl.Color {
	settings := effective_settings(game)
	return PALETTE_TEAM_COLORS[settings.color_palette][team]
}

enter_main_menu :: proc(game: ^Game) {
	ensure_settings(game)
	reset_match(game)
	game.screen = .Main_Menu
	game.selecting = false
	game.attack_move_targeting = false
	game.build_tower_mode = false
	game.minimap_dragging = false
	game.camera.panning = false
	game.camera.rmb_pan_pending = false
	game.camera.rmb_click_released = false
	game.rebinding_pan_key = false
}

start_level :: proc(game: ^Game, level: Level_Id, mode: Game_Mode = .Match) {
	ensure_settings(game)
	game.selected_level = level
	reset_match(game)
	game.mode = mode
	game.match_state = .Playing
	game.screen = .Playing
	game.rebinding_pan_key = false
}

open_settings :: proc(game: ^Game, return_to: Screen_State) {
	ensure_settings(game)
	game.settings_return = return_to
	game.rebinding_pan_key = false
	game.screen = .Settings
}

toggle_pause :: proc(game: ^Game) {
	if game.screen == .Playing {
		game.screen = .Pause
		game.selecting = false
		game.attack_move_targeting = false
		game.build_tower_mode = false
		game.minimap_dragging = false
		game.camera.panning = false
		game.camera.rmb_pan_pending = false
		game.camera.rmb_click_released = false
		game.rebinding_pan_key = false
	} else if game.screen == .Pause {
		game.screen = .Playing
	}
}

apply_pan_key_rebind :: proc(game: ^Game, key: rl.KeyboardKey) -> bool {
	if !game.rebinding_pan_key || key == .KEY_NULL {
		return false
	}
	ensure_settings(game)
	if key == .ESCAPE {
		game.rebinding_pan_key = false
		return true
	}
	game.settings.pan_binding = {kind = .Key, key = key}
	game.rebinding_pan_key = false
	return true
}

apply_pan_mouse_rebind :: proc(game: ^Game, button: rl.MouseButton) -> bool {
	if !game.rebinding_pan_key || button == .LEFT {
		return false
	}
	ensure_settings(game)
	game.settings.pan_binding = {kind = .Mouse, mouse = button}
	game.rebinding_pan_key = false
	return true
}

cycle_setting :: proc(game: ^Game, id: Setting_Id, delta: int) {
	ensure_settings(game)
	step := 1 if delta >= 0 else -1

	switch id {
	case .AI_Difficulty:
		n := len(AI_Difficulty)
		idx := (int(game.settings.ai_difficulty) + step + n) % n
		game.settings.ai_difficulty = AI_Difficulty(idx)
	case .Game_Speed:
		n := len(Game_Speed)
		idx := (int(game.settings.game_speed) + step + n) % n
		game.settings.game_speed = Game_Speed(idx)
	case .Starting_Energy:
		n := len(Starting_Energy)
		idx := (int(game.settings.starting_energy) + step + n) % n
		game.settings.starting_energy = Starting_Energy(idx)
	case .HP_Bar_Mode:
		n := len(HP_Bar_Mode)
		idx := (int(game.settings.hp_bar_mode) + step + n) % n
		game.settings.hp_bar_mode = HP_Bar_Mode(idx)
	case .Color_Palette:
		n := len(Color_Palette)
		idx := (int(game.settings.color_palette) + step + n) % n
		game.settings.color_palette = Color_Palette(idx)
	case .Visual_Style:
		n := len(Visual_Style)
		idx := (int(game.settings.visual_style) + step + n) % n
		game.settings.visual_style = Visual_Style(idx)
	case .Pan_Key:
		n := len(PAN_BINDING_PRESETS)
		cur := -1
		for preset, i in PAN_BINDING_PRESETS {
			if preset == game.settings.pan_binding {
				cur = i
				break
			}
		}
		next_idx := 0 if cur < 0 else (cur + step + n) % n
		game.settings.pan_binding = PAN_BINDING_PRESETS[next_idx]
		game.rebinding_pan_key = false
	case .Show_Grid:
		game.settings.show_grid = !game.settings.show_grid
	case .Show_Perf_HUD:
		game.settings.show_perf_hud = !game.settings.show_perf_hud
	}
}

keyboard_key_label :: proc(key: rl.KeyboardKey) -> cstring {
	#partial switch key {
	case .KEY_NULL:
		return "None"
	case .LEFT_ALT:
		return "L-Alt"
	case .RIGHT_ALT:
		return "R-Alt"
	case .LEFT_CONTROL:
		return "L-Ctrl"
	case .RIGHT_CONTROL:
		return "R-Ctrl"
	case .LEFT_SHIFT:
		return "L-Shift"
	case .RIGHT_SHIFT:
		return "R-Shift"
	case .SPACE:
		return "Space"
	case .TAB:
		return "Tab"
	case .CAPS_LOCK:
		return "Caps"
	case .GRAVE:
		return "~"
	}
	return fmt.ctprintf("%v", key)
}

mouse_button_label :: proc(button: rl.MouseButton) -> cstring {
	switch button {
	case .LEFT:
		return "LMB"
	case .RIGHT:
		return "RMB"
	case .MIDDLE:
		return "MMB"
	case .SIDE:
		return "Mouse 4"
	case .EXTRA:
		return "Mouse 5"
	case .FORWARD:
		return "Mouse Fwd"
	case .BACK:
		return "Mouse Back"
	}
	return "Mouse"
}

pan_binding_label :: proc(binding: Pan_Binding) -> cstring {
	switch binding.kind {
	case .Key:
		return fmt.ctprintf("%s + LMB", keyboard_key_label(binding.key))
	case .Mouse:
		return mouse_button_label(binding.mouse)
	}
	return ""
}

pan_binding_hud_hint :: proc(binding: Pan_Binding) -> cstring {
	switch binding.kind {
	case .Key:
		return fmt.ctprintf("%s+LMB", keyboard_key_label(binding.key))
	case .Mouse:
		return mouse_button_label(binding.mouse)
	}
	return ""
}

setting_label :: proc(id: Setting_Id) -> cstring {
	switch id {
	case .AI_Difficulty:
		return "AI Difficulty"
	case .Game_Speed:
		return "Game Speed"
	case .Starting_Energy:
		return "Starting Energy"
	case .HP_Bar_Mode:
		return "Unit HP Bars"
	case .Color_Palette:
		return "Team Colors"
	case .Visual_Style:
		return "Unit Visuals"
	case .Pan_Key:
		return "Pan Camera"
	case .Show_Grid:
		return "Tactical Grid"
	case .Show_Perf_HUD:
		return "Perf HUD"
	}
	return ""
}

setting_value_text :: proc(settings: Game_Settings, id: Setting_Id) -> cstring {
	switch id {
	case .AI_Difficulty:
		switch settings.ai_difficulty {
		case .Easy:
			return "Easy"
		case .Normal:
			return "Normal"
		case .Hard:
			return "Hard"
		}
	case .Game_Speed:
		switch settings.game_speed {
		case .Slow:
			return "0.75x"
		case .Normal:
			return "1.0x"
		case .Fast:
			return "1.5x"
		case .Very_Fast:
			return "2.0x"
		}
	case .Starting_Energy:
		switch settings.starting_energy {
		case .Low:
			return "80 (Low)"
		case .Standard:
			return "120 (Std)"
		case .High:
			return "220 (High)"
		}
	case .HP_Bar_Mode:
		switch settings.hp_bar_mode {
		case .Damaged_Or_Selected:
			return "Damaged / Sel"
		case .Always:
			return "Always"
		case .Selected_Only:
			return "Selected Only"
		}
	case .Color_Palette:
		switch settings.color_palette {
		case .Classic:
			return "Green / Blue"
		case .High_Contrast:
			return "Cyan / Red"
		case .Amber_Violet:
			return "Amber / Violet"
		}
	case .Visual_Style:
		switch settings.visual_style {
		case .Tactical:
			return "Tactical Units"
		case .Classic:
			return "Classic Shapes"
		}
	case .Pan_Key:
		return pan_binding_label(settings.pan_binding)
	case .Show_Grid:
		return "On" if settings.show_grid else "Off"
	case .Show_Perf_HUD:
		return "On" if settings.show_perf_hud else "Off"
	}
	return ""
}

layout_main_menu_buttons :: proc(screen_w, screen_h: i32) -> (panel: rl.Rectangle, buttons: [5]Menu_Button) {
	panel_w := min(f32(420), f32(screen_w) - 40)
	panel_h: f32 = 430
	panel = {
		x      = (f32(screen_w) - panel_w) * 0.5,
		y      = (f32(screen_h) - panel_h) * 0.5,
		width  = panel_w,
		height = panel_h,
	}

	btn_w := panel_w - 64
	btn_h: f32 = 44
	gap: f32 = 12
	start_x := panel.x + 32
	start_y := panel.y + 132

	specs := [5]struct {
		label:  cstring,
		action: Menu_Action,
		accent: bool,
	}{
		{"PLAY MATCH", .Play, true},
		{"SELECT LEVEL", .Level_Select, false},
		{"SANDBOX MODE", .Sandbox, false},
		{"SETTINGS", .Settings, false},
		{"QUIT", .Quit, false},
	}

	for spec, i in specs {
		buttons[i] = Menu_Button {
			rect = {
				x      = start_x,
				y      = start_y + f32(i) * (btn_h + gap),
				width  = btn_w,
				height = btn_h,
			},
			label  = spec.label,
			action = spec.action,
			accent = spec.accent,
		}
	}
	return panel, buttons
}

layout_level_select :: proc(
	screen_w, screen_h: i32,
) -> (
	panel: rl.Rectangle,
	cards: [3]Level_Card,
	buttons: [3]Menu_Button,
) {
	panel_w := min(f32(980), f32(screen_w) - 40)
	panel_h := min(f32(520), f32(screen_h) - 40)
	panel = {
		x      = (f32(screen_w) - panel_w) * 0.5,
		y      = (f32(screen_h) - panel_h) * 0.5,
		width  = panel_w,
		height = panel_h,
	}

	pad: f32 = 24
	gap: f32 = 18
	card_w := (panel_w - pad * 2 - gap * 2) / 3
	card_h := panel_h - 168
	card_y := panel.y + 84

	levels := [3]Level_Id{.Arena, .Twin_Bridges, .Crossroads}
	for level, i in levels {
		cx := panel.x + pad + f32(i) * (card_w + gap)
		rect := rl.Rectangle{x = cx, y = card_y, width = card_w, height = card_h}
		preview_w := card_w - 24
		preview_h := min(preview_w * (f32(MAP_DEFAULT_HEIGHT) / f32(MAP_DEFAULT_WIDTH)), card_h * 0.52)
		preview_rect := rl.Rectangle {
			x      = cx + (card_w - preview_w) * 0.5,
			y      = card_y + 14,
			width  = preview_w,
			height = preview_h,
		}
		cards[i] = Level_Card {
			level        = level,
			rect         = rect,
			preview_rect = preview_rect,
		}
	}

	btn_h: f32 = 42
	btn_y := panel.y + panel.height - btn_h - 20
	btn_w := min(f32(200), (panel_w - pad * 2 - gap * 2) / 3)
	total_btn_w := btn_w * 3 + gap * 2
	btn_start_x := panel.x + (panel_w - total_btn_w) * 0.5

	buttons[0] = Menu_Button {
		rect   = {btn_start_x, btn_y, btn_w, btn_h},
		label  = "BACK",
		action = .Back,
	}
	buttons[1] = Menu_Button {
		rect   = {btn_start_x + btn_w + gap, btn_y, btn_w, btn_h},
		label  = "PLAY SANDBOX",
		action = .Launch_Level_Sandbox,
	}
	buttons[2] = Menu_Button {
		rect   = {btn_start_x + (btn_w + gap) * 2, btn_y, btn_w, btn_h},
		label  = "PLAY LEVEL",
		action = .Launch_Level_Match,
		accent = true,
	}
	return panel, cards, buttons
}

layout_settings :: proc(
	screen_w, screen_h: i32,
) -> (
	panel: rl.Rectangle,
	rows: [9]Settings_Row_Layout,
	buttons: [2]Menu_Button,
) {
	panel_w := min(f32(580), f32(screen_w) - 40)
	panel_h := min(f32(566), f32(screen_h) - 40)
	panel = {
		x      = (f32(screen_w) - panel_w) * 0.5,
		y      = (f32(screen_h) - panel_h) * 0.5,
		width  = panel_w,
		height = panel_h,
	}

	pad: f32 = 28
	row_h: f32 = 35
	row_gap: f32 = 6
	start_y := panel.y + 72
	ctrl_w: f32 = 230
	arrow_w: f32 = 34
	val_w := ctrl_w - arrow_w * 2 - 8

	ids := [9]Setting_Id {
		.AI_Difficulty,
		.Game_Speed,
		.Starting_Energy,
		.HP_Bar_Mode,
		.Color_Palette,
		.Visual_Style,
		.Pan_Key,
		.Show_Grid,
		.Show_Perf_HUD,
	}

	for id, i in ids {
		ry := start_y + f32(i) * (row_h + row_gap)
		row_rect := rl.Rectangle{panel.x + pad, ry, panel_w - pad * 2, row_h}
		ctrl_x := row_rect.x + row_rect.width - ctrl_w
		prev_rect := rl.Rectangle{ctrl_x, ry + 4, arrow_w, row_h - 8}
		value_rect := rl.Rectangle{ctrl_x + arrow_w + 4, ry + 4, val_w, row_h - 8}
		next_rect := rl.Rectangle{ctrl_x + arrow_w + 4 + val_w + 4, ry + 4, arrow_w, row_h - 8}
		rows[i] = Settings_Row_Layout {
			id         = id,
			row_rect   = row_rect,
			prev_rect  = prev_rect,
			value_rect = value_rect,
			next_rect  = next_rect,
		}
	}

	btn_h: f32 = 42
	btn_y := panel.y + panel.height - btn_h - 20
	btn_w := (panel_w - pad * 2 - 16) * 0.5
	buttons[0] = Menu_Button {
		rect   = {panel.x + pad, btn_y, btn_w, btn_h},
		label  = "RESET DEFAULTS",
		action = .Reset_Defaults,
	}
	buttons[1] = Menu_Button {
		rect   = {panel.x + pad + btn_w + 16, btn_y, btn_w, btn_h},
		label  = "BACK",
		action = .Back,
		accent = true,
	}
	return panel, rows, buttons
}

layout_pause_menu :: proc(screen_w, screen_h: i32) -> (panel: rl.Rectangle, buttons: [5]Menu_Button) {
	panel_w := min(f32(360), f32(screen_w) - 40)
	panel_h: f32 = 380
	panel = {
		x      = (f32(screen_w) - panel_w) * 0.5,
		y      = (f32(screen_h) - panel_h) * 0.5,
		width  = panel_w,
		height = panel_h,
	}

	btn_w := panel_w - 56
	btn_h: f32 = 42
	gap: f32 = 11
	start_x := panel.x + 28
	start_y := panel.y + 92

	specs := [5]struct {
		label:  cstring,
		action: Menu_Action,
		accent: bool,
	}{
		{"RESUME", .Resume, true},
		{"RESTART LEVEL", .Restart, false},
		{"SELECT LEVEL", .Level_Select, false},
		{"SETTINGS", .Settings, false},
		{"MAIN MENU", .Main_Menu, false},
	}

	for spec, i in specs {
		buttons[i] = Menu_Button {
			rect = {
				x      = start_x,
				y      = start_y + f32(i) * (btn_h + gap),
				width  = btn_w,
				height = btn_h,
			},
			label  = spec.label,
			action = spec.action,
			accent = spec.accent,
		}
	}
	return panel, buttons
}

layout_match_overlay_buttons :: proc(
	game: ^Game,
	screen_w, screen_h: i32,
) -> (
	buttons: [3]Menu_Button,
	count: int,
) {
	btn_w: f32 = 170
	btn_h: f32 = 42
	gap: f32 = 14
	y := f32(screen_h) * 0.5 + 62

	_, has_next := next_level_id(game.active_level)
	show_next := game.match_state == .Victory && has_next
	count = 3 if show_next else 2

	total_w := f32(count) * btn_w + f32(count - 1) * gap
	start_x := (f32(screen_w) - total_w) * 0.5

	idx := 0
	buttons[idx] = Menu_Button {
		rect   = {start_x + f32(idx) * (btn_w + gap), y, btn_w, btn_h},
		label  = "RESTART (R)",
		action = .Restart,
		accent = !show_next,
	}
	idx += 1

	if show_next {
		buttons[idx] = Menu_Button {
			rect   = {start_x + f32(idx) * (btn_w + gap), y, btn_w, btn_h},
			label  = "NEXT LEVEL",
			action = .Next_Level,
			accent = true,
		}
		idx += 1
	}

	buttons[idx] = Menu_Button {
		rect   = {start_x + f32(idx) * (btn_w + gap), y, btn_w, btn_h},
		label  = "MAIN MENU",
		action = .Main_Menu,
	}
	return buttons, count
}

execute_menu_action :: proc(game: ^Game, action: Menu_Action) {
	switch action {
	case .None:
	case .Play:
		start_level(game, game.selected_level, .Match)
	case .Level_Select:
		if game.screen == .Pause {
			game.settings_return = .Pause
		} else {
			game.settings_return = .Main_Menu
		}
		game.screen = .Level_Select
	case .Sandbox:
		start_level(game, game.selected_level, .Sandbox)
	case .Settings:
		return_to := Screen_State.Pause if game.screen == .Pause else Screen_State.Main_Menu
		open_settings(game, return_to)
	case .Quit:
		game.should_quit = true
	case .Resume:
		game.screen = .Playing
	case .Restart:
		start_level(game, game.active_level, game.mode)
	case .Main_Menu:
		enter_main_menu(game)
	case .Back:
		game.rebinding_pan_key = false
		if game.settings_return == .Pause {
			game.selected_level = game.active_level
			game.screen = .Pause
		} else {
			game.screen = .Main_Menu
		}
	case .Reset_Defaults:
		game.settings = default_settings()
		game.settings_initialized = true
		game.rebinding_pan_key = false
	case .Launch_Level_Match:
		start_level(game, game.selected_level, .Match)
	case .Launch_Level_Sandbox:
		start_level(game, game.selected_level, .Sandbox)
	case .Next_Level:
		if next_lvl, ok := next_level_id(game.active_level); ok {
			start_level(game, next_lvl, .Match)
		} else {
			enter_main_menu(game)
		}
	}
}

handle_menu_click :: proc(game: ^Game, mouse: rl.Vector2, screen_w, screen_h: i32) -> bool {
	switch game.screen {
	case .Playing:
		if game.mode == .Match && game.match_state != .Playing {
			buttons, count := layout_match_overlay_buttons(game, screen_w, screen_h)
			for i in 0 ..< count {
				if rl.CheckCollisionPointRec(mouse, buttons[i].rect) {
					execute_menu_action(game, buttons[i].action)
					return true
				}
			}
		}
		return false

	case .Main_Menu:
		_, buttons := layout_main_menu_buttons(screen_w, screen_h)
		for btn in buttons {
			if rl.CheckCollisionPointRec(mouse, btn.rect) {
				execute_menu_action(game, btn.action)
				return true
			}
		}
		return false

	case .Level_Select:
		_, cards, buttons := layout_level_select(screen_w, screen_h)
		for card in cards {
			if rl.CheckCollisionPointRec(mouse, card.rect) {
				game.selected_level = card.level
				if game.settings_return != .Pause {
					reset_match(game)
					game.screen = .Level_Select
				}
				return true
			}
		}
		for btn in buttons {
			if rl.CheckCollisionPointRec(mouse, btn.rect) {
				execute_menu_action(game, btn.action)
				return true
			}
		}
		return false

	case .Settings:
		_, rows, buttons := layout_settings(screen_w, screen_h)
		for row in rows {
			if rl.CheckCollisionPointRec(mouse, row.prev_rect) {
				game.rebinding_pan_key = false
				cycle_setting(game, row.id, -1)
				return true
			}
			if rl.CheckCollisionPointRec(mouse, row.next_rect) {
				game.rebinding_pan_key = false
				cycle_setting(game, row.id, 1)
				return true
			}
			if rl.CheckCollisionPointRec(mouse, row.value_rect) {
				if row.id == .Pan_Key {
					ensure_settings(game)
					game.rebinding_pan_key = !game.rebinding_pan_key
				} else {
					game.rebinding_pan_key = false
					cycle_setting(game, row.id, 1)
				}
				return true
			}
		}
		for btn in buttons {
			if rl.CheckCollisionPointRec(mouse, btn.rect) {
				game.rebinding_pan_key = false
				execute_menu_action(game, btn.action)
				return true
			}
		}
		game.rebinding_pan_key = false
		return false

	case .Pause:
		_, buttons := layout_pause_menu(screen_w, screen_h)
		for btn in buttons {
			if rl.CheckCollisionPointRec(mouse, btn.rect) {
				execute_menu_action(game, btn.action)
				return true
			}
		}
		return false
	}
	return false
}

handle_menu_input :: proc(game: ^Game) {
	if game.screen == .Settings && game.rebinding_pan_key {
		if rl.IsKeyPressed(.ESCAPE) {
			apply_pan_key_rebind(game, .ESCAPE)
			return
		}
		// Check bare modifier keys explicitly as well as GetKeyPressed() for full platform compatibility.
		mod_keys := [6]rl.KeyboardKey {
			.LEFT_ALT,
			.RIGHT_ALT,
			.LEFT_CONTROL,
			.RIGHT_CONTROL,
			.LEFT_SHIFT,
			.RIGHT_SHIFT,
		}
		for mk in mod_keys {
			if rl.IsKeyPressed(mk) {
				apply_pan_key_rebind(game, mk)
				return
			}
		}
		if key := rl.GetKeyPressed(); key != .KEY_NULL {
			apply_pan_key_rebind(game, key)
			return
		}
		mouse_buttons := [6]rl.MouseButton{.MIDDLE, .RIGHT, .SIDE, .EXTRA, .FORWARD, .BACK}
		for mb in mouse_buttons {
			if rl.IsMouseButtonPressed(mb) {
				apply_pan_mouse_rebind(game, mb)
				return
			}
		}
		if rl.IsMouseButtonPressed(.LEFT) {
			handle_menu_click(game, rl.GetMousePosition(), rl.GetScreenWidth(), rl.GetScreenHeight())
			return
		}
		return
	}

	if rl.IsKeyPressed(.ESCAPE) {
		switch game.screen {
		case .Pause:
			execute_menu_action(game, .Resume)
			return
		case .Settings, .Level_Select:
			execute_menu_action(game, .Back)
			return
		case .Main_Menu, .Playing:
		}
	}

	if game.screen == .Pause && rl.IsKeyPressed(.R) {
		execute_menu_action(game, .Restart)
		return
	}

	if (game.screen == .Main_Menu || game.screen == .Level_Select) &&
	   (rl.IsKeyPressed(.ENTER) || rl.IsKeyPressed(.KP_ENTER)) {
		execute_menu_action(game, .Play)
		return
	}

	if rl.IsMouseButtonPressed(.LEFT) {
		handle_menu_click(game, rl.GetMousePosition(), rl.GetScreenWidth(), rl.GetScreenHeight())
	}
}

draw_menu_button :: proc(btn: Menu_Button, mouse: rl.Vector2) {
	hovered := rl.CheckCollisionPointRec(mouse, btn.rect)

	bg: rl.Color
	border: rl.Color
	text_color: rl.Color
	if btn.accent {
		bg = rl.Color{46, 118, 72, 245} if hovered else rl.Color{34, 92, 56, 240}
		border = rl.Color{110, 224, 146, 255} if hovered else rl.Color{74, 174, 108, 235}
		text_color = rl.WHITE
	} else {
		bg = rl.Color{52, 58, 74, 245} if hovered else rl.Color{34, 38, 48, 238}
		border = rl.GOLD if hovered else rl.Color{74, 82, 102, 225}
		text_color = rl.RAYWHITE if hovered else rl.LIGHTGRAY
	}

	rl.DrawRectangleRounded(btn.rect, 0.18, 6, bg)
	rl.DrawRectangleRoundedLinesEx(btn.rect, 0.18, 6, 1.5 if hovered else 1.0, border)

	font_size: i32 = 18
	tw := rl.MeasureText(btn.label, font_size)
	tx := i32(btn.rect.x) + (i32(btn.rect.width) - tw) / 2
	ty := i32(btn.rect.y) + (i32(btn.rect.height) - font_size) / 2
	rl.DrawText(btn.label, tx, ty, font_size, text_color)
}

draw_level_preview :: proc(game: ^Game, level: Level_Id, rect: rl.Rectangle) {
	rl.DrawRectangleRec(rect, {16, 18, 24, 255})
	rl.DrawRectangleLinesEx(rect, 1, {64, 72, 92, 220})

	preview_map: Tile_Map
	init_level_map(&preview_map, level)
	defer delete_tile_map(&preview_map)

	world_w := f32(preview_map.width) * TILE_SIZE
	world_h := f32(preview_map.height) * TILE_SIZE
	sx := rect.width / world_w
	sy := rect.height / world_h
	tile_w := TILE_SIZE * sx
	tile_h := TILE_SIZE * sy

	for ty in 0 ..< preview_map.height {
		for tx in 0 ..< preview_map.width {
			if !preview_map.blocked[tile_index(preview_map, tx, ty)] {
				continue
			}
			r := rl.Rectangle {
				x      = rect.x + f32(tx) * tile_w,
				y      = rect.y + f32(ty) * tile_h,
				width  = max(1, tile_w),
				height = max(1, tile_h),
			}
			rl.DrawRectangleRec(r, {72, 82, 102, 255})
		}
	}

	cp_positions, cp_count := level_control_point_positions(level)
	for i in 0 ..< cp_count {
		cx := rect.x + cp_positions[i].x * sx
		cy := rect.y + cp_positions[i].y * sy
		r := max(f32(4), CONTROL_POINT_RADIUS * min(sx, sy))
		rl.DrawCircleV({cx, cy}, r, {160, 170, 190, 45})
		rl.DrawCircleLinesV({cx, cy}, r, {180, 190, 210, 180})
		rl.DrawCircleV({cx, cy}, 2.5, rl.LIGHTGRAY)
	}

	def := LEVEL_DEFINITIONS[level]
	p_pos := rl.Vector2{rect.x + def.player_base.x * sx, rect.y + def.player_base.y * sy}
	a_pos := rl.Vector2{rect.x + def.ai_base.x * sx, rect.y + def.ai_base.y * sy}
	base_sz := max(f32(8), BASE_SIZE * min(sx, sy))
	rl.DrawRectangleRec(square_rect(p_pos, base_sz), team_color(game, .Player))
	rl.DrawRectangleRec(square_rect(a_pos, base_sz), team_color(game, .AI))
}

draw_menu :: proc(game: ^Game) {
	if game.screen == .Playing {
		return
	}

	screen_w := rl.GetScreenWidth()
	screen_h := rl.GetScreenHeight()
	mouse := rl.GetMousePosition()

	dim_alpha: u8 = 185 if game.screen == .Pause else 195
	rl.DrawRectangle(0, 0, screen_w, screen_h, {10, 12, 16, dim_alpha})

	switch game.screen {
	case .Playing:
	case .Main_Menu:
		panel, buttons := layout_main_menu_buttons(screen_w, screen_h)
		rl.DrawRectangleRounded(panel, 0.06, 8, {20, 23, 30, 244})
		rl.DrawRectangleRoundedLinesEx(panel, 0.06, 8, 1.5, {78, 86, 106, 230})

		title: cstring = "SIMPLECRAFT SIM"
		title_w := rl.MeasureText(title, 34)
		rl.DrawText(title, i32(panel.x) + (i32(panel.width) - title_w) / 2, i32(panel.y) + 26, 34, rl.RAYWHITE)

		level_def := LEVEL_DEFINITIONS[game.selected_level]
		sub := fmt.ctprintf("Map: %s", level_def.name)
		sub_w := rl.MeasureText(sub, 16)
		rl.DrawText(sub, i32(panel.x) + (i32(panel.width) - sub_w) / 2, i32(panel.y) + 72, 16, rl.GOLD)

		diff_text := fmt.ctprintf(
			"AI: %s  |  Speed: %s",
			setting_value_text(effective_settings(game), .AI_Difficulty),
			setting_value_text(effective_settings(game), .Game_Speed),
		)
		diff_w := rl.MeasureText(diff_text, 14)
		rl.DrawText(diff_text, i32(panel.x) + (i32(panel.width) - diff_w) / 2, i32(panel.y) + 96, 14, rl.LIGHTGRAY)

		for btn in buttons {
			draw_menu_button(btn, mouse)
		}

		ver := fmt.ctprintf("v%s", APP_VERSION)
		ver_w := rl.MeasureText(ver, 13)
		rl.DrawText(
			ver,
			i32(panel.x + panel.width) - ver_w - 14,
			i32(panel.y + panel.height) - 20,
			13,
			rl.GRAY,
		)

	case .Level_Select:
		panel, cards, buttons := layout_level_select(screen_w, screen_h)
		rl.DrawRectangleRounded(panel, 0.05, 8, {20, 23, 30, 246})
		rl.DrawRectangleRoundedLinesEx(panel, 0.05, 8, 1.5, {78, 86, 106, 230})

		title: cstring = "SELECT LEVEL"
		title_w := rl.MeasureText(title, 30)
		rl.DrawText(title, i32(panel.x) + (i32(panel.width) - title_w) / 2, i32(panel.y) + 22, 30, rl.RAYWHITE)

		hint: cstring = "Click a map to select, then launch Match or Sandbox"
		hint_w := rl.MeasureText(hint, 15)
		rl.DrawText(hint, i32(panel.x) + (i32(panel.width) - hint_w) / 2, i32(panel.y) + 56, 15, rl.GRAY)

		for card, i in cards {
			def := LEVEL_DEFINITIONS[card.level]
			selected := game.selected_level == card.level
			hovered := rl.CheckCollisionPointRec(mouse, card.rect)

			bg := rl.Color{38, 46, 58, 248} if selected else (rl.Color{34, 38, 48, 245} if hovered else rl.Color{26, 29, 38, 238})
			border := rl.GOLD if selected else (rl.Color{110, 122, 148, 240} if hovered else rl.Color{60, 68, 86, 220})
			rl.DrawRectangleRounded(card.rect, 0.08, 6, bg)
			rl.DrawRectangleRoundedLinesEx(card.rect, 0.08, 6, 2.5 if selected else 1.2, border)

			draw_level_preview(game, card.level, card.preview_rect)

			text_x := i32(card.rect.x) + 14
			text_y := i32(card.preview_rect.y + card.preview_rect.height) + 14
			header := fmt.ctprintf("%d. %s", i + 1, def.name)
			rl.DrawText(header, text_x, text_y, 18, rl.GOLD if selected else rl.RAYWHITE)

			sub := fmt.ctprintf("%s  (%d pts)", def.subtitle, def.point_count)
			rl.DrawText(sub, text_x, text_y + 24, 14, team_color(game, .Player))

			desc := fmt.ctprintf("%s", def.description)
			rl.DrawText(desc, text_x, text_y + 48, 13, rl.LIGHTGRAY)
		}

		for btn in buttons {
			draw_menu_button(btn, mouse)
		}

	case .Settings:
		panel, rows, buttons := layout_settings(screen_w, screen_h)
		rl.DrawRectangleRounded(panel, 0.05, 8, {20, 23, 30, 246})
		rl.DrawRectangleRoundedLinesEx(panel, 0.05, 8, 1.5, {78, 86, 106, 230})

		title: cstring = "SETTINGS"
		title_w := rl.MeasureText(title, 30)
		rl.DrawText(title, i32(panel.x) + (i32(panel.width) - title_w) / 2, i32(panel.y) + 22, 30, rl.RAYWHITE)

		settings := effective_settings(game)
		for row in rows {
			rl.DrawRectangleRounded(row.row_rect, 0.16, 4, {28, 32, 42, 220})

			label := setting_label(row.id)
			rl.DrawText(label, i32(row.row_rect.x) + 14, i32(row.row_rect.y) + 9, 16, rl.LIGHTGRAY)

			draw_setting_pill(row.prev_rect, "<", mouse, false)
			if row.id == .Pan_Key && game.rebinding_pan_key {
				draw_setting_pill(row.value_rect, "Key / Mouse...", mouse, true)
			} else {
				draw_setting_pill(row.value_rect, setting_value_text(settings, row.id), mouse, false)
			}
			draw_setting_pill(row.next_rect, ">", mouse, false)
		}

		note: cstring = "* Click Pan Camera value to bind any key or mouse button (ESC cancels)"
		note_w := rl.MeasureText(note, 13)
		rl.DrawText(
			note,
			i32(panel.x) + (i32(panel.width) - note_w) / 2,
			i32(buttons[0].rect.y) - 22,
			13,
			rl.GRAY,
		)

		for btn in buttons {
			draw_menu_button(btn, mouse)
		}

	case .Pause:
		panel, buttons := layout_pause_menu(screen_w, screen_h)
		rl.DrawRectangleRounded(panel, 0.06, 8, {20, 23, 30, 246})
		rl.DrawRectangleRoundedLinesEx(panel, 0.06, 8, 1.5, {78, 86, 106, 230})

		title: cstring = "PAUSED"
		title_w := rl.MeasureText(title, 32)
		rl.DrawText(title, i32(panel.x) + (i32(panel.width) - title_w) / 2, i32(panel.y) + 22, 32, rl.RAYWHITE)

		level_name := fmt.ctprintf("%s", LEVEL_DEFINITIONS[game.active_level].name)
		ln_w := rl.MeasureText(level_name, 15)
		rl.DrawText(level_name, i32(panel.x) + (i32(panel.width) - ln_w) / 2, i32(panel.y) + 60, 15, rl.GOLD)

		for btn in buttons {
			draw_menu_button(btn, mouse)
		}
	}
}

draw_setting_pill :: proc(rect: rl.Rectangle, text: cstring, mouse: rl.Vector2, active: bool = false) {
	hovered := rl.CheckCollisionPointRec(mouse, rect)
	bg := rl.Color{70, 62, 36, 250} if active else (rl.Color{56, 62, 80, 245} if hovered else rl.Color{38, 42, 54, 240})
	border := rl.GOLD if (active || hovered) else rl.Color{74, 82, 102, 220}
	rl.DrawRectangleRounded(rect, 0.2, 4, bg)
	rl.DrawRectangleRoundedLinesEx(rect, 0.2, 4, 1.5 if active else (1.2 if hovered else 1.0), border)

	font_size: i32 = 15
	tw := rl.MeasureText(text, font_size)
	tx := i32(rect.x) + (i32(rect.width) - tw) / 2
	ty := i32(rect.y) + (i32(rect.height) - font_size) / 2
	text_col := rl.GOLD if active else (rl.WHITE if hovered else rl.RAYWHITE)
	rl.DrawText(text, tx, ty, font_size, text_col)
}
