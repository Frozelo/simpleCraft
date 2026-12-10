package game

import rl "vendor:raylib"

enqueue_command :: proc(
	game: ^Game,
	team: Team,
	kind: Command_Kind,
	unit_ids: []u32,
	target: rl.Vector2 = {},
	target_id: u32 = 0,
) {
	if len(unit_ids) == 0 {
		return
	}

	start := len(game.command_unit_ids)
	append(&game.command_unit_ids, ..unit_ids)
	append(
		&game.commands,
		Command {
			team = team,
			kind = kind,
			unit_start = start,
			unit_count = len(unit_ids),
			target = target,
			target_id = target_id,
		},
	)
}

enqueue_selected_command :: proc(
	game: ^Game,
	kind: Command_Kind,
	target: rl.Vector2 = {},
	target_id: u32 = 0,
) {
	start := len(game.command_unit_ids)
	for shape in game.shapes {
		if shape.team != .Player || !shape.selected {
			continue
		}
		append(&game.command_unit_ids, shape.id)
	}
	count := len(game.command_unit_ids) - start
	if count == 0 {
		return
	}

	append(
		&game.commands,
		Command {
			team = .Player,
			kind = kind,
			unit_start = start,
			unit_count = count,
			target = target,
			target_id = target_id,
		},
	)
}

enqueue_base_command :: proc(
	game: ^Game,
	team: Team,
	kind: Command_Kind,
	shape_type: Shape_Type = .Square,
	target: rl.Vector2 = {},
) {
	append(
		&game.commands,
		Command {
			team = team,
			kind = kind,
			shape_type = shape_type,
			target = target,
		},
	)
}

process_commands :: proc(game: ^Game) {
	if len(game.commands) == 0 {
		return
	}

	indices: [dynamic]int
	defer delete(indices)

	for cmd in game.commands {
		if cmd.kind == .Train_Unit {
			queue_unit_training(game, cmd.team, cmd.shape_type)
			continue
		}
		if cmd.kind == .Set_Rally {
			if base_is_alive(game.bases[cmd.team]) {
				game.bases[cmd.team].rally_point = cmd.target
			}
			continue
		}
		if cmd.kind == .Build_Tower {
			build_tower(game, cmd.team, cmd.target)
			continue
		}

		clear(&indices)
		ids := game.command_unit_ids[cmd.unit_start : cmd.unit_start + cmd.unit_count]
		for id in ids {
			idx, ok := find_shape_index_by_id(game, id, include_dead = true)
			if !ok || game.shapes[idx].team != cmd.team {
				continue
			}
			append(&indices, idx)
		}
		if len(indices) == 0 {
			continue
		}

		switch cmd.kind {
		case .Move:
			issue_move_to_indices(game, indices[:], cmd.target)
		case .Stop:
			for index in indices {
				shape := &game.shapes[index]
				shape.target = shape.pos
				shape.path_len = 0
				shape.path_index = 0
				shape.is_moving = false
				shape.order = .Idle
				shape.target_kind = .None
				shape.target_id = 0
			}
		case .Attack_Move:
			issue_move_to_indices(game, indices[:], cmd.target)
			for index in indices {
				shape := &game.shapes[index]
				shape.order = .Attack_Move
				shape.target_kind = .None
				shape.target_id = 0
			}
		case .Attack_Target:
			target_idx, ok := find_shape_index_by_id(game, cmd.target_id)
			if !ok || game.shapes[target_idx].team == cmd.team {
				continue
			}
			target_pos := game.shapes[target_idx].pos
			for index in indices {
				shape := &game.shapes[index]
				shape.order = .Attack_Target
				shape.target_kind = .Unit
				shape.target_id = cmd.target_id
				shape.target = target_pos
				shape.path_len = 0
				shape.path_index = 0
				shape.repath_timer = 0
				shape.is_moving = !in_attack_range(shape^, game.shapes[target_idx])
			}
		case .Attack_Base:
			target_base := game.bases[enemy_team(cmd.team)]
			if !base_is_alive(target_base) {
				continue
			}
			for index in indices {
				shape := &game.shapes[index]
				shape.order = .Attack_Target
				shape.target_kind = .Base
				shape.target_id = 0
				shape.target = target_base.pos
				shape.path_len = 0
				shape.path_index = 0
				shape.repath_timer = 0
				shape.is_moving = !in_attack_range_of_base(shape^, target_base)
			}
		case .Attack_Tower:
			tower_idx, ok := find_tower_index_by_id(game, cmd.target_id)
			if !ok || game.towers[tower_idx].team == cmd.team {
				continue
			}
			target_tower := game.towers[tower_idx]
			for index in indices {
				shape := &game.shapes[index]
				shape.order = .Attack_Target
				shape.target_kind = .Tower
				shape.target_id = cmd.target_id
				shape.target = target_tower.pos
				shape.path_len = 0
				shape.path_index = 0
				shape.repath_timer = 0
				shape.is_moving = !in_attack_range_of_tower(shape^, target_tower)
			}
		case .Train_Unit, .Set_Rally, .Build_Tower:
		}
	}

	clear(&game.commands)
	clear(&game.command_unit_ids)
}
