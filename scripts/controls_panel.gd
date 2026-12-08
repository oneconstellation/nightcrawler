extends MarginContainer

signal back
const Bindings = preload("res://scripts/control_bindings.gd")

var bindings: Bindings
var cells: Array[Button] = []
var conflict := Label.new()
var active: Button
var pending := 0
var status := Label.new()
var transfer := Button.new()
var cancel := Button.new()
var clear_slot := Button.new()
var scroll := ScrollContainer.new()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["top", "bottom", "left", "right"]:
		add_theme_constant_override("margin_" + side, 12)
	theme = Theme.new()
	theme.default_font = preload("res://fonts/Ithaca.ttf")
	theme.default_font_size = 16
	var column := VBoxContainer.new()
	add_child(column)
	var heading := Label.new()
	heading.text = "STEROWANIE"
	heading.add_theme_color_override("font_color", Color(0.79, 0.64, 0.35))
	column.add_child(heading)
	var header := HBoxContainer.new()
	column.add_child(header)
	for title in ["Akcja", "Podstawowe", "Dodatkowe"]:
		var label := Label.new()
		label.text = title
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		header.add_child(label)
	column.add_child(scroll)
	scroll.follow_focus = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var grid := GridContainer.new()
	grid.columns = 3
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)
	for action in Bindings.ACTIONS:
		var name_label := Label.new()
		name_label.text = Bindings.ACTIONS[action][0]
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(name_label)
		for slot in 2:
			var button := Button.new()
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.custom_minimum_size.y = 28
			button.set_meta("action", action)
			button.set_meta("slot", slot)
			var field := VBoxContainer.new()
			field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(field)
			field.add_child(button)
			cells.append(button)
			button.pressed.connect(begin.bind(button))
	conflict.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	conflict.add_theme_color_override("font_color", Color(0.94, 0.78, 0.50))
	cells[0].get_parent().add_child(conflict)
	var footer_wrap := MarginContainer.new()
	footer_wrap.add_theme_constant_override("margin_top", 12)
	column.add_child(footer_wrap)
	var footer := VBoxContainer.new()
	footer_wrap.add_child(footer)
	footer.add_child(status)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var commands := HBoxContainer.new()
	footer.add_child(commands)
	for button: Button in [transfer, cancel, clear_slot]:
		commands.add_child(button)
	transfer.text = "Przenieś (Enter)"
	transfer.pressed.connect(commit.bind(true))
	cancel.text = "Anuluj"
	cancel.pressed.connect(finish)
	clear_slot.text = "Wyczyść"
	clear_slot.pressed.connect(clear_active)
	var defaults := Button.new()
	defaults.text = "Przywróć domyślne"
	commands.add_child(defaults)
	defaults.pressed.connect(func(): result(bindings.reset()))
	var pad_note := Label.new()
	pad_note.text = "Przyciski pada są stałe: lista w pomocy w grze."
	pad_note.add_theme_color_override("font_color", Color(0.62, 0.66, 0.74, 0.8))
	footer.add_child(pad_note)
	var leave := Button.new()
	leave.text = "Wróć"
	commands.add_child(leave)
	leave.pressed.connect(func(): back.emit())
	finish()


func show_list() -> void:
	show()
	finish()
	var first: Button = cells[0]
	first.grab_focus()
	scroll.scroll_vertical = 0


func refresh() -> void:
	for button: Button in cells:
		var code: int = bindings.slots[button.get_meta("action")][button.get_meta("slot")]
		button.text = "Naciśnij…" if button == active else Bindings.label(code)
	conflict.visible = pending != 0
	transfer.visible = pending != 0
	cancel.visible = active != null
	clear_slot.visible = active != null
	status.visible = not status.text.is_empty()


func begin(button: Button) -> void:
	var saved_scroll := scroll.scroll_vertical
	active = button
	active.grab_focus()
	pending = 0
	status.text = "Naciśnij klawisz lub przycisk myszy. Esc anuluje."
	refresh()
	scroll.set_deferred("scroll_vertical", saved_scroll)


func finish() -> void:
	var saved_scroll := scroll.scroll_vertical
	if active and is_visible_in_tree():
		active.grab_focus()
	active = null
	pending = 0
	status.text = ""
	refresh()
	scroll.set_deferred("scroll_vertical", saved_scroll)


func result(err: Error) -> void:
	finish()
	if err != OK:
		status.text = "Zapis się nie udał. Poprzednie przypisania są aktywne."
		status.visible = true


func commit(confirmed := false) -> void:
	result(bindings.assign(active.get_meta("action"), active.get_meta("slot"), pending, confirmed))


func clear_active() -> void:
	pending = 0
	commit()


func capture(code: int) -> void:
	if code == 0 or not Bindings.valid(code):
		return
	pending = code
	var previous := bindings.owner(code)
	if previous.is_empty() or previous == active.get_meta("action"):
		commit()
		return
	var saved_scroll := scroll.scroll_vertical
	if conflict.get_parent() != active.get_parent():
		conflict.reparent(active.get_parent(), false)
	conflict.text = "%s zajęty przez %s" % [Bindings.label(code), Bindings.ACTIONS[previous][0]]
	status.text = "Wybierz inny przycisk lub przenieś przypisanie."
	refresh()
	scroll.set_deferred("scroll_vertical", saved_scroll)


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventKey and event.pressed:
		if event.physical_keycode == KEY_ESCAPE:
			if not event.echo:
				if active:
					finish()
				else:
					back.emit()
		elif not active and event.physical_keycode == KEY_DELETE and get_viewport().gui_get_focus_owner() in cells:
			begin(get_viewport().gui_get_focus_owner())
			clear_active()
		elif active:
			if pending and event.physical_keycode == KEY_TAB:
				finish()
				get_viewport().set_input_as_handled()
				return
			if not event.echo:
				if pending and event.physical_keycode == KEY_ENTER:
					commit(true)
				else:
					capture(event.physical_keycode)
			get_viewport().set_input_as_handled()
		else:
			return
	elif event is InputEventJoypadButton and event.pressed and event.is_action("ui_cancel"):
		# Kółko na padzie działa jak Esc; przypisań pada nie zmienia się tutaj
		if active:
			finish()
		else:
			back.emit()
	elif active and event is InputEventMouseButton and event.pressed:
		# Other fields and commands stay clickable while a conflict is pending.
		if event.button_index == MOUSE_BUTTON_LEFT:
			var hovered := get_viewport().gui_get_hovered_control()
			if hovered is BaseButton and hovered != active:
				return
			if hovered is ScrollBar:
				return
		capture(-event.button_index)
		get_viewport().set_input_as_handled()
	else:
		return
	get_viewport().set_input_as_handled()
