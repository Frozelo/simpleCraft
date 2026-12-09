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

process_commands :: proc(game: ^Game) {
	if len(game.commands) == 0 {
		return
	}

	indices: [dynamic]int
	defer delete(indices)

	for cmd in game.commands {
		clear(&indices)
		ids := game.command_unit_ids[cmd.unit_start : cmd.unit_start + cmd.unit_count]
		for shape, i in game.shapes {
			if shape.team != cmd.team || !id_list_contains(ids, shape.id) {
				continue
			}
			append(&indices, i)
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
				shape.is_moving = false
				shape.order = .Idle
				shape.target_id = 0
			}
		case .Attack_Move:
			issue_move_to_indices(game, indices[:], cmd.target)
			for index in indices {
				shape := &game.shapes[index]
				shape.order = .Attack_Move
				shape.order_target = shape.target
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
				shape.target_id = cmd.target_id
				shape.target = target_pos
				shape.is_moving = !in_attack_range(shape^, game.shapes[target_idx])
			}
		}
	}

	clear(&game.commands)
	clear(&game.command_unit_ids)
}
