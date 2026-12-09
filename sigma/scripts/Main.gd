extends Node2D
class_name Main

@onready var game_state: GameState = $GameState
@onready var procedural_audio: ProceduralAudio = $ProceduralAudio
@onready var weather_system: WeatherSystem = $WeatherSystem
@onready var world_renderer: WorldRenderer = $WorldRenderer
@onready var building_system: BuildingSystem = $BuildingSystem
@onready var vfx_pool: VFXPool = $VFXPool
@onready var enemy_manager: EnemyManager = $EnemyManager
@onready var wildlife_manager: WildlifeManager = $WildlifeManager
@onready var canvas_modulate: CanvasModulate = $CanvasModulate
@onready var camera: Camera2D = $Camera2D
@onready var hud: HUD = $HUD

var player: Player = null
var _title_orbit_angle: float = 0.0
var _current_difficulty: int = GameState.Difficulty.STANDARD


func _ready() -> void:
	world_renderer.setup(game_state, weather_system)
	world_renderer.spawn_initial_resources()

	player = Player.new()
	player.name = "Player"
	player.setup(game_state, building_system, weather_system, vfx_pool, procedural_audio)
	world_renderer.entities.add_child(player)
	player.reset_position()

	building_system.setup(
		game_state,
		world_renderer.entities,
		weather_system,
		vfx_pool,
		procedural_audio,
		Callable(enemy_manager, "spawn_projectile")
	)
	_place_starter_braziers()

	vfx_pool.camera = camera
	enemy_manager.setup(game_state, world_renderer.entities, world_renderer.projectiles, vfx_pool, procedural_audio, weather_system)
	wildlife_manager.setup(game_state, weather_system, world_renderer.entities, vfx_pool, procedural_audio)
	hud.setup(game_state, weather_system)

	camera.limit_left = 0
	camera.limit_top = 0
	camera.limit_right = GameState.WORLD_WIDTH
	camera.limit_bottom = GameState.WORLD_HEIGHT
	camera.position = GameState.HEARTH_CENTER

	_connect_signals()

	weather_system.reset_for_day(1)
	game_state.set_mode(GameState.Mode.TITLE)
	hud.sync_mode(GameState.Mode.TITLE)


func _connect_signals() -> void:
	game_state.mode_changed.connect(hud.sync_mode)
	game_state.resources_changed.connect(hud.refresh_resources)
	game_state.stats_changed.connect(hud.refresh_stats)
	game_state.phase_changed.connect(_on_phase_changed)
	game_state.hotbar_changed.connect(hud.refresh_hotbar)
	game_state.score_changed.connect(hud.refresh_score)
	game_state.night_started.connect(_on_night_started)
	game_state.dawn_started.connect(_on_dawn_started)
	game_state.dusk_started.connect(_on_dusk_started)
	game_state.banner_requested.connect(hud.show_banner)

	weather_system.weather_changed.connect(_on_weather_changed)
	building_system.hover_hint_changed.connect(hud.set_hover_hint)

	hud.play_pressed.connect(_start_new_run)
	hud.continue_pressed.connect(_continue_saved_run)
	hud.perk_selected.connect(_on_perk_selected)
	hud.call_night_pressed.connect(game_state.start_night)
	hud.eat_pressed.connect(func(): player.try_eat_food())
	hud.forge_toggle_pressed.connect(_toggle_forge)
	hud.pause_toggle_pressed.connect(_toggle_pause)
	hud.mute_toggle_pressed.connect(_toggle_mute)
	hud.restart_pressed.connect(_restart_run)
	hud.endless_pressed.connect(_continue_endless)
	hud.title_pressed.connect(_return_to_title)
	hud.hotbar_selected.connect(game_state.set_active_slot)
	hud.forge_action_pressed.connect(_on_forge_action)


func _place_starter_braziers() -> void:
	building_system.place_structure(Vector2i(17, 15), Structure.Type.BRAZIER)
	building_system.place_structure(Vector2i(22, 15), Structure.Type.BRAZIER)


func _start_new_run(selected_diff: int) -> void:
	_current_difficulty = selected_diff
	_clear_micro_events()
	enemy_manager.clear_all()
	wildlife_manager.clear_all()
	building_system.clear_all()
	vfx_pool.clear_all()
	world_renderer.spawn_initial_resources()

	game_state.clear_active_run()
	game_state.reset_for_new_run(selected_diff)
	_place_starter_braziers()
	player.reset_position()
	weather_system.reset_for_day(1)
	game_state.set_mode(GameState.Mode.PLAYING)
	hud.refresh_phase()
	hud.refresh_hotbar()
	hud.show_banner("Day 1 · Dawn", "Gather resources and fortify your plot!", Color(1.0, 0.88, 0.55))


func _continue_saved_run() -> void:
	var data := game_state.load_active_run()
	if data.is_empty():
		return
	_clear_micro_events()
	enemy_manager.clear_all()
	wildlife_manager.clear_all()
	vfx_pool.clear_all()
	world_renderer.spawn_initial_resources()

	_current_difficulty = int(data.get("difficulty", GameState.Difficulty.STANDARD))
	game_state.reset_for_new_run(_current_difficulty)
	game_state.day = int(data.get("day", 1))
	game_state.endless_mode = bool(data.get("endless_mode", false))
	game_state.score = int(data.get("score", 0))
	game_state.kills = int(data.get("kills", 0))
	game_state.resources_gathered = int(data.get("resources_gathered", 0))
	game_state.structures_built = int(data.get("structures_built", 0))
	game_state.wood = int(data.get("wood", 8))
	game_state.stone = int(data.get("stone", 5))
	game_state.food = int(data.get("food", 5))
	game_state.iron = int(data.get("iron", 0))
	game_state.player_hp = float(data.get("player_hp", 100.0))
	game_state.hunger = float(data.get("hunger", 100.0))
	game_state.hearth_max_hp = float(data.get("hearth_max_hp", 200.0))
	game_state.hearth_hp = float(data.get("hearth_hp", 200.0))
	game_state.tool_tier = int(data.get("tool_tier", 1))
	game_state.has_sun_lantern = bool(data.get("has_sun_lantern", false))

	var saved_perks: Variant = data.get("active_perks", [])
	if saved_perks is Array:
		for p in saved_perks:
			game_state.add_perk(String(p))

	var saved_structs: Variant = data.get("structures", [])
	if saved_structs is Array:
		building_system.restore_structures(saved_structs)

	player.position = Vector2(float(data.get("player_x", 960.0)), float(data.get("player_y", 760.0)))
	weather_system.reset_for_day(game_state.day)
	game_state.resources_changed.emit()
	game_state.stats_changed.emit()
	game_state.score_changed.emit(game_state.score)
	game_state.set_mode(GameState.Mode.PLAYING)
	hud.refresh_phase()
	hud.refresh_hotbar()
	hud.show_banner("Resumed Day %d" % game_state.day, "%s · %s" % [weather_system.get_season_name(), weather_system.get_weather_name()], Color(1.0, 0.88, 0.55))


func _restart_run() -> void:
	if game_state.mode == GameState.Mode.TITLE:
		return
	_start_new_run(_current_difficulty)


func _return_to_title() -> void:
	_clear_micro_events()
	enemy_manager.clear_all()
	wildlife_manager.clear_all()
	building_system.clear_all()
	vfx_pool.clear_all()
	world_renderer.spawn_initial_resources()
	game_state.reset_for_new_run(_current_difficulty)
	_place_starter_braziers()
	player.reset_position()
	weather_system.reset_for_day(1)
	game_state.set_mode(GameState.Mode.TITLE)


func _continue_endless() -> void:
	game_state.endless_mode = true
	game_state.day += 1
	game_state.is_night = false
	game_state.day_timer = 0.0
	game_state.current_phase = "Dawn"
	game_state.set_mode(GameState.Mode.PLAYING)
	_on_dawn_started(game_state.day)


func _toggle_forge() -> void:
	if game_state.mode == GameState.Mode.PLAYING:
		game_state.set_mode(GameState.Mode.FORGE)
	elif game_state.mode == GameState.Mode.FORGE:
		game_state.set_mode(GameState.Mode.PLAYING)


func _toggle_pause() -> void:
	if game_state.mode == GameState.Mode.PLAYING:
		game_state.set_mode(GameState.Mode.PAUSED)
	elif game_state.mode == GameState.Mode.PAUSED:
		game_state.set_mode(GameState.Mode.PLAYING)


func _toggle_mute() -> void:
	game_state.muted = not game_state.muted
	procedural_audio.set_muted(game_state.muted)
	hud.refresh_mute()


func _on_phase_changed(_phase_name: String, _is_night: bool) -> void:
	hud.refresh_phase()


func _on_night_started(night_num: int) -> void:
	_clear_micro_events()
	procedural_audio.play_sfx("night")
	hud.show_banner("Night %d Falls" % night_num, "Defend the Central Hearth!", Color(0.75, 0.82, 1.0))
	enemy_manager.start_wave(night_num)


func _on_dusk_started(_day_num: int) -> void:
	_clear_micro_events()


func _on_dawn_started(day_num: int) -> void:
	procedural_audio.play_sfx("dawn")
	building_system.ripen_all_planters()
	weather_system.reset_for_day(day_num)
	hud.refresh_phase()

	# Dawn Autosave
	game_state.save_active_run(building_system.serialize_structures(), player.global_position)

	# Dawn Hearth Perks (Choose 1 of 3) on Day 2+
	if day_num >= 2:
		var choices := game_state.get_random_perk_choices(3)
		if not choices.is_empty():
			hud.show_perk_choices(choices)
			game_state.set_mode(GameState.Mode.PERK_CHOICE)

	# Daytime Woodland Micro-Events (~60% chance on Day 2+)
	if day_num >= 2 and randf() < 0.60:
		_trigger_micro_event()
	else:
		hud.show_banner(
			"Day %d · %s" % [day_num, weather_system.get_season_name()],
			"%s (%s)" % [weather_system.get_weather_name(), weather_system.get_modifier_text()],
			Color(1.0, 0.88, 0.55)
		)


func _on_perk_selected(perk_id: String) -> void:
	game_state.add_perk(perk_id)
	if perk_id == "sturdy_timber":
		for s in building_system.occupied_tiles.values():
			if is_instance_valid(s):
				s.max_hp *= 1.30
				s.hp = minf(s.max_hp, s.hp * 1.30)
	procedural_audio.play_sfx("upgrade")
	game_state.save_active_run(building_system.serialize_structures(), player.global_position)
	game_state.set_mode(GameState.Mode.PLAYING)
	var p_info: Dictionary = GameState.PERK_DEFS.get(perk_id, {})
	hud.show_banner("Blessing Chosen: %s" % p_info.get("name", perk_id), p_info.get("desc", ""), Color(1.0, 0.88, 0.45))


func _trigger_micro_event() -> void:
	if randf() < 0.55:
		# Fallen Meteorite in outer clearing
		var tile := Vector2i(randi_range(3, 9), randi_range(4, GameState.GRID_ROWS - 5))
		if randf() < 0.5:
			tile.x = randi_range(GameState.GRID_COLS - 10, GameState.GRID_COLS - 4)
		var rn := ResourceNode.new()
		rn.setup(ResourceNode.Kind.METEORITE, tile, game_state, weather_system)
		rn.position = GameState.tile_to_world_center(tile)
		world_renderer.entities.add_child(rn)
		hud.show_banner("Fallen Meteorite!", "Mine the glowing meteorite in the outer clearing before Dusk!", Color(1.0, 0.68, 0.30))
	else:
		wildlife_manager.spawn_golden_stag()
		hud.show_banner("Golden Stag Sighted!", "Hunt the shimmering stag before Dusk for +8 Food & Bonus Score!", Color(1.0, 0.88, 0.35))


func _clear_micro_events() -> void:
	for node in get_tree().get_nodes_in_group("micro_events"):
		if is_instance_valid(node):
			node.queue_free()


func _on_weather_changed(_season: String, weather_name: String, _mod: String) -> void:
	hud.refresh_phase()
	if game_state.mode == GameState.Mode.PLAYING and game_state.day > 1 and weather_name != "Clear":
		procedural_audio.play_sfx("weather")


func _on_forge_action(action_id: String) -> void:
	var succeeded := false
	match action_id:
		"stoke":
			if game_state.hearth_hp < game_state.hearth_max_hp and game_state.spend_resources({"wood": 4, "stone": 1}):
				game_state.heal_hearth_percent(0.40)
				vfx_pool.spawn_burst(GameState.HEARTH_CENTER, Color(1.4, 0.75, 0.25), 14, 115.0, 4.5, 0.45)
				succeeded = true
		"repair":
			if game_state.spend_resources({"wood": 5, "stone": 4}):
				building_system.repair_all_structures()
				succeeded = true
		"tier2":
			if game_state.tool_tier < 2 and game_state.spend_resources({"wood": 6, "stone": 4, "iron": 2}):
				game_state.tool_tier = 2
				hud.refresh_hotbar()
				succeeded = true
		"tier3":
			if game_state.tool_tier == 2 and game_state.spend_resources({"wood": 8, "stone": 6, "iron": 5}):
				game_state.tool_tier = 3
				hud.refresh_hotbar()
				succeeded = true
		"lantern":
			if not game_state.has_sun_lantern and game_state.spend_resources({"wood": 4, "stone": 3, "iron": 2}):
				game_state.has_sun_lantern = true
				succeeded = true

	if succeeded:
		procedural_audio.play_sfx("upgrade")
		hud.refresh_resources()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var kc: int = event.keycode
		if kc == KEY_M:
			_toggle_mute()
			return
		if kc == KEY_P:
			_toggle_pause()
			return
		if kc == KEY_E:
			_toggle_forge()
			return
		if kc == KEY_R and game_state.mode != GameState.Mode.TITLE and game_state.mode != GameState.Mode.PERK_CHOICE:
			_restart_run()
			return
		if kc == KEY_ESCAPE:
			if game_state.mode == GameState.Mode.FORGE:
				game_state.set_mode(GameState.Mode.PLAYING)
			elif game_state.mode == GameState.Mode.PAUSED:
				game_state.set_mode(GameState.Mode.PLAYING)
			elif game_state.mode == GameState.Mode.PLAYING and game_state.active_slot != 0:
				game_state.set_active_slot(0)
			return

		if game_state.mode == GameState.Mode.PLAYING:
			if kc >= KEY_0 and kc <= KEY_5:
				game_state.set_active_slot(kc - KEY_0)
			elif kc == KEY_Q:
				player.try_eat_food()
			elif kc == KEY_X:
				building_system.try_demolish_at_mouse(get_global_mouse_position())
			elif kc == KEY_U:
				building_system.try_upgrade_at_mouse(get_global_mouse_position())

	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_RIGHT and game_state.mode == GameState.Mode.PLAYING:
			if game_state.active_slot != 0:
				game_state.set_active_slot(0)


func _process(delta: float) -> void:
	vfx_pool.update_effects(delta)
	_update_camera(delta)
	_update_lighting(delta)
	_update_ambient_audio()

	if game_state.mode == GameState.Mode.PLAYING:
		game_state.advance_day_timer(delta)
		building_system.update_preview(get_global_mouse_position(), player.global_position)
		var chill := weather_system.get_hearth_chill_dps()
		if chill > 0.0:
			game_state.damage_hearth(chill * delta)


func _update_ambient_audio() -> void:
	if player == null or procedural_audio == null:
		return
	var d := player.global_position.distance_to(GameState.HEARTH_CENTER)
	var fire_prox := clampf(1.0 - (d / 420.0), 0.0, 1.0)
	if building_system != null and building_system.is_near_brazier(player.global_position):
		fire_prox = maxf(fire_prox, 0.75)
	var is_rain := (weather_system.current_weather == WeatherSystem.Weather.RAINFALL)
	var is_snow := (weather_system.current_weather == WeatherSystem.Weather.HEAVY_SNOW)
	procedural_audio.update_ambient_targets(fire_prox, is_rain, is_snow, game_state.is_night)


func _update_camera(delta: float) -> void:
	if game_state.mode == GameState.Mode.TITLE:
		_title_orbit_angle += delta * 0.32
		var target := GameState.HEARTH_CENTER + Vector2(cos(_title_orbit_angle) * 140.0, sin(_title_orbit_angle) * 90.0)
		camera.position = camera.position.lerp(target, minf(1.0, delta * 3.0))
	elif player != null:
		camera.position = camera.position.lerp(player.global_position, minf(1.0, delta * 7.5))


func _update_lighting(delta: float) -> void:
	var target_col := Color.WHITE
	if game_state.is_night:
		target_col = Color(0.20, 0.24, 0.36, 1.0)
	else:
		var frac := game_state.day_timer / GameState.DAY_DURATION
		if frac < 0.20:
			target_col = Color(0.95, 0.88, 0.82, 1.0).lerp(Color.WHITE, frac / 0.20)
		elif frac > 0.80:
			var t := (frac - 0.80) / 0.20
			target_col = Color.WHITE.lerp(Color(0.76, 0.60, 0.58, 1.0), t)
		else:
			target_col = Color.WHITE

	var weather_tint := weather_system.get_weather_ambient_tint()
	target_col = Color(
		target_col.r * weather_tint.r,
		target_col.g * weather_tint.g,
		target_col.b * weather_tint.b,
		1.0
	)
	canvas_modulate.color = canvas_modulate.color.lerp(target_col, minf(1.0, delta * 2.5))
