# NightCrawler: prototyp

Prototyp eksploracji miasta w Godocie 4.3: widok izometryczny 3D, czas rzeczywisty, noc i deszcz.
Prawie wszystko powstaje proceduralnie z kodu; jedynym modelem z pliku jest protagonista
(zbudowany skryptem w Blenderze z postaci proceduralnej, niżej).

| | |
|---|---|
| ![Ulica przy motelu](docs/zrzut-ulica.png) | ![Skrzyżowanie przy hotelu](docs/zrzut-skrzyzowanie.png) |
| ![Walka mieczem z Cieniami](docs/zrzut-miecz.png) | ![Strzał z pistoletu](docs/zrzut-pistolet.png) |

## Uruchomienie

1. Zainstaluj **Godot 4.3** lub nowszy (wersja standardowa, nie .NET).
2. W Project Managerze wybierz **Import**, wskaż `project.godot` i naciśnij **F5**.

Projekt używa renderera **Forward+**, bo potrzebuje odbić SSR, mgły wolumetrycznej i parametrów
per instancja w shaderze. Na słabszym GPU wyłącz mgłę wolumetryczną klawiszem **V**.

Obraz 3D renderuje się w niskiej rozdzielczości (wysokość 360 px, szerokość zależna od proporcji
ekranu) i jest powiększany całkowitą wielokrotnością bez wygładzania, co daje wygląd pixel artu
i kilkukrotnie mniejszy koszt GPU. Rozdzielczość bazową zmienisz w `project.godot`
(`display/window/size/viewport_height`): więcej pikseli to drobniejszy obraz i niższy FPS.
Kamera jest przyciągana do siatki tych pikseli, a ułamek piksela kompensuje przesunięcie
obrazu, więc piksele nie migoczą przy ruchu (`scripts/pixel_view.gd`). Kolory są ograniczane
do nocnej palety z ditheringiem (`shaders/palette.gdshader`, klawisz **P**).

## Sterowanie

W **Opcje → Sterowanie** możesz zmienić przypisania klawiatury i myszy z menu głównego lub pauzy. Każda akcja ma dwa równorzędne pola. Zmiany zapisują się od razu. Przy zajętym przycisku wybierz inny albo użyj „Przenieś”. Poniższa tabela pokazuje ustawienia domyślne.

| Klawisz | Akcja |
|---|---|
| WASD / strzałki | ruch bezpośredni względem kamery |
| Shift | bieg (zużywa staminę; listwa pod życiem) |
| Kółko myszy | zmiana broni (Łowca: miecz → pistolet → strzelba; Zaklinacz: kula ognia ↔ kula burzy) |
| F | latarka |
| E | rozmowa (przy postaci z czerwonym wykrzyknikiem; klawisz zmienisz w opcjach); w oknie rozmowy: 1 / 2 albo W / S i Enter, Esc kończy |
| 1 / 2 / 3 | Łowca: miecz / pistolet / strzelba; Zaklinacz: kula ognia / kula burzy |
| LPM | miecz: cięcie w stronę kursora, kolejne kliknięcia to combo 3 cięć; pistolet: strzał; strzelba: 7 śrucin w wachlarzu; kula ognia / kula burzy: rzut w stronę kursora |
| Spacja | Wir: szybki obrót z mieczem, także w biegu (odnowienie 2,5 s) |
| V | mgła wolumetryczna wł./wył. |
| P | ograniczona paleta kolorów wł./wył. |
| H / F1 | pomoc ze sterowaniem i licznik klatek (domyślnie ukryte) |
| F11 | pełny ekran |
| Esc | pauza (w menu: powrót) |
| W / S, Enter, mysz | poruszanie się po menu |

### Pad

DualShock 4 (i każdy pad rozpoznawany przez Godota, np. DualSense czy Xbox) działa od razu po podłączeniu, także w trakcie gry. Aktywne jest ostatnio użyte urządzenie: ruch gałką albo przycisk pada przełącza na pada, klawisz albo mysz z powrotem na klawiaturę. Pomoc i podpowiedzi w menu pokazują przyciski aktywnego urządzenia. Odłączenie pada w trakcie walki pauzuje grę. Przyciski pada są stałe (nie zmienia się ich w opcjach); **Opcje → Pad** pokazuje nazwę wykrytego pada i zarys DualShocka 4 z akcjami podpisanymi przy przyciskach (rysunek: `art/dualshock4.svg`, wypiekany do PNG przez `tools/bake_pad_image.gd`).

| Przycisk (PS / Xbox) | Akcja |
|---|---|
| Lewa gałka | ruch |
| Prawa gałka | celowanie niezależne od ruchu: po puszczeniu gałki celownik zostaje w ostatnim kierunku (na początku rozgrywki w stronę, w którą patrzy postać); celownik broni palnej stoi 6 m od postaci |
| R2 / RT, Kwadrat / X | atak |
| L2 / LT | bieg |
| R1 / RB | Wir |
| Krzyżak ← / →, L1 / LB | poprzednia / następna broń |
| Krzyżak ↑ | latarka |
| Trójkąt / Y | rozmowa (przy postaci z czerwonym wykrzyknikiem); w oknie rozmowy gałka lub krzyżak, Krzyżyk / A odpowiada, Kółko / B kończy |
| Share / View | pomoc |
| Options / Menu | pauza (na pauzie: wznów) |
| Krzyżak lub lewa gałka, Krzyżyk / A, Kółko / B | poruszanie się po menu, zatwierdzanie, powrót |

Pad wibruje przy trafieniu przeciwnika (słabiej) i przy otrzymaniu obrażeń (mocniej).

## Co jest w środku

- **Menu i przebieg gry** (`scripts/menu.gd`, stany w `scripts/main.gd`): menu główne (Nowa gra, Opcje, Wyjdź)
  na tle kamery lecącej powoli nad miastem. „Nowa gra” otwiera wybór klasy: lista po lewej, a po prawej
  obracający się podgląd postaci (osobny mały świat 3D w `SubViewport`) z nazwą klasy i opisem.
  Rozgrywka to jedno życie i licznik pokonanych Cieni; po śmierci gra wraca do menu i pokazuje wynik.
  Esc otwiera pauzę (Wznów, Opcje, Wyjdź do menu głównego): Cienie, przechodnie i samochody stają,
  ale deszcz pada dalej, a postać zapala papierosa (niżej). Trwający atak się kończy, rzucone kule czarów
  wiszą w powietrzu, a stamina, odnowienia broni i nietykalność stoją; po wznowieniu postać ma 0,8 s ochrony,
  bo Cień zatrzymany w pół ciosu kończy go od razu. Opcje: mgła wolumetryczna i paleta kolorów,
  zapisywane w `user://settings.cfg`.
- **Dialogi** (`scripts/stranger.gd`, `scripts/dialogue.gd`): po drugiej stronie ulicy od startu,
  w najciemniejszym miejscu chodnika naprzeciwko (ocena światła latarni i neonów), stoi zamaskowany typek
  w kominiarce z bujającym się czerwonym wykrzyknikiem nad głową. Gdy gracz podejdzie, typek się odwraca, a obok
  postaci pojawia się podpowiedź „E – rozmawiaj”. Okno rozmowy w klimacie kryminału noir: kinowe pasy, przyciemniony świat pod spodem,
  po lewej portret w mosiężnej ramce (osobny mały świat 3D: typek pod latarnią na tle miasta w deszczu,
  shader `shaders/noir_portrait.gdshader` robi z niego czarno-biały kadr z ziarnem i winietą, kolor zostaje
  tylko czerwieni), po prawej imię, kwestia wypisywana znak po znaku i odpowiedzi jak pozycje menu. Rozmowa to drzewo kwestii i odpowiedzi (`TALK` w `scripts/stranger.gd`): typek nie wie,
  kim jest, a protagonista też nie pamięta, kim jest i co robi w mieście; przy kolejnym podejściu typek wita go
  inaczej. Na czas rozmowy świat stoi jak
  na pauzie. Test: `-- --at-stranger --press=60:e`.
- **Klasy** (`scripts/classes.gd`): kolor parasola, zestaw broni i opis do menu. Klasa zapisuje się
  w `user://settings.cfg` i jest zaznaczona przy następnej grze.
  - **Łowca** (czerwony parasol): miecz, pistolet i strzelba.
  - **Zaklinacz Burzy** (niebieski parasol): w lewej dłoni unosi się świecąca kula, która gaśnie po rzucie
    i odrasta razem z odnowieniem (`scripts/spell_combat.gd`).
    **Kula ognia** (`scripts/fireball_spell.gd`): szybka (18 m/s), wybucha na pierwszym Cieniu albo ścianie
    i parzy wszystkich w promieniu 2,6 m (42 obrażeń w środku, 14 na brzegu), rzut co 0,6 s.
    **Kula burzy** (`scripts/storm_orb_spell.gd`): powolna (6 m/s), przenika Cienie (24 obrażeń przy dotyku)
    i co 0,3 s razi piorunem dwóch najbliższych w promieniu 4,5 m (po 9 obrażeń, zatrzymuje ich), rzut co 1,6 s.

- **Kamera** (`scripts/camera_rig.gd`): perspektywa o wąskim kącie widzenia pod kątem 50°.
  Wygląda prawie jak rzut izometryczny, ale dobrze współpracuje z odbiciami i mgłą.
  Kąt jest stały, a zoom dynamiczny: jeden poziom do przemieszczania się i płynne przybliżenie, gdy Cienie
  są już przy graczu (słabsze, im więcej ich walczy naraz). Cienie nadchodzące z daleka nie ruszają kamery.
- **Postać** (`scripts/figure.gd`): protagonista w fedorze i długim płaszczu z postawionym kołnierzem,
  twarz w cieniu ze świecącymi oczami. Nogi i ręce na zawiasach (z kolanami i łokciami) dają animację
  kroków, lewa ręka trzyma wybraną broń. Protagonistę rysuje model ze szkieletem
  (`art/protagonist/protagonist.glb`): zawiasy zostają jako niewidoczne źródło pozy, a
  `scripts/figure_model.gd` co klatkę przenosi ich ruch na kości. Przechodnie i Cienie są nadal z brył.
  Kroki mają cichy, mokry dźwięk generowany przy starcie (`scripts/footsteps.gd`).
  Klasa i broń zapisują się w `user://settings.cfg`.
- **Walka mieczem** (`scripts/sword_combat.gd`): ręcznie kluczowane pozy z rwanymi przejściami,
  biały ślad ostrza (wstęga z ostatnich 0,15 s), proceduralny świst, wstrząs kamery przy ciosie kończącym.
  Poza atakiem miecz ma własną pozę zamiast wymachu ręki: w chodzie garda z ostrzem uniesionym
  przed sobą, w sprincie ręka z tyłu i ostrze poziomo za plecami; na postoju zwisa przy nodze.
- **Pistolet** (`scripts/pistol_combat.gd`): błyskawiczne uniesienie broni, odrzut, błysk z lufy
  ze światłem oświetlającym ulicę, smuga pocisku do miejsca trafienia (raycast), iskry, łuska i huk z echem.
  Strzał zadaje 30–40 obrażeń, więc Cień pada po 2–3 trafieniach.
- **Strzelba** (`scripts/shotgun_combat.gd`, rozszerza pistolet) z dźwignią w stylu Winchestera 1887:
  7 śrucin naraz rozchodzących się ciasno w trójkąt (wachlarz 20°, zasięg 18 m), po 12–16 obrażeń każda, strzał co 0,4 s.
  Mocny odrzut i błysk, głęboki huk z echem, a po strzale przeładowanie „flipem”: broń robi pełny obrót
  wokół dłoni (lufa najpierw w dół), dźwignia otwiera się w locie, czerwona łuska wylatuje w górę, a po powrocie
  zamek domyka się ciężkim „czk-CZAK”. Całość trwa 0,36 s, więc mieści się w przerwie między strzałami.
- **Papieros na pauzie** (`scripts/smoking.gd`): postać staje, chowa broń pod płaszcz, wyjmuje papierosa
  i odpala go zapalniczką (klik, płomień oświetla dłoń i spód parasola), a kamera robi zbliżenie
  (`CLOSE_UP_DIST` w `scripts/camera_rig.gd`). Pali, dopóki gra stoi: co kilka sekund się zaciąga, żar rozbłyska,
  a chwilę później znad parasola unosi się kłąb dymu. Po wznowieniu pstryka niedopałek na ziemię, gdzie dogasa,
  i wyjmuje broń; kliknięcie ataku tuż po wznowieniu wyciąga ją od razu i strzela bez zwłoki.
- **HUD** (`scripts/weapon_hud.gd`): w lewym dolnym rogu, w stylu kieszonkowego zegarka. Na mosiężnej tarczy
  pikselowa ikona wybranej broni; odnowienie to wskazówka cofająca się do godziny 12. Obok listwa życia
  z podziałką i cienka listwa staminy (szarzeje po wyczerpaniu).
  Mały biały celownik: z mieczem stoi przed graczem w stronę kursora, z bronią palną zastępuje kursor myszy.
- **Font** (`fonts/Ithaca.ttf`, autor GGBotNet, licencja SIL OFL w `fonts/Ithaca-LICENSE.txt`): pikselowy,
  narysowany pod 16 px, więc jest ostry tylko w tym rozmiarze i jego wielokrotnościach. Wygładzanie
  jest wyłączone w ustawieniach importu. Używają go napisy HUD-u i pomoc; neony w mieście mają font domyślny.
- **Przeciwnicy** (`scripts/enemy.gd`, `scripts/enemy_director.gd`): „Cienie”, czarne jak smoła
  sylwetki bez nóg, z żarzącym się konturem (`shaders/shadow_body.gdshader`), unoszące się w dymie,
  ze świecącymi oczami, czerwoną poświatą i szponami; cięcie szponami zostawia czerwony ślad. Wałęsają się, a gdy zobaczą gracza, gonią go
  (szybciej niż marsz, wolniej niż bieg). Atak jest zapowiedziany zamachem i rozbłyskiem oczu; trafienie
  go przerywa. W okolicy gracza krąży do 8 Cieni (nowe pojawiają się 16–30 m od gracza i krążą wokół niego).
  Trafienie zatrzymuje na chwilę grę (hitstop). Gracz ma 100 HP i odradza się po śmierci.
- **Ruch** (`scripts/player.gd`): gracz chodzi WASD względem kamery, mysz służy do walki.
  Siatka nawigacji jest wypiekana przy starcie z kolizji budynków, latarni, aut i drzew (około 0,3 s)
  i prowadzi przechodniów oraz przeciwników.
- **Wycinanie budynków** (`shaders/building.gdshader`): budynek, który zasłania gracza,
  dostaje dziurę z ditheringu. Pozycja gracza trafia do shadera przez globalny uniform
  `player_position`.
- **Fasady**: okna, witryny, zasłony i migoczące telewizory generuje shader na podstawie
  ziarna (`seed`) każdego budynku, bez tekstur.
- **Mokra nawierzchnia** (`shaders/wet_surface.gdshader`): kałuże z szumu (gładkie, więc
  odbijają światło przez SSR) oraz animowane kręgi od kropli.
- **Pogoda** (`scripts/weather.gd`): deszcz i rozbryzgi jako cząsteczki GPU podążające za
  graczem, losowe błyskawice i generowany na żywo szum deszczu z grzmotami
  (`AudioStreamGenerator`).
- **Miasto** (`scripts/city_generator.gd`): siatka 5×5 kwartałów do chodzenia i pierścień
  kwartałów dekoracyjnych dookoła. W środku są latarnie sodowe i LED (część zepsuta i migocze),
  neony z napisami, samochody, które jeżdżą i zatrzymują się przed pieszymi, zaparkowane auta,
  skwery, parkingi oraz studzienki z parą.
- **Przechodnie** (`scripts/npc.gd`): wędrują między losowymi punktami siatki nawigacji.

## Co łatwo zmienić

- `CITY_SEED` w `scripts/main.gd` daje inne miasto.
- `N`, `BLOCK` i `STREET` na górze `scripts/city_generator.gd` ustalają wielkość miasta.
- `NEON_TEXTS` i `NEON_COLORS` to napisy i kolory neonów.
- `PITCH` w `scripts/camera_rig.gd` to kąt kamery.

## Struktura kodu i testy

- **Bronie** dziedziczą po `WeaponCombat` (`scripts/weapon_combat.gd`). Gracz, HUD i `main.gd` znają tylko
  ten interfejs, więc nowa broń to nowa podklasa, jeden wpis w `Player.all_weapons` i jeden na liście
  broni klasy w `scripts/classes.gd`. Czary dziedziczą po `scripts/spell_combat.gd` (lot kuli, trafienia,
  poza rzutu) i nadpisują tylko to, co kula robi z Cieniami.
- **Części sylwetki** (ręce, łokcie, uchwyt broni) są dostępne przez `Figure.rig(postać)`
  (`scripts/figure_rig.gd`) zamiast przez ścieżki węzłów wpisywane ręcznie.
- **Typy między skryptami** idą przez stałe `preload` na górze pliku (np. `const Enemy = preload(...)`),
  tak jak reszta projektu. Celowo nie ma `class_name`: otwarty edytor nie zawsze zauważa, że istniejący
  skrypt dostał nazwę klasy po zmianie gałęzi, i projekt przestaje się wtedy uruchamiać.
- **Flagi testowe** (zrzuty ekranu, sztuczne kliknięcia, przeciwnicy przy graczu) są opisane na górze
  `scripts/debug_harness.gd`.
- **Test dymny:** `tools/smoke.sh [ścieżka do Godota]` uruchamia grę bez okna z walką każdą bronią
  i każdym czarem, przechodzi przez menu i wybór klasy, i kończy się błędem, jeśli jakiś skrypt się nie wczyta albo rzuci błąd. Ten sam test działa
  w GitHub Actions (`.github/workflows/smoke.yml`) przy każdym PR.

## Model protagonisty w Blenderze

Protagonista ma prawdziwy model ze szkieletem (`art/protagonist/protagonist.glb`), zbudowany
z postaci proceduralnej, żeby dało się go edytować i animować w Blenderze (cutsceny). W rozgrywce
i w menu wyboru klasy zastępuje bryły z `scripts/figure.gd`.

![Bryły proceduralne (po lewej) i postać z gry z modelem z Blendera](docs/podglad-protagonisty-glb.png)

- **W grze** kośćmi steruje dotychczasowy kod: chód, pozy walki i papieros obracają zawiasy
  `Node3D`, a `scripts/figure_model.gd` przelicza je na pozy kości. Broń i papieros wiszą na
  zawiasach dłoni jak dotąd, a kolor parasola zmienia `Figure.set_umbrella_color`. Lewa dłoń sama
  zaciska się na broni z rękojeścią i przymyka, gdy trzyma papierosa.
- **Cutsceny:** `model.driven = false` (węzeł `Model` postaci) wyłącza sterowanie z zawiasów
  i oddaje szkielet `AnimationPlayerowi` z modelu.
- Bez zaimportowanego modelu postać wraca do samych brył; `Figure.build(…, false)` wymusza je
  zawsze (z tego korzysta eksport do Blendera).

Potok ma trzy kroki (sprawdzony z Godotem 4.3 i Blenderem 5.3):

```sh
# 1. postać z figure.gd (wariant noir, z parasolem) -> surowy .glb z bryłami na zawiasach
godot --headless --path . --script tools/export_protagonist.gd
# 2. surowy .glb -> spójna siatka ze szkieletem: plik .blend i gotowy .glb
Blender --background --python tools/blender/build_protagonist.py -- --force
# 3. import do Godota i zrzut porównawczy w silniku (ten krok otwiera okno)
godot --headless --path . --import
godot --path . --script tools/preview_protagonist.gd
```

- `art/protagonist/source/protagonist_raw.glb` to surowy eksport, a `protagonist.blend` plik roboczy
  (w kolekcji `Reference` leżą w nim wyłączone bryły z eksportu, do porównania). Katalog `source`
  ma `.gdignore`, więc Godot go nie importuje.
- Skrypt Blendera bierze z eksportu położenia zawiasów i parasol, a ciało modeluje od nowa: płaszcz
  z wszytymi rękawami, kołnierzem i klapami, spodnie, buty, głowa z twarzą, fedora i dłonie z palcami.
  Opcja `--renders KATALOG` zapisuje podglądy PNG (obrót postaci i zbliżenia).
- **Ręczne poprawki w Blenderze:** po nich źródłem prawdy jest `protagonist.blend`. Eksportuj go przez
  `build_protagonist.py -- --export-only`; `--force` buduje model od zera i kasuje poprawki.
- **Szkielet** (33 kości) odpowiada zawiasom z `figure.gd`: `Body`, `Pelvis`, `Chest`,
  `Arm.L/R` (bark), `Forearm.L/R` (zawias `Elbow`), `Hand.L/R`, `Leg.L/R`, `Shin.L/R`, `Foot.L/R`,
  poły `FlapF.L/R` i `FlapB.L/R` oraz `Umbrella`. Kości rąk, nóg i miednicy zaczynają się dokładnie
  w zawiasach, a ich lokalna oś X to oś X postaci, więc zgięcie łokcia czy kolana z kodu gry jest
  tym samym obrotem kości wokół X. `Body`, `Chest`, `Foot`, poły i `Umbrella` zaczynają się w innym
  miejscu niż zawias, więc ich obrót trzeba liczyć wokół punktu zawiasu (`hinge_pivots` i `apply_pose`
  w skrypcie pokazują jak). Dodatkowe kości pod animację ręczną: `Head`, palce (`Fingers`,
  `Fingers2`, `Thumb`), drugi segment każdej poły (`FlapF2…`) i `Weapon.L` (uchwyt broni w lewej
  dłoni, bez wag).
- Kolor parasola to materiał `umbrella_canopy` siatki `UmbrellaMesh`. Animacja `idle_umbrella`
  to poza spoczynkowa z gry (ręka z parasolem, palce na rączce).

## Pomysły na kolejne kroki

- Animacje protagonisty z Blendera (`AnimationPlayer`) zamiast póz liczonych w kodzie
  oraz modele przechodniów i Cieni.
- Wnętrza: wejścia do budynków, przy których dach znika w całości.
- Kafelkowy edytor dzielnic zamiast losowej siatki.
- Interakcje: rozmowy z przechodniami, przedmioty, drzwi.
- Doczytywanie miasta kawałkami, jeśli świat ma być duży.
