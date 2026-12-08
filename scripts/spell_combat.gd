## Wspólna część czarów Zaklinacza: lewa ręka wyrzuca do przodu kulę w stronę kursora,
## kula leci nad ulicą na wysokości piersi, rozbija się o ściany i auta, a co z nią robią
## Cienie (wybuch, przenikanie, pioruny) ustalają podklasy. Kula w dłoni gaśnie po rzucie
## i odrasta razem z odnowieniem. Kule żyją własnym zegarem fizyki, więc dolatują
## także wtedy, gdy gracz już upada.
extends "res://scripts/weapon_combat.gd"

const Enemy = preload("res://scripts/enemy.gd")
const Layers = preload("res://scripts/layers.gd")
const Synth = preload("res://scripts/synth.gd")

## jak długo po rzucie postać stoi w miejscu
const PLANT_TIME := 0.18
## jak długo trzyma rękę wyciągniętą (ruch przerywa wcześniej)
const AIM_HOLD := 0.5
## wysokość lotu kuli nad ziemią
const FLIGHT_HEIGHT := 1.2
## promień bryły Cienia przy sprawdzaniu trafień
const ENEMY_RADIUS := 0.35

## parametry, które podklasy ustawiają w _init
var cast_delay := 0.5
var speed := 14.0
var lifetime := 2.0
var hit_radius := 0.3
var orb_size := 0.25
var core_color := Color.WHITE
var glow_color := Color.WHITE

var active: bool:
	get:
		return _since_cast < PLANT_TIME
var aiming: bool:
	get:
		return _since_cast < AIM_HOLD

## lecące kule: {node, dir, age, hit (trafione Cienie), tick}
var _orbs: Array[Dictionary] = []
var _since_cast := 99.0
var _cooldown := 0.0
var _yaw := 0.0
var _weight := 0.0
var _push := 0.0
var _pending := false
var _glow_tex: GradientTexture2D
var _spark_mat: StandardMaterial3D
var _audio: AudioStreamPlayer
var _cast_sounds: Array[AudioStreamWAV] = []


func _ready() -> void:
	_glow_tex = GradientTexture2D.new()
	_glow_tex.fill = GradientTexture2D.FILL_RADIAL
	_glow_tex.fill_from = Vector2(0.5, 0.5)
	_glow_tex.fill_to = Vector2(1.0, 0.5)
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.add_point(0.3, Color(1, 1, 1, 0.55))
	g.set_color(g.get_point_count() - 1, Color(1, 1, 1, 0))
	_glow_tex.gradient = g

	_spark_mat = StandardMaterial3D.new()
	_spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_spark_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_spark_mat.vertex_color_use_as_albedo = true
	_spark_mat.disable_fog = true

	_audio = AudioStreamPlayer.new()
	_audio.max_polyphony = 4
	_audio.volume_db = -7.0
	add_child(_audio)


func attack(dir: Vector3) -> void:
	if _cooldown > 0.0:
		return
	_cooldown = cast_delay
	dir.y = 0.0
	_yaw = atan2(-dir.x, -dir.z) if dir.length() > 0.01 else figure.rotation.y
	figure.rotation.y = _yaw
	_since_cast = 0.0
	# kula wylatuje dopiero po nałożeniu pozy, z dłoni wyciągniętej ręki
	_pending = true


func uses_cursor_aim() -> bool:
	return true


func blocks_movement() -> bool:
	return active


func holds_facing() -> bool:
	return aiming


func on_owner_moved() -> void:
	if not active:
		_since_cast = maxf(_since_cast, AIM_HOLD)


## Pauza: ręka opada, a rzut, który jeszcze nie wyleciał, przepada.
func cancel_attack() -> void:
	_pending = false
	_since_cast = maxf(_since_cast, AIM_HOLD)


func cooldown_ratio() -> float:
	return _cooldown / cast_delay


func reset() -> void:
	for o in _orbs:
		(o.node as Node3D).queue_free()
	_orbs.clear()
	_cooldown = 0.0
	_since_cast = 99.0
	_pending = false


func update(delta: float) -> void:
	if not paused:
		_cooldown = maxf(_cooldown - delta, 0.0)
	_since_cast += delta
	_push *= exp(-14.0 * delta)
	if aiming:
		figure.rotation.y = _yaw
	_weight = move_toward(_weight, 1.0 if aiming else 0.0, delta / (0.04 if aiming else 0.2))
	if _weight > 0.0:
		_apply_pose()
	if _pending:
		_pending = false
		_push = 1.0
		_apply_pose()
		_launch()
	# kula w dłoni odrasta razem z odnowieniem
	var held := rig.weapon()
	if held:
		var k := 1.0 - cooldown_ratio()
		held.scale = Vector3.ONE * maxf(k * k, 0.01)


## Ręka wyciągnięta na wprost, dłonią do celu; rzut pcha ją lekko do przodu i w górę.
func _apply_pose() -> void:
	var w := _weight
	var p := _push
	var chest_y := -0.4 + p * 0.1
	rig.chest.rotation.y = lerpf(rig.chest.rotation.y, chest_y, w)
	var aim := Vector3(PI / 2.0 + p * 0.25, -chest_y - 0.06, 0.0)
	rig.arm_l.rotation = rig.arm_l.rotation.lerp(aim, w)
	rig.elbow_l.rotation.x = lerpf(rig.elbow_l.rotation.x, 0.12 - p * 0.12, w)
	rig.body.rotation.x = lerpf(rig.body.rotation.x, -0.04 - p * 0.05, w)
	if active:
		rig.leg_l.rotation.x = lerpf(rig.leg_l.rotation.x, 0.3, w)
		rig.leg_r.rotation.x = lerpf(rig.leg_r.rotation.x, -0.25, w)


func _launch() -> void:
	var dir := Vector3(-sin(_yaw), 0, -cos(_yaw))
	var start := rig.hand_l.global_position + dir * 0.3
	start.y = figure.global_position.y + FLIGHT_HEIGHT
	# kula startuje ze środka postaci, jeśli dłoń jest już za ścianą
	var space := figure.get_world_3d().direct_space_state
	var center := Vector3(figure.global_position.x, start.y, figure.global_position.z)
	var q := PhysicsRayQueryParameters3D.create(center, start, Layers.WORLD)
	if space.intersect_ray(q):
		start = center
	var node := Node3D.new()
	node.top_level = true
	add_child(node)
	node.global_position = start
	_build_orb(node)
	var orb := {"node": node, "dir": dir, "age": 0.0, "hit": [], "tick": 0.0}
	_orbs.append(orb)
	_on_launch(orb)
	if _cast_sounds.size() > 0:
		_play(_cast_sounds[randi() % _cast_sounds.size()], randf_range(0.94, 1.06))
	impact.emit(0.15)


func _physics_process(delta: float) -> void:
	# na pauzie kule wiszą w powietrzu razem z zatrzymanymi Cieniami
	if _orbs.is_empty() or paused:
		return
	var space := figure.get_world_3d().direct_space_state
	var enemies := figure.get_tree().get_nodes_in_group("enemies")
	for i in range(_orbs.size() - 1, -1, -1):
		var o := _orbs[i]
		var node: Node3D = o.node
		var from := node.global_position
		var to: Vector3 = from + o.dir * speed * delta
		o.age += delta
		var done := false
		var q := PhysicsRayQueryParameters3D.create(from, to, Layers.WORLD)
		var wall := space.intersect_ray(q)
		if wall:
			to = wall.position - o.dir * 0.05
			done = true
		for e: Enemy in enemies:
			if done or not e.is_alive() or e in o.hit:
				continue
			var c := e.global_position + Vector3(0, FLIGHT_HEIGHT, 0)
			var p := Geometry3D.get_closest_point_to_segment(c, from, to)
			if Vector2(p.x - c.x, p.z - c.z).length() < hit_radius + ENEMY_RADIUS:
				o.hit.append(e)
				if _on_enemy(o, e, p):
					to = p
					done = true
		node.global_position = to
		if not done:
			_on_tick(o, delta)
		if done or o.age >= lifetime:
			_on_end(o, to)
			node.queue_free()
			_orbs.remove_at(i)


## Kula: jasny rdzeń, poświata zwrócona do kamery, światło i smuga drobin zostająca w powietrzu.
func _build_orb(node: Node3D) -> void:
	var core := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = orb_size * 0.5
	sm.height = orb_size
	sm.radial_segments = 10
	sm.rings = 5
	core.mesh = sm
	core.material_override = Figure.glow_mat(core_color, 4.0)
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(core)

	var halo := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2.ONE * orb_size * 3.2
	halo.mesh = qm
	halo.material_override = _additive(glow_color, _glow_tex)
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	halo.name = "Halo"
	node.add_child(halo)

	var light := OmniLight3D.new()
	light.light_color = glow_color
	light.light_energy = 3.0
	light.omni_range = 5.0
	light.light_volumetric_fog_energy = 2.5
	light.name = "Light"
	node.add_child(light)

	var trail := CPUParticles3D.new()
	trail.local_coords = false
	trail.amount = 40
	trail.lifetime = 0.35
	trail.direction = Vector3.UP
	trail.spread = 180.0
	trail.initial_velocity_min = 0.2
	trail.initial_velocity_max = 0.8
	trail.gravity = Vector3(0, 0.6, 0)
	trail.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	trail.emission_sphere_radius = orb_size * 0.4
	trail.scale_amount_min = 0.6
	trail.scale_amount_max = 1.3
	var grad := Gradient.new()
	grad.set_color(0, core_color)
	grad.set_color(1, Color(glow_color, 0.0))
	trail.color_ramp = grad
	var tq := QuadMesh.new()
	tq.size = Vector2(0.08, 0.08)
	tq.material = _spark_mat
	trail.mesh = tq
	trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(trail)


## Przezroczysty materiał dodawany do obrazu (poświaty, błyski), zawsze przodem do kamery.
func _additive(color: Color, tex: Texture2D = null) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.albedo_color = color
	m.albedo_texture = tex
	m.disable_fog = true
	return m


## Jednorazowy rozprysk drobin w świecie (wybuch, iskry); sam się sprząta.
func _burst(pos: Vector3, amount: int, c0: Color, c1: Color, vel_min: float, vel_max: float,
		life := 0.5, gravity := Vector3(0, -6, 0), size := 0.08) -> void:
	var p := CPUParticles3D.new()
	# bez tego cząsteczki wystrzeliłyby od razu po dodaniu, w punkcie (0,0,0)
	p.emitting = false
	p.top_level = true
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = amount
	p.lifetime = life
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = vel_min
	p.initial_velocity_max = vel_max
	p.gravity = gravity
	p.damping_min = 1.0
	p.damping_max = 3.0
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.4
	var grad := Gradient.new()
	grad.set_color(0, c0)
	grad.set_color(1, c1)
	p.color_ramp = grad
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	q.material = _spark_mat
	p.mesh = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	p.global_position = pos
	p.emitting = true
	get_tree().create_timer(life + 0.5).timeout.connect(p.queue_free)


## Rozbłysk: poświata rosnąca i gasnąca razem ze światłem.
func _flash(pos: Vector3, color: Color, size: float, energy: float, light_range: float, time: float) -> void:
	var mi := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2.ONE * size
	mi.mesh = qm
	var m := _additive(color, _glow_tex)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.top_level = true
	add_child(mi)
	mi.global_position = pos
	mi.scale = Vector3.ONE * 0.4
	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = energy
	light.omni_range = light_range
	light.light_volumetric_fog_energy = 3.0
	mi.add_child(light)
	var tw := mi.create_tween()
	tw.set_parallel(true)
	tw.tween_property(mi, "scale", Vector3.ONE, time * 0.4).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(m, "albedo_color:a", 0.0, time).set_ease(Tween.EASE_IN)
	tw.tween_property(light, "light_energy", 0.0, time).set_ease(Tween.EASE_OUT)
	tw.chain().tween_callback(mi.queue_free)


func _play(stream: AudioStreamWAV, pitch := 1.0) -> void:
	_audio.stream = stream
	_audio.pitch_scale = pitch
	_audio.play()


# --- dla podklas


## Kula właśnie wyleciała z dłoni.
func _on_launch(_orb: Dictionary) -> void:
	pass


## Kula dotknęła Cienia w punkcie `at`; true = kula na tym kończy lot.
func _on_enemy(_orb: Dictionary, _e: Enemy, _at: Vector3) -> bool:
	return true


## Co klatkę lotu (np. pioruny kuli burzy).
func _on_tick(_orb: Dictionary, _delta: float) -> void:
	pass


## Koniec lotu: trafienie, ściana albo wyczerpany zasięg.
func _on_end(_orb: Dictionary, _at: Vector3) -> void:
	pass
