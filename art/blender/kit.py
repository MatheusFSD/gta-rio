# Kit de modelagem do GTA Rio: texturas em pixel, materiais e primitivas para construir prédios por código
# no Blender (usado por casas_suburbio.py e barracos_comunidade.py).
#
# Convenções: metros; cada modelo centrado na origem do seu lote; a frente (rua) fica em -Y no Blender, que
# vira +Z no Godot (o glTF troca Y e Z). Cada modelo tem dois objetos: "<nome>_casa" (o corpo, que o jogo
# deixa transparente quando fica entre a câmera e o herói) e "<nome>_lote" (chão, muros, plantas, tralha).
import bpy, bmesh, math, os, sys, json, random
import numpy as np
from mathutils import Vector, Matrix

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
ROOT = os.path.abspath(next((a for a in ARGS if not a.startswith("--")), os.getcwd()))
RENDER = "--sem-render" not in ARGS
ART = os.path.join(ROOT, "art", "blender")
TEXDIR = os.path.join(ART, "texturas")
PREVIEWS = os.path.join(ART, "previews")
for d in (TEXDIR, PREVIEWS):
    os.makedirs(d, exist_ok=True)

for ob in list(bpy.data.objects):
    bpy.data.objects.remove(ob, do_unlink=True)
for coll in (bpy.data.meshes, bpy.data.materials, bpy.data.images, bpy.data.cameras, bpy.data.lights):
    for block in list(coll):
        coll.remove(block)

PL = .45      # piso elevado (porão / embasamento)
WH = 3.4      # altura da parede até o beiral
OV = .5       # beiral
SL = .55      # caimento do telhado (altura por metro)
GATE = 1.7    # vão do portão: com corpo de 0,30 m e grade de navegação de 0,8 m, sempre sobra uma célula livre
X, Y, Z = Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))

# --------------------------------------------------------------------------------------------- texturas
N = 64
RNG = np.random.default_rng(1970)
PRNG = random.Random(1970)


def hx(s):
    return np.array([int(s[i:i + 2], 16) / 255.0 for i in (0, 2, 4)])


def srgb2lin(c):
    return c / 12.92 if c <= .04045 else ((c + .055) / 1.055) ** 2.4


def noise(cells, n=N):
    """Ruído de valor que repete nas bordas (a textura ladrilha sem emenda)."""
    g = RNG.random((cells, cells))
    x = np.arange(n) * cells / n
    i0 = np.floor(x).astype(int) % cells
    f = x - np.floor(x)
    i1 = (i0 + 1) % cells
    f = f * f * (3 - 2 * f)
    fy, fx = f[:, None], f[None, :]
    a, b = g[np.ix_(i0, i0)], g[np.ix_(i0, i1)]
    c, d = g[np.ix_(i1, i0)], g[np.ix_(i1, i1)]
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy


def voronoi(count, n=N):
    pts = RNG.random((count, 2)) * n
    yy, xx = np.mgrid[0:n, 0:n] + .5
    d = []
    for px, py in pts:
        dx = np.abs(xx - px)
        dx = np.minimum(dx, n - dx)
        dy = np.abs(yy - py)
        dy = np.minimum(dy, n - dy)
        d.append(np.sqrt(dx * dx + dy * dy))
    d = np.stack(d)
    order = np.argsort(d, axis=0)
    d1 = np.take_along_axis(d, order[:1], 0)[0]
    d2 = np.take_along_axis(d, order[1:2], 0)[0]
    return order[0], d2 - d1


def grain():
    return RNG.random((N, N)) - .5


def tex_reboco(c):
    v = .93 + .10 * (noise(4) - .5) + .06 * (noise(16) - .5) + .04 * grain()
    rgb = hx(c)[None, None, :] * v[..., None]
    stain = np.clip((noise(3) - .6) * 2.5, 0, 1)[..., None]       # mancha de umidade
    return rgb * (1 - .12 * stain)


def tex_cimento(c):
    v = .92 + .10 * (noise(6) - .5) + .07 * grain()
    return hx(c)[None, None, :] * v[..., None]


def tex_telha(c):
    """Telha colonial capa-e-canal: 4 telhas por metro ao longo do beiral, fiadas de 25 cm."""
    yy, xx = np.mgrid[0:N, 0:N]
    tw = th = N // 4
    fx, fy = (xx % tw + .5) / tw, (yy % th + .5) / th
    col, row = xx // tw, yy // th
    capa = col % 2 == 0
    bump = np.where(capa, .80 + .32 * np.sin(np.pi * fx), .58 + .16 * np.sin(np.pi * fx))
    shade = 1.06 - .22 * fy
    var = RNG.uniform(.82, 1.12, (4, 4))[row, col]
    v = bump * shade * var
    v = np.where(fy > 1 - 2.0 / th, v * .55, v)                  # sombra da telha de cima
    rgb = hx(c)[None, None, :] * v[..., None]
    moss = np.clip((noise(4) - .6) * 3, 0, 1)[..., None]          # limo
    return rgb * (1 - .45 * moss) + np.array([.16, .18, .11]) * .45 * moss


def tex_caquinho():
    """Piso de caquinho vermelho, com um caco amarelo ou preto aqui e ali."""
    cell, edge = voronoi(46)
    k = cell.max() + 1
    base = np.tile(hx("a3302a"), (k, 1)) * RNG.uniform(.75, 1.1, (k, 1))
    r = RNG.random(k)
    base[r < .1] = hx("d6ac3a")
    base[(r >= .1) & (r < .15)] = hx("2b2b2b")
    rgb = base[cell] * (.95 + .1 * (noise(8) - .5))[..., None]
    rgb[edge < 1.3] = hx("cfc6b5")
    return rgb


def tex_pedra(c="b9ab95"):
    cell, edge = voronoi(16)
    k = cell.max() + 1
    tones = hx(c)[None, :] * RNG.uniform(.72, 1.12, (k, 1)) + RNG.uniform(-.04, .04, (k, 3))
    rgb = tones[cell] * (.9 + .2 * (noise(16) - .5))[..., None]
    rgb[(edge >= 2.2) & (edge < 3.2)] *= .8
    rgb[edge < 2.2] = hx("6e655a")
    return rgb


def tex_madeira(c):
    yy, xx = np.mgrid[0:N, 0:N]
    plank = RNG.uniform(.88, 1.1, 8)[(xx // 8) % 8]
    v = plank + .07 * np.sin((xx % 8) * .9 + 6 * noise(8)) + .04 * grain()
    v = np.where(xx % 8 == 0, v * .55, v)
    return hx(c)[None, None, :] * v[..., None]


def tex_veneziana(c):
    yy, xx = np.mgrid[0:N, 0:N]
    f = (yy % 8) / 8.0
    v = .72 + .36 * f
    v = np.where(yy % 8 == 0, .42, v)
    v = v * (.96 + .08 * (noise(8) - .5))
    return hx(c)[None, None, :] * v[..., None]


def tex_chapa(c):
    """Portão de chapa com frisos horizontais."""
    yy, xx = np.mgrid[0:N, 0:N]
    v = np.where(yy % 16 < 2, .6, np.where(yy % 16 < 4, 1.1, .92)) * (.95 + .1 * (noise(8) - .5))
    rust = np.clip((noise(4) - .65) * 3, 0, 1)[..., None]
    rgb = hx(c)[None, None, :] * v[..., None]
    return rgb * (1 - .5 * rust) + hx("7a4a2a") * .5 * rust


def tex_tijolo():
    yy, xx = np.mgrid[0:N, 0:N]
    row = yy // 8
    shift = (row % 2) * 8
    col = ((xx + shift) % N) // 16
    var = RNG.uniform(.78, 1.12, (8, 4))[row % 8, col]
    rgb = hx("b25c37")[None, None, :] * (var * (.95 + .1 * grain()))[..., None]
    mortar = (yy % 8 == 0) | (((xx + shift) % 16) == 0)
    rgb[mortar] = hx("bdb3a2")
    return rgb


def tex_azulejo():
    yy, xx = np.mgrid[0:N, 0:N]
    fx, fy = (xx % 16) - 7.5, (yy % 16) - 7.5
    d = np.abs(fx) + np.abs(fy)
    rgb = np.ones((N, N, 3)) * hx("eef0ea")
    blue = hx("2f5d9e")
    rgb[(d > 4) & (d < 7)] = blue
    rgb[d < 2] = blue
    rgb[(xx % 16 == 0) | (yy % 16 == 0)] = hx("c8c8c0")
    return rgb


def tex_amianto():
    """Telha ondulada de amianto (Eternit), cinza e manchada."""
    yy, xx = np.mgrid[0:N, 0:N]
    v = (.82 + .22 * np.sin(2 * np.pi * xx / 8.0)) * (.92 + .16 * (noise(4) - .5))
    rgb = hx("a9aaa3")[None, None, :] * v[..., None]
    dirt = np.clip((noise(3) - .5) * 2, 0, 1)[..., None]
    return rgb * (1 - .25 * dirt)


def tex_folha(c):
    v = .78 + .45 * (noise(8) - .5) + .25 * grain()
    return hx(c)[None, None, :] * v[..., None]


MATS, SCALE = {}, {}


def _mk(key, scale, rgb=None, color=None, rough=.92, metal=0.0):
    if key in MATS:
        return MATS[key]
    m = bpy.data.materials.new(key)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    if rgb is not None:
        h, w = rgb.shape[:2]
        img = bpy.data.images.new(key, w, h, alpha=False)
        px = np.ones((h, w, 4), np.float32)
        px[..., :3] = np.clip(rgb, 0, 1)
        img.pixels.foreach_set(px.ravel())
        img.filepath_raw = os.path.join(TEXDIR, key + ".png")
        img.file_format = "PNG"
        img.save()
        tn = nt.nodes.new("ShaderNodeTexImage")
        tn.image = img
        tn.interpolation = "Closest"
        nt.links.new(tn.outputs["Color"], bsdf.inputs["Base Color"])
    else:
        bsdf.inputs["Base Color"].default_value = (*[srgb2lin(c) for c in hx(color)], 1)
    MATS[key], SCALE[key] = m, scale
    return m


class M:
    reboco = staticmethod(lambda c: _mk("reboco_" + c, 2.0, tex_reboco(c)))
    cimento = staticmethod(lambda c="a9a69c": _mk("cimento_" + c, 2.0, tex_cimento(c)))
    telha = staticmethod(lambda c: _mk("telha_" + c, 1.0, tex_telha(c)))
    veneziana = staticmethod(lambda c: _mk("veneziana_" + c, .5, tex_veneziana(c)))
    madeira = staticmethod(lambda c: _mk("madeira_" + c, 1.0, tex_madeira(c)))
    chapa = staticmethod(lambda c: _mk("chapa_" + c, 1.0, tex_chapa(c), rough=.6, metal=.3))
    folha = staticmethod(lambda c: _mk("folha_" + c, 1.0, tex_folha(c)))
    pedra = staticmethod(lambda: _mk("pedra", 1.6, tex_pedra()))
    caquinho = staticmethod(lambda: _mk("caquinho", 1.6, tex_caquinho()))
    tijolo = staticmethod(lambda: _mk("tijolo", .8, tex_tijolo()))
    azulejo = staticmethod(lambda: _mk("azulejo", .6, tex_azulejo()))
    amianto = staticmethod(lambda: _mk("amianto", 1.4, tex_amianto()))
    grama = staticmethod(lambda: _mk("grama", 2.0, tex_folha("5d8a45")))
    flat = staticmethod(lambda c, rough=.9, metal=0.0: _mk("cor_" + c, 1.0, color=c, rough=rough, metal=metal))
    vidro = staticmethod(lambda: _mk("vidro", 1.0, color="27323b", rough=.25))
    ferro = staticmethod(lambda c="262626": _mk("ferro_" + c, 1.0, color=c, rough=.55, metal=.4))


# ------------------------------------------------------------------------------------------- geometria
def face_front(y):
    return (Vector((0, y, 0)), X, -Y)


def face_back(y):
    return (Vector((0, y, 0)), X, Y)


def face_left(x):
    return (Vector((x, 0, 0)), Y, -X)


def face_right(x):
    return (Vector((x, 0, 0)), Y, X)


def _map(axis, u, v, a):
    if axis == "y":
        return (u, a, v)
    if axis == "x":
        return (a, u, v)
    return (u, v, a)


def circle(cx, cy, r, n):
    return [(cx + r * math.cos(2 * math.pi * i / n), cy + r * math.sin(2 * math.pi * i / n)) for i in range(n)]


class Mesh:
    """Uma malha em construção: cada peça é um sólido fechado com as normais recalculadas."""

    def __init__(self, name):
        self.name, self.bm, self.mats = name, bmesh.new(), []

    def part(self, faces, m):
        if m not in self.mats:
            self.mats.append(m)
        idx = self.mats.index(m)
        for f in faces:
            f.material_index = idx
        bmesh.ops.recalc_face_normals(self.bm, faces=faces)

    def solid(self, ring_a, ring_b, m):
        bm = self.bm
        va = [bm.verts.new(p) for p in ring_a]
        vb = [bm.verts.new(p) for p in ring_b]
        faces = [bm.faces.new(va), bm.faces.new(list(reversed(vb)))]
        n = len(va)
        for i in range(n):
            j = (i + 1) % n
            faces.append(bm.faces.new((va[i], va[j], vb[j], vb[i])))
        self.part(faces, m)

    def to_object(self, atlas=None):
        """Cria o objeto. Sem atlas: um material por peça (o .blend e os renders). Com atlas
        (material, {nome: célula}, grade): um material só; UV repete a textura em coordenadas do mundo
        e o segundo UV guarda a célula do atlas, que o shader do jogo (shaders/atlas.gdshader) usa."""
        bm = self.bm.copy()
        bm.normal_update()
        uv = bm.loops.layers.uv.verify()
        cell_uv = bm.loops.layers.uv.new("celula") if atlas else None
        for f in bm.faces:
            n = f.normal
            t = X.copy() if abs(n.z) > .999 else Vector((-n.y, n.x, 0)).normalized()
            b = n.cross(t)
            name = self.mats[f.material_index].name
            sc = SCALE[name]
            if atlas:
                cx, cy = atlas[1][name]
                # O glTF inverte v (v' = 1 - v): gravado assim, o jogo recebe a linha contada de cima.
                cell = (cx, 1 - (atlas[2] - 1 - cy))
            for loop in f.loops:
                p = loop.vert.co
                loop[uv].uv = (p.dot(t) / sc, p.dot(b) / sc)
                if atlas:
                    loop[cell_uv].uv = cell
            if atlas:
                f.material_index = 0
        me = bpy.data.meshes.new(self.name)
        bm.to_mesh(me)
        bm.free()
        for m in ([atlas[0]] if atlas else self.mats):
            me.materials.append(m)
        ob = bpy.data.objects.new(self.name, me)
        bpy.context.scene.collection.objects.link(ob)
        return ob


class House:
    def __init__(self, name):
        self.name = name
        self.meshes = {"casa": Mesh(name + "_casa"), "lote": Mesh(name + "_lote")}
        self.cur = self.meshes["casa"]
        self.spec = {}

    def use(self, which):
        self.cur = self.meshes[which]
        return self

    # --- primitivas
    def box(self, x0, y0, z0, x1, y1, z1, m):
        x0, x1 = min(x0, x1), max(x0, x1)
        y0, y1 = min(y0, y1), max(y0, y1)
        z0, z1 = min(z0, z1), max(z0, z1)
        ring = [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
        self.cur.solid([(x, y, z0) for x, y in ring], [(x, y, z1) for x, y in ring], m)

    def prism(self, poly, axis, a0, a1, m):
        self.cur.solid([_map(axis, u, v, a0) for u, v in poly], [_map(axis, u, v, a1) for u, v in poly], m)

    def lbox(self, face, u0, u1, v0, v1, d0, d1, m):
        """Caixa no referencial de uma parede: u ao longo dela, v para cima, d para fora."""
        o, r, n = face
        u0, u1, v0, v1, d0, d1 = min(u0, u1), max(u0, u1), min(v0, v1), max(v0, v1), min(d0, d1), max(d0, d1)

        def P(u, v, d):
            return tuple(o + r * u + Z * v + n * d)

        ring = [(u0, d0), (u1, d0), (u1, d1), (u0, d1)]
        self.cur.solid([P(u, v0, d) for u, d in ring], [P(u, v1, d) for u, d in ring], m)

    def cyl(self, x, y, z0, r, h, m, n=10):
        self.prism(circle(x, y, r, n), "z", z0, z0 + h, m)

    def blob(self, x, y, z, r, m, squash=.8, jitter=.12):
        mat = Matrix.Translation((x, y, z)) @ Matrix.Diagonal((1, 1, squash, 1))
        res = bmesh.ops.create_icosphere(self.cur.bm, subdivisions=1, radius=r, matrix=mat)
        verts = res["verts"]
        for v in verts:
            v.co += Vector((PRNG.uniform(-1, 1), PRNG.uniform(-1, 1), PRNG.uniform(-1, 1))) * r * jitter
        faces = list({f for v in verts for f in v.link_faces})
        self.cur.part(faces, m)

    # --- telhados
    def hip(self, x0, y0, x1, y1, z, sl, m, t=.12, cap=True):
        """Telhado de quatro águas; z é a face de baixo do beiral. Devolve a altura da cumeeira."""
        bm = self.cur.bm
        w, d = x1 - x0, y1 - y0
        cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
        zt = z + t
        if w >= d:
            h = sl * d / 2
            R0, R1 = (x0 + d / 2, cy, zt + h), (x1 - d / 2, cy, zt + h)
        else:
            h = sl * w / 2
            R0, R1 = (cx, y0 + w / 2, zt + h), (cx, y1 - w / 2, zt + h)
        B = [bm.verts.new(p) for p in ((x0, y0, z), (x1, y0, z), (x1, y1, z), (x0, y1, z))]
        E = [bm.verts.new(p) for p in ((x0, y0, zt), (x1, y0, zt), (x1, y1, zt), (x0, y1, zt))]
        faces = [bm.faces.new(B)]
        for i in range(4):
            j = (i + 1) % 4
            faces.append(bm.faces.new((B[i], B[j], E[j], E[i])))
        if abs(w - d) < 1e-4:
            r = bm.verts.new(R0)
            for i in range(4):
                faces.append(bm.faces.new((E[i], E[(i + 1) % 4], r)))
        else:
            r0, r1 = bm.verts.new(R0), bm.verts.new(R1)
            if w >= d:
                faces += [bm.faces.new((E[0], E[1], r1, r0)), bm.faces.new((E[1], E[2], r1)),
                          bm.faces.new((E[2], E[3], r0, r1)), bm.faces.new((E[3], E[0], r0))]
            else:
                faces += [bm.faces.new((E[0], E[1], r0)), bm.faces.new((E[1], E[2], r1, r0)),
                          bm.faces.new((E[2], E[3], r1)), bm.faces.new((E[3], E[0], r0, r1))]
        self.cur.part(faces, m)
        top = zt + h
        if cap and abs(w - d) > .3:   # cumeeira
            if w >= d:
                self.box(R0[0] - .1, cy - .11, top - .06, R1[0] + .1, cy + .11, top + .07, m)
            else:
                self.box(cx - .11, R0[1] - .1, top - .06, cx + .11, R1[1] + .1, top + .07, m)
        return top + .07

    def hip_over(self, x0, y0, x1, y1, wall_top, m, sl=SL, ov=OV):
        """Quatro águas sobre um retângulo de paredes, com o beiral encostando no topo delas."""
        return self.hip(x0 - ov, y0 - ov, x1 + ov, y1 + ov, wall_top - ov * sl, sl, m)

    def gable(self, axis, c, hw, ov, sl, a0, a1, wall_top, m, t=.12):
        """Duas águas com a cumeeira ao longo de axis ('x' ou 'y'), centrada em c, paredes a c±hw."""
        zb, za = wall_top - ov * sl, wall_top + hw * sl
        prof = [(c - hw - ov, zb), (c, za), (c + hw + ov, zb), (c + hw + ov, zb + t), (c, za + t), (c - hw - ov, zb + t)]
        self.prism(prof, axis, a0, a1, m)
        if axis == "y":
            self.box(c - .11, a0 - .02, za + t - .06, c + .11, a1 + .02, za + t + .07, m)
        else:
            self.box(a0 - .02, c - .11, za + t - .06, a1 + .02, c + .11, za + t + .07, m)
        return za + t + .07

    def gable_wall(self, axis, c, hw, sl, wall_top, a0, a1, m):
        """Oitão: o triângulo de parede sob as duas águas."""
        self.prism([(c - hw, wall_top - .01), (c + hw, wall_top - .01), (c, wall_top + hw * sl - .01)], axis, a0, a1, m)

    def shed(self, axis, u_hi, z_hi, u_lo, z_lo, a0, a1, m, t=.1):
        self.prism([(u_hi, z_hi), (u_lo, z_lo), (u_lo, z_lo + t), (u_hi, z_hi + t)], axis, a0, a1, m)

    # --- paredes e esquadrias
    def body(self, x0, y0, x1, y1, h, wall, plinth, cornice, pl=PL):
        self.box(x0, y0, 0, x1, y1, h, wall)
        self.box(x0 - .03, y0 - .03, 0, x1 + .03, y1 + .03, pl, plinth)
        self.box(x0 - .05, y0 - .05, h - .22, x1 + .05, y1 + .05, h, cornice)

    def arch_wall(self, x0, x1, y0, y1, zb, h, arches, m, plinth=None):
        """Parede de varanda com arcos plenos: arches = [(centro, largura, altura do nascimento)]."""
        poly = [(x0, zb)]
        for cx, w, spring in sorted(arches):
            r = w / 2
            poly += [(cx - r, zb), (cx - r, zb + spring)]
            for k in range(1, 8):
                a = math.pi - math.pi * k / 8
                poly.append((cx + r * math.cos(a), zb + spring + r * math.sin(a)))
            poly += [(cx + r, zb + spring), (cx + r, zb)]
        poly += [(x1, zb), (x1, h), (x0, h)]
        self.prism(poly, "y", y0, y1, m)
        if plinth is not None:
            self.box(x0 - .03, y0 - .03, 0, x1 + .03, y1 + .03, zb, plinth)

    def window(self, face, cu, v0, w, h, fill, frame, style="veneziana", grade=None):
        self.lbox(face, cu - w / 2 - .12, cu + w / 2 + .12, v0 - .12, v0 + h + .12, 0, .03, frame)     # moldura
        self.lbox(face, cu - w / 2, cu + w / 2, v0, v0 + h, 0, .05, fill)
        self.lbox(face, cu - w / 2 - .2, cu + w / 2 + .2, v0 - .2, v0 - .1, 0, .1, frame)          # peitoril
        self.lbox(face, cu - w / 2 - .16, cu + w / 2 + .16, v0 + h + .12, v0 + h + .2, 0, .06, frame)  # verga
        if style == "veneziana":
            self.lbox(face, cu - .02, cu + .02, v0, v0 + h, 0, .065, frame)
        elif style == "vidro":
            self.lbox(face, cu - .025, cu + .025, v0, v0 + h, 0, .065, frame)
            self.lbox(face, cu - w / 2, cu + w / 2, v0 + h * .62, v0 + h * .62 + .05, 0, .065, frame)
        if grade is not None:
            self.grade(face, cu - w / 2, cu + w / 2, v0, v0 + h, grade, d=.1, spacing=.13)

    def door(self, face, cu, v0, w, h, leaf, frame):
        self.lbox(face, cu - w / 2 - .1, cu + w / 2 + .1, v0, v0 + h + .1, 0, .03, frame)
        self.lbox(face, cu - w / 2, cu + w / 2, v0, v0 + h, 0, .05, leaf)
        for pv in (v0 + .25, v0 + h * .55):   # almofadas
            self.lbox(face, cu - w / 2 + .1, cu + w / 2 - .1, pv, pv + h * .3, 0, .07, leaf)
        self.lbox(face, cu + w / 2 - .14, cu + w / 2 - .08, v0 + 1.0, v0 + 1.08, 0, .1, M.ferro("c9a227"))

    def grade(self, face, u0, u1, z0, z1, m, d=0.0, spacing=.12, bar=.025, mid=False):
        """Grade de ferro: barras verticais (z0 pode ser uma função de u) e travessas."""
        cnt = max(1, int(round((u1 - u0) / spacing)))
        for i in range(1, cnt):
            u = u0 + (u1 - u0) * i / cnt
            zb = z0(u) if callable(z0) else z0
            self.lbox(face, u - bar / 2, u + bar / 2, zb, z1, d - bar / 2, d + bar / 2, m)
        zb0 = z0(u0) if callable(z0) else z0
        if not callable(z0):
            self.lbox(face, u0, u1, zb0, zb0 + .04, d - .02, d + .02, m)
        self.lbox(face, u0, u1, z1 - .04, z1, d - .02, d + .02, m)
        if mid:
            zm = (zb0 + z1) / 2 if not callable(z0) else z1 - .3
            self.lbox(face, u0, u1, zm - .02, zm + .02, d - .02, d + .02, m)

    def plate(self, face, u, v):
        """Placa azul de número, como as da prefeitura."""
        self.lbox(face, u - .13, u + .13, v, v + .17, 0, .03, M.flat("1f3f8f"))
        self.lbox(face, u - .07, u + .07, v + .04, v + .13, 0, .035, M.flat("e8e8e8"))

    def steps(self, x0, x1, y_edge, top, n, depth, m):
        """Degraus descendo para -y a partir da beira de uma varanda."""
        for i in range(n):
            ya = y_edge - depth * (n - i)
            self.box(x0, ya, 0, x1, ya + depth, top * (i + 1) / (n + 1), m)

    def antenna(self, x, y, z):
        """Antena de TV espinha-de-peixe, obrigatória nos telhados dos anos 70."""
        al = M.ferro("8a8d8f")
        self.box(x - .025, y - .025, z - .2, x + .025, y + .025, z + 1.8, al)
        self.box(x - .9, y - .015, z + 1.55, x + .9, y + .015, z + 1.58, al)
        for k, half in enumerate((.55, .48, .4, .32, .25, .2)):
            xx = x - .8 + k * .3
            self.box(xx - .015, y - half, z + 1.55, xx + .015, y + half, z + 1.58, al)

    # --- lote
    def floor(self, m):
        self.box(-4.9, -4.85, 0, 4.9, 4.9, .04, m)

    def muro(self, gate_x, style, wall, cap, grade=None, hb=1.0, hg=1.7, side=None, side_h=1.7,
             pillar=None, pillar_cap="flat", roof=None, chapa=None, gate_m=None):
        """Muro da frente com pilares, portão aberto para dentro, e muros de divisa dos lados e do fundo."""
        y0, y1 = -5.0, -4.85
        face = face_front(-5.0)
        pillar = pillar or wall
        gl, gr = gate_x - GATE / 2 - .15, gate_x + GATE / 2 + .15   # centros dos pilares do portão
        fixed = {-4.85, gl, gr, 4.85}
        if chapa:
            fixed |= set(chapa)
        xs = sorted(fixed)
        keep = {(gl, gr)} | ({tuple(chapa)} if chapa else set())
        pts = [xs[0]]
        for a, b in zip(xs, xs[1:]):
            k = 1 if (a, b) in keep else max(1, math.ceil((b - a) / 2.8))
            pts += [a + (b - a) * i / k for i in range(1, k + 1)]
        ph = (hg + .1) if grade is not None else hb + .2
        for a, b in zip(pts, pts[1:]):
            if (a, b) == (gl, gr):
                continue
            a2, b2 = a + .15, b - .15
            if chapa and (a, b) == tuple(chapa):
                self.box(a2, y0 + .02, .04, b2, y1 - .02, hg, M.chapa("4f6f8a"))
                continue
            if style == "concha":
                dip = .35
                poly = [(a2, 0), (b2, 0), (b2, hb)]
                poly += [(a2 + (b2 - a2) * t, hb - dip * math.sin(math.pi * t)) for t in np.linspace(1, 0, 9)[1:-1]]
                poly += [(a2, hb)]
                self.prism(poly, "y", y0, y1, wall)
                if grade is not None:
                    self.grade(face, a2, b2, lambda u, a2=a2, b2=b2: hb - dip * math.sin(math.pi * (u - a2) / (b2 - a2)),
                               hg, grade, d=-.075, mid=True)
            elif style == "cobogo":
                self.box(a2, y0, 0, b2, y1, .35, wall)
                rows, cols = 3, max(2, int(round((b2 - a2) / .2)))
                for i in range(cols + 1):
                    u = a2 + (b2 - a2) * i / cols
                    self.box(u - .025, y0, .35, u + .025, y1, .95, wall)
                for j in range(1, rows):
                    zz = .35 + .6 * j / rows
                    self.box(a2, y0, zz - .025, b2, y1, zz + .025, wall)
                self.box(a2 - .02, y0 - .03, .95, b2 + .02, y1 + .03, 1.03, cap)
            else:
                self.box(a2, y0, 0, b2, y1, hb, wall)
                self.box(a2, y0 - .03, hb, b2, y1 + .03, hb + .06, cap)
                if grade is not None:
                    self.grade(face, a2, b2, hb + .06, hg, grade, d=-.075)
        for x in pts:
            self.box(x - .15, y0 - .02, 0, x + .15, y1 + .02, ph, pillar)
            if pillar_cap == "telha" and roof is not None:
                self.hip(x - .25, -4.925 - .25, x + .25, -4.925 + .25, ph, .6, roof, t=.05, cap=False)
            elif pillar_cap == "deco":
                self.box(x - .19, y0 - .05, ph, x + .19, y1 + .05, ph + .07, cap)
                self.box(x - .11, y0 + .01, ph + .07, x + .11, y1 - .01, ph + .2, cap)
            else:
                self.box(x - .19, y0 - .05, ph, x + .19, y1 + .05, ph + .06, cap)
        # Portão de duas folhas, abertas para dentro do quintal.
        gm = gate_m or grade or M.ferro()
        leaf = GATE / 2 - .03
        for side_x in (gate_x - GATE / 2 + .03, gate_x + GATE / 2 - .03):
            gface = (Vector((side_x, 0, 0)), Y, X)
            if gate_m is not None and grade is None:
                self.lbox(gface, -4.83, -4.83 + leaf, .06, min(hg, 1.6), -.02, .02, gm)
            else:
                self.grade(gface, -4.83, -4.83 + leaf, .06, min(hg, 1.6), gm, mid=True)
        side = side or wall
        self.box(-5.0, -4.85, 0, -4.9, 5.0, side_h, side)
        self.box(4.9, -4.85, 0, 5.0, 5.0, side_h, side)
        self.box(-4.9, 4.9, 0, 4.9, 5.0, side_h, side)
        self.spec.update({"gate": gate_x, "gate_w": GATE, "muro_h": hb if style != "cobogo" else 1.03, "side_h": side_h})

    def bush(self, x, y, r, m, z=.04):
        self.blob(x, y, z + r * .55, r, m)
        self.blob(x + r * .45, y - r * .3, z + r * .4, r * .7, m)

    def tree(self, x, y, h, r, crown, trunk=None):
        self.cyl(x, y, .04, .13, h, trunk or M.madeira("5a4030"), n=6)
        self.blob(x, y, h + r * .3, r, crown, squash=.7)
        self.blob(x + r * .5, y + r * .2, h + r * .1, r * .7, crown, squash=.7)

    def vaso(self, x, y, z, leaf):
        self.cyl(x, y, z, .17, .28, M.flat("a4522f"), n=8)
        self.blob(x, y, z + .45, .26, leaf, squash=1.2)

    def finish(self, body, top):
        x0, y0, x1, y1 = body
        # No Godot: x igual, z = -y (a frente vai para +z).
        self.spec.update({"body": [round(x0, 3), round(-y1, 3), round(x1, 3), round(-y0, 3)], "top": round(top, 2)})
        return self


# ---------------------------------------------------------------------------------------- exportação
def lin2srgb(c):
    return c * 12.92 if c <= .0031308 else 1.055 * c ** (1 / 2.4) - .055


def make_atlas(h):
    """Junta todas as texturas e cores lisas de um modelo num atlas de células de 64 x 64 px (o alfa
    guarda a rugosidade). No jogo cada malha vira uma superfície só: uma chamada de desenho em vez de
    uma por material. Devolve (material, {nome do material: (coluna, linha a partir de baixo)}, grade)."""
    mats = []
    for mesh in h.meshes.values():
        for m in mesh.mats:
            if m not in mats:
                mats.append(m)
    g = max(1, math.ceil(math.sqrt(len(mats))))
    px = np.zeros((g * N, g * N, 4), np.float32)
    cells = {}
    for i, m in enumerate(mats):
        cx, cy = i % g, i // g
        cells[m.name] = (cx, cy)
        nt = m.node_tree
        bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
        tex = next((n for n in nt.nodes if n.type == "TEX_IMAGE"), None)
        if tex is not None:
            rgb = np.array(tex.image.pixels[:], np.float32).reshape(N, N, 4)[..., :3]
        else:
            c = bsdf.inputs["Base Color"].default_value
            rgb = np.ones((N, N, 3), np.float32) * np.array([lin2srgb(c[k]) for k in range(3)], np.float32)
        px[cy * N:(cy + 1) * N, cx * N:(cx + 1) * N, :3] = rgb
        px[cy * N:(cy + 1) * N, cx * N:(cx + 1) * N, 3] = bsdf.inputs["Roughness"].default_value
    name = "atlas_" + h.name
    img = bpy.data.images.new(name, g * N, g * N, alpha=True)
    img.pixels.foreach_set(px.ravel())
    img.filepath_raw = os.path.join(TEXDIR, name + ".png")
    img.file_format = "PNG"
    img.save()
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    tn = mat.node_tree.nodes.new("ShaderNodeTexImage")
    tn.image = img
    tn.interpolation = "Closest"
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    mat.node_tree.links.new(tn.outputs["Color"], bsdf.inputs["Base Color"])
    return mat, cells, g


def export_all(builders, out_dir, json_name, blend_name, spacing=10.0, cols=4, overview="rua.png"):
    """Exporta cada modelo como GLB (só os seus dois objetos, na origem), grava o JSON das pegadas, monta
    uma rua de conferência no .blend (fileiras alternadas de frente uma para a outra) e renderiza."""
    os.makedirs(out_dir, exist_ok=True)
    specs, objects = {}, []
    for make in builders:
        h = make()
        atlas = make_atlas(h)
        obs = [m.to_object(atlas) for m in h.meshes.values()]
        bpy.ops.object.select_all(action="DESELECT")
        for ob in obs:
            ob.select_set(True)
        bpy.context.view_layer.objects.active = obs[0]
        bpy.ops.export_scene.gltf(filepath=os.path.join(out_dir, h.name + ".glb"), export_format="GLB", use_selection=True)
        tris = sum(len(p.vertices) - 2 for ob in obs for p in ob.data.polygons)
        print("exportada %s: %d triângulos, %d materiais no atlas %dx%d" % (h.name, tris, len(atlas[1]), atlas[2], atlas[2]))
        for ob in obs:   # o .blend fica com os materiais separados, mais fáceis de editar
            me = ob.data
            bpy.data.objects.remove(ob, do_unlink=True)
            bpy.data.meshes.remove(me)
        obs = [m.to_object() for m in h.meshes.values()]
        specs[h.name] = h.spec
        objects.append((h.name, obs))
    with open(os.path.join(out_dir, json_name), "w", encoding="utf-8") as fp:
        json.dump(specs, fp, indent=1, ensure_ascii=False)

    s = spacing / 10.0
    for i, (_, obs) in enumerate(objects):
        row, k = divmod(i, cols)
        side = 1 if row % 2 == 0 else -1
        for ob in obs:
            ob.location = ((k - (cols - 1) / 2) * spacing, side * spacing * (row // 2 + 1), 0)
            ob.rotation_euler = (0, 0, 0 if side > 0 else math.pi)
    scene = bpy.context.scene
    road = bpy.data.meshes.new("rua")
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=1)
    bm.to_mesh(road)
    bm.free()
    road_ob = bpy.data.objects.new("rua", road)
    road_ob.scale = (30 * s * cols / 4, 5 * s, 1)
    road_ob.location = (0, 0, -.01)
    road_ob.data.materials.append(M.flat("3b3e42"))
    scene.collection.objects.link(road_ob)
    ground = bpy.data.objects.new("chao", road.copy())
    ground.scale = (60 * s * cols / 4, 60 * s, 1)
    ground.location = (0, 0, -.03)
    ground.data.materials[0] = M.flat("aea795")
    scene.collection.objects.link(ground)
    sun_data = bpy.data.lights.new("sol", "SUN")
    sun_data.energy = 4.0
    sun_data.angle = math.radians(3)
    sun = bpy.data.objects.new("sol", sun_data)
    sun.rotation_euler = (math.radians(50), math.radians(-10), math.radians(35))
    scene.collection.objects.link(sun)
    world = scene.world or bpy.data.worlds.new("ceu")
    scene.world = world
    world.use_nodes = True
    bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs[0].default_value = (.55, .7, .9, 1)
    bg.inputs[1].default_value = .9
    cam_data = bpy.data.cameras.new("camera")
    cam_data.lens = 32
    cam = bpy.data.objects.new("camera", cam_data)
    scene.collection.objects.link(cam)
    scene.camera = cam
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(ART, blend_name), relative_remap=True)
    if not RENDER:
        print("pronto")
        return

    def aim(loc, target):
        cam.location = loc
        cam.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()

    try:
        scene.render.engine = "BLENDER_EEVEE"
    except TypeError:
        scene.render.engine = "BLENDER_EEVEE_NEXT"
    scene.render.resolution_x, scene.render.resolution_y = 800, 560
    scene.view_settings.view_transform = "Standard"
    try:
        scene.eevee.taa_render_samples = 16
    except AttributeError:
        pass
    for name, obs in objects:
        x, y, _ = obs[0].location
        front = -1 if y > 0 else 1
        aim((x + 7.5 * s, y + front * 13.0 * s, 7.5 * s), (x, y + front * 1.0 * s, 1.6))
        scene.render.filepath = os.path.join(PREVIEWS, name + ".png")
        bpy.ops.render.render(write_still=True)
    aim((-14 * s, -34 * s, 26 * s), (0, 0, 0))
    scene.render.filepath = os.path.join(PREVIEWS, overview)
    bpy.ops.render.render(write_still=True)
    print("pronto")


