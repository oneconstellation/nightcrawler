extends SceneTree
## Wypieka art/dualshock4.svg do art/dualshock4.png w skali 1:1 i bez wygładzania krawędzi
## (piksel jest albo w pełni widoczny, albo przezroczysty), żeby pasował do pixel artu.
## Użycie: godot --headless --path . --script tools/bake_pad_image.gd

const SOURCE := "res://art/dualshock4.svg"
const TARGET := "res://art/dualshock4.png"
## piksele o mniejszym kryciu znikają, pozostałe stają się w pełni kryjące
const ALPHA_CUT := 0.45


func _initialize() -> void:
	var image := Image.new()
	var err := image.load_svg_from_string(FileAccess.get_file_as_string(SOURCE), 1.0)
	if err != OK:
		push_error("Nie wczytano %s" % SOURCE)
		quit(1)
		return
	image.convert(Image.FORMAT_RGBA8)
	for y in image.get_height():
		for x in image.get_width():
			var c := image.get_pixel(x, y)
			if c.a < ALPHA_CUT:
				image.set_pixel(x, y, Color(0, 0, 0, 0))
			else:
				# kolor bez domieszki przezroczystości (ThorVG daje wartości nie-premultiplied)
				c.a = 1.0
				image.set_pixel(x, y, c)
	err = image.save_png(ProjectSettings.globalize_path(TARGET))
	print("Zapisano %s (%dx%d)" % [TARGET, image.get_width(), image.get_height()] if err == OK else "Błąd zapisu")
	quit(0 if err == OK else 1)
