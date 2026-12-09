extends CharacterBody2D
class_name Wildlife

enum Species { RABBIT, DEER, GOLDEN_STAG }

const OUTLINE := Color(0.14, 0.11, 0.09)
const SHADOW := Color(0.05, 0.07, 0.05, 0.28)

var species: int = Species.RABBIT
var max_hp: float = 20.0
var hp: float = 20.0
var food_yield: int = 2
var move_speed: float = 95.0
var flee_speed: float = 235.0

var game_state: GameState = null
var vfx: VFXPool = null
var audio: ProceduralAudio = null

var _state: String = "GRAZE" # GRAZE, WANDER, FLEE, DEAD
var _state_timer: float = 2.0
var _target_pos: Vector2 = Vector2.ZERO
var _flee_dir: Vector2 = Vector2.RIGHT
var _startle_timer: float = 0.0
var _flash_timer: float = 0.0
var _hop_phase: float = 0.0
var _death_fade: float = 1.0
var _facing: float = 1.0


func setup(p_species: int, p_gs: GameState, p_vfx: VFXPool, p_audio: ProceduralAudio) -> void:
	species = p_species
	game_state = p_gs
	vfx = p_vfx
	audio = p_audio
	if species == Species.RABBIT:
		max_hp = 18.0
		food_yield = 2
		move_speed = 88.0
		flee_speed = 230.0
	elif species == Species.GOLDEN_STAG:
		max_hp = 48.0
		food_yield = 8
		move_speed = 135.0
		flee_speed = 310.0
	else:
		max_hp = 38.0
		food_yield = 4
		move_speed = 105.0
		flee_speed = 260.0
	hp = max_hp


func _ready() -> void:
	add_to_group("wildlife")
	collision_layer = 16
	collision_mask = 1 | 4
	var cs := CollisionShape2D.new()
	var c := CircleShape2D.new()
	c.radius = 10.0 if species == Species.RABBIT else 14.0
	cs.shape = c
	add_child(cs)
	_pick_plot_wander_target()


func is_dead() -> bool:
	return _state == "DEAD"


func _physics_process(delta: float) -> void:
	if game_state != null and game_state.mode != GameState.Mode.PLAYING:
		return

	if _flash_timer > 0.0:
		_flash_timer = maxf(0.0, _flash_timer - delta)
	if _startle_timer > 0.0:
		_startle_timer = maxf(0.0, _startle_timer - delta)

	if _state == "DEAD":
		_death_fade = maxf(0.0, _death_fade - delta * 3.0)
		queue_redraw()
		if _death_fade <= 0.0:
			queue_free()
		return

	# Flee if night falls
	if game_state != null and game_state.is_night and _state != "FLEE":
		_startle_away_from(GameState.HEARTH_CENTER)

	# Check player proximity
	if _state != "FLEE":
		var players := get_tree().get_nodes_in_group("player")
		if not players.is_empty():
			var p: Node2D = players[0]
			if p.global_position.distance_to(global_position) < 112.0:
				_startle_away_from(p.global_position)

	match _state:
		"GRAZE":
			velocity = Vector2.ZERO
			_state_timer -= delta
			if _state_timer <= 0.0:
				_state = "WANDER"
				_state_timer = randf_range(2.2, 4.0)
				_pick_plot_wander_target()
		"WANDER":
			var to_t := _target_pos - global_position
			if to_t.length() < 16.0 or _state_timer <= 0.0:
				_state = "GRAZE"
				_state_timer = randf_range(2.0, 3.8)
				velocity = Vector2.ZERO
			else:
				velocity = to_t.normalized() * move_speed
				_facing = 1.0 if velocity.x >= 0.0 else -1.0
				_hop_phase += delta * 10.0
				_state_timer -= delta
		"FLEE":
			velocity = _flee_dir * flee_speed
			_facing = 1.0 if velocity.x >= 0.0 else -1.0
			_hop_phase += delta * 16.0
			if position.x < -30 or position.x > GameState.WORLD_WIDTH + 30 or position.y < -30 or position.y > GameState.WORLD_HEIGHT + 30:
				queue_free()
				return

	move_and_slide()
	queue_redraw()


func _pick_plot_wander_target() -> void:
	var ts := float(GameState.TILE_SIZE)
	var x := randf_range((GameState.PLOT_MIN_X + 1) * ts, GameState.PLOT_MAX_X * ts)
	var y := randf_range((GameState.PLOT_MIN_Y + 1) * ts, GameState.PLOT_MAX_Y * ts)
	_target_pos = Vector2(x, y)
	if _target_pos.distance_to(GameState.HEARTH_CENTER) < 90.0:
		_target_pos += Vector2(110.0, 0.0)


func _startle_away_from(threat_pos: Vector2) -> void:
	if _state == "FLEE" or _state == "DEAD":
		return
	_state = "FLEE"
	_startle_timer = 0.85
	_flee_dir = (global_position - threat_pos).normalized()
	if _flee_dir.length() < 0.1:
		_flee_dir = Vector2.RIGHT
	if audio != null:
		audio.play_sfx("startle")


func take_hit(damage: float, dir: Vector2) -> void:
	if _state == "DEAD":
		return
	hp -= damage
	_flash_timer = 0.12
	_startle_away_from(global_position - dir * 20.0)
	if vfx != null:
		vfx.spawn_burst(global_position, Color(0.90, 0.32, 0.28), 6, 85.0, 3.2, 0.28)
	if hp <= 0.0:
		_state = "DEAD"
		if game_state != null:
			game_state.add_resource("food", food_yield)
			game_state.add_score(150 if species == Species.GOLDEN_STAG else 25)
		if audio != null:
			audio.play_sfx("wildlife_harvest")
		if vfx != null:
			vfx.spawn_burst(global_position, Color(1.4, 1.15, 0.45) if species == Species.GOLDEN_STAG else Color(0.95, 0.45, 0.35), 10, 110.0, 4.0, 0.4)
			vfx.spawn_callout(global_position + Vector2(0, -16), "+%d Food" % food_yield, Color(1.0, 0.62, 0.52))
	else:
		if audio != null:
			audio.play_sfx("hit")


func _draw() -> void:
	if _state == "DEAD":
		draw_set_transform(Vector2.ZERO, 0.0, Vector2(_death_fade, _death_fade))

	var hop := absf(sin(_hop_phase)) * (4.0 if _state != "GRAZE" else 0.0)
	_draw_ellipse(Vector2(0, 7), Vector2(10 if species == Species.RABBIT else 14, 5), SHADOW)

	var flash := _flash_timer > 0.0
	if species == Species.RABBIT:
		var fur := Color.WHITE if flash else Color(0.76, 0.68, 0.58)
		var body_p := Vector2(0, -hop)
		draw_circle(body_p, 8.0, fur)
		draw_arc(body_p, 8.0, 0.0, TAU, 14, OUTLINE, 1.8)
		draw_circle(body_p + Vector2(6 * _facing, -5), 5.5, fur)
		draw_arc(body_p + Vector2(6 * _facing, -5), 5.5, 0.0, TAU, 12, OUTLINE, 1.8)
		# Ears
		draw_line(body_p + Vector2(4 * _facing, -9), body_p + Vector2(2 * _facing, -17), fur, 3.2)
		draw_line(body_p + Vector2(7 * _facing, -9), body_p + Vector2(7 * _facing, -16), fur, 3.0)
		draw_circle(body_p + Vector2(-7 * _facing, 1), 3.0, Color.WHITE)
		draw_circle(body_p + Vector2(8 * _facing, -5), 1.3, OUTLINE)
	else:
		var is_golden := (species == Species.GOLDEN_STAG)
		var coat := Color.WHITE if flash else (Color(1.42, 1.12, 0.36) if is_golden else Color(0.64, 0.44, 0.28))
		var body_p := Vector2(0, -4 - hop)
		if is_golden:
			draw_circle(body_p, 18.0, Color(1.0, 0.85, 0.30, 0.20))
		# Legs
		draw_line(body_p + Vector2(-6, 4), Vector2(-7, 8), OUTLINE, 2.5)
		draw_line(body_p + Vector2(6, 4), Vector2(7, 8), OUTLINE, 2.5)
		# Body
		_draw_ellipse(body_p, Vector2(13, 8), coat)
		# Head & neck
		var head_p := body_p + Vector2(11 * _facing, -8)
		draw_line(body_p + Vector2(6 * _facing, -2), head_p, coat, 5.0)
		draw_circle(head_p, 5.5, coat)
		draw_arc(head_p, 5.5, 0.0, TAU, 12, OUTLINE, 1.8)
		# Antlers
		var antler_c := Color(1.5, 1.35, 0.65) if is_golden else Color(0.84, 0.76, 0.62)
		draw_line(head_p + Vector2(0, -5), head_p + Vector2(-3 * _facing, -13), antler_c, 2.0)
		draw_line(head_p + Vector2(-1 * _facing, -9), head_p + Vector2(4 * _facing, -12), antler_c, 1.8)
		draw_circle(head_p + Vector2(2 * _facing, -1), 1.3, OUTLINE)

	# Startle "!" indicator
	if _startle_timer > 0.0:
		var font := ThemeDB.fallback_font
		if font != null:
			draw_string_outline(font, Vector2(-3, -26 - hop), "!", HORIZONTAL_ALIGNMENT_CENTER, -1, 16, 3, OUTLINE)
			draw_string(font, Vector2(-3, -26 - hop), "!", HORIZONTAL_ALIGNMENT_CENTER, -1, 16, Color(1.0, 0.88, 0.25))

	if _state == "DEAD":
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_ellipse(center: Vector2, radii: Vector2, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in range(14):
		var a := float(i) / 14.0 * TAU
		pts.append(center + Vector2(cos(a) * radii.x, sin(a) * radii.y))
	draw_colored_polygon(pts, col)
