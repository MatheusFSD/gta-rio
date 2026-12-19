# Barracos da comunidade (Rio, anos 70) para o GTA Rio.
#
#   blender -b --factory-startup --python art/blender/barracos_comunidade.py -- <raiz do projeto> [--sem-render]
#
# Gera assets/favela/barraco_01..08.glb, assets/favela/largo.glb (o largo da bica d'água) e
# assets/favela/barracos.json (pegada, altura e sólidos extras, no espaço do Godot), mais
# art/blender/barracos_comunidade.blend e os renders em art/blender/previews/.
#
# Cada barraco ocupa um lote de 5,3 x 5,3 m centrado na origem, frente em -Y no Blender (+Z no Godot).
# Os lotes do quarteirão ficam separados por becos de 2 m, então nada aqui sai de x, y em ±2,65.
import os, sys
sys.path.insert(0, os.path.join(os.path.abspath(next((a for a in sys.argv[sys.argv.index("--") + 1:] if not a.startswith("--")), os.getcwd())), "art", "blender"))
from kit import *  # noqa: F401,F403
from kit import _mk

OUT = os.path.join(ROOT, "assets", "favela")
HALF = 2.65


# ----------------------------------------------------------------------------------- texturas novas
def tex_tabuas(c, paint=None):
    """Tábuas verticais de larguras desiguais, frestas escuras, pregos; pintura descascando por cima."""
    widths = []
    while sum(widths) < N:
        widths.append(int(RNG.integers(6, 12)))
    widths[-1] -= sum(widths) - N
    if widths[-1] < 3:   # tábua fina demais no fim: junta com a vizinha
        last = widths.pop()
        widths[-1] += last
    edges = np.cumsum([0] + widths)
    nb = len(widths)
    yy, xx = np.mgrid[0:N, 0:N]
    b = (np.searchsorted(edges, np.arange(N), side="right") - 1)[xx]
    var = RNG.uniform(.7, 1.1, nb)[b]
    tint = RNG.uniform(-.04, .04, (nb, 3))[b]
    v = var + .05 * np.sin(xx * 2.1 + b * 1.3 + 4 * noise(4)) + .05 * (noise(16) - .5)
    rgb = hx(c)[None, None, :] * v[..., None] + tint
    if paint:
        peel = (noise(6) * .7 + RNG.random((N, N)) * .3) > .7
        p = hx(paint)[None, None, :] * (.86 + .14 * var[..., None]) * (.95 + .1 * (noise(8) - .5))[..., None]
        rgb = np.where(peel[..., None], rgb, p)
    rgb[np.isin(xx, edges[:-1])] *= .35
    for cx in (edges[:-1] + edges[1:]) // 2:
        for ny in (9, 54):
            rgb[ny, cx % N] = (.15, .13, .12)
    return rgb


def tex_zinco(rust):
    """Telha de zinco ondulada, com ferrugem e a emenda das folhas."""
    yy, xx = np.mgrid[0:N, 0:N]
    v = .8 + .22 * np.sin(2 * np.pi * xx / 8.0)
    rgb = hx("a3abb0")[None, None, :] * v[..., None]
    r = np.clip((noise(4) * .8 + noise(16) * .2 - (.72 - rust * .35)) * 4, 0, 1)[..., None]
    rgb = rgb * (1 - r) + hx("8b4a25")[None, None, :] * (.8 + .3 * v)[..., None] * r
    rgb[yy % N < 2] *= .6
    return rgb


def tex_lata():
    """Barraco de lata: latas de querosene abertas e pregadas, cada uma de uma cor."""
    yy, xx = np.mgrid[0:N, 0:N]
    pal = np.array([hx(c) for c in ("a8adb0", "8b4a25", "b23a2a", "2f5f9e", "c9a227", "7a8a5a", "9aa0a3", "6f7478")])
    pick = RNG.integers(0, len(pal), (4, 4))
    rgb = pal[pick[yy // 16, xx // 16]] * (.85 + .25 * noise(8))[..., None]
    rgb[(xx % 16 == 0) | (yy % 16 == 0)] *= .45
    rgb[((xx % 16) % 13 == 2) & ((yy % 16) % 13 == 2)] = (.2, .2, .2)
    return rgb


def tex_chita():
    """Chita: o tecido florido vermelho das cortinas."""
    yy, xx = np.mgrid[0:N, 0:N]
    rgb = np.ones((N, N, 3)) * hx("b8322b")
    for _ in range(12):
        cx, cy = RNG.uniform(0, N, 2)
        dx = np.abs(xx - cx)
        dx = np.minimum(dx, N - dx)
        dy = np.abs(yy - cy)
        dy = np.minimum(dy, N - dy)
        d = np.sqrt(dx * dx + dy * dy)
        rgb[(d < 4.5) & (d > 3.2)] = hx("2f7a3a")
        rgb[d < 3.2] = hx("f2c230")
        rgb[d < 1.2] = hx("f4f0e6")
    return rgb


class MF:
    tabuas = staticmethod(lambda c, paint=None: _mk("tabuas_%s_%s" % (c, paint or "crua"), 1.6, tex_tabuas(c, paint)))
    zinco = staticmethod(lambda rust=.5: _mk("zinco_%02d" % int(rust * 10), 1.2, tex_zinco(rust), rough=.5, metal=.4))
    lata = staticmethod(lambda: _mk("lata", 1.0, tex_lata(), rough=.55, metal=.3))
    chita = staticmethod(lambda: _mk("chita", .6, tex_chita()))
    escuro = staticmethod(lambda: M.flat("17140f"))
    pedra = staticmethod(lambda: M.cimento("85827a"))
    estanho = staticmethod(lambda: M.ferro("9aa0a3"))


# ------------------------------------------------------------------------------------------- peças
class Barraco(House):
    roof_z = staticmethod(lambda y: 0.0)

    def shack(self, x0, y0, x1, y1, hf, hb, m):
        """Paredes de um cômodo de meia-água: a frente com hf de altura, o fundo com hb."""
        self.prism([(y0, 0), (y1, 0), (y1, hb), (y0, hf)], "x", x0, x1, m)

    def shed_over(self, x0, y0, x1, y1, hf, hb, m, ovf=.3, ovb=.3, ovs=.3, t=.05, ovl=None, ovr=None):
        k = (hb - hf) / (y1 - y0)

        def z(y):
            return hf + k * (y - y0)

        ya, yb = y0 - ovf, y1 + ovb
        self.shed("x", ya, z(ya) + .01, yb, z(yb) + .01, x0 - (ovs if ovl is None else ovl), x1 + (ovs if ovr is None else ovr), m, t)
        self.roof_z = lambda y: z(y) + .01 + t
        return max(z(ya), z(yb)) + .01 + t

    def obox(self, c, size, m, rz=0.0, ry=0.0):
        mat = Matrix.Translation(c) @ Matrix.Rotation(rz, 4, "Z") @ Matrix.Rotation(ry, 4, "Y") @ Matrix.Diagonal((size[0], size[1], size[2], 1))
        res = bmesh.ops.create_cube(self.cur.bm, size=1.0, matrix=mat)
        self.cur.part(list({f for v in res["verts"] for f in v.link_faces}), m)

    def wire(self, p0, p1, m, r=.015):
        p0, p1 = Vector(p0), Vector(p1)
        d = p1 - p0
        flat = math.hypot(d.x, d.y)
        self.obox((p0 + p1) / 2, (d.length, r, r), m, rz=math.atan2(d.y, d.x), ry=-math.atan2(d.z, flat))

    def opening(self, face, cu, v0, w, h, wood):
        """Vão escuro com marco de tábua."""
        self.lbox(face, cu - w / 2, cu + w / 2, v0, v0 + h, 0, .015, MF.escuro())
        for a, b, c, d in ((cu - w / 2 - .06, cu - w / 2, v0, v0 + h), (cu + w / 2, cu + w / 2 + .06, v0, v0 + h),
                           (cu - w / 2 - .06, cu + w / 2 + .06, v0 + h, v0 + h + .06), (cu - w / 2 - .06, cu + w / 2 + .06, v0 - .06, v0)):
            self.lbox(face, a, b, c, d, 0, .04, wood)

    def window(self, face, cu, v0, w, h, wood, leaf=None, curtain=False):
        self.opening(face, cu, v0, w, h, wood)
        if leaf is not None:   # folha de tábua aberta para fora
            self.lbox(face, cu + w / 2 + .03, cu + w / 2 + .06, v0, v0 + h, 0, w * .9, leaf)
        if curtain:
            self.lbox(face, cu - w / 2, cu - w / 2 + w * .42, v0, v0 + h, 0, .025, MF.chita())
            self.lbox(face, cu + w / 2 - w * .2, cu + w / 2, v0, v0 + h, 0, .025, MF.chita())

    def plank_door(self, face, cu, v0, w, h, leaf, frame):
        self.opening(face, cu, v0, w, h, frame)
        self.lbox(face, cu - w / 2, cu + w / 2, v0, v0 + h, 0, .05, leaf)
        self.lbox(face, cu - w / 2 + .05, cu + w / 2 - .05, v0 + h * .45, v0 + h * .5, 0, .065, leaf)   # travessa
        self.lbox(face, cu + w / 2 - .14, cu + w / 2 - .09, v0 + .95, v0 + 1.0, 0, .09, MF.escuro())

    def stones(self, pts):
        for x, y in pts:
            self.blob(x, y, self.roof_z(y) + .07, PRNG.uniform(.11, .17), MF.pedra(), squash=.6)

    def lata(self, x, y, plant=True, water=False, z=0.0):
        self.cyl(x, y, z, .13, .27, MF.estanho(), n=8)
        if plant:
            self.blob(x, y, z + .42, .22, M.folha("3f7a3a"), squash=1.1)
        if water:
            self.cyl(x, y, z + .27, .115, .01, M.flat("4a7f9a"), n=8)

    def clothes(self, x0, x1, y, z, colors):
        step = (x1 - x0) / (len(colors) + 1)
        for k, c in enumerate(colors):
            x = x0 + step * (k + .6)
            self.box(x, y - .01, z - .55 + (k % 2) * .15, x + step * .8, y + .01, z, M.flat(c))

    def fence(self, pts, wood, h=.9, gap=None):
        """Cerca de ripas ao longo de segmentos [(x0, y0, x1, y1)], com um vão opcional (x0, x1) na frente."""
        for x0, y0, x1, y1 in pts:
            if abs(y1 - y0) < 1e-6:
                face = (Vector((0, y0, 0)), X, -Y)
                runs = [(x0, x1)] if gap is None or y0 != pts[0][1] else [(x0, gap[0]), (gap[1], x1)]
                for a, b in runs:
                    self.grade(face, a, b, .02, h, wood, spacing=.14, bar=.05)
            else:
                self.grade((Vector((x0, 0, 0)), Y, X), min(y0, y1), max(y0, y1), .02, h, wood, spacing=.14, bar=.05)

    def extra_solid(self, x0, y0, x1, y1, h, kind):
        """Sólido extra (cerca, poste) para a simulação, já no espaço do Godot."""
        self.spec.setdefault("solids", []).append([round(min(x0, x1), 3), round(-max(y0, y1), 3), round(max(x0, x1), 3), round(-min(y0, y1), 3), h, kind])

    def finish(self, body, top, kind="barraco"):
        self.spec["type"] = kind
        return House.finish(self, body, top)


# ---------------------------------------------------------------------------------------- barracos
def barraco_01():
    """Tábua crua acinzentada, zinco enferrujado seguro por pedras, janela de folha aberta."""
    s = Barraco("barraco_01")
    wall, dark = MF.tabuas("8c8476"), MF.tabuas("5e5346")
    s.box(-1.95, -1.55, 0, 1.95, 1.75, .12, M.cimento("8d8a82"))
    s.shack(-1.9, -1.5, 1.9, 1.7, 2.35, 2.05, wall)
    top = s.shed_over(-1.9, -1.5, 1.9, 1.7, 2.35, 2.05, MF.zinco(.7))
    s.stones([(-1.4, -1.2), (-.3, -1.4), (.9, -1.1), (1.5, .4), (-1.0, .8), (.3, 1.6)])
    f = face_front(-1.5)
    s.plank_door(f, .7, .12, .8, 1.9, dark, wall)
    s.window(f, -.9, 1.0, .7, .6, wall, leaf=dark)
    s.window(face_left(-1.9), .3, 1.0, .6, .55, wall, leaf=dark)
    s.use("lote")
    s.box(.35, -1.85, 0, 1.05, -1.5, .1, MF.pedra())
    s.lata(1.45, -1.8)
    s.lata(1.75, -1.95)
    s.lata(-1.6, -1.85, plant=False, water=True)
    return s.finish((-1.9, -1.5, 1.9, 1.7), top)


def barraco_02():
    """Madeira pintada de azul descascando, varandinha de tábua com cortina de chita e telha de amianto."""
    s = Barraco("barraco_02")
    wall, wood = MF.tabuas("8a7458", "5f8fb5"), M.madeira("7a6a55")
    s.box(-1.9, -2.0, 0, 1.7, -1.0, .3, wood)                     # assoalho da varanda
    s.shack(-1.9, -1.0, 1.7, 1.9, 2.2, 2.55, wall)
    top = s.shed_over(-1.9, -1.0, 1.7, 1.9, 2.2, 2.55, M.amianto(), ovf=1.2)
    for x in (-1.8, 1.6):
        s.box(x - .05, -1.95, .3, x + .05, -1.85, s.roof_z(-1.9) - .05, wood)
    for x0, x1 in ((-1.8, -.45), (.55, 1.6)):
        for z in (.6, .95):
            s.box(x0, -1.98, z, x1, -1.94, z + .07, wood)
    s.box(-.45, -2.4, 0, .55, -2.0, .15, wood)                     # degrau
    f = face_front(-1.0)
    s.plank_door(f, .05, .3, .8, 1.85, MF.tabuas("6b5a45", "3f6f95"), wall)
    s.window(f, -1.2, 1.15, .65, .6, wall, curtain=True)
    s.window(face_right(1.7), .7, 1.1, .6, .55, wall, leaf=wall)
    s.use("lote")
    s.vaso(1.2, -1.55, .3, M.folha("4f7f3a"))
    s.lata(-2.2, -.7, plant=False, water=True)
    s.lata(-2.25, -.3, plant=False)
    return s.finish((-1.9, -2.0, 1.7, 1.9), top)


def barraco_03():
    """Meio tijolo, meio tábua (a obra parou no meio), zinco remendado com lata e caixa d'água em cima."""
    s = Barraco("barraco_03")
    wood = MF.tabuas("7a5a3c")
    s.shack(-2.0, -1.6, -.1, 1.8, 2.45, 2.15, M.tijolo())
    s.shack(-.1, -1.6, 1.9, 1.8, 2.45, 2.15, wood)
    s.shed_over(-2.0, -1.6, 1.9, 1.8, 2.45, 2.15, MF.zinco(.4))
    zc = s.roof_z(.2)
    main = s.roof_z
    s.shed_over(.3, -1.9, 1.95, .8, main(-1.9), main(.8), MF.lata(), ovf=0, ovb=0, ovs=0)   # remendo de lata por cima
    top = zc + .7
    s.box(-1.65, -.25, zc, -.75, .65, zc + .12, M.madeira("6a5a45"))
    s.cyl(-1.2, .2, zc + .12, .42, .55, M.cimento("9a9c97"))
    s.cyl(-1.2, .2, zc + .67, .46, .06, M.cimento("9a9c97"))
    f = face_front(-1.6)
    s.plank_door(f, .9, 0, .8, 1.9, MF.tabuas("5a4030"), wood)
    s.window(f, -1.1, 1.05, .7, .6, wood, leaf=wood)
    s.use("lote")
    for k in range(3):   # tijolos empilhados para o resto da obra
        s.box(-2.3, -2.3 + k * .02, k * .17, -1.6, -1.95, (k + 1) * .17, M.tijolo())
    s.box(1.6, -2.2, 0, 2.2, -1.95, .5, M.madeira("8a7a60"))   # caixote
    s.lata(2.0, -1.75)
    return s.finish((-2.0, -1.6, 1.9, 1.8), max(top, zc + .73))


def barraco_04():
    """Alvenaria rebocada de rosa com laje batida, quarto de tijolo em cima, ferragem esperando o
    próximo andar e escada de cimento pelo lado."""
    s = Barraco("barraco_04")
    wall, laje = M.reboco("d98f8f"), M.cimento("a19d93")
    s.box(-2.1, -1.8, 0, 2.0, 1.9, 2.6, wall)
    s.box(-2.15, -1.85, 0, 2.05, 1.95, .25, M.cimento("8d8a82"))
    s.box(-2.15, -1.85, 2.6, 2.05, 1.95, 2.72, laje)
    s.box(-2.1, -.3, 2.72, .5, 1.9, 4.75, M.tijolo())
    s.opening(face_front(-.3), -.8, 3.5, .8, .7, M.madeira("6a5a45"))
    top = s.shed_over(-2.1, -.3, .5, 1.9, 5.0, 4.8, M.amianto(), ovf=.2, ovb=.2, ovs=.15)
    ferro = M.ferro("4a3a30")
    for x, y in ((1.9, -1.7), (1.9, 1.8), (.65, -1.7)):   # pilares de espera com vergalhão
        s.box(x - .1, y - .1, 2.72, x + .1, y + .1, 3.0, laje)
        for dx in (-.05, .05):
            for dy in (-.05, .05):
                s.box(x + dx - .008, y + dy - .008, 3.0, x + dx + .008, y + dy + .008, 3.85, ferro)
    rise, n, d = 2.72 / 9, 9, .25
    for i in range(n):
        s.box(2.05, -1.3 + i * d, 0, 2.55, -1.3 + (i + 1) * d, (i + 1) * rise, laje)
    f = face_front(-1.8)
    s.plank_door(f, 1.0, .25, .85, 1.95, M.madeira("6a4a2c"), M.reboco("f2ede2"))
    s.window(f, -1.0, 1.1, .8, .7, M.madeira("6a4a2c"), leaf=M.madeira("4f7a4a"))
    s.use("lote")
    s.lata(-1.6, -2.15)
    s.lata(-1.25, -2.2)
    s.box(-.6, -2.35, 0, .2, -2.0, .08, M.cimento("b5b1a8"))   # caixa de massa
    return s.finish((-2.1, -1.8, 2.55, 1.9), top)


def barraco_05():
    """Barraco de lata: latas de querosene pregadas, zinco remendado com pedras e pneu, porta de pano."""
    s = Barraco("barraco_05")
    post = MF.tabuas("6b5a45")
    s.shack(-1.7, -1.5, 1.7, 1.5, 2.2, 1.95, MF.lata())
    for x, y in ((-1.7, -1.5), (1.7, -1.5), (-1.7, 1.5), (1.7, 1.5)):
        s.box(x - .06, y - .06, 0, x + .06, y + .06, 2.15, post)
    top = s.shed_over(-1.7, -1.5, 1.7, 1.5, 2.2, 1.95, MF.zinco(.9), ovs=.25)
    s.box(-1.9, .1, s.roof_z(.1), 1.9, .35, s.roof_z(.1) + .04, post)       # tábua atravessada
    s.stones([(-1.3, -1.3), (1.2, -1.2), (-.4, 1.2), (1.4, 1.3)])
    z = s.roof_z(-.5)
    s.cyl(.5, -.5, z, .34, .14, M.flat("232323"), n=12)                     # pneu
    s.cyl(.5, -.5, z + .14, .17, .005, MF.zinco(.9), n=12)
    f = face_front(-1.5)
    s.opening(f, .6, 0, .75, 1.8, post)
    s.lbox(f, .6 - .375, .6 + .2, 0, 1.8, 0, .025, MF.chita())               # cortina na porta
    s.window(f, -.9, 1.0, .5, .45, post, leaf=post)
    s.use("lote")
    s.lata(-1.4, -1.85, plant=False, water=True)
    s.lata(-1.1, -1.95, plant=False, water=True)
    for k in range(4):
        s.box(1.3, -2.4 + k * .02, k * .05, 2.4, -2.2 + k * .02, (k + 1) * .05, M.madeira("7a6a55"))
    return s.finish((-1.7, -1.5, 1.7, 1.5), top)


def barraco_06():
    """Birosca: balcão aberto para o beco, aba de madeira escorada, prateleira de garrafas e tamboretes."""
    s = Barraco("barraco_06")
    wall, wood = MF.tabuas("6b5a45", "5f8f5a"), M.madeira("6a4a2c")
    hf, hb = 2.6, 2.3
    k = (hb - hf) / 3.3
    s.box(-2.1, -1.5, 0, 2.1, 1.8, .05, M.cimento("7d7a72"))
    s.box(-2.1, 1.72, 0, 2.1, 1.8, hb, wall)
    for x0, x1 in ((-2.1, -2.02), (2.02, 2.1)):
        s.prism([(-1.5, 0), (1.8, 0), (1.8, hb), (-1.5, hf)], "x", x0, x1, wall)
    s.box(-2.1, -1.58, 0, 2.1, -1.5, 1.0, wall)                    # balcão
    s.box(-2.1, -1.58, 2.0, 2.1, -1.5, hf, wall)
    s.box(-2.1, -1.58, 1.0, -1.5, -1.5, 2.0, wall)
    s.box(1.1, -1.58, 1.0, 2.1, -1.5, 2.0, wall)
    s.box(-1.55, -1.68, 1.0, 1.15, -1.32, 1.06, wood)
    for z in (1.2, 1.6):
        s.box(-1.95, 1.5, z, 1.95, 1.72, z + .04, wood)
        for i in range(13):
            x = -1.8 + i * .28
            s.cyl(x, 1.61, z + .04, .045, .26, M.flat(("2f6b3a", "6b3a1f", "c9d6d0", "b02a2a")[i % 4], .3), n=6)
    s.box(-1.9, .9, 0, -1.2, 1.5, .9, wood)                         # geladeira de gelo
    top = s.shed_over(-2.1, -1.5, 2.1, 1.8, hf, hb, MF.zinco(.5))
    s.box(-1.6, -2.45, 2.0, 1.2, -1.55, 2.05, wall)                 # aba levantada
    for x in (-1.5, 1.1):
        s.box(x - .025, -2.42, 1.0, x + .025, -2.37, 2.0, wood)
    f = face_front(-1.58)
    s.lbox(f, -1.3, .9, 2.08, 2.5, 0, .04, M.flat("f1ede2"))           # placa da birosca
    for j, c in enumerate(("b02a2a", "1f3f8f", "b02a2a")):
        s.lbox(f, -1.15 + j * .7, -.65 + j * .7, 2.2, 2.38, 0, .05, M.flat(c))
    s.use("lote")
    for x in (-.9, .3):
        s.cyl(x, -2.1, 0, .03, .55, wood, n=4)
        s.cyl(x, -2.1, .55, .17, .05, M.flat("a83a2a"), n=8)
    s.box(1.5, -2.25, 0, 2.05, -1.85, .32, M.madeira("c9a26a"))     # engradado
    for i in range(6):
        s.cyl(1.6 + (i % 3) * .17, -2.15 + (i // 3) * .17, .32, .04, .2, M.flat("2f6b3a", .3), n=6)
    return s.finish((-2.1, -1.58, 2.1, 1.8), top)


def barraco_07():
    """Sobrado de madeira amarela: dois andares, escada de tábua pelo lado, cortina de chita e varal."""
    s = Barraco("barraco_07")
    wall, wood = MF.tabuas("8a7458", "d8b45a"), M.madeira("5a4030")
    s.box(-1.85, -1.55, 0, 1.85, 1.65, .12, M.cimento("8d8a82"))
    s.shack(-1.8, -1.5, 1.8, 1.6, 4.9, 4.6, wall)
    s.box(-1.86, -1.56, 2.35, 1.86, 1.66, 2.5, wood)                  # viga do assoalho de cima
    top = s.shed_over(-1.8, -1.5, 1.8, 1.6, 4.9, 4.6, MF.zinco(.6))
    s.stones([(-1.2, -1.2), (.8, -.9), (1.3, 1.2)])
    f = face_front(-1.5)
    s.plank_door(f, .7, .12, .8, 1.9, MF.tabuas("5e5346"), wall)
    s.window(f, -.9, 1.0, .6, .55, wall, leaf=wall)
    s.window(f, -.4, 3.15, .8, .7, wall, curtain=True)
    s.plank_door(face_right(1.8), .9, 2.5, .7, 1.8, MF.tabuas("5e5346"), wall)
    n, rise, d = 9, 2.5 / 9, .26
    for i in range(n):                                               # escada de tábua
        y = -1.45 + i * d
        s.box(1.88, y, (i + 1) * rise - .05, 2.45, y + d, (i + 1) * rise, wood)
    s.box(1.85, .9, 2.45, 2.5, 1.6, 2.5, wood)
    for y in (-1.45, .9):
        s.box(2.4, y, 0, 2.47, y + .07, 2.5 + (1.0 if y > 0 else .9), wood)
    s.use("lote")
    for x in (-2.45, .9):
        s.box(x - .03, -2.25, 0, x + .03, -2.19, 1.95, wood)
    s.box(-2.45, -2.23, 1.88, .9, -2.21, 1.9, MF.escuro())
    s.clothes(-2.45, .9, -2.22, 1.88, ("f1f1e6", "c0392b", "2e6da4", "f1f1e6", "e8c547"))
    s.lata(-1.6, -1.8)
    return s.finish((-1.8, -1.5, 2.47, 1.6), top)


def barraco_08():
    """Alvenaria amarela chapiscada com cerquinha de ripa, bananeira no terreiro e antena num bambu."""
    s = Barraco("barraco_08")
    wall = M.reboco("e8c86a")
    s.box(-1.95, -.75, 0, 1.95, 2.25, .2, M.cimento("8d8a82"))
    s.shack(-1.9, -.7, 1.9, 2.2, 2.55, 2.3, wall)
    s.box(-1.92, -.72, 0, 1.92, 2.22, .35, M.reboco("9a8a5a"))
    top = s.shed_over(-1.9, -.7, 1.9, 2.2, 2.55, 2.3, M.amianto(), ovb=.25)
    f = face_front(-.7)
    green = M.madeira("4f7a4a")
    s.plank_door(f, .5, .2, .8, 1.95, green, M.reboco("f2ede2"))
    s.window(f, -1.0, 1.05, .75, .65, M.reboco("f2ede2"), leaf=green)
    s.cyl(2.2, 2.0, 0, .045, 4.8, M.flat("b9a65a"), n=6)               # bambu da antena
    s.antenna(2.2, 2.0, 4.6)
    s.use("lote")
    s.box(-2.4, -2.45, 0, 2.4, -.7, .03, M.flat("7a6448"))           # terreiro
    ripa = MF.tabuas("8c8476")
    s.fence([(-2.4, -2.45, 2.4, -2.45), (-2.4, -2.45, -2.4, -.7), (2.4, -2.45, 2.4, -.7)], ripa, gap=(.05, .95))
    for x0, x1 in ((-2.4, .05), (.95, 2.4)):
        s.extra_solid(x0, -2.5, x1, -2.4, .9, "muro")
    s.extra_solid(-2.45, -2.45, -2.35, -.7, .9, "muro")
    s.extra_solid(2.35, -2.45, 2.45, -.7, .9, "muro")
    s.cyl(-1.7, -1.7, .03, .12, 1.6, M.flat("6f7a3a"), n=6)           # bananeira
    leaf = M.folha("4f8f3a")
    for i in range(6):
        a = i * math.pi / 3 + .3
        s.obox((-1.7 + math.cos(a) * .55, -1.7 + math.sin(a) * .55, 1.55), (1.1, .3, .03), leaf, rz=a, ry=.35)
    s.bush(1.6, -1.6, .35, M.folha("3f7a3a"), z=.03)
    return s.finish((-1.9, -.7, 1.9, 2.2), top)


def largo():
    """O largo do meio do quarteirão: bica d'água com tanque, latas na fila, poste de madeira com os
    'gatos' de luz, banco de tábua e uma mangueira."""
    s = Barraco("largo")
    s.box(-.55, -.35, 0, .55, .35, .6, M.cimento("9a978e"))
    s.box(-.45, -.25, .55, .45, .25, .601, M.flat("4a7f9a"))
    s.cyl(0, .22, .6, .03, .7, MF.estanho(), n=6)
    s.box(-.03, -.05, 1.25, .03, .22, 1.3, MF.estanho())
    s.cyl(2.0, 2.0, 0, .11, 7.0, M.madeira("5a4a3a"), n=6)
    s.box(1.2, 1.95, 6.6, 2.8, 2.05, 6.7, M.madeira("5a4a3a"))
    fio = MF.escuro()
    for end in ((-2.65, 2.4, 3.4), (2.65, -2.4, 3.2), (-2.6, -2.6, 3.6), (2.6, 2.6, 4.0)):
        s.wire((1.3 if end[0] < 0 else 2.7, 2.0, 6.7), end, fio)
    s.extra_solid(1.85, 1.85, 2.15, 2.15, 7.0, "poste")
    s.use("lote")
    for i in range(5):
        s.lata(-.4 + i * .3, -.75, plant=False, water=i % 2 == 0)
    for x in (-2.1, -1.0):
        s.box(x - .12, 1.2, 0, x + .12, 1.6, .4, M.cimento("9a978e"))
    s.box(-2.3, 1.25, .4, -.8, 1.55, .45, M.madeira("6a5a45"))
    s.tree(-1.6, -1.7, 2.6, 1.6, M.folha("3e6e33"))
    return s.finish((-.55, -.35, .55, .35), .6, kind="bica")


if __name__ == "__main__":   # importado por casebres_alvenaria.py só pelas peças
    export_all([barraco_01, barraco_02, barraco_03, barraco_04, barraco_05, barraco_06, barraco_07, barraco_08, largo],
               OUT, "barracos.json", "barracos_comunidade.blend", spacing=6.0, cols=5, overview="comunidade.png")
