extends StaticBody2D
class_name Structure

enum Type { WALL, PLANTER, TURRET, BRAZIER, SPIKE_TRAP }

const OUTLINE := Color(0.14, 0.11, 0.09)
const TURRET_RANGE: float = 280.0
const BRAZIER_WARMTH_RADIUS: float = 155.0

var struct_type: int = Type.WALL
var tile_pos: Vector2i = Vector2i.ZERO
var max_hp: float = 100.0
var hp: float = 100.0
var is_solid: bool = true
var upgrade_tier: int = 1

# Planter state
var growth: float = 0.0
var is_ripe: bool = false
var _harvest_cooldown: float = 0.0

# Turret state
var aim_angle: float = -PI * 0.5
var _fire_cooldown: float = 0.0

# Spike trap state
var _spike_cooldown: float = 0.0
var _spike_pop: float = 0.0

# Visual state
var _flash_timer: float = 0.0
var _flicker_phase: float = 0.0
var _brazier_pulse_timer: float = 0.0
var _light: PointLight2D = null
var _col_shape: CollisionShape2D = null

var game_state: GameState = null
var weather_system: WeatherSystem = null
var building_system: Node = null
var vfx: VFXPool = null
var audio: ProceduralAudio = null
var projectile_callback: Callable = Callable()

signal destroyed(structure: Structure)


func setup(p_type: int, p_tile: Vector2i, p_gs: GameState, p_weather: WeatherSystem, p_vfx: VFXPool, p_audio: ProceduralAudio, p_bs: Node = null) -> void:
	struct_type = p_type
	tile_pos = p_tile
	game_state = p_gs
	weather_system = p_weather
	building_system = p_bs
	vfx = p_vfx
	audio = p_audio
	_flicker_phase = randf() * TAU

	match struct_type:
		Type.WALL:
			max_hp = 135.0
			is_solid = true
		Type.PLANTER:
			max_hp = 70.0
			is_solid = false
			z_index = -1
		Type.TURRET:
			max_hp = 110.0
			is_solid = true
		Type.BRAZIER:
			max_hp = 95.0
			is_solid = true
		Type.SPIKE_TRAP:
			max_hp = 85.0
			is_solid = false
			z_index = -1

	if game_state != null and game_state.has_perk("sturdy_timber"):
		max_hp *= 1.30
	hp = max_hp


func _ready() -> void:
	add_to_group("structures")
	collision_layer = 4 if is_solid else 0
	collision_mask = 0

	_col_shape = CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(40, 40)
	_col_shape.shape = rect
	_col_shape.disabled = not is_solid
	add_child(_col_shape)

	if struct_type == Type.BRAZIER or struct_type == Type.TURRET:
		_light = PointLight2D.new()
		_light.texture = game_state.get_radial_light_texture() if game_state != null else null
		_light.color = Color(1.0, 0.72, 0.35) if struct_type == Type.BRAZIER else Color(1.0, 0.84, 0.55)
		_light.energy = 1.15 if struct_type == Type.BRAZIER else 0.75
		_light.texture_scale = 1.45 if struct_type == Type.BRAZIER else 0.95
		_light.blend_mode = Light2D.BLEND_MODE_ADD
		_light.position = Vector2(0, -10)
		add_child(_light)


func can_upgrade() -> bool:
	return upgrade_tier == 1 and struct_type in [Type.WALL, Type.PLANTER, Type.TURRET, Type.BRAZIER, Type.SPIKE_TRAP]


func get_upgrade_cost() -> Dictionary:
	match struct_type:
		Type.WALL:
			return {"stone": 3, "iron": 1}
		Type.PLANTER:
			return {"stone": 2, "iron": 1}
		Type.TURRET:
			return {"stone": 3, "iron": 2}
		Type.BRAZIER:
			return {"stone": 3, "iron": 2}
		Type.SPIKE_TRAP:
			return {"stone": 2, "iron": 2}
	return {}


func get_upgrade_name() -> String:
	match struct_type:
		Type.WALL:
			return "Stone-Reinforced Wall"
		Type.PLANTER:
			return "Greenhouse Box"
		Type.TURRET:
			return "Heavy Ballista"
		Type.BRAZIER:
			return "Sun-Core Brazier"
		Type.SPIKE_TRAP:
			return "Barbed Iron Trap"
	return ""


func apply_upgrade() -> void:
	if upgrade_tier >= 2:
		return
	upgrade_tier = 2
	match struct_type:
		Type.WALL:
			max_hp *= 2.2
			hp = max_hp
		Type.PLANTER:
			max_hp *= 1.4
			hp = max_hp
		Type.TURRET:
			max_hp *= 1.35
			hp = max_hp
		Type.BRAZIER:
			max_hp *= 1.5
			hp = max_hp
			if _light != null:
				_light.texture_scale = 2.0
				_light.color = Color(1.0, 0.85, 0.45)
		Type.SPIKE_TRAP:
			max_hp *= 1.5
			hp = max_hp
	queue_redraw()


func _is_warmed_by_brazier() -> bool:
	if building_system != null and building_system.has_method("is_near_brazier"):
		return building_system.is_near_brazier(global_position)
	return false


func get_turret_range() -> float:
	var r := TURRET_RANGE
	if game_state != null and game_state.is_night and _is_warmed_by_brazier():
		r *= 1.20
	return r


func _process(delta: float) -> void:
	if game_state != null and game_state.mode != GameState.Mode.PLAYING and game_state.mode != GameState.Mode.TITLE:
		return

	_flicker_phase += delta * 6.5
	if _flash_timer > 0.0:
		_flash_timer = maxf(0.0, _flash_timer - delta)

	if _light != null:
		var night_factor := 1.0 if (game_state != null and game_state.is_night) else 0.35
		var base_e := 1.2 if struct_type == Type.BRAZIER else 0.75
		_light.energy = base_e * night_factor + sin(_flicker_phase) * 0.12 * night_factor

	match struct_type:
		Type.PLANTER:
			_process_planter(delta)
		Type.TURRET:
			_process_turret(delta)
		Type.SPIKE_TRAP:
			_process_spike_trap(delta)
		Type.BRAZIER:
			_process_brazier(delta)


func _process_brazier(delta: float) -> void:
	if upgrade_tier >= 2:
		_brazier_pulse_timer += delta
		if _brazier_pulse_timer >= 0.5:
			_brazier_pulse_timer = 0.0
			var pulse_r := BRAZIER_WARMTH_RADIUS * 1.35
			for node in get_tree().get_nodes_in_group("enemies"):
				if node is Enemy and not node.is_dead() and node.archetype == Enemy.Archetype.WISP:
					if global_position.distance_to(node.global_position) <= pulse_r:
						node.take_damage(8.0, Vector2.ZERO, false)
						if vfx != null:
							vfx.spawn_gpu_sparks(node.global_position, Color(1.5, 1.25, 0.55, 1.0))
	queue_redraw()


func _process_planter(delta: float) -> void:
	if _harvest_cooldown > 0.0:
		_harvest_cooldown = maxf(0.0, _harvest_cooldown - delta)

	if not is_ripe:
		var mult := 1.0
		if weather_system != null:
			mult = weather_system.get_crop_growth_multiplier()
			if weather_system.current_weather == WeatherSystem.Weather.HEAVY_SNOW and _is_warmed_by_brazier():
				mult = 1.0
		if upgrade_tier >= 2:
			mult = maxf(1.25, mult)
		growth += delta * 0.028 * mult
		if growth >= 1.0:
			growth = 1.0
			is_ripe = true
			if vfx != null:
				vfx.spawn_burst(global_position + Vector2(0, -6), Color(0.95, 0.3, 0.25), 5, 60.0, 3.0, 0.35)
		queue_redraw()

	if is_ripe and _harvest_cooldown <= 0.0:
		var players := get_tree().get_nodes_in_group("player")
		if not players.is_empty():
			var p: Node2D = players[0]
			if p.global_position.distance_to(global_position) < 28.0:
				harvest_planter()


func ripen_at_dawn() -> void:
	if struct_type != Type.PLANTER:
		return
	is_ripe = true
	growth = 1.0
	queue_redraw()


func harvest_planter() -> void:
	if not is_ripe or game_state == null:
		return
	var amount := 2
	if weather_system != null:
		amount = maxi(1, amount + weather_system.get_dawn_berry_bonus())
	if upgrade_tier >= 2:
		amount += 1
	if game_state.has_perk("abundant_harvest"):
		amount += 1
	is_ripe = false
	growth = 0.0
	_harvest_cooldown = 0.6
	game_state.add_resource("food", amount)
	if audio != null:
		audio.play_sfx("forage")
	if vfx != null:
		vfx.spawn_burst(global_position, Color(0.92, 0.25, 0.25), 8, 85.0, 3.5, 0.35)
		vfx.spawn_callout(global_position + Vector2(0, -14), "+%d Food" % amount, Color(1.0, 0.62, 0.52))
	queue_redraw()


func _process_turret(delta: float) -> void:
	_fire_cooldown = maxf(0.0, _fire_cooldown - delta)
	var target := _find_priority_enemy()
	if target != null:
		var desired := (target.global_position - global_position).angle()
		aim_angle = lerp_angle(aim_angle, desired, minf(1.0, delta * 11.0))
		if _fire_cooldown <= 0.0:
			var is_heavy := (upgrade_tier >= 2)
			_fire_cooldown = 0.72 if is_heavy else 1.05
			var dmg := 44.0 if is_heavy else 28.0
			var spd_mult := 1.35 if is_heavy else 1.0
			var ember := (game_state != null and game_state.has_perk("ember_bolts"))
			if projectile_callback.is_valid():
				var dir := Vector2.from_angle(aim_angle)
				projectile_callback.call(global_position + dir * 18.0, dir, dmg, true, spd_mult, ember)
			if audio != null:
				audio.play_sfx("turret")
			if vfx != null:
				vfx.spawn_burst(global_position + Vector2.from_angle(aim_angle) * 18.0, Color(1.4, 1.15, 0.65), 4, 70.0, 2.5, 0.18)
	queue_redraw()


func _find_priority_enemy() -> Node2D:
	var max_r := get_turret_range()
	var best_wisp: Node2D = null
	var best_wisp_d := max_r
	var best_hearth_threat: Node2D = null
	var best_hearth_d := INF

	for node in get_tree().get_nodes_in_group("enemies"):
		if not (node is Enemy) or node.is_dead():
			continue
		var enemy_node: Enemy = node as Enemy
		var d: float = global_position.distance_to(enemy_node.global_position)
		if d > max_r:
			continue
		if enemy_node.archetype == Enemy.Archetype.WISP:
			if d < best_wisp_d:
				best_wisp_d = d
				best_wisp = enemy_node
		else:
			var hd: float = enemy_node.global_position.distance_to(GameState.HEARTH_CENTER)
			if hd < best_hearth_d:
				best_hearth_d = hd
				best_hearth_threat = enemy_node

	if best_wisp != null:
		return best_wisp
	return best_hearth_threat


func _process_spike_trap(delta: float) -> void:
	if _spike_pop > 0.0:
		_spike_pop = maxf(0.0, _spike_pop - delta * 3.5)
		queue_redraw()
	if _spike_cooldown > 0.0:
		_spike_cooldown = maxf(0.0, _spike_cooldown - delta)
		return

	var is_barbed := (upgrade_tier >= 2)
	var dmg := 42.0 if is_barbed else 26.0
	var hit_any := false
	for node in get_tree().get_nodes_in_group("enemies"):
		if not (node is Enemy) or node.is_dead() or node.is_flying():
			continue
		if global_position.distance_to(node.global_position) < 28.0:
			node.take_damage(dmg, Vector2.ZERO, true)
			if is_barbed:
				node.apply_slow(0.70, 1.5)
			if game_state != null and game_state.has_perk("barbed_spikes"):
				node.apply_slow(0.65, 2.0)
			hit_any = true
	if hit_any:
		_spike_cooldown = 0.95 if is_barbed else 1.35
		_spike_pop = 1.0
		if audio != null:
			audio.play_sfx("hit")
		if vfx != null:
			vfx.spawn_burst(global_position, Color(0.85, 0.85, 0.88), 6, 90.0, 3.0, 0.25)
		queue_redraw()


func take_damage(amount: float) -> void:
	hp -= amount
	_flash_timer = 0.10
	if vfx != null:
		vfx.spawn_burst(global_position, Color(0.65, 0.45, 0.28), 5, 75.0, 3.2, 0.25)
	if hp <= 0.0:
		hp = 0.0
		if vfx != null:
			vfx.spawn_burst(global_position, Color(0.55, 0.36, 0.20), 12, 110.0, 4.2, 0.4)
		destroyed.emit(self)
		queue_free()
	else:
		queue_redraw()


func repair_full() -> void:
	hp = max_hp
	queue_redraw()


func _get_shadow_col() -> Color:
	var a := 0.28
	if game_state != null and game_state.is_night:
		a *= 0.55
	if weather_system != null and weather_system.is_overcast_or_snow():
		a *= 0.65
	return Color(0.05, 0.07, 0.05, a)


func _draw() -> void:
	var flash := _flash_timer > 0.0
	match struct_type:
		Type.WALL:
			_draw_wall(flash)
		Type.PLANTER:
			_draw_planter(flash)
		Type.TURRET:
			_draw_turret(flash)
		Type.BRAZIER:
			_draw_brazier(flash)
		Type.SPIKE_TRAP:
			_draw_spike_trap(flash)

	if hp < max_hp:
		var w := 34.0
		var ratio := clampf(hp / max_hp, 0.0, 1.0)
		draw_rect(Rect2(-w * 0.5, -28, w, 4), Color(0.12, 0.09, 0.07, 0.85))
		draw_rect(Rect2(-w * 0.5, -28, w * ratio, 4), Color(0.92, 0.65, 0.25))


func _draw_wall(flash: bool) -> void:
	_draw_shadow_ellipse(Vector2(0, 8), Vector2(21, 8), _get_shadow_col())
	var is_stone := (upgrade_tier >= 2)
	var log_c := Color.WHITE if flash else (Color(0.38, 0.40, 0.44) if is_stone else Color(0.50, 0.32, 0.19))
	var end_c := Color.WHITE if flash else (Color(0.62, 0.65, 0.70) if is_stone else Color(0.76, 0.59, 0.38))
	var r := Rect2(-20, -16, 40, 28)
	draw_rect(r, log_c)
	draw_rect(r, OUTLINE, false, 2.0)
	draw_line(Vector2(-19, -7), Vector2(19, -7), OUTLINE, 1.5)
	draw_line(Vector2(-19, 2), Vector2(19, 2), OUTLINE, 1.5)
	for x in [-15.0, 11.0]:
		var pr := Rect2(x, -20, 6, 34)
		draw_rect(pr, end_c)
		draw_rect(pr, OUTLINE, false, 1.8)
	if is_stone:
		draw_rect(Rect2(-8, -12, 16, 20), Color(0.28, 0.30, 0.34), false, 2.0)


func _draw_planter(flash: bool) -> void:
	var frame := Color.WHITE if flash else Color(0.47, 0.30, 0.18)
	var soil := Color(0.32, 0.21, 0.14)
	if weather_system != null:
		var wn: String = weather_system.get_weather_name()
		if wn == "Drought":
			soil = Color(0.48, 0.38, 0.25)
		elif wn == "Heavy Snow" and not _is_warmed_by_brazier():
			soil = Color(0.56, 0.64, 0.70)

	var outer := Rect2(-20, -18, 40, 36)
	draw_rect(outer, frame)
	draw_rect(outer, OUTLINE, false, 2.0)
	var inner := Rect2(-15, -13, 30, 26)
	draw_rect(inner, soil)
	draw_rect(inner, OUTLINE, false, 1.4)

	var bush_scale := 0.35 + growth * 0.65
	var leaf := Color(0.24, 0.50, 0.24)
	for pos in [Vector2(-7, -4), Vector2(7, -4), Vector2(0, 5)]:
		draw_circle(pos, 6.5 * bush_scale, leaf)
		draw_arc(pos, 6.5 * bush_scale, 0.0, TAU, 12, OUTLINE, 1.4)
		if is_ripe:
			draw_circle(pos + Vector2(-2, -1), 2.8, Color(0.95, 0.22, 0.22))
			draw_circle(pos + Vector2(2, 1), 2.5, Color(1.0, 0.45, 0.25))

	if upgrade_tier >= 2:
		# Translucent glass/cold-frame overlay border
		draw_rect(inner, Color(0.75, 0.92, 1.0, 0.16))
		draw_rect(inner, Color(0.82, 0.95, 1.0, 0.65), false, 2.0)
		draw_line(Vector2(-15, -13), Vector2(-3, -1), Color(0.92, 0.98, 1.0, 0.45), 1.4)


func _draw_turret(flash: bool) -> void:
	_draw_shadow_ellipse(Vector2(0, 10), Vector2(20, 8), _get_shadow_col())
	var is_heavy := (upgrade_tier >= 2)
	var base_c := Color.WHITE if flash else (Color(0.32, 0.35, 0.40) if is_heavy else Color(0.45, 0.47, 0.50))
	var wood_c := Color.WHITE if flash else (Color(0.42, 0.52, 0.62) if is_heavy else Color(0.56, 0.37, 0.21))
	var base := Rect2(-16, -10, 32, 24)
	draw_rect(base, base_c)
	draw_rect(base, OUTLINE, false, 2.0)
	draw_circle(Vector2(0, -4), 11.0, wood_c)
	draw_arc(Vector2(0, -4), 11.0, 0.0, TAU, 16, OUTLINE, 2.0)

	var dir := Vector2.from_angle(aim_angle)
	var perp := Vector2(-dir.y, dir.x)
	var pivot := Vector2(0, -4)
	var tip := pivot + dir * (23.0 if is_heavy else 20.0)
	draw_line(pivot - dir * 6.0, tip, Color(0.22, 0.25, 0.30), 6.0 if is_heavy else 5.0)
	var bow_col := Color(0.75, 0.82, 0.90) if is_heavy else Color(0.68, 0.48, 0.26)
	draw_line(pivot + dir * 10.0 - perp * 12.0, pivot + dir * 10.0 + perp * 12.0, bow_col, 3.6 if is_heavy else 3.2)
	draw_circle(tip, 2.8, Color(1.3, 1.1, 0.55) if is_heavy else Color(0.95, 0.82, 0.45))


func _draw_brazier(flash: bool) -> void:
	_draw_shadow_ellipse(Vector2(0, 9), Vector2(15, 6), _get_shadow_col())
	var is_suncore := (upgrade_tier >= 2)
	var iron_c := Color.WHITE if flash else (Color(0.55, 0.44, 0.22) if is_suncore else Color(0.28, 0.30, 0.34))
	var bowl := PackedVector2Array([
		Vector2(-12, -8), Vector2(12, -8), Vector2(8, 4), Vector2(-8, 4)
	])
	draw_colored_polygon(bowl, iron_c)
	var closed := bowl.duplicate()
	closed.append(bowl[0])
	draw_polyline(closed, OUTLINE, 2.0, true)
	if is_suncore:
		draw_line(Vector2(-12, -8), Vector2(12, -8), Color(0.92, 0.78, 0.32), 2.5)
	draw_line(Vector2(-6, 4), Vector2(-9, 10), OUTLINE, 2.5)
	draw_line(Vector2(6, 4), Vector2(9, 10), OUTLINE, 2.5)

	# HDR glowing flame
	var f := sin(_flicker_phase) * 2.2
	if is_suncore:
		draw_circle(Vector2(0, -13), 9.0 + f * 0.3, Color(1.55, 0.92, 0.28))
		draw_circle(Vector2(f * 0.3, -16), 5.6, Color(1.75, 1.55, 0.85))
	else:
		draw_circle(Vector2(0, -12), 7.5 + f * 0.25, Color(1.45, 0.68, 0.20))
		draw_circle(Vector2(f * 0.3, -15), 4.8, Color(1.55, 1.15, 0.38))


func _draw_spike_trap(flash: bool) -> void:
	var is_barbed := (upgrade_tier >= 2)
	var plate := Color.WHITE if flash else (Color(0.26, 0.30, 0.36) if is_barbed else Color(0.36, 0.38, 0.42))
	var r := Rect2(-18, -16, 36, 32)
	draw_rect(r, plate)
	draw_rect(r, OUTLINE, false, 2.0)

	var spike_h := (10.5 if is_barbed else 7.0) + _spike_pop * 6.0
	var spike_c := Color(0.45, 0.56, 0.70) if is_barbed else Color(0.78, 0.80, 0.84)
	for sx in [-9.0, 0.0, 9.0]:
		for sy in [-6.0, 6.0]:
			var pts := PackedVector2Array([
				Vector2(sx - 3.5, sy + 2.0),
				Vector2(sx, sy - spike_h),
				Vector2(sx + 3.5, sy + 2.0)
			])
			draw_colored_polygon(pts, spike_c)
			var closed := PackedVector2Array([pts[0], pts[1], pts[2], pts[0]])
			draw_polyline(closed, OUTLINE, 1.4, true)


func _draw_shadow_ellipse(center: Vector2, radii: Vector2, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in range(14):
		var a := float(i) / 14.0 * TAU
		pts.append(center + Vector2(cos(a) * radii.x, sin(a) * radii.y))
	draw_colored_polygon(pts, col)
