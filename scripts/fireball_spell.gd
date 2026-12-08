## Kula ognia: szybka, wybucha przy pierwszym Cieniu albo na ścianie i parzy wszystkich
## w promieniu wybuchu (najmocniej w środku). Wybuch to pomarańczowy rozbłysk oświetlający
## ulicę, kula płomieni z dymem, żarzące się drobiny i niski huk.
extends "res://scripts/spell_combat.gd"

const BLAST_RADIUS := 2.6
## obrażenia w środku wybuchu i na jego brzegu; Cień (70 HP) pada po dwóch trafieniach
const DAMAGE_CENTER := 42.0
const DAMAGE_EDGE := 14.0
const KNOCKBACK := 5.0

var _booms: Array[AudioStreamWAV] = []


func _init() -> void:
	cast_delay = 0.6
	speed = 18.0
	lifetime = 1.6
	hit_radius = 0.25
	orb_size = 0.28
	core_color = Figure.FIRE_CORE
	glow_color = Figure.FIRE_GLOW


func _ready() -> void:
	super()
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for i in 2:
		_cast_sounds.append(_make_whoosh(rng))
		_booms.append(_make_boom(rng))


func _on_enemy(_orb: Dictionary, _e: Enemy, _at: Vector3) -> bool:
	return true


func _on_end(_orb: Dictionary, at: Vector3) -> void:
	var landed := false
	for e: Enemy in figure.get_tree().get_nodes_in_group("enemies"):
		if not e.is_alive():
			continue
		var to := e.global_position - at
		to.y = 0.0
		var d := to.length()
		if d > BLAST_RADIUS + ENEMY_RADIUS:
			continue
		var k := clampf((d - ENEMY_RADIUS) / BLAST_RADIUS, 0.0, 1.0)
		var push := to if d > 0.05 else Vector3(-sin(_yaw), 0, -cos(_yaw))
		e.hit(lerpf(DAMAGE_CENTER, DAMAGE_EDGE, k) * randf_range(0.92, 1.08), push, KNOCKBACK * (1.0 - k * 0.6))
		landed = true
	if landed:
		hit_landed.emit(0.5)
	impact.emit(0.5)
	_flash(at, Color(1.0, 0.55, 0.15), 3.2, 9.0, 10.0, 0.35)
	# płomienie: jasny środek przechodzący w czerwień i gasnący dym
	_burst(at, 34, Color(1.0, 0.9, 0.5), Color(0.7, 0.08, 0.02, 0.0), 2.5, 6.0, 0.45, Vector3(0, 2.5, 0), 0.22)
	_burst(at, 16, Color(0.25, 0.12, 0.08, 0.8), Color(0.05, 0.05, 0.06, 0.0), 0.8, 2.0, 0.9, Vector3(0, 1.8, 0), 0.3)
	# żar sypiący się na mokry bruk
	_burst(at, 18, Color(1.0, 0.75, 0.3), Color(1.0, 0.3, 0.05, 0.0), 3.0, 7.0, 0.7, Vector3(0, -12, 0), 0.06)
	_play(_booms[randi() % _booms.size()], randf_range(0.92, 1.05))


## Rzut: krótki, narastający podmuch płomienia.
func _make_whoosh(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 0.32)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var lp2 := 0.0
	for i in n:
		var t := float(i) / rate
		var u := t / 0.32
		var noise := rng.randf() * 2.0 - 1.0
		# filtr otwiera się w trakcie: od głuchego „fff” do jaśniejszego syku
		lp += (noise - lp) * lerpf(0.05, 0.35, u)
		lp2 += (lp - lp2) * 0.5
		var env := sin(PI * minf(u * 1.6, 1.0)) * (1.0 - u * 0.4)
		var crackle := (1.0 if rng.randf() < 0.004 else 0.0) * exp(-u * 3.0)
		out[i] = lp2 * env * 1.6 + crackle * 0.5
	return Synth.to_wav(out, rate)


## Wybuch: niskie uderzenie, szum przechodzący w dudnienie i trzaski płomieni.
func _make_boom(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 0.9)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var thump_hz := rng.randf_range(42.0, 55.0)
	for i in n:
		var t := float(i) / rate
		var noise := rng.randf() * 2.0 - 1.0
		lp += (noise - lp) * 0.12
		var thump := sin(TAU * thump_hz * t * (1.0 - t * 0.4)) * exp(-t * 7.0) * 1.1
		var roar := lp * exp(-t * 4.5) * 1.8
		var crack := noise * exp(-t * 60.0) * 0.8
		var pops := (rng.randf() * 2.0 - 1.0) * (1.0 if rng.randf() < 0.003 else 0.0) * exp(-t * 3.0)
		out[i] = (thump + roar + crack + pops) * 0.65
	return Synth.to_wav(out, rate)
