extends Node
class_name WeatherSystem

enum Season { SPRING, SUMMER, AUTUMN, WINTER }
enum Weather { CLEAR, RAINFALL, DROUGHT, HEAVY_SNOW }

signal weather_changed(season_name: String, weather_name: String, modifier_text: String)

var current_season: int = Season.SPRING
var current_weather: int = Weather.CLEAR

var _overlay_layer: CanvasLayer = null
var _overlay_draw: Control = null
var _rain_gpu: GPUParticles2D = null
var _snow_gpu: GPUParticles2D = null
var _wind_shader: Shader = null

# Visual dust motes for Drought
var _motes: Array[Vector2] = []
var _mote_phases: Array[float] = []


func _ready() -> void:
	_overlay_layer = CanvasLayer.new()
	_overlay_layer.layer = 5
	add_child(_overlay_layer)

	_overlay_draw = _WeatherOverlayDraw.new()
	_overlay_draw.weather_system = self
	_overlay_draw.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay_draw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_layer.add_child(_overlay_draw)

	_setup_gpu_particles()
	_init_motes()
	_build_wind_shader()


func _build_wind_shader() -> void:
	_wind_shader = Shader.new()
	_wind_shader.code = """
shader_type canvas_item;
uniform float wind_strength : hint_range(0.0, 12.0) = 1.6;
uniform float wind_speed : hint_range(0.5, 8.0) = 2.0;
uniform float phase_offset = 0.0;

void vertex() {
	float height_weight = clamp((-VERTEX.y) / 56.0, 0.0, 1.0);
	float sway = sin(TIME * wind_speed + phase_offset) + 0.35 * sin(TIME * wind_speed * 2.3 + phase_offset * 1.7);
	VERTEX.x += sway * wind_strength * height_weight * height_weight;
}
"""


func create_wind_material(phase_offset: float) -> ShaderMaterial:
	if _wind_shader == null:
		_build_wind_shader()
	var mat := ShaderMaterial.new()
	mat.shader = _wind_shader
	mat.set_shader_parameter("phase_offset", phase_offset)
	mat.set_shader_parameter("wind_strength", get_wind_strength())
	mat.set_shader_parameter("wind_speed", get_wind_speed())
	return mat


func _setup_gpu_particles() -> void:
	# Rain GPUParticles2D
	_rain_gpu = GPUParticles2D.new()
	_rain_gpu.amount = 160
	_rain_gpu.lifetime = 1.15
	_rain_gpu.preprocess = 0.8
	_rain_gpu.position = Vector2(680, -20)
	_rain_gpu.emitting = false
	_rain_gpu.texture = _make_rain_texture()
	var rain_mat := ParticleProcessMaterial.new()
	rain_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	rain_mat.emission_box_extents = Vector3(760, 10, 1)
	rain_mat.direction = Vector3(-0.28, 1.0, 0.0)
	rain_mat.spread = 4.0
	rain_mat.initial_velocity_min = 640.0
	rain_mat.initial_velocity_max = 780.0
	rain_mat.gravity = Vector3.ZERO
	rain_mat.color = Color(0.76, 0.88, 1.0, 0.48)
	_rain_gpu.process_material = rain_mat
	_overlay_layer.add_child(_rain_gpu)

	# Snow GPUParticles2D
	_snow_gpu = GPUParticles2D.new()
	_snow_gpu.amount = 140
	_snow_gpu.lifetime = 4.5
	_snow_gpu.preprocess = 2.0
	_snow_gpu.position = Vector2(720, -20)
	_snow_gpu.emitting = false
	_snow_gpu.texture = _make_snow_texture()
	var snow_mat := ParticleProcessMaterial.new()
	snow_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	snow_mat.emission_box_extents = Vector3(820, 10, 1)
	snow_mat.direction = Vector3(-0.42, 1.0, 0.0)
	snow_mat.spread = 16.0
	snow_mat.initial_velocity_min = 135.0
	snow_mat.initial_velocity_max = 215.0
	snow_mat.gravity = Vector3(-18, 12, 0)
	snow_mat.scale_min = 0.7
	snow_mat.scale_max = 1.5
	snow_mat.color = Color(0.96, 0.98, 1.0, 0.78)
	_snow_gpu.process_material = snow_mat
	_overlay_layer.add_child(_snow_gpu)


func _make_rain_texture() -> ImageTexture:
	var img := Image.create(4, 18, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in range(18):
		var a := sin(PI * float(y) / 17.0)
		img.set_pixel(1, y, Color(1, 1, 1, a))
		img.set_pixel(2, y, Color(1, 1, 1, a * 0.8))
	return ImageTexture.create_from_image(img)


func _make_snow_texture() -> ImageTexture:
	var img := Image.create(6, 6, false, Image.FORMAT_RGBA8)
	var center := Vector2(3.0, 3.0)
	for y in range(6):
		for x in range(6):
			var d := Vector2(x + 0.5, y + 0.5).distance_to(center) / 3.0
			var a := clampf(1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	return ImageTexture.create_from_image(img)


func _init_motes() -> void:
	_motes.clear()
	_mote_phases.clear()
	for i in range(45):
		_motes.append(Vector2(randf() * 1280.0, randf() * 720.0))
		_mote_phases.append(randf() * TAU)


func reset_for_day(day: int) -> void:
	current_season = (day - 1) % 4
	if day == 1:
		current_weather = Weather.CLEAR
	else:
		current_weather = _pick_weighted_weather(current_season)
	_apply_weather_visuals()
	weather_changed.emit(get_season_name(), get_weather_name(), get_modifier_text())


func _apply_weather_visuals() -> void:
	if _rain_gpu != null:
		_rain_gpu.emitting = (current_weather == Weather.RAINFALL)
	if _snow_gpu != null:
		_snow_gpu.emitting = (current_weather == Weather.HEAVY_SNOW)
	if _overlay_draw != null:
		_overlay_draw.queue_redraw()
	_update_wind_uniforms()


func _update_wind_uniforms() -> void:
	var w_str := get_wind_strength()
	var w_spd := get_wind_speed()
	for node in get_tree().get_nodes_in_group("wind_sway"):
		if node is CanvasItem and node.material is ShaderMaterial:
			var sm := node.material as ShaderMaterial
			sm.set_shader_parameter("wind_strength", w_str)
			sm.set_shader_parameter("wind_speed", w_spd)


func get_wind_strength() -> float:
	match current_weather:
		Weather.CLEAR: return 1.6
		Weather.DROUGHT: return 1.2
		Weather.RAINFALL: return 3.6
		Weather.HEAVY_SNOW: return 5.8
		_: return 1.6


func get_wind_speed() -> float:
	match current_weather:
		Weather.CLEAR: return 1.8
		Weather.DROUGHT: return 1.4
		Weather.RAINFALL: return 3.0
		Weather.HEAVY_SNOW: return 4.2
		_: return 1.8


func is_overcast_or_snow() -> bool:
	return current_weather == Weather.RAINFALL or current_weather == Weather.HEAVY_SNOW


func _pick_weighted_weather(season: int) -> int:
	var weights := {
		Weather.CLEAR: 40,
		Weather.RAINFALL: 25,
		Weather.DROUGHT: 10,
		Weather.HEAVY_SNOW: 5,
	}
	match season:
		Season.SPRING:
			weights = {Weather.CLEAR: 40, Weather.RAINFALL: 45, Weather.DROUGHT: 5, Weather.HEAVY_SNOW: 10}
		Season.SUMMER:
			weights = {Weather.CLEAR: 35, Weather.RAINFALL: 15, Weather.DROUGHT: 50, Weather.HEAVY_SNOW: 0}
		Season.AUTUMN:
			weights = {Weather.CLEAR: 40, Weather.RAINFALL: 40, Weather.DROUGHT: 10, Weather.HEAVY_SNOW: 10}
		Season.WINTER:
			weights = {Weather.CLEAR: 25, Weather.RAINFALL: 5, Weather.DROUGHT: 0, Weather.HEAVY_SNOW: 70}

	var total := 0
	for w in weights.values():
		total += int(w)
	var roll := randi() % maxi(1, total)
	var acc := 0
	for k in weights.keys():
		acc += int(weights[k])
		if roll < acc:
			return int(k)
	return Weather.CLEAR


func _process(delta: float) -> void:
	if current_weather == Weather.DROUGHT:
		for i in range(_motes.size()):
			_mote_phases[i] += delta * 1.4
			_motes[i].x += 22.0 * delta
			_motes[i].y += sin(_mote_phases[i]) * 12.0 * delta
			if _motes[i].x > 1295.0:
				_motes[i].x = -10.0
				_motes[i].y = randf() * 720.0
		_overlay_draw.queue_redraw()


func get_season_name() -> String:
	match current_season:
		Season.SPRING: return "Spring"
		Season.SUMMER: return "Summer"
		Season.AUTUMN: return "Autumn"
		Season.WINTER: return "Winter"
		_: return "Spring"


func get_weather_name() -> String:
	match current_weather:
		Weather.CLEAR: return "Clear"
		Weather.RAINFALL: return "Rainfall"
		Weather.DROUGHT: return "Drought"
		Weather.HEAVY_SNOW: return "Heavy Snow"
		_: return "Clear"


func get_modifier_text() -> String:
	match current_weather:
		Weather.CLEAR: return "Mild Conditions"
		Weather.RAINFALL: return "+65% Crop Growth"
		Weather.DROUGHT: return "0.25x Crops · +35% Hunger"
		Weather.HEAVY_SNOW: return "-28% Speed · Hearth Chill"
		_: return "Mild Conditions"


func get_crop_growth_multiplier() -> float:
	match current_weather:
		Weather.RAINFALL: return 1.65
		Weather.DROUGHT: return 0.25
		Weather.HEAVY_SNOW: return 0.50
		_: return 1.0


func get_dawn_berry_bonus() -> int:
	match current_weather:
		Weather.RAINFALL: return 1
		Weather.DROUGHT: return -1
		_: return 0


func get_hunger_drain_multiplier() -> float:
	return 1.35 if current_weather == Weather.DROUGHT else 1.0


func get_player_speed_multiplier(near_fire: bool) -> float:
	if current_weather == Weather.HEAVY_SNOW:
		return 0.88 if near_fire else 0.72
	return 1.0


func get_hearth_chill_dps() -> float:
	return 0.55 if current_weather == Weather.HEAVY_SNOW else 0.0


func get_weather_ambient_tint() -> Color:
	match current_weather:
		Weather.RAINFALL: return Color(0.86, 0.90, 0.98, 1.0)
		Weather.DROUGHT: return Color(1.06, 0.96, 0.80, 1.0)
		Weather.HEAVY_SNOW: return Color(0.86, 0.93, 1.04, 1.0)
		_: return Color.WHITE


class _WeatherOverlayDraw extends Control:
	var weather_system: WeatherSystem = null

	func _draw() -> void:
		if weather_system == null:
			return
		var sz := get_viewport_rect().size
		match weather_system.current_weather:
			WeatherSystem.Weather.RAINFALL:
				draw_rect(Rect2(Vector2.ZERO, sz), Color(0.12, 0.20, 0.34, 0.10))
			WeatherSystem.Weather.DROUGHT:
				draw_rect(Rect2(Vector2.ZERO, sz), Color(0.85, 0.58, 0.18, 0.11))
				for m in weather_system._motes:
					draw_circle(m, 2.2, Color(0.98, 0.85, 0.52, 0.36))
			WeatherSystem.Weather.HEAVY_SNOW:
				draw_rect(Rect2(Vector2.ZERO, sz), Color(0.75, 0.88, 1.0, 0.09))
				draw_rect(Rect2(Vector2.ZERO, sz), Color(0.78, 0.90, 1.0, 0.22), false, 18.0)
