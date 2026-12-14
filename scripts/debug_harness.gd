## Tryb testowy sterowany flagami po `--` w wierszu poleceń: zrzuty ekranu po zadanej
## liczbie klatek, sztuczne kliknięcia, przeciwnicy od razu przy graczu, stała kamera.
## main.gd czyta stąd ustawienia startowe, a resztę harness robi sam co klatkę.
##   --shot=ścieżka.png --frames=N   zrzut po N klatkach i wyjście
##   --seq=N --seq-step=K            N kolejnych zrzutów co K klatek (podgląd animacji)
##   --walk=x,z [--run]              gracz idzie (biegnie) do punktu
##   --combo=30,45,s80               klatki kliknięć ataku; "s" = umiejętność
##   --enemy-near=N                  N Cieni od razu obok gracza, w pościgu
##   --weapon=K --dist=M --yaw=°     broń (Figure.Weapon: 1–3 Łowca, 4–5 czary Zaklinacza;
##                                   wybiera też klasę), stała odległość i kąt kamery
##   --clean --no-enemies --stats    bez HUD-u, bez Cieni, statystyki co 5 s
##   --menu                          zostaje w menu głównym (inne flagi od razu startują grę)
##   --press=40:esc,60:down,70:enter sztuczne naciśnięcia klawiszy w podanych klatkach
##                                   (esc, enter, up, down, left, right, w, s, h, e, 1, 2, 3)
##                                   oraz pada: pad_a, pad_b, pad_square, pad_y, pad_r1, pad_start,
##                                   pad_up, pad_down, pad_share, pad_r2 (spust), pad_aim (prawa gałka chwilę w prawo)
##   --click=50:120,290              sztuczne kliknięcie lewym przyciskiem (piksele okna)
##   --at-stranger                   gracz staje obok zamaskowanego typka (test dialogu: --press=60:e)
extends Node

const Player = preload("res://scripts/player.gd")
const Enemy = preload("res://scripts/enemy.gd")

const KEYS := {"esc": KEY_ESCAPE, "enter": KEY_ENTER, "up": KEY_UP, "down": KEY_DOWN,
	"left": KEY_LEFT, "right": KEY_RIGHT, "w": KEY_W, "s": KEY_S, "h": KEY_H, "v": KEY_V, "p": KEY_P,
	"e": KEY_E, "1": KEY_1, "2": KEY_2, "3": KEY_3}
const PAD_BUTTONS := {"pad_a": JOY_BUTTON_A, "pad_b": JOY_BUTTON_B, "pad_square": JOY_BUTTON_X,
	"pad_r1": JOY_BUTTON_RIGHT_SHOULDER, "pad_start": JOY_BUTTON_START, "pad_y": JOY_BUTTON_Y,
	"pad_up": JOY_BUTTON_DPAD_UP, "pad_down": JOY_BUTTON_DPAD_DOWN, "pad_share": JOY_BUTTON_BACK}

var shot_path := ""
var shot_frames := 0
var seq := 0
var seq_step := 3
## stała odległość kamery; 0 = dynamiczny zoom
var dist := 0.0
var has_yaw := false
var yaw := 0.0
var combo := PackedStringArray()
var enemy_near := 0
var stats := false
var clean := false
var no_enemies := false
var run := false
## rodzaj broni (Figure.Weapon) albo -1 = z ustawień gracza
var weapon := -1
var has_walk := false
var walk_to := Vector3.ZERO

## zostać w menu głównym zamiast od razu zaczynać rozgrywkę
var menu := false
## sztuczne wejście: klatka -> lista zdarzeń do wstrzyknięcia
var _inputs := {}
## podano jakąkolwiek flagę testową (wtedy gra nie zapisuje ustawień)
var active := false
## jakakolwiek flaga testowa poza --menu pomija menu główne
var skip_menu := false

var player: Player
var director: Node3D  # enemy_director.gd
var stranger: Node3D  # stranger.gd
var at_stranger := false

var _frame := 0


func _init() -> void:
	# zrzuty i sztuczne kliknięcia mają działać także przy wstrzymanej grze
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot_path = a.substr(7)
		elif a.begins_with("--frames="):
			shot_frames = int(a.substr(9))
		elif a.begins_with("--dist="):
			dist = float(a.substr(7))
		elif a.begins_with("--yaw="):
			has_yaw = true
			yaw = deg_to_rad(float(a.substr(6)))
		elif a.begins_with("--seq="):
			seq = int(a.substr(6))
		elif a.begins_with("--seq-step="):
			seq_step = int(a.substr(11))
		elif a.begins_with("--combo="):
			combo = a.substr(8).split(",")
		elif a.begins_with("--enemy-near="):
			enemy_near = int(a.substr(13))
		elif a == "--menu":
			menu = true
		elif a.begins_with("--press="):
			for item in a.substr(8).split(","):
				var kv := item.split(":")
				if kv[1].begins_with("pad_"):
					_queue_pad(int(kv[0]), kv[1])
					continue
				var ev := InputEventKey.new()
				ev.keycode = KEYS[kv[1]]
				ev.physical_keycode = ev.keycode
				ev.pressed = true
				_queue_input(int(kv[0]), ev)
		elif a.begins_with("--click="):
			var kv := a.substr(8).split(":")
			var xy := kv[1].split(",")
			var ev := InputEventMouseButton.new()
			ev.button_index = MOUSE_BUTTON_LEFT
			ev.pressed = true
			ev.position = Vector2(float(xy[0]), float(xy[1]))
			ev.global_position = ev.position
			_queue_input(int(kv[0]), ev)
		elif a == "--stats":
			stats = true
		elif a == "--clean":
			clean = true
		elif a == "--no-enemies":
			no_enemies = true
		elif a == "--at-stranger":
			at_stranger = true
		elif a == "--run":
			run = true
		elif a.begins_with("--weapon="):
			weapon = int(a.substr(9))
		elif a.begins_with("--walk="):
			var parts := a.substr(7).split(",")
			has_walk = true
			walk_to = Vector3(float(parts[0]), 0, float(parts[1]))
	active = OS.get_cmdline_user_args().size() > 0
	skip_menu = active and not menu


func _queue_input(frame: int, ev: InputEvent) -> void:
	if not _inputs.has(frame):
		_inputs[frame] = []
	_inputs[frame].append(ev)


## Naciśnięcie na padzie: przycisk puszczany klatkę później, spust i prawa gałka
## po 5 klatkach (celownik ma zostać w ostatnim kierunku).
func _queue_pad(frame: int, name: String) -> void:
	if PAD_BUTTONS.has(name):
		for pressed in [true, false]:
			var ev := InputEventJoypadButton.new()
			ev.button_index = PAD_BUTTONS[name]
			ev.pressed = pressed
			_queue_input(frame + (0 if pressed else 1), ev)
		return
	var axis := JOY_AXIS_TRIGGER_RIGHT if name == "pad_r2" else JOY_AXIS_RIGHT_X
	for value in [1.0, 0.0]:
		var ev := InputEventJoypadMotion.new()
		ev.axis = axis
		ev.axis_value = value
		_queue_input(frame + (0 if value > 0.0 else 5), ev)


func _process(_delta: float) -> void:
	_frame += 1
	if at_stranger and _frame == 30 and stranger.placed:
		var to_start: Vector3 = (stranger.anchor - stranger.global_position)
		to_start.y = 0.0
		player.global_position = stranger.global_position + to_start.normalized() * 1.6
	if _frame == 30 and has_walk:
		player.set_destination(walk_to)
		if run:
			Input.action_press("run")
	if stats and _frame % 500 == 0:
		_print_stats()
	for ev: InputEvent in _inputs.get(_frame, []):
		Input.parse_input_event(ev)
	if _frame == 20:
		for i in enemy_near:
			var ang := TAU * i / float(enemy_near)
			var e: Enemy = director.spawn(player.global_position + Vector3(sin(ang), 0, -cos(ang)) * 4.5)
			e.state = Enemy.State.CHASE
	for c in combo:
		if c.begins_with("s") and _frame == int(c.substr(1)):
			player.skill_at(_nearest_enemy())
		elif c.is_valid_int() and _frame == int(c):
			player.attack_at(_nearest_enemy())
	_take_shots()


## W teście celujemy w najbliższego przeciwnika; null, jeśli żadnego nie ma.
func _nearest_enemy():
	var aim = null
	var best := 1e9
	for e: Enemy in get_tree().get_nodes_in_group("enemies"):
		var d := e.global_position.distance_to(player.global_position)
		if d < best:
			best = d
			aim = e.global_position
	return aim


func _print_stats() -> void:
	var near := 0
	var mid := 0
	var all := 0
	for e: Enemy in get_tree().get_nodes_in_group("enemies"):
		all += 1
		var d := e.global_position.distance_to(player.global_position)
		if d < 15.0:
			near += 1
		elif d < 30.0:
			mid += 1
	print("t=%ds Cienie: <15 m %d, 15–30 m %d, razem %d, HP %d" % [_frame / 100, near, mid, all, player.hp])


func _take_shots() -> void:
	if shot_path == "":
		return
	var first := maxi(shot_frames, 5)
	if seq > 0:
		var i := _frame - first
		if i >= 0 and i % seq_step == 0:
			var n := i / seq_step
			get_viewport().get_texture().get_image().save_png(shot_path.replace(".png", "_%02d.png" % n))
			if n >= seq - 1:
				get_tree().quit()
		return
	if _frame == first:
		get_viewport().get_texture().get_image().save_png(shot_path)
		print("Zapisano zrzut: ", shot_path, "  gracz: ", player.global_position)
		get_tree().quit()
