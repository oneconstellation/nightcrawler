## HUD w lewym dolnym rogu, w stylu kieszonkowego zegarka: mosiężna tarcza z ikoną wybranej
## broni, obok grawerowana listwa życia z podziałką i cienka listwa staminy.
## Odnowienie broni to wskazówka cofająca się po tarczy do godziny 12 (za nią gaśnie poświata).
## Do tego mały celownik: z mieczem stoi przed graczem w stronę kursora, z bronią palną i czarami
## zastępuje kursor. Rysowane w jednostkach bazowych ekranu, czyli w pikselach renderu,
## więc wszystko trzyma siatkę pixel artu.
extends Control

const Player = preload("res://scripts/player.gd")
const Figure = preload("res://scripts/figure.gd")

const MARGIN := 8        # odstęp od krawędzi ekranu
const DIAL_R := 14       # promień tarczy; środek w obrazku tarczy to (15, 18)
const BAR_W := 100       # długość listew życia i staminy
const AIM_DIST := 2.2    # odległość celownika od gracza (m)
const AIM_HEIGHT := 0.9  # wysokość celownika nad ziemią (m)

const WHITE := Color(0.92, 0.95, 1.0)
const SHADOW := Color(0.0, 0.0, 0.02, 0.75)
const FILL := Color(0.04, 0.047, 0.086, 0.94)
const BRASS := Color(0.79, 0.64, 0.35)
const CREAM := Color(0.945, 0.9, 0.78)
const BLOOD := Color(0.78, 0.13, 0.17)
const TIRED := Color(0.5, 0.45, 0.38)

## ikony broni jako bitmapy: '#' to piksel
const ICONS := {
	Figure.Weapon.SWORD: [
		"...............##",
		"..............###",
		".............###.",
		"............###..",
		"...........###...",
		"..........###....",
		".........###.....",
		"........###......",
		"..#....###.......",
		"..##..###........",
		"...#####.........",
		"....###..........",
		"...#####.........",
		"..###..##........",
		".###....#........",
		"###..............",
		"##...............",
	],
	Figure.Weapon.PISTOL: [
		"#.............#",
		"###############",
		"###############",
		"#.#############",
		"..#########....",
		".#####..#......",
		".#####.##......",
		"#####..........",
		"#####..........",
		"####...........",
	],
	Figure.Weapon.SHOTGUN: [
		".......###...........",
		"......###############",
		"...##################",
		"################.....",
		"#####.##############.",
		"####..#...#..........",
		".##...#...#..........",
		"......#####..........",
	],
	# kula z płomieniami ciągnącymi się w lewo w górę
	Figure.Weapon.FIREBALL: [
		"#..#.........",
		".#..##.......",
		"..##.####....",
		"#..#######...",
		".##.########.",
		"...##########",
		"..###########",
		"..####...####",
		"..###.....###",
		"..###.....###",
		"..####...####",
		"...#########.",
		"....#######..",
		"......###....",
	],
	# kula przecięta błyskawicą
	Figure.Weapon.STORM_ORB: [
		"....#####....",
		"..###...###..",
		".##....#..##.",
		".#....##...#.",
		"##...##....##",
		"#...######..#",
		"#.....##....#",
		"##...##....##",
		".#..##.....#.",
		".##.#.....##.",
		"..###...###..",
		"....#####....",
	],
}

var player: Player
var rig: Node3D       # camera_rig.gd
var view: CanvasLayer # pixel_view.gd
var gamepad: Node     # gamepad.gd; z padem celownik idzie za prawą gałką

var _aim := Vector2.ZERO
var _aim_visible := false
var _shown_weapon := -1
var _pop := 0.0      # krótki „podskok” kwadratu przy zmianie broni
var _ready_flash := 0.0  # rozbłysk ramki, gdy odnowienie dobiegnie końca
var _last_ratio := 0.0
var _dial: ImageTexture   # tarcza z kopertą i koronką
var _rim: ImageTexture    # sama koperta, do rozbłysku


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_build_dial()


func _process(delta: float) -> void:
	if player == null:
		return
	if player.weapon != _shown_weapon:
		if _shown_weapon != -1:
			_pop = 1.0
		_shown_weapon = player.weapon
		_last_ratio = _ratio()
	_pop = maxf(_pop - delta * 6.0, 0.0)
	var r := _ratio()
	# tylko dłuższe odnowienia (Wir) kończą się rozbłyskiem, nie każdy strzał
	var current := player.current_weapon()
	if _last_ratio > 0.0 and r <= 0.0 and current and current.flashes_when_ready():
		_ready_flash = 1.0
	_last_ratio = r
	_ready_flash = maxf(_ready_flash - delta * 4.0, 0.0)
	_update_aim()
	queue_redraw()


func _ratio() -> float:
	var w := player.current_weapon()
	return w.cooldown_ratio() if w else 0.0


func _update_aim() -> void:
	_aim_visible = false
	var weapon := player.current_weapon()
	var pistol: bool = weapon != null and weapon.uses_cursor_aim()
	var pad: bool = gamepad != null and gamepad.pad
	# na pauzie (postać nie słucha sterowania) zwykły kursor do menu i bez celownika
	var aiming := player.alive and player.controls_enabled
	# z bronią palną celownik zastępuje kursor systemowy, a z padem kursor nie jest potrzebny
	var mode := Input.MOUSE_MODE_HIDDEN if (pistol or pad) and aiming and visible else Input.MOUSE_MODE_VISIBLE
	if Input.mouse_mode != mode:
		Input.mouse_mode = mode
	if not aiming or rig == null or view == null:
		return
	var cam: Camera3D = view.camera
	var mouse := get_viewport().get_mouse_position()
	if pistol:
		if not pad:
			# broń palna: celownik podąża za kursorem
			_aim = mouse.floor()
			_aim_visible = true
			return
		# na padzie celownik stoi w stałej odległości, w stronę prawej gałki
		var target: Vector3 = gamepad.aim_point()
		if cam.is_position_behind(target):
			return
		_aim = (cam.unproject_position(target) + view.rect.position).round()
		_aim_visible = true
		return
	# miecz: celownik stoi przed graczem, w stronę kursora albo prawej gałki
	var dir: Vector3
	if pad:
		dir = gamepad.aim_dir()
	else:
		var point = rig.mouse_to_ground(mouse)
		dir = player._dir_to(point)
		if point == null or Vector2(point.x - player.global_position.x, point.z - player.global_position.z).length() < 0.3:
			# kursor na samym graczu: celownik zostaje tam, gdzie patrzy postać
			dir = player._dir_to(null)
	var world: Vector3 = player.global_position + dir * AIM_DIST + Vector3(0, AIM_HEIGHT, 0)
	if cam.is_position_behind(world):
		return
	_aim = (cam.unproject_position(world) + view.rect.position).round()
	_aim_visible = true


func _draw() -> void:
	if player == null:
		return
	if _aim_visible:
		_draw_crosshair(_aim)
	_draw_watch()
	_draw_bars()


## Prostokąt w całych pikselach (ostre krawędzie przy powiększeniu).
func _px(x: float, y: float, w: float, h: float, c: Color) -> void:
	draw_rect(Rect2(x, y, w, h), c)


func _draw_crosshair(p: Vector2) -> void:
	# cztery krótkie kreski z przerwą i kropka w środku; pod spodem cień o 1 px niżej
	for pass_i in 2:
		var o := Vector2(1, 1) if pass_i == 0 else Vector2.ZERO
		var c := SHADOW if pass_i == 0 else WHITE
		var q := p + o
		_px(q.x - 5, q.y, 3, 1, c)
		_px(q.x + 3, q.y, 3, 1, c)
		_px(q.x, q.y - 5, 1, 3, c)
		_px(q.x, q.y + 3, 1, 3, c)
		_px(q.x, q.y, 1, 1, c)


## Nieruchome części zegarka rysujemy raz, piksel po pikselu, do tekstury.
func _build_dial() -> void:
	var w := 31
	var h := 34
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var rim := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var c := Vector2(15, 18)
	for y in h:
		for x in w:
			var d := Vector2(x, y).distance_to(c)
			if d <= DIAL_R + 0.5:
				if d > DIAL_R - 1.2:
					img.set_pixel(x, y, BRASS)
					rim.set_pixel(x, y, Color.WHITE)
				elif d > 11.2 and d <= 12.1:
					img.set_pixel(x, y, FILL.lerp(BRASS, 0.4))
				else:
					img.set_pixel(x, y, FILL)
	# podziałka: cztery kreski godzin i kropki między nimi
	for i in 12:
		var a := TAU * i / 12.0
		var dir := Vector2(sin(a), -cos(a))
		if i % 3 == 0:
			for r: float in [9.0, 10.0]:
				var p := (c + dir * r).round()
				img.set_pixel(int(p.x), int(p.y), BRASS)
		else:
			var p := (c + dir * 10.0).round()
			img.set_pixel(int(p.x), int(p.y), FILL.lerp(BRASS, 0.55))
	# koronka i uszko nad tarczą
	for y in range(1, 4):
		for x in range(13, 18):
			img.set_pixel(x, y, BRASS)
	for x in [12, 18]:
		img.set_pixel(x, 2, BRASS.darkened(0.3))
	for x in range(14, 17):
		img.set_pixel(x, 0, BRASS.lightened(0.25))
	_dial = ImageTexture.create_from_image(img)
	_rim = ImageTexture.create_from_image(rim)


func _draw_watch() -> void:
	# przy zmianie broni zegarek lekko podskakuje
	var hop := roundf(_pop * 2.0)
	var origin := Vector2(MARGIN, size.y - MARGIN - 34.0 - hop)
	var c := origin + Vector2(15, 18)
	draw_texture(_dial, origin + Vector2(1, 1), SHADOW)
	draw_texture(_dial, origin)
	var ratio := _ratio()
	if ratio > 0.0:
		_draw_sweep(c, ratio)
	_draw_icon(c, player.weapon)
	if ratio > 0.0:
		# wskazówka na granicy poświaty
		var a := ratio * TAU
		var dir := Vector2(sin(a), -cos(a))
		for r in range(2, 12):
			var p := (c + dir * float(r)).round()
			_px(p.x, p.y, 1, 1, CREAM)
		_px(c.x, c.y, 1, 1, BRASS)
	if _ready_flash > 0.0:
		draw_texture(_rim, origin, Color(1, 1, 1, _ready_flash))


## Poświata odnowienia: wycinek tarczy od godziny 12 zgodnie z ruchem wskazówek o kąt ratio·360°.
## Gdy ratio maleje, wskazówka cofa się przeciwnie do ruchu wskazówek zegara.
func _draw_sweep(c: Vector2, ratio: float) -> void:
	var glow := Color(BRASS, 0.3)
	var limit := ratio * TAU
	for dy in range(-11, 12):
		# ciągłe odcinki w wierszu zamiast pojedynczych pikseli
		var start := 99
		for dx in range(-11, 13):
			var inside := dx <= 11 and dx * dx + dy * dy <= 121 \
				and (ratio >= 0.999 or fposmod(atan2(dx, -dy), TAU) < limit)
			if inside and start == 99:
				start = dx
			elif not inside and start != 99:
				_px(c.x + start, c.y + dy, dx - start, 1, glow)
				start = 99


func _draw_icon(c: Vector2, kind: int) -> void:
	if not ICONS.has(kind):
		return
	var rows: Array = ICONS[kind]
	var w: int = (rows[0] as String).length()
	var top_left := c - Vector2(floorf(w * 0.5), floorf(rows.size() * 0.5))
	for pass_i in 2:
		var o := Vector2(1, 1) if pass_i == 0 else Vector2.ZERO
		var col := SHADOW if pass_i == 0 else CREAM
		for y in rows.size():
			var row: String = rows[y]
			var start := -1
			for x in w + 1:
				var on := x < w and row[x] == "#"
				if on and start < 0:
					start = x
				elif not on and start >= 0:
					_px(top_left.x + start + o.x, top_left.y + y + o.y, x - start, 1, col)
					start = -1


## Listwa życia z mosiężnymi krawędziami i podziałką co ćwierć, pod nią cienka listwa staminy.
func _draw_bars() -> void:
	var x := MARGIN + 34.0
	var cy := size.y - MARGIN - 16.0
	# życie
	var y := cy - 6.0
	_px(x + 1, y + 1, BAR_W + 4, 7, SHADOW)
	_px(x, y, BAR_W + 4, 7, FILL)
	_px(x, y, BAR_W + 4, 1, BRASS)
	_px(x, y + 6, BAR_W + 4, 1, BRASS)
	_px(x, y + 1, 1, 5, BRASS.darkened(0.35))
	var hp_w := roundf(BAR_W * clampf(player.hp / player.MAX_HP, 0.0, 1.0))
	_px(x + 2, y + 2, hp_w, 3, BLOOD)
	_px(x + 2, y + 2, hp_w, 1, BLOOD.lightened(0.22))
	for q: float in [0.25, 0.5, 0.75]:
		_px(x + 2 + roundf(BAR_W * q), y + 7, 1, 3 if q == 0.5 else 2, Color(BRASS, 0.75))
	# nit zamykający listwę
	var nx := x + BAR_W + 4
	_px(nx + 1, y + 1, 5, 7, SHADOW)
	_px(nx, y + 1, 5, 5, BRASS)
	_px(nx + 1, y, 3, 7, BRASS)
	_px(nx + 1, y + 2, 3, 3, FILL)
	_px(nx + 2, y + 3, 1, 1, BRASS)
	# stamina
	var sy := cy + 7.0
	_px(x + 2, sy + 1, BAR_W, 2, SHADOW)
	_px(x + 2, sy, BAR_W, 2, Color(BRASS, 0.22))
	var st_w := roundf(BAR_W * clampf(player.stamina / player.MAX_STAMINA, 0.0, 1.0))
	_px(x + 2, sy, st_w, 2, TIRED if player.exhausted else CREAM)
