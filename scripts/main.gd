## Punkt wejścia: buduje miasto, piecze nawigację, tworzy gracza, kamerę, pogodę i HUD.
## Prowadzi też stany gry: menu główne (kamera leci nad miastem), rozgrywka (jedno życie,
## liczą się pokonane Cienie; po śmierci powrót do menu) i pauza.
## Flagi testowe (zrzuty ekranu, sztuczne kliknięcia) obsługuje debug_harness.gd.
extends Node3D

const Player = preload("res://scripts/player.gd")
const WeaponCombat = preload("res://scripts/weapon_combat.gd")
const Layers = preload("res://scripts/layers.gd")
const CityGenerator = preload("res://scripts/city_generator.gd")
const CameraRig = preload("res://scripts/camera_rig.gd")
const Weather = preload("res://scripts/weather.gd")
const Npc = preload("res://scripts/npc.gd")
const PixelView = preload("res://scripts/pixel_view.gd")
const Figure = preload("res://scripts/figure.gd")
const EnemyDirector = preload("res://scripts/enemy_director.gd")
const WeaponHud = preload("res://scripts/weapon_hud.gd")
const DebugHarness = preload("res://scripts/debug_harness.gd")
## font pikselowy narysowany pod 16 px: ostry tylko w tym rozmiarze i jego wielokrotnościach
const UI_FONT = preload("res://fonts/Ithaca.ttf")
const UI_FONT_SIZE := 16
const Bindings = preload("res://scripts/control_bindings.gd")
var bindings: Bindings
const Gamepad = preload("res://scripts/gamepad.gd")
var gamepad: Gamepad

const Menu = preload("res://scripts/menu.gd")
const Classes = preload("res://scripts/classes.gd")
const Stranger = preload("res://scripts/stranger.gd")
const Dialogue = preload("res://scripts/dialogue.gd")
const SETTINGS_PATH := "user://settings.cfg"

## DIALOG: otwarte okno rozmowy, świat stoi jak na pauzie
enum State { MENU, PLAYING, PAUSED, DIALOG }

## przelot kamery w menu: odległość kamery, prędkość lotu (m/s) i czas pełnego okrążenia (s)
const MENU_CAMERA_DIST := 56.0
const MENU_FLY_SPEED := 4.0
const MENU_ORBIT_TIME := 150.0

const CITY_SEED := 7331
const NPC_COUNT := 28

var env: Environment
var moon: DirectionalLight3D
var city: CityGenerator
var player: Player
var rig: Node3D
var view: CanvasLayer
var hud: Label
var help: Label
var director: Node3D
var vignette: ColorRect
var weapon_hud: Control
var _last_wheel := 0
var _hitstop_until := 0
var _toast := ""
var _toast_time := 0.0

var debug: DebugHarness
var state := State.MENU
var menu: Menu
var weather: Weather
var stranger: Stranger
var dialogue: Dialogue
## punkt, za którym kamera leci nad miastem w menu głównym
var _drone: Node3D
var _orbit_t := 0.0
var _game_time := 0.0


func _ready() -> void:
	debug = DebugHarness.new()
	bindings = Bindings.new()
	gamepad = Gamepad.new()
	_setup_environment()

	var nav := NavigationRegion3D.new()
	add_child(nav)
	var deco := Node3D.new()
	add_child(deco)

	var t0 := Time.get_ticks_msec()
	city = CityGenerator.new()
	city.build(nav, deco, CITY_SEED)
	var t1 := Time.get_ticks_msec()
	_bake_navigation(nav)
	print("Miasto: %d ms, nawigacja: %d ms" % [t1 - t0, Time.get_ticks_msec() - t1])

	player = Player.new()
	player.position = city.player_spawn
	player.add_to_group("walkers")
	add_child(player)
	player.connect("avatar_changed", _show_toast)
	player.save_enabled = not debug.active
	if debug.weapon >= 0:
		# flaga testowa wybiera też klasę, która ma tę broń
		player.set_class(maxi(Classes.class_with_weapon(debug.weapon), 0))
		player.select_weapon(debug.weapon)

	var rng := RandomNumberGenerator.new()
	rng.seed = CITY_SEED + 1
	for i in mini(NPC_COUNT, city.spawn_points.size()):
		var npc := Npc.new()
		npc.setup(rng)
		npc.position = city.spawn_points[rng.randi() % city.spawn_points.size()] + Vector3(0, 0.1, 0)
		npc.add_to_group("walkers")
		add_child(npc)

	_spawn_stranger(nav, deco)

	view = PixelView.new()
	add_child(view)

	_drone = Node3D.new()
	_drone.position = _orbit_point()
	add_child(_drone)

	rig = CameraRig.new()
	rig.view = view
	rig.target = player
	add_child(rig)
	rig.snap()
	if debug.dist > 0.0:
		rig.distance = debug.dist
		rig.distance_target = debug.dist
		rig.dynamic_zoom = false
	if debug.has_yaw:
		rig.yaw_target = debug.yaw
		rig.rotation.y = debug.yaw
	player.camera = rig.camera
	gamepad.player = player
	gamepad.rig = rig
	rig.aim_point = gamepad.aim_point
	rig.attack_clicked.connect(func(point) -> void:
		if state != State.PLAYING:
			return
		if not player.attack_at(point):
			_show_toast("atak: wybierz broń (1 / 2 / 3)"))
	for w: WeaponCombat in player.all_weapons.values():
		w.impact.connect(rig.shake)
		w.hit_landed.connect(_on_hit_landed)

	director = EnemyDirector.new()
	director.player = player
	if debug.no_enemies:
		director.max_enemies = 0
	add_child(director)

	weather = Weather.new()
	weather.moon = moon
	weather.environment = env
	weather.follow = player
	add_child(weather)

	_setup_hud()
	player.connect("health_changed", _on_health_changed)
	player.connect("died", func() -> void: _show_toast("Cienie cię dopadły…"))
	player.connect("death_finished", func() -> void: _enter_menu(director.killed))

	_setup_dialogue()
	_setup_menu()
	_load_video_settings()

	debug.player = player
	debug.director = director
	debug.stranger = stranger
	add_child(debug)
	# ostatni węzeł dostaje zdarzenia jako pierwszy, więc pad widzi każde wejście,
	# zanim menu albo gra je przechwycą
	# lewa gałka chodzi po pozycjach menu i po odpowiedziach w rozmowie
	gamepad.menu_open = func() -> bool: return menu.is_open() or dialogue.is_open()
	gamepad.device_changed.connect(func(_pad: bool) -> void:
		_refresh_help()
		menu.queue_redraw())
	gamepad.connection_changed.connect(_on_pad_connection_changed)
	gamepad.connection_changed.connect(func(_c: bool) -> void: menu.queue_redraw())
	add_child(gamepad)
	_refresh_help()

	if debug.skip_menu:
		_start_game()
	else:
		_enter_menu()
		# przy starcie gry lot zaczyna się od razu na okrążeniu
		_drone.global_position = _orbit_point()
		rig.snap()
		rig.distance = MENU_CAMERA_DIST


func _setup_menu() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	menu = Menu.new()
	menu.controls.bindings = bindings
	menu.gamepad = gamepad
	menu.option_text = _option_text
	layer.add_child(menu)
	menu.start_requested.connect(_start_game)
	menu.resume_requested.connect(_resume)
	menu.menu_requested.connect(_enter_menu)
	menu.quit_requested.connect(func() -> void: get_tree().quit())
	menu.option_changed.connect(_on_option_changed)


## Zamaskowany typek z dialogiem: stoi w ciemnym miejscu po drugiej stronie ulicy od startu gracza
## (ulicy biegnącej wzdłuż Z, przy której gracz zaczyna).
func _spawn_stranger(nav: Node, deco: Node) -> void:
	stranger = Stranger.new()
	stranger.anchor = city.player_spawn
	stranger.player = player
	var street_x := city.street_center(2)
	var spawn := city.player_spawn
	stranger.search_center = Vector3(street_x - (spawn.x - street_x), spawn.y, spawn.z)
	var far_side := signf(street_x - spawn.x)
	# pas chodnika dokładnie naprzeciwko: do 5 m od krawężnika (żeby budynki go nie zasłaniały),
	# bez przecznicy między nim a startem i tylko na poziomie ulicy (siatka leży ok. 0,5 m
	# nad ziemią, a na ławkach wyżej)
	stranger.allowed = func(p: Vector3) -> bool:
		var from_center := (p.x - street_x) * far_side
		if city.on_road(p) or p.y > 0.7:
			return false
		if from_center < CityGenerator.STREET * 0.5 or from_center > CityGenerator.STREET * 0.5 + 5.0:
			return false
		for k in CityGenerator.N + 1:
			var cz := city.street_center(k)
			if (cz - p.z) * (cz - spawn.z) < 0.0:
				return false
		return true
	# światła ruchu ulicznego jeżdżą, więc do oceny ciemności liczą się tylko stałe
	for root: Node in [nav, deco]:
		for l: Light3D in root.find_children("*", "Light3D", true, false):
			if not _in_traffic(l):
				stranger.lights.append(l)
	add_child(stranger)


func _in_traffic(n: Node) -> bool:
	while n:
		if n.is_in_group("traffic"):
			return true
		n = n.get_parent()
	return false


func _setup_dialogue() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	dialogue = Dialogue.new()
	layer.add_child(dialogue)
	dialogue.closed.connect(_close_dialogue)


## Rozmowa: świat staje jak na pauzie, postać opuszcza broń (bez papierosa), HUD znika.
func _open_dialogue() -> void:
	state = State.DIALOG
	_hitstop_until = 0
	Engine.time_scale = 1.0
	_set_world_frozen(true)
	player.set_paused(true, false)
	_set_hud_visible(false)
	var pad := gamepad.pad
	dialogue.hint = ("Gałka – wybór      %s – odpowiedz      %s – odejdź" % [gamepad.button_name(JOY_BUTTON_A), gamepad.button_name(JOY_BUTTON_B)]) if pad \
		else "Cyfry, W / S – wybór      Enter – odpowiedz      Esc – odejdź"
	dialogue.open(Stranger.NAME, Stranger.TALK, stranger.talk_start())


func _close_dialogue() -> void:
	_unfreeze()
	state = State.PLAYING
	_set_hud_visible(not debug.clean)


## Menu główne: gracza i Cieni nie ma, kamera leci powoli nad miastem.
## `score` to wynik zakończonej rozgrywki (-1 = nie pokazuj).
func _enter_menu(score := -1) -> void:
	dialogue.close()
	_unfreeze()
	state = State.MENU
	director.active = false
	director.reset()
	# lot zaczyna się tam, gdzie była kamera, i łagodnie przechodzi na okrążenie
	_drone.global_position = rig.global_position
	player.set_active(false)
	rig.target = _drone
	rig.dynamic_zoom = false
	rig.distance_target = MENU_CAMERA_DIST
	weather.follow = _drone
	_set_hud_visible(false)
	vignette.color.a = 0.0
	menu.last_score = score
	menu.class_choice = player.class_id
	menu.open(Menu.Screen.MAIN)


## Nowa rozgrywka wybraną klasą (-1 = ta, którą gracz już ma): jedno życie,
## licznik pokonanych Cieni od zera.
func _start_game(class_id := -1) -> void:
	if class_id >= 0 and class_id != player.class_id:
		player.set_class(class_id)
	_unfreeze()
	state = State.PLAYING
	menu.close()
	director.reset()
	director.active = true
	player.set_active(true)
	player.respawn()
	# nowa gra: typek znów widzi gracza pierwszy raz
	stranger.talked = false
	rig.target = player
	rig.snap()
	gamepad.reset_aim()
	if debug.dist > 0.0:
		rig.distance = debug.dist
		rig.distance_target = debug.dist
	else:
		rig.dynamic_zoom = true
		rig.distance = CameraRig.TRAVEL_DIST
		rig.distance_target = CameraRig.TRAVEL_DIST
	weather.follow = player
	_set_hud_visible(not debug.clean)
	_toast_time = 0.0


## Pauza nie zatrzymuje całej gry: stają Cienie, przechodnie i samochody, a deszcz pada dalej.
## Postać przestaje słuchać sterowania, chowa broń i zapala papierosa (pali do wznowienia).
func _pause() -> void:
	state = State.PAUSED
	# przerwany hitstop nie może zostać na czas pauzy
	_hitstop_until = 0
	Engine.time_scale = 1.0
	_set_world_frozen(true)
	player.set_paused(true)
	menu.open(Menu.Screen.PAUSE)


## Cofa wszystko, co zatrzymała pauza. Każde wyjście z pauzy (wznowienie, powrót do menu,
## nowa gra) musi przez to przejść, inaczej Cienie i ruch uliczny zostają zamrożone.
func _unfreeze() -> void:
	Engine.time_scale = 1.0
	_set_world_frozen(false)
	# wznowienie: postać pstryka niedopałek i wyjmuje broń (atak wyciąga ją od razu)
	player.set_paused(false)


func _resume() -> void:
	_unfreeze()
	state = State.PLAYING
	menu.close()


## Zatrzymuje (albo puszcza) Cienie, przechodniów i samochody. Deszcz, para i błyskawice
## działają dalej, postać też (pali papierosa).
func _set_world_frozen(frozen: bool) -> void:
	var mode := Node.PROCESS_MODE_DISABLED if frozen else Node.PROCESS_MODE_INHERIT
	# Cienie są dziećmi dyrektora, więc stają razem z nim (i nie pojawiają się nowe)
	director.process_mode = mode
	for n: Node in get_tree().get_nodes_in_group("traffic"):
		n.process_mode = mode
	_set_particles_frozen(director, frozen)


## Cząsteczki symuluje serwer renderowania, więc wyłączenie węzła ich nie zatrzymuje;
## dym Cieni dostaje na czas pauzy zerową prędkość.
func _set_particles_frozen(root: Node, frozen: bool) -> void:
	for p: GPUParticles3D in root.find_children("*", "GPUParticles3D", true, false):
		if frozen:
			p.set_meta("speed_before_pause", p.speed_scale)
			p.speed_scale = 0.0
		elif p.has_meta("speed_before_pause"):
			p.speed_scale = p.get_meta("speed_before_pause")
		# bez tego zatrzymane krople drgają między dwoma ostatnimi krokami symulacji
		p.interpolate = not frozen


func _set_hud_visible(on: bool) -> void:
	hud.visible = on
	weapon_hud.visible = on
	if not on:
		help.visible = false


## Punkt na okrążeniu nad miastem dla bieżącej chwili lotu.
func _orbit_point() -> Vector3:
	var bounds := city.walk_bounds()
	var c := bounds.get_center()
	var a := TAU * _orbit_t / MENU_ORBIT_TIME
	return Vector3(c.x + cos(a) * bounds.size.x * 0.3, 0.0, c.z + sin(a) * bounds.size.z * 0.3)


func _option_text(id: String) -> String:
	match id:
		"fog":
			return "wł." if env.volumetric_fog_enabled else "wył."
		"palette":
			return "wł." if view.palette_enabled else "wył."
	return ""


func _on_option_changed(id: String) -> void:
	match id:
		"fog":
			env.volumetric_fog_enabled = not env.volumetric_fog_enabled
		"palette":
			view.palette_enabled = not view.palette_enabled
	_save_video_settings()
	menu.queue_redraw()


func _load_video_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	env.volumetric_fog_enabled = bool(cfg.get_value("video", "fog", env.volumetric_fog_enabled))
	view.palette_enabled = bool(cfg.get_value("video", "palette", view.palette_enabled))


func _save_video_settings() -> void:
	if debug.active:
		return
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("video", "fog", env.volumetric_fog_enabled)
	cfg.set_value("video", "palette", view.palette_enabled)
	cfg.save(SETTINGS_PATH)


func _add_key(action: String, keys: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action, ev)


func _setup_input() -> void:
	_add_key("move_up", [KEY_W, KEY_UP])
	_add_key("move_down", [KEY_S, KEY_DOWN])
	_add_key("move_left", [KEY_A, KEY_LEFT])
	_add_key("move_right", [KEY_D, KEY_RIGHT])
	_add_key("run", [KEY_SHIFT])
	_add_key("flashlight", [KEY_F])
	_add_key("toggle_help", [KEY_H, KEY_F1])
	_add_key("toggle_fog", [KEY_V])
	_add_key("toggle_palette", [KEY_P])
	_add_key("skill", [KEY_SPACE])
	_add_key("weapon_1", [KEY_1])
	_add_key("weapon_2", [KEY_2])
	_add_key("weapon_3", [KEY_3])
	_add_key("fullscreen", [KEY_F11])


func _setup_environment() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.012, 0.016, 0.03)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.25, 0.32, 0.5)
	env.ambient_light_energy = 0.5
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.15
	env.ssr_enabled = true
	# render jest w niskiej rozdzielczości (pixel art), więc efekty ekranowe są tanie;
	# SSR zostaje dla mokrych odbić, SSAO przy tej skali tylko brudzi obraz
	env.ssr_max_steps = 32
	env.ssr_fade_in = 0.1
	env.ssr_fade_out = 2.0
	env.ssr_depth_tolerance = 0.3
	env.ssao_enabled = false
	env.glow_enabled = true
	env.glow_intensity = 0.7
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.2
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.set_glow_level(0, 1.0)
	env.set_glow_level(2, 1.0)
	env.set_glow_level(4, 0.6)
	env.fog_enabled = true
	env.fog_light_color = Color(0.05, 0.065, 0.1)
	env.fog_density = 0.004
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.012
	env.volumetric_fog_albedo = Color(0.8, 0.85, 0.95)
	env.volumetric_fog_anisotropy = 0.5
	env.volumetric_fog_length = 90.0
	env.volumetric_fog_detail_spread = 1.5
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.1
	env.adjustment_contrast = 1.05
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	moon = DirectionalLight3D.new()
	moon.rotation = Vector3(deg_to_rad(-55), deg_to_rad(25), 0)
	moon.light_color = Color(0.55, 0.65, 1.0)
	moon.light_energy = 0.25
	moon.shadow_enabled = true
	moon.directional_shadow_max_distance = 90.0
	moon.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	moon.light_volumetric_fog_energy = 0.3
	add_child(moon)


func _bake_navigation(region: NavigationRegion3D) -> void:
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = Layers.WORLD
	nm.cell_size = 0.25
	nm.cell_height = 0.25
	nm.agent_radius = 0.5
	nm.agent_height = 1.75
	nm.agent_max_climb = 0.25
	nm.filter_baking_aabb = city.walk_bounds()
	region.navigation_mesh = nm
	region.bake_navigation_mesh(false)


func _refresh_help() -> void:
	var pad := gamepad != null and gamepad.pad
	var lines := PackedStringArray()
	if pad:
		lines.append("Lewa gałka – ruch")
		lines.append("Prawa gałka – celowanie")
	for action in Bindings.ACTIONS:
		var keys := bindings.hint(action)
		if pad:
			if action.begins_with("move_"):
				continue
			keys = gamepad.hint(action, Bindings.PAD)
			if keys.is_empty():
				continue
		var description: String = Bindings.ACTIONS[action][0]
		match action:
			"run":
				description += " (zużywa staminę)"
			"attack":
				description += " (miecz: combo 3 cięć, broń palna: strzał)"
			"skill":
				description += " (odnowienie 2,5 s)"
		lines.append("%s – %s" % [keys, description])
	lines.append("%s – pauza" % (gamepad.button_name(JOY_BUTTON_START) if pad else "Esc"))
	help.text = "\n".join(lines)


func _setup_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Label.new()
	hud.position = Vector2(6, 4)
	hud.add_theme_color_override("font_color", Color(0.7, 0.8, 0.9, 0.8))
	hud.add_theme_font_override("font", UI_FONT)
	hud.add_theme_font_size_override("font_size", UI_FONT_SIZE)
	hud.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	layer.add_child(hud)
	help = Label.new()
	help.position = Vector2(6, 20)
	help.add_theme_color_override("font_color", Color(0.75, 0.85, 1.0, 0.85))
	help.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	help.add_theme_font_override("font", UI_FONT)
	help.add_theme_font_size_override("font_size", UI_FONT_SIZE)
	help.add_theme_constant_override("line_spacing", -3)
	bindings.changed.connect(_refresh_help)
	_refresh_help()
	help.visible = false
	layer.add_child(help)

	# zegarek z bronią, życie i stamina (lewy dolny róg) oraz celownik przed graczem
	weapon_hud = WeaponHud.new()
	weapon_hud.player = player
	weapon_hud.rig = rig
	weapon_hud.view = view
	weapon_hud.gamepad = gamepad
	layer.add_child(weapon_hud)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	# czerwony błysk przy obrażeniach
	vignette = ColorRect.new()
	vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	vignette.color = Color(0.7, 0.0, 0.05, 0.0)
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(vignette)


func _on_health_changed(_hp: float, _max_hp: float, damaged: bool) -> void:
	if damaged:
		vignette.color.a = 0.35
		var tw := vignette.create_tween()
		tw.tween_property(vignette, "color:a", 0.0, 0.4)
		rig.shake(0.6)
		gamepad.rumble(0.5, 0.8, 0.25)


## Trafienie przeciwnika: na ułamek sekundy zatrzymuje grę (hitstop), żeby cios „siadł”.
func _on_hit_landed(strength: float) -> void:
	# na pauzie nic nie spowalnia deszczu ani palenia
	if state != State.PLAYING:
		return
	rig.shake(0.25 + strength * 0.4)
	gamepad.rumble(0.3 + strength * 0.4, 0.0, 0.08 + strength * 0.06)
	# zegar systemowy, bo czas gry jest właśnie prawie zatrzymany
	_hitstop_until = maxi(_hitstop_until, Time.get_ticks_msec() + int(30.0 + 40.0 * strength))
	Engine.time_scale = 0.05


## Pad podłączony albo odłączony; odłączenie w trakcie walki od razu pauzuje grę.
func _on_pad_connection_changed(connected: bool) -> void:
	_show_toast("pad podłączony" if connected else "pad odłączony")
	if not connected and state == State.PLAYING and player.alive and not gamepad.pad:
		_pause()


## Podpowiedź „E – rozmawiaj” na wysokości głowy, tuż obok postaci, gdy typek jest blisko.
func _update_talk_prompt() -> void:
	dialogue.prompt_at = null
	if state != State.PLAYING or not player.alive or not stranger.in_range():
		return
	var world := player.global_position + Vector3(0, 1.6, 0)
	var cam: Camera3D = view.camera
	if cam.is_position_behind(world):
		return
	# klawisz z przypisań w opcjach albo przycisk pada, zależnie od tego, czym gracz gra
	dialogue.prompt_key = gamepad.hint("interact", Bindings.PAD) if gamepad.pad else bindings.hint("interact")
	dialogue.prompt_at = cam.unproject_position(world) + view.rect.position + Vector2(16, 0)


func _show_toast(msg: String) -> void:
	_toast = msg
	_toast_time = 2.0


func _unhandled_input(event: InputEvent) -> void:
	if menu and menu.screen == Menu.Screen.CONTROLS:
		return
	if event.is_action_pressed("fullscreen"):
		var full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)
		return
	# reszta sterowania działa tylko w trakcie rozgrywki (menu obsługuje się samo)
	if state != State.PLAYING:
		return
	# Kółko na padzie (ui_cancel) cofa w menu, ale w grze pauzuje tylko Options
	if event.is_action_pressed("pause") or (event.is_action_pressed("ui_cancel") and not event is InputEventJoypadButton):
		if player.alive:
			_pause()
		return
	if event.is_action_pressed("weapon_prev") or event.is_action_pressed("weapon_next"):
		if event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
			var now := Time.get_ticks_msec()
			if now - _last_wheel <= 150:
				return
			_last_wheel = now
		player.cycle_weapon(-1 if event.is_action_pressed("weapon_prev") else 1)
		return
	if event.is_action_pressed("interact"):
		if player.alive and stranger.in_range():
			_open_dialogue()
	elif event.is_action_pressed("flashlight"):
		player.toggle_flashlight()
	elif event.is_action_pressed("toggle_help"):
		help.visible = not help.visible
	elif event.is_action_pressed("toggle_fog"):
		_on_option_changed("fog")
	elif event.is_action_pressed("skill"):
		var point = gamepad.aim_point()
		var w := player.current_weapon()
		if w == null or not w.has_skill():
			_show_toast("Wir: wybierz miecz (1)" if player.weapons.has(Figure.Weapon.SWORD) \
				else "ta klasa nie ma umiejętności pod spacją")
		elif not player.skill_at(point):
			_show_toast("Wir: odnowienie")
	elif event.is_action_pressed("weapon_1"):
		player.select_slot(0)
	elif event.is_action_pressed("weapon_2"):
		player.select_slot(1)
	elif event.is_action_pressed("weapon_3"):
		player.select_slot(2)
	elif event.is_action_pressed("toggle_palette"):
		_on_option_changed("palette")


func _process(delta: float) -> void:
	if Engine.time_scale < 1.0 and Time.get_ticks_msec() >= _hitstop_until:
		Engine.time_scale = 1.0
	# własny zegar dla shaderów (zmarszczki na kałużach, migotanie okien): stoi w pauzie
	_game_time += delta
	RenderingServer.global_shader_parameter_set("game_time", _game_time)
	if state == State.MENU:
		# punkt lotu goni okrążenie ze stałą, niewielką prędkością, więc kamera nigdy nie skacze
		_orbit_t += delta
		_drone.global_position = _drone.global_position.move_toward(_orbit_point(), MENU_FLY_SPEED * delta)
		# bez gracza budynki nie mają czego odsłaniać: punkt wycięcia ląduje nad kamerą
		RenderingServer.global_shader_parameter_set("player_position", rig.camera.global_position + Vector3(0, 50.0, 0))
		dialogue.prompt_at = null
		return
	_update_talk_prompt()
	RenderingServer.global_shader_parameter_set("player_position", player.global_position + Vector3(0, 1.0, 0))
	# na pauzie zbliżenie na postać z papierosem
	rig.close_up = state == State.PAUSED
	_toast_time -= delta
	hud.text = "Pokonane Cienie: %d" % director.killed
	# licznik klatek tylko razem z pomocą
	if help.visible:
		hud.text = "FPS %d   ·   " % Engine.get_frames_per_second() + hud.text
	if _toast_time > 0.0:
		hud.text += "   ·   " + _toast
