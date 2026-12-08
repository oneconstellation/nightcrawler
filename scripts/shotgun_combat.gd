## Strzelba z dźwignią w stylu Winchestera 1887 (lewa ręka): siedem śrucin naraz
## rozchodzących się w trójkąt (wachlarz), mocny odrzut, duży błysk i głęboki huk.
## Po każdym strzale przeładowanie „flipem”: broń robi pełny obrót wokół dłoni, siła
## odśrodkowa otwiera dźwignię, czerwona łuska wylatuje w górę, a gdy broń wraca do
## pozycji, dźwignia ciężko domyka zamek („czk-CZAK”). Poza, smugi, iskry i raycast
## dziedziczy po pistolecie.
extends "res://scripts/pistol_combat.gd"

## liczba śrucin i szerokość całego wachlarza; śruciny rozkładają się w nim równo
const PELLETS := 7
const SPREAD_TOTAL := 0.349  # 20°
const JITTER := 0.01         # 0,6°
## śrucina zadaje 0,4 pocisku z pistoletu (12–16): razem tyle co dawniej 5 śrucin po 0,55,
## a z bliska większość trafia i Cień pada od razu
const PELLET_DAMAGE := 0.4
## kiedy po strzale zaczyna się flip
const LEVER_DELAY := 0.06
## pełny obrót broni wokół dłoni (od startu flipu); kończy się przed następnym strzałem
const FLIP_TIME := 0.3
## przebieg dźwigni w trakcie obrotu: otwiera się do OPEN_AT, chwilę zostaje,
## domyka do CLOSE_AT; w tych samych momentach są uderzenia w dźwięku
const LEVER_OPEN_AT := 0.11
const LEVER_HOLD := 0.04
const LEVER_CLOSE_AT := 0.25
## o ile odchyla się dźwignia (rad)
const LEVER_SWING := 0.95
## kierunek obrotu: -1 = lufa najpierw w dół i do przodu, kolba nad dłonią
const FLIP_DIR := -1.0

var _lever_t := -1.0
var _lever := 0.0  # 0 = zamknięta, 1 = w pełni odchylona
var _flip := 0.0   # kąt obrotu broni wokół dłoni (rad)
var _ejected := false
var _locked := false
## dźwięk dźwigni już poszedł (przeładowanie zamrożone na pauzie nie gra go w kółko)
var _lever_played := false
var _lever_audio: AudioStreamPlayer
var _shell_mesh: BoxMesh
var _shell_mat: StandardMaterial3D


func _init() -> void:
	fire_delay = 0.4
	max_range = 18.0
	muzzle_offset = Vector3(0, 0.08, -0.71)
	weapon_rest_x = -0.95
	recoil_scale = 1.7
	volume_db = -2.0
	shake = 0.65


func _ready() -> void:
	super._ready()
	_shots.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 1887
	for i in 3:
		_shots.append(_make_blast(rng))
	_lever_audio = AudioStreamPlayer.new()
	_lever_audio.stream = _make_lever(rng)
	_lever_audio.volume_db = -3.0
	add_child(_lever_audio)

	_shell_mesh = BoxMesh.new()
	_shell_mesh.size = Vector3(0.05, 0.05, 0.11)
	_shell_mat = StandardMaterial3D.new()
	_shell_mat.albedo_color = Color(0.75, 0.12, 0.08)
	_shell_mat.roughness = 0.5
	_shell_mat.emission_enabled = true
	_shell_mat.emission = Color(0.3, 0.04, 0.02)


func update(delta: float) -> void:
	super.update(delta)
	_lever = 0.0
	_flip = 0.0
	if _lever_t >= 0.0:
		# przeładowanie na pauzie zamiera w pół obrotu, razem z wyrzucaną łuską
		_lever_t += fx_delta(delta)
		var t := _lever_t - LEVER_DELAY
		if t >= 0.0 and not _lever_played:
			_lever_played = true
			_lever_audio.pitch_scale = randf_range(0.98, 1.02)
			_lever_audio.play()
		if t >= 0.0:
			# rzut: szybki start, lekkie hamowanie na końcu
			var u := clampf(t / FLIP_TIME, 0.0, 1.0)
			_flip = TAU * lerpf(u, smoothstep(0.0, 1.0, u), 0.5)
		if t < 0.0:
			_lever = 0.0
		elif t < LEVER_OPEN_AT:
			_lever = smoothstep(0.0, LEVER_OPEN_AT, t)
		elif t < LEVER_OPEN_AT + LEVER_HOLD:
			_lever = 1.0
		else:
			_lever = 1.0 - smoothstep(LEVER_OPEN_AT + LEVER_HOLD, LEVER_CLOSE_AT, t)
		if t >= LEVER_OPEN_AT and not _ejected:
			_ejected = true
			var weapon := _weapon()
			if weapon and weapon.has_node("Lever"):
				# łuska leci w górę i do tyłu nad ramieniem, niezależnie od obrotu broni
				var back := Vector3(sin(_yaw), 0, cos(_yaw))
				var world_vel := Vector3(0, randf_range(3.2, 3.8), 0) + back * randf_range(1.0, 1.6)
				var local_vel := weapon.global_basis.orthonormalized().inverse() * world_vel
				_eject_casing(weapon, _shell_mesh, _shell_mat, Vector3(0, 0.13, -0.06), local_vel)
		if t >= LEVER_CLOSE_AT and not _locked:
			_locked = true
			_recoil = maxf(_recoil, 0.18)
		if t >= FLIP_TIME:
			_lever_t = -1.0
			_lever = 0.0
			_flip = 0.0
	var weapon := _weapon()
	# tylko strzelba ma dźwignię; po zmianie broni w trakcie flipu nie ruszamy innej
	if weapon and weapon.has_node("Lever"):
		(weapon.get_node("Lever") as Node3D).rotation.x = _lever * LEVER_SWING
		weapon.rotation.x = weapon_rest_x + FLIP_DIR * _flip


func _weapon() -> Node3D:
	return rig.weapon()


## Trójkąt: środkowa śrucina prosto, po trzy na boki coraz szerzej.
func _pellet_dirs(dir: Vector3) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for i in PELLETS:
		var a := (float(i) / (PELLETS - 1) - 0.5) * SPREAD_TOTAL + randf_range(-JITTER, JITTER)
		out.append(dir.rotated(Vector3.UP, a))
	return out


func _damage_scale() -> float:
	return PELLET_DAMAGE


func _flash_scale() -> float:
	return 1.7


## Łuska wylatuje dopiero przy przeładowaniu dźwignią.
func _after_shot(_weapon_node: Node3D) -> void:
	_lever_t = 0.0
	_ejected = false
	_locked = false
	_lever_played = false


## Huk: duża strzelba kal. 10/12 ze starej szkoły. Ostry trzask, bardzo głęboki
## i długi wybuch gazów, gęsty środek, lekki przester, długie echa ulicy.
func _make_blast(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 1.1)
	var dry := PackedFloat32Array()
	dry.resize(n)
	var lp := 0.0
	var lp2 := 0.0
	var phase := 0.0
	var thump_hz := rng.randf_range(34.0, 40.0)
	for i in n:
		var t := float(i) / rate
		var noise := rng.randf() * 2.0 - 1.0
		lp += (noise - lp) * 0.3
		lp2 += (noise - lp2) * 0.08
		# trzask: bardzo krótki i jasny
		var crack := noise * exp(-t * 75.0) * 1.6
		# środek pasma: „twardość” huku
		var punch := lp * exp(-t * 22.0) * 1.5
		# dudnienie gazów, dłuższe i ciemniejsze
		var body := lp2 * exp(-t * 5.5) * 2.6
		# bas spadający w dół jak uderzenie w klatkę piersiową
		phase += TAU * thump_hz * (1.0 + 0.8 * exp(-t * 30.0)) / rate
		var thump := sin(phase) * exp(-t * 11.0) * 1.3
		var x := crack + punch + body + thump
		dry[i] = tanh(x * 1.5)
	var out := PackedFloat32Array()
	out.resize(n)
	var d1 := int(rate * rng.randf_range(0.11, 0.14))
	var d2 := int(rate * rng.randf_range(0.24, 0.29))
	var d3 := int(rate * rng.randf_range(0.42, 0.5))
	var echo_lp := 0.0
	for i in n:
		var e := 0.0
		if i >= d1:
			e += dry[i - d1] * 0.38
		if i >= d2:
			e += dry[i - d2] * 0.2
		if i >= d3:
			e += dry[i - d3] * 0.09
		echo_lp += (e - echo_lp) * 0.15
		out[i] = (dry[i] + echo_lp) * 0.72
	return Synth.to_wav(out, rate)


## Dźwignia Winchestera 1887 („czk-CZAK”): krótki klik odryglowania, szorstki obrót
## zamka w dół z grzechotem, uderzenie dźwigni w dolne położenie z wyrzutem łuski,
## i powrót zakończony najcięższym, lekko dzwoniącym zaryglowaniem starej stali.
## Bez pojedynczych tonów i krótkich ech (one dają pusty, rurowy dźwięk).
func _make_lever(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 0.4)
	var buf := PackedFloat32Array()
	buf.resize(n)
	# świst obracającej się broni pod spodem
	_whoosh(buf, rate, rng, 0.0, FLIP_TIME, 0.18)
	# odryglowanie: mały, suchy klik na starcie
	_clack(buf, rate, rng, 0.0, 0.25, 0.3, 0.5)
	# „czk”: dźwignia w dół, zamek się odsuwa
	_slide(buf, rate, rng, 0.006, LEVER_OPEN_AT, 0.45, 0.3)
	_clack(buf, rate, rng, LEVER_OPEN_AT, 0.8, 0.85, 1.0)
	# „CZAK”: dźwignia w górę i zaryglowanie
	_slide(buf, rate, rng, LEVER_OPEN_AT + LEVER_HOLD, LEVER_CLOSE_AT, 0.3, 0.32)
	_clack(buf, rate, rng, LEVER_CLOSE_AT, 1.1, 1.0, 1.4)
	# normalizacja i łagodne nasycenie, które zagęszcza dźwięk
	var peak := 0.001
	for v in buf:
		peak = maxf(peak, absf(v))
	var k := tanh(1.4)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		out[i] = tanh(buf[i] / peak * 1.4) / k * 0.9
	return Synth.to_wav(out, rate)


## Świst powietrza: ciemny szum z narastaniem i opadaniem w trakcie obrotu.
func _whoosh(buf: PackedFloat32Array, rate: int, rng: RandomNumberGenerator, t0: float, t1: float,
		amp: float) -> void:
	var i0 := int(t0 * rate)
	var i1 := mini(int(t1 * rate), buf.size())
	var lp := 0.0
	var lp2 := 0.0
	for i in range(i0, i1):
		var u := float(i - i0) / float(i1 - i0)
		var noise := rng.randf() * 2.0 - 1.0
		# im szybciej broń leci, tym jaśniejszy świst
		var c := lerpf(0.04, 0.16, sin(u * PI))
		lp += (noise - lp) * c
		lp2 += (lp - lp2) * c
		buf[i] += lp2 * sin(u * PI) * sin(u * PI) * amp * 10.0


## Tarcie zamka: szum bez rezonansów, zgrzyt drobnych nierówności i trochę ciężaru.
func _slide(buf: PackedFloat32Array, rate: int, rng: RandomNumberGenerator, t0: float, t1: float,
		bright: float, amp: float) -> void:
	var i0 := int(t0 * rate)
	var i1 := mini(int(t1 * rate), buf.size())
	var lp := 0.0
	var slow := 0.0
	var low1 := 0.0
	var low2 := 0.0
	var tick := 0
	var tick_env := 0.0
	for i in range(i0, i1):
		var u := float(i - i0) / float(i1 - i0)
		var noise := rng.randf() * 2.0 - 1.0
		lp += (noise - lp) * bright
		slow += (lp - slow) * 0.06
		var rasp := (lp - slow) * 2.0
		low1 += (noise - low1) * 0.05
		low2 += (low1 - low2) * 0.05
		tick -= 1
		if tick <= 0:
			tick = rng.randi_range(25, 70)
			tick_env = rng.randf_range(0.5, 1.0)
		tick_env *= 0.7
		var env := minf(u / 0.1, 1.0) * (0.55 + 0.45 * u)
		buf[i] += (rasp + noise * tick_env * 0.8 + low2 * 14.0) * env * amp


## Kłapnięcie: 4 mikrouderzenia (główne i dobijające części), każde z ostrym trzaskiem,
## gęstym środkiem i ciężkim dołem z szumu; do tego chmura drgań stali.
## metal: ile dzwonienia stali (1 = zwykłe).
func _clack(buf: PackedFloat32Array, rate: int, rng: RandomNumberGenerator, t0: float,
		weight: float, amp: float, metal := 1.0) -> void:
	var hits := [[0.0, 1.0], [rng.randf_range(0.003, 0.005), 0.6],
		[rng.randf_range(0.008, 0.011), 0.38], [rng.randf_range(0.015, 0.02), 0.22]]
	var count := int(0.1 * rate)
	for h in hits:
		var i0 := int((t0 + float(h[0])) * rate)
		var a: float = h[1] * amp
		var hi_lp := 0.0
		var mid := 0.0
		var low1 := 0.0
		var low2 := 0.0
		for k in count:
			var i := i0 + k
			if i >= buf.size():
				break
			var t := float(k) / rate
			var noise := rng.randf() * 2.0 - 1.0
			hi_lp += (noise - hi_lp) * 0.5
			var crisp := (noise - hi_lp) * exp(-t * 300.0) * 1.6
			mid += (noise - mid) * 0.22
			var body := mid * exp(-t * 85.0) * 3.2
			low1 += (noise - low1) * 0.045
			low2 += (low1 - low2) * 0.045
			var weight_v := low2 * exp(-t * 40.0) * 22.0 * weight
			buf[i] += (crisp + body + weight_v) * a
	# stal: wiele nieharmonicznych drgań naraz, żadne nie dominuje
	var i0 := int(t0 * rate)
	for m in 14:
		var f := rng.randf_range(1700.0, 7000.0)
		var d := rng.randf_range(90.0, 220.0)
		var ph := rng.randf() * TAU
		var g := rng.randf_range(0.03, 0.06) * amp * metal
		for k in count:
			var i := i0 + k
			if i >= buf.size():
				break
			var t := float(k) / rate
			buf[i] += sin(TAU * f * t + ph) * exp(-t * d) * g
	# rozproszony ogon pomieszczenia (szum, nie echo, więc bez efektu rury)
	var tail := 0.0
	for k in int(0.14 * rate):
		var i := i0 + k
		if i >= buf.size():
			break
		var t := float(k) / rate
		tail += ((rng.randf() * 2.0 - 1.0) - tail) * 0.18
		buf[i] += tail * exp(-t * 28.0) * 0.35 * amp
