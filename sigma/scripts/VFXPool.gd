extends Node2D
class_name VFXPool

const MAX_PARTICLES: int = 280
const MAX_SLASHES: int = 16
const MAX_CALLOUTS: int = 40
const MAX_FOOTPRINTS: int = 96

var camera: Camera2D = null

var _trauma: float = 0.0
var _hitstop_timer: float = 0.0

# Pre-allocated particle pool
var _p_active: PackedByteArray
var _p_pos: PackedVector2Array
var _p_vel: PackedVector2Array
var _p_life: PackedFloat32Array
var _p_max_life: PackedFloat32Array
var _p_size: PackedFloat32Array
var _p_color: PackedColorArray
var _p_gravity: PackedFloat32Array
var _p_cursor: int = 0

# Pre-allocated slash arc pool
var _s_active: PackedByteArray
var _s_pos: PackedVector2Array
var _s_angle: PackedFloat32Array
var _s_radius: PackedFloat32Array
var _s_arc: PackedFloat32Array
var _s_life: PackedFloat32Array
var _s_max_life: PackedFloat32Array
var _s_color: PackedColorArray
var _s_cursor: int = 0

# Pre-allocated floating text pool
var _c_active: PackedByteArray
var _c_pos: PackedVector2Array
var _c_vel: PackedVector2Array
var _c_life: PackedFloat32Array
var _c_max_life: PackedFloat32Array
var _c_text: Array[String] = []
var _c_color: PackedColorArray
var _c_cursor: int = 0

# Pre-allocated snow footprint pool
var _f_active: PackedByteArray
var _f_pos: PackedVector2Array
var _f_angle: PackedFloat32Array
var _f_life: PackedFloat32Array
var _f_max_life: PackedFloat32Array
var _f_cursor: int = 0

# GPUParticles2D emitters
var _hearth_embers_gpu: GPUParticles2D = null
var _spark_gpu: GPUParticles2D = null
var _spark_tex: ImageTexture = null


func _ready() -> void:
	z_index = 50
	_p_active.resize(MAX_PARTICLES)
	_p_pos.resize(MAX_PARTICLES)
	_p_vel.resize(MAX_PARTICLES)
	_p_life.resize(MAX_PARTICLES)
	_p_max_life.resize(MAX_PARTICLES)
	_p_size.resize(MAX_PARTICLES)
	_p_color.resize(MAX_PARTICLES)
	_p_gravity.resize(MAX_PARTICLES)

	_s_active.resize(MAX_SLASHES)
	_s_pos.resize(MAX_SLASHES)
	_s_angle.resize(MAX_SLASHES)
	_s_radius.resize(MAX_SLASHES)
	_s_arc.resize(MAX_SLASHES)
	_s_life.resize(MAX_SLASHES)
	_s_max_life.resize(MAX_SLASHES)
	_s_color.resize(MAX_SLASHES)

	_c_active.resize(MAX_CALLOUTS)
	_c_pos.resize(MAX_CALLOUTS)
	_c_vel.resize(MAX_CALLOUTS)
	_c_life.resize(MAX_CALLOUTS)
	_c_max_life.resize(MAX_CALLOUTS)
	_c_text.resize(MAX_CALLOUTS)
	_c_color.resize(MAX_CALLOUTS)
	for i in range(MAX_CALLOUTS):
		_c_text[i] = ""

	_f_active.resize(MAX_FOOTPRINTS)
	_f_pos.resize(MAX_FOOTPRINTS)
	_f_angle.resize(MAX_FOOTPRINTS)
	_f_life.resize(MAX_FOOTPRINTS)
	_f_max_life.resize(MAX_FOOTPRINTS)

	_setup_gpu_emitters()


func _setup_gpu_emitters() -> void:
	_spark_tex = _make_spark_texture()

	_hearth_embers_gpu = GPUParticles2D.new()
	_hearth_embers_gpu.amount = 22
	_hearth_embers_gpu.lifetime = 1.6
	_hearth_embers_gpu.position = GameState.HEARTH_CENTER + Vector2(0, -10)
	_hearth_embers_gpu.texture = _spark_tex
	_hearth_embers_gpu.emitting = true
	var em_mat := ParticleProcessMaterial.new()
	em_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	em_mat.emission_sphere_radius = 16.0
	em_mat.direction = Vector3(0.0, -1.0, 0.0)
	em_mat.spread = 28.0
	em_mat.initial_velocity_min = 24.0
	em_mat.initial_velocity_max = 56.0
	em_mat.gravity = Vector3(0.0, -18.0, 0.0)
	em_mat.scale_min = 0.6
	em_mat.scale_max = 1.2
	em_mat.color = Color(1.5, 0.85, 0.30, 0.90)
	_hearth_embers_gpu.process_material = em_mat
	add_child(_hearth_embers_gpu)

	_spark_gpu = GPUParticles2D.new()
	_spark_gpu.amount = 18
	_spark_gpu.lifetime = 0.32
	_spark_gpu.one_shot = true
	_spark_gpu.explosiveness = 0.92
	_spark_gpu.texture = _spark_tex
	_spark_gpu.emitting = false
	var sp_mat := ParticleProcessMaterial.new()
	sp_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	sp_mat.emission_sphere_radius = 4.0
	sp_mat.direction = Vector3(0.0, -1.0, 0.0)
	sp_mat.spread = 180.0
	sp_mat.initial_velocity_min = 95.0
	sp_mat.initial_velocity_max = 190.0
	sp_mat.gravity = Vector3(0.0, 260.0, 0.0)
	sp_mat.scale_min = 0.7
	sp_mat.scale_max = 1.3
	sp_mat.color = Color(1.5, 1.15, 0.55, 1.0)
	_spark_gpu.process_material = sp_mat
	add_child(_spark_gpu)


func _make_spark_texture() -> ImageTexture:
	var img := Image.create(6, 6, false, Image.FORMAT_RGBA8)
	var center := Vector2(3.0, 3.0)
	for y in range(6):
		for x in range(6):
			var d := Vector2(x + 0.5, y + 0.5).distance_to(center) / 3.0
			var a := clampf(1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a * a))
	return ImageTexture.create_from_image(img)


func clear_all() -> void:
	_p_active.fill(0)
	_s_active.fill(0)
	_c_active.fill(0)
	_f_active.fill(0)
	_trauma = 0.0
	_hitstop_timer = 0.0
	queue_redraw()


func trigger_hitstop(duration: float) -> void:
	_hitstop_timer = maxf(_hitstop_timer, duration)


func is_hitstopped() -> bool:
	return _hitstop_timer > 0.0


func add_trauma(amount: float) -> void:
	_trauma = clampf(_trauma + amount, 0.0, 1.0)


func update_effects(delta: float) -> void:
	if _hitstop_timer > 0.0:
		_hitstop_timer = maxf(0.0, _hitstop_timer - delta)

	if camera != null:
		if _trauma > 0.0:
			var shake := _trauma * _trauma
			camera.offset = Vector2(
				randf_range(-1.0, 1.0) * 14.0 * shake,
				randf_range(-1.0, 1.0) * 14.0 * shake
			)
			_trauma = maxf(0.0, _trauma - delta * 2.2)
		else:
			camera.offset = Vector2.ZERO

	var any_active := false

	for i in range(MAX_PARTICLES):
		if _p_active[i] == 1:
			any_active = true
			_p_life[i] += delta
			if _p_life[i] >= _p_max_life[i]:
				_p_active[i] = 0
			else:
				_p_vel[i].y += _p_gravity[i] * delta
				_p_vel[i] *= (1.0 - minf(1.0, delta * 3.5))
				_p_pos[i] += _p_vel[i] * delta

	for i in range(MAX_SLASHES):
		if _s_active[i] == 1:
			any_active = true
			_s_life[i] += delta
			if _s_life[i] >= _s_max_life[i]:
				_s_active[i] = 0

	for i in range(MAX_CALLOUTS):
		if _c_active[i] == 1:
			any_active = true
			_c_life[i] += delta
			if _c_life[i] >= _c_max_life[i]:
				_c_active[i] = 0
			else:
				_c_pos[i] += _c_vel[i] * delta
				_c_vel[i].y *= (1.0 - minf(1.0, delta * 2.0))

	for i in range(MAX_FOOTPRINTS):
		if _f_active[i] == 1:
			any_active = true
			_f_life[i] += delta
			if _f_life[i] >= _f_max_life[i]:
				_f_active[i] = 0

	if any_active:
		queue_redraw()


func spawn_burst(pos: Vector2, color: Color, count: int = 8, speed: float = 110.0, size: float = 4.0, life: float = 0.35, gravity: float = 180.0) -> void:
	for _k in range(count):
		var idx := _p_cursor
		_p_cursor = (_p_cursor + 1) % MAX_PARTICLES
		var ang := randf() * TAU
		var spd := randf_range(speed * 0.45, speed * 1.15)
		_p_active[idx] = 1
		_p_pos[idx] = pos + Vector2(randf_range(-4.0, 4.0), randf_range(-4.0, 4.0))
		_p_vel[idx] = Vector2(cos(ang) * spd, sin(ang) * spd - 20.0)
		_p_life[idx] = 0.0
		_p_max_life[idx] = randf_range(life * 0.75, life * 1.25)
		_p_size[idx] = randf_range(size * 0.7, size * 1.3)
		_p_color[idx] = color
		_p_gravity[idx] = gravity
	queue_redraw()


func spawn_gpu_sparks(pos: Vector2, hdr_color: Color = Color(1.5, 1.15, 0.55, 1.0)) -> void:
	if _spark_gpu == null:
		return
	_spark_gpu.position = pos
	var mat := _spark_gpu.process_material as ParticleProcessMaterial
	if mat != null:
		mat.color = hdr_color
	_spark_gpu.restart()
	_spark_gpu.emitting = true


func spawn_footprint(pos: Vector2, move_angle: float) -> void:
	var idx := _f_cursor
	_f_cursor = (_f_cursor + 1) % MAX_FOOTPRINTS
	_f_active[idx] = 1
	_f_pos[idx] = pos
	_f_angle[idx] = move_angle
	_f_life[idx] = 0.0
	_f_max_life[idx] = 7.0
	queue_redraw()


func spawn_slash(pos: Vector2, angle: float, radius: float, arc_span: float, color: Color) -> void:
	var idx := _s_cursor
	_s_cursor = (_s_cursor + 1) % MAX_SLASHES
	_s_active[idx] = 1
	_s_pos[idx] = pos
	_s_angle[idx] = angle
	_s_radius[idx] = radius
	_s_arc[idx] = arc_span
	_s_life[idx] = 0.0
	_s_max_life[idx] = 0.16
	_s_color[idx] = color
	queue_redraw()


func spawn_callout(pos: Vector2, text: String, color: Color = Color(1.0, 0.96, 0.85)) -> void:
	var idx := _c_cursor
	_c_cursor = (_c_cursor + 1) % MAX_CALLOUTS
	_c_active[idx] = 1
	_c_pos[idx] = pos + Vector2(randf_range(-8.0, 8.0), -10.0)
	_c_vel[idx] = Vector2(randf_range(-10.0, 10.0), -42.0)
	_c_life[idx] = 0.0
	_c_max_life[idx] = 0.85
	_c_text[idx] = text
	_c_color[idx] = color
	queue_redraw()


func _draw() -> void:
	for i in range(MAX_FOOTPRINTS):
		if _f_active[i] == 1:
			var t := 1.0 - (_f_life[i] / _f_max_life[i])
			var c := Color(0.55, 0.66, 0.78, 0.42 * t)
			var dir := Vector2.from_angle(_f_angle[i])
			var perp := Vector2(-dir.y, dir.x)
			draw_circle(_f_pos[i] + perp * 3.5, 2.4, c)
			draw_circle(_f_pos[i] - perp * 3.5 - dir * 3.0, 2.4, c)

	for i in range(MAX_PARTICLES):
		if _p_active[i] == 1:
			var t := 1.0 - (_p_life[i] / _p_max_life[i])
			var c := _p_color[i]
			c.a *= t
			var r := _p_size[i] * (0.4 + 0.6 * t)
			draw_circle(_p_pos[i], r, c)

	for i in range(MAX_SLASHES):
		if _s_active[i] == 1:
			var t := 1.0 - (_s_life[i] / _s_max_life[i])
			var c := _s_color[i]
			c.a *= t * 0.9
			var half_arc := _s_arc[i] * 0.5
			draw_arc(
				_s_pos[i],
				_s_radius[i],
				_s_angle[i] - half_arc,
				_s_angle[i] + half_arc,
				18,
				c,
				5.0 * t + 1.5,
				true
			)

	var font := ThemeDB.fallback_font
	if font != null:
		for i in range(MAX_CALLOUTS):
			if _c_active[i] == 1:
				var t := 1.0 - (_c_life[i] / _c_max_life[i])
				var c := _c_color[i]
				c.a *= clampf(t * 1.4, 0.0, 1.0)
				var outline_c := Color(0.12, 0.09, 0.07, c.a)
				draw_string_outline(font, _c_pos[i], _c_text[i], HORIZONTAL_ALIGNMENT_CENTER, -1, 15, 3, outline_c)
				draw_string(font, _c_pos[i], _c_text[i], HORIZONTAL_ALIGNMENT_CENTER, -1, 15, c)
