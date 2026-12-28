# Builds data/vehicles.json from the Legatus vehicle designs (GPLv2) and the kit looks chosen below.
# and adds the ground vehicles in tools/ground_vehicles.json (stats from the Centurion Vehicle Briefing).
# Usage: python make_vehicles.py <folder with the Legatus design .xml files> <ground_vehicles.json> <output file>
import glob, json, os, re, sys, collections
SRC, GROUND, OUT = sys.argv[1:4]
# Hull outlines copied from art_src/make_kit.py: (y, wb, wm, wt, z0, zm, z1). Used to sit hull weapons on the shoulders.
HULLS = {
 "hull_scout": ([(.5,.05,.1,.045,.07,.1,.12),(.17,.16,.25,.12,.02,.11,.2),(-.22,.18,.28,.14,.02,.12,.22),(-.44,.12,.2,.1,.05,.12,.19)], -.14),
 "hull_lance": ([(.68,.03,.07,.03,.06,.085,.1),(.3,.12,.2,.09,.02,.1,.175),(-.2,.16,.25,.12,.02,.11,.205),(-.52,.1,.17,.08,.05,.11,.18)], -.26),
 "hull_medium": ([(.6,.09,.17,.08,.06,.1,.13),(.27,.21,.32,.17,.02,.13,.24),(-.25,.23,.35,.19,.02,.14,.27),(-.53,.17,.28,.14,.05,.15,.23)], -.24),
 "hull_heavy": ([(.66,.15,.25,.13,.06,.11,.16),(.36,.27,.4,.22,.01,.15,.29),(-.3,.3,.44,.26,.01,.17,.33),(-.6,.24,.37,.2,.04,.18,.29)], -.3),
 "hull_carrier": ([(.62,.12,.21,.1,.07,.13,.16),(.24,.24,.34,.2,.02,.17,.33),(-.48,.26,.36,.22,.02,.19,.38),(-.6,.24,.33,.2,.04,.19,.36)], -.02),
 "hull_ground_light": ([(.48,.12,.21,.1,.11,.16,.18),(.18,.14,.27,.15,.08,.18,.27),(-.3,.14,.28,.17,.08,.18,.29),(-.44,.12,.24,.14,.11,.18,.26)], -.2),
 "hull_ground_medium": ([(.6,.15,.28,.14,.13,.19,.22),(.26,.18,.36,.2,.08,.21,.32),(-.42,.18,.37,.22,.08,.21,.34),(-.55,.15,.33,.18,.12,.21,.31)], -.26),
 "hull_ground_heavy": ([(.66,.19,.35,.19,.14,.21,.26),(.34,.22,.43,.26,.08,.23,.37),(-.46,.22,.44,.28,.08,.23,.4),(-.62,.19,.39,.23,.12,.23,.36)], -.3),
 "hull_ground_carrier": ([(.6,.15,.27,.13,.13,.2,.24),(.3,.18,.35,.22,.08,.22,.4),(-.46,.18,.36,.24,.08,.23,.44),(-.56,.17,.33,.22,.12,.23,.42)], 0)}
# name: hull, lift, engine, turret, extra fittings
S, L, M, H, C = "hull_scout", "hull_lance", "hull_medium", "hull_heavy", "hull_carrier"
LOOK = {
 "Aeneas": (M, "nacelle_small", "engine_twin", "turret_small", {"fin": "fin"}),
 "Alcibiades": (S, "nacelle_medium", "engine_twin", "turret_dome", {"deck": "sensor_mast"}),
 "Augustus": (H, "nacelle_large", "engine_triple", "turret_large", {"turret/mast": "sensor_mast"}),
 "Bakh Matha": (H, "nacelle_medium", "engine_twin", "turret_large", {"fin": "fin", "turret/mast": "sensor_dish"}),
 "Bata Revo (Wolverine)": (C, "nacelle_small", "engine_twin", "turret_small", {"deck": "intake"}),
 "Bit Nak Val (Catapult)": (M, "nacelle_large", "engine_twin", "turret_medium", {"deck": "stowage"}),
 "Chktal Nor (Graceful Death)": (L, "nacelle_medium", "engine_twin", "turret_missile", {"fin": "fin"}),
 "Constructor": (M, "skid", "engine_twin", "turret_medium", {"deck": "stowage"}),
 "Crusader": (H, "nacelle_large", "engine_triple", "turret_large", {"fin": "fin", "turret/mast": "sensor_mast"}),
 "Deliverer": (H, "skid", "engine_triple", "turret_medium", {"deck": "intake", "turret/mast": "sensor_mast"}),
 "Dominator": (M, "nacelle_large", "engine_triple", "turret_medium", {"fin": "fin"}),
 "Eliminator": (H, "nacelle_medium", "engine_single", "turret_large", {"deck": "stowage"}),
 "Ferox Rex": (H, "skid", "engine_triple", "turret_large", {"fin": "fin"}),
 "Horatius": (C, "nacelle_large", "engine_twin", "turret_medium", {"deck": "stowage"}),
 "Hydarnis": (C, "nacelle_medium", "engine_twin", "turret_medium", {"fin": "fin"}),
 "Hypaspis": (C, "nacelle_medium", "engine_twin", "turret_dome", {"turret/mast": "sensor_dish"}),
 "Labienus": (M, "nacelle_medium", "engine_single", "turret_medium", {"fin": "fin", "turret/mast": "sensor_dish"}),
 "Liberator": (M, "nacelle_medium", "engine_twin", "turret_medium", {"turret/mast": "sensor_mast"}),
 "Lupis": (C, "nacelle_small", "engine_single", "turret_dome", {"deck": "stowage"}),
 "Nah Tikal (Viper)": (S, "nacelle_small", "engine_single", "turret_small", {"fin": "fin"}),
 "Nisus": (L, "nacelle_small", "engine_twin", "turret_small", {"deck": "intake"}),
 "Octavian": (H, "nacelle_large", "engine_twin", "turret_medium", {"turret/mast": "sensor_dish"}),
 "Pallas": (M, "skid", "engine_triple", "turret_dome", {"fin": "fin"}),
 "Remus": (C, "skid", "engine_twin", "turret_missile", {"deck": "stowage"}),
 "Romulus": (C, "nacelle_medium", "engine_single", "turret_medium", {"turret/mast": "sensor_mast"}),
 "Scorpion": (L, "nacelle_large", "engine_twin", "turret_medium", {"turret/mast": "sensor_mast"}),
 "Seeker": (L, "nacelle_medium", "engine_triple", "turret_dome", {"fin": "fin", "deck": "sensor_mast"}),
 "Spartius": (C, "nacelle_large", "engine_triple", "turret_medium", {"fin": "fin"}),
 "Trajan": (H, "nacelle_medium", "engine_triple", "turret_large", {"deck": "intake"}),
 "Vespasian": (S, "nacelle_medium", "engine_triple", "turret_medium", {}),
 "Vindicator": (S, "skid", "engine_twin", "turret_small", {"fin": "fin", "deck": "sensor_dish"})}
# Ground vehicles: hull, running gear, engine or ramp, turret, extra fittings
GL, GM, GH, GC = "hull_ground_light", "hull_ground_medium", "hull_ground_heavy", "hull_ground_carrier"
GROUND_LOOK = {
 "Clodius": (GL, "track_short", "rear_ramp", "turret_small", {"fin": "smoke_launcher"}),
 "Hasta": (GL, "wheel_small", "engine_single", "turret_small", {"deck": "stowage"}),
 "Jupiter": (GL, "track_short", "engine_twin", "turret_dome", {"turret/mast": "sensor_dish"}),
 "Cyclone": (GL, "wheel_large", "engine_twin", "turret_small", {"deck": "intake"}),
 "Whirlwind": (GL, "wheel_large", "engine_twin", "turret_missile", {"deck": "intake"}),
 "Scamp": (GM, "wheel_small", "engine_single", "turret_small", {"turret/mast": "sensor_mast"}),
 "Aclys": (GC, "wheel_large", "rear_ramp", "turret_missile", {"deck": "stowage"}),
 "Kershaw": (GM, "track_long", "engine_single", "turret_large", {"deck": "stowage"}),
 "Vindicta": (GL, "wheel_large", "rear_ramp", "turret_dome", {"fin": "smoke_launcher"}),
 "Agitator": (GM, "track_long", "engine_twin", "turret_medium", {"turret/mast": "sensor_mast"}),
 "Fauchard": (GC, "track_long", "rear_ramp", "turret_medium", {"deck": "intake"}),
 "Harasser": (GC, "track_long", "rear_ramp", "turret_small", {"fin": "smoke_launcher"}),
 "Jaguar": (GC, "track_short", "rear_ramp", "turret_medium", {"turret/mast": "sensor_dish"}),
 "Pilus / Activator": (GC, "wheel_large", "rear_ramp", "turret_small", {"deck": "sensor_mast"}),
 "Cestus": (GH, "track_long", "engine_triple", "turret_medium", {"deck": "intake"}),
 "Crassus": (GH, "track_wide", "engine_twin", "turret_large", {"deck": "stowage"}),
 "Reginus": (GH, "track_wide", "engine_single", "turret_medium", {"fin": "smoke_launcher"}),
 "Stratos": (GM, "track_wide", "engine_twin", "turret_missile", {"deck": "sensor_dish"}),
 "Halberd": (GC, "track_wide", "rear_ramp", "turret_dome", {"deck": "intake"}),
 "Procurator": (GH, "track_wide", "engine_single", "turret_small", {"turret/mast": "sensor_mast", "deck": "stowage"}),
 "Sterling": (GH, "track_long", "engine_triple", "turret_large", {"turret/mast": "sensor_mast"})}
PART = {"1.5/1 Laser": "laser_15", "1.5/2 Laser": "laser_15", "1.5/3 Laser": "laser_15", "25mm": "gun_25", "50mm": "gun_50", "100mm": "gun_100", "150mm": "gun_150", "200mm": "gun_200", "1.5/4 Laser": "laser_15", "1.5/5 Laser": "laser_15", "1.5/6 Laser": "laser_30",
 "3/6 Laser": "laser_30", "5/6 Laser": "laser_50", "7.5/6 Laser": "laser_75", "AP Laser": "laser_ap", "MDC-10": "mdc_10", "MDC-12": "mdc_12"}
def part(n): return PART.get(n) or n.lower().replace(" ", "_").replace("-", "_")
def kind(n):
    return "laser" if n.endswith("6 Laser") or re.match(r"[\d.]+/\d", n) else "ap" if n == "AP Laser" else "mdc" if n.startswith("MDC") else "gauss" if n.endswith("mm") else "tvlg" if n.startswith("TVLG") else "smlm" if n.startswith("SMLM") else "vulcan" if n.startswith("Vulcan") else "engineer"
def size(n): return {"MDC-8": 120, "MDC-12": 160, "MDC-10": 140}.get(n) or (int(n[:-2]) if n.endswith("mm") else 10 * float(n.split("/")[0]) if "/" in n else 0)
def shoulder(hull, y):
    st = sorted(HULLS[hull][0]); a, b = next(((a, b) for a, b in zip(st, st[1:]) if a[0] <= y <= b[0]), (st[-1], st[-1]))
    k = (y - a[0]) / (b[0] - a[0]) if b[0] > a[0] else 0; q = [p + (r - p) * k for p, r in zip(a[1:], b[1:])]
    return q[1] * .62 + q[2] * .38, y, q[4] * .45 + q[5] * .55

# Hangs the weapons on a hull: returns the kit recipe and the weapon list.
def fit_out(look, gear):
    hull, lift, engine, turret, extra = look
    gearing = "track" if lift.startswith("track") else "wheel" if lift.startswith("wheel") else "lift"
    fit = collections.OrderedDict(**{gearing: lift}, engine=engine, turret=turret); weapons = []
    def add(g, key, off=None):
        fit[key] = [part(g["Name"])] + [round(v, 3) for v in off] if off else part(g["Name"])
        weapons.append({"name": g["Name"], "mount": g["Mount"], "key": key})
    # --- turret: biggest gun in the middle, lasers on the cheeks, launchers behind them, small systems on the roof
    T = [g for g in gear if g["Mount"] == "Turret"]; free = ["gun", "coax"]
    shots = sorted((g for g in T if kind(g["Name"]) in ("gauss", "mdc", "laser")), key=lambda g: -size(g["Name"]) - (100 if kind(g["Name"]) != "laser" else 0))
    tubes = [g for g in T if kind(g["Name"]) in ("tvlg", "smlm")]; cheeks = ["side_L", "side_R"]
    k = {"turret_small": .85, "turret_medium": 1.1, "turret_large": 1.35}.get(turret, 1)
    twin = len(shots) >= 2 and shots[0]["Name"] == shots[1]["Name"]
    for i, g in enumerate(shots):
        laser = kind(g["Name"]) == "laser"
        if i < 2 and twin and not laser: add(g, "turret/gun" + "#2" * i, ((-.05 if i == 0 else .05) * k, 0, 0))
        elif laser and i > 0 and cheeks: c = cheeks.pop(0); add(g, "turret/" + c, (0, -.01, -.07 * k) if tubes else None)
        elif laser and twin and i == 0 and len(shots) == 2: add(g, "turret/" + cheeks.pop(0), (0, -.01, -.07 * k) if tubes else None)
        elif free: add(g, "turret/" + free.pop(0) if not laser or i == 0 else "turret/" + free.pop())
        else: add(g, "turret/gun#3", (0, .05, 0))
    for i, g in enumerate(tubes):
        d = 1 if i % 2 == 0 else -1; c = "launch_R" if i % 2 == 0 else "launch_L"
        if turret == "turret_missile": add(g, "turret/" + c + ("#2" if i > 1 else ""), (0, .07, 0) if i > 1 else None)
        else: add(g, "turret/" + c + ("#2" if i > 1 else ""), (d * .015, .05 + (.075 if i > 1 else 0), .07 * k))
    roof = {"vulcan": ["roof_R"], "ap": ["roof_L", "mast"]}
    for g in T:
        if kind(g["Name"]) in roof: add(g, "turret/" + roof[kind(g["Name"])].pop(0))
    # --- hull: guns forward on the shoulder, launchers behind
    for mount, c, d in (("Hull 1", "launch_L", -1), ("Hull 2", "launch_R", 1)):
        W = sorted((g for g in gear if g["Mount"] == mount), key=lambda g: {"gauss": 0, "laser": 1, "tvlg": 2, "smlm": 3}.get(kind(g["Name"]), 4))
        home = shoulder(hull, HULLS[hull][1]); n = 0; tw = sum(kind(g["Name"]) in ("tvlg", "smlm") for g in W); seen = 0
        for g in W:
            t = kind(g["Name"])
            if t == "engineer":
                add(g, "front" if mount == "Hull 1" else "deck"); fit["front" if mount == "Hull 1" else "deck"] = "engineer_blade" if mount == "Hull 1" else "engineer_arm"; continue
            front = max(p[0] for p in HULLS[hull][0])
            if t == "gauss": y = front - .34
            elif t in ("laser", "ap"): y = front - .2 if not any(kind(q["Name"]) == "gauss" for q in W) else front - .62
            else: y = HULLS[hull][1] - .02 - .3 * seen + (.14 if tw > 1 else 0); seen += 1
            if t == "laser" and hull.startswith("hull_ground"): y -= .22 * sum(kind(q["Name"]) == "laser" for q in W[:W.index(g)])
            if t in ("laser",) and any(kind(q["Name"]) == "gauss" for q in W) and tw: y = front - .55
            p = shoulder(hull, y); lift_up = {"gauss": .015, "laser": .02, "ap": .03}.get(t, .03 if "12" not in g["Name"] else .05)
            add(g, c + ("#%d" % (n + 1) if n else ""), (d * (p[0] - home[0]), p[2] - home[2] + lift_up, -(p[1] - home[1]))); n += 1
    for a, b in extra.items():
        if a not in fit: fit[a] = b
    return fit, weapons

out = {}
for f in sorted(glob.glob(os.path.join(SRC, "*.xml"))):
    s = open(f, encoding="latin1").read(); tag = lambda t: re.search("<%s>([^<]*)" % t, s)[1].strip()
    side = lambda t: {k: int(v) for k, v in re.findall(r'(\w+)="(\d+)"', re.search("<%s ([^/]*)/>" % t, s)[1])}
    name = re.search('VehicleDesign Name="([^"]*)"', s)[1]
    look = next(k for k in LOOK if k == name or k == os.path.basename(f)[:-4])
    gear = [dict(re.findall(r'(\w+)="([^"]*)"', e)) for e in re.findall(r"<Equipment ([^>]*)/>", s)]
    fit, weapons = fit_out(LOOK[look], gear); hull = LOOK[look][0]
    sh = side("Shields"); ar = side("Armour")
    out[name] = {"type": tag("Type").replace("Armoured", "Armored"), "mass": int(tag("Mass")), "engine": int(re.search(r'Engine Rating="(\d+)', s)[1]), "thrust": int(tag("Thrust")), "points": int(tag("ScenarioPoints")),
        "infantry": tag("InfantrySquad") == "Yes", "digging": tag("DiggingCannon") == "Yes",
        "armor": {k: ar[k] for k in ("Front", "Right", "Left", "Stern", "Bottom", "Turret")}, "shield": {k: sh[k] // 10 for k in ("Front", "Right", "Left", "Stern", "Bottom")},
        "weapons": weapons, "hull": hull, "fit": fit}
for name, v in json.load(open(GROUND)).items():
    name = name.replace(" (Cyclone variant)", ""); look = GROUND_LOOK[name]
    fit, weapons = fit_out(look, [{"Name": w["name"], "Mount": w["mount"]} for w in v["weapons"]])
    out[name] = {"type": v["type"], "drive": "ground", "mass": v["mass"], "engine": v["engine"], "thrust": v["mp"], "points": v["points"], "infantry": v["infantry"], "digging": False,
        "armor": v["armor"], "shield": {}, "weapons": weapons, "hull": look[0], "fit": fit}
json.dump(out, open(OUT, "w"), indent="\t")
print(len(out), "vehicles;", {n: (v["thrust"], v["points"], len(v["weapons"])) for n, v in out.items()})
print("not multiples of ten:", [(n, a) for n, v in out.items() for a in v["armor"].items() if a[1] % 10])
