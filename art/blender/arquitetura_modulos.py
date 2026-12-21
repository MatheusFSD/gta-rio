# Biblioteca de componentes arquitetônicos (Etapa 3): cada componente é modelado aqui, em metros, uma vez só, e o Godot
# o repete por instância nas ~4.100 edificações (scripts/city/arquitetura).
#   blender -b --factory-startup --python art/blender/arquitetura_modulos.py -- <raiz do projeto> [--sem-render]
# Também roda dentro do Blender aberto (MCP): defina RAIZ e faça exec() deste arquivo; ele usa uma cena própria.
#
# Convenções: origem no pé da parede, no meio da largura; X para a direita de quem olha da rua, Z para cima, a rua em -Y
# (no Godot: x, y para cima, +z para fora). O plano da parede é y = 0; tudo fica dele para fora. Cada módulo de fachada
# ocupa um quadro nominal W x H (a célula da fachada): o jogo o ajusta à célula (H sempre; W se "estica").
# Cor por vértice = peso de cada parte tingível: R vidro, G esquadria, B acabamento; tudo zero = escuro. A = oclusão.
#
# Saídas em assets/arquitetura: modulos/modulos.glb (a geometria), modulos/modulos.json (a tabela) e
# atlases/modulos.png (a vista frontal de cada módulo: RGB = pesos já sombreados, A = o que cobre a parede, com a sombra
# que ele joga nela). O detalhe 3D (LOD 0) e a fachada desenhada (LOD 1) saem do mesmo modelo.
import bpy, math, os, sys, json
import numpy as np

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
if "RAIZ" not in globals():
    RAIZ = os.path.abspath(next((a for a in ARGS if not a.startswith("--")), os.getcwd()))
RENDER = "--sem-render" not in ARGS and globals().get("RENDERIZAR", True)
SAIDA = os.path.join(RAIZ, "assets", "arquitetura")
PX = 256            # lado do quadro de cada módulo no atlas
COLUNAS = 8

sys.path.insert(0, os.path.join(RAIZ, "art", "blender"))
from arq_pecas import Peca, G, F, T, K


MOD = []            # [nome, W, H, estica, classe, peça]


def mod(nome, W, H=3.0, estica=False, classe="andar"):
    def deco(fn):
        p = Peca()
        fn(p, W, H)
        MOD.append([nome, W, H, estica, classe, p])
        return fn
    return deco


# ================================================================================================ pavimento tipo
@mod("jan_correr", 2.4)
def _(p, W, H):
    p.janela(-.8, .8, .95, 2.2, 2)
    p.peitoril(-.8, .8, .95)

@mod("jan_ac", 2.4)
def _(p, W, H):
    p.janela(-.8, .8, .95, 2.2, 2)
    p.peitoril(-.8, .8, .95)
    p.cx(T, .02, .68, .38, .8, 0, .42)
    p.pl(K, .07, .63, .43, .75, .424)
    for k in range(5): p.cx(T, .07, .63, .45 + k * .06, .475 + k * .06, .424, .44, sem="edb")

@mod("jan_basculante", 2.0)
def _(p, W, H):
    p.janela(-.65, .65, .95, 2.25, 2, 4, .035, .04)
    p.peitoril(-.65, .65, .95)

@mod("jan_veneziana", 2.4)
def _(p, W, H):
    p.janela(-.5, .5, .9, 2.25, 2, 2)
    p.folha(-1.04, -.54, .9, 2.25)
    p.folha(.54, 1.04, .9, 2.25)
    p.peitoril(-.55, .55, .9)

@mod("jan_veneziana_fechada", 2.2)
def _(p, W, H):
    p.folha(-.6, 0, .9, 2.25, .02)
    p.folha(0, .6, .9, 2.25, .02)
    p.peitoril(-.6, .6, .9)
    p.cx(T, -.72, .72, 2.25, 2.35, 0, .09)

@mod("jan_guilhotina", 2.0)
def _(p, W, H):
    p.janela(-.5, .5, .65, 2.35, 2, 4, .05, .05)
    p.cx(F, -.5, .5, 1.46, 1.54, 0, .075, sem="ed")
    p.moldura(-.5, .5, .65, 2.35, .14, .08)
    p.cx(T, -.76, .76, 2.49, 2.6, 0, .2)
    p.cx(T, -.7, .7, 2.6, 2.66, 0, .13)
    for x in (-.6, .6): p.cx(T, x - .05, x + .05, .38, .55, 0, .11)

@mod("porta_sacada", 2.0)
def _(p, W, H):
    p.janela(-.52, .52, .12, 2.4, 2, 5, .05, .05)
    p.cx(F, -.52, .52, .12, .75, 0, .045)
    p.moldura(-.52, .52, .12, 2.4, .14, .08, False)
    p.cx(T, -.76, .76, 2.54, 2.66, 0, .2)
    p.cx(T, -.92, .92, -.02, .1, 0, .62)
    for x in (-.7, .7): p.cx(T, x - .06, x + .06, -.24, -.02, 0, .35)
    p.grade(-.88, .88, .1, 1.0, .58, 10)
    for x in (-.88, .88): p.cx(F, x - .012, x + .012, .97, 1.02, 0, .58)

@mod("jan_fita", 3.0, estica=True)
def _(p, W, H):
    p.vidro(-1.5, 1.5, .95, 2.35)
    p.quadro(-1.5, 1.5, .95, 2.35, .05, .06, 3, 1)
    p.cx(F, -1.5, 1.5, 1.85, 1.89, 0, .05, sem="ed")
    p.cx(T, -1.5, 1.5, .84, .95, 0, .16, sem="ed")
    p.cx(T, -1.5, 1.5, 2.35, 2.43, 0, .16, sem="ed")

@mod("pele_vidro", 3.0, estica=True)
def _(p, W, H):
    p.vidro(-1.5, 1.5, .85, 3.0)
    p.pl(T, -1.5, 1.5, 0, .85, .02, .9)
    for x in (-1.5, -.5, .5): p.cx(F, x - .03, x + .03, 0, 3.0, 0, .14, sem="cb")
    p.cx(F, -1.5, 1.5, .8, .88, 0, .09, sem="ed")
    p.cx(F, -1.5, 1.5, -.02, .05, 0, .09, sem="ed")
    p.cx(F, -1.5, 1.5, 2.2, 2.23, 0, .05, sem="ed")

@mod("brise_vertical", 3.0, estica=True)
def _(p, W, H):
    p.vidro(-1.5, 1.5, .7, 2.75)
    p.pl(T, -1.5, 1.5, 0, .7, .02, .8)
    p.cx(F, -1.5, 1.5, .66, .72, 0, .05, sem="ed")
    p.cx(T, -1.5, 1.5, 2.82, 3.0, 0, .5, sem="ed")
    for i in range(6):
        x = -1.5 + 3.0 * (i + .5) / 6
        p.cx(T, x - .035, x + .035, 0, 2.82, .08, .46, tras=True, sem="cb")

@mod("brise_horizontal", 3.0, estica=True)
def _(p, W, H):
    p.vidro(-1.5, 1.5, .8, 2.6)
    p.quadro(-1.5, 1.5, .8, 2.6, .05, .05, 3, 1)
    for k in range(6):
        z = .95 + k * .3
        p.cx(T, -1.5, 1.5, z, z + .045, .1, .5, tras=True, sem="ed")
    for x in (-1.47, 1.47): p.cx(T, x - .03, x + .03, .85, 2.75, .06, .5, sem="b")

@mod("cobogo", 1.8, estica=True)
def _(p, W, H):
    p.pl(K, -.9, .9, .1, 2.85, .012)
    n, m = 6, 9
    for i in range(n + 1):
        x = -.9 + 1.8 * i / n
        p.cx(T, x - .03, x + .03, .1, 2.85, 0, .12, sem="cb")
    for k in range(m + 1):
        z = .1 + 2.75 * k / m
        p.cx(T, -.9, .9, z - .03, z + .03, 0, .115, sem="ed")

def _porta_varanda(p):
    p.vidro(-1.05, 1.05, .16, 2.3)
    p.quadro(-1.05, 1.05, .16, 2.3, .06, .05, 2)

@mod("varanda", 3.2, estica=True)
def _(p, W, H):
    _porta_varanda(p)
    p.cx(T, -1.6, 1.6, 0, .14, 0, 1.15, sem="ed")
    p.cx(T, -1.6, 1.6, .14, 1.08, 1.04, 1.15, tras=True, sem="bed")
    for x in (-1.6, 1.55): p.cx(T, x, x + .05, .14, 2.86, 0, 1.15, sem="cb")

@mod("varanda_grade", 3.2, estica=True)
def _(p, W, H):
    _porta_varanda(p)
    p.cx(T, -1.55, 1.55, 0, .14, 0, 1.1)
    p.grade(-1.5, 1.5, .2, 1.1, 1.06, 13)
    for x in (-1.5, 1.5):
        p.cx(F, x - .015, x + .015, 1.07, 1.12, 0, 1.06)
        p.cx(F, x - .015, x + .015, .19, .23, 0, 1.06)
        for k in range(3): p.cx(F, x - .01, x + .01, .2, 1.1, .3 + k * .28, .32 + k * .28, sem="cb")

@mod("jan_banheiro", 1.4)
def _(p, W, H):
    p.janela(-.32, .32, 1.55, 2.25, 1, 3, .035, .04)
    p.peitoril(-.32, .32, 1.55, .08, .04)

@mod("deco_vertical", 2.2, estica=True)
def _(p, W, H):
    p.janela(-.6, .6, .95, 2.55, 2, 3, .045, .04)
    for x in (-1.1, .84): p.cx(T, x, x + .26, 0, 3.0, 0, .3, sem="cb")
    p.pl(T, -.84, .84, 0, .88, .05, .9)
    for x in (-.45, -.15, .15, .45): p.cx(T, x - .05, x + .05, .06, .82, .05, .1, sem="b")
    p.cx(T, -.84, .84, .86, .95, 0, .14, sem="ed")
    p.cx(T, -.84, .84, 2.62, 3.0, 0, .06, sem="ed")

@mod("deco_faixa", 2.8, estica=True)
def _(p, W, H):
    p.janela(-.95, .95, 1.0, 2.25, 3, 2, .045, .05)
    p.cx(T, -1.4, 1.4, 2.32, 2.42, 0, .42, sem="ed")
    for z in (.3, .5, .7): p.cx(T, -1.4, 1.4, z, z + .07, 0, .07, sem="ed")
    p.cx(T, -1.4, 1.4, .93, 1.0, 0, .12, sem="ed")

@mod("jan_popular", 1.8)
def _(p, W, H):
    p.janela(-.48, .48, 1.0, 1.98, 2, 1, .045, .04)
    p.cx(T, -.6, .6, 1.98, 2.1, 0, .025)
    p.cx(T, -.55, .55, .95, 1.0, 0, .07)

@mod("jan_grade", 2.0)
def _(p, W, H):
    p.janela(-.6, .6, .95, 2.15, 2, 1)
    p.peitoril(-.6, .6, .95, .16)
    p.grade(-.6, .6, .97, 2.15, .13, 8, .018, F, 3)
    for x in (-.6, .6):
        for z in (1.0, 2.12): p.cx(F, x - .012, x + .012, z - .012, z + .012, 0, .13)

@mod("vao_tijolo", 1.8)
def _(p, W, H):
    p.pl(K, -.5, .5, 1.0, 2.0, .01)
    p.cx(T, -.68, .68, 2.0, 2.14, 0, .03)
    p.cx(F, -.5, -.06, 1.0, 2.0, 0, .035)
    p.cx(F, -.46, -.1, 1.1, 1.18, .035, .055)
    p.cx(F, -.46, -.1, 1.82, 1.9, .035, .055)

@mod("jan_colonial", 2.2)
def _(p, W, H):
    p.moldura(-.52, .52, .85, 2.2, .13, .05, True, F)
    p.janela(-.52, .52, .85, 2.2, 2, 3, .04, .035)
    for s in (-1, 1): p.cx(F, *sorted((s * .66, s * 1.08)), .87, 2.18, 0, .05)
    for s in (-1, 1): p.cx(F, *sorted((s * .7, s * 1.04)), 1.0, 1.06, .05, .075)
    for s in (-1, 1): p.cx(F, *sorted((s * .7, s * 1.04)), 1.98, 2.04, .05, .075)

@mod("grelha", 2.8, estica=True)
def _(p, W, H):
    p.vidro(-1.4, 1.4, .95, 2.8)
    p.pl(F, -1.4, 1.4, .1, .95, .02)
    p.quadro(-1.3, 1.3, .92, 2.8, .05, .06, 3, 1, F)
    p.cx(T, -1.4, 1.4, 2.8, 3.1, 0, .42, sem="ed")
    for x in (-1.4, 1.26): p.cx(T, x, x + .14, .1, 2.8, 0, .42, sem="cb")

@mod("tijolo_vidro", 1.4)
def _(p, W, H):
    p.pl(G, -.5, .5, 0, 3.0, .03, .95)
    for i in range(6): p.cx(T, -.51 + i * .2, -.49 + i * .2, 0, 3.0, .03, .045, sem="cb")
    for k in range(15): p.cx(T, -.5, .5, k * .2 - .01, k * .2 + .01, .03, .045, sem="ed")
    for x in (-.62, .5): p.cx(T, x, x + .12, 0, 3.0, 0, .1, sem="cb")

@mod("vitro_industrial", 3.6, estica=True)
def _(p, W, H):
    p.vidro(-1.6, 1.6, .9, 2.6)
    p.quadro(-1.6, 1.6, .9, 2.6, .05, .05, 6, 4, F, .025)
    p.cx(T, -1.72, 1.72, .78, .9, 0, .12)
    p.cx(T, -1.72, 1.72, 2.6, 2.78, 0, .06)

@mod("veneziana_industrial", 2.6)
def _(p, W, H):
    p.pl(K, -1.0, 1.0, 1.1, 2.3, .01)
    p.quadro(-1.0, 1.0, 1.1, 2.3, .06, .1, 1, 1)
    for k in range(7):
        z = 1.18 + k * .155
        p.face([(-.94, -.1, z), (.94, -.1, z), (.94, -.02, z + .12), (-.94, -.02, z + .12)], F, .9)

# ================================================================================================ térreo comercial (4 m)
def _letreiro(p, x0, x1, z0=3.02, z1=3.72, d=.2):
    p.cx(T, x0, x1, z0, z1, 0, d)
    p.cx(F, x0, x1, z0 - .05, z0, 0, d + .03, sem="ed")
    p.cx(F, x0, x1, z1, z1 + .05, 0, d + .03, sem="ed")

@mod("vitrine", 4.0, 4.0, True, "loja")
def _(p, W, H):
    p.pl(F, -1.9, 1.9, 0, .45, .03, .55)
    p.vidro(-1.9, .55, .45, 2.75)
    p.vidro(.6, 1.6, .06, 2.75)
    p.vidro(1.6, 1.9, .45, 2.75)
    p.quadro(-1.9, .55, .45, 2.75, .06, .08, 2)
    p.quadro(.55, 1.6, .02, 2.75, .07, .1, 2, 1)
    p.quadro(1.6, 1.9, .45, 2.75, .06, .08)
    p.cx(F, -1.9, 1.9, 2.75, 2.95, 0, .1)
    p.cx(F, .98, 1.02, 1.0, 1.35, .1, .16)
    p.cx(F, 1.13, 1.17, 1.0, 1.35, .1, .16)
    _letreiro(p, -1.95, 1.95)

def _aco(p, x0, x1, z0, z1, passo=.16):
    n = max(1, round((z1 - z0) / passo))
    h = (z1 - z0) / n
    for k in range(n):
        z = z0 + k * h
        p.face([(x0, -.03, z), (x1, -.03, z), (x1, -.075, z + h * .5), (x0, -.075, z + h * .5)], F, .82)
        p.face([(x0, -.075, z + h * .5), (x1, -.075, z + h * .5), (x1, -.03, z + h), (x0, -.03, z + h)], F, 1.0)

@mod("porta_aco", 3.6, 4.0, True, "loja")
def _(p, W, H):
    _aco(p, -1.6, 1.6, .05, 2.75)
    for x in (-1.68, 1.6): p.cx(F, x, x + .08, 0, 2.75, 0, .11, sem="cb")
    p.cx(F, -1.68, 1.68, 2.75, 3.0, 0, .2)
    p.cx(K, -.12, .12, .1, .16, .075, .1)
    _letreiro(p, -1.75, 1.75)

@mod("porta_aco_meia", 3.6, 4.0, True, "loja")
def _(p, W, H):
    p.pl(K, -1.6, 1.6, 0, 2.0, .012)
    _aco(p, -1.6, 1.6, 2.0, 2.75)
    p.cx(F, -1.6, 1.6, 1.95, 2.02, .02, .1)
    for x in (-1.68, 1.6): p.cx(F, x, x + .08, 0, 2.75, 0, .11, sem="cb")
    p.cx(T, -1.6, .3, 0, .95, .012, .07)
    p.cx(F, -1.62, .34, .95, 1.02, 0, .14)
    for i in range(4): p.cx(T, -1.45 + i * .42, -1.12 + i * .42, 1.02, 1.28 + .12 * (i % 2), .02, .09)
    p.cx(F, -1.68, 1.68, 2.75, 3.0, 0, .2)
    _letreiro(p, -1.75, 1.75)

@mod("boteco", 3.8, 4.0, True, "loja")
def _(p, W, H):
    p.pl(K, -1.75, 1.75, 0, 2.7, .012)
    p.cx(T, -1.75, -.45, 0, 1.12, .012, .1)
    p.cx(T, .85, 1.75, 0, 1.12, .012, .1)
    p.cx(F, -1.78, -.42, 1.12, 1.18, .0, .2)
    p.cx(F, .82, 1.78, 1.12, 1.18, .0, .2)
    for k in range(3): p.cx(F, -1.6, -.6, 1.55 + k * .32, 1.58 + k * .32, .012, .06)
    for k in range(3):
        for i in range(5): p.cx(T if (i + k) % 2 else F, -1.5 + i * .19, -1.42 + i * .19, 1.58 + k * .32, 1.8 + k * .32, .015, .05, sem="b")
    p.cx(T, -1.9, -1.75, 0, 2.85, 0, .14, sem="b")
    p.cx(T, 1.75, 1.9, 0, 2.85, 0, .14, sem="b")
    _aco(p, -1.75, 1.75, 2.45, 2.75)
    p.cx(F, -1.78, 1.78, 2.75, 3.0, 0, .2)
    _letreiro(p, -1.85, 1.85)

@mod("portaria", 3.2, 4.0, False, "loja")
def _(p, W, H):
    p.vidro(-1.0, 1.0, .08, 2.75)
    p.quadro(-1.0, 1.0, .05, 2.75, .06, .09, 4, 1)
    p.cx(F, -1.0, 1.0, 2.15, 2.22, 0, .1, sem="ed")
    for x in (-.08, .08): p.cx(F, x - .02, x + .02, .95, 1.4, .09, .15)
    p.moldura(-1.0, 1.0, 0, 2.75, .34, .14, False)
    p.cx(T, -1.5, 1.5, 3.09, 3.24, 0, .85)
    p.cx(T, -1.4, 1.4, 0, .06, 0, .5)

@mod("portal_deco", 3.4, 4.0, False, "loja")
def _(p, W, H):
    p.vidro(-.8, .8, .1, 2.9)
    p.quadro(-.8, .8, .05, 2.9, .07, .06, 2, 1)
    for z in (.9, 1.5, 2.2): p.cx(F, -.8, .8, z - .025, z + .025, 0, .07, sem="ed")
    for s in (-1, 1): p.cx(F, s * .4 - .02, s * .4 + .02, .1, 2.2, 0, .065, sem="cb")
    for k in range(3):
        e = .8 + k * .22
        for s in (-1, 1): p.cx(T, *sorted((s * e, s * (e + .22))), 0, 3.1 + (2 - k) * .28, 0, .26 - k * .08, sem="b")
    p.cx(T, -.8, .8, 2.9, 3.66, 0, .2)
    for x in (-.45, -.15, .15, .45): p.cx(T, x - .05, x + .05, 2.98, 3.6, .2, .26)
    p.cx(T, -1.3, 1.3, 0, .06, 0, .5)

def _arco(p, r, z0, d, cor=T, e=.2, n=10, cx=0.0):
    pts = [(math.cos(math.pi * i / n), math.sin(math.pi * i / n)) for i in range(n + 1)]
    for i in range(n):
        a, b = pts[i], pts[i + 1]
        q = [(cx + a[0] * (r + e), z0 + a[1] * (r + e)), (cx + b[0] * (r + e), z0 + b[1] * (r + e)), (cx + b[0] * r, z0 + b[1] * r), (cx + a[0] * r, z0 + a[1] * r)]
        p.face([(x, -d, z) for x, z in q[::-1]], cor)
        p.face([(q[0][0], -d, q[0][1]), (q[0][0], 0, q[0][1]), (q[1][0], 0, q[1][1]), (q[1][0], -d, q[1][1])], cor, .9)
        p.face([(q[2][0], -d, q[2][1]), (q[2][0], 0, q[2][1]), (q[3][0], 0, q[3][1]), (q[3][0], -d, q[3][1])], cor, .6)

def _meia_lua(p, r, z0, d, cor, n=10, cx=0.0, ao=1.0):
    p.face([(cx + math.cos(math.pi * i / n) * r, -d, z0 + math.sin(math.pi * i / n) * r) for i in range(n + 1)], cor, ao)

@mod("portal_classico", 3.0, 4.0, False, "loja")
def _(p, W, H):
    p.cx(F, -.8, .8, .05, 2.3, 0, .03, .85)
    _meia_lua(p, .8, 2.3, .02, G, ao=.85)
    for a in (45, 90, 135):
        c, s = math.cos(math.radians(a)) * .8, math.sin(math.radians(a)) * .8
        p.face([(-.02, -.04, 2.3), (.02, -.04, 2.3), (c + .02, -.04, 2.3 + s), (c - .02, -.04, 2.3 + s)], F)
    for s in (-1, 1):
        x0, x1 = sorted((s * .06, s * .74))
        for z in ((.2, .85), (.95, 1.5), (1.6, 2.2)): p.almofada(x0, x1, z[0], z[1], .03)
    p.cx(F, -.02, .02, .05, 2.3, .03, .06)
    p.cx(F, -.8, .8, 2.24, 2.34, 0, .08)
    for s in (-1, 1):
        p.cx(T, *sorted((s * .8, s * 1.08)), 0, 2.3, 0, .16, sem="cb")
        p.cx(T, *sorted((s * .76, s * 1.12)), 2.2, 2.34, 0, .2)
        p.cx(T, *sorted((s * .76, s * 1.12)), 0, .3, 0, .2)
    _arco(p, .8, 2.3, .16, T, .28)
    p.cx(T, -.13, .13, 3.04, 3.46, 0, .26)
    p.cx(T, -1.3, 1.3, 3.5, 3.64, 0, .3)
    p.cx(T, -1.2, 1.2, 0, .06, 0, .55)

@mod("pilotis", 4.0, 4.0, True, "loja")
def _(p, W, H):
    p.pl(K, -2.0, 2.0, 0, 3.62, .008)
    p.vidro(-1.75, 1.75, .3, 2.9, .02)
    p.quadro(-1.75, 1.75, .3, 2.9, .05, .05, 4)
    p.cx(T, -2.0, 2.0, 0, .3, 0, .08, sem="ed")
    p.cx(T, -2.0, 2.0, 3.6, 4.0, 0, .62, sem="ed")
    p.cil(T, 0, -.42, .2, 0, 3.6, 10, tampa=False)

@mod("garagem", 3.6, 4.0, False, "loja")
def _(p, W, H):
    p.pl(K, -1.5, 1.5, 0, 2.6, .01)
    for i in range(12):
        x = -1.5 + 3.0 * (i + .5) / 12
        p.cx(F, x - .09, x + .09, .06, 2.5, .01, .05, sem="cb")
    for z in (.2, 1.3, 2.4): p.cx(F, -1.5, 1.5, z - .04, z + .04, .05, .08, sem="ed")
    p.moldura(-1.5, 1.5, 0, 2.6, .16, .08, False)

@mod("terreo_grade", 2.4, 4.0, False, "loja")
def _(p, W, H):
    p.janela(-.6, .6, 1.2, 3.0, 2, 3, .05, .05)
    p.moldura(-.6, .6, 1.2, 3.0, .16, .1)
    p.grade(-.6, .6, 1.22, 3.0, .14, 7, .022, F, 4)
    p.cx(T, -.85, .85, 3.16, 3.28, 0, .2)

@mod("terreo_servico", 2.4, 4.0, False, "loja")
def _(p, W, H):
    p.janela(-.8, .8, 2.3, 3.0, 4, 1, .04, .04)
    p.peitoril(-.8, .8, 2.3, .1)

@mod("arcada", 3.4, 4.0, True, "loja")
def _(p, W, H):
    p.pl(K, -1.1, 1.1, .5, 2.35, .01)
    _meia_lua(p, 1.1, 2.35, .01, K)
    p.vidro(-.8, .8, .75, 2.3, .015)
    p.quadro(-.8, .8, .75, 2.3, .06, .04, 2, 3)
    p.cx(T, -1.1, 1.1, 0, .5, 0, .1)
    for x in (-1.7, 1.1): p.cx(T, x, x + .6, 0, 2.35, 0, .14, sem="b")
    for x in (-1.7, 1.02): p.cx(T, x, x + .68, 2.25, 2.4, 0, .2)
    _arco(p, 1.1, 2.35, .14, T, .26)
    p.cx(T, -.14, .14, 3.4, 3.78, 0, .22)

# ================================================================================================ térreo das casas (3 m) e galpões
@mod("porta_madeira", 1.6, 3.0, False, "porta")
def _(p, W, H):
    p.cx(F, -.45, .45, .06, 2.15, 0, .035)
    for s in (-1, 1):
        x0, x1 = sorted((s * .06, s * .38))
        for z in ((.2, .75), (.85, 1.35), (1.45, 2.03)): p.almofada(x0, x1, z[0], z[1], .035)
    p.moldura(-.45, .45, .06, 2.15, .1, .07, False)
    p.cx(K, .33, .38, 1.02, 1.1, .035, .08)
    p.cx(T, -.85, .85, 2.42, 2.52, 0, .75)
    p.cx(T, -.65, .65, 0, .06, 0, .45)

@mod("porta_ferro", 1.4, 3.0, False, "porta")
def _(p, W, H):
    p.cx(F, -.41, .41, .02, 2.05, 0, .04)
    p.pl(G, -.28, .28, 1.25, 1.85, .045)
    p.quadro(-.28, .28, 1.25, 1.85, .03, .07, 3, 1)
    for i in range(5): p.cx(F, -.32 + i * .15, -.27 + i * .15, .12, 1.12, .04, .06, sem="b")
    p.cx(T, -.55, .55, 2.05, 2.19, 0, .03)
    p.cx(K, .3, .35, 1.0, 1.08, .04, .08)

@mod("porta_vidro", 2.8, 3.0, False, "porta")
def _(p, W, H):
    p.vidro(-1.2, 1.2, .08, 2.3)
    p.quadro(-1.2, 1.2, .06, 2.3, .06, .06, 3)
    p.cx(T, -1.45, 1.45, 2.42, 2.56, 0, .9)
    p.cx(T, -1.3, 1.3, 0, .06, 0, .5)

@mod("alpendre", 2.6, 2.7, True, "porta")
def _(p, W, H):
    p.pl(K, -1.3, 1.3, .8, 2.35, .008)
    p.vidro(-.5, .1, .95, 2.0, .012)
    p.quadro(-.5, .1, .95, 2.0, .05, .03, 2)
    p.cx(T, -1.3, 1.3, 0, .82, 0, .1, sem="ed")
    p.cx(F, -1.3, 1.3, .82, .9, 0, .18, sem="ed")
    p.cx(T, -1.3, 1.3, 2.3, 2.7, 0, .1, sem="ed")
    for x in (-1.3, 1.12): p.cx(T, x, x + .18, .9, 2.3, 0, .14, sem="cb")

@mod("portao_industrial", 5.4, 5.0, False, "galpao")
def _(p, W, H):
    for i in range(16):
        x = -2.2 + 4.4 * i / 16
        p.face([(x, -.05, .05), (x + .1375, -.09, .05), (x + .1375, -.09, 4.2), (x, -.05, 4.2)], F, .85)
        p.face([(x + .1375, -.09, .05), (x + .275, -.05, .05), (x + .275, -.05, 4.2), (x + .1375, -.09, 4.2)], F, 1.0)
    p.quadro(-2.2, 2.2, .05, 4.2, .12, .13, 2, 3, F, .1)
    p.cx(F, -2.5, 2.5, 4.3, 4.45, 0, .2)
    p.cx(T, -2.6, 2.6, 4.5, 4.75, 0, .08)
    for x in (-2.42, 2.22): p.cx(T, x, x + .2, 0, 4.3, 0, .06, sem="b")

@mod("vitro_alto", 4.0, 5.0, True, "galpao")
def _(p, W, H):
    p.vidro(-1.75, 1.75, 3.1, 4.4)
    p.quadro(-1.75, 1.75, 3.1, 4.4, .06, .06, 7, 3, F, .03)
    p.cx(T, -1.9, 1.9, 2.96, 3.1, 0, .14)
    p.cx(T, -1.9, 1.9, 4.4, 4.6, 0, .07)

@mod("vitro_arco", 4.0, 5.0, True, "galpao")
def _(p, W, H):
    p.vidro(-1.2, 1.2, 1.6, 3.2)
    _meia_lua(p, 1.2, 3.2, .012, G, ao=.8)
    p.quadro(-1.2, 1.2, 1.6, 3.2, .05, .05, 6, 3, F, .03)
    for a in (30, 60, 90, 120, 150):
        c, s = math.cos(math.radians(a)) * 1.2, math.sin(math.radians(a)) * 1.2
        p.face([(-.02, -.045, 3.2), (.02, -.045, 3.2), (c + .02, -.045, 3.2 + s), (c - .02, -.045, 3.2 + s)], F)
    _arco(p, 1.2, 3.2, .1, T, .24)
    p.cx(T, -1.45, 1.45, 1.45, 1.6, 0, .16)

NA_FACHADA = len(MOD)

# ================================================================================================ peças soltas (sem quadro no atlas)
@mod("marquise", 1.0, .4, True, "solta")          # 1 m de testada
def _(p, W, H):
    p.cx(T, -.5, .5, 0, .14, 0, 1.7, sem="ed")
    p.cx(T, -.5, .5, .14, .34, 1.6, 1.7, tras=True, sem="bed")
    p.cx(F, -.5, .5, .02, .1, 1.7, 1.73, sem="ed")

@mod("marquise_curta", 1.0, .3, True, "solta")
def _(p, W, H):
    p.cx(T, -.5, .5, 0, .12, 0, .9)

@mod("toldo", 3.0, 1.2, True, "solta")
def _(p, W, H):
    n = 10
    for i in range(n):
        x0, x1 = -1.5 + 3.0 * i / n, -1.5 + 3.0 * (i + 1) / n
        cor = T if i % 2 == 0 else F
        p.face([(x0, -1.35, .25), (x1, -1.35, .25), (x1, 0, 1.05), (x0, 0, 1.05)], cor)
        p.face([(x0, -1.35, .02), (x1, -1.35, .02), (x1, -1.35, .25), (x0, -1.35, .25)], cor, .92)
        p.face([(x1, -1.33, .25), (x0, -1.33, .25), (x0, 0, 1.03), (x1, 0, 1.03)], cor, .5)
    for x in (-1.5, 1.5): p.face([(x, 0, .3), (x, -1.35, .02), (x, -1.35, .25), (x, 0, 1.05)][::1 if x < 0 else -1], T, .8)

@mod("cornija", 1.0, .7, True, "solta")
def _(p, W, H):
    for z0, z1, d in ((0, .12, .1), (.12, .24, .2), (.24, .34, .34), (.34, .5, .46), (.5, .58, .52)): p.cx(T, -.5, .5, z0, z1, 0, d, sem="ed")
    for x in (-.375, -.125, .125, .375): p.cx(T, x - .06, x + .06, .12, .24, .2, .3)

@mod("friso", 1.0, .2, True, "solta")
def _(p, W, H):
    p.cx(T, -.5, .5, 0, .13, 0, .13, sem="ed")
    p.cx(T, -.5, .5, .13, .19, 0, .19, sem="ed")

@mod("balaustrada", 2.0, .9, True, "solta")
def _(p, W, H):
    p.cx(T, -1, 1, 0, .12, -.12, .12, tras=True)
    p.cx(T, -1, 1, .76, .9, -.12, .12, tras=True)
    p.cx(T, -1, -.8, .12, .76, -.1, .1, tras=True)
    for i in range(6): p.cil(T, -.62 + i * .29, 0, .075, .12, .76, 6, .055, tampa=False)

@mod("coroa_deco", 2.4, 1.6, True, "solta")
def _(p, W, H):
    for k, (w, h) in enumerate(((1.2, .55), (.8, .95), (.42, 1.35))): p.cx(T, -w, w, 0, h, -.12, .1 + .09 * k, tras=True)
    for x in (-.24, 0, .24): p.cx(T, x - .05, x + .05, .1, 1.5 if x == 0 else 1.25, .28, .38)

@mod("pilastra", .5, 1.0, True, "solta")          # 1 m de altura, esticada na vertical
def _(p, W, H):
    p.cx(T, -.25, .25, 0, 1, 0, .2, sem="cb")

@mod("caixa_dagua", 1.4, 1.5, False, "solta")
def _(p, W, H):
    for x in (-.4, .4):
        for y in (-.4, .4): p.cx(T, x - .09, x + .09, 0, .4, -y - .09, -y + .09, .8, tras=True)
    p.cx(T, -.6, .6, .4, .47, -.6, .6, tras=True)
    p.cil(F, 0, 0, .5, .47, 1.2, 12, .6)
    p.cil(F, 0, 0, .65, 1.2, 1.27, 12, .63, ao=.9)
    p.cil(F, 0, 0, .6, 1.27, 1.36, 12, .12)

@mod("caixa_dagua_torre", 2.0, 3.0, False, "solta")
def _(p, W, H):
    p.cx(T, -.7, .7, 0, 1.3, -.7, .7, tras=True)
    p.cx(T, -.85, .85, 1.3, 1.42, -.85, .85, tras=True)
    p.cil(F, 0, 0, .62, 1.42, 2.3, 12, .72)
    p.cil(F, 0, 0, .74, 2.3, 2.5, 12, .15)

@mod("antena", 1.6, 3.2, False, "solta")
def _(p, W, H):
    p.cx(F, -.02, .02, 0, 3.0, -.02, .02, tras=True)
    p.cx(F, -.8, .8, 2.86, 2.89, -.015, .015, tras=True)
    for i in range(7):
        x, c = -.74 + i * .24, .5 - i * .045
        p.cx(F, x - .01, x + .01, 2.87, 2.89, -c, c, tras=True)

@mod("chamine", .7, 1.6, False, "solta")
def _(p, W, H):
    p.cx(T, -.28, .28, -.6, 1.2, -.28, .28, tras=True)
    p.cx(T, -.34, .34, 1.2, 1.3, -.34, .34, tras=True)

@mod("exaustor", 1.0, 1.2, False, "solta")
def _(p, W, H):
    p.cil(F, 0, 0, .3, 0, .6, 10, .3, False)
    p.cil(F, 0, 0, .5, .55, .75, 10, .5)
    p.cil(F, 0, 0, .5, .75, 1.0, 10, .1)

@mod("torre_resfriamento", 3.0, 2.6, False, "solta")
def _(p, W, H):
    p.cx(F, -1.3, 1.3, .3, 2.0, -.9, .9, tras=True)
    for x in (-1.1, 1.1):
        for y in (-.7, .7): p.cx(K, x - .08, x + .08, 0, .3, -y - .08, -y + .08, tras=True)
    for k in range(6): p.cx(T, -1.2, 1.2, .5 + k * .2, .58 + k * .2, .9, .96)
    p.cil(F, -.55, 0, .5, 2.0, 2.4, 12, .5)
    p.cil(F, .65, 0, .5, 2.0, 2.4, 12, .5)

@mod("vergalhoes", .4, .9, False, "solta")
def _(p, W, H):
    p.cx(T, -.14, .14, 0, .18, -.14, .14, tras=True)
    for x, y, h in ((-.09, -.09, .9), (.09, -.09, .75), (-.09, .09, .68), (.09, .09, .86)): p.cx(F, x - .012, x + .012, .18, h, -y - .012, -y + .012, tras=True)

@mod("cano", .2, 1.0, True, "solta")
def _(p, W, H):
    p.cil(F, 0, -.09, .055, 0, 1.0, 6, tampa=False)
    p.cx(F, -.08, .08, .45, .5, 0, .16)

@mod("escada_marinheiro", .6, 1.0, True, "solta")
def _(p, W, H):
    for x in (-.22, .22): p.cx(F, x - .02, x + .02, 0, 1, .16, .2, tras=True, sem="cb")
    for k in range(3): p.cx(F, -.22, .22, .15 + k * .33, .18 + k * .33, .16, .19, tras=True, sem="ed")

@mod("lanternim", 3.0, 1.3, True, "solta")
def _(p, W, H):
    p.cx(F, -1.5, 1.5, 0, .75, -.8, .8, tras=True, sem="c")
    p.face([(-1.5, -1.1, .75), (1.5, -1.1, .75), (1.5, 0, 1.2), (-1.5, 0, 1.2)], T)
    p.face([(1.5, 1.1, .75), (-1.5, 1.1, .75), (-1.5, 0, 1.2), (1.5, 0, 1.2)], T)
    p.face([(1.5, -1.1, .75), (1.5, 1.1, .75), (1.5, 0, 1.2)], T)
    p.face([(-1.5, 1.1, .75), (-1.5, -1.1, .75), (-1.5, 0, 1.2)], T)

@mod("letreiro", 1.0, 1.0, True, "solta")         # a placa pintada: 1 x 1, esticada pelo jogo; o texto vem de outro atlas
def _(p, W, H):
    p.pl(T, -.5, .5, 0, 1, .012)

@mod("placa_vertical", .9, 3.0, False, "solta")
def _(p, W, H):
    for z in (.4, 2.6): p.cx(F, -.02, .02, z - .03, z + .03, 0, .3)
    p.cx(T, -.07, .07, 0, 3.0, .25, 1.05, tras=True)
    p.face([(.075, -.35, .1), (.075, -.95, .1), (.075, -.95, 2.9), (.075, -.35, 2.9)][::-1], F, 1.0)
    p.face([(-.075, -.35, .1), (-.075, -.95, .1), (-.075, -.95, 2.9), (-.075, -.35, 2.9)], F, 1.0)

@mod("pinha", .5, .9, False, "solta")
def _(p, W, H):
    p.cx(T, -.18, .18, 0, .22, -.18, .18, tras=True)
    p.cil(T, 0, 0, .1, .22, .34, 8, .2, False)
    p.cil(T, 0, 0, .2, .34, .56, 8, .17, False)
    p.cil(T, 0, 0, .17, .56, .88, 8, .02)

@mod("poste_varanda", .2, 1.0, True, "solta")
def _(p, W, H):
    p.cx(F, -.06, .06, 0, 1, -.06, .06, tras=True, sem="cb")


# ================================================================================================ para o Blender e para fora
def montar():
    cena = bpy.data.scenes.get("Modulos") or bpy.data.scenes.new("Modulos")
    for ob in list(cena.collection.objects): bpy.data.objects.remove(ob, do_unlink=True)
    objs = []
    for nome, W, H, estica, classe, p in MOD:
        me = bpy.data.meshes.new("mod_" + nome)
        me.from_pydata(p.v, [], p.f)
        cor = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
        cor.data.foreach_set("color", np.array(p.c, dtype=np.float32).ravel())
        me.color_attributes.active_color = cor
        uv = me.uv_layers.new(name="UVMap")
        idx = np.empty(len(me.loops), dtype=np.int32)
        me.loops.foreach_get("vertex_index", idx)
        uv.data.foreach_set("uv", np.array(p.uv, dtype=np.float32)[idx].ravel())
        me.update()
        ob = bpy.data.objects.new(nome, me)
        cena.collection.objects.link(ob)
        objs.append(ob)
    return cena, objs


def material(nome, modo):
    m = bpy.data.materials.get(nome) or bpy.data.materials.new(nome)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    if modo == "pesos":     # a cor é o peso, sem luz
        e = nt.nodes.new("ShaderNodeEmission")
        a = nt.nodes.new("ShaderNodeAttribute")
        a.attribute_name = "Col"
        nt.links.new(a.outputs[0], e.inputs[0])
        nt.links.new(e.outputs[0], out.inputs[0])
    else:                   # gesso branco: só a sombra
        d = nt.nodes.new("ShaderNodeBsdfDiffuse")
        d.inputs[0].default_value = (.8, .8, .8, 1)
        nt.links.new(d.outputs[0], out.inputs[0])
    return m


def renderizar(cena, objs):
    r = cena.render
    r.engine = "CYCLES"
    cena.cycles.device = "CPU"
    cena.cycles.use_denoising = False
    cena.cycles.max_bounces = 2
    r.resolution_x = r.resolution_y = PX
    r.use_persistent_data = True     # não refaz a cena inteira a cada quadro
    r.film_transparent = True
    cena.view_settings.view_transform = "Raw"
    r.image_settings.file_format = "OPEN_EXR"
    r.image_settings.color_mode = "RGBA"
    r.image_settings.color_depth = "32"
    mundo = bpy.data.worlds.new("ceu_modulos")
    mundo.use_nodes = True
    next(n for n in mundo.node_tree.nodes if n.type == "BACKGROUND").inputs[0].default_value = (.55, .55, .55, 1)
    cena.world = mundo
    sol = bpy.data.objects.new("sol_mod", bpy.data.lights.new("sol_mod", "SUN"))
    sol.data.energy = 2.2
    sol.data.angle = .35
    sol.rotation_euler = (math.radians(38), 0, math.radians(-22))
    cena.collection.objects.link(sol)
    cam = bpy.data.objects.new("cam_mod", bpy.data.cameras.new("cam_mod"))
    cam.data.type = "ORTHO"
    cam.rotation_euler = (math.radians(90), 0, 0)
    cena.collection.objects.link(cam)
    cena.camera = cam
    pw = bpy.data.meshes.new("parede_mod")
    pw.from_pydata([(-20, .001, -20), (20, .001, -20), (20, .001, 20), (-20, .001, 20)], [], [(0, 1, 2, 3)])
    parede = bpy.data.objects.new("parede_mod", pw)
    pw.materials.append(material("gesso", "gesso"))
    cena.collection.objects.link(parede)
    pesos, gesso = material("pesos", "pesos"), material("gesso", "gesso")
    tmp = os.path.join(bpy.app.tempdir, "mod.exr")

    def tirar():
        r.filepath = tmp
        bpy.ops.render.render(write_still=True, scene=cena.name)
        im = bpy.data.images.load(tmp, check_existing=False)
        a = np.empty(PX * PX * 4, dtype=np.float32)
        im.pixels.foreach_get(a)
        bpy.data.images.remove(im)
        return a.reshape(PX, PX, 4)      # de baixo para cima

    fach = objs[:NA_FACHADA]
    lin = math.ceil(len(fach) / COLUNAS)
    atlas = np.zeros((lin * PX, COLUNAS * PX, 4), dtype=np.float32)
    for ob in objs: ob.hide_render = True
    for i, ob in enumerate(fach):
        W, H = MOD[i][1], MOD[i][2]
        # A célula W x H ocupa o quadrado inteiro (o modelo é achatado na largura para caber).
        ob.hide_render = False
        ob.scale = (H / W, 1, 1)
        cam.data.ortho_scale = H
        cam.location = (0, -20, H * .5)
        ob.data.materials.clear()
        ob.data.materials.append(pesos)
        parede.hide_render = True
        cena.cycles.samples = 12
        a = tirar()
        ob.data.materials[0] = gesso
        parede.hide_render = False
        cena.cycles.samples = 32
        s = tirar()[..., 0]
        ref = np.percentile(s, 97)
        s = np.clip(s / ref, 0, 1.15)
        cob = np.clip(a[..., 3:4], 0, 1)
        rgb = np.clip(a[..., :3], 0, 1) * (.25 + .75 * s[..., None])
        sombra = np.clip(1 - s, 0, 1)[..., None] * (1 - cob) * .75
        q = np.concatenate([rgb, np.clip(cob + sombra, 0, 1)], axis=-1)
        L, C = i // COLUNAS, i % COLUNAS
        atlas[(lin - 1 - L) * PX:(lin - L) * PX, C * PX:(C + 1) * PX] = q
        ob.scale = (1, 1, 1)
        ob.hide_render = True
        print("quadro %d/%d %s" % (i + 1, len(fach), ob.name), flush=True)
    img = bpy.data.images.new("atlas_modulos", COLUNAS * PX, lin * PX, alpha=True, float_buffer=False)
    img.colorspace_settings.name = "Non-Color"
    img.alpha_mode = "CHANNEL_PACKED"
    img.pixels.foreach_set(atlas.ravel())
    img.filepath_raw = os.path.join(SAIDA, "atlases", "modulos.png")
    img.file_format = "PNG"
    img.save()
    for ob in objs: ob.data.materials.clear()
    for ob in (sol, cam, parede): bpy.data.objects.remove(ob, do_unlink=True)


def exportar(cena, objs):
    ant = bpy.context.window.scene if bpy.context.window else None
    if bpy.context.window: bpy.context.window.scene = cena
    for ob in bpy.context.view_layer.objects: ob.select_set(ob in objs)
    bpy.ops.export_scene.gltf(filepath=os.path.join(SAIDA, "modulos", "modulos.glb"), export_format="GLB", use_selection=True, export_yup=True, export_apply=True,
        export_materials="NONE", export_vertex_color="ACTIVE", export_all_vertex_colors=True, export_active_vertex_color_when_no_material=True, export_animations=False, export_normals=True, export_texcoords=True)
    tab = [{"nome": n, "w": W, "h": H, "estica": e, "classe": c, "quadro": i if i < NA_FACHADA else -1, "tris": sum(len(f) - 2 for f in p.f)} for i, (n, W, H, e, c, p) in enumerate(MOD)]
    with open(os.path.join(SAIDA, "modulos", "modulos.json"), "w", encoding="utf8", newline="\n") as f:
        json.dump({"px": PX, "colunas": COLUNAS, "modulos": tab}, f, ensure_ascii=False, indent=0)
    if ant: bpy.context.window.scene = ant


if bpy.app.background:   # a cena de fábrica (cubo, luz, câmera); no Blender aberto, nada do que já existe é tocado
    for ob in list(bpy.data.objects): bpy.data.objects.remove(ob, do_unlink=True)
for sub in ("modulos", "atlases", "especiais"): os.makedirs(os.path.join(SAIDA, sub), exist_ok=True)
CENA_MOD, OBJS_MOD = montar()
exportar(CENA_MOD, OBJS_MOD)
if RENDER: renderizar(CENA_MOD, OBJS_MOD)
print("modulos: %d na fachada, %d soltos, %d triângulos" % (NA_FACHADA, len(MOD) - NA_FACHADA, sum(sum(len(f) - 2 for f in m[5].f) for m in MOD)))
