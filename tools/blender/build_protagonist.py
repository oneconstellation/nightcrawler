"""Buduje dopracowany model protagonisty ze szkieletem z eksportu tools/export_protagonist.gd.

Z surowego .glb (sztywne bryły na zawiasach) bierze położenia zawiasów i parasol, a ciało
modeluje od nowa jako jedną siatkę z czystą topologią: płaszcz z wszytymi rękawami, kołnierzem
i klapami, spodnie, buty, głowa z twarzą, fedora i dłonie z palcami. Kości leżą dokładnie
w zawiasach z scripts/figure.gd, więc pozy liczone w kodzie gry przenoszą się 1:1.

Użycie (z katalogu projektu):
  Blender --background --python tools/blender/build_protagonist.py -- [opcje]
    --raw ŚCIEŻKA      surowy eksport (domyślnie art/protagonist/source/protagonist_raw.glb)
    --blend ŚCIEŻKA    plik roboczy Blendera (art/protagonist/source/protagonist.blend)
    --glb ŚCIEŻKA      model dla Godota (art/protagonist/protagonist.glb)
    --renders KATALOG  dodatkowo zapisuje podglądy PNG (obrót postaci w kilku pozach)
    --force            nadpisuje istniejący .blend (uwaga: kasuje ręczne poprawki)
    --export-only      niczego nie buduje: otwiera .blend i tylko eksportuje .glb

Po ręcznych poprawkach w Blenderze źródłem prawdy jest .blend; wtedy używaj --export-only.
Współrzędne w skrypcie są takie jak w Godocie (Y w górę, postać patrzy w -Z); V() zamienia
je na układ Blendera.
"""
import argparse
import math
import os
import sys
from math import cos, pi, radians, sin

import bmesh
import bpy
from mathutils import Matrix, Vector, kdtree

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
DEF_RAW = os.path.join(ROOT, "art/protagonist/source/protagonist_raw.glb")
DEF_BLEND = os.path.join(ROOT, "art/protagonist/source/protagonist.blend")
DEF_GLB = os.path.join(ROOT, "art/protagonist/protagonist.glb")

# stałe pozy z scripts/figure.gd (ręka z parasolem, spoczynkowe ugięcie łokcia)
UMB_UPPER = 0.25
UMB_ELBOW = 1.75
ELBOW_REST = 0.18

BONES = [
    "Root", "Body", "Pelvis", "Chest", "Head",
    "Arm.L", "Forearm.L", "Hand.L", "Fingers.L", "Fingers2.L", "Thumb.L", "Weapon.L",
    "Arm.R", "Forearm.R", "Hand.R", "Fingers.R", "Fingers2.R", "Thumb.R",
    "Leg.L", "Shin.L", "Foot.L", "Leg.R", "Shin.R", "Foot.R",
    "FlapF.R", "FlapF2.R", "FlapB.R", "FlapB2.R", "FlapB.L", "FlapB2.L", "FlapF.L", "FlapF2.L",
    "Umbrella",
]
BI = {name: i for i, name in enumerate(BONES)}

# materiały: kolor sRGB jak w figure.gd, szorstkość, metaliczność
MAT_DEFS = [
    ("coat", (0.1, 0.1, 0.13), 0.68, 0.0),
    ("coat_trim", (0.05, 0.05, 0.065), 0.5, 0.0),
    ("coat_lapel", (0.163, 0.163, 0.191), 0.62, 0.0),
    ("trousers", (0.05, 0.05, 0.06), 0.6, 0.0),
    ("shoe", (0.02, 0.02, 0.025), 0.25, 0.2),
    ("skin", (0.75, 0.58, 0.47), 0.6, 0.0),
    ("face_shadow", (0.015, 0.015, 0.02), 0.9, 0.0),
    ("eyes", (0.9, 0.95, 1.0), 0.5, 0.0),
    ("felt", (0.035, 0.035, 0.045), 0.76, 0.0),
    ("hat_band", (0.12, 0.03, 0.03), 0.6, 0.0),
    ("metal", (0.3, 0.3, 0.34), 0.35, 0.6),
]
MI = {d[0]: i for i, d in enumerate(MAT_DEFS)}
MATS = []
MAIN = None  # kolekcja z gotowym modelem
J = {}       # położenia zawiasów z surowego eksportu (układ Godota)


# ------------------------------------------------------------------ matematyka

def V(x, y, z):
    """Punkt z układu Godota (Y w górę, przód -Z) w układzie Blendera (Z w górę, przód +Y)."""
    return Vector((x, -z, y))


def G(v):
    """Punkt z układu Blendera w układzie Godota."""
    return Vector((v.x, v.z, -v.y))


CONV = Matrix(((1, 0, 0), (0, 0, -1), (0, 1, 0)))


def clamp01(t):
    return max(0.0, min(1.0, t))


def smooth(t):
    t = clamp01(t)
    return t * t * (3.0 - 2.0 * t)


def lerp(a, b, t):
    return a + (b - a) * t


def se(v, n):
    """Składowa superelipsy: n = 2 to elipsa, więcej to zaokrąglony prostokąt."""
    return math.copysign(abs(v) ** (2.0 / n), v)


def ring_xz(u_deg, rx, rz, n=2.0):
    """Punkt przekroju: kąt 0 = przód (-Z), 90 = prawo (+X), jak w Figure._panel."""
    a = radians(u_deg)
    return rx * se(sin(a), n), -rz * se(cos(a), n)


def interp(keys, y):
    """Gładka interpolacja (Catmull-Rom) krotek [(y, a, b, ...)] posortowanych po y."""
    if y <= keys[0][0]:
        return keys[0][1:]
    if y >= keys[-1][0]:
        return keys[-1][1:]
    i = 0
    while not keys[i][0] <= y <= keys[i + 1][0]:
        i += 1
    k0, k1, k2, k3 = keys[max(i - 1, 0)], keys[i], keys[i + 1], keys[min(i + 2, len(keys) - 1)]
    span = k2[0] - k1[0]
    t = (y - k1[0]) / span
    out = []
    for c in range(1, len(k1)):
        m1 = (k2[c] - k0[c]) / (k2[0] - k0[0]) * span
        m2 = (k3[c] - k1[c]) / (k3[0] - k1[0]) * span
        out.append((2 * t**3 - 3 * t**2 + 1) * k1[c] + (t**3 - 2 * t**2 + t) * m1
                   + (-2 * t**3 + 3 * t**2) * k2[c] + (t**3 - t**2) * m2)
    return tuple(out)


def linear(keys, y):
    if y <= keys[0][0]:
        return keys[0][1]
    for a, b in zip(keys, keys[1:]):
        if y <= b[0]:
            return lerp(a[1], b[1], (y - a[0]) / (b[0] - a[0]))
    return keys[-1][1]


def srgb_to_linear(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def godot_basis(rx=0.0, ry=0.0, rz=0.0):
    """Obrót zawiasu z Godota (kolejność Eulera YXZ) jako macierz 4x4 w układzie Blendera."""
    q = Matrix.Rotation(ry, 3, 'Y') @ Matrix.Rotation(rx, 3, 'X') @ Matrix.Rotation(rz, 3, 'Z')
    return (CONV @ q @ CONV.transposed()).to_4x4()


# ------------------------------------------------------------------ część siatki

class Part:
    """Fragment modelu budowany w bmesh; wagi kości zapisuje od razu przy wierzchołkach."""

    def __init__(self, name):
        self.me = bpy.data.meshes.new(name)
        self.ob = bpy.data.objects.new(name, self.me)
        MAIN.objects.link(self.ob)
        for b in BONES:
            self.ob.vertex_groups.new(name=b)
        for m in MATS:
            self.me.materials.append(m)
        self.bm = bmesh.new()
        self.bm.from_mesh(self.me)
        self.dl = self.bm.verts.layers.deform.verify()
        self.src = []  # (położenie, wagi) do przeniesienia wag po operacji boolowskiej

    def v(self, co, w):
        vert = self.bm.verts.new(co)
        w = {b: x for b, x in w.items() if x > 1e-3}
        total = sum(w.values())
        w = {b: x / total for b, x in w.items()}
        for b, x in w.items():
            vert[self.dl][BI[b]] = x
        self.src.append((Vector(co), w))
        return vert

    def face(self, verts, mat):
        vs = []
        for vert in verts:
            if vert is None:
                return None
            if vert not in vs:
                vs.append(vert)
        if len(vs) < 3:
            return None
        try:
            f = self.bm.faces.new(vs)
        except ValueError:
            return None
        f.material_index = MI[mat]
        return f

    def tube(self, rings, mat, cap0=False, cap1=False):
        """Łączy kolejne pierścienie (listy wierzchołków tej samej długości) czworokątami."""
        for a, b in zip(rings, rings[1:]):
            n = len(a)
            for t in range(n):
                self.face([a[t], a[(t + 1) % n], b[(t + 1) % n], b[t]], mat)
        if cap0:
            self.face(rings[0], mat)
        if cap1:
            self.face(rings[-1], mat)

    def box(self, center, size, w, mat, rot=None):
        m = Matrix.Translation(center) @ (rot or Matrix.Identity(4)) @ Matrix.Diagonal((*size, 1.0))
        geom = bmesh.ops.create_cube(self.bm, size=1.0, matrix=m)
        self._tag(geom["verts"], w, mat)

    def disc(self, center, radius, depth, w, mat, rot=None, segments=8):
        m = Matrix.Translation(center) @ (rot or Matrix.Identity(4))
        geom = bmesh.ops.create_cone(self.bm, cap_ends=True, segments=segments,
                                     radius1=radius, radius2=radius, depth=depth, matrix=m)
        self._tag(geom["verts"], w, mat)

    def _tag(self, verts, w, mat):
        faces = set()
        for vert in verts:
            for b, x in w.items():
                vert[self.dl][BI[b]] = x
            self.src.append((vert.co.copy(), w))
            faces.update(vert.link_faces)
        for f in faces:
            f.material_index = MI[mat]

    def done(self, radial=False, sharp=45.0):
        bm = self.bm
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        if radial:
            # otwarta powłoka wokół osi pionowej: przód ścian ma patrzeć na zewnątrz
            bm.normal_update()
            total = 0.0
            for f in bm.faces:
                c = f.calc_center_median()
                total += (f.normal.x * c.x + f.normal.y * c.y) * f.calc_area()
            if total < 0.0:
                bmesh.ops.reverse_faces(bm, faces=bm.faces[:])
        bm.normal_update()
        limit = radians(sharp)
        for f in bm.faces:
            f.smooth = True
        for e in bm.edges:
            if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > limit:
                e.smooth = False
        bm.to_mesh(self.me)
        bm.free()
        return self.ob


# ------------------------------------------------------------------ surowy eksport

def import_raw(path):
    """Wczytuje surowy eksport do kolekcji Reference; zwraca zawiasy i obiekty parasola."""
    bpy.ops.import_scene.gltf(filepath=path)
    objs = list(bpy.context.scene.objects)
    ref = bpy.data.collections.new("Reference")
    bpy.context.scene.collection.children.link(ref)
    for o in objs:
        for c in list(o.users_collection):
            c.objects.unlink(o)
        ref.objects.link(o)
    bpy.context.view_layer.update()
    by_name = {o.name: o for o in objs}

    def kid(o, prefix):
        for c in o.children:
            if c.type == 'EMPTY' and c.name.startswith(prefix):
                return c
        raise RuntimeError("Brak węzła %s pod %s: uruchom ponownie tools/export_protagonist.gd" % (prefix, o.name))

    def pos(o):
        return G(o.matrix_world.translation)

    body = by_name["Body"]
    pelvis, chest = kid(body, "Pelvis"), kid(body, "Chest")
    J["waist"] = pos(pelvis)
    for s in "LR":
        leg = kid(pelvis, "Leg" + s)
        shin = kid(kid(leg, "End"), "Shin")
        J["hip." + s], J["knee." + s] = pos(leg), pos(shin)
        J["foot." + s] = pos(kid(kid(shin, "End"), "Foot"))
        arm = kid(chest, "Arm" + s)
        elbow = kid(kid(arm, "End"), "Elbow")
        J["shoulder." + s], J["elbow." + s] = pos(arm), pos(elbow)
        J["wrist." + s] = pos(kid(elbow, "Hand"))
    J["fedora"] = pos(kid(chest, "Fedora"))
    J["canopy"] = pos(kid(body, "Umbrella"))
    umbrella = {n: by_name[n] for n in ("Canopy", "Ribs", "Stick", "Handle")}
    # przedrostek odróżnia bryły odniesienia od gotowego modelu
    for o in objs:
        o.name = "Ref_" + o.name
    return ref, umbrella


def make_materials():
    for name, rgb, rough, metal in MAT_DEFS:
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        bsdf = m.node_tree.nodes["Principled BSDF"]
        bsdf.inputs["Base Color"].default_value = (*[srgb_to_linear(c) for c in rgb], 1.0)
        bsdf.inputs["Roughness"].default_value = rough
        bsdf.inputs["Metallic"].default_value = metal
        if name in ("coat", "coat_trim", "coat_lapel", "felt", "face_shadow"):
            bsdf.inputs["Specular IOR Level"].default_value = 0.12
        m.diffuse_color = (*rgb, 1.0)
        MATS.append(m)
    # płaszcz jest pojedynczą powłoką (poły, kołnierz, mankiety widać też od środka)
    for name in ("coat", "coat_lapel"):
        MATS[MI[name]].use_backface_culling = False
    eyes = MATS[MI["eyes"]].node_tree.nodes["Principled BSDF"]
    eyes.inputs["Emission Color"].default_value = (*[srgb_to_linear(c) for c in (0.85, 0.92, 1.0)], 1.0)
    eyes.inputs["Emission Strength"].default_value = 3.0
    for name in ("coat_trim", "trousers", "shoe", "skin", "face_shadow", "eyes", "felt", "hat_band", "metal"):
        MATS[MI[name]].use_backface_culling = True


# ------------------------------------------------------------------ płaszcz z rękawami

# przekrój płaszcza: (y, promień X, promień Z, przesunięcie Z); dół rozszerza się jak na plakacie,
# a klatka jest węższa niż w bryłach z figure.gd, bo rękawy wiszą teraz obok tułowia, nie w nim
COAT_KEYS = [
    (0.16, 0.311, 0.236, 0.0), (0.55, 0.243, 0.198, 0.0), (0.86, 0.205, 0.158, 0.0),
    (1.00, 0.186, 0.137, 0.0), (1.05, 0.185, 0.136, 0.0), (1.20, 0.180, 0.140, -0.006),
    (1.335, 0.172, 0.142, -0.006), (1.40, 0.174, 0.140, -0.006), (1.465, 0.188, 0.128, -0.002),
    (1.50, 0.172, 0.112, 0.004), (1.52, 0.105, 0.098, 0.008),
]
COAT_ROWS = [0.16, 0.25, 0.34, 0.43, 0.52, 0.61, 0.70, 0.78, 0.86, 0.93, 1.00, 1.05, 1.12, 1.20, 1.27,
             1.335, 1.40, 1.465, 1.50, 1.52]
NECK_Y = 1.52
COLLAR_H = 0.178
V_LOW = 1.27            # poniżej tej wysokości rzędy są poziome na całym obwodzie
V_BOTTOM = 1.33         # najniższy punkt dekoltu (krawędź poły)
NOTCH = 30.0            # kąt od przodu, przy którym dekolt przechodzi w kołnierz
COLS = 24               # kolumny co 15°; skrajne (0 i 24) to krawędzie pół
# zakładka pół z przodu w stopniach: na piersi lewa poła zachodzi na prawą, u dołu jest rozcięcie
OVERLAP_KEYS = [(0.16, -3.0), (0.9, -1.0), (1.0, 4.0), (1.12, 9.0), (1.52, 9.0)]
LAYER = {0: -0.004, 1: -0.002, 22: 0.002, 23: 0.004, 24: 0.006}
FLAP_CENTERS = [(50.0, "FlapF.R"), (133.0, "FlapB.R"), (227.0, "FlapB.L"), (310.0, "FlapF.L")]
# główka rękawa: wycinek torusa od pachy (kąt 0, pierścień poziomy) do wszycia w tułów
CAP_R = 0.074
CAP_GAP = 0.012
CAP_PHIS = [70.0, 46.0, 23.0, 0.0]


def coat_col_u(j, y):
    ov = linear(OVERLAP_KEYS, y)
    if j == 0:
        return -ov
    if j == COLS:
        return 360.0 + ov
    return 360.0 * j / COLS


def front_dist(u):
    return u if u <= 180.0 else 360.0 - u


def coat_top_y(d):
    if d >= NOTCH:
        return NECK_Y
    return NECK_Y - (NOTCH - d) * (NECK_Y - V_BOTTOM) / (NOTCH + 9.0)


def coat_pt(u, y, off=0.0):
    """Punkt na powierzchni płaszcza (kołnierz powyżej NECK_Y), odsunięty o `off` na zewnątrz."""
    if y > NECK_Y:
        f = (y - NECK_Y) / COLLAR_H
        rx, rz, cz, n = lerp(0.105, 0.161, f), lerp(0.098, 0.154, f), 0.008, 2.2
    else:
        rx, rz, cz = interp(COAT_KEYS, y)
        n = lerp(2.2, 2.6, smooth((y - 0.3) / 0.56))
    k = 1.0 + off / ((rx + rz) * 0.5)
    x, z = ring_xz(u, rx * k, rz * k, n)
    # Krótsze poły z rozchylonym przodem i dłuższym tyłem.
    flare = clamp01((0.86 - y) / 0.70)
    angle = radians(u)
    x += flare ** 2 * (0.014 * sin(7 * angle) + 0.012 * sin(4 * angle) - 0.019 * cos(angle) ** 8 * sin(angle * 4))
    y += flare * (0.146 + 0.034 * cos(angle) + 0.009 * sin(5 * angle))
    return V(x, y, cz + z)


def flap_blend(u):
    """Udział pół płaszcza na obwodzie; przez rozcięcie z przodu wagi się nie mieszają."""
    if u <= FLAP_CENTERS[0][0]:
        return {FLAP_CENTERS[0][1]: 1.0}
    if u >= FLAP_CENTERS[-1][0]:
        return {FLAP_CENTERS[-1][1]: 1.0}
    for (a0, n0), (a1, n1) in zip(FLAP_CENTERS, FLAP_CENTERS[1:]):
        if u <= a1:
            t = smooth((u - a0) / (a1 - a0))
            return {n0: 1.0 - t, n1: t}
    return {}


def coat_weights(y, u):
    """Wagi płaszcza: klatka, miednica w talii, a poniżej poły (dwa segmenty) wokół obwodu."""
    if y >= 1.0:
        c = smooth((y - 1.0) / 0.22)
        return {"Chest": c, "Pelvis": 1.0 - c}
    f = smooth((1.0 - y) / 0.12)
    low = smooth((0.70 - y) / 0.2)
    w = {"Pelvis": 1.0 - f}
    for name, share in flap_blend(u).items():
        w[name] = f * share * (1.0 - low)
        w[name.replace(".", "2.")] = f * share * low
    return w


def sleeve_pt(side, phi, y, r, theta):
    """Punkt rękawa: `phi` to kąt główki (None poniżej pachy), `theta` 0 = na zewnątrz, 90 = tył."""
    sx, sy = J["shoulder.R"].x, J["shoulder.R"].y
    big = CAP_R + CAP_GAP
    px, py = sx - big, sy - 0.07
    t = radians(theta)
    if phi is None:
        return V(side * (sx + r * cos(t)), y, (r + 0.003) * sin(t))
    p = radians(phi)
    d = big + r * cos(t)
    return V(side * (px + d * cos(p)), py + d * sin(p), (r + 0.003) * sin(t))


def build_coat():
    p = Part("Coat")
    rows = len(COAT_ROWS)
    i_low = COAT_ROWS.index(V_LOW)
    ia, im, ib = COAT_ROWS.index(1.335), COAT_ROWS.index(1.40), COAT_ROWS.index(1.465)
    jc = {1: COLS // 4, -1: 3 * COLS // 4}
    grid = [[None] * (COLS + 1) for _ in range(rows)]
    for i, row_y in enumerate(COAT_ROWS):
        for j in range(COLS + 1):
            if i == im and any(abs(j - c) <= 1 for c in jc.values()):
                continue  # środek wycięcia pod rękaw
            u = coat_col_u(j, row_y)
            d = front_dist(u)
            y = row_y
            if i > i_low and d < NOTCH:
                # dekolt: górne rzędy przednich kolumn ściskają się pod linię V
                y = V_LOW + (row_y - V_LOW) * (coat_top_y(d) - V_LOW) / (NECK_Y - V_LOW)
            off = LAYER.get(j, 0.0) * clamp01(linear(OVERLAP_KEYS, row_y) / 4.0)
            grid[i][j] = p.v(coat_pt(u, y, off), coat_weights(y, min(max(u, 0.0), 360.0)))
    for i in range(rows - 1):
        for j in range(COLS):
            if i in (ia, im) and any(c - 2 <= j <= c + 1 for c in jc.values()):
                continue
            p.face([grid[i][j], grid[i][j + 1], grid[i + 1][j + 1], grid[i + 1][j]], "coat")

    # postawiony kołnierz: wyrasta z linii szyi, z przodu opada do zera przy wcięciu klap
    prev = grid[-1]
    for step in (1, 2, 3):
        cur = [None] * (COLS + 1)
        for j in range(2, COLS - 1):
            u = coat_col_u(j, NECK_Y)
            h = COLLAR_H * clamp01((front_dist(u) - NOTCH) / 30.0)
            if h < 1e-6:
                cur[j] = grid[-1][j]
            else:
                cur[j] = p.v(coat_pt(u, NECK_Y + h * step / 3.0), {"Chest": 1.0})
        for j in range(2, COLS - 2):
            p.face([prev[j], prev[j + 1], cur[j + 1], cur[j]], "coat")
        prev = cur

    # Fałdy pod brodą zakrywają szyję i schodzą w szpic między klapami.
    folds = []
    for y, rx, rz, slope in ((1.49, .077, .105, 0), (1.55, .108, .148, .018),
                             (1.59, .119, .151, .022), (1.60, .105, .135, -.005),
                             (1.64, .123, .146, -.021), (1.679, .126, .135, -.015),
                             (1.681, .082, .084, -.015)):
        ring = []
        for j in range(24):
            u = j * 15
            x, z = ring_xz(u, rx, rz, 2.4)
            front = max(0, cos(radians(u)))
            h = y + slope * sin(radians(u)) - (1.68 - y) * .48 * front ** 4
            ring.append(p.v(V(x, h, z), {"Chest": 1.0}))
        folds.append(ring)
    p.tube(folds, "coat_trim")

    # rękawy: pierwszy pierścień to brzeg wycięcia w tułowiu, więc rękaw jest wszyty w płaszcz
    sy = J["shoulder.R"].y
    elbow_y, wrist_y = J["elbow.R"].y, J["wrist.R"].y
    cuff_y = wrist_y + 0.025
    arm_rows = [(sy - 0.15, 0.070), (sy - 0.22, 0.066), (elbow_y + 0.035, 0.063), (elbow_y, 0.062),
                (elbow_y - 0.035, 0.060), (elbow_y - 0.07, 0.058), (elbow_y - 0.13, 0.055),
                (cuff_y + 0.055, 0.053), (cuff_y + 0.04, 0.054), (cuff_y + 0.036, 0.059), (cuff_y, 0.059)]
    for side in (1, -1):
        arm, fore = ("Arm.R", "Forearm.R") if side > 0 else ("Arm.L", "Forearm.L")
        c = jc[side]
        order = [(ib, 0), (ib, 1), (ib, 2), (im, 2), (ia, 2), (ia, 1), (ia, 0), (ia, -1), (ia, -2),
                 (im, -2), (ib, -2), (ib, -1)]
        ring = [grid[i][c + f * side] for i, f in order]
        for t, vert in enumerate(ring):
            vert.co = sleeve_pt(side, CAP_PHIS[0], 0.0, CAP_R, 30.0 * t)
        seam = set(ring)
        rings = [ring]
        for phi in CAP_PHIS[1:]:
            a = 1.0 - phi / CAP_PHIS[0]
            rings.append([p.v(sleeve_pt(side, phi, 0.0, CAP_R, 30.0 * t), {"Chest": 1.0 - a, arm: a})
                          for t in range(12)])
        for y, r in arm_rows:
            f = smooth((elbow_y + 0.05 - y) / 0.1)
            rings.append([p.v(sleeve_pt(side, None, y, r, 30.0 * t), {arm: 1.0 - f, fore: f}) for t in range(12)])
        # mankiet zawinięty do środka, żeby rękaw nie kończył się ostrą krawędzią
        for y, r in ((cuff_y, 0.048), (cuff_y + 0.03, 0.044)):
            rings.append([p.v(sleeve_pt(side, None, y, r, 30.0 * t), {fore: 1.0}) for t in range(12)])
        p.tube(rings, "coat")
        # tułów wokół wszycia: wygładzenie po przesunięciu brzegu wycięcia na owal rękawa
        near = {e.other_vert(vert) for vert in ring for e in vert.link_edges} - seam - set(rings[1])
        for _ in range(3):
            bmesh.ops.smooth_vert(p.bm, verts=list(near), factor=0.5, use_axis_x=True, use_axis_y=True, use_axis_z=True)
    return p.done(radial=True)


def build_trim():
    """Pasek z klamrą, guziki i klapy: osobne wyspy leżące na płaszczu."""
    p = Part("Trim")
    rings = []
    for y, off in ((0.997, 0.001), (1.0, 0.009), (1.05, 0.009), (1.053, 0.001)):
        rings.append([p.v(coat_pt(360.0 * j / COLS, y, off), coat_weights(y, 0.0)) for j in range(COLS)])
    p.tube(rings, "coat_trim")
    w = coat_weights(1.025, 0.0)
    front = G(coat_pt(0.0, 1.025, 0.016))
    p.box(V(0.0, 1.025, front.z), (0.058, 0.012, 0.044), w, "metal")
    for side in (1, -1):
        for y in (1.1, 1.18):
            c = coat_pt(12.5 * side, y, 0.011)
            p.disc(c, 0.013, 0.008, coat_weights(y, 0.0), "metal", Matrix.Rotation(pi / 2.0, 4, 'X'))
    p.done(sharp=35.0)

    # klapy w szpic wzdłuż dekoltu, od wcięcia przy kołnierzu do skrzyżowania pół
    lap = Part("Lapels")
    shape = [(0.0, 9.0, 0.0), (0.16, 17.0, 0.03), (0.4, 13.0, 0.0), (0.62, 9.0, 0.0), (0.82, 5.0, 0.0), (1.0, 0.5, 0.0)]
    for side in (1, -1):
        top = LAYER[COLS] if side < 0 else LAYER[0]
        inner, outer = [], []
        for t, width, peak in shape:
            d = lerp(NOTCH, -6.0, t)
            y = coat_top_y(d)
            u_in = d if side > 0 else 360.0 - d
            u_out = (d + width) if side > 0 else 360.0 - (d + width)
            inner.append(lap.v(coat_pt(u_in, y - 0.004, top + 0.003), {"Chest": 1.0}))
            outer.append(lap.v(coat_pt(u_out, y - 0.01 - width * 0.0018 + peak, top + 0.008), {"Chest": 1.0}))
        for k in range(len(shape) - 1):
            lap.face([inner[k], inner[k + 1], outer[k + 1], outer[k]], "coat_lapel")
    lap.done(radial=True)
    return [p.ob, lap.ob]


# ------------------------------------------------------------------ spodnie i buty

def build_trousers():
    """Biodra rozchodzące się w dwie nogawki (wspólna pętla w kroku), kolana z dodatkowymi pętlami."""
    p = Part("Trousers")
    hip, knee_y = J["hip.R"], J["knee.R"].y
    hip_rings = []
    for y, rx, rz in ((1.04, 0.150, 0.105), (0.95, 0.165, 0.118), (hip.y - 0.02, 0.166, 0.118)):
        ring = []
        for k in range(16):
            x, z = ring_xz(22.5 * k, rx, rz, 2.4)
            ring.append(p.v(V(x, y, z), {"Pelvis": 1.0}))
        hip_rings.append(ring)
    p.tube(hip_rings, "trousers", cap0=True)
    base = hip_rings[-1]
    crotch = [p.v(V(0.0, y, z), {"Pelvis": 1.0}) for y, z in ((hip.y - 0.05, -0.07), (hip.y - 0.075, 0.0), (hip.y - 0.05, 0.07))]
    leg_rows = [(hip.y - 0.10, 0.082, 0.090, 0.0), (hip.y - 0.24, 0.076, 0.082, 0.0), (knee_y + 0.07, 0.066, 0.070, 0.0),
                (knee_y + 0.035, 0.063, 0.068, 0.0), (knee_y, 0.062, 0.067, 0.0), (knee_y - 0.035, 0.060, 0.066, 0.006),
                (knee_y - 0.07, 0.058, 0.066, 0.010), (0.25, 0.054, 0.060, 0.008), (0.13, 0.051, 0.055, 0.004),
                (0.06, 0.053, 0.058, 0.0)]
    for side in (1, -1):
        leg, shin = ("Leg.R", "Shin.R") if side > 0 else ("Leg.L", "Shin.L")

        def pick(k):
            return base[k % 16] if side > 0 else base[(16 - k) % 16]

        # pętla nogawki: połowa obwodu bioder i łuk w kroku; indeks m to kąt 30°*m wokół nogi
        loop = [pick(m + 1) for m in range(8)] + [crotch[2], crotch[1], crotch[0]] + [pick(0)]
        rings = [loop]
        for y, rx, rz, cz in leg_rows + [(0.06, 0.045, 0.050, 0.0), (0.09, 0.042, 0.046, 0.0)]:
            hip_f = smooth((hip.y + 0.04 - y) / 0.14)
            knee_f = smooth((knee_y + 0.05 - y) / 0.1)
            w = {"Pelvis": 1.0 - hip_f, leg: hip_f * (1.0 - knee_f), shin: hip_f * knee_f}
            ring = []
            for m in range(12):
                x, z = ring_xz(30.0 * m, rx, rz)
                ring.append(p.v(V(side * (hip.x + x), y, cz + z), w))
            rings.append(ring)
        p.tube(rings, "trousers")
    return p.done()


def build_shoes():
    """But toczony wzdłuż stopy: płaska podeszwa, cholewka chowa się w nogawce."""
    p = Part("Shoes")
    sections = [(0.088, 0.020, 0.012, 0.050), (0.074, 0.038, 0.0, 0.088), (0.03, 0.043, 0.0, 0.108),
                (-0.02, 0.046, 0.0, 0.096), (-0.08, 0.050, 0.0, 0.072), (-0.14, 0.050, 0.0, 0.054),
                (-0.19, 0.043, 0.0, 0.042), (-0.218, 0.026, 0.004, 0.028)]
    for side in (1, -1):
        foot = "Foot.R" if side > 0 else "Foot.L"
        x0 = J["foot.R"].x * side
        rings = []
        for z, half_w, bottom, top in sections:
            mid, half_h = (top + bottom) * 0.5, (top - bottom) * 0.5
            ring = []
            for k in range(10):
                a = radians(36.0 * k)
                ring.append(p.v(V(x0 + half_w * se(sin(a), 3.0), mid + half_h * se(cos(a), 3.0), z), {foot: 1.0}))
            rings.append(ring)
        p.tube(rings, "shoe", cap0=True, cap1=True)
    return p.done()


# ------------------------------------------------------------------ głowa i kapelusz

HEAD_KEYS = [
    (1.47, 0.050, 0.055, 0.012), (1.52, 0.052, 0.058, 0.012), (1.565, 0.053, 0.060, 0.008),
    (1.59, 0.060, 0.074, -0.008), (1.615, 0.069, 0.083, -0.007), (1.645, 0.077, 0.090, -0.005),
    (1.69, 0.084, 0.096, -0.002), (1.742, 0.089, 0.100, 0.0), (1.79, 0.088, 0.099, 0.004),
    (1.835, 0.078, 0.088, 0.006), (1.865, 0.055, 0.062, 0.006), (1.882, 0.022, 0.026, 0.006),
]
HEAD_ROWS = [1.47, 1.52, 1.565, 1.59, 1.615, 1.645, 1.675, 1.69, 1.715, 1.742, 1.765, 1.79, 1.82, 1.85, 1.87, 1.882]
HEAD_COLS = 20


def face_relief(x, y, front):
    """Rzeźba twarzy: o ile wysunąć punkt do przodu (nos, łuki brwiowe, oczodoły, broda)."""
    if front <= 0.0:
        return 0.0
    if y >= 1.69:
        nose_h = clamp01((1.752 - y) / 0.062)
    else:
        nose_h = clamp01((y - 1.672) / 0.018)
    out = 0.03 * nose_h * math.exp(-(x / 0.015) ** 2)
    out += 0.007 * math.exp(-((y - 1.768) / 0.012) ** 2) * smooth((0.075 - abs(x)) / 0.03)
    out -= 0.009 * math.exp(-((abs(x) - 0.036) / 0.017) ** 2 - ((y - 1.742) / 0.011) ** 2)
    out += 0.007 * math.exp(-(x / 0.028) ** 2 - ((y - 1.6) / 0.016) ** 2)
    return out * front


def build_head():
    p = Part("Head")
    rings = []
    for y in HEAD_ROWS:
        rx, rz, cz = interp(HEAD_KEYS, y)
        w_head = smooth((y - 1.5) / 0.1)
        ring = []
        for j in range(HEAD_COLS):
            t = j / HEAD_COLS
            # kolumny gęstsze z przodu, żeby starczyło wierzchołków na nos i oczodoły
            u = 360.0 * t - 20.0 * sin(2.0 * pi * t)
            x, z = ring_xz(u, rx, rz, 2.2)
            z += cz
            z -= face_relief(x, y, smooth(cos(radians(u)) * 2.0))
            # uszy: niewielkie zgrubienia po bokach
            x += math.copysign(0.012, x) * math.exp(-((y - 1.725) / 0.024) ** 2 - ((z - 0.012) / 0.016) ** 2) \
                * smooth((abs(x) - 0.05) / 0.03)
            ring.append(p.v(V(x, y, z), {"Head": w_head, "Chest": 1.0 - w_head}))
        rings.append(ring)
    p.tube(rings, "face_shadow", cap0=True, cap1=True)

    # oczy: świecące migdały osadzone w oczodołach, zewnętrzne kąciki uniesione
    for side in (1, -1):
        rot = Matrix.Rotation(-0.3 * side, 3, 'Y') @ Matrix.Rotation(0.27 * side, 3, 'Z')
        center = Vector((0.041 * side, 1.739, -0.095))

        def eye(x, y, z):
            return p.v(V(*(center + rot @ Vector((x, y, z)))), {"Head": 1.0})

        rim = []
        for k in range(8):
            a = radians(45.0 * k)
            rim.append(eye(0.028 * cos(a), (0.007 if sin(a) > 0 else 0.012) * sin(a), 0.0))
        front, back = eye(0.0, 0.0005, -0.005), eye(0.0, 0.0, 0.008)
        for k in range(8):
            p.face([rim[k], rim[(k + 1) % 8], front], "eyes")
            p.face([rim[(k + 1) % 8], rim[k], back], "eyes")
    return p.done()


def build_fedora():
    """Fedora toczona w całości: główka ściśnięta z przodu, wgniecenie, wstążka, rondo opuszczone na czoło."""
    p = Part("Fedora")
    n = 24
    # (promień X, promień Z, wysokość, ścisk z przodu, materiał ścian do następnego rzędu)
    rows = [(0.028, 0.050, 0.104, 0.35, "felt"), (0.054, 0.080, 0.120, 0.35, "felt"),
            (0.073, 0.096, 0.117, 0.32, "felt"), (0.084, 0.106, 0.098, 0.22, "felt"),
            (0.093, 0.112, 0.066, 0.1, "felt"), (0.100, 0.116, 0.040, 0.0, "hat_band"),
            (0.104, 0.119, 0.005, 0.0, "felt"), (0.111, 0.126, -0.002, 0.0, "felt"),
            (0.172, 0.190, None, 0.0, "felt"), (0.217, 0.234, None, 0.0, "felt"),
            (0.217, 0.234, None, 0.0, "felt"), (0.172, 0.190, None, 0.0, "felt"),
            (0.100, 0.113, -0.012, 0.0, "felt")]
    tilt = Matrix.Rotation(-0.1, 3, 'X')
    origin = J["fedora"]

    def place(x, y, z):
        return p.v(V(*(origin + tilt @ Vector((x, y, z)))), {"Head": 1.0})

    rings = []
    for i, (rx, rz, y, pinch, _mat) in enumerate(rows):
        ring = []
        for j in range(n):
            a = radians(360.0 * j / n)
            front = max(cos(a), 0.0)
            back = max(-cos(a), 0.0)
            x, z = ring_xz(360.0 * j / n, rx * (1.0 - pinch * front ** 1.5), rz, 2.3 if i < 8 else 2.0)
            if y is None:
                # rondo: z przodu opada, z tyłu i po bokach lekko się podnosi
                edge = -0.014 * front ** 2 + 0.006 * back ** 2 + 0.012 * sin(a) ** 2
                share = 1.0 if i in (9, 10) else 0.45
                h = edge * share - (0.0 if i < 10 else 0.007) - (0.004 if i == 8 else 0.0) - (0.006 if i == 11 else 0.0)
            else:
                h = y - (0.012 * front - 0.006 * back) * (1.0 if i < 3 else 0.0)
            ring.append(place(x, h * 1.12 - 0.009, z))
        rings.append(ring)
    for a, b, row in zip(rings, rings[1:], rows):
        for t in range(n):
            p.face([a[t], a[(t + 1) % n], b[(t + 1) % n], b[t]], row[4])
    dent = place(0.0, 0.100, 0.004)
    for t in range(n):
        p.face([rings[0][t], rings[0][(t + 1) % n], dent], "felt")
    p.face(rings[-1], "felt")
    return p.done(sharp=50.0)


# ------------------------------------------------------------------ dłonie

FINGERS = [(-0.029, 0.066, 0.0095), (-0.0095, 0.074, 0.0098), (0.0095, 0.068, 0.0093), (0.028, 0.052, 0.0082)]
FINGER_CURL = (0.12, 0.30, 0.25)   # spoczynkowe ugięcie stawów w stronę wnętrza dłoni
KNUCKLE_Y = -0.064


def finger_dir(side, angle):
    return Vector((-side * sin(angle), -cos(angle), 0.0))


def build_hand(side):
    """Dłoń zwrócona do uda: śródręcze, cztery palce i kciuk zlane w jedną bryłę."""
    s = "R" if side > 0 else "L"
    hand, fing, fing2, thumb = "Hand." + s, "Fingers." + s, "Fingers2." + s, "Thumb." + s
    wrist = J["wrist." + s]
    parts = []

    def at(local):
        return V(*(wrist + local))

    def tube_along(part, centers, radii, weights, squash=1.0):
        """Rura przez środki pierścieni; przekrój stoi prostopadle do dwusiecznej sąsiednich odcinków."""
        rings = []
        for k, c in enumerate(centers):
            a = centers[max(k - 1, 0)]
            b = centers[min(k + 1, len(centers) - 1)]
            axis = (b - a).normalized()
            side_axis = Vector((0.0, 0.0, 1.0))
            side_axis = (side_axis - axis * side_axis.dot(axis)).normalized()
            up_axis = axis.cross(side_axis)
            rings.append([part.v(at(c + radii[k] * (cos(radians(60.0 * t)) * up_axis
                                                    + sin(radians(60.0 * t)) * side_axis * squash)), weights[k])
                          for t in range(6)])
        part.tube(rings, "skin", cap0=True, cap1=True)

    palm = Part("Hand." + s)
    rings = []
    for y, rx, rz, cz in ((0.05, 0.019, 0.025, 0.0), (0.015, 0.019, 0.027, 0.0), (-0.015, 0.020, 0.036, -0.002),
                          (-0.045, 0.019, 0.041, 0.0), (-0.066, 0.016, 0.040, 0.002), (-0.076, 0.011, 0.035, 0.002)):
        ring = []
        for k in range(10):
            x, z = ring_xz(36.0 * k, rx, rz, 2.6)
            ring.append(palm.v(at(Vector((x, y, cz + z))), {hand: 1.0}))
        rings.append(ring)
    palm.tube(rings, "skin", cap0=True, cap1=True)
    parts.append(palm)

    for i, (z, length, r) in enumerate(FINGERS):
        f = Part("Finger%d.%s" % (i, s))
        base = Vector((0.0, KNUCKLE_Y, z))
        a1, a2, a3 = FINGER_CURL
        c2 = base + finger_dir(side, a1) * length * 0.45
        c3 = c2 + finger_dir(side, a1 + a2) * length * 0.30
        c4 = c3 + finger_dir(side, a1 + a2 + a3) * length * 0.21
        c5 = c4 + finger_dir(side, a1 + a2 + a3) * length * 0.04
        tube_along(f, [base + Vector((0.0, 0.014, 0.0)), base, c2, c3, c4, c5],
                   [r, r, r * 0.97, r * 0.9, r * 0.78, r * 0.45],
                   [{hand: 1.0}, {hand: 0.5, fing: 0.5}, {fing: 0.5, fing2: 0.5}, {fing2: 1.0}, {fing2: 1.0}, {fing2: 1.0}],
                   squash=0.95)
        parts.append(f)

    t = Part("Thumb." + s)
    tb = Vector((-side * 0.006, -0.008, -0.03))
    td = Vector((-side * 0.35, -0.7, -0.62)).normalized()
    tube_along(t, [tb - td * 0.014, tb + td * 0.012, tb + td * 0.036, tb + td * 0.056, tb + td * 0.064],
               [0.0135, 0.0125, 0.011, 0.0095, 0.005],
               [{hand: 1.0}, {hand: 0.5, thumb: 0.5}, {thumb: 1.0}, {thumb: 1.0}, {thumb: 1.0}])
    parts.append(t)

    src = [item for part in parts for item in part.src]
    objs = [part.done() for part in parts]
    return union(objs, src)


def union(objs, src):
    """Zlewa zamknięte bryły w jedną (operacja boolowska) i przenosi wagi z najbliższych wierzchołków."""
    base = objs[0]
    tmp = bpy.data.collections.new("_union")
    bpy.context.scene.collection.children.link(tmp)
    for o in objs[1:]:
        MAIN.objects.unlink(o)
        tmp.objects.link(o)
    mod = base.modifiers.new("union", 'BOOLEAN')
    mod.operation = 'UNION'
    mod.operand_type = 'COLLECTION'
    mod.collection = tmp
    mod.solver = 'EXACT'
    bpy.context.view_layer.update()
    with bpy.context.temp_override(object=base, active_object=base, selected_objects=[base]):
        bpy.ops.object.modifier_apply(modifier=mod.name)
    for o in objs[1:]:
        bpy.data.objects.remove(o, do_unlink=True)
    bpy.data.collections.remove(tmp)

    bm = bmesh.new()
    bm.from_mesh(base.data)
    watertight = all(e.is_manifold for e in bm.edges)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=0.0004)
    bm.normal_update()
    for f in bm.faces:
        f.smooth = True
    for e in bm.edges:
        e.smooth = True
    bm.to_mesh(base.data)
    bm.free()
    if not watertight:
        print("UWAGA: %s nie jest szczelną bryłą po zlaniu" % base.name)

    tree = kdtree.KDTree(len(src))
    for i, (co, _w) in enumerate(src):
        tree.insert(co, i)
    tree.balance()
    for g in base.vertex_groups:
        g.remove(range(len(base.data.vertices)))
    for vert in base.data.vertices:
        # wagi z uśrednienia kilku najbliższych wierzchołków brył sprzed zlania
        acc = {}
        for _co, i, dist in tree.find_n(vert.co, 3):
            k = 1.0 / (dist + 0.002)
            for b, x in src[i][1].items():
                acc[b] = acc.get(b, 0.0) + x * k
        total = sum(acc.values())
        for b, x in acc.items():
            base.vertex_groups[b].add([vert.index], x / total, 'REPLACE')
    return base


# ------------------------------------------------------------------ parasol i złożenie

def umbrella_grip():
    """Dłoń z parasolem w pozie spoczynkowej gry: (nadgarstek, kierunek przedramienia)."""
    def d(angle):
        return Vector((0.0, -cos(angle), -sin(angle)))
    sh = J["shoulder.R"]
    upper = (J["elbow.R"] - sh).length
    fore = (J["wrist.R"] - J["elbow.R"]).length
    return sh + d(UMB_UPPER) * upper + d(UMB_UPPER + UMB_ELBOW) * fore, d(UMB_UPPER + UMB_ELBOW)


def build_umbrella(raw_objs):
    """Parasol z surowego eksportu jako jeden obiekt; rączka przesunięta do środka zaciśniętej dłoni."""
    copies = []
    for o in raw_objs.values():
        c = o.copy()
        c.data = o.data.copy()
        c.parent = None
        # przekształcenie węzła wpisane w siatkę, żeby po złączeniu obiekt stał w zerze
        c.data.transform(o.matrix_world)
        c.matrix_world = Matrix.Identity(4)
        MAIN.objects.link(c)
        copies.append(c)
    names = {"Canopy": ["umbrella_canopy"], "Ribs": ["umbrella_ribs", "umbrella_tips"],
             "Stick": ["umbrella_stick"], "Handle": ["umbrella_handle"]}
    for key, c in zip(raw_objs, copies):
        for slot, name in zip(c.material_slots, names[key]):
            slot.material = slot.material.copy()
            slot.material.name = name
    base = copies[0]
    bpy.context.view_layer.update()
    with bpy.context.temp_override(object=base, active_object=base, selected_objects=copies,
                                   selected_editable_objects=copies):
        bpy.ops.object.join()
    base.name = base.data.name = "UmbrellaMesh"
    # eksport z Godota ma osobne wierzchołki na każdy trójkąt: spawanie daje edytowalną siatkę,
    # a czasza i żebra zostają cieniowane płasko (kliny), kij i rączka gładko
    me = base.data
    if "custom_normal" in me.attributes:
        me.attributes.remove(me.attributes["custom_normal"])
    round_mats = {i for i, m in enumerate(me.materials) if m.name in ("umbrella_stick", "umbrella_handle")}
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=0.0001)
    bm.normal_update()
    for f in bm.faces:
        f.smooth = f.material_index in round_mats
    for e in bm.edges:
        e.smooth = len(e.link_faces) == 2 and e.calc_face_angle(0.0) < radians(50.0)
    bm.to_mesh(me)
    bm.free()
    # w grze kij przechodzi przez nadgarstek; tu trafia w kanał między palcami a śródręczem
    _wrist, fore_dir = umbrella_grip()
    shift = Vector((-0.041, 0.0, 0.0)) + fore_dir * 0.045
    base.data.transform(Matrix.Translation(V(*shift)))
    group = base.vertex_groups.new(name="Umbrella")
    group.add(range(len(base.data.vertices)), 1.0, 'REPLACE')
    return base, shift


def join(objs, name):
    base = objs[0]
    bpy.context.view_layer.update()
    with bpy.context.temp_override(object=base, active_object=base, selected_objects=objs,
                                   selected_editable_objects=objs):
        bpy.ops.object.join()
        bpy.ops.object.material_slot_remove_unused()
    base.name = base.data.name = name
    return base


# ------------------------------------------------------------------ szkielet

def build_armature(umbrella_shift):
    arm_data = bpy.data.armatures.new("Armature")
    arm = bpy.data.objects.new("Armature", arm_data)
    MAIN.objects.link(arm)
    arm.show_in_front = True
    arm_data.display_type = 'OCTAHEDRAL'
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode='EDIT')
    right = Vector((1.0, 0.0, 0.0))

    def bone(name, head, tail, parent=None, connect=False, z_axis=None, deform=True):
        b = arm_data.edit_bones.new(name)
        b.head, b.tail = V(*head), V(*tail)
        if parent:
            b.parent = arm_data.edit_bones[parent]
            b.use_connect = connect
        # oś X kości = oś X postaci, więc zgięcie łokcia czy kolana to obrót wokół lokalnego X
        b.align_roll(z_axis if z_axis is not None else right.cross(b.tail - b.head))
        b.use_deform = deform
        return b

    waist = J["waist"]
    bone("Root", (0, 0, 0), (0, 0, -0.3), deform=False)
    bone("Body", (0, waist.y - 0.1, 0), waist, "Root")
    bone("Pelvis", waist, (0, J["hip.R"].y, 0), "Body")
    bone("Chest", waist, (0, J["shoulder.R"].y, 0), "Body")
    bone("Head", (0, 1.56, 0.01), (0, 1.8, 0.01), "Chest")
    for s, side in (("L", -1), ("R", 1)):
        sh, el, wr = J["shoulder." + s], J["elbow." + s], J["wrist." + s]
        bone("Arm." + s, sh, el, "Chest")
        bone("Forearm." + s, el, wr, "Arm." + s, True)
        knuckle = wr + Vector((0.0, KNUCKLE_Y, 0.0))
        bone("Hand." + s, wr, knuckle, "Forearm." + s, True)
        # palce: dodatni obrót wokół lokalnego X zaciska dłoń
        palm_in = V(-side, 0, 0)
        mid = knuckle + finger_dir(side, FINGER_CURL[0]) * 0.03
        tip = mid + finger_dir(side, FINGER_CURL[0] + FINGER_CURL[1]) * 0.036
        bone("Fingers." + s, knuckle, mid, "Hand." + s, True, z_axis=palm_in)
        bone("Fingers2." + s, mid, tip, "Fingers." + s, True, z_axis=palm_in)
        tb = wr + Vector((-side * 0.006, -0.008, -0.03))
        td = Vector((-side * 0.35, -0.7, -0.62)).normalized()
        bone("Thumb." + s, tb + td * 0.008, tb + td * 0.06, "Hand." + s, z_axis=palm_in)
        hip, knee, foot = J["hip." + s], J["knee." + s], J["foot." + s]
        ankle = Vector((foot.x, 0.075, 0.0))
        bone("Leg." + s, hip, knee, "Pelvis")
        bone("Shin." + s, knee, ankle, "Leg." + s, True)
        bone("Foot." + s, ankle, (foot.x, 0.02, -0.18), "Shin." + s, True)
    # uchwyt broni w lewej dłoni: orientacja jak węzeł "Weapon" w figure.gd (osie postaci)
    wl = J["wrist.L"]
    bone("Weapon.L", wl, wl + Vector((0, 0.08, 0)), "Hand.L", z_axis=V(0, 0, 1), deform=False)
    for angle, name in FLAP_CENTERS:
        top, mid, hem = G(coat_pt(angle, 1.0)), G(coat_pt(angle, 0.6)), G(coat_pt(angle, COAT_ROWS[0]))
        bone(name, top, mid, "Pelvis")
        bone(name.replace(".", "2."), mid, hem, name, True)
    grip, _fore = umbrella_grip()
    bone("Umbrella", grip + umbrella_shift, J["canopy"] + umbrella_shift, "Body")
    bpy.ops.object.mode_set(mode='OBJECT')
    for pb in arm.pose.bones:
        pb.rotation_mode = 'QUATERNION'
    return arm


def hinge_pivots():
    """Punkty obrotu zawiasów z figure.gd dla kości o innym początku niż zawias."""
    waist = V(*J["waist"])
    pivots = {"Body": Vector((0, 0, 0)), "Chest": Vector((0, 0, 0)), "Umbrella": V(*J["canopy"])}
    for _angle, name in FLAP_CENTERS:
        pivots[name] = waist
    for s in "LR":
        pivots["Foot." + s] = V(*J["foot." + s])
    return pivots


def apply_pose(arm, hinges, curls=None, aims=None):
    """Ustawia pozę z obrotów zawiasów gry {kość: (rx, ry, rz)}, zgięć palców {kość: kąt}
    i kierunków {kość: wektor w układzie Godota, liczony dla niezgiętego rodzica}."""
    pivots = hinge_pivots()
    for pb in arm.pose.bones:
        pb.matrix_basis = Matrix.Identity(4)
    for name, rot in hinges.items():
        pb = arm.pose.bones[name]
        rest = pb.bone.matrix_local
        pivot = pivots.get(name, rest.translation)
        turn = Matrix.Translation(pivot) @ godot_basis(*rot) @ Matrix.Translation(-pivot)
        pb.matrix_basis = rest.inverted() @ turn @ rest
    for name, angle in (curls or {}).items():
        arm.pose.bones[name].matrix_basis = Matrix.Rotation(angle, 4, 'X')
    for name, target in (aims or {}).items():
        pb = arm.pose.bones[name]
        rest = pb.bone.matrix_local
        head = rest.translation
        turn = rest.col[1].to_3d().rotation_difference(V(*target)).to_matrix().to_4x4()
        pb.matrix_basis = rest.inverted() @ Matrix.Translation(head) @ turn @ Matrix.Translation(-head) @ rest
    bpy.context.view_layer.update()


POSE_IDLE = {
    "hinges": {"Arm.R": (UMB_UPPER, 0, 0), "Forearm.R": (UMB_ELBOW, 0, 0),
               "Arm.L": (0, 0, -0.16), "Forearm.L": (ELBOW_REST, 0, 0)},
    "curls": {"Fingers.R": 0.68, "Fingers2.R": 0.7, "Fingers.L": 0.15, "Fingers2.L": 0.2},
    "aims": {"Thumb.R": (-0.95, -0.05, -0.3)},
}
# krok w biegu i wyciągnięta ręka: tylko do podglądu, czy stawy i poły zginają się gładko
POSE_STRIDE = {
    "hinges": {"Arm.R": (UMB_UPPER, 0, 0), "Forearm.R": (UMB_ELBOW, 0, 0),
               "Arm.L": (-1.25, 0, -0.2), "Forearm.L": (0.5, 0, 0),
               "Leg.L": (-0.75, 0, 0), "Shin.L": (-0.35, 0, 0), "Foot.L": (1.0, 0, 0),
               "Leg.R": (0.8, 0, 0), "Shin.R": (-1.3, 0, 0), "Foot.R": (0.6, 0, 0),
               "FlapF.R": (0.68, 0, 0), "FlapB.R": (-0.2, 0, 0), "FlapB.L": (-0.57, 0, 0), "FlapF.L": (-0.06, 0, 0),
               "Pelvis": (0, -0.18, 0), "Chest": (0, 0.15, 0), "Body": (-0.2, 0, 0)},
    "curls": {"Fingers.R": 0.68, "Fingers2.R": 0.7, "Fingers.L": 1.2, "Fingers2.L": 1.3},
    "aims": {"Thumb.R": (-0.95, -0.05, -0.3)},
}


def key_action(arm, name, pose, frames=(1, 31)):
    """Zapisuje pozę jako akcję (dwa identyczne klucze), żeby trafiła do .glb jako animacja."""
    apply_pose(arm, pose["hinges"], pose["curls"], pose.get("aims"))
    arm.animation_data_create()
    action = bpy.data.actions.new(name)
    action.use_fake_user = True
    arm.animation_data.action = action
    for pb in arm.pose.bones:
        if pb.matrix_basis == Matrix.Identity(4):
            continue
        for frame in frames:
            pb.keyframe_insert("location", frame=frame)
            pb.keyframe_insert("rotation_quaternion", frame=frame)
    return action


# ------------------------------------------------------------------ budowa, eksport, podglądy

def build(raw_path):
    global MAIN
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = 'METRIC'
    scene.render.fps = 30
    ref, raw_umbrella = import_raw(raw_path)
    MAIN = bpy.data.collections.new("Protagonist")
    scene.collection.children.link(MAIN)
    make_materials()

    parts = [build_coat()] + build_trim() + [build_trousers(), build_shoes(), build_head(), build_fedora(),
                                             build_hand(1), build_hand(-1)]
    body = join(parts, "BodyMesh")
    umbrella, shift = build_umbrella(raw_umbrella)
    arm = build_armature(shift)
    for ob in (body, umbrella):
        ob.parent = arm
        mod = ob.modifiers.new("Armature", 'ARMATURE')
        mod.object = arm
        # grupy bez wag (kości pomocnicze) tylko zaśmiecają listę
        used = {g.group for vert in ob.data.vertices for g in vert.groups if g.weight > 0.0}
        for g in [g for g in ob.vertex_groups if g.index not in used]:
            ob.vertex_groups.remove(g)
    key_action(arm, "idle_umbrella", POSE_IDLE)

    # surowy eksport zostaje w pliku jako punkt odniesienia, ale jest wyłączony z widoku i eksportu
    bpy.context.view_layer.layer_collection.children[ref.name].exclude = True
    stats = body.data
    print("Model: %d wierzchołków, %d ścian, %d kości" % (len(stats.vertices), len(stats.polygons), len(arm.data.bones)))


def export_glb(path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    objs = [o for o in bpy.data.collections["Protagonist"].all_objects]
    for o in bpy.context.scene.objects:
        o.select_set(o in objs)
    bpy.context.view_layer.objects.active = bpy.data.objects["Armature"]
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', use_selection=True, export_yup=True,
                              export_apply=False, export_animations=True, export_animation_mode='ACTIONS',
                              export_anim_slide_to_zero=True, export_skins=True, export_materials='EXPORT')
    print("Zapisano %s" % path)


def render_previews(out_dir):
    """Obrót postaci (przód, 3/4, bok, tył) w pozie spoczynkowej, z parasolem i w kroku."""
    os.makedirs(out_dir, exist_ok=True)
    scene = bpy.context.scene
    arm = bpy.data.objects["Armature"]
    saved_action = arm.animation_data.action if arm.animation_data else None
    if arm.animation_data:
        arm.animation_data.action = None
    extra = []
    stage = bpy.data.collections.new("_preview")
    scene.collection.children.link(stage)
    main = bpy.data.collections["Protagonist"]
    step = 1.95
    for k, angle in enumerate((0.0, -40.0, -90.0, 180.0)):
        if k == 0:
            continue
        e = bpy.data.objects.new("_view%d" % k, None)
        e.instance_type = 'COLLECTION'
        e.instance_collection = main
        e.location = (-step * k, 0.0, 0.0)
        e.rotation_euler = (0.0, 0.0, radians(angle))
        stage.objects.link(e)
        extra.append(e)
    cam_data = bpy.data.cameras.new("_cam")
    cam_data.type = 'ORTHO'
    cam_data.ortho_scale = step * 4.0 + 0.2
    cam = bpy.data.objects.new("_cam", cam_data)
    cam.location = (-step * 1.5, 12.0, 1.2)
    cam.rotation_euler = (radians(90.0), 0.0, radians(180.0))
    stage.objects.link(cam)
    extra.append(cam)
    for name, energy, rot in (("_key", 5.0, (50, 0, 150)), ("_fill", 2.0, (65, 0, -130)), ("_rim", 3.0, (120, 0, 20))):
        light_data = bpy.data.lights.new(name, 'SUN')
        light_data.energy = energy
        light = bpy.data.objects.new(name, light_data)
        light.rotation_euler = [radians(a) for a in rot]
        stage.objects.link(light)
        extra.append(light)
    world = bpy.data.worlds.new("_world")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.03, 0.035, 0.06, 1.0)
    world.node_tree.nodes["Background"].inputs[1].default_value = 6.0
    scene.world = world
    scene.camera = cam
    scene.render.engine = 'BLENDER_EEVEE'
    scene.render.resolution_x, scene.render.resolution_y = 1800, 780
    scene.view_settings.view_transform = 'Standard'
    arm.hide_render = True
    arm.display_type = 'WIRE'
    poses = (("spoczynek", {"hinges": {}, "curls": {}}), ("parasol", POSE_IDLE), ("krok", POSE_STRIDE))
    for name, pose in poses:
        apply_pose(arm, pose["hinges"], pose["curls"], pose.get("aims"))
        scene.render.filepath = os.path.join(out_dir, "protagonist_%s.png" % name)
        bpy.ops.render.render(write_still=True)
    # zbliżenia z kamery perspektywicznej: (nazwa, poza, cel, położenie kamery) w układzie Godota
    cam_data.type = 'PERSP'
    cam_data.lens = 60.0
    scene.render.resolution_x, scene.render.resolution_y = 900, 780
    for e in extra:
        if e.instance_type == 'COLLECTION':
            e.hide_render = True
    shots = (("twarz", POSE_IDLE, (0.0, 1.62, 0.0), (0.55, 1.72, -1.5)),
             ("bark", {"hinges": {"Arm.L": (-1.3, 0, -0.3), "Arm.R": (0, 0, 1.2)}, "curls": {}}, (0.0, 1.4, 0.0), (-0.5, 1.75, -1.7)),
             ("dlon_parasol", POSE_IDLE, (0.2, 1.27, -0.36), (-0.2, 1.36, -0.85)),
             ("dlon_lewa", POSE_IDLE, (-0.3, 0.82, -0.03), (-0.75, 0.9, -0.45)),
             ("plecy", POSE_STRIDE, (0.0, 1.0, 0.0), (1.6, 1.5, 2.6)))
    for name, pose, target, eye in shots:
        apply_pose(arm, pose["hinges"], pose["curls"], pose.get("aims"))
        cam.location = V(*eye)
        cam.rotation_euler = (V(*target) - V(*eye)).to_track_quat('-Z', 'Y').to_euler()
        scene.render.filepath = os.path.join(out_dir, "protagonist_%s.png" % name)
        bpy.ops.render.render(write_still=True)
    for o in extra:
        bpy.data.objects.remove(o, do_unlink=True)
    bpy.data.collections.remove(stage)
    if arm.animation_data:
        arm.animation_data.action = saved_action


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(prog="build_protagonist.py")
    ap.add_argument("--raw", default=DEF_RAW)
    ap.add_argument("--blend", default=DEF_BLEND)
    ap.add_argument("--glb", default=DEF_GLB)
    ap.add_argument("--renders")
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--export-only", action="store_true")
    args = ap.parse_args(argv)
    if args.export_only:
        bpy.ops.wm.open_mainfile(filepath=os.path.abspath(args.blend))
    else:
        if os.path.exists(args.blend) and not args.force:
            sys.exit("%s już istnieje: --export-only eksportuje go bez przebudowy, --force buduje od nowa "
                     "(i kasuje ręczne poprawki)" % args.blend)
        build(os.path.abspath(args.raw))
        bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(args.blend))
    export_glb(os.path.abspath(args.glb))
    if args.renders:
        render_previews(os.path.abspath(args.renders))


if __name__ == "__main__":
    main()
