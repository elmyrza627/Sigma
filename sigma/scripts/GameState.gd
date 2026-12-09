extends Node
class_name GameState

const WORLD_WIDTH: int = 1920
const WORLD_HEIGHT: int = 1344
const TILE_SIZE: int = 48
const GRID_COLS: int = 40
const GRID_ROWS: int = 28

# 16x12 homestead plot centered inside 40x28 clearing
const PLOT_MIN_X: int = 12
const PLOT_MAX_X: int = 27
const PLOT_MIN_Y: int = 8
const PLOT_MAX_Y: int = 19

# 2x2 Central Hearth tiles: (19,13), (20,13), (19,14), (20,14)
const HEARTH_TILES: Array[Vector2i] = [
	Vector2i(19, 13), Vector2i(20, 13),
	Vector2i(19, 14), Vector2i(20, 14)
]
const HEARTH_CENTER := Vector2(960.0, 672.0)

const DAY_DURATION: float = 52.0
const VICTORY_NIGHTS: int = 5
const SAVE_PATH: String = "user://hearthplot_save.json"

enum Mode { TITLE, PLAYING, PAUSED, FORGE, PERK_CHOICE, VICTORY, GAME_OVER }
enum Difficulty { STANDARD, HARDCORE }

const PERK_DEFS: Dictionary = {
	"barbed_spikes": {
		"name": "Barbed Spikes",
		"desc": "Spike Traps slow ground raiders by 35% for 2s."
	},
	"ember_bolts": {
		"name": "Ember Bolts",
		"desc": "Watchtower bolts ignite raiders for burning DoT."
	},
	"rich_veins": {
		"name": "Rich Veins",
		"desc": "+1 bonus Iron when mining Iron Veins."
	},
	"fleetfoot": {
		"name": "Fleetfoot",
		"desc": "-25% Dash cooldown for nimble dodging."
	},
	"abundant_harvest": {
		"name": "Abundant Harvest",
		"desc": "+1 extra berry when harvesting ripe Berry Planters."
	},
	"sturdy_timber": {
		"name": "Sturdy Timber",
		"desc": "+30% max HP for all built structures."
	},
	"hearth_warmth": {
		"name": "Hearth's Warmth",
		"desc": "+50% HP regeneration near Hearth or Braziers."
	},
	"keen_edge": {
		"name": "Keen Edge",
		"desc": "+15% melee combat damage and resource harvest speed."
	},
	"thick_cloak": {
		"name": "Thick Cloak",
		"desc": "Reduce incoming enemy damage by 15%."
	},
	"forager_eye": {
		"name": "Forager's Eye",
		"desc": "+1 bonus Wood from Trees and +1 Food from Bushes."
	},
}

signal mode_changed(new_mode: int)
signal resources_changed
signal stats_changed
signal phase_changed(phase_name: String, is_night: bool)
signal night_started(night_number: int)
signal dawn_started(day_number: int)
signal dusk_started(day_number: int)
signal banner_requested(title: String, subtitle: String, color: Color)
signal hotbar_changed(slot: int)
signal score_changed(new_score: int)
signal game_over_triggered(reason: String)
signal victory_triggered

var mode: int = Mode.TITLE
var difficulty: int = Difficulty.STANDARD
var endless_mode: bool = false

var wood: int = 6
var stone: int = 4
var food: int = 4
var iron: int = 0

var player_hp: float = 100.0
var player_max_hp: float = 100.0
var hunger: float = 100.0
var max_hunger: float = 100.0

var hearth_hp: float = 200.0
var hearth_max_hp: float = 200.0

var tool_tier: int = 1
var has_sun_lantern: bool = false
var active_slot: int = 0
var active_perks: Array[String] = []

var day: int = 1
var is_night: bool = false
var day_timer: float = 0.0
var current_phase: String = "Dawn"

var score: int = 0
var best_score: int = 0
var kills: int = 0
var resources_gathered: int = 0
var structures_built: int = 0
var game_over_reason: String = ""

var muted: bool = false

var _radial_light_tex: ImageTexture = null
var _saved_run_cache: Dictionary = {}


func _ready() -> void:
	load_best_score()


func get_radial_light_texture() -> ImageTexture:
	if _radial_light_tex != null:
		return _radial_light_tex
	var size := 256
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var center := Vector2(size * 0.5, size * 0.5)
	var max_r := size * 0.5
	for y in range(size):
		for x in range(size):
			var d := Vector2(x + 0.5, y + 0.5).distance_to(center) / max_r
			var a := 0.0
			if d < 1.0:
				var t := 1.0 - d
				a = t * t * (3.0 - 2.0 * t)
				a = pow(a, 1.35)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
	_radial_light_tex = ImageTexture.create_from_image(img)
	return _radial_light_tex


func reset_for_new_run(selected_difficulty: int) -> void:
	difficulty = selected_difficulty
	endless_mode = false
	if difficulty == Difficulty.HARDCORE:
		wood = 4
		stone = 2
		food = 3
		iron = 0
		hearth_max_hp = 160.0
		hearth_hp = 160.0
	else:
		wood = 8
		stone = 5
		food = 5
		iron = 0
		hearth_max_hp = 200.0
		hearth_hp = 200.0

	player_max_hp = 100.0
	player_hp = 100.0
	max_hunger = 100.0
	hunger = 100.0
	tool_tier = 1
	has_sun_lantern = false
	active_slot = 0
	active_perks.clear()

	day = 1
	is_night = false
	day_timer = 0.0
	current_phase = "Dawn"

	score = 0
	kills = 0
	resources_gathered = 0
	structures_built = 0
	game_over_reason = ""

	resources_changed.emit()
	stats_changed.emit()
	score_changed.emit(score)
	hotbar_changed.emit(active_slot)
	phase_changed.emit(current_phase, is_night)


func set_mode(new_mode: int) -> void:
	if mode == new_mode:
		return
	mode = new_mode
	mode_changed.emit(mode)


func set_active_slot(slot: int) -> void:
	var clamped := clampi(slot, 0, 5)
	if active_slot != clamped:
		active_slot = clamped
		hotbar_changed.emit(active_slot)


func has_perk(perk_id: String) -> bool:
	return perk_id in active_perks


func add_perk(perk_id: String) -> void:
	if not (perk_id in active_perks) and PERK_DEFS.has(perk_id):
		active_perks.append(perk_id)


func get_random_perk_choices(count: int = 3) -> Array[String]:
	var pool: Array[String] = []
	for k in PERK_DEFS.keys():
		if not (k in active_perks):
			pool.append(String(k))
	pool.shuffle()
	var out: Array[String] = []
	for i in range(mini(count, pool.size())):
		out.append(pool[i])
	return out


func add_resource(res_type: String, amount: int) -> void:
	if amount <= 0:
		return
	match res_type:
		"wood":
			wood += amount
		"stone":
			stone += amount
		"food":
			food += amount
		"iron":
			iron += amount
	resources_gathered += amount
	add_score(amount * 5)
	resources_changed.emit()


func can_afford(cost: Dictionary) -> bool:
	return wood >= cost.get("wood", 0) \
		and stone >= cost.get("stone", 0) \
		and food >= cost.get("food", 0) \
		and iron >= cost.get("iron", 0)


func spend_resources(cost: Dictionary) -> bool:
	if not can_afford(cost):
		return false
	wood -= cost.get("wood", 0)
	stone -= cost.get("stone", 0)
	food -= cost.get("food", 0)
	iron -= cost.get("iron", 0)
	resources_changed.emit()
	return true


func add_score(points: int) -> void:
	if difficulty == Difficulty.HARDCORE:
		points = int(round(points * 1.5))
	score += points
	if score > best_score:
		best_score = score
		save_best_score()
	score_changed.emit(score)


func damage_hearth(amount: float) -> void:
	if mode != Mode.PLAYING and mode != Mode.FORGE:
		return
	hearth_hp = maxf(0.0, hearth_hp - amount)
	stats_changed.emit()
	if hearth_hp <= 0.0:
		trigger_game_over("The Central Hearth was extinguished.")


func heal_hearth_percent(pct: float) -> void:
	hearth_hp = minf(hearth_max_hp, hearth_hp + hearth_max_hp * pct)
	stats_changed.emit()


func damage_player(amount: float) -> void:
	if mode != Mode.PLAYING and mode != Mode.FORGE:
		return
	var dmg := amount
	if has_perk("thick_cloak"):
		dmg *= 0.85
	player_hp = maxf(0.0, player_hp - dmg)
	stats_changed.emit()
	if player_hp <= 0.0:
		trigger_game_over("You succumbed to the wilderness.")


func heal_player(amount: float) -> void:
	player_hp = minf(player_max_hp, player_hp + amount)
	stats_changed.emit()


func trigger_game_over(reason: String) -> void:
	if mode == Mode.GAME_OVER or mode == Mode.VICTORY:
		return
	game_over_reason = reason
	clear_active_run()
	save_best_score()
	set_mode(Mode.GAME_OVER)
	game_over_triggered.emit(reason)


func trigger_victory() -> void:
	add_score(500)
	save_best_score()
	set_mode(Mode.VICTORY)
	victory_triggered.emit()


func advance_day_timer(delta: float) -> void:
	if is_night:
		return
	day_timer += delta
	var prev_phase := current_phase
	var frac := day_timer / DAY_DURATION
	if frac < 0.20:
		current_phase = "Dawn"
	elif frac < 0.50:
		current_phase = "Morning"
	elif frac < 0.80:
		current_phase = "Afternoon"
	else:
		current_phase = "Dusk"

	if current_phase != prev_phase:
		phase_changed.emit(current_phase, false)
		if current_phase == "Dusk":
			dusk_started.emit(day)

	if day_timer >= DAY_DURATION:
		start_night()


func start_night() -> void:
	if is_night:
		return
	is_night = true
	current_phase = "Night"
	phase_changed.emit(current_phase, true)
	night_started.emit(day)


func complete_night() -> void:
	if not is_night:
		return
	add_score(150 * day)
	if day >= VICTORY_NIGHTS and not endless_mode:
		trigger_victory()
		return
	day += 1
	is_night = false
	day_timer = 0.0
	current_phase = "Dawn"
	phase_changed.emit(current_phase, false)
	dawn_started.emit(day)


func get_tool_name() -> String:
	match tool_tier:
		1:
			return "Stone Axe"
		2:
			return "Iron Axe & Blade"
		3:
			return "Emberforged Cleaver"
		_:
			return "Axe"


func get_tool_damage() -> float:
	var base := 22.0
	match tool_tier:
		1:
			base = 22.0
		2:
			base = 36.0
		3:
			base = 52.0
	if has_perk("keen_edge"):
		base *= 1.15
	return base


func get_tool_reach() -> float:
	match tool_tier:
		1:
			return 64.0
		2:
			return 78.0
		3:
			return 92.0
		_:
			return 64.0


static func is_inside_plot(tile: Vector2i) -> bool:
	return tile.x >= PLOT_MIN_X and tile.x <= PLOT_MAX_X \
		and tile.y >= PLOT_MIN_Y and tile.y <= PLOT_MAX_Y


static func is_hearth_tile(tile: Vector2i) -> bool:
	return tile in HEARTH_TILES


static func world_to_tile(pos: Vector2) -> Vector2i:
	return Vector2i(int(floor(pos.x / TILE_SIZE)), int(floor(pos.y / TILE_SIZE)))


static func tile_to_world_center(tile: Vector2i) -> Vector2:
	return Vector2((tile.x + 0.5) * TILE_SIZE, (tile.y + 0.5) * TILE_SIZE)


func has_active_save() -> bool:
	return not _saved_run_cache.is_empty() and int(_saved_run_cache.get("day", 0)) >= 1


func get_saved_day() -> int:
	return int(_saved_run_cache.get("day", 1))


func load_best_score() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		return
	var text := file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		best_score = int(parsed.get("best_score", 0))
		var run_data: Variant = parsed.get("active_run", {})
		if run_data is Dictionary and not run_data.is_empty():
			_saved_run_cache = run_data


func save_best_score() -> void:
	_write_save_file(_saved_run_cache)


func save_active_run(structures_data: Array, player_pos: Vector2) -> void:
	_saved_run_cache = {
		"day": day,
		"difficulty": difficulty,
		"endless_mode": endless_mode,
		"score": score,
		"kills": kills,
		"resources_gathered": resources_gathered,
		"structures_built": structures_built,
		"wood": wood,
		"stone": stone,
		"food": food,
		"iron": iron,
		"player_hp": player_hp,
		"hunger": hunger,
		"player_x": player_pos.x,
		"player_y": player_pos.y,
		"hearth_hp": hearth_hp,
		"hearth_max_hp": hearth_max_hp,
		"tool_tier": tool_tier,
		"has_sun_lantern": has_sun_lantern,
		"active_perks": active_perks.duplicate(),
		"structures": structures_data,
	}
	_write_save_file(_saved_run_cache)


func clear_active_run() -> void:
	_saved_run_cache = {}
	_write_save_file({})


func load_active_run() -> Dictionary:
	return _saved_run_cache.duplicate(true)


func _write_save_file(run_dict: Dictionary) -> void:
	var data := {
		"best_score": best_score,
		"last_score": score,
		"active_run": run_dict,
	}
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify(data))
	file.close()
