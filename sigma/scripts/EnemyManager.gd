extends Node
class_name EnemyManager

const MAX_ATTACK_TOKENS: int = 3

var game_state: GameState = null
var entities_parent: Node2D = null
var projectiles_parent: Node2D = null
var vfx: VFXPool = null
var audio: ProceduralAudio = null
var weather_system: WeatherSystem = null

var _spawn_queue: Array[int] = []
var _spawn_timer: float = 0.0
var _active_enemies: Array[Enemy] = []
var _attack_tokens: Array[Enemy] = []
var _wave_active: bool = false


func setup(p_gs: GameState, p_entities: Node2D, p_proj: Node2D, p_vfx: VFXPool, p_audio: ProceduralAudio, p_ws: WeatherSystem = null) -> void:
	game_state = p_gs
	entities_parent = p_entities
	projectiles_parent = p_proj
	vfx = p_vfx
	audio = p_audio
	weather_system = p_ws


func clear_all() -> void:
	_spawn_queue.clear()
	_attack_tokens.clear()
	_wave_active = false
	for e in _active_enemies:
		if is_instance_valid(e):
			e.queue_free()
	_active_enemies.clear()
	if projectiles_parent != null:
		for c in projectiles_parent.get_children():
			c.queue_free()


func start_wave(night_num: int) -> void:
	_spawn_queue.clear()
	_attack_tokens.clear()
	_wave_active = true
	_spawn_timer = 1.0

	var base_count := 4 + night_num * 3
	if game_state != null and game_state.difficulty == GameState.Difficulty.HARDCORE:
		base_count += 2 + night_num

	for i in range(base_count):
		var roll := randf()
		var arch := Enemy.Archetype.WOLF
		if night_num >= 3 and (i % 5 == 4 or roll < 0.18):
			arch = Enemy.Archetype.BRUTE
		elif night_num >= 2 and roll < 0.42:
			arch = Enemy.Archetype.WISP
		elif roll < 0.68 and i > 0:
			arch = Enemy.Archetype.SPITTER
		_spawn_queue.append(arch)


func _process(delta: float) -> void:
	if game_state == null or game_state.mode != GameState.Mode.PLAYING:
		return
	if not _wave_active:
		return

	if not _spawn_queue.is_empty():
		_spawn_timer -= delta
		if _spawn_timer <= 0.0:
			_spawn_timer = randf_range(0.85, 1.45)
			var arch: int = _spawn_queue.pop_front()
			_spawn_enemy(arch)

	# Prune freed enemies
	for i in range(_active_enemies.size() - 1, -1, -1):
		if not is_instance_valid(_active_enemies[i]):
			_active_enemies.remove_at(i)
	for i in range(_attack_tokens.size() - 1, -1, -1):
		if not is_instance_valid(_attack_tokens[i]):
			_attack_tokens.remove_at(i)

	if _spawn_queue.is_empty() and _active_enemies.is_empty():
		_wave_active = false
		game_state.complete_night()


func _spawn_enemy(arch: int) -> void:
	if entities_parent == null:
		return
	var e := Enemy.new()
	e.setup(
		arch,
		game_state.day,
		game_state.difficulty,
		game_state,
		self,
		vfx,
		audio,
		Callable(self, "spawn_projectile"),
		weather_system
	)

	var side := randi() % 4
	var pos := Vector2.ZERO
	match side:
		0: pos = Vector2(randf_range(80, GameState.WORLD_WIDTH - 80), 28)
		1: pos = Vector2(randf_range(80, GameState.WORLD_WIDTH - 80), GameState.WORLD_HEIGHT - 28)
		2: pos = Vector2(28, randf_range(80, GameState.WORLD_HEIGHT - 80))
		3: pos = Vector2(GameState.WORLD_WIDTH - 28, randf_range(80, GameState.WORLD_HEIGHT - 80))

	e.position = pos
	e.died.connect(_on_enemy_died)
	entities_parent.add_child(e)
	_active_enemies.append(e)


func _on_enemy_died(e: Enemy) -> void:
	_active_enemies.erase(e)
	_attack_tokens.erase(e)


func request_attack_token(e: Enemy) -> bool:
	if e in _attack_tokens:
		return true
	if _attack_tokens.size() < MAX_ATTACK_TOKENS:
		_attack_tokens.append(e)
		return true
	return false


func release_attack_token(e: Enemy) -> void:
	_attack_tokens.erase(e)


func spawn_projectile(pos: Vector2, dir: Vector2, damage: float, is_friendly: bool, speed_mult: float = 1.0, apply_ember: bool = false) -> void:
	if projectiles_parent == null:
		return
	var p := _Projectile.new()
	p.position = pos
	p.dir = dir.normalized()
	p.damage = damage
	p.is_friendly = is_friendly
	p.speed_mult = speed_mult
	p.apply_ember = apply_ember
	p.game_state = game_state
	p.vfx = vfx
	projectiles_parent.add_child(p)


class _Projectile extends Node2D:
	var dir: Vector2 = Vector2.RIGHT
	var damage: float = 15.0
	var is_friendly: bool = true
	var speed_mult: float = 1.0
	var apply_ember: bool = false
	var speed: float = 420.0
	var life: float = 1.6
	var game_state: GameState = null
	var vfx: VFXPool = null

	func _ready() -> void:
		speed = (460.0 if is_friendly else 275.0) * speed_mult
		if not is_friendly:
			add_to_group("hostile_projectiles")

	func _process(delta: float) -> void:
		if game_state != null and game_state.mode != GameState.Mode.PLAYING:
			return
		life -= delta
		if life <= 0.0:
			queue_free()
			return
		position += dir * speed * delta

		if is_friendly:
			for node in get_tree().get_nodes_in_group("enemies"):
				if node is Enemy and not node.is_dead():
					if node.global_position.distance_to(global_position) < 18.0:
						node.take_damage(damage, dir * 80.0, false)
						if apply_ember:
							node.apply_burn(3.0, 7.0)
						queue_free()
						return
		else:
			# Spitter acid hits player, structures, or Hearth
			for p in get_tree().get_nodes_in_group("player"):
				if p is Player and p.global_position.distance_to(global_position) < 18.0:
					p.take_damage(damage, dir * 100.0)
					queue_free()
					return
			for s in get_tree().get_nodes_in_group("structures"):
				if s is Structure and s.is_solid and s.global_position.distance_to(global_position) < 22.0:
					s.take_damage(damage)
					queue_free()
					return
			if global_position.distance_to(GameState.HEARTH_CENTER) < 36.0 and game_state != null:
				game_state.damage_hearth(damage)
				if vfx != null:
					vfx.spawn_burst(global_position, Color(0.55, 0.92, 0.30), 6, 75.0, 3.0, 0.25)
				queue_free()
				return

		queue_redraw()

	func _draw() -> void:
		if is_friendly:
			var ang := dir.angle()
			draw_line(-dir * 7.0, dir * 7.0, Color(0.95, 0.85, 0.45), 3.0)
			draw_circle(dir * 7.0, 2.5, Color.WHITE)
			var _unused := ang
		else:
			draw_circle(Vector2.ZERO, 6.0, Color(0.58, 0.92, 0.28))
			draw_arc(Vector2.ZERO, 6.0, 0.0, TAU, 10, Color(0.14, 0.11, 0.09), 1.6)
