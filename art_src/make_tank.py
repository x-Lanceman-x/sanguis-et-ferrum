# Original heavy grav tank for Sanguis et Ferrum. Run inside Blender; builds everything in its own scene.
# exec(open(path).read()); then build(), bake("yellow"), bake("red"), bake("wreck"), finish()
import bpy, bmesh, math, random, os
from mathutils import Vector, Matrix
OUT = os.path.join(os.path.expanduser("~"), "Documents", "CenturionTank")
SCENE = "GravTank"
KINDS = ["Paint", "PaintDark", "Steel", "Dark", "Mark"]
PAINTS = {"yellow": (.645, .413, .045), "red": (.445, .045, .033), "wreck": (.05, .042, .037)}
GLOW = {"GlowGrav": (.11, .69, 1), "GlowEngine": (1, .32, .045), "Lamps": (1, .92, .63), "Lens": (1, .04, .15)}
SOLID = ["Hull", "Turret", "Gun"]

def kind_color(kind, variant):
    p = PAINTS[variant]; w = variant == "wreck"
    return {"Paint": p, "PaintDark": tuple(c * .42 for c in p), "Steel": (.07, .06, .055) if w else (.16, .17, .185),
            "Dark": (.012, .012, .012) if w else (.022, .024, .027), "Mark": (.1, .09, .08) if w else (.72, .7, .64)}[kind]

# ---------- geometry ----------
class Group:
    def __init__(self): self.bm = bmesh.new()
    def add(self, bm, kind, bevel=0.0, panel=0.0, at=(0, 0, 0), rot=(0, 0, 0), warp=None):
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        if bevel:
            sharp = [e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0) > .4]
            bmesh.ops.bevel(bm, geom=sharp, offset=bevel, segments=2, profile=.5, affect="EDGES", clamp_overlap=True)
        if panel: # cut a groove inside every large face
            for f in [f for f in bm.faces if f.calc_area() > panel]:
                bmesh.ops.inset_individual(bm, faces=[f], thickness=.013, use_even_offset=True)
                bmesh.ops.inset_individual(bm, faces=[f], thickness=.004, depth=-.006, use_even_offset=True)
                bmesh.ops.inset_individual(bm, faces=[f], thickness=.004, depth=.006, use_even_offset=True)
        from mathutils import Euler
        m = Matrix.Translation(at) @ Euler(rot).to_matrix().to_4x4()
        if warp: m = warp @ m
        bm.transform(m)
        for f in bm.faces: f.material_index = KINDS.index(kind) if kind in KINDS else 0
        me = bpy.data.meshes.new("tmp"); bm.to_mesh(me); bm.free()
        self.bm.from_mesh(me); bpy.data.meshes.remove(me)

def slab(low, high, z0, z1):
    bm = bmesh.new()
    a = [bm.verts.new((x, y, z0)) for x, y in low]; b = [bm.verts.new((x, y, z1)) for x, y in high]
    n = len(a)
    bm.faces.new(a[::-1]); bm.faces.new(b)
    for i in range(n): bm.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]))
    return bm
def box(x, y, z):
    p = [(-x/2, -y/2), (x/2, -y/2), (x/2, y/2), (-x/2, y/2)]
    return slab(p, p, -z/2, z/2)
def cyl(r, length, n=16, r2=None): # along z
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=n, radius1=r, radius2=r if r2 is None else r2, depth=length)
    return bm
def ball(r):
    bm = bmesh.new(); bmesh.ops.create_uvsphere(bm, u_segments=14, v_segments=9, radius=r); return bm
def scaled(p, s, dy=0): return [(x * s, y * s + dy) for x, y in p]
FWD = (-math.pi / 2, 0, 0) # turns a z cylinder to point forward (+y)

def model(wreck):
    rng = random.Random(4)
    G = {k: Group() for k in SOLID + list(GLOW)}
    H, T, N = G["Hull"], G["Turret"], G["Gun"]
    # --- hull ---
    tub = [(-.24, -.5), (.24, -.5), (.31, -.42), (.31, .38), (.24, .5), (-.24, .5), (-.31, .38), (-.31, -.42)]
    H.add(slab(scaled(tub, .86), tub, .02, .15), "PaintDark", .008)
    deck = [(-.21, -.44), (.21, -.44), (.27, -.38), (.27, .2), (.2, .27), (-.2, .27), (-.27, .2), (-.27, -.38)]
    H.add(slab(tub, deck, .15, .32), "Paint", .012, .02)
    slope = math.atan2(.17, .23)
    for row in range(2): # armour blocks on the nose
        for col in range(4):
            if wreck and rng.random() < .4: continue
            k = .28 + row * .42
            H.add(box(.088, .085, .03), "Paint", .006, at=(-.147 + col * .098, .5 - .23 * k, .15 + .17 * k + .012), rot=(-slope, 0, 0))
    for s in (-1, 1): # bolted side plates
        for i in range(3):
            if wreck and s > 0 and i == 1: continue
            y = -.24 + i * .22
            H.add(box(.035, .2, .15), "Paint", .007, .015, at=(s * .315, y, .215), rot=(0, s * -.18, 0))
            for by in (-.075, .075):
                for bz in (-.05, .05): H.add(cyl(.007, .01, 6), "Steel", at=(s * (.337 - bz * .18), y + by, .215 + bz), rot=(0, math.pi / 2, 0))
        H.add(box(.09, .05, .06), "Dark", .006, at=(s * .17, .5, .13)) # lamp housing
        G["Lamps"].add(box(.06, .01, .03), "Paint", at=(s * .17, .528, .132))
        H.add(cyl(.018, .05, 8), "Steel", at=(s * .07, .5, .075), rot=FWD) # tow lugs
    H.add(cyl(.27, .035, 28), "Dark", .004, at=(0, -.06, .33)) # turret ring
    # engine deck and exhausts
    H.add(box(.36, .16, .02), "Dark", .004, at=(0, -.37, .322))
    for i in range(7): H.add(box(.34, .008, .022), "Steel", at=(0, -.435 + i * .0215, .334), rot=(.5, 0, 0))
    for s in (-1, 1):
        H.add(box(.17, .09, .12), "Dark", .01, at=(s * .11, -.52, .2))
        H.add(box(.13, .03, .075), "Steel", .006, at=(s * .11, -.565, .2))
        for i in range(3): G["GlowEngine"].add(box(.11, .008, .013), "Paint", at=(s * .11, -.583, .177 + i * .023))
    # --- grav pods, each carried on a strut ---
    pod = [(-.075, -.23), (.075, -.23), (.125, -.17), (.125, .17), (.075, .23), (-.075, .23), (-.125, .17), (-.125, -.17)]
    for s in (-1, 1):
        for f in (-1, 1):
            c = Vector((s * .47, f * .27, 0)); w = None
            if wreck and s > 0 and f > 0: # one pod torn off and lying beside the hull
                w = Matrix.Translation((.2, .17, .1)) @ Matrix.Translation(c) @ Matrix.Rotation(.9, 4, "Z") @ Matrix.Rotation(1.1, 4, "Y") @ Matrix.Translation(-c)
            H.add(box(.16, .13, .06), "Steel", .008, at=(s * .32, f * .27, .1))
            H.add(cyl(.03, .1, 10), "Dark", at=(s * .34, f * .27, .1), rot=(0, math.pi / 2, 0))
            H.add(slab(scaled(pod, .9), pod, .0, .05), "Dark", .005, at=c, warp=w)
            H.add(slab(pod, scaled(pod, .98), .05, .13), "Paint", .009, .012, at=c, warp=w)
            H.add(slab(scaled(pod, .98), scaled(pod, .68), .13, .185), "Paint", .009, .012, at=c, warp=w)
            H.add(cyl(.085, .012, 20), "Steel", at=c + Vector((0, 0, -.004)), warp=w)
            for i in range(3): H.add(box(.014, .07, .034), "Dark", .002, at=c + Vector((s * .126, -.1 + i * .1, .09)), warp=w)
            G["GlowGrav"].add(cyl(.07, .012, 20), "Paint", at=c + Vector((0, 0, -.01)))
            if f < 0 and not (wreck and s < 0): # TVLG launcher on each rear pod
                b = c + Vector((0, 0, .245))
                H.add(box(.19, .3, .13), "Paint", .01, .02, at=b)
                H.add(box(.165, .02, .105), "Dark", .003, at=b + Vector((0, .15, 0)))
                H.add(box(.196, .025, .136), "Mark", .004, at=b + Vector((0, -.07, 0)))
                for x in (-.04, .04):
                    for z in (-.025, .025):
                        H.add(cyl(.022, .02, 12), "Steel", at=b + Vector((x, .163, z)), rot=FWD)
                        H.add(cyl(.016, .022, 12), "Dark", at=b + Vector((x, .164, z)), rot=FWD)
    # --- turret, origin on the ring ---
    foot = [(-.2, -.26), (.2, -.26), (.3, -.14), (.3, .1), (.16, .28), (-.16, .28), (-.3, .1), (-.3, -.14)]
    T.add(slab(scaled(foot, .92), foot, .01, .07), "PaintDark", .006)
    T.add(slab(foot, scaled(foot, .8, -.015), .07, .21), "Paint", .012, .02)
    for s in (-1, 1): # thick cheek armour
        a = math.atan2(.14, .18)
        T.add(box(.21, .045, .11), "Paint", .009, .015, at=(s * .225, .19, .118), rot=(0, 0, s * -.9))
    T.add(box(.38, .13, .11), "PaintDark", .01, .015, at=(0, -.315, .125)) # bustle
    for x in (-.19, 0, .19): T.add(cyl(.006, .13, 6), "Steel", at=(x, -.39, .13))
    for z in (.075, .13, .19): T.add(cyl(.006, .39, 6), "Steel", at=(0, -.39, z), rot=(0, math.pi / 2, 0))
    for x, y, r in ((.11, -.02, .065), (-.1, -.1, .05)): # hatches and periscopes
        T.add(cyl(r + .012, .022, 20), "Steel", .003, at=(x, y, .218))
        T.add(cyl(r, .03, 20), "Paint", .006, at=(x, y, .226))
        for i in range(5):
            q = math.pi * (.1 + i * .2)
            T.add(box(.022, .014, .022), "Dark", .002, at=(x + math.cos(q) * (r + .02), y + math.sin(q) * (r + .02), .222), rot=(0, 0, q + math.pi / 2))
    T.add(box(.085, .26, .085), "PaintDark", .01, .01, at=(-.335, .08, .15)) # laser housing
    T.add(cyl(.032, .04, 14), "Steel", .003, at=(-.335, .215, .15), rot=FWD)
    G["Lens"].add(cyl(.024, .01, 14), "Paint", at=(-.335, .237, .15), rot=FWD)
    T.add(cyl(.05, .04, 16), "Steel", .004, at=(.12, -.19, .225)) # Vulcan
    T.add(ball(.045), "PaintDark", at=(.12, -.19, .268))
    for i in range(6):
        q = i * math.pi / 3
        T.add(cyl(.006, .12, 6), "Dark", at=(.12 + math.cos(q) * .014, -.11, .275 + math.sin(q) * .014), rot=FWD)
    T.add(cyl(.024, .012, 12), "Steel", at=(.12, -.075, .275), rot=FWD)
    for s in (-1, 1): # smoke dischargers
        for i in range(3): T.add(cyl(.014, .05, 8), "Dark", at=(s * (.262 - i * .012), -.13 - i * .034, .175), rot=(0, s * .9, 0))
    T.add(cyl(.004, .34, 6, .002), "Dark", at=(-.17, -.24, .37)); T.add(cyl(.004, .24, 6, .002), "Dark", at=(.18, -.24, .32))
    T.add(box(.03, .12, .004), "Mark", at=(0, -.12, .2115))
    # --- gun, origin at the mantlet, so it can recoil along y ---
    T.add(box(.2, .1, .125), "PaintDark", .014, at=(.01, .29, .125))
    N.add(cyl(.05, .17, 18), "Paint", .006, at=(0, .1, 0), rot=FWD)
    N.add(cyl(.037, .28, 18), "Steel", at=(0, .28, 0), rot=FWD)
    N.add(cyl(.047, .05, 18), "Dark", .005, at=(0, .43, 0), rot=FWD)
    N.add(cyl(.027, .004, 14), "Dark", at=(0, .456, 0), rot=FWD)
    N.add(cyl(.016, .3, 10), "Steel", at=(.075, .15, -.01), rot=FWD) # 50 mm
    N.add(cyl(.021, .03, 10), "Dark", at=(.075, .3, -.01), rot=FWD)
    if wreck:
        for v in H.bm.verts: # buckled plates around the hit
            d = (v.co - Vector((.1, .1, .3))).length
            if d < .4: v.co += Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1.6, .4))) * .009 * (1 - d / .4)
    return G

# ---------- materials ----------
def bake_material(kind):
    name = "Bake" + kind
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True; m.use_fake_user = True
    t = m.node_tree; t.nodes.clear(); L = t.links.new
    def node(type, **kw):
        n = t.nodes.new(type)
        for k, v in kw.items(): setattr(n, k, v)
        return n
    rgb = node("ShaderNodeRGB", name="Base", label="Base")
    pos = node("ShaderNodeTexCoord").outputs["Object"]
    def noise(scale, lo, hi, to0, to1):
        n = node("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = scale; n.inputs["Detail"].default_value = 5; L(pos, n.inputs["Vector"])
        r = node("ShaderNodeMapRange"); L(n.outputs[0], r.inputs["Value"])
        for k, v in zip(("From Min", "From Max", "To Min", "To Max"), (lo, hi, to0, to1)): r.inputs[k].default_value = v
        return r.outputs[0]
    def math_(op, a, b=None):
        n = node("ShaderNodeMath", operation=op, use_clamp=op != "SUBTRACT")
        for i, v in enumerate((a, b)):
            if v is None: continue
            if isinstance(v, (int, float)): n.inputs[i].default_value = v
            else: L(v, n.inputs[i])
        return n.outputs[0]
    ao = node("ShaderNodeAmbientOcclusion", samples=8); ao.inputs["Distance"].default_value = .09
    dirt = node("ShaderNodeMapRange"); L(ao.outputs["AO"], dirt.inputs["Value"])
    dirt.inputs["From Min"].default_value = .15; dirt.inputs["From Max"].default_value = .85; dirt.inputs["To Min"].default_value = .28
    bev = node("ShaderNodeBevel", samples=6); bev.inputs["Radius"].default_value = .012
    geo = node("ShaderNodeNewGeometry")
    dot = node("ShaderNodeVectorMath", operation="DOT_PRODUCT"); L(bev.outputs[0], dot.inputs[0]); L(geo.outputs["Normal"], dot.inputs[1])
    edge = node("ShaderNodeMapRange"); L(math_("SUBTRACT", 1.0, dot.outputs["Value"]), edge.inputs["Value"])
    edge.inputs["From Min"].default_value = .004; edge.inputs["From Max"].default_value = .05
    wear = math_("MULTIPLY", edge.outputs[0], noise(26, .42, .56, 0, 1))
    chips = noise(38, .67, .70, 0, .8)
    def mix(fac, a, b, blend="MIX"):
        n = node("ShaderNodeMix", data_type="RGBA", blend_type=blend)
        s = {"f": n.inputs[0], "a": n.inputs[6], "b": n.inputs[7]}
        for k, v in (("f", fac), ("a", a), ("b", b)):
            if isinstance(v, (int, float, tuple)): s[k].default_value = v
            else: L(v, s[k])
        return n.outputs[2]
    metal = (.3, .29, .28, 1)
    col = rgb.outputs[0]
    if kind.startswith("Paint") or kind == "Mark": col = mix(chips, col, metal)
    col = mix(wear, col, metal if kind != "Dark" else (.1, .1, .1, 1))
    shade = math_("MULTIPLY", dirt.outputs[0], noise(7, .3, .7, .72, 1))
    comb = node("ShaderNodeCombineColor"); [L(shade, comb.inputs[i]) for i in range(3)]
    col = mix(1.0, col, comb.outputs[0], "MULTIPLY")
    em = node("ShaderNodeEmission"); L(col, em.inputs[0])
    out = node("ShaderNodeOutputMaterial"); L(em.outputs[0], out.inputs[0])
    node("ShaderNodeTexImage", name="Target")
    return m

def show_material(name, image=None, glow=None):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True; t = m.node_tree; t.nodes.clear()
    p = t.nodes.new("ShaderNodeBsdfPrincipled"); o = t.nodes.new("ShaderNodeOutputMaterial"); t.links.new(p.outputs[0], o.inputs[0])
    p.inputs["Roughness"].default_value = .62; p.inputs["Metallic"].default_value = .25
    if image:
        i = t.nodes.new("ShaderNodeTexImage"); i.image = image; t.links.new(i.outputs[0], p.inputs["Base Color"])
    if glow:
        p.inputs["Emission Color"].default_value = (*glow, 1); p.inputs["Emission Strength"].default_value = 4
    return m

# ---------- steps ----------
def objs(prefix): return [bpy.data.objects[prefix + n] for n in SOLID]
def pick(items):
    bpy.context.view_layer.update()
    for o in bpy.context.view_layer.objects:
        if o: o.select_set(False)
    for o in items: o.select_set(True)
    bpy.context.view_layer.objects.active = items[0]

def build():
    old = bpy.data.scenes.get(SCENE)
    if old: # rebuild only our own scene
        for o in list(old.objects): bpy.data.objects.remove(o, do_unlink=True)
    sc = old or bpy.data.scenes.new(SCENE)
    bpy.context.window.scene = sc
    mats = [bake_material(k) for k in KINDS]
    for prefix, wreck in (("", False), ("Wreck", True)):
        root = bpy.data.objects.new(prefix + "Tank", None); sc.collection.objects.link(root); root["tank"] = True
        made = {}
        for name, g in model(wreck).items():
            if wreck and name in GLOW: g.bm.free(); continue
            me = bpy.data.meshes.new(prefix + name); g.bm.to_mesh(me); g.bm.free()
            o = bpy.data.objects.new(prefix + name, me); sc.collection.objects.link(o); made[name] = o
            for m in (mats if name in SOLID else [show_material(name, glow=GLOW[name])]): me.materials.append(m)
            me.shade_smooth()
            o.modifiers.new("Normals", "WEIGHTED_NORMAL").keep_sharp = True
            me.set_sharp_from_angle(angle=.7)
            o.parent = root
        made["Turret"].location = (0, -.06, .34)
        made["Gun"].parent = made["Turret"]; made["Gun"].location = (.01, .31, .125)
        if not wreck: made["Lens"].parent = made["Turret"]
        else:
            made["Turret"].location = (-.05, -.1, .345); made["Turret"].rotation_euler = (.1, -.13, .5)
            made["Gun"].rotation_euler = (-.16, 0, 0)
        pick(objs(prefix))
        bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.uv.smart_project(angle_limit=1.15, island_margin=.002)
        bpy.ops.object.mode_set(mode="OBJECT")
        root.location.x = 1.7 if wreck else 0
    return {o.name: len(o.data.polygons) for o in sc.objects if o.type == "MESH"}

def bake(variant, size=1024):
    sc = bpy.data.scenes[SCENE]; bpy.context.window.scene = sc
    sc.render.engine = "CYCLES"; sc.cycles.samples = 16; sc.cycles.use_denoising = False
    name = "tank_" + variant
    img = bpy.data.images.get(name) or bpy.data.images.new(name, size, size)
    img.generated_color = (.03, .03, .03, 1)
    items = objs("Wreck" if variant == "wreck" else "")
    for o in items:
        for i, k in enumerate(KINDS): o.data.materials[i] = bpy.data.materials["Bake" + k]
    for k in KINDS:
        t = bpy.data.materials["Bake" + k].node_tree
        t.nodes["Base"].outputs[0].default_value = (*kind_color(k, variant), 1)
        t.nodes["Target"].image = img; t.nodes.active = t.nodes["Target"]
    pick(items)
    bpy.ops.object.bake(type="EMIT", use_clear=True, margin=4)
    img.filepath_raw = os.path.join(OUT, name + ".png"); img.file_format = "PNG"; img.save(); img.pack()
    show = show_material("Show_" + variant, img)
    for o in items:
        for i in range(len(KINDS)): o.data.materials[i] = show
    return os.path.getsize(img.filepath_raw)

def finish():
    sc = bpy.data.scenes[SCENE]; bpy.context.window.scene = sc
    sc.render.engine = "BLENDER_EEVEE"
    for prefix, file in (("", "tank.glb"), ("Wreck", "tank_wreck.glb")):
        root = bpy.data.objects[prefix + "Tank"]; x = root.location.x; root.location.x = 0
        bpy.context.view_layer.update()
        pick([root] + list(root.children_recursive))
        bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, file), export_format="GLB", use_selection=True, use_active_scene=True, export_apply=True, export_materials="NONE", export_yup=True, export_animations=False)
        root.location.x = x
    return os.listdir(OUT)

def stage(): # simple light and camera for previews
    sc = bpy.data.scenes[SCENE]
    if "PreviewCam" not in sc.objects:
        cam = bpy.data.objects.new("PreviewCam", bpy.data.cameras.new("PreviewCam")); sc.collection.objects.link(cam); sc.camera = cam; cam.data.lens = 60
        sun = bpy.data.objects.new("PreviewSun", bpy.data.lights.new("PreviewSun", "SUN")); sun.data.energy = 4; sun.rotation_euler = (.7, .2, .9); sc.collection.objects.link(sun)
        sc.world = bpy.data.worlds.get("PreviewWorld") or bpy.data.worlds.new("PreviewWorld"); sc.world.use_nodes = True
        bg = sc.world.node_tree.nodes.get("Background")
        if bg: bg.inputs[0].default_value = (.35, .42, .52, 1); bg.inputs[1].default_value = .7
def shot(name, eye, look):
    sc = bpy.data.scenes[SCENE]; stage(); c = sc.camera
    c.location = eye; c.rotation_euler = (Vector(look) - Vector(eye)).to_track_quat("-Z", "Y").to_euler()
    sc.render.resolution_x, sc.render.resolution_y = 960, 620; sc.view_settings.view_transform = "Standard"
    sc.render.filepath = os.path.join(OUT, name); bpy.ops.render.render(write_still=True)
