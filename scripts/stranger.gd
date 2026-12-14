## Zamaskowany typek z czerwonym wykrzyknikiem nad głową: stoi w ciemnym miejscu niedaleko
## startu i czeka na rozmowę. Sam wybiera miejsce (najsłabiej oświetlony punkt siatki nawigacji
## wokół `search_center`, spełniający `allowed`), gdy tylko siatka jest gotowa. Gdy gracz podejdzie, odwraca się do niego;
## main.gd pokazuje wtedy podpowiedź „E – rozmawiaj” i otwiera okno dialogowe.
extends StaticBody3D

const Layers = preload("res://scripts/layers.gd")
const Figure = preload("res://scripts/figure.gd")

## z jakiej odległości (m) można zagadać
const TALK_RANGE := 2.4
## promień szukania miejsca wokół `search_center` (m)
const SEARCH_RADIUS := 16.0
const MARK_COLOR := Color(1.0, 0.08, 0.05)
const MARK_HEIGHT := 2.35

## start gracza: w tę stronę typek patrzy po ustawieniu
var anchor := Vector3.ZERO
## środek obszaru, w którym szuka ciemnego miejsca
var search_center := Vector3.ZERO
## światła miasta (latarnie, neony) do oceny, gdzie jest ciemno
var lights: Array[Light3D] = []
## funkcja dopuszczająca miejsce (np. tylko chodnik po drugiej stronie ulicy): func(p: Vector3) -> bool
var allowed := Callable()
## gracz, do którego się odwraca
var player: Node3D
## czy gracz już z nim rozmawiał (wtedy wita go inaczej); main.gd zeruje przy nowej grze
var talked := false
var visual: Node3D
var placed := false

var _mark: Node3D
var _t := 0.0
var _phase := 0.0
var _tries := 0


func _ready() -> void:
	collision_layer = Layers.NPC
	collision_mask = 0
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.8
	shape.shape = cap
	shape.position.y = 0.9
	add_child(shape)
	visual = build_visual()
	add_child(visual)
	_build_mark()
	visible = false


## Rozmowa (drzewo dla dialogue.gd): obaj nie wiedzą, kim są ani co robią w tym mieście.
const NAME := "Nieznajomy"
const TALK := {
	"start": {
		"line": "Nie patrz tak na mnie. Nie wiem, kim jestem. Obudziłem się tu, w deszczu, z tym na twarzy.",
		"replies": [
			{"text": "Ja też nie wiem, kim jestem. Ani co tu robię.", "next": "same"},
			{"text": "To zdejmij maskę.", "next": "mask"},
			{"text": "[Odejdź]"},
		],
	},
	"again": {
		"line": "Wróciłeś. Też nic sobie nie przypomniałeś, co?",
		"replies": [
			{"text": "Nic. Tylko deszcz i to miasto.", "next": "same"},
			{"text": "Opowiedz mi jeszcze o Cieniach.", "next": "shadows"},
			{"text": "[Odejdź]"},
		],
	},
	"mask": {
		"line": "Próbowałem. Pod spodem jest tylko więcej ciemności. Albo nie chcę wiedzieć, co tam jest.",
		"replies": [
			{"text": "Rozumiem. Ja też niczego nie pamiętam.", "next": "same"},
			{"text": "Muszę iść.", "next": "bye"},
		],
	},
	"same": {
		"line": "Więc jest nas dwóch. Miasto pamięta za nas, tylko nie chce nic powiedzieć.",
		"replies": [
			{"text": "Co my tu w ogóle robimy?", "next": "why"},
			{"text": "Wiesz coś o Cieniach?", "next": "shadows"},
			{"text": "Muszę iść.", "next": "bye"},
		],
	},
	"why": {
		"line": "Czekamy. Na świt. Na deszcz, który kiedyś przestanie padać. Jeszcze żadne z nich nie przyszło.",
		"replies": [
			{"text": "Wolę szukać, niż czekać.", "next": "bye"},
			{"text": "Wiesz coś o Cieniach?", "next": "shadows"},
		],
	},
	"shadows": {
		"line": "Przychodzą po tych, którzy zaczynają sobie przypominać. Jeśli cię gonią, jesteś blisko.",
		"replies": [
			{"text": "Blisko czego?", "next": "close"},
			{"text": "Muszę iść.", "next": "bye"},
		],
	},
	"close": {
		"line": "Prawdy. Albo końca. W tym mieście to jedno i to samo.",
		"replies": [
			{"text": "W takim razie dowiem się, który to z nich.", "next": "bye"},
		],
	},
	"bye": {
		"line": "Uważaj na siebie. A jeśli spotkasz kogoś, kto wie, kim jest... powiedz mu o mnie.",
		"replies": [
			{"text": "[Odejdź]"},
		],
	},
}


## Pierwszy węzeł rozmowy: inny, gdy gracz już tu był.
func talk_start() -> String:
	var start := "again" if talked else "start"
	talked = true
	return start


## Sylwetka typka (także do portretu w oknie dialogowym): dres w kolorze butelkowej zieleni,
## kominiarka, bez parasola (moknie i ma to gdzieś), ręce luźno opuszczone.
static func build_visual() -> Node3D:
	var fig := Figure.build(Color(0.05, 0.11, 0.08), null, Figure.Look.MASKED)
	var r := Figure.rig(fig)
	for right in [false, true]:
		r.arm(right).rotation = Vector3(0.05, 0.0, 0.1 if right else -0.1)
		r.elbow(right).rotation.x = 0.3
	fig.set_meta("custom_arms", true)
	return fig


## Wykrzyknik: wydłużony klin i kropka, świecące na czerwono, z małym czerwonym światłem.
func _build_mark() -> void:
	_mark = Node3D.new()
	_mark.position.y = MARK_HEIGHT
	add_child(_mark)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = MARK_COLOR
	m.emission_enabled = true
	m.emission = MARK_COLOR
	m.emission_energy_multiplier = 4.0
	var bar := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.075
	cm.bottom_radius = 0.035
	cm.height = 0.36
	cm.radial_segments = 4
	cm.rings = 1
	bar.mesh = cm
	bar.material_override = m
	bar.position.y = 0.2
	bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mark.add_child(bar)
	var dot := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE * 0.09
	dot.mesh = bm
	dot.material_override = m
	dot.position.y = -0.06
	dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mark.add_child(dot)
	var glow := OmniLight3D.new()
	glow.light_color = MARK_COLOR
	glow.light_energy = 0.8
	glow.omni_range = 2.2
	glow.light_specular = 0.0
	_mark.add_child(glow)


## Gracz jest dość blisko, żeby zagadać.
func in_range() -> bool:
	if not placed or player == null or not player.visible:
		return false
	var d := player.global_position - global_position
	d.y = 0.0
	return d.length() < TALK_RANGE


## Punkt nad głową, w którym kamera portretu ma szukać twarzy (świat).
func head_position() -> Vector3:
	return global_position + Vector3(0, 1.72, 0)


func _physics_process(delta: float) -> void:
	if not placed:
		_try_place()
		return
	_t += delta
	_mark.position.y = MARK_HEIGHT + sin(_t * 2.4) * 0.06
	_mark.rotation.y += delta * 1.6
	# odwraca się do gracza, który podszedł; inaczej patrzy tam, gdzie patrzył
	if player and player.visible:
		var d := player.global_position - global_position
		d.y = 0.0
		if d.length() < 7.0 and d.length() > 0.1:
			visual.rotation.y = lerp_angle(visual.rotation.y, atan2(-d.x, -d.z), 1.0 - exp(-4.0 * delta))
	_phase = Figure.animate(visual, _phase, 0.0, delta)
	# ledwo widoczne kołysanie z nogi na nogę
	visual.get_node("Body").rotation.z = sin(_t * 0.9) * 0.025


## Szuka najciemniejszego miejsca na siatce nawigacji w kole wokół `search_center`.
## Siatka jest gotowa dopiero po pierwszej synchronizacji mapy, więc próbuje co klatkę.
func _try_place() -> void:
	var map := get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) == 0:
		return
	var best := search_center
	var best_score := INF
	var r := 0.0
	while r <= SEARCH_RADIUS:
		var steps := maxi(int(TAU * r / 1.5), 1)
		for i in steps:
			var a := TAU * i / steps
			var want := search_center + Vector3(cos(a), 0, sin(a)) * r
			var p := NavigationServer3D.map_get_closest_point(map, want)
			# punkt daleko od żądanego leży w budynku albo poza siatką
			if Vector2(p.x - want.x, p.z - want.z).length() > 0.4:
				continue
			if allowed.is_valid() and not allowed.call(p):
				continue
			# ciemność przede wszystkim, ale przy równej ciemności bliżej środka
			var score := _light_at(p) + r * 0.004
			if score < best_score:
				best_score = score
				best = p
		r += 1.0
	# mapa bywa już zsynchronizowana, zanim trafi do niej region (wtedy każde zapytanie
	# zwraca zero): próbujemy w następnej klatce, a po ~2 s stajemy w środku obszaru
	_tries += 1
	if best_score == INF and _tries < 120:
		return
	# siatka nawigacji leży nad ziemią (kwantyzacja wysokości), a chodnik to tylko obraz: stoi na y = 0
	global_position = Vector3(best.x, 0.0, best.z)
	# patrzy w stronę startu gracza
	var d := anchor - global_position
	visual.rotation.y = atan2(-d.x, -d.z)
	placed = true
	visible = true


## Przybliżone natężenie światła w punkcie: suma lamp i neonów, słabnąca z odległością.
func _light_at(p: Vector3) -> float:
	var total := 0.0
	for l: Light3D in lights:
		var reach := 10.0
		if l is OmniLight3D:
			reach = (l as OmniLight3D).omni_range
		elif l is SpotLight3D:
			# latarnia świeci w dół: plama na chodniku ma kilka metrów promienia
			reach = 9.0
		var lp := l.global_position
		var d := Vector2(lp.x - p.x, lp.z - p.z).length()
		if d < reach:
			var f := 1.0 - d / reach
			total += l.light_energy * f * f
	return total
