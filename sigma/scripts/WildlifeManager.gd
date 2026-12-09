extends Node
class_name WildlifeManager

const MAX_ACTIVE: int = 3

var game_state: GameState = null
var weather_system: WeatherSystem = null
var entities_parent: Node2D = null
var vfx: VFXPool = null
var audio: ProceduralAudio = null

var _spawn_timer: float = 6.0


func setup(p_gs: GameState, p_ws: WeatherSystem, p_entities: Node2D, p_vfx: VFXPool, p_audio: ProceduralAudio) -> void:
	game_state = p_gs
	weather_system = p_ws
	entities_parent = p_entities
	vfx = p_vfx
	audio = p_audio


func clear_all() -> void:
	for node in get_tree().get_nodes_in_group("wildlife"):
		if is_instance_valid(node):
			node.queue_free()
	_spawn_timer = 5.0


func _process(delta: float) -> void:
	if game_state == null or game_state.mode != GameState.Mode.PLAYING:
		return
	if game_state.is_night:
		return

	_spawn_timer -= delta
	if _spawn_timer <= 0.0:
		_spawn_timer = randf_range(9.0, 15.0)
		var active := get_tree().get_nodes_in_group("wildlife").size()
		if active < MAX_ACTIVE:
			_spawn_wildlife()


func _spawn_wildlife() -> void:
	if entities_parent == null:
		return
	var rabbit_chance := 0.65
	if weather_system != null:
		match weather_system.current_season:
			WeatherSystem.Season.SPRING: rabbit_chance = 0.75
			WeatherSystem.Season.SUMMER: rabbit_chance = 0.65
			WeatherSystem.Season.AUTUMN: rabbit_chance = 0.45
			WeatherSystem.Season.WINTER: rabbit_chance = 0.35

	var sp := Wildlife.Species.RABBIT if randf() < rabbit_chance else Wildlife.Species.DEER
	var w := Wildlife.new()
	w.setup(sp, game_state, vfx, audio)

	# Spawn near edge of clearing so it wanders onto the homestead plot
	var side := randi() % 4
	var pos := Vector2.ZERO
	match side:
		0: pos = Vector2(randf_range(120, GameState.WORLD_WIDTH - 120), 60)
		1: pos = Vector2(randf_range(120, GameState.WORLD_WIDTH - 120), GameState.WORLD_HEIGHT - 60)
		2: pos = Vector2(60, randf_range(120, GameState.WORLD_HEIGHT - 120))
		3: pos = Vector2(GameState.WORLD_WIDTH - 60, randf_range(120, GameState.WORLD_HEIGHT - 120))

	w.position = pos
	entities_parent.add_child(w)


func spawn_golden_stag() -> void:
	if entities_parent == null:
		return
	var w := Wildlife.new()
	w.setup(Wildlife.Species.GOLDEN_STAG, game_state, vfx, audio)
	w.add_to_group("micro_events")
	w.position = Vector2(randf_range(160, 420), randf_range(220, GameState.WORLD_HEIGHT - 220))
	entities_parent.add_child(w)
