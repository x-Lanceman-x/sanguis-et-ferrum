# Modular vehicle parts for Sanguis et Ferrum: original designs in a sleek, faceted retro sci-fi style.
# Run with Blender in the background:  blender -b --python make_kit.py
# Every part has its origin at its mounting point and faces +y. Empties named S_* are sockets for other parts.
import bpy, bmesh, math, os, sys, json
HERE = os.path.dirname(os.path.abspath(__file__))
exec(compile(open(os.path.join(HERE, "make_tank.py"), encoding="utf-8").read(), "make_tank.py", "exec")) # shared helpers
OUT = HERE
SOLIDS = KINDS + ["Glass"]
LIT = list(GLOW)
KINDS = SOLIDS + LIT # Group.add looks material numbers up here
_color = kind_color
def kind_color(kind, variant):
    if kind in GLOW: return tuple(c * (.08 if variant == "wreck" else 1) for c in GLOW[kind])
    if kind == "Glass": return (.012, .012, .012) if variant == "wreck" else (.015, .06, .085)
    return _color(kind, variant)
SIDE = (0, math.pi / 2, 0) # turns a z cylinder sideways

PARTS = {}
def part(name):
    def add(fn): PARTS[name] = fn; return fn
    return add

def loft(sections): # skin a row of outlines [(y, [(x, z), ...])]
    bm = bmesh.new()
    rows = [[bm.verts.new((x, y, z)) for x, z in pts] for y, pts in sections]
    n = len(rows[0])
    for a, b in zip(rows, rows[1:]):
        for i in range(n): bm.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]))
    bm.faces.new(rows[0]); bm.faces.new(rows[-1][::-1])
    return bm
def hexa(wb, wm, wt, z0, zm, z1): return [(-wb, z0), (wb, z0), (wm, zm), (wt, z1), (-wt, z1), (-wm, zm)]
def body(stations): return loft([(y, hexa(*p)) for y, *p in stations])
def at(stations, y): # interpolated outline numbers at y
    s = sorted(stations)
    for a, b in zip(s, s[1:]):
        if a[0] <= y <= b[0]:
            k = (y - a[0]) / (b[0] - a[0]); return [p + (q - p) * k for p, q in zip(a[1:], b[1:])]
    return list(s[0][1:] if y < s[0][0] else s[-1][1:])
def tubes(g, cols, rows, r, pitch, y, z, tip="Dark"):
    for i in range(cols):
        for k in range(rows):
            p = ((i - (cols - 1) / 2) * pitch, y, z + (k - (rows - 1) / 2) * pitch)
            g.add(cyl(r * 1.25, .012, 12), "Steel", at=p, rot=FWD)
            g.add(cyl(r, .016, 12), tip, at=p, rot=FWD)

# ---------------- hulls ----------------
def dress(g, st, grille=(-.42, -.2), gills=(-.3, 4), lamps=True, stripe=None):
    front, back = max(s[0] for s in st), min(s[0] for s in st)
    for s in (-1, 1):
        for a, b in zip(st, st[1:]): # raised trim along the widest edge
            def box_at(q): return [(s * q[2] + dx, q[5] + dz) for dx, dz in ((-.012, -.01), (.012, -.01), (.012, .01), (-.012, .01))]
            g.add(loft([(a[0], box_at(a)), (b[0], box_at(b))]), "PaintDark")
        for i in range(gills[1]): # cooling gills on the shoulder
            y = gills[0] + i * .045; wb, wm, wt, z0, zm, z1 = at(st, y)
            g.add(box(math.hypot(wm - wt, z1 - zm) * .55, .022, .016), "Dark", .003, at=(s * (wm + wt) / 2, y, (zm + z1) / 2 + .002), rot=(0, s * math.atan2(z1 - zm, wm - wt), 0))
        if lamps:
            wb, wm, wt, z0, zm, z1 = at(st, front)
            g.add(box(wm * .5, .02, .022), "Dark", .003, at=(s * wm * .55, front, zm))
            g.add(box(wm * .38, .008, .01), "Lamps", at=(s * wm * .55, front + .012, zm))
    y0, y1 = grille; w = at(st, (y0 + y1) / 2)[2] * 1.3; z = min(at(st, y0)[5], at(st, y1)[5])
    tilt = math.atan2(at(st, y1)[5] - at(st, y0)[5], y1 - y0); zc = (at(st, y0)[5] + at(st, y1)[5]) / 2
    g.add(box(w, y1 - y0, .012), "Dark", .003, at=(0, (y0 + y1) / 2, zc + .003), rot=(tilt, 0, 0))
    n = int((y1 - y0) / .026)
    for i in range(n):
        y = y0 + (i + .5) * (y1 - y0) / n
        g.add(box(w * .92, .007, .014), "Steel", at=(0, y, at(st, y)[5] + .01), rot=(.6, 0, 0))
    if stripe is not None: g.add(box(at(st, stripe)[2] * 1.7, .022, .004), "Mark", at=(0, stripe, at(st, stripe)[5] + .002), rot=(math.atan2(at(st, stripe + .02)[5] - at(st, stripe - .02)[5], .04), 0, 0))

def grav_hull(st, turret, lift, launch, extra=None, **kw):
    def make():
        g = Group(); g.add(body(st), "Paint", .012, .03); dress(g, st, **kw)
        keel = [(y * .8, wb * .6, wb * .75, wb * .6, z0 - .03, z0 - .005, z0 + .02) for y, wb, wm, wt, z0, zm, z1 in st]
        g.add(body(keel), "Dark", .005)
        if extra: extra(g)
        back = min(s[0] for s in st); b = at(st, back); d = at(st, turret); la = at(st, launch)
        so = {"turret": (0, turret, d[5]), "engine": (0, back, (b[3] + b[5]) / 2), "front": (0, max(s[0] for s in st), at(st, 9)[4])}
        for n, s in (("L", -1), ("R", 1)):
            so["lift_" + n] = (s * lift[0], lift[1], lift[2])
            so["launch_" + n] = (s * (la[1] * .62 + la[2] * .38), launch, la[4] * .45 + la[5] * .55)
            so["fin_" + n] = (s * at(st, back + .1)[1] * .8, back + .1, at(st, back + .1)[5] * .8)
        so["deck"] = (0, back + .1, at(st, back + .1)[5])
        return g, so
    return make
PARTS["hull_scout"] = grav_hull([(.5, .05, .1, .045, .07, .1, .12), (.17, .16, .25, .12, .02, .11, .2), (-.22, .18, .28, .14, .02, .12, .22), (-.44, .12, .2, .1, .05, .12, .19)], -.03, (.29, -.1, .1), -.14, grille=(-.4, -.24), gills=(-.36, 3), stripe=.24)
PARTS["hull_medium"] = grav_hull([(.6, .09, .17, .08, .06, .1, .13), (.27, .21, .32, .17, .02, .13, .24), (-.25, .23, .35, .19, .02, .14, .27), (-.53, .17, .28, .14, .05, .15, .23)], -.02, (.36, -.08, .11), -.24, grille=(-.48, -.29), gills=(-.44, 4), stripe=.36)
PARTS["hull_lance"] = grav_hull([(.68, .03, .07, .03, .06, .085, .1), (.3, .12, .2, .09, .02, .1, .175), (-.2, .16, .25, .12, .02, .11, .205), (-.52, .1, .17, .08, .05, .11, .18)], -.1, (.29, -.18, .09), -.26, grille=(-.46, -.32), gills=(-.42, 3), stripe=.34)
def heavy_spine(g):
    for s in (-1, 1): g.add(body([(.42, .02, .035, .02, .24, .27, .285), (.1, .03, .05, .03, .28, .32, .36), (-.5, .03, .045, .025, .28, .32, .35)]), "PaintDark", .006, at=(s * .235, 0, .005))
PARTS["hull_heavy"] = grav_hull([(.66, .15, .25, .13, .06, .11, .16), (.36, .27, .4, .22, .01, .15, .29), (-.3, .3, .44, .26, .01, .17, .33), (-.6, .24, .37, .2, .04, .18, .29)], -.02, (.44, -.08, .12), -.3, heavy_spine, grille=(-.56, -.36), gills=(-.52, 5), stripe=.45)
def carrier_box(g):
    for s in (-1, 1):
        for i in range(3): g.add(box(.012, .1, .028), "Glass", .003, at=(s * .291, -.36 + i * .16, .285), rot=(0, s * -.62, 0))
PARTS["hull_carrier"] = grav_hull([(.62, .12, .21, .1, .07, .13, .16), (.24, .24, .34, .2, .02, .17, .33), (-.48, .26, .36, .22, .02, .19, .38), (-.6, .24, .33, .2, .04, .19, .36)], .06, (.37, -.1, .11), -.02, carrier_box, grille=(-.24, -.1), gills=(-.56, 2), stripe=.4)

def ground_hull(st, turret, track_x, wheel_x, wheel_ys, launch, extra=None, **kw):
    fn = grav_hull(st, turret, (0, 0, 0), launch, extra, **kw)
    def make():
        g, so = fn(); so.pop("lift_L"); so.pop("lift_R")
        for n, s in (("L", -1), ("R", 1)):
            so["track_" + n] = (s * track_x, 0, 0)
            for i, y in enumerate(wheel_ys): so["wheel_%s%d" % (n, i + 1)] = (s * wheel_x, y, 0)
        return g, so
    return make
PARTS["hull_ground_light"] = ground_hull([(.48, .12, .21, .1, .11, .16, .18), (.18, .14, .27, .15, .08, .18, .27), (-.3, .14, .28, .17, .08, .18, .29), (-.44, .12, .24, .14, .11, .18, .26)], -.02, .23, .22, (.3, 0, -.3), -.2, grille=(-.4, -.24), gills=(-.34, 2), stripe=.28)
PARTS["hull_ground_medium"] = ground_hull([(.6, .15, .28, .14, .13, .19, .22), (.26, .18, .36, .2, .08, .21, .32), (-.42, .18, .37, .22, .08, .21, .34), (-.55, .15, .33, .18, .12, .21, .31)], -.02, .29, .28, (.42, .14, -.14, -.42), -.26, grille=(-.5, -.3), gills=(-.44, 4), stripe=.38)
PARTS["hull_ground_heavy"] = ground_hull([(.66, .19, .35, .19, .14, .21, .26), (.34, .22, .43, .26, .08, .23, .37), (-.46, .22, .44, .28, .08, .23, .4), (-.62, .19, .39, .23, .12, .23, .36)], -.02, .34, .33, (.48, .16, -.16, -.48), -.3, lambda g: [g.add(body([(.3, .02, .03, .018, .33, .36, .375), (0, .025, .038, .022, .35, .39, .415), (-.42, .02, .03, .018, .36, .39, .41)]), "PaintDark", .005, at=(s * .235, 0, 0)) for s in (-1, 1)], grille=(-.56, -.36), gills=(-.52, 5), stripe=.45)
PARTS["hull_ground_carrier"] = ground_hull([(.6, .15, .27, .13, .13, .2, .24), (.3, .18, .35, .22, .08, .22, .4), (-.46, .18, .36, .24, .08, .23, .44), (-.56, .17, .33, .22, .12, .23, .42)], .1, .29, .28, (.42, .14, -.14, -.42), 0, grille=(-.2, -.06), gills=(-.5, 2), stripe=.42)

# ---------------- running gear ----------------
def nacelle(length, r):
    def make():
        g = Group(); L = length / 2
        o = lambda k, zc=0: [(r * k * x, zc + r * k * z) for x, z in ((-.55, -.7), (.55, -.7), (1, -.1), (.75, .6), (.3, .85), (-.3, .85), (-.75, .6), (-1, -.1))]
        g.add(loft([(L, o(.22, -.2 * r)), (L * .55, o(.85)), (-L * .1, o(1)), (-L * .8, o(.82)), (-L * .92, o(.7))]), "Paint", .008, .016)
        g.add(loft([(-L * .9, o(.62)), (-L, o(.55))]), "Dark", .004)
        g.add(cyl(r * .36, .012, 14), "GlowEngine", at=(0, -L - .002, .05 * r), rot=FWD)
        n = 2 if length < .7 else 3
        for i in range(n):
            y = L * .5 - i * L * 1.15 / (n - 1)
            g.add(box(r * .95, L * .36, .02), "Dark", .004, at=(0, y, -r * .72)); g.add(box(r * .62, L * .28, .01), "GlowGrav", at=(0, y, -r * .72 - .01))
        for s in (-1, 1):
            g.add(box(.012, L * .5, .02), "Dark", .003, at=(s * r * .93, L * .15, r * .2), rot=(0, s * .32, 0))
        g.add(body([(L * .3, .006, .008, .003, r * .8, r * .85, r * .9), (-L * .7, .006, .01, .004, r * .6, r * .9, r * 1.35), (-L * .85, .005, .008, .004, r * .5, r * .9, r * 1.35)]), "PaintDark")
        return g, {}
    return make
PARTS["nacelle_small"] = nacelle(.56, .085); PARTS["nacelle_medium"] = nacelle(.8, .105); PARTS["nacelle_large"] = nacelle(1.05, .125)
@part("skid")
def _():
    g = Group()
    g.add(body([(.52, .02, .035, .015, -.03, -.01, .01), (.3, .06, .085, .045, -.06, -.02, .03), (-.4, .065, .09, .05, -.06, -.02, .035), (-.5, .04, .06, .03, -.04, -.01, .03)]), "Paint", .007, .016)
    for y in (.24, -.05, -.34): g.add(cyl(.045, .014, 14), "Steel", at=(0, y, -.06)); g.add(cyl(.034, .014, 14), "GlowGrav", at=(0, y, -.066))
    return g, {}
@part("lift_pad")
def _():
    g = Group(); h = [(math.cos(i * math.pi / 3) * .12, math.sin(i * math.pi / 3) * .12) for i in range(6)]
    g.add(slab(h, scaled(h, .85), -.03, .02), "PaintDark", .006); g.add(slab(scaled(h, .72), scaled(h, .72), -.038, -.025), "Steel"); g.add(slab(scaled(h, .55), scaled(h, .55), -.044, -.03), "GlowGrav")
    return g, {}
def track(length, wheels, w=.15, r=.085):
    def make():
        g = Group(); L = length / 2; zc = r + .012
        path = [] # belt outline: raised nose and tail, flat on the ground
        for y, z in ((L, zc + .05), (L - .03, zc + .085), (-L + .03, zc + .085), (-L, zc + .05), (-L + .11, .012), (L - .11, .012)): path.append((y, z))
        bm = bmesh.new(); a = [bm.verts.new((-w * .42, y, z)) for y, z in path]; b = [bm.verts.new((w * .42, y, z)) for y, z in path]
        bm.faces.new(a); bm.faces.new(b[::-1]); [bm.faces.new((a[i], a[(i + 1) % 6], b[(i + 1) % 6], b[i])) for i in range(6)]
        g.add(bm, "Dark", .012)
        for i in range(6): # shoes
            (y0, z0), (y1, z1) = path[i], path[(i + 1) % 6]; d = math.hypot(y1 - y0, z1 - z0); n = max(1, round(d / .045))
            for k in range(n):
                t = (k + .5) / n; g.add(box(w, .026, .016), "Steel", .003, at=(0, y0 + (y1 - y0) * t, z0 + (z1 - z0) * t), rot=(math.atan2(z1 - z0, y1 - y0), 0, 0))
        for i in range(wheels):
            y = (L - .14) * (1 - 2 * i / (wheels - 1))
            for s in (-1, 1):
                g.add(cyl(.058, .02, 16), "Steel", .003, at=(s * w * .46, y, .075), rot=SIDE); g.add(cyl(.03, .03, 8), "PaintDark", .004, at=(s * w * .46, y, .075), rot=SIDE)
        g.add(body([(L + .02, w * .45, w * .56, w * .3, zc + .07, zc + .085, zc + .1), (L - .14, w * .5, w * .62, w * .42, zc + .02, zc + .07, zc + .125), (-L + .12, w * .5, w * .62, w * .42, zc + .02, zc + .07, zc + .125), (-L - .02, w * .45, w * .56, w * .3, zc + .07, zc + .085, zc + .1)]), "Paint", .008, .02)
        return g, {}
    return make
PARTS["track_short"] = track(.92, 4); PARTS["track_long"] = track(1.2, 6); PARTS["track_wide"] = track(1.3, 6, .19, .1)
def wheel(r, w):
    def make():
        g = Group(); c = (0, 0, r)
        g.add(cyl(r * .95, w, 24), "Dark", .014, at=c, rot=SIDE)
        for i in range(16):
            q = i * math.pi / 8; g.add(box(w * .8, r * .2, .012), "Dark", at=(0, math.cos(q) * r * .95, r + math.sin(q) * r * .95), rot=(q + math.pi / 2, 0, 0))
        for s in (-1, 1):
            g.add(cyl(r * .62, .016, 18), "PaintDark", .003, at=(s * w * .48, 0, r), rot=SIDE); g.add(cyl(r * .5, .03, 6, r * .22), "Paint", .004, at=(s * (w * .48 + .016), 0, r), rot=(0, s * math.pi / 2, 0))
        return g, {}
    return make
PARTS["wheel_small"] = wheel(.095, .08); PARTS["wheel_large"] = wheel(.14, .1)

# ---------------- turrets ----------------
def hatch(g, x, y, z, r=.04):
    g.add(cyl(r * 1.18, .014, 18), "Steel", .003, at=(x, y, z)); g.add(cyl(r, .022, 8), "Paint", .004, at=(x, y, z + .004)); g.add(box(r * .9, .012, .014), "Glass", .002, at=(x, y + r * 1.25, z + .006))
def turret(k, zk, bustle=False, hatches=1):
    st = [(.22 * k, .06 * k, .11 * k, .055 * k, .02, .055 * zk, .085 * zk), (.07 * k, .12 * k, .18 * k, .11 * k, .012, .06 * zk, .125 * zk), (-.12 * k, .13 * k, .185 * k, .12 * k, .012, .06 * zk, .135 * zk), (-.21 * k, .09 * k, .14 * k, .08 * k, .02, .06 * zk, .12 * zk)]
    def make():
        g = Group(); g.add(cyl(.12 * k, .02, 24), "Dark", .003, at=(0, -.02 * k, .008)); g.add(body(st), "Paint", .009, .016)
        for i in range(hatches): hatch(g, (.05 if hatches == 1 else (-.055, .055)[i]) * k, (-.05, -.07)[i] * k, .135 * zk, .034 * min(k, 1.4))
        a, b = at(st, .1 * k), at(st, .17 * k); g.add(box(.07 * k, .014, .016), "Glass", .003, at=(-.02 * k, .12 * k, (a[5] * .72 + b[5] * .28)), rot=(-.4, 0, 0))
        for s in (-1, 1):
            for i in range(3): g.add(box(.03 * k, .012 * k, .012), "Dark", .002, at=(s * .152 * k, (-.03 - i * .03) * k, .098 * zk), rot=(0, s * math.atan2(.075 * zk, .065 * k), 0))
        if bustle: g.add(body([(-.19 * k, .08 * k, .12 * k, .07 * k, .03, .06 * zk, .115 * zk), (-.31 * k, .06 * k, .09 * k, .055 * k, .04, .065 * zk, .105 * zk)]), "PaintDark", .007, .014)
        so = {"gun": (0, .2 * k, .065 * zk), "coax": (.075 * k, .17 * k, .065 * zk), "roof_L": (-.075 * k, -.12 * k, .133 * zk), "roof_R": (.08 * k, -.15 * k, .128 * zk), "mast": (0, -.18 * k, .125 * zk)}
        for n, s in (("L", -1), ("R", 1)): so["side_" + n] = (s * .175 * k, 0, .07 * zk); so["launch_" + n] = (s * .2 * k, -.08 * k, .09 * zk)
        return g, so
    return make
PARTS["turret_small"] = turret(.85, .75); PARTS["turret_medium"] = turret(1.1, .9, False, 2); PARTS["turret_large"] = turret(1.35, 1.08, True, 2)
@part("turret_dome")
def _():
    g = Group(); g.add(cyl(.17, .024, 28), "Dark", .004, at=(0, 0, .012)); prev = None
    for r0, r1, z0, z1, k in ((.155, .145, .02, .06, "PaintDark"), (.145, .1, .06, .115, "Paint"), (.1, .045, .115, .135, "Paint")):
        c = lambda r: [(math.cos((i + .5) * math.pi / 6) * r, math.sin((i + .5) * math.pi / 6) * r) for i in range(12)]
        g.add(slab(c(r0), c(r1), z0, z1), k, .004)
    g.add(box(.14, .02, .016), "Glass", .003, at=(0, .135, .085), rot=(-.7, 0, 0))
    return g, {"gun": (0, .13, .06), "coax": (.055, .13, .06), "side_L": (-.15, 0, .05), "side_R": (.15, 0, .05), "roof_L": (0, -.02, .135), "roof_R": (.075, -.06, .118), "mast": (0, -.1, .11), "launch_L": (-.17, -.03, .07), "launch_R": (.17, -.03, .07)}
@part("turret_missile")
def _():
    g = Group(); g.add(cyl(.13, .024, 24), "Dark", .004, at=(0, 0, .01)); g.add(body([(.16, .05, .08, .04, .02, .04, .055), (0, .1, .14, .09, .02, .06, .1), (-.16, .08, .11, .07, .02, .06, .09)]), "Paint", .008, .012)
    for s in (-1, 1): g.add(box(.05, .07, .06), "Steel", .008, at=(s * .13, -.02, .08))
    hatch(g, 0, -.05, .1, .035)
    return g, {"launch_L": (-.2, -.02, .1), "launch_R": (.2, -.02, .1), "gun": (0, .13, .045), "coax": (.04, .13, .045), "roof_L": (-.05, -.12, .092), "roof_R": (.05, -.12, .092), "mast": (0, -.13, .09), "side_L": (-.13, .05, .06), "side_R": (.13, .05, .06)}

# ---------------- weapons ----------------
def cannon(r, length, shroud=True):
    def make():
        g = Group(); m = r * 2.3
        g.add(body([(.055, m * .6, m * .8, m * .6, -m * .6, 0, m * .6), (-.03, m, m * 1.35, m, -m * .8, 0, m * .8)]), "PaintDark", .005)
        y = .04
        if shroud:
            q = r * 1.75; L = length * .42
            g.add(loft([(y, [(math.cos((i + .5) * math.pi / 3) * q, math.sin((i + .5) * math.pi / 3) * q) for i in range(6)]), (y + L, [(math.cos((i + .5) * math.pi / 3) * q * .8, math.sin((i + .5) * math.pi / 3) * q * .8) for i in range(6)])]), "Paint", .004)
            for i in range(3): g.add(cyl(q * .98 - i * q * .04, .006, 6), "Dark", at=(0, y + L * (.3 + i * .2), 0), rot=(-math.pi / 2, 0, 0))
        g.add(cyl(r, length, 16, r * .86), "Steel", at=(0, y + length / 2, 0), rot=FWD)
        g.add(cyl(r * 1.22, r * 1.6, 16), "Dark", .003, at=(0, y + length, 0), rot=FWD); g.add(cyl(r * .62, .004, 12), "Dark", at=(0, y + length + r * .8, 0), rot=FWD)
        return g, {"muzzle": (0, y + length + r, 0)}
    return make
for mm, r, L in ((25, .009, .2), (50, .013, .27), (100, .019, .34), (150, .025, .4), (200, .032, .46)): PARTS["gun_%d" % mm] = cannon(r, L, mm > 25)
def driver(size): # mass driver: twin rails through a row of coils
    def make():
        g = Group(); k = size / 12; L = .5 * k; n = {8: 4, 10: 5, 12: 6}[size]
        g.add(body([(.05, .04 * k, .06 * k, .04 * k, -.04 * k, 0, .04 * k), (-.04, .05 * k, .075 * k, .05 * k, -.05 * k, 0, .05 * k)]), "PaintDark", .005)
        for s in (-1, 1): g.add(box(.018 * k, L, .034 * k), "Steel", .003, at=(s * .021 * k, .04 + L / 2, 0))
        g.add(box(.016 * k, L * .94, .012 * k), "GlowGrav", at=(0, .04 + L * .47, 0))
        for i in range(n): g.add(cyl(.043 * k, .02, 8), "Dark" if i % 2 else "Paint", .004, at=(0, .08 + i * (L - .09) / (n - 1), 0), rot=FWD)
        return g, {"muzzle": (0, .04 + L, 0)}
    return make
for n in (8, 10, 12): PARTS["mdc_%d" % n] = driver(n)
def laser(k):
    def make():
        g = Group(); L = .24 * k
        g.add(body([(L * .55, .016 * k, .024 * k, .014 * k, -.02 * k, 0, .018 * k), (L * .2, .026 * k, .036 * k, .022 * k, -.03 * k, 0, .03 * k), (-L * .45, .024 * k, .032 * k, .02 * k, -.026 * k, 0, .028 * k)]), "PaintDark", .004)
        for i in range(4): g.add(box(.05 * k, .008, .012 * k), "Steel", at=(0, -L * .3 + i * L * .11, .029 * k))
        g.add(cyl(.02 * k, .03 * k, 14), "Steel", .002, at=(0, L * .58, 0), rot=FWD); g.add(cyl(.015 * k, .006, 14), "Lens", at=(0, L * .58 + .016 * k, 0), rot=FWD)
        return g, {"muzzle": (0, L * .65, 0)}
    return make
for n, k in (("15", .8), ("30", .95), ("50", 1.15), ("75", 1.4)): PARTS["laser_" + n] = laser(k)
@part("laser_ap")
def _():
    g = Group(); g.add(cyl(.028, .016, 14), "Steel", .002, at=(0, 0, .008)); g.add(ball(.022), "PaintDark", at=(0, 0, .026)); g.add(cyl(.007, .06, 8), "Dark", at=(0, .04, .03), rot=FWD); g.add(cyl(.0055, .004, 8), "Lens", at=(0, .071, .03), rot=FWD)
    return g, {"muzzle": (0, .07, .03)}
def vulcan(level):
    def make():
        g = Group(); k = .75 + level * .11; n = (2, 3, 4, 6)[level - 1]
        c = [(math.cos(i * math.pi / 4) * .046 * k, math.sin(i * math.pi / 4) * .046 * k) for i in range(8)]
        g.add(slab(c, scaled(c, .85), 0, .024), "Steel", .003); g.add(body([(.04 * k, .018 * k, .026 * k, .016 * k, .024, .05 * k, .07 * k), (-.045 * k, .026 * k, .036 * k, .022 * k, .024, .05 * k, .08 * k)]), "Paint", .004)
        for i in range(n):
            q = i * 2 * math.pi / n; g.add(cyl(.0052 * k, .1 * k, 6), "Dark", at=(math.cos(q) * .012 * k, .085 * k, .05 * k + math.sin(q) * .012 * k), rot=FWD)
        g.add(cyl(.02 * k, .01, 10), "Steel", at=(0, .11 * k, .05 * k), rot=FWD); g.add(cyl(.012 * k, .006, 10), "Lens", at=(.026 * k, .035 * k, .07 * k), rot=FWD)
        return g, {"muzzle": (0, .14 * k, .05 * k)}
    return make
for n in (1, 2, 3, 4): PARTS["vulcan_%d" % n] = vulcan(n)
def launcher(cols, rows, r, length, tip="Dark"):
    def make():
        g = Group(); p = r * 2.75; w = cols * p / 2 + .012; h = rows * p / 2 + .012; L = length / 2
        g.add(body([(L, w * .92, w, w * .92, -h, 0, h), (-L * .5, w * .92, w, w * .92, -h, 0, h), (-L, w * .6, w * .7, w * .6, -h * .6, 0, h * .6)]), "Paint", .006, .012)
        g.add(body([(L + .03, w * .7, w * .78, w * .7, h * .9, h * .96, h + .008), (L * .6, w * .8, w * .9, w * .7, h * .9, h, h + .014)]), "PaintDark", .003) # blast hood
        g.add(box(w * 1.72, .01, h * 1.75), "Dark", .002, at=(0, L + .002, 0)); tubes(g, cols, rows, r, p, L + .008, 0, tip)
        g.add(box(w * 2.03, .02, h * 1.1), "Mark", .002, at=(0, -L * .25, 0))
        return g, {"muzzle": (0, L + .02, 0)}
    return make
for n, c, r in ((2, 2, 1), (4, 2, 2), (6, 3, 2), (12, 4, 3)): PARTS["tvlg_%d" % n] = launcher(c, r, .0135, .22)
for n, c, r in ((1, 1, 1), (2, 2, 1), (4, 2, 2)): PARTS["smlm_%d" % n] = launcher(c, r, .024, .32, "Mark")
@part("gun_howitzer")
def _():
    g, _s = cannon(.036, .34)(); h = Group(); me = bpy.data.meshes.new("t"); g.bm.transform(Matrix.Rotation(.6, 4, "X")); g.bm.to_mesh(me); h.bm.from_mesh(me)
    for s in (-1, 1): h.add(box(.02, .14, .06), "Steel", .005, at=(s * .1, -.01, -.01))
    return h, {"muzzle": (0, .33, .23)}

# ---------------- fittings ----------------
def engine(w, n):
    def make():
        g = Group(); g.add(body([(.03, w * .5, w * .6, w * .45, -.05, 0, .05), (-.05, w * .42, w * .52, w * .38, -.04, 0, .04)]), "Dark", .006)
        for i in range(n):
            x = (i - (n - 1) / 2) * w * .9 / n; g.add(cyl(.032, .04, 6), "Steel", .003, at=(x, -.06, 0), rot=FWD); g.add(cyl(.024, .008, 6), "GlowEngine", at=(x, -.082, 0), rot=FWD)
        return g, {}
    return make
PARTS["engine_single"] = engine(.12, 1); PARTS["engine_twin"] = engine(.22, 2); PARTS["engine_triple"] = engine(.32, 3)
@part("fin")
def _():
    g = Group(); g.add(body([(.1, .008, .011, .004, 0, .01, .02), (-.02, .008, .012, .004, 0, .05, .11), (-.1, .006, .01, .004, .01, .06, .15)]), "Paint", .003); g.add(box(.012, .03, .012), "Lens", at=(0, -.085, .15)); return g, {}
@part("intake")
def _():
    g = Group(); g.add(body([(.1, .035, .05, .03, 0, .02, .04), (-.1, .02, .03, .015, 0, .01, .018)]), "PaintDark", .004); g.add(box(.075, .01, .024), "Dark", .002, at=(0, .099, .02)); return g, {}
@part("canopy")
def _():
    g = Group(); g.add(body([(.1, .02, .04, .015, 0, .008, .014), (.02, .045, .065, .035, 0, .02, .05), (-.08, .045, .06, .035, 0, .02, .052)]), "Glass", .004); g.add(body([(-.075, .05, .066, .04, 0, .022, .056), (-.12, .04, .05, .03, 0, .015, .03)]), "PaintDark", .004); return g, {}
@part("sensor_mast")
def _():
    g = Group(); g.add(cyl(.018, .02, 8), "Steel", .002, at=(0, 0, .01)); g.add(cyl(.006, .15, 8), "Steel", at=(0, 0, .09)); g.add(body([(.035, .014, .022, .012, .15, .165, .18), (-.03, .014, .022, .012, .15, .165, .18)]), "PaintDark", .003); g.add(box(.026, .006, .012), "Lens", at=(0, .036, .165)); g.add(cyl(.0025, .16, 5), "Dark", at=(0, -.02, .26)); return g, {}
@part("sensor_dish")
def _():
    g = Group(); g.add(cyl(.02, .04, 10), "Steel", .003, at=(0, 0, .02)); c = [(math.cos(i * math.pi / 5) * .06, math.sin(i * math.pi / 5) * .06) for i in range(10)]; g.add(slab(scaled(c, .35), c, 0, .022), "PaintDark", .002, at=(0, .012, .065), rot=(-1.1, 0, 0)); g.add(cyl(.004, .05, 6), "Dark", at=(0, .045, .082), rot=(-1.1, 0, 0)); return g, {}
@part("smoke_launcher")
def _():
    g = Group(); g.add(box(.05, .02, .016), "Steel", .003, at=(0, 0, .008)); [g.add(cyl(.009, .04, 8), "Dark", at=((i - 1) * .018, .014, .024), rot=(-.9, 0, (i - 1) * -.25)) for i in range(3)]; return g, {}
@part("stowage")
def _():
    g = Group(); g.add(box(.12, .07, .04), "PaintDark", .006, .004, at=(0, 0, .02)); g.add(cyl(.018, .11, 10), "Mark", .004, at=(0, .008, .056), rot=SIDE); [g.add(box(.006, .074, .066), "Dark", at=(s * .035, 0, .036)) for s in (-1, 1)]; return g, {}
@part("rear_ramp")
def _():
    g = Group(); g.add(box(.26, .02, .2), "PaintDark", .006, .01, at=(0, -.01, 0)); [g.add(box(.02, .026, .16), "Steel", .003, at=(s * .1, -.012, 0)) for s in (-1, 1)]; g.add(box(.08, .008, .02), "Glass", .002, at=(0, -.024, .05)); return g, {}
@part("engineer_blade")
def _():
    g = Group(); g.add(body([(.13, .3, .34, .3, -.085, -.07, -.06), (.1, .32, .36, .3, -.08, 0, .06), (.08, .32, .36, .3, -.08, 0, .06)]), "Paint", .005, .02); [g.add(box(.03, .14, .03), "Steel", .005, at=(s * .15, .03, -.02)) for s in (-1, 1)]; g.add(box(.62, .012, .016), "Mark", at=(0, .128, .02)); return g, {}
@part("engineer_arm")
def _():
    g = Group(); g.add(cyl(.035, .03, 14), "Steel", .003, at=(0, 0, .015)); g.add(box(.03, .3, .035), "Paint", .006, at=(0, .12, .12), rot=(.6, 0, 0)); g.add(box(.024, .24, .028), "Paint", .005, at=(0, .33, .145), rot=(-.55, 0, 0)); g.add(cyl(.024, .04, 12), "Dark", at=(0, .24, .205), rot=SIDE); [g.add(box(.01, .07, .02), "Steel", .003, at=(s * .015, .455, .06), rot=(-.9, 0, s * .2)) for s in (-1, 1)]; return g, {}

# ---------------- build, bake, export ----------------
def build_kit():
    sc = bpy.context.scene
    for o in list(bpy.data.objects): bpy.data.objects.remove(o, do_unlink=True)
    mats = [bake_material(k) for k in KINDS]; objs = []
    for i, (name, fn) in enumerate(PARTS.items()):
        g, sockets = fn(); me = bpy.data.meshes.new(name); g.bm.to_mesh(me); g.bm.free()
        o = bpy.data.objects.new(name, me); sc.collection.objects.link(o); objs.append(o)
        for m in mats: me.materials.append(m)
        me.shade_smooth(); me.set_sharp_from_angle(angle=.6); o.modifiers.new("Normals", "WEIGHTED_NORMAL").keep_sharp = True
        o.location = ((i % 9) * 1.7, -(i // 9) * 1.9, 0) # spread out so parts do not shade each other
        for s, p in sockets.items():
            e = bpy.data.objects.new("S_%s__%s" % (s, name), None); e.empty_display_size = .03; sc.collection.objects.link(e); e.parent = o; e.location = p
    pick(objs); bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=1.15, island_margin=.0008); bpy.ops.object.mode_set(mode="OBJECT")
    return objs
def bake_kit(objs, variant, size):
    sc = bpy.context.scene; sc.render.engine = "CYCLES"; sc.cycles.samples = 16; sc.cycles.use_denoising = False
    img = bpy.data.images.new("kit_" + variant, size, size)
    for k in KINDS:
        t = bpy.data.materials["Bake" + k].node_tree
        t.nodes["Base"].outputs[0].default_value = (*kind_color(k, variant), 1); t.nodes["Target"].image = img; t.nodes.active = t.nodes["Target"]
    pick(objs); bpy.ops.object.bake(type="EMIT", use_clear=True, margin=3)
    img.filepath_raw = os.path.join(OUT, "kit_%s.png" % variant); img.file_format = "PNG"; img.save(); img.pack()
    return img
def export_kit(objs, img): # one shared painted material plus the glowing ones
    show = [show_material("Kit")] + [show_material(k, glow=GLOW[k]) for k in LIT]
    for o in objs:
        me = o.data
        if not me.materials[0].name.startswith("Bake"): continue # already merged
        idx = [0 if p.material_index < len(SOLIDS) else p.material_index - len(SOLIDS) + 1 for p in me.polygons]
        me.materials.clear(); [me.materials.append(m) for m in show]; me.polygons.foreach_set("material_index", idx)
    spots = [o.location.copy() for o in objs]
    for o in objs: o.location = (0, 0, 0)
    bpy.context.view_layer.update()
    pick(objs + [c for o in objs for c in o.children])
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "kit.glb"), export_format="GLB", use_selection=True, export_apply=True, export_materials="EXPORT", export_yup=True, export_animations=False)
    for o, p in zip(objs, spots): o.location = p
    show_material("Kit", img) # the game loads the textures itself, so they go on after the export
def assemble(recipe, where): # same rules as vehicle_kit.gd: "launch" fills launch_L and launch_R, "turret/gun" is a socket on the turret
    def add(name, parent, spot):
        src = bpy.data.objects[name]; o = src.copy(); o.name = "x_" + name; bpy.context.scene.collection.objects.link(o)
        o.parent = parent; o.location = spot; o.matrix_parent_inverse = Matrix(); return o
    root = add(recipe["hull"], None, where); placed = {"": [(root, recipe["hull"])]}
    for key, name in recipe["fit"].items():
        path, _, want = key.rpartition("/")
        for host, host_part in placed[path]:
            for e in bpy.data.objects[host_part].children:
                s = e.name[2:].split("__")[0]
                if e.name.startswith("S_") and (s == want or s.startswith(want + "_") or (want in ("wheel",) and s.startswith("wheel_"))):
                    placed.setdefault(key, []).append((add(name, host, e.location), name))
    return root
def main(size=2048, variants=("red", "wreck", "yellow")):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    objs = build_kit()
    for v in variants: img = bake_kit(objs, v, size)
    export_kit(objs, img)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "kit.blend"), compress=True)
    return {"parts": len(objs), "polygons": sum(len(o.data.polygons) for o in objs)}
def reexport(): # export again from kit.blend, for example after editing parts by hand
    bpy.ops.wm.open_mainfile(filepath=os.path.join(OUT, "kit.blend"))
    export_kit([bpy.data.objects[n] for n in PARTS], bpy.data.images["kit_yellow"])
    bpy.ops.wm.save_mainfile(compress=True)
if __name__ == "__main__":
    if os.environ.get("KIT_EXPORT_ONLY"): reexport()
    else: print("KIT", main(int(os.environ.get("KIT_SIZE", 2048))))
