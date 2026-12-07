## Menu główne, pauza i opcje: jedna lista pozycji rysowana fontem interfejsu.
## Sterowanie klawiaturą (W/S albo strzałki, Enter, Esc) i myszą (najechanie, klik).
## Samo niczego w grze nie zmienia: wysyła sygnały, a main.gd decyduje, co zrobić.
## Działa także przy wstrzymanym drzewie sceny (pauza).
extends Control

signal start_requested
signal resume_requested
## wyjście z rozgrywki do menu głównego
signal menu_requested
signal quit_requested
## gracz zmienił opcję o tym identyfikatorze (przełączenie albo następna wartość)
signal option_changed(id: String)

enum Screen { NONE, MAIN, PAUSE, OPTIONS, CONTROLS }

const ControlsPanel = preload("res://scripts/controls_panel.gd")
var controls := ControlsPanel.new()

const FONT = preload("res://fonts/Ithaca.ttf")
## font jest ostry tylko w wielokrotnościach 16 px
const TEXT := 16
const HEADING := 32
const TITLE := 48
const ROW := 20
const LEFT := 48.0
const VALUE_X := 230.0

const CREAM := Color(0.945, 0.9, 0.78)
const BRASS := Color(0.79, 0.64, 0.35)
const DIM := Color(0.62, 0.66, 0.74, 0.8)
const SHADOW := Color(0.0, 0.0, 0.02, 0.85)

const ITEMS := {
	Screen.MAIN: [
		{"id": "start", "label": "Start"},
		{"id": "options", "label": "Opcje"},
		{"id": "quit", "label": "Wyjdź"},
	],
	Screen.PAUSE: [
		{"id": "resume", "label": "Wznów"},
		{"id": "options", "label": "Opcje"},
		{"id": "to_menu", "label": "Wyjdź do menu głównego"},
	],
	Screen.OPTIONS: [
		{"id": "fog", "label": "Mgła wolumetryczna", "option": true},
		{"id": "palette", "label": "Paleta kolorów", "option": true},
		{"id": "umbrella", "label": "Kolor parasola", "option": true},
		{"id": "controls", "label": "Sterowanie"},
		{"id": "back", "label": "Wróć"},
	],
}

var screen := Screen.NONE
## wynik ostatniej rozgrywki pokazywany w menu głównym; -1 = jeszcze nie grano
var last_score := -1
## main.gd podaje tu aktualną wartość opcji jako tekst: func(id: String) -> String
var option_text := Callable()
## opcjonalna próbka koloru obok wartości: func(id: String) -> Color albo null
var option_swatch := Callable()

var _selected := 0
## ekran, do którego wraca „Wróć” z opcji
var _options_parent := Screen.MAIN
## prostokąty pozycji z ostatniego rysowania, do obsługi myszy
var _rects: Array[Rect2] = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	add_child(controls)
	controls.hide()
	controls.back.connect(func(): open(Screen.OPTIONS))


func open(which: Screen) -> void:
	if which == Screen.OPTIONS and screen in [Screen.MAIN, Screen.PAUSE]:
		_options_parent = screen
	screen = which
	_selected = 0
	visible = which != Screen.NONE
	controls.visible = which == Screen.CONTROLS
	if controls.visible:
		controls.show_list()
	if visible:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	queue_redraw()


func close() -> void:
	open(Screen.NONE)


func is_open() -> bool:
	return screen != Screen.NONE


func _items() -> Array:
	return ITEMS.get(screen, [])


func _input(event: InputEvent) -> void:
	if screen in [Screen.NONE, Screen.CONTROLS]:
		return
	var items := _items()
	if event is InputEventMouseMotion:
		var hover := _item_at(make_input_local(event).position)
		if hover >= 0 and hover != _selected:
			_selected = hover
			queue_redraw()
		return
	if event is InputEventMouseButton:
		if event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			var hit := _item_at(make_input_local(event).position)
			if hit >= 0:
				_selected = hit
				_activate(items[hit])
		# kliknięcia i kółko nie przechodzą do gry pod spodem
		get_viewport().set_input_as_handled()
		return
	if not (event is InputEventKey) or not event.pressed:
		return
	var key: int = (event as InputEventKey).physical_keycode
	if event.is_action("ui_cancel"):
		if not event.is_echo():
			_cancel()
	elif event.is_action("ui_up") or key == KEY_W:
		_selected = posmod(_selected - 1, items.size())
	elif event.is_action("ui_down") or key == KEY_S:
		_selected = posmod(_selected + 1, items.size())
	elif event.is_action("ui_accept") and not event.is_echo():
		_activate(items[_selected])
	elif (event.is_action("ui_left") or event.is_action("ui_right") or key == KEY_A or key == KEY_D) \
			and items[_selected].get("option", false):
		option_changed.emit(items[_selected].id)
	else:
		return
	queue_redraw()
	get_viewport().set_input_as_handled()


func _cancel() -> void:
	match screen:
		Screen.PAUSE:
			resume_requested.emit()
		Screen.OPTIONS:
			open(_options_parent)


func _activate(item: Dictionary) -> void:
	match item.id:
		"start":
			start_requested.emit()
		"resume":
			resume_requested.emit()
		"to_menu":
			menu_requested.emit()
		"quit":
			quit_requested.emit()
		"options":
			open(Screen.OPTIONS)
		"controls":
			open(Screen.CONTROLS)
		"back":
			open(_options_parent)
		_:
			option_changed.emit(item.id)
	queue_redraw()


func _item_at(p: Vector2) -> int:
	for i in _rects.size():
		if _rects[i].has_point(p):
			return i
	return -1


func _text(pos: Vector2, text: String, font_size: int, color: Color) -> void:
	draw_string(FONT, pos + Vector2(1, 1), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, SHADOW)
	draw_string(FONT, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


func _draw() -> void:
	_rects.clear()
	if screen == Screen.NONE:
		return
	if screen == Screen.CONTROLS:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.025, 0.04, 0.98))
		return
	var in_game := screen == Screen.PAUSE or (screen == Screen.OPTIONS and _options_parent == Screen.PAUSE)
	# w grze mocne przyciemnienie zatrzymanego kadru, w menu głównym tylko lekkie
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.01, 0.01, 0.03, 0.62 if in_game else 0.3))

	var y := roundf(size.y * 0.3)
	match screen:
		Screen.MAIN:
			_text(Vector2(LEFT, y), "NIGHTCRAWLER", TITLE, CREAM)
			y += 8.0
			draw_rect(Rect2(LEFT, y, 150, 1), BRASS)
			if last_score >= 0:
				y += 20.0
				_text(Vector2(LEFT, y), "Cienie cię dopadły. Pokonane Cienie: %d" % last_score, TEXT, BRASS)
		Screen.PAUSE:
			_text(Vector2(LEFT, y), "PAUZA", HEADING, CREAM)
			y += 6.0
			draw_rect(Rect2(LEFT, y, 80, 1), BRASS)
		Screen.OPTIONS:
			_text(Vector2(LEFT, y), "OPCJE", HEADING, CREAM)
			y += 6.0
			draw_rect(Rect2(LEFT, y, 80, 1), BRASS)

	y += 34.0
	var items := _items()
	for i in items.size():
		var item: Dictionary = items[i]
		var chosen := i == _selected
		var color := BRASS if chosen else CREAM
		if chosen:
			# mosiężny romb jako znacznik wybranej pozycji
			var c := Vector2(LEFT - 12.0, y - 5.0)
			draw_rect(Rect2(c.x - 1, c.y - 3, 3, 7), BRASS)
			draw_rect(Rect2(c.x - 3, c.y - 1, 7, 3), BRASS)
		_text(Vector2(LEFT, y), item.label, TEXT, color)
		var row_width := FONT.get_string_size(item.label, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT).x
		if item.get("option", false):
			var value: String = option_text.call(item.id) if option_text.is_valid() else ""
			var vx := LEFT + VALUE_X
			var swatch = option_swatch.call(item.id) if option_swatch.is_valid() else null
			if swatch is Color:
				draw_rect(Rect2(vx + 1, y - 9, 10, 10), SHADOW)
				draw_rect(Rect2(vx, y - 10, 10, 10), swatch)
				draw_rect(Rect2(vx, y - 10, 10, 10), BRASS, false, 1.0)
				vx += 16.0
			_text(Vector2(vx, y), value, TEXT, color)
			row_width = vx - LEFT + FONT.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT).x
		_rects.append(Rect2(LEFT - 18.0, y - 14.0, row_width + 26.0, ROW))
		y += ROW

	var hint := "W / S – wybór      Enter – zatwierdź"
	if screen == Screen.OPTIONS:
		hint = "W / S – wybór      Enter – zmień      Esc – wróć"
	elif screen == Screen.PAUSE:
		hint = "W / S – wybór      Enter – zatwierdź"
	# w prawym dolnym rogu, bo lewy zajmuje zegarek z paskami
	var hint_w := FONT.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT).x
	_text(Vector2(size.x - hint_w - 12.0, size.y - 10.0), hint, TEXT, DIM)
