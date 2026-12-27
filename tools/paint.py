"""Original landscape paintings for Fantasywalk, rendered from procedural terrain.
Usage: python3 paint.py OUTDIR [scene ...]   needs numpy scipy numba pillow"""
import sys
import numpy as np
from numba import njit
from scipy.ndimage import gaussian_filter as G, uniform_filter as U, zoom
from PIL import Image

N = 2048          # grid samples; the world is 1024 units wide
S = N / 1024
Y, X = np.mgrid[0:N, 0:N] / S
W, Ht = 1200, 2200


def fbm(seed, b=2, octaves=9, ridge=False, gain=.5):
    r = np.random.default_rng(seed)
    a = np.zeros((N, N)); amp = 1.; f = b; tot = 0
    for _ in range(octaves):
        if f > N // 3: break
        g = np.pad(r.random((f, f)), 2, mode='wrap')
        big = zoom(g, (np.ceil(N / f) * 1.0), order=3 if f < 300 else 1, mode='grid-wrap', grid_mode=True)
        k = int(2 * np.ceil(N / f)); z = big[k:k + N, k:k + N]
        lo, hi = z.min(), z.max(); z = (z - lo) / (hi - lo)
        if ridge: z = (1 - abs(2 * z - 1)) ** 1.6
        a += amp * z; tot += amp; amp *= gain; f *= 2
    return a / tot


def ss(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def hx(s): return np.array([int(s[i:i + 2], 16) for i in (1, 3, 5)]) / 255.
def flat(s): return np.ones((N, N, 3)) * hx(s)
def mix(a, b, t): return a + (b - a) * t[..., None]


def crowns(seed, cell, sharp=1., density=1.):
    """Height field of single tree crowns, plus a random value per tree."""
    r = np.random.default_rng(seed); n = int(1024 / cell); c = 1024 / n
    jx, jy, sz, tint = r.random((n, n)), r.random((n, n)), .6 + .4 * r.random((n, n)), r.random((n, n))
    sz = sz * (r.random((n, n)) < density)
    ix, iy = (X / c).astype(int), (Y / c).astype(int)
    h = np.zeros((N, N)); t = np.zeros((N, N))
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            a, b = (iy + dy) % n, (ix + dx) % n
            d = np.hypot(X / c - (ix + dx + jx[a, b]), Y / c - (iy + dy + jy[a, b]))
            v = np.clip(1 - d / .8, 0, 1) ** sharp * sz[a, b]
            w = v > h; h = np.where(w, v, h); t = np.where(w, tint[a, b], t)
    leaf = np.random.default_rng(seed + 99).random((N, N))
    return h * (.86 + .28 * leaf), np.clip(t + (leaf - .5) * .7, 0, 1)


def light(H, az, k):
    gy, gx = np.gradient(H); gx *= S; gy *= S
    return np.clip(.55 - (gx * np.cos(az) + gy * np.sin(az)) * k, .07, 1.3)


def shade(C, L, warm=(1.25, 1.12, .9), amb=(.07, .1, .15)):
    return C * (L[..., None] * np.array(warm) + np.array(amb))


@njit(cache=True)
def march(H, C, W, Ht, cx, cy, ch, hor, scale, fog, sky, fd, S):
    img = sky.copy(); yb = np.full(W, Ht); n = H.shape[0]; z = 6.; dz = .3
    while z < 1000:
        for x in range(W):
            px = (cx + (x / W - .5) * z) * S; py = (cy + z) * S
            ix = int(np.floor(px)); iy = int(np.floor(py)); fx = px - ix; fy = py - iy
            if iy < 0 or iy >= n - 1: continue
            a = ix % n; b = (ix + 1) % n
            h = (H[iy, a] * (1 - fx) + H[iy, b] * fx) * (1 - fy) + (H[iy + 1, a] * (1 - fx) + H[iy + 1, b] * fx) * fy
            y = max(0, int(hor - (h - ch) / z * scale))
            if y < yb[x]:
                t = 1 - np.exp(-(z / fd) ** 1.5)
                t = min(1., t + max(0., 1 - h / 60.) * .22 * min(1., z / 300.))
                for k in range(3):
                    c = (C[iy, a, k] * (1 - fx) + C[iy, b, k] * fx) * (1 - fy) + (C[iy + 1, a, k] * (1 - fx) + C[iy + 1, b, k] * fx) * fy
                    v = c * (1 - t) + fog[k] * t
                    for yy in range(y, yb[x]): img[yy, x, k] = v
                yb[x] = y
        z += dz; dz *= 1.0035
    return img


def sky(hor, stops, sun, sc, seed, cloud, cc, rad=.045, moons=(), stars=0):
    y, x = np.mgrid[0:Ht, 0:W].astype(float); v = np.clip(y / hor, 0, 1)
    im = np.stack([np.interp(v, [s[0] for s in stops], [hx(s[1])[k] for s in stops]) for k in range(3)], -1)
    d = np.hypot(x - sun[0] * W, y - sun[1] * Ht) / W
    if stars:
        r = np.random.default_rng(seed); p = np.zeros((Ht, W))
        p[r.integers(0, int(hor), stars), r.integers(0, W, stars)] = r.random(stars) ** 3 * 14
        im += (G(p, .9) * (1 - v) ** .6)[..., None]
    im += hx(sc) * np.exp(-d / .22)[..., None] * .5
    n = fbm(seed, 3, 10); f = 1 / (1.12 - v * .95)
    py = (f * 300).astype(int) % N; px = ((x / W - .5) * f * 360 + 1000).astype(int) % N
    c = ss(.47, .72, n[py, px]) * cloud * (1 - .5 * v)
    edge = np.clip((n[(py + 22) % N, px] - n[py, px]) * 5 + .9, .6, 1.25)
    im = mix(im, hx(cc) * ((.72 + .5 * np.exp(-d / .45)) * edge)[..., None], c)
    if rad: im = mix(im, np.array([1.3, 1.24, 1.08]), ss(rad, rad * .88, d))
    for mx, my, r_, col in moons:
        dx, dy = (x - mx * W) / (r_ * W), (y - my * Ht) / (r_ * W); dd = np.hypot(dx, dy)
        tex = n[(y * 1.5).astype(int) % N, (x * 1.5).astype(int) % N]
        im = mix(im, hx(col) * ((.5 + .5 * np.clip(.4 + dx * .5 - dy * .2, .1, 1)) * (.8 + .4 * tex))[..., None], ss(1, .97, dd) * .94)
    return im


def kuwahara(im, r):
    L = im.mean(2); ms = [U(im[..., k], r + 1) for k in range(3)]; m = U(L, r + 1); v = U(L * L, r + 1) - m * m
    out = np.zeros_like(im); bv = np.full(L.shape, 1e9); h = max(1, r // 2)
    for dy in (-h, h):
        for dx in (-h, h):
            vv = np.roll(v, (dy, dx), (0, 1)); w = vv < bv; bv = np.where(w, vv, bv)
            for k in range(3): out[..., k] = np.where(w, np.roll(ms[k], (dy, dx), (0, 1)), out[..., k])
    return out


def finish(im, path, r=4, keep=.4, q=86):
    im = np.clip(im, 0, 1); p = kuwahara(im, r) * (1 - keep) + im * keep
    p = p + (p - G(p, (1.4, 1.4, 0))) * .55
    rg = np.random.default_rng(1); g = G(rg.random(p.shape[:2]), (1, 6)); g = (g - g.mean()) / g.std()
    p = np.clip(p * (1 + .013 * g)[..., None], 0, 1)
    b = G(p, (18, 18, 0)); p = p * .9 + (1 - (1 - p) * (1 - b * .4)) * .1
    p = p[14:-14, 14:-14]
    Image.fromarray((np.clip(p, 0, 1) * 255).astype('uint8')).save(path, quality=q, optimize=True, progressive=True)
    print(path, flush=True)


def render(name, H, C, cam, hor, scale, fog, s, fd):
    finish(march(H, C, W, Ht, 512., cam[0], cam[1], float(hor), float(scale), hx(fog), s, float(fd), S), f'{OUT}/{name}.jpg')


def trail(a, w1, p1, b, w2, p2): return abs(X - (512 + a * np.sin(Y / w1 + p1) + b * np.sin(Y / w2 + p2)))


def hills():
    n, g = fbm(3, 3, 7), fbm(9, 40, 7, gain=.7); d = trail(70, 70, 0, 30, 31, 1)
    H = (n * 95 + fbm(4, 16) * 7) * (1 - .35 * np.exp(-(d / 60) ** 2))
    f = np.maximum(ss(.53, .57, fbm(21, 5)), ss(.012, .004, abs(fbm(31, 7) - .5)) * .9) * ss(9, 16, d)
    t, tt = crowns(5, 4.6); H2 = H + f * t * 8 + g * .8
    C = mix(flat('#6b9a3a'), flat('#cdbb55'), ss(.35, .7, fbm(33, 5))); C = mix(C, flat('#a6bd5a'), ss(.45, .7, g) * .6)
    fl = ss(.74, .8, fbm(35, 200, 3)) * ss(.45, .6, fbm(36, 6)); C = mix(C, flat('#f4ead0'), fl * .8)
    C = mix(C, mix(flat('#27502f'), flat('#5f8a3a'), tt), f * ss(.02, .1, t)); C = mix(C, mix(flat('#e9d49a'), flat('#b99c63'), g), ss(5.5, 3.5, d + g * 2))
    s = sky(1010, [(0, '#3f82b0'), (.5, '#9fcbd0'), (.85, '#fbe3ae'), (1, '#ffd48f')], (.3, .36), '#ffd890', 5, .9, '#fff2d8')
    render('hills', H2, shade(C, light(H2, 2.6, .42)), (10., 122.), 850, 1400, '#f3dcae', s, 640)


def heath():
    n, g = fbm(103, 3, 7), fbm(109, 50, 7, gain=.7); d = trail(60, 60, 2, 20, 23, 0)
    crag = 200 * np.exp(-((X - 590) ** 2 / 95 ** 2 + (Y - 520) ** 2 / 80 ** 2)); R = fbm(112, 10, ridge=True)
    H = (n * 60 + crag * (.62 + .5 * R)) * (1 - .3 * np.exp(-(d / 40) ** 2)) + g * 1.6
    rock = ss(.5, 1., np.hypot(*np.gradient(G(H, 2))) * S); H += rock * R * 14
    C = mix(flat('#8a8a4a'), flat('#7a4f63'), ss(.45, .6, fbm(121, 8))); C = mix(C, flat('#b9a45c'), ss(.45, .7, g) * .7)
    C = mix(C, mix(flat('#6a6a70'), flat('#a39c93'), R), rock); C = mix(C, flat('#cdb98d'), ss(4, 2.4, d + g * 2))
    s = sky(980, [(0, '#33485f'), (.5, '#7f93a4'), (.85, '#d9c3ae'), (1, '#f0cfa0')], (.18, .37), '#ffd3a0', 15, 1., '#d9d6d6')
    render('heath', H, shade(C, light(H, 2.8, .4)), (8., 100.), 820, 1350, '#cbbcae', s, 700)


def _valley(name, seed, d, riv_w, tree1, tree2, snowline, skya, fog, cam, az=.4, rockc=('#50616f', '#8a949c'), camh=105., tall=360, sun=(.66, .27), sunc='#ffdcb0', riverc='#bfe3ea', cloud=.85):
    R = fbm(seed, 4, 9, True); g = fbm(seed + 1, 60, 6, gain=.7); V = ss(18, 300, d)
    H = V * (R * tall + 40) + fbm(seed + 2, 16) * 10 * ss(4, 30, d); riv = ss(riv_w, riv_w * .6, d); H *= 1 - riv
    f = ss(snowline * .8, snowline * .4, H + g * 30) * ss(riv_w + 2, riv_w + 12, d); t, tt = crowns(seed + 3, 4.4, .9); H2 = H + f * t * 9 + g * 2 * (1 - riv)
    C = mix(flat(rockc[0]), flat(rockc[1]), fbm(seed + 4, 30, gain=.7)); C = mix(C, flat('#f5f6f5'), ss(snowline * .95, snowline * 1.25, H + g * 60 - np.hypot(*np.gradient(H)) * S * 14))
    C = mix(C, flat('#6f7f55'), ss(snowline * .8, snowline * .5, H) * (1 - f)); C = mix(C, mix(flat(tree1), flat(tree2), tt), f * ss(.02, .1, t))
    C = shade(C, light(H2, az, .42), (1.2, 1.1, 1.0)); C = mix(C, mix(flat(riverc), flat('#ffffff'), ss(.55, .75, fbm(seed + 5, 120, 4))), riv)
    s = sky(930, skya, sun, sunc, seed + 6, cloud, '#fdeee0'); render(name, H2, C, (cam, camh), 830, 1200, fog, s, 700)


def valley(): _valley('valley', 12, trail(60, 110, .6, 0, 1, 0), 9, '#23483f', '#7d9c52', 170, [(0, '#2e5f8c'), (.55, '#8fbccb'), (1, '#f6d9c0')], '#c9dcdf', 4.)
def snowpass(): _valley('snowpass', 212, trail(45, 80, 2.2, 14, 25, 0), 4, '#1f3540', '#46636a', 52, [(0, '#27476b'), (.5, '#6f97b5'), (1, '#e8d5d2')], '#c3d3e2', 4., camh=95., rockc=('#3f4b5b', '#77828f'), sun=(.4, .3), sunc='#ffe4d0', riverc='#d9e8f2')
def gorge(): _valley('gorge', 312, trail(75, 120, 1.9, 0, 1, 0), 34, '#355238', '#a59a4a', 330, [(0, '#37708e'), (.55, '#a4cbc9'), (1, '#fde0b0')], '#dcdcc4', 6., az=2.6, rockc=('#7a6a5c', '#b8a48a'), camh=80., tall=250, sun=(.52, .3), riverc='#5f9fae')


def gold():
    d = trail(95, 85, 2.2, 0, 1, 0); riv = ss(26, 22, d); g = fbm(52, 60, 6, gain=.7)
    H = (fbm(51, 3, 7) * 60 + 6) * ss(20, 110, d); f = ss(25, 34, d) * ss(760, 700, Y); t, tt = crowns(55, 6, .7)
    H2 = H + f * t * 14 * ss(-60, 60, Y) + ss(700, 1000, Y) * fbm(12, 4, ridge=True) * 260 + g * (1 - riv)
    C = mix(flat('#b8893a'), flat('#7d93a0'), ss(700, 780, Y)); C = mix(C, mix(flat('#c77a22'), flat('#ffdd6a'), tt), f * ss(.02, .1, t))
    C = shade(C, light(H2, 2.7, .3), (1.25, 1.12, .9), (.1, .08, .12)); C = mix(C, mix(flat('#6fb0ba'), flat('#e9e2b0'), ss(.5, .8, fbm(57, 100, 4))), riv)
    s = sky(900, [(0, '#2f7288'), (.6, '#a0cdc4'), (1, '#fbe7b4')], (.42, .3), '#ffe6a0', 25, .8, '#fff6df')
    render('gold', H2, C, (6., 118.), 800, 1300, '#e6dfb8', s, 670)


def marsh():
    n, g = fbm(403, 14, 8), fbm(405, 90, 5, gain=.75); d = trail(50, 45, 1, 25, 17, 0)
    pool = ss(.485, .47, n) * ss(5, 9, d); H = ss(.478, .53, n) * (2 + n * 9 + g * 5 * ss(.5, .6, g)) + ss(650, 1000, Y) * fbm(406, 5, ridge=True) * 190
    t, tt = crowns(407, 7, .8, .06); H2 = H + t * 10 * (1 - pool)
    C = mix(flat('#6a6b43'), flat('#a89a5c'), g); C = mix(C, flat('#4a5a45'), ss(.52, .6, n)); C = mix(C, flat('#6d7684'), ss(640, 760, Y))
    C = shade(C, light(H2, 1.9, .3), (1.1, 1.08, .98)); C = mix(C, mix(flat('#8fa8a4'), flat('#d9d8b8'), ss(150, 600, Y)), pool)
    s = sky(990, [(0, '#3b4a55'), (.5, '#7c8f90'), (1, '#dcd9b4')], (.6, .39), '#eee6b8', 45, 1., '#b8bfb8', rad=.03)
    render('marsh', H2, C, (6., 60.), 850, 1250, '#c3c9b2', s, 480)


def ashpass():
    d = trail(40, 70, .8, 16, 21, 2); R = fbm(462, 7, 9, True); g = fbm(463, 60, 6, gain=.7)
    H = ss(8, 170, d) * (R * 270 + 60) + g * 5 + fbm(464, 20) * 8; C = mix(flat('#33323d'), flat('#77707a'), fbm(465, 20, gain=.65)); C = mix(C, flat('#93887f'), ss(7, 4, d + g * 3))
    s = sky(930, [(0, '#15161f'), (.5, '#3b3a4c'), (.85, '#7f5a5c'), (1, '#c77a58')], (.5, .41), '#ff9a5a', 55, 1., '#4a4450', rad=0)
    render('ashpass', H, shade(C, light(H, 1.6, .4), (1.15, 1., .95), (.05, .06, .1)), (6., 85.), 830, 1200, '#76565a', s, 640)


def volcano():
    R = fbm(62, 5, 10, True); g = fbm(63, 60, 6, gain=.7); r = np.hypot(X - 540, Y - 640); an = np.arctan2(Y - 640, X - 540)
    cone = np.minimum(412 * np.exp(-r / 115), 300 - ss(26, 0, r) * 50) * (1 + .06 * np.sin(an * 17 + R * 6) + .05 * (g - .5))
    p = trail(60, 48, 0, 18, 19, 0); lv = ss(3.6, 1.6, p + g) * ss(640, 600, Y); H = R * 70 + cone + ss(800, 1000, Y) * R * 150 + g * 3 - 6 * ss(12, 0, p) * ss(640, 600, Y)
    C = shade(mix(flat('#3a272f'), flat('#8a4f42'), fbm(64, 24, gain=.65)), light(H, 1.2, .45), (1.25, .95, .9), (.05, .03, .07))
    crack = ss(.022, .006, abs(fbm(66, 9) - .5)) * ss(.45, .62, fbm(67, 4)); hot = np.maximum(lv, crack * .85)
    C = mix(C, mix(flat('#ff6a22'), flat('#ffd27a'), g) * 1.15, hot); C += np.array([.5, .16, .04]) * G(hot, 9)[..., None]; C = mix(C, flat('#ffb457') * 1.2, ss(30, 10, r))
    s = sky(930, [(0, '#1b1426'), (.45, '#642a39'), (.8, '#d9603a'), (1, '#ffab5c')], (.56, .2), '#ff6a2a', 35, 1., '#4a2734', rad=0)
    y, x = np.mgrid[0:Ht, 0:W].astype(float); top = 500; pl = np.exp(-((x - W * (.545 + .12 * (top - y) / top + .03 * np.sin(y / 50))) / (66 + np.clip(top - y, 0, top) * .3)) ** 2) * ss(560, 330, y)
    s = mix(s, hx('#2c1a26') + .3 * hx('#ff7a3a') * np.exp(-np.clip(top - y, 0, 900) / 170)[..., None], pl * .9 * np.clip(.3 + 1.3 * fbm(70, 10)[(y * 1.1).astype(int) % N, x.astype(int) % N], 0, 1))
    render('volcano', H, C, (20., 118.), 830, 1200, '#c65a3c', s, 900)


def lonepeak():
    R = fbm(512, 7, 10, True); g = fbm(513, 60, 6, gain=.7); r = np.hypot((X - 500) * .85, Y - 720)
    H = fbm(514, 5) * 34 + 430 * np.exp(-(r / 150) ** 1.35) * (.66 + .5 * R); lake = ss(.02, .0, (np.hypot((X - 520) / 330, (Y - 270) / 150) - 1) + (fbm(515, 6) - .5) * .8)
    H = H * ss(.0, .5, np.hypot((X - 520) / 330, (Y - 270) / 150) - 1 + (fbm(515, 6) - .5) * .8) + g * 2 * (1 - lake); f = ss(.5, .56, fbm(516, 6)) * ss(75, 45, H) * (1 - lake); t, tt = crowns(517, 4.6); H2 = H + f * t * 9
    C = mix(flat('#7f8a4c'), flat('#b8a660'), g); C = mix(C, mix(flat('#5b5f6b'), flat('#93908f'), R), ss(55, 95, H)); C = mix(C, flat('#f6f5f3'), ss(185, 235, H + g * 60)); C = mix(C, mix(flat('#27483a'), flat('#67813f'), tt), f * ss(.02, .1, t))
    C = shade(C, light(H2, .5, .42)); C = mix(C, mix(flat('#4f86a0'), flat('#f0cfae'), ss(120, 420, Y) * .7), lake)
    s = sky(1000, [(0, '#3a5d8f'), (.5, '#9ab4cb'), (.85, '#f6cfae'), (1, '#ffc48c')], (.82, .38), '#ffc890', 65, .8, '#ffe6d2')
    render('lonepeak', H2, C, (4., 95.), 850, 1200, '#e6cdb8', s, 900)


def plains():
    n, g = fbm(553, 3, 6), fbm(555, 90, 5, gain=.75); d = trail(55, 90, 3, 12, 30, 0); H = n * 46 * (1 - .3 * np.exp(-(d / 50) ** 2)) + g * 2.6 + ss(620, 1000, Y) * fbm(556, 5, ridge=True) * 330
    t, tt = crowns(557, 6, .7); sp = ss(.63, .66, fbm(559, 9)) * ss(8, 14, d) * ss(640, 600, Y); H2 = H + sp * t * 10
    C = mix(flat('#b59a45'), flat('#e0c873'), g); C = mix(C, flat('#7f9446'), ss(.48, .62, fbm(558, 5))); C = mix(C, flat('#66788c'), ss(630, 720, Y)); C = mix(C, flat('#f4f4f6'), ss(150, 200, H) * ss(700, 760, Y)); C = mix(C, mix(flat('#33522d'), flat('#7f9446'), tt), sp * ss(.05, .2, t)); C = mix(C, flat('#e8d5a5'), ss(4, 2.5, d + g))
    s = sky(1000, [(0, '#2f6fae'), (.6, '#9cc6dc'), (1, '#f4e6c8')], (.75, .2), '#fff0cc', 75, .95, '#ffffff')
    render('plains', H2, shade(C, light(H2, .7, .4)), (6., 78.), 850, 1200, '#cfdbdc', s, 760)


def delta():
    n, g = fbm(603, 7, 8), fbm(605, 80, 5, gain=.75); d = trail(120, 130, 1.2, 0, 1, 0); riv = np.maximum(ss(60, 55, d), ss(.02, .012, abs(fbm(607, 4) - .5)) * ss(500, 420, Y))
    H = (n * 22 + 3) * (1 - riv) ** .5 * ss(0, .5, 1 - riv) + ss(640, 1000, Y) * fbm(606, 5, ridge=True) * 260; f = ss(.52, .57, fbm(608, 8)) * (1 - riv) * ss(66, 78, d) * ss(640, 600, Y); t, tt = crowns(609, 5, .7); H2 = H + f * t * 9 + g * 2 * (1 - riv)
    C = mix(flat('#8fa050'), flat('#d2c276'), g); C = mix(C, flat('#7a8ba0'), ss(640, 740, Y)); C = mix(C, mix(flat('#3c6a45'), flat('#93a94e'), tt), f * ss(.02, .1, t)); C = shade(C, light(H2, 2.4, .35)); C = mix(C, mix(flat('#3f8fa6'), flat('#ffe0b4'), ss(60, 520, Y) * .75), riv)
    s = sky(980, [(0, '#3f76a8'), (.5, '#a9c9d6'), (.88, '#ffd9b0'), (1, '#ffc58e')], (.35, .39), '#ffd09a', 85, .85, '#fff0e2')
    render('delta', H2, C, (6., 92.), 850, 1250, '#e8d8c0', s, 700)


def _dunes(name, seed, cols, warm, amb, s, fog, rocks, az=1.35, sandc=('#e09a55', '#c97a48'), rockc=('#7d4434', '#b06c4c')):
    w = fbm(seed, 4, 3) * 260; q = ((Y * .9 + X * .35 + w) / 92) % 1; sh = np.where(q < .7, (q / .7) ** 1.5, ((1 - q) / .3) ** 1.1)
    H = G(sh * 46 * (.4 + fbm(seed + 1, 4, 3)), 2.); d = trail(40, 60, 1, 0, 1, 0); q2 = Y * .7 - X * .3 + w * .7
    rock = ss(.64, .67, fbm(seed + 4, 6, 6)) * ss(*rocks, Y) * ss(20, 40, d); R = fbm(seed + 5, 8, ridge=True); H2 = H + np.sin(q2 / 3.2) * .22 * ss(420, 60, Y) + rock * (60 + 100 * R + 8 * np.sin(R * 40))
    C = mix(flat(sandc[0]), flat(sandc[1]), fbm(seed + 2, 5)); C *= (.94 + .12 * fbm(seed + 7, 200, 3))[..., None]; C = mix(C, mix(flat(rockc[0]), flat(rockc[1]), ss(-.4, .8, np.sin(H2 / 3.5))), rock)
    render(name, H2, shade(C, light(H2, az, .62), warm, amb), (4., 92.), 860, 1250, fog, s, 720)


def dunes(): _dunes('dunes', 82, 0, (1.25, 1.08, .88), (.1, .05, .13), sky(1010, [(0, '#3c5a78'), (.4, '#a08c94'), (.8, '#f0b27c'), (1, '#ffd9a0')], (.76, .4), '#ffcf8a', 45, .35, '#ffe5c4', rad=.035, moons=((.27, .16, .085, '#f4dcc4'), (.47, .25, .034, '#e8b99a'))), '#f0b985', (330, 480))
def dunesnight(): _dunes('dunesnight', 682, 0, (.55, .7, 1.05), (.05, .08, .17), sky(1010, [(0, '#070b1c'), (.5, '#182848'), (.9, '#3f5f82'), (1, '#6c86a0')], (.68, .2), '#8fb0dc', 95, .15, '#5a7090', rad=0, moons=((.68, .2, .1, '#eef0ee'), (.3, .1, .03, '#d8c0b0')), stars=1500), '#4a6584', (150, 300), .9)
def rocklands(): _dunes('rocklands', 782, 0, (1.3, 1.12, .95), (.09, .08, .16), sky(1010, [(0, '#2f79a8'), (.6, '#a9cbd0'), (1, '#f7e0b8')], (.25, .22), '#fff0c8', 97, .3, '#fff6e8', moons=((.8, .12, .03, '#e6e2dc'),)), '#ecd3ae', (200, 330), 2.5, ('#dda566', '#c98a58'), ('#8a4f38', '#cf8c5e'))


ALL = dict(hills=hills, heath=heath, valley=valley, snowpass=snowpass, gold=gold, gorge=gorge, marsh=marsh, ashpass=ashpass, volcano=volcano, lonepeak=lonepeak, plains=plains, delta=delta, dunes=dunes, dunesnight=dunesnight, rocklands=rocklands)
if __name__ == '__main__':
    OUT = sys.argv[1]
    for n in sys.argv[2:] or ALL: ALL[n]()
