#!/usr/bin/env python3
"""Black Book marks: 4 concepts (4 = default since v2.14), drawn by code on a 64-unit grid.
Writes for each concept N: conceptN.svg (full colour), conceptN-mono.svg (one colour, currentColor),
PNGs at 24/48/96/192/512/1024, and contact-sheet.png. Concept 1 is the one used in the app
(lib/blackbook.dart mirrors this geometry)."""
import math, cairosvg
from PIL import Image, ImageDraw, ImageFont
AMBER='#FFB300'
def cog(cx, cy, ro, ri, n=8):
    s=2*math.pi/n; pts=[]
    for i in range(n):
        a=i*s-math.pi/2
        for da,r in [(-0.30,ri),(-0.17,ro),(0.17,ro),(0.30,ri)]:
            pts.append((cx+r*math.cos(a+da*s*2), cy+r*math.sin(a+da*s*2)))
    return 'M'+' L'.join(f'{x:.2f} {y:.2f}' for x,y in pts)+' Z'
def circle(cx,cy,r):  # as a path (for evenodd compounds)
    return f'M{cx-r:.2f} {cy} a{r} {r} 0 1 0 {2*r} 0 a{r} {r} 0 1 0 {-2*r} 0 Z'
def rect(x,y,w,h): return f'M{x} {y} h{w} v{h} h{-w} Z'
def rrect(x,y,w,h,r): return f'M{x+r} {y} H{x+w-r} A{r} {r} 0 0 1 {x+w} {y+r} V{y+h-r} A{r} {r} 0 0 1 {x+w-r} {y+h} H{x+r} A{r} {r} 0 0 1 {x} {y+h-r} V{y+r} A{r} {r} 0 0 1 {x+r} {y} Z'
def svg(body, defs=''):
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="64" height="64"><defs>{defs}</defs>{body}</svg>'
LEATHER='<linearGradient id="lea" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#232323"/><stop offset=".55" stop-color="#141414"/><stop offset="1" stop-color="#0a0a0a"/></linearGradient>'
BAND='<linearGradient id="band" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#8a5d00"/><stop offset=".07" stop-color="#FFB300"/><stop offset=".93" stop-color="#E9A200"/><stop offset="1" stop-color="#8a5d00"/></linearGradient>'
SHEEN='<radialGradient id="sheen" cx=".3" cy=".2" r=".9"><stop offset="0" stop-color="#ffffff" stop-opacity=".07"/><stop offset="1" stop-color="#ffffff" stop-opacity="0"/></radialGradient>'
def deboss(d, base='#0b0b0b', lit='#2e2e2e', rule='evenodd'):
    # pressed into the cover: lit lower lip, dark fill
    return f'<path d="{d}" fill="{lit}" fill-rule="{rule}" transform="translate(0 .7)"/><path d="{d}" fill="{base}" fill-rule="{rule}"/>'

# ---- Concept 1: the banded notebook (matte book, amber elastic, blind-debossed cog with a keyhole)
C1_COG=(31,30,8.6,6.9,3.3)
def c1():
    cx,cy,ro,ri,h=C1_COG
    kh=f'{circle(cx,cy-0.8,1.25)} M{cx-0.55} {cy-0.3} L{cx+0.55} {cy-0.3} L{cx+0.95} {cy+2.6} L{cx-0.95} {cy+2.6} Z'
    b=(f'<rect x="15" y="6.5" width="37.5" height="51" rx="3.5" fill="#3b3832"/>'      # page block peeking out
       f'<rect x="13" y="5" width="38" height="54" rx="4.5" fill="url(#lea)"/>'
       f'<rect x="13" y="5" width="38" height="54" rx="4.5" fill="url(#sheen)"/>'
       f'<path d="M13 9.5 A4.5 4.5 0 0 1 17.5 5 H19 V59 H17.5 A4.5 4.5 0 0 1 13 54.5 Z" fill="#000" opacity=".45"/>'
       f'<line x1="19.4" y1="5.6" x2="19.4" y2="58.4" stroke="#000" stroke-width=".8" opacity=".7"/>'
       f'<line x1="20.1" y1="5.6" x2="20.1" y2="58.4" stroke="#2f2f2f" stroke-width=".45"/>'
       + deboss(cog(cx,cy,ro,ri)+' '+circle(cx,cy,h)) +
       f'<path d="{kh}" fill="{AMBER}" opacity=".85"/>'
       f'<rect x="42.3" y="3.6" width=".8" height="56.8" fill="#000" opacity=".55"/>'
       f'<rect x="43" y="3.4" width="2.4" height="57.2" rx="1.1" fill="url(#band)"/>')
    return svg(b, LEATHER+BAND+SHEEN)
C1_MONO_COG=(30.6,30,9.4,7.5,3.6)
def c1_mono():
    cx,cy,ro,ri,h=C1_MONO_COG
    d=' '.join([rrect(13,5,38,54,4.5), rect(18.6,5,1.8,54), rect(40.8,5,1.7,54), rect(46.2,5,1.7,54), cog(cx,cy,ro,ri), circle(cx,cy,h)])
    return svg(f'<path d="{d}" fill="currentColor" fill-rule="evenodd"/>')

# ---- Concept 2: the BB cipher seal (two mirrored Bs sharing one spine, like an open book)
BB=('M32 17 V47 '
    'M32 17 H37 A6.5 6.5 0 0 1 37 30 H32 M32 30 H38 A8.5 8.5 0 0 1 38 47 H32 '
    'M32 17 H27 A6.5 6.5 0 0 0 27 30 H32 M32 30 H26 A8.5 8.5 0 0 0 26 47 H32')
def c2():
    b=(f'<circle cx="32" cy="32" r="29.5" fill="url(#lea)"/><circle cx="32" cy="32" r="29.5" fill="url(#sheen)"/>'
       f'<circle cx="32" cy="32" r="26.4" fill="none" stroke="{AMBER}" stroke-width=".7" opacity=".9"/>'
       f'<path d="{BB}" fill="none" stroke="#2e2e2e" stroke-width="3" stroke-linecap="round" stroke-linejoin="round" transform="translate(0 .7)"/>'
       f'<path d="{BB}" fill="none" stroke="#090909" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/>'
       f'<circle cx="32" cy="30" r="1.35" fill="{AMBER}"/>')
    return svg(b, LEATHER+SHEEN)
def c2_mono():
    return svg(f'<circle cx="32" cy="32" r="27.5" fill="none" stroke="currentColor" stroke-width="3"/>'
               f'<path d="{BB}" fill="none" stroke="currentColor" stroke-width="4.2" stroke-linecap="round" stroke-linejoin="round" transform="translate(32 32) scale(.82) translate(-32 -32)"/>')

# ---- Concept 3: the watchful page (an eye over an open book; the iris is a cog, the pupil a keyhole)
EYE='M10 29 Q32 11 54 29 Q32 47 10 29 Z'
BOOK='M13 50 Q22.5 45 32 49.5 Q41.5 45 51 50 M13 54.5 Q22.5 49.5 32 54 Q41.5 49.5 51 54.5'
def c3():
    kh=f'{circle(32,28.2,1.5)} M31.3 28.8 L32.7 28.8 L33.2 32.3 L30.8 32.3 Z'
    b=(f'<rect x="2" y="2" width="60" height="60" rx="15" fill="url(#lea)"/><rect x="2" y="2" width="60" height="60" rx="15" fill="url(#sheen)"/>'
       f'<path d="{EYE}" fill="none" stroke="#2e2e2e" stroke-width="2" transform="translate(0 .7)"/><path d="{EYE}" fill="none" stroke="#090909" stroke-width="2"/>'
       f'<path d="{cog(32,29,8.2,6.6,10)}" fill="#181818" stroke="{AMBER}" stroke-width=".7"/>'
       f'<path d="{kh}" fill="#050505"/>'
       f'<path d="{BOOK}" fill="none" stroke="#2e2e2e" stroke-width="1.6" stroke-linecap="round" transform="translate(0 .6)"/><path d="{BOOK}" fill="none" stroke="#090909" stroke-width="1.6" stroke-linecap="round"/>')
    return svg(b, LEATHER+SHEEN)
def c3_mono():
    return svg(f'<path d="{EYE}" fill="none" stroke="currentColor" stroke-width="3.4"/>'
               f'<path d="{cog(32,29,8.6,6.8,10)} {circle(32,29,3)}" fill="currentColor" fill-rule="evenodd"/>'
               f'<path d="{BOOK}" fill="none" stroke="currentColor" stroke-width="3" stroke-linecap="round"/>')

# ---- Concept 4 (v2.14 default): the watchful book = concept 1's banded notebook + concept 3's eye, debossed on the cover
EYE4='M20.5 30 Q31 19 41.5 30 Q31 41 20.5 30 Z'
def c4():
    kh=f'{circle(31,29.4,1.0)} M30.55 29.8 L31.45 29.8 L31.8 32.0 L30.2 32.0 Z'
    b=(f'<rect x="15" y="6.5" width="37.5" height="51" rx="3.5" fill="#3b3832"/>'
       f'<rect x="13" y="5" width="38" height="54" rx="4.5" fill="url(#lea)"/>'
       f'<rect x="13" y="5" width="38" height="54" rx="4.5" fill="url(#sheen)"/>'
       f'<path d="M13 9.5 A4.5 4.5 0 0 1 17.5 5 H19 V59 H17.5 A4.5 4.5 0 0 1 13 54.5 Z" fill="#000" opacity=".45"/>'
       f'<line x1="19.4" y1="5.6" x2="19.4" y2="58.4" stroke="#000" stroke-width=".8" opacity=".7"/>'
       f'<line x1="20.1" y1="5.6" x2="20.1" y2="58.4" stroke="#2f2f2f" stroke-width=".45"/>'
       f'<path d="{EYE4}" fill="none" stroke="#2e2e2e" stroke-width="1.5" transform="translate(0 .7)"/>'
       f'<path d="{EYE4}" fill="none" stroke="#090909" stroke-width="1.5"/>'
       f'<path d="{cog(31,30,4.4,3.55,10)}" fill="#0d0d0d" stroke="{AMBER}" stroke-width=".45" stroke-opacity=".6"/>'
       f'<path d="{kh}" fill="{AMBER}" opacity=".8"/>'
       f'<rect x="42.3" y="3.6" width=".8" height="56.8" fill="#000" opacity=".55"/>'
       f'<rect x="43" y="3.4" width="2.4" height="57.2" rx="1.1" fill="url(#band)"/>')
    return svg(b, LEATHER+BAND+SHEEN)
EYE4_OUT='M20.9 30 Q30.6 15.5 40.3 30 Q30.6 44.5 20.9 30 Z'
EYE4_IN='M23.4 30 Q30.6 20.5 37.8 30 Q30.6 39.5 23.4 30 Z'
def c4_mono():
    # one even-odd shape: book (spine and band cut out) > eye ring cut > lens refilled > iris cut > pupil refilled
    d=' '.join([rrect(13,5,38,54,4.5), rect(18.6,5,1.8,54), rect(40.8,5,1.7,54), rect(46.2,5,1.7,54),
                EYE4_OUT, EYE4_IN, circle(30.6,30,3.3), circle(30.6,30,1.4)])
    return svg(f'<path d="{d}" fill="currentColor" fill-rule="evenodd"/>')

def c4_mono_small():
    # optical version for <= 32 dp: one band cut (more cover), bigger eye, thicker ring
    d=' '.join([rrect(13,5,38,54,4.5), rect(18.4,5,2.2,54), rect(44.6,5,2.2,54),
                'M21.4 30 Q32.5 13 43.6 30 Q32.5 47 21.4 30 Z', 'M25.2 30 Q32.5 19.6 39.8 30 Q32.5 40.4 25.2 30 Z',
                circle(32.5,30,3.7), circle(32.5,30,1.7)])
    return svg(f'<path d="{d}" fill="currentColor" fill-rule="evenodd"/>')
small={4:c4_mono_small}

names={1:'The banded notebook',2:'The BB cipher',3:'The watchful page',4:'The watchful book'}
blurb={1:'Matte black book, thin amber elastic,\nblind-debossed cog with an amber keyhole.',
       2:'Two mirrored Bs share one spine like an\nopen book, in a hairline amber seal.',
       3:'An eye over an open book: the iris is\na cog, the pupil a keyhole.',
       4:'1 + 3: the banded notebook with the\nwatchful eye debossed on its cover.'}
def png(s, path, n, colour=None):
    if colour: s=s.replace('currentColor', colour)
    cairosvg.svg2png(bytestring=s.encode(), write_to=path, output_width=n, output_height=n)
for i,(f,m) in {1:(c1,c1_mono),2:(c2,c2_mono),3:(c3,c3_mono),4:(c4,c4_mono)}.items():
    open(f'concept{i}.svg','w').write(f()); open(f'concept{i}-mono.svg','w').write(m())
    if i in small: open(f'concept{i}-mono-small.svg','w').write(small[i]())
    for n in (24,48,96,192,512,1024): png(f(), f'concept{i}-{n}.png', n)
    for n in (24,48,96): png((small.get(i,m) if n<=32 else m)(), f'concept{i}-mono-{n}.png', n, '#111111')
# contact sheet
F='/usr/share/fonts/truetype/dejavu/DejaVuSans'
fb,fr,fs=ImageFont.truetype(F+'-Bold.ttf',34),ImageFont.truetype(F+'.ttf',22),ImageFont.truetype(F+'.ttf',18)
W,H=1980,1120; sh=Image.new('RGB',(W,H),'#f4f1ea'); d=ImageDraw.Draw(sh)
d.text((50,36),'BLACK BOOK · mark concepts',font=fb,fill='#111'); d.text((50,82),'Fettle v2.13 · drawn by code (make.py) · concept 4 is the default in the app (v2.14)',font=fs,fill='#555')
d.rectangle([0,560,W,H],fill='#121212')
for k,i in enumerate((1,2,3,4)):
    x=50+k*480
    f=[c1,c2,c3,c4][k]; m=[c1_mono,c2_mono,c3_mono,c4_mono][k]
    png(f(),'/tmp/bb.png',300); sh.paste(Image.open('/tmp/bb.png').convert('RGBA'),(x+60,130),Image.open('/tmp/bb.png').convert('RGBA'))
    d.text((x,450),f'{i}. {names[i]}'+('  ★' if i==4 else ''),font=fr,fill='#111')
    d.multiline_text((x,484),blurb[i],font=fs,fill='#555',spacing=4)
    # dark row: full colour small + mono amber + mono light at nav sizes
    png(f(),'/tmp/bb.png',160); im=Image.open('/tmp/bb.png').convert('RGBA'); sh.paste(im,(x,600),im)
    for j,(n,col) in enumerate([(96,AMBER),(48,'#e8e8e8'),(24,'#e8e8e8'),(24,AMBER)]):
        png((small.get(i,m) if n<=32 else m)(),'/tmp/bm.png',n,col); im=Image.open('/tmp/bm.png').convert('RGBA'); sh.paste(im,(x+190+[0,110,175,215][j],600+(96-n)//2+30),im)
    d.text((x+190,760),'mono: 96 · 48 · 24 dp',font=fs,fill='#888')
    # light-row mono
    for j,n in enumerate((48,24)):
        png((small.get(i,m) if n<=32 else m)(),'/tmp/bm.png',n,'#111111'); im=Image.open('/tmp/bm.png').convert('RGBA'); sh.paste(im,(x+[372,428][j],380+(48-n)//2),im)
    # in context: a nav-bar mock
    d.rounded_rectangle([x,820,x+420,900],radius=14,fill='#1e1e1e')
    for t,lab in enumerate(['Parts','Shift','Book']):
        cxx=x+70+t*140
        if lab=='Book':
            d.rounded_rectangle([cxx-32,830,cxx+32,862],radius=16,fill=AMBER); png(small.get(i,m)(),'/tmp/bm.png',24,'#111111')
        else:
            d.ellipse([cxx-9,837,cxx+9,855],outline='#bbb',width=2); png(small.get(i,m)(),'/tmp/bm.png',24,'#e8e8e8')
        if lab=='Book': im=Image.open('/tmp/bm.png').convert('RGBA'); sh.paste(im,(cxx-12,834),im)
        tw=d.textlength(lab,font=fs); d.text((cxx-tw/2,868),lab,font=fs,fill='#eee')
    d.text((x,920),'nav-bar mock (selected)',font=fs,fill='#888')
d.text((50,1060),'Palette: matte black #0a0a0a–#232323 · blind-deboss lip #2e2e2e · amber #FFB300 only as hairline/accent',font=fs,fill='#888')
sh.save('contact-sheet.png'); print('ok')

# ---- Black Book app icon (v2.14; was offered as an alternate to the Fettle F): the watchful book on a matte tile with a hairline amber rim
def alt_icon():
    inner=c4().split('<defs>',1)[1]
    defs,body=inner.split('</defs>',1); body=body.replace('</svg>','')
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64"><defs>{defs}'
            f'<radialGradient id="tile" cx=".35" cy=".25" r="1"><stop offset="0" stop-color="#262626"/><stop offset="1" stop-color="#0b0b0b"/></radialGradient></defs>'
            f'<rect x="1" y="1" width="62" height="62" rx="14" fill="url(#tile)"/>'
            f'<rect x="1.4" y="1.4" width="61.2" height="61.2" rx="13.6" fill="none" stroke="{AMBER}" stroke-opacity=".55" stroke-width=".5"/>'
            f'<g transform="translate(32 32) scale(.8) translate(-32 -32)">{body}</g></svg>')
open('alt-app-icon.svg','w').write(alt_icon())
for n in (192,512): png(alt_icon(), f'alt-app-icon-{n}.png', n)
cur=Image.open('previous-app-icon-fettle-F.png').convert('RGBA').resize((256,256))
alt=Image.open('alt-app-icon-512.png').convert('RGBA').resize((256,256))
cmp=Image.new('RGB',(700,380),'#f4f1ea'); dd=ImageDraw.Draw(cmp)
cmp.paste(cur,(60,40),cur); cmp.paste(alt,(380,40),alt)
dd.text((60,312),'Previous (Fettle): amber F',font=fs,fill='#333'); dd.text((380,312),'v2.14 app icon: the watchful book',font=fs,fill='#333')
cmp.save('app-icon-compare.png')

# ---- v2.14: the app is called Black Book. Export app icon, web icons and splash assets into the app.
import os
APP='/workspace/maintenance-app/prototype'
if os.path.isdir(APP):
    def tile_bleed():  # maskable: full-bleed matte tile, mark inside the safe zone
        inner=c4().split('<defs>',1)[1]; defs,body=inner.split('</defs>',1); body=body.replace('</svg>','')
        return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64"><defs>{defs}<radialGradient id="tile" cx=".35" cy=".25" r="1"><stop offset="0" stop-color="#262626"/><stop offset="1" stop-color="#0b0b0b"/></radialGradient></defs>'
                f'<rect width="64" height="64" fill="url(#tile)"/><g transform="translate(32 32) scale(.62) translate(-32 -32)">{body}</g></svg>')
    def mark_only(scale):
        inner=c4().split('<defs>',1)[1]; defs,body=inner.split('</defs>',1); body=body.replace('</svg>','')
        return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64"><defs>{defs}</defs><g transform="translate(32 32) scale({scale}) translate(-32 -32)">{body}</g></svg>'
    for k,n in dict(mdpi=48,hdpi=72,xhdpi=96,xxhdpi=144,xxxhdpi=192).items():
        png(alt_icon(), f'{APP}/android/app/src/main/res/mipmap-{k}/ic_launcher.png', n)
    png(alt_icon(), f'{APP}/web/icons/Icon-192.png', 192); png(alt_icon(), f'{APP}/web/icons/Icon-512.png', 512)
    png(tile_bleed(), f'{APP}/web/icons/Icon-maskable-192.png', 192); png(tile_bleed(), f'{APP}/web/icons/Icon-maskable-512.png', 512)
    png(alt_icon(), f'{APP}/web/favicon.png', 32); png(alt_icon(), f'{APP}/docs/img/icon.png', 512)
    # Android 12+ splash icon: 288 dp canvas, only the centre 192 dp circle shows -> mark at ~58% of the canvas (xxxhdpi = 4x)
    os.makedirs(f'{APP}/android/app/src/main/res/drawable-nodpi', exist_ok=True)
    png(mark_only(.58), f'{APP}/android/app/src/main/res/drawable-nodpi/splash_icon.png', 1152)
    # pre-12 launch screen: mark + wordmark bitmap, 3x density (drawn at 160 x 200 dp)
    os.makedirs(f'{APP}/android/app/src/main/res/drawable-xxhdpi', exist_ok=True)
    png(mark_only(1), '/tmp/m.png', 330)
    lg=Image.new('RGBA',(480,600),(0,0,0,0)); m_=Image.open('/tmp/m.png').convert('RGBA'); lg.paste(m_,(75,20),m_)
    dl=ImageDraw.Draw(lg); wf=ImageFont.truetype(F+'-Bold.ttf',62); tw=dl.textlength('Black Book',font=wf); dl.text(((480-tw)/2,385),'Black Book',font=wf,fill='#f2f2f2')
    tf=ImageFont.truetype(F+'-Bold.ttf',20); tg='F O R   M A I N T E N A N C E   E N G I N E E R S'; tw=dl.textlength(tg,font=tf); dl.text(((480-tw)/2,470),tg,font=tf,fill=AMBER)
    lg.save(f'{APP}/android/app/src/main/res/drawable-xxhdpi/splash_logo.png')
    open(f'{APP}/web/splash-mark.svg','w').write(c4())
    print('exported app assets')
