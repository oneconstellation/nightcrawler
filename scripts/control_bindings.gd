extends RefCounted

signal changed

const PATH := "user://controls.cfg"
# Positive codes are physical keys, negative codes are mouse buttons, zero is empty.
const ACTIONS := {
	"move_up": ["Ruch w górę", KEY_W, KEY_UP],
	"move_down": ["Ruch w dół", KEY_S, KEY_DOWN],
	"move_left": ["Ruch w lewo", KEY_A, KEY_LEFT],
	"move_right": ["Ruch w prawo", KEY_D, KEY_RIGHT],
	"run": ["Bieg", KEY_SHIFT, 0],
	"attack": ["Atak", -MOUSE_BUTTON_LEFT, 0],
	"skill": ["Wir (miecz)", KEY_SPACE, 0],
	"weapon_prev": ["Poprzednia broń", -MOUSE_BUTTON_WHEEL_UP, 0],
	"weapon_next": ["Następna broń", -MOUSE_BUTTON_WHEEL_DOWN, 0],
	"weapon_1": ["Miecz", KEY_1, 0],
	"weapon_2": ["Pistolet", KEY_2, 0],
	"weapon_3": ["Strzelba", KEY_3, 0],
	"flashlight": ["Latarka", KEY_F, 0],
	"interact": ["Rozmowa", KEY_E, 0],
	"umbrella_color": ["Kolor parasola", KEY_U, 0],
	"toggle_fog": ["Mgła", KEY_V, 0],
	"toggle_palette": ["Paleta kolorów", KEY_P, 0],
	"toggle_help": ["Pomoc", KEY_H, KEY_F1],
	"fullscreen": ["Pełny ekran", KEY_F11, 0],
}
## Stałe przypisania pada (nie zmienia się ich w opcjach). Liczba to przycisk,
## Vector2i(oś, kierunek) to wychylenie gałki. Spusty (bieg, atak) obsługuje gamepad.gd.
const PAD := {
	"move_up": [Vector2i(JOY_AXIS_LEFT_Y, -1)],
	"move_down": [Vector2i(JOY_AXIS_LEFT_Y, 1)],
	"move_left": [Vector2i(JOY_AXIS_LEFT_X, -1)],
	"move_right": [Vector2i(JOY_AXIS_LEFT_X, 1)],
	"attack": [JOY_BUTTON_X],
	"skill": [JOY_BUTTON_RIGHT_SHOULDER],
	"weapon_prev": [JOY_BUTTON_DPAD_LEFT],
	"weapon_next": [JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_LEFT_SHOULDER],
	"flashlight": [JOY_BUTTON_DPAD_UP],
	"interact": [JOY_BUTTON_Y],
	"toggle_help": [JOY_BUTTON_BACK],
}
## martwa strefa gałki dla ruchu (domyślne 0,5 ucinałoby powolny marsz)
const STICK_DEADZONE := 0.2
const MOUSE_NAMES := ["", "LPM", "PPM", "Środkowy", "Kółko góra", "Kółko dół", "Kółko lewo", "Kółko prawo", "Boczny 1", "Boczny 2"]

var slots := {}
var path: String


func _init(config_path: String = PATH) -> void:
	path = config_path
	var config := ConfigFile.new()
	config.load(path)
	for action in ACTIONS:
		var pair = config.get_value("bindings", action, ACTIONS[action].slice(1))
		if not pair is Array or pair.size() != 2 or not valid(pair[0]) or not valid(pair[1]):
			pair = ACTIONS[action].slice(1)
		slots[action] = pair
	apply()


static func valid(code: Variant) -> bool:
	return code is int and code > -MOUSE_NAMES.size() and code < KEY_UNKNOWN and code != KEY_ESCAPE


static func label(code: int) -> String:
	if code == 0:
		return "—"
	if code < 0:
		return MOUSE_NAMES[-code]
	if DisplayServer.get_name() == "headless":
		return OS.get_keycode_string(code)
	return OS.get_keycode_string(DisplayServer.keyboard_get_keycode_from_physical(code))


func owner(code: int) -> String:
	if code != 0:
		for action in slots:
			if code in slots[action]:
				return action
	return ""


func assign(action: String, slot: int, code: int, transfer := false) -> Error:
	var previous := owner(code)
	if previous != "" and previous != action and not transfer:
		return ERR_ALREADY_IN_USE
	var updated := slots.duplicate(true)
	if previous != "":
		updated[previous][updated[previous].find(code)] = 0
	updated[action][slot] = code
	return store(updated)


func reset() -> Error:
	var defaults := {}
	for action in ACTIONS:
		defaults[action] = ACTIONS[action].slice(1)
	return store(defaults)


func store(updated: Dictionary) -> Error:
	var config := ConfigFile.new()
	for action in updated:
		config.set_value("bindings", action, updated[action])
	var err := config.save(path + ".tmp")
	if err == OK:
		err = DirAccess.rename_absolute(path + ".tmp", path)
	if err == OK:
		slots = updated
		apply()
		changed.emit()
	return err


func apply() -> void:
	for action in slots:
		if InputMap.has_action(action):
			Input.action_release(action)
			InputMap.action_erase_events(action)
		else:
			InputMap.add_action(action)
		for code: int in slots[action]:
			if code > 0:
				var key := InputEventKey.new()
				key.physical_keycode = code
				InputMap.action_add_event(action, key)
			elif code < 0:
				var mouse := InputEventMouseButton.new()
				mouse.button_index = -code
				InputMap.action_add_event(action, mouse)
		for code in PAD.get(action, []):
			if code is Vector2i:
				var motion := InputEventJoypadMotion.new()
				motion.axis = code.x
				motion.axis_value = code.y
				InputMap.action_add_event(action, motion)
				InputMap.action_set_deadzone(action, STICK_DEADZONE)
			else:
				var button := InputEventJoypadButton.new()
				button.button_index = code
				InputMap.action_add_event(action, button)


func hint(action: String) -> String:
	var names := PackedStringArray()
	for code: int in slots[action]:
		if code != 0:
			names.append(label(code))
	return " / ".join(names) if not names.is_empty() else "—"
