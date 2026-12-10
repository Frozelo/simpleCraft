# SimpleCraft Sim — Технический план прототипа v1.0

Подробный инженерный план перехода от текущей песочницы к играбельному RTS-прототипу на Odin с возможностью поэтапной реализации и ревью.

## Целевой результат (v1.0)

**Игра**: минималистичный RTS-прототип «База на базу + контроль точек» (`package game`, Odin + `vendor:raylib`).
- **Игровой цикл**: 2 команды (`Player`, `AI`), базы (HQ), 2–3 контрольные точки (источник ресурса), найм юнитов с разными ролями (`Square`, `Triangle`, `Circle`), боёвка (`Attack-Move`, `Attack-Target`, снаряды, автоагро), тайловая карта с препятствиями и A\*, экран победы/поражения и рестарт по `R`.
- **Инженерные цели**:
  - Архитектура: `Input / AI -> Command Queue -> Fixed-Step Simulation (60 Hz) -> World State -> Read-Only Renderer`.
  - Детерминированная симуляция (управляемый RNG, фиксированный `dt`).
  - Стабильные 60 FPS при 100–200 активных юнитах (`Spatial_Grid`, минимум аллокаций на горячем пути).
  - Все ключевые игровые механики покрыты unit-тестами без открытия окна (`odin test .`).

---

## Сводная дорожная карта

| Этап | Название | Игровой / технический результат | Статус |
| :--- | :--- | :--- | :---: |
| **0** | Фундамент и декомпозиция | Рабочие `odin run/test`, модульная структура файлов в `package game` | `[x]` |
| **1** | Ядро симуляции | Fixed timestep 60 Hz, `Command` queue, runtime separation, детерминированный RNG | `[x]` |
| **2** | Боевая система и роли | HP, урон, дальний/ближний бой, снаряды, `Attack-Move`, смерть и очистка групп | `[x]` |
| **3** | **Playable Milestone #1** | Режим «Тактическая схватка», базовый ИИ, победа/поражение, рестарт `R`, Sandbox `F1` | `[x]` |
| **4** | **Playable Milestone #2 (v1.0)** | Базы (HQ), контрольные точки, ресурс, очередь найма, ИИ-стратег | `[x]` |
| **5** | Карта, A\* и масштаб | Тайловая карта, препятствия, A\* pathfinding, `Spatial_Grid` на 100–200 юнитов | `[x]` |
| **6** | Бэклог после v1.0 | Камера + миникарта, Fog of War, отвязка sim от raylib, реплеи | `[ ]` |

---

## Этап 0 — Фундамент, среда и разбиение кода

### Техническая цель
Убрать блокер локальной линковки и разбить монолитный `main.odin` (~1100 строк) на логические файлы внутри одного пакета `package game` без изменения поведения.

### Задачи
- [x] Проверить/починить локальную линковку `odin run .` и `odin test .` (сейчас `/usr/lib/odin/vendor/raylib/linux/libraylib.so.600` не совпадает с системным `libraylib.so.620`).
- [x] Разложить `main.odin` на файлы внутри `package game`:
  - `main.odin` — `main`, `run`, `update`
  - `types.odin` — константы, enum-ы, таблицы (`SHAPE_DEFINITIONS`, `TEAM_COLOR`, `CONTROL_GROUP_*`), `Shape`, `Game`, `delete_game`
  - `world.odin` — `add_shape`, `overlaps_any_shape`, `delete_selected_shapes`, `move_selected_shapes`, `separate_cluster`, `advance_shapes`, `advance_notice`, `show_placement_notice`
  - `selection.odin` — выделение (`finish_selection`, `select_clicked_shape`, `select_shapes`, `shape_at`, `select_*`, `clear_selection`) и контрольные группы (`update_control_groups`, `set_control_group`, `select_control_group`, `remove_ids*`, `id_list_contains`)
  - `geometry.odin` — `shape_contains_point`, `shapes_overlap`, `shape_intersects_rect`, `triangle_*`, `rect_corners`, `segments_cross`, `cross`, `point_segment_distance`, `square_rect`, `selection_rect`
  - `render.odin` — `draw`, `draw_shape*`, `draw_control_groups*`, `layout_control_group_chips`, `dominant_shape_type`, `draw_notice`, `notice_alpha`
- [x] Обновить `AGENTS.md` под новую структуру файлов.

### Критерии ревью (DoD)
- [x] `odin check .` проходит без предупреждений и ошибок.
- [x] `odin test .` — все существующие тесты проходят без правок логики тестов.
- [x] `odin run .` — поведение в окне полностью идентично до рефакторинга.

---

## Этап 1 — Ядро симуляции: Fixed Timestep, Команды, Separation

### Техническая цель
Отделить сбор ввода от симуляции через очередь команд, перевести обновление на фиксированный шаг 60 Гц, добавить расталкивание юнитов в движении и сделать симуляцию детерминированной.

### Файлы
- Изменяются: `types.odin`, `main.odin`, `world.odin`, `main_test.odin`
- Создаётся: `commands.odin`

### Структуры данных и контракты

```odin
SIM_TICK_RATE       :: 60
FIXED_DT            :: f32(1.0 / f64(SIM_TICK_RATE))
MAX_FRAME_DT        :: f32(0.1)
MAX_TICKS_PER_FRAME :: 5

SEPARATION_GAP      :: f32(2.0)
SEPARATION_STRENGTH :: f32(180.0)
ARRIVAL_EPSILON     :: f32(2.0)

Command_Kind :: enum u8 {
	Move,
	Stop,
}

Command :: struct {
	team:       Team,
	kind:       Command_Kind,
	unit_start: int, // срез в game.command_unit_ids[unit_start : unit_start + unit_count]
	unit_count: int,
	target:     rl.Vector2,
	target_id:  u32,
}
```

Новые поля в `Game`:
```odin
tick:             u64,
sim_accumulator:  f32,
rng:              rand.Default_Random_State,
commands:         [dynamic]Command,
command_unit_ids: [dynamic]u32,
```

### Ключевые процедуры и инварианты
- `init_game(game: ^Game, seed: u64 = 1)` — инициализирует `game.rng = rand.create(seed)`.
- `enqueue_command(game: ^Game, team: Team, kind: Command_Kind, unit_ids: []u32, target: rl.Vector2 = {}, target_id: u32 = 0)` — дописывает ID в `game.command_unit_ids` и `Command` в `game.commands` (без отдельных heap-аллокаций на каждую команду).
- `process_commands(game: ^Game)`:
  - строго проверяет `shape.team == cmd.team` (сохраняет инвариант защиты команд и позволяет ИИ отдавать команды тем же механизмом);
  - после обработки очищает буферы через `clear(&game.commands)` и `clear(&game.command_unit_ids)`.
- `step_simulation(game: ^Game, dt: f32)`:
  1. `process_commands(game)`
  2. `advance_shapes(game, dt)`
  3. `apply_separation(game, dt)`
  4. `advance_notice(game, dt)`
  5. `game.tick += 1`
- Цикл в `run`:
  - `collect_input(game)` выполняется 1 раз за кадр (включая выделение, хоткеи, постановку команд в очередь);
  - `game.sim_accumulator += min(rl.GetFrameTime(), MAX_FRAME_DT)`;
  - пока `sim_accumulator >= FIXED_DT` (не более `MAX_TICKS_PER_FRAME` раз): `step_simulation(game, FIXED_DT)`.
- **Separation (`apply_separation`)**:
  - Для пар юнитов с расстоянием `dist < (size_a + size_b)/2 + SEPARATION_GAP` применяется симметричное отталкивание, ограниченное `SEPARATION_STRENGTH * dt`.
  - Если `dist == 0`, направление берётся из `game.rng` (детерминированно).
  - Чтобы стоящие у цели юниты не «дрожали» бесконечно, при `distance(pos, target) <= ARRIVAL_EPSILON` (или если отряд прибыл и застрял у занятой точки) юнит переходит в покой.
- Очистка памяти: `delete_game` освобождает также `game.commands` и `game.command_unit_ids`.

### Обязательные unit-тесты
- `test_fixed_timestep_accumulator_clamps_and_steps` — проверка шагания по `FIXED_DT` и защиты от спайка `dt`.
- `test_command_queue_executes_move_and_stop` — команды `Move` и `Stop` корректно применяются и очищают буферы.
- `test_command_enforces_team_isolation` — команда с `team = .Player` игнорирует юнитов `.AI` (и наоборот).
- `test_move_cluster_is_deterministic_for_same_seed` — одинаковый `seed` даёт побитово одинаковые цели.
- `test_runtime_separation_pushes_overlapping_units_apart` — наложенные юниты разводятся за несколько тиков без `NaN`.

### Критерии ревью (DoD)
- [x] В симуляции нет вызовов глобального `rand.float32()` без генератора `game.rng`.
- [x] Ввод `RMB` больше не вызывает `move_selected_shapes` напрямую, а ставит `Command{.Move}`.
- [x] Реализовано расталкивание юнитов в движении и покое (`apply_separation`), добавлены все 5 обязательных unit-тестов (`odin check .` проходит без ошибок).
- [x] Ручная проверка в `odin run .` и прогон `odin test .` после починки системной линковки `libraylib.so.600`.

---

## Этап 2 — Боевая система, роли юнитов, снаряды и смерть

### Техническая цель
Сделать полноценный бой между командами: здоровье, урон, дистанция, кулдауны, ближний и дальний бой, `Attack-Move`, `Attack-Target`, `Stop`, автоагро и корректное удаление погибших.

### Файлы
- Создаётся: `combat.odin`
- Изменяются: `types.odin`, `commands.odin`, `world.odin`, `render.odin`, `main.odin`, `main_test.odin`

### Структуры данных и контракты

Расширение `Shape_Definition`:
```odin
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
	projectile_speed: f32, // 0 => ближний бой (мгновенный удар)
	default_team:     Team,
	spawn_key:        rl.KeyboardKey,
}
```

Стартовые параметры ролей (балансировочные константы):

| Тип | Роль | Size | Speed | HP | Damage | Range | Aggro | CD (s) | Proj Speed |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `.Square` | Ближний боец / быстрый | 20 | 200 | 100 | 15 | 28 | 140 | 0.8 | 0 (melee) |
| `.Triangle` | Стрелок (дальний бой) | 25 | 150 | 60 | 12 | 160 | 190 | 1.0 | 420 |
| `.Circle` | Тяжёлый боец / танк | 20 | 120 | 150 | 18 | 28 | 140 | 1.1 | 0 (melee) |

Расширение `Shape` и новые типы:
```odin
Unit_Order :: enum u8 {
	Idle,
	Move,          // идёт к точке, игнорирует врагов
	Attack_Move,   // идёт к точке, но останавливается для боя при враге в aggro_range
	Attack_Target, // преследует и атакует target_id
}

// Новые поля в Shape:
hp:           f32,
attack_timer: f32,
order:        Unit_Order,
order_target: rl.Vector2, // целевая точка для Attack_Move (чтобы продолжить путь после убийства)
target_id:    u32,        // 0 = нет цели; СТРОГО ID, никогда не индекс!
hit_flash:    f32,

Projectile :: struct {
	team:            Team,
	pos:             rl.Vector2,
	target_id:       u32,
	last_target_pos: rl.Vector2,
	speed:           f32,
	damage:          f32,
	alive:           bool,
}
```

Новые `Command_Kind`: `Attack_Move`, `Attack_Target`.
Новое состояние ввода в `Game`: `attack_move_targeting: bool` (включается по `A`, сбрасывается после `LMB`, `RMB` или `ESC`).

### Алгоритм боевого тика (внутри `step_simulation`)
1. `process_commands(game)`
2. `update_combat_targets(game)`:
   - Если `target_id != 0`, проверяем существование цели (жива и враждебна); если нет — сбрасываем `target_id = 0`.
   - `Move`: не ищет врагов, идёт к `target`.
   - `Idle` и `Attack_Move`: если нет `target_id`, ищет ближайшего врага в `aggro_range`.
   - `Attack_Move`: если враг найден — сближается до `attack_range` и атакует; если врагов в радиусе нет — продолжает идти к `order_target`.
   - `Attack_Target`: преследует `target_id` до `attack_range`; после смерти цели переходит в `Idle`.
3. `advance_shapes(game, dt)` + `apply_separation(game, dt)`
4. `update_attacks(game, dt)`:
   - Уменьшает `attack_timer = max(0, attack_timer - dt)` и `hit_flash = max(0, hit_flash - dt)`.
   - Если есть валидная цель в `attack_range` (расстояние между краями или центрами: `dist <= attack_range + (size_a + size_b)/2`) и `attack_timer <= 0`:
     - ставит `attack_timer = def.attack_cooldown`;
     - если `projectile_speed == 0` -> сразу `apply_damage(target, def.attack_damage)`;
     - иначе создаёт `Projectile`.
5. `advance_projectiles(game, dt)`:
   - Обновляет `last_target_pos`, если `target_id` ещё жив; движется со скоростью `speed * dt`; при достижении наносит урон и помечает `alive = false`. Компактификация массива `projectiles`.
6. `remove_dead_shapes(game)`:
   - Удаляет все фигуры с `hp <= 0` (независимо от команды!) через единую компактификацию с сохранением порядка, сбросом `game.has_last_click = false` и вызовом `remove_ids_from_control_groups`.

### Управление и рендер
- **ПКМ по врагу** (`enemy_at(game, mouse)`): ставит `Attack_Target`.
- **ПКМ по земле**: ставит `Move`.
- **`A` + ЛКМ**: ставит `Attack_Move` (по земле или `Attack_Target` при клике по врагу).
- **`S`** (в игровом режиме — см. Этап 3): ставит `Stop`.
- **Рендер**: полоски HP над ранеными юнитами (и над выделенными), снаряды (маленькие круги цвета команды), белая вспышка на `0.08s` при получении урона.

### Обязательные unit-тесты
- `test_melee_unit_damages_and_kills_enemy` — ближний бой с учётом кулдауна.
- `test_ranged_unit_fires_projectile_and_deals_damage` — полёт и попадание снаряда.
- `test_move_order_ignores_enemies_while_attack_move_engages` — ключевая разница `Move` vs `Attack_Move`.
- `test_attack_move_resumes_to_destination_after_enemy_dies` — продолжение движения к `order_target`.
- `test_dead_unit_removed_from_shapes_and_control_groups` — инвариант компактификации, `has_last_click = false` и очистки групп.
- `test_projectile_cleanup_when_target_dies_mid_flight` — снаряд не падает и не бьёт «чужой» индекс после смерти цели.

### Критерии ревью (DoD)
- [x] Все ссылки на цели работают исключительно по `Shape.id`, не по индексу.
- [x] Ни один снаряд/юнит не держит висячих ссылок после смерти и компактификации `game.shapes`.
- [x] `Square`, `Triangle`, `Circle` заметно отличаются в бою.
- [x] Все тесты зелёные (`odin test .` — 42 теста).

---

## Этап 3 — Первый играбельный билд: «Тактическая схватка» (Playable Milestone #1)

### Техническая цель
Превратить набор механик в законченную, перезапускаемую игру с ИИ-противником, разделением игрового и песочного режимов и визуальным фидбеком приказов.

### Файлы
- Создаются: `ai.odin`, `match.odin`
- Изменяются: `types.odin`, `main.odin`, `render.odin`, `main_test.odin`

### Структуры данных и контракты

```odin
Game_Mode :: enum u8 {
	Match,
	Sandbox,
}

Match_State :: enum u8 {
	Playing,
	Victory,
	Defeat,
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
```

Новые поля в `Game`:
```odin
mode:             Game_Mode,   // по умолчанию .Match
match_state:      Match_State,
ai_think_timer:   f32,
click_markers:    [dynamic]Click_Marker,
```

### Поведение и решения
- **Режимы (`F1`)**:
  - `.Match`: спавн по `S/C/T` отключён (освобождает `S` под `Stop`!); действует условие победы/поражения; ИИ активен.
  - `.Sandbox`: работают горячие клавиши отладочного спавна (`F2` = Square/Player, `F3` = Circle/AI, `F4` = Triangle/Player — без конфликтов с `A`/`S`), победа/поражение не завершают сессию.
- **Стартовый сценарий (`reset_match(game)`)**:
  - Очищает `shapes`, `projectiles`, `commands`, `command_unit_ids`, `groups`, `click_markers`, сбрасывает `next_shape_id = 0`, `tick = 0`, `has_last_click = false`, `selecting = false`, `attack_move_targeting = false`, `match_state = .Playing`.
  - Спавнит стартовые отряды:
    - Игрок (слева): 4 `Square` + 3 `Triangle`.
    - ИИ (справа): 4 `Circle` + 2 `Triangle` (с `team = .AI` — расширить `add_shape_for_team(game, shape_type, team, pos)`!).
- **Базовый ИИ (`ai.odin`)**:
  - Работает раз в `AI_THINK_INTERVAL :: 0.25` сек.
  - Собирает ID свободных (`order == .Idle`) юнитов `.AI`; если есть живые юниты игрока — отдаёт команду `Attack_Move` к ближайшему игроку через `enqueue_command(game, .AI, ...)`.
- **Победа/поражение (`check_match_state`)**:
  - В `.Match`: нет юнитов `.AI` -> `.Victory`; нет юнитов `.Player` -> `.Defeat`.
  - При `.Victory`/`.Defeat` симуляция ставится на паузу, поверх рисуется оверлей результата и подсказка `Press R to Restart`.
- **Визуальный фидбек**:
  - Короткое сжимающееся кольцо на месте клика (`GREEN` для Move, `RED` для Attack-Move/Attack-Target).
  - Индикатор режима `Attack-Move` возле курсора (красный крестик).
  - Все координаты HUD рассчитываются от `rl.GetScreenWidth()` / `rl.GetScreenHeight()` (корректный ресайз окна).

### Обязательные unit-тесты
- `test_reset_match_clears_state_and_spawns_both_teams` — чистый рестарт без утечек ID и групп.
- `test_ai_issues_attack_move_command_only_for_ai_units` — ИИ управляет только `.AI` через `Command`.
- `test_match_state_transitions_to_victory_and_defeat` — корректное определение исхода матча.
- `test_sandbox_mode_does_not_end_match` — песочница не зависает в `Victory`/`Defeat`.

### Критерии ревью (DoD)
- [x] После `odin run .` сразу начинается живой тактический бой, который можно выиграть микроконтролем или проиграть.
- [x] `R` чисто перезапускает матч любое число раз без артефактов и утечек.
- [x] `F1` переключает в `Sandbox` для быстрой проверки механик.
- [x] `odin check .` и `odin test .` проходят полностью (46 тестов).

---

## Этап 4 — Стратегический слой: Базы, Контрольные точки и Найм (Playable Milestone #2 — v1.0)

### Техническая цель
Добавить макро-уровень стратегии: базы, захват контрольных точек, ресурс, очередь производства юнитов и ИИ, способного вести полную партию.

### Файлы
- Создаётся: `strategy.odin`
- Изменяются: `types.odin`, `commands.odin`, `combat.odin`, `ai.odin`, `match.odin`, `render.odin`, `main.odin`, `main_test.odin`

### Структуры данных и контракты

```odin
BASE_SIZE           :: f32(64)
BASE_MAX_HP         :: f32(800)
MAX_BUILD_QUEUE     :: 5
CONTROL_POINT_RADIUS :: f32(55)
CAPTURE_RATE        :: f32(0.25) // 4 секунды до полного захвата от нейтрала
BASE_INCOME_PER_SEC :: f32(4.0)
POINT_INCOME_PER_SEC :: f32(6.0)
STARTING_RESOURCES  :: f32(120.0)

Target_Kind :: enum u8 {
	None,
	Unit,
	Base,
}

Target_Ref :: struct {
	kind: Target_Kind,
	id:   u32,  // для .Unit
	team: Team, // для .Base
}

Base :: struct {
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

Control_Owner :: enum u8 {
	Neutral,
	Player,
	AI,
}

Control_Point :: struct {
	pos:      rl.Vector2,
	radius:   f32,
	owner:    Control_Owner,
	progress: f32, // [-1.0 .. +1.0]: -1 = AI, 0 = Neutral, +1 = Player
}
```

Дополнительные поля в `SHAPE_DEFINITIONS`:
- `cost: int`, `build_time: f32` (ориентир: `Square`: 50 / 2.5s, `Triangle`: 70 / 3.5s, `Circle`: 80 / 4.0s).

Дополнительные поля в `Game`:
```odin
bases:          [Team]Base,
resources:      [Team]f32,
control_points: [dynamic]Control_Point,
```

Новые `Command_Kind`: `Train_Unit` (`shape_type` в команде), `Set_Rally` (`target` в команде).

### Механики и алгоритмы
- **Контрольные точки (3 штуки на карте)**:
  - Расположены симметрично (центр + верх/низ).
  - Каждый тик считаем живых юнитов `.Player` и `.AI` в радиусе `radius`:
    - если внутри юниты обеих команд — прогресс заморожен (contested);
    - если только `.Player` — `progress = min(1, progress + CAPTURE_RATE * dt)`, при `progress >= 1` -> `owner = .Player`;
    - если только `.AI` — `progress = max(-1, progress - CAPTURE_RATE * dt)`, при `progress <= -1` -> `owner = .AI`;
    - при переходе через `0` владелец сбрасывается в `.Neutral`.
- **Экономика**:
  - Каждый тик `resources[team] += (BASE_INCOME_PER_SEC + owned_points * POINT_INCOME_PER_SEC) * dt`.
- **База и найм**:
  - ЛКМ по своей базе (или хоткей `B`) выделяет базу (снимая выделение юнитов).
  - При выделенной базе: `Q` — нанять `Square`, `W` — нанять `Triangle`, `E` — нанять `Circle` (отправляет `Train_Unit`); `ПКМ` — `Set_Rally`.
  - При завершении `build_timer`: ищем свободную точку по кольцу вокруг базы (`find_spawn_pos_around_base`), создаём юнита и автоматически выдаём `Attack_Move` к `rally_point`.
- **Бой против базы**:
  - Расширяем прицеливание и снаряды на `Target_Ref` (юнит или вражеская база).
  - Условие победы в `.Match`: `bases[.AI].hp <= 0` -> `.Victory`, `bases[.Player].hp <= 0` -> `.Defeat`.
- **ИИ-стратег (`ai.odin`)**:
  - Макро: если очередь базы `< 2` и хватает ресурсов, ставит в очередь `Square` / `Triangle` / `Circle` по простому весовому циклу.
  - Тактика: свободные отряды отправляет на ближайшую не-AI контрольную точку; при накоплении ударной группы (`>= 6` юнитов или контроль >= 2 точек) отправляет волну `Attack_Move` к базе игрока.
- **HUD**:
  - Верхняя панель: ресурсы игрока + прирост (`+X/s`), счётчик контролируемых точек (`Player : AI`), HP баз.
  - При выделенной базе: мини-панель очереди найма с прогрессом и подсказкой хоткеев `Q/W/E`.

### Обязательные unit-тесты
- `test_control_point_capture_and_contested_freeze` — захват, перезахват, заморозка при споре.
- `test_economy_income_scales_with_owned_points` — начисление ресурсов по тикам.
- `test_train_unit_deducts_cost_queues_and_spawns_to_rally` — найм, очередь, спавн и движение к rally point.
- `test_train_unit_rejected_when_insufficient_resources_or_queue_full` — граничные условия найма.
- `test_destroying_enemy_base_triggers_victory` — атака базы и условие победы.
- `test_strategic_ai_trains_units_and_targets_points` — макро + тактика ИИ.

### Критерии ревью (DoD)
- [x] Можно сыграть полную партию 2–5 минут с захватом точек, заказом армии, контратаками и сносом базы.
- [x] База корректно спавнит юнитов даже если вокруг неё тесно (не теряет юнитов и не зависает).
- [x] `delete_game` и `reset_match` полностью очищают `bases[t].queue` и `control_points`.
- [x] Все тесты зелёные (`odin test .` — 52 теста на момент завершения этапа).

---

## Этап 5 — Тайловая карта, Препятствия, A\* и Spatial Grid (100–200 юнитов)

### Техническая цель
Добавить тактические препятствия и узкие проходы, научить юнитов находить путь по A\* и убрать `O(n²)` из горячего пути симуляции с помощью `Spatial_Grid`.

### Файлы
- Создаются: `map.odin`, `pathfinding.odin`, `spatial.odin`
- Изменяются: `types.odin`, `world.odin`, `combat.odin`, `render.odin`, `match.odin`, `main_test.odin`

### Структуры данных и контракты

```odin
TILE_SIZE :: f32(32) // 1280x720 => 40 x 22 тайла
CELL_SIZE :: f32(48) // размер ячейки Spatial_Grid

Tile_Map :: struct {
	width:   int,
	height:  int,
	blocked: []bool, // длина width * height
}

Pathfinder :: struct {
	// Переиспользуемые буферы без аллокаций на каждый запрос A*:
	g_score:       []f32,
	came_from:     []i32,
	visited_stamp: []u32,
	closed_stamp:  []u32,
	current_stamp: u32,
	open_heap:     [dynamic]Path_Node,
}

Spatial_Grid :: struct {
	width:   int,
	height:  int,
	offsets: []int,         // prefix sums (width * height + 1)
	counts:  []int,
	entries: [dynamic]int,  // индексы в game.shapes
}
```

### Технические решения
- **Тайловая карта (`map.odin`)**:
  - Симметричный набор препятствий (стены/блоки), образующих 2–3 коридора вокруг контрольных точек.
  - Базы и контрольные точки гарантированно находятся на проходимых тайлах.
  - Запрет спавна в непроходимом тайле + выталкивание юнитов из непроходимых тайлов в конце `apply_separation`.
- **A\* (`pathfinding.odin`)**:
  - 8 направлений (стоимость `1.0` ортогонально, `SQRT_TWO` по диагонали), эвристика Octile distance.
  - **Запрет corner-cutting**: диагональный шаг `(x+dx, y+dy)` разрешён только если свободны оба соседа `(x+dx, y)` и `(x, y+dy)`.
  - Штампы `visited_stamp` / `closed_stamp` с инкрементом `current_stamp` вместо `mem.zero` на каждом запросе.
  - Упрощение пути (пропуск лишних промежуточных точек по прямой видимости тайлов) и следование юнита по `waypoints`.
  - Если целевой тайл заблокирован — автоматический поиск ближайшего проходимого тайла (BFS/спираль), чтобы клик в стену всё равно вёл юнитов к её краю.
- **Spatial Grid (`spatial.odin`)**:
  - Перестраивается 1 раз в начале тика в `O(n)` через подсчёт + prefix sums (0 heap-аллокаций после прогрева).
  - Подключается в `apply_separation`, `update_combat_targets` (поиск врага в `aggro_range`), `overlaps_any_shape`.
  - Простая диагностика в HUD (в debug/sandbox): время тика симуляции в `ms` и FPS.

### Обязательные unit-тесты
- `test_astar_finds_path_around_wall` — обход стены.
- `test_astar_prevents_diagonal_corner_cutting` — юнит не пролезает по диагонали между двумя стенами.
- `test_astar_handles_unreachable_and_blocked_goal` — корректное поведение без зависаний.
- `test_spatial_grid_matches_bruteforce_neighbors` — проверка полной эквивалентности выборки соседей.
- `test_separation_keeps_units_outside_blocked_tiles` — расталкивание не вдавливает юнитов в стены.
- `test_200_units_simulation_step_stability` — прогон 200 юнитов на 120 тиков без `NaN`, вылетов и с проверкой адекватного времени.

### Критерии ревью (DoD)
- [x] Юниты уверенно обходят препятствия, проходят через узкие проходы и не застревают в углах.
- [x] В горячем пути симуляции нет `O(n²)` циклов и нет per-unit heap-аллокаций.
- [x] 150–200 юнитов на карте с препятствиями держат стабильные 60 FPS (средний тик симуляции ~0.14 ms в `-o:speed` и ~0.7 ms в debug — с огромным запасом к целевым `< 4 ms`; 59/59 тестов без утечек).

---

## Этап 6 — Пост-v1.0 (Бэклог дальнейшего развития)

Планируется отдельными мини-спеками после достижения v1.0:
- [x] **Меню, 3 уровня и настройки** (`levels.odin`, `menu.odin`): Главное меню, меню паузы (`ESC`), экран выбора уровня с мини-превью 3 тактических карт (`Three-Lane Arena`, `Twin Bridges`, `Crossroads Fortress`), экран настроек (сложность ИИ, скорость игры, стартовая энергия, режим HP-баров, палитра команд, тактическая сетка, Perf HUD) и кнопки действий на оверлее победы/поражения (`Next Level` / `Restart` / `Main Menu`).
- [x] **Лёгкий визуальный апгрейд (дамми-объекты)** (`visuals.odin`): процедурные тактические дамми-юниты (`Striker` бот, `Tank` дредноут, `Ranger` дрон) с направлением `facing`, тенями, отдачей/вспышкой атаки (`attack_flash`), трассерами снарядов, тактическими кольцами выделения, стилизованной базой-цитаделью с вращающимся кольцом производства, контрольными точками-маяками с радиальной дугой захвата, объёмными 2.5D-стенами и переключателем `Unit Visuals` (`Tactical Units` / `Classic Shapes`) в настройках.
- [x] **Камера, миникарта и широкие карты** (`camera.odin`, `levels.odin`): расширены все 3 карты до `72 × 34` тайлов (`2304 × 1088` px, базы разнесены на `~1950–2150 px`), добавлена RTS-камера `rl.Camera2D` (панорамирование стрелками и средней кнопкой мыши, зум колёсиком, `Space`/`Home` к базе, двойное нажатие `1`–`9` к группе/HQ) и кликабельная миникарта в левом нижнем углу (ЛКМ — перемещение камеры, ПКМ / `A`+ЛКМ — приказы по миникарте).
- [x] **Оборонительные башни (турели)** (`strategy.odin`, `visuals.odin`, `render.odin`): постройка башен (`T` или кнопка `[T] Tower` в панели HQ, стоимость `100`, лимит `6` на команду) строго на своей половине карты (вертикальная граница на Arena / Twin Bridges, диагональная на Crossroads) с визуализацией линии раздела и радиуса огня (`240 px`), авто-стрельбой по ближайшему врагу в радиусе (`Spatial_Grid`), атакой юнитов по башням (`Attack_Tower` + автоагро) и защитным строительством ИИ.
- [ ] **Туман войны (Fog of War)**: отдельная сетка видимости (`Unexplored`, `Explored`, `Visible`) по радиусу обзора юнитов и базы.
- [ ] **Изоляция ядра симуляции**: вынести `src/sim` без импорта `vendor:raylib` (`[2]f32` вместо `rl.Vector2`), добавить запись/воспроизведение реплеев из потока `Command`.
- [ ] **Улучшения UX/RTS**: формации, Shift-очередь приказов (waypoints), double-click центрирования камеры по контрольной группе (`1-1`).

---

## Протокол ревью после каждого этапа

Перед закрытием этапа проверяем по общему чек-листу:
1. **Сборка и тесты**: `odin check .` и `odin test .` проходят без ошибок.
2. **Инварианты**:
   - команды и управление изолированы по `Team`;
   - нигде нет висячих индексов `game.shapes` (все внешние ссылки — только `Shape.id`);
   - вся динамическая память освобождается в `delete_game` и корректно сбрасывается в `reset_match`.
3. **Ручная проверка в `odin run .`**: управление, ресайз окна, рестарт `R`, отсутствие фризов.
4. **Синхронизация документации**: отмечен прогресс в `TECH_PLAN.md` и обновлена актуальная карта/инварианты в `AGENTS.md`.
