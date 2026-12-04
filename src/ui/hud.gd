class_name Hud
extends CanvasLayer
## Heads-up display and menus, built from code: crosshair (with charge arc), health, stamina
## and magic resource bars, abilities with their keys, the hotbar of techniques, a context hint,
## controls panel, debug info,
## messages, and the pause overlay (click to play, mouse and sprint settings, the training dummy's
## attacks).
## Presentation only: it reads the world and the player and reports clicks to Main. Magic is
## shown through MagicSystem's generic queries, so other kinds of magic need no HUD changes.

signal resume_requested
signal settings_changed(sensitivity: float, invert_y: bool)
## The sprint setting was changed: a PlayerInput.SprintMode.
signal sprint_mode_changed(mode: int)
## The training dummy's attacks were changed: a TrainingDummyController.Attacks and Sizes.
signal dummy_attacks_changed(attacks: int, sizes: int)

const ACCENT := Color(0.96, 0.63, 0.26)
const TEXT_COLOR := Color(0.95, 0.94, 0.91)
const MUTED_TEXT := Color(0.78, 0.77, 0.74)
const PANEL_COLOR := Color(0.07, 0.08, 0.11, 0.84)
const STAMINA_COLOR := Color(0.55, 0.85, 0.42)
const STAMINA_REFUSED_COLOR := Color(0.95, 0.3, 0.25)
const MARGIN := 20
## The hotbar shows at least this many slots (empty ones too), and its slots' size (pixels).
const HOTBAR_MIN_SLOTS := 6
const HOTBAR_SLOT_SIZE := Vector2(84.0, 46.0)

var _world: World
var _player: GameCharacter

var _root: Control
var _crosshair: Crosshair
var _vitals: VBoxContainer
var _health_bar: ProgressBar
var _health_label: Label
## Stamina (what dashing, walls and gliding cost): its bar, and the red flash when a move is
## refused for lack of it.
var _stamina_bar: ProgressBar
var _stamina_fill: StyleBoxFlat
var _stamina_flash := 0.0
var _resource_bars: Array[ProgressBar] = []
var _resource_fills: Array[StyleBoxFlat] = []
var _resource_labels: Array[Label] = []
var _ability_row: HBoxContainer
var _ability_labels: Array[Label] = []
## What switching element would change to, and its key, at the end of the ability row.
var _switch_label: Label
var _ability_hint: Label
## The hotbar (MagicSystem.get_hotbar()): a row of slots under the abilities, each with its key, the
## technique's name and its frame (outlined in the element's colour when picked).
var _hotbar_row: HBoxContainer
var _hotbar_names: Array[Label] = []
var _hotbar_keys: Array[Label] = []
var _hotbar_frames: Array[StyleBoxFlat] = []
## Mastery level and what it allows, under the magic resource bars.
var _status_label: Label
var _help_panel: PanelContainer
var _hint_label: Label
var _debug_label: Label
var _message_label: Label
var _message_time := 0.0
var _overlay: ColorRect
var _sensitivity_slider: HSlider
var _sensitivity_value: Label
var _invert_check: CheckBox
## One toggle button per PlayerInput.SprintMode, in its order.
var _sprint_buttons: Array[Button] = []
## One toggle button per TrainingDummyController.Attacks, and per TrainingDummyController.Sizes.
var _dummy_attack_buttons: Array[Button] = []
var _dummy_size_buttons: Array[Button] = []
var _controls_scroll: ScrollContainer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 10
	_build()


func _process(delta: float) -> void:
	if _message_time > 0.0:
		_message_time = maxf(_message_time - delta, 0.0)
		_message_label.modulate.a = clampf(_message_time / 0.4, 0.0, 1.0)
	if _debug_label.visible:
		_update_debug_text()
	_update_stamina(delta)
	_update_magic_display()


func setup(world: World, player: GameCharacter) -> void:
	_world = world
	_player = player
	_player.health_changed.connect(_on_health_changed)
	_player.died.connect(_on_player_died)
	_player.respawned.connect(_on_player_respawned)
	_player.movement_event.connect(_on_player_movement_event)
	_on_health_changed(_player.health, _player.max_health)
	_build_magic_display()
	if _player.magic != null:
		_player.magic.abilities_changed.connect(_on_abilities_changed)


func set_paused(paused: bool) -> void:
	_overlay.visible = paused
	_crosshair.visible = not paused
	_hint_label.visible = not paused
	_ability_hint.visible = not paused


func toggle_help() -> void:
	_help_panel.visible = not _help_panel.visible


func toggle_debug() -> void:
	_debug_label.visible = not _debug_label.visible


func is_help_visible() -> bool:
	return _help_panel.visible


func is_debug_visible() -> bool:
	return _debug_label.visible


## Shows a short centred message that fades out after `duration` seconds.
func show_message(text: String, duration: float) -> void:
	_message_label.text = text
	_message_time = duration
	_message_label.modulate.a = 1.0


## Displays the current settings in the pause overlay (without emitting settings_changed).
func show_settings(sensitivity: float, invert_y: bool) -> void:
	_sensitivity_slider.set_value_no_signal(sensitivity)
	_sensitivity_value.text = "%.2fx" % sensitivity
	_invert_check.set_pressed_no_signal(invert_y)


## Displays the sprint setting in the pause overlay (without emitting sprint_mode_changed).
func show_sprint_mode(mode: int) -> void:
	for i in _sprint_buttons.size():
		_sprint_buttons[i].set_pressed_no_signal(i == mode)


## The sprint setting as chosen in the pause overlay.
func get_sprint_mode() -> int:
	for i in _sprint_buttons.size():
		if _sprint_buttons[i].button_pressed:
			return i
	return PlayerInput.SprintMode.HOLD


## Chooses a sprint setting as a click on its button would (for checks). It is applied even when
## that button is already chosen.
func choose_sprint_mode(mode: int) -> void:
	if _sprint_buttons[mode].button_pressed:
		sprint_mode_changed.emit(mode)
	else:
		_sprint_buttons[mode].button_pressed = true


#region Building

func _build() -> void:
	_root = Control.new()
	_root.name = "Root"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = _make_theme()
	add_child(_root)

	_crosshair = Crosshair.new()
	_crosshair.name = "Crosshair"
	_root.add_child(_crosshair)

	_build_health()
	_build_hint()
	_build_ability_area()
	_build_help_panel()
	_build_debug()
	_build_message()
	_build_overlay()


func _build_health() -> void:
	var box := VBoxContainer.new()
	box.name = "Vitals"
	box.add_theme_constant_override("separation", 4)
	_vitals = box
	_health_label = Label.new()
	box.add_child(_health_label)
	_health_bar = ProgressBar.new()
	_health_bar.custom_minimum_size = Vector2(280.0, 16.0)
	_health_bar.show_percentage = false
	_health_bar.add_theme_stylebox_override("background", _flat_box(Color(0.0, 0.0, 0.0, 0.5), 4))
	_health_bar.add_theme_stylebox_override("fill", _flat_box(Color(0.86, 0.27, 0.22), 4))
	box.add_child(_health_bar)
	# Stamina: a thin bar right under the health, as it changes all the time.
	_stamina_fill = _flat_box(STAMINA_COLOR, 3)
	_stamina_bar = ProgressBar.new()
	_stamina_bar.custom_minimum_size = Vector2(280.0, 7.0)
	_stamina_bar.show_percentage = false
	_stamina_bar.max_value = 1.0
	_stamina_bar.value = 1.0
	_stamina_bar.add_theme_stylebox_override("background", _flat_box(Color(0.0, 0.0, 0.0, 0.5), 3))
	_stamina_bar.add_theme_stylebox_override("fill", _stamina_fill)
	box.add_child(_stamina_bar)
	_add_anchored(box, Control.PRESET_BOTTOM_LEFT)


func _build_hint() -> void:
	_hint_label = Label.new()
	_hint_label.name = "Hint"
	_hint_label.text = "%s  Controls      %s  Pause" % [
		GameActions.first_key_name(GameActions.TOGGLE_HELP),
		GameActions.first_key_name(GameActions.PAUSE)]
	_hint_label.add_theme_color_override("font_color", MUTED_TEXT)
	_add_anchored(_hint_label, Control.PRESET_BOTTOM_RIGHT)


func _build_help_panel() -> void:
	_help_panel = PanelContainer.new()
	_help_panel.name = "HelpPanel"
	_help_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	_help_panel.add_child(column)
	var title := Label.new()
	title.text = "Controls"
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", ACCENT)
	column.add_child(title)
	column.add_child(_make_controls_grid())
	_help_panel.visible = false
	_add_anchored(_help_panel, Control.PRESET_TOP_RIGHT)


func _build_debug() -> void:
	_debug_label = Label.new()
	_debug_label.name = "Debug"
	_debug_label.add_theme_font_size_override("font_size", 14)
	_debug_label.visible = false
	_add_anchored(_debug_label, Control.PRESET_TOP_LEFT)


func _build_message() -> void:
	_message_label = Label.new()
	_message_label.name = "Message"
	_message_label.add_theme_font_size_override("font_size", 26)
	_message_label.add_theme_constant_override("outline_size", 6)
	_message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message_label.modulate.a = 0.0
	_root.add_child(_message_label)
	_message_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 90)
	_message_label.grow_horizontal = Control.GROW_DIRECTION_BOTH


## Full-screen pause overlay: title, "click to play", controls and mouse settings.
func _build_overlay() -> void:
	_overlay = ColorRect.new()
	_overlay.name = "PauseOverlay"
	_overlay.color = Color(0.03, 0.04, 0.06, 0.72)
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay.gui_input.connect(_on_overlay_input)
	_root.add_child(_overlay)
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_PASS
	_overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# Clicks on the panel pass through to the overlay, so clicking anywhere starts the game,
	# except on the settings widgets, which keep their clicks.
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	center.add_child(panel)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_PASS
	column.add_theme_constant_override("separation", 10)
	panel.add_child(column)

	var title := Label.new()
	title.text = "ELEMENTAL COMBAT"
	title.add_theme_font_size_override("font_size", 34)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "Earth and water prototype · the whole arena is matter: dig it, tear it out, break it, bend its water"
	subtitle.add_theme_color_override("font_color", MUTED_TEXT)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(subtitle)
	var play := Label.new()
	play.text = "Click to play"
	play.add_theme_font_size_override("font_size", 24)
	play.add_theme_color_override("font_color", ACCENT)
	play.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(play)
	column.add_child(HSeparator.new())

	var sensitivity_row := HBoxContainer.new()
	sensitivity_row.mouse_filter = Control.MOUSE_FILTER_PASS
	sensitivity_row.add_theme_constant_override("separation", 12)
	var sensitivity_label := Label.new()
	sensitivity_label.text = "Mouse sensitivity"
	sensitivity_row.add_child(sensitivity_label)
	_sensitivity_slider = HSlider.new()
	_sensitivity_slider.min_value = 0.2
	_sensitivity_slider.max_value = 3.0
	_sensitivity_slider.step = 0.05
	_sensitivity_slider.value = 1.0
	_sensitivity_slider.custom_minimum_size = Vector2(220.0, 0.0)
	_sensitivity_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_sensitivity_slider.focus_mode = Control.FOCUS_NONE
	_sensitivity_slider.value_changed.connect(_on_sensitivity_changed)
	sensitivity_row.add_child(_sensitivity_slider)
	_sensitivity_value = Label.new()
	_sensitivity_value.custom_minimum_size = Vector2(50.0, 0.0)
	sensitivity_row.add_child(_sensitivity_value)
	column.add_child(sensitivity_row)

	_invert_check = CheckBox.new()
	_invert_check.text = "Invert vertical look"
	_invert_check.focus_mode = Control.FOCUS_NONE
	_invert_check.toggled.connect(_on_invert_toggled)
	column.add_child(_invert_check)

	column.add_child(_make_sprint_row())
	column.add_child(_make_dummy_rows())
	column.add_child(HSeparator.new())

	# The controls list is longer than a small window: it scrolls (with the wheel), and its height
	# follows the window so the settings above always stay on screen.
	_controls_scroll = ScrollContainer.new()
	_controls_scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	_controls_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_controls_scroll.add_child(_make_controls_grid())
	column.add_child(_controls_scroll)
	get_viewport().size_changed.connect(_fit_controls_scroll)
	_fit_controls_scroll()


func _fit_controls_scroll() -> void:
	var height := get_viewport().get_visible_rect().size.y
	_controls_scroll.custom_minimum_size.y = clampf(height - 470.0, 160.0, 900.0)


## The sprint setting: only by holding the dash key, or also by double-tapping a direction.
func _make_sprint_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_theme_constant_override("separation", 12)
	var label := Label.new()
	label.text = "Sprint"
	row.add_child(label)
	var group := ButtonGroup.new()
	var dash_key := GameActions.first_key_name(GameActions.DASH)
	var texts := ["Hold %s only" % dash_key, "Also double-tap a direction (until you stop)"]
	for mode in texts.size():
		var button := Button.new()
		button.text = texts[mode]
		button.toggle_mode = true
		button.button_group = group
		button.focus_mode = Control.FOCUS_NONE
		button.button_pressed = mode == PlayerInput.SprintMode.DOUBLE_TAP
		button.toggled.connect(func(on: bool) -> void:
			if on:
				sprint_mode_changed.emit(mode))
		row.add_child(button)
		_sprint_buttons.append(button)
	return row


## The training dummy's attacks: what it throws (nothing, earth, water or both) and how big.
func _make_dummy_rows() -> VBoxContainer:
	var rows := VBoxContainer.new()
	rows.mouse_filter = Control.MOUSE_FILTER_PASS
	rows.add_theme_constant_override("separation", 6)
	var choices := [["Training dummy", ["Stands still", "Throws earth", "Throws water", "Earth and water"], _dummy_attack_buttons],
		["Its attacks", ["Small", "Large", "Small and large"], _dummy_size_buttons]]
	for choice: Array in choices:
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_PASS
		row.add_theme_constant_override("separation", 12)
		var label := Label.new()
		label.text = choice[0]
		row.add_child(label)
		var group := ButtonGroup.new()
		var buttons: Array[Button] = choice[2]
		var texts: Array = choice[1]
		for i in texts.size():
			var button := Button.new()
			button.text = texts[i]
			button.toggle_mode = true
			button.button_group = group
			button.focus_mode = Control.FOCUS_NONE
			button.button_pressed = i == 0
			button.toggled.connect(func(on: bool) -> void:
				if on:
					dummy_attacks_changed.emit(_chosen(_dummy_attack_buttons), _chosen(_dummy_size_buttons)))
			row.add_child(button)
			buttons.append(button)
		rows.add_child(row)
	return rows


## Chooses the training dummy's attacks as clicks on their buttons would (for checks), and tells
## Main (dummy_attacks_changed) even when they were already chosen.
func choose_dummy_attacks(attacks: int, sizes: int) -> void:
	_dummy_attack_buttons[attacks].set_pressed_no_signal(true)
	_dummy_size_buttons[sizes].set_pressed_no_signal(true)
	dummy_attacks_changed.emit(attacks, sizes)


## Which of a row of toggle buttons is down (its index).
func _chosen(buttons: Array[Button]) -> int:
	for i in buttons.size():
		if buttons[i].button_pressed:
			return i
	return 0


## Bottom centre: the context hint above the list of abilities and their keys, and the hotbar under
## them.
func _build_ability_area() -> void:
	var column := VBoxContainer.new()
	column.name = "Abilities"
	column.alignment = BoxContainer.ALIGNMENT_END
	column.add_theme_constant_override("separation", 8)
	_ability_hint = Label.new()
	_ability_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ability_hint.add_theme_font_size_override("font_size", 17)
	column.add_child(_ability_hint)
	_ability_row = HBoxContainer.new()
	_ability_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_ability_row.add_theme_constant_override("separation", 10)
	column.add_child(_ability_row)
	_hotbar_row = HBoxContainer.new()
	_hotbar_row.name = "Hotbar"
	_hotbar_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_hotbar_row.add_theme_constant_override("separation", 6)
	column.add_child(_hotbar_row)
	_root.add_child(column)
	column.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, MARGIN)
	column.grow_horizontal = Control.GROW_DIRECTION_BOTH
	column.grow_vertical = Control.GROW_DIRECTION_BEGIN


## Creates a bar per magic resource (under health) and a label per ability.
func _build_magic_display() -> void:
	var magic := _player.magic
	if magic == null:
		return
	for bar_info in magic.get_resource_bars():
		var label := Label.new()
		_vitals.add_child(label)
		var bar := ProgressBar.new()
		bar.custom_minimum_size = Vector2(280.0, 10.0)
		bar.show_percentage = false
		var fill := _flat_box(bar_info.get("color", Color.WHITE), 3)
		bar.add_theme_stylebox_override("background", _flat_box(Color(0.0, 0.0, 0.0, 0.5), 3))
		bar.add_theme_stylebox_override("fill", fill)
		_vitals.add_child(bar)
		_resource_labels.append(label)
		_resource_bars.append(bar)
		_resource_fills.append(fill)
	_status_label = Label.new()
	_status_label.add_theme_color_override("font_color", MUTED_TEXT)
	_status_label.add_theme_font_size_override("font_size", 14)
	_vitals.add_child(_status_label)
	_build_ability_labels()


## A label per ability of the magic in hand, and what switching would change to.
func _build_ability_labels() -> void:
	for label in _ability_labels:
		label.queue_free()
	_ability_labels.clear()
	if _switch_label != null:
		_switch_label.queue_free()
		_switch_label = null
	var magic := _player.magic
	for entry in magic.get_ability_entries():
		var label := Label.new()
		label.add_theme_stylebox_override("normal", _flat_box(Color(0.0, 0.0, 0.0, 0.45), 6, 12.0, 5.0))
		_ability_row.add_child(label)
		_ability_labels.append(label)
	var switch_hint := magic.get_switch_hint()
	if switch_hint != "":
		_switch_label = Label.new()
		_switch_label.text = GameActions.fill_key_names(switch_hint)
		_switch_label.add_theme_color_override("font_color", MUTED_TEXT)
		_switch_label.add_theme_stylebox_override("normal", _flat_box(Color(0.0, 0.0, 0.0, 0.3), 6, 10.0, 5.0))
		_ability_row.add_child(_switch_label)
	_build_hotbar()
	_update_magic_display()


## A slot per technique of the element in hand (at least HOTBAR_MIN_SLOTS, at most one per hotbar
## key): its key at the top left, its name in the middle.
func _build_hotbar() -> void:
	for slot in _hotbar_row.get_children():
		slot.queue_free()
	_hotbar_names.clear()
	_hotbar_keys.clear()
	_hotbar_frames.clear()
	var count := mini(maxi(HOTBAR_MIN_SLOTS, _player.magic.get_hotbar().size()), GameActions.HOTBAR_SLOTS.size())
	for i in count:
		var frame := _flat_box(Color(0.0, 0.0, 0.0, 0.45), 6, 8.0, 3.0)
		var slot := PanelContainer.new()
		slot.custom_minimum_size = HOTBAR_SLOT_SIZE
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_theme_stylebox_override("panel", frame)
		var column := VBoxContainer.new()
		column.add_theme_constant_override("separation", 0)
		slot.add_child(column)
		var key := Label.new()
		key.text = GameActions.first_key_name(GameActions.HOTBAR_SLOTS[i])
		key.add_theme_font_size_override("font_size", 12)
		column.add_child(key)
		var title := Label.new()
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title.add_theme_font_size_override("font_size", 15)
		column.add_child(title)
		_hotbar_row.add_child(slot)
		_hotbar_names.append(title)
		_hotbar_keys.append(key)
		_hotbar_frames.append(frame)


## The hotbar's slots, for checks: each slot's technique name ("" when empty), with "*" in front
## of the one picked.
func get_hotbar_texts() -> PackedStringArray:
	var texts := PackedStringArray()
	var slots := _player.magic.get_hotbar() if _player != null and _player.magic != null else ([] as Array[Dictionary])
	for i in _hotbar_names.size():
		var picked: bool = i < slots.size() and slots[i].get("selected", false)
		texts.append(("*" if picked else "") + _hotbar_names[i].text)
	return texts


## The magic's abilities changed (an element switch): list them again, and say so.
func _on_abilities_changed() -> void:
	_build_ability_labels()
	show_message(_player.magic.get_display_name(), 1.0)


## Text of each ability label, for checks: "Element · Ability  Key".
func get_ability_texts() -> PackedStringArray:
	var texts := PackedStringArray()
	for label in _ability_labels:
		texts.append(label.text)
	return texts


func _update_magic_display() -> void:
	if _player == null or _player.magic == null:
		_crosshair.charge = -1.0
		return
	var magic := _player.magic
	var bars := magic.get_resource_bars()
	for i in mini(bars.size(), _resource_bars.size()):
		var info: Dictionary = bars[i]
		_resource_bars[i].max_value = info.get("max", 100.0)
		_resource_bars[i].value = info.get("value", 0.0)
		_resource_labels[i].text = "%s  %d" % [info.get("name", ""), floori(info.get("value", 0.0))]
		_resource_fills[i].bg_color = info.get("color", Color.WHITE)
	if _status_label != null:
		_status_label.text = magic.get_status_text()
	var entries := magic.get_ability_entries()
	for i in mini(entries.size(), _ability_labels.size()):
		var entry: Dictionary = entries[i]
		var keys := GameActions.fill_key_names("{%s}" % entry.get("button", &""))
		_ability_labels[i].text = "%s · %s  %s" % [magic.get_display_name(), entry.get("name", ""), keys]
		var active: bool = entry.get("active", false)
		_ability_labels[i].add_theme_color_override("font_color", entry.get("color", ACCENT) if active else TEXT_COLOR)
	var slots := magic.get_hotbar()
	for i in _hotbar_names.size():
		var slot: Dictionary = slots[i] if i < slots.size() else {}
		var title: String = slot.get("name", "")
		var picked: bool = slot.get("selected", false)
		var color: Color = slot.get("color", ACCENT)
		_hotbar_names[i].text = title
		_hotbar_names[i].add_theme_color_override("font_color", color.lightened(0.25) if picked else TEXT_COLOR)
		_hotbar_keys[i].add_theme_color_override("font_color", MUTED_TEXT if title != "" else Color(MUTED_TEXT, 0.45))
		var frame := _hotbar_frames[i]
		frame.bg_color = Color(0.0, 0.0, 0.0, 0.62 if picked else (0.42 if title != "" else 0.2))
		frame.border_color = color
		frame.set_border_width_all(2 if picked else 0)
	_ability_hint.text = GameActions.fill_key_names(magic.get_hint())
	_crosshair.charge = magic.get_charge()


func _update_stamina(delta: float) -> void:
	if _player == null or _player.motor == null:
		return
	_stamina_bar.value = _player.motor.get_stamina_share()
	if _stamina_flash > 0.0 or _stamina_fill.bg_color != STAMINA_COLOR:
		_stamina_flash = maxf(_stamina_flash - delta * 2.5, 0.0)
		_stamina_fill.bg_color = STAMINA_COLOR.lerp(STAMINA_REFUSED_COLOR, _stamina_flash)


## Two columns: the keys currently bound to each action, and what they do.
func _make_controls_grid() -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.mouse_filter = Control.MOUSE_FILTER_PASS
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 6)
	for row: Array in GameActions.CONTROL_ROWS:
		var keys: Variant = row[1]
		var keys_text: String = keys if keys is String else GameActions.keys_text(keys)
		var keycap := Label.new()
		keycap.text = keys_text
		keycap.add_theme_color_override("font_color", ACCENT)
		keycap.add_theme_stylebox_override("normal", _flat_box(Color(1.0, 1.0, 1.0, 0.08), 4, 8.0, 2.0))
		keycap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		grid.add_child(keycap)
		var description := Label.new()
		description.text = row[0]
		grid.add_child(description)
	return grid


func _make_theme() -> Theme:
	var ui_theme := Theme.new()
	ui_theme.default_font_size = 16
	ui_theme.set_color("font_color", "Label", TEXT_COLOR)
	ui_theme.set_color("font_outline_color", "Label", Color(0.0, 0.0, 0.0, 0.85))
	ui_theme.set_constant("outline_size", "Label", 4)
	ui_theme.set_stylebox("panel", "PanelContainer", _flat_box(PANEL_COLOR, 8, 18.0, 14.0))
	ui_theme.set_color("font_color", "CheckBox", TEXT_COLOR)
	return ui_theme


func _flat_box(color: Color, radius: int, margin_x := 0.0, margin_y := 0.0) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(radius)
	box.content_margin_left = margin_x
	box.content_margin_right = margin_x
	box.content_margin_top = margin_y
	box.content_margin_bottom = margin_y
	return box


## Adds `control` to a screen corner with a margin; it grows towards the screen centre.
func _add_anchored(control: Control, preset: Control.LayoutPreset) -> void:
	_root.add_child(control)
	control.set_anchors_and_offsets_preset(preset, Control.PRESET_MODE_MINSIZE, MARGIN)
	var right := preset == Control.PRESET_TOP_RIGHT or preset == Control.PRESET_BOTTOM_RIGHT
	var bottom := preset == Control.PRESET_BOTTOM_LEFT or preset == Control.PRESET_BOTTOM_RIGHT
	control.grow_horizontal = Control.GROW_DIRECTION_BEGIN if right else Control.GROW_DIRECTION_END
	control.grow_vertical = Control.GROW_DIRECTION_BEGIN if bottom else Control.GROW_DIRECTION_END

#endregion


func _update_debug_text() -> void:
	var lines := PackedStringArray()
	var fps := Engine.get_frames_per_second()
	lines.append("%d FPS  (%.1f ms)" % [fps, 1000.0 / maxf(fps, 1.0)])
	lines.append("Renderer: %s  ·  Physics: %s" % [
		ProjectSettings.get_setting("rendering/renderer/rendering_method"),
		ProjectSettings.get_setting("physics/3d/physics_engine")])
	lines.append("Draw calls: %d" % RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	if _player != null:
		var at := _player.global_position
		lines.append("Player: %s  ·  %.1f m/s  ·  stamina %d" % [_player.get_state_name(), _player.velocity.length(), roundi(_player.motor.stamina)])
		lines.append("Position: %.1f, %.1f, %.1f" % [at.x, at.y, at.z])
	if _world != null:
		lines.append("Objects created: %d" % _world.get_spawned_count())
		var water := _world.water
		if water != null:
			lines.append("Water: %.2f m³  ·  %d tiles moving  ·  %.2f ms per frame" % [_world.total_water_volume(), water.awake_tile_count(), water.average_ms])
		if _world.liquids != null and _world.liquids.body_count() > 0:
			lines.append("Water in the air: %d bodies, %d parcels  ·  %.2f ms per frame" % [_world.liquids.body_count(), _world.liquids.parcel_count(), _world.liquids.last_step_ms])
	_debug_label.text = "\n".join(lines)


func _on_overlay_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
		get_viewport().gui_release_focus()
		resume_requested.emit()


func _on_sensitivity_changed(value: float) -> void:
	_sensitivity_value.text = "%.2fx" % value
	settings_changed.emit(value, _invert_check.button_pressed)


func _on_invert_toggled(pressed: bool) -> void:
	settings_changed.emit(_sensitivity_slider.value, pressed)


func _on_health_changed(current: float, maximum: float) -> void:
	_health_bar.max_value = maximum
	_health_bar.value = current
	_health_label.text = "Health  %d / %d" % [ceili(current), roundi(maximum)]


func _on_player_movement_event(kind: StringName, _details: Dictionary) -> void:
	if kind == &"stamina_refused":
		_stamina_flash = 1.0
	elif kind == &"pinned":
		show_message("Pinned! Crawl out from under it", 1.6)


func _on_player_died() -> void:
	show_message("Crushed! Respawning..." if _player.is_crushed() else "Defeated! Respawning...", _player.respawn_delay)


func _on_player_respawned() -> void:
	_message_time = 0.0
	_message_label.modulate.a = 0.0
