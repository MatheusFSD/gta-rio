# Texturas da arquitetura (Etapa 3), geradas por código:  python3 art/texturas/arquitetura_texturas.py <raiz do projeto>
#  atlases/materiais.png: 16 materiais que ladrilham (4 x 4 quadros de 256). RGB = razão entre a cor do ponto e a cor
#    média do material, x 0,5 (a cor média vem da paleta da edificação); A = brilho. A escala em metros está em
#    scripts/city/arquitetura/materiais.gd (cada quadro cobre sempre os mesmos metros, em qualquer edificação).
#  atlases/letreiros.png: 40 letreiros (2 x 20 quadros de 512 x 100). R = letra, G = filete e sombra da letra.
#  atlases/ruido.png: 4 canais de ruído que ladrilha (desgaste, manchas, escorridos, grão).
import os, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter
RAIZ = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else ".")
OUT = os.path.join(RAIZ, "assets", "arquitetura", "atlases")
N = 256
R = np.random.default_rng(1970)


def ruido(cx, cy=None, n=N):
    cy = cy or cx
    g = R.random((cy, cx))
    x = np.arange(n) * cx / n; y = np.arange(n) * cy / n
    i0 = np.floor(x).astype(int) % cx; i1 = (i0 + 1) % cx; f = x - np.floor(x); f = f * f * (3 - 2 * f)
    j0 = np.floor(y).astype(int) % cy; j1 = (j0 + 1) % cy; h = y - np.floor(y); h = (h * h * (3 - 2 * h))[:, None]
    return (g[np.ix_(j0, i0)] * (1 - f) + g[np.ix_(j0, i1)] * f) * (1 - h) + (g[np.ix_(j1, i0)] * (1 - f) + g[np.ix_(j1, i1)] * f) * h


def fbm(c, o=4, cy=None, n=N):
    s = sum(ruido(c * 2 ** k, (cy or c) * 2 ** k, n) * .5 ** k for k in range(o))
    return (s - s.min()) / (s.max() - s.min())


def cinza(v): return np.repeat(np.clip(v, 0, 2)[..., None], 3, -1)


Y, X = np.mgrid[0:N, 0:N]
GRAO = lambda a: (R.random((N, N)) - .5) * a


def fiadas(alt, larg, junta, desloca=.5):
    """Fiadas de tijolos: (id por tijolo, máscara da junta). alt e larg em pixels, divisores de 256."""
    l = Y // alt
    dx = (l % 2 * int(larg * desloca)).astype(int)
    c = ((X + dx) % N) // larg
    j = ((Y % alt) < junta) | (((X + dx) % larg) < junta)
    return l * 64 + c, j


def por_id(ids, a, b):
    t = R.uniform(a, b, int(ids.max()) + 1)
    return t[ids]


def voronoi(q):
    p = R.random((q, 2)) * N
    d = []
    for a, b in p:
        dx = np.abs(X - a); dx = np.minimum(dx, N - dx); dy = np.abs(Y - b); dy = np.minimum(dy, N - dy)
        d.append(np.hypot(dx, dy * 1.4))
    d = np.stack(d); o = np.argsort(d, 0)
    return o[0], np.take_along_axis(d, o[1:2], 0)[0] - np.take_along_axis(d, o[:1], 0)[0]


mats = []
def m(rgb, brilho=0.05):
    rgb = rgb if rgb.ndim == 3 else cinza(rgb)
    mats.append((rgb / rgb.reshape(-1, 3).mean(0), np.broadcast_to(np.asarray(brilho, float), (N, N))))


# 0 reboco: desempenadeira, manchas largas
m(1 + (fbm(5) - .5) * .16 + (fbm(24, 2) - .5) * .10 + GRAO(.05))
# 1 concreto: tábuas da forma, furos dos tensores
tab = Y // 32
c = 1 + por_id(tab, -.09, .09) + (fbm(4, 4, 40) - .5) * .16 + GRAO(.07)
c[(Y % 32) < 2] *= .80
for a in (64, 192):
    for b in (48, 176): c[np.hypot(X - a, Y - b) < 4] *= .55
m(c)
# 2 tijolo furado (bloco cerâmico assentado em fiadas grossas)
ids, j = fiadas(32, 64, 4)
sulco = .06 * np.sign(np.sin(Y / 32 * 2 * np.pi * 4))
t = 1 + por_id(ids, -.2, .16) + sulco + GRAO(.12)
rgb = np.stack([t * 1.04, t * .98, t * .95], -1)
mass = (1.12 + GRAO(.2))[..., None] * np.array([.92, 1.22, 1.45])
rgb = np.where(j[..., None], mass, rgb)
m(rgb)
# 3 tijolo maciço (fiada fina)
ids, j = fiadas(16, 64, 2)
t = 1 + por_id(ids, -.24, .2) + GRAO(.12)
rgb = np.stack([t * 1.03, t * .98, t * .97], -1)
rgb = np.where(j[..., None], (1.05 + GRAO(.15))[..., None] * np.array([.95, 1.25, 1.45]), rgb)
m(rgb)
# 4 pastilha: 32 x 32, poucas peças fora do tom
ids = (Y // 8) * 32 + X // 8
t = 1 + por_id(ids, -.06, .06)
fora = R.random(1024) < .14
t = t * np.where(fora[ids], R.uniform(.72, 1.12, 1024)[ids], 1)
t[((X % 8) < 1) | ((Y % 8) < 1)] *= .78
m(t, .35)
# 5 pedra: placas de granito com veio
ids, j = fiadas(64, 128, 2, 0.5)
t = 1 + por_id(ids, -.1, .1) + (fbm(12, 4) - .5) * .28 + GRAO(.2)
t[j] *= .62
m(t, .3)
# 6 telha cerâmica: canal e capa (u), fiadas (v)
u = (X % 32) / 32; v = (Y % 64) / 64
onda = np.abs(np.sin(np.pi * u))
ids = (Y // 64) * 8 + X // 32
t = (.45 + .75 * onda) * (1 + por_id(ids, -.22, .2)) * (1 - .35 * (v > .9)) * (.86 + .2 * v) + GRAO(.1)
rgb = np.stack([t, t * (1 - .05 * ruido(8)), t * (1 - .08 * ruido(16))], -1) * (1 - .28 * (fbm(4)[..., None] > .66))
m(rgb)
# 7 fibrocimento: ondas, emenda, encardido
t = .78 + .30 * np.sin(2 * np.pi * X / 25.6) + (fbm(5) - .5) * .35 + GRAO(.06)
t[(Y % 128) < 3] *= .6
m(t)
# 8 madeira: tábuas na vertical
ids = X // 32
t = 1 + por_id(ids, -.16, .14) + (fbm(40, 2, 3) - .5) * .35 + GRAO(.05)
t[(X % 32) < 2] *= .5
m(t, .12)
# 9 metal ondulado (vertical), ferrugem nas emendas
o = np.sin(2 * np.pi * X / 12.8)
t = 1 + .24 * o + GRAO(.04)
fer = np.clip((fbm(6, 4) - .6) * 4, 0, 1)[..., None]
rgb = cinza(t) * (1 - fer) + cinza(t) * np.array([.85, .55, .36]) * fer
rgb[(Y % 128) < 3] *= .7
m(rgb, .25)
# 10 laje: concreto lavado pela chuva, juntas, poças secas
t = 1 + (fbm(4, 5) - .5) * .5 + GRAO(.1)
t *= 1 - .22 * (fbm(6, 3) > .62)
t[((X % 128) < 2) | ((Y % 128) < 2)] *= .7
m(t)
# 11 azulejo: 8 x 8, desenho em losango
xx, yy = (X % 32) / 32 - .5, (Y % 32) / 32 - .5
los = (np.abs(np.abs(xx) + np.abs(yy) - .38) < .07) | (np.hypot(xx, yy) < .13)
rgb = np.ones((N, N, 3)) * 1.1
rgb[los] = (.45, .68, 1.0)
rgb[((X % 32) < 1) | ((Y % 32) < 1)] *= .8
m(rgb, .5)
# 12 pedra rústica (irregular)
ids, d = voronoi(64)
t = 1 + por_id(ids, -.25, .25) + (fbm(16, 3) - .5) * .25 + GRAO(.1)
t = np.where(d < 2.2, .55, t)
m(t)
# 13 granilite
t = 1 + GRAO(.05)
t[R.random((N, N)) < .10] *= .72
t[R.random((N, N)) < .07] *= 1.25
m(np.asarray(Image.fromarray(np.uint8(np.clip(t * 110, 0, 255))).filter(ImageFilter.GaussianBlur(.6))) / 110.0, .4)
# 14 lajota de barro
ids = (Y // 32) * 8 + X // 32
t = 1 + por_id(ids, -.16, .16) + GRAO(.08)
t[((X % 32) < 2) | ((Y % 32) < 2)] *= .68
m(t, .1)
# 15 liso
m(1 + (fbm(4) - .5) * .06 + GRAO(.02), .2)

at = np.zeros((N * 4, N * 4, 4))
for i, (rgb, b) in enumerate(mats):
    y, x = i // 4 * N, i % 4 * N
    at[y:y + N, x:x + N, :3] = np.clip(rgb * .5, 0, 1)
    at[y:y + N, x:x + N, 3] = np.clip(b, 0.004, 1)
Image.fromarray(np.uint8(at * 255 + .5), "RGBA").save(os.path.join(OUT, "materiais.png"))

esc = fbm(28, 3, 2) * .7 + fbm(60, 2, 3) * .3
ru = np.stack([fbm(4, 6), fbm(3, 3), (esc - esc.min()) / (esc.max() - esc.min()), R.random((N, N))], -1)
Image.fromarray(np.uint8(ru * 255), "RGBA").save(os.path.join(OUT, "ruido.png"))

# ------------------------------------------------------------------------------------------------ letreiros
CENTRO = ["CAFÉ E BAR", "LIVRARIA", "ALFAIATE", "RELOJOARIA", "BANCO CARIOCA", "ÓTICA CENTRAL", "DESPACHANTE", "LOTERIAS", "PAPELARIA", "FOTO STUDIO", "CHAPELARIA", "DISCOS", "HOTEL", "SEGUROS"]
NORTE = ["PADARIA", "AÇOUGUE", "QUITANDA", "MERCEARIA", "ARMARINHO", "BARBEARIA", "BAR DO ZÉ", "FERRAGENS", "FARMÁCIA", "SAPATARIA", "MÓVEIS", "BORRACHEIRO", "OFICINA", "TINTURARIA"]
SUL = ["BOUTIQUE", "CONFEITARIA", "DROGARIA", "GALETO", "LANCHES", "FLORES", "ANTIGUIDADES", "SORVETES", "CINE ORLA", "PIZZARIA", "MODAS", "TURISMO"]
W, H = 512, 100
FT = "C:/Windows/Fonts/"
fontes = [p for p in (os.path.join(RAIZ, "assets/fonts/Bungee-Regular.ttf"), FT + "impact.ttf", FT + "georgiaz.ttf", FT + "ariblk.ttf", FT + "COOPBL.TTF", FT + "BRUSHSCI.TTF", FT + "ROCKB.TTF") if os.path.exists(p)]
folha = Image.new("RGBA", (W * 2, H * 20), (0, 0, 0, 255))
for i, txt in enumerate(CENTRO + NORTE + SUL):
    f = fontes[(i * 5 + i // 3) % len(fontes)]
    tam = 78
    while True:
        ft = ImageFont.truetype(f, tam)
        b = ft.getbbox(txt)
        if b[2] - b[0] < W - 60 and b[3] - b[1] < H - 34: break
        tam -= 2
    r = Image.new("L", (W, H), 0); g = Image.new("L", (W, H), 0)
    pos = ((W - (b[2] - b[0])) // 2 - b[0], (H - (b[3] - b[1])) // 2 - b[1])
    ImageDraw.Draw(g).text((pos[0] + 3, pos[1] + 4), txt, font=ft, fill=150)
    if i % 3 != 1: ImageDraw.Draw(g).rectangle([7, 7, W - 8, H - 8], outline=255, width=3)
    ImageDraw.Draw(r).text(pos, txt, font=ft, fill=255)
    folha.paste(Image.merge("RGBA", (r, g, Image.new("L", (W, H), 0), Image.new("L", (W, H), 255))), (i % 2 * W, i // 2 * H))
folha.save(os.path.join(OUT, "letreiros.png"))
print("materiais: %d; letreiros: %d com %d fontes" % (len(mats), len(CENTRO + NORTE + SUL), len(fontes)))
