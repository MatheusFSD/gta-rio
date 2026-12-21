# Marcos da cidade (Etapa 3), modelados um a um nas medidas exatas dos volumes da Etapa 2 (a colisão é a dos volumes):
# interpretações originais, no espírito da época, da Central do Brasil, do Paço, do palácio da assembleia, da estação
# das barcas, das igrejas, do chafariz e do obelisco.
#   blender -b --factory-startup --python art/blender/arquitetura_marcos.py -- <raiz do projeto>
# Convenções: origem no centro da planta, no chão; a frente (rua) em -Y; X para a direita de quem olha da rua. Cor por
# vértice em sRGB; A = material: (camada + 0,5) / 16, com as camadas de scripts/city/arquitetura/materiais.gd.
# Saída: assets/arquitetura/especiais/marcos.glb (um objeto por marco).
import bpy, math, os, sys
import numpy as np

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
if "RAIZ" not in globals():
    RAIZ = os.path.abspath(next((a for a in ARGS if not a.startswith("--")), os.getcwd()))
SAIDA = os.path.join(RAIZ, "assets", "arquitetura", "especiais")
sys.path.insert(0, os.path.join(RAIZ, "art", "blender"))
from arq_pecas import Peca

REBOCO, CONCRETO, PEDRA, TELHA, MADEIRA, METAL, LAJE, GRANILITE, LISO = 0, 1, 5, 6, 8, 9, 10, 13, 15


def cor(h, mat=REBOCO, k=1.0):
    return tuple(min(1.0, int(h[i:i + 2], 16) / 255 * k) for i in (0, 2, 4)) + (mat,)


VIDRO, ESCURO = cor("2b3a46", LISO), cor("17150f", LISO)


class Marco(Peca):
    """Peca em que a "cor" é (r, g, b, material) e a oclusão escurece a própria cor."""
    def face(self, pts, c, ao=1.0):
        m = c[3]
        esc = ao if callable(ao) else (lambda p: ao)
        n0 = len(self.c)
        super().face(pts, c[:3], 1.0)
        self.c = self.c[:n0] + [(c[0] * esc(p), c[1] * esc(p), c[2] * esc(p), (m + .5) / 16) for p in pts]

    def vidro(self, x0, x1, z0, z1, d=.012):
        self.pl(VIDRO, x0, x1, z0, z1, d, lambda p: .7 if p[2] > (z0 + z1) * .5 else 1.0)

    # Janela com moldura: cm = cor da moldura, ce = da esquadria.
    def jan(self, x, w, z0, z1, cm, ce, nx=2, nz=3, e=.18, d=.12, verga=True, sac=False):
        a, b = x - w / 2, x + w / 2
        self.vidro(a, b, z0, z1)
        self.quadro(a, b, z0, z1, .07, .06, nx, nz, ce, .04)
        self.moldura(a, b, z0, z1, e, d, not sac, cm)
        if verga: self.cx(cm, a - e * 1.6, b + e * 1.6, z1 + e, z1 + e + .14, 0, d + .16)
        if sac:
            self.cx(cm, a - .4, b + .4, z0 - .16, z0, 0, .62)
            self.grade(a - .35, b + .35, z0, z0 + .95, .58, 8, .03, cor("23211e", METAL))

    def arco_vao(self, x, r, z0, zi, cm, fundo, e=.3, d=.2, n=10, ce=None):
        """Vão em arco: pés-direitos de z0 a zi e meia-volta de raio r em cima."""
        self.pl(fundo, x - r, x + r, z0, zi, .015, .9)
        self.face([(x + math.cos(math.pi * i / n) * r, -.015, zi + math.sin(math.pi * i / n) * r) for i in range(n + 1)], fundo, .75)
        for s in (-1, 1):
            self.cx(cm, *sorted((x + s * r, x + s * (r + e))), z0, zi, 0, d, sem="b")
            self.cx(cm, *sorted((x + s * (r - .06), x + s * (r + e + .08))), zi - .1, zi + .1, 0, d + .07)
        for i in range(n):
            a, b = math.pi * i / n, math.pi * (i + 1) / n
            q = [(x + math.cos(t) * q, zi + math.sin(t) * q) for t, q in ((a, r + e), (b, r + e), (b, r), (a, r))]
            self.face([(u, -d, w) for u, w in q[::-1]], cm)
            self.face([(q[0][0], -d, q[0][1]), (q[0][0], 0, q[0][1]), (q[1][0], 0, q[1][1]), (q[1][0], -d, q[1][1])], cm, .9)
            self.face([(q[2][0], -d, q[2][1]), (q[2][0], 0, q[2][1]), (q[3][0], 0, q[3][1]), (q[3][0], -d, q[3][1])], cm, .6)
        self.cx(cm, x - .16, x + .16, zi + r - .04, zi + r + e + .1, 0, d + .08)
        if ce:
            self.quadro(x - r + .02, x + r - .02, z0, zi, .08, .07, 2, 3, ce, .05)
            for a in (45, 90, 135):
                c, s = math.cos(math.radians(a)) * r, math.sin(math.radians(a)) * r
                self.face([(x - .03, -.05, zi), (x + .03, -.05, zi), (x + c + .03, -.05, zi + s), (x + c - .03, -.05, zi + s)], ce)

    def prisma(self, c, pts, z0, z1, tampa=None, ao=1.0):
        n = len(pts)
        for i in range(n):
            a, b = pts[i], pts[(i + 1) % n]
            self.face([(a[0], a[1], z0), (b[0], b[1], z0), (b[0], b[1], z1), (a[0], a[1], z1)], c, ao)
        if tampa: self.face([(p[0], p[1], z1) for p in pts], tampa)

    def tronco(self, c, a, b, z0, z1, tampa=None, ao=1.0):   # de um anel de pontos a a outro b
        n = len(a)
        for i in range(n):
            j = (i + 1) % n
            self.face([(*a[i], z0), (*a[j], z0), (*b[j], z1), (*b[i], z1)], c, ao)
        if tampa: self.face([(p[0], p[1], z1) for p in b], tampa)

    # Cornija corrida em volta de um retângulo w x d, z = pé dela; passos = [(altura, saliência)].
    def cornija(self, c, w, d, z, passos, cx=0.0, cy=0.0):
        for h, s in passos:
            a, b = w / 2 + s, d / 2 + s
            q = [(cx - a, cy - b), (cx + a, cy - b), (cx + a, cy + b), (cx - a, cy + b)]
            self.em()
            self.prisma(c, q, z, z + h, c)
            self.face([(p[0], p[1], z) for p in q[::-1]], c, .6)
            z += h
        return z


def ret(w, d, cx=0.0, cy=0.0):
    return [(cx - w / 2, cy - d / 2), (cx + w / 2, cy - d / 2), (cx + w / 2, cy + d / 2), (cx - w / 2, cy + d / 2)]


def roda(r, n, cx=0.0, cy=0.0, fase=.5):
    return [(cx + math.cos(2 * math.pi * (i + fase) / n) * r, cy + math.sin(2 * math.pi * (i + fase) / n) * r) for i in range(n)]


def lados(w, d, cx=0.0, cy=0.0):
    """As quatro paredes de um retângulo: (x, y, giro, comprimento)."""
    return [(cx, cy - d / 2, 0, w), (cx + w / 2, cy, 90, d), (cx, cy + d / 2, 180, w), (cx - w / 2, cy, -90, d)]


MARCOS = {}


def marco(nome):
    def deco(fn):
        p = Marco()
        fn(p)
        p.em()
        MARCOS[nome] = p
        return fn
    return deco


# ================================================================================================ Central do Brasil
@marco("central_do_brasil")
def _(p):
    W, D, H = 34.5, 17.3, 15.4
    par, claro, base = cor("cbb79a", GRANILITE), cor("ddd0b8", GRANILITE), cor("6b5a4c", PEDRA)
    esq, bronze = cor("4a4a44", METAL), cor("6a5232", METAL)
    p.prisma(par, ret(W, D), -1.0, H)
    p.face([(x, y, H - .5) for x, y in ret(W - .6, D - .6)], cor("8a8378", LAJE))
    for x, y, g, L in lados(W, D):
        p.em(x, y, 0, g)
        p.cx(base, -L / 2, L / 2, -1.0, 1.1, 0, .12, sem="ed")
        # Térreo: vãos altos com marquise; em cima, as fitas verticais de janelas entre pilastras.
        n = max(3, round((L - 3) / 4.1))
        s = (L - 3.0) / n
        for i in range(n):
            xc = -L / 2 + 1.5 + s * (i + .5)
            p.vidro(xc - s * .36, xc + s * .36, .3, 3.7)
            p.quadro(xc - s * .36, xc + s * .36, .2, 3.7, .09, .1, 4, 1, bronze, .05)
            p.cx(bronze, xc - s * .36, xc + s * .36, 2.6, 2.72, 0, .11, sem="ed")
            for dx in (-.25, .25):
                xa = xc + dx * s
                p.vidro(xa - s * .15, xa + s * .15, 5.3, 13.0)
                p.quadro(xa - s * .15, xa + s * .15, 5.3, 13.0, .06, .07, 2, 9, esq, .04)
                for k in range(3): p.cx(claro, xa - s * .15, xa + s * .15, 7.4 + k * 2.1, 7.95 + k * 2.1, .02, .12, sem="ed")
        for i in range(n + 1):
            xc = -L / 2 + 1.5 + s * i
            p.cx(claro, xc - .42, xc + .42, 1.1, 14.1, 0, .34, sem="b")
            p.cx(claro, xc - .2, xc + .2, 4.9, 14.6, .34, .5, sem="b")
        p.cx(claro, -L / 2, L / 2, 13.3, 13.7, 0, .2, sem="ed")
        p.cx(claro, -L / 2 + .6, L / 2 - .6, 4.15, 4.5, 0, 1.5)     # marquise
        p.cx(bronze, -L / 2 + .6, L / 2 - .6, 4.2, 4.42, 1.5, 1.55)
    p.cornija(claro, W, D, H - .75, [(.3, .3), (.45, .16)])
    for x, y in ((0, -D / 2 - .1), (0, D / 2 + .1)):     # o frontão escalonado das duas frentes maiores
        for k, (w, h) in enumerate(((13.0, .9), (9.0, 1.7), (5.0, 2.5))):
            p.em(x - 6.0, y, H, 0)
            p.cx(claro, -w / 2, w / 2, 0, h, -.35 - .06 * k, .3 + .06 * k, tras=True)
    # A torre.
    cx, tw = 9.74, 12.0
    p.em()
    p.prisma(par, ret(tw, tw, cx), H - .5, 48.4, cor("8a8378", LAJE))
    for x, y, g, L in lados(tw, tw, cx):
        p.em(x, y, 0, g)
        for xa in (-5.35, 5.35): p.cx(claro, xa - .65, xa + .65, H, 47.2, 0, .32, sem="b")
        for i in range(5):
            xc = -3.68 + i * 1.84
            p.vidro(xc - .48, xc + .48, H + 1.6, 37.0)
            p.quadro(xc - .48, xc + .48, H + 1.6, 37.0, .06, .06, 1, 16, esq, .05)
            for k in range(6): p.cx(par, xc - .48, xc + .48, H + 4.4 + k * 3.2, H + 5.5 + k * 3.2, .02, .14, sem="ed")
        for i in range(6): p.cx(claro, -4.6 + i * 1.84 - .2, -4.6 + i * 1.84 + .2, H, 38.2, 0, .3, sem="b")
        p.cx(claro, -5.4, 5.4, 37.0, 37.9, 0, .4, sem="ed")
        # O relógio.
        z = 42.7
        p.cx(claro, -4.3, 4.3, 38.5, 46.9, 0, .22)
        p.face([(math.cos(2 * math.pi * i / 28) * 3.65, -.26, z + math.sin(2 * math.pi * i / 28) * 3.65) for i in range(28)], cor("5a4a34", METAL))
        p.face([(math.cos(2 * math.pi * i / 28) * 3.4, -.3, z + math.sin(2 * math.pi * i / 28) * 3.4) for i in range(28)], cor("f1ecdd", LISO))
        pr = cor("201c18", LISO)
        for h in range(12):
            a = 2 * math.pi * h / 12
            u, v = (math.sin(a), math.cos(a)), (math.cos(a), -math.sin(a))
            l, r0 = (.17, 2.35) if h % 3 == 0 else (.09, 2.6)
            p.face([(u[0] * r + v[0] * w, -.32, z + u[1] * r + v[1] * w) for r, w in ((r0, l), (r0, -l), (3.1, -l), (3.1, l))], pr)
        for a, r, l in ((math.radians(305), 2.0, .16), (math.radians(62), 2.95, .11)):
            u, v = (math.sin(a), math.cos(a)), (math.cos(a), -math.sin(a))
            p.face([(u[0] * q + v[0] * w, -.35, z + u[1] * q + v[1] * w) for q, w in ((-.5, l), (-.5, -l), (r, -l * .5), (r, l * .5))], pr)
    p.cornija(claro, tw, tw, 47.2, [(.4, .5), (.5, .35), (.5, .15)], cx)
    tw2 = 8.64
    p.em()
    p.prisma(par, ret(tw2, tw2, cx), 48.4, 53.0)
    for x, y, g, L in lados(tw2, tw2, cx):
        p.em(x, y, 0, g)
        for i in range(5): p.cx(claro, -3.6 + i * 1.8 - .3, -3.6 + i * 1.8 + .3, 48.4, 53.3 + (.7 if i == 2 else 0), 0, .28, sem="b")
        for i in range(4): p.pl(ESCURO, -2.7 + i * 1.8 - .4, -2.7 + i * 1.8 + .4, 49.4, 52.2, .02)
    p.cornija(claro, tw2, tw2, 52.6, [(.35, .3), (.3, .1)], cx)
    p.em()
    p.tronco(par, ret(6.4, 6.4, cx), ret(4.6, 4.6, cx), 53.2, 54.0, cor("8a8378", LAJE))
    p.cx(esq, cx - .06, cx + .06, 54.0, 58.5, -.06, .06, tras=True)


# ================================================================================================ o Paço
@marco("paco")
def _(p):
    W, D, H, HT = 38.0, 25.0, 10.5, 14.0
    par, pedra, esq = cor("ece6d6"), cor("9a8f80", PEDRA), cor("3f5a49", MADEIRA)
    telha = cor("a8623f", TELHA)
    p.prisma(par, ret(W, D), -1.0, H)
    for x, y, g, L in lados(W, D):
        p.em(x, y, 0, g)
        frente = g in (0, 180)
        p.cx(pedra, -L / 2, L / 2, -1.0, .7, 0, .1, sem="ed")
        for xa in (-L / 2 + .45, L / 2 - .45): p.cx(pedra, xa - .45, xa + .45, .7, H - .5, 0, .14, sem="b")
        p.cx(pedra, -L / 2, L / 2, 5.0, 5.25, 0, .14, sem="ed")
        n = 11 if frente else 7
        s = (L - 2.6) / n
        for i in range(n):
            xc = -L / 2 + 1.3 + s * (i + .5)
            meio = frente and abs(i - n // 2) <= 1
            if meio: p.arco_vao(xc, 1.05, .1, 2.9, pedra, cor("4a3626", MADEIRA), .24, .2, 10, cor("5d4530", MADEIRA))
            else: p.jan(xc, 1.15, 1.45, 3.7, pedra, esq, 2, 4)
            p.jan(xc, 1.2, 5.75, 8.5, pedra, esq, 2, 5, sac=frente)
        if frente:      # o corpo central, com frontão
            for xa in (-s * 1.5 - .3, s * 1.5 + .3): p.cx(pedra, xa - .35, xa + .35, .7, H, 0, .3, sem="b")
            b, h = s * 1.5 + .9, 2.6
            p.face([(-b, -.3, H + .2), (b, -.3, H + .2), (0, -.3, H + .2 + h)], par)
            for q in (((-b - .3, H + .1), (0, H + .1 + h + .3), (0, H + .45 + h + .3), (-b - .3, H + .45)), ((0, H + .1 + h + .3), (b + .3, H + .1), (b + .3, H + .45), (0, H + .45 + h + .3))):
                p.face([(u, -.55, w) for u, w in q], pedra)
                p.face([(q[3][0], -.55, q[3][1]), (q[2][0], -.55, q[2][1]), (q[2][0], 1.6, q[2][1]), (q[3][0], 1.6, q[3][1])], pedra)
            p.face([(math.cos(2 * math.pi * i / 16) * .75, -.34, H + 1.15 + math.sin(2 * math.pi * i / 16) * .75) for i in range(16)], pedra)
            # As águas do telhado do frontão.
            for a, c in (((-b - .3, H + .45), (0, H + .75 + h)), ((0, H + .75 + h), (b + .3, H + .45))):
                p.face([(a[0], -.3, a[1]), (c[0], -.3, c[1]), (c[0], 7.0, c[1]), (a[0], 7.0, a[1])], telha)
    p.cornija(pedra, W, D, H - .5, [(.2, .18), (.2, .34), (.12, .5)])
    b = .65
    q = ret(W + 2 * b, D + 2 * b)
    r = D / 2 + b
    top = [(-W / 2 - b + r, 0), (W / 2 + b - r, 0)]
    z0, z1 = H + .02, HT
    p.em()
    p.face([(*q[0], z0), (*q[1], z0), (*top[1], z1), (*top[0], z1)], telha)
    p.face([(*q[2], z0), (*q[3], z0), (*top[0], z1), (*top[1], z1)], telha)
    p.face([(*q[1], z0), (*q[2], z0), (*top[1], z1)], telha)
    p.face([(*q[3], z0), (*q[0], z0), (*top[0], z1)], telha)
    p.face([(x, y, z0) for x, y in q[::-1]], cor("d8cfbb"), .6)


# ================================================================================================ o palácio da assembleia
@marco("palacio_da_assembleia")
def _(p):
    W, D, H = 44.0, 24.0, 15.0
    par, claro, base = cor("cfc3a8", PEDRA), cor("ddd4bf", REBOCO), cor("a89a80", PEDRA)
    esq, cobre = cor("4a4338", METAL), cor("6f9a86", METAL)
    p.prisma(par, ret(W, D), -1.0, H)
    p.face([(x, y, H - .6) for x, y in ret(W - .8, D - .8)], cor("8a8378", LAJE))
    for x, y, g, L in lados(W, D):
        p.em(x, y, 0, g)
        frente = g in (0, 180)
        p.cx(base, -L / 2, L / 2, -1.0, .8, 0, .3, sem="ed")
        for k in range(5): p.cx(base, -L / 2, L / 2, .85 + k * .68, 1.45 + k * .68, 0, .16, sem="ed")   # rústica do embasamento
        p.cx(claro, -L / 2, L / 2, 4.3, 4.75, 0, .4, sem="ed")
        n = 11 if frente else 6
        s = (L - 3.0) / n
        for i in range(n):
            xc = -L / 2 + 1.5 + s * (i + .5)
            meio = frente and abs(i - n // 2) <= 2
            p.em(x, y, 0, g)
            if meio: p.arco_vao(xc, 1.1, .3, 2.6, claro, ESCURO, .25, .34, 10, cor("5d4530", MADEIRA))
            else: p.jan(xc, 1.2, 1.2, 3.3, claro, esq, 2, 3, d=.24)
            p.jan(xc, 1.5, 5.3, 8.6, claro, esq, 2, 4)
            p.jan(xc, 1.3, 9.7, 11.5, claro, esq, 2, 2, verga=False)
        for i in range(n + 1):      # a colunata: meias-colunas do pórtico, pilastras no resto
            xc = -L / 2 + 1.5 + s * i
            if frente and abs(i - n / 2) <= 3:
                p.cil(claro, xc, -.35, .52, 5.1, 11.9, 10, .45, False)
                p.cx(claro, xc - .7, xc + .7, 4.75, 5.1, 0, 1.0)
                p.cx(claro, xc - .7, xc + .7, 11.9, 12.4, 0, 1.0)
            else:
                p.cx(claro, xc - .4, xc + .4, 4.75, 12.4, 0, .28, sem="b")
                p.cx(claro, xc - .5, xc + .5, 12.0, 12.4, 0, .4)
        if frente:
            b = s * 3 + .9
            p.cx(claro, -b, b, 12.4, 13.4, 0, 1.0)
            p.face([(-b, -.85, 13.4), (b, -.85, 13.4), (0, -.85, 16.6)], par)
            for sg in (-1, 1):
                q = [(sg * (b + .3), 13.35), (0, 16.75), (0, 17.15), (sg * (b + .3), 13.75)]
                if sg > 0: q = [q[1], q[0], q[3], q[2]]
                p.face([(u, -1.2, w) for u, w in q], claro)
                p.face([(q[3][0], -1.2, q[3][1]), (q[2][0], -1.2, q[2][1]), (q[2][0], 1.5, q[2][1]), (q[3][0], 1.5, q[3][1])], cobre)
            p.face([(math.cos(2 * math.pi * i / 16) * .9, -.9, 14.6 + math.sin(2 * math.pi * i / 16) * .9) for i in range(16)], claro)
    p.cornija(claro, W, D, 13.0, [(.3, .2), (.3, .45), (.25, .65)])
    p.cornija(claro, W, D, 14.4, [(.6, .06)])
    # O tambor e a cúpula (12 lados, como o volume).
    cy = 1.0
    p.em()
    p.prisma(par, roda(7.0, 12, 0, cy, 0), 14.4, 19.4)
    for i in range(12):
        a = 2 * math.pi * (i + .5) / 12
        ap = 7.0 * math.cos(math.pi / 12)
        p.em(math.cos(a) * ap, cy + math.sin(a) * ap, 0, math.degrees(a) + 90)
        p.jan(0, 1.1, 15.9, 18.2, claro, esq, 2, 3, verga=False)
        a2 = 2 * math.pi * i / 12
        p.em()
        p.cil(claro, math.cos(a2) * 7.0, cy + math.sin(a2) * 7.0, .34, 15.2, 18.9, 8, .3, False)
    for z, h, r in ((14.9, .3, 7.35), (18.9, .5, 7.5), (19.4, .6, 7.0)): p.prisma(claro, roda(r, 12, 0, cy, 0), z, z + h, claro)
    p.face([(q[0], q[1], 18.9) for q in roda(7.5, 12, 0, cy, 0)[::-1]], claro, .6)
    n, R, z = 6, 5.3, 20.0
    for k in range(n):
        a, b = math.pi / 2 * k / n, math.pi / 2 * (k + 1) / n
        p.tronco(cobre, roda(math.cos(a) * R, 24, 0, cy), roda(max(math.cos(b) * R, .5), 24, 0, cy), z + math.sin(a) * 3.4, z + math.sin(b) * 3.4)
    p.prisma(claro, roda(.8, 8, 0, cy), 23.1, 24.4, claro)
    p.tronco(cobre, roda(.95, 8, 0, cy), roda(.05, 8, 0, cy), 24.4, 25.4)


# ================================================================================================ a estação das barcas
def telhado4(p, c, w, d, z0, z1, cx=0.0, cy=0.0, forro=None):
    q = ret(w, d, cx, cy)
    r = min(w, d) / 2
    if w >= d: top = [(cx - w / 2 + r, cy), (cx + w / 2 - r, cy)]
    else: top = [(cx, cy - d / 2 + r), (cx, cy + d / 2 - r)]
    p.em()
    if w >= d:
        p.face([(*q[0], z0), (*q[1], z0), (*top[1], z1), (*top[0], z1)], c)
        p.face([(*q[2], z0), (*q[3], z0), (*top[0], z1), (*top[1], z1)], c)
        p.face([(*q[1], z0), (*q[2], z0), (*top[1], z1)], c)
        p.face([(*q[3], z0), (*q[0], z0), (*top[0], z1)], c)
    if forro: p.face([(x, y, z0) for x, y in q[::-1]], forro, .6)


@marco("estacao_das_barcas")
def _(p):
    W, D, H = 30.0, 14.0, 8.0
    par, claro, base = cor("d9b25f"), cor("f0ead8"), cor("8d8373", PEDRA)
    esq, tel = cor("2f5a52", MADEIRA), cor("5f8478", METAL)
    p.prisma(par, ret(W, D), -1.0, H - .4)
    for x, y, g, L in lados(W, D):
        p.em(x, y, 0, g)
        p.cx(base, -L / 2, L / 2, -1.0, .8, 0, .12, sem="ed")
        n = 9 if g in (0, 180) else 4
        s = (L - 1.4) / n
        for i in range(n):
            xc = -L / 2 + .7 + s * (i + .5)
            meio = g in (0, 180) and abs(i - n // 2) <= 1
            p.arco_vao(xc, s * .5 - .5, .1 if meio else .8, 3.6, claro, ESCURO if meio else VIDRO, .22, .18, 10, esq)
        for i in range(n + 1):
            xc = -L / 2 + .7 + s * i
            p.cx(claro, xc - .24, xc + .24, .8, 6.6, 0, .3, sem="b")
            p.cx(claro, xc - .34, xc + .34, 6.2, 6.6, 0, .42)
        p.cx(claro, -L / 2, L / 2, 5.75, 6.0, 0, .2, sem="ed")
    p.cornija(claro, W, D, 6.6, [(.25, .3), (.25, .5), (.7, .12)])
    p.em()
    for x, y, g, L in lados(W, D):      # vasos no parapeito
        p.em(x, y, 0, g)
        for i in range(int(L // 4) + 1):
            p.cil(claro, -L / 2 + .3 + (L - .6) * i / int(L // 4), .1, .22, 7.8, 8.5, 8, .1)
    telhado4(p, tel, W - .8, D - .8, 7.5, 9.6)
    # A torre do relógio, sobre a entrada.
    t = 6.0
    p.em()
    p.prisma(par, ret(t, t), 7.4, 15.6)
    for x, y, g, L in lados(t, t):
        p.em(x, y, 0, g)
        for xa in (-2.65, 2.65): p.cx(claro, xa - .35, xa + .35, 7.8, 15.2, 0, .22, sem="b")
        p.arco_vao(0, .95, 8.6, 10.2, claro, VIDRO, .2, .16, 10, esq)
        z = 13.3
        p.face([(math.cos(2 * math.pi * i / 24) * 1.6, -.1, z + math.sin(2 * math.pi * i / 24) * 1.6) for i in range(24)], claro)
        p.face([(math.cos(2 * math.pi * i / 24) * 1.35, -.14, z + math.sin(2 * math.pi * i / 24) * 1.35) for i in range(24)], cor("f6f2e4", LISO))
        pr = cor("201c18", LISO)
        for h in range(12):
            a = 2 * math.pi * h / 12
            u, v = (math.sin(a), math.cos(a)), (math.cos(a), -math.sin(a))
            p.face([(u[0] * r + v[0] * w, -.16, z + u[1] * r + v[1] * w) for r, w in ((1.0, .05), (1.0, -.05), (1.25, -.05), (1.25, .05))], pr)
        for a, r in ((math.radians(300), .75), (math.radians(60), 1.1)):
            u, v = (math.sin(a), math.cos(a)), (math.cos(a), -math.sin(a))
            p.face([(u[0] * q + v[0] * w, -.18, z + u[1] * q + v[1] * w) for q, w in ((-.2, .06), (-.2, -.06), (r, -.03), (r, .03))], pr)
    p.cornija(claro, t, t, 15.2, [(.25, .3), (.25, .5)])
    p.em()
    p.tronco(tel, ret(t + .4, t + .4), ret(3.2, 3.2), 15.7, 17.2)
    p.prisma(claro, roda(1.3, 8), 17.2, 18.1, claro)
    p.tronco(tel, roda(1.6, 8), roda(.06, 8), 18.1, 19.6)


# ================================================================================================ as igrejas
# Volume (escala 1): nave de 22 x 10, beiral a 8 e cumeeira a 11,5; torre de 4,4 x 4 ao lado da fachada, 19 de altura.
# A fachada olha para +X (a ponta da nave onde está a torre); a nave vai de y = -7 a 3, a torre de 3 a 7.
def nave(p, par, tel, pedra, zb=8.0, zc=11.5):
    x0, x1, y0, y1 = -11.0, 11.0, -7.0, 3.0
    ym = (y0 + y1) / 2
    p.em()
    p.prisma(par, [(x0, y0), (x1, y0), (x1, y1), (x0, y1)], -1.0, zb)
    p.face([(x0, y1, zb), (x0, y0, zb), (x0, ym, zc)], par)
    b, k = .45, (zc - zb) / 5.0
    p.face([(x0 - .3, y0 - b, zb - b * k), (x1 - .3, y0 - b, zb - b * k), (x1 - .3, ym, zc), (x0 - .3, ym, zc)], tel)
    p.face([(x1 - .3, y1 + b, zb - b * k), (x0 - .3, y1 + b, zb - b * k), (x0 - .3, ym, zc), (x1 - .3, ym, zc)], tel)
    for y, s in ((y0, 0), (y1, 180)):
        p.em(0, y, 0, s)
        p.cx(pedra, -11, 11, -1.0, .7, 0, .1, sem="ed")
        p.cx(pedra, -11, 11, zb - .55, zb - .25, 0, .22, sem="ed")
    p.em(x0, ym, 0, -90)
    p.cx(pedra, -5, 5, -1.0, .7, 0, .1, sem="ed")


@marco("igreja_colonial")
def _(p):
    par, pedra, tel = cor("f0ebdd"), cor("9b8f7e", PEDRA), cor("a65f3d", TELHA)
    mad, esq = cor("35563f", MADEIRA), cor("3a5a72", MADEIRA)
    nave(p, par, tel, pedra)
    for y, s in ((-7.0, 0), (3.0, 180)):
        p.em(0, y, 0, s)
        for i in range(5):
            if s == 180 and i == 0: continue
            p.jan(-7.6 + i * 3.8, 1.1, 4.2, 6.4, pedra, esq, 2, 3, verga=False)
        p.jan(0, 1.2, .1, 2.6, pedra, mad, 2, 3)
    # A fachada: portada, três janelas do coro, óculo e o frontão de volutas.
    p.em(11.0, -2.0, 0, 90)
    p.cx(pedra, -5, 5, -1.0, .7, 0, .16, sem="ed")
    for xa in (-4.6, 4.6): p.cx(pedra, xa - .4, xa + .4, .7, 8.2, 0, .24, sem="b")
    p.cx(mad, -1.0, 1.0, .1, 3.3, 0, .06)
    for s in (-1, 1):
        for z in ((.4, 1.3), (1.45, 2.3), (2.45, 3.1)): p.almofada(*sorted((s * .1, s * .9)), z[0], z[1], .06, cor("2c4835", MADEIRA))
    p.moldura(-1.0, 1.0, .1, 3.3, .34, .26, False, pedra)
    p.cx(pedra, -1.7, 1.7, 3.64, 3.9, 0, .45)
    p.face([(-1.2, -.3, 3.9), (1.2, -.3, 3.9), (0, -.3, 4.7)], pedra)
    for xa in (-2.9, 0, 2.9): p.jan(xa, 1.15, 5.2, 7.2, pedra, esq, 2, 3, .16, .14)
    p.cx(pedra, -5.2, 5.2, 8.0, 8.4, 0, .4)
    perfil = [(-5.0, 8.4), (5.0, 8.4), (4.7, 9.0), (3.7, 9.3), (3.0, 9.9), (2.7, 10.8), (1.9, 11.5), (1.0, 11.8), (.5, 12.4), (-.5, 12.4), (-1.0, 11.8), (-1.9, 11.5), (-2.7, 10.8), (-3.0, 9.9), (-3.7, 9.3), (-4.7, 9.0)]
    p.face([(x, -.08, z) for x, z in perfil], par)
    p.face([(x, .5, z) for x, z in perfil[::-1]], par, .8)
    for i in range(1, len(perfil)):
        a, b = perfil[i], perfil[(i + 1) % len(perfil)]
        if i == len(perfil) - 1: continue
        p.face([(a[0], -.26, a[1] - .22), (a[0], -.26, a[1] + .06), (b[0], -.26, b[1] + .06), (b[0], -.26, b[1] - .22)][::1], pedra)
        p.face([(a[0], -.26, a[1] + .06), (a[0], .55, a[1] + .06), (b[0], .55, b[1] + .06), (b[0], -.26, b[1] + .06)], pedra)
    p.face([(math.cos(2 * math.pi * i / 14) * .75, -.14, 10.1 + math.sin(2 * math.pi * i / 14) * .75) for i in range(14)], pedra)
    p.face([(math.cos(2 * math.pi * i / 14) * .52, -.17, 10.1 + math.sin(2 * math.pi * i / 14) * .52) for i in range(14)], VIDRO)
    p.cx(pedra, -.09, .09, 12.4, 14.0, -.09, .09, tras=True)
    p.cx(pedra, -.45, .45, 13.3, 13.48, -.09, .09, tras=True)
    # A torre sineira.
    cx, cy, w, d = 8.8, 5.0, 4.4, 4.0
    p.em()
    p.prisma(par, ret(w, d, cx, cy), -1.0, 15.0)
    for x, y, g, L in lados(w, d, cx, cy):
        p.em(x, y, 0, g)
        for xa in (-L / 2 + .3, L / 2 - .3): p.cx(pedra, xa - .3, xa + .3, -1.0, 14.6, 0, .16, sem="b")
        p.arco_vao(0, .72, 11.3, 12.9, pedra, ESCURO, .22, .18)
        if g != -90 and g != 0: p.jan(0, .8, 5.4, 7.0, pedra, esq, 2, 2, .14, .12, False)
        p.cil(cor("7a6a3a", METAL), 0, -.05, .42, 12.0, 12.7, 10, .2)
    for z in (8.0, 10.3): p.cornija(pedra, w, d, z, [(.3, .28)], cx, cy)
    p.cornija(pedra, w, d, 14.5, [(.25, .25), (.25, .45)], cx, cy)
    p.em()
    q = [ret(w * k, d * k, cx, cy) for k in (.94, .98, .84, .5, .22)]
    for a, z in enumerate((15.0, 15.8, 16.8, 17.8)): p.tronco(par if a < 3 else pedra, q[a], q[a + 1], z, (15.8, 16.8, 17.8, 18.4)[a])
    p.cil(pedra, cx, cy, .34, 18.4, 19.0, 8, .05)
    for a in (-1, 1):
        for b in (-1, 1): p.cil(pedra, cx + a * (w / 2 - .3), cy + b * (d / 2 - .3), .26, 15.0, 16.4, 8, .04)


@marco("igreja_neogotica")
def _(p):
    par, pedra, tel = cor("c9b792", GRANILITE), cor("e4dac2"), cor("6b5148", TELHA)
    mad, vitral = cor("54382a", MADEIRA), cor("3b3f6b", LISO)
    nave(p, par, tel, pedra)

    def ogiva(x, w, z0, zi, d=.12, e=.16):
        r = w                         # arco ogival: dois arcos de raio w com centros nas bordas
        n = 5
        esq_ = [(x - w / 2 + r - math.cos(math.radians(60) * i / n) * r, zi + math.sin(math.radians(60) * i / n) * r) for i in range(n + 1)]
        dir_ = [(2 * x - a, b) for a, b in esq_]
        cont = [(x - w / 2, z0), (x + w / 2, z0)] + dir_ + esq_[::-1][1:]
        p.face([(a, -.02, b) for a, b in cont], vitral)
        def fora(q): return (x + (q[0] - x) * (1 + 2 * e / w), z0 + (q[1] - z0) * (1 + e / (zi + r - z0)))
        for i in range(1, len(cont)):
            a, b = cont[i], cont[(i + 1) % len(cont)]
            A, B = fora(a), fora(b)
            p.face([(a[0], -d, a[1]), (A[0], -d, A[1]), (B[0], -d, B[1]), (b[0], -d, b[1])], pedra)
        p.cx(pedra, x - .03, x + .03, z0, zi + r * .7, .02, .06, sem="cb")
        p.cx(pedra, x - w / 2 - e, x + w / 2 + e, z0 - .14, z0, 0, d + .08)

    for y, s in ((-7.0, 0), (3.0, 180)):
        p.em(0, y, 0, s)
        for i in range(6):
            if not (s == 180 and i == 0): ogiva(-8.8 + i * 3.5, 1.1, 2.6, 5.2)
        for i in range(7): p.cx(par, -10.6 + i * 3.5 - .32, -10.6 + i * 3.5 + .32, 0, 6.6, 0, .6)
    p.em(11.0, -2.0, 0, 90)
    p.cx(pedra, -5, 5, -1.0, .7, 0, .16, sem="ed")
    for xa in (-4.5, 4.5):
        p.cx(par, xa - .5, xa + .5, -1.0, 9.0, 0, .5)
        p.tronco(pedra, [(xa - .55, -.55), (xa + .55, -.55), (xa + .55, .5), (xa - .55, .5)], [(xa - .03, -.03), (xa + .03, -.03), (xa + .03, .03), (xa - .03, .03)], 9.0, 11.0)
    p.face([(-5, -.06, 8.0), (5, -.06, 8.0), (0, -.06, 13.0)], par)
    p.face([(5, .5, 8.0), (-5, .5, 8.0), (0, .5, 13.0)], par, .8)
    for s in (-1, 1):
        q = [(s * 5.2, 7.9), (0, 13.1), (0, 13.5), (s * 5.2, 8.3)]
        if s > 0: q = [q[1], q[0], q[3], q[2]]
        p.face([(a, -.3, b) for a, b in q], pedra)
        p.face([(q[3][0], -.3, q[3][1]), (q[2][0], -.3, q[2][1]), (q[2][0], .55, q[2][1]), (q[3][0], .55, q[3][1])], pedra)
    ogiva(0, 2.2, .1, 2.6, .3, .34)
    p.cx(mad, -1.05, 1.05, .1, 2.7, .02, .1)
    p.cx(pedra, -.04, .04, .1, 2.7, .1, .14)
    for R, c, d in ((1.75, pedra, .16), (1.5, vitral, .19)): p.face([(math.cos(2 * math.pi * i / 20) * R, -d, 7.5 + math.sin(2 * math.pi * i / 20) * R) for i in range(20)], c)
    for i in range(8):
        a = math.pi * i / 8
        u, v = (math.cos(a), math.sin(a)), (-math.sin(a), math.cos(a))
        p.face([(u[0] * r + v[0] * w, -.21, 7.5 + u[1] * r + v[1] * w) for r, w in ((-1.5, -.04), (1.5, -.04), (1.5, .04), (-1.5, .04))], pedra)
    p.face([(math.cos(2 * math.pi * i / 12) * .4, -.23, 7.5 + math.sin(2 * math.pi * i / 12) * .4) for i in range(12)], pedra)
    ogiva(-3.0, .8, 3.2, 5.0)
    ogiva(3.0, .8, 3.2, 5.0)
    p.cx(pedra, -.08, .08, 13.4, 15.0, -.08, .08, tras=True)
    p.cx(pedra, -.42, .42, 14.35, 14.52, -.08, .08, tras=True)
    cx, cy, w, d = 8.8, 5.0, 4.4, 4.0
    p.em()
    p.prisma(par, ret(w, d, cx, cy), -1.0, 13.0)
    for x, y, g, L in lados(w, d, cx, cy):
        p.em(x, y, 0, g)
        for xa in (-L / 2 + .3, L / 2 - .3): p.cx(par, xa - .34, xa + .34, -1.0, 11.6, 0, .34)
        ogiva(-.62, .8, 9.4, 11.2)
        ogiva(.62, .8, 9.4, 11.2)
        if g in (90, 180): ogiva(0, .8, 4.0, 5.8)
        p.face([(-L / 2, -.1, 13.2), (L / 2, -.1, 13.2), (0, -.1, 15.4)], par)
    for z in (8.2, 12.9): p.cornija(pedra, w, d, z, [(.3, .22)], cx, cy)
    p.em()
    p.tronco(tel, ret(w * .96, d * .96, cx, cy), ret(.08, .08, cx, cy), 13.2, 18.7)
    p.cx(pedra, cx - .05, cx + .05, 18.5, 19.8, -cy - .05, -cy + .05, tras=True)
    p.cx(pedra, cx - .3, cx + .3, 19.25, 19.37, -cy - .05, -cy + .05, tras=True)
    for a in (-1, 1):
        for b in (-1, 1): p.tronco(pedra, ret(.7, .7, cx + a * (w / 2 - .2), cy + b * (d / 2 - .2)), ret(.05, .05, cx + a * (w / 2 - .2), cy + b * (d / 2 - .2)), 13.2, 15.6)


# ================================================================================================ o chafariz e o obelisco
@marco("chafariz_da_piramide")
def _(p):
    ped, esc, agua = cor("a79c8b", PEDRA), cor("7b7263", PEDRA), cor("4d7f8c", LISO)
    p.prisma(ped, ret(5.2, 5.2), -.8, .55)
    p.prisma(ped, ret(4.5, 4.5), .55, .62, agua)
    for x, y, g, L in lados(5.2, 5.2):
        p.em(x, y, 0, g)
        p.cx(ped, -2.6, 2.6, .45, .75, -.4, .1, tras=True)
    p.em()
    p.prisma(ped, ret(2.9, 2.9), .5, 3.6)
    for x, y, g, L in lados(2.9, 2.9):
        p.em(x, y, 0, g)
        for xa in (-1.2, 1.2): p.cx(esc, xa - .22, xa + .22, .6, 3.2, 0, .14, sem="b")
        p.arco_vao(0, .5, 1.2, 2.1, esc, ESCURO, .14, .1)
        p.cx(esc, -.35, .35, 1.0, 1.2, 0, .45)
    p.cornija(ped, 2.9, 2.9, 3.3, [(.16, .15), (.18, .32), (.12, .22)])
    p.em()
    for x, y, g, L in lados(2.7, 2.7):
        p.em(x, y, 0, g)
        for i in range(6): p.cx(ped, -1.2 + i * .48 - .07, -1.2 + i * .48 + .07, 3.76, 4.3, -.1, .06, tras=True)
        p.cx(ped, -1.35, 1.35, 4.3, 4.42, -.12, .08, tras=True)
    p.em()
    p.tronco(ped, ret(1.9, 1.9), ret(.28, .28), 3.76, 8.4)
    p.cil(cor("7a6a3a", METAL), 0, 0, .3, 8.4, 9.0, 10, .1)


@marco("obelisco")
def _(p):
    ped, esc = cor("b3aa9a", PEDRA), cor("847b6d", PEDRA)
    for w, z0, z1 in ((4.0, -.8, .3), (3.3, .3, .6), (2.6, .6, .9)): p.prisma(ped, ret(w, w), z0, z1, ped)
    p.prisma(esc, ret(2.0, 2.0), .9, 3.0, esc)
    for x, y, g, L in lados(2.0, 2.0):
        p.em(x, y, 0, g)
        p.cx(cor("5a4a2e", METAL), -.6, .6, 1.4, 2.5, 0, .06)
    p.cornija(ped, 2.0, 2.0, 2.8, [(.14, .1), (.14, .24)])
    p.em()
    p.tronco(ped, ret(1.5, 1.5), ret(.95, .95), 3.05, 13.0)
    p.tronco(ped, ret(.95, .95), ret(.03, .03), 13.0, 14.0)


# ================================================================================================ para o Blender e para fora
def montar():
    if bpy.app.background:
        for ob in list(bpy.data.objects): bpy.data.objects.remove(ob, do_unlink=True)
    cena = bpy.data.scenes.get("Marcos") or bpy.data.scenes.new("Marcos")
    for ob in list(cena.collection.objects): bpy.data.objects.remove(ob, do_unlink=True)
    objs = []
    for nome, p in MARCOS.items():
        me = bpy.data.meshes.new("marco_" + nome)
        me.from_pydata(p.v, [], p.f)
        c = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
        c.data.foreach_set("color", np.array(p.c, dtype=np.float32).ravel())
        me.color_attributes.active_color = c
        uv = me.uv_layers.new(name="UVMap")
        idx = np.empty(len(me.loops), dtype=np.int32)
        me.loops.foreach_get("vertex_index", idx)
        uv.data.foreach_set("uv", np.array(p.uv, dtype=np.float32)[idx].ravel())
        me.update()
        ob = bpy.data.objects.new(nome, me)
        cena.collection.objects.link(ob)
        objs.append(ob)
    if bpy.context.window: bpy.context.window.scene = cena
    for ob in bpy.context.view_layer.objects: ob.select_set(ob in objs)
    os.makedirs(SAIDA, exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(SAIDA, "marcos.glb"), export_format="GLB", use_selection=True, export_yup=True, export_apply=True, export_materials="NONE",
        export_vertex_color="ACTIVE", export_all_vertex_colors=True, export_active_vertex_color_when_no_material=True, export_animations=False)
    # Lado a lado na cena (só depois de exportar), para ver no Blender.
    x = 0.0
    for ob in objs:
        ob.location.x = x + ob.dimensions.x / 2
        x += ob.dimensions.x + 8.0
    return objs


OBJS_MARCOS = montar()
print("marcos: " + ", ".join("%s %d tri" % (n, sum(len(f) - 2 for f in p.f)) for n, p in MARCOS.items()))
