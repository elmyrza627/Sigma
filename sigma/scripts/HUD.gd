extends CanvasLayer
class_name HUD

signal play_pressed(difficulty: int)
signal continue_pressed
signal perk_selected(perk_id: String)
signal call_night_pressed
signal eat_pressed
signal forge_toggle_pressed
signal pause_toggle_pressed
signal mute_toggle_pressed
signal restart_pressed
signal endless_pressed
signal title_pressed
signal hotbar_selected(slot: int)
signal forge_action_pressed(action_id: String)

var game_state: GameState = null
var weather_system: WeatherSystem = null

# Trailing damage bars
var _player_trail: float = 100.0
var _hearth_trail: float = 200.0

# Top-Left widgets
var _hud_root: Control = null
var _hp_bar: ProgressBar = null
var _hp_trail_bar: ProgressBar = null
var _hp_label: Label = null
var _food_bar: ProgressBar = null
var _food_label: Label = null
var _hearth_bar: ProgressBar = null
var _hearth_trail_bar: ProgressBar = null
var _hearth_label: Label = null
var _res_label: Label = null

# Top-Center widgets
var _phase_label: Label = null
var _weather_label: Label = null
var _day_progress: ProgressBar = null
var _call_night_btn: Button = null
var _banner_panel: PanelContainer = null
var _banner_label: Label = null
var _banner_timer: float = 0.0

# Top-Right widgets
var _score_label: Label = null
var _mute_btn: Button = null

# Bottom-Center Hotbar
var _hint_label: Label = null
var _hover_hint: String = ""
var _slot_buttons: Array[Button] = []

# Modals
var _title_overlay: Control = null
var _title_best_label: Label = null
var _continue_btn: Button = null
var _std_btn: Button = null
var _hc_btn: Button = null
var _selected_diff: int = GameState.Difficulty.STANDARD

var _forge_overlay: Control = null
var _forge_buttons: Dictionary = {}

var _perk_overlay: Control = null
var _perk_buttons: Array[Button] = []
var _perk_choices: Array[String] = []

var _pause_overlay: Control = null
var _end_overlay: Control = null
var _end_title: Label = null
var _end_body: Label = null
var _endless_btn: Button = null


func setup(p_gs: GameState, p_ws: WeatherSystem) -> void:
	game_state = p_gs
	weather_system = p_ws
	_refresh_all()


func _ready() -> void:
	layer = 10
	_build_hud()
	_build_title_overlay()
	_build_forge_overlay()
	_build_perk_overlay()
	_build_pause_overlay()
	_build_end_overlay()


func _process(delta: float) -> void:
	if game_state == null:
		return

	# Smooth trailing HP bars
	_player_trail = lerpf(_player_trail, game_state.player_hp, minf(1.0, delta * 4.5))
	_hearth_trail = lerpf(_hearth_trail, game_state.hearth_hp, minf(1.0, delta * 4.5))
	if _hp_trail_bar != null:
		_hp_trail_bar.max_value = game_state.player_max_hp
		_hp_trail_bar.value = _player_trail
	if _hearth_trail_bar != null:
		_hearth_trail_bar.max_value = game_state.hearth_max_hp
		_hearth_trail_bar.value = _hearth_trail

	if _day_progress != null and not game_state.is_night:
		_day_progress.value = (game_state.day_timer / GameState.DAY_DURATION) * 100.0

	if _banner_timer > 0.0:
		_banner_timer -= delta
		if _banner_timer <= 0.0 and _banner_panel != null:
			_banner_panel.visible = false


func show_banner(title: String, subtitle: String, _col: Color = Color.WHITE) -> void:
	if _banner_panel == null or _banner_label == null:
		return
	_banner_label.text = "%s  —  %s" % [title, subtitle] if not subtitle.is_empty() else title
	_banner_panel.visible = true
	_banner_timer = 3.6


func sync_mode(mode: int) -> void:
	if _hud_root != null:
		_hud_root.visible = (mode != GameState.Mode.TITLE)
	if _title_overlay != null:
		_title_overlay.visible = (mode == GameState.Mode.TITLE)
		if _title_best_label != null and game_state != null:
			_title_best_label.text = "Best Score: %d" % game_state.best_score
		if _continue_btn != null and game_state != null:
			var has_save := game_state.has_active_save()
			_continue_btn.visible = has_save
			if has_save:
				_continue_btn.text = "CONTINUE (Day %d)" % game_state.get_saved_day()
	if _forge_overlay != null:
		_forge_overlay.visible = (mode == GameState.Mode.FORGE)
		if mode == GameState.Mode.FORGE:
			_refresh_forge()
	if _perk_overlay != null:
		_perk_overlay.visible = (mode == GameState.Mode.PERK_CHOICE)
	if _pause_overlay != null:
		_pause_overlay.visible = (mode == GameState.Mode.PAUSED)
	if _end_overlay != null:
		_end_overlay.visible = (mode == GameState.Mode.VICTORY or mode == GameState.Mode.GAME_OVER)
		if mode == GameState.Mode.VICTORY:
			_end_title.text = "VICTORY — 5 NIGHTS SURVIVED!"
			_end_body.text = "Score: %d  |  Best: %d\nRaiders Defeated: %d  |  Structures Built: %d" % [
				game_state.score, game_state.best_score, game_state.kills, game_state.structures_built
			]
			_endless_btn.visible = true
		elif mode == GameState.Mode.GAME_OVER:
			_end_title.text = "THE HEARTH HAS FALLEN"
			_end_body.text = "%s\n\nNight Reached: %d  |  Score: %d  |  Best: %d" % [
				game_state.game_over_reason, game_state.day, game_state.score, game_state.best_score
			]
			_endless_btn.visible = false


func show_perk_choices(choices: Array[String]) -> void:
	_perk_choices = choices
	for i in range(_perk_buttons.size()):
		var b := _perk_buttons[i]
		if i < choices.size():
			var pid := choices[i]
			var info: Dictionary = GameState.PERK_DEFS.get(pid, {})
			b.text = "%s\n%s" % [info.get("name", pid), info.get("desc", "")]
			b.visible = true
		else:
			b.visible = false


func set_hover_hint(hint_text: String) -> void:
	_hover_hint = hint_text
	if _hint_label != null:
		if not _hover_hint.is_empty():
			_hint_label.text = _hover_hint
		else:
			refresh_hotbar()


func _refresh_all() -> void:
	if game_state == null:
		return
	refresh_stats()
	refresh_resources()
	refresh_phase()
	refresh_hotbar()
	refresh_score()


func refresh_stats() -> void:
	if game_state == null or _hp_bar == null:
		return
	_hp_bar.max_value = game_state.player_max_hp
	_hp_bar.value = game_state.player_hp
	_hp_label.text = "HP %d/%d" % [int(ceil(game_state.player_hp)), int(game_state.player_max_hp)]

	_food_bar.max_value = game_state.max_hunger
	_food_bar.value = game_state.hunger
	_food_label.text = "Fed %d%%" % int(round(game_state.hunger))

	_hearth_bar.max_value = game_state.hearth_max_hp
	_hearth_bar.value = game_state.hearth_hp
	var h_pct := int(round((game_state.hearth_hp / maxf(1.0, game_state.hearth_max_hp)) * 100.0))
	_hearth_label.text = "Hearth %d%%" % h_pct


func refresh_resources() -> void:
	if game_state == null or _res_label == null:
		return
	_res_label.text = "Wood: %d   Stone: %d   Food: %d   Iron: %d" % [
		game_state.wood, game_state.stone, game_state.food, game_state.iron
	]
	if _forge_overlay != null and _forge_overlay.visible:
		_refresh_forge()


func refresh_phase() -> void:
	if game_state == null or _phase_label == null:
		return
	var icon := "[Moon]" if game_state.is_night else "[Sun]"
	_phase_label.text = "%s  Day %d · %s" % [icon, game_state.day, game_state.current_phase]
	if weather_system != null and _weather_label != null:
		_weather_label.text = "%s · %s · %s" % [
			weather_system.get_season_name(),
			weather_system.get_weather_name(),
			weather_system.get_modifier_text()
		]
	if _call_night_btn != null:
		_call_night_btn.visible = not game_state.is_night
	if _day_progress != null:
		_day_progress.visible = not game_state.is_night


func refresh_score(_new_score: int = 0) -> void:
	if game_state == null or _score_label == null:
		return
	_score_label.text = "SCORE %d" % game_state.score


func refresh_mute() -> void:
	if game_state == null or _mute_btn == null:
		return
	_mute_btn.text = "Muted [M]" if game_state.muted else "Sound [M]"


func refresh_hotbar(_slot: int = 0) -> void:
	if game_state == null:
		return
	for i in range(_slot_buttons.size()):
		var btn := _slot_buttons[i]
		var active := (i == game_state.active_slot)
		btn.add_theme_stylebox_override("normal", _make_wood_box(active))
		btn.add_theme_stylebox_override("hover", _make_wood_box(true))

	if _hint_label != null:
		match game_state.active_slot:
			0:
				_hint_label.text = "%s · Click trees, rocks, wildlife & enemies (Hold to harvest)" % game_state.get_tool_name()
			1:
				_hint_label.text = "Timber Wall (3 Wood) · Solid log barricade that blocks raiders"
			2:
				_hint_label.text = "Berry Planter (4 Wood, 2 Stone) · Grows food, ripens at dawn"
			3:
				_hint_label.text = "Watchtower Turret (5 Wood, 4 Stone, 1 Iron) · Auto-fires at raiders"
			4:
				_hint_label.text = "Brazier Torch (3 Wood, 2 Stone) · Night light & snow warmth"
			5:
				_hint_label.text = "Spike Trap (2 Wood, 3 Stone) · Damages & staggers ground raiders"


func _refresh_forge() -> void:
	if game_state == null:
		return
	var stoke: Button = _forge_buttons.get("stoke")
	if stoke != null:
		stoke.disabled = not game_state.can_afford({"wood": 4, "stone": 1}) or game_state.hearth_hp >= game_state.hearth_max_hp

	var repair: Button = _forge_buttons.get("repair")
	if repair != null:
		repair.disabled = not game_state.can_afford({"wood": 5, "stone": 4})

	var t2: Button = _forge_buttons.get("tier2")
	if t2 != null:
		if game_state.tool_tier >= 2:
			t2.text = "Iron Axe & Blade  [OWNED]"
			t2.disabled = true
		else:
			t2.text = "Iron Axe & Blade (6W, 4S, 2I) — Higher damage & reach"
			t2.disabled = not game_state.can_afford({"wood": 6, "stone": 4, "iron": 2})

	var t3: Button = _forge_buttons.get("tier3")
	if t3 != null:
		if game_state.tool_tier >= 3:
			t3.text = "Emberforged Cleaver  [OWNED]"
			t3.disabled = true
		else:
			t3.text = "Emberforged Cleaver (8W, 6S, 5I) — Wide cleave + burn DoT"
			t3.disabled = game_state.tool_tier < 2 or not game_state.can_afford({"wood": 8, "stone": 6, "iron": 5})

	var lantern: Button = _forge_buttons.get("lantern")
	if lantern != null:
		if game_state.has_sun_lantern:
			lantern.text = "Sun-Oil Lantern  [OWNED]"
			lantern.disabled = true
		else:
			lantern.text = "Sun-Oil Lantern (4W, 3S, 2I) — Expands night vision radius"
			lantern.disabled = not game_state.can_afford({"wood": 4, "stone": 3, "iron": 2})


func _make_wood_box(highlight: bool = false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.14, 0.10, 0.08, 0.92)
	sb.border_color = Color(0.95, 0.76, 0.34) if highlight else Color(0.58, 0.41, 0.24)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


func _make_bar(fill_col: Color, height: int = 14) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(180, height)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.08, 0.06, 0.05, 0.95)
	bg.set_corner_radius_all(4)
	var fg := StyleBoxFlat.new()
	fg.bg_color = fill_col
	fg.set_corner_radius_all(4)
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fg)
	return bar


func _make_button(txt: String) -> Button:
	var b := Button.new()
	b.text = txt
	b.add_theme_stylebox_override("normal", _make_wood_box(false))
	b.add_theme_stylebox_override("hover", _make_wood_box(true))
	b.add_theme_stylebox_override("pressed", _make_wood_box(true))
	b.add_theme_color_override("font_color", Color(0.98, 0.94, 0.84))
	return b


func _build_hud() -> void:
	_hud_root = Control.new()
	_hud_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hud_root)

	# TOP-LEFT PANEL
	var tl := PanelContainer.new()
	tl.position = Vector2(14, 14)
	tl.add_theme_stylebox_override("panel", _make_wood_box())
	_hud_root.add_child(tl)

	var tl_v := VBoxContainer.new()
	tl_v.add_theme_constant_override("separation", 5)
	tl.add_child(tl_v)

	# HP bar with trailing bar underneath
	var hp_row := HBoxContainer.new()
	tl_v.add_child(hp_row)
	var hp_stack := Control.new()
	hp_stack.custom_minimum_size = Vector2(180, 16)
	hp_row.add_child(hp_stack)
	_hp_trail_bar = _make_bar(Color(0.98, 0.88, 0.65), 16)
	_hp_trail_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	hp_stack.add_child(_hp_trail_bar)
	_hp_bar = _make_bar(Color(0.82, 0.24, 0.22), 16)
	_hp_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	var empty_bg := StyleBoxEmpty.new()
	_hp_bar.add_theme_stylebox_override("background", empty_bg)
	hp_stack.add_child(_hp_bar)
	_hp_label = Label.new()
	_hp_label.text = "HP 100/100"
	_hp_label.add_theme_font_size_override("font_size", 12)
	hp_row.add_child(_hp_label)

	# Food bar + Eat [Q]
	var food_row := HBoxContainer.new()
	tl_v.add_child(food_row)
	_food_bar = _make_bar(Color(0.32, 0.68, 0.30), 14)
	_food_bar.custom_minimum_size = Vector2(125, 14)
	food_row.add_child(_food_bar)
	_food_label = Label.new()
	_food_label.text = "Fed 100%"
	_food_label.add_theme_font_size_override("font_size", 12)
	food_row.add_child(_food_label)
	var eat_btn := _make_button("Eat [Q]")
	eat_btn.add_theme_font_size_override("font_size", 11)
	eat_btn.pressed.connect(func(): eat_pressed.emit())
	food_row.add_child(eat_btn)

	# Hearth bar with trailing bar
	var hearth_row := HBoxContainer.new()
	tl_v.add_child(hearth_row)
	var h_stack := Control.new()
	h_stack.custom_minimum_size = Vector2(180, 15)
	hearth_row.add_child(h_stack)
	_hearth_trail_bar = _make_bar(Color(1.0, 0.90, 0.68), 15)
	_hearth_trail_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	h_stack.add_child(_hearth_trail_bar)
	_hearth_bar = _make_bar(Color(0.95, 0.52, 0.16), 15)
	_hearth_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hearth_bar.add_theme_stylebox_override("background", empty_bg)
	h_stack.add_child(_hearth_bar)
	_hearth_label = Label.new()
	_hearth_label.text = "Hearth 100%"
	_hearth_label.add_theme_font_size_override("font_size", 12)
	hearth_row.add_child(_hearth_label)

	_res_label = Label.new()
	_res_label.add_theme_font_size_override("font_size", 13)
	_res_label.add_theme_color_override("font_color", Color(0.98, 0.90, 0.72))
	tl_v.add_child(_res_label)

	# TOP-CENTER DIAL
	var tc_wrap := VBoxContainer.new()
	tc_wrap.set_anchors_preset(Control.PRESET_CENTER_TOP)
	tc_wrap.position = Vector2(-210, 14)
	tc_wrap.custom_minimum_size = Vector2(420, 0)
	tc_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(tc_wrap)

	var tc := PanelContainer.new()
	tc.add_theme_stylebox_override("panel", _make_wood_box())
	tc_wrap.add_child(tc)

	var tc_v := VBoxContainer.new()
	tc_v.add_theme_constant_override("separation", 4)
	tc.add_child(tc_v)

	var top_line := HBoxContainer.new()
	top_line.alignment = BoxContainer.ALIGNMENT_CENTER
	tc_v.add_child(top_line)

	_phase_label = Label.new()
	_phase_label.text = "[Sun] Day 1 · Dawn"
	_phase_label.add_theme_font_size_override("font_size", 15)
	top_line.add_child(_phase_label)

	_call_night_btn = _make_button("Call Night")
	_call_night_btn.add_theme_font_size_override("font_size", 12)
	_call_night_btn.pressed.connect(func(): call_night_pressed.emit())
	top_line.add_child(_call_night_btn)

	_weather_label = Label.new()
	_weather_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_weather_label.add_theme_font_size_override("font_size", 12)
	_weather_label.add_theme_color_override("font_color", Color(0.85, 0.90, 0.96))
	tc_v.add_child(_weather_label)

	_day_progress = _make_bar(Color(0.96, 0.76, 0.28), 6)
	_day_progress.custom_minimum_size = Vector2(360, 6)
	tc_v.add_child(_day_progress)

	_banner_panel = PanelContainer.new()
	_banner_panel.visible = false
	_banner_panel.add_theme_stylebox_override("panel", _make_wood_box(true))
	tc_wrap.add_child(_banner_panel)
	_banner_label = Label.new()
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_label.add_theme_font_size_override("font_size", 13)
	_banner_panel.add_child(_banner_label)

	# TOP-RIGHT BAR
	var tr := PanelContainer.new()
	tr.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	tr.position = Vector2(-360, 14)
	tr.add_theme_stylebox_override("panel", _make_wood_box())
	_hud_root.add_child(tr)

	var tr_h := HBoxContainer.new()
	tr_h.add_theme_constant_override("separation", 6)
	tr.add_child(tr_h)

	_score_label = Label.new()
	_score_label.text = "SCORE 0"
	_score_label.add_theme_font_size_override("font_size", 14)
	_score_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.42))
	tr_h.add_child(_score_label)

	var forge_btn := _make_button("Forge [E]")
	forge_btn.pressed.connect(func(): forge_toggle_pressed.emit())
	tr_h.add_child(forge_btn)

	_mute_btn = _make_button("Sound [M]")
	_mute_btn.pressed.connect(func(): mute_toggle_pressed.emit())
	tr_h.add_child(_mute_btn)

	var pause_btn := _make_button("Pause [P]")
	pause_btn.pressed.connect(func(): pause_toggle_pressed.emit())
	tr_h.add_child(pause_btn)

	var restart_btn := _make_button("Restart [R]")
	restart_btn.pressed.connect(func(): restart_pressed.emit())
	tr_h.add_child(restart_btn)

	# BOTTOM-CENTER HOTBAR
	var bc_wrap := VBoxContainer.new()
	bc_wrap.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bc_wrap.position = Vector2(-330, -86)
	bc_wrap.custom_minimum_size = Vector2(660, 0)
	bc_wrap.alignment = BoxContainer.ALIGNMENT_CENTER
	_hud_root.add_child(bc_wrap)

	_hint_label = Label.new()
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.add_theme_font_size_override("font_size", 13)
	_hint_label.add_theme_color_override("font_color", Color(0.98, 0.94, 0.82))
	bc_wrap.add_child(_hint_label)

	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 6)
	bc_wrap.add_child(hb)

	var slot_labels := [
		"0: Axe",
		"1: Wall\n3W",
		"2: Planter\n4W 2S",
		"3: Turret\n5W 4S 1I",
		"4: Brazier\n3W 2S",
		"5: Spikes\n2W 3S",
	]
	for i in range(slot_labels.size()):
		var b := _make_button(slot_labels[i])
		b.custom_minimum_size = Vector2(96, 46)
		b.add_theme_font_size_override("font_size", 12)
		var slot_idx := i
		b.pressed.connect(func(): hotbar_selected.emit(slot_idx))
		hb.add_child(b)
		_slot_buttons.append(b)


func _build_title_overlay() -> void:
	_title_overlay = Control.new()
	_title_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_title_overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_title_overlay.add_child(center)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _make_wood_box(true))
	center.add_child(panel)

	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(420, 0)
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)

	var title := Label.new()
	title.text = "HEARTHPLOT"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 36)
	title.add_theme_color_override("font_color", Color(1.0, 0.82, 0.38))
	v.add_child(title)

	var sub := Label.new()
	sub.text = "Tend the clearing. Fortify the homestead. Survive 5 Nights."
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 14)
	v.add_child(sub)

	_title_best_label = Label.new()
	_title_best_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_best_label.add_theme_font_size_override("font_size", 15)
	_title_best_label.add_theme_color_override("font_color", Color(0.88, 0.94, 0.72))
	v.add_child(_title_best_label)

	var diff_row := HBoxContainer.new()
	diff_row.alignment = BoxContainer.ALIGNMENT_CENTER
	diff_row.add_theme_constant_override("separation", 10)
	v.add_child(diff_row)

	_std_btn = _make_button("Standard")
	_hc_btn = _make_button("Hardcore")
	_std_btn.pressed.connect(func(): _select_diff(GameState.Difficulty.STANDARD))
	_hc_btn.pressed.connect(func(): _select_diff(GameState.Difficulty.HARDCORE))
	diff_row.add_child(_std_btn)
	diff_row.add_child(_hc_btn)
	_select_diff(GameState.Difficulty.STANDARD)

	_continue_btn = _make_button("CONTINUE (Day 1)")
	_continue_btn.custom_minimum_size = Vector2(220, 42)
	_continue_btn.add_theme_font_size_override("font_size", 16)
	_continue_btn.visible = false
	_continue_btn.pressed.connect(func(): continue_pressed.emit())
	v.add_child(_continue_btn)

	var play_btn := _make_button("NEW GAME")
	play_btn.custom_minimum_size = Vector2(220, 44)
	play_btn.add_theme_font_size_override("font_size", 18)
	play_btn.pressed.connect(func(): play_pressed.emit(_selected_diff))
	v.add_child(play_btn)

	var controls := Label.new()
	controls.text = "WASD: Move  |  LMB/J: Swing/Build  |  Space/Shift: Dash\nQ: Eat  |  0-5: Hotbar  |  U: Upgrade  |  X: Demolish  |  E: Forge  |  P: Pause  |  M: Mute"
	controls.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	controls.add_theme_font_size_override("font_size", 11)
	controls.add_theme_color_override("font_color", Color(0.82, 0.76, 0.66))
	v.add_child(controls)


func _select_diff(diff: int) -> void:
	_selected_diff = diff
	if _std_btn != null:
		_std_btn.add_theme_stylebox_override("normal", _make_wood_box(diff == GameState.Difficulty.STANDARD))
	if _hc_btn != null:
		_hc_btn.add_theme_stylebox_override("normal", _make_wood_box(diff == GameState.Difficulty.HARDCORE))


func _build_perk_overlay() -> void:
	_perk_overlay = Control.new()
	_perk_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_perk_overlay.visible = false
	add_child(_perk_overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_perk_overlay.add_child(center)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _make_wood_box(true))
	center.add_child(panel)

	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(480, 0)
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)

	var hdr := Label.new()
	hdr.text = "DAWN HEARTH BLESSING — CHOOSE 1 OF 3"
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hdr.add_theme_font_size_override("font_size", 19)
	hdr.add_theme_color_override("font_color", Color(1.0, 0.84, 0.38))
	v.add_child(hdr)

	for i in range(3):
		var b := _make_button("Perk")
		b.custom_minimum_size = Vector2(450, 56)
		b.add_theme_font_size_override("font_size", 14)
		var idx := i
		b.pressed.connect(func():
			if idx < _perk_choices.size():
				perk_selected.emit(_perk_choices[idx])
		)
		v.add_child(b)
		_perk_buttons.append(b)


func _build_forge_overlay() -> void:
	_forge_overlay = Control.new()
	_forge_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_forge_overlay.visible = false
	add_child(_forge_overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_forge_overlay.add_child(center)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _make_wood_box(true))
	center.add_child(panel)

	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(480, 0)
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)

	var hdr := Label.new()
	hdr.text = "HEARTH & FORGE UPGRADES"
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hdr.add_theme_font_size_override("font_size", 20)
	hdr.add_theme_color_override("font_color", Color(1.0, 0.80, 0.36))
	v.add_child(hdr)

	var items := [
		["stoke", "Stoke Hearth (4W, 1S) — Restore +40% Hearth HP"],
		["repair", "Reinforce Plot (5W, 4S) — Repair all structures"],
		["tier2", "Iron Axe & Blade (6W, 4S, 2I) — Higher damage & reach"],
		["tier3", "Emberforged Cleaver (8W, 6S, 5I) — Wide cleave + burn DoT"],
		["lantern", "Sun-Oil Lantern (4W, 3S, 2I) — Expands night vision radius"],
	]
	for item in items:
		var id: String = item[0]
		var b := _make_button(item[1])
		b.custom_minimum_size = Vector2(440, 38)
		b.pressed.connect(func(): forge_action_pressed.emit(id))
		v.add_child(b)
		_forge_buttons[id] = b

	var close_btn := _make_button("Close [E / Esc]")
	close_btn.pressed.connect(func(): forge_toggle_pressed.emit())
	v.add_child(close_btn)


func _build_pause_overlay() -> void:
	_pause_overlay = Control.new()
	_pause_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_overlay.visible = false
	add_child(_pause_overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_overlay.add_child(center)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _make_wood_box(true))
	center.add_child(panel)

	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(300, 0)
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)

	var lbl := Label.new()
	lbl.text = "PAUSED"
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 24)
	v.add_child(lbl)

	var res_btn := _make_button("Resume [P]")
	res_btn.pressed.connect(func(): pause_toggle_pressed.emit())
	v.add_child(res_btn)

	var rst_btn := _make_button("Restart [R]")
	rst_btn.pressed.connect(func(): restart_pressed.emit())
	v.add_child(rst_btn)

	var ttl_btn := _make_button("Title Screen")
	ttl_btn.pressed.connect(func(): title_pressed.emit())
	v.add_child(ttl_btn)


func _build_end_overlay() -> void:
	_end_overlay = Control.new()
	_end_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_end_overlay.visible = false
	add_child(_end_overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_end_overlay.add_child(center)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _make_wood_box(true))
	center.add_child(panel)

	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(420, 0)
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)

	_end_title = Label.new()
	_end_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_end_title.add_theme_font_size_override("font_size", 24)
	_end_title.add_theme_color_override("font_color", Color(1.0, 0.82, 0.38))
	v.add_child(_end_title)

	_end_body = Label.new()
	_end_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_end_body.add_theme_font_size_override("font_size", 15)
	v.add_child(_end_body)

	_endless_btn = _make_button("Continue Endless Mode")
	_endless_btn.pressed.connect(func(): endless_pressed.emit())
	v.add_child(_endless_btn)

	var retry_btn := _make_button("Play Again [R]")
	retry_btn.pressed.connect(func(): restart_pressed.emit())
	v.add_child(retry_btn)

	var ttl_btn := _make_button("Title Screen")
	ttl_btn.pressed.connect(func(): title_pressed.emit())
	v.add_child(ttl_btn)
