extends Node2D
class_name BuildingSystem

const COSTS: Dictionary = {
	Structure.Type.WALL: {"wood": 3, "stone": 0, "iron": 0},
	Structure.Type.PLANTER: {"wood": 4, "stone": 2, "iron": 0},
	Structure.Type.TURRET: {"wood": 5, "stone": 4, "iron": 1},
	Structure.Type.BRAZIER: {"wood": 3, "stone": 2, "iron": 0},
	Structure.Type.SPIKE_TRAP: {"wood": 2, "stone": 3, "iron": 0},
}

const NAMES: Dictionary = {
	Structure.Type.WALL: "Timber Wall",
	Structure.Type.PLANTER: "Berry Planter",
	Structure.Type.TURRET: "Watchtower Turret",
	Structure.Type.BRAZIER: "Brazier Torch",
	Structure.Type.SPIKE_TRAP: "Spike Trap",
}

signal hover_hint_changed(hint_text: String)

var game_state: GameState = null
var entities_parent: Node2D = null
var weather_system: WeatherSystem = null
var vfx: VFXPool = null
var audio: ProceduralAudio = null
var projectile_callback: Callable = Callable()

var occupied_tiles: Dictionary = {} # Vector2i -> Structure
var hovered_tile: Vector2i = Vector2i(-1, -1)
var _preview_valid: bool = false
var _last_hover_hint: String = ""


func _ready() -> void:
	z_index = 5


func setup(p_gs: GameState, p_entities: Node2D, p_weather: WeatherSystem, p_vfx: VFXPool, p_audio: ProceduralAudio, p_proj_cb: Callable) -> void:
	game_state = p_gs
	entities_parent = p_entities
	weather_system = p_weather
	vfx = p_vfx
	audio = p_audio
	projectile_callback = p_proj_cb


func clear_all() -> void:
	for s in occupied_tiles.values():
		if is_instance_valid(s):
			s.queue_free()
	occupied_tiles.clear()
	queue_redraw()


func slot_to_struct_type(slot: int) -> int:
	return slot - 1


func get_cost(struct_type: int) -> Dictionary:
	return COSTS.get(struct_type, {})


func is_solid_type(struct_type: int) -> bool:
	return struct_type in [Structure.Type.WALL, Structure.Type.TURRET, Structure.Type.BRAZIER]


func can_place_at(tile: Vector2i, struct_type: int, player_pos: Vector2) -> bool:
	if game_state == null:
		return false
	if not GameState.is_inside_plot(tile):
		return false
	if GameState.is_hearth_tile(tile):
		return false
	if occupied_tiles.has(tile):
		return false
	if is_solid_type(struct_type):
		var center := GameState.tile_to_world_center(tile)
		if player_pos.distance_to(center) < 30.0:
			return false
	return true


func get_hovered_structure(mouse_world: Vector2) -> Structure:
	var tile := GameState.world_to_tile(mouse_world)
	var s: Variant = occupied_tiles.get(tile, null)
	if s is Structure and is_instance_valid(s):
		return s
	return null


func update_preview(mouse_world: Vector2, player_pos: Vector2) -> void:
	if game_state == null or game_state.mode != GameState.Mode.PLAYING:
		if hovered_tile != Vector2i(-1, -1):
			hovered_tile = Vector2i(-1, -1)
			queue_redraw()
		return

	var hov_struct := get_hovered_structure(mouse_world)
	var new_hint := ""
	if hov_struct != null:
		var s_name: String = NAMES.get(hov_struct.struct_type, "Structure")
		if hov_struct.upgrade_tier >= 2:
			s_name = hov_struct.get_upgrade_name()
		if hov_struct.can_upgrade():
			var uc := hov_struct.get_upgrade_cost()
			new_hint = "%s · [U] Upgrade to %s (%dS %dI) · [X] Demolish (50%% Refund)" % [
				s_name, hov_struct.get_upgrade_name(), uc.get("stone", 0), uc.get("iron", 0)
			]
		else:
			new_hint = "%s · [X] Demolish (50%% Refund)" % s_name
	if new_hint != _last_hover_hint:
		_last_hover_hint = new_hint
		hover_hint_changed.emit(new_hint)

	if game_state.active_slot <= 0:
		if hovered_tile != Vector2i(-1, -1):
			hovered_tile = Vector2i(-1, -1)
			queue_redraw()
		return

	hovered_tile = GameState.world_to_tile(mouse_world)
	var st := slot_to_struct_type(game_state.active_slot)
	_preview_valid = can_place_at(hovered_tile, st, player_pos) and game_state.can_afford(get_cost(st))
	queue_redraw()


func try_place_at_mouse(mouse_world: Vector2, player_pos: Vector2) -> bool:
	if game_state == null or game_state.active_slot <= 0:
		return false
	var tile := GameState.world_to_tile(mouse_world)
	var st := slot_to_struct_type(game_state.active_slot)
	if not can_place_at(tile, st, player_pos):
		return false
	var cost := get_cost(st)
	if not game_state.spend_resources(cost):
		if vfx != null:
			vfx.spawn_callout(GameState.tile_to_world_center(tile), "Need Resources!", Color(1.0, 0.45, 0.4))
		return false
	place_structure(tile, st)
	game_state.structures_built += 1
	game_state.add_score(20)
	if audio != null:
		audio.play_sfx("build")
	if vfx != null:
		vfx.spawn_burst(GameState.tile_to_world_center(tile), Color(0.76, 0.59, 0.38), 10, 95.0, 3.8, 0.35)
	return true


func try_demolish_at_mouse(mouse_world: Vector2) -> bool:
	var s := get_hovered_structure(mouse_world)
	if s == null or game_state == null:
		return false
	var cost := get_cost(s.struct_type)
	var w_ref := int(floor(float(cost.get("wood", 0)) * 0.5))
	var s_ref := int(floor(float(cost.get("stone", 0)) * 0.5))
	var i_ref := int(floor(float(cost.get("iron", 0)) * 0.5))
	if w_ref == 0 and cost.get("wood", 0) > 0:
		w_ref = 1
	if w_ref > 0:
		game_state.add_resource("wood", w_ref)
	if s_ref > 0:
		game_state.add_resource("stone", s_ref)
	if i_ref > 0:
		game_state.add_resource("iron", i_ref)

	var pos := s.global_position
	occupied_tiles.erase(s.tile_pos)
	s.queue_free()
	if audio != null:
		audio.play_sfx("chop")
	if vfx != null:
		vfx.spawn_burst(pos, Color(0.72, 0.54, 0.32), 12, 110.0, 4.0, 0.38)
		vfx.spawn_callout(pos + Vector2(0, -14), "Demolished (+50%)", Color(0.95, 0.85, 0.55))
	queue_redraw()
	return true


func try_upgrade_at_mouse(mouse_world: Vector2) -> bool:
	var s := get_hovered_structure(mouse_world)
	if s == null or game_state == null or not s.can_upgrade():
		return false
	var ucost := s.get_upgrade_cost()
	if not game_state.spend_resources(ucost):
		if vfx != null:
			vfx.spawn_callout(s.global_position + Vector2(0, -14), "Need Stone/Iron!", Color(1.0, 0.45, 0.4))
		return false
	s.apply_upgrade()
	game_state.add_score(35)
	if audio != null:
		audio.play_sfx("upgrade")
	if vfx != null:
		vfx.spawn_gpu_sparks(s.global_position + Vector2(0, -8), Color(1.4, 1.2, 0.65, 1.0))
		vfx.spawn_callout(s.global_position + Vector2(0, -18), s.get_upgrade_name() + "!", Color(0.75, 0.95, 1.0))
	return true


func place_structure(tile: Vector2i, struct_type: int) -> Structure:
	var s := Structure.new()
	s.setup(struct_type, tile, game_state, weather_system, vfx, audio, self)
	s.projectile_callback = projectile_callback
	s.position = GameState.tile_to_world_center(tile)
	s.destroyed.connect(_on_structure_destroyed)
	entities_parent.add_child(s)
	occupied_tiles[tile] = s
	queue_redraw()
	return s


func _on_structure_destroyed(s: Structure) -> void:
	if occupied_tiles.get(s.tile_pos) == s:
		occupied_tiles.erase(s.tile_pos)


func repair_all_structures() -> int:
	var count := 0
	for s in occupied_tiles.values():
		if is_instance_valid(s) and s.hp < s.max_hp:
			s.repair_full()
			count += 1
	return count


func ripen_all_planters() -> void:
	for s in occupied_tiles.values():
		if is_instance_valid(s) and s.struct_type == Structure.Type.PLANTER:
			s.ripen_at_dawn()


func is_near_brazier(pos: Vector2) -> bool:
	for s in occupied_tiles.values():
		if is_instance_valid(s) and s.struct_type == Structure.Type.BRAZIER:
			var r := Structure.BRAZIER_WARMTH_RADIUS * (1.35 if s.upgrade_tier >= 2 else 1.0)
			if pos.distance_to(s.global_position) <= r:
				return true
	return false


func serialize_structures() -> Array:
	var out: Array = []
	for s in occupied_tiles.values():
		if is_instance_valid(s):
			out.append({
				"type": s.struct_type,
				"x": s.tile_pos.x,
				"y": s.tile_pos.y,
				"hp": s.hp,
				"upgrade_tier": s.upgrade_tier,
				"growth": s.growth,
				"is_ripe": s.is_ripe,
			})
	return out


func restore_structures(data: Array) -> void:
	clear_all()
	for entry in data:
		if not (entry is Dictionary):
			continue
		var tile := Vector2i(int(entry.get("x", 0)), int(entry.get("y", 0)))
		var st := int(entry.get("type", Structure.Type.WALL))
		var s := place_structure(tile, st)
		if int(entry.get("upgrade_tier", 1)) >= 2:
			s.apply_upgrade()
		s.hp = minf(s.max_hp, float(entry.get("hp", s.max_hp)))
		s.growth = float(entry.get("growth", 0.0))
		s.is_ripe = bool(entry.get("is_ripe", false))
		s.queue_redraw()


func _draw() -> void:
	if game_state == null or game_state.active_slot <= 0 or game_state.mode != GameState.Mode.PLAYING:
		return

	var ts := float(GameState.TILE_SIZE)
	var x0 := GameState.PLOT_MIN_X * ts
	var y0 := GameState.PLOT_MIN_Y * ts
	var x1 := (GameState.PLOT_MAX_X + 1) * ts
	var y1 := (GameState.PLOT_MAX_Y + 1) * ts

	var grid_col := Color(1.0, 0.96, 0.85, 0.14)
	for gx in range(GameState.PLOT_MIN_X, GameState.PLOT_MAX_X + 2):
		var px := gx * ts
		draw_line(Vector2(px, y0), Vector2(px, y1), grid_col, 1.0)
	for gy in range(GameState.PLOT_MIN_Y, GameState.PLOT_MAX_Y + 2):
		var py := gy * ts
		draw_line(Vector2(x0, py), Vector2(x1, py), grid_col, 1.0)

	if hovered_tile.x < 0:
		return

	var rect := Rect2(hovered_tile.x * ts + 2.0, hovered_tile.y * ts + 2.0, ts - 4.0, ts - 4.0)
	var fill := Color(0.25, 0.85, 0.35, 0.32) if _preview_valid else Color(0.92, 0.25, 0.22, 0.34)
	var border := Color(0.45, 1.0, 0.55, 0.85) if _preview_valid else Color(1.0, 0.4, 0.35, 0.85)
	draw_rect(rect, fill)
	draw_rect(rect, border, false, 2.0)

	var st := slot_to_struct_type(game_state.active_slot)
	var center := GameState.tile_to_world_center(hovered_tile)
	if st == Structure.Type.TURRET:
		var r := Structure.TURRET_RANGE * (1.20 if is_near_brazier(center) else 1.0)
		_draw_dashed_circle(center, r, Color(1.0, 0.85, 0.45, 0.65))
		_draw_synergy_links_to_braziers(center)
	elif st == Structure.Type.BRAZIER:
		_draw_dashed_circle(center, Structure.BRAZIER_WARMTH_RADIUS, Color(1.0, 0.65, 0.25, 0.65))
		_draw_synergy_links_from_brazier(center)
	elif st == Structure.Type.PLANTER:
		_draw_synergy_links_to_braziers(center)


func _draw_synergy_links_from_brazier(brazier_pos: Vector2) -> void:
	for s in occupied_tiles.values():
		if is_instance_valid(s) and (s.struct_type == Structure.Type.PLANTER or s.struct_type == Structure.Type.TURRET):
			if brazier_pos.distance_to(s.global_position) <= Structure.BRAZIER_WARMTH_RADIUS:
				_draw_dashed_line(brazier_pos, s.global_position, Color(1.0, 0.78, 0.35, 0.75))


func _draw_synergy_links_to_braziers(pos: Vector2) -> void:
	for s in occupied_tiles.values():
		if is_instance_valid(s) and s.struct_type == Structure.Type.BRAZIER:
			if pos.distance_to(s.global_position) <= Structure.BRAZIER_WARMTH_RADIUS:
				_draw_dashed_line(pos, s.global_position, Color(1.0, 0.78, 0.35, 0.75))


func _draw_dashed_line(a: Vector2, b: Vector2, col: Color) -> void:
	var dist := a.distance_to(b)
	var steps := maxi(2, int(dist / 12.0))
	for i in range(0, steps, 2):
		var t0 := float(i) / steps
		var t1 := minf(1.0, float(i + 1) / steps)
		draw_line(a.lerp(b, t0), a.lerp(b, t1), col, 2.0)


func _draw_dashed_circle(center: Vector2, radius: float, col: Color) -> void:
	var segs := 48
	for i in range(0, segs, 2):
		var a0 := float(i) / segs * TAU
		var a1 := float(i + 1) / segs * TAU
		draw_line(center + Vector2.from_angle(a0) * radius, center + Vector2.from_angle(a1) * radius, col, 1.8)
