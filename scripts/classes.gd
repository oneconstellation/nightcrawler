## Klasy postaci do wyboru po „Nowa gra”: kolor parasola, zestaw broni i opis do menu.
## Gracz, menu i main.gd czytają je stąd, więc nowa klasa to jeden wpis w LIST.
extends RefCounted

const Figure = preload("res://scripts/figure.gd")

enum Id { HUNTER, MAGE }

const LIST := [
	{
		"name": "Łowca",
		"item": "Czerwony parasol",
		"umbrella": Color(0.62, 0.04, 0.06),
		# kolejność to klawisze 1 / 2 / 3
		"weapons": [Figure.Weapon.SWORD, Figure.Weapon.PISTOL, Figure.Weapon.SHOTGUN],
		"preview_weapon": Figure.Weapon.SHOTGUN,
		"description": [
			"Twardziel z bronią palną i stalą.",
			"Strzelba – 7 śrucin naraz, z bliska",
			"   zmiata Cienie z ulicy.",
			"Pistolet – szybkie, celne strzały.",
			"Miecz – combo trzech cięć i Wir.",
		],
	},
	{
		"name": "Zaklinacz Burzy",
		"item": "Niebieski parasol",
		"umbrella": Color(0.06, 0.2, 0.62),
		"weapons": [Figure.Weapon.FIREBALL, Figure.Weapon.STORM_ORB],
		"preview_weapon": Figure.Weapon.FIREBALL,
		"description": [
			"Mag, który ciska kule żywiołów.",
			"Kula ognia – szybka, wybucha",
			"   i parzy Cienie dookoła.",
			"Kula burzy – powolna, przenika",
			"   Cienie i razi je piorunami.",
		],
	},
]


static func get_class_info(id: int) -> Dictionary:
	return LIST[clampi(id, 0, LIST.size() - 1)]


## Klasa, która ma tę broń (np. dla flagi testowej --weapon); -1, jeśli żadna.
static func class_with_weapon(kind: int) -> int:
	for i in LIST.size():
		if kind in LIST[i].weapons:
			return i
	return -1
