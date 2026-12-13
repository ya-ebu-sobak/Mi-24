"""Собственный рисунок окраски. Атлас строится в памяти при сборке модели."""
from io import BytesIO
from random import Random
import numpy as np
from PIL import Image, ImageDraw

SIZE = (2048, 1536)
RECT = {
    'body': (10, 10, 2038, 312),
    'wing': (10, 330, 876, 1110),
    'fin': (896, 330, 1376, 880),
    'tail': (1396, 330, 2038, 820),
    'chine': (1396, 838, 2038, 1156),
    'side': (896, 1178, 2038, 1526),
    'blue': (10, 1128, 876, 1526),
    'rim': (896, 904, 1376, 1156),
}
SLATE = '#4e5f72'
SHADE = '#24384d'
LIGHT = '#a0baca'
WHITE = '#c5d1d4'
GOLD = '#ec9d42'
PANEL = '#1c394f'
LINE = '#d0e5ea'


def atlas():
    scale = 3
    src = Image.new('RGB', (SIZE[0]*scale, SIZE[1]*scale), SLATE)
    ink = ImageDraw.Draw(src, 'RGBA')
    rng = Random(28)

    def tile(key, color):
        nonlocal area
        area = RECT[key]
        u, v, x, y = area
        ink.rectangle(((u-7)*scale, (v-7)*scale, (x+7)*scale, (y+7)*scale), color)

    def map_pts(pts, offset=0):
        u, v, x, y = area
        return [(round((u + a*(x-u))*scale), round((v + b*(y-v) + offset)*scale)) for a, b in pts]

    def poly(color, *pts):
        ink.polygon(map_pts(pts), color)

    def line(color, width, *pts, offset=0):
        ink.line(map_pts(pts, offset), color, max(1, round(width*scale)), joint='curve')

    def seam(*pts, bolts=False):
        line(PANEL+'22', 3.7, *pts)
        line(LINE+'5a', 1, *pts, offset=1)
        line(PANEL+'a9', 1.07, *pts)
        if bolts:
            coords = map_pts(pts)
            for (x, y), (a, b) in zip(coords, coords[1:]):
                count = int(max(abs(x-a), abs(y-b))/(6*scale))
                for i in range(1, count):
                    p, q = x+(a-x)*i/count, y+(b-y)*i/count+scale*3
                    ink.ellipse((p-2, q-2, p+2, q+2), PANEL+'80')

    def hatch(x, y, w, h):
        d = min(w, h)*.16
        seam((x+d, y), (x+w-d, y), (x+w, y+d), (x+w, y+h-d), (x+w-d, y+h),
             (x+d, y+h), (x, y+h-d), (x, y+d), (x+d, y))

    # Авторская эмблема «Стриж»: три полосы сложенного крыла.
    def swift(x, y, w, h):
        def part(col, *pts):
            poly(col, *((x+i*w, y+j*h) for i, j in pts))
        part(WHITE, (0, .45), (.23, .36), (.62, 0), (.45, .39), (.31, .51), (.24, .43))
        part(WHITE, (.29, .58), (.47, .42), (1, .20), (.54, .56), (.87, .65), (.47, .63))
        part(GOLD, (.27, .58), (.39, .68), (.72, 1), (.43, .84))

    area = ()
    tile('body', SLATE)
    poly(SHADE, (0, 0), (.56, 0), (.32, .14), (.26, .27), (.14, .32), (0, .35))
    poly(LIGHT, (0, .55), (.25, .52), (.55, .65), (.81, .50), (1, .55), (1, 1), (0, 1))
    poly(SHADE, (.01, .62), (.075, .46), (.23, .38), (.355, .22), (.433, .194),
         (.39, .28), (.26, .45), (.09, .54))
    poly(WHITE, (.04, .61), (.09, .51), (.23, .44), (.373, .258), (.416, .228),
         (.388, .257), (.265, .45), (.116, .54))
    poly(GOLD, (.06, .54), (.25, .39), (.345, .269), (.42, .21), (.364, .266), (.246, .42))
    poly('#b2c3cc', (0, 0), (.084, 0), (.101, .48), (.085, 1), (0, 1))
    seam((.084, 0), (.101, .48), (.085, 1))
    for u in [.129, .162, .207, .266, .316, .352, .391, .443, .507, .58, .64, .706, .78, .855, .95]:
        seam((u, 0), (u+.009, .35), (u+.009, .65), (u, 1), bolts=True)
    for v in [.14, .305, .488, .707, .861]:
        seam((.12, v), (.25, v-.02), (.48, v+.025), (.74, v), (.98, v))
    for u, v in [(.143,.66), (.224,.515), (.277,.48), (.336,.46), (.376,.08), (.472,.078),
                 (.536,.17), (.592,.09), (.659,.104), (.755,.14), (.876,.277)]:
        hatch(u, v, .016, .082)
    tile('wing', SLATE)
    for v in [.04, .21, .355, .515, .7, .895]:
        poly('#e9f6ff0b', (0,v), (.74,v), (.71,v+.072), (0,v+.072))
    poly(SHADE, (0,.602), (.34,.682), (1,.766), (1,1), (0,1))
    poly(WHITE, (0,.645), (.30,.711), (1,.788), (1,.819), (.26,.746), (0,.709))
    poly(GOLD, (0,.518), (.36,.666), (.95,.757), (.31,.671), (0,.573))
    poly('#98aebe', (0,0), (.014,0), (.047,1), (0,1))
    swift(.2,.809,.494,.157)
    for u in [.107,.35,.60,.793,.945]:
        seam((u,0), (u-.008,.46), (u+.02,.82), (u,1), bolts=u in [.107,.793])
    for v in [.13,.275,.466,.635,.832,.973]:
        seam((0,v), (.57,v), (.735,v+.022), (1,v+.022))
    for u,v in [(.17,.17), (.65,.055), (.513,.586), (.471,.15), (.163,.363)]:
        hatch(u,v,.042,.061)

    tile('fin', SHADE)
    poly(SLATE, (0,.298), (.64,.745), (1,.763), (1,1), (0,1))
    poly(WHITE, (0,.565), (.68,.778), (1,.789), (1,.836), (.64,.81), (0,.666))
    poly(GOLD, (0,.704), (.77,.843), (1,.858), (1,.872), (.65,.858), (0,.756))
    poly(GOLD, (0,0), (1,0), (1,.056), (.3,.056), (0,.098))
    swift(.164,.13,.667,.484)
    for u in [.089,.31,.78]:
        seam((u,0),(u-.04,.78),(u,.997),bolts=(u==.78))
    for v in [.095,.316,.649,.883]:
        seam((0,v),(.794,v),(1,v-.035))
    hatch(.439,.685,.092,.091)

    for key in ['tail', 'chine', 'blue']:
        tile(key, LIGHT if key == 'blue' else SLATE)
        if key != 'blue':
            poly(SHADE, (0,.51),(1,.93),(1,1),(0,1))
            poly(WHITE, (0,.567),(1,.938),(1,.969),(0,.663))
            poly(GOLD, (0,.714),(.9,.964),(0,.771))
        for u in [.085,.49,.774]:
            seam((u,0), (u-.02,.52), (u,1), bolts=u==.774)
        for v in [.18,.42,.78,.954]:
            seam((0,v), (.58,v+.04), (1,v))

    tile('side', LIGHT)
    poly(SLATE, (0,0),(1,0),(1,.46),(.43,.38),(0,.454))
    poly(SHADE, (0,.44),(.52,.335),(.746,.398),(1,.379),(1,.51),(.75,.511),(.6,.438),(0,.49))
    poly(WHITE, (0,.525),(.64,.427),(1,.479),(1,.52),(.745,.47),(.57,.469),(.03,.54))
    poly(GOLD, (.12,.527),(.62,.478),(.82,.517),(.58,.504))
    for u in [.04,.152,.27,.43,.54,.675,.758,.88,.933]:
        seam((u,.003),(u+.025,.37),(u,.71),(u,.99),bolts=True)
    for v in [.17,.304,.628,.776,.88]:
        seam((.005,v),(.51,v+.02),(.99,v))
    for u in [.19,.35,.55,.79]:
        hatch(u,.57,.046,.127)

    tile('rim', '#646875')
    for i in range(28):
        u = i/28
        poly('#1e3044'+rng.choice(['20','2d','45','35']), (u,0),(u+.035,0),(u+.035,1),(u,1))
        seam((u,.002),(u,.997))
    for v in [.04,.175,.742,.91]:
        seam((0,v),(1,v))

    # Небольшая разница тона между листами обшивки, лёгкие потёртости.
    for key in ['body','wing','fin','side','tail','chine']:
        area = RECT[key]
        x0,y0,x1,y1 = area
        for i in range((x1-x0)*(y1-y0)//500):
            x = rng.uniform(x0+1,x1-14)*scale
            y = rng.uniform(y0+1,y1-2)*scale
            length = scale*rng.uniform(1,12)
            ink.line((x,y,x+length,y+rng.uniform(-2,2)),rng.choice([PANEL+'23',WHITE+'28']),rng.choice([1,2,3]))
    canvas = np.asarray(src.resize(SIZE, Image.Resampling.LANCZOS),dtype='i2')
    clouds = np.zeros(SIZE[::-1])
    noise = np.random.default_rng(125)
    for w,h,amp in [(24,18,3.2),(88,58,2.0),(159,185,1.1)]:
        layer = Image.fromarray(noise.normal(size=(h,w)).astype('f4'))
        clouds += amp*np.asarray(layer.resize(SIZE, Image.Resampling.BICUBIC))
    tone = (np.rint(clouds*.5)*2).astype('i2')
    rgb = np.clip(canvas+tone[:,:,None],0,255).astype('u1')
    out = BytesIO()
    Image.fromarray(rgb).save(out,'PNG', optimize=True)
    return out.getvalue()
