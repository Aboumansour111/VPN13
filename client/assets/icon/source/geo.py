import math
from shapely.geometry import Polygon, Point, LineString, MultiPolygon
from shapely.ops import unary_union
from shapely import affinity
S2=math.sqrt(2)

def bez(p0,p1,p2,p3,n=24):
    return [((1-t)**3*p0[0]+3*(1-t)**2*t*p1[0]+3*(1-t)*t*t*p2[0]+t**3*p3[0],
             (1-t)**3*p0[1]+3*(1-t)**2*t*p1[1]+3*(1-t)*t*t*p2[1]+t**3*p3[1]) for t in [i/n for i in range(n+1)]]

def arch(cx, top, bot, half):
    spring = top + half*1.05
    pts=[(cx-half,bot),(cx-half,spring)]
    pts+=bez((cx-half,spring),(cx-half,spring-half*0.55),(cx-half*0.42,top+half*0.32),(cx,top))[1:]
    pts+=bez((cx,top),(cx+half*0.42,top+half*0.32),(cx+half,spring-half*0.55),(cx+half,spring))[1:]
    pts+=[(cx+half,bot)]
    return Polygon(pts)

def keyhole(cx, cy, r, bot, bw):
    c=Point(cx,cy).buffer(r, 64)
    slot=Polygon([(cx-r*0.42,cy),(cx+r*0.42,cy),(cx+bw,bot),(cx-bw,bot)])
    return c.union(slot)

def square_band(poly_pts, W):
    p=Polygon(poly_pts)
    return p.buffer(W/2, join_style=2, mitre_limit=10).difference(p.buffer(-W/2, join_style=2, mitre_limit=10))

def mark_geom(cx, cy, R, w=0.105, gap=0.022, center="archkey", weave=True):
    s=R/S2; t=R-s; W=w*R; G=gap*R
    A=[(cx,cy-R),(cx+R,cy),(cx,cy+R),(cx-R,cy)]
    B=[(cx-s,cy-s),(cx+s,cy-s),(cx+s,cy+s),(cx-s,cy+s)]
    bandA=square_band(A,W); bandB=square_band(B,W)
    cr=sorted([(s,-t),(t,-s),(-t,-s),(-s,-t),(-s,t),(-t,s),(t,s),(s,t)], key=lambda p: math.atan2(p[1],p[0]))
    for i,(x,y) in enumerate(cr if weave else []):
        disk=Point(cx+x,cy+y).buffer(W*2.8,64)
        if i%2==0:   # A over B -> cut B
            bandB=bandB.difference(square_band(A,W+2*G).intersection(disk))
        else:
            bandA=bandA.difference(square_band(B,W+2*G).intersection(disk))
    star=[]
    for i in range(8):
        ang=-math.pi/2+i*math.pi/4
        star.append((cx+R*math.cos(ang),cy+R*math.sin(ang)))
        a2=ang+math.pi/8; rr=math.hypot(s,t)
        star.append((cx+rr*math.cos(a2),cy+rr*math.sin(a2)))
    body=Polygon(star).buffer(W/2, join_style=2, mitre_limit=10)
    ring_r=0.47*R
    well=Point(cx,cy).buffer(ring_r,128)
    ring=Point(cx,cy).buffer(ring_r+0.026*R,128).difference(Point(cx,cy).buffer(ring_r-0.026*R,128))
    if center=="key":
        emb=keyhole(cx,cy-0.08*R,0.13*R,cy+0.27*R,0.11*R)
    elif center=="portal":
        o=arch(cx,cy-0.32*R,cy+0.27*R,0.19*R); i=arch(cx,cy-0.22*R,cy+0.27*R,0.115*R)
        emb=o.difference(i)
    else:  # archkey: arch silhouette with a keyhole punched through
        o=arch(cx,cy-0.335*R,cy+0.275*R,0.215*R)
        k=keyhole(cx,cy-0.005*R,0.078*R,cy+0.185*R,0.058*R)
        emb=o.difference(k)
    return dict(body=body, well=well, bandA=bandA, bandB=bandB, ring=ring, emblem=emb)

from shapely.geometry.polygon import orient
def path_d(geom, prec=1, android=False):
    polys = list(geom.geoms) if hasattr(geom,'geoms') else [geom]
    out=[]
    f=lambda v: (f"{v:.{prec}f}").rstrip('0').rstrip('.') if prec else str(round(v))
    for p in polys:
        if p.is_empty: continue
        p=orient(p.simplify(10**-prec*0.5) if android else p, 1.0)
        for ring in [p.exterior]+list(p.interiors):
            c=list(ring.coords)[:-1]
            out.append("M"+f(c[0][0])+","+f(c[0][1])+"L"+" ".join(f(x)+","+f(y) for x,y in c[1:])+"Z")
    return "".join(out)
