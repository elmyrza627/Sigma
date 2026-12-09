extends CharacterBody2D
class_name Player

const BASE_SPEED: float = 215.0
const DASH_SPEED: float = 540.0
const DASH_DURATION: float = 0.16
const DASH_COOLDOWN: float = 0.65
const OUTLINE := Color(0.14, 0.11, 0.09)

var game_state: GameState = null
var building_system: BuildingSystem = null
var weather_system: WeatherSystem = null
var vfx: VFXPool = null
var audio: ProceduralAudio = null

var aim_angle: float = 0.0
var _swing_cooldown: float = 0.0
var _swing_anim: float = 0.0
var _swing_dir: int = 1
var _combo_step: int = 0
var _combo_reset_timer: float = 0.0

var _dash_timer: float = 0.0
var _dash_cooldown: float = 0.0
var _dash_buffer: float = 0.0
var _dash_vec: Vector2 = Vector2.RIGHT
var _perfect_window: float = 0.0
var _perfect_triggered: bool = false
var _perfect_speed_timer: float = 0.0

var _iframes: float = 0.0
var _flash_timer: float = 0.0
var _squash: Vector2 = Vector2.ONE
var _walk_phase: float = 0.0
var _starve_tick: float = 0.0
var _footprint_dist: float = 0.0

var _light: PointLight2D = null


func setup(p_gs: GameState, p_bs: BuildingSystem, p_ws: WeatherSystem, p_vfx: VFXPool, p_audio: ProceduralAudio) -> void:
	game_state = p_gs
	building_system = p_bs
	weather_system = p_ws
	vfx = p_vfx
	audio = p_audio


func _ready() -> void:
	add_to_group("player")
	collision_layer = 8
	collision_mask = 1 | 2 | 4

	var cs := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = 13.0
	cs.shape = circle
	add_child(cs)

	_light = PointLight2D.new()
	_light.texture = game_state.get_radial_light_texture() if game_state != null else null
	_light.color = Color(1.0, 0.85, 0.60)
	_light.energy = 0.95
	_light.texture_scale = 1.65
	_light.blend_mode = Light2D.BLEND_MODE_ADD
	add_child(_light)


func reset_position() -> void:
	position = GameState.HEARTH_CENTER + Vector2(0.0, 88.0)
	velocity = Vector2.ZERO
	_iframes = 0.0
	_dash_timer = 0.0
	_dash_cooldown = 0.0
	_swing_cooldown = 0.0
	_combo_step = 0
	_combo_reset_timer = 0.0
	_perfect_window = 0.0
	_perfect_speed_timer = 0.0
	_footprint_dist = 0.0
	_squash = Vector2.ONE


func _physics_process(delta: float) -> void:
	if game_state == null or game_state.mode != GameState.Mode.PLAYING:
		velocity = Vector2.ZERO
		return

	if vfx != null and vfx.is_hitstopped():
		return

	_update_timers(delta)
	_update_light()
	_handle_movement(delta)
	_handle_actions()
	_update_survival(delta)

	_squash = _squash.lerp(Vector2.ONE, minf(1.0, delta * 14.0))
	queue_redraw()


func _update_timers(delta: float) -> void:
	if _swing_cooldown > 0.0:
		_swing_cooldown = maxf(0.0, _swing_cooldown - delta)
	if _swing_anim > 0.0:
		_swing_anim = maxf(0.0, _swing_anim - delta * 5.5)
	if _combo_reset_timer > 0.0:
		_combo_reset_timer -= delta
		if _combo_reset_timer <= 0.0:
			_combo_step = 0
	if _dash_cooldown > 0.0:
		_dash_cooldown = maxf(0.0, _dash_cooldown - delta)
	if _dash_buffer > 0.0:
		_dash_buffer = maxf(0.0, _dash_buffer - delta)
	if _perfect_window > 0.0:
		_perfect_window = maxf(0.0, _perfect_window - delta)
	if _perfect_speed_timer > 0.0:
		_perfect_speed_timer = maxf(0.0, _perfect_speed_timer - delta)
	if _iframes > 0.0:
		_iframes = maxf(0.0, _iframes - delta)
	if _flash_timer > 0.0:
		_flash_timer = maxf(0.0, _flash_timer - delta)


func _update_light() -> void:
	if _light == null:
		return
	var target_scale := 2.65 if game_state.has_sun_lantern else 1.65
	_light.texture_scale = lerpf(_light.texture_scale, target_scale, 0.1)
	_light.energy = 1.05 if game_state.is_night else 0.28


func _handle_movement(delta: float) -> void:
	var move_dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	aim_angle = (get_global_mouse_position() - global_position).angle()

	if Input.is_action_just_pressed("dash"):
		_dash_buffer = 0.14

	if _dash_buffer > 0.0 and _dash_cooldown <= 0.0 and _dash_timer <= 0.0:
		_dash_buffer = 0.0
		_dash_timer = DASH_DURATION
		var cd := DASH_COOLDOWN * (0.75 if game_state.has_perk("fleetfoot") else 1.0)
		_dash_cooldown = cd
		_iframes = 0.24
		_perfect_window = 0.18
		_perfect_triggered = false
		_flash_timer = 0.12
		_dash_vec = move_dir.normalized() if move_dir.length() > 0.1 else Vector2.from_angle(aim_angle)
		_squash = Vector2(1.32, 0.72)
		if audio != null:
			audio.play_sfx("dash")
		if vfx != null:
			vfx.spawn_burst(global_position + Vector2(0, 6), Color(0.85, 0.82, 0.74), 7, 90.0, 4.0, 0.28, 30.0)
		_check_perfect_dash_on_start()

	if _dash_timer > 0.0:
		_dash_timer -= delta
		velocity = _dash_vec * DASH_SPEED
	else:
		var near_fire := is_near_warmth()
		var speed_mult := 1.0
		if weather_system != null:
			speed_mult = weather_system.get_player_speed_multiplier(near_fire)
		if _perfect_speed_timer > 0.0:
			speed_mult *= 1.30
		velocity = move_dir * BASE_SPEED * speed_mult
		if move_dir.length() > 0.1:
			_walk_phase += delta * 12.0
			_squash = Vector2(1.0 + sin(_walk_phase) * 0.04, 1.0 - sin(_walk_phase) * 0.04)

	var prev_pos := position
	move_and_slide()
	position.x = clampf(position.x, 24.0, float(GameState.WORLD_WIDTH) - 24.0)
	position.y = clampf(position.y, 24.0, float(GameState.WORLD_HEIGHT) - 24.0)

	if weather_system != null and weather_system.current_weather == WeatherSystem.Weather.HEAVY_SNOW and vfx != null:
		_footprint_dist += position.distance_to(prev_pos)
		if _footprint_dist >= 22.0 and velocity.length() > 10.0:
			_footprint_dist = 0.0
			vfx.spawn_footprint(global_position + Vector2(0, 8), velocity.angle())


func _check_perfect_dash_on_start() -> void:
	if _perfect_triggered:
		return
	for node in get_tree().get_nodes_in_group("enemies"):
		if node is Enemy and not node.is_dead():
			if node.is_threatening_player(global_position):
				trigger_perfect_dash()
				return
	for node in get_tree().get_nodes_in_group("hostile_projectiles"):
		if node is Node2D and node.global_position.distance_to(global_position) < 62.0:
			trigger_perfect_dash()
			return


func trigger_perfect_dash() -> void:
	if _perfect_triggered:
		return
	_perfect_triggered = true
	_perfect_speed_timer = 1.5
	_swing_cooldown = 0.0
	if audio != null:
		audio.play_sfx("perfect_dash")
	if vfx != null:
		vfx.spawn_gpu_sparks(global_position, Color(1.6, 1.4, 0.75, 1.0))
		vfx.spawn_callout(global_position + Vector2(0, -24), "PERFECT!", Color(1.0, 0.92, 0.45))


func _handle_actions() -> void:
	if game_state.active_slot == 0:
		if Input.is_action_pressed("action_primary") and _swing_cooldown <= 0.0:
			_perform_swing()
	else:
		if Input.is_action_just_pressed("action_primary"):
			if building_system != null:
				building_system.try_place_at_mouse(get_global_mouse_position(), global_position)


func _perform_swing() -> void:
	var tier := game_state.tool_tier
	var is_finisher := (_combo_step == 2)
	_swing_cooldown = (0.38 if is_finisher else 0.30) if tier < 3 else (0.34 if is_finisher else 0.26)
	_swing_anim = 1.0
	_swing_dir = -_swing_dir
	_combo_step = (_combo_step + 1) % 3
	_combo_reset_timer = 0.65
	_squash = Vector2(1.26, 0.78) if is_finisher else Vector2(1.18, 0.85)

	var reach := game_state.get_tool_reach() * (1.12 if is_finisher else 1.0)
	var dmg := game_state.get_tool_damage() * (1.35 if is_finisher else 1.0)
	var arc_span := 4.71 if is_finisher else (1.55 if tier < 3 else 2.25)
	var slash_col := Color(1.5, 0.92, 0.38) if is_finisher else (Color(0.95, 0.92, 0.84) if tier < 3 else Color(1.45, 0.65, 0.22))

	if audio != null:
		audio.play_sfx("swing")
	if vfx != null:
		vfx.spawn_slash(global_position, aim_angle, reach * (0.84 if is_finisher else 0.72), arc_span, slash_col)

	var hit_enemy := false
	var hit_any := false
	var knock_force := 320.0 if is_finisher else 190.0

	for node in get_tree().get_nodes_in_group("enemies"):
		if not (node is Enemy) or node.is_dead():
			continue
		var to_target: Vector2 = node.global_position - global_position
		if to_target.length() <= reach + 14.0:
			var ang_diff := absf(angle_difference(aim_angle, to_target.angle()))
			if is_finisher or ang_diff <= arc_span * 0.62 or to_target.length() < 28.0:
				var knock := to_target.normalized() * knock_force
				node.take_damage(dmg, knock, is_finisher)
				if tier >= 3:
					node.apply_burn(3.0, 8.0)
					if vfx != null:
						vfx.spawn_gpu_sparks(node.global_position, Color(1.5, 0.75, 0.22, 1.0))
				hit_enemy = true
				hit_any = true

	for node in get_tree().get_nodes_in_group("wildlife"):
		if not (node is Wildlife) or node.is_dead():
			continue
		var to_w: Vector2 = node.global_position - global_position
		if to_w.length() <= reach + 10.0:
			var ang_diff := absf(angle_difference(aim_angle, to_w.angle()))
			if is_finisher or ang_diff <= arc_span * 0.62 or to_w.length() < 26.0:
				node.take_hit(dmg, to_w.normalized())
				hit_any = true

	var best_res: ResourceNode = null
	var best_dist := reach + 18.0
	for node in get_tree().get_nodes_in_group("resource_nodes"):
		if not (node is ResourceNode):
			continue
		var rn := node as ResourceNode
		if rn.is_depleted:
			continue
		var to_r := rn.global_position - global_position
		var dist := to_r.length()
		if dist <= best_dist:
			var ang_diff := absf(angle_difference(aim_angle, to_r.angle()))
			if is_finisher or ang_diff <= arc_span * 0.65 or dist < 30.0:
				best_dist = dist
				best_res = rn

	if best_res != null:
		var res := best_res.take_hit(dmg, vfx, audio)
		if res.get("depleted", false):
			var r_type: String = res["type"]
			var amt: int = res["amount"]
			game_state.add_resource(r_type, amt)
			if vfx != null:
				vfx.spawn_callout(best_res.global_position + Vector2(0, -16), "+%d %s" % [amt, r_type.capitalize()], _res_color(r_type))
				vfx.add_trauma(0.14)
			var bonus_stone: int = res.get("bonus_stone", 0)
			if bonus_stone > 0:
				game_state.add_resource("stone", bonus_stone)
				if vfx != null:
					vfx.spawn_callout(best_res.global_position + Vector2(0, -32), "+%d Stone" % bonus_stone, _res_color("stone"))
		else:
			if vfx != null:
				vfx.add_trauma(0.06)
		hit_any = true

	if hit_any and vfx != null:
		if is_finisher and hit_enemy:
			vfx.trigger_hitstop(0.048)
			vfx.add_trauma(0.18)
		else:
			vfx.trigger_hitstop(0.025)


func _res_color(r_type: String) -> Color:
	match r_type:
		"wood": return Color(0.85, 0.64, 0.36)
		"stone": return Color(0.78, 0.82, 0.86)
		"food": return Color(1.0, 0.55, 0.48)
		"iron": return Color(0.58, 0.82, 0.98)
		_: return Color.WHITE


func _update_survival(delta: float) -> void:
	var hunger_mult := 1.0
	if weather_system != null:
		hunger_mult *= weather_system.get_hunger_drain_multiplier()
	if game_state.difficulty == GameState.Difficulty.HARDCORE:
		hunger_mult *= 1.25

	game_state.hunger = maxf(0.0, game_state.hunger - delta * 0.68 * hunger_mult)

	if game_state.hunger <= 0.0:
		_starve_tick += delta
		if _starve_tick >= 1.0:
			_starve_tick = 0.0
			game_state.damage_player(2.0)
	elif game_state.hunger > 25.0 and is_near_warmth() and game_state.player_hp < game_state.player_max_hp:
		var regen := 2.4 * (1.5 if game_state.has_perk("hearth_warmth") else 1.0)
		game_state.heal_player(delta * regen)

	game_state.stats_changed.emit()


func is_near_warmth() -> bool:
	if global_position.distance_to(GameState.HEARTH_CENTER) <= 170.0:
		return true
	if building_system != null and building_system.is_near_brazier(global_position):
		return true
	return false


func try_eat_food() -> bool:
	if game_state == null or game_state.food <= 0:
		return false
	if game_state.player_hp >= game_state.player_max_hp and game_state.hunger >= game_state.max_hunger - 1.0:
		return false
	game_state.food -= 1
	game_state.hunger = minf(game_state.max_hunger, game_state.hunger + 35.0)
	game_state.heal_player(28.0)
	game_state.resources_changed.emit()
	game_state.stats_changed.emit()
	if audio != null:
		audio.play_sfx("eat")
	if vfx != null:
		vfx.spawn_callout(global_position + Vector2(0, -18), "+28 HP", Color(0.55, 0.95, 0.55))
		vfx.spawn_burst(global_position, Color(0.92, 0.30, 0.28), 6, 65.0, 3.0, 0.3)
	return true


func take_damage(amount: float, knockback: Vector2 = Vector2.ZERO) -> void:
	if _perfect_window > 0.0 and not _perfect_triggered:
		trigger_perfect_dash()
		return
	if _iframes > 0.0 or game_state == null or game_state.mode != GameState.Mode.PLAYING:
		return
	_iframes = 0.45
	_flash_timer = 0.16
	_squash = Vector2(0.75, 1.28)
	position += knockback * 0.12
	game_state.damage_player(amount)
	if audio != null:
		audio.play_sfx("hit")
	if vfx != null:
		vfx.add_trauma(0.26)
		vfx.trigger_hitstop(0.04)
		vfx.spawn_callout(global_position + Vector2(0, -18), "-%d" % int(round(amount)), Color(1.0, 0.35, 0.32))
		vfx.spawn_burst(global_position, Color(0.95, 0.28, 0.25), 8, 100.0, 3.5, 0.3)


func _get_shadow_col() -> Color:
	var a := 0.30
	if game_state != null and game_state.is_night:
		a *= 0.55
	if weather_system != null and weather_system.is_overcast_or_snow():
		a *= 0.65
	return Color(0.05, 0.07, 0.05, a)


func _draw() -> void:
	_draw_shadow_ellipse(Vector2(0, 10), Vector2(14, 6), _get_shadow_col())
	draw_set_transform(Vector2.ZERO, 0.0, _squash)

	var flash := _flash_timer > 0.0
	var cloak := Color.WHITE if flash else (Color(1.0, 0.85, 0.42) if _perfect_speed_timer > 0.0 else Color(0.72, 0.32, 0.20))
	var tunic := Color.WHITE if flash else Color(0.28, 0.44, 0.28)
	var skin := Color.WHITE if flash else Color(0.93, 0.78, 0.64)

	draw_circle(Vector2(0, 0), 11.0, cloak)
	draw_arc(Vector2(0, 0), 11.0, 0.0, TAU, 18, OUTLINE, 2.0)
	draw_circle(Vector2(0, -2), 7.5, tunic)

	draw_circle(Vector2(0, -11), 8.0, skin)
	draw_arc(Vector2(0, -11), 8.0, 0.0, TAU, 16, OUTLINE, 2.0)
	var hood := PackedVector2Array([
		Vector2(-8, -11), Vector2(0, -22), Vector2(8, -11), Vector2(4, -15), Vector2(-4, -15)
	])
	draw_colored_polygon(hood, cloak)
	var hood_closed := hood.duplicate()
	hood_closed.append(hood[0])
	draw_polyline(hood_closed, OUTLINE, 1.8, true)

	var look := Vector2.from_angle(aim_angle) * 2.5
	draw_circle(Vector2(-2.5, -11) + look * 0.6, 1.4, OUTLINE)
	draw_circle(Vector2(2.5, -11) + look * 0.6, 1.4, OUTLINE)

	var swing_off := (_swing_anim * 1.15 * _swing_dir) if _swing_anim > 0.0 else 0.0
	var hand_ang := aim_angle + swing_off
	var dir := Vector2.from_angle(hand_ang)
	var hand_pos := dir * 13.0 + Vector2(0, -3)
	var tip_pos := dir * 27.0 + Vector2(0, -3)
	draw_line(hand_pos, tip_pos, Color(0.46, 0.29, 0.16), 3.2)

	var blade_col := Color(0.68, 0.72, 0.76)
	if game_state != null:
		if game_state.tool_tier == 2:
			blade_col = Color(0.84, 0.88, 0.94)
		elif game_state.tool_tier >= 3:
			blade_col = Color(1.45, 0.68, 0.24)

	var perp := Vector2(-dir.y, dir.x)
	var blade := PackedVector2Array([
		tip_pos - dir * 4.0,
		tip_pos + perp * 7.0,
		tip_pos + dir * 4.0 + perp * 3.0,
		tip_pos - perp * 2.0
	])
	draw_colored_polygon(blade, blade_col)
	var b_closed := blade.duplicate()
	b_closed.append(blade[0])
	draw_polyline(b_closed, OUTLINE, 1.6, true)

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_shadow_ellipse(center: Vector2, radii: Vector2, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in range(14):
		var a := float(i) / 14.0 * TAU
		pts.append(center + Vector2(cos(a) * radii.x, sin(a) * radii.y))
	draw_colored_polygon(pts, col)
