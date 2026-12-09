extends CharacterBody2D
class_name Enemy

enum Archetype { WOLF, SPITTER, BRUTE, WISP }

const OUTLINE := Color(0.14, 0.11, 0.09)

var archetype: int = Archetype.WOLF
var max_hp: float = 48.0
var hp: float = 48.0
var move_speed: float = 128.0
var attack_damage: float = 12.0
var attack_range: float = 48.0
var score_value: int = 35

var game_state: GameState = null
var weather_system: WeatherSystem = null
var enemy_manager: Node = null
var vfx: VFXPool = null
var audio: ProceduralAudio = null
var projectile_callback: Callable = Callable()

var _state: String = "CHASE" # CHASE, TELEGRAPH, ATTACK, STAGGER, DEAD
var _state_timer: float = 0.0
var _telegraph_duration: float = 0.42
var _attack_cooldown: float = 0.4
var _telegraph_dir: Vector2 = Vector2.RIGHT
var _telegraph_target_pos: Vector2 = Vector2.ZERO
var _has_token: bool = false

var _burn_timer: float = 0.0
var _burn_dps: float = 0.0
var _burn_tick: float = 0.0
var _slow_timer: float = 0.0
var _slow_mult: float = 1.0

var _flash_timer: float = 0.0
var _squash: Vector2 = Vector2.ONE
var _anim_phase: float = 0.0
var _facing: float = 1.0
var _flank_sign: float = 1.0
var _footprint_dist: float = 0.0

signal died(enemy: Enemy)


func setup(p_arch: int, p_day: int, p_diff: int, p_gs: GameState, p_mgr: Node, p_vfx: VFXPool, p_audio: ProceduralAudio, p_proj_cb: Callable, p_ws: WeatherSystem = null) -> void:
	archetype = p_arch
	game_state = p_gs
	weather_system = p_ws
	enemy_manager = p_mgr
	vfx = p_vfx
	audio = p_audio
	projectile_callback = p_proj_cb
	_flank_sign = 1.0 if randf() < 0.5 else -1.0

	var scale_hp := 1.0 + (p_day - 1) * 0.16
	var scale_dmg := 1.0 + (p_day - 1) * 0.10
	if p_diff == GameState.Difficulty.HARDCORE:
		scale_hp *= 1.28
		scale_dmg *= 1.30

	match archetype:
		Archetype.WOLF:
			max_hp = 46.0 * scale_hp
			move_speed = 136.0
			attack_damage = 12.0 * scale_dmg
			attack_range = 52.0
			score_value = 35
		Archetype.SPITTER:
			max_hp = 38.0 * scale_hp
			move_speed = 98.0
			attack_damage = 10.0 * scale_dmg
			attack_range = 225.0
			score_value = 45
		Archetype.BRUTE:
			max_hp = 135.0 * scale_hp
			move_speed = 76.0
			attack_damage = 22.0 * scale_dmg
			attack_range = 62.0
			score_value = 85
		Archetype.WISP:
			max_hp = 34.0 * scale_hp
			move_speed = 118.0
			attack_damage = 11.0 * scale_dmg
			attack_range = 48.0
			score_value = 40
	hp = max_hp


func _ready() -> void:
	add_to_group("enemies")
	collision_layer = 32
	if archetype == Archetype.WISP:
		collision_mask = 0
	else:
		collision_mask = 1 | 4

	var cs := CollisionShape2D.new()
	var c := CircleShape2D.new()
	c.radius = 18.0 if archetype == Archetype.BRUTE else 12.0
	cs.shape = c
	add_child(cs)


func is_dead() -> bool:
	return _state == "DEAD"


func is_flying() -> bool:
	return archetype == Archetype.WISP


func is_threatening_player(player_pos: Vector2) -> bool:
	if _state == "TELEGRAPH" or _state == "ATTACK":
		return global_position.distance_to(player_pos) <= attack_range + 55.0
	return false


func apply_burn(duration: float, dps: float) -> void:
	_burn_timer = maxf(_burn_timer, duration)
	_burn_dps = dps


func apply_slow(mult: float, duration: float) -> void:
	_slow_mult = minf(_slow_mult, mult)
	_slow_timer = maxf(_slow_timer, duration)


func _physics_process(delta: float) -> void:
	if game_state == null or game_state.mode != GameState.Mode.PLAYING:
		return
	if vfx != null and vfx.is_hitstopped():
		return

	_anim_phase += delta * 9.0
	if _flash_timer > 0.0:
		_flash_timer = maxf(0.0, _flash_timer - delta)
	if _attack_cooldown > 0.0:
		_attack_cooldown = maxf(0.0, _attack_cooldown - delta)
	if _slow_timer > 0.0:
		_slow_timer -= delta
		if _slow_timer <= 0.0:
			_slow_mult = 1.0
	_squash = _squash.lerp(Vector2.ONE, minf(1.0, delta * 12.0))

	if _burn_timer > 0.0:
		_burn_timer -= delta
		_burn_tick += delta
		if _burn_tick >= 0.5:
			_burn_tick = 0.0
			take_damage(_burn_dps * 0.5, Vector2.ZERO, false)
			if vfx != null:
				vfx.spawn_gpu_sparks(global_position + Vector2(0, -8), Color(1.5, 0.70, 0.22, 1.0))

	if _state == "DEAD":
		return

	var target := _pick_target()
	var target_pos: Vector2 = target["pos"]
	var target_node: Node2D = target["node"]
	var to_target := target_pos - global_position
	var dist := to_target.length()

	match _state:
		"STAGGER":
			_state_timer -= delta
			velocity *= (1.0 - minf(1.0, delta * 8.0))
			if _state_timer <= 0.0:
				_state = "CHASE"
		"TELEGRAPH":
			_state_timer -= delta
			velocity = Vector2.ZERO
			if _state_timer <= 0.0:
				_execute_attack(target_node, _telegraph_target_pos)
		"ATTACK":
			_state_timer -= delta
			if _state_timer <= 0.0:
				_release_token()
				_state = "CHASE"
				_attack_cooldown = 1.15 if archetype != Archetype.SPITTER else 1.55
		"CHASE":
			_process_chase(delta, target_pos, to_target, dist)

	var prev_pos := position
	move_and_slide()

	if not is_flying() and weather_system != null and weather_system.current_weather == WeatherSystem.Weather.HEAVY_SNOW and vfx != null:
		_footprint_dist += position.distance_to(prev_pos)
		if _footprint_dist >= 24.0 and velocity.length() > 15.0:
			_footprint_dist = 0.0
			vfx.spawn_footprint(global_position + Vector2(0, 8), velocity.angle())

	queue_redraw()


func _process_chase(delta: float, target_pos: Vector2, to_target: Vector2, dist: float) -> void:
	var dir := to_target.normalized() if dist > 0.01 else Vector2.RIGHT
	_facing = 1.0 if dir.x >= 0.0 else -1.0
	var spd := move_speed * _slow_mult

	var in_range := dist <= attack_range
	if archetype == Archetype.SPITTER and dist < 130.0:
		velocity = -dir * spd * 0.85
	elif in_range and _attack_cooldown <= 0.0:
		if _acquire_token():
			_state = "TELEGRAPH"
			_telegraph_duration = 0.60 if archetype == Archetype.BRUTE else (0.48 if archetype == Archetype.SPITTER else 0.42)
			_state_timer = _telegraph_duration
			_telegraph_dir = dir
			_telegraph_target_pos = target_pos
			_squash = Vector2(0.82, 1.20)
			if audio != null:
				audio.play_sfx("enemy_telegraph")
		else:
			var perp := Vector2(-dir.y, dir.x) * _flank_sign
			velocity = perp * spd * 0.65
	else:
		if archetype == Archetype.WOLF:
			var flank := Vector2(-dir.y, dir.x) * _flank_sign * 0.28
			velocity = (dir + flank).normalized() * spd
		else:
			velocity = dir * spd


func _execute_attack(target_node: Node2D, target_pos: Vector2) -> void:
	_state = "ATTACK"
	_state_timer = 0.22
	_squash = Vector2(1.28, 0.78)

	if archetype == Archetype.SPITTER:
		velocity = Vector2.ZERO
		if projectile_callback.is_valid():
			var dir := (target_pos - global_position).normalized()
			projectile_callback.call(global_position + dir * 14.0, dir, attack_damage, false, 1.0, false)
	else:
		velocity = _telegraph_dir * (move_speed * 2.4)
		var hit_dist := attack_range + 18.0
		if global_position.distance_to(target_pos) <= hit_dist:
			if target_node != null and target_node.is_in_group("player") and target_node.has_method("take_damage"):
				target_node.take_damage(attack_damage, _telegraph_dir * 160.0)
			elif target_node != null and target_node.is_in_group("structures") and target_node.has_method("take_damage"):
				target_node.take_damage(attack_damage * (1.5 if archetype == Archetype.BRUTE else 1.0))
			elif game_state != null:
				game_state.damage_hearth(attack_damage)
				if vfx != null:
					vfx.add_trauma(0.18)
					vfx.spawn_burst(GameState.HEARTH_CENTER, Color(1.0, 0.55, 0.20), 6, 85.0, 3.5, 0.3)


func _pick_target() -> Dictionary:
	var players := get_tree().get_nodes_in_group("player")
	var player_node: Node2D = players[0] if not players.is_empty() else null

	if archetype == Archetype.BRUTE:
		var best_struct: Node2D = null
		var best_d := 220.0
		for s in get_tree().get_nodes_in_group("structures"):
			if s is Structure and s.is_solid:
				var d := global_position.distance_to(s.global_position)
				if d < best_d:
					best_d = d
					best_struct = s
		if best_struct != null:
			return {"node": best_struct, "pos": best_struct.global_position}

	if player_node != null:
		var dp := global_position.distance_to(player_node.global_position)
		var dh := global_position.distance_to(GameState.HEARTH_CENTER)
		if dp < 240.0 or dp < dh:
			return {"node": player_node, "pos": player_node.global_position}

	if archetype != Archetype.WISP:
		for s in get_tree().get_nodes_in_group("structures"):
			if s is Structure and s.is_solid:
				if global_position.distance_to(s.global_position) < 52.0:
					return {"node": s, "pos": s.global_position}

	return {"node": null, "pos": GameState.HEARTH_CENTER}


func _acquire_token() -> bool:
	if _has_token:
		return true
	if enemy_manager != null and enemy_manager.has_method("request_attack_token"):
		_has_token = enemy_manager.request_attack_token(self)
		return _has_token
	return true


func _release_token() -> void:
	if _has_token and enemy_manager != null and enemy_manager.has_method("release_attack_token"):
		enemy_manager.release_attack_token(self)
	_has_token = false


func take_damage(amount: float, knockback: Vector2, stagger: bool) -> void:
	if _state == "DEAD":
		return
	hp -= amount
	_flash_timer = 0.10
	position += knockback * 0.08
	if stagger:
		_release_token()
		_state = "STAGGER"
		_state_timer = 0.35

	var blood := Color(0.85, 0.25, 0.28) if archetype != Archetype.WISP else Color(0.65, 1.25, 1.55)
	if vfx != null:
		vfx.spawn_burst(global_position, blood, 6, 90.0, 3.2, 0.28)
		vfx.spawn_callout(global_position + Vector2(0, -16), "-%d" % int(round(amount)), Color(1.0, 0.92, 0.72))

	if hp <= 0.0:
		_die()
	else:
		if audio != null:
			audio.play_sfx("hit")


func _die() -> void:
	_state = "DEAD"
	_release_token()
	if game_state != null:
		game_state.kills += 1
		game_state.add_score(score_value)
		if archetype == Archetype.BRUTE:
			game_state.add_resource("iron", 1)
			if vfx != null:
				vfx.spawn_callout(global_position + Vector2(0, -24), "+1 Iron", Color(0.58, 0.82, 0.98))
	if audio != null:
		audio.play_sfx("kill")
	if vfx != null:
		vfx.add_trauma(0.16)
		vfx.trigger_hitstop(0.035)
		vfx.spawn_burst(global_position, Color(0.88, 0.28, 0.26), 12, 125.0, 4.2, 0.42)
	died.emit(self)
	queue_free()


func _get_shadow_col() -> Color:
	var a := 0.30
	if game_state != null and game_state.is_night:
		a *= 0.55
	if weather_system != null and weather_system.is_overcast_or_snow():
		a *= 0.65
	return Color(0.05, 0.07, 0.05, a)


func _draw() -> void:
	# Ground Attack Telegraphs
	if _state == "TELEGRAPH":
		var prog := clampf(1.0 - (_state_timer / maxf(0.01, _telegraph_duration)), 0.0, 1.0)
		if archetype == Archetype.BRUTE:
			var ang := _telegraph_dir.angle()
			var lane_len := 74.0
			draw_set_transform(Vector2.ZERO, ang, Vector2.ONE)
			draw_rect(Rect2(0, -14, lane_len, 28), Color(0.95, 0.28, 0.16, 0.22))
			draw_rect(Rect2(0, -14, lane_len * prog, 28), Color(1.0, 0.48, 0.18, 0.45))
			draw_rect(Rect2(0, -14, lane_len, 28), Color(1.0, 0.55, 0.25, 0.85), false, 1.8)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		elif archetype == Archetype.SPITTER:
			var local_t := _telegraph_target_pos - global_position
			var pulse := 1.0 + sin(_anim_phase * 2.5) * 0.12
			draw_circle(local_t, 18.0 * pulse, Color(0.45, 0.95, 0.22, 0.18))
			draw_arc(local_t, 18.0 * pulse, 0.0, TAU, 20, Color(0.95, 0.35, 0.22, 0.85), 2.0)
		elif archetype == Archetype.WOLF:
			var ang := _telegraph_dir.angle()
			draw_arc(Vector2.ZERO, 44.0, ang - 0.45, ang + 0.45, 14, Color(1.0, 0.42, 0.24, 0.45 + 0.45 * prog), 3.0)

	_draw_shadow_ellipse(Vector2(0, 10), Vector2(14 if archetype != Archetype.BRUTE else 20, 6), _get_shadow_col())
	draw_set_transform(Vector2.ZERO, 0.0, _squash)

	var flash := _flash_timer > 0.0
	var telegraph := _state == "TELEGRAPH"
	match archetype:
		Archetype.WOLF:
			var fur := Color.WHITE if flash else (Color(0.95, 0.42, 0.32) if telegraph else Color(0.38, 0.40, 0.44))
			_draw_shadow_ellipse(Vector2(0, 0), Vector2(13, 9), fur)
			draw_circle(Vector2(9 * _facing, -5), 6.5, fur)
			draw_arc(Vector2(9 * _facing, -5), 6.5, 0.0, TAU, 12, OUTLINE, 1.8)
			draw_circle(Vector2(11 * _facing, -6), 1.8, Color(1.0, 0.28, 0.20))
		Archetype.SPITTER:
			var body := Color.WHITE if flash else (Color(0.92, 0.88, 0.30) if telegraph else Color(0.32, 0.56, 0.28))
			draw_circle(Vector2(0, -2), 11.0, body)
			draw_arc(Vector2(0, -2), 11.0, 0.0, TAU, 16, OUTLINE, 2.0)
			draw_circle(Vector2(0, -8), 5.0, Color(0.68, 0.95, 0.32))
			draw_circle(Vector2(4 * _facing, -3), 1.8, Color(1.0, 0.92, 0.25))
		Archetype.BRUTE:
			var bark := Color.WHITE if flash else (Color(0.92, 0.38, 0.24) if telegraph else Color(0.36, 0.24, 0.18))
			var rect := Rect2(-18, -22, 36, 30)
			draw_rect(rect, bark)
			draw_rect(rect, OUTLINE, false, 2.4)
			draw_circle(Vector2(-14, -18), 7.0, Color(0.24, 0.38, 0.20))
			draw_circle(Vector2(14, -18), 7.0, Color(0.24, 0.38, 0.20))
			draw_circle(Vector2(-5, -10), 2.2, Color(1.0, 0.32, 0.22))
			draw_circle(Vector2(5, -10), 2.2, Color(1.0, 0.32, 0.22))
		Archetype.WISP:
			var hover := sin(_anim_phase) * 4.0
			var glow := Color.WHITE if flash else (Color(1.4, 0.65, 0.45) if telegraph else Color(0.65, 1.25, 1.55))
			draw_circle(Vector2(0, -10 + hover), 13.0, Color(glow.r, glow.g, glow.b, 0.28))
			draw_circle(Vector2(0, -10 + hover), 8.5, glow)
			draw_arc(Vector2(0, -10 + hover), 8.5, 0.0, TAU, 14, OUTLINE, 1.8)
			draw_circle(Vector2(2 * _facing, -11 + hover), 2.0, Color.WHITE)

	if telegraph:
		var font := ThemeDB.fallback_font
		if font != null:
			draw_string_outline(font, Vector2(-3, -28), "!", HORIZONTAL_ALIGNMENT_CENTER, -1, 16, 3, OUTLINE)
			draw_string(font, Vector2(-3, -28), "!", HORIZONTAL_ALIGNMENT_CENTER, -1, 16, Color(1.0, 0.35, 0.25))

	if hp < max_hp:
		var w := 28.0
		draw_rect(Rect2(-w * 0.5, -26, w, 4), Color(0.12, 0.09, 0.07, 0.85))
		draw_rect(Rect2(-w * 0.5, -26, w * clampf(hp / max_hp, 0.0, 1.0), 4), Color(0.92, 0.28, 0.25))

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_shadow_ellipse(center: Vector2, radii: Vector2, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in range(14):
		var a := float(i) / 14.0 * TAU
		pts.append(center + Vector2(cos(a) * radii.x, sin(a) * radii.y))
	draw_colored_polygon(pts, col)
