## Eksportuje proceduralnego protagonistę (wariant noir, z parasolem) do .glb, żeby dało się go
## otworzyć w Blenderze. Postać jest w pozie zerowej: wszystkie zawiasy bez obrotu (ręce wzdłuż
## tułowia), bo z tej pozy powstaje szkielet w tools/blender/build_protagonist.py.
## Użycie: godot --headless --path . --script tools/export_protagonist.gd [-- ścieżka.glb]
## Bez okna Godot wypisuje przy tym serię błędów `mesh_get_surface_count` (atrapa renderera
## nie zna siatek); eksport i tak jest kompletny.
extends SceneTree

const Figure = preload("res://scripts/figure.gd")
const Classes = preload("res://scripts/classes.gd")

const DEFAULT_PATH := "res://art/protagonist/source/protagonist_raw.glb"


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var path: String = args[0] if args.size() > 0 else DEFAULT_PATH
	var umbrella: Color = Classes.get_class_info(Classes.Id.HUNTER).umbrella
	# same bryły proceduralne, bez modelu z Blendera (to z nich ten model powstaje)
	var figure := Figure.build(Color(0.1, 0.1, 0.13), umbrella, Figure.Look.NOIR, false)
	figure.name = "Protagonist"
	_reset_pose(figure)
	# eksporter glTF pomija węzły bez właściciela, a nazwy muszą być nadane przed eksportem
	root.add_child(figure)
	_own(figure, figure)

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_scene(figure, state)
	if err == OK:
		err = doc.write_to_filesystem(state, path)
	if err != OK:
		push_error("Eksport nie powiódł się: %s" % error_string(err))
		quit(1)
		return
	print("Zapisano %s (%d siatek, %d węzłów)" % [path, state.get_meshes().size(), state.get_nodes().size()])
	quit(0)


## Zeruje obroty zawiasów, które `build` ustawia pod pozę z parasolem (prawa ręka, łokcie).
func _reset_pose(figure: Node3D) -> void:
	var r := Figure.rig(figure)
	for hinge: Node3D in [r.arm_l, r.arm_r, r.elbow_l, r.elbow_r]:
		hinge.rotation = Vector3.ZERO


## Ustawia właściciela i nazywa bezimienne bryły po rodzicu (np. "Chest_Part3"), żeby w Blenderze
## było widać, do którego zawiasu należą.
func _own(node: Node, owner: Node) -> void:
	var part := 0
	for child in node.get_children():
		child.owner = owner
		if child is MeshInstance3D and String(child.name).begins_with("@"):
			part += 1
			child.name = "%s_Part%d" % [node.name, part]
		_own(child, owner)
