## Samochód jadący prosto wzdłuż ulicy; za krawędzią miasta wraca na drugi koniec.
## Zatrzymuje się, gdy pieszy (grupa "walkers") stoi na jego pasie.
extends Node3D

var direction := Vector3.FORWARD
var cruise_speed := 10.0
var wrap_limit := 150.0
var _speed := 0.0


func _ready() -> void:
	# pauza zatrzymuje ruch uliczny (main.gd)
	add_to_group("traffic")


func _process(delta: float) -> void:
	var target := cruise_speed
	for w in get_tree().get_nodes_in_group("walkers"):
		var to_p: Vector3 = w.global_position - global_position
		var ahead := to_p.dot(direction)
		if ahead > 0.0 and ahead < 9.0 and (to_p - direction * ahead).length() < 2.0:
			target = 0.0
			break
	_speed = move_toward(_speed, target, (14.0 if target < _speed else 5.0) * delta)
	global_position += direction * _speed * delta
	if global_position.dot(direction) > wrap_limit:
		global_position -= direction * wrap_limit * 2.0
