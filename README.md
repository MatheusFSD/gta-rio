# GTA Rio — protótipo

Um Rio de Janeiro resumido (880 × 610 m, com a baía a leste) com as mecânicas do **Hard Boyled** trazidas para cá, dividido em distritos que se
reconhecem pela rua: favela de barro, subúrbio de rua estreita, Centro de avenidas largas, Zona Sul estreita e arborizada.
Atravessando tudo, a Avenida Brasil e a linha do trem. Casas e barracos são modelados no Blender; o resto é caixa simples.
Abra `project.godot` no Godot 4.7 e aperte **F5**, ou use `Jogar.cmd`.

## Controles
WASD andar · E entrar/sair do carro · Shift correr (fôlego) · botão direito mirar · direito + esquerdo atirar · R recarregar ·
1–4 pistola/submetralhadora/escopeta/fuzil · F katana · roda do mouse zoom · G invencível ·
Backspace reiniciar · Esc pausa · Enter renascer.

## A cidade (`city_layout.gd`)
De norte (a baía) a sul (o mar), em faixas. Cada distrito tem rua, calçada, chão e prédio próprios:

| faixa | o que tem |
|---|---|
| baía | fora do mapa, com a serra do outro lado |
| favela, subúrbio pobre, porto | a favela (`city_favela.gd`) colada na Av. Brasil; a leste, casebres em fileira em ruas de 7 m e a boca; depois galpões do porto |
| Avenida Brasil | 3 + 3 faixas, mureta New Jersey no meio (abre em 4 cruzamentos), postes altos, 2 passarelas |
| subúrbio, transição, Centro | quadras de casas com muro (ruas de 8 m, calçada de 2 m), sobrados coloridos, prédios altos (ruas de 12 m, faixa de pedestre) |
| linha do trem | 4 vias na brita com mato, rede aérea, muros dos dois lados, ruas paralelas, estação com plataformas e trem parado, 3 passarelas, 2 viadutos |
| subúrbio, transição, Centro | o mesmo, e a **Presidente Vargas**: 33 m, três faixas para cada lado e canteiro central com árvores |
| maciço | morros sólidos; uma passagem a céu aberto e um túnel, na continuação das ruas dos viadutos |
| Zona Sul | ruas de 9 m com árvore a cada 7 m; casas com jardim junto do morro, prédios com recuo, torres na orla |
| orla | Av. Atlântica com canteiro, calçadão de ondas, areia com quiosques e salva-vidas |

**O lado leste** (`city_leste.gd`), na beira da baía, de cima para baixo:

| lugar | o que tem |
|---|---|
| porto | o Centro termina em armazéns; avenida beira-mar, cais com mureta, guindastes amarelos, um navio de contêineres atracado |
| ponte Rio–Niterói | sai do meio da Av. Brasil (rampa de 80 m, as faixas de fora seguem no chão), passa por cima da avenida e do cais a 10 m e segue sobre a baía; no limite do mapa um muro listrado atravessa o tabuleiro, e a ponte continua no cenário |
| Central do Brasil | a linha do trem termina aqui: plataformas cobertas, para-choques, dois trens parados, a gare, o prédio e a torre do relógio de frente para a Presidente Vargas; entrada pela rua de baixo |
| terminal de ônibus | ao lado da Central: três baias cobertas e ônibus parados |
| Praça XV | praça com o Paço e chafariz; do outro lado da avenida, a estação das barcas no píer e duas barcas para Niterói |
| Botafogo | a ligação com a Zona Sul: ruas curvas que continuam as ruas do Centro (norte-sul) e da Zona Sul (leste-oeste), o Aterro de duas pistas acompanhando a enseada com um parque de árvores, prédios com recuo entre as curvas; o Pão de Açúcar e a Urca no mar, e Niterói do outro lado da baía |

O Centro é malha certinha; Botafogo não tem quadra: as ruas (`RUAS` e `ATERRO` em `city_leste.gd`) são curvas suaves,
desenhadas como fitas numa malha só (`_ribbons` em `city_world.gd`), e os prédios ocupam o que sobra entre elas. A água é um
sólido baixo (ninguém anda, carro para na mureta).

Os **viadutos** passam por cima das duas ruas paralelas e da linha a 6 m, com rampas de 36 m: os carros sobem de verdade (colisão
inclinada em `physics`), e para a simulação a rampa é um sólido baixo onde ninguém anda. As **passarelas** têm escada na calçada;
os muros e a mureta abrem embaixo delas, e quem sobe a escada é desenhado lá em cima (`decks` e `CityWorld.lift`; quem só passa
por baixo continua no chão). Um pedestre atravessa cada passarela, ida e volta.

Para mudar a cidade, mexa nas constantes do começo de `city_layout.gd`: as faixas (`AVB`, `TREM`, `PV`, `MORRO`, `NOBRE`...), as
ruas de cada faixa (`NS`, `EW_C`, `EW_F`, `NORTE_NS`, `NOBRE_NS`... como [centro, largura]), viadutos, passarelas, estação, túnel.
As quadras saem sozinhas do que sobra entre as ruas (`spans`), e `kind_mid` decide o distrito.

## O que veio do Hard Boyled (`scripts/core`)
- `simulation.gd`: regras de movimento, fôlego, mira, armas, katana, balas, IA (patrulha, visão, reação, perseguição com A*), civis, gore.
- `actor_visual.gd`, `body_parts.gd`, `detective_animation.gd`, `detective_coat.gd`: personagens, animações, desmembramento, sobretudo.
- `combat_effects.gd`, `sound_board.gd`: sangue, rastros, tremor de câmera, sons.
- `assets/`: personagens, animações, armas, sons e fontes.

Mudanças nesses arquivos: em `actor_visual.gd`, o sobretudo virou opcional (`wear_coat`) e foi adicionado o campo `anim` (clipe direto, usado pelos pedestres); em `simulation.gd`, `SURFACES` ganhou `barraco` e `poste` (madeira), `solid_box()` devolve a caixa alinhada de um sólido com `yaw` e `surface_at` deixa os girados para `CitySim`; em `combat_effects.gd`, os cacos e manchas usam `solid_box()`.

## O que é novo (`scripts/city`)
- `city_layout.gd`: a cidade como dados, distrito por distrito (ver **A cidade**): sólidos, casas, carros, pedestres, gangue e o que só se desenha (chão, faixas, estruturas, decks das passarelas). `spot(nome)` dá os lugares conhecidos usados pelos testes.
- `city_leste.gd`: o lado leste (Central do Brasil, terminal de ônibus, porto, Praça XV e barcas, ponte, Botafogo), ver **A cidade**.
- `city_favela.gd`: a favela da faixa norte como dados (ruas tortas, canal, valão, becos, casas, muros, postes, carros e moradores), ver **Favela**.
- `city_sim.gd`: estende a simulação com grade de navegação do tamanho do mapa, 6 pontos de vida com regeneração, pedestres andando pelas calçadas e pânico só em volta do tiro.
- `city_world.gd`: desenha o layout. Chão, faixas, árvores, postes, morros e estruturas vão em lote (MultiMesh por pedaço de 64 m, cor por instância); prédios (o shader `shaders/building.gdshader` desenha as janelas), casas (GLB) e o teto do túnel são nós próprios, com transparência dos prédios e casas que ficam entre a câmera e o protagonista.
- `city.gd`: câmera de cima, controles, HUD, minimapa, morte e renascimento.

O protagonista é `HERO_MODEL` em `city.gd` (atual: `tenant`). Use `"hero"` para jogar com o detetive de sobretudo.

## Casas do subúrbio
Oito casas do subúrbio carioca, modeladas por código em `art/blender/casas_suburbio.py`, com texturas em pixel 64 × 64 no
estilo dos carros PSX: telha colonial, reboco, caquinho, pedra, cobogó, azulejo, tijolo e amianto.

| | |
|---|---|
| `casa_01` | “Bolos e doces”: quatro águas, janelão de veneziana, muro de pedra com topo em concha |
| `casa_02` | branca, varanda de arco pleno, janela com grade, pilares do muro com telhadinho |
| `casa_03` | chalé de oitão para a rua, dois arcos, esquadrias vermelhas, muro ocre |
| `casa_04` | verde, oitão com alpendre de frontão, grade vermelha |
| `casa_05` | bangalô rosa de varanda corrida, barra de azulejo, muro de cobogó |
| `casa_06` | sobrado azul com garagem, sacada de ferro e portão de chapa |
| `casa_07` | casa de laje com puxadinho de tijolo, telha de amianto, caixa d’água, varal e escada externa |
| `casa_08` | art déco: platibanda escalonada, frisos, óculo e marquise |

Cada quadra de subúrbio tem duas fileiras de lotes de 10 × 10 m (casa, quintal, muro e portão de duas folhas). A casa e os muros
são sólidos: dão colisão, bloqueiam a visão e servem de cobertura. A grade acima do muro deixa ver através, e o portão de 1,7 m
deixa a busca de caminho entrar no quintal. A casa fica transparente quando tapa o herói; o lote, não. Fora do mapa, a leste,
mais fileiras de casas viradas para a rua da borda.

Para gerar de novo (Blender 5.2, cerca de 30 s com os renders):
`blender -b --factory-startup --python art/blender/casas_suburbio.py -- . [--sem-render]`
O script grava `assets/houses/casa_0X.glb` (dois objetos: `_casa` e `_lote`), `assets/houses/casas.json` (pegada, portão e alturas,
lidos por `city_layout.gd`), `art/blender/casas_suburbio.blend` (as oito numa rua, para editar), as texturas em `art/blender/texturas/`
e os renders em `art/blender/previews/`. A pasta `art/` tem `.gdignore`, então o Godot não importa nada dela. Depois de exportar,
abra o editor ou rode `godot --headless --path . --import` para o Godot reimportar os GLB. Com arquivo novo, a primeira
passada às vezes deixa um GLB para trás ("No loader found" ao rodar): é só rodar `--import` de novo.

O que os scripts têm em comum (texturas em pixel, materiais, primitivas, telhados, janelas, muros, atlas, exportação e renders)
fica em `art/blender/kit.py`; `casebres_alvenaria.py` também reaproveita as peças de `barracos_comunidade.py`.

## Favela
Oito barracos da favela carioca dos anos 70, em `art/blender/barracos_comunidade.py` (saída em `assets/favela/`):

| | |
|---|---|
| `barraco_01` | tábua crua acinzentada, zinco enferrujado seguro por pedras, janela de folha aberta |
| `barraco_02` | madeira azul descascando, varandinha de tábua, cortina de chita, telha de amianto |
| `barraco_03` | meio tijolo, meio tábua, zinco remendado com lata, caixa d'água em cima |
| `barraco_04` | alvenaria rosa com laje batida, quarto de tijolo em cima, ferragem de espera, escada de cimento |
| `barraco_05` | barraco de lata (latas de querosene pregadas), pneu e pedras no telhado, porta de pano |
| `barraco_06` | birosca: balcão para o beco, aba de madeira escorada, prateleira de garrafas, tamboretes |
| `barraco_07` | sobrado de madeira amarela com escada de tábua pelo lado e varal |
| `barraco_08` | alvenaria amarela com cerquinha de ripa, bananeira e antena espinha-de-peixe num bambu |

Mais o `largo`: bica d'água com tanque e fila de latas, poste de madeira com os "gatos" de luz, banco de tábua e uma mangueira.

E oito casebres de alvenaria, em `art/blender/casebres_alvenaria.py`: tijolo furado aparente com a massa escorrida, estrutura de
concreto aparecendo (pilares nos cantos, viga e laje em cada andar), janelas pequenas, laje com mureta, caixa d'água de amianto
(as azuis de fibra são de depois dos anos 70), varal e vergalhão esperando o próximo andar:

| | |
|---|---|
| `casebre_01` | três andares de tijolo, caixa d'água, varal, ferragem esperando o quarto andar |
| `casebre_02` | térreo caiado, andar de tijolo com sacada de mureta, telha de amianto |
| `casebre_03` | quatro andares estreitos, dois rebocados de creme e dois ainda no tijolo |
| `casebre_04` | dois andares pintados de verde, duas caixas d'água, roupa no varal |
| `casebre_05` | escalonado: terraço com vasos e mesinha na laje da frente, andar de cima recuado |
| `casebre_06` | três andares, escada de concreto por fora, obra parada na laje (pilares, vergalhão, meia parede) |
| `casebre_07` | armazém no térreo (porta de aço meio levantada, faixa pintada) e a casa da família em cima |
| `casebre_08` | três andares, térreo salmão, sacadas de grade em balanço |

### O traçado da favela (`scripts/city/city_favela.gd`)
A favela ocupa `FAVELA_RECT` (154 × 72 m), entre a baía e a Av. Brasil, como a Maré; a leste, uma rua a separa do subúrbio
pobre, e a estrada de asfalto da favela continua nela. Inspirada nas favelas planas da zona norte:

- **Ruas tortas** (`RUAS`), curvas suaves por pontos de controle (Catmull-Rom): uma estrada de asfalto gasto de 6 m, com remendos
  e buracos, ligando a rua 1 à rua 3; e quatro ruas de barro de 4 a 4,6 m, com marca de pneu e poças, uma delas subindo para o
  morro e saindo do mapa. Postes ao longo delas, carros velhos parados na mão (calhambeque e furgão no barro).
- **Canal** de concreto (`CANAL`) atravessando de oeste a leste perto da rua de baixo: 2,2 m de água escura entre muretas, com uma
  calçada de cimento do lado norte. Passa por baixo das ruas em manilhas (a boca escura na mureta). Entre o canal e a rua 1 fica
  uma fileira de casas de frente para o asfalto e de costas para a água, como nas fotos de referência.
- **Valão** (`VALAO`): vala estreita que desce do morro até a estrada, com uma pinguela de tábua onde um beco a cruza.
- **Becos** de 2 m: dois traçados à mão (o do largo da bica e o da pinguela) e os outros gerados. Cada beco sai da beira de uma
  rua, da calçada do canal, do asfalto ou de outro beco e anda a passos de 2 m, em trechos retos com uma dobra de vez em quando.
  Termina quando encosta noutro caminho (vira cruzamento), quando ia correr ao lado de outro sem deixar lugar para uma fileira de
  casas (`ROW`), na beira da zona ou no comprimento sorteado (beco sem saída). Becos saem de becos até dois níveis: o labirinto.
  Uns são cimentados com a valinha de esgoto no meio, outros de terra.
- **Campinho** de terra com linhas de cal e traves, e dois **largos** da bica (`LARGOS`).
- **Casas**: só os 16 modelos que já existem (8 barracos, 8 casebres), mais ou menos 160 no total, três quintos de alvenaria (mais
  barraco lá no alto, mais tijolo perto do asfalto). Primeiro elas se enfileiram de frente para cada caminho, coladas umas nas
  outras; depois o miolo que sobrou recebe mais casas, viradas para o caminho mais perto e empurradas até encostar na vizinha.
  Onde a casa sorteada não cabe, entra um dos modelos menores; o sorteio prefere o modelo menos usado, para todos aparecerem.
  As casas giram só ±3,4° em torno do eixo mais próximo: a colisão é de retângulos alinhados e a caixa não pode engordar.
- **Muros de bloco** (1,8 m) fecham o vão entre duas casas vizinhas da mesma fileira, na linha das fachadas: o vão vira quintal,
  como na favela de verdade, e o muro para na boca de qualquer beco.

O canal e o valão são sólidos baixos (`vala`, 0,45 m): param gente e carro, mas não tapam a visão nem a bala. Os muros de quintal
(`bloco`) são sólidos inteiros. Os dois entram em pedaços de 0,75 a 0,8 m, para que a caixa de um trecho inclinado não engorde para
dentro do beco. Barracos são sólidos `barraco` (bala faz lasca de madeira; por isso `simulation.gd` ganhou `"barraco"` e `"poste"`
em `SURFACES`), a cerca do `barraco_08` é um sólido baixo e os casebres são de alvenaria (`house`). Uns dez moradores andam
pelos becos compridos e pela calçada do canal, indo e voltando; os que encostariam num sólido ou num carro parado ficam de fora.

O chão inteiro da favela (terra em placas, ruas, becos, canal, valão, meio-fio do asfalto, campinho) é desenhado em `_favela`
(`city_world.gd`) numa malha com cor por vértice: três chamadas de desenho para a favela toda (chão sem sombra, água com brilho,
e o relevo com sombra: muretas, muros, traves, bocas de manilha). O minimapa desenha as ruas tortas e o canal.

A favela sorteia com semente própria (`SEED + 1`), então mexer nela não muda o resto da cidade. Para mudar o traçado, edite
`RUAS`, `CANAL`, `VALAO`, `BECOS`, `CAMPINHO` e `LARGOS` (metros a partir do canto noroeste da zona, u para leste e v para o sul) e
confira com `godot --headless --path . --script res://tests/plan_favela.gd`, que salva a planta vista de cima em
`.qa/plano_favela.png` (com as sobras de chão em magenta) e diz quantas casas e becos saíram.

As ruas de barro param na beira da favela (`_kept_run` em `city_world.gd`): não invadem o asfalto da Av. Brasil nem da rua
vizinha. Fora do mapa, a oeste, a favela continua em três fileiras.

**Atlas.** Na exportação, `make_atlas` (`kit.py`) junta todas as texturas e cores de um modelo numa imagem só, com uma célula de
64 px por material e o alfa guardando a rugosidade. O segundo UV diz a célula, e `shaders/atlas.gdshader` repete a textura dentro
dela. Cada modelo chega ao jogo com 2 superfícies (casa e lote) em vez de 9 a 25 materiais. O `.blend` continua com os materiais
separados, para editar.

O cenário de fora do mapa (a favela e as casas a oeste) é desenhado com MultiMesh, em pedaços de 30 m
(`_scatter` em `city_world.gd`). Assim cada pedaço custa uma chamada de desenho por superfície do modelo, e o que está fora da
vista é descartado.

## Testes
`godot --headless --path . --script res://tests/city_test.gd` (30 verificações, incluindo as ruas curvas de Botafogo desimpedidas, a Central do Brasil com a torre e o terminal de ônibus, a ponte com rampa e muro; incluindo as casas do subúrbio e da Zona Sul com o quintal alcançável pelo portão; na favela, pelo menos 120 casas, mais alvenaria que barraco e os 16 modelos presentes, os largos alcançáveis da rua, todo beco com passagem, nenhuma rua com sólido no leito, canal e valão como sólidos; a linha do trem atravessável só pelas passarelas, as passarelas da Av. Brasil, os viadutos com rampa para carro, e prédios no Centro e na transição).
`godot --path . --script res://tests/capture.gd` passeia pelos distritos (`spot`) e salva uma captura de perto e uma de longe de cada um em `.qa/city_<lugar>[_far].png`.
`godot --headless --path . --script res://tests/plan_favela.gd` salva a planta da favela em `.qa/plano_favela.png`.

## Carros
Modelos do pacote **PSX Style Cars (GGBot)**, copiados para `assets/cars` (OBJ, pinturas e sons; os .blend ficaram só no zip).
75 carros estacionados nas guias (perua, sedã, hatch, van, sedã grande, táxi, viatura, calhambeque, furgão), mais espaçados nas ruas do subúrbio, e uma carcaça queimada (car06) no pátio da boca.

**E** entra/sai (perto da porta) · **W** acelera · **S** freia e dá ré · **A/D** viram · **Espaço** freio de mão (a traseira escorrega) · **H** buzina.

- `city_car.gd`: `VehicleBody3D` do Godot (suspensão, atrito dos pneus, massa, centro de massa baixo). Cada modelo tem massa, força, velocidade máxima e aderência em `MODELS`; `ENGINE_GAIN` ajusta a força de todos.
- `city_driving.gd`: estaciona os carros, entrar/sair, motor, batidas, atropelamento (acima de 4,5 m/s mata, com o gore da escopeta).
- Na simulação os carros são caixas orientadas: bloqueiam pessoas, visão e balas (servem de cobertura). O carro que você dirige não esconde você: a gangue atira em quem está ao volante.

`godot --headless --path . --script res://tests/drive_test.gd` (15 verificações) · `tests/capture_drive.gd` salva capturas dirigindo.

## Desempenho
O mapa é ~25× maior que as fases para as quais as regras foram escritas, então o custo é controlado em três frentes
(8 FPS → ~150 FPS parado e ~110 FPS dirigindo, medido com `tests/bench.gd` no mapa 3 × 3). No mapa 4 × 4 com casas, barracos,
casebres, cenário em MultiMesh por pedaços e atlas, as medições de 15/11/2026 deram 113–139 FPS parado e 73–82 dirigindo (~700 draw
calls; 90 carros estacionados). **O bench oscila 15–20% nesta máquina**: parado, a mesma cena (359 contra 358 draw calls) deu 113 e
139 FPS. Por isso, compare só com A/B na mesma sessão. Num A/B, a mesma cidade com e sem casebres deu 81 e 73 FPS dirigindo: os
casebres não custam nada mensurável. O que pesou de verdade foram as superfícies (o atlas tirou ~200 draw calls dirigindo) e um
MultiMesh do tamanho do cenário inteiro, que nunca sai da tela (68 FPS, antes de dividir em pedaços).

A favela da zona norte (15/11/2026, A/B na mesma sessão contra o código anterior, em duas rodadas): com a câmera aberta no máximo
dentro dela, 131–132 FPS e 492 draw calls, contra 85–88 FPS e 674 draw calls da comunidade antiga no mesmo ponto, com cerca de
160 casas contra 18 lotes. Parado no centro e dirigindo, as médias ficaram empatadas dentro da oscilação (100 contra 100 e 122
contra 101 parado; 73 contra 75 dirigindo). O modo `car` do bench sobe para o norte e às vezes vê a favela, e a rota muda de rodada
para rodada, então o pior 1% dele varia muito; para medir a favela use `bench.gd -- favela`.

A cidade inteira (15/11/2026, 640 × 610 m, ~13× a área anterior, 966 prédios, ~820 casas e barracos, 228 carros, 91
pedestres): 144 FPS parado (177 draw calls), 141 dirigindo na Av. Brasil e 120 com a câmera aberta na favela; o layout sai em
~0,6 s. O que segurou o custo foi o desenho em lote (item 14). O modo `car` agora anda pela Av. Brasil (`spot("reta")`).

Com o lado leste (15/11/2026): a parte leste em si não custa nada mensurável (A/B com e sem ela: 72–75 contra 70–83 FPS
parado). O que pesa é o número de carros estacionados (cada um é um `VehicleBody3D`): as quadras novas do Centro levaram de 228
para 298; a vaga do Centro foi reduzida (hoje ~265). Nesta sessão a máquina estava mais lenta: a mesma versão anterior deu 92–108
FPS, contra 144 na sessão passada.

**Encaminhado para otimizar depois** (nada disso pesa hoje, mas cresce com o mapa): a grade de navegação é uma só para o mapa
inteiro (~600 mil células de 0,8 m); cada prédio ainda é um nó com parapeito e caixa d’água próprios; cada casa é uma cena GLB;
cada carro parado é um `VehicleBody3D` (congelado fora da tela). Os próximos passos naturais: navegação por pedaços, prédios em
lote com a transparência feita por instância, e casas distantes em MultiMesh (`_scatter`).

- **Fora da tela, sem fazer nada.** A cada 4 ticks `city.gd` vê o que está dentro da tela (mais uma margem). Pedestres e gangue fora dela, e sem alerta, ficam *dormindo*: não andam, não enxergam, não buscam caminho, o esqueleto não é animado e o modelo fica invisível. Carros fora da tela ficam *congelados* (custo zero para a física) e só congelam depois de quase parar. Ao voltar à tela, todos retomam de onde estavam. Gangue alertado nunca dorme.
- **Busca de caminho racionada.** No máximo uma por tick para o mundo todo, de novo só depois de 1 a 2,5 s (mais longe do herói, mais espaçado), nunca acima de 45 m, com células de navegação de 0,8 m. Uma busca no mapa inteiro custava 10 a 14 ms.
- **Colisão e visão em grade espacial** (`city_sim.gd`): uma consulta olha uns poucos obstáculos em vez dos ~330 (66 µs → poucos µs). Cada carro tem uma única "pegada" reaproveitada e só recalculada quando ele se mexe; só carros em movimento são testados contra as pessoas.
- **Regras a 60 Hz, desenho no `_process`.** Um quadro lento não faz mais o mundo rodar vários ticks caros para recuperar o atraso (`max_physics_steps_per_frame=3`).

### Problemas de desempenho já resolvidos (leia antes de mexer no mapa ou nos modelos)

Cada item traz o sintoma medido, a causa, o que foi feito e a regra para não repetir o erro.

1. **Um MultiMesh para o cenário inteiro derrubou o FPS.** Sintoma: 68 FPS dirigindo, contra 100 com pedaços.
   Causa: o MultiMesh inteiro tem uma caixa de culling do tamanho do mapa, então é sempre desenhado, com sombra.
   Solução: `_scatter` agrupa as instâncias em pedaços de 30 m (`SCATTER_CHUNK`).
   Regra: MultiMesh sempre por pedaço espacial, nunca um só para uma área grande.

2. **Um nó por casa do cenário externo.** Sintoma: 76 FPS dirigindo, com cerca de 1.200 objetos.
   Causa: cada casa tinha de 9 a 25 materiais, e cada superfície virava uma chamada de desenho.
   Solução: MultiMesh por pedaço (item 1) e atlas (item 3).

3. **Materiais demais por modelo.** Sintoma: cerca de 200 draw calls a mais dirigindo.
   Causa: um material por peça do Blender.
   Solução: `make_atlas` (`kit.py`) junta as texturas e cores num atlas de células de 64 px. O UV2 diz a célula e
   `shaders/atlas.gdshader` desenha. Cada modelo ficou com 2 superfícies.
   Regra: todo modelo novo exporta com `export_all`, que já passa pelo atlas. Não criar material por peça no jogo.

4. **Sombra de cenário que ninguém vê.** A favela do morro, fora da tela, projetava sombra à toa.
   Solução: `shadows=false` no `_scatter` para o que é só cenário.

5. **Medição enganosa.** Sintoma: o mesmo código deu 113 e 139 FPS parado em duas rodadas seguidas.
   Causa: variação de 15 a 20% da máquina, não do código.
   Solução: comparar só em A/B na mesma sessão. Para desligar um conjunto de modelos, renomeie o JSON dele
   (`casebres.json` → `.off`) e rode `bench.gd` de novo.
   Regra: nunca comparar FPS de rodadas diferentes e tirar conclusão de uma diferença menor que 20%.

6. **Sorteio compartilhado mudava a cidade inteira.** Sintoma: acrescentar casebres resorteou carros e pedestres.
   Causa: a comunidade usava o mesmo `RandomNumberGenerator` que o resto da cidade.
   Solução: a comunidade tem a própria semente (`SEED + 1`).
   Regra: cada parte procedural da cidade com a sua semente.

7. **Teste de pedestres dormindo falhava por engano.** Sintoma: "pedestres dormindo se mexeram". Causa: um pedestre acordava
   na beira da tela, andava e voltava a dormir, e o teste comparava com a posição inicial. Solução: `ped_woke` /
   `woke` marcam quem já acordou em algum momento. Regra: invariantes com estado sempre acumulam o que aconteceu.

8. **Portão estreito bloqueava a busca de caminho.** Sintoma: 6 de 28 casas sem caminho até o quintal. Causa: corpo de
   0,30 m e grade de 0,8 m, então um vão de 1,4 m não deixava célula livre. Solução: vão de 1,7 m.
   Regra: vão mínimo de 2 células de navegação mais o raio do corpo. `city_test` confere todas as casas.

9. **Mudança de tamanho do mapa quebrou posições fixas.** Sintoma: o `capture.gd` e as patrulhas apontavam para lugares
   errados depois de 3×3 para 4×4. Solução: referenciar por `street_center(k)` e `block_origin(i)`, não por números.
   Regra: nenhuma coordenada fixa nos testes ou nas patrulhas.

10. **GLB novo ignorado na importação headless.** Sintoma: "No loader found" ao rodar um modelo recém-exportado.
    Causa: a primeira passada de `--import` às vezes não pega arquivo novo. Solução: rodar `--import` de novo.

11. **Sombra da tralha do lote.** Cada barraco e casebre tem duas malhas: a casa e o lote (latas, vasos, degrau). A sombra do lote
    não aparece de cima, mas custava uma chamada de desenho por casa no passe de sombra, e a favela tem ~160 casas.
    Solução: `_house` desliga a sombra do `_lote` dos modelos de favela (os muros do subúrbio continuam fazendo sombra).
    Regra: num modelo repetido às centenas, só faz sombra o que se vê fazendo sombra.

12. **Chão em centenas de caixas.** O chão das ruas da grade é feito de caixas (`_box`), uma chamada de desenho cada. Para a
    favela isso seria milhares de pedaços (ruas curvas, becos, canal, muros). Solução: `_favela` monta tudo em três malhas
    com cor por vértice (`SurfaceTool`). Regra: chão e relevo de uma área grande vão numa malha só, nunca em caixas soltas.
    Atenção: cor por vértice escrita como `Color("hex")` é sRGB; o material precisa de `vertex_color_is_srgb = true`, senão
    tudo sai desbotado (o barro ficou salmão e a água verde-clara antes disso).

13. **Geração da favela lenta.** Sintoma: 1 a 2 s para montar o mapa. Causa: para cada ponto candidato do miolo, a busca do
    caminho mais perto vinha antes do teste de espaço livre, e o teste comparava todos os segmentos por perto. Solução: testes
    baratos primeiro (casa no caminho? cabe a menor casa?), recusa rápida pela distância ao centro da caixa e comparação de
    dicionário por identidade (`is_same`, não `==`, que compara o conteúdo inteiro). Melhor caso medido: ~0,5 s (o tempo
    varia muito nesta máquina, de 0,5 a 2,5 s para o mesmo código). Regra: no gerador, rejeite pelo teste mais barato primeiro.

14. **Caixas soltas numa cidade grande.** Cada poste, árvore, faixa e laje de chão era um `MeshInstance3D`: a cidade nova teria
    dezenas de milhares. Solução: `_bbox` (`city_world.gd`) junta tudo em MultiMesh com cor por instância, um por pedaço de 64 m
    (com e sem sombra); peças enormes (asfalto, trilho de ponta a ponta) vão num lote à parte. Resultado: 177 draw calls parado
    num mapa 13× maior. Atenção: a cor por instância não passa pela conversão sRGB do material; `_flush_batches` converte
    (`srgb_to_linear`), senão tudo sai desbotado. Regra: o que não precisa sumir sozinho vai para o lote.

15. **Prédios testados à toa.** `see_through` testava todos os ~1.000 prédios a cada quadro. Solução: pula os que estão a mais
    de 40 m do herói em x (e não estão transparentes). O minimapa olha só os pedaços de 32 m em volta (`_bucket_solids`).

Ajustes: `WAKE_MARGIN` e `CAR_WAKE_MARGIN` (`city.gd`), `MAX_PATH` e `REPATH_*` (`city_sim.gd`).
`tests/activity_test.gd` prova o comportamento (16 verificações). `tests/bench.gd` (com janela, `-- idle` ou `-- car`) mede FPS e draw calls; `tests/profile_parts.gd` mostra o custo de cada parte do tick.

## Estabilidade dos carros (curvas)
Os carros chegaram a tombar em curvas de 90° a partir de ~50 km/h. Duas causas, corrigidas em `city_car.gd`:
- **Centro de massa alto.** O Godot aplica a força lateral dos pneus na altura da origem do corpo (o chão); com o centro de massa acima disso, toda curva vira um momento de tombamento. `COM_HEIGHT = .1` e `wheel_roll_influence = 0` tornam o tombamento impossível numa curva.
- **Esterço sem limite.** O ângulo do volante agora é limitado pela aceleração lateral (`LAT_ACCEL`, a = v²·tan(ângulo)/entre-eixos): devagar usa o volante todo, rápido faz curva aberta em vez de girar o carro.

O freio de mão continua fazendo a traseira escorregar. `tests/rollover_test.gd` faz curvas de 90° de 8 a 28 m/s em 6 modelos (e com freio de mão) e exige inclinação máxima de 12° e curva completada: hoje o pior caso é 4,3° (antes, tombava). `tests/capture_turn.gd` salva uma curva na cidade.
