package game

import "core:math"
import rl "vendor:raylib"

unit_display_name :: proc(game: ^Game, shape_type: Shape_Type, plural: bool = false) -> string {
	if effective_settings(game).visual_style == .Classic {
		if plural {
			return SHAPE_DEFINITIONS[shape_type].name
		}
		switch shape_type {
		case .Square:
			return "Square"
		case .Circle:
			return "Circle"
		case .Triangle:
			return "Triangle"
		}
	}

	switch shape_type {
	case .Square:
		return "Strikers" if plural else "Striker"
	case .Circle:
		return "Tanks" if plural else "Tank"
	case .Triangle:
		return "Rangers" if plural else "Ranger"
	}
	return SHAPE_DEFINITIONS[shape_type].name
}

local_to_world :: proc(origin: rl.Vector2, angle: f32, fwd, side: f32) -> rl.Vector2 {
	c := math.cos(angle)
	s := math.sin(angle)
	return {
		origin.x + fwd * c - side * s,
		origin.y + fwd * s + side * c,
	}
}

color_scale :: proc(c: rl.Color, factor: f32) -> rl.Color {
	return rl.Color {
		u8(clamp(f32(c.r) * factor, 0, 255)),
		u8(clamp(f32(c.g) * factor, 0, 255)),
		u8(clamp(f32(c.b) * factor, 0, 255)),
		c.a,
	}
}

draw_tri_ccw :: proc(a, b, c: rl.Vector2, color: rl.Color) {
	// In raylib screen space (Y-down), counter-clockwise winding has negative 2D cross product.
	area := (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
	if area > 0 {
		rl.DrawTriangle(a, c, b, color)
	} else {
		rl.DrawTriangle(a, b, c, color)
	}
}

draw_rot_rect :: proc(center: rl.Vector2, w, h, angle_rad: f32, color: rl.Color) {
	rec := rl.Rectangle{center.x, center.y, w, h}
	rl.DrawRectanglePro(rec, {w * 0.5, h * 0.5}, angle_rad * (180.0 / math.PI), color)
}

draw_tactical_selection_ring :: proc(shape: Shape, color: rl.Color) {
	def := SHAPE_DEFINITIONS[shape.shape_type]
	r := def.size * 0.68
	rl.DrawCircleV(shape.pos, r, rl.Fade(color, 0.14))
	rl.DrawRing(shape.pos, r - 1.5, r + 0.5, 0, 360, 24, rl.Fade(color, 0.9))

	// Subtle directional ticks at 45-degree corners.
	for i in 0 ..< 4 {
		a := math.PI * 0.25 + f32(i) * (math.PI * 0.5)
		p0 := local_to_world(shape.pos, a, r - 1.5, 0)
		p1 := local_to_world(shape.pos, a, r + 3.0, 0)
		rl.DrawLineEx(p0, p1, 1.5, color)
	}
}

draw_tactical_unit :: proc(shape: Shape, base_color: rl.Color) {
	flashing := shape.hit_flash > 0
	armor := rl.WHITE if flashing else base_color
	armor_dark := rl.LIGHTGRAY if flashing else color_scale(base_color, 0.58)
	chassis := rl.Color{165, 175, 195, 255} if flashing else rl.Color{34, 38, 48, 255}
	dark_metal := rl.Color{110, 118, 132, 255} if flashing else rl.Color{20, 23, 30, 255}
	angle := shape.facing
	atk_ratio := clamp(shape.attack_flash / ATTACK_FLASH_DURATION, 0, 1)

	switch shape.shape_type {
	case .Square:
		// Striker Bot: armored melee chassis with shoulder plates, visor, and twin striker blades.
		rl.DrawEllipse(i32(shape.pos.x + 2), i32(shape.pos.y + 3), 11, 9, {0, 0, 0, 95})

		lunge := atk_ratio * 3.5
		// Twin forward striker prongs.
		left_blade_base := local_to_world(shape.pos, angle, 5, -5.5)
		left_blade_tip := local_to_world(shape.pos, angle, 12.5 + lunge, -4.0)
		right_blade_base := local_to_world(shape.pos, angle, 5, 5.5)
		right_blade_tip := local_to_world(shape.pos, angle, 12.5 + lunge, 4.0)
		blade_col := rl.WHITE if atk_ratio > 0 else rl.Color{185, 200, 220, 255}
		rl.DrawLineEx(left_blade_base, left_blade_tip, 2.2, blade_col)
		rl.DrawLineEx(right_blade_base, right_blade_tip, 2.2, blade_col)

		// Main torso chassis & shoulder armor plates.
		draw_rot_rect(shape.pos, 17, 18, angle, chassis)
		left_pad := local_to_world(shape.pos, angle, -1, -7.2)
		right_pad := local_to_world(shape.pos, angle, -1, 7.2)
		draw_rot_rect(left_pad, 11, 4.5, angle, armor)
		draw_rot_rect(right_pad, 11, 4.5, angle, armor)

		// Center chest plate + dark visor + bright optic.
		chest := local_to_world(shape.pos, angle, -1.5, 0)
		draw_rot_rect(chest, 8, 9, angle, armor_dark)
		visor := local_to_world(shape.pos, angle, 4.8, 0)
		draw_rot_rect(visor, 3.2, 9.5, angle, dark_metal)
		optic := local_to_world(shape.pos, angle, 5.4, 0)
		rl.DrawCircleV(optic, 1.8, rl.RAYWHITE if flashing else armor)

		if atk_ratio > 0 {
			slash_center := local_to_world(shape.pos, angle, 11 + lunge * 0.5, 0)
			deg := angle * (180.0 / math.PI)
			rl.DrawRing(slash_center, 4, 7.5, deg - 55, deg + 55, 10, rl.Fade(rl.WHITE, atk_ratio * 0.85))
		}

	case .Circle:
		// Heavy Tank / Dreadnought: twin armored treads, circular hull, rotating turret & heavy ram cannon.
		rl.DrawCircleV({shape.pos.x + 2, shape.pos.y + 3}, 11.5, {0, 0, 0, 100})

		// Twin armored tread pods.
		left_tread := local_to_world(shape.pos, angle, 0, -8.5)
		right_tread := local_to_world(shape.pos, angle, 0, 8.5)
		draw_rot_rect(left_tread, 17, 4.6, angle, dark_metal)
		draw_rot_rect(right_tread, 17, 4.6, angle, dark_metal)

		// Heavy armored circular hull & team ring.
		rl.DrawCircleV(shape.pos, 9.8, chassis)
		rl.DrawRing(shape.pos, 6.2, 9.6, 0, 360, 20, armor)
		rl.DrawCircleLinesV(shape.pos, 9.8, dark_metal)

		// Turret barrel / impact ram (recoils slightly on strike).
		recoil := atk_ratio * 2.5
		barrel_center := local_to_world(shape.pos, angle, 7.2 - recoil, 0)
		draw_rot_rect(barrel_center, 8.5, 4.2, angle, rl.Color{160, 172, 192, 255})
		rl.DrawCircleV(shape.pos, 5.2, armor_dark)
		rl.DrawCircleV(shape.pos, 2.6, rl.RAYWHITE if flashing else armor)

		if atk_ratio > 0 {
			muzzle := local_to_world(shape.pos, angle, 12.5, 0)
			rl.DrawCircleLinesV(muzzle, 4.0 + (1.0 - atk_ratio) * 5.0, rl.Fade(rl.GOLD, atk_ratio))
			rl.DrawCircleV(muzzle, 3.0 * atk_ratio, rl.Fade(rl.WHITE, atk_ratio))
		}

	case .Triangle:
		// Ranger Drone: hovering delta craft with thruster glow, cockpit, and rail-cannon nose barrel.
		rl.DrawEllipse(i32(shape.pos.x + 3), i32(shape.pos.y + 5), 11, 7, {0, 0, 0, 80})

		// Rear engine thruster glow.
		thruster := local_to_world(shape.pos, angle, -8.5, 0)
		rl.DrawCircleV(thruster, 3.2, rl.Fade(armor, 0.55))
		rl.DrawCircleV(thruster, 1.6, rl.RAYWHITE)

		// Rail-cannon nose barrel with firing recoil.
		recoil := atk_ratio * 2.8
		barrel_start := local_to_world(shape.pos, angle, 4 - recoil, 0)
		barrel_end := local_to_world(shape.pos, angle, 14.5 - recoil, 0)
		rl.DrawLineEx(barrel_start, barrel_end, 2.6, rl.Color{185, 198, 218, 255})

		// Swept delta wings.
		nose := local_to_world(shape.pos, angle, 12.5, 0)
		left_wing := local_to_world(shape.pos, angle, -9.5, -10.5)
		right_wing := local_to_world(shape.pos, angle, -9.5, 10.5)
		tail_notch := local_to_world(shape.pos, angle, -5.5, 0)
		draw_tri_ccw(nose, left_wing, tail_notch, armor)
		draw_tri_ccw(nose, tail_notch, right_wing, armor)

		// Inner dark fuselage spine + cockpit canopy.
		inner_nose := local_to_world(shape.pos, angle, 7.5, 0)
		inner_l := local_to_world(shape.pos, angle, -6.0, -4.2)
		inner_r := local_to_world(shape.pos, angle, -6.0, 4.2)
		draw_tri_ccw(inner_nose, inner_l, inner_r, chassis)

		canopy := local_to_world(shape.pos, angle, 1.5, 0)
		draw_rot_rect(canopy, 5.2, 3.0, angle, dark_metal)
		rl.DrawCircleV(local_to_world(shape.pos, angle, 2.5, 0), 1.3, rl.SKYBLUE)

		if atk_ratio > 0 {
			flash_pos := local_to_world(shape.pos, angle, 15.5 - recoil, 0)
			rl.DrawCircleV(flash_pos, 4.8 * atk_ratio, rl.Fade(rl.GOLD, atk_ratio * 0.85))
			rl.DrawCircleV(flash_pos, 2.4 * atk_ratio, rl.Fade(rl.WHITE, atk_ratio))
		}
	}
}

draw_tactical_unit_icon :: proc(
	center: rl.Vector2,
	shape_type: Shape_Type,
	size: f32,
	color: rl.Color,
) {
	angle := f32(-math.PI * 0.5)
	scale := size / 20.0
	chassis := rl.Color{32, 36, 46, 255}
	dark := rl.Color{18, 22, 30, 255}

	switch shape_type {
	case .Square:
		// Compact Striker Bot icon.
		draw_rot_rect(center, 15 * scale, 16 * scale, angle, chassis)
		draw_rot_rect(local_to_world(center, angle, -1 * scale, -6.5 * scale), 10 * scale, 4 * scale, angle, color)
		draw_rot_rect(local_to_world(center, angle, -1 * scale, 6.5 * scale), 10 * scale, 4 * scale, angle, color)
		draw_rot_rect(local_to_world(center, angle, 4 * scale, 0), 3 * scale, 8 * scale, angle, dark)
		rl.DrawLineEx(
			local_to_world(center, angle, 5 * scale, -4.5 * scale),
			local_to_world(center, angle, 10.5 * scale, -3.5 * scale),
			max(1.2, 1.8 * scale),
			rl.LIGHTGRAY,
		)
		rl.DrawLineEx(
			local_to_world(center, angle, 5 * scale, 4.5 * scale),
			local_to_world(center, angle, 10.5 * scale, 3.5 * scale),
			max(1.2, 1.8 * scale),
			rl.LIGHTGRAY,
		)

	case .Circle:
		// Compact Heavy Tank icon.
		draw_rot_rect(local_to_world(center, angle, 0, -7.5 * scale), 15 * scale, 4 * scale, angle, dark)
		draw_rot_rect(local_to_world(center, angle, 0, 7.5 * scale), 15 * scale, 4 * scale, angle, dark)
		rl.DrawCircleV(center, 8.2 * scale, color)
		rl.DrawCircleV(center, 4.8 * scale, chassis)
		draw_rot_rect(local_to_world(center, angle, 6.5 * scale, 0), 7.5 * scale, 3.5 * scale, angle, rl.LIGHTGRAY)
		rl.DrawCircleV(center, 2.2 * scale, color)

	case .Triangle:
		// Compact Ranger Drone icon.
		rl.DrawLineEx(
			local_to_world(center, angle, 3 * scale, 0),
			local_to_world(center, angle, 12.5 * scale, 0),
			max(1.4, 2.0 * scale),
			rl.LIGHTGRAY,
		)
		nose := local_to_world(center, angle, 10.5 * scale, 0)
		lw := local_to_world(center, angle, -8.5 * scale, -9 * scale)
		rw := local_to_world(center, angle, -8.5 * scale, 9 * scale)
		notch := local_to_world(center, angle, -4.5 * scale, 0)
		draw_tri_ccw(nose, lw, notch, color)
		draw_tri_ccw(nose, notch, rw, color)
		rl.DrawCircleV(local_to_world(center, angle, 1.5 * scale, 0), max(1.2, 2.2 * scale), dark)
	}
}

draw_tactical_base_icon :: proc(center: rl.Vector2, size: f32, color: rl.Color) {
	r := square_rect(center, size)
	rl.DrawRectangleRec(r, {28, 32, 42, 255})
	rl.DrawRectangleLinesEx(r, 1.2, color)
	p_sz := max(f32(3), size * 0.28)
	off := size * 0.5 - p_sz * 0.5
	corners := [4]rl.Vector2{{-off, -off}, {off, -off}, {-off, off}, {off, off}}
	for c in corners {
		rl.DrawRectangleRec(square_rect({center.x + c.x, center.y + c.y}, p_sz), color)
	}
	rl.DrawCircleV(center, max(f32(2), size * 0.2), color)
	rl.DrawCircleV(center, max(f32(1), size * 0.09), rl.WHITE)
}

draw_tactical_tower_icon :: proc(center: rl.Vector2, size: f32, color: rl.Color) {
	angle := f32(-math.PI * 0.5)
	scale := size / 24.0
	rl.DrawPoly(center, 8, 9.5 * scale, 22.5, {34, 38, 48, 255})
	rl.DrawPolyLinesEx(center, 8, 9.5 * scale, 22.5, max(1.2, 1.5 * scale), color)
	// Twin turret barrels pointing up.
	rl.DrawLineEx(
		local_to_world(center, angle, 2 * scale, -2.5 * scale),
		local_to_world(center, angle, 12 * scale, -2.5 * scale),
		max(1.3, 2.0 * scale),
		rl.LIGHTGRAY,
	)
	rl.DrawLineEx(
		local_to_world(center, angle, 2 * scale, 2.5 * scale),
		local_to_world(center, angle, 12 * scale, 2.5 * scale),
		max(1.3, 2.0 * scale),
		rl.LIGHTGRAY,
	)
	rl.DrawCircleV(center, 5.2 * scale, color_scale(color, 0.7))
	rl.DrawCircleV(center, 2.6 * scale, color)
}

draw_tactical_tower :: proc(tower: Tower, team_col: rl.Color, hovered: bool) {
	flashing := tower.hit_flash > 0
	accent := rl.WHITE if flashing else team_col
	accent_dark := rl.LIGHTGRAY if flashing else color_scale(team_col, 0.55)
	chassis := rl.Color{160, 170, 188, 255} if flashing else rl.Color{32, 36, 46, 255}
	dark_metal := rl.Color{96, 104, 120, 255} if flashing else rl.Color{20, 23, 30, 255}
	atk_ratio := clamp(tower.attack_flash / ATTACK_FLASH_DURATION, 0, 1)

	if hovered {
		rl.DrawCircleV(tower.pos, TOWER_ATTACK_RANGE, rl.Fade(team_col, 0.05))
		rl.DrawCircleLinesV(tower.pos, TOWER_ATTACK_RANGE, rl.Fade(team_col, 0.45))
	}

	// Ground drop shadow.
	rl.DrawCircleV({tower.pos.x + 3, tower.pos.y + 4}, TOWER_SIZE * 0.54, {0, 0, 0, 105})

	// Four armored stabilizer legs at diagonal corners.
	for i in 0 ..< 4 {
		a := math.PI * 0.25 + f32(i) * (math.PI * 0.5)
		foot := local_to_world(tower.pos, a, TOWER_SIZE * 0.42, 0)
		draw_rot_rect(foot, 8, 6, a, accent_dark)
		rl.DrawCircleV(foot, 1.8, accent)
	}

	// Octagonal fortified turret base.
	rl.DrawPoly(tower.pos, 8, TOWER_SIZE * 0.46, 22.5, chassis)
	rl.DrawPolyLinesEx(tower.pos, 8, TOWER_SIZE * 0.46, 22.5, 2.0, accent)
	rl.DrawCircleV(tower.pos, TOWER_SIZE * 0.30, dark_metal)

	// Rotating twin rail-cannon barrels + turret dome.
	recoil := atk_ratio * 3.0
	angle := tower.facing
	for side in ([2]f32{-3.8, 3.8}) {
		b0 := local_to_world(tower.pos, angle, 4 - recoil, side)
		b1 := local_to_world(tower.pos, angle, 19.5 - recoil, side)
		rl.DrawLineEx(b0, b1, 3.0, rl.Color{178, 192, 214, 255})
		rl.DrawLineEx(b0, b1, 1.2, rl.WHITE if atk_ratio > 0 else rl.Color{215, 225, 240, 255})
	}

	rl.DrawCircleV(tower.pos, 8.8, accent_dark)
	rl.DrawCircleLinesV(tower.pos, 8.8, accent)
	rl.DrawCircleV(tower.pos, 4.2, accent)
	rl.DrawCircleV(tower.pos, 1.8, rl.WHITE)

	if atk_ratio > 0 {
		for side in ([2]f32{-3.8, 3.8}) {
			muzzle := local_to_world(tower.pos, angle, 21.0 - recoil, side)
			rl.DrawCircleV(muzzle, 4.5 * atk_ratio, rl.Fade(rl.GOLD, atk_ratio * 0.85))
			rl.DrawCircleV(muzzle, 2.2 * atk_ratio, rl.Fade(rl.WHITE, atk_ratio))
		}
	}

	// HP bar (shown when damaged or hovered).
	if tower.hp < tower.max_hp || hovered {
		ratio := clamp(tower.hp / tower.max_hp, 0, 1)
		bar_w := TOWER_SIZE + 8
		bar_h: f32 = 5
		bar_x := tower.pos.x - bar_w * 0.5
		bar_y := tower.pos.y - TOWER_SIZE * 0.5 - 11
		rl.DrawRectangleRec({bar_x - 1, bar_y - 1, bar_w + 2, bar_h + 2}, {16, 18, 24, 230})
		rl.DrawRectangleRec({bar_x, bar_y, bar_w * ratio, bar_h}, hp_status_color(ratio))
	}
}

draw_tactical_wall_tile :: proc(tx, ty: int) {
	r := tile_rect(tx, ty)
	// Ground drop shadow.
	rl.DrawRectangleRec({r.x + 3, r.y + 4, r.width, r.height}, {0, 0, 0, 95})
	// Main bunker block.
	rl.DrawRectangleRec(r, {48, 55, 68, 255})
	// Bevel highlights (top & left) and shadow (bottom & right).
	rl.DrawRectangleRec({r.x, r.y, r.width, 2}, {82, 94, 116, 255})
	rl.DrawRectangleRec({r.x, r.y, 2, r.height}, {72, 82, 102, 255})
	rl.DrawRectangleRec({r.x, r.y + r.height - 2, r.width, 2}, {26, 30, 38, 255})
	rl.DrawRectangleRec({r.x + r.width - 2, r.y, 2, r.height}, {28, 32, 42, 255})
	// Recessed center armor plate.
	inner := rl.Rectangle{r.x + 6, r.y + 6, r.width - 12, r.height - 12}
	rl.DrawRectangleRec(inner, {38, 44, 56, 255})
	rl.DrawRectangleLinesEx(inner, 1, {60, 68, 84, 200})
}

draw_tactical_control_point :: proc(
	cp: Control_Point,
	player_col, ai_col: rl.Color,
	sim_time: f32,
) {
	owner_color := rl.GRAY
	switch cp.owner {
	case .Player:
		owner_color = player_col
	case .AI:
		owner_color = ai_col
	case .Neutral:
		owner_color = rl.Color{135, 145, 165, 255}
	}

	// Capture zone ground tint + ticked tactical perimeter.
	rl.DrawCircleV(cp.pos, cp.radius, rl.Fade(owner_color, 0.09))
	rl.DrawCircleLinesV(cp.pos, cp.radius, rl.Fade(owner_color, 0.45))
	for i in 0 ..< 16 {
		a := f32(i) * (math.TAU / 16.0)
		p0 := local_to_world(cp.pos, a, cp.radius - 4, 0)
		p1 := local_to_world(cp.pos, a, cp.radius + 1, 0)
		rl.DrawLineEx(p0, p1, 1.5, rl.Fade(owner_color, 0.7))
	}

	// Radial capture progress arc sweeping clockwise from top (-90 deg).
	if cp.progress != 0 {
		prog_color := player_col if cp.progress > 0 else ai_col
		sweep := clamp(abs(cp.progress), 0, 1) * 360.0
		rl.DrawRing(cp.pos, cp.radius - 4.5, cp.radius - 1.0, -90, -90 + sweep, 36, rl.Fade(prog_color, 0.9))
	}

	// Central dummy beacon/pylon.
	rl.DrawCircleV({cp.pos.x + 2, cp.pos.y + 3}, 12, {0, 0, 0, 90})
	rl.DrawPoly(cp.pos, 8, 12, 22.5, {34, 38, 48, 255})
	rl.DrawPolyLinesEx(cp.pos, 8, 12, 22.5, 1.5, rl.Fade(owner_color, 0.85))

	pulse := 0.75 + 0.25 * math.sin(sim_time * 3.5)
	rl.DrawCircleV(cp.pos, 5.5, rl.Fade(owner_color, 0.35 * pulse))
	rl.DrawCircleV(cp.pos, 3.6, owner_color)
	rl.DrawCircleV(cp.pos, 1.5, rl.WHITE)
}

draw_tactical_base :: proc(base: Base, team_col: rl.Color, sim_time: f32) {
	rect := base_rect(base)
	flashing := base.hit_flash > 0
	accent := rl.WHITE if flashing else team_col
	accent_dark := rl.LIGHTGRAY if flashing else color_scale(team_col, 0.5)

	// Ground drop shadow.
	rl.DrawRectangleRec({rect.x + 4, rect.y + 5, rect.width, rect.height}, {0, 0, 0, 110})

	// Citadel foundation hull.
	rl.DrawRectangleRec(rect, {28, 32, 42, 255})
	rl.DrawRectangleLinesEx(rect, 2.5, accent)

	// Inner recessed deck.
	deck := square_rect(base.pos, BASE_SIZE - 14)
	rl.DrawRectangleRec(deck, {20, 24, 32, 255})
	rl.DrawRectangleLinesEx(deck, 1, rl.Fade(accent, 0.45))

	// Four corner armor pylons/bastions.
	half := BASE_SIZE * 0.5 - 7
	pylon_offsets := [4]rl.Vector2{{-half, -half}, {half, -half}, {-half, half}, {half, half}}
	for off in pylon_offsets {
		p := rl.Vector2{base.pos.x + off.x, base.pos.y + off.y}
		rl.DrawRectangleRec(square_rect(p, 14), accent_dark)
		rl.DrawRectangleLinesEx(square_rect(p, 14), 1.5, accent)
		rl.DrawCircleV(p, 2.2, accent)
	}

	// Central energy core (pulses & spins an active production ring while building).
	pulse := 0.8 + 0.2 * math.sin(sim_time * 4.0)
	rl.DrawPoly(base.pos, 8, 17, 22.5, {34, 40, 52, 255})
	rl.DrawPolyLinesEx(base.pos, 8, 17, 22.5, 2, accent)
	rl.DrawCircleV(base.pos, 11.5, rl.Fade(accent, 0.35 * pulse))

	if len(base.queue) > 0 {
		spin := sim_time * 120.0
		rl.DrawRing(base.pos, 19.5, 22.0, spin, spin + 110, 16, rl.GOLD)
		rl.DrawRing(base.pos, 19.5, 22.0, spin + 180, spin + 290, 16, rl.GOLD)
	}

	hq_text: cstring = "HQ"
	hq_w := rl.MeasureText(hq_text, 14)
	rl.DrawText(hq_text, i32(base.pos.x) - hq_w / 2, i32(base.pos.y) - 7, 14, rl.RAYWHITE)

	if base.team == .Player && base.selected {
		rl.DrawRectangleLinesEx(square_rect(base.pos, BASE_SIZE + 8), 2, rl.GOLD)
		rl.DrawLineEx(base.pos, base.rally_point, 1.5, rl.Fade(rl.GOLD, 0.55))
		// Tactical rally waypoint beacon.
		rally_r := 7.0 + 1.5 * math.sin(sim_time * 5.0)
		rl.DrawCircleLinesV(base.rally_point, rally_r, rl.GOLD)
		rl.DrawPoly(base.rally_point, 4, 4.5, 0, rl.GOLD)
	}

	// Base HP bar.
	ratio := clamp(base.hp / base.max_hp, 0, 1)
	bar_w := BASE_SIZE + 14
	bar_h: f32 = 6
	bar_x := base.pos.x - bar_w / 2
	bar_y := base.pos.y - BASE_SIZE / 2 - 15
	rl.DrawRectangleRec({bar_x - 1, bar_y - 1, bar_w + 2, bar_h + 2}, {16, 18, 24, 235})
	rl.DrawRectangleRec({bar_x, bar_y, bar_w * ratio, bar_h}, hp_status_color(ratio))
}

draw_tactical_projectile :: proc(proj: Projectile, col: rl.Color) {
	// Clamped tracer line behind the energy bolt.
	dx := proj.pos.x - proj.prev_pos.x
	dy := proj.pos.y - proj.prev_pos.y
	dist := math.sqrt(dx * dx + dy * dy)
	tail := proj.prev_pos
	if dist > 1e-4 {
		trail_len := clamp(dist * 1.8, 7.0, 16.0)
		tail = {proj.pos.x - dx / dist * trail_len, proj.pos.y - dy / dist * trail_len}
	}
	rl.DrawLineEx(tail, proj.pos, 3.0, rl.Fade(col, 0.65))
	rl.DrawLineEx(tail, proj.pos, 1.4, rl.Fade(rl.WHITE, 0.75))
	rl.DrawCircleV(proj.pos, PROJECTILE_RADIUS + 1.2, rl.Fade(col, 0.45))
	rl.DrawCircleV(proj.pos, PROJECTILE_RADIUS * 0.85, col)
	rl.DrawCircleV(proj.pos, PROJECTILE_RADIUS * 0.45, rl.WHITE)
}
