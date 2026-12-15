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
## true na pauzie: odnowienia stoją (gracz nie skraca ich, wciskając Esc)
var paused := false
## chód i bieg właściciela w skali 0..1 (x = chód, y = bieg, jak w Figure.animate); gracz ustawia
## je co klatkę przed `update`, żeby broń mogła dobrać pozę, w której jest noszona
var gait := Vector2.ZERO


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


## Czas dla efektów w locie (smugi, łuski, iskry, ślad ostrza): na pauzie stoi w miejscu.
func fx_delta(delta: float) -> float:
	return 0.0 if paused else delta


## Przerywa trwający atak (pauza): broń opada i nic więcej nie trafia.
func cancel_attack() -> void:
	pass


## Gracz ruszył z miejsca (np. broń palna przestaje celować).
func on_owner_moved() -> void:
	pass


## Sprząta trwające efekty i odnowienie (nowa rozgrywka, powrót do menu, zmiana klasy).
func reset() -> void:
	pass
