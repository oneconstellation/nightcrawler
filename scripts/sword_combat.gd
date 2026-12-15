## Walka mieczem (miecz jest w lewej ręce postaci):
## - combo na prawy przycisk myszy: cięcie skośne → poziome → cios z góry,
##   kolejne kliknięcie w trakcie ciosu przechodzi do następnego;
## - umiejętność „Wir” na Spację: obrót 360° z mieczem, z czasem odnowienia.
## Ruchy są kluczowane ręcznie: krótki zamach, bardzo szybkie cięcie (ostre wygładzenie),
## chwila zawieszenia. Ostrze zostawia biały ślad, każde cięcie ma proceduralny świst.
extends "res://scripts/weapon_combat.gd"

const Enemy = preload("res://scripts/enemy.gd")
const Synth = preload("res://scripts/synth.gd")

const TRAIL_LIFE := 0.15
## ile po skończeniu ciosu można jeszcze kliknąć, żeby kontynuować combo
const COMBO_GRACE := 0.35
const SPIN_COOLDOWN := 2.5
## próbki śladu na klatkę: cięcie trwa kilka klatek, więc bez tego łuk byłby kanciasty
const TRAIL_SUBSTEPS := 6
## bazowy obrót broni w dłoni (figure.gd) i obrót „ostrze w przedłużeniu ręki”
const WEAPON_REST_X := -1.05
## Noszenie miecza poza atakiem: [ramię x, y, z, łokieć, obrót broni w dłoni] zamiast wymachu ręki
## z animacji chodu. W chodzie garda: ugięta ręka przed tułowiem, ostrze uniesione przed sobą.
## W sprincie ręka odwiedziona do tyłu, ostrze poziomo za plecami. Na postoju miecz zwisa jak dotąd.
const CARRY_GUARD := [0.35, -0.35, -0.1, 1.4, 0.15]
const CARRY_SPRINT := [-0.75, 0.0, -0.3, 0.15, -1.23]
## jak szybko ręka przechodzi między postojem, gardą i pozą sprintu
const CARRY_RATE := 9.0

# Poza: [ax, ay, az, chest, lean] = obrót lewej ręki (X: 0 w dół, PI/2 do przodu, PI w górę;
# Y: + w lewo; Z: - na zewnątrz), skręt barków, pochylenie ciała (ujemne = do przodu).
# Klucz: {t: czas 0..1, pose: poza, snap: rwane?}; rwane przejście startuje gwałtownie i hamuje (ease-out).
const MOVES := {
	"slash1": {
		"dur": 0.3, "trail": [0.2, 0.5], "lunge": 3.0, "cancel": 0.5, "impact": 0.0,
		"keys": [
			{"t": 0.0, "pose": [0.4, 0.0, -0.2, 0.0, 0.0], "snap": false},
			{"t": 0.2, "pose": [2.6, 0.45, -0.6, 0.45, 0.05], "snap": true},
			{"t": 0.42, "pose": [0.75, -0.75, 0.3, -0.45, -0.18], "snap": true},
			{"t": 1.0, "pose": [0.8, -0.6, 0.25, -0.35, -0.12], "snap": false},
		],
	},
	"slash2": {
		"dur": 0.28, "trail": [0.18, 0.48], "lunge": 3.0, "cancel": 0.5, "impact": 0.0,
		"keys": [
			{"t": 0.0, "pose": [0.8, -0.6, 0.25, -0.35, -0.12], "snap": false},
			{"t": 0.18, "pose": [1.45, -1.35, 0.0, -0.6, -0.05], "snap": true},
			{"t": 0.42, "pose": [1.5, 1.55, 0.0, 0.65, -0.16], "snap": true},
			{"t": 1.0, "pose": [1.3, 1.3, -0.1, 0.45, -0.1], "snap": false},
		],
	},
	"slash3": {
		"dur": 0.46, "trail": [0.26, 0.52], "lunge": 6.0, "cancel": 1.0, "impact": 0.45,
		"keys": [
			# kończący: nisko przez ciało, potem mocno skośnie w górę na zewnątrz (poza parasolem)
			{"t": 0.0, "pose": [1.3, 1.3, -0.1, 0.45, -0.1], "snap": false},
			{"t": 0.26, "pose": [0.35, -1.05, 0.55, -0.7, -0.3], "snap": true},
			{"t": 0.46, "pose": [2.25, 1.35, -0.95, 0.75, 0.04], "snap": true},
			{"t": 1.0, "pose": [2.0, 1.2, -0.8, 0.6, 0.0], "snap": false},
		],
	},
	# Wir: ręka wyprostowana w bok, szybki obrót; można go użyć w biegu (mobile),
	# a ślad sięga dalej niż ostrze (reach), jak podmuch cięcia
	"spin": {
		"dur": 0.34, "trail": [0.06, 0.86], "lunge": 0.0, "cancel": 1.0, "impact": 0.6,
		"spin": [0.06, 0.8], "mobile": true, "reach": 1.0,
		"keys": [
			{"t": 0.0, "pose": [0.4, 0.0, -0.2, 0.0, 0.0], "snap": false},
			{"t": 0.06, "pose": [1.57, 1.45, -0.05, 0.5, -0.1], "snap": true},
			{"t": 0.8, "pose": [1.57, 1.45, -0.05, 0.5, -0.12], "snap": false},
			{"t": 1.0, "pose": [0.7, 0.4, -0.2, 0.1, -0.06], "snap": false},
		],
	},
}
const COMBO_NEXT := {"slash1": "slash2", "slash2": "slash3"}
## obrażenia, odrzut, zasięg (m) i połowa kąta łuku cięcia (stopnie)
const DAMAGE := {
	"slash1": {"damage": 24.0, "knockback": 4.0, "range": 2.5, "arc": 80.0},
	"slash2": {"damage": 24.0, "knockback": 5.0, "range": 2.5, "arc": 95.0},
	"slash3": {"damage": 45.0, "knockback": 12.0, "range": 2.7, "arc": 85.0},
	"spin": {"damage": 30.0, "knockback": 9.0, "range": 3.1, "arc": 180.0},
}

var active: bool:
	get:
		return _move != ""
## ruch, w trakcie którego postać może dalej chodzić i biec (Wir)
var mobile: bool:
	get:
		return _move != "" and MOVES[_move].get("mobile", false)
var spin_cooldown := 0.0

var _move := ""
var _t := 0.0
var _yaw := 0.0
var _queued := false
var _queued_dir := Vector3.ZERO
var _last_combo := ""
var _since_end := 99.0
var _weight := 0.0
var _pose: Array = [0.4, 0.0, -0.2, 0.0, 0.0]
## wagi póz noszenia (garda w chodzie, miecz za sobą w sprincie) i wynikowy obrót broni w dłoni
var _guard := 0.0
var _sprint := 0.0
var _carry_holder_x := 0.0
var _whooshed := false
var _impacted := false
var _clock := 0.0
var _trail: Array[Dictionary] = []  # {base, tip, born}
var _trail_mesh: ImmediateMesh
var _audio: AudioStreamPlayer
var _whooshes: Dictionary = {}
var _hit: Array = []  # przeciwnicy trafieni bieżącym ciosem


func _ready() -> void:
	_trail_mesh = ImmediateMesh.new()
	var mi := MeshInstance3D.new()
	mi.mesh = _trail_mesh
	mi.top_level = true
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 16384.0
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	m.disable_fog = true
	mi.material_override = m
	add_child(mi)

	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	_whooshes["slash1"] = _make_whoosh(rng, 0.17, 1700.0)
	_whooshes["slash2"] = _make_whoosh(rng, 0.16, 2000.0)
	_whooshes["slash3"] = _make_whoosh(rng, 0.22, 1200.0)
	_whooshes["spin"] = _make_whoosh(rng, 0.38, 1500.0)
	_audio = AudioStreamPlayer.new()
	_audio.max_polyphony = 3
	_audio.volume_db = -9.0
	add_child(_audio)


## Podstawowy atak: zaczyna combo albo zapamiętuje kliknięcie, by przejść do kolejnego cięcia.
func attack(dir: Vector3) -> void:
	if _move == "":
		var next := "slash1"
		if _since_end < COMBO_GRACE and COMBO_NEXT.has(_last_combo):
			next = COMBO_NEXT[_last_combo]
		_start(next, dir)
	elif COMBO_NEXT.has(_move) and _t / MOVES[_move].dur > 0.2:
		_queued = true
		_queued_dir = dir


func has_skill() -> bool:
	return true


func flashes_when_ready() -> bool:
	return true


func blocks_movement() -> bool:
	return active and not mobile


func holds_facing() -> bool:
	return active


## Pauza w trakcie cięcia albo Wiru: ruch się kończy, ostrze opada z bieżącej pozy.
## Wydane odnowienie Wiru przepada, tak jak po normalnym obrocie.
func cancel_attack() -> void:
	if _move == "":
		return
	_last_combo = _move
	_since_end = 0.0
	_move = ""
	_queued = false


## Umiejętność „Wir”; zwraca false, jeśli trwa odnowienie.
func skill(dir: Vector3) -> bool:
	if spin_cooldown > 0.0 or _move == "spin":
		return false
	spin_cooldown = SPIN_COOLDOWN
	_start("spin", dir)
	return true


## Ile zostało z odnowienia Wiru: 1 tuż po użyciu, 0 gdy gotowy.
func cooldown_ratio() -> float:
	return spin_cooldown / SPIN_COOLDOWN


## Prędkość krótkiego wypadu do przodu podczas cięcia (gracz ją stosuje zamiast chodu).
func lunge_velocity() -> Vector3:
	if _move == "":
		return Vector3.ZERO
	var m: Dictionary = MOVES[_move]
	var a: float = m.trail[0] - 0.05
	var u: float = _t / m.dur
	if u < a or u > a + 0.3:
		return Vector3.ZERO
	var k: float = 1.0 - (u - a) / 0.3
	return Vector3(-sin(_yaw), 0, -cos(_yaw)) * m.lunge * k * k


func _start(move: String, dir: Vector3) -> void:
	_move = move
	_t = 0.0
	_queued = false
	_hit.clear()
	_whooshed = false
	_impacted = false
	dir.y = 0.0
	if dir.length() > 0.01:
		_yaw = atan2(-dir.x, -dir.z)
	else:
		_yaw = figure.rotation.y
	# zwrot w stronę kursora natychmiast, bez obracania się — ruch ma być rwany
	figure.rotation.y = _yaw


## Wywoływane przez gracza po Figure.animate: nakłada pozę ataku na pozę chodu.
func update(delta: float) -> void:
	# ślad ostrza liczy wiek tym zegarem, więc na pauzie wisi w powietrzu
	_clock += fx_delta(delta)
	if not paused:
		spin_cooldown = maxf(spin_cooldown - delta, 0.0)
	_since_end += delta

	_carry(delta)
	# poza chodu (z mieczem już w pozie noszenia) z tej klatki — od niej mieszamy
	var loco := [rig.arm_l.rotation, rig.chest.rotation.y, rig.body.rotation.x, rig.leg_l.rotation.x, rig.leg_r.rotation.x]

	var t_prev := _t
	if _move != "":
		_t += delta
		var m: Dictionary = MOVES[_move]
		var u: float = _t / m.dur
		if not _whooshed and u >= m.trail[0]:
			_whooshed = true
			_audio.stream = _whooshes[_move]
			_audio.pitch_scale = randf_range(0.93, 1.08)
			_audio.play()
		if not _impacted and m.impact > 0.0 and u >= m.impact:
			_impacted = true
			impact.emit(0.6 if _move == "spin" else 1.0)
		if _queued and u >= m.cancel:
			var next: String = COMBO_NEXT[_move]
			_start(next, _queued_dir)
			t_prev = 0.0
		elif u >= 1.0:
			_last_combo = _move
			_since_end = 0.0
			_move = ""

	var target_w := 1.0 if _move != "" else 0.0
	_weight = move_toward(_weight, target_w, delta / (0.03 if _move != "" else 0.14))

	if _move != "":
		var m: Dictionary = MOVES[_move]
		for i in TRAIL_SUBSTEPS:
			var f := float(i + 1) / TRAIL_SUBSTEPS
			var tt := lerpf(t_prev, _t, f)
			var u: float = tt / m.dur
			_pose = _sample(m, u)
			_apply(loco, _pose, _weight, not m.get("mobile", false))
			if m.has("spin"):
				var s0: float = m.spin[0]
				var s1: float = m.spin[1]
				var sp := clampf((u - s0) / (s1 - s0), 0.0, 1.0)
				figure.rotation.y = _yaw + TAU * sp * sp * (3.0 - 2.0 * sp)
			else:
				figure.rotation.y = _yaw
			if u >= m.trail[0] and u <= m.trail[1]:
				_push_trail(_clock - delta * (1.0 - f), m.get("reach", 0.0))
	elif _weight > 0.0:
		_apply(loco, _pose, _weight, _last_combo != "spin")

	_check_hits()
	_draw_trail()


## Każdy przeciwnik może oberwać tylko raz na cios, w czasie trwania śladu ostrza.
func _check_hits() -> void:
	if _move == "":
		return
	var m: Dictionary = MOVES[_move]
	var u: float = _t / m.dur
	if u < m.trail[0] or u > m.trail[1]:
		return
	var d: Dictionary = DAMAGE[_move]
	var origin := figure.global_position
	var facing := Vector3(-sin(_yaw), 0, -cos(_yaw))
	var landed := 0.0
	for e: Enemy in figure.get_tree().get_nodes_in_group("enemies"):
		if e in _hit or not e.is_alive():
			continue
		var to: Vector3 = e.global_position - origin
		to.y = 0.0
		if to.length() > d.range:
			continue
		if d.arc < 180.0 and rad_to_deg(facing.angle_to(to)) > d.arc:
			continue
		_hit.append(e)
		e.hit(d.damage, to, d.knockback)
		landed = maxf(landed, d.damage)
	if landed > 0.0:
		hit_landed.emit(landed / 45.0)


func _sample(m: Dictionary, u: float) -> Array:
	var keys: Array = m.keys
	if u <= 0.0:
		return keys[0].pose
	for k in range(1, keys.size()):
		if u <= keys[k].t:
			var a: Dictionary = keys[k - 1]
			var b: Dictionary = keys[k]
			var f: float = (u - a.t) / (b.t - a.t)
			# rwane: gwałtowny start i ostre hamowanie; zwykłe: łagodne
			f = 1.0 - pow(1.0 - f, 4.0) if b.snap else f * f * (3.0 - 2.0 * f)
			var out := []
			for j in 5:
				out.append(lerpf(a.pose[j], b.pose[j], f))
			return out
	return keys[keys.size() - 1].pose


func _apply(loco: Array, pose: Array, w: float, stance := true) -> void:
	var arm_loco: Vector3 = loco[0]
	rig.arm_l.rotation = arm_loco.lerp(Vector3(pose[0], pose[1], pose[2]), w)
	# cięcia są z wyprostowanej ręki
	rig.elbow_l.rotation.x = lerpf(rig.elbow_l.rotation.x, 0.0, w)
	rig.chest.rotation.y = lerpf(loco[1], pose[3], w)
	rig.body.rotation.x = lerpf(loco[2], pose[4], w)
	# ostrze w przedłużeniu ręki
	rig.weapon_holder.rotation.x = lerpf(_carry_holder_x, -PI / 2.0 - WEAPON_REST_X, w)
	if not stance:
		return  # w ruchu nogi zostają z animacji chodu
	# szeroka, pewna postawa: lewa noga z przodu
	rig.leg_l.rotation.x = lerpf(loco[3], 0.4, w)
	rig.leg_r.rotation.x = lerpf(loco[4], -0.35, w)


## Poza noszenia miecza zależna od tempa: garda w chodzie, miecz za sobą w sprincie.
## Działa tylko, gdy miecz jest w dłoni (broń wybrana i nieschowana pod płaszcz).
func _carry(delta: float) -> void:
	var held: bool = figure.get_meta("weapon", Figure.Weapon.NONE) == Figure.Weapon.SWORD \
		and rig.weapon_holder.visible
	if not held:
		_guard = 0.0
		_sprint = 0.0
		_carry_holder_x = 0.0
		return
	var k := 1.0 - exp(-CARRY_RATE * delta)
	_guard = lerpf(_guard, gait.x * (1.0 - gait.y), k)
	_sprint = lerpf(_sprint, gait.y, k)
	_carry_holder_x = CARRY_GUARD[4] * _guard + CARRY_SPRINT[4] * _sprint
	rig.weapon_holder.rotation.x = _carry_holder_x
	var w := _guard + _sprint
	if w < 0.001:
		return
	var pose := []
	for i in 4:
		pose.append((CARRY_GUARD[i] * _guard + CARRY_SPRINT[i] * _sprint) / w)
	w = minf(w, 1.0)
	rig.arm_l.rotation = rig.arm_l.rotation.lerp(Vector3(pose[0], pose[1], pose[2]), w)
	rig.elbow_l.rotation.x = lerpf(rig.elbow_l.rotation.x, pose[3], w)


func _push_trail(time: float, reach := 0.0) -> void:
	var weapon := rig.weapon()
	if weapon == null:
		return
	var xf := weapon.global_transform
	_trail.append({"base": xf * Vector3(0, 0, -0.3), "tip": xf * Vector3(0, 0, -1.02 - reach), "born": time})


func _draw_trail() -> void:
	while _trail.size() > 0 and _clock - float(_trail[0].born) > TRAIL_LIFE:
		_trail.pop_front()
	_trail_mesh.clear_surfaces()
	if _trail.size() < 2:
		return
	_trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for s in _trail:
		var age := clampf((_clock - float(s.born)) / TRAIL_LIFE, 0.0, 1.0)
		var life := 1.0 - age
		# wstęga zwęża się ku czubkowi ostrza i blednie z wiekiem
		var tip: Vector3 = s.tip
		var base: Vector3 = tip.lerp(s.base, life)
		var a := life * life
		_trail_mesh.surface_set_color(Color(1, 1, 1, a * 0.15))
		_trail_mesh.surface_add_vertex(base)
		_trail_mesh.surface_set_color(Color(1, 1, 1, a))
		_trail_mesh.surface_add_vertex(tip)
	_trail_mesh.surface_end()


## Świst: szum pasmowy, którego środek pasma najpierw rośnie, potem opada.
func _make_whoosh(rng: RandomNumberGenerator, length_s: float, center_hz: float) -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * length_s)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var bp := 0.0
	for i in n:
		var x := float(i) / n
		var env := sin(PI * pow(x, 0.6)) * (1.0 - x * 0.3)
		var fc := center_hz * (0.5 + 0.9 * sin(PI * x))
		var g := clampf(TAU * fc / rate, 0.0, 0.95)
		var noise := rng.randf() * 2.0 - 1.0
		# prosty filtr pasmowy (state-variable)
		lp += g * bp
		var hp := noise - lp - 0.6 * bp
		bp += g * hp
		out[i] = bp * env * 0.9
	return Synth.to_wav(out, rate, 0.7)
