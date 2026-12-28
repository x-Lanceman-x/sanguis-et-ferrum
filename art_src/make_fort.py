# Defense installation: an original bunker that carries the vehicle kit's turrets.
# Run with Blender in the background:  blender -b --python make_fort.py   (needs make_kit.py and make_tank.py beside it)
# fort_storey stacks to any height. fort_deck goes on top and holds the turret. fort_shield is the ring of
# shield projectors and fort_tube a missile silo; the game takes those away as they are destroyed.
import os
_name, __name__ = __name__, "library"
exec(compile(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "make_kit.py"), encoding="utf-8").read(), "make_kit.py", "exec"))
__name__ = _name
_kit_color = kind_color
def kind_color(kind, team): # the kit's glass slot holds concrete here
    if kind == "Glass": return (.07, .062, .055) if team == "wreck" else (.33, .325, .3)
    return _kit_color(kind, team)
WALL = "Glass"
R = .78 # corner radius; the map's hexes have corners at 0, 60, ... degrees
def ring(r, z): return [(math.cos(i * math.pi / 3) * r, math.sin(i * math.pi / 3) * r) for i in range(6)]
def hexslab(r0, r1, z0, z1): return slab(ring(r0, 0), ring(r1, 0), z0, z1)
def side(i, out, z): # middle of side i, and the turn that faces it outwards
    q = (i + .5) * math.pi / 3; return (math.cos(q) * out, math.sin(q) * out, z), q - math.pi / 2
IN = math.cos(math.pi / 6)
FORT = {}
def storey():
    g = Group()
    g.add(hexslab(R * .97, R * .9, 0, .07), "Steel", .006)
    g.add(hexslab(R * .9, R * .84, .07, .43), WALL, .008, .03)
    g.add(hexslab(R * .87, R * .87, .43, .5), "PaintDark", .008)
    for i in range(6):
        q = i * math.pi / 3 # sloped buttress on every corner
        g.add(loft([(R * 1.0, [(-.05, 0), (.05, 0), (.04, .16), (-.04, .16)]), (R * .88, [(-.06, 0), (.06, 0), (.05, .42), (-.05, .42)]), (R * .7, [(-.06, 0), (.06, 0), (.05, .46), (-.05, .46)])]), WALL, .006, rot=(0, 0, q - math.pi / 2))
        p, t = side(i, R * .865 * IN, .3)
        g.add(box(.5, .05, .11), "Dark", .006, at=p, rot=(-.16, 0, t)) # recessed firing slit
        for k in range(4):
            o = (k - 1.5) * .115; c, s = math.cos(t), math.sin(t); w = R * .895 * IN
            g.add(box(.08, .012, .03), "GlowEngine" if (i * 2 + k) % 5 else "Dark", at=(p[0] / (R * .865 * IN) * w + c * o, p[1] / (R * .865 * IN) * w + s * o, .3), rot=(-.16, 0, t))
        g.add(box(.56, .07, .024), "Steel", .004, at=side(i, R * .9 * IN, .37)[0], rot=(-.5, 0, t)) # brow over it
        g.add(box(.5, .012, .03), "Paint", .003, at=side(i, R * .875 * IN, .465)[0], rot=(0, 0, t)) # team band
        for k in range(5): g.add(box(.02, .02, .09), "Dark", .002, at=[a + b for a, b in zip(side(i, R * .905 * IN, .15)[0], (math.cos(t) * (k - 2) * .05, math.sin(t) * (k - 2) * .05, 0))], rot=(0, 0, t)) # gills
    return g, {}
def deck(): # built at the turret's scale: the game enlarges it with the turret
    g = Group(); k = 1 / 1.9
    g.add(hexslab(R * .9 * k, R * .84 * k, 0, .03), "Steel", .004)
    g.add(hexslab(R * .8 * k, R * .7 * k, .03, .06), "Paint", .005, .02)
    g.add(cyl(.2, .05, 28, .185), "Dark", .005, at=(0, 0, .075)); g.add(cyl(.17, .03, 28), "Steel", .004, at=(0, 0, .11))
    for i in range(6):
        p, t = side(i, R * .8 * k * IN, .05); g.add(box(.2, .012, .04), "PaintDark", .003, at=p, rot=(0, 0, t)); g.add(box(.05, .02, .02), "Lamps" if i % 2 else "Dark", at=(p[0], p[1], .078), rot=(0, 0, t))
    return g, {"turret": (0, 0, .122)}
def shield():
    g = Group()
    for i in range(6):
        q = i * math.pi / 3; c = (math.cos(q) * R * .8, math.sin(q) * R * .8)
        g.add(cyl(.05, .05, 12, .042), "Steel", .004, at=(*c, .025)); g.add(cyl(.018, .2, 10), "Dark", at=(*c, .13))
        for z in (.1, .15, .2): g.add(cyl(.038, .014, 14), "Steel", .002, at=(*c, z))
        g.add(ball(.034), "GlowGrav", at=(*c, .25))
    return g, {}
def tube():
    g = Group(); g.add(cyl(.12, .06, 20, .105), WALL, .006, at=(0, 0, .03)); g.add(cyl(.085, .05, 20), "Steel", .004, at=(0, 0, .06)); g.add(cyl(.068, .056, 20), "Dark", at=(0, 0, .06))
    g.add(cyl(.045, .1, 14, .012), "Paint", at=(0, 0, .1)); g.add(box(.17, .17, .018), "PaintDark", .004, at=(0, -.12, .13), rot=(1.1, 0, 0)); return g, {}
FORT = {"fort_storey": storey, "fort_deck": deck, "fort_shield": shield, "fort_tube": tube}
if __name__ == "__main__":
    PARTS = FORT; bpy.ops.wm.read_factory_settings(use_empty=True)
    objs = build_kit(); size = int(os.environ.get("KIT_SIZE", 1024))
    for v in ("red", "wreck", "yellow"):
        img = bake_kit(objs, v, size); img.filepath_raw = os.path.join(OUT, "fort_%s.png" % v); img.save(); img.pack()
        os.remove(os.path.join(OUT, "kit_%s.png" % v))
    show = [show_material("Kit")] + [show_material(k, glow=GLOW[k]) for k in LIT]
    export_kit(objs, img); os.rename(os.path.join(OUT, "kit.glb"), os.path.join(OUT, "fort.glb"))
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "fort.blend"), compress=True)
    print("FORT", sum(len(o.data.polygons) for o in objs))
