from geo import *
from shapely.ops import unary_union
def stat_geom(cx,cy,R):
    """Status-bar glyph: bold un-woven 8-point star + arch with keyhole. Pure white silhouette."""
    g=mark_geom(cx,cy,R,w=0.17,gap=0,weave=False)
    o=arch(cx,cy-0.43*R,cy+0.34*R,0.28*R)
    k=keyhole(cx,cy-0.02*R,0.105*R,cy+0.22*R,0.078*R)
    return unary_union([g["bandA"],g["bandB"],o.difference(k)])
