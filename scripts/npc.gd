## Przechodzień: wędruje między losowymi punktami siatki nawigacji.
extends CharacterBody3D

const Layers = preload("res://scripts/layers.gd")
const Figure = preload("res://scripts/figure.gd")

var speed := 1.5
var visual: Node3D
var agent: NavigationAgent3D
var _wait := 0.0
var _phase := 0.0
var _walking := false


func setup(rng: RandomNumberGenerator) -> void:
	speed = rng.randf_range(1.1, 1.9)
	var coats := [Color(0.1, 0.1, 0.12), Color(0.2, 0.18, 0.15), Color(0.12, 0.15, 0.2),
		Color(0.3, 0.1, 0.1), Color(0.15, 0.2, 0.15), Color(0.35, 0.33, 0.3)]
	var umbrellas := [Color(0.03, 0.03, 0.03), Color(0.03, 0.03, 0.03), Color(0.05, 0.1, 0.35),
		Color(0.7, 0.6, 0.05), Color(0.05, 0.3, 0.1), Color(0.5, 0.5, 0.55)]
	var umb = umbrellas[rng.randi() % umbrellas.size()] if rng.randf() < 0.75 else null
	visual = Figure.build(coats[rng.randi() % coats.size()], umb,
		Figure.Look.HAT if rng.randf() < 0.2 else Figure.Look.PLAIN)
	visual.scale = Vector3.ONE * rng.randf_range(0.92, 1.06)
	_wait = rng.randf_range(0.5, 3.0)


func _ready() -> void:
	# pauza zatrzymuje przechodniów (main.gd)
	add_to_group("traffic")
	collision_layer = Layers.NPC
	collision_mask = Layers.WORLD
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.8
	shape.shape = cap
	shape.position.y = 0.9
	add_child(shape)
	add_child(visual)
	agent = NavigationAgent3D.new()
	agent.path_desired_distance = 0.6
	agent.target_desired_distance = 0.5
	agent.radius = 0.5
	add_child(agent)


func _physics_process(delta: float) -> void:
	var dir := Vector3.ZERO
	if _walking:
		if agent.is_navigation_finished():
			_walking = false
			_wait = randf_range(1.0, 6.0)
		else:
			var to_next := agent.get_next_path_position() - global_position
			to_next.y = 0.0
			if to_next.length() > 0.05:
				dir = to_next.normalized()
	else:
		_wait -= delta
		if _wait <= 0.0:
			var map := get_world_3d().navigation_map
			if NavigationServer3D.map_get_iteration_id(map) > 0:
				var p := NavigationServer3D.map_get_random_point(map, 1, true)
				if p.distance_to(global_position) < 70.0:
					agent.target_position = p
					_walking = true
			_wait = 0.5

	velocity.x = lerpf(velocity.x, dir.x * speed, 1.0 - exp(-8.0 * delta))
	velocity.z = lerpf(velocity.z, dir.z * speed, 1.0 - exp(-8.0 * delta))
	velocity.y = -0.5 if is_on_floor() else velocity.y - 20.0 * delta
	move_and_slide()

	var flat := Vector2(velocity.x, velocity.z)
	if flat.length() > 0.2:
		visual.rotation.y = lerp_angle(visual.rotation.y, atan2(-flat.x, -flat.y), 1.0 - exp(-6.0 * delta))
	_phase = Figure.animate(visual, _phase, flat.length(), delta)
