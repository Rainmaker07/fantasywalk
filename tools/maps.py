"""Original trail maps for Fantasywalk: one painted relief and one ink version per journey.
Layouts are invented; only the order of the stops and the distances are taken from sources.
Usage: python3 maps.py journeys.json OUTDIR journeyID"""
import json, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy.interpolate import CubicSpline
from scipy.ndimage import distance_transform_edt as edt, zoom, gaussian_filter as G
import paint as P
from paint import fbm, ss, hx, flat, mix, light, crowns, finish, N, S
W = 1200

STYLE = {  # colour bands from the start (bottom) to the end (top), and where woods grow
 'mountdoom': dict(seed=191, aspect=2.4, bands=['#8fb455', '#a9b45a', '#87a05a', '#8f9c78', '#b9a04c', '#8b9a68', '#75867a', '#6b4a4c', '#43262d'], wood=.56, autumn=(.42, .56), snow=1, end='volcano', bare=.76),
 'lonely': dict(seed=291, aspect=1.9, bands=['#7ea65a', '#8b9a72', '#5f8a55', '#4b7a50', '#7d9a5c', '#a49a72'], wood=.47, snow=1, end='peak', bare=.93),
 'edoras': dict(seed=391, aspect=1.7, bands=['#c2b45c', '#cdb95f', '#a9b05a', '#8da75a', '#9aa56a'], wood=.63, snow=1, end='', bare=2),
 'pelargir': dict(seed=491, aspect=1.7, bands=['#a9b565', '#98b05c', '#8dab5c', '#9aa56a'], wood=.6, snow=1, end='', bare=2, river=1),
 'carthag': dict(seed=591, aspect=1.7, bands=['#dba463', '#d2925a', '#c07f52', '#d9a468'], wood=9, snow=0, end='', bare=2, desert=1),
 'flatlands': dict(seed=691, aspect=2.1, bands=['#e2b272', '#e6bb7c', '#dca765', '#e3b577', '#cf9560'], wood=9, snow=0, end='', bare=2, desert=1),
}


def route(k, seed, aspect):
    r = np.random.default_rng(seed); ys = np.linspace(.925, .085, k); ys[1:-1] += r.uniform(-.012, .012, k - 2)
    xs = np.array([(.33 if i % 2 == 0 else .67) for i in range(k)]) + r.uniform(-.05, .05, k)
    cs = CubicSpline(np.arange(k), np.c_[xs, ys]); u = np.linspace(0, k - 1, 40 * (k - 1) + 1); q = cs(u)
    q[:, 0] += .010 * np.sin(u * 9 + seed) * abs(np.sin(u * np.pi)); q[:, 1] += .004 * np.sin(u * 11) * abs(np.sin(u * np.pi))
    return q, [40 * i for i in range(k)]


def spaced(kms, last):
    """Route index of each stop: legs drawn to scale, but never so short that two labels collide."""
    legs = np.diff(kms) / kms[-1]; floor = .055
    short = legs < floor
    for _ in range(8):
        w = np.where(short, floor, legs * (1 - floor * short.sum()) / legs[~short].sum()); short = short | (w < floor)
    return [int(round(v * last)) for v in np.r_[0, np.cumsum(w)]]


def build(jid, kms):
    st = STYLE[jid]; sd = st['seed']; asp = st['aspect']; q, _ = route(len(kms), sd, asp); stops = spaced(kms, len(q) - 1); y, x = np.mgrid[0:N, 0:N] / N
    n = fbm(sd + 1, 5, 9); R = fbm(sd, 9, 9, True); up = 1 - y; bx = x / asp
    m = np.ones((N, N), bool)
    for a, b in zip(q, q[1:]):
        for t in np.linspace(0, 1, 12, endpoint=False):
            c = a + (b - a) * t; m[int(np.clip(c[1] * N, 0, N - 1)), int(np.clip(c[0] * N, 0, N - 1))] = False
    d = edt(m, sampling=(1, 1 / asp)) / N
    rg = np.random.default_rng(sd); mt = np.zeros((N, N)); wx = x + (fbm(sd + 20, 7, 7) - .5) * .34; wy = y + (fbm(sd + 21, 7, 7) - .5) * .34 / asp
    for i in range(9):
        cy = .06 + .11 * i + rg.uniform(-.03, .03); cx = rg.choice([rg.uniform(-.02, .16), rg.uniform(.84, 1.02)])
        mt = np.maximum(mt, np.exp(-(((wx - cx) / asp) ** 2 * 1.2 + (wy - cy) ** 2) / (.045 + .035 * rg.random()) ** 2))
    if jid == 'mountdoom': mt = np.maximum(mt, np.exp(-(((x - .5) / 2.4) ** 2 * .35 + (y - q[stops[5]][1] - .035) ** 2) / .032 ** 2))
    if st.get('desert'): mt *= .75
    mt = np.clip((mt - .16) * 1.25 * (.4 + 1.2 * n), 0, 1) * ss(.008, .03, d)
    lake = np.zeros((N, N))
    if not st.get('desert'):
        f = fbm(sd + 7, 5, 8); lake = ss(.665, .68, f) * ss(.012, .025, d) * (mt < .25) * (up + (n - .5) * .5 < st['bare'] - .05)
        if st.get('river'): lake = np.maximum(lake, ss(.030, .027, abs(bx - (np.interp(y, q[::-1, 1], q[::-1, 0]) + .13) / asp) + .012 * (n - .5)))
    w = fbm(sd + 3, 9, 8); wood = ss(st['wood'] - .02, st['wood'] + .02, w) * (mt < .3) * (lake < .5) * ss(.007, .014, d) * (up + (n - .5) * .5 < st['bare'])
    return st, q, stops, dict(mt=mt, lake=lake, wood=wood, d=d, n=n, R=R, up=up, y=y, x=x)


def ends(q, st): return (q[-1][0] + (.16 if q[-1][0] < .5 else -.16), q[-1][1] - .005)


def painted(jid, st, q, F, path):
    sd = st['seed']; asp = st['aspect']; mt, lake, wood, up, n, R = (F[k] for k in ('mt', 'lake', 'wood', 'up', 'n', 'R'))
    ts = np.linspace(0, 1, len(st['bands'])); u = np.clip(up + (n - .5) * .13, 0, 1); C = np.stack([np.interp(u, ts, [hx(b)[k] for b in st['bands']]) for k in range(3)], -1)
    fine = fbm(sd + 5, 60, 6, gain=.75); C *= (.82 + .36 * fine)[..., None]; C = mix(C, C * np.array([1.12, 1.06, .8]), ss(.5, .6, fbm(sd + 6, 12)))
    H = n * 26 + mt * (R * 150 + 30) + fine * 1.6; ex, ey = ends(q, st); r = np.hypot((F['x'] - ex) / asp, F['y'] - ey)
    if st['end']: H += np.minimum(150 * np.exp(-r / .022), 118 if st['end'] == 'volcano' else 200) * (.7 + .5 * R)
    if st.get('desert'):
        wv = fbm(sd + 8, 4, 3); q_ = (F['y'] * 1024 * asp * .55 + F['x'] * 260 + wv * 420) / 26 % 1; H += np.where(q_ < .7, q_ / .7, (1 - q_) / .3) * 3.2 * (1 - ss(.1, .3, mt))
    t, tt = crowns(sd + 9, 5.2, .8); H2 = H * (1 - lake) + wood * t * 7
    rock = ss(.18, .5, mt); C = mix(C, mix(flat('#6f665e'), flat('#b1a698'), R) if not st.get('desert') else mix(flat('#8c4f37'), flat('#cf8c62'), R), rock * .85)
    if st['snow']: C = mix(C, flat('#f7f7f5'), ss(.42, .62, mt * (R * 1.2 + .25)) * ss(st['bare'] + .02, st['bare'] - .06, up))
    lo, hi = ('#23492f', '#6f9544'); C2 = mix(flat(lo), flat(hi), tt)
    if 'autumn' in st: C2 = mix(C2, mix(flat('#b0671f'), flat('#ffd862'), tt), ss(st['autumn'][0] - .02, st['autumn'][0], up) * ss(st['autumn'][1] + .02, st['autumn'][1], up))
    C = mix(C, C2, wood * ss(.03, .12, t)); C = P.shade(C, light(H2, 3.9, .3), (1.22, 1.12, .95), (.08, .1, .14))
    depth = np.clip(edt(lake > .5) / 60, 0, 1); C = mix(C, mix(flat('#8fd0cc'), flat('#2f7f98'), depth ** .6), lake)
    if st['end'] == 'volcano': C = mix(C, flat('#ff9a3c') * 1.2, ss(.0075, .005, r)); C += np.array([.55, .15, .03]) * np.exp(-r / .02)[..., None] * .8
    C = mix(C, flat('#f3e2b4'), ss(.0032, .002, F['d']) * .8)
    h = int(W * asp) + 28; big = np.stack([zoom(C[..., k], (h / N, (W + 28) / N), order=1) for k in range(3)], -1)
    finish(big, path, r=3, keep=.55, q=84)


def ink(jid, st, q, F, path):
    asp = st['aspect']; w, h = W * 2, int(W * asp) * 2; sd = st['seed']; r = np.random.default_rng(sd + 50)
    paper = fbm(sd + 11, 4, 9, gain=.62); fib = fbm(sd + 12, 150, 4, gain=.8); y, x = F['y'], F['x']
    e = np.minimum(np.minimum(x, 1 - x), np.minimum(y, 1 - y) * asp); T = mix(flat('#efdfb9'), flat('#c9a873'), ss(.35, .8, paper)); T = mix(T, flat('#8d6536'), ss(.05, 0, e + (paper - .5) * .05) * .75); T *= (.95 + .1 * fib)[..., None]
    T = mix(T, flat('#93ab9f'), F['lake'] * .55); im = Image.fromarray((np.clip(T, 0, 1) * 255).astype('uint8')).resize((w, h), Image.BICUBIC); blank = im.copy(); D = ImageDraw.Draw(im); I = (62, 40, 24); I2 = (110, 78, 48)
    at = lambda f, a, b: f[int(np.clip(b / h * N, 0, N - 1)), int(np.clip(a / w * N, 0, N - 1))]
    def pen(pts, wd, col=I):
        pts = np.array(pts, float); pts += r.normal(0, .7, pts.shape); D.line([tuple(p) for p in pts], fill=col, width=wd, joint='curve')
    # shore lines
    L = F['lake'] > .5
    if L.any():
        for sgn, bands in ((L, ((0, 3), (9, 11), (20, 21.5))),):
            dd = edt(sgn, sampling=(asp, 1)) ; mk = np.zeros((N, N), bool)
            for a, b in bands: mk |= (dd > a) & (dd <= b)
            im.paste(I, (0, 0), Image.fromarray((mk * 210).astype('uint8')).resize((w, h), Image.BICUBIC))
    def peak(cx, cy, s, fill, volcano=False):
        n = 9; lx = np.linspace(-1, 0, n); rx = np.linspace(0, 1, n)[1:]; jag = lambda v: s * 1.15 * (1 - abs(v) ** .85) + r.normal(0, s * .035, len(v))
        a = np.c_[cx + lx * s * .8, cy - jag(lx)]; b = np.c_[cx + rx * s * .8, cy - jag(rx)]; a[0, 1] = b[-1, 1] = cy
        if volcano: a = a[:-2]; b = b[1:]
        D.polygon([tuple(p) for p in np.r_[a, b]], fill=fill); ridge = [(cx + s * (.0 + .12 * np.sin(k * 2.2)) + s * .05 * k, cy - s * 1.12 * (1 - k / 6)) for k in range(6)]
        for k in range(int(s / 5)):
            v = .06 + .9 * k / (s / 5); x0 = cx + v * s * .8; y0 = cy - s * 1.15 * (1 - v ** .85); ln = s * (.5 - .32 * v) * r.uniform(.7, 1.1); pen([(x0, y0 + 2), (x0 - ln * .22, y0 + ln * .55), (x0 - ln * .3, min(cy, y0 + ln))], 2)
        pen(a, 4); pen(b, 6); pen(ridge[:4], 2)
        for k in range(3): v = -.25 - .2 * k; pen([(cx + v * s * .8, cy - s * 1.15 * (1 - abs(v) ** .85) + 8), (cx + v * s * .8 + s * .08, cy - s * .8 * (1 - abs(v)) + 6)], 2, I2)
    items = []; g = 0
    for b in np.arange(90, h - 60, 74):
        for a in np.arange(60 + (g % 2) * 50, w - 40, 104):
            aa, bb = a + r.uniform(-26, 26), b + r.uniform(-20, 20); v = at(F['mt'], aa, bb)
            if v > .24 and at(F['d'], aa, bb) > .012: items.append((bb, 'm', aa, 46 + 90 * v * r.uniform(.8, 1.15)))
        g += 1
    for b in np.arange(70, h - 50, 30):
        for a in np.arange(50, w - 40, 36):
            aa, bb = a + r.uniform(-11, 11), b + r.uniform(-9, 9)
            if at(F['wood'], aa, bb) > .5 and at(F['d'], aa, bb) > .007: items.append((bb, 't', aa, r.uniform(15, 23)))
            elif at(F['mt'], aa, bb) < .15 and at(F['lake'], aa, bb) < .1 and at(F['d'], aa, bb) > .01 and r.random() < (.16 if st.get('desert') else .055): items.append((bb, 'd' if st.get('desert') else ('c' if 1 - bb / h > st['bare'] - .1 else 'h'), aa, r.uniform(26, 60)))
    if st['end']: ex, ey = ends(q, st); items.append((ey * h + 90, 'v' if st['end'] == 'volcano' else 'p', ex * w, 210))
    pcol = (232, 213, 172)
    for bb, k, aa, s in sorted(items):
        if k in 'mpv': peak(aa, bb, s, pcol, k == 'v')
        if k == 'v':
            for j in range(5): pen([(aa + (j - 2) * 12 + 22 * np.sin(z / 2.1 + j) + z * 9, bb - s * .95 - z * 17) for z in range(9)], 3, I2)
        if k == 't': D.line([(aa, bb), (aa, bb - s * .5)], fill=I, width=3); D.ellipse([aa - s * .55, bb - s * 1.5, aa + s * .55, bb - s * .35], fill=pcol, outline=I, width=3); D.arc([aa - s * .25, bb - s * 1.35, aa + s * .42, bb - s * .5], -50, 90, fill=I2, width=3)
        if k == 'h': pen([(aa + s * np.cos(z), bb - s * .42 * np.sin(z)) for z in np.linspace(np.pi, .15, 12)], 3); pen([(aa + s * .5, bb - s * .22), (aa + s * .62, bb - 3)], 2, I2)
        if k == 'c': pen([(aa, bb), (aa + s * .3, bb + 8), (aa + s * .5, bb - 5), (aa + s, bb + 6)], 2)
        if k == 'd':
            c = [(aa + s * 1.5 * z, bb - s * .3 * np.sin(np.pi * (z * .5 + .5)) * 1.6) for z in np.linspace(-1, 1, 14)]; pen(c, 3)
            for _ in range(16): u = r.uniform(-.2, 1); D.ellipse([(px := aa + s * 1.4 * u), (py := bb - s * .3 * (1 - u) + r.uniform(2, 20)), px + 3, py + 3], fill=I2)
    m = 44; inner = im.crop((m, m, w - m, h - m)); im.paste(blank); im.paste(inner, (m, m)); D.rectangle([m, m, w - m, h - m], outline=I, width=7); D.rectangle([m + 18, m + 18, w - m - 18, h - m - 18], outline=I, width=2)
    cx, cy, s = (w * .84, h * .955, 78) if q[0][0] < .5 else (w * .16, h * .955, 78)
    D.ellipse([cx - s * 1.25, cy - s * 1.25, cx + s * 1.25, cy + s * 1.25], fill=pcol, outline=I, width=3)
    for i in range(8):
        a = i * np.pi / 4; l = s * (1.15 if i % 2 == 0 else .7); tip = (cx + l * np.sin(a), cy - l * np.cos(a))
        for sg, fl in ((1, I), (-1, pcol)): D.polygon([tip, (cx, cy), (cx + s * .22 * np.sin(a + sg * np.pi / 4), cy - s * .22 * np.cos(a + sg * np.pi / 4))], fill=fl, outline=I)
    im.resize((w // 2, h // 2), Image.LANCZOS).save(path, quality=84, optimize=True, progressive=True); print(path, flush=True)


if __name__ == '__main__':
    src, out, jid = sys.argv[1:4]; js = json.load(open(src)); j = next(j for j in js if j['id'] == jid)
    st, q, stops, F = build(jid, [p['km'] for p in j['stops']])
    json.dump(dict(aspect=st['aspect'], route=[[round(float(a), 4), round(float(b), 4)] for a, b in q], stopIndex=stops), open(f'{out}/{jid}.json', 'w'))
    painted(jid, st, q, F, f'{out}/map_{jid}.jpg'); ink(jid, st, q, F, f'{out}/ink_{jid}.jpg')
