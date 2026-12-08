## Strzał z pistoletu (lewa ręka): błyskawiczne uniesienie broni w stronę kursora,
## odrzut wybijający rękę w górę, chwila celowania i opuszczenie.
## Efekty: błysk z lufy ze światłem (oświetla deszcz), smuga pocisku, iskry w miejscu
## trafienia, wylatująca łuska, huk z echem odbitym od kamienic.
extends "res://scripts/weapon_combat.gd"

const Enemy = preload("res://scripts/enemy.gd")
const Layers = preload("res://scripts/layers.gd")
const Synth = preload("res://scripts/synth.gd")

## obrażenia strzału losowane z zakresu: Cień (70 HP) pada po 2–3 trafieniach
const DAMAGE_MIN := 30.0
const DAMAGE_MAX := 40.0
const KNOCKBACK := 3.0

## przerwa między strzałami
const FIRE_DELAY := 0.2
## jak długo po strzale postać stoi w miejscu
const PLANT_TIME := 0.16
## jak długo trzyma broń w pozycji celowania (ruch przerywa wcześniej)
const AIM_HOLD := 0.65
const RANGE := 45.0
const MUZZLE := Vector3(0, 0.04, -0.27)
## bazowy obrót pistoletu w dłoni (figure.gd)
const WEAPON_REST_X := -0.95
const TRACER_LIFE := 0.07

## parametry, które podklasy (strzelba) nadpisują w _init
var fire_delay := FIRE_DELAY
var max_range := RANGE
var muzzle_offset := MUZZLE
var weapon_rest_x := WEAPON_REST_X
## mnożnik odrzutu w pozie (strzelba kopie mocniej)
var recoil_scale := 1.0
var volume_db := -5.0
var shake := 0.35

var active: bool:
	get:
		return _since_shot < PLANT_TIME
var aiming: bool:
	get:
		return _since_shot < AIM_HOLD

var _since_shot := 99.0
var _cooldown := 0.0
var _yaw := 0.0
var _recoil := 0.0
var _weight := 0.0
var _pending := false
var _clock := 0.0

var _flash: MeshInstance3D
var _flash_mat: StandardMaterial3D
var _flash_light: OmniLight3D
var _flash_time := 99.0
var _tracer_mesh: ImmediateMesh
var _tracers: Array[Dictionary] = []  # {from, to, born}
var _casings: Array[Dictionary] = []  # {mesh, velocity, age, spin}
var _casing_mesh: BoxMesh
var _casing_mat: StandardMaterial3D
var _spark_mat: StandardMaterial3D
var _spark_nodes: Array[Dictionary] = []  # {node, age}
var _audio: AudioStreamPlayer
var _shots: Array[AudioStreamWAV] = []


func _ready() -> void:
	_flash = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.45, 0.45)
	_flash.mesh = q
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	fm.albedo_color = Color(1.0, 0.85, 0.5)
	var tex := GradientTexture2D.new()
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.add_point(0.35, Color(1, 0.8, 0.4, 0.9))
	g.set_color(g.get_point_count() - 1, Color(1, 0.5, 0.1, 0))
	tex.gradient = g
	fm.albedo_texture = tex
	fm.disable_fog = true
	_flash.material_override = fm
	_flash_mat = fm
	_flash.top_level = true
	_flash.visible = false
	_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_flash)

	_flash_light = OmniLight3D.new()
	_flash_light.top_level = true
	_flash_light.light_color = Color(1.0, 0.75, 0.4)
	_flash_light.light_energy = 6.0
	_flash_light.omni_range = 8.0
	_flash_light.light_volumetric_fog_energy = 3.0
	_flash_light.visible = false
	add_child(_flash_light)

	_tracer_mesh = ImmediateMesh.new()
	var tr := MeshInstance3D.new()
	tr.mesh = _tracer_mesh
	tr.top_level = true
	tr.extra_cull_margin = 16384.0
	tr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var tm := StandardMaterial3D.new()
	tm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	tm.cull_mode = BaseMaterial3D.CULL_DISABLED
	tm.vertex_color_use_as_albedo = true
	tm.disable_fog = true
	tr.material_override = tm
	add_child(tr)

	_casing_mesh = BoxMesh.new()
	_casing_mesh.size = Vector3(0.035, 0.035, 0.07)
	_casing_mat = StandardMaterial3D.new()
	_casing_mat.albedo_color = Color(0.85, 0.65, 0.25)
	_casing_mat.metallic = 0.6
	_casing_mat.roughness = 0.3
	_casing_mat.emission_enabled = true
	_casing_mat.emission = Color(0.5, 0.35, 0.1)

	_spark_mat = StandardMaterial3D.new()
	_spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_spark_mat.albedo_color = Color(1.0, 0.8, 0.45)
	_spark_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_spark_mat.vertex_color_use_as_albedo = true

	var rng := RandomNumberGenerator.new()
	rng.seed = 9001
	for i in 3:
		_shots.append(_make_shot(rng))
	_audio = AudioStreamPlayer.new()
	_audio.max_polyphony = 4
	_audio.volume_db = volume_db
	add_child(_audio)


## Strzał w poziomie w podanym kierunku; nic nie robi, jeśli broń jeszcze się nie przeładowała.
func attack(dir: Vector3) -> void:
	if _cooldown > 0.0:
		return
	_cooldown = fire_delay
	dir.y = 0.0
	if dir.length() > 0.01:
		_yaw = atan2(-dir.x, -dir.z)
	else:
		_yaw = figure.rotation.y
	figure.rotation.y = _yaw
	_since_shot = 0.0
	# efekty dopiero po nałożeniu pozy, żeby wyszły z lufy uniesionej broni
	_pending = true


func uses_cursor_aim() -> bool:
	return true


func blocks_movement() -> bool:
	return active


func holds_facing() -> bool:
	return aiming


func on_owner_moved() -> void:
	cancel_aim()


## Ile zostało z przerwy między strzałami: 1 tuż po strzale, 0 gdy można strzelać.
func cooldown_ratio() -> float:
	return _cooldown / fire_delay


## Pauza: broń opada od razu. Strzał kliknięty jeszcze przed pauzą wychodzi normalnie.
func cancel_attack() -> void:
	_since_shot = maxf(_since_shot, AIM_HOLD)


## Ruch gracza kończy celowanie (broń opada).
func cancel_aim() -> void:
	if not active:
		_since_shot = maxf(_since_shot, AIM_HOLD)


func update(delta: float) -> void:
	# efekty strzału (smuga, błysk, łuski, iskry) na pauzie wiszą w powietrzu
	var fx := fx_delta(delta)
	_clock += fx
	if not paused:
		_cooldown = maxf(_cooldown - delta, 0.0)
	_since_shot += delta
	_recoil *= exp(-16.0 * delta)
	if aiming:
		figure.rotation.y = _yaw

	# uniesienie broni prawie natychmiast, opuszczanie wolniej
	var target_w := 1.0 if aiming else 0.0
	_weight = move_toward(_weight, target_w, delta / (0.035 if aiming else 0.18))
	if _weight > 0.0:
		_apply_pose()

	if _pending:
		_pending = false
		_recoil = 1.0
		_apply_pose()
		_shoot()

	_update_effects(fx)
	_update_sparks(fx)


func _apply_pose() -> void:
	var body := rig.body
	var chest := rig.chest
	var arm := rig.arm_l
	var w := _weight
	var r := _recoil * recoil_scale
	# bokiem do celu: lewy bark do przodu, ręka wyprostowana na wprost
	var chest_y := -0.45 + r * 0.08
	chest.rotation.y = lerpf(chest.rotation.y, chest_y, w)
	var aim := Vector3(PI / 2.0 + r * 0.5, -chest_y - 0.06, 0.0)
	arm.rotation = arm.rotation.lerp(aim, w)
	rig.elbow_l.rotation.x = lerpf(rig.elbow_l.rotation.x, 0.0, w)
	# lufa w przedłużeniu ręki, odrzut zadziera ją dodatkowo
	rig.weapon_holder.rotation.x = lerpf(0.0, -PI / 2.0 - weapon_rest_x - r * 0.35, w)
	body.rotation.x = lerpf(body.rotation.x, 0.03 + r * 0.07, w)
	if active:
		rig.leg_l.rotation.x = lerpf(rig.leg_l.rotation.x, 0.25, w)
		rig.leg_r.rotation.x = lerpf(rig.leg_r.rotation.x, -0.3, w)


func _shoot() -> void:
	var weapon := rig.weapon()
	if weapon == null:
		return
	var muzzle := weapon.global_transform * muzzle_offset
	var dir := Vector3(-sin(_yaw), 0, -cos(_yaw))

	var space := figure.get_world_3d().direct_space_state
	# promień od środka postaci, nie od lufy: przeciwnik tuż obok ma lufę już w sobie,
	# a promień startujący wewnątrz bryły by go nie trafił
	var origin := Vector3(figure.global_position.x, muzzle.y, figure.global_position.z)
	var landed := false
	for d: Vector3 in _pellet_dirs(dir):
		var q := PhysicsRayQueryParameters3D.create(origin, origin + d * max_range,
			Layers.WORLD | Layers.NPC | Layers.ENEMY)
		var hit := space.intersect_ray(q)
		var end: Vector3 = hit.position if hit else muzzle + d * max_range
		_tracers.append({"from": muzzle + d * 0.25, "to": end, "born": _clock})
		if hit:
			var col: Object = hit.collider
			if col is Enemy:
				(col as Enemy).hit(randf_range(DAMAGE_MIN, DAMAGE_MAX) * _damage_scale(), d, KNOCKBACK * _damage_scale())
				_sparks(end, -d, Color(1.0, 0.2, 0.1), Color(0.3, 0.02, 0.02))
				landed = true
			else:
				_sparks(end, hit.normal)
	if landed:
		hit_landed.emit(0.4)

	_flash.global_position = muzzle + dir * 0.12
	_flash.scale = Vector3.ONE * randf_range(0.8, 1.2) * _flash_scale()
	_flash.visible = true
	_flash_light.global_position = muzzle + dir * 0.3
	_flash_light.visible = true
	_flash_time = 0.0
	_after_shot(weapon)

	_audio.stream = _shots[randi() % _shots.size()]
	_audio.pitch_scale = randf_range(0.95, 1.05)
	_audio.play()
	impact.emit(shake)


## Kierunki pocisków jednego strzału; pistolet strzela jednym prosto.
func _pellet_dirs(dir: Vector3) -> Array[Vector3]:
	return [dir]


## Mnożnik obrażeń i odrzutu jednego pocisku względem pistoletu.
func _damage_scale() -> float:
	return 1.0


func _flash_scale() -> float:
	return 1.0


## Po strzale: pistolet od razu wyrzuca łuskę.
func _after_shot(weapon: Node3D) -> void:
	_eject_casing(weapon)


func _update_effects(delta: float) -> void:
	# błysk: dwie klatki pełnej mocy i szybkie zgaśnięcie
	_flash_time += delta
	if _flash.visible:
		var k := 1.0 - _flash_time / 0.06
		if k <= 0.0:
			_flash.visible = false
			_flash_light.visible = false
		else:
			_flash_light.light_energy = 6.0 * k
			_flash_mat.albedo_color.a = k

	# smuga: dwa skrzyżowane paski, widoczne z każdej strony
	while _tracers.size() > 0 and _clock - float(_tracers[0].born) > TRACER_LIFE:
		_tracers.pop_front()
	_tracer_mesh.clear_surfaces()
	if _tracers.size() > 0:
		_tracer_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		for t in _tracers:
			var a: Vector3 = t.from
			var b: Vector3 = t.to
			var life := 1.0 - (_clock - float(t.born)) / TRACER_LIFE
			var d := (b - a).normalized()
			var side := d.cross(Vector3.UP).normalized() * 0.025
			var up := Vector3(0, 0.025, 0)
			# ogon smugi blednie od strony lufy, gdy pocisk już doleciał
			var ca := Color(1.0, 0.9, 0.6, life * life * 0.5)
			var cb := Color(1.0, 0.95, 0.8, life)
			for off in [side, up]:
				_tracer_mesh.surface_set_color(ca)
				_tracer_mesh.surface_add_vertex(a - off)
				_tracer_mesh.surface_set_color(cb)
				_tracer_mesh.surface_add_vertex(b - off)
				_tracer_mesh.surface_add_vertex(b + off)
				_tracer_mesh.surface_set_color(ca)
				_tracer_mesh.surface_add_vertex(a - off)
				_tracer_mesh.surface_set_color(cb)
				_tracer_mesh.surface_add_vertex(b + off)
				_tracer_mesh.surface_set_color(ca)
				_tracer_mesh.surface_add_vertex(a + off)
		_tracer_mesh.surface_end()

	# łuski: prosty rzut z odbiciem od ziemi
	for i in range(_casings.size() - 1, -1, -1):
		var c := _casings[i]
		var mi: MeshInstance3D = c.mesh
		var v: Vector3 = c.velocity
		c.age += delta
		v.y -= 14.0 * delta
		mi.global_position += v * delta
		mi.rotate_object_local(Vector3.RIGHT, c.spin * delta)
		if mi.global_position.y < 0.03 and v.y < 0.0:
			mi.global_position.y = 0.03
			v = Vector3(v.x * 0.5, -v.y * 0.35, v.z * 0.5)
			c.spin *= 0.5
		c.velocity = v
		if c.age > 1.4:
			mi.queue_free()
			_casings.remove_at(i)


## local_pos: miejsce wylotu w układzie broni; velocity: prędkość w układzie broni
## (zero = domyślnie w bok i w górę, od strony zamka pistoletu).
func _eject_casing(weapon: Node3D, mesh: Mesh = null, material: Material = null,
		local_pos := Vector3(0, 0.09, -0.08), velocity := Vector3.ZERO) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh if mesh else _casing_mesh
	mi.material_override = material if material else _casing_mat
	mi.top_level = true
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var xf := weapon.global_transform
	mi.global_transform = Transform3D(xf.basis, xf * local_pos)
	# wylatuje w bok i w górę, od strony zamka
	var out := (-xf.basis.x).normalized() * randf_range(1.6, 2.4) + Vector3(0, randf_range(2.2, 3.0), 0)
	if velocity != Vector3.ZERO:
		out = xf.basis.orthonormalized() * velocity
	_casings.append({"mesh": mi, "velocity": out, "age": 0.0, "spin": randf_range(15.0, 25.0)})


func _sparks(pos: Vector3, normal: Vector3, c0 := Color(1.0, 0.95, 0.7), c1 := Color(1.0, 0.4, 0.1)) -> void:
	var p := CPUParticles3D.new()
	# bez tego cząsteczki wystrzeliłyby od razu po dodaniu, w punkcie (0,0,0)
	p.emitting = false
	p.top_level = true
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = 12
	p.lifetime = 0.35
	p.direction = normal
	p.spread = 55.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 5.5
	p.gravity = Vector3(0, -12, 0)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.2
	var grad := Gradient.new()
	grad.set_color(0, c0)
	grad.set_color(1, c1)
	p.color_ramp = grad
	var q := QuadMesh.new()
	q.size = Vector2(0.06, 0.06)
	q.material = _spark_mat
	p.mesh = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	p.global_position = pos + normal * 0.05
	p.emitting = true
	# sprzątane według wieku liczonego czasem efektów, żeby nie znikały w trakcie pauzy
	_spark_nodes.append({"node": p, "age": 0.0})


## Iskry na pauzie stoją (zerowa prędkość symulacji); po 0,8 s są usuwane.
func _update_sparks(fx: float) -> void:
	for i in range(_spark_nodes.size() - 1, -1, -1):
		var s := _spark_nodes[i]
		var p: CPUParticles3D = s.node
		p.speed_scale = 1.0 if fx > 0.0 else 0.0
		s.age += fx
		if s.age > 0.8:
			p.queue_free()
			_spark_nodes.remove_at(i)


## Huk: ostry trzask szumu, niskie uderzenie i dwa echa odbite od ulicy.
func _make_shot(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 0.75)
	var dry := PackedFloat32Array()
	dry.resize(n)
	var lp := 0.0
	var thump_hz := rng.randf_range(48.0, 62.0)
	for i in n:
		var t := float(i) / rate
		var noise := rng.randf() * 2.0 - 1.0
		lp += (noise - lp) * 0.25
		var crack := noise * exp(-t * 90.0) * 1.2
		var body := lp * exp(-t * 14.0) * 1.4
		var thump := sin(TAU * thump_hz * t) * exp(-t * 16.0) * 0.9
		dry[i] = crack + body + thump
	var out := PackedFloat32Array()
	out.resize(n)
	var d1 := int(rate * rng.randf_range(0.09, 0.12))
	var d2 := int(rate * rng.randf_range(0.19, 0.24))
	var echo_lp := 0.0
	for i in n:
		var e := 0.0
		if i >= d1:
			e += dry[i - d1] * 0.32
		if i >= d2:
			e += dry[i - d2] * 0.16
		# echa są stłumione
		echo_lp += (e - echo_lp) * 0.2
		out[i] = (dry[i] + echo_lp) * 0.6
	return Synth.to_wav(out, rate)
