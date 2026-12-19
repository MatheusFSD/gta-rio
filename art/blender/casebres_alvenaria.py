# Casebres de alvenaria da comunidade (Rio, anos 70) para o GTA Rio.
#
#   blender -b --factory-startup --python art/blender/casebres_alvenaria.py -- <raiz do projeto> [--sem-render]
#
# Gera assets/favela/casebre_01..08.glb e assets/favela/casebres.json, mais
# art/blender/casebres_alvenaria.blend e os renders em art/blender/previews/.
#
# O que faz a favela de alvenaria: tijolo furado aparente com a massa escorrendo, a estrutura de concreto
# (pilar nos cantos, viga e laje em cada andar) aparecendo por fora, um andar ou outro rebocado e pintado,
# janelas pequenas, laje com mureta, caixa d'água de amianto, varal, e vergalhão esperando o próximo andar.
# Mesmo lote dos barracos: 5,3 x 5,3 m centrado na origem, frente em -Y; nada sai de ±2,65.
import os, sys
sys.path.insert(0, os.path.join(os.path.abspath(next((a for a in sys.argv[sys.argv.index("--") + 1:] if not a.startswith("--")), os.getcwd())), "art", "blender"))
from kit import *  # noqa: F401,F403
from kit import _mk
from barracos_comunidade import Barraco, MF

OUT = os.path.join(ROOT, "assets", "favela")
FH = 2.7   # pé-direito de um andar, laje incluída


def tex_bloco():
    """Tijolo furado (baiano) assentado de qualquer jeito: fiadas de 20 cm, massa grossa e escorrida."""
    yy, xx = np.mgrid[0:N, 0:N]
    row = yy // 8
    shift = (row % 2) * 8 + (row % 3) * 2
    col = ((xx + shift) % N) // 16
    var = RNG.uniform(.8, 1.1, (8, 4))[row % 8, col]
    base = hx("b8735a")[None, None, :] * (var * (.94 + .12 * (noise(16) - .5)))[..., None]
    mortar = (yy % 8 < 2) | (((xx + shift) % 16) < 1)
    smear = (noise(8) > .62) & ((yy % 8) < 4)                      # massa que escorreu da junta
    rgb = base
    rgb[mortar | smear] = hx("a8a196")[None, :] * (.9 + .15 * noise(16)[mortar | smear])[:, None]
    return rgb


class C:
    bloco = staticmethod(lambda: _mk("bloco", 1.6, tex_bloco()))
    concreto = staticmethod(lambda: M.cimento("9b978d"))
    caixa = staticmethod(lambda: M.cimento("9a9c97"))
    ferro = staticmethod(lambda: M.ferro("2a2826"))


class Casebre(Barraco):
    def storey(self, x0, y0, x1, y1, z0, h, wall, frame=None, cols=True):
        """Um andar: paredes, viga/laje na altura do teto e pilares de concreto nos cantos."""
        frame = frame or C.concreto()
        self.box(x0, y0, z0, x1, y1, z0 + h - .2, wall)
        self.box(x0 - .04, y0 - .04, z0 + h - .2, x1 + .04, y1 + .04, z0 + h, frame)
        if cols:
            for cx in (x0, x1):
                for cy in (y0, y1):
                    sx, sy = (-1 if cx == x0 else 1), (-1 if cy == y0 else 1)
                    self.box(cx - sx * .2, cy - sy * .2, z0, cx + sx * .03, cy + sy * .03, z0 + h - .2, frame)
        return z0 + h

    def awin(self, face, cu, v0, w, h, style="vidro", color="f2f1ea", leaf=False):
        self.lbox(face, cu - w / 2, cu + w / 2, v0, v0 + h, 0, .012, MF.escuro())
        self.lbox(face, cu - w / 2 - .08, cu + w / 2 + .08, v0 - .07, v0, 0, .07, C.concreto())   # peitoril
        if style == "vidro":   # basculante de ferro
            fe = C.ferro()
            self.lbox(face, cu - w / 2, cu + w / 2, v0, v0 + h, 0, .02, M.vidro())
            for k in (1, 2):
                self.lbox(face, cu - w / 2, cu + w / 2, v0 + h * k / 3 - .015, v0 + h * k / 3 + .015, 0, .03, fe)
            for a, b, c, d in ((cu - w / 2, cu - w / 2 + .03, v0, v0 + h), (cu + w / 2 - .03, cu + w / 2, v0, v0 + h),
                               (cu - w / 2, cu + w / 2, v0 + h - .03, v0 + h), (cu - w / 2, cu + w / 2, v0, v0 + .03)):
                self.lbox(face, a, b, c, d, 0, .035, fe)
        elif style == "veneziana":
            self.lbox(face, cu - w / 2, cu + w / 2, v0, v0 + h, 0, .03, M.veneziana(color))
            self.lbox(face, cu - .015, cu + .015, v0, v0 + h, 0, .035, M.veneziana(color))
        elif style == "grade":
            self.grade(face, cu - w / 2, cu + w / 2, v0, v0 + h, C.ferro(), d=.04, spacing=.12)
        if leaf:
            self.lbox(face, cu + w / 2 + .02, cu + w / 2 + .05, v0, v0 + h, 0, w * .85, M.madeira("6a4a2c"))

    def mureta(self, x0, y0, x1, y1, z, h, m, t=.12, skip=()):
        """Mureta (platibanda) em volta de uma laje; skip pula lados: 'f' frente, 'b' fundo, 'l', 'r'."""
        for side, b in (("f", (x0, y0, x1, y0 + t)), ("b", (x0, y1 - t, x1, y1)), ("l", (x0, y0, x0 + t, y1)), ("r", (x1 - t, y0, x1, y1))):
            if side not in skip:
                self.box(b[0], b[1], z, b[2], b[3], z + h, m)

    def caixa(self, x, y, z, r=.5, h=.7):
        """Caixa d'água de amianto (as azuis de fibra só vieram depois)."""
        self.box(x - r - .05, y - r - .05, z, x + r + .05, y + r + .05, z + .12, C.concreto())
        self.cyl(x, y, z + .12, r, h, C.caixa(), n=10)
        self.cyl(x, y, z + .12 + h, r + .04, .06, C.caixa(), n=10)
        return z + .12 + h + .06

    def rebar(self, x, y, z, h=.9):
        """Pilar de espera com quatro vergalhões: o próximo andar ainda vem."""
        self.box(x - .12, y - .12, z, x + .12, y + .12, z + .35, C.concreto())
        for dx in (-.06, .06):
            for dy in (-.06, .06):
                self.box(x + dx - .009, y + dy - .009, z + .35, x + dx + .009, y + dy + .009, z + .35 + h, M.ferro("5a3a28"))

    def varal(self, x0, x1, y, z, colors):
        metal = M.ferro("6b6b6b")
        for x in (x0, x1):
            self.box(x - .025, y - .025, z, x + .025, y + .025, z + 1.6, metal)
        self.box(x0, y - .01, z + 1.5, x1, y + .01, z + 1.52, metal)
        self.clothes(x0, x1, y, z + 1.5, colors)

    def stair(self, x0, x1, y0, y1, z1, n):
        """Escada de concreto maciça subindo de y0 (chão) até y1 (altura z1)."""
        d = (y1 - y0) / n
        for i in range(n):
            ya, yb = y0 + i * d, y0 + (i + 1) * d
            self.box(x0, min(ya, yb), 0, x1, max(ya, yb), z1 * (i + 1) / n, C.concreto())

    def entulho(self, x, y):
        for k in range(4):
            self.blob(x + PRNG.uniform(-.25, .25), y + PRNG.uniform(-.2, .2), .08, PRNG.uniform(.12, .2), C.concreto(), squash=.5)
        self.box(x - .3, y - .1, 0, x + .05, y + .12, .2, C.bloco())

    def finish(self, body, top, kind="house"):
        return Barraco.finish(self, body, top, kind)


# ------------------------------------------------------------------------------------------- casebres
def casebre_01():
    """Três andares de tijolo aparente, estrutura de concreto, laje com caixa d'água, varal e ferragem
    esperando o quarto andar."""
    s = Casebre("casebre_01")
    x0, y0, x1, y1 = -2.2, -2.0, 2.2, 2.2
    z = 0.0
    for k in range(3):
        z = s.storey(x0, y0, x1, y1, z, FH, C.bloco())
    f = face_front(y0)
    s.plank_door(f, .95, 0, .8, 2.05, M.madeira("6a4a2c"), C.concreto())
    s.awin(f, -1.0, 1.0, .9, 1.0, "grade")
    for k in (1, 2):
        s.awin(f, -1.0, k * FH + .9, .9, 1.0, "vidro")
        s.awin(f, 1.0, k * FH + .9, .7, .9, "veneziana", "8a5a3a")
    s.awin(face_left(x0), .2, FH + .9, .7, .9, "vidro")
    s.awin(face_right(x1), .8, 2 * FH + .9, .7, .9, "vidro", leaf=True)
    s.mureta(x0, y0, x1, y1, z, .5, C.bloco())
    top = s.caixa(-1.2, 1.2, z)
    s.varal(-1.6, 1.2, -1.2, z, ("f1f1e6", "c0392b", "2e6da4", "e8c547"))
    s.rebar(1.9, -1.7, z)
    s.rebar(1.9, 1.9, z)
    s.antenna(.6, 1.4, z + 1.2)
    s.use("lote")
    s.lata(-1.7, -2.3)
    s.lata(-1.4, -2.35)
    return s.finish((x0, y0, x1, y1), max(top, z + 3.0))


def casebre_02():
    """Térreo rebocado e caiado, andar de cima de tijolo com sacada de mureta, coberto de amianto."""
    s = Casebre("casebre_02")
    x0, y0, x1, y1 = -2.3, -1.6, 2.1, 2.3
    z = s.storey(x0, y0, x1, y1, 0, FH, M.reboco("efece6"))
    s.box(x0 - .02, y0 - .02, 0, x1 + .02, y1 + .02, .4, M.reboco("9a968c"))
    s.box(-2.3, -2.45, z - .2, 1.3, y0, z, C.concreto())                 # sacada (laje em balanço)
    s.mureta(-2.3, -2.45, 1.3, y0 + .12, z, .9, C.bloco(), skip=("b",))
    z2 = s.storey(x0, y0, x1, y1, z, FH - .2, C.bloco())
    top = s.shed_over(x0, y0, x1, y1, z2 + .25, z2, M.amianto(), ovf=.25, ovb=.25, ovs=.2)
    s.stones([(-1.5, -1.0), (1.2, .2), (-.3, 1.6)])
    f = face_front(y0)
    s.plank_door(f, .9, 0, .8, 2.05, M.madeira("4a5a6a"), M.reboco("f6f4ee"))
    s.awin(f, -1.2, .95, 1.0, 1.0, "grade")
    s.plank_door(f, -.6, z, .75, 2.0, M.madeira("6a4a2c"), C.concreto())
    s.awin(f, 1.0, z + .85, .8, .9, "vidro")
    s.awin(face_right(x1), .8, .95, .7, .9, "veneziana", "4f7a4a")
    s.use("lote")
    s.vaso(-1.9, -2.15, z, M.folha("3f7a3a"))
    s.entulho(1.7, -2.15)
    return s.finish((x0, y0, x1, y1), top)


def casebre_03():
    """Quatro andares estreitos: os dois de baixo rebocados de creme, os dois de cima ainda no tijolo."""
    s = Casebre("casebre_03")
    x0, y0, x1, y1 = -1.8, -2.2, 1.8, 2.2
    z = 0.0
    for k in range(4):
        z = s.storey(x0, y0, x1, y1, z, FH, M.reboco("e6d9b8") if k < 2 else C.bloco(),
                     M.reboco("d8caa6") if k < 2 else None)
    f = face_front(y0)
    s.plank_door(f, .8, 0, .8, 2.05, M.chapa("6f7a80"), M.reboco("d8caa6"))
    s.awin(f, -.8, 1.0, .8, 1.0, "grade")
    for k in (1, 2, 3):
        for cu in (-.8, .8):
            s.awin(f, cu, k * FH + .9, .75, .95, "veneziana" if k < 2 else "vidro", "f4f2ec")
    for k in (1, 3):
        s.awin(face_left(x0), .6, k * FH + 1.0, .6, .7, "vidro")
        s.awin(face_right(x1), -.4, k * FH + 1.0, .6, .7, "vidro")
    s.mureta(x0, y0, x1, y1, z, .45, C.bloco())
    top = s.caixa(.7, 1.1, z)
    s.antenna(-.8, .8, z + 1.0)
    s.use("lote")
    s.lata(-1.4, -2.4)
    return s.finish((x0, y0, x1, y1), top)


def casebre_04():
    """Dois andares rebocados e pintados de verde, laje com mureta, duas caixas d'água e roupa no varal."""
    s = Casebre("casebre_04")
    x0, y0, x1, y1 = -2.2, -1.9, 2.2, 2.1
    green, frame = M.reboco("7fbf6e"), M.reboco("6aa65c")
    z = s.storey(x0, y0, x1, y1, 0, FH, green, frame)
    z = s.storey(x0, y0, x1, y1, z, FH, green, frame)
    s.box(x0 - .02, y0 - .02, 0, x1 + .02, y1 + .02, .45, M.reboco("4f7f44"))
    f = face_front(y0)
    s.plank_door(f, -.9, 0, .8, 2.05, M.chapa("8a3a2a"), M.reboco("f2f1ea"))
    s.awin(f, .9, .95, 1.0, 1.0, "grade")
    for cu in (-1.0, 1.0):
        s.awin(f, cu, FH + .9, .8, .95, "veneziana", "f2f1ea")
    s.awin(face_left(x0), .3, FH + .9, .7, .9, "vidro")
    s.mureta(x0, y0, x1, y1, z, .6, green)
    s.caixa(-1.3, 1.2, z)
    top = s.caixa(-.1, 1.2, z)
    s.varal(-1.8, 1.8, -1.0, z, ("c0392b", "f1f1e6", "e8c547", "2e6da4", "f1a3c0", "f1f1e6"))
    s.use("lote")
    s.vaso(1.8, -2.2, 0, M.folha("4f8a3a"))
    s.vaso(1.4, -2.3, 0, M.folha("3f7a3a"))
    return s.finish((x0, y0, x1, y1), max(top, z + 3.1))


def casebre_05():
    """Escalonado: o andar de cima recuado deixa um terraço na laje da frente, com mureta e vasos;
    telhado de amianto em cima."""
    s = Casebre("casebre_05")
    x0, y0, x1, y1 = -2.3, -2.2, 2.3, 2.2
    z = s.storey(x0, y0, x1, y1, 0, FH, M.reboco("aaa69c"))             # chapisco cinza
    s.mureta(x0, y0, x1, y1, z, .9, C.bloco(), skip=("b",))
    z2 = s.storey(x0, 0, x1, y1, z, FH - .2, C.bloco())
    top = s.shed_over(x0, 0, x1, y1, z2 + .2, z2, M.amianto(), ovf=.4, ovb=.2, ovs=.15)
    f = face_front(y0)
    s.plank_door(f, 1.2, 0, .8, 2.05, M.madeira("6a4a2c"), C.concreto())
    s.awin(f, -1.0, .95, 1.1, 1.0, "vidro")
    s.plank_door(face_front(0), -.9, z, .75, 2.0, M.madeira("6a4a2c"), C.concreto())
    s.awin(face_front(0), 1.0, z + .85, .8, .9, "veneziana", "8a5a3a")
    leaf = M.folha("3f7a3a")
    for x in (-1.9, -1.5, 1.8):
        s.vaso(x, -1.9, z, leaf)
    s.box(.2, -1.4, z, .9, -.8, z + .7, M.ferro("c9a227"))               # mesinha de ferro
    s.use("lote")
    s.entulho(-1.6, -2.4)
    return s.finish((x0, y0, x1, y1), top)


def casebre_06():
    """Três andares com escada de concreto por fora até o segundo, chapisco no térreo e obra parada na
    laje: pilares, vergalhão e meia parede de tijolo."""
    s = Casebre("casebre_06")
    x0, y0, x1, y1 = -2.4, -2.0, 1.6, 2.2
    z = s.storey(x0, y0, x1, y1, 0, FH, M.reboco("a9a59b"))
    z = s.storey(x0, y0, x1, y1, z, FH, C.bloco())
    z = s.storey(x0, y0, x1, y1, z, FH, C.bloco())
    s.stair(1.65, 2.45, -1.7, 1.8, FH, 12)
    s.box(1.65, 1.8, 0, 2.45, 2.35, FH, C.concreto())
    for i in range(0, 13, 4):
        y = -1.7 + i * 3.5 / 12
        s.box(2.4, y, i * FH / 12, 2.44, y + .04, i * FH / 12 + .95, C.ferro())
    f = face_front(y0)
    s.plank_door(f, .6, 0, .8, 2.05, M.chapa("5a6a7a"), C.concreto())
    s.awin(f, -1.3, .95, .9, 1.0, "grade")
    for k in (1, 2):
        s.awin(f, -1.3, k * FH + .9, .8, .9, "vidro")
        s.awin(f, .5, k * FH + .9, .7, .9, "vidro", leaf=k == 2)
    s.plank_door(face_right(x1), 2.0, FH, .75, 2.0, M.madeira("6a4a2c"), C.concreto())
    for b in ((x0, y1 - .12, -.5, y1), (x0, -.5, x0 + .12, y1)):      # meia parede da obra parada
        s.box(b[0], b[1], z, b[2], b[3], z + 1.1, C.bloco())
    for x, y in ((-2.25, -1.85), (1.45, -1.85), (1.45, 2.05), (-.5, 2.05)):
        s.rebar(x, y, z)
    for k in range(4):
        s.box(-.6 + k * .02, .3, z + k * .2, .4, .6, z + (k + 1) * .2, C.bloco())   # pilha de tijolo na laje
    s.use("lote")
    s.entulho(-1.8, -2.35)
    return s.finish((x0, y0, 2.45, y1), z + 1.25)


def casebre_07():
    """Armazém no térreo (porta de aço de enrolar meio aberta, faixa pintada) e a casa da família em
    cima, de tijolo, com caixa d'água e antena."""
    s = Casebre("casebre_07")
    x0, y0, x1, y1 = -2.3, -2.1, 2.3, 2.2
    blue, frame = M.reboco("9cc3d9"), M.reboco("86aec4")
    z = s.storey(x0, y0, x1, y1, 0, 3.0, blue, frame)
    z = s.storey(x0, y0, x1, y1, z, FH, C.bloco())
    f = face_front(y0)
    s.lbox(f, -1.8, .9, 0, 2.4, 0, .012, MF.escuro())
    s.lbox(f, -1.8, .9, 1.25, 2.4, 0, .05, M.chapa("8a9298"))            # porta de aço meio levantada
    s.box(-1.75, y0 + .05, 0, .85, y0 + .5, .95, M.madeira("6a4a2c"))   # balcão lá dentro
    s.lbox(f, -2.1, 2.1, 2.45, 2.75, 0, .04, M.flat("f1ede2"))           # faixa do armazém
    for j, c in enumerate(("b02a2a", "b02a2a", "1f3f8f", "b02a2a")):
        s.lbox(f, -1.9 + j * .95, -1.3 + j * .95, 2.52, 2.68, 0, .05, M.flat(c))
    s.plank_door(f, 1.6, 0, .75, 2.05, M.madeira("6a4a2c"), frame)
    for cu in (-1.2, .3, 1.5):
        s.awin(f, cu, 3.0 + .9, .7, .9, "vidro" if cu != .3 else "veneziana", "4f7a4a")
    s.mureta(x0, y0, x1, y1, z, .5, C.bloco())
    top = s.caixa(1.3, 1.3, z)
    s.antenna(-1.0, 1.0, z + 1.0)
    s.use("lote")
    for i in range(3):   # engradados na porta
        s.box(-2.1 + i * .45, -2.55, 0, -1.7 + i * .45, -2.2, .3 + (i % 2) * .3, M.madeira("c9a26a"))
    return s.finish((x0, y0, x1, y1), top)


def casebre_08():
    """Três andares, térreo rebocado de salmão, sacadas de grade em balanço nos andares de cima."""
    s = Casebre("casebre_08")
    x0, y0, x1, y1 = -2.1, -1.7, 2.1, 2.2
    z1 = s.storey(x0, y0, x1, y1, 0, FH, M.reboco("e3a17f"), M.reboco("c98a6a"))
    z2 = s.storey(x0, y0, x1, y1, z1, FH, C.bloco())
    z3 = s.storey(x0, y0, x1, y1, z2, FH, C.bloco())
    f = face_front(y0)
    s.plank_door(f, 1.1, 0, .8, 2.05, M.madeira("6a4a2c"), M.reboco("f2ede2"))
    s.awin(f, -.9, .95, 1.1, 1.0, "grade")
    for zz in (z1, z2):
        s.box(-1.7, -2.4, zz - .18, 1.0, y0, zz, C.concreto())
        s.grade(face_front(-2.4), -1.7, 1.0, zz, zz + .95, C.ferro(), d=-.03, spacing=.13, mid=True)
        s.grade(face_left(-1.7), -2.4, y0, zz, zz + .95, C.ferro(), d=-.03, spacing=.13)
        s.grade(face_right(1.0), -2.4, y0, zz, zz + .95, C.ferro(), d=-.03, spacing=.13)
        s.plank_door(f, -.35, zz, .75, 2.0, M.madeira("6a4a2c"), C.concreto())
        s.awin(f, 1.5, zz + .9, .6, .9, "vidro")
    s.clothes(-1.6, .9, -2.38, z2 + .9, ("f1f1e6", "e8c547", "2e6da4"))
    s.mureta(x0, y0, x1, y1, z3, .5, C.bloco())
    top = s.caixa(-1.2, 1.3, z3)
    s.shed_over(.2, .4, x1, y1, z3 + 2.1, z3 + 1.9, M.amianto(), ovf=.1, ovb=0, ovs=0)
    for x, y in ((.3, .5), (1.95, .5)):
        s.box(x - .05, y - .05, z3, x + .05, y + .05, z3 + 2.05, C.concreto())
    s.antenna(1.2, 1.6, z3 + 2.0)
    s.use("lote")
    s.lata(1.8, -2.1)
    return s.finish((x0, y0, x1, y1), max(top, z3 + 2.2))


export_all([casebre_01, casebre_02, casebre_03, casebre_04, casebre_05, casebre_06, casebre_07, casebre_08],
           OUT, "casebres.json", "casebres_alvenaria.blend", spacing=6.0, cols=4, overview="casebres.png")
