## Proceduralne miasto: siatka kwartałów, budynki z oknami, chodniki, latarnie,
## neony, samochody, place, parkingi i studzienki z parą.
##
## Przeszkody (StaticBody3D) trafiają pod `static_root` (NavigationRegion3D),
## żeby można było z nich wypiec siatkę nawigacji. Reszta trafia pod `deco_root`.
extends RefCounted

const Flicker = preload("res://scripts/flicker.gd")
const Car = preload("res://scripts/car.gd")
const BUILDING_SHADER = preload("res://shaders/building.gdshader")
const WET_SHADER = preload("res://shaders/wet_surface.gdshader")

const N := 5               # liczba kwartałów do chodzenia (N x N)
const BLOCK := 28.0        # bok kwartału (z chodnikiem)
const STREET := 12.0       # szerokość jezdni
const SIDEWALK := 3.0
const CURB_H := 0.06
const LANE_OFFSET := 2.2

const NEON_TEXTS := ["BAR", "HOTEL", "24h", "KEBAB", "APTEKA", "LOMBARD", "KINO", "NOCNY",
	"PIWO", "MOTEL", "SKLEP", "DISCO", "PRALNIA", "BILARD", "KASYNO", "RAMEN", "TATTOO",
	"PIZZA", "KANTOR", "ZEGARMISTRZ", "OPEN", "DANCING", "FRYZJER", "BISTRO"]
const NEON_COLORS := [Color(1.0, 0.1, 0.55), Color(0.1, 0.85, 1.0), Color(1.0, 0.15, 0.1),
	Color(0.2, 1.0, 0.35), Color(1.0, 0.6, 0.1), Color(0.6, 0.2, 1.0), Color(0.9, 0.9, 1.0)]
const WALL_TINTS := [Color(0.13, 0.13, 0.14), Color(0.17, 0.085, 0.065), Color(0.07, 0.07, 0.08),
	Color(0.17, 0.15, 0.12), Color(0.06, 0.1, 0.11), Color(0.11, 0.1, 0.12)]

var rng := RandomNumberGenerator.new()
var pitch := BLOCK + STREET
var half := (N * BLOCK + (N + 1) * STREET) * 0.5

var static_root: Node3D
var deco_root: Node3D

var player_spawn := Vector3.ZERO
var spawn_points: Array[Vector3] = []

var building_mat: ShaderMaterial
var asphalt_mat: ShaderMaterial
var sidewalk_mat: ShaderMaterial
var parking_mat: ShaderMaterial
var metal_mat: StandardMaterial3D
var dark_mat: StandardMaterial3D
var glass_mat: StandardMaterial3D
var tire_mat: StandardMaterial3D
var head_on_mat: StandardMaterial3D
var head_off_mat: StandardMaterial3D
var tail_on_mat: StandardMaterial3D
var tail_off_mat: StandardMaterial3D
var foliage_mat: StandardMaterial3D
var bark_mat: StandardMaterial3D
var lamp_mats := {}

var unit_box := BoxMesh.new()
var stripe_xforms: Array[Transform3D] = []


func street_center(i: int) -> float:
	return -half + STREET * 0.5 + i * pitch


func block_min(j: int) -> float:
	return -half + STREET + j * pitch


## Granica obszaru do chodzenia (do przycięcia siatki nawigacji).
func walk_bounds() -> AABB:
	return AABB(Vector3(-half, -1.0, -half), Vector3(half * 2.0, 3.0, half * 2.0))


func build(p_static_root: Node3D, p_deco_root: Node3D, city_seed: int) -> void:
	static_root = p_static_root
	deco_root = p_deco_root
	rng.seed = city_seed
	_make_materials()
	_ground()
	for bx in range(-1, N + 1):
		for bz in range(-1, N + 1):
			_block(bx, bz, bx < 0 or bz < 0 or bx >= N or bz >= N)
	_street_furniture()
	_traffic()
	_stripes_multimesh()
	var c := street_center(2) + STREET * 0.5 + 1.5
	player_spawn = Vector3(c, 0.1, c)


# ---------------------------------------------------------------- materiały

func _std(color: Color, rough := 0.5, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	return m


func _emissive(color: Color, energy: float) -> StandardMaterial3D:
	var m := _std(Color(0.05, 0.05, 0.05), 0.3)
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	return m


func _make_materials() -> void:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.012
	noise.fractal_octaves = 3
	var tex := NoiseTexture2D.new()
	tex.width = 512
	tex.height = 512
	tex.seamless = true
	tex.generate_mipmaps = true
	tex.noise = noise

	asphalt_mat = ShaderMaterial.new()
	asphalt_mat.shader = WET_SHADER
	asphalt_mat.set_shader_parameter("puddle_noise", tex)
	asphalt_mat.set_shader_parameter("base_color", Color(0.11, 0.11, 0.115))
	asphalt_mat.set_shader_parameter("puddle_threshold", 0.55)

	sidewalk_mat = ShaderMaterial.new()
	sidewalk_mat.shader = WET_SHADER
	sidewalk_mat.set_shader_parameter("puddle_noise", tex)
	sidewalk_mat.set_shader_parameter("base_color", Color(0.22, 0.215, 0.21))
	sidewalk_mat.set_shader_parameter("tile_size", 1.0)
	sidewalk_mat.set_shader_parameter("puddle_threshold", 0.64)
	sidewalk_mat.set_shader_parameter("dry_roughness", 0.7)

	parking_mat = ShaderMaterial.new()
	parking_mat.shader = WET_SHADER
	parking_mat.set_shader_parameter("puddle_noise", tex)
	parking_mat.set_shader_parameter("base_color", Color(0.1, 0.1, 0.105))
	parking_mat.set_shader_parameter("puddle_threshold", 0.5)

	building_mat = ShaderMaterial.new()
	building_mat.shader = BUILDING_SHADER

	metal_mat = _std(Color(0.12, 0.13, 0.14), 0.3, 0.8)
	dark_mat = _std(Color(0.06, 0.06, 0.065), 0.6)
	glass_mat = _std(Color(0.02, 0.025, 0.03), 0.05, 0.7)
	tire_mat = _std(Color(0.02, 0.02, 0.02), 0.8)
	head_on_mat = _emissive(Color(1.0, 0.95, 0.85), 6.0)
	head_off_mat = _std(Color(0.5, 0.5, 0.5), 0.1, 0.5)
	tail_on_mat = _emissive(Color(1.0, 0.05, 0.03), 4.0)
	tail_off_mat = _std(Color(0.25, 0.02, 0.02), 0.1, 0.4)
	foliage_mat = _std(Color(0.03, 0.06, 0.035), 0.8)
	bark_mat = _std(Color(0.06, 0.045, 0.035), 0.9)
	lamp_mats["sodium"] = _emissive(Color(1.0, 0.62, 0.28), 8.0)
	lamp_mats["led"] = _emissive(Color(0.8, 0.9, 1.0), 8.0)


# ---------------------------------------------------------------- pomocnicze

func _box_visual(pos: Vector3, size: Vector3, mat: Material, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = unit_box
	mi.material_override = mat
	mi.position = pos
	mi.scale = size
	(parent if parent else deco_root).add_child(mi)
	return mi


func _static_box(pos: Vector3, size: Vector3, mat: Material, basis := Basis.IDENTITY) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.transform = Transform3D(basis, pos)
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.add_child(cs)
	if mat:
		_box_visual(Vector3.ZERO, size, mat, body)
	static_root.add_child(body)
	return body


func _fade(light: Light3D, begin := 105.0) -> void:
	light.distance_fade_enabled = true
	light.distance_fade_begin = begin
	light.distance_fade_length = 20.0


## Punkt leży na jezdni (którejkolwiek ulicy), z zapasem `margin` w stronę chodnika.
func on_road(p: Vector3, margin := 0.5) -> bool:
	return _near_intersection(p.x, margin) or _near_intersection(p.z, margin)


func _near_intersection(s: float, margin: float) -> bool:
	for k in range(0, N + 1):
		if absf(s - street_center(k)) < STREET * 0.5 + margin:
			return true
	return false


## Punkt na ulicy: axis 0 = ulica biegnąca wzdłuż X (stałe z), 1 = wzdłuż Z (stałe x).
func _street_point(axis: int, i: int, along: float, lateral: float) -> Vector3:
	var c := street_center(i)
	if axis == 0:
		return Vector3(along, 0.0, c + lateral)
	return Vector3(c + lateral, 0.0, along)


func _street_dir(axis: int) -> Vector3:
	return Vector3(1, 0, 0) if axis == 0 else Vector3(0, 0, 1)


func _street_lateral(axis: int) -> Vector3:
	return Vector3(0, 0, 1) if axis == 0 else Vector3(1, 0, 0)


# ---------------------------------------------------------------- podłoże

func _ground() -> void:
	var plane := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(half * 2.0 + 400.0, half * 2.0 + 400.0)
	plane.mesh = pm
	plane.material_override = asphalt_mat
	deco_root.add_child(plane)
	_static_box(Vector3(0, -0.5, 0), Vector3(half * 2.0 + 120.0, 1.0, half * 2.0 + 120.0), null)


# ---------------------------------------------------------------- kwartały

func _split(total: float) -> Array:
	var parts := rng.randi_range(1, 3)
	var gaps: Array[float] = []
	var gap_sum := 0.0
	for i in parts - 1:
		var g := 3.0 if rng.randf() < 0.5 else 0.0
		gaps.append(g)
		gap_sum += g
	var weights: Array[float] = []
	var wsum := 0.0
	for i in parts:
		var w := rng.randf_range(0.6, 1.4)
		weights.append(w)
		wsum += w
	var avail := total - gap_sum
	var res := []
	var pos := 0.0
	for i in parts:
		var l := avail * weights[i] / wsum
		res.append(Vector2(pos, l))
		pos += l + (gaps[i] if i < parts - 1 else 0.0)
	return res


func _block(bx: int, bz: int, decorative: bool) -> void:
	var x0 := block_min(bx)
	var z0 := block_min(bz)
	_box_visual(Vector3(x0 + BLOCK * 0.5, CURB_H * 0.5, z0 + BLOCK * 0.5),
		Vector3(BLOCK, CURB_H, BLOCK), sidewalk_mat)

	var ix := x0 + SIDEWALK
	var iz := z0 + SIDEWALK
	var inner := BLOCK - SIDEWALK * 2.0
	for sx in _split(inner):
		for sz in _split(inner):
			var lot := Rect2(ix + sx.x, iz + sz.x, sx.y, sz.y)
			var faces: Array[Vector3] = []
			if lot.position.x <= ix + 0.01:
				faces.append(Vector3(-1, 0, 0))
			if lot.end.x >= ix + inner - 0.01:
				faces.append(Vector3(1, 0, 0))
			if lot.position.y <= iz + 0.01:
				faces.append(Vector3(0, 0, -1))
			if lot.end.y >= iz + inner - 0.01:
				faces.append(Vector3(0, 0, 1))
			if decorative or rng.randf() < 0.82 or lot.size.x < 6.0 or lot.size.y < 6.0:
				_building(lot, faces, decorative)
			elif rng.randf() < 0.5:
				_plaza(lot)
			else:
				_parking(lot)


func _building(lot: Rect2, street_faces: Array[Vector3], decorative: bool) -> void:
	var sx := lot.size.x - 0.1
	var sz := lot.size.y - 0.1
	var center := Vector3(lot.get_center().x, 0.0, lot.get_center().y)
	var d := clampf(Vector2(center.x, center.z).length() / half, 0.0, 1.0)
	var h := lerpf(17.0, 9.0, d) * rng.randf_range(0.6, 1.35)
	if rng.randf() < 0.07:
		h *= 1.8
	h = maxf(h, 7.5)
	if decorative:
		h *= 1.2

	var body := StaticBody3D.new()
	body.position = center
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(sx, h, sz)
	cs.shape = shape
	cs.position.y = h * 0.5
	body.add_child(cs)
	static_root.add_child(body)

	var bseed := rng.randf() * 100.0
	var tint: Color = WALL_TINTS[rng.randi() % WALL_TINTS.size()]
	var mi := _box_visual(Vector3(0, h * 0.5, 0), Vector3(sx, h, sz), building_mat, body)
	mi.set_instance_shader_parameter("seed", bseed)
	mi.set_instance_shader_parameter("wall_tint", Vector3(tint.r, tint.g, tint.b))

	var top := h
	# nadbudówka
	if h > 14.0 and rng.randf() < 0.35 and sx > 8.0 and sz > 8.0:
		var h2 := rng.randf_range(5.0, 14.0)
		var k := rng.randf_range(0.5, 0.75)
		var mi2 := _box_visual(Vector3(0, h + h2 * 0.5, 0), Vector3(sx * k, h2, sz * k), building_mat, body)
		mi2.set_instance_shader_parameter("seed", bseed + 1.0)
		mi2.set_instance_shader_parameter("wall_tint", Vector3(tint.r, tint.g, tint.b))
		mi2.set_instance_shader_parameter("base_height", h)
		top = h + h2

	# graty na dachu
	for i in rng.randi_range(0, 3):
		var s := Vector3(rng.randf_range(1.0, 2.5), rng.randf_range(0.6, 1.6), rng.randf_range(1.0, 2.5))
		var p := Vector3(rng.randf_range(-sx * 0.3, sx * 0.3), h + s.y * 0.5, rng.randf_range(-sz * 0.3, sz * 0.3))
		_box_visual(p, s, metal_mat if rng.randf() < 0.5 else dark_mat, body)

	# światło ostrzegawcze na wysokich budynkach
	if top > 32.0:
		var blink := Node3D.new()
		blink.position = Vector3(0, top + 1.0, 0)
		body.add_child(blink)
		var bm := _emissive(Color(1, 0.05, 0.02), 10.0)
		var bulb := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.25
		sm.height = 0.5
		bulb.mesh = sm
		bulb.material_override = bm
		blink.add_child(bulb)
		var fl := Flicker.new()
		fl.mode = 1
		fl.materials.append(bm)
		blink.add_child(fl)

	if not decorative and street_faces.size() > 0 and rng.randf() < 0.6:
		_neon(center, sx, sz, h, street_faces[rng.randi() % street_faces.size()])


func _neon(center: Vector3, sx: float, sz: float, h: float, face: Vector3) -> void:
	var width := sz if absf(face.x) > 0.5 else sx
	var tangent := Vector3(absf(face.z), 0, absf(face.x))
	var pos := center + Vector3(face.x * (sx * 0.5 + 0.12), 0, face.z * (sz * 0.5 + 0.12))
	pos += tangent * rng.randf_range(-width * 0.3, width * 0.3)
	var vertical := rng.randf() < 0.3
	pos.y = rng.randf_range(4.3, minf(6.5, h - 1.5)) + (2.0 if vertical else 0.0)

	var node := Node3D.new()
	node.transform = Transform3D(Basis.looking_at(-face), pos)
	deco_root.add_child(node)

	var color: Color = NEON_COLORS[rng.randi() % NEON_COLORS.size()]
	var text: String = NEON_TEXTS[rng.randi() % NEON_TEXTS.size()]
	var label := Label3D.new()
	if vertical:
		var chars := PackedStringArray()
		for ch in text:
			chars.append(ch)
		text = "\n".join(chars)
		label.line_spacing = -18
	label.text = text
	label.font_size = 110
	label.pixel_size = 0.011
	label.outline_size = 22
	label.modulate = Color(color.r * 3.0, color.g * 3.0, color.b * 3.0)
	label.outline_modulate = Color(color.r, color.g, color.b, 0.25)
	label.double_sided = false
	node.add_child(label)

	var light := OmniLight3D.new()
	light.position = Vector3(0, -0.5, 1.4)
	light.light_color = color
	light.light_energy = 2.2
	light.omni_range = 8.0
	light.omni_attenuation = 1.3
	_fade(light)
	node.add_child(light)

	if rng.randf() < 0.25:
		var fl := Flicker.new()
		fl.lights.append(light)
		fl.labels.append(label)
		node.add_child(fl)


func _tree(pos: Vector3) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 0.3
	shape.height = 3.0
	cs.shape = shape
	cs.position.y = 1.5
	body.add_child(cs)
	static_root.add_child(body)
	var trunk := MeshInstance3D.new()
	var tm := CylinderMesh.new()
	tm.top_radius = 0.12
	tm.bottom_radius = 0.2
	tm.height = 3.2
	trunk.mesh = tm
	trunk.position.y = 1.6
	trunk.material_override = bark_mat
	body.add_child(trunk)
	for i in 3:
		var c := MeshInstance3D.new()
		var sm := SphereMesh.new()
		var r := rng.randf_range(1.3, 2.0)
		sm.radius = r
		sm.height = r * 1.6
		c.mesh = sm
		c.position = Vector3(rng.randf_range(-0.6, 0.6), 3.6 + rng.randf_range(0, 1.2), rng.randf_range(-0.6, 0.6))
		c.material_override = foliage_mat
		body.add_child(c)


func _plaza(lot: Rect2) -> void:
	for i in rng.randi_range(2, 4):
		_tree(Vector3(rng.randf_range(lot.position.x + 2.0, lot.end.x - 2.0), CURB_H,
			rng.randf_range(lot.position.y + 2.0, lot.end.y - 2.0)))
	var c := Vector3(lot.get_center().x, CURB_H, lot.get_center().y)
	_static_box(c + Vector3(0, 0.25, 0), Vector3(1.8, 0.5, 0.6), _std(Color(0.12, 0.07, 0.04), 0.4))
	# niska latarnia parkowa
	var post := _static_box(c + Vector3(2.0, 1.6, 1.0), Vector3(0.15, 3.2, 0.15), metal_mat)
	var globe := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.25
	sm.height = 0.5
	globe.mesh = sm
	globe.position.y = 1.8
	globe.material_override = _emissive(Color(1.0, 0.8, 0.55), 6.0)
	post.add_child(globe)
	var light := OmniLight3D.new()
	light.position.y = 1.8
	light.light_color = Color(1.0, 0.75, 0.5)
	light.light_energy = 2.5
	light.omni_range = 10.0
	_fade(light)
	post.add_child(light)
	spawn_points.append(c + Vector3(-1.5, 0, -1.5))


func _parking(lot: Rect2) -> void:
	_box_visual(Vector3(lot.get_center().x, CURB_H + 0.005, lot.get_center().y),
		Vector3(lot.size.x, 0.012, lot.size.y), parking_mat)
	var along_x := lot.size.x >= lot.size.y
	var length := lot.size.x if along_x else lot.size.y
	var slots := int((length - 1.0) / 2.8)
	var row_c := lot.position.y + 3.0 if along_x else lot.position.x + 3.0
	for s in slots + 1:
		var a := (lot.position.x if along_x else lot.position.y) + 0.5 + s * 2.8
		var stripe_pos := Vector3(a, CURB_H + 0.02, row_c) if along_x else Vector3(row_c, CURB_H + 0.02, a)
		var stripe_size := Vector3(0.12, 0.01, 5.0) if along_x else Vector3(5.0, 0.01, 0.12)
		stripe_xforms.append(Transform3D(Basis.from_scale(stripe_size), stripe_pos))
		if s < slots and rng.randf() < 0.6:
			var p := Vector3(a + 1.4, CURB_H, row_c) if along_x else Vector3(row_c, CURB_H, a + 1.4)
			var dir := Vector3(0, 0, 1) if along_x else Vector3(1, 0, 0)
			_parked_car(p, dir if rng.randf() < 0.5 else -dir)


# ---------------------------------------------------------------- samochody

func _car_color() -> Color:
	var cols := [Color(0.05, 0.05, 0.06), Color(0.5, 0.5, 0.52), Color(0.25, 0.03, 0.03),
		Color(0.03, 0.08, 0.2), Color(0.6, 0.58, 0.55), Color(0.08, 0.12, 0.08), Color(0.6, 0.45, 0.05)]
	return cols[rng.randi() % cols.size()]


func _car_visual(lights_on: bool) -> Node3D:
	var root := Node3D.new()
	var paint := _std(_car_color(), 0.12, 0.55)
	paint.clearcoat_enabled = true
	_box_visual(Vector3(0, 0.62, 0), Vector3(1.8, 0.6, 4.3), paint, root)
	_box_visual(Vector3(0, 1.17, 0.25), Vector3(1.6, 0.52, 2.3), glass_mat, root)
	_box_visual(Vector3(0, 1.45, 0.25), Vector3(1.55, 0.04, 2.1), paint, root)
	for x in [-0.82, 0.82]:
		for z in [-1.35, 1.35]:
			var w := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.33
			cm.bottom_radius = 0.33
			cm.height = 0.25
			w.mesh = cm
			w.material_override = tire_mat
			w.position = Vector3(x, 0.33, z)
			w.rotation.z = PI / 2.0
			root.add_child(w)
	for x in [-0.62, 0.62]:
		_box_visual(Vector3(x, 0.72, -2.16), Vector3(0.38, 0.14, 0.04), head_on_mat if lights_on else head_off_mat, root)
		_box_visual(Vector3(x, 0.75, 2.16), Vector3(0.34, 0.12, 0.04), tail_on_mat if lights_on else tail_off_mat, root)
	if lights_on:
		var head := SpotLight3D.new()
		head.position = Vector3(0, 0.75, -2.4)
		head.rotation.x = deg_to_rad(-7)
		head.light_color = Color(1.0, 0.95, 0.85)
		head.light_energy = 5.0
		head.spot_range = 26.0
		head.spot_angle = 30.0
		head.light_volumetric_fog_energy = 2.0
		_fade(head)
		root.add_child(head)
		var tail := OmniLight3D.new()
		tail.position = Vector3(0, 0.8, 2.6)
		tail.light_color = Color(1, 0.05, 0.03)
		tail.light_energy = 1.2
		tail.omni_range = 4.0
		_fade(tail)
		root.add_child(tail)
	return root


func _parked_car(pos: Vector3, dir: Vector3) -> void:
	var body := StaticBody3D.new()
	body.transform = Transform3D(Basis.looking_at(dir), pos)
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.9, 1.5, 4.4)
	cs.shape = shape
	cs.position.y = 0.75
	body.add_child(cs)
	body.add_child(_car_visual(false))
	static_root.add_child(body)


func _traffic() -> void:
	var limit := half + BLOCK + 12.0
	for i in 16:
		var axis := rng.randi() % 2
		var street := rng.randi_range(0, N)
		var heading := 1.0 if rng.randf() < 0.5 else -1.0
		var dir := _street_dir(axis) * heading
		var right := dir.cross(Vector3.UP)
		var along := rng.randf_range(-limit, limit)
		var car := Car.new()
		car.direction = dir
		car.cruise_speed = rng.randf_range(7.0, 12.0)
		car.wrap_limit = limit
		var p := _street_point(axis, street, along, 0.0) + right * LANE_OFFSET
		car.transform = Transform3D(Basis.looking_at(dir), p)
		car.add_child(_car_visual(true))
		deco_root.add_child(car)


# ---------------------------------------------------------------- wyposażenie ulic

func _lamp(pos: Vector3, toward_road: Vector3) -> void:
	var roll := rng.randf()
	var kind := "sodium" if roll < 0.65 else "led"
	var body := StaticBody3D.new()
	body.transform = Transform3D(Basis.looking_at(toward_road), pos)
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 0.18
	shape.height = 6.0
	cs.shape = shape
	cs.position.y = 3.0
	body.add_child(cs)
	static_root.add_child(body)
	_box_visual(Vector3(0, 3.3, 0), Vector3(0.14, 6.6, 0.14), metal_mat, body)
	_box_visual(Vector3(0, 6.5, -0.9), Vector3(0.09, 0.09, 1.9), metal_mat, body)
	var head_mat: StandardMaterial3D = lamp_mats[kind]
	var light_color := Color(1.0, 0.6, 0.3) if kind == "sodium" else Color(0.78, 0.88, 1.0)
	var broken := roll > 0.95
	if broken:
		head_mat = head_mat.duplicate()
	_box_visual(Vector3(0, 6.42, -1.75), Vector3(0.4, 0.14, 0.7), head_mat, body)

	var light := SpotLight3D.new()
	light.position = Vector3(0, 6.3, -1.75)
	light.rotation.x = -PI / 2.0
	light.light_color = light_color
	# szeroki, łagodny stożek: plama światła ma sięgać chodnika, nie tylko jezdni pod lampą
	light.light_energy = 11.0
	light.light_specular = 0.45
	light.spot_range = 20.0
	light.spot_angle = 72.0
	light.spot_angle_attenuation = 0.45
	light.spot_attenuation = 0.6
	light.light_volumetric_fog_energy = 1.2
	_fade(light)
	body.add_child(light)

	if broken:
		var fl := Flicker.new()
		fl.lights.append(light)
		fl.materials.append(head_mat)
		body.add_child(fl)


func _street_furniture() -> void:
	var start := -half - BLOCK + 6.0
	var end := half + BLOCK - 6.0
	for axis in 2:
		var lat := _street_lateral(axis)
		for i in range(0, N + 1):
			# latarnie naprzemiennie po obu stronach
			var side := 1.0
			var s := start
			while s < end:
				if not _near_intersection(s, 2.0):
					var p := _street_point(axis, i, s, side * (STREET * 0.5 + 0.7))
					_lamp(p, -lat * side)
					if absf(s) < half and rng.randf() < 0.25:
						_static_box(p + _street_dir(axis) * 1.2 + Vector3(0, 0.45 + CURB_H, 0),
							Vector3(0.5, 0.9, 0.5), dark_mat) # kosz na śmieci
					side = -side
				s += 12.0
			# parkujące samochody przy krawężniku
			s = start
			while s < end:
				if not _near_intersection(s, 4.0) and rng.randf() < 0.22:
					var side2 := 1.0 if rng.randf() < 0.5 else -1.0
					# ruch prawostronny: samochód stoi przodem zgodnie z kierunkiem swojego pasa
					var dir := _street_dir(axis) * side2 if axis == 0 else _street_dir(axis) * -side2
					_parked_car(_street_point(axis, i, s, side2 * (STREET * 0.5 - 1.15)), dir)
				s += 6.0
			# przerywana linia środkowa
			s = start
			while s < end:
				if not _near_intersection(s, 0.5):
					var p := _street_point(axis, i, s, 0.0) + Vector3(0, 0.006, 0)
					var size := Vector3(3.0, 0.01, 0.14) if axis == 0 else Vector3(0.14, 0.01, 3.0)
					stripe_xforms.append(Transform3D(Basis.from_scale(size), p))
				s += 6.0
			# punkty startowe dla przechodniów
			if absf(street_center(i)) < half:
				for k in 6:
					var a := rng.randf_range(-half + 8.0, half - 8.0)
					if not _near_intersection(a, 1.0):
						var sd := 1.0 if rng.randf() < 0.5 else -1.0
						spawn_points.append(_street_point(axis, i, a, sd * (STREET * 0.5 + 1.8)))

	# przejścia dla pieszych i studzienki z parą
	for i in range(0, N + 1):
		for k in range(0, N + 1):
			var cx := street_center(i)
			var cz := street_center(k)
			for sgn in [-1.0, 1.0]:
				var zc: float = cz + sgn * (STREET * 0.5 + 1.6)
				var xc: float = cx + sgn * (STREET * 0.5 + 1.6)
				for t in range(-4, 5):
					stripe_xforms.append(Transform3D(Basis.from_scale(Vector3(0.5, 0.01, 2.4)),
						Vector3(cx + t * 1.0, 0.006, zc)))
					stripe_xforms.append(Transform3D(Basis.from_scale(Vector3(2.4, 0.01, 0.5)),
						Vector3(xc, 0.006, cz + t * 1.0)))
			if rng.randf() < 0.3:
				_steam(Vector3(cx + rng.randf_range(-3, 3), 0.0, cz + rng.randf_range(-3, 3)))


func _steam(pos: Vector3) -> void:
	var lid := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.45
	cm.bottom_radius = 0.45
	cm.height = 0.02
	lid.mesh = cm
	lid.material_override = metal_mat
	lid.position = pos + Vector3(0, 0.01, 0)
	deco_root.add_child(lid)

	var p := GPUParticles3D.new()
	p.position = pos + Vector3(0, 0.1, 0)
	p.amount = 40
	p.lifetime = 4.0
	p.preprocess = 4.0
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	m.emission_sphere_radius = 0.3
	m.direction = Vector3.UP
	m.spread = 15.0
	m.initial_velocity_min = 0.7
	m.initial_velocity_max = 1.3
	m.gravity = Vector3(0.25, 0.2, 0.1)
	m.angle_min = -180.0
	m.angle_max = 180.0
	m.scale_min = 0.8
	m.scale_max = 1.3
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.4))
	curve.add_point(Vector2(1, 2.5))
	var ct := CurveTexture.new()
	ct.curve = curve
	m.scale_curve = ct
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 0))
	grad.set_color(1, Color(1, 1, 1, 0))
	grad.add_point(0.15, Color(1, 1, 1, 1))
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	m.color_ramp = gt
	p.process_material = m
	var q := QuadMesh.new()
	q.size = Vector2(1.6, 1.6)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(0.7, 0.72, 0.75, 0.12)
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.proximity_fade_enabled = true
	mat.proximity_fade_distance = 0.6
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
	deco_root.add_child(p)


func _stripes_multimesh() -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = unit_box
	mm.instance_count = stripe_xforms.size()
	for i in stripe_xforms.size():
		mm.set_instance_transform(i, stripe_xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = _std(Color(0.55, 0.55, 0.52), 0.35)
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	deco_root.add_child(mmi)
