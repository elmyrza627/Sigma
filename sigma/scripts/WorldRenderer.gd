extends Node2D
class_name WorldRenderer

const OUTLINE := Color(0.14, 0.11, 0.09)

var terrain_sprite: Sprite2D = null
var entities: Node2D = null
var projectiles: Node2D = null
var hearth_node: HearthNode = null

var game_state: GameState = null
var weather_system: WeatherSystem = null


func _ready() -> void:
	terrain_sprite = Sprite2D.new()
	terrain_sprite.centered = false
	terrain_sprite.z_index = -10
	terrain_sprite.texture = _build_terrain_texture()
	add_child(terrain_sprite)

	entities = Node2D.new()
	entities.name = "Entities"
	entities.y_sort_enabled = true
	add_child(entities)

	projectiles = Node2D.new()
	projectiles.name = "Projectiles"
	projectiles.z_index = 20
	add_child(projectiles)

	_create_world_bounds()


func setup(p_gs: GameState, p_ws: WeatherSystem = null) -> void:
	game_state = p_gs
	weather_system = p_ws
	if hearth_node == null:
		hearth_node = HearthNode.new()
		hearth_node.position = GameState.HEARTH_CENTER
		hearth_node.game_state = game_state
		entities.add_child(hearth_node)


func _create_world_bounds() -> void:
	var bounds := StaticBody2D.new()
	bounds.collision_layer = 1
	bounds.collision_mask = 0
	var w := float(GameState.WORLD_WIDTH)
	var h := float(GameState.WORLD_HEIGHT)
	var thick := 40.0
	var rects := [
		Rect2(0, -thick, w, thick),
		Rect2(0, h, w, thick),
		Rect2(-thick, 0, thick, h),
		Rect2(w, 0, thick, h),
	]
	for r in rects:
		var cs := CollisionShape2D.new()
		var shape := RectangleShape2D.new()
		shape.size = r.size
		cs.shape = shape
		cs.position = r.position + r.size * 0.5
		bounds.add_child(cs)
	add_child(bounds)


func spawn_initial_resources() -> void:
	for node in get_tree().get_nodes_in_group("resource_nodes"):
		if is_instance_valid(node):
			node.queue_free()

	var used_tiles: Dictionary = {}
	# Reserve plot + 1-tile buffer around plot
	for x in range(GameState.PLOT_MIN_X - 1, GameState.PLOT_MAX_X + 2):
		for y in range(GameState.PLOT_MIN_Y - 1, GameState.PLOT_MAX_Y + 2):
			used_tiles[Vector2i(x, y)] = "buffer"

	var rng := RandomNumberGenerator.new()
	rng.seed = 42077

	var candidates: Array[Vector2i] = []
	for x in range(1, GameState.GRID_COLS - 1):
		for y in range(1, GameState.GRID_ROWS - 1):
			var t := Vector2i(x, y)
			if not used_tiles.has(t):
				candidates.append(t)

	# Shuffle deterministically
	for i in range(candidates.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := candidates[i]
		candidates[i] = candidates[j]
		candidates[j] = tmp

	var counts := {
		ResourceNode.Kind.TREE: 38,
		ResourceNode.Kind.ROCK: 18,
		ResourceNode.Kind.BERRY: 16,
		ResourceNode.Kind.IRON: 10,
	}

	var idx := 0
	for kind in counts.keys():
		var target_count: int = counts[kind]
		var placed := 0
		while placed < target_count and idx < candidates.size():
			var t := candidates[idx]
			idx += 1
			# Ensure minimum 2-tile spacing from other nodes for clean navigation
			var too_close := false
			for dx in range(-1, 2):
				for dy in range(-1, 2):
					if used_tiles.has(t + Vector2i(dx, dy)) and (dx != 0 or dy != 0):
						# Allow occasional cluster, skip if exact neighbor already occupied
						if used_tiles.get(t + Vector2i(dx, dy)) == "node":
							too_close = true
							break
				if too_close:
					break
			if too_close:
				continue

			used_tiles[t] = "node"
			var rn := ResourceNode.new()
			rn.setup(kind, t, game_state, weather_system)
			rn.position = GameState.tile_to_world_center(t)
			entities.add_child(rn)
			placed += 1


func _build_terrain_texture() -> ImageTexture:
	var w := GameState.WORLD_WIDTH
	var h := GameState.WORLD_HEIGHT
	var ts := GameState.TILE_SIZE
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)

	var base_moss := Color(0.20, 0.31, 0.18)
	img.fill(base_moss)

	var rng := RandomNumberGenerator.new()
	rng.seed = 1337

	# Organic mossy ground patches across the clearing
	for _i in range(260):
		var cx := rng.randi_range(0, w - 1)
		var cy := rng.randi_range(0, h - 1)
		var rad := rng.randi_range(16, 46)
		var patch_col := Color(0.18, 0.28, 0.16) if rng.randf() < 0.5 else Color(0.23, 0.35, 0.20)
		_fill_circle(img, cx, cy, rad, patch_col)

	# 16x12 homestead plot checkerboard grass
	var grass_a := Color(0.28, 0.42, 0.22)
	var grass_b := Color(0.26, 0.39, 0.20)
	for gx in range(GameState.PLOT_MIN_X, GameState.PLOT_MAX_X + 1):
		for gy in range(GameState.PLOT_MIN_Y, GameState.PLOT_MAX_Y + 1):
			var col := grass_a if ((gx + gy) % 2 == 0) else grass_b
			img.fill_rect(Rect2i(gx * ts, gy * ts, ts, ts), col)

	# Subtle cobblestone pad under 2x2 Central Hearth
	var hearth_rect := Rect2i(19 * ts - 6, 13 * ts - 6, ts * 2 + 12, ts * 2 + 12)
	img.fill_rect(hearth_rect, Color(0.32, 0.29, 0.24))

	# Handcrafted wooden log-rail fence around 16x12 perimeter (with 2-tile openings at N/S/E/W)
	var px0 := GameState.PLOT_MIN_X * ts
	var py0 := GameState.PLOT_MIN_Y * ts
	var px1 := (GameState.PLOT_MAX_X + 1) * ts
	var py1 := (GameState.PLOT_MAX_Y + 1) * ts
	var mid_x := (GameState.PLOT_MIN_X + GameState.PLOT_MAX_X + 1) / 2 # 20
	var mid_y := (GameState.PLOT_MIN_Y + GameState.PLOT_MAX_Y + 1) / 2 # 14

	var rail_col := Color(0.50, 0.33, 0.20)
	var post_col := Color(0.60, 0.41, 0.24)

	# Horizontal rails (top & bottom)
	for gx in range(GameState.PLOT_MIN_X, GameState.PLOT_MAX_X + 1):
		if gx == mid_x - 1 or gx == mid_x:
			continue
		img.fill_rect(Rect2i(gx * ts, py0 - 4, ts, 8), OUTLINE)
		img.fill_rect(Rect2i(gx * ts + 1, py0 - 2, ts - 2, 4), rail_col)
		img.fill_rect(Rect2i(gx * ts, py1 - 4, ts, 8), OUTLINE)
		img.fill_rect(Rect2i(gx * ts + 1, py1 - 2, ts - 2, 4), rail_col)

	# Vertical rails (left & right)
	for gy in range(GameState.PLOT_MIN_Y, GameState.PLOT_MAX_Y + 1):
		if gy == mid_y - 1 or gy == mid_y:
			continue
		img.fill_rect(Rect2i(px0 - 4, gy * ts, 8, ts), OUTLINE)
		img.fill_rect(Rect2i(px0 - 2, gy * ts + 1, 4, ts - 2), rail_col)
		img.fill_rect(Rect2i(px1 - 4, gy * ts, 8, ts), OUTLINE)
		img.fill_rect(Rect2i(px1 - 2, gy * ts + 1, 4, ts - 2), rail_col)

	# Fence posts along perimeter & corners
	for gx in range(GameState.PLOT_MIN_X, GameState.PLOT_MAX_X + 2):
		if gx == mid_x:
			continue
		_draw_post(img, gx * ts, py0, post_col)
		_draw_post(img, gx * ts, py1, post_col)
	for gy in range(GameState.PLOT_MIN_Y, GameState.PLOT_MAX_Y + 2):
		if gy == mid_y:
			continue
		_draw_post(img, px0, gy * ts, post_col)
		_draw_post(img, px1, gy * ts, post_col)

	return ImageTexture.create_from_image(img)


func _draw_post(img: Image, cx: int, cy: int, col: Color) -> void:
	img.fill_rect(Rect2i(cx - 6, cy - 6, 12, 12), OUTLINE)
	img.fill_rect(Rect2i(cx - 4, cy - 4, 8, 8), col)


func _fill_circle(img: Image, cx: int, cy: int, rad: int, col: Color) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var r2 := rad * rad
	for y in range(maxi(0, cy - rad), mini(h, cy + rad + 1)):
		for x in range(maxi(0, cx - rad), mini(w, cx + rad + 1)):
			var dx := x - cx
			var dy := y - cy
			if dx * dx + dy * dy <= r2:
				img.set_pixel(x, y, col)


class HearthNode extends StaticBody2D:
	const HEARTH_OUTLINE := Color(0.14, 0.11, 0.09)
	var game_state: GameState = null
	var _light: PointLight2D = null
	var _phase: float = 0.0

	func _ready() -> void:
		add_to_group("hearth")
		collision_layer = 4
		collision_mask = 0
		var cs := CollisionShape2D.new()
		var circle := CircleShape2D.new()
		circle.radius = 36.0
		cs.shape = circle
		add_child(cs)

		_light = PointLight2D.new()
		_light.texture = game_state.get_radial_light_texture() if game_state != null else null
		_light.color = Color(1.0, 0.68, 0.28)
		_light.energy = 1.45
		_light.texture_scale = 2.8
		_light.blend_mode = Light2D.BLEND_MODE_ADD
		add_child(_light)

	func _process(delta: float) -> void:
		_phase += delta * 7.0
		if _light != null:
			var night_boost := 1.45 if (game_state != null and game_state.is_night) else 0.55
			_light.energy = night_boost + sin(_phase) * 0.14
		queue_redraw()

	func _draw() -> void:
		# Soft warm ground glow
		draw_circle(Vector2.ZERO, 46.0, Color(0.95, 0.52, 0.14, 0.16))
		# Stone ring
		for i in range(10):
			var a := float(i) / 10.0 * TAU
			var sp := Vector2(cos(a) * 28.0, sin(a) * 24.0)
			draw_circle(sp, 9.0, Color(0.48, 0.50, 0.52))
			draw_arc(sp, 9.0, 0.0, TAU, 12, HEARTH_OUTLINE, 2.0)

		# Charred logs
		draw_line(Vector2(-16, 4), Vector2(16, -4), Color(0.32, 0.20, 0.12), 7.0)
		draw_line(Vector2(-14, -6), Vector2(14, 6), Color(0.38, 0.24, 0.14), 7.0)

		# Layered animated flames
		var f1 := sin(_phase) * 3.0
		var f2 := cos(_phase * 1.3) * 2.5
		var outer := PackedVector2Array([
			Vector2(-16, 4), Vector2(-10, -16 + f1), Vector2(0, -30 + f2),
			Vector2(11, -15 - f1), Vector2(16, 4)
		])
		draw_colored_polygon(outer, Color(1.40, 0.58, 0.16))
		var inner := PackedVector2Array([
			Vector2(-9, 4), Vector2(-5, -10 - f2), Vector2(0, -21 + f1),
			Vector2(6, -10 + f2), Vector2(9, 4)
		])
		draw_colored_polygon(inner, Color(1.55, 1.15, 0.35))
		draw_circle(Vector2(0, -3), 5.0, Color(1.60, 1.45, 0.85))
