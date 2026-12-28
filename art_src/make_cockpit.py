# Cockpit for the unit camera: an original design that shares the vehicle kit's shapes, paint and wear.
# Run with Blender in the background:  blender -b --python make_cockpit.py   (needs make_kit.py and make_tank.py beside it)
# Measured in metres with the eye at the origin, looking along +y. ScreenL, ScreenC and ScreenR are blank:
# the game draws the instruments on them.
import os, sys
_name, __name__ = __name__, "library" # borrow the kit's helpers without building the kit
exec(compile(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "make_kit.py"), encoding="utf-8").read(), "make_kit.py", "exec"))
__name__ = _name
_kit_color = kind_color
def kind_color(kind, team): # the kit has no glass in here, so its slot holds the gray interior
    return (.075, .083, .097) if kind == "Glass" else _kit_color(kind, team)
GRAY = "Glass"
LIT = ["GlowGrav", "GlowEngine", "Lens", "Lamps"]
V = Vector

def frame(p, q, up=(0, 0, 1)): # matrix with +y along p -> q, starting at p
    y = (V(q) - V(p)).normalized(); x = y.cross(V(up)).normalized(); z = x.cross(y)
    return Matrix.Translation(p) @ Matrix((x, y, z)).transposed().to_4x4()
def beam(g, p, q, w, h, kind="PaintDark", up=(0, 0, 1), bevel=.006, ext=.02): # faceted bar, like a nacelle's section
    n = (V(q) - V(p)).length; o = [(x * w / 2, z * h / 2) for x, z in ((-.6, -1), (.6, -1), (1, -.3), (1, .3), (.6, 1), (-.6, 1), (-1, .3), (-1, -.3))]
    g.add(loft([(-ext, o), (n + ext, o)]), kind, bevel, warp=frame(p, q, up))
    return frame(p, q, up), n
def plate(g, pts, thick, kind, bevel=.006, panel=0, out=None): # flat panel through the points, thickened away from the eye
    bm = bmesh.new(); P = [V(p) for p in pts]; c = sum(P, V()) / len(P)
    n = (P[1] - P[0]).cross(P[2] - P[0]).normalized()
    if n.dot(c) < 0: n = -n
    a = [bm.verts.new(p) for p in P]; b = [bm.verts.new(p + n * thick) for p in P]; k = len(P)
    bm.faces.new(a); bm.faces.new(b[::-1])
    for i in range(k): bm.faces.new((a[i], b[i], b[(i + 1) % k], a[(i + 1) % k]))
    g.add(bm, kind, bevel, panel)
def mirror(p): return (-p[0], p[1], p[2])

# window corners: front sill, front brow, rear sill, rear brow
A, B, C, D = (.64, .96, -.15), (.5, .74, .39), (.86, -.2, -.17), (.64, -.25, .4)

def shell(g):
    for s in (1, -1): # angled corners in the windscreen
        for p, q, r in ((B, (.28, .78, .385), (.523, .79, .27)), (A, (.44, .95, -.13), (.613, .91, -.01))):
            pts = [k if s > 0 else mirror(k) for k in (p, q, r)]
            plate(g, pts, .035, "PaintDark", .004)
            g.add(cyl(.01, .012, 6), "Steel", at=tuple(sum(k[n] for k in pts) / 3 for n in range(3)), rot=FWD)
    for s in (1, -1):
        a, b, c, d = [p if s > 0 else mirror(p) for p in (A, B, C, D)]
        m, n = beam(g, a, b, .075, .1, GRAY, up=(0, -1, 0)) # windscreen pillar
        g.add(box(.016, n * .8, .006), "Paint", .002, at=(0, n / 2, .052), warp=m)
        for i in range(5): g.add(box(.05, .011, .012), "Dark", .002, at=(0, n * .56 + i * .028, .05), warp=m) # gills
        for y in (.1, .9): g.add(cyl(.009, .012, 6), "Steel", at=(0, n * y, .052), warp=m)
        m, n = beam(g, a, c, .1, .09, GRAY) # side sill, with a rail
        g.add(box(.02, n * .96, .012), "Paint", .003, at=(s * -.03, n / 2, .048), warp=m)
        for y in (.3, .62): g.add(cyl(.011, .05, 8), "Steel", at=(s * -.055, n * y, .02), rot=SIDE, warp=m)
        g.add(cyl(.012, n * .34, 10), "Steel", at=(s * -.078, n * .46, .02), rot=FWD, warp=m)
        m, n = beam(g, b, d, .085, .09, GRAY) # roof rail
        g.add(box(.012, n * .9, .01), "Dark", at=(s * -.02, n / 2, -.048), warp=m)
        beam(g, c, d, .12, .12, GRAY, up=(0, 1, 0))
        mid = V(a).lerp(V(c), .56), V(b).lerp(V(d), .6)
        beam(g, mid[0], mid[1], .05, .06, GRAY, up=(0, 1, 0)) # slim bar between the side panes
        # side wall under the sill, down to the floor
        plate(g, [a, c, (s * .8, -.2, -.85), (s * .6, .9, -.85)], .03, GRAY, .004, .05)
        plate(g, [d, (s * .64, -.6, .4), (s * .86, -.6, -.17), c], .03, GRAY, .004, .05)
        plate(g, [c, (s * .86, -.6, -.17), (s * .8, -.6, -.85), (s * .8, -.2, -.85)], .03, GRAY, .004, .05)
    m, n = beam(g, mirror(B), B, .1, .09, GRAY) # brow
    g.add(box(.05, n * .5, .014), "Dark", .004, at=(.03, n / 2, -.045), warp=m)
    for i in range(4): g.add(cyl(.011, .012, 10), "Steel", at=(-.02, n * (.32 + i * .12), -.046), warp=m); g.add(cyl(.0075, .015, 10), "GlowEngine" if i in (0, 3) else "GlowGrav", at=(-.02, n * (.32 + i * .12), -.047), warp=m)
    beam(g, mirror(A), A, .1, .09, GRAY)
    # roof: raised centre spine and two sloping plates
    top = .47
    for s in (1, -1): plate(g, [(s * .5, .74, .4), (s * .2, .74, top), (s * .2, -.5, top), (s * .64, -.5, .4)], .03, GRAY, .004, .04)
    plate(g, [(-.2, .74, top), (.2, .74, top), (.2, -.5, top), (-.2, -.5, top)], .03, "Dark", .004)
    plate(g, [(-.8, -.6, -.85), (.8, -.6, -.85), (.6, .95, -.85), (-.6, .95, -.85)], .03, "Dark", .004, .08) # floor
    plate(g, [(-.62, .93, -.17), (.62, .93, -.17), (.6, .92, -.85), (-.6, .92, -.85)], .03, "Dark", .004, .08) # footwell
    plate(g, [(-.8, -.6, -.85), (.8, -.6, -.85), (.86, -.6, -.17), (.64, -.6, .4), (.2, -.6, top), (-.2, -.6, top), (-.64, -.6, .4), (-.86, -.6, -.17)], .03, GRAY, .004, .1) # bulkhead

def overhead(g): # switch panel in the roof spine
    g.add(box(.3, .34, .05), "Steel", .008, at=(0, .42, .445))
    for i in range(5):
        for k in range(4):
            p = (-.1 + i * .05, .31 + k * .07, .417)
            g.add(box(.024, .036, .006), "Dark", .002, at=p)
            if (i * 3 + k) % 4: g.add(cyl(.004, .024, 6), "Steel", at=(p[0], p[1], .408), rot=(.45 if (i + k) % 2 else -.45, 0, 0))
            else: g.add(box(.016, .026, .006), "GlowEngine" if (i + k) % 3 else "GlowGrav", at=(p[0], p[1], .413))
    for s in (-1, 1): g.add(cyl(.014, .3, 10), "Dark", at=(s * .185, .42, .44), rot=FWD)

# The instrument panel leans back to face the eye. Panel coordinates: x across, y up its face, z towards the eye.
TILT = math.atan2(.1, .21)
def on_panel(x=0): return Matrix.Translation((x, .6, -.265)) @ Matrix.Rotation(math.pi / 2 - TILT, 4, "X")
SCREENS = {"ScreenL": (-.315, .24, .17), "ScreenC": (0, .3, .17), "ScreenR": (.315, .24, .17)}
def turned(x): # the outer screens turn in a little
    return Matrix.Translation((x, .6 - abs(x) * .16, -.265)) @ Matrix.Rotation(-x * .75, 4, "Z") @ Matrix.Rotation(math.pi / 2 - TILT, 4, "X")
def dash(g):
    # hood: a long faceted wedge like the kit's hulls, sweeping out to the windscreen
    hood = lambda y, w, z, d: (y, [(-w, z - d), (w, z - d), (w * 1.03, z - d * .5), (w * .93, z), (w * .3, z + .012), (-w * .3, z + .012), (-w * .93, z), (-w * 1.03, z - d * .5)])
    g.add(loft([hood(.985, .6, -.165, .06), hood(.75, .56, -.15, .06), hood(.6, .5, -.142, .035), hood(.565, .47, -.147, .016)]), "PaintDark", .006, .05)
    for s in (-1, 1):
        for i in range(6): g.add(box(.13, .012, .012), "Dark", .002, at=(s * .3, .72 + i * .03, -.142 - i * .002)) # gills on the hood
        g.add(box(.03, .3, .006), "Paint", .002, at=(s * .1, .78, -.136), rot=(-.05, 0, 0))
    g.add(box(.8, .012, .01), "GlowEngine", at=(0, .575, -.168)) # light strip under the lip
    g.add(box(1.08, .06, .24), "Dark", .008, at=(0, .655, -.29), rot=(-TILT, 0, 0)) # panel body
    for name, (x, w, h) in SCREENS.items():
        m = turned(x)
        for dx, dy, bw, bh in ((0, h / 2 + .011, w + .044, .022), (0, -h / 2 - .011, w + .044, .022), (w / 2 + .011, 0, .022, h), (-w / 2 - .011, 0, .022, h)):
            g.add(box(bw, bh, .026), "Steel", .005, at=(dx, dy, .006), warp=m)
        g.add(box(w + .03, h + .03, .03), "Dark", .004, at=(0, 0, -.022), warp=m)
        for sx in (-1, 1):
            for sy in (-1, 1): g.add(cyl(.0055, .006, 6), "Dark", at=(sx * (w / 2 + .011), sy * (h / 2 + .011), .02), warp=m)
        for i in range(5): # soft keys under each screen
            g.add(box(w * .13, .011, .008), "Paint" if i == 2 else "Dark", .002, at=((i - 2) * w * .19, -h / 2 - .012, .021), warp=m)
    m = on_panel()
    for s in (-1, 1): # lamps between the screens
        for i in range(4):
            g.add(cyl(.008, .012, 10), "Steel", at=(s * .1725, .07 - i * .034, .012), warp=m)
            g.add(cyl(.0055, .015, 10), ["GlowGrav", "GlowEngine", "GlowGrav", "Lens"][i], at=(s * .1725, .07 - i * .034, .013), warp=m)
    lower = Matrix.Translation((0, .5, -.4)) @ Matrix.Rotation(math.pi / 2 - .9, 4, "X") # lower deck: dials and switches
    g.add(box(1.02, .14, .04), GRAY, .008, .02, warp=lower)
    for i in range(11):
        x = -.4 + i * .08
        if i in (0, 1, 9, 10):
            g.add(cyl(.028, .016, 20), "Steel", .002, at=(x, .01, .024), warp=lower); g.add(cyl(.023, .018, 20), "Dark", at=(x, .01, .0245), warp=lower)
            g.add(box(.003, .019, .003), "GlowGrav", at=(x + .004, .016, .035), rot=(0, 0, -.5 + i * .2), warp=lower)
        elif i in (3, 7): g.add(cyl(.017, .024, 12), "Steel", .003, at=(x, .01, .03), warp=lower); g.add(box(.004, .014, .004), "Mark", at=(x, .018, .043), warp=lower)
        else:
            g.add(box(.03, .05, .008), "Dark", .002, at=(x, .01, .022), warp=lower); g.add(cyl(.0045, .034, 6), "Steel", at=(x, .01, .034), rot=(.4 if i % 2 else -.4, 0, 0), warp=lower)

def yoke(g): # twin-grip steering yoke
    c = V((0, .43, -.42)); m = Matrix.Translation(c) @ Matrix.Rotation(.5, 4, "X")
    beam(g, (0, .7, -.7), tuple(c), .05, .05, "Steel", up=(1, 0, 0))
    g.add(body([(.02, .045, .06, .045, -.04, 0, .04), (-.02, .035, .05, .035, -.03, 0, .03)]), "PaintDark", .006, warp=m)
    g.add(cyl(.016, .008, 16), "Lens", at=(0, -.022, 0), rot=FWD, warp=m)
    for s in (-1, 1):
        g.add(box(.12, .024, .03), "Steel", .006, at=(s * .1, 0, .005), rot=(0, s * -.25, 0), warp=m)
        g.add(cyl(.018, .11, 12, .021), "Dark", .004, at=(s * .165, 0, .055), rot=(0, s * -.12, 0), warp=m)
        for i in range(3): g.add(cyl(.0215, .006, 12), "Steel", at=(s * .164, 0, .03 + i * .024), warp=m)
        g.add(box(.045, .04, .03), "PaintDark", .006, at=(s * .158, 0, .12), warp=m); g.add(cyl(.007, .012, 10), "GlowEngine", at=(s * .15, -.02, .125), rot=FWD, warp=m)

def consoles(g):
    for s in (-1, 1):
        prof = lambda y, z: (y, [(s * x, zz) for x, zz in ((.44, -.8), (.8, -.8), (.8, z + .03), (.46, z), (.44, z - .03))][::s])
        g.add(loft([prof(.56, -.34), prof(.3, -.36), prof(-.5, -.4)]), GRAY, .008, .03)
        m = Matrix.Translation((s * .61, .12, -.352)) @ Matrix.Rotation(-.04, 4, "X") @ Matrix.Rotation(s * -.09, 4, "Y")
        g.add(box(.24, .6, .02), "Steel", .005, warp=m)
        for i in range(4): # key pads
            for k in range(3):
                hot = (i * 5 + k * 3 + (s > 0)) % 7
                g.add(box(.034, .026, .014), {0: "GlowEngine", 3: "GlowGrav"}.get(hot, "Dark"), 0 if hot in (0, 3) else .003, at=(-.05 + k * .046, .2 - i * .038, .014), warp=m)
        g.add(box(.05, .2, .012), "Dark", .003, at=(s * -.05, -.08, .012), warp=m) # lever quadrant
        for i in range(2):
            x = s * (-.062 + i * .024)
            g.add(box(.007, .012, .1), "Steel", at=(x, -.05 - i * .05, .055), rot=(-.4 - i * .25, 0, 0), warp=m); g.add(box(.02, .03, .024), "Paint" if i == 0 else "Mark", .005, at=(x, -.028 - i * .036, .1), warp=m)
        for i in range(3): g.add(cyl(.02, .02, 14), "Steel", .003, at=(s * .06, .01 - i * .062, .014), warp=m); g.add(box(.004, .015, .004), "Mark", at=(s * .06, .018 - i * .062, .026), warp=m)
        g.add(box(.18, .09, .03), "Dark", .006, at=(0, -.24, .014), warp=m) # vent
        for i in range(5): g.add(box(.16, .006, .02), "Steel", at=(0, -.272 + i * .016, .026), rot=(.6, 0, 0), warp=m)
        for i in range(3): # conduits along the wall
            q = i * .03; g.add(cyl(.011, .95, 10), ["Dark", "Steel", GRAY][i], at=(s * (.735 - q * .1), .33, -.27 - q), rot=(-math.pi / 2, 0, s * .17))
        for y in (.05, .42, .7): g.add(box(.03, .03, .1), "Steel", .004, at=(s * (.775 - y * .165), y, -.3), rot=(0, 0, s * .17))

def build():
    sc = bpy.context.scene
    for o in list(bpy.data.objects): bpy.data.objects.remove(o, do_unlink=True)
    g = Group()
    for fn in (shell, overhead, dash, yoke, consoles): fn(g)
    me = bpy.data.meshes.new("Cockpit"); g.bm.to_mesh(me); g.bm.free()
    o = bpy.data.objects.new("Cockpit", me); sc.collection.objects.link(o)
    for k in KINDS: me.materials.append(bake_material(k))
    me.shade_smooth(); me.set_sharp_from_angle(angle=.6); o.modifiers.new("Normals", "WEIGHTED_NORMAL").keep_sharp = True
    pick([o]); bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=1.15, island_margin=.0012); bpy.ops.object.mode_set(mode="OBJECT")
    for name, (x, w, h) in SCREENS.items():
        s = bpy.data.meshes.new(name); m = turned(x)
        s.from_pydata([m @ V(p) for p in ((-w/2, -h/2, -.002), (w/2, -h/2, -.002), (w/2, h/2, -.002), (-w/2, h/2, -.002))], [], [(0, 1, 2, 3)])
        uv = s.uv_layers.new(name="UVMap")
        for i, p in enumerate(((0, 0), (1, 0), (1, 1), (0, 1))): uv.data[i].uv = p
        so = bpy.data.objects.new(name, s); sc.collection.objects.link(so); s.materials.append(show_material("Screen", glow=(.02, .1, .13)))
    return o
def bake_cockpit(o, team, size):
    sc = bpy.context.scene; sc.render.engine = "CYCLES"; sc.cycles.samples = 16; sc.cycles.use_denoising = False
    img = bpy.data.images.new("cockpit_" + team, size, size)
    for k in KINDS:
        t = bpy.data.materials["Bake" + k].node_tree
        t.nodes["Base"].outputs[0].default_value = (*kind_color(k, team), 1); t.nodes["Target"].image = img; t.nodes.active = t.nodes["Target"]
    pick([o]); bpy.ops.object.bake(type="EMIT", use_clear=True, margin=3)
    img.filepath_raw = os.path.join(OUT, "cockpit_%s.png" % team); img.file_format = "PNG"; img.save(); img.pack()
    return img
def export(o, img):
    me = o.data; idx = [0 if p.material_index < len(SOLIDS) else p.material_index - len(SOLIDS) + 1 for p in me.polygons]
    order = KINDS[len(SOLIDS):]
    me.materials.clear(); [me.materials.append(m) for m in [show_material("Kit")] + [show_material(k, glow=GLOW[k]) for k in order]]; me.polygons.foreach_set("material_index", idx)
    pick([o] + [bpy.data.objects[n] for n in SCREENS])
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "cockpit.glb"), export_format="GLB", use_selection=True, export_apply=True, export_materials="EXPORT", export_yup=True, export_animations=False)
    show_material("Kit", img)
if __name__ == "__main__":
    bpy.ops.wm.read_factory_settings(use_empty=True)
    o = build(); size = int(os.environ.get("KIT_SIZE", 2048))
    for team in ("red", "yellow"): img = bake_cockpit(o, team, size)
    export(o, img)
    sc = bpy.context.scene; cam = bpy.data.objects.new("Eye", bpy.data.cameras.new("Eye")); sc.collection.objects.link(cam); sc.camera = cam
    cam.data.sensor_fit = "VERTICAL"; cam.data.angle = 1.08; cam.data.clip_start = .01; cam.rotation_euler = (math.pi / 2, 0, 0)
    for at, col in (((0, .3, .3), (1, .95, .85)), ((0, .4, -.2), (.6, .8, 1))):
        l = bpy.data.objects.new("Light", bpy.data.lights.new("Light", "POINT")); l.data.energy = 6; l.data.color = col; l.location = at; sc.collection.objects.link(l)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "cockpit.blend"), compress=True)
    print("COCKPIT", len(o.data.polygons), "polygons")
    if os.environ.get("PREVIEW"):
        sc.cycles.samples = 24; sc.render.resolution_x, sc.render.resolution_y = 960, 600; sc.view_settings.view_transform = "Standard"
        for i, r in enumerate(((0, 0), (-.35, 0), (0, .75), (.4, 0))):
            cam.rotation_euler = (math.pi / 2 + r[0], 0, r[1]); sc.render.filepath = os.path.join(OUT, "p%d.png" % i); bpy.ops.render.render(write_still=True)
