# Primitivas das peças de arquitetura (arquitetura_modulos.py e arquitetura_marcos.py): tudo é face plana, em metros, com
# cor e oclusão por vértice e UV em metros pela direção da face.
import math
import numpy as np

G, F, T, K = (1, 0, 0), (0, 1, 0), (0, 0, 1), (0, 0, 0)     # vidro, esquadria, acabamento, escuro


class Peca:
    def __init__(self):
        self.v, self.f, self.c, self.uv = [], [], [], []
        self.org = (0.0, 0.0, 0.0, 0.0)     # x, y, z e giro (rad) da parede em que se está desenhando

    def em(self, x=0.0, y=0.0, z=0.0, graus=0.0):
        self.org = (x, y, z, math.radians(graus))
        return self

    def face(self, pts, cor, ao=1.0):
        b = len(self.v)
        x, y, z, g = self.org
        c, s = math.cos(g), math.sin(g)
        self.v += [(x + p[0] * c - p[1] * s, y + p[0] * s + p[1] * c, z + p[2]) for p in pts]
        self.f.append(tuple(range(b, b + len(pts))))
        n = np.cross(np.subtract(pts[1], pts[0]), np.subtract(pts[2], pts[0]))
        eixo = int(np.argmax(np.abs(n)))
        for p in pts:
            self.uv.append((p[0], p[2]) if eixo == 1 else ((p[1], p[2]) if eixo == 0 else (p[0], p[1])))
            self.c.append((*cor, ao(p) if callable(ao) else ao))

    # Caixa: x0..x1, z0..z1, da profundidade d0 à d1 (para fora). Sem a face de trás, que ninguém vê.
    def cx(self, cor, x0, x1, z0, z1, d0, d1, ao=1.0, tras=False, sem=""):
        a, b = -d0, -d1
        if "f" not in sem: self.face([(x0, b, z0), (x1, b, z0), (x1, b, z1), (x0, b, z1)], cor, ao)
        if "e" not in sem: self.face([(x0, a, z0), (x0, b, z0), (x0, b, z1), (x0, a, z1)], cor, ao * .9)
        if "d" not in sem: self.face([(x1, b, z0), (x1, a, z0), (x1, a, z1), (x1, b, z1)], cor, ao * .9)
        if "c" not in sem: self.face([(x0, b, z1), (x1, b, z1), (x1, a, z1), (x0, a, z1)], cor, ao)
        if "b" not in sem: self.face([(x0, a, z0), (x1, a, z0), (x1, b, z0), (x0, b, z0)], cor, ao * .6)
        if tras: self.face([(x1, a, z0), (x0, a, z0), (x0, a, z1), (x1, a, z1)], cor, ao * .8)

    def pl(self, cor, x0, x1, z0, z1, d, ao=1.0):
        self.face([(x0, -d, z0), (x1, -d, z0), (x1, -d, z1), (x0, -d, z1)], cor, ao)

    # Vidro: escurece em cima, onde a verga faz sombra.
    def vidro(self, x0, x1, z0, z1, d=.012):
        self.pl(G, x0, x1, z0, z1, d, lambda p: .72 if p[2] > (z0 + z1) * .5 else 1.0)

    # Esquadria: contorno e divisões (nx colunas, nz linhas).
    def quadro(self, x0, x1, z0, z1, e=.05, d=.05, nx=1, nz=1, cor=F, fino=.03):
        self.cx(cor, x0, x1, z0, z0 + e, 0, d, sem="b")
        self.cx(cor, x0, x1, z1 - e, z1, 0, d, sem="c")
        self.cx(cor, x0, x0 + e, z0 + e, z1 - e, 0, d, sem="cb")
        self.cx(cor, x1 - e, x1, z0 + e, z1 - e, 0, d, sem="cb")
        for i in range(1, nx):
            x = x0 + (x1 - x0) * i / nx
            self.cx(cor, x - fino * .5, x + fino * .5, z0 + e, z1 - e, 0, d * .8, sem="cb")
        for k in range(1, nz):
            z = z0 + (z1 - z0) * k / nz
            self.cx(cor, x0 + e, x1 - e, z - fino * .5, z + fino * .5, 0, d * .8, sem="ed")

    def janela(self, x0, x1, z0, z1, nx=2, nz=1, e=.05, d=.05):
        self.vidro(x0, x1, z0, z1)
        self.quadro(x0, x1, z0, z1, e, d, nx, nz)

    def peitoril(self, x0, x1, z, d=.13, e=.05):
        self.cx(T, x0 - .07, x1 + .07, z - e, z, 0, d)

    def moldura(self, x0, x1, z0, z1, e=.12, d=.07, baixo=True, cor=T):
        self.cx(cor, x0 - e, x0, z0, z1, 0, d, sem="cb")
        self.cx(cor, x1, x1 + e, z0, z1, 0, d, sem="cb")
        self.cx(cor, x0 - e, x1 + e, z1, z1 + e, 0, d)
        if baixo: self.cx(cor, x0 - e, x1 + e, z0 - e * .7, z0, 0, d * 1.4)

    # Veneziana: folha com réguas.
    def folha(self, x0, x1, z0, z1, d=.05, n=7, cor=F):
        self.pl(cor, x0, x1, z0, z1, d, .55)
        self.quadro(x0, x1, z0, z1, .05, d + .025, 1, 1, cor)
        h = (z1 - z0 - .1) / n
        for k in range(n):
            z = z0 + .05 + h * k
            self.face([(x0 + .05, -(d + .025), z), (x1 - .05, -(d + .025), z), (x1 - .05, -(d + .004), z + h * .9), (x0 + .05, -(d + .004), z + h * .9)], cor, .95)

    def grade(self, x0, x1, z0, z1, d, n, e=.02, cor=F, trav=2):
        for i in range(n):
            x = x0 + (x1 - x0) * (i + .5) / n
            self.cx(cor, x - e * .5, x + e * .5, z0, z1, d - e, d, sem="cb")
        for k in range(trav):
            z = z0 + (z1 - z0) * (k / max(trav - 1, 1))
            self.cx(cor, x0, x1, z - e, z + e, d - e, d + .008)

    def cil(self, cor, cx, cy, r, z0, z1, n=8, r1=None, tampa=True, ao=1.0):   # cy = -distância para fora
        r1 = r if r1 is None else r1
        P = [(math.cos(2 * math.pi * i / n + math.pi / n), math.sin(2 * math.pi * i / n + math.pi / n)) for i in range(n)]
        for i in range(n):
            a, b = P[i], P[(i + 1) % n]
            self.face([(cx + a[0] * r, cy + a[1] * r, z0), (cx + b[0] * r, cy + b[1] * r, z0), (cx + b[0] * r1, cy + b[1] * r1, z1), (cx + a[0] * r1, cy + a[1] * r1, z1)], cor, ao)
        if tampa: self.face([(cx + p[0] * r1, cy + p[1] * r1, z1) for p in P], cor, ao)

    def almofada(self, x0, x1, z0, z1, d, cor=F):
        self.cx(cor, x0, x1, z0, z1, d, d + .02, .92)
