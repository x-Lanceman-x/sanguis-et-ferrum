# Writes the two built-in town maps. Usage: python make_town_maps.py <data folder>
import sys, random
def nb(c, d):
    o = (c[0] + 1) & 1
    return (c[0] + [0,1,1,0,-1,-1][d], c[1] + [-1,o-1,o,1,o,o-1][d])
class M:
    def __init__(s, w, h): s.w, s.h, s.x = w, h, {(x,y): dict(t="Clear", e=0, r=set(), v=set()) for x in range(1,w+1) for y in range(1,h+1)}
    def link(s, a, b, k):
        for d in range(6):
            if nb(a, d) == b:
                if a in s.x: s.x[a][k].add(d)
                if b in s.x: s.x[b][k].add((d+3) % 6)
                return
        raise ValueError((a, b))
    def line(s, pts, k): [s.link(a, b, k) for a, b in zip(pts, pts[1:])]
    def path(s, a, b): # straight-ish walk
        import math
        P = lambda c: (c[0]*1.5, (c[1] + (.5 if c[0] % 2 == 0 else 0))*3**.5); out = [a]
        while a != b: a = min((nb(a, d) for d in range(6)), key=lambda c: math.dist(P(c), P(b))); out.append(a)
        return out
    def town(s, c, fl, ar): s.x[c].update(t="Buildings", f=fl, a=ar)
    def save(s, f):
        o = ['<?xml version="1.0" encoding="UTF-8"?>', "<CenturionMap>", "  <Name>Centurion Map</Name>", "  <DefaultTerrain>Clear</DefaultTerrain>", "  <Version>1</Version>", f"  <Width>{s.w}</Width>", f"  <Height>{s.h}</Height>", "  <MapHexes>"]
        for (x, y), h in sorted(s.x.items(), key=lambda q: q[0][::-1]):
            if h["t"] == "Clear" and not h["e"] and not h["r"] and not h["v"]: continue
            o += ["    <MapHex>", f"      <Coordinate>{x},{y}</Coordinate>"]
            if h["t"] != "Clear": o.append(f"      <Terrain>{h['t']}</Terrain>")
            if h["t"] == "Buildings": o.append(f"      <Floors>{h['f']}</Floors><BuildingArmor>{h['a']}</BuildingArmor>")
            if h["e"]: o.append(f"      <Elevation>{h['e']}</Elevation>")
            o += [f"      <RiverEdge>{d+1}</RiverEdge>" for d in sorted(h["v"])] + [f"      <RoadEdge>{d+1}</RoadEdge>" for d in sorted(h["r"])] + ["    </MapHex>"]
        open(f, "w").write("\n".join(o + ["  </MapHexes>", "</CenturionMap>", ""]))
def near(m, c, r): return [q for q in m.x if dist(q, c) <= r]
def dist(a, b):
    q = b[0]-a[0]; r = (b[1]-(b[0]+(b[0]&1))//2) - (a[1]-(a[0]+(a[0]&1))//2); return (abs(q)+abs(r)+abs(q+r))//2
random.seed(4)
# Crossroads: a town where two roads meet, hills and woods around it
m = M(26, 15)
for c, r, e in (((4,3),3,1),((4,3),1,2),((22,13),3,1),((22,13),2,2),((22,13),0,3),((21,2),2,1),((5,13),2,1)):
    for q in near(m, c, r): m.x[q]["e"] = e
for c in ((7,5),(8,2),(18,12),(19,5),(6,10),(9,13),(24,8),(17,3)):
    for q in near(m, c, 1): m.x[q]["t"] = random.choice(["Light Woods","Light Woods","Heavy Woods"])
for q in near(m, (13,8), 2):
    if random.random() < .8: m.town(q, random.choice([2,2,3,3,4]), random.choice([15,20,25]))
m.town((13,8), 6, 35); m.town((14,8), 5, 30)
for q in ((10,8),(9,7),(16,9),(17,8),(12,4),(14,12)): m.town(q, 1, 10)
m.line([(0,8)] + m.path((1,8), (13,8)) + m.path((13,8), (26,8))[1:] + [(27,8)], "r")
m.line([(13,0)] + m.path((13,1), (13,15)) + [(13,16)], "r")
m.save(sys.argv[1] + "/Crossroads.map")
# Harbor City: a river port with bridges
m = M(26, 15)
for q in m.x:
    if q[1] >= 13 - (q[0] in range(8, 19)) - (q[0] in range(10, 16)): m.x[q]["t"] = "Lake"
for c, r, e in (((3,2),2,1),((3,2),1,2),((24,3),3,1),((24,3),1,2)):
    for q in near(m, c, r): m.x[q]["e"] = e
for c in ((6,5),(2,8),(21,8),(24,10),(18,2),(7,1)):
    for q in near(m, c, 1):
        if m.x[q]["t"] == "Clear": m.x[q]["t"] = random.choice(["Light Woods","Heavy Woods","Light Woods"])
riv = [(13,0)] + m.path((13,1), (12,5)) + m.path((12,5), (13,10))[1:]
m.line(riv + [q for q in [nb(riv[-1],3)]], "v")
for c in ((9,8),(10,9),(9,9),(10,7),(16,8),(17,9),(16,9),(17,8),(15,9),(16,7),(10,8),(15,7),(8,9),(18,9)): m.town(c, random.choice([2,3,3,4,5]), random.choice([20,25,30]))
for c in ((8,6),(18,7),(7,9),(19,10),(11,3)): m.town(c, 1, 10)
m.line([(0,7)] + m.path((1,7), (13,7)) + m.path((13,7), (26,7))[1:] + [(27,7)], "r")
m.line(m.path((9,7), (9,10)) , "r"); m.line(m.path((17,7), (17,10)), "r")
m.line(m.path((9,10), (17,10)), "r") if all(m.x[q]["t"] != "Lake" for q in m.path((9,10),(17,10))) else None
m.save(sys.argv[1] + "/Harbor City.map")
