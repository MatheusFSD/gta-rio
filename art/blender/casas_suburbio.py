# Casas do subúrbio carioca (anos 70) para o GTA Rio.
#
#   blender -b --factory-startup --python art/blender/casas_suburbio.py -- <raiz do projeto> [--sem-render]
#
# Gera, a partir de código (nada feito à mão, tudo reproduzível):
#   assets/houses/casa_01..08.glb   cada casa com dois objetos: "<nome>_casa" (o corpo, que o jogo
#                                    deixa transparente quando fica entre a câmera e o herói) e
#                                    "<nome>_lote" (piso, muros, portão, plantas)
#   assets/houses/casas.json         pegada da casa, portão e alturas, no espaço do Godot
#   art/blender/casas_suburbio.blend as 8 casas numa rua, para editar
#   art/blender/texturas/*.png       as texturas em pixel (64 x 64, filtro "Closest", como os carros PSX)
#   art/blender/previews/*.png       renders de conferência
#
# Convenções: metros; lote de 10 x 10 m centrado na origem; a frente (rua) fica em -Y no Blender, que
# vira +Z no Godot (o glTF troca Y e Z). O muro da frente ocupa y de -5 a -4,85.
import os, sys
sys.path.insert(0, os.path.join(os.path.abspath(next((a for a in sys.argv[sys.argv.index("--") + 1:] if not a.startswith("--")), os.getcwd())), "art", "blender"))
from kit import *  # noqa: F401,F403

OUT = os.path.join(ROOT, "assets", "houses")

# ------------------------------------------------------------------------------------------------ casas
def casa_01():
    """'Bolos e doces': quatro águas, janelão de veneziana, entrada lateral com pilar e muro de pedra
    com o topo em concha (a primeira referência)."""
    s = House("casa_01")
    wall, trim, plinth = M.reboco("e9c49b"), M.reboco("f1ede2"), M.reboco("b8a487")
    roof, shut, wood = M.telha("b4532f"), M.veneziana("7d91a6"), M.madeira("7a4a2c")
    s.body(-4.2, -2.4, 1.5, 4.2, WH, wall, plinth, trim)
    s.body(1.5, -1.2, 3.8, 4.2, WH, wall, plinth, trim)
    s.box(1.5, -2.4, 0, 3.8, -1.2, PL, M.cimento("8f8c84"))
    s.box(3.48, -2.4, PL, 3.8, -2.08, WH - .2, trim)                     # pilar da varanda
    for x0, x1 in ((-4.28, -3.95), (1.2, 1.53)):                         # cunhais
        s.box(x0, -2.47, PL, x1, -2.36, WH - .2, trim)
    s.steps(2.15, 3.15, -2.4, PL, 3, .28, M.cimento("8f8c84"))
    s.window(face_front(-2.4), -1.35, 1.15, 1.7, 1.65, shut, trim)
    s.window(face_left(-4.2), 1.0, 1.2, 1.1, 1.5, shut, trim)
    s.window(face_right(3.8), 2.2, 1.2, 1.0, 1.4, shut, trim)
    s.door(face_front(-1.2), 2.65, PL, .95, 2.25, wood, trim)
    # Placa "BOLOS DOCES".
    s.lbox(face_front(-2.4), .15, 1.1, 1.75, 2.25, 0, .05, M.flat("6b3b22"))
    s.lbox(face_front(-2.4), .22, 1.03, 1.82, 2.18, 0, .06, M.flat("efe3c2"))
    for k in range(3):
        s.lbox(face_front(-2.4), .3, .95, 1.88 + k * .1, 1.92 + k * .1, 0, .065, M.flat("8b2a2a"))
    s.plate(face_front(-1.2), 3.3, 2.3)
    top = s.hip_over(-4.2, -2.4, 3.8, 4.2, WH, roof)
    s.antenna(-1.6, .9, top - .1)
    s.use("lote")
    s.floor(M.cimento())
    s.box(-4.7, -4.7, .04, .3, -3.1, .07, M.grama())
    s.muro(2.65, "concha", M.pedra(), M.pedra(), grade=M.ferro(), hb=1.1, hg=1.75, side=M.reboco("d6cdbb"))
    s.bush(-4.0, -3.9, .6, M.folha("4f7f3a"))
    s.bush(-1.0, -4.1, .45, M.folha("5b8c3e"))
    s.vaso(.9, -2.9, .04, M.folha("3f7a3a"))
    s.tree(-3.6, 3.6, 2.2, 1.3, M.folha("3e6e33"))
    return s.finish((-4.2, -2.4, 3.8, 4.2), top)


def casa_02():
    """Casa branca de arco pleno na varanda, janela com grade e pilares do muro com telhadinho."""
    s = House("casa_02")
    wall, trim, plinth = M.reboco("ece8dc"), M.reboco("f6f4ee"), M.reboco("8f8b84")
    roof, wood, grade = M.telha("b0502e"), M.madeira("6b3f2a"), M.ferro()
    s.body(-3.9, -2.2, .9, 4.2, WH, wall, plinth, trim)
    s.body(.9, -.6, 3.9, 4.2, WH, wall, plinth, trim)
    s.box(.9, -2.2, 0, 3.9, -.6, PL, M.caquinho())
    s.arch_wall(.9, 3.9, -2.2, -2.0, PL, WH, [(2.4, 1.9, 1.35)], wall, plinth)
    s.box(.85, -2.25, WH - .22, 3.95, -1.95, WH, trim)
    s.steps(1.6, 3.2, -2.2, PL, 3, .26, M.caquinho())
    s.window(face_front(-2.2), -1.5, 1.3, 1.25, 1.5, M.vidro(), trim, style="vidro", grade=grade)
    s.window(face_left(-3.9), 1.2, 1.3, 1.1, 1.4, M.veneziana("6b3f2a"), trim)
    s.door(face_front(-.6), 2.4, PL, .9, 2.2, wood, trim)
    s.plate(face_front(-2.2), 3.55, 2.0)
    top = s.hip_over(-3.9, -2.2, 3.9, 4.2, WH, roof)
    s.use("lote")
    s.floor(M.cimento("b3afa5"))
    s.box(1.5, -4.85, .04, 3.3, -2.2, .06, M.caquinho())
    s.muro(2.4, "liso", M.reboco("dcd8cc"), M.reboco("b9b4a8"), grade=grade, hb=1.0, hg=1.7,
           pillar_cap="telha", roof=roof)
    s.tree(-4.0, -3.9, 1.7, 1.1, M.folha("d1508f"))   # primavera florida
    s.bush(-2.0, -4.2, .45, M.folha("4f7f3a"))
    return s.finish((-3.9, -2.2, 3.9, 4.2), top)


def casa_03():
    """Chalé de oitão para a rua, varanda de dois arcos, esquadrias vermelhas e muro ocre."""
    s = House("casa_03")
    wall, trim, plinth = M.reboco("f3efe5"), M.reboco("faf8f2"), M.reboco("c7c0b2")
    roof, red, redwood = M.telha("a6452a"), M.veneziana("8f2a22"), M.madeira("8f2a22")
    sl = .75
    s.body(-4.0, -1.0, 1.6, 4.2, WH, wall, plinth, trim)
    s.box(-4.0, -2.6, 0, 1.6, -1.0, PL, M.cimento("9c978c"))
    s.arch_wall(-4.0, 1.6, -2.6, -2.4, PL, WH, [(-2.6, 1.5, 1.25), (.2, 1.5, 1.25)], wall, plinth)
    s.box(-4.05, -2.65, WH - .22, 1.65, -2.35, WH, trim)
    for y0, y1 in ((-2.6, -2.4), (4.0, 4.2)):
        s.gable_wall("y", -1.2, 2.8, sl, WH, y0, y1, wall)
    top = s.gable("y", -1.2, 2.8, .45, sl, -3.2, 4.6, WH, roof)
    for cx in (-1.65, -.75):   # respiros em losango no oitão
        s.prism([(cx, WH + 1.0), (cx + .16, WH + 1.16), (cx, WH + 1.32), (cx - .16, WH + 1.16)], "y", -2.66, -2.59,
                M.flat("3a2a22"))
    s.window(face_front(-1.0), -2.6, 1.15, 1.0, 1.4, red, trim)
    s.door(face_front(-1.0), .2, PL, .9, 2.2, redwood, trim)
    s.steps(-.4, .8, -2.6, PL, 3, .25, M.cimento("9c978c"))
    # Puxado lateral de meia-água.
    s.prism([(1.6, 0), (3.9, 0), (3.9, 2.59), (1.6, 3.05)], "y", -.4, 4.2, wall)
    s.box(1.6, -.43, 0, 3.93, 4.23, PL, plinth)
    s.shed("y", 1.6, 3.05, 4.35, 2.5, -.8, 4.6, roof)
    s.window(face_front(-.4), 2.75, 1.0, .9, 1.2, red, trim)
    s.plate(face_front(-2.6), 1.25, 2.0)
    s.use("lote")
    s.floor(M.cimento())
    ochre, ochre_cap = M.reboco("d89a55"), M.reboco("9a6a3a")
    s.muro(.2, "liso", ochre, ochre_cap, hb=1.25, pillar_cap="flat", gate_m=M.chapa("8f2a22"))
    s.vaso(-3.0, -4.5, .04, M.folha("3f7a3a"))
    s.bush(3.6, -3.8, .55, M.folha("4f7f3a"))
    s.bush(-4.1, 2.5, .7, M.folha("446f35"))
    return s.finish((-4.0, -2.6, 3.9, 4.2), top)


def casa_04():
    """Casa verde de oitão com alpendre de frontão e colunas finas, muro com grade vermelha."""
    s = House("casa_04")
    wall, trim, plinth = M.reboco("a7c798"), M.reboco("f2f1ea"), M.reboco("6f8c63")
    roof, shut, wood = M.telha("b5582f"), M.veneziana("f2f1ea"), M.madeira("5a3b26")
    sl = .55
    s.body(-3.7, -1.8, 3.7, 4.2, WH, wall, plinth, trim)
    for y0, y1 in ((-1.8, -1.6), (4.0, 4.2)):
        s.gable_wall("y", 0, 3.7, sl, WH, y0, y1, wall)
    top = s.gable("y", 0, 3.7, .5, sl, -2.35, 4.65, WH, roof)
    # Alpendre.
    s.box(-1.3, -3.2, 0, 1.3, -1.8, PL, M.cimento("9b978d"))
    for x in (-1.15, 1.15):
        s.box(x - .1, -3.15, PL, x + .1, -2.95, 2.75, trim)
    s.box(-1.35, -3.25, 2.55, 1.35, -1.8, 2.75, trim)
    s.gable_wall("y", 0, 1.3, .7, 2.75, -3.25, -3.1, trim)
    s.gable("y", 0, 1.3, .3, .7, -3.5, -1.75, 2.75, roof, t=.1)
    s.steps(-.8, .8, -3.2, PL, 3, .25, M.cimento("9b978d"))
    s.door(face_front(-1.8), 0, PL, .9, 2.2, wood, trim)
    for x in (-2.5, 2.5):
        s.window(face_front(-1.8), x, 1.25, 1.1, 1.4, shut, trim, grade=trim)
        s.window(face_left(-3.7) if x < 0 else face_right(3.7), 1.5, 1.25, 1.0, 1.3, shut, trim)
    s.window(face_front(-1.8), 0, WH + .45, .6, .45, shut, trim, style=None)   # veneziana do sótão
    s.plate(face_front(-1.8), -1.6, 2.1)
    s.use("lote")
    s.floor(M.grama())
    s.box(-.6, -4.85, .04, .6, -3.2, .07, M.cimento("b3afa5"))
    s.muro(0, "liso", M.reboco("8fa886"), trim, grade=M.ferro("b3313a"), hb=.8, hg=1.6)
    s.bush(-3.4, -3.6, .65, M.folha("4f7f3a"))
    s.bush(3.4, -3.7, .55, M.folha("5b8c3e"))
    s.tree(3.6, 3.4, 2.4, 1.4, M.folha("3e6e33"))
    return s.finish((-3.7, -3.2, 3.7, 4.2), top)


def casa_05():
    """Bangalô rosa de varanda corrida: colunas, mureta, barra de azulejo e muro de cobogó."""
    s = House("casa_05")
    wall, trim, plinth = M.reboco("e8b3aa"), M.reboco("f7f2e8"), M.reboco("a06f66")
    roof, shut, wood = M.telha("b9572f"), M.veneziana("3d6d8c"), M.madeira("6a4129")
    s.body(-4.0, -1.0, 4.0, 4.2, WH, wall, plinth, trim)
    s.box(-4.0, -2.8, 0, 4.0, -1.0, PL, M.caquinho())
    s.box(-4.03, -2.83, 0, 4.03, -1.0, PL - .08, plinth)
    s.lbox(face_front(-1.0), -4.0, 4.0, PL, PL + 1.1, 0, .015, M.azulejo())
    for x in (-3.86, -1.3, 1.3, 3.86):
        s.box(x - .14, -2.8, PL, x + .14, -2.52, WH - .3, trim)
    s.box(-4.0, -2.85, WH - .32, 4.0, -2.5, WH, trim)
    for x0, x1 in ((-3.72, -1.44), (1.44, 3.72)):
        s.box(x0, -2.76, PL, x1, -2.56, PL + .8, wall)
        s.box(x0, -2.8, PL + .8, x1, -2.52, PL + .87, trim)
    s.steps(-1.0, 1.0, -2.8, PL, 3, .28, M.caquinho())
    s.door(face_front(-1.0), 0, PL, 1.0, 2.25, wood, trim)
    for x in (-2.55, 2.55):
        s.window(face_front(-1.0), x, 1.25, 1.2, 1.45, shut, trim)
    s.window(face_left(-4.0), 2.0, 1.2, 1.1, 1.4, shut, trim)
    s.window(face_right(4.0), 2.0, 1.2, 1.1, 1.4, shut, trim)
    s.plate(face_front(-2.8), 3.2, 1.0)
    top = s.hip_over(-4.0, -2.8, 4.0, 4.2, WH, roof)
    s.antenna(1.2, .9, top - .1)
    leaf = M.folha("3f7a3a")
    for x in (-2.6, 2.6):
        s.vaso(x, -2.66, PL + .87, leaf)
    s.use("lote")
    s.floor(M.cimento())
    for x0, x1 in ((-4.7, -1.1), (1.1, 4.7)):
        s.box(x0, -4.7, .04, x1, -3.3, .07, M.grama())
    s.muro(0, "cobogo", M.reboco("efe9df"), trim, hb=1.0, pillar_cap="flat")
    s.bush(-3.9, -4.0, .5, M.folha("c2457a"))
    s.bush(3.9, -4.0, .5, M.folha("4f7f3a"))
    return s.finish((-4.0, -2.8, 4.0, 4.2), top)


def casa_06():
    """Sobrado azul: garagem com portão basculante, sacada de ferro e muro alto com portão de chapa."""
    s = House("casa_06")
    wall, trim, plinth = M.reboco("9fc4d8"), M.reboco("f4f2ec"), M.reboco("6d8796")
    roof, shut, wood, grade = M.telha("a94b2b"), M.veneziana("f4f2ec"), M.madeira("5d3a24"), M.ferro()
    H2 = 6.3
    s.body(-3.8, -1.4, 3.6, 4.2, H2, wall, plinth, trim, pl=.25)
    s.box(-3.85, -1.45, 3.0, 3.65, 4.25, 3.12, trim)                       # faixa entre pavimentos
    f = face_front(-1.4)
    s.lbox(f, -3.4, -.8, 0, 2.45, 0, .03, trim)
    s.lbox(f, -3.3, -.9, 0, 2.35, 0, .05, M.chapa("7b858a"))
    s.door(f, 1.9, .25, .9, 2.2, wood, trim)
    s.window(f, .5, 1.4, .7, .9, M.vidro(), trim, style="vidro", grade=grade)
    # Sacada.
    s.box(-1.6, -2.5, 3.0, 2.5, -1.4, 3.15, trim)
    for x in (-1.4, 2.3):
        s.box(x - .07, -2.3, 2.6, x + .07, -1.4, 3.0, trim)
    s.grade(face_front(-2.5), -1.55, 2.45, 3.15, 4.1, grade, d=-.05, mid=True)
    s.grade(face_left(-1.6), -2.5, -1.45, 3.15, 4.1, grade, d=-.05)
    s.grade(face_right(2.5), -2.5, -1.45, 3.15, 4.1, grade, d=-.05)
    s.window(f, .45, 3.15, 1.6, 2.2, shut, trim)
    s.window(f, -2.75, 4.2, 1.0, 1.2, shut, trim)
    s.window(face_right(3.6), 1.4, 4.2, 1.0, 1.2, shut, trim)
    s.window(face_left(-3.8), 1.4, 1.3, 1.0, 1.2, shut, trim)
    s.plate(f, 2.7, 2.1)
    top = s.hip_over(-3.8, -1.4, 3.6, 4.2, H2, roof)
    s.antenna(-1.2, 1.4, top - .1)
    s.use("lote")
    s.floor(M.cimento("a19e95"))
    s.muro(1.9, "liso", M.reboco("dad6cc"), M.reboco("b5b1a6"), grade=grade, hb=1.2, hg=1.95, chapa=(-3.45, -.75))
    s.vaso(3.6, -4.5, .04, M.folha("3f7a3a"))
    s.vaso(4.2, -4.5, .04, M.folha("4f8a3a"))
    return s.finish((-3.8, -1.4, 3.6, 4.2), top)


def casa_07():
    """Casa de laje com platibanda, puxadinho de tijolo aparente coberto de amianto, caixa d'água,
    varal e escada externa para a laje."""
    s = House("casa_07")
    wall, trim, plinth = M.reboco("f0d07a"), M.reboco("c9a04f"), M.reboco("8d7a5a")
    shut, wood, laje = M.veneziana("6a4a2c"), M.madeira("6a4a2c"), M.cimento("a6a297")
    s.body(-4.0, -2.0, 3.0, 4.2, 3.0, wall, plinth, trim, pl=.15)
    s.box(-4.05, -2.05, 3.0, 3.05, 4.25, 3.12, laje)
    for b in ((-4.05, -2.05, 3.05, -1.93), (-4.05, 4.13, 3.05, 4.25), (-4.05, -1.93, -3.93, 4.13),
              (2.93, -1.93, 3.05, 1.0), (2.93, 2.0, 3.05, 4.13)):
        s.box(b[0], b[1], 3.12, b[2], b[3], 3.6, wall)
    s.box(-4.08, -2.08, 3.6, 3.08, -1.9, 3.66, trim)
    # Puxadinho.
    s.prism([(.6, 3.12), (4.05, 3.12), (4.05, 5.2), (.6, 5.52)], "x", -.6, 2.8, M.tijolo())
    dark = M.flat("1c1a18")
    s.lbox(face_front(.6), .1, 1.1, 4.0, 4.85, 0, .02, dark)
    s.lbox(face_front(.6), 1.6, 2.4, 3.12, 5.0, 0, .02, dark)
    s.shed("x", .25, 5.55, 4.4, 5.15, -.85, 3.05, M.amianto(), t=.05)
    caixa = M.cimento("9a9c97")
    s.cyl(-2.5, 2.6, 3.12, .6, .85, caixa)
    s.cyl(-2.5, 2.6, 3.97, .66, .08, caixa)
    # Varal na laje.
    metal = M.ferro("6b6b6b")
    for x in (-3.65, -1.0):
        s.box(x - .03, -1.6, 3.12, x + .03, -1.54, 4.6, metal)
    s.box(-3.65, -1.585, 4.48, -1.0, -1.555, 4.5, metal)
    for k, c in enumerate(("c0392b", "f1f1e6", "2e6da4", "e8c547", "f1f1e6")):
        x = -3.4 + k * .5
        s.box(x, -1.58, 3.95 - (k % 2) * .15, x + .4, -1.56, 4.48, M.flat(c))
    # Escada para a laje.
    rise, n, d = 3.12 / 12, 12, .233
    for i in range(n):
        s.box(3.1, -1.2 + i * d, 0, 3.85, -1.2 + (i + 1) * d, (i + 1) * rise, laje)
    s.box(3.05, 1.6, 0, 3.85, 2.0, 3.12, laje)
    for i in range(0, n + 1, 3):
        y = -1.2 + i * d
        s.box(3.8, y, i * rise, 3.84, y + .04, i * rise + .95, metal)
    f = face_front(-2.0)
    s.door(f, 1.6, .15, .85, 2.15, wood, trim)
    s.window(f, -1.9, 1.0, 1.4, 1.2, shut, trim, grade=M.ferro())
    s.box(.9, -2.65, 2.4, 2.3, -2.0, 2.46, M.amianto())   # marquise de amianto sobre a porta
    s.plate(f, 2.4, 2.0)
    s.antenna(1.0, 2.4, 5.45)
    s.use("lote")
    s.floor(M.cimento("9e9b92"))
    s.muro(1.6, "liso", M.cimento("b8b4aa"), M.cimento("8f8b82"), hb=1.5, gate_m=M.chapa("4f6f8a"))
    leaf = M.folha("3f6e2f")
    for x in (-3.8, -3.3, -2.8):
        s.vaso(x, -2.5, .04, leaf)
    return s.finish((-4.0, -2.0, 3.85, 4.2), 5.6)


def casa_08():
    """Art déco de subúrbio: platibanda escalonada, frisos, óculo, marquise e coluna redonda."""
    s = House("casa_08")
    wall, trim, friso, plinth = M.reboco("a6d4c3"), M.reboco("f3efe4"), M.reboco("6fa592"), M.reboco("5f7f73")
    roof, wood = M.telha("b0532f"), M.madeira("4a3a2a")
    H8 = 3.3
    s.body(-3.9, -2.2, 1.7, 4.2, H8, wall, plinth, trim)
    s.body(1.7, -.8, 3.4, 4.2, H8, wall, plinth, trim)
    xc = -1.1
    poly = [(-3.95, 3.2), (1.75, 3.2), (1.75, 3.85), (xc + 1.6, 3.85), (xc + 1.6, 4.15), (xc + .6, 4.15), (xc + .6, 4.5),
            (xc - .6, 4.5), (xc - .6, 4.15), (xc - 1.6, 4.15), (xc - 1.6, 3.85), (-3.95, 3.85)]
    s.prism(poly, "y", -2.28, -2.08, wall)
    s.box(1.7, -.88, 3.2, 3.45, -.72, 3.85, wall)
    for b in ((-3.95, -2.08, -3.83, 4.25), (3.33, -.72, 3.45, 4.25), (-3.95, 4.13, 3.45, 4.25), (1.63, -2.08, 1.75, -.72)):
        s.box(b[0], b[1], 3.2, b[2], b[3], 3.85, wall)
    s.hip(-3.8, -2.0, 1.6, 4.1, 3.35, .25, roof, cap=False)       # escondidos atrás da platibanda
    s.hip(1.8, -.65, 3.3, 4.1, 3.35, .25, roof, cap=False)
    f = face_front(-2.28)
    for u in (xc - .32, xc - .05, xc + .22):
        s.lbox(f, u, u + .1, 3.3, 4.4, 0, .04, friso)
    ff = face_front(-2.2)
    for z in (2.72, 2.87, 3.02):
        s.lbox(ff, -3.9, 1.7, z, z + .06, 0, .04, friso)
    s.window(ff, -2.45, 1.2, 1.7, 1.25, M.vidro(), trim, style="vidro", grade=M.ferro())
    s.prism(circle(.45, 1.95, .48, 16), "y", -2.25, -2.2, trim)        # óculo
    s.prism(circle(.45, 1.95, .35, 16), "y", -2.27, -2.2, M.vidro())
    s.box(1.7, -2.2, 0, 3.4, -.8, PL, M.cimento("8a8a84"))
    s.box(1.55, -2.55, 2.75, 3.6, -.75, 2.88, trim)                     # marquise
    s.cyl(3.2, -2.05, PL, .12, 2.75 - PL, trim, n=8)
    s.door(face_front(-.8), 2.55, PL, .9, 2.2, wood, trim)
    s.steps(2.0, 3.1, -2.2, PL, 3, .25, M.cimento("8a8a84"))
    s.window(face_left(-3.9), 1.4, 1.2, 1.2, 1.3, M.veneziana("4e6a5e"), trim)
    s.plate(face_front(-.8), 3.15, 1.9)
    s.use("lote")
    s.floor(M.cimento())
    s.box(-4.7, -4.7, .04, 1.3, -3.2, .07, M.grama())
    s.muro(2.55, "liso", trim, friso, grade=M.ferro("2f3a36"), hb=1.0, hg=1.6, pillar=wall, pillar_cap="deco")
    s.bush(-3.9, -3.9, .55, M.folha("4f7f3a"))
    s.vaso(-.6, -4.5, .04, M.folha("3f7a3a"))
    s.tree(-3.8, 3.5, 2.3, 1.2, M.folha("446f35"))
    return s.finish((-3.9, -2.2, 3.4, 4.2), 4.5)


HOUSES = [casa_01, casa_02, casa_03, casa_04, casa_05, casa_06, casa_07, casa_08]

export_all(HOUSES, OUT, "casas.json", "casas_suburbio.blend", spacing=10.0, overview="rua.png")
