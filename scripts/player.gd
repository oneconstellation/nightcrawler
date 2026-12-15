## Postać gracza: ruch WASD względem kamery (NavigationAgent3D zostaje dla trybu testowego --walk).
## Postać jak z plakatu: czarny płaszcz z postawionym kołnierzem, fedora, twarz w cieniu
## ze świecącymi oczami, parasol nad głową; w lewej ręce broń albo kula czaru.
## Klasa (classes.gd) ustala kolor parasola i zestaw broni; klasa i wybrana broń
## zapisują się w user://settings.cfg.
extends CharacterBody3D

const WeaponCombat = preload("res://scripts/weapon_combat.gd")
const Layers = preload("res://scripts/layers.gd")
const Figure = preload("res://scripts/figure.gd")
const Footsteps = preload("res://scripts/footsteps.gd")
const SwordCombat = preload("res://scripts/sword_combat.gd")
const PistolCombat = preload("res://scripts/pistol_combat.gd")
const ShotgunCombat = preload("res://scripts/shotgun_combat.gd")
const FireballSpell = preload("res://scripts/fireball_spell.gd")
const StormOrbSpell = preload("res://scripts/storm_orb_spell.gd")
const Classes = preload("res://scripts/classes.gd")
const Smoking = preload("res://scripts/smoking.gd")
const SETTINGS_PATH := "user://settings.cfg"

signal avatar_changed(message: String)
signal health_changed(hp: float, max_hp: float, damaged: bool)
signal stamina_changed(stamina: float, max_stamina: float, exhausted: bool)
signal died
signal respawned
## animacja upadku dobiegła końca (rozgrywka wraca wtedy do menu)
signal death_finished

const MAX_HP := 100.0
## ile trwa upadek po śmierci, zanim rozgrywka się skończy
const DEATH_TIME := 2.5
const MAX_STAMINA := 100.0
## bieg zużywa staminę (pełny pasek starcza na 4 s), odpoczynek ją odnawia po krótkiej zwłoce
const STAMINA_DRAIN := 25.0
const STAMINA_REGEN := 20.0
const STAMINA_REGEN_DELAY := 0.8
## po wyczerpaniu nie da się biec, dopóki pasek nie odrośnie do tego poziomu
const STAMINA_RECOVER := 30.0
## po trafieniu krótka nietykalność, żeby kilku przeciwników nie zbiło gracza w jednej klatce
const INVULN_TIME := 0.45
## nietykalność po wyjściu z pauzy: Cień zatrzymany w pół ciosu kończy go od razu,
## a postać jeszcze pstryka niedopałkiem i wyjmuje broń
const RESUME_INVULN := 0.8

@export var walk_speed := 3.0
@export var run_multiplier := 2.2

var agent: NavigationAgent3D
var visual: Node3D
var flashlight: SpotLight3D
var footsteps: Node
## papieros w przerwach od walki (chowa broń po chwili bezczynności)
var smoking: Smoking
## bronie bieżącej klasy: rodzaj (Figure.Weapon) -> WeaponCombat, w kolejności klawiszy 1 / 2 / 3;
## wszystkie żyją cały czas, bo efekty (smugi, łuski, opadanie ręki) trwają jeszcze po zmianie broni
var weapons := {}
## bronie wszystkich klas (main.gd podłącza do nich wstrząs kamery i hitstop)
var all_weapons := {}
## false na pauzie: postać stoi i nie słucha klawiszy (pali papierosa); ustawia `set_paused`
var controls_enabled := true
## false w trybie testowym, żeby sztuczne kliknięcia nie nadpisywały ustawień gracza
var save_enabled := true
## kamera z widoku pikselowego (żyje w SubViewporcie, więc nie ma jej w get_viewport())
var camera: Camera3D
var rim: OmniLight3D
var class_id: int = Classes.Id.HUNTER
var weapon: int = Figure.Weapon.SWORD
var hp := MAX_HP
var stamina := MAX_STAMINA
var exhausted := false
var _stamina_rest := 0.0
var alive := true
var spawn_point := Vector3.ZERO
var _invuln := 0.0
var _dead_t := 0.0
var _death_reported := false
var _knock := Vector3.ZERO
var _has_target := false
var _phase := 0.0
var _step := 0


func _ready() -> void:
	collision_layer = Layers.PLAYER
	collision_mask = Layers.WORLD | Layers.ENEMY
	spawn_point = position
	floor_max_angle = deg_to_rad(50)

	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.8
	shape.shape = cap
	shape.position.y = 0.9
	add_child(shape)

	_load_settings()
	visual = Figure.build(Color(0.1, 0.1, 0.13), Classes.get_class_info(class_id).umbrella, Figure.Look.NOIR)
	add_child(visual)
	footsteps = Footsteps.new()
	add_child(footsteps)
	all_weapons = {
		Figure.Weapon.SWORD: SwordCombat.new(),
		Figure.Weapon.PISTOL: PistolCombat.new(),
		Figure.Weapon.SHOTGUN: ShotgunCombat.new(),
		Figure.Weapon.FIREBALL: FireballSpell.new(),
		Figure.Weapon.STORM_ORB: StormOrbSpell.new(),
	}
	for w: WeaponCombat in all_weapons.values():
		w.figure = visual
		add_child(w)
	smoking = Smoking.new()
	smoking.figure = visual
	add_child(smoking)
	_apply_class()

	agent = NavigationAgent3D.new()
	agent.path_desired_distance = 0.6
	agent.target_desired_distance = 0.35
	agent.radius = 0.5
	agent.height = 1.8
	agent.path_max_distance = 3.0
	add_child(agent)

	# delikatne światło "postaciowe", żeby gracz był czytelny w ciemnych zaułkach
	# stoi od strony kamery, pod parasolem, żeby płaszcz i broń odcinały się od tła
	rim = OmniLight3D.new()
	rim.top_level = true
	rim.light_color = Color(0.6, 0.7, 1.0)
	rim.light_energy = 1.4
	rim.omni_range = 4.0
	rim.light_specular = 0.2
	add_child(rim)

	flashlight = SpotLight3D.new()
	flashlight.position = Vector3(0.2, 1.3, -0.2)
	flashlight.rotation.x = deg_to_rad(-14)
	flashlight.light_color = Color(1.0, 0.95, 0.85)
	flashlight.light_energy = 6.0
	flashlight.spot_range = 18.0
	flashlight.spot_angle = 24.0
	flashlight.shadow_enabled = true
	flashlight.light_volumetric_fog_energy = 2.0
	flashlight.visible = false
	visual.add_child(flashlight)


func set_destination(p: Vector3) -> void:
	if not alive:
		return
	agent.target_position = p
	_has_target = true


## Pauza: postać staje i zapala, trwający atak się kończy, a stamina, odnowienia broni
## i nietykalność stoją. Wznowienie: niedopałek na ziemię, broń do ręki i chwila ochrony.
## `smoke` = false przy rozmowie: postać tylko stoi, bez papierosa.
func set_paused(on: bool, smoke := true) -> void:
	controls_enabled = not on
	for w: WeaponCombat in weapons.values():
		w.paused = on
		if on:
			w.cancel_attack()
	if on:
		if smoke:
			smoking.light_up()
	else:
		smoking.put_out()
		_invuln = maxf(_invuln, RESUME_INVULN)


func toggle_flashlight() -> void:
	flashlight.visible = not flashlight.visible


## Zmienia klasę postaci: kolor parasola i zestaw broni (wybór z menu przed rozgrywką).
func set_class(id: int) -> void:
	class_id = clampi(id, 0, Classes.LIST.size() - 1)
	_apply_class()
	_save_settings()


func _apply_class() -> void:
	var info := Classes.get_class_info(class_id)
	Figure.set_umbrella_color(visual, info.umbrella)
	for w: WeaponCombat in weapons.values():
		w.reset()
	weapons = {}
	for kind: int in info.weapons:
		weapons[kind] = all_weapons[kind]
	if not weapons.has(weapon):
		weapon = info.weapons[0]
	Figure.set_weapon(visual, weapon)


func select_weapon(kind: int) -> void:
	if not weapons.has(kind):
		return
	smoking.interrupt()
	weapon = kind
	Figure.set_weapon(visual, weapon)
	_save_settings()
	var spell: bool = kind in [Figure.Weapon.FIREBALL, Figure.Weapon.STORM_ORB]
	avatar_changed.emit("%s: %s" % ["czar" if spell else "broń", Figure.WEAPON_NAMES[weapon]])


## Broń spod klawisza 1 / 2 / 3 (numer od zera); false, jeśli klasa ma mniej broni.
func select_slot(slot: int) -> bool:
	var kinds := weapons.keys()
	if slot >= kinds.size():
		return false
	select_weapon(kinds[slot])
	return true


## Następna (step = 1) lub poprzednia (step = -1) broń, w kółko.
func cycle_weapon(step: int) -> void:
	var kinds := weapons.keys()
	var i := maxi(kinds.find(weapon), 0)
	select_weapon(kinds[posmod(i + step, kinds.size())])


## Wybrana broń albo null, gdy postać nie ma żadnej.
func current_weapon() -> WeaponCombat:
	return weapons.get(weapon)


## Podstawowy atak w stronę punktu na ziemi: cięcie (combo) albo strzał.
func attack_at(point) -> bool:
	if not alive:
		return true
	var w := current_weapon()
	if w == null:
		return false
	_has_target = false
	# broń wraca do ręki w tej samej klatce, więc strzał nie czeka na animację
	smoking.interrupt()
	w.attack(_dir_to(point))
	return true


## Umiejętność „Wir”.
func skill_at(point) -> bool:
	if not alive:
		return true
	var w := current_weapon()
	if w == null or not w.has_skill():
		return false
	smoking.interrupt()
	# Wir nie przerywa marszu: kręci się w kierunku ruchu albo w stronę kursora
	var flat := Vector3(velocity.x, 0, velocity.z)
	return w.skill(flat.normalized() if flat.length() > 0.5 else _dir_to(point))


func _dir_to(point) -> Vector3:
	if point == null:
		return Vector3(-sin(visual.rotation.y), 0, -cos(visual.rotation.y))
	var d: Vector3 = point - global_position
	d.y = 0.0
	return d.normalized()


## Obrażenia od przeciwnika (z kierunku `dir`, w którym leci cios).
func take_damage(amount: float, dir: Vector3) -> void:
	if not alive or _invuln > 0.0:
		return
	hp = maxf(hp - amount, 0.0)
	_invuln = INVULN_TIME
	smoking.interrupt()
	dir.y = 0.0
	_knock = dir.normalized() * 6.0
	health_changed.emit(hp, MAX_HP, true)
	if hp <= 0.0:
		_die()


func _die() -> void:
	alive = false
	_dead_t = 0.0
	smoking.interrupt()
	_has_target = false
	died.emit()


## Włącza albo wyłącza postać w świecie (w menu głównym gracza nie ma na ulicy).
func set_active(on: bool) -> void:
	visible = on
	rim.visible = on
	if not on:
		for w: WeaponCombat in all_weapons.values():
			w.reset()
	process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
	# samochody ustępują pieszym z grupy "walkers"
	if on:
		add_to_group("walkers")
	else:
		remove_from_group("walkers")


## Stawia postać na starcie z pełnym życiem i staminą (początek rozgrywki).
func respawn() -> void:
	alive = true
	_death_reported = false
	smoking.reset()
	hp = MAX_HP
	stamina = MAX_STAMINA
	exhausted = false
	stamina_changed.emit(stamina, MAX_STAMINA, false)
	global_position = spawn_point
	velocity = Vector3.ZERO
	_knock = Vector3.ZERO
	_invuln = 1.5
	var body := Figure.rig(visual).body
	body.rotation = Vector3.ZERO
	body.position = Vector3.ZERO
	health_changed.emit(hp, MAX_HP, false)
	respawned.emit()


## Upadek: postać przewraca się na plecy, parasol wypada z ręki.
func _dead_process(delta: float) -> void:
	_dead_t += delta
	var body := Figure.rig(visual).body
	var k := clampf(_dead_t / 0.5, 0.0, 1.0)
	k = 1.0 - pow(1.0 - k, 3.0)
	body.rotation.x = lerpf(0.0, 1.45, k)
	body.position.y = lerpf(0.0, 0.25, k)
	_knock *= exp(-6.0 * delta)
	velocity = Vector3(_knock.x, -0.5, _knock.z)
	move_and_slide()
	if _dead_t > DEATH_TIME and not _death_reported:
		_death_reported = true
		death_finished.emit()


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	class_id = clampi(int(cfg.get_value("avatar", "class", class_id)), 0, Classes.LIST.size() - 1)
	weapon = clampi(int(cfg.get_value("avatar", "weapon", weapon)), 0, Figure.Weapon.size() - 1)


func _save_settings() -> void:
	if not save_enabled:
		return
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	# dawny wybór koloru parasola zastąpiła klasa postaci
	if cfg.has_section_key("avatar", "umbrella"):
		cfg.erase_section_key("avatar", "umbrella")
	cfg.set_value("avatar", "class", class_id)
	cfg.set_value("avatar", "weapon", weapon)
	cfg.save(SETTINGS_PATH)


## Bieg zużywa staminę; po wyczerpaniu trzeba odpocząć, zanim znów da się biec.
func _update_stamina(running: bool, delta: float) -> void:
	var before := stamina
	var was_exhausted := exhausted
	if running:
		_stamina_rest = 0.0
		stamina = maxf(stamina - STAMINA_DRAIN * delta, 0.0)
		if stamina <= 0.0:
			exhausted = true
	else:
		_stamina_rest += delta
		if _stamina_rest >= STAMINA_REGEN_DELAY:
			stamina = minf(stamina + STAMINA_REGEN * delta, MAX_STAMINA)
		if exhausted and stamina >= STAMINA_RECOVER:
			exhausted = false
	if stamina != before or exhausted != was_exhausted:
		stamina_changed.emit(stamina, MAX_STAMINA, exhausted)


func _physics_process(delta: float) -> void:
	if not alive:
		_dead_process(delta)
		return
	if controls_enabled:
		_invuln = maxf(_invuln - delta, 0.0)
	_knock *= exp(-10.0 * delta)
	var input_dir := Vector2.ZERO
	if controls_enabled:
		input_dir = Input.get_vector("move_left", "move_right", "move_up", "move_down")
	var dir := Vector3.ZERO

	if input_dir.length() > 0.1 and camera:
		_has_target = false
		var cam := camera
		var fwd := -cam.global_transform.basis.z
		fwd.y = 0.0
		fwd = fwd.normalized()
		var right := cam.global_transform.basis.x
		right.y = 0.0
		right = right.normalized()
		dir = (right * input_dir.x - fwd * input_dir.y).normalized()
	elif _has_target and controls_enabled:
		if agent.is_navigation_finished():
			_has_target = false
		else:
			var to_next := agent.get_next_path_position() - global_position
			to_next.y = 0.0
			if to_next.length() > 0.05:
				dir = to_next.normalized()

	# cios z miejsca blokuje ruch; Wir (mobile) pozwala dalej iść i biec
	var attacking := false
	var lunge := Vector3.ZERO
	for w: WeaponCombat in weapons.values():
		attacking = attacking or w.blocks_movement()
		lunge += w.lunge_velocity()
	# biegnie tylko wtedy, gdy faktycznie się porusza i ma na to siłę
	var running := Input.is_action_pressed("run") and dir != Vector3.ZERO and not attacking and not exhausted
	# na pauzie stamina stoi (nie odnawia się w czasie palenia)
	if controls_enabled:
		_update_stamina(running, delta)
	var speed := walk_speed * (run_multiplier if running else 1.0)
	var target_vel := dir * speed
	if attacking:
		# w trakcie ciosu postać nie idzie, tylko robi krótki wypad do przodu
		_has_target = false
		velocity.x = lunge.x
		velocity.z = lunge.z
	else:
		velocity.x = lerpf(velocity.x, target_vel.x, 1.0 - exp(-14.0 * delta))
		velocity.z = lerpf(velocity.z, target_vel.z, 1.0 - exp(-14.0 * delta))
	velocity.x += _knock.x * delta * 10.0
	velocity.z += _knock.z * delta * 10.0
	if is_on_floor():
		velocity.y = -0.5
	else:
		velocity.y -= 20.0 * delta
	move_and_slide()

	var flat := Vector2(velocity.x, velocity.z)
	if dir != Vector3.ZERO and not attacking:
		for w: WeaponCombat in weapons.values():
			w.on_owner_moved()
	# cios albo celowanie same ustawiają zwrot postaci
	var facing_held := false
	for w: WeaponCombat in weapons.values():
		facing_held = facing_held or w.holds_facing()
	if flat.length() > 0.3 and not facing_held:
		var yaw := atan2(-flat.x, -flat.y)
		visual.rotation.y = lerp_angle(visual.rotation.y, yaw, 1.0 - exp(-12.0 * delta))
	if camera:
		var to_cam := camera.global_position - global_position
		to_cam.y = 0.0
		rim.global_position = global_position + to_cam.normalized() * 1.3 + Vector3(0, 1.5, 0)
	var anim_speed := 0.0 if attacking else flat.length()
	var run_speed := walk_speed * run_multiplier
	_phase = Figure.animate(visual, _phase, anim_speed, delta, walk_speed, run_speed)
	var gait := Vector2(clampf(anim_speed / walk_speed, 0.0, 1.0),
		clampf((anim_speed - walk_speed) / (run_speed - walk_speed), 0.0, 1.0))
	var busy := false
	for w: WeaponCombat in weapons.values():
		w.gait = gait
		w.update(delta)
		busy = busy or w.holds_facing() or w.blocks_movement()
	smoking.update(delta, busy)
	var step := Figure.step_index(_phase)
	if step != _step:
		_step = step
		if is_on_floor():
			footsteps.play(running and flat.length() > walk_speed * 1.2)
