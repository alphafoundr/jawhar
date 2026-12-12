# Draws the Jawhar diamond favicons from polygons and writes web/favicon.png,
# website/app/favicon.ico (16, 32, 48), icon.svg and apple-icon.png.
# Run from the repo root: python3 tool/make_favicons.py <preview-dir>
import sys
from PIL import Image, ImageDraw
OUT=sys.argv[1]
RIM='#e4e4e7'; RIMW=1.1
S=64  # supersample factor per grid unit (grid is 32)
# geometry on a 32x32 grid
top=4.2; gir=11.6; tip=28.4
g0,g1,gm,g2,g3=1.6,10.0,16,22.0,30.4
t0,t1,t2=9.6,16.0,22.4
crown=[([(g0,gir),(t0,top),(g1,gir)],'#4a4a4a'),
       ([(t0,top),(t1,top),(g1,gir)],'#2c2c2c'),
       ([(g1,gir),(t1,top),(g2,gir)],'#5e5e5e'),
       ([(t1,top),(t2,top),(g2,gir)],'#b4b4b4'),
       ([(t2,top),(g3,gir),(g2,gir)],'#262626')]
pav=[([(g0,gir),(g1,gir),(16,tip)],'#1a1a1a'),
     ([(g1,gir),(gm,gir),(16,tip)],'#303030'),
     ([(gm,gir),(g2,gir),(16,tip)],'#0c0c0c'),
     ([(g2,gir),(g3,gir),(16,tip)],'#3a3a3a')]
def render(px, rim=None):
    N=32*S
    im=Image.new('RGBA',(N,N),(0,0,0,0)); d=ImageDraw.Draw(im)
    sc=lambda pts:[(x*S,y*S) for x,y in pts]
    outline=[(g0,gir),(t0,top),(t2,top),(g3,gir),(16,tip)]
    if RIM:
        pts=sc(outline); d.polygon(pts,fill=RIM)
        d.line(pts+[pts[0]],fill=RIM,width=int(RIMW*2*S),joint='curve')
        for x,y in pts: r=RIMW*S; d.ellipse([x-r,y-r,x+r,y+r],fill=RIM)
    for pts,c in crown+pav: d.polygon(sc(pts),fill=c)
    return im.resize((px,px),Image.LANCZOS)
base=render(1024)
base.save(f'{OUT}/master-1024.png')
for px in (16,32,48,180,192,512):
    render(px).save(f'{OUT}/d-{px}.png')
# preview sheet: actual sizes and 8x zoom, on light and dark
sheet=Image.new('RGB',(900,420),'#ffffff')
d=ImageDraw.Draw(sheet); d.rectangle([450,0,900,420],fill='#18181b')
for i,bgx in enumerate((0,450)):
    x=bgx+20
    for px in (16,32,48):
        sheet.paste(render(px),(x,20),render(px)); x+=px+20
    z=render(16).resize((128,128),Image.NEAREST); sheet.paste(z,(bgx+20,100),z)
    z=render(32).resize((128,128),Image.NEAREST); sheet.paste(z,(bgx+170,100),z)
    b=render(256); sheet.paste(b.resize((128,128),Image.LANCZOS),(bgx+310,100),b.resize((128,128),Image.LANCZOS))
old=Image.open('web/favicon.png').convert('RGBA')
sheet.paste(old.resize((128,128),Image.NEAREST),(20,260)); sheet.paste(old,(170,300),old)
d.text((20,240),'old 16px (zoom / actual)',fill='#000')
d.text((20,85),'new 16/32 zoomed, 256 smooth',fill='#000')
sheet.save(f'{OUT}/sheet.png')

# ---- export files ----
import os
web='web'; site='website/app'
render(32).save(f'{web}/favicon.png', optimize=True)
ico=[render(p) for p in (16,32,48)]
ico[2].save(f'{site}/favicon.ico', format='ICO', sizes=[(16,16),(32,32),(48,48)], append_images=ico[:2])
# apple touch icon: opaque white, no rim, diamond ~76% of frame
RIM=None
a=Image.new('RGBA',(180,180),'#ffffff'); dm=render(1024).resize((150,150),Image.LANCZOS)
a.alpha_composite(dm,(15,17)); a.convert('RGB').save(f'{site}/apple-icon.png', optimize=True)
# svg with a light rim only in dark mode
def pts(p): return ' '.join(f'{x:g},{y:g}' for x,y in p)
outline=[(g0,gir),(t0,top),(t2,top),(g3,gir),(16,tip)]
svg=['<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32">',
 '<style>.rim{fill:none;stroke:none}@media (prefers-color-scheme:dark){.rim{stroke:#e4e4e7;stroke-width:2.2;stroke-linejoin:round}}</style>',
 f'<polygon class="rim" points="{pts(outline)}"/>']
for p,c in crown+pav: svg.append(f'<polygon points="{pts(p)}" fill="{c}" stroke="{c}" stroke-width="0.15" stroke-linejoin="round"/>')
svg.append('</svg>')
open(f'{site}/icon.svg','w').write('\n'.join(svg)+'\n')
