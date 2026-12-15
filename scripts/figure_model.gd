## Model protagonisty z Blendera (art/protagonist/protagonist.glb) sterowany zawiasami z figure.gd.
## Zawiasy zostają w drzewie jako niewidoczne źródło pozy: animacja chodu, pozy walki i papieros
## dalej obracają węzły `Node3D`, a ten skrypt co klatkę przenosi ich ruch na kości szkieletu.
## Broń i papieros wiszą na zawiasach dłoni jak dotąd. Do cutscen z `AnimationPlayer` wystarczy
## ustawić `driven = false`.
extends Node3D

const Rig = preload("res://scripts/figure_rig.gd")

const MODEL_PATH := "res://art/protagonist/protagonist.glb"
## animacja z pozą dłoni na rączce parasola (palce i kciuk ustawione w Blenderze)
const GRIP_ANIMATION := "idle_umbrella"
const SKELETON_PATH := "Armature/Skeleton3D"
## zgięcie palców lewej dłoni (Fingers, Fingers2): luźna, zaciśnięta na broni i przymknięta,
## gdy broń jest schowana pod płaszcz (wtedy dłoń trzyma papierosa i idzie do ust)
const FINGERS_OPEN := Vector2(0.15, 0.2)
const FINGERS_FIST := Vector2(1.0, 1.1)
const FINGERS_PINCH := Vector2(0.75, 0.95)

## false wyłącza sterowanie z zawiasów (szkielet słucha wtedy tylko AnimationPlayera)
var driven := true
var skeleton: Skeleton3D
var animation_player: AnimationPlayer

var _figure: Node3D
var _rig: Rig
var _body_mesh: MeshInstance3D
var _umbrella_mesh: MeshInstance3D
## kości w kolejności od korzenia; dla każdej null albo opis powiązania z zawiasem
var _order: PackedInt32Array
var _links := {}
var _globals: Array[Transform3D] = []
var _canopy_mat: StandardMaterial3D
var _ribs_mat: StandardMaterial3D
var _fingers_l := FINGERS_OPEN


## Wczytuje model i wiąże kości z zawiasami sylwetki. Zwraca false, jeśli modelu nie ma
## (np. przed pierwszym importem zasobów): postać zostaje wtedy przy bryłach proceduralnych.
func setup(figure: Node3D, rig: Rig, coat: Color) -> bool:
	if not ResourceLoader.exists(MODEL_PATH):
		return false
	var scene := load(MODEL_PATH) as PackedScene
	if scene == null:
		return false
	var instance := scene.instantiate()
	skeleton = instance.get_node_or_null(SKELETON_PATH) as Skeleton3D
	if skeleton == null:
		instance.free()
		return false
	add_child(instance)
	_figure = figure
	_rig = rig
	animation_player = instance.get_node_or_null("AnimationPlayer") as AnimationPlayer
	_body_mesh = skeleton.get_node_or_null("BodyMesh") as MeshInstance3D
	_umbrella_mesh = skeleton.get_node_or_null("UmbrellaMesh") as MeshInstance3D
	# sterownik ma liczyć kości po wszystkich skryptach, które w tej klatce ruszały zawiasami
	process_priority = 100

	_link_bones()
	_setup_materials(coat)
	if rig.umbrella == null:
		if _umbrella_mesh:
			_umbrella_mesh.visible = false
	else:
		_pose_from_animation(["Fingers.R", "Fingers2.R", "Thumb.R"])
	_apply_fingers()
	_update_bones()
	return true


func set_umbrella_color(color: Color, ribs: Color) -> void:
	if _canopy_mat:
		_canopy_mat.albedo_color = color
	if _ribs_mat:
		_ribs_mat.albedo_color = ribs


func _process(delta: float) -> void:
	if not driven:
		return
	var target := FINGERS_OPEN
	if _rig.weapon_holder != null and not _rig.weapon_holder.visible:
		target = FINGERS_PINCH
	elif _figure.get_meta("grip", false):
		# pięść tylko na broni z rękojeścią; kula czaru unosi się pod otwartą dłonią
		target = FINGERS_FIST
	if not _fingers_l.is_equal_approx(target):
		_fingers_l = _fingers_l.lerp(target, 1.0 - exp(-18.0 * delta))
		_apply_fingers()
	_update_bones()


# ---------------------------------------------------------------- kości

func _link_bones() -> void:
	var pelvis := _rig.pelvis
	var hinges := {
		"Body": _rig.body, "Pelvis": pelvis, "Chest": _rig.chest,
		"Arm.L": _rig.arm_l, "Forearm.L": _rig.elbow_l, "Hand.L": _rig.hand_l,
		"Arm.R": _rig.arm_r, "Forearm.R": _rig.elbow_r, "Hand.R": _rig.hand_r,
		"Leg.L": _rig.leg_l, "Shin.L": _rig.leg_l.get_node("End/Shin"), "Foot.L": _rig.leg_l.get_node("End/Shin/End/Foot"),
		"Leg.R": _rig.leg_r, "Shin.R": _rig.leg_r.get_node("End/Shin"), "Foot.R": _rig.leg_r.get_node("End/Shin/End/Foot"),
		"FlapF.R": pelvis.get_node("FlapFR"), "FlapB.R": pelvis.get_node("FlapBR"),
		"FlapB.L": pelvis.get_node("FlapBL"), "FlapF.L": pelvis.get_node("FlapFL"),
	}
	for bone_name: String in hinges:
		var bone := skeleton.find_bone(bone_name)
		var hinge: Node3D = hinges[bone_name]
		if bone < 0 or hinge == null:
			continue
		# ruch zawiasu względem pozy zerowej (same przesunięcia) przenosi pozę spoczynkową kości
		_links[bone] = {"hinge": hinge, "bind": Transform3D(Basis.IDENTITY, -_bind_origin(hinge)),
			"rest": skeleton.get_bone_global_rest(bone)}
	# parasol w modelu jest sztywny i obraca się w dłoni, a nie w środku czaszy jak węzeł w figure.gd
	var umbrella_bone := skeleton.find_bone("Umbrella")
	if umbrella_bone >= 0 and _rig.umbrella != null:
		var rest := skeleton.get_bone_global_rest(umbrella_bone)
		_links[umbrella_bone] = {"hinge": _rig.body, "bind": Transform3D(Basis.IDENTITY, -_bind_origin(_rig.body)),
			"rest": rest, "turn": _rig.umbrella, "pivot": rest.origin}

	_order = PackedInt32Array()
	var queue := skeleton.get_parentless_bones()
	while queue.size() > 0:
		var bone := queue[0]
		queue.remove_at(0)
		_order.append(bone)
		queue.append_array(skeleton.get_bone_children(bone))
	_globals.resize(skeleton.get_bone_count())


## Położenie zawiasu w układzie postaci dla pozy zerowej (wszystkie obroty zawiasów równe zero).
func _bind_origin(hinge: Node3D) -> Vector3:
	var origin := Vector3.ZERO
	var node: Node3D = hinge
	while node != _figure:
		origin += node.position
		node = node.get_parent() as Node3D
	return origin


## Przekształcenie zawiasu w układzie postaci.
func _figure_transform(hinge: Node3D) -> Transform3D:
	var t := hinge.transform
	var node := hinge.get_parent() as Node3D
	while node != _figure:
		t = node.transform * t
		node = node.get_parent() as Node3D
	return t


func _update_bones() -> void:
	for bone in _order:
		var parent := skeleton.get_bone_parent(bone)
		var parent_global := _globals[parent] if parent >= 0 else Transform3D.IDENTITY
		if not _links.has(bone):
			_globals[bone] = parent_global * skeleton.get_bone_pose(bone)
			continue
		var link: Dictionary = _links[bone]
		var motion: Transform3D = _figure_transform(link.hinge) * (link.bind as Transform3D)
		if link.has("turn"):
			var pivot: Vector3 = link.pivot
			var turn := Transform3D((link.turn as Node3D).basis, Vector3.ZERO)
			motion = motion * Transform3D(Basis.IDENTITY, pivot) * turn * Transform3D(Basis.IDENTITY, -pivot)
		var global: Transform3D = motion * (link.rest as Transform3D)
		_globals[bone] = global
		var local := parent_global.affine_inverse() * global
		skeleton.set_bone_pose_position(bone, local.origin)
		skeleton.set_bone_pose_rotation(bone, local.basis.orthonormalized().get_rotation_quaternion())


## Ustawia kościom pozę z pierwszej klatki animacji zapisanej w modelu.
func _pose_from_animation(bone_names: Array) -> void:
	if animation_player == null or not animation_player.has_animation(GRIP_ANIMATION):
		return
	var anim := animation_player.get_animation(GRIP_ANIMATION)
	for bone_name: String in bone_names:
		var bone := skeleton.find_bone(bone_name)
		var track := anim.find_track(NodePath("%s:%s" % [SKELETON_PATH, bone_name]), Animation.TYPE_ROTATION_3D)
		if bone >= 0 and track >= 0:
			skeleton.set_bone_pose_rotation(bone, anim.rotation_track_interpolate(track, 0.0))


## Zgięcie palców lewej dłoni: dodatni obrót wokół lokalnej osi X kości zaciska dłoń.
func _apply_fingers() -> void:
	for pair in [["Fingers.L", _fingers_l.x], ["Fingers2.L", _fingers_l.y]]:
		var bone := skeleton.find_bone(pair[0])
		if bone >= 0:
			var rest := skeleton.get_bone_rest(bone).basis.get_rotation_quaternion()
			skeleton.set_bone_pose_rotation(bone, rest * Quaternion(Vector3.RIGHT, pair[1]))


# ---------------------------------------------------------------- materiały

func _setup_materials(coat: Color) -> void:
	if _body_mesh:
		var coat_mat := _own_material(_body_mesh, "coat")
		if coat_mat:
			coat_mat.albedo_color = coat
		var trim := _own_material(_body_mesh, "coat_trim")
		if trim:
			trim.albedo_color = coat.darkened(0.5)
		var lapel := _own_material(_body_mesh, "coat_lapel")
		if lapel:
			lapel.albedo_color = coat.lightened(0.07)
		# oczy: samo światło, żeby przebiły się przez paletę i piksele (jak w figure.gd)
		var eyes := _own_material(_body_mesh, "eyes")
		if eyes:
			eyes.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if _umbrella_mesh:
		_canopy_mat = _own_material(_umbrella_mesh, "umbrella_canopy")
		_ribs_mat = _own_material(_umbrella_mesh, "umbrella_ribs")


## Kopia materiału powierzchni o danej nazwie, podpięta tylko do tej postaci (każda klasa w menu
## ma własny kolor parasola, a zaimportowane materiały są wspólne dla wszystkich kopii modelu).
func _own_material(mesh_instance: MeshInstance3D, material_name: String) -> StandardMaterial3D:
	var mesh := mesh_instance.mesh
	for surface in mesh.get_surface_count():
		var material := mesh.surface_get_material(surface) as StandardMaterial3D
		if material and material.resource_name == material_name:
			var copy := material.duplicate() as StandardMaterial3D
			mesh_instance.set_surface_override_material(surface, copy)
			return copy
	return null
