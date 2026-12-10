package game

import "core:math/rand"
import rl "vendor:raylib"

WINDOW_WIDTH :: 1280
WINDOW_HEIGHT :: 720
APP_VERSION :: "0.1.0"
WINDOW_TITLE :: "SimpleCraft Sim v" + APP_VERSION
TARGET_FPS :: 60
SIM_TICK_RATE :: 60
FIXED_DT :: f32(1.0 / f64(SIM_TICK_RATE))
MAX_FRAME_DT :: f32(0.1)
MAX_TICKS_PER_FRAME :: 5
DEFAULT_SIM_SEED :: u64(1)
DOUBLE_CLICK_INTERVAL :: 0.35
SELECTION_DRAG_THRESHOLD :: 5.0
NOTICE_DURATION :: 2.0
NOTICE_FADE :: 1.2
PLACEMENT_BLOCKED_TEXT :: "Cannot place shape here"
CLUSTER_JITTER :: 4
CLUSTER_PASSES :: 15
CLUSTER_GAP :: 2
SEPARATION_GAP :: f32(CLUSTER_GAP)
SEPARATION_STRENGTH :: f32(180.0)
ARRIVAL_EPSILON :: f32(2.0)
HIT_FLASH_DURATION :: f32(0.08)
ATTACK_FLASH_DURATION :: f32(0.11)
PROJECTILE_RADIUS :: f32(3.5)
HP_BAR_HEIGHT :: f32(4.0)
HP_BAR_OFFSET_Y :: f32(6.0)
AI_THINK_INTERVAL :: f32(0.25)
CLICK_MARKER_DURATION :: f32(0.35)
CLICK_MARKER_MAX_RADIUS :: f32(18.0)
BASE_SIZE :: f32(64)
BASE_MAX_HP :: f32(800)
MAX_BUILD_QUEUE :: 5
TOWER_SIZE :: f32(36)
TOWER_MAX_HP :: f32(280)
TOWER_COST :: 100
TOWER_ATTACK_DAMAGE :: f32(16)
TOWER_ATTACK_RANGE :: f32(240)
TOWER_ATTACK_COOLDOWN :: f32(0.75)
TOWER_PROJECTILE_SPEED :: f32(520)
MAX_TOWERS_PER_TEAM :: 6
CONTROL_POINT_RADIUS :: f32(55)
CAPTURE_RATE :: f32(0.25)
BASE_INCOME_PER_SEC :: f32(4.0)
POINT_INCOME_PER_SEC :: f32(6.0)
STARTING_RESOURCES :: f32(120.0)
TILE_SIZE :: f32(32.0)
MAP_DEFAULT_WIDTH :: 72
MAP_DEFAULT_HEIGHT :: 34
CAMERA_PAN_SPEED :: f32(680.0)
CAMERA_MIN_ZOOM :: f32(0.55)
CAMERA_MAX_ZOOM :: f32(1.5)
CAMERA_ZOOM_STEP :: f32(0.1)
MINIMAP_WIDTH :: f32(228.0)
MINIMAP_HEIGHT :: f32(108.0)
MINIMAP_PAD :: f32(4.0)
MINIMAP_MARGIN :: f32(10.0)
CELL_SIZE :: f32(48.0)
MAX_PATH_WAYPOINTS :: 64
REPATH_INTERVAL :: f32(0.3)
CONTROL_GROUP_HUD_KEY_FONT :: 16
CONTROL_GROUP_HUD_COUNT_FONT :: 14
CONTROL_GROUP_HUD_MARGIN :: 10
CONTROL_GROUP_HUD_GAP :: 8
CONTROL_GROUP_HUD_PAD :: 5
CONTROL_GROUP_HUD_LINE_GAP :: 2
CONTROL_GROUP_HUD_MIN_WIDTH :: 36
CONTROL_GROUP_HUD_ICON :: 14
CONTROL_GROUP_HUD_KEY_MARK :: 10
CONTROL_GROUP_HUD_CHIP_HEIGHT ::
	CONTROL_GROUP_HUD_PAD +
	CONTROL_GROUP_HUD_KEY_FONT +
	CONTROL_GROUP_HUD_LINE_GAP +
	CONTROL_GROUP_HUD_COUNT_FONT +
	CONTROL_GROUP_HUD_PAD
SELECTION_PANEL_COLS :: 8
SELECTION_PANEL_ROWS :: 3
SELECTION_PANEL_MAX_CARDS :: SELECTION_PANEL_COLS * SELECTION_PANEL_ROWS
SELECTION_PANEL_CARD_SIZE :: 42
SELECTION_PANEL_CARD_GAP :: 4
SELECTION_PANEL_PAD :: 8
SELECTION_PANEL_HEADER_H :: 18
SELECTION_PANEL_MARGIN :: 10
SELECTION_PANEL_MIN_WIDTH :: 156

Shape_Type :: enum u16 {
	Square,
	Circle,
	Triangle,
}

Team :: enum u8 {
	Player,
	AI,
}

Shape_Geometry :: enum u8 {
	Square,
	Circle,
	Triangle,
}

Control_Group :: enum u8 {
	One,
	Two,
	Three,
	Four,
	Five,
	Six,
	Seven,
	Eight,
	Nine,
}

Command_Kind :: enum u8 {
	Move,
	Stop,
	Attack_Move,
	Attack_Target,
	Attack_Base,
	Attack_Tower,
	Train_Unit,
	Set_Rally,
	Build_Tower,
}

Target_Kind :: enum u8 {
	None,
	Unit,
	Base,
	Tower,
}

Unit_Order :: enum u8 {
	Idle,
	Move,
	Attack_Move,
	Attack_Target,
}

Control_Owner :: enum u8 {
	Neutral,
	Player,
	AI,
}

Base :: struct {
	active:      bool,
	team:        Team,
	pos:         rl.Vector2,
	hp:          f32,
	max_hp:      f32,
	rally_point: rl.Vector2,
	queue:       [dynamic]Shape_Type,
	build_timer: f32,
	selected:    bool,
	hit_flash:   f32,
}

Tower :: struct {
	id:           u32,
	team:         Team,
	pos:          rl.Vector2,
	hp:           f32,
	max_hp:       f32,
	attack_timer: f32,
	facing:       f32,
	hit_flash:    f32,
	attack_flash: f32,
}

Control_Point :: struct {
	pos:      rl.Vector2,
	radius:   f32,
	owner:    Control_Owner,
	progress: f32, // [-1.0 .. +1.0]: -1 = AI, 0 = Neutral, +1 = Player
}

Tile_Map :: struct {
	width:   int,
	height:  int,
	blocked: [dynamic]bool,
}

Path_Node :: struct {
	tile:    i32,
	f_score: f32,
}

Pathfinder :: struct {
	g_score:       [dynamic]f32,
	came_from:     [dynamic]i32,
	visited_stamp: [dynamic]u32,
	closed_stamp:  [dynamic]u32,
	current_stamp: u32,
	open_heap:     [dynamic]Path_Node,
	raw_tiles:     [dynamic]i32,
}

Spatial_Grid :: struct {
	width:     int,
	height:    int,
	cell_size: f32,
	world_w:   f32,
	world_h:   f32,
	offsets:   [dynamic]int,
	counts:    [dynamic]int,
	cursor:    [dynamic]int,
	entries:   [dynamic]int,
	built_len: int,
}

Game_Mode :: enum u8 {
	Sandbox,
	Match,
}

Match_State :: enum u8 {
	Playing,
	Victory,
	Defeat,
}

Screen_State :: enum u8 {
	Playing,
	Main_Menu,
	Level_Select,
	Settings,
	Pause,
}

Level_Id :: enum u8 {
	Arena,
	Twin_Bridges,
	Crossroads,
}

AI_Difficulty :: enum u8 {
	Easy,
	Normal,
	Hard,
}

Game_Speed :: enum u8 {
	Slow,
	Normal,
	Fast,
	Very_Fast,
}

Starting_Energy :: enum u8 {
	Low,
	Standard,
	High,
}

HP_Bar_Mode :: enum u8 {
	Damaged_Or_Selected,
	Always,
	Selected_Only,
}

Color_Palette :: enum u8 {
	Classic,
	High_Contrast,
	Amber_Violet,
}

Visual_Style :: enum u8 {
	Tactical,
	Classic,
}

Pan_Input_Kind :: enum u8 {
	Key,
	Mouse,
}

Pan_Binding :: struct {
	kind:  Pan_Input_Kind,
	key:   rl.KeyboardKey,
	mouse: rl.MouseButton,
}

Game_Settings :: struct {
	ai_difficulty:   AI_Difficulty,
	game_speed:      Game_Speed,
	starting_energy: Starting_Energy,
	hp_bar_mode:     HP_Bar_Mode,
	color_palette:   Color_Palette,
	visual_style:    Visual_Style,
	pan_binding:     Pan_Binding,
	show_grid:       bool,
	show_perf_hud:   bool,
}

PALETTE_TEAM_COLORS := [Color_Palette][Team]rl.Color {
	.Classic       = {.Player = rl.GREEN, .AI = rl.BLUE},
	.High_Contrast = {.Player = {64, 224, 255, 255}, .AI = {235, 72, 72, 255}},
	.Amber_Violet  = {.Player = {255, 196, 54, 255}, .AI = {178, 102, 255, 255}},
}

Click_Marker_Kind :: enum u8 {
	Move,
	Attack,
}

Click_Marker :: struct {
	pos:       rl.Vector2,
	kind:      Click_Marker_Kind,
	remaining: f32,
}

Projectile :: struct {
	team:            Team,
	pos:             rl.Vector2,
	prev_pos:        rl.Vector2,
	target_kind:     Target_Kind,
	target_id:       u32,
	target_base:     Team,
	last_target_pos: rl.Vector2,
	speed:           f32,
	damage:          f32,
	alive:           bool,
}

Command :: struct {
	team:       Team,
	kind:       Command_Kind,
	unit_start: int,
	unit_count: int,
	target:     rl.Vector2,
	target_id:  u32,
	shape_type: Shape_Type,
}

CONTROL_GROUP_KEYS := [Control_Group]rl.KeyboardKey {
	.One   = .ONE,
	.Two   = .TWO,
	.Three = .THREE,
	.Four  = .FOUR,
	.Five  = .FIVE,
	.Six   = .SIX,
	.Seven = .SEVEN,
	.Eight = .EIGHT,
	.Nine  = .NINE,
}

CONTROL_GROUP_NUMPAD_KEYS := [Control_Group]rl.KeyboardKey {
	.One   = .KP_1,
	.Two   = .KP_2,
	.Three = .KP_3,
	.Four  = .KP_4,
	.Five  = .KP_5,
	.Six   = .KP_6,
	.Seven = .KP_7,
	.Eight = .KP_8,
	.Nine  = .KP_9,
}

CONTROL_GROUP_LABEL := [Control_Group]string {
	.One   = "1",
	.Two   = "2",
	.Three = "3",
	.Four  = "4",
	.Five  = "5",
	.Six   = "6",
	.Seven = "7",
	.Eight = "8",
	.Nine  = "9",
}

Control_Group_Entry :: struct {
	group:    Control_Group,
	count:    int,
	has_base: bool,
}

Control_Group_Chip :: struct {
	group:    Control_Group,
	count:    int,
	has_base: bool,
	x:        i32,
	y:        i32,
	width:    i32,
	height:   i32,
}

Selection_Panel_Card :: struct {
	unit_id:    u32,
	shape_type: Shape_Type,
	hp:         f32,
	max_hp:     f32,
	rect:       rl.Rectangle,
}

Selection_Panel_Layout :: struct {
	panel_rect: rl.Rectangle,
	cards:      [dynamic]Selection_Panel_Card,
	total:      int,
	overflow:   int,
}

Production_Panel_Button :: struct {
	shape_type: Shape_Type,
	hotkey:     cstring,
	rect:       rl.Rectangle,
}

Production_Panel_Layout :: struct {
	visible:        bool,
	panel_rect:     rl.Rectangle,
	buttons:        [3]Production_Panel_Button,
	tower_btn_rect: rl.Rectangle,
	slots:          [MAX_BUILD_QUEUE]rl.Rectangle,
	bar_rect:       rl.Rectangle,
}

Camera_State :: struct {
	pos:                rl.Vector2,
	zoom:               f32,
	initialized:        bool,
	panning:            bool,
	pan_button:         rl.MouseButton,
	pan_anchor:         rl.Vector2,
	rmb_pan_pending:    bool,
	rmb_press_screen:   rl.Vector2,
	rmb_click_released: bool,
}

Minimap_Layout :: struct {
	visible:    bool,
	panel_rect: rl.Rectangle,
	map_rect:   rl.Rectangle,
}

Shape_Definition :: struct {
	name:             string,
	geometry:         Shape_Geometry,
	size:             f32,
	move_speed:       f32,
	max_hp:           f32,
	attack_damage:    f32,
	attack_range:     f32,
	aggro_range:      f32,
	attack_cooldown:  f32,
	projectile_speed: f32, // 0 => instant melee hit
	cost:             int,
	build_time:       f32,
	default_team:     Team,
	spawn_key:        rl.KeyboardKey,
}

TEAM_COLOR := [Team]rl.Color {
	.Player = rl.GREEN,
	.AI     = rl.BLUE,
}

SHAPE_DEFINITIONS := [Shape_Type]Shape_Definition {
	.Square = {
		name = "Squares",
		geometry = .Square,
		size = 20,
		move_speed = 200,
		max_hp = 100,
		attack_damage = 15,
		attack_range = 28,
		aggro_range = 140,
		attack_cooldown = 0.8,
		projectile_speed = 0,
		cost = 50,
		build_time = 2.5,
		default_team = .Player,
		spawn_key = .F2,
	},
	.Circle = {
		name = "Circles",
		geometry = .Circle,
		size = 20,
		move_speed = 120,
		max_hp = 150,
		attack_damage = 18,
		attack_range = 28,
		aggro_range = 140,
		attack_cooldown = 1.1,
		projectile_speed = 0,
		cost = 80,
		build_time = 4.0,
		default_team = .AI,
		spawn_key = .F3,
	},
	.Triangle = {
		name = "Triangles",
		geometry = .Triangle,
		size = 25,
		move_speed = 150,
		max_hp = 60,
		attack_damage = 12,
		attack_range = 160,
		aggro_range = 190,
		attack_cooldown = 1.0,
		projectile_speed = 420,
		cost = 70,
		build_time = 3.5,
		default_team = .Player,
		spawn_key = .F4,
	},
}

Shape :: struct {
	id:           u32,
	shape_type:   Shape_Type,
	team:         Team,
	pos:          rl.Vector2,
	target:       rl.Vector2,
	selected:     bool,
	is_moving:    bool,
	hp:           f32,
	attack_timer: f32,
	order:        Unit_Order,
	order_target: rl.Vector2,
	target_kind:  Target_Kind,
	target_id:    u32,
	hit_flash:    f32,
	attack_flash: f32,
	facing:       f32,
	path:         [MAX_PATH_WAYPOINTS]rl.Vector2,
	path_len:     u8,
	path_index:   u8,
	repath_timer: f32,
}

Game :: struct {
	shapes:                 [dynamic]Shape,
	projectiles:            [dynamic]Projectile,
	click_markers:          [dynamic]Click_Marker,
	bases:                  [Team]Base,
	towers:                 [dynamic]Tower,
	resources:              [Team]f32,
	control_points:         [dynamic]Control_Point,
	tile_map:               Tile_Map,
	pathfinder:             Pathfinder,
	spatial_grid:           Spatial_Grid,
	shape_index_by_id:      map[u32]int,
	shape_index_valid:      bool,
	shape_index_len:        int,
	// Ids stay valid when delete_selected_shapes or remove_dead_shapes compacts the array.
	groups:                 [Control_Group][dynamic]u32,
	group_bases:            [Control_Group]bool,
	next_shape_id:          u32,
	next_tower_id:          u32,
	tick:                   u64,
	sim_accumulator:        f32,
	last_sim_tick_ms:       f32,
	rng:                    rand.Default_Random_State,
	rng_initialized:        bool,
	mode:                   Game_Mode,
	match_state:            Match_State,
	screen:                 Screen_State,
	settings_return:        Screen_State,
	selected_level:         Level_Id,
	active_level:           Level_Id,
	settings:               Game_Settings,
	settings_initialized:   bool,
	rebinding_pan_key:      bool,
	should_quit:            bool,
	ai_think_timer:         f32,
	ai_train_cursor:        int,
	commands:               [dynamic]Command,
	command_unit_ids:       [dynamic]u32,
	separation_pushes:      [dynamic]rl.Vector2,
	selection_start:        rl.Vector2,
	selecting:              bool,
	attack_move_targeting:  bool,
	build_tower_mode:       bool,
	last_click_at:          f64,
	last_click_shape_index: int,
	has_last_click:         bool,
	last_group_at:          f64,
	last_group_selected:    Control_Group,
	has_last_group:         bool,
	camera:                 Camera_State,
	minimap_dragging:       bool,
	notice_remaining:       f32,
	notice_text:            string,
}

init_game :: proc(game: ^Game, seed: u64 = DEFAULT_SIM_SEED) {
	game.rng = rand.create(seed)
	game.rng_initialized = true
}

game_rng :: proc(game: ^Game) -> rand.Generator {
	if !game.rng_initialized {
		init_game(game, DEFAULT_SIM_SEED)
	}
	return rand.default_random_generator(&game.rng)
}

delete_game :: proc(game: ^Game) {
	delete(game.shapes)
	delete(game.projectiles)
	delete(game.click_markers)
	for team in Team {
		delete(game.bases[team].queue)
	}
	delete(game.towers)
	delete(game.control_points)
	delete_tile_map(&game.tile_map)
	delete_pathfinder(&game.pathfinder)
	delete_spatial_grid(&game.spatial_grid)
	delete(game.shape_index_by_id)
	for group in Control_Group {
		delete(game.groups[group])
	}
	delete(game.commands)
	delete(game.command_unit_ids)
	delete(game.separation_pushes)
}
