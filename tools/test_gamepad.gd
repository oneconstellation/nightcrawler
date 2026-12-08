extends SceneTree
## Pad bez fizycznego urządzenia: zdarzenia idą przez Input tak jak z prawdziwego pada.

const Menu = preload("res://scripts/menu.gd")
const Bindings = preload("res://scripts/control_bindings.gd")
const Gamepad = preload("res://scripts/gamepad.gd")
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)


func button(index: JoyButton, pressed := true) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = index
	event.pressed = pressed
	Input.parse_input_event(event)


func tap(index: JoyButton) -> void:
	button(index, true)
	button(index, false)


func axis(index: JoyAxis, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = index
	event.axis_value = value
	Input.parse_input_event(event)


func frames(n := 2) -> void:
	for i in n:
		await process_frame


func run() -> void:
	var path := OS.get_environment("TMPDIR")
	if path.is_empty():
		path = "user://"
	path = path.path_join("gamepad-test-%s.cfg" % OS.get_process_id())
	var bindings := Bindings.new(path)
	var menu := Menu.new()
	menu.controls.bindings = bindings
	var pad := Gamepad.new()
	menu.gamepad = pad
	pad.menu_open = menu.is_open
	root.add_child(menu)
	root.add_child(pad)
	await frames()
	check(not pad.pad, "Bez pada start na klawiaturze")

	# ruch lewą gałką przez InputMap, z małą martwą strefą
	axis(JOY_AXIS_LEFT_X, 0.4)
	await frames()
	check(Input.get_action_strength("move_right") > 0.0, "Ruch gałką w prawo")
	axis(JOY_AXIS_LEFT_X, 0.0)
	tap(JOY_BUTTON_DPAD_UP)
	await frames()
	check(pad.pad, "Przycisk przełącza na pada")

	# spusty jako akcje z histerezą
	axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	axis(JOY_AXIS_TRIGGER_LEFT, 0.8)
	await frames()
	check(Input.is_action_pressed("attack") and Input.is_action_pressed("run"), "Spusty wciśnięte")
	axis(JOY_AXIS_TRIGGER_RIGHT, 0.45)
	await frames()
	check(Input.is_action_pressed("attack"), "Histereza spustu")
	axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	axis(JOY_AXIS_TRIGGER_LEFT, 0.0)
	await frames()
	check(not Input.is_action_pressed("attack") and not Input.is_action_pressed("run"), "Spusty puszczone")

	# menu: krzyżak, Krzyżyk, Kółko i gałka
	menu.open(Menu.Screen.PAUSE)
	tap(JOY_BUTTON_DPAD_DOWN)
	tap(JOY_BUTTON_A)
	await frames()
	check(menu.screen == Menu.Screen.OPTIONS, "Opcje z pauzy padem")
	axis(JOY_AXIS_LEFT_Y, 0.9)
	await frames()
	axis(JOY_AXIS_LEFT_Y, 0.0)
	axis(JOY_AXIS_LEFT_Y, 0.9)
	await frames()
	axis(JOY_AXIS_LEFT_Y, 0.0)
	await frames()
	check(menu._selected == 2, "Dwa kroki gałką w menu")
	tap(JOY_BUTTON_A)
	await frames()
	check(menu.screen == Menu.Screen.CONTROLS, "Sterowanie padem")
	tap(JOY_BUTTON_B)
	await frames()
	check(menu.screen == Menu.Screen.OPTIONS, "Kółko wraca ze sterowania")
	for i in 3:
		tap(JOY_BUTTON_DPAD_DOWN)
	tap(JOY_BUTTON_A)
	await frames()
	check(menu.screen == Menu.Screen.PAD, "Ekran pada z opcji")
	tap(JOY_BUTTON_B)
	await frames()
	check(menu.screen == Menu.Screen.OPTIONS, "Kółko wraca z ekranu pada")
	tap(JOY_BUTTON_B)
	await frames()
	check(menu.screen == Menu.Screen.PAUSE, "Kółko wraca z opcji")
	var resumed := [false]
	menu.resume_requested.connect(func(): resumed[0] = true)
	tap(JOY_BUTTON_START)
	await frames()
	check(resumed[0], "Options wznawia z pauzy")

	check(pad.hint("attack", Bindings.PAD) == "R2 / Kwadrat", "Podpowiedź ataku: " + pad.hint("attack", Bindings.PAD))
	check(pad.hint("skill", Bindings.PAD) == "R1", "Podpowiedź Wiru")

	# klawiatura odbiera padowi aktywność
	var key := InputEventKey.new()
	key.physical_keycode = KEY_W
	key.pressed = true
	Input.parse_input_event(key)
	await frames()
	check(not pad.pad, "Klawiatura przełącza z pada")

	DirAccess.remove_absolute(path)
	menu.free()
	pad.free()
	if failures == 0:
		print("OK: pad")
	quit(1 if failures else 0)
