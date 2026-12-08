## Kula burzy: powolna niebieska kula, która przenika Cienie (każdego rani raz, przy dotyku)
## i co chwilę razi piorunem najbliższych w promieniu kilku metrów. Pioruny to łamane
## błękitne linie z rozbłyskiem; trafione Cienie zatrzymują się, więc kula dobrze przerzedza
## grupę idącą ulicą. Kończy się na ścianie albo po wyczerpaniu zasięgu, rozbłyskiem iskier.
extends "res://scripts/spell_combat.gd"

## obrażenia przy przeniknięciu przez Cienia
const CONTACT_DAMAGE := 24.0
const CONTACT_KNOCKBACK := 2.0
## pioruny: zasięg, odstęp między wyładowaniami, ilu Cieni naraz, obrażenia
const ZAP_RANGE := 4.5
const ZAP_EVERY := 0.3
const ZAP_TARGETS := 2
const ZAP_DAMAGE := 9.0
const BOLT_LIFE := 0.14
const BOLT_SEGMENTS := 7

var _bolts: Array[Dictionary] = []  # {points, born}
var _bolt_mesh: ImmediateMesh
var _clock := 0.0
var _zaps: Array[AudioStreamWAV] = []


func _init() -> void:
	cast_delay = 1.6
	speed = 6.0
	lifetime = 2.8
	hit_radius = 0.55
	orb_size = 0.42
	core_color = Figure.STORM_CORE
	glow_color = Figure.STORM_GLOW


func _ready() -> void:
	super()
	_bolt_mesh = ImmediateMesh.new()
	var mi := MeshInstance3D.new()
	mi.mesh = _bolt_mesh
	mi.top_level = true
	mi.extra_cull_margin = 16384.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	m.disable_fog = true
	mi.material_override = m
	add_child(mi)

	var rng := RandomNumberGenerator.new()
	rng.seed = 5151
	_cast_sounds.append(_make_hum(rng))
	for i in 3:
		_zaps.append(_make_zap(rng))


func reset() -> void:
	super()
	_bolts.clear()
	if _bolt_mesh:
		_bolt_mesh.clear_surfaces()


func _on_launch(orb: Dictionary) -> void:
	# pierwszy piorun chwilę po wylocie, nie od razu przy dłoni
	orb.tick = ZAP_EVERY * 0.5


func _on_enemy(orb: Dictionary, e: Enemy, at: Vector3) -> bool:
	e.hit(CONTACT_DAMAGE * randf_range(0.9, 1.1), orb.dir, CONTACT_KNOCKBACK)
	_burst(at, 14, Color(0.85, 0.95, 1.0), Color(0.15, 0.4, 1.0, 0.0), 2.0, 5.0, 0.3, Vector3(0, -6, 0), 0.06)
	hit_landed.emit(0.3)
	# przenika dalej
	return false


func _on_tick(orb: Dictionary, delta: float) -> void:
	var node: Node3D = orb.node
	# rdzeń drga jak żywe wyładowanie
	var halo := node.get_node("Halo") as Node3D
	halo.scale = Vector3.ONE * randf_range(0.85, 1.15)
	(node.get_node("Light") as OmniLight3D).light_energy = randf_range(2.4, 3.6)
	orb.tick -= delta
	if orb.tick > 0.0:
		return
	orb.tick = ZAP_EVERY
	var from := node.global_position
	var near: Array = []
	for e: Enemy in figure.get_tree().get_nodes_in_group("enemies"):
		if not e.is_alive():
			continue
		var d := e.global_position.distance_to(Vector3(from.x, e.global_position.y, from.z))
		if d <= ZAP_RANGE:
			near.append([d, e])
	if near.is_empty():
		return
	near.sort_custom(func(a, b): return a[0] < b[0])
	for i in mini(ZAP_TARGETS, near.size()):
		var e: Enemy = near[i][1]
		var target := e.global_position + Vector3(0, randf_range(0.9, 1.4), 0)
		e.hit(ZAP_DAMAGE * randf_range(0.85, 1.15), target - from, 0.6)
		_add_bolt(from, target)
		_burst(target, 8, Color(0.9, 0.97, 1.0), Color(0.2, 0.5, 1.0, 0.0), 1.5, 4.0, 0.25, Vector3(0, -8, 0), 0.05)
	_flash(from, Figure.STORM_GLOW, 1.6, 5.0, 7.0, 0.12)
	_play(_zaps[randi() % _zaps.size()], randf_range(0.9, 1.15))


func _on_end(_orb: Dictionary, at: Vector3) -> void:
	_flash(at, Figure.STORM_GLOW, 2.4, 6.0, 8.0, 0.25)
	_burst(at, 26, Color(0.9, 0.97, 1.0), Color(0.15, 0.4, 1.0, 0.0), 2.5, 6.0, 0.4, Vector3(0, -8, 0), 0.06)
	_play(_zaps[randi() % _zaps.size()], 0.8)


## Łamana od `a` do `b`: punkty pośrednie odsunięte losowo w bok, najmocniej w środku.
func _add_bolt(a: Vector3, b: Vector3) -> void:
	var pts: Array[Vector3] = [a]
	var d := b - a
	var side := d.cross(Vector3.UP).normalized()
	if side == Vector3.ZERO:
		side = Vector3.RIGHT
	for i in range(1, BOLT_SEGMENTS):
		var f := float(i) / BOLT_SEGMENTS
		var amp := sin(PI * f) * clampf(d.length() * 0.12, 0.1, 0.45)
		pts.append(a + d * f + side * randf_range(-amp, amp) + Vector3(0, randf_range(-amp, amp), 0))
	pts.append(b)
	_bolts.append({"points": pts, "born": _clock})


func update(delta: float) -> void:
	super(delta)
	_clock += fx_delta(delta)
	_draw_bolts()


func _physics_process(delta: float) -> void:
	super(delta)
	# pioruny gasną też wtedy, gdy gracz już nie żyje (update wtedy nie przychodzi)
	if not figure.get_parent().alive:
		_clock += delta
		_draw_bolts()


## Każdy piorun to dwa skrzyżowane paski (widoczne z każdej strony): jasny środek i niebieski brzeg.
func _draw_bolts() -> void:
	while _bolts.size() > 0 and _clock - float(_bolts[0].born) > BOLT_LIFE:
		_bolts.pop_front()
	_bolt_mesh.clear_surfaces()
	if _bolts.is_empty():
		return
	_bolt_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for bolt in _bolts:
		var life := 1.0 - (_clock - float(bolt.born)) / BOLT_LIFE
		# piorun mruga: co drugą klatkę słabszy
		var c := Color(0.75, 0.9, 1.0, life * (1.0 if randf() < 0.7 else 0.45))
		var pts: Array[Vector3] = bolt.points
		for i in pts.size() - 1:
			var a := pts[i]
			var b := pts[i + 1]
			var side := (b - a).cross(Vector3.UP).normalized() * 0.03
			for off: Vector3 in [side, Vector3(0, 0.03, 0)]:
				_bolt_mesh.surface_set_color(c)
				_bolt_mesh.surface_add_vertex(a - off)
				_bolt_mesh.surface_add_vertex(b - off)
				_bolt_mesh.surface_add_vertex(b + off)
				_bolt_mesh.surface_add_vertex(a - off)
				_bolt_mesh.surface_add_vertex(b + off)
				_bolt_mesh.surface_add_vertex(a + off)
	_bolt_mesh.surface_end()


## Rzut: niski, narastający szum z brzęczeniem prądu.
func _make_hum(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 0.45)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / rate
		var u := t / 0.45
		var noise := rng.randf() * 2.0 - 1.0
		lp += (noise - lp) * 0.2
		var buzz := signf(sin(TAU * 110.0 * t)) * 0.25 + sin(TAU * 220.0 * t * (1.0 + u * 0.5)) * 0.3
		var env := minf(u * 8.0, 1.0) * (1.0 - u)
		out[i] = (buzz + lp * 0.9) * env * 0.8
	return Synth.to_wav(out, rate)


## Wyładowanie: ostry trzask i krótkie, rwane brzęczenie.
func _make_zap(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 0.22)
	var out := PackedFloat32Array()
	out.resize(n)
	var hold := 0.0
	for i in n:
		var t := float(i) / rate
		var noise := rng.randf() * 2.0 - 1.0
		# próbka trzymana przez kilka kroków: chropowaty, „elektryczny” szum
		if i % 3 == 0:
			hold = noise
		var crack := noise * exp(-t * 70.0) * 1.2
		var buzz := hold * exp(-t * 16.0) * (0.6 + 0.4 * signf(sin(TAU * 60.0 * t)))
		out[i] = (crack + buzz) * 0.6
	return Synth.to_wav(out, rate)
