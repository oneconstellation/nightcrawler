## Papieros na pauzie: `light_up` każe postaci schować broń pod płaszcz, wyjąć papierosa
## i odpalić go zapalniczką. Pali, dopóki gra stoi: co kilka sekund się zaciąga (żar rozbłyska),
## a moment później znad parasola unosi się kłąb dymu. `put_out` (wznowienie gry) kończy
## palenie: postać pstryka niedopałek na ziemię i wyjmuje broń.
## Atak, Wir, zmiana broni, trafienie albo śmierć przerywają wszystko od razu (`interrupt`):
## broń wraca do ręki w tej samej klatce, a zapalony papieros spada na ziemię.
## Wszystko w lewej ręce (prawa trzyma parasol); pozę nakłada `update` po animacji chodu.
extends Node

const Figure = preload("res://scripts/figure.gd")
const Synth = preload("res://scripts/synth.gd")

## przerwa między machami
const DRAG_EVERY_MIN := 2.0
const DRAG_EVERY_MAX := 3.5
## każdy mach skraca papieros o tyle (względem całej długości), najwyżej do PAPER_MIN
const PAPER_PER_DRAG := 0.06
const PAPER_MIN := 0.4

## etapy: chowanie broni, wyjęcie papierosa, odpalanie, palenie, pstryknięcie niedopałka, wyjęcie broni
enum Phase { ARMED, HOLSTER, FETCH, LIGHT, SMOKE, FLICK, DRAW }
const HOLSTER_TIME := 0.5
## ile po uspokojeniu broni postać sięga po papierosa
const LIGHT_DELAY := 0.3
const DRAW_TIME := 0.4
const FETCH_TIME := 0.5
const LIGHT_TIME := 1.7
const FLICK_TIME := 0.45
## mach: ręka do ust, chwila z żarzącym się papierosem, ręka w dół
const DRAG_TIME := 1.5
## wydech: ile po opuszczeniu ręki i jak długo leci dym
const EXHALE_DELAY := 0.35

## pozy lewej ręki: [ramię x, ramię y, ramię z, łokieć] (Euler YXZ jak w figure.gd);
## dłoń przy ustach i przy wewnętrznej kieszeni płaszcza policzone tak, żeby łokieć
## został przed tułowiem, a nie w nim
const POSE_MOUTH := [1.2, -1.0, -0.1, 2.0]
const POSE_POCKET := [0.0, -0.8, -0.1, 2.2]
## broń chowana pod połę płaszcza przy biodrze
const POSE_HIP := [-0.45, 0.0, -0.3, 0.5]
## zamach przy pstryknięciu niedopałka
const POSE_FLICK := [0.55, -0.2, -0.2, 1.1]
## papieros między palcami opuszczonej ręki: tylko mocniej ugięty łokieć
const REST_ELBOW := 0.75

## sylwetka gracza; przypisanie od razu pobiera uchwyty do jej części
var figure: Node3D:
	set(v):
		figure = v
		rig = Figure.rig(v)
var rig: Figure.Rig

var phase := Phase.ARMED
var _t := 0.0
## true od `light_up` do `put_out`: postać ma palić
var _want := false
## ile jeszcze czeka, zanim sięgnie po papierosa
var _wait := 0.0
var _drag_in := 0.0
var _drag_t := -1.0
var _exhale_in := -1.0
var _clock := 0.0
var _lit := false
## rozżarzenie papierosa: 1 w trakcie machu, stygnie do 0
var _heat := 0.0

var _cig: Node3D
var _paper: MeshInstance3D
var _ember_mat: StandardMaterial3D
var _ember_light: OmniLight3D
var _flame: MeshInstance3D
var _lighter_light: OmniLight3D
var _wisp: GPUParticles3D
var _puff: GPUParticles3D
var _butt_mesh: CylinderMesh
var _butt_mat: StandardMaterial3D
var _butts: Array[Dictionary] = []  # {node, ember_mat, velocity, age, floor}
var _audio: AudioStreamPlayer
var _click: AudioStreamWAV


func _ready() -> void:
	_build_cigarette()
	_build_lighter()
	# wydech: kłąb wylatuje spod parasola lewą stroną postaci (od strony dłoni z papierosem),
	# zwalnia za krawędzią czaszy i dopiero wtedy unosi się w górę, zamiast przenikać przez materiał
	_puff = _smoke(16, 3.0, 0.4, 0.32, 2.0)
	_puff.one_shot = true
	_puff.explosiveness = 0.6
	var pm := _puff.process_material as ParticleProcessMaterial
	pm.emission_sphere_radius = 0.06
	# kierunek w układzie postaci (-X = lewa strona), lekko w dół spod czaszy i do przodu
	pm.direction = Vector3(-1.0, -0.1, -0.15)
	pm.spread = 14.0
	pm.initial_velocity_min = 1.0
	pm.initial_velocity_max = 1.4
	pm.damping_min = 0.8
	pm.damping_max = 1.1
	# grawitacja jest w układzie świata: po wyhamowaniu dym idzie w górę
	pm.gravity = Vector3(0.0, 0.32, 0.0)
	_puff.emitting = false
	rig.body.add_child(_puff)
	# przy ustach, pod czaszą (krawędź parasola jest ok. 0,65 m na lewo od osi postaci)
	_puff.position = Vector3(-0.12, 1.66, -0.12)

	# krótkie życie, żeby smużka z żaru nie dosięgła czaszy
	_wisp = _smoke(10, 1.0, 0.09, 0.22, 2.0)
	var wm := _wisp.process_material as ParticleProcessMaterial
	wm.emission_sphere_radius = 0.005
	wm.initial_velocity_min = 0.1
	wm.initial_velocity_max = 0.2
	wm.gravity = Vector3(0.03, 0.25, 0.0)
	_wisp.emitting = false
	_cig.add_child(_wisp)
	_wisp.position = Vector3(0, 0, -0.075)

	_butt_mesh = CylinderMesh.new()
	_butt_mesh.top_radius = 0.008
	_butt_mesh.bottom_radius = 0.008
	_butt_mesh.height = 0.035
	_butt_mesh.radial_segments = 5
	_butt_mesh.rings = 1
	_butt_mat = Figure.mat(Color(0.75, 0.55, 0.3), 0.8)

	_click = _make_click()
	_audio = AudioStreamPlayer.new()
	_audio.volume_db = -14.0
	add_child(_audio)
	_set_lit(false)


## Papieros w palcach lewej dłoni (wzdłuż -Z dłoni), z żarem i małym pomarańczowym światłem.
func _build_cigarette() -> void:
	_cig = Node3D.new()
	_cig.name = "Cigarette"
	_cig.position = Vector3(0, -0.06, -0.015)
	rig.hand_l.add_child(_cig)
	_paper = MeshInstance3D.new()
	var paper := CylinderMesh.new()
	paper.top_radius = 0.009
	paper.bottom_radius = 0.009
	paper.height = 0.08
	paper.radial_segments = 5
	paper.rings = 1
	_paper.mesh = paper
	_paper.rotation.x = PI / 2.0
	_paper.position.z = -0.03
	_paper.material_override = Figure.mat(Color(0.92, 0.9, 0.85), 0.8)
	_paper.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_cig.add_child(_paper)
	var ember := MeshInstance3D.new()
	var em := BoxMesh.new()
	em.size = Vector3(0.022, 0.022, 0.022)
	ember.mesh = em
	ember.position.z = -0.072
	_ember_mat = StandardMaterial3D.new()
	_ember_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ember_mat.albedo_color = Color(1.0, 0.45, 0.1)
	_ember_mat.disable_fog = true
	ember.material_override = _ember_mat
	ember.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_cig.add_child(ember)
	_ember_light = OmniLight3D.new()
	_ember_light.light_color = Color(1.0, 0.42, 0.12)
	_ember_light.omni_range = 0.7
	_ember_light.light_specular = 0.0
	_ember_light.position.z = -0.09
	_cig.add_child(_ember_light)
	_cig.visible = false


## Płomień zapalniczki przy końcu papierosa: świeci na dłoń, rondo kapelusza i spód parasola.
func _build_lighter() -> void:
	_flame = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.06, 0.1)
	_flame.mesh = q
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	fm.disable_fog = true
	var tex := GradientTexture2D.new()
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.7)
	tex.fill_to = Vector2(0.5, 0.0)
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.95, 0.7, 1.0))
	g.add_point(0.4, Color(1.0, 0.6, 0.15, 0.9))
	g.set_color(g.get_point_count() - 1, Color(1.0, 0.3, 0.0, 0.0))
	tex.gradient = g
	fm.albedo_texture = tex
	_flame.material_override = fm
	_flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flame.top_level = true
	_flame.visible = false
	add_child(_flame)
	_lighter_light = OmniLight3D.new()
	_lighter_light.top_level = true
	_lighter_light.light_color = Color(1.0, 0.65, 0.3)
	_lighter_light.omni_range = 1.8
	_lighter_light.light_volumetric_fog_energy = 0.5
	_lighter_light.visible = false
	add_child(_lighter_light)


## Szare kłęby rosnące i blednące w locie; cząsteczki w układzie świata, więc smuga
## zostaje za idącą postacią.
func _smoke(amount: int, lifetime: float, size: float, alpha: float, grow: float) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = lifetime
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	m.direction = Vector3.UP
	m.spread = 25.0
	m.angle_min = -180.0
	m.angle_max = 180.0
	m.scale_min = 0.7
	m.scale_max = 1.2
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.5))
	curve.add_point(Vector2(1, grow))
	var ct := CurveTexture.new()
	ct.curve = curve
	m.scale_curve = ct
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 0))
	grad.set_color(1, Color(1, 1, 1, 0))
	grad.add_point(0.12, Color(1, 1, 1, 1))
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	m.color_ramp = gt
	p.process_material = m
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(0.72, 0.74, 0.78, alpha)
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	var tex := GradientTexture2D.new()
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	var g2 := Gradient.new()
	g2.set_color(0, Color(1, 1, 1, 1))
	g2.set_color(1, Color(1, 1, 1, 0))
	tex.gradient = g2
	mat.albedo_texture = tex
	q.material = mat
	p.draw_pass_1 = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


## Czy postać trzyma teraz broń w ręce (a nie papierosa).
func armed() -> bool:
	return phase == Phase.ARMED


## Chowa broń i zapala papierosa; postać pali, dopóki nie przyjdzie `put_out`.
## Najpierw czeka, aż broń się uspokoi (pistolet po strzale jeszcze chwilę celuje).
func light_up() -> void:
	if not _want:
		_want = true
		_wait = LIGHT_DELAY


## Koniec palenia z animacją: niedopałek leci na ziemię, broń wraca do ręki.
func put_out() -> void:
	_want = false


## Broń wraca do ręki od razu; zapalony papieros spada na ziemię.
func interrupt() -> void:
	_want = false
	if phase == Phase.ARMED:
		return
	if _cig.visible and _lit:
		_drop_butt(Vector3(randf_range(-0.5, 0.5), 0.5, randf_range(-0.5, 0.5)))
	_cig.visible = false
	_set_lit(false)
	_lighter(false)
	rig.weapon_holder.visible = true
	phase = Phase.ARMED
	_drag_t = -1.0
	_exhale_in = -1.0


## Nowa rozgrywka: przerywa palenie i sprząta niedopałki z poprzedniej.
func reset() -> void:
	interrupt()
	for b in _butts:
		(b.node as Node).queue_free()
	_butts.clear()


## Co klatkę po animacji chodu i broni. `busy`: broń jest właśnie w użyciu (celowanie, cios),
## więc postać jeszcze nie sięga po papierosa.
func update(delta: float, busy: bool) -> void:
	_clock += delta
	_t += delta
	if not _want:
		_wind_down()
	match phase:
		Phase.ARMED:
			if _want:
				_wait = maxf(_wait, LIGHT_DELAY) if busy else _wait - delta
				if _wait <= 0.0:
					_enter(Phase.HOLSTER)
		Phase.HOLSTER:
			var k := _ease(_t / HOLSTER_TIME)
			_pose(POSE_HIP, minf(k * 1.6, 1.0))
			# broń znika pod połą płaszcza, gdy ręka jest już przy biodrze
			if _t > HOLSTER_TIME * 0.6:
				rig.weapon_holder.visible = false
			if _t >= HOLSTER_TIME:
				_enter(Phase.FETCH)
		Phase.FETCH:
			_pose(_mix(POSE_HIP, POSE_POCKET, _ease(_t / FETCH_TIME)), 1.0)
			if _t > FETCH_TIME * 0.8:
				_cig.visible = true
			if _t >= FETCH_TIME:
				_enter(Phase.LIGHT)
		Phase.LIGHT:
			_light_process()
		Phase.SMOKE:
			_smoke_process(delta)
		Phase.FLICK:
			_flick_process()
		Phase.DRAW:
			# ręka sięga pod połę po broń i wraca do chodu
			_pose(POSE_HIP, sin(clampf(_t / DRAW_TIME, 0.0, 1.0) * PI))
			if _t > DRAW_TIME * 0.5:
				rig.weapon_holder.visible = true
			if _t >= DRAW_TIME:
				var again := _want
				interrupt()
				# pauza wróciła w trakcie wyjmowania broni: zapala od nowa
				if again:
					light_up()
	_update_exhale(delta)
	_update_butts(delta)


## Po `put_out`: zapalony papieros jest pstrykany, niezapalony wraca do kieszeni.
func _wind_down() -> void:
	match phase:
		Phase.HOLSTER, Phase.FETCH:
			_enter(Phase.DRAW)
		Phase.LIGHT, Phase.SMOKE:
			_lighter(false)
			_enter(Phase.FLICK if _lit else Phase.DRAW)


func _enter(p: Phase) -> void:
	phase = p
	_t = 0.0
	match p:
		Phase.LIGHT:
			_paper.scale.y = 1.0
			_paper.position.z = -0.03
		Phase.SMOKE:
			_drag_in = randf_range(DRAG_EVERY_MIN, DRAG_EVERY_MAX) * 0.6
			_drag_t = -1.0
		Phase.DRAW:
			_cig.visible = false
			_drag_t = -1.0


## Dłoń z papierosem do ust, klik zapalniczki, płomień, pierwszy mach i ręka w dół.
func _light_process() -> void:
	var up := _ease(minf(_t / 0.35, 1.0))
	var down := _ease(clampf((_t - (LIGHT_TIME - 0.35)) / 0.35, 0.0, 1.0))
	_pose(_mix(POSE_POCKET, POSE_MOUTH, up), 1.0 - down)
	_rest_hand(down)
	var flame_on := _t > 0.45 and _t < 1.1
	if flame_on and not _flame.visible:
		_audio.stream = _click
		_audio.pitch_scale = randf_range(0.95, 1.05)
		_audio.play()
	_lighter(flame_on)
	if _t > 0.8 and not _lit:
		_set_lit(true)
	# zaciąga się przy odpalaniu, żar rozgrzewa się do jasnego
	_glow(1.0 if _t > 0.8 and _t < LIGHT_TIME - 0.35 else 0.0)
	if _t >= LIGHT_TIME:
		_exhale_in = EXHALE_DELAY
		_enter(Phase.SMOKE)


## Pali bez końca: mach co kilka sekund, papieros powoli się skraca.
func _smoke_process(delta: float) -> void:
	if _drag_t < 0.0:
		_rest_hand(1.0)
		_glow(0.0)
		_drag_in -= delta
		if _drag_in <= 0.0 and _exhale_in < 0.0:
			_drag_t = 0.0
		return
	_drag_t += delta
	var up := _ease(clampf(_drag_t / 0.4, 0.0, 1.0))
	var down := _ease(clampf((_drag_t - (DRAG_TIME - 0.4)) / 0.4, 0.0, 1.0))
	var w := up * (1.0 - down)
	_pose(POSE_MOUTH, w)
	_rest_hand(1.0 - w)
	var holding := _drag_t > 0.35 and _drag_t < DRAG_TIME - 0.35
	_glow(1.0 if holding else 0.0)
	if _drag_t >= DRAG_TIME:
		_drag_t = -1.0
		_paper.scale.y = maxf(_paper.scale.y - PAPER_PER_DRAG, PAPER_MIN)
		_paper.position.z = -0.03 + 0.04 * (1.0 - _paper.scale.y)
		_exhale_in = EXHALE_DELAY
		_drag_in = randf_range(DRAG_EVERY_MIN, DRAG_EVERY_MAX)


## Koniec palenia: krótki zamach i niedopałek leci na ziemię.
func _flick_process() -> void:
	var k := sin(clampf(_t / FLICK_TIME, 0.0, 1.0) * PI)
	_pose(POSE_FLICK, k)
	_rest_hand(1.0 - k)
	if _cig.visible and _t > FLICK_TIME * 0.45:
		var fwd := -figure.global_transform.basis.z
		_drop_butt(fwd * 2.2 + Vector3(0, 1.4, 0))
		_cig.visible = false
		_set_lit(false)
	if _t >= FLICK_TIME:
		_enter(Phase.DRAW)


func _update_exhale(delta: float) -> void:
	if _exhale_in < 0.0:
		return
	_exhale_in -= delta
	if _exhale_in < 0.0:
		_puff.restart()


func _set_lit(on: bool) -> void:
	_lit = on
	_heat = 0.0
	_ember_mat.albedo_color = Color(1.0, 0.45, 0.1) if on else Color(0.35, 0.33, 0.3)
	_ember_light.visible = on
	_ember_light.light_energy = 0.0
	_wisp.emitting = on


## Żar: przy machu jasny i pomarańczowo-żółty, potem stygnie do ciemnej czerwieni.
func _glow(target: float) -> void:
	if not _lit:
		return
	var dt := get_physics_process_delta_time()
	_heat = move_toward(_heat, target, dt / (0.25 if target > _heat else 0.8))
	var flick := 0.9 + 0.1 * sin(_clock * 23.0)
	_ember_mat.albedo_color = Color(0.7, 0.12, 0.04).lerp(Color(1.0, 0.7, 0.3), _heat) * flick
	_ember_light.light_energy = lerpf(0.1, 0.5, _heat) * flick


func _lighter(on: bool) -> void:
	_flame.visible = on
	_lighter_light.visible = on
	if not on:
		return
	var tip := _cig.global_transform * Vector3(0, 0, -0.1)
	var flick := 1.0 + 0.25 * sin(_clock * 37.0) * sin(_clock * 11.0)
	_flame.global_position = tip + Vector3(0, 0.03, 0)
	_flame.scale = Vector3(1, flick, 1)
	_lighter_light.global_position = tip + Vector3(0, 0.05, 0)
	_lighter_light.light_energy = 1.3 * flick


## Nakłada pozę lewej ręki z wagą w (0 = zostaje animacja chodu).
func _pose(p: Array, w: float) -> void:
	if w <= 0.0:
		return
	var arm := rig.arm_l
	arm.rotation = arm.rotation.lerp(Vector3(p[0], p[1], p[2]), w)
	rig.elbow_l.rotation.x = lerpf(rig.elbow_l.rotation.x, p[3], w)


## Opuszczona ręka trzyma papierosa przed sobą: mocniej ugięty łokieć.
func _rest_hand(w: float) -> void:
	if w <= 0.0:
		return
	rig.elbow_l.rotation.x = lerpf(rig.elbow_l.rotation.x, maxf(rig.elbow_l.rotation.x, REST_ELBOW), w)


static func _mix(a: Array, b: Array, t: float) -> Array:
	return [lerpf(a[0], b[0], t), lerpf(a[1], b[1], t), lerpf(a[2], b[2], t), lerpf(a[3], b[3], t)]


static func _ease(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


## Niedopałek spada z dłoni, odbija się i dogasa na ziemi.
func _drop_butt(velocity: Vector3) -> void:
	var node := MeshInstance3D.new()
	node.mesh = _butt_mesh
	node.material_override = _butt_mat
	node.top_level = true
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	node.global_transform = _cig.global_transform
	var ember := MeshInstance3D.new()
	var em := BoxMesh.new()
	em.size = Vector3(0.02, 0.02, 0.02)
	ember.mesh = em
	ember.position.y = 0.02
	var mat := _ember_mat.duplicate() as StandardMaterial3D
	mat.albedo_color = Color(1.0, 0.4, 0.08)
	ember.material_override = mat
	ember.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(ember)
	_butts.append({"node": node, "ember": mat, "velocity": velocity, "age": 0.0,
		"floor": figure.global_position.y + 0.012, "spin": randf_range(8.0, 14.0)})
	# nie zaśmiecamy miasta: najwyżej kilka niedopałków naraz
	if _butts.size() > 6:
		(_butts[0].node as Node).queue_free()
		_butts.pop_front()


func _update_butts(delta: float) -> void:
	for i in range(_butts.size() - 1, -1, -1):
		var b := _butts[i]
		var node: MeshInstance3D = b.node
		b.age += delta
		var v: Vector3 = b.velocity
		var fl: float = b.floor
		if node.global_position.y > fl or v.y > 0.0:
			v.y -= 12.0 * delta
			node.global_position += v * delta
			node.rotate_object_local(Vector3.RIGHT, b.spin * delta)
			if node.global_position.y <= fl and v.y < 0.0:
				node.global_position.y = fl
				# leży na boku; mały podskok, potem spokój
				node.global_basis = Basis(Vector3.UP, randf() * TAU) * Basis(Vector3.RIGHT, PI / 2.0)
				v = Vector3(v.x * 0.3, -v.y * 0.25, v.z * 0.3)
				if v.y < 0.4:
					v = Vector3.ZERO
			b.velocity = v
		# żar dogasa w deszczu
		var heat := clampf(1.0 - b.age / 5.0, 0.0, 1.0)
		var mat: StandardMaterial3D = b.ember
		mat.albedo_color = Color(0.25, 0.22, 0.2).lerp(Color(1.0, 0.4, 0.08), heat * (0.85 + 0.15 * sin(b.age * 19.0)))
		if b.age > 25.0:
			node.queue_free()
			_butts.remove_at(i)


## Klik zapalniczki: metaliczny trzask kółka i krótki syk płomienia.
func _make_click() -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 0.35)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var hp := 0.0
	var prev := 0.0
	for i in n:
		var t := float(i) / rate
		var noise := rng.randf() * 2.0 - 1.0
		# górnoprzepustowy szum: ostre kliknięcie i cichy syk
		hp = 0.7 * (hp + noise - prev)
		prev = noise
		var click := hp * exp(-t * 160.0) * 1.3
		var click2 := hp * exp(-maxf(t - 0.03, 0.0) * 200.0) * (0.8 if t > 0.03 else 0.0)
		var ring := sin(TAU * 3400.0 * t) * exp(-t * 60.0) * 0.25
		var hiss := hp * 0.12 * clampf((t - 0.05) * 20.0, 0.0, 1.0) * exp(-maxf(t - 0.05, 0.0) * 9.0)
		out[i] = click + click2 + ring + hiss
	return Synth.to_wav(out, rate)
