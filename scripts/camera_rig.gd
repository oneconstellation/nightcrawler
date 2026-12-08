## Kamera izometryczna podążająca za graczem, pod stałym kątem (bez obracania).
## Zoom jest dynamiczny: jeden poziom do przemieszczania się i płynne przybliżenie, gdy Cienie
## są już przy graczu. Im więcej ich walczy naraz, tym słabsze przybliżenie.
## W przerwie między falami, gdy postać pali, kamera podjeżdża blisko (`close_up`).
## Kamera reaguje tylko na Cienie w zasięgu walki (i tak widoczne na ekranie), więc nie
## zdradza tych, które dopiero nadchodzą z daleka.
extends Node3D

const Enemy = preload("res://scripts/enemy.gd")

signal attack_clicked(position)
## punkt celowania, gdy atak nie przyszedł z myszy (pad, klawisz): main.gd podaje gamepad.aim_point
var aim_point := Callable()

const PITCH := deg_to_rad(-50.0)

var target: Node3D
var view: CanvasLayer  # pixel_view.gd
var camera: Camera3D
## odległość kamery przy przemieszczaniu się; dalej kamera nigdy nie odjeżdża
const TRAVEL_DIST := 46.0
## najbliższe ujęcie: walka z jednym Cieniem
const COMBAT_NEAR := 32.0
## Cień liczy się do walki w pełni poniżej FIGHT_IN, wcale powyżej FIGHT_OUT, a pomiędzy
## częściowo, żeby kamera nie skakała, gdy przekracza granicę
const FIGHT_IN := 6.0
const FIGHT_OUT := 11.0
## każdy kolejny walczący Cień odsuwa kamerę o tyle metrów
const PER_ENEMY := 4.0
## po walce kamera jeszcze chwilę czeka, zanim wróci do poziomu podróżnego
const CALM_DELAY := 1.6
## tempo zmiany zoomu (1/s): powolne, żeby przejścia były płynne
const ZOOM_RATE := 1.6
## zbliżenie na postać w przerwie między falami (papieros)
const CLOSE_UP_DIST := 11.0
## powrót ze zbliżenia jest szybszy, bo zwykle wtedy zaczyna się walka
const CLOSE_UP_OUT_RATE := 3.0

var distance := TRAVEL_DIST
var distance_target := TRAVEL_DIST
var yaw_target := deg_to_rad(45.0)
## false = stała odległość (zrzuty testowe z --dist)
var dynamic_zoom := true
## true = zbliżenie na postać (main.gd włącza je na czas palenia)
var close_up := false
var _shake := 0.0
var _calm := CALM_DELAY


func _ready() -> void:
	camera = view.camera
	camera.fov = 28.0
	camera.near = 1.0
	camera.far = 400.0
	rotation.y = yaw_target
	_update_camera()


func snap() -> void:
	if target:
		global_position = target.global_position


func _update_camera() -> void:
	var cam_basis := Basis(Vector3.UP, rotation.y) * Basis(Vector3.RIGHT, PITCH)
	var focus := global_position
	# rozmiar piksela renderu w świecie, w płaszczyźnie ogniska (tam stoi gracz)
	var px := 2.0 * distance * tan(deg_to_rad(camera.fov) * 0.5) / float(view.render_height())
	# przyciągamy ognisko do siatki pikseli wzdłuż osi ekranu kamery
	var r := focus.dot(cam_basis.x) / px
	var u := focus.dot(cam_basis.y) / px
	var fr := r - roundf(r)
	var fu := u - roundf(u)
	var snapped_focus := focus - cam_basis.x * (fr * px) - cam_basis.y * (fu * px)
	var shake := Vector3.ZERO
	if _shake > 0.0:
		# wstrząs o całe piksele, żeby nie psuć siatki
		shake = (cam_basis.x * roundf(randf_range(-2.0, 2.0)) + cam_basis.y * roundf(randf_range(-2.0, 2.0))) * px * _shake
	camera.global_transform = Transform3D(cam_basis, snapped_focus + cam_basis.z * distance + shake)
	# brakujący ułamek piksela oddajemy przesunięciem gotowego obrazu
	view.set_subpixel(Vector2(-fr, fu))


## Krótki wstrząs kamery (np. przy ciosie kończącym combo).
func shake(strength: float) -> void:
	_shake = maxf(_shake, strength)


func _process(delta: float) -> void:
	_shake = maxf(_shake - delta * 6.0, 0.0)
	if target:
		global_position = global_position.lerp(target.global_position, 1.0 - exp(-6.0 * delta))
	rotation.y = yaw_target
	if dynamic_zoom:
		_update_zoom_target(delta)
	var rate := ZOOM_RATE
	if not close_up and distance < COMBAT_NEAR and distance < distance_target:
		rate = CLOSE_UP_OUT_RATE
	distance = lerpf(distance, distance_target, 1.0 - exp(-rate * delta))
	_update_camera()


## Wybiera docelową odległość kamery na podstawie Cieni walczących tuż przy graczu.
func _update_zoom_target(delta: float) -> void:
	if target == null:
		return
	if close_up:
		distance_target = CLOSE_UP_DIST
		_calm = CALM_DELAY
		return
	var closest := 0.0  # waga najbliższego walczącego (0..1)
	var total := 0.0    # suma wag, czyli "ilu ich walczy"
	for e: Enemy in get_tree().get_nodes_in_group("enemies"):
		# liczą się tylko Cienie w pościgu i ataku
		if e.state == Enemy.State.WANDER or e.state == Enemy.State.DEAD:
			continue
		var d: float = e.global_position.distance_to(target.global_position)
		var w := 1.0 - smoothstep(FIGHT_IN, FIGHT_OUT, d)
		closest = maxf(closest, w)
		total += w
	if closest <= 0.0:
		_calm += delta
		if _calm >= CALM_DELAY:
			distance_target = TRAVEL_DIST
		return
	_calm = 0.0
	var combat := minf(COMBAT_NEAR + PER_ENEMY * maxf(total - 1.0, 0.0), TRAVEL_DIST)
	distance_target = lerpf(TRAVEL_DIST, combat, closest)


func mouse_to_ground(screen_pos: Vector2):
	var p: Vector2 = view.to_render(screen_pos)
	var origin := camera.project_ray_origin(p)
	var dir := camera.project_ray_normal(p)
	return Plane(Vector3.UP, 0.0).intersects_ray(origin, dir)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("attack"):
		if event is InputEventMouseButton:
			attack_clicked.emit(mouse_to_ground(event.position))
		elif aim_point.is_valid():
			attack_clicked.emit(aim_point.call())
		else:
			attack_clicked.emit(mouse_to_ground(get_viewport().get_mouse_position()))
