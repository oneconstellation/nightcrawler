extends SceneTree

const Menu = preload("res://scripts/menu.gd")
const Bindings = preload("res://scripts/control_bindings.gd")
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)


func key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	root.push_input(event, true)


func tap(code: Key) -> void:
	key(code, true)
	key(code, false)


func click(button: Button) -> void:
	var position := button.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = position
	root.push_input(motion, true)
	var event := InputEventMouseButton.new()
	event.position = position
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	root.push_input(event, true)
	event = event.duplicate()
	event.pressed = false
	root.push_input(event, true)


func run() -> void:
	var path := OS.get_environment("TMPDIR")
	if path.is_empty():
		path = "user://"
	path = path.path_join("controls-test-%s.cfg" % OS.get_process_id())
	var menu := Menu.new()
	var bindings := Bindings.new(path)
	var panel = menu.controls
	panel.bindings = bindings
	root.add_child(menu)
	menu.open(Menu.Screen.PAUSE)
	tap(KEY_DOWN)
	tap(KEY_ENTER)
	for i in 2:
		tap(KEY_DOWN)
	tap(KEY_ENTER)
	await process_frame
	check(panel.is_visible_in_tree(), "Sterowanie z pauzy")
	var attack: Button
	var run_button: Button
	for button: Button in panel.cells:
		if button.get_meta("action") == "attack" and button.get_meta("slot") == 1:
			attack = button
		if button.get_meta("action") == "run":
			run_button = button
	attack.grab_focus()
	tap(KEY_ENTER)
	tap(KEY_F)
	check(panel.conflict.visible and bindings.owner(KEY_F) == "flashlight", "Konflikt bez zmiany")
	tap(KEY_J)
	check(bindings.owner(KEY_J) == "attack" and bindings.owner(KEY_F) == "flashlight", "Inny klawisz")
	panel.begin(attack)
	tap(KEY_F)
	await process_frame
	panel.scroll.ensure_control_visible(run_button)
	await process_frame
	click(run_button)
	check(panel.active == run_button and not panel.conflict.visible and bindings.owner(KEY_F) == "flashlight", "Przejście do innego pola")
	panel.begin(attack)
	tap(KEY_F)
	tap(KEY_ENTER)
	check(bindings.owner(KEY_F) == "attack" and bindings.slots.flashlight == [0, 0], "Przeniesienie")
	check(Bindings.new(path).slots == bindings.slots, "Ponowne wczytanie")
	panel.begin(run_button)
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_XBUTTON2
	mouse.pressed = true
	root.push_input(mouse, true)
	check(mouse.is_action_pressed("run"), "Boczny przycisk myszy")
	panel.begin(run_button)
	panel.clear_active()
	check(not mouse.is_action_pressed("run"), "Czyszczenie")
	check(bindings.reset() == OK and bindings.owner(KEY_F) == "flashlight", "Ustawienia domyślne")
	tap(KEY_ESCAPE)
	tap(KEY_ESCAPE)
	check(menu.screen == Menu.Screen.PAUSE, "Powrót do pauzy")
	DirAccess.remove_absolute(path)
	menu.free()
	if failures == 0:
		print("OK: sterowanie")
	quit(1 if failures else 0)
