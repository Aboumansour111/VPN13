import cairosvg, sys
from geo import *
from shapely.ops import unary_union

GOLD_STOPS=('#FCE7AE','#E8BC63','#A8741D')
def defs(cx,cy,R,uid):
    return f'''<defs>
<linearGradient id="{uid}g" x1="{cx-R*.8}" y1="{cy-R}" x2="{cx+R*.8}" y2="{cy+R}" gradientUnits="userSpaceOnUse">
<stop offset="0" stop-color="{GOLD_STOPS[0]}"/><stop offset=".45" stop-color="{GOLD_STOPS[1]}"/><stop offset="1" stop-color="{GOLD_STOPS[2]}"/></linearGradient>
<radialGradient id="{uid}f" cx="{cx}" cy="{cy-0.3*R}" r="{1.15*R}" gradientUnits="userSpaceOnUse">
<stop offset="0" stop-color="#1D7068"/><stop offset="1" stop-color="#0D3D39"/></radialGradient>
<radialGradient id="{uid}w" cx="{cx}" cy="{cy-0.15*R}" r="{0.55*R}" gradientUnits="userSpaceOnUse">
<stop offset="0" stop-color="#0D3330"/><stop offset="1" stop-color="#051A18"/></radialGradient>
</defs>'''

def mark(cx,cy,R,mode="color",center="archkey",ink="#FFFFFF",uid="m",**kw):
    g=mark_geom(cx,cy,R,center=center,**kw)
    if mode=="color":
        gold=f"url(#{uid}g)"
        return "\n".join([defs(cx,cy,R,uid),
            f'<path d="{path_d(g["body"])}" fill="url(#{uid}f)"/>',
            f'<path d="{path_d(g["well"])}" fill="url(#{uid}w)"/>',
            f'<path d="{path_d(unary_union([g["bandA"],g["bandB"],g["ring"],g["emblem"]]))}" fill="{gold}" fill-rule="evenodd"/>'])
    else:
        return f'<path d="{path_d(mono_geom(g))}" fill="{ink}" fill-rule="evenodd"/>'

def mono_geom(g):
    return unary_union([g["bandA"],g["bandB"],g["ring"],g["emblem"]])

def background(size, uid="bg", light=False):
    c=size/2
    st=('#FFF8EA','#F3E7CF','#E3D1AE') if light else ('#13564F','#0A2E2B','#041412')
    return f'''<defs><radialGradient id="{uid}" cx="{c}" cy="{c*0.78}" r="{size*0.78}" gradientUnits="userSpaceOnUse">
<stop offset="0" stop-color="{st[0]}"/><stop offset=".6" stop-color="{st[1]}"/><stop offset="1" stop-color="{st[2]}"/></radialGradient></defs>
<rect width="{size}" height="{size}" fill="url(#{uid})"/>'''

def svg(body,size=1024,vb=None):
    vb=vb or size
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}" viewBox="0 0 {vb} {vb}">\n{body}\n</svg>'
def png(s,out,px): cairosvg.svg2png(bytestring=s.encode(), write_to=out, output_width=px, output_height=px)

if __name__=="__main__":
    for c in ("key","portal","archkey"):
        png(svg(background(1024)+mark(512,512,410,center=c)), f"try_{c}.png", 512)
