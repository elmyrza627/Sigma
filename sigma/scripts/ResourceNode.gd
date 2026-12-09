extends StaticBody2D
class_name ResourceNode

enum Kind { TREE, ROCK, BERRY, IRON, METEORITE }

@export var kind: int = Kind.TREE

var tile_pos: Vector2i = Vector2i.ZERO
var resource_type: String = "wood"
var max_hp: float = 60.0
var hp: float = 60.0
var yield_amount: int = 2
var regrow_duration: float = 34.0

var is_depleted: bool = false
var _regrow_timer: float = 0.0
var _shake_timer: float = 0.0
var _flash_timer: float = 0.0
var _deplete_anim: float = 0.0
var _pop_scale: float = 1.0
var _variant_seed: int = 0
var _glow_phase: float = 0.0

var _col_shape: CollisionShape2D = null
var game_state: GameState = null
var weather_system: WeatherSystem = null

const OUTLINE := Color(0.14, 0.11, 0.09)


func setup(node_kind: int, p_tile: Vector2i, p_gs: GameState = null, p_ws: WeatherSystem = null) -> void:
	kind = node_kind
	tile_pos = p_tile
	game_state = p_gs
	weather_system = p_ws
	_variant_seed = abs(p_tile.x * 73856093 ^ p_tile.y * 19349663)
	match kind:
		Kind.TREE:
			resource_type = "wood"
			max_hp = 64.0
			yield_amount = 3
			regrow_duration = 32.0
		Kind.ROCK:
			resource_type = "stone"
			max_hp = 72.0
			yield_amount = 3
			regrow_duration = 38.0
		Kind.BERRY:
			resource_type = "food"
			max_hp = 32.0
			yield_amount = 2
			regrow_duration = 26.0
		Kind.IRON:
			resource_type = "iron"
			max_hp = 96.0
			yield_amount = 2
			regrow_duration = 46.0
		Kind.METEORITE:
			resource_type = "iron"
			max_hp = 80.0
			yield_amount = 3
			regrow_duration = 9999.0
	hp = max_hp
	is_depleted = false


func _ready() -> void:
	add_to_group("resource_nodes")
	if kind == Kind.METEORITE:
		add_to_group("micro_events")
	collision_layer = 2
	collision_mask = 0
	_col_shape = CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = 16.0 if kind != Kind.BERRY else 12.0
	_col_shape.shape = circle
	add_child(_col_shape)

	if (kind == Kind.TREE or kind == Kind.BERRY) and weather_system != null:
		add_to_group("wind_sway")
		material = weather_system.create_wind_material(float(_variant_seed % 628) * 0.01)


func _process(delta: float) -> void:
	var dirty := false
	if kind == Kind.METEORITE and not is_depleted:
		_glow_phase += delta * 4.0
		dirty = true
	if _shake_timer > 0.0:
		_shake_timer = maxf(0.0, _shake_timer - delta)
		dirty = true
	if _flash_timer > 0.0:
		_flash_timer = maxf(0.0, _flash_timer - delta)
		dirty = true
	if _pop_scale < 1.0:
		_pop_scale = minf(1.0, _pop_scale + delta * 3.5)
		dirty = true

	if is_depleted:
		if _deplete_anim < 1.0:
			_deplete_anim = minf(1.0, _deplete_anim + delta * 3.2)
			dirty = true
		if kind == Kind.METEORITE:
			if _deplete_anim >= 1.0:
				queue_free()
				return
		else:
			_regrow_timer -= delta
			if _regrow_timer <= 0.0:
				_respawn()
				dirty = true

	if dirty:
		queue_redraw()


func take_hit(damage: float, vfx: VFXPool, audio: ProceduralAudio) -> Dictionary:
	if is_depleted:
		return {}

	hp -= damage
	_shake_timer = 0.16
	_flash_timer = 0.09

	var burst_col := Color(0.55, 0.36, 0.20)
	var sfx := "chop"
	match kind:
		Kind.TREE:
			burst_col = Color(0.62, 0.42, 0.24)
			sfx = "chop"
		Kind.ROCK:
			burst_col = Color(0.65, 0.67, 0.68)
			sfx = "mine"
		Kind.BERRY:
			burst_col = Color(0.88, 0.24, 0.24)
			sfx = "forage"
		Kind.IRON:
			burst_col = Color(0.55, 0.72, 0.85)
			sfx = "mine"
		Kind.METEORITE:
			burst_col = Color(1.4, 0.78, 0.32)
			sfx = "mine"

	if audio != null:
		audio.play_sfx(sfx)
	if vfx != null:
		vfx.spawn_burst(global_position + Vector2(0, -10), burst_col, 7, 100.0, 3.8, 0.32)
		if kind in [Kind.ROCK, Kind.IRON, Kind.METEORITE]:
			var spark_col := Color(1.5, 0.85, 0.35, 1.0) if kind == Kind.METEORITE else Color(1.4, 1.25, 0.85, 1.0)
			vfx.spawn_gpu_sparks(global_position + Vector2(0, -10), spark_col)

	var result := {"hit": true, "depleted": false, "type": resource_type, "amount": 0, "bonus_stone": 0}
	if hp <= 0.0:
		is_depleted = true
		_deplete_anim = 0.0
		_regrow_timer = regrow_duration
		if _col_shape != null:
			_col_shape.set_deferred("disabled", true)
		var amt := yield_amount
		if game_state != null:
			if kind == Kind.IRON and game_state.has_perk("rich_veins"):
				amt += 1
			elif (kind == Kind.TREE or kind == Kind.BERRY) and game_state.has_perk("forager_eye"):
				amt += 1
		result["depleted"] = true
		result["amount"] = amt
		if kind == Kind.METEORITE:
			result["bonus_stone"] = 4
		if vfx != null:
			vfx.spawn_burst(global_position + Vector2(0, -12), burst_col, 14, 130.0, 4.5, 0.45)
			if kind == Kind.TREE:
				vfx.spawn_burst(global_position + Vector2(0, -24), Color(0.24, 0.48, 0.24), 10, 95.0, 5.0, 0.5)
	queue_redraw()
	return result


func _respawn() -> void:
	is_depleted = false
	hp = max_hp
	_deplete_anim = 0.0
	_pop_scale = 0.2
	if _col_shape != null:
		_col_shape.set_deferred("disabled", false)
	queue_redraw()


func _get_shadow_col() -> Color:
	var a := 0.30
	if game_state != null and game_state.is_night:
		a *= 0.55
	if weather_system != null and weather_system.is_overcast_or_snow():
		a *= 0.65
	return Color(0.05, 0.07, 0.05, a)


func _draw() -> void:
	var shake_off := Vector2.ZERO
	if _shake_timer > 0.0:
		shake_off = Vector2(sin(_shake_timer * 70.0) * 4.0, 0.0)

	if is_depleted:
		var fade := 1.0 - _deplete_anim
		if kind == Kind.TREE:
			if fade > 0.05:
				draw_set_transform(shake_off, _deplete_anim * 1.15, Vector2(1.0, fade))
				_draw_tree(false)
				draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			_draw_shadow_ellipse(Vector2(0, 4), Vector2(11, 5), _get_shadow_col())
			draw_circle(Vector2(0, 1), 8.0, Color(0.45, 0.29, 0.17))
			draw_arc(Vector2(0, 1), 8.0, 0.0, TAU, 16, OUTLINE, 2.0)
			draw_circle(Vector2(0, 0), 5.0, Color(0.76, 0.61, 0.41))
		else:
			if fade > 0.05:
				draw_set_transform(Vector2.ZERO, 0.0, Vector2(fade, fade))
				_draw_kind(false)
				draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			else:
				_draw_shadow_ellipse(Vector2(0, 4), Vector2(9, 4), Color(0.18, 0.24, 0.15, 0.35))
		return

	draw_set_transform(shake_off, 0.0, Vector2(_pop_scale, _pop_scale))
	_draw_kind(_flash_timer > 0.0)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_kind(flash: bool) -> void:
	match kind:
		Kind.TREE:
			_draw_tree(flash)
		Kind.ROCK:
			_draw_rock(flash)
		Kind.BERRY:
			_draw_berry(flash)
		Kind.IRON:
			_draw_iron(flash)
		Kind.METEORITE:
			_draw_meteorite(flash)


func _draw_tree(flash: bool) -> void:
	_draw_shadow_ellipse(Vector2(0, 8), Vector2(18, 7), _get_shadow_col())
	var trunk_col := Color.WHITE if flash else Color(0.44, 0.28, 0.17)
	var trunk_rect := Rect2(-5, -8, 10, 16)
	draw_rect(trunk_rect, trunk_col)
	draw_rect(trunk_rect, OUTLINE, false, 2.0)

	var c1 := Color.WHITE if flash else Color(0.18, 0.39, 0.21)
	var c2 := Color.WHITE if flash else Color(0.24, 0.49, 0.26)
	var c3 := Color.WHITE if flash else Color(0.31, 0.58, 0.31)

	var tiers := [
		[PackedVector2Array([Vector2(0, -34), Vector2(-20, -4), Vector2(20, -4)]), c1],
		[PackedVector2Array([Vector2(0, -48), Vector2(-16, -18), Vector2(16, -18)]), c2],
		[PackedVector2Array([Vector2(0, -60), Vector2(-11, -33), Vector2(11, -33)]), c3],
	]
	for t in tiers:
		var pts: PackedVector2Array = t[0]
		var col: Color = t[1]
		draw_colored_polygon(pts, col)
		var closed := PackedVector2Array([pts[0], pts[1], pts[2], pts[0]])
		draw_polyline(closed, OUTLINE, 2.0, true)


func _draw_rock(flash: bool) -> void:
	_draw_shadow_ellipse(Vector2(0, 7), Vector2(17, 7), _get_shadow_col())
	var base := Color.WHITE if flash else Color(0.52, 0.55, 0.57)
	var light := Color.WHITE if flash else Color(0.68, 0.71, 0.72)
	var poly := PackedVector2Array([
		Vector2(-15, 4), Vector2(-13, -8), Vector2(-4, -14),
		Vector2(8, -12), Vector2(15, -3), Vector2(14, 6), Vector2(0, 8)
	])
	draw_colored_polygon(poly, base)
	var facet := PackedVector2Array([
		Vector2(-11, -6), Vector2(-4, -12), Vector2(6, -10), Vector2(1, -2), Vector2(-8, -1)
	])
	draw_colored_polygon(facet, light)
	var closed := poly.duplicate()
	closed.append(poly[0])
	draw_polyline(closed, OUTLINE, 2.0, true)


func _draw_berry(flash: bool) -> void:
	_draw_shadow_ellipse(Vector2(0, 6), Vector2(15, 6), _get_shadow_col())
	var leaf1 := Color.WHITE if flash else Color(0.22, 0.46, 0.22)
	var leaf2 := Color.WHITE if flash else Color(0.30, 0.56, 0.27)
	var blobs := [Vector2(-7, -2), Vector2(7, -1), Vector2(0, -8)]
	for b in blobs:
		draw_circle(b, 10.0, leaf1)
		draw_arc(b, 10.0, 0.0, TAU, 16, OUTLINE, 2.0)
	draw_circle(Vector2(0, -5), 9.0, leaf2)

	var berry_col := Color.WHITE if flash else Color(0.88, 0.19, 0.22)
	var berries := [Vector2(-6, -4), Vector2(4, -7), Vector2(6, 0), Vector2(-1, 1), Vector2(-4, -10)]
	for bp in berries:
		draw_circle(bp, 3.2, berry_col)
		draw_arc(bp, 3.2, 0.0, TAU, 10, OUTLINE, 1.3)


func _draw_iron(flash: bool) -> void:
	_draw_shadow_ellipse(Vector2(0, 7), Vector2(18, 7), _get_shadow_col())
	var base := Color.WHITE if flash else Color(0.27, 0.30, 0.35)
	var ore := Color.WHITE if flash else Color(0.54, 0.76, 0.90)
	var poly := PackedVector2Array([
		Vector2(-16, 4), Vector2(-14, -9), Vector2(-3, -16),
		Vector2(10, -13), Vector2(16, -2), Vector2(14, 6), Vector2(-2, 8)
	])
	draw_colored_polygon(poly, base)
	var flecks := [
		PackedVector2Array([Vector2(-8, -7), Vector2(-3, -12), Vector2(1, -6)]),
		PackedVector2Array([Vector2(4, -6), Vector2(10, -8), Vector2(9, -1)]),
		PackedVector2Array([Vector2(-6, 1), Vector2(1, -1), Vector2(0, 4)]),
	]
	for f in flecks:
		draw_colored_polygon(f, ore)
	var closed := poly.duplicate()
	closed.append(poly[0])
	draw_polyline(closed, OUTLINE, 2.0, true)


func _draw_meteorite(flash: bool) -> void:
	_draw_shadow_ellipse(Vector2(0, 8), Vector2(21, 8), _get_shadow_col())
	var pulse := 0.85 + 0.15 * sin(_glow_phase)
	draw_circle(Vector2(0, -4), 24.0, Color(1.0, 0.45, 0.15, 0.18 * pulse))
	var base := Color.WHITE if flash else Color(0.24, 0.20, 0.25)
	var seam := Color.WHITE if flash else Color(1.5 * pulse, 0.78 * pulse, 0.26 * pulse)
	var poly := PackedVector2Array([
		Vector2(-18, 4), Vector2(-16, -10), Vector2(-2, -18),
		Vector2(13, -12), Vector2(18, 0), Vector2(12, 8), Vector2(-4, 9)
	])
	draw_colored_polygon(poly, base)
	draw_line(Vector2(-10, -8), Vector2(4, -2), seam, 3.0)
	draw_line(Vector2(2, -11), Vector2(10, 2), seam, 2.5)
	var closed := poly.duplicate()
	closed.append(poly[0])
	draw_polyline(closed, OUTLINE, 2.2, true)


func _draw_shadow_ellipse(center: Vector2, radii: Vector2, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in range(16):
		var a := float(i) / 16.0 * TAU
		pts.append(center + Vector2(cos(a) * radii.x, sin(a) * radii.y))
	draw_colored_polygon(pts, col)
