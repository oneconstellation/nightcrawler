#!/usr/bin/env bash
# Test dymny: uruchamia grę bez okna na kilkaset klatek (z walką każdą bronią i czarem)
# i kończy się błędem, jeśli którykolwiek skrypt się nie wczytał albo rzucił błąd.
# Użycie: tools/smoke.sh [ścieżka do Godota]
set -u
GODOT="${1:-godot}"
cd "$(dirname "$0")/.."

# po świeżym klonie importuje zasoby (np. fonty), których gra potrzebuje przy starcie
"$GODOT" --headless --path . --import >/dev/null 2>&1

status=0
"$GODOT" --headless --path . --script tools/test_controls.gd || status=1
for weapon in 1 2 3 4 5; do
	log="$("$GODOT" --headless --path . --quit-after 300 -- \
		--weapon="$weapon" --enemy-near=2 --combo=30,45,60,s80,120,160 2>&1)"
	if grep -E "SCRIPT ERROR|Parse Error|Failed to load script" -A2 <<<"$log"; then
		echo "BŁĄD: skrypty zgłosiły błędy (broń $weapon)"
		status=1
	elif ! grep -q "Miasto:" <<<"$log"; then
		echo "BŁĄD: gra nie wystartowała (broń $weapon)"
		tail -20 <<<"$log"
		status=1
	else
		echo "OK: broń $weapon"
	fi
done
# menu główne: opcje, powrót, nowa gra, wybór klasy (mag); potem pauza i wznowienie;
# osobno pauza, opcje z pauzy i wyjście do menu
for flags in "--menu --press=40:down,50:enter,60:enter,70:s,80:enter,90:esc,100:enter,110:down,115:up,120:down,130:enter,150:esc,170:enter" \
		"--weapon=1 --enemy-near=2 --press=40:esc,60:down,70:enter,80:esc,90:down,95:down,110:enter"; do
	# shellcheck disable=SC2086
	log="$("$GODOT" --headless --path . --quit-after 300 -- $flags 2>&1)"
	if grep -E "SCRIPT ERROR|Parse Error|Failed to load script" -A2 <<<"$log"; then
		echo "BŁĄD: skrypty zgłosiły błędy (menu: $flags)"
		status=1
	else
		echo "OK: menu ($flags)"
	fi
done
exit $status
