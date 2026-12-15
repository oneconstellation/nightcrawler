## Okno rozmowy w klimacie czarno-białego kryminału: kinowe pasy u góry i u dołu, przyciemniony
## (zamrożony) świat pod spodem, po lewej portret rozmówcy jak kadr z filmu noir (osobny mały świat
## 3D: typek pod latarnią na tle miasta w deszczu, w czerni i bieli, kolor zostaje tylko czerwieni),
## po prawej imię, kwestia wypisywana znak po znaku i odpowiedzi gracza w stylu menu gry.
## Poza rozmową rysuje tylko podpowiedź „E – rozmawiaj” w punkcie `prompt_at`.
## Sterowanie: 1–9 albo W/S i Enter, mysz (najechanie, klik), Esc kończy rozmowę; na padzie
## gałka albo krzyżak, przycisk zatwierdzania i cofania (ui_*, mapuje je gamepad.gd).
## Samo niczego w grze nie zatrzymuje: main.gd zamraża świat przy `open` i wznawia po `closed`.
extends Control

signal closed

const FONT = preload("res://fonts/Ithaca.ttf")
const Stranger = preload("res://scripts/stranger.gd")
const Figure = preload("res://scripts/figure.gd")
const NOIR_SHADER = preload("res://shaders/noir_portrait.gdshader")
const TEXT := 16
const LINE := 16
const ROW := 20
## portret w pikselach renderu (rysowany 1:1, więc trzyma siatkę pixel artu)
const PORTRAIT := Vector2i(168, 208)
const GAP := 26
const TEXT_W := 290
## wysokość kinowych pasów
const BAR := 30
## tempo wypisywania kwestii (znaki na sekundę) i czas wejścia okna (s)
const REVEAL_SPEED := 40.0
const OPEN_TIME := 0.35

## kolory jak w menu gry
const CREAM := Color(0.945, 0.9, 0.78)
const BRASS := Color(0.79, 0.64, 0.35)
const DIM := Color(0.62, 0.66, 0.74, 0.8)
const SHADOW := Color(0.0, 0.0, 0.02, 0.85)
const INK := Color(0.01, 0.012, 0.03)

## Rozmowa to drzewo węzłów: {id: {"line": kwestia rozmówcy, "replies": [{"text": ..., "next": id}]}}.
## Odpowiedź bez "next" (albo z pustym) kończy rozmowę.
var speaker := ""
var tree := {}
var line := ""
var replies: Array = []
## pozycja podpowiedzi na ekranie albo null (nie pokazuj) i nazwa klawisza w ramce
var prompt_at = null
var prompt_key := "E"
## podpowiedź sterowania na dolnym pasie (main.gd: klawiatura albo pad)
var hint := "Cyfry, W / S – wybór      Enter – odpowiedz      Esc – odejdź"

var _open := false
var _selected := 0
var _shown := 0.0
var _t := 0.0
var _anim := 0.0
var _rects: Array[Rect2] = []
var _portrait: SubViewport
var _portrait_rect: TextureRect
var _head: Node3D
var _rain: GPUParticles3D


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_build_portrait()
	resized.connect(_layout)


func is_open() -> bool:
	return _open


func open(p_speaker: String, p_tree: Dictionary, start: String) -> void:
	speaker = p_speaker
	tree = p_tree
	_go(start)
	_open = true
	_anim = 0.0
	prompt_at = null
	_portrait.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_portrait_rect.visible = true
	_rain.emitting = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_layout()
	queue_redraw()


## Zamyka okno bez sygnału (np. przy wyjściu do menu).
func close() -> void:
	_open = false
	modulate.a = 1.0
	_portrait.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_portrait_rect.visible = false
	_rain.emitting = false
	queue_redraw()


func _finish() -> void:
	close()
	closed.emit()


func _choose(i: int) -> void:
	if i < 0 or i >= replies.size():
		return
	_selected = i
	var next: String = replies[i].get("next", "")
	if next == "" or not tree.has(next):
		_finish()
	else:
		_go(next)


## Przejście do węzła: nowa kwestia wypisywana od początku, zaznaczona pierwsza odpowiedź.
func _go(id: String) -> void:
	var node: Dictionary = tree[id]
	line = node.line
	replies = node.replies
	_selected = 0
	_shown = 0.0


func _process(delta: float) -> void:
	_t += delta
	if _open:
		_anim = minf(_anim + delta / OPEN_TIME, 1.0)
		modulate.a = _ease()
		# kwestia zaczyna się, gdy okno już weszło
		if _anim >= 1.0:
			_shown = minf(_shown + delta * REVEAL_SPEED, line.length())
		_animate_head()
	queue_redraw()


func _ease() -> float:
	return 1.0 - pow(1.0 - _anim, 3.0)


func _input(event: InputEvent) -> void:
	if not _open:
		return
	if event is InputEventMouseMotion:
		var hover := _reply_at(make_input_local(event).position)
		if hover >= 0:
			_selected = hover
		return
	if event is InputEventMouseButton:
		if event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			var hit := _reply_at(make_input_local(event).position)
			if _shown < line.length():
				_shown = line.length()
			elif hit >= 0:
				_choose(hit)
		get_viewport().set_input_as_handled()
		return
	# ruch gałek zostaje dla gamepad.gd: zamienia go na pojedyncze kroki ui_up / ui_down
	if not (event is InputEventKey or event is InputEventJoypadButton or event is InputEventAction):
		return
	# w trakcie rozmowy żaden klawisz ani przycisk pada nie trafia do gry pod spodem
	get_viewport().set_input_as_handled()
	if not event.is_pressed() or event.is_echo():
		return
	var key: int = (event as InputEventKey).physical_keycode if event is InputEventKey else 0
	if event.is_action("ui_cancel"):
		_finish()
	elif key >= KEY_1 and key <= KEY_9:
		_choose(key - KEY_1)
	elif event.is_action("ui_up") or key == KEY_W:
		_selected = posmod(_selected - 1, replies.size())
	elif event.is_action("ui_down") or key == KEY_S:
		_selected = posmod(_selected + 1, replies.size())
	elif event.is_action("ui_accept") or event.is_action("interact"):
		# pierwsze naciśnięcie dokańcza wypisywaną kwestię
		if _shown < line.length():
			_shown = line.length()
		else:
			_choose(_selected)


func _reply_at(p: Vector2) -> int:
	for i in _rects.size():
		if _rects[i].has_point(p):
			return i
	return -1


# ---------------------------------------------------------------- układ i rysowanie

## Lewy górny róg portretu; kompozycja (portret + kolumna tekstu) jest wyśrodkowana.
func _portrait_pos() -> Vector2:
	var w := PORTRAIT.x + GAP + TEXT_W
	return Vector2(roundf((size.x - w) * 0.5), roundf((size.y - PORTRAIT.y) * 0.5) - 4.0)


func _layout() -> void:
	if _portrait_rect:
		_portrait_rect.position = _portrait_pos()


func _text(pos: Vector2, text: String, color: Color) -> void:
	draw_string(FONT, pos + Vector2(1, 1), text, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT, SHADOW)
	draw_string(FONT, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT, color)


func _width(text: String) -> float:
	return FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT).x


## Dzieli tekst na wiersze mieszczące się w `width` pikselach.
func _wrap(text: String, width: float) -> PackedStringArray:
	var out := PackedStringArray()
	var cur := ""
	for word in text.split(" "):
		var test := word if cur == "" else cur + " " + word
		if cur != "" and _width(test) > width:
			out.append(cur)
			cur = word
		else:
			cur = test
	if cur != "":
		out.append(cur)
	return out


func _draw() -> void:
	_rects.clear()
	if not _open:
		if prompt_at != null:
			_draw_prompt(prompt_at)
		return
	# zamrożony świat zostaje pod spodem, mocno przyciemniony
	draw_rect(Rect2(Vector2.ZERO, size), Color(INK, 0.8))
	# kinowe pasy wjeżdżają z góry i z dołu
	var bar := roundf(BAR * _ease())
	draw_rect(Rect2(0, 0, size.x, bar), Color.BLACK)
	draw_rect(Rect2(0, size.y - bar, size.x, bar), Color.BLACK)

	var pp := _portrait_pos()
	# portret: cień pod spodem, cienka mosiężna ramka
	draw_rect(Rect2(pp + Vector2(4, 4), Vector2(PORTRAIT)), Color(0, 0, 0, 0.6))
	draw_rect(Rect2(pp - Vector2(3, 3), Vector2(PORTRAIT) + Vector2(6, 6)), BRASS, false, 1.0)
	draw_rect(Rect2(pp - Vector2(1, 1), Vector2(PORTRAIT) + Vector2(2, 2)), Color.BLACK)

	var x := pp.x + PORTRAIT.x + GAP
	var y := pp.y + 22.0
	_text(Vector2(x, y), speaker.to_upper(), BRASS)
	y += 6.0
	draw_rect(Rect2(x, y, 80, 1), BRASS)
	y += 24.0

	# kwestia w cudzysłowie, wypisywana znak po znaku; wiersze liczone dla pełnego tekstu,
	# żeby słowa nie skakały między wierszami w trakcie pisania
	var quoted := "„" + line + "”"
	var lines := _wrap(quoted, TEXT_W)
	var left := int(_shown) + 1 if _shown < line.length() else quoted.length()
	for l in lines:
		_text(Vector2(x, y), l.substr(0, left), CREAM)
		left = maxi(left - l.length() - 1, 0)
		y += LINE
	# migający kursor maszyny do pisania, gdy kwestia jest już cała
	if _shown >= line.length() and fmod(_t, 1.0) < 0.5:
		var last := lines[lines.size() - 1]
		draw_rect(Rect2(x + _width(last) + 3, y - LINE - 2, 6, 1), CREAM)

	y += 22.0
	var ready := _shown >= line.length()
	for i in replies.size():
		var chosen := i == _selected and ready
		var color := (BRASS if chosen else CREAM) if ready else DIM
		var label := "%d.  %s" % [i + 1, replies[i].text]
		var row_top := y
		for l in _wrap(label, TEXT_W - 4):
			_text(Vector2(x + 4, y), l, color)
			y += LINE
		if chosen:
			# mosiężny romb jak w menu
			var c := Vector2(x - 8.0, row_top - 5.0)
			draw_rect(Rect2(c.x - 1, c.y - 3, 3, 7), BRASS)
			draw_rect(Rect2(c.x - 3, c.y - 1, 7, 3), BRASS)
		_rects.append(Rect2(x - 14.0, row_top - 14.0, TEXT_W + 14.0, y - row_top + 2.0))
		y += ROW - LINE

	_text(Vector2(size.x - _width(hint) - 12.0, size.y - 10.0), hint, DIM)


## Podpowiedź obok postaci: klawisz w mosiężnej ramce i opis, jak napisy w menu.
func _draw_prompt(p: Vector2) -> void:
	p = p.round()
	# ramka rośnie z nazwą klawisza (np. „Trójkąt” na padzie)
	var key := Rect2(p + Vector2(0, -12), Vector2(maxf(_width(prompt_key) + 6.0, 13.0), 14))
	draw_rect(Rect2(key.position + Vector2(1, 1), key.size), SHADOW)
	draw_rect(key, Color(INK, 0.9))
	draw_rect(key, BRASS, false, 1.0)
	draw_string(FONT, key.position + Vector2(3, 11), prompt_key, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT, CREAM)
	# lekkie pulsowanie, żeby podpowiedź było widać w ciemności
	var a := 0.8 + 0.2 * sin(_t * 4.0)
	_text(p + Vector2(key.size.x + 5.0, 0), "rozmawiaj", Color(CREAM, a))


# ---------------------------------------------------------------- portret

## Typek od pasa w górę, z lekko dolnej perspektywy, w twardym świetle latarni z góry; za nim
## miasto: fasady z oknami, czerwony neon, latarnie i deszcz. Osobny świat, więc kadr jest zawsze
## taki sam. Czerń, biel i czerwień nadaje mu shader noir_portrait.
func _build_portrait() -> void:
	_portrait = SubViewport.new()
	_portrait.size = PORTRAIT
	_portrait.own_world_3d = true
	_portrait.msaa_3d = Viewport.MSAA_DISABLED
	_portrait.positional_shadow_atlas_size = 1024
	_portrait.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_portrait)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.03, 0.035, 0.05)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.3, 0.32, 0.4)
	env.ambient_light_energy = 0.12
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.1
	env.glow_enabled = true
	env.glow_intensity = 0.8
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 1.1
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.fog_enabled = true
	env.fog_light_color = Color(0.1, 0.1, 0.12)
	env.fog_density = 0.09
	var we := WorldEnvironment.new()
	we.environment = env
	_portrait.add_child(we)

	var cam := Camera3D.new()
	cam.fov = 30.0
	_portrait.add_child(cam)
	# z dołu: typek góruje nad graczem
	cam.look_at_from_position(Vector3(0.12, 1.5, 1.15), Vector3(0.1, 1.66, 0))

	_head = Stranger.build_visual()
	_head.rotation.y = PI + 0.32
	_portrait.add_child(_head)

	# latarnia tuż nad nim i przed nim: twarde światło z góry, głębokie cienie pod łukami brwi
	var lamp := SpotLight3D.new()
	lamp.light_color = Color(1.0, 0.95, 0.88)
	lamp.light_energy = 9.0
	lamp.spot_range = 6.0
	lamp.spot_angle = 30.0
	lamp.shadow_enabled = true
	# bez połysku: dres w ostrym odblasku wyglądał jak plastik
	lamp.light_specular = 0.05
	_portrait.add_child(lamp)
	lamp.look_at_from_position(Vector3(0.5, 3.4, 1.0), Vector3(0, 1.6, 0))
	# zimna kontra zza pleców odcina sylwetkę od tła
	var rim := OmniLight3D.new()
	rim.light_color = Color(0.7, 0.8, 1.0)
	rim.light_energy = 2.5
	rim.omni_range = 2.5
	rim.position = Vector3(-0.8, 2.0, -0.8)
	_portrait.add_child(rim)
	# czerwona poświata wykrzyknika nad głową: jedyny kolor na twarzy
	var red := OmniLight3D.new()
	red.light_color = Color(1.0, 0.05, 0.03)
	red.light_energy = 1.2
	red.omni_range = 1.5
	red.position = Vector3(-0.15, 2.3, 0.15)
	_portrait.add_child(red)

	_build_skyline()
	_build_rain()

	var mat := ShaderMaterial.new()
	mat.shader = NOIR_SHADER
	_portrait_rect = TextureRect.new()
	_portrait_rect.texture = _portrait.get_texture()
	_portrait_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_portrait_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portrait_rect.material = mat
	_portrait_rect.visible = false
	add_child(_portrait_rect)


## Fasady w kilku planach (mgła robi resztę), czerwony neon i latarnie w głębi.
func _build_skyline() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var x := -12.0
	while x < 12.0:
		var w := rng.randf_range(3.0, 6.5)
		var h := rng.randf_range(7.0, 22.0)
		var z := rng.randf_range(-7.0, -18.0)
		_facade(Vector3(x + w * 0.5, h * 0.5 - 1.0, z), Vector2(w, h), rng)
		x += w + rng.randf_range(0.2, 1.5)
	var neon := Label3D.new()
	# pionowy szyld przy prawej krawędzi kadru
	neon.text = "H\nO\nT\nE\nL"
	neon.line_spacing = -6.0
	neon.font = FONT
	neon.font_size = 32
	neon.pixel_size = 0.012
	neon.outline_size = 0
	neon.shaded = false
	neon.modulate = Color(3.0, 0.25, 0.2)
	neon.position = Vector3(0.64, 1.95, -2.2)
	neon.rotation.y = -0.25
	neon.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_portrait.add_child(neon)
	var neon_light := OmniLight3D.new()
	neon_light.light_color = Color(1.0, 0.1, 0.08)
	neon_light.light_energy = 2.0
	neon_light.omni_range = 5.0
	neon_light.position = neon.position + Vector3(0, 0, 0.6)
	_portrait.add_child(neon_light)
	for lp in [Vector3(2.6, 4.5, -7.0), Vector3(-5.0, 4.5, -12.0)]:
		var bulb := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.18
		sm.height = 0.36
		bulb.mesh = sm
		var bm := StandardMaterial3D.new()
		bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bm.albedo_color = Color(4.0, 3.6, 3.0)
		bulb.material_override = bm
		bulb.position = lp
		_portrait.add_child(bulb)


## Płaska fasada z siatką okien; część okien świeci.
func _facade(pos: Vector3, sz: Vector2, rng: RandomNumberGenerator) -> void:
	var cols := maxi(int(sz.x / 1.3), 1)
	var rows := maxi(int(sz.y / 1.6), 1)
	var img := Image.create(cols * 4, rows * 4, false, Image.FORMAT_RGB8)
	img.fill(Color(0.06, 0.06, 0.065))
	var lit := Image.create(cols * 4, rows * 4, false, Image.FORMAT_RGB8)
	lit.fill(Color.BLACK)
	for cx in cols:
		for cy in rows:
			var on := rng.randf() < 0.18
			var c := Color(1.0, 0.9, 0.75) if on else Color(0.02, 0.02, 0.03)
			for px in range(1, 3):
				for py in range(1, 4):
					img.set_pixel(cx * 4 + px, cy * 4 + py, c)
					if on:
						lit.set_pixel(cx * 4 + px, cy * 4 + py, c)
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.emission_enabled = true
	m.emission_texture = ImageTexture.create_from_image(lit)
	m.emission_energy_multiplier = 0.7
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	m.roughness = 0.9
	var q := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = sz
	q.mesh = qm
	q.material_override = m
	q.position = pos
	_portrait.add_child(q)


## Deszcz: cienkie, jasne kreski; w świetle latarni najlepiej widać je przed twarzą.
func _build_rain() -> void:
	_rain = GPUParticles3D.new()
	_rain.amount = 400
	_rain.lifetime = 0.8
	_rain.preprocess = 1.0
	_rain.emitting = false
	_rain.visibility_aabb = AABB(Vector3(-6, -10, -10), Vector3(12, 20, 14))
	_rain.position = Vector3(0, 6, -3.0)
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(3.5, 0.5, 3.4)
	pm.direction = Vector3(0.1, -1, 0)
	pm.spread = 2.0
	pm.initial_velocity_min = 13.0
	pm.initial_velocity_max = 16.0
	pm.gravity = Vector3.ZERO
	_rain.process_material = pm
	var streak := QuadMesh.new()
	streak.size = Vector2(0.012, 0.35)
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.albedo_color = Color(0.85, 0.88, 0.95, 0.4)
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	streak.material = sm
	_rain.draw_pass_1 = streak
	_portrait.add_child(_rain)


## Portret żyje: oddech, lekkie kołysanie, a gdy typek mówi, głowa kiwa się w rytm słów.
func _animate_head() -> void:
	var r := Figure.rig(_head)
	var talking := _anim >= 1.0 and _shown < line.length()
	r.body.position.y = sin(_t * 1.6) * 0.006
	r.body.rotation.z = sin(_t * 0.7) * 0.02
	var nod := sin(_t * 11.0) * 0.035 if talking else 0.0
	r.chest.rotation.x = lerpf(r.chest.rotation.x, nod, 0.3)
	r.chest.rotation.y = sin(_t * 0.5) * 0.05
