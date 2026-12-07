extends Node
## Wspólny interfejs broni gracza. Gracz, HUD i main.gd rozmawiają z bronią tylko przez
## te metody, więc nowa broń to nowa podklasa i jeden wpis w `Player.weapons`.

const Figure = preload("res://scripts/figure.gd")

## wstrząs kamery (np. strzał, cios kończący combo)
signal impact(strength: float)
## atak dosięgnął przeciwnika (do zatrzymania klatki i wstrząsu)
signal hit_landed(strength: float)

## sylwetka gracza; przypisanie od razu pobiera uchwyty do jej części
var figure: Node3D:
	set(v):
		figure = v
		rig = Figure.rig(v)
var rig: Figure.Rig


## Podstawowy atak w poziomym kierunku `dir`.
func attack(_dir: Vector3) -> void:
	pass


func has_skill() -> bool:
	return false


## Umiejętność specjalna; zwraca false, jeśli trwa odnowienie albo broń jej nie ma.
func skill(_dir: Vector3) -> bool:
	return false


## Ile zostało z odnowienia: 1 tuż po użyciu, 0 gdy broń jest gotowa.
func cooldown_ratio() -> float:
	return 0.0


## Czy HUD ma rozbłysnąć, gdy odnowienie dobiegnie końca (tylko dłuższe odnowienia).
func flashes_when_ready() -> bool:
	return false


## Czy celownik zastępuje kursor myszy (broń palna).
func uses_cursor_aim() -> bool:
	return false


## Wywoływane co klatkę po animacji chodu: nakłada pozę ataku i odświeża efekty.
func update(_delta: float) -> void:
	pass


## Czy trwający atak zatrzymuje postać w miejscu.
func blocks_movement() -> bool:
	return false


## Czy broń sama ustawia zwrot postaci (cios, celowanie), więc ruch ma go nie zmieniać.
func holds_facing() -> bool:
	return false


## Prędkość wypadu do przodu w trakcie ataku (stosowana zamiast chodu).
func lunge_velocity() -> Vector3:
	return Vector3.ZERO


## Gracz ruszył z miejsca (np. broń palna przestaje celować).
func on_owner_moved() -> void:
	pass


## Sprząta trwające efekty i odnowienie (nowa rozgrywka, powrót do menu, zmiana klasy).
func reset() -> void:
	pass
