## Proceduralna sylwetka: bryły toczone z przekrojów (tułów, kończyny, głowa), ręce i nogi
## na zawiasach z łokciami i kolanami, płaszcz z połami, opcjonalnie parasol, kaptur
## i broń (miecz, pistolet, strzelba albo świecąca kula czaru) w wolnej, lewej ręce.
## Postać patrzy w -Z; prawa ręka (+X) trzyma parasol, lewa (-X) broń.
extends RefCounted

const HIP_Y := 0.86
const THIGH_LEN := 0.43
const SHIN_LEN := 0.42
const LEG_LEN := THIGH_LEN + SHIN_LEN
## talia: zawiasy pół płaszcza; płaszcz sięga do połowy łydki
const WAIST_Y := 1.0
const COAT_LEN := 0.72
const SHOULDER := Vector3(0.24, 1.42, 0.0)
## ramię i przedramię; dłoń (uchwyt broni) jest na końcu przedramienia
const UPPER_ARM := 0.29
const FOREARM := 0.27
const ARM_LEN := UPPER_ARM + FOREARM
## ręka z parasolem: ramię prawie przy tułowiu, łokieć zgięty, dłoń przed piersią
const UMB_UPPER := 0.25
const UMB_ELBOW := 1.75
## lekkie ugięcie łokcia wolnej ręki w spoczynku
const ELBOW_REST := 0.18
## środek czaszy parasola: nad głową i prawym barkiem, żeby z kamery nie było widać twarzy,
## a kij szedł prawie pionowo do dłoni i mijał rondo kapelusza
const CANOPY_POS := Vector3(0.15, 2.12, -0.12)

## typowane uchwyty do części sylwetki (osobny plik: klasa wewnętrzna w skrypcie
## ze zmiennymi statycznymi nie zwalnia się przy wyjściu z gry)
const Rig = preload("res://scripts/figure_rig.gd")
## model protagonisty z Blendera, sterowany zawiasami tej sylwetki
const Model = preload("res://scripts/figure_model.gd")

enum Weapon { NONE, SWORD, PISTOL, SHOTGUN, FIREBALL, STORM_ORB }
## wygląd głowy i stroju: zwykła twarz, kapelusz, kaptur (Cień), protagonista z plakatu
## albo kominiarka z wycięciem na oczy (zamaskowany typek z dialogiem)
enum Look { PLAIN, HAT, HOODED, NOIR, MASKED }
const WEAPON_NAMES := ["brak", "miecz", "pistolet", "strzelba", "kula ognia", "kula burzy"]
## kolory kul czarów: rdzeń i poświata
const FIRE_CORE := Color(1.0, 0.85, 0.45)
const FIRE_GLOW := Color(1.0, 0.42, 0.08)
const STORM_CORE := Color(0.8, 0.95, 1.0)
const STORM_GLOW := Color(0.2, 0.55, 1.0)

static var _mesh_cache := {}


## Uchwyty do części sylwetki zbudowanej przez `build` (tworzone raz i zapamiętywane).
static func rig(figure: Node3D) -> Rig:
	if figure.has_meta("rig"):
		return figure.get_meta("rig")
	return refresh_rig(figure)


## Po przebudowie części sylwetki (np. Cień wymienia ręce na szpony) uchwyty trzeba pobrać od nowa.
static func refresh_rig(figure: Node3D) -> Rig:
	var r := Rig.new(figure)
	figure.set_meta("rig", r)
	return r


static func mat(color: Color, rough := 0.5, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	return m


static func _mesh(parent: Node3D, mesh: Mesh, material: Material, pos := Vector3.ZERO, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func _cyl(top: float, bottom: float, height: float, segments := 8) -> CylinderMesh:
	var cm := CylinderMesh.new()
	cm.top_radius = top
	cm.bottom_radius = bottom
	cm.height = height
	cm.radial_segments = segments
	cm.rings = 1
	return cm


static func _box(size: Vector3) -> BoxMesh:
	var bm := BoxMesh.new()
	bm.size = size
	return bm


static func _sphere(radius: float) -> SphereMesh:
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = 10
	sm.rings = 5
	return sm


## Trójkąt z gładkimi normalnymi; kolejność wierzchołków dobierana tak, żeby przód był na zewnątrz.
static func _smooth_tri(st: SurfaceTool, p: Array, n: Array) -> void:
	var order := [0, 1, 2]
	if ((p[1] - p[0]) as Vector3).cross(p[2] - p[0]).dot(n[0] + n[1] + n[2]) > 0.0:
		order = [0, 2, 1]
	for i in order:
		st.set_normal(n[i])
		st.add_vertex(p[i])


## Bryła "toczona" z przekrojów ułożonych wzdłuż osi Y, gładko cieniowana, zamknięta z obu końców.
## Pierścień to [y, promień X, promień Z, przesunięcie Z, przesunięcie X]; `n` to wykładnik
## superelipsy: 2 = elipsa, więcej = przekrój bliższy zaokrąglonemu prostokątowi (tułów, but).
static func _loft(key: String, rings: Array, seg := 10, n := 2.0) -> ArrayMesh:
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var grid := []
	var centers: Array[Vector3] = []
	for r in rings:
		var y: float = r[0]
		var rx: float = r[1]
		var rz: float = r[2]
		var cz: float = r[3] if r.size() > 3 else 0.0
		var cx: float = r[4] if r.size() > 4 else 0.0
		var row: Array[Vector3] = []
		for j in seg:
			var a := TAU * j / seg
			var c := cos(a)
			var s := sin(a)
			row.append(Vector3(cx + rx * signf(c) * pow(absf(c), 2.0 / n), y, cz + rz * signf(s) * pow(absf(s), 2.0 / n)))
		grid.append(row)
		centers.append(Vector3(cx, y, cz))
	var last := rings.size() - 1
	var normals := []
	for i in rings.size():
		var row: Array[Vector3] = []
		for j in seg:
			var around: Vector3 = grid[i][(j + 1) % seg] - grid[i][(j + seg - 1) % seg]
			var along: Vector3 = grid[mini(i + 1, last)][j] - grid[maxi(i - 1, 0)][j]
			var out: Vector3 = grid[i][j] - centers[i]
			var nrm := around.cross(along).normalized()
			if nrm.dot(out) < 0.0:
				nrm = -nrm
			row.append(nrm)
		normals.append(row)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in last:
		for j in seg:
			var j1 := (j + 1) % seg
			_smooth_tri(st, [grid[i][j], grid[i][j1], grid[i + 1][j1]], [normals[i][j], normals[i][j1], normals[i + 1][j1]])
			_smooth_tri(st, [grid[i][j], grid[i + 1][j1], grid[i + 1][j]], [normals[i][j], normals[i + 1][j1], normals[i + 1][j]])
	# denka
	for cap in [[0, 1], [last, last - 1]]:
		var i: int = cap[0]
		var nrm := (centers[i] - centers[cap[1]]).normalized()
		for j in seg:
			_smooth_tri(st, [centers[i], grid[i][j], grid[i][(j + 1) % seg]], [nrm, nrm, nrm])
	var mesh := st.commit()
	_mesh_cache[key] = mesh
	return mesh


## Wycinek rozszerzającej się rury o eliptycznym przekroju (poła płaszcza, kołnierz) od kąta a0
## do a1; kąt 0 = przód (-Z), 90° = prawo (+X). Promienie to (X, Z).
## Górna krawędź na y = 0 (zawias w talii), dolna na y = -height.
static func _panel(a0: float, a1: float, top: Vector2, bottom: Vector2, height: float, segments := 4) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var slope := (bottom.x - top.x) / height
	var pts := []
	for i in segments + 1:
		var t := deg_to_rad(lerpf(a0, a1, float(i) / segments))
		var d := Vector3(sin(t), 0, -cos(t))
		var nrm := (Vector3(d.x * top.y, 0, d.z * top.x).normalized() + Vector3(0, slope, 0)).normalized()
		pts.append([Vector3(d.x * top.x, 0, d.z * top.y), Vector3(d.x * bottom.x, -height, d.z * bottom.y), nrm])
	for i in segments:
		var a: Array = pts[i]
		var b: Array = pts[i + 1]
		_smooth_tri(st, [a[0], b[0], b[1]], [a[2], b[2], b[2]])
		_smooth_tri(st, [a[0], b[1], a[1]], [a[2], b[2], a[2]])
	return st.commit()


## Zawias w punkcie `pivot` z bryłą zwisającą w dół na długość `length`.
## Zwraca zawias; na końcu jest węzeł "End" (łokieć / kolano / stopa).
static func _limb(parent: Node3D, limb_name: String, pivot: Vector3, length: float, mesh: Mesh, material: Material) -> Node3D:
	var joint := Node3D.new()
	joint.name = limb_name
	joint.position = pivot
	parent.add_child(joint)
	_mesh(joint, mesh, material)
	var end := Node3D.new()
	end.name = "End"
	end.position = Vector3(0, -length, 0)
	joint.add_child(end)
	return joint


## Ręka: ramię (zawias w barku) -> End -> Elbow (zawias) -> Hand (dłoń, uchwyt).
static func _arm(chest: Node3D, arm_name: String, pivot: Vector3, sleeve: Material, skin: Material) -> Node3D:
	var upper := _loft("arm_upper", [[0.045, 0.04, 0.045], [0.0, 0.072, 0.076], [-0.14, 0.066, 0.07],
		[-UPPER_ARM, 0.058, 0.06]], 8)
	var arm := _limb(chest, arm_name, pivot, UPPER_ARM, upper, sleeve)
	var elbow := Node3D.new()
	elbow.name = "Elbow"
	arm.get_node("End").add_child(elbow)
	_mesh(elbow, _sphere(0.059), sleeve)
	# rękaw zwęża się do nadgarstka i kończy mankietem
	_mesh(elbow, _loft("arm_fore", [[0.0, 0.056, 0.058], [-0.1, 0.055, 0.057], [-0.2, 0.048, 0.05],
		[-0.205, 0.055, 0.057], [-0.235, 0.055, 0.057]], 8), sleeve)
	var hand := Node3D.new()
	hand.name = "Hand"
	hand.position.y = -FOREARM
	elbow.add_child(hand)
	# dłoń zwrócona do uda: wąska w X, szeroka w Z, palce lekko podwinięte do przodu
	_mesh(hand, _loft("hand", [[0.05, 0.02, 0.026], [0.0, 0.025, 0.04], [-0.045, 0.024, 0.038, -0.006],
		[-0.075, 0.016, 0.022, -0.016]], 8, 2.4), skin)
	return arm


static func _dir(angle: float) -> Vector3:
	return Vector3(0, -cos(angle), -sin(angle))


## `Look.NOIR` to protagonista z plakatu: fedora, postawiony kołnierz, długi płaszcz z klapami
## i paskiem oraz twarz w cieniu, z której świecą tylko oczy. Protagonistę rysuje model
## z Blendera (węzeł "Model"), a bryły zostają jako niewidoczne zawiasy; `use_model = false`
## zostawia same bryły (eksport do Blendera, porównania).
static func build(coat: Color, umbrella_color = null, look: Look = Look.PLAIN, use_model := true) -> Node3D:
	var noir := look == Look.NOIR
	var hooded := look == Look.HOODED
	var hat := look == Look.HAT
	var root := Node3D.new()

	var body := Node3D.new()
	body.name = "Body"
	root.add_child(body)

	var coat_mat := mat(coat, 0.35)
	var trim := mat(coat.darkened(0.5), 0.5)
	var trousers := mat(Color(0.05, 0.05, 0.06), 0.6)
	var shoe := mat(Color(0.02, 0.02, 0.025), 0.25, 0.2)
	var skin := mat(Color(0.75, 0.58, 0.47), 0.6)
	var glove := mat(Color(0.04, 0.035, 0.03), 0.5)

	# miednica (nogi i poły płaszcza) i klatka (tułów, ręce, głowa) skręcają się przeciwnie
	var pelvis := Node3D.new()
	pelvis.name = "Pelvis"
	pelvis.position.y = WAIST_Y
	body.add_child(pelvis)
	var chest := Node3D.new()
	chest.name = "Chest"
	body.add_child(chest)

	# biodra, a pod nimi nogi: udo, kolano, łydka i but z noskiem i obcasem
	_mesh(pelvis, _loft("hips", [[-0.26, 0.09, 0.08], [-0.14, 0.15, 0.115], [0.03, 0.165, 0.115]], 10, 2.4), trousers)
	var thigh_mesh := _loft("thigh", [[0.03, 0.07, 0.075], [-0.05, 0.082, 0.088], [-0.24, 0.074, 0.08],
		[-THIGH_LEN, 0.06, 0.064]], 8)
	var shin_mesh := _loft("shin", [[0.0, 0.06, 0.064], [-0.13, 0.058, 0.066, 0.012], [-0.3, 0.048, 0.052, 0.006],
		[-SHIN_LEN, 0.046, 0.05]], 8)
	# but toczony wzdłuż stopy (po obrocie +Y bryły to pięta, -Y to nosek), podeszwa płaska
	var shoe_mesh := _loft("shoe", [[0.085, 0.034, 0.028, -0.003], [0.05, 0.046, 0.04, -0.015],
		[-0.05, 0.05, 0.036, -0.011], [-0.14, 0.048, 0.03, -0.005], [-0.185, 0.04, 0.024, 0.001], [-0.2, 0.025, 0.016, 0.006]], 8, 2.6)
	for side in [-1.0, 1.0]:
		var thigh := _limb(pelvis, "LegL" if side < 0.0 else "LegR", Vector3(0.09 * side, HIP_Y - WAIST_Y, 0), THIGH_LEN, thigh_mesh, trousers)
		var shin := _limb(thigh.get_node("End"), "Shin", Vector3.ZERO, SHIN_LEN, shin_mesh, trousers)
		_mesh(shin, _sphere(0.061), trousers)
		var foot := Node3D.new()
		foot.name = "Foot"
		shin.get_node("End").add_child(foot)
		_mesh(foot, shoe_mesh, shoe, Vector3.ZERO, Vector3(PI / 2.0, 0, 0))
		_mesh(foot, _box(Vector3(0.07, 0.022, 0.07)), shoe, Vector3(0, -0.025, 0.045))

	# tułów: talia, klatka, barki opadające do szyi; płaszcz przepasany paskiem
	_mesh(chest, _loft("torso", [[0.97, 0.185, 0.13], [1.06, 0.18, 0.125], [1.2, 0.198, 0.14, -0.006],
		[1.34, 0.214, 0.14, -0.006], [1.43, 0.21, 0.124], [1.49, 0.15, 0.1, 0.004], [1.535, 0.07, 0.068, 0.008]], 12, 2.6), coat_mat)
	_mesh(chest, _loft("belt", [[1.0, 0.192, 0.137], [1.05, 0.19, 0.135]], 12, 2.6), trim)
	# dół płaszcza z czterech pół na zawiasach w talii; z przodu rozcięcie, z tyłu rozporek
	var flap_mat := coat_mat.duplicate() as StandardMaterial3D
	flap_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var hem := Vector2(0.28, 0.235) if noir else Vector2(0.26, 0.22)
	var coat_len := COAT_LEN + (0.12 if noir else 0.0)
	for f in [["FlapFR", 6.0, 94.0], ["FlapBR", 86.0, 181.0], ["FlapBL", 179.0, 274.0], ["FlapFL", 266.0, 354.0]]:
		var flap := MeshInstance3D.new()
		flap.name = f[0]
		flap.mesh = _panel(f[1], f[2], Vector2(0.192, 0.137), hem, coat_len, 5)
		flap.material_override = flap_mat
		pelvis.add_child(flap)

	# głowa: kaptur, zwykła twarz albo protagonista w fedorze
	if noir:
		_build_noir_details(chest, coat_mat)
	elif look == Look.MASKED:
		_build_masked_head(chest)
	elif hooded:
		_mesh(chest, _loft("hood", [[1.5, 0.1, 0.1, 0.02], [1.6, 0.15, 0.16, 0.02], [1.73, 0.168, 0.178, 0.02],
			[1.84, 0.13, 0.15, 0.03], [1.9, 0.05, 0.07, 0.04]], 10), coat_mat)
	else:
		_build_head(chest, skin)
		if hat:
			var hat_mat := mat(Color(0.08, 0.07, 0.06), 0.3)
			_mesh(chest, _loft("hat_brim", [[1.822, 0.17, 0.18], [1.83, 0.19, 0.2], [1.84, 0.17, 0.18]], 12), hat_mat)
			_mesh(chest, _loft("hat_crown", [[1.83, 0.097, 0.108], [1.92, 0.092, 0.104], [1.945, 0.07, 0.08]], 10), hat_mat)
		else:
			_mesh(chest, _loft("hair", [[1.73, 0.093, 0.09, 0.02], [1.8, 0.093, 0.102, 0.012],
				[1.86, 0.07, 0.08, 0.01], [1.885, 0.03, 0.036, 0.01]], 10, 2.2), mat(Color(0.07, 0.05, 0.04), 0.7))

	# ręce w rękawach płaszcza; lewa ma uchwyt na broń
	var hand_mat := skin if noir else glove
	var arm_l := _arm(chest, "ArmL", Vector3(-SHOULDER.x, SHOULDER.y, 0), coat_mat, hand_mat)
	var arm_r := _arm(chest, "ArmR", SHOULDER, coat_mat, hand_mat)
	(arm_l.get_node("End/Elbow") as Node3D).rotation.x = ELBOW_REST
	(arm_r.get_node("End/Elbow") as Node3D).rotation.x = ELBOW_REST
	var holder := Node3D.new()
	holder.name = "Weapon"
	arm_l.get_node("End/Elbow/Hand").add_child(holder)

	if umbrella_color != null:
		arm_r.rotation.x = UMB_UPPER
		(arm_r.get_node("End/Elbow") as Node3D).rotation.x = UMB_ELBOW
		var umb := Node3D.new()
		umb.name = "Umbrella"
		umb.position = CANOPY_POS
		body.add_child(umb)
		_build_umbrella(umb, umbrella_color)
		# kij od czaszy do dłoni (dłoń liczona dla spoczynkowej pozy ręki), poniżej dłoni rączka
		var grip := SHOULDER + _dir(UMB_UPPER) * UPPER_ARM + _dir(UMB_UPPER + UMB_ELBOW) * FOREARM
		var top := CANOPY_POS
		var axis := (top - grip).normalized()
		var stick := _mesh(body, _cyl(0.012, 0.012, top.distance_to(grip), 5),
			mat(Color(0.1, 0.1, 0.1), 0.4, 0.6), (top + grip) * 0.5)
		stick.name = "Stick"
		stick.basis = Basis(Quaternion(Vector3.UP, axis))
		var handle := _mesh(body, _cyl(0.02, 0.023, 0.17, 6), mat(Color(0.16, 0.08, 0.04), 0.5), grip - axis * 0.04)
		handle.name = "Handle"
		handle.basis = stick.basis

	if noir and use_model:
		_attach_model(root, coat)
	return root


## Podmienia bryły protagonisty na model ze szkieletem. Bez zaimportowanego modelu nic nie robi.
static func _attach_model(figure: Node3D, coat: Color) -> void:
	var model := Model.new()
	model.name = "Model"
	if not model.setup(figure, rig(figure), coat):
		model.free()
		return
	for part: MeshInstance3D in figure.find_children("*", "MeshInstance3D", true, false):
		part.visible = false
	figure.add_child(model)


## Głowa z żuchwą i nosem na szyi.
static func _build_head(chest: Node3D, skin: Material) -> void:
	_mesh(chest, _loft("neck", [[1.5, 0.058, 0.06, 0.012], [1.63, 0.05, 0.055, 0.012]], 8), skin)
	_mesh(chest, _loft("head", [[1.578, 0.03, 0.036, -0.036], [1.61, 0.062, 0.074, -0.016], [1.67, 0.081, 0.094, -0.005],
		[1.74, 0.089, 0.1], [1.8, 0.087, 0.098, 0.005], [1.85, 0.066, 0.076, 0.006], [1.877, 0.03, 0.034, 0.006]], 10, 2.2), skin)
	_mesh(chest, _box(Vector3(0.024, 0.045, 0.03)), skin, Vector3(0, 1.695, -0.1), Vector3(-0.3, 0, 0))


## Kominiarka: głowa w czarnej dzianinie, przez wycięcie widać pasek skóry i blade oczy.
static func _build_masked_head(chest: Node3D) -> void:
	_build_head(chest, mat(Color(0.025, 0.025, 0.03), 0.95))
	_mesh(chest, _box(Vector3(0.11, 0.03, 0.03)), mat(Color(0.46, 0.34, 0.27), 0.7), Vector3(0, 1.745, -0.088))
	var eye_mat := mat(Color(0.85, 0.85, 0.8))
	eye_mat.emission_enabled = true
	eye_mat.emission = Color(0.9, 0.88, 0.8)
	eye_mat.emission_energy_multiplier = 0.8
	for side in [-1.0, 1.0]:
		_mesh(chest, _box(Vector3(0.018, 0.012, 0.01)), eye_mat, Vector3(0.03 * side, 1.745, -0.104))
	# zrolowany brzeg czapki nad czołem
	_mesh(chest, _loft("beanie_rim", [[1.81, 0.09, 0.1], [1.84, 0.088, 0.098]], 10, 2.2), mat(Color(0.04, 0.04, 0.045), 0.95))


## Protagonista: twarz w cieniu, świecące oczy, kołnierz pod nos, fedora, klapy, guziki i klamra.
static func _build_noir_details(chest: Node3D, coat_mat: StandardMaterial3D) -> void:
	_build_head(chest, mat(Color(0.015, 0.015, 0.02), 0.9))
	# oczy: samo światło, bez cienia; mocna emisja, żeby przebiły się przez paletę i piksele
	var eye_mat := mat(Color(0.9, 0.95, 1.0))
	eye_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	eye_mat.emission_enabled = true
	eye_mat.emission = Color(0.85, 0.92, 1.0)
	eye_mat.emission_energy_multiplier = 3.0
	for side in [-1.0, 1.0]:
		var eye := _mesh(chest, _box(Vector3(0.034, 0.015, 0.02)), eye_mat,
			Vector3(0.037 * side, 1.742, -0.09), Vector3(0, -0.3 * side, -0.16 * side))
		eye.name = "EyeL" if side < 0.0 else "EyeR"
		eye.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# postawiony kołnierz: rozszerza się ku górze i zasłania dół twarzy, z przodu rozcięty
	var open_mat := coat_mat.duplicate() as StandardMaterial3D
	open_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var collar := MeshInstance3D.new()
	collar.name = "Collar"
	collar.mesh = _panel(32.0, 328.0, Vector2(0.128, 0.135), Vector2(0.1, 0.095), 0.21, 10)
	collar.material_override = open_mat
	collar.position = Vector3(0, 1.705, 0.008)
	chest.add_child(collar)

	# klapy w szpic, dwurzędowe guziki i klamra paska
	var lapel := mat(coat_mat.albedo_color.lightened(0.07), 0.3)
	var metal := mat(Color(0.3, 0.3, 0.34), 0.35, 0.6)
	for side in [-1.0, 1.0]:
		_mesh(chest, _box(Vector3(0.078, 0.27, 0.012)), lapel, Vector3(0.06 * side, 1.335, -0.146), Vector3(0.1, 0, -0.27 * side))
		for y in [1.1, 1.18]:
			_mesh(chest, _cyl(0.013, 0.013, 0.01, 6), metal, Vector3(0.055 * side, y, -0.133), Vector3(PI / 2.0, 0, 0))
	_mesh(chest, _box(Vector3(0.055, 0.042, 0.014)), metal, Vector3(0, 1.025, -0.139))

	# fedora: rondo opuszczone z przodu, zwężająca się główka z wgnieceniem i wstążka
	var fedora := Node3D.new()
	fedora.name = "Fedora"
	fedora.position = Vector3(0, 1.812, 0.006)
	fedora.rotation.x = -0.1
	chest.add_child(fedora)
	var felt := mat(Color(0.035, 0.035, 0.045), 0.45)
	_mesh(fedora, _loft("fedora_brim", [[-0.008, 0.19, 0.205], [0.0, 0.222, 0.242], [0.009, 0.19, 0.205]], 14), felt)
	# główka wyższa z tyłu niż z przodu i ściśnięta ku przodowi, jak po chwycie palcami
	_mesh(fedora, _loft("fedora_crown", [[0.0, 0.1, 0.114], [0.06, 0.094, 0.11], [0.12, 0.084, 0.102, 0.006],
		[0.142, 0.07, 0.09, 0.012], [0.146, 0.04, 0.06, 0.016]], 12, 2.4), felt, Vector3.ZERO, Vector3(0.1, 0, 0))
	_mesh(fedora, _loft("fedora_band", [[0.006, 0.103, 0.117], [0.036, 0.1, 0.115]], 12, 2.2), mat(Color(0.12, 0.03, 0.03), 0.6))
	_mesh(fedora, _box(Vector3(0.03, 0.02, 0.12)), mat(Color(0.012, 0.012, 0.016), 0.6), Vector3(0, 0.133, 0.0), Vector3(0.1, 0, 0))


static func set_umbrella_color(figure: Node3D, color: Color) -> void:
	var canopy := figure.get_node_or_null("Body/Umbrella/Canopy") as MeshInstance3D
	if canopy:
		(canopy.material_override as StandardMaterial3D).albedo_color = color
	var ribs := figure.get_node_or_null("Body/Umbrella/Ribs") as MeshInstance3D
	if ribs:
		(ribs.get_surface_override_material(0) as StandardMaterial3D).albedo_color = _rib_color(color)
	var model := figure.get_node_or_null("Model") as Model
	if model:
		model.set_umbrella_color(color, _rib_color(color))


# ---------------------------------------------------------------- parasol

const UMB_RIBS := 8
const UMB_RADIUS := 0.8
const UMB_TOP := 0.15      # wysokość szczytu względem węzła Umbrella
const UMB_DEPTH := 0.3     # o ile brzeg jest niżej niż szczyt

static var _canopy_mesh: ArrayMesh
static var _ribs_mesh: ArrayMesh
static var _tip_mat: StandardMaterial3D


## Punkt na żebrze: kopuła, która przy brzegu opada coraz szybciej.
static func _rib_point(angle: float, r: float) -> Vector3:
	var y := UMB_TOP - UMB_DEPTH * pow(r / UMB_RADIUS, 1.7)
	return Vector3(sin(angle) * r, y, -cos(angle) * r)


## Żebra mają być widoczne na każdym kolorze: na jasnym ciemniejsze, na ciemnym jaśniejsze.
static func _rib_color(c: Color) -> Color:
	return c.darkened(0.55) if c.get_luminance() > 0.12 else Color(0.32, 0.33, 0.36)


static func _add_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	# płaskie cieniowanie: każdy płat ma własną normalną, więc czasza wygląda na szytą z klinów
	var n := (b - a).cross(c - a).normalized()
	if n.y < 0.0:
		n = -n
	for v in [a, b, c]:
		st.set_normal(n)
		st.add_vertex(v)


static func _make_canopy_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var nr := 5
	var na := 4
	for i in UMB_RIBS:
		var a0 := TAU * i / UMB_RIBS
		var a1 := TAU * (i + 1) / UMB_RIBS
		var grid := []
		for k in nr + 1:
			var r := UMB_RADIUS * k / nr
			var t := float(k) / nr
			var row := []
			for j in na + 1:
				var f := float(j) / na
				# materiał napięty prosto między żebrami (cięciwa), przy brzegu podciągnięty: falbanka
				var p := _rib_point(a0, r).lerp(_rib_point(a1, r), f)
				var sag := sin(PI * f) * pow(t, 3.0)
				p.x *= 1.0 - 0.055 * sag
				p.z *= 1.0 - 0.055 * sag
				p.y += 0.045 * sag
				row.append(p)
			grid.append(row)
		for k in nr:
			for j in na:
				_add_tri(st, grid[k][j], grid[k + 1][j], grid[k + 1][j + 1])
				_add_tri(st, grid[k][j], grid[k + 1][j + 1], grid[k][j + 1])
	return st.commit()


static func _make_ribs_mesh() -> ArrayMesh:
	# powierzchnia 0: szwy żeber na wierzchu czaszy; powierzchnia 1: metalowe końcówki i szczyt
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w := 0.022
	var lift := Vector3(0, 0.01, 0)
	for i in UMB_RIBS:
		var a := TAU * i / UMB_RIBS
		var side := Vector3(cos(a), 0, sin(a)) * w
		var steps := 6
		for k in steps:
			var r0 := 0.03 + (UMB_RADIUS - 0.03) * k / steps
			var r1 := 0.03 + (UMB_RADIUS - 0.03) * (k + 1) / steps
			var p0 := _rib_point(a, r0) + lift
			var p1 := _rib_point(a, r1) + lift
			_add_tri(st, p0 - side, p1 - side, p1 + side)
			_add_tri(st, p0 - side, p1 + side, p0 + side)
	var ribs := st.commit()

	var tips := SurfaceTool.new()
	tips.begin(Mesh.PRIMITIVE_TRIANGLES)
	var boxes := []
	for i in UMB_RIBS:
		var a := TAU * i / UMB_RIBS
		# końcówka wystaje kawałek za brzeg materiału
		boxes.append([_rib_point(a, UMB_RADIUS + 0.035), 0.022])
	boxes.append([Vector3(0, UMB_TOP + 0.05, 0), 0.025])
	for b in boxes:
		var c: Vector3 = b[0]
		var h: float = b[1]
		var bm := BoxMesh.new()
		bm.size = Vector3(h * 2.0, h * (4.0 if c.y > UMB_TOP else 2.0), h * 2.0)
		tips.append_from(bm, 0, Transform3D(Basis.IDENTITY, c))
	return tips.commit(ribs)


static func _build_umbrella(umb: Node3D, color: Color) -> void:
	if _canopy_mesh == null:
		_canopy_mesh = _make_canopy_mesh()
		_ribs_mesh = _make_ribs_mesh()
		_tip_mat = mat(Color(0.75, 0.76, 0.8), 0.3, 0.7)

	var canopy := MeshInstance3D.new()
	canopy.name = "Canopy"
	canopy.mesh = _canopy_mesh
	var cmat := mat(color, 0.15)
	cmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	canopy.material_override = cmat
	umb.add_child(canopy)

	var ribs := MeshInstance3D.new()
	ribs.name = "Ribs"
	ribs.mesh = _ribs_mesh
	ribs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var rmat := mat(_rib_color(color), 0.3, 0.3)
	rmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	ribs.set_surface_override_material(0, rmat)
	ribs.set_surface_override_material(1, _tip_mat)
	umb.add_child(ribs)


## Wkłada broń do lewej dłoni (poprzednią usuwa).
static func set_weapon(figure: Node3D, kind: int) -> void:
	var holder := rig(figure).weapon_holder
	for c in holder.get_children():
		c.queue_free()
	# obrót uchwytu to poza poprzedniej broni (np. miecz niesiony za plecami): nowa zaczyna od zera
	holder.rotation = Vector3.ZERO
	figure.set_meta("weapon", kind)
	# model zaciska dłoń tylko na broni z rękojeścią; kula czaru unosi się pod otwartą dłonią
	figure.set_meta("grip", kind in [Weapon.SWORD, Weapon.PISTOL, Weapon.SHOTGUN])
	var w := Node3D.new()
	holder.add_child(w)
	# oś broni to -Z (do przodu); ręka zwisa w dół, więc pochylamy ją w stronę ziemi
	# niezbyt metaliczne: w nocy metal odbija głównie czerń, a broń ma być czytelna
	var steel := mat(Color(0.8, 0.83, 0.88), 0.3, 0.45)
	var dark := mat(Color(0.05, 0.05, 0.06), 0.35, 0.7)
	var along := Vector3(PI / 2.0, 0, 0)  # cylinder (oś Y) położony wzdłuż Z
	match kind:
		Weapon.SWORD:
			w.rotation.x = -1.05
			_mesh(w, _cyl(0.022, 0.022, 0.2, 6), mat(Color(0.12, 0.07, 0.04), 0.6), Vector3(0, 0, 0.0), along)
			var pommel := SphereMesh.new()
			pommel.radius = 0.035
			pommel.height = 0.07
			_mesh(w, pommel, steel, Vector3(0, 0, 0.11))
			_mesh(w, _box(Vector3(0.22, 0.035, 0.04)), steel, Vector3(0, 0, -0.11))
			_mesh(w, _box(Vector3(0.06, 0.018, 0.86)), steel, Vector3(0, 0, -0.56))
		Weapon.PISTOL:
			w.rotation.x = -0.95
			var gun := mat(Color(0.42, 0.44, 0.48), 0.35, 0.4)
			_mesh(w, _box(Vector3(0.05, 0.14, 0.07)), dark, Vector3(0, -0.04, 0.02), Vector3(0.25, 0, 0))
			_mesh(w, _box(Vector3(0.065, 0.08, 0.3)), gun, Vector3(0, 0.04, -0.09))
		Weapon.SHOTGUN:
			w.rotation.x = -0.95
			# w stylu Winchestera 1887: oksydowana stal, orzechowe drewno, dźwignia z pętlą
			var blued := mat(Color(0.3, 0.33, 0.4), 0.3, 0.45)
			var wood := mat(Color(0.36, 0.19, 0.08), 0.55)
			# wysoka komora z garbem zamka na górze
			_mesh(w, _box(Vector3(0.062, 0.11, 0.2)), blued, Vector3(0, 0.05, -0.09))
			_mesh(w, _box(Vector3(0.05, 0.03, 0.09)), blued, Vector3(0, 0.115, -0.04))
			# długa lufa i pod nią magazynek rurowy prawie do wylotu, spięte obejmą
			_mesh(w, _cyl(0.02, 0.02, 0.52, 6), blued, Vector3(0, 0.08, -0.45), along)
			_mesh(w, _cyl(0.016, 0.016, 0.44, 6), dark, Vector3(0, 0.038, -0.41), along)
			_mesh(w, _box(Vector3(0.05, 0.075, 0.02)), blued, Vector3(0, 0.06, -0.62))
			# krótkie łoże tuż przed komorą
			_mesh(w, _box(Vector3(0.062, 0.06, 0.15)), wood, Vector3(0, 0.05, -0.265))
			# prosta szyjka kolby nad dłonią i opadająca kolba
			_mesh(w, _box(Vector3(0.045, 0.07, 0.13)), wood, Vector3(0, 0.035, 0.06), Vector3(-0.2, 0, 0))
			_mesh(w, _box(Vector3(0.052, 0.13, 0.22)), wood, Vector3(0, 0.0, 0.22), Vector3(-0.1, 0, 0))
			# dźwignia na osi z przodu spodu komory: kabłąk spustu i pętla wokół dłoni
			var lever := Node3D.new()
			lever.name = "Lever"
			lever.position = Vector3(0, -0.005, -0.15)
			w.add_child(lever)
			_mesh(lever, _box(Vector3(0.018, 0.018, 0.17)), blued, Vector3(0, 0, 0.085))
			_mesh(lever, _box(Vector3(0.018, 0.05, 0.018)), blued, Vector3(0, -0.03, 0.06))
			_mesh(lever, _box(Vector3(0.018, 0.018, 0.13)), blued, Vector3(0, -0.075, 0.15))
			_mesh(lever, _box(Vector3(0.018, 0.075, 0.018)), blued, Vector3(0, -0.04, 0.215))
		Weapon.FIREBALL:
			_build_hand_orb(w, FIRE_CORE, FIRE_GLOW)
		Weapon.STORM_ORB:
			_build_hand_orb(w, STORM_CORE, STORM_GLOW)


## Materiał świecącej kuli: bez cieniowania, z mocną emisją, żeby przebił się przez paletę.
static func glow_mat(color: Color, energy := 3.0) -> StandardMaterial3D:
	var m := mat(color)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	m.disable_fog = true
	return m


## Kula czaru unosząca się tuż pod dłonią, z małym światłem, które oświetla płaszcz i deszcz.
static func _build_hand_orb(w: Node3D, core: Color, glow: Color) -> void:
	var orb := _mesh(w, _sphere(0.055), glow_mat(core), Vector3(0, -0.11, -0.02))
	orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var halo_mat := glow_mat(glow, 1.5)
	halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	halo_mat.albedo_color.a = 0.45
	var halo := _mesh(w, _sphere(0.085), halo_mat, orb.position)
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var light := OmniLight3D.new()
	light.light_color = glow
	light.light_energy = 1.2
	light.omni_range = 2.2
	light.light_volumetric_fog_energy = 1.5
	light.position = orb.position
	w.add_child(light)


## Animacja chodu i biegu. Zwraca nową fazę (pełny cykl 2*PI = dwa kroki).
## Długość kroku rośnie z prędkością, a kadencja wynika z prędkości i długości kroku,
## więc przy biegu kroki są i dłuższe, i częstsze. Stopa dotyka ziemi przy fazie PI/2 + k*PI.
static func animate(figure: Node3D, phase: float, speed: float, delta: float,
		walk_speed := 3.0, run_speed := 6.6) -> float:
	var r := rig(figure)
	var body := r.body
	var pelvis := r.pelvis
	var chest := r.chest
	var moving := speed > 0.2
	var walk_t := clampf(speed / walk_speed, 0.0, 1.0)
	var run_t := clampf((speed - walk_speed) / (run_speed - walk_speed), 0.0, 1.0)
	var step_len := lerpf(lerpf(0.55, 1.0, walk_t), 1.75, run_t)
	if moving:
		phase += delta * PI * speed / step_len
	var k := 1.0 - exp(-16.0 * delta)
	var on := 1.0 if moving else 0.0

	# wymach uda, zgięcie kolana w fazie przenoszenia i lekkie w fazie podporu
	var thigh_amp := lerpf(lerpf(0.25, 0.5, walk_t), 0.85, run_t) * on
	var knee_swing := lerpf(0.75, 1.7, run_t) * on
	var knee_stance := lerpf(0.06, 0.3, run_t) * on
	var thighs := [0.0, 0.0]
	for i in 2:
		var ph := phase + PI * i
		var leg := r.leg_l if i == 0 else r.leg_r
		var shin := leg.get_node("End/Shin") as Node3D
		var foot := shin.get_node("End/Foot") as Node3D
		var thigh := sin(ph) * thigh_amp
		var swing_phase := maxf(cos(ph), 0.0)
		var knee := -(knee_stance + knee_swing * swing_phase * swing_phase)
		leg.rotation.x = lerpf(leg.rotation.x, thigh, k)
		shin.rotation.x = lerpf(shin.rotation.x, knee, k)
		# stopa równolegle do ziemi, przy odbiciu lekko na palcach
		foot.rotation.x = lerpf(foot.rotation.x, -(thigh + knee) + 0.25 * swing_phase * on, k)
		thighs[i] = leg.rotation.x

	# poły płaszcza: nogi je rozchylają, a z prędkością odlatują do tyłu
	var drag := (0.08 * walk_t + 0.22 * run_t) * on
	var flutter := sin(phase * 2.0 + 0.7) * 0.05 * (walk_t + run_t) * on
	var flaps := {"FlapFL": [0, true], "FlapBL": [0, false], "FlapFR": [1, true], "FlapBR": [1, false]}
	for flap_name in flaps:
		var flap := pelvis.get_node(flap_name) as Node3D
		var side: int = flaps[flap_name][0]
		var front: bool = flaps[flap_name][1]
		var t: float = thighs[side]
		var target := maxf(t * 0.85, 0.0) - drag * 0.3 if front else minf(t * 0.5, 0.0) - drag - flutter
		flap.rotation.x = lerpf(flap.rotation.x, target, k)

	# biodra skręcają się za wysuniętą nogą, barki w przeciwną stronę (bez kołysania na boki)
	var s := sin(phase) if moving else 0.0
	var twist := lerpf(0.12, 0.2, run_t) * walk_t * on
	pelvis.rotation.y = lerpf(pelvis.rotation.y, -s * twist, k)
	chest.rotation.y = lerpf(chest.rotation.y, s * twist * 0.8, k)

	# pewna postawa: lekkie pochylenie do przodu, mocniejsze w biegu
	body.rotation.x = lerpf(body.rotation.x, -(0.05 * walk_t + 0.24 * run_t) * on, 8.0 * delta)
	body.rotation.z = lerpf(body.rotation.z, 0.0, k)
	# wysokość: najniżej tuż po postawieniu stopy, najwyżej przy mijaniu nóg / w locie
	var a := absf(s)
	var bob_walk := -(1.0 - cos(thigh_amp * a)) * LEG_LEN * 0.8
	var bob_run := 0.05 * (1.0 - a) - 0.07
	body.position.y = lerpf(body.position.y, lerpf(bob_walk, bob_run, run_t) * on, k)

	# ręce: wymach przeciwny do nóg; w biegu większy i z ręką wysuniętą do przodu
	# (postać z meta "custom_arms" — np. Cień — ustawia ręce sama)
	if figure.has_meta("custom_arms"):
		return phase
	var arm_amp := lerpf(lerpf(0.2, 0.45, walk_t), 0.85, run_t) * on
	var arm_bias := 0.25 * run_t * on
	# łokieć zawsze lekko ugięty; mocniej, gdy ręka idzie do przodu, i w biegu
	var bend := ELBOW_REST + (0.12 * walk_t + 0.95 * run_t) * on
	var arm_l := r.arm_l
	var elbow_l := r.elbow_l
	arm_l.rotation.x = lerpf(arm_l.rotation.x, -s * arm_amp * 0.8 + arm_bias, k)
	arm_l.rotation.z = lerpf(arm_l.rotation.z, -0.16, k)
	elbow_l.rotation.x = lerpf(elbow_l.rotation.x, bend + maxf(-s, 0.0) * arm_amp * 0.6, k)
	var arm_r := r.arm_r
	var elbow_r := r.elbow_r
	var umb := r.umbrella
	if umb:
		umb.rotation.z = lerpf(umb.rotation.z, sin(phase * 0.5) * 0.04 * walk_t, 6.0 * delta)
		umb.rotation.x = lerpf(umb.rotation.x, 0.12 * run_t * on, 6.0 * delta)
		arm_r.rotation.x = lerpf(arm_r.rotation.x, UMB_UPPER + s * 0.03 * walk_t, k)
		elbow_r.rotation.x = lerpf(elbow_r.rotation.x, UMB_ELBOW, k)
		# barki się skręcają, a parasol ma zostać nad głową: ręka kompensuje skręt
		arm_r.rotation.y = lerpf(arm_r.rotation.y, -chest.rotation.y, k)
	else:
		arm_r.rotation.x = lerpf(arm_r.rotation.x, s * arm_amp + arm_bias, k)
		arm_r.rotation.z = lerpf(arm_r.rotation.z, 0.16, k)
		elbow_r.rotation.x = lerpf(elbow_r.rotation.x, bend + maxf(s, 0.0) * arm_amp * 0.6, k)
	return phase


## Numer kolejnego kroku; zmiana wartości oznacza, że stopa właśnie dotknęła ziemi.
static func step_index(phase: float) -> int:
	return floori((phase - PI / 2.0) / PI)
