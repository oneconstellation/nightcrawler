## Podgląd protagonisty w silniku: po lewej same bryły proceduralne z figure.gd, obok postać z gry
## (model z Blendera sterowany zawiasami, ze strzelbą w dłoni) z przodu, z boku i z tyłu.
## Zapisuje zrzut i kończy. Potrzebuje okna (bez --headless nie ma renderera).
## Użycie: godot --path . --script tools/preview_protagonist.gd [-- ścieżka.png]
extends SceneTree

const Figure = preload("res://scripts/figure.gd")
const Classes = preload("res://scripts/classes.gd")

const DEFAULT_PATH := "res://docs/podglad-protagonisty-glb.png"
const SPACING := 1.9


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var path: String = args[0] if args.size() > 0 else DEFAULT_PATH
	root.size = Vector2i(1280, 720)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.19, 0.21, 0.28)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.6, 0.7)
	env.ambient_light_energy = 0.5
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	root.add_child(world_env)
	for dir: Vector3 in [Vector3(-50, 30, 0), Vector3(-25, -140, 0)]:
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = dir
		sun.light_energy = 1.6
		root.add_child(sun)

	var umbrella: Color = Classes.get_class_info(Classes.Id.HUNTER).umbrella
	var coat := Color(0.1, 0.1, 0.13)
	var procedural := Figure.build(coat, umbrella, Figure.Look.NOIR, false)
	Figure.set_weapon(procedural, Figure.Weapon.SHOTGUN)
	_place(procedural, 0, 25.0)
	for i in 3:
		var figure := Figure.build(coat, umbrella, Figure.Look.NOIR)
		Figure.set_weapon(figure, Figure.Weapon.SHOTGUN)
		_place(figure, i + 1, [25.0, 100.0, 195.0][i])

	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 4.2
	camera.position = Vector3(SPACING * 1.5, 1.15, -10.0)
	camera.rotation_degrees = Vector3(0, 180, 0)
	root.add_child(camera)

	for i in 20:
		await process_frame
	await RenderingServer.frame_post_draw
	var err := root.get_texture().get_image().save_png(path)
	print("Zapisano %s" % path if err == OK else "Nie udało się zapisać %s" % path)
	quit(0 if err == OK else 1)


## Postacie patrzą w -Z, kamera stoi po stronie -Z, więc kąt 0 to widok z przodu.
func _place(figure: Node3D, slot: int, angle: float) -> void:
	figure.position.x = SPACING * (3 - slot)
	figure.rotation_degrees.y = angle
	root.add_child(figure)
