## Menu główne, wybór klasy, pauza i opcje: jedna lista pozycji rysowana fontem interfejsu.
## Przy wyborze klasy po prawej stronie obraca się podgląd postaci (osobny mały świat 3D
## w SubViewporcie), a pod nim nazwa klasy i opis.
## Sterowanie klawiaturą (W/S albo strzałki, Enter, Esc), myszą (najechanie, klik)
## i padem (krzyżak albo lewa gałka, Krzyżyk zatwierdza, Kółko cofa, Options wznawia z pauzy).
## Samo niczego w grze nie zmienia: wysyła sygnały, a main.gd decyduje, co zrobić.
## Działa także przy wstrzymanym drzewie sceny (pauza).
extends Control

## nowa gra wybraną klasą (classes.gd)
signal start_requested(class_id: int)
signal resume_requested
## wyjście z rozgrywki do menu głównego
signal menu_requested
signal quit_requested
## gracz zmienił opcję o tym identyfikatorze (przełączenie albo następna wartość)
signal option_changed(id: String)

enum Screen { NONE, MAIN, CLASS, PAUSE, OPTIONS, CONTROLS, PAD }

const ControlsPanel = preload("res://scripts/controls_panel.gd")
var controls := ControlsPanel.new()
## gamepad.gd (podaje main.gd): z padem podpowiedzi na dole pokazują jego przyciski
var gamepad: Node

const FONT = preload("res://fonts/Ithaca.ttf")
const Classes = preload("res://scripts/classes.gd")
const Figure = preload("res://scripts/figure.gd")
const PadDiagram = preload("res://scripts/pad_diagram.gd")
## font jest ostry tylko w wielokrotnościach 16 px
const TEXT := 16
const HEADING := 32
const TITLE := 48
const ROW := 20
const LEFT := 48.0
const VALUE_X := 230.0
## podgląd postaci w pikselach renderu (rysowany 1:1, więc trzyma siatkę pixel artu)
const PREVIEW_SIZE := Vector2i(112, 144)

const CREAM := Color(0.945, 0.9, 0.78)
const BRASS := Color(0.79, 0.64, 0.35)
const DIM := Color(0.62, 0.66, 0.74, 0.8)
const SHADOW := Color(0.0, 0.0, 0.02, 0.85)

const ITEMS := {
	Screen.MAIN: [
		{"id": "new_game", "label": "Nowa gra"},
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
		{"id": "controls", "label": "Sterowanie"},
		{"id": "pad", "label": "Pad"},
		{"id": "back", "label": "Wróć"},
	],
	Screen.PAD: [
		{"id": "pad_back", "label": "Wróć"},
	],
}

var screen := Screen.NONE
## wynik ostatniej rozgrywki pokazywany w menu głównym; -1 = jeszcze nie grano
var last_score := -1
## main.gd podaje tu aktualną wartość opcji jako tekst: func(id: String) -> String
var option_text := Callable()
## klasa zaznaczona po wejściu w wybór klasy (main.gd wpisuje ostatnio graną)
var class_choice := 0

var _selected := 0
## ekran, do którego wraca „Wróć” z opcji
var _options_parent := Screen.MAIN
## prostokąty pozycji z ostatniego rysowania, do obsługi myszy
var _rects: Array[Rect2] = []
## podgląd postaci: osobny świat z kamerą, światłami i jedną sylwetką na klasę
var _preview: SubViewport
var _preview_figures: Array[Node3D] = []
var _preview_t := 0.0
## klasa w podglądzie (zostaje, gdy zaznaczone jest „Wróć”)
var _shown_class := 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	add_child(controls)
	controls.hide()
	controls.back.connect(func(): open(Screen.OPTIONS))
	set_process(false)
	_build_preview()


func open(which: Screen) -> void:
	if which == Screen.OPTIONS and screen in [Screen.MAIN, Screen.PAUSE]:
		_options_parent = screen
	screen = which
	_selected = 0
	if which == Screen.CLASS:
		_selected = clampi(class_choice, 0, Classes.LIST.size() - 1)
		_shown_class = _selected
	visible = which != Screen.NONE
	controls.visible = which == Screen.CONTROLS
	if controls.visible:
		controls.show_list()
	if visible:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# podgląd renderuje się tylko wtedy, gdy go widać
	_preview.render_target_update_mode = SubViewport.UPDATE_ALWAYS if which == Screen.CLASS \
		else SubViewport.UPDATE_DISABLED
	set_process(which == Screen.CLASS)
	queue_redraw()


func close() -> void:
	open(Screen.NONE)


func is_open() -> bool:
	return screen != Screen.NONE


func _items() -> Array:
	if screen == Screen.CLASS:
		var list := []
		for i in Classes.LIST.size():
			var info: Dictionary = Classes.LIST[i]
			list.append({"id": "class", "class": i, "label": info.item, "swatch": info.umbrella})
		list.append({"id": "class_back", "label": "Wróć"})
		return list
	return ITEMS.get(screen, [])


func _process(delta: float) -> void:
	_preview_t += delta
	var items := _items()
	if _selected < items.size() and items[_selected].has("class"):
		_shown_class = items[_selected]["class"]
	for i in _preview_figures.size():
		var fig := _preview_figures[i]
		fig.visible = i == _shown_class
		# trzy czwarte przodem do kamery, z wolnym kołysaniem w obie strony
		fig.rotation.y = PI + 0.5 + sin(_preview_t * 0.7) * 0.45
		var umb := Figure.rig(fig).umbrella
		umb.rotation.z = sin(_preview_t * 1.3) * 0.03
	# opis pod podglądem idzie za zaznaczeniem, także przy najechaniu myszą
	queue_redraw()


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
	# klawisze, przyciski pada i kroki z gałki (gamepad.gd wysyła je jako akcje ui_*)
	if not (event is InputEventKey or event is InputEventJoypadButton or event is InputEventAction) \
			or not event.is_pressed():
		return
	var key: int = event.physical_keycode if event is InputEventKey else 0
	if event.is_action("ui_cancel") or (screen == Screen.PAUSE and InputMap.has_action("pause") and event.is_action("pause")):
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
		Screen.PAD:
			open(Screen.OPTIONS)
		Screen.CLASS:
			open(Screen.MAIN)


func _activate(item: Dictionary) -> void:
	match item.id:
		"new_game":
			open(Screen.CLASS)
		"class":
			class_choice = item["class"]
			start_requested.emit(item["class"])
		"class_back":
			open(Screen.MAIN)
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
		"pad":
			open(Screen.PAD)
		"pad_back":
			open(Screen.OPTIONS)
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
	var in_game := screen == Screen.PAUSE or (screen in [Screen.OPTIONS, Screen.PAD] and _options_parent == Screen.PAUSE)
	# na pauzie przyciemnienie, przez które widać palącą postać; w menu głównym lżejsze
	# na ekranie pada mocniej, bo podpisy przy przyciskach leżą na tle miasta
	var dim := 0.65 if screen == Screen.PAD else (0.45 if in_game else 0.3)
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.01, 0.01, 0.03, dim))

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
		Screen.PAD:
			y = _draw_pad_screen()
		Screen.CLASS:
			_text(Vector2(LEFT, y), "WYBIERZ KLASĘ", HEADING, CREAM)
			y += 6.0
			draw_rect(Rect2(LEFT, y, 150, 1), BRASS)
			_draw_class_panel()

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
		if item.has("swatch"):
			# próbka koloru parasola za nazwą
			var sx := LEFT + row_width + 8.0
			draw_rect(Rect2(sx + 1, y - 9, 10, 10), SHADOW)
			draw_rect(Rect2(sx, y - 10, 10, 10), item.swatch)
			draw_rect(Rect2(sx, y - 10, 10, 10), BRASS, false, 1.0)
			row_width += 18.0
		if item.get("option", false):
			var value: String = option_text.call(item.id) if option_text.is_valid() else ""
			var vx := LEFT + VALUE_X
			_text(Vector2(vx, y), value, TEXT, color)
			row_width = vx - LEFT + FONT.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT).x
		_rects.append(Rect2(LEFT - 18.0, y - 14.0, row_width + 26.0, ROW))
		y += ROW

	var pad: bool = gamepad != null and gamepad.pad
	var choose := "Krzyżak – wybór" if pad else "W / S – wybór"
	var accept: String = gamepad.button_name(JOY_BUTTON_A) if pad else "Enter"
	var cancel: String = gamepad.button_name(JOY_BUTTON_B) if pad else "Esc"
	var hint := "%s      %s – zatwierdź" % [choose, accept]
	if screen == Screen.OPTIONS:
		hint = "%s      %s – zmień      %s – wróć" % [choose, accept, cancel]
	elif screen == Screen.PAD:
		hint = "%s – wróć" % cancel
	elif screen == Screen.CLASS:
		hint = "%s      %s – graj      %s – wróć" % [choose, accept, cancel]
	elif screen == Screen.PAUSE:
		hint = "%s      %s – zatwierdź      %s – wznów" % [choose, accept, cancel]
	# w prawym dolnym rogu, bo lewy zajmuje zegarek z paskami
	var hint_w := FONT.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT).x
	_text(Vector2(size.x - hint_w - 12.0, size.y - 10.0), hint, TEXT, DIM)


## Ekran „Pad”: tytuł, wykryty pad i jego rysunek z akcjami. Zwraca wysokość, od której
## rysuje się lista pozycji (sam „Wróć” pod rysunkiem).
func _draw_pad_screen() -> float:
	var y := 40.0
	_text(Vector2(LEFT, y), "PAD", HEADING, CREAM)
	y += 6.0
	draw_rect(Rect2(LEFT, y, 80, 1), BRASS)
	var pad_name: String = gamepad.pad_name() if gamepad else ""
	var status := "Wykryto: %s" % pad_name if not pad_name.is_empty() \
		else "Nie wykryto pada. Po podłączeniu działa od razu."
	_text(Vector2(LEFT, y + 20.0), status, TEXT, DIM)
	var top := roundf(maxf(y + 60.0, size.y * 0.5 - 50.0))
	PadDiagram.draw(self, Vector2(roundf(size.x * 0.5), top))
	return maxf(top + 140.0, size.y - 70.0)


## Prawa kolumna wyboru klasy: podgląd postaci, pod nim nazwa klasy i opis.
func _draw_class_panel() -> void:
	var info := Classes.get_class_info(_shown_class)
	var lines: Array = info.description
	var text_w := 0.0
	for line: String in lines:
		text_w = maxf(text_w, FONT.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT).x)
	var x := roundf(maxf(size.x * 0.52, LEFT + 230.0))
	var top := roundf(maxf(size.y * 0.5 - 150.0, 12.0))
	var w := maxf(text_w, PREVIEW_SIZE.x)
	var h := PREVIEW_SIZE.y + 30.0 + lines.size() * 16.0
	# ciemne tło pod kolumną i mosiężne listwy u góry i u dołu
	draw_rect(Rect2(x - 12, top - 8, w + 24, h + 16), Color(0.01, 0.012, 0.03, 0.85))
	draw_rect(Rect2(x - 12, top - 8, w + 24, 1), BRASS)
	draw_rect(Rect2(x - 12, top + h + 8, w + 24, 1), BRASS)
	var px := roundf(x + (w - PREVIEW_SIZE.x) * 0.5)
	draw_texture(_preview.get_texture(), Vector2(px, top))
	var y := top + PREVIEW_SIZE.y + 18.0
	_text(Vector2(x, y), info.name.to_upper(), TEXT, BRASS)
	draw_rect(Rect2(x, y + 4, 60, 1), Color(BRASS, 0.6))
	y += 20.0
	for line: String in lines:
		_text(Vector2(x, y), line, TEXT, CREAM)
		y += 16.0


## Mały, osobny świat 3D z sylwetką każdej klasy: nocne, chłodne światło z przodu, kontra
## w kolorze parasola z tyłu, przezroczyste tło.
func _build_preview() -> void:
	_preview = SubViewport.new()
	_preview.size = PREVIEW_SIZE
	_preview.own_world_3d = true
	_preview.transparent_bg = true
	_preview.msaa_3d = Viewport.MSAA_DISABLED
	_preview.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_preview)

	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.3, 0.36, 0.55)
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.2
	var we := WorldEnvironment.new()
	we.environment = env
	_preview.add_child(we)

	var cam := Camera3D.new()
	cam.fov = 28.0
	cam.position = Vector3(0, 1.75, 5.6)
	_preview.add_child(cam)
	cam.look_at_from_position(cam.position, Vector3(0, 1.17, 0))

	var key := DirectionalLight3D.new()
	key.light_color = Color(0.75, 0.82, 1.0)
	key.light_energy = 1.1
	key.rotation = Vector3(deg_to_rad(-30), deg_to_rad(-35), 0)
	_preview.add_child(key)
	var fill := OmniLight3D.new()
	fill.light_color = Color(1.0, 0.7, 0.4)
	fill.light_energy = 1.2
	fill.omni_range = 6.0
	fill.position = Vector3(1.8, 0.8, 2.0)
	_preview.add_child(fill)

	for i in Classes.LIST.size():
		var info: Dictionary = Classes.LIST[i]
		var fig := Figure.build(Color(0.1, 0.1, 0.13), info.umbrella, Figure.Look.NOIR)
		Figure.set_weapon(fig, info.preview_weapon)
		_preview.add_child(fig)
		var r := Figure.rig(fig)
		if info.preview_weapon in [Figure.Weapon.FIREBALL, Figure.Weapon.STORM_ORB]:
			# mag trzyma kulę przed sobą, na zgiętej ręce
			r.arm_l.rotation = Vector3(0.35, 0.0, -0.1)
			r.elbow_l.rotation.x = 1.35
		else:
			r.arm_l.rotation.z = -0.12
		# kontra z tyłu w kolorze parasola odcina sylwetkę od tła
		var rim := OmniLight3D.new()
		rim.light_color = info.umbrella.lightened(0.45)
		rim.light_energy = 2.5
		rim.omni_range = 4.0
		rim.position = Vector3(-1.2, 2.0, 1.4)  # za plecami (postać patrzy w -Z)
		fig.add_child(rim)
		fig.visible = i == 0
		_preview_figures.append(fig)
