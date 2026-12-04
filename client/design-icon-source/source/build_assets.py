"""Builds every VPN13 logo deliverable from the vector geometry in geo.py."""
import os, io, shutil
from PIL import Image, ImageDraw
from gen import *
from statglyph import stat_geom
from shapely import affinity

OUT='/workspace/work/vpn13-logo'
RES='/workspace/work/VPN13/client/android/app/src/main/res'
ASSETS='/workspace/work/VPN13/client/assets/icon'
DENS={'mdpi':1,'hdpi':1.5,'xhdpi':2,'xxhdpi':3,'xxxhdpi':4}
def w(p,s):
    os.makedirs(os.path.dirname(p),exist_ok=True); open(p,'w').write(s)
def topil(s,px): return Image.open(io.BytesIO(cairosvg.svg2png(bytestring=s.encode(),output_width=px,output_height=px))).convert('RGBA')

# 1. master (full-bleed) + light variant + transparent mark
master=svg(background(1024)+mark(512,512,410)); w(f'{OUT}/vpn13_logo_master.svg',master)
topil(master,1024).save(f'{OUT}/vpn13_logo_master.png')
light=svg(background(1024,light=True)+mark(512,512,410)); w(f'{OUT}/vpn13_logo_light.svg',light)
topil(light,1024).save(f'{OUT}/vpn13_logo_light.png')
markonly=svg(mark(512,512,460)); w(f'{OUT}/vpn13_mark.svg',markonly)
topil(markonly,1024).save(f'{OUT}/vpn13_mark_1024.png')
os.makedirs(ASSETS,exist_ok=True)
topil(markonly,512).save(f'{ASSETS}/vpn13_mark.png', optimize=True)

# 2. adaptive icon layers (108dp canvas, mark inside the 66dp safe zone)
fg=svg(mark(54,54,30.5),108,108); w(f'{OUT}/adaptive_foreground.svg',fg)
bg=svg(background(108).replace('stop-color="#13564F"','stop-color="#13564F"'),108,108); w(f'{OUT}/adaptive_background.svg',bg)
for d,k in DENS.items():
    px=round(108*k)
    topil(fg,px).save(f'{RES}/drawable-{d}/ic_launcher_foreground.png') if os.makedirs(f'{RES}/drawable-{d}',exist_ok=True) is None else None
    topil(bg,px).save(f'{RES}/drawable-{d}/ic_launcher_background.png')
topil(fg,432).save(f'{OUT}/adaptive_foreground_432.png'); topil(bg,432).save(f'{OUT}/adaptive_background_432.png')

# 3. monochrome layer (Android 13 themed icons) as a vector drawable
mono=mono_geom(mark_geom(54,54,30.5,w=0.12,gap=0.035))
vd=lambda d,vp,size,color='#FFFFFFFF': f'''<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="{size}dp" android:height="{size}dp"
    android:viewportWidth="{vp}" android:viewportHeight="{vp}">
    <path android:fillColor="{color}" android:pathData="{d}"/>
</vector>
'''
w(f'{RES}/drawable/ic_launcher_monochrome.xml', vd(path_d(mono,2,android=True),108,108))
w(f'{OUT}/monochrome.svg', svg(f'<path d="{path_d(mono,2)}" fill="#fff"/>',108,108))

# 4. adaptive icon XMLs
ai='''<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@drawable/ic_launcher_background"/>
    <foreground android:drawable="@drawable/ic_launcher_foreground"/>
    <monochrome android:drawable="@drawable/ic_launcher_monochrome"/>
</adaptive-icon>
'''
w(f'{RES}/mipmap-anydpi-v26/ic_launcher.xml',ai); w(f'{RES}/mipmap-anydpi-v26/ic_launcher_round.xml',ai)

# 5. legacy launcher icons (API 23-25): rounded square + round
legacy_src=topil(svg(background(1024)+mark(512,512,400)),1024)
def shaped(img,px,shape):
    im=img.resize((px*4,px*4),Image.LANCZOS)
    m=Image.new('L',im.size,0); dr=ImageDraw.Draw(m); pad=round(px*4*0.04)
    if shape=='round': dr.ellipse([pad,pad,im.size[0]-pad,im.size[1]-pad],fill=255)
    else: dr.rounded_rectangle([pad,pad,im.size[0]-pad,im.size[1]-pad],radius=round(px*4*0.2),fill=255)
    out=Image.new('RGBA',im.size,(0,0,0,0)); out.paste(im,(0,0),m)
    return out.resize((px,px),Image.LANCZOS)
for d,k in DENS.items():
    os.makedirs(f'{RES}/mipmap-{d}',exist_ok=True)
    shaped(legacy_src,round(48*k),'square').save(f'{RES}/mipmap-{d}/ic_launcher.png')
    shaped(legacy_src,round(48*k),'round').save(f'{RES}/mipmap-{d}/ic_launcher_round.png')
shaped(legacy_src,512,'round').save(f'{OUT}/vpn13_icon_round_512.png')
legacy_src.resize((512,512),Image.LANCZOS).save(f'{OUT}/vpn13_icon_playstore_512.png')

# 6. notification small icon (white silhouette, 24dp)
st=stat_geom(12,12,10.6)
w(f'{RES}/drawable/ic_stat_vpn13.xml', vd(path_d(st,2,android=True),24,24))
w(f'{OUT}/ic_stat_vpn13.svg', svg(f'<path d="{path_d(st,2)}" fill="#fff"/>',24,24))

# 7. native splash mark (transparent, centred on the launch background)
for d,k in DENS.items():
    topil(svg(mark(512,512,460)),round(120*k)).save(f'{RES}/drawable-{d}/splash_mark.png')
print('done')
