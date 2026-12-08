## Rysunek pada w menu (Opcje → Pad): zarys DualShocka 4 (art/dualshock4.png, wypiekany
## z art/dualshock4.svg przez tools/bake_pad_image.gd) i akcje podpisane przy przyciskach,
## z kreskami do nich. Podpisy biorą się z tych samych przypisań co gra i pomoc.
extends RefCounted

const Bindings = preload("res://scripts/control_bindings.gd")
const Gamepad = preload("res://scripts/gamepad.gd")
const IMAGE = preload("res://art/dualshock4.png")
const FONT = preload("res://fonts/Ithaca.ttf")
const TEXT := 16
## odstęp między podpisami w kolumnie
const LINE := 15
## podpisy zaczynają się tyle od środka obrazka
const LABEL_X := 114.0
## środek podpisów w pionie (piksele obrazka od góry)
const LABEL_MID := 46.0

const MARK := Color(0.945, 0.9, 0.78)
const LEAD := Color(0.79, 0.64, 0.35, 0.75)
const SHADOW := Color(0.0, 0.0, 0.02, 0.85)

## punkty przycisków na obrazku (piksele od lewego górnego rogu), zgodne z dualshock4.svg
const ANCHORS := {
	"l2": Vector2(43, 6), JOY_BUTTON_LEFT_SHOULDER: Vector2(43, 14),
	"r2": Vector2(157, 6), JOY_BUTTON_RIGHT_SHOULDER: Vector2(157, 14),
	JOY_BUTTON_DPAD_UP: Vector2(44, 38), JOY_BUTTON_DPAD_DOWN: Vector2(44, 54),
	JOY_BUTTON_DPAD_LEFT: Vector2(35, 46), JOY_BUTTON_DPAD_RIGHT: Vector2(53, 46),
	JOY_BUTTON_Y: Vector2(156, 34), JOY_BUTTON_B: Vector2(168, 46),
	JOY_BUTTON_A: Vector2(156, 58), JOY_BUTTON_X: Vector2(144, 46),
	JOY_BUTTON_BACK: Vector2(59, 29), JOY_BUTTON_START: Vector2(140, 29),
	"ls": Vector2(72, 66), "rs": Vector2(128, 66),
}


## Rysuje pad z górną krawędzią obrazka w `top` (środek w poziomie).
static func draw(c: CanvasItem, top: Vector2) -> void:
	var corner := (top - Vector2(IMAGE.get_width() / 2.0, 0.0)).round()
	c.draw_texture(IMAGE, corner)
	var anchors := {}
	for key in ANCHORS:
		anchors[key] = corner + ANCHORS[key]
	_labels(c, corner + Vector2(IMAGE.get_width() / 2.0, 0.0), anchors)


## Co robi każdy przycisk: z przypisań w control_bindings.gd, spustów z gamepad.gd i menu.
static func actions() -> Dictionary:
	var result := {}
	for action in Bindings.PAD:
		if action.begins_with("move_"):
			continue
		for code in Bindings.PAD[action]:
			if code is int:
				_add(result, code, Bindings.ACTIONS[action][0])
	for axis in Gamepad.TRIGGERS:
		_add(result, "l2" if axis == JOY_AXIS_TRIGGER_LEFT else "r2", Bindings.ACTIONS[Gamepad.TRIGGERS[axis]][0])
	_add(result, "ls", "Ruch")
	_add(result, "rs", "Celowanie")
	_add(result, JOY_BUTTON_A, "Zatwierdź w menu")
	_add(result, JOY_BUTTON_B, "Wróć w menu")
	_add(result, JOY_BUTTON_START, "Pauza")
	return result


static func _add(result: Dictionary, key: Variant, text: String) -> void:
	if not result.has(key):
		result[key] = PackedStringArray()
	result[key].append(text)


## Podpisy w dwóch kolumnach po bokach, ułożone od góry według wysokości przycisku,
## żeby kreski się nie krzyżowały.
static func _labels(c: CanvasItem, o: Vector2, anchors: Dictionary) -> void:
	var texts := actions()
	for side in [-1, 1]:
		var rows := []
		for key in texts:
			var p: Vector2 = anchors[key]
			if signf(p.x - o.x) == side:
				rows.append([p, ", ".join(texts[key])])
		rows.sort_custom(func(a, b): return a[0].y < b[0].y or (a[0].y == b[0].y and a[0].x * side > b[0].x * side))
		var y: float = o.y + LABEL_MID - (rows.size() - 1) * LINE / 2.0
		for row in rows:
			var text: String = row[1]
			var w := FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT).x
			var x: float = o.x + side * LABEL_X - (w if side < 0 else 0.0)
			var pos := Vector2(x, y).round()
			c.draw_string(FONT, pos + Vector2(1, 1), text, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT, SHADOW)
			c.draw_string(FONT, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT, MARK)
			var start: Vector2 = Vector2(o.x + side * (LABEL_X - 4.0), pos.y - 4.0)
			var p: Vector2 = row[0]
			c.draw_line(start, start + Vector2(-side * 6.0, 0), LEAD)
			c.draw_line(start + Vector2(-side * 6.0, 0), p, LEAD)
			c.draw_rect(Rect2(p - Vector2(1, 1), Vector2(2, 2)), LEAD)
			y += LINE
