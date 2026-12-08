## Pad (DualShock 4 i każdy inny, który Godot rozpoznaje): wykrywanie, aktywne urządzenie,
## celowanie prawą gałką, spusty jako przyciski, gałka w menu i wibracje.
## Aktywne jest ostatnio użyte urządzenie, a podłączenie pada od razu czyni go aktywnym.
## Stałe przypisania przycisków są w control_bindings.gd (PAD); tu zostaje to, czego
## InputMap nie umie: spusty z histerezą, kroki w menu z gałki i kierunek celowania.
extends Node

## zmiana aktywnego urządzenia (pomoc i menu przełączają podpowiedzi)
signal device_changed(pad: bool)
## pad podłączony albo odłączony w trakcie działania gry
signal connection_changed(connected: bool)

## spusty jako akcje: wciśnięcie powyżej ON, puszczenie poniżej OFF
const TRIGGERS := {JOY_AXIS_TRIGGER_LEFT: "run", JOY_AXIS_TRIGGER_RIGHT: "attack"}
const TRIGGER_ON := 0.6
const TRIGGER_OFF := 0.3
## martwa strefa gałek (ruch i celowanie)
const DEADZONE := 0.2
## gałka w menu: wychylenie, które liczy się jako krok, i powrót do środka
const STICK_ON := 0.6
const STICK_OFF := 0.3
const REPEAT_DELAY := 0.4
const REPEAT_EVERY := 0.12
## celownik na padzie stoi w tej odległości od postaci (m)
const AIM_DIST := 6.0
## dopiero takie wychylenie prawej gałki zmienia kierunek celowania; słabsze (np. gałka
## wracająca do środka po puszczeniu) zostawia poprzedni
const AIM_SET := 0.5

var pad := false
## jaki układ przycisków pokazywać: true = PlayStation (Krzyżyk, Kółko…), false = Xbox (A, B…)
var playstation := true
## podawane przez main.gd: gracz, kamera izometryczna i czy otwarte jest menu
var player: CharacterBody3D
var rig: Node3D
var menu_open := Callable()

var _device := -1
var _triggers := {}
var _stick := Vector2i.ZERO
var _left := Vector2.ZERO
var _repeat := 0.0
## ostatni kierunek z prawej gałki (w świecie); zero = jeszcze nie celowano
var _aim := Vector3.ZERO


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for action in ["aim_left", "aim_right", "aim_up", "aim_down"]:
		if not InputMap.has_action(action):
			InputMap.add_action(action, DEADZONE)
	_axis("aim_left", JOY_AXIS_RIGHT_X, -1.0)
	_axis("aim_right", JOY_AXIS_RIGHT_X, 1.0)
	_axis("aim_up", JOY_AXIS_RIGHT_Y, -1.0)
	_axis("aim_down", JOY_AXIS_RIGHT_Y, 1.0)
	if not InputMap.has_action("pause"):
		InputMap.add_action("pause")
		_button("pause", JOY_BUTTON_START)
	# menu dostaje z gałki pojedyncze kroki (niżej), a nie strumień zdarzeń ruchu
	for action in ["ui_up", "ui_down", "ui_left", "ui_right"]:
		for event in InputMap.action_get_events(action):
			if event is InputEventJoypadMotion:
				InputMap.action_erase_event(action, event)
	_button("ui_up", JOY_BUTTON_DPAD_UP)
	_button("ui_down", JOY_BUTTON_DPAD_DOWN)
	_button("ui_left", JOY_BUTTON_DPAD_LEFT)
	_button("ui_right", JOY_BUTTON_DPAD_RIGHT)
	_button("ui_accept", JOY_BUTTON_A)
	_button("ui_cancel", JOY_BUTTON_B)
	Input.joy_connection_changed.connect(_on_joy_connection_changed)
	var pads := Input.get_connected_joypads()
	if not pads.is_empty():
		_device = pads[0]
		_set_pad(true)


func _axis(action: String, axis: JoyAxis, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = axis
	event.axis_value = value
	if not InputMap.action_has_event(action, event):
		InputMap.action_add_event(action, event)


func _button(action: String, button: JoyButton) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	if not InputMap.action_has_event(action, event):
		InputMap.action_add_event(action, event)


func _on_joy_connection_changed(device: int, connected: bool) -> void:
	if connected:
		_device = device
		_set_pad(true)
	elif device == _device or Input.get_connected_joypads().is_empty():
		var pads := Input.get_connected_joypads()
		_device = pads[0] if not pads.is_empty() else -1
		_release_triggers()
		if _device < 0:
			_set_pad(false)
	connection_changed.emit(connected)


func _set_pad(on: bool) -> void:
	if on and _device >= 0:
		var joy_name := Input.get_joy_name(_device).to_lower()
		playstation = not ("xbox" in joy_name or "xinput" in joy_name)
	if on == pad:
		return
	pad = on
	device_changed.emit(pad)


func _input(event: InputEvent) -> void:
	if event is InputEventJoypadMotion:
		_device = event.device
		if TRIGGERS.has(event.axis):
			_trigger(event.axis, event.axis_value)
			return
		if absf(event.axis_value) > 0.5:
			_set_pad(true)
		if event.axis == JOY_AXIS_LEFT_X:
			_left.x = event.axis_value
			_update_stick()
		elif event.axis == JOY_AXIS_LEFT_Y:
			_left.y = event.axis_value
			_update_stick()
	elif event is InputEventJoypadButton:
		_device = event.device
		_set_pad(true)
	elif event is InputEventKey or event is InputEventMouseButton:
		_set_pad(false)
	elif event is InputEventMouseMotion and event.relative.length() > 3.0:
		_set_pad(false)


func _trigger(axis: JoyAxis, value: float) -> void:
	var on: bool = _triggers.get(axis, false)
	if not on and value > TRIGGER_ON:
		_triggers[axis] = true
		_set_pad(true)
		send(TRIGGERS[axis], true)
	elif on and value < TRIGGER_OFF:
		_triggers[axis] = false
		send(TRIGGERS[axis], false)


func _release_triggers() -> void:
	for axis in _triggers:
		if _triggers[axis]:
			send(TRIGGERS[axis], false)
	_triggers.clear()


## Wysyła akcję tak, jakby przyszła z InputMap: stan w Input i zwykłe zdarzenie dla węzłów.
## Nie przez Input.parse_input_event, bo w Godocie 4.3 zdarzenie InputEventAction
## zmienia też stan innych akcji (puszczenie biegu puszczało atak).
func send(action: String, pressed: bool) -> void:
	if pressed:
		Input.action_press(action)
	else:
		Input.action_release(action)
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	event.strength = 1.0 if pressed else 0.0
	# po obsłudze bieżącego zdarzenia, żeby nie wchodzić do wnętrza jego dostarczania
	get_viewport().push_input.call_deferred(event)


## Lewa gałka w menu: jeden krok na wychylenie, a po przytrzymaniu powtarzanie.
func _update_stick() -> void:
	var v := _left
	var dir := _stick
	if v.length() < STICK_OFF:
		dir = Vector2i.ZERO
	elif v.length() > STICK_ON:
		dir = Vector2i(signi(roundi(v.x)), 0) if absf(v.x) > absf(v.y) else Vector2i(0, signi(roundi(v.y)))
	if dir == _stick:
		return
	_stick = dir
	_repeat = REPEAT_DELAY
	_step()


func _step() -> void:
	if _stick == Vector2i.ZERO or not (menu_open.is_valid() and menu_open.call()):
		return
	var action: String = {Vector2i.UP: "ui_up", Vector2i.DOWN: "ui_down", Vector2i.LEFT: "ui_left", Vector2i.RIGHT: "ui_right"}[_stick]
	send(action, true)
	send(action, false)


func _process(delta: float) -> void:
	if _stick == Vector2i.ZERO:
		return
	_repeat -= delta
	if _repeat <= 0.0:
		_repeat = REPEAT_EVERY
		_step()


## Punkt na ziemi, w który celuje gracz: kursor myszy albo kierunek prawej gałki.
func aim_point():
	if not pad:
		return rig.mouse_to_ground(rig.get_viewport().get_mouse_position())
	return player.global_position + aim_dir() * AIM_DIST


## Poziomy kierunek celowania na padzie, względem kamery jak ruch postaci. Zależy tylko
## od prawej gałki: po jej puszczeniu zostaje ostatni kierunek, a ruch go nie zmienia.
## Przed pierwszym wychyleniem w rozgrywce celuje tam, gdzie patrzy postać.
func aim_dir() -> Vector3:
	var stick := Input.get_vector("aim_left", "aim_right", "aim_up", "aim_down")
	if stick.length() >= AIM_SET:
		var basis: Basis = rig.camera.global_transform.basis
		var right := Vector3(basis.x.x, 0.0, basis.x.z).normalized()
		var fwd := Vector3(-basis.z.x, 0.0, -basis.z.z).normalized()
		_aim = (right * stick.x - fwd * stick.y).normalized()
	if _aim == Vector3.ZERO:
		return player._dir_to(null)
	return _aim


## Nowa rozgrywka: celowanie wraca do kierunku postaci.
func reset_aim() -> void:
	_aim = Vector3.ZERO


## Nazwa podłączonego pada albo pusty tekst, gdy żadnego nie ma.
func pad_name() -> String:
	return Input.get_joy_name(_device) if _device >= 0 else ""


## Wibracja na aktywnym padzie (nic, gdy gra jest sterowana klawiaturą).
func rumble(weak: float, strong: float, seconds: float) -> void:
	if pad and _device >= 0:
		Input.start_joy_vibration(_device, clampf(weak, 0.0, 1.0), clampf(strong, 0.0, 1.0), seconds)


## Nazwa przycisku pada w układzie, który pasuje do podłączonego pada.
func button_name(button: int) -> String:
	var names := {
		JOY_BUTTON_A: ["Krzyżyk", "A"],
		JOY_BUTTON_B: ["Kółko", "B"],
		JOY_BUTTON_X: ["Kwadrat", "X"],
		JOY_BUTTON_Y: ["Trójkąt", "Y"],
		JOY_BUTTON_LEFT_SHOULDER: ["L1", "LB"],
		JOY_BUTTON_RIGHT_SHOULDER: ["R1", "RB"],
		JOY_BUTTON_LEFT_STICK: ["L3", "LS"],
		JOY_BUTTON_RIGHT_STICK: ["R3", "RS"],
		JOY_BUTTON_BACK: ["Share", "View"],
		JOY_BUTTON_START: ["Options", "Menu"],
		JOY_BUTTON_DPAD_UP: ["Krzyżak w górę", "Krzyżak w górę"],
		JOY_BUTTON_DPAD_DOWN: ["Krzyżak w dół", "Krzyżak w dół"],
		JOY_BUTTON_DPAD_LEFT: ["Krzyżak w lewo", "Krzyżak w lewo"],
		JOY_BUTTON_DPAD_RIGHT: ["Krzyżak w prawo", "Krzyżak w prawo"],
	}
	return names[button][0 if playstation else 1] if names.has(button) else "Przycisk %d" % button


func trigger_name(axis: int) -> String:
	if axis == JOY_AXIS_TRIGGER_LEFT:
		return "L2" if playstation else "LT"
	return "R2" if playstation else "RT"


## Przyciski pada dla akcji z control_bindings.gd, np. „R2 / Kwadrat”; pusty, gdy akcja
## nie ma przypisania na padzie.
func hint(action: String, pad_map: Dictionary) -> String:
	var names := PackedStringArray()
	for axis in TRIGGERS:
		if TRIGGERS[axis] == action:
			names.append(trigger_name(axis))
	for code in pad_map.get(action, []):
		if code is int:
			names.append(button_name(code))
	return " / ".join(names)
