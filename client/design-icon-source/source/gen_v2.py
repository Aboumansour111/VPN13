import cairosvg
SHIELD="M512 168 C606 222 704 246 802 254 L802 512 C802 690 678 800 512 862 C346 800 222 690 222 512 L222 254 C320 246 418 222 512 168 Z"
INNER="M512 222 C592 266 676 288 756 296 L756 512 C756 660 654 754 512 808 C370 754 268 660 268 512 L268 296 C348 288 432 266 512 222 Z"
ONE="M372 444 L438 400 L438 664"
THREE="M528 430 C556 404 590 398 618 402 C660 408 682 436 682 470 C682 508 652 530 600 532 C656 534 690 560 690 600 C690 640 660 668 612 670 C576 672 546 660 520 636"
DEFS='''<defs>
<linearGradient id="sg" x1="260" y1="180" x2="780" y2="860" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#8E9BFF"/><stop offset=".55" stop-color="#5B6CF0"/><stop offset="1" stop-color="#2FD4C2"/></linearGradient>
<linearGradient id="hl" x1="512" y1="200" x2="512" y2="800" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#FFFFFF" stop-opacity=".55"/><stop offset="1" stop-color="#FFFFFF" stop-opacity="0"/></linearGradient>
<radialGradient id="bg" cx="380" cy="300" r="820" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#1C2350"/><stop offset=".6" stop-color="#0E1222"/><stop offset="1" stop-color="#0A0D14"/></radialGradient>
<radialGradient id="bg2" cx="760" cy="820" r="520" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#0E3A3F" stop-opacity=".9"/><stop offset="1" stop-color="#0E3A3F" stop-opacity="0"/></radialGradient>
<linearGradient id="og" x1="-380" y1="0" x2="380" y2="0" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#3DDCCB" stop-opacity=".25"/><stop offset=".5" stop-color="#3DDCCB"/><stop offset="1" stop-color="#A6F4EA"/></linearGradient>
<clipPath id="front"><rect x="-420" y="0" width="840" height="200"/></clipPath>
</defs>'''
ORB='<ellipse cx="0" cy="0" rx="390" ry="96" fill="none" stroke="url(#og)" stroke-width="22"/>'
def mark(): return f'''<g transform="translate(512 690) rotate(-12)">{ORB}</g>
<path d="{SHIELD}" fill="url(#sg)" stroke="#0A0D14" stroke-opacity=".35" stroke-width="10"/>
<path d="{INNER}" fill="none" stroke="url(#hl)" stroke-width="8"/>
<g fill="none" stroke="#FFFFFF" stroke-width="62" stroke-linecap="round" stroke-linejoin="round"><path d="{ONE}"/><path d="{THREE}"/></g>
<g transform="translate(512 690) rotate(-12)"><g clip-path="url(#front)">{ORB}</g><circle cx="330" cy="51" r="30" fill="#3DDCCB"/><circle cx="330" cy="51" r="52" fill="#3DDCCB" fill-opacity=".22"/></g>'''
def svg(body,bg=False):
    b='<rect width="1024" height="1024" fill="url(#bg)"/><rect width="1024" height="1024" fill="url(#bg2)"/>' if bg else ''
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">{DEFS}{b}{body}</svg>'
def scaled(s): return f'<g transform="translate(512 515) scale({s}) translate(-512 -515)">{mark()}</g>'
files={
 'vpn13_mark.svg':svg(mark()),
 'vpn13_logo_master.svg':svg(scaled(0.86),True),
 'adaptive_foreground.svg':svg(scaled(0.60)),
 'adaptive_background.svg':svg('',True),
 'splash.svg':svg(scaled(1.0)),
}
mono=f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024"><g transform="translate(512 515) scale(0.60) translate(-512 -515)"><path d="{SHIELD}" fill="none" stroke="#fff" stroke-width="56" stroke-linejoin="round"/><g fill="none" stroke="#FFFFFF" stroke-width="62" stroke-linecap="round" stroke-linejoin="round"><path d="{ONE}"/><path d="{THREE}"/></g></g></svg>'
files['monochrome.svg']=mono
for n,c in files.items():
    open(n,'w').write(c); cairosvg.svg2png(bytestring=c.encode(),write_to=n.replace('.svg','.png'),output_width=1024,output_height=1024)
