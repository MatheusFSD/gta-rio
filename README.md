# GTA Rio — protótipo

Uma ilha fictícia inspirada no Rio de Janeiro (cerca de 3 × 2 km, 3,8 km² de terra) com as mecânicas do **Hard Boyled**
trazidas para cá. O mapa em uso é o **V3**: a infraestrutura (relevo, vias com greide, calçadas, cruzamentos, pontes,
viadutos, túneis, ferrovia, água e sinalização) e, sobre ela, a **volumetria urbana** (Etapa 2): ≈ 4.100 edificações em
volumes simples, sem fachada, com densidade, altura, lotes e recuos próprios de cada bairro. Há pedestres sorteados nas
calçadas em volta do herói; as gangues ainda não voltaram. Abra `project.godot` no Godot 4.7 e aperte **F5**, ou use `Jogar.cmd`.

> O mapa antigo (880 × 610 m em faixas de distritos: `city_layout.gd`, `city_favela.gd`, `city_leste.gd`, `city_ilha.gd`,
> `city_centro.gd`, `city_plan.gd`) foi **apagado** em 20/12/2026. Ruas fixas, quadras retangulares, duas ligações sobre o
> maciço, calçadas pelo limite da quadra e prédios acoplados às ruas eram desse mapa e não existem mais.

## Controles
WASD andar · E entrar/sair do carro · Shift correr (fôlego) · botão esquerdo soco (de mãos vazias) · botão direito mirar ·
direito + esquerdo atirar · R recarregar · 1–4 pistola/submetralhadora/escopeta/fuzil · F katana · roda do mouse zoom ·
G invencível · **V terceira pessoa** · **Tab modo deus** · Backspace reiniciar · Esc pausa · Enter renascer.

**Terceira pessoa (V, ou o botão no canto da tela):** alterna entre a câmera de cima e a de trás do ombro. O mouse gira a
câmera, W anda para onde ela olha, a roda aproxima e afasta, o botão direito fecha no ombro e o retículo diz onde a bala
vai. No carro ela fica atrás dele e se realinha sozinha 1,2 s depois de o mouse parar. O mouse fica preso à janela enquanto
se joga nesta vista; Esc o solta (e aí dá para clicar no botão).

**Modo deus (Tab):** funciona a partir das duas vistas e volta à que estava em uso. A câmera se solta do protagonista para sobrevoar e analisar o mapa. WASD move (Shift mais rápido),
roda do mouse ou +/− aproxima e afasta (de 8 m a 4,5 km: a ilha inteira cabe na tela), Q/E gira, R/F inclina, arrastar com o
botão esquerdo move e com o direito gira, Home volta ao herói, Tab ou Esc sai. O herói fica parado (o carro, freado); a
neblina, o alcance da câmera, a sombra e o minimapa acompanham a altura.

## O mapa V3
Tudo sai de dados matemáticos, em etapas (nada é modelado à mão):

1. **Planta V2** (`scripts/city/city_plan_v2.gd` + `scripts/city/planning/`): a geografia da ilha (costa, serra, lagoa,
   trem, praias, aeroporto, 16 bairros, marcos) e uma rede viária única, gerada em hierarquia sobre um campo tensorial
   contínuo (expressas, arteriais, coletoras, locais, estradas, ruas de terra, becos e vielas da favela); quadras pelas faces
   do grafo. Validação em `planning/plan_validator.gd`.
2. **Planta V3** (`scripts/city/city_plan_v3.gd`): a V2 saneada (`planning/saneamento.gd`: cada correção é local e
   registrada) sobre a topografia preliminar (`planning/topografia.gd`, grade de 4 m).
3. **Rede 3D** (`scripts/city/mapa3d/rede3d.gd`): trechos e junções, eixos Catmull-Rom centrípetos com concordância nas
   quinas (`eixo.gd`), greide por classe com limite de rampa, viadutos, pontes e túneis. Seções por classe em `secoes.gd`
   (faixas, largura, calçada, meio-fio, velocidade de projeto).
4. **Terreno** (`terreno3d.gd`): o relevo natural ajustado às vias (platô sob o asfalto, corte e aterro com talude).
5. **Obras** (`construtor.gd`): fitas das vias, cruzamentos, calçadas e meios-fios (colisão chanfrada para o carro subir),
   rampas, faixas de pedestre, marcas viárias, tabuleiros, pilares, muros, túneis, ferrovia, barreiras e água.
6. **Malha** (`malha.gd`): geometria em pedaços de 128 m, uma superfície por material, colisão separada.
7. **Integração** (`mapa_v3.gd`): gera tudo, salva a cena em `assets/mapa_v3/` (≈ 23 MB, fora do git) e o layout da
   simulação (começo do herói na Av. das Américas, na Barra; 14 carros estacionados, um por bairro). O jogo só carrega a
   cena pronta; sem ela (ou com `VERSAO` mudada) gera de novo em ≈ 1 min. Validação em `validacao3d.gd` (30 verificações).

Cor de vértice no renderizador Compatibility: ela chega ao `ShaderMaterial` já convertida de sRGB para linear, então é
guardada em sRGB (a conversão dupla deixava o asfalto preto). Paleta e shaders em `shaders/superficie_v3.gdshader` e
`shaders/agua_v3.gdshader`.

## A volumetria urbana (Etapa 2)
Código em `scripts/city/volumetria/`. A infraestrutura não é tocada: o bake do mapa grava `assets/mapa_v3/contexto.dat` (vias,
cruzamentos, terreno, quadras, bairros, só em dados) e a volumetria sai dele em ≈ 15 s, com cache próprio
(`edificacoes.scn`, `edificacoes.dat`, `solo.res`, `edificacoes.json`).

1. `restricoes.gd`: onde não se constrói (via com calçada, cruzamento, trilho, túnel, relevo, água, praia, pista, reservas).
2. `especiais.gd`: Central do Brasil, terminal de ônibus, Praça XV, Campo de Santana, estádio, refinaria, aeroporto, praças...
3. `loteamento.gd`: quadra − restrições → lotes com frente para a rua, em fileiras de costas uma para a outra.
4. `perfis.gd` + `campos.gd`: os parâmetros de cada bairro (altura, taxa de ocupação, testada, recuos, pesos das tipologias),
   as centralidades (gaussianas), o ruído e a transição suave entre bairros vizinhos.
5. `tipologias.gd` (alinhado, escalonado, pátio, embasamento e torre, lâmina, casas, sobrados, vilas, galpões, sítios...) e
   `favela.gd` (Poisson Disk + Voronoi, vielas, casas na curva de nível).
6. `gerador.gd`: orquestra e confere cada edificação (contida no lote, sem invadir nem sobrepor, terreno viável, esbeltez); se
   não cabe, encolhe, baixa ou deixa o lote vago.
7. `malha_volumes.gd` (malha e colisão por pedaço de 128 m, mais as partes convexas da simulação e da câmera), `solo.gd` (o
   chão dos lotes: 1 m por texel, lido pelo shader do terreno), `validacao_vol.gd` (19 verificações, `.qa/validacao_vol.txt`).

**Para mexer num bairro**: mudar o perfil em `perfis.gd`, subir `VERSAO` em `volumetria.gd` e rodar
`tests/volumetria_bake.gd` (ou só abrir o jogo). `edificacoes.json` tem um registro por edificação (id, bairro, lote,
tipologia, posição, rotação, pegada, dimensões, pavimentos, rua da frente, recuos, semente, volumes) para fachadas,
interiores e propriedades. As edificações entre a câmera e o herói se recolhem a 1,1 m do chão (`city_world.gd`,
`shaders/volumetria.gdshader`); no modo deus a cidade fica inteira. `GTA_SEM_EDIFICACOES=1` abre o mapa sem elas.

## A arquitetura (Etapa 3)
Código em `scripts/city/arquitetura/`. Veste os volumes da Etapa 2 sem mexer neles: a colisão, a navegação e os tiros usam os
volumes; o que se vê é `assets/mapa_v3/arquitetura.scn`, com cache e `VERSAO` próprios (`arquitetura.gd`; refaz em ≈ 10 s).
- **Gramática**: `perfis_arquitetonicos.gd` (pesos de estilo por bairro, receitas, cores) → `gramatica.gd` (projeto de cada
  edificação, por hash: sempre o mesmo) → `fachadas.gd` (embasamento, pavimentos, coroamento; nada em parede encostada em
  outra) e `coberturas.gd` (telhados, lajes, caixas-d'água). Marcos, estádio, tanques e terminais em `especiais.gd`.
- **Níveis de detalhe** (`lod.gd`): componentes 3D em MultiMesh de perto; depois a casca, com as mesmas janelas desenhadas; além
  de 640 m, um quad por face. `GTA_SEM_ARQUITETURA=1` mostra os volumes brancos (serve para comparar desempenho).
- **Biblioteca do Blender**: `art/blender/arquitetura_modulos.py` e `arquitetura_marcos.py`; texturas em `art/texturas/`.
- **Cor**: no renderizador Compatibility, o que o shader escreve em `ALBEDO` já é sRGB. Não converter a paleta para linear.

**Para mexer num bairro**: mudar pesos ou cores em `perfis_arquitetonicos.gd`, subir `VERSAO` em `arquitetura.gd` e rodar
`tests/arquitetura_bake.gd` (bake e validação). Imagens: `tests/capture_arquitetura.gd` (`GTA_VISTAS=rua`, `alto` ou nomes).

## Os personagens (`scripts/personagens`, vindos do "Fall Guys Round 6")
Um modelo só (`assets/personagens/hero.glb`, esqueleto Mixamo), e cada pessoa é sorteada em cima dele. O agasalho numerado
do jogo de origem virou roupa de rua: camisa, gola, manga curta ou comprida, calça, jeans ou bermuda, cinto e sapato.

- `pessoa.gd`: quem é (aparência, corte de cabelo e quatro notas: força, fôlego, peso, impulsão, que dão o passo, a fuga, a
  massa e o soco). `aparencia.gd` tem as paletas e o sorteio; `cabelo.gd`, nove cortes (`cabelos.glb`); `atributos.gd`, as
  notas correlacionadas. O protagonista é `HEROI` em `city.gd` (`Pessoa.definida`).
- `actor_visual.gd`: a pessoa na tela. Animações Mixamo e UAL com transições (AnimationTree), armas na mão com IK, mãos,
  coice. `sync()` só lê o dicionário da simulação; `vestir()` e `renascer()` reaproveitam o mesmo nó para outra pessoa.
- `body_parts.gd`: a malha partida em 7 regiões; arranca cabeça, braço ou perna, ou corta ao meio, com o toco fechado.
- `ragdoll.gd`: o corpo mole na morte e na derrubada (11 corpos, no máximo 8 pessoas por vez, depois vira estátua). O jogo de
  origem usa Jolt; aqui o motor é o padrão do Godot (os carros foram afinados nele), em que a junta cônica às vezes desfazia
  o corpo. Por isso são pinos, com os limites de ângulo em `_limitar()`.
- `reacao_impacto.gd`, `olhar_mira.gd`: o corpo que sente a pancada; as olhadelas e a mão que alcança o alvo do soco.
- Sangue (`core/combat_effects.gd`, `shaders/gota_sangue.gdshader`, `shaders/mancha_sangue.gdshader`): gotas que voam e batem na
  colisão real, manchas no chão inclinado e nas paredes, poça que se espalha e se encolhe no meio-fio, jorro nos tocos,
  rastro dos pedaços. Até 4.500 manchas numa MultiMesh.

O pulo e a escalada estão nas animações, mas nenhuma regra da cidade os usa ainda.

## O que veio do Hard Boyled (`scripts/core`)
- `simulation.gd`: regras de movimento, fôlego, mira, armas, katana, balas, IA (patrulha, visão, reação, perseguição com A*), civis, gore.
- `actor_visual.gd`, `actor_look.gd`, `body_parts.gd`, `detective_animation.gd`, `detective_coat.gd`: os personagens antigos, **sem uso**
  desde que entraram os de `scripts/personagens` (assim como `assets/characters`, `assets/weapons` e `assets/animations`).
- `combat_effects.gd`, `sound_board.gd`: sangue, rastros, tremor de câmera, sons.
- `assets/`: personagens, animações, armas, sons e fontes.

Mudanças nesses arquivos: em `simulation.gd`, `SURFACES` ganhou `barraco` e `poste` (madeira), `solid_box()` devolve a caixa
alinhada de um sólido com `yaw`, o soco não desmembra e quem está derrubado (`down`) não pensa nem anda; em
`combat_effects.gd`, o sangue foi trocado pelo de cima e os cacos caem na colisão real.

## O jogo (`scripts/city`)
- `city.gd`: câmera de cima, terceira pessoa, modo deus, controles, HUD, minimapa, morte e renascimento.
- `city_gente.gd`: os 18 pedestres, reaproveitados. Andam no contorno das quadras, no meio da calçada; quem fica a mais de 95 m
  do herói volta como outra pessoa, fora da tela, a 28–85 m dele. As calçadas saem de `contexto.dat` uma vez (≈ 1,5 s) e
  ficam em `assets/mapa_v3/calcadas.dat`.
- `city_sim.gd`: a simulação do Hard Boyled sobre o layout do V3, com 6 pontos de vida e regeneração; a grade de A* é uma
  janela em volta do herói (o mapa inteiro em células de 0,8 m seria grande demais). As edificações entram como convexos.
  Também tem o soco (derruba; uma surra de ~7 mata) e a derrubada.
- `city_world.gd`: carrega a cena do mapa, a altura do chão por raio contra a colisão do mapa (`chao`), a tampa dos túneis
  que some com o herói lá dentro, as edificações que se recolhem para não o tapar e os limites do mundo.
- `city_minimap.gd`: o radar desenhado de `layout.minimap` numa malha só.
- `city_driving.gd`, `city_car.gd`: os carros (ver **Carros**).

## Modelos prontos para as edificações (ainda fora do mapa)
Modelados por código no Blender (`art/blender/`, com `.gdignore`; peças comuns em `kit.py`, exportação com atlas: 2 superfícies
por modelo, desenhadas por `shaders/atlas.gdshader`). Podem substituir volumes da maquete nas próximas etapas.

- **Casas do subúrbio** (`casas_suburbio.py` → `assets/houses/`, com `casas.json`: pegada, portão e alturas): `casa_01` a
  `casa_08` (quatro águas, varanda de arcos, chalé, alpendre, bangalô, sobrado com garagem, casa de laje, art déco).
- **Barracos** (`barracos_comunidade.py` → `assets/favela/`): `barraco_01` a `barraco_08` e o `largo` (bica, poste com gatos,
  banco e mangueira).
- **Casebres de alvenaria** (`casebres_alvenaria.py`): `casebre_01` a `casebre_08` (tijolo aparente, laje, caixa d'água,
  vergalhão esperando o próximo andar).

Para gerar de novo (Blender 5.2): `blender -b --factory-startup --python art/blender/casas_suburbio.py -- . [--sem-render]`
(idem para os outros). Depois rode `godot --headless --path . --import` (às vezes duas vezes: a primeira passada pode pular
um GLB novo, "No loader found").

## Carros
Modelos do pacote **PSX Style Cars (GGBot)**, em `assets/cars` (OBJ, pinturas e sons). No V3 há 14 carros estacionados, um
por bairro; o primeiro fica ao lado do herói no começo.

**E** entra/sai (perto da porta) · **W** acelera · **S** freia e dá ré · **A/D** viram · **Espaço** freio de mão · **H** buzina.

- `city_car.gd`: `VehicleBody3D` do Godot (suspensão, atrito dos pneus, massa, centro de massa baixo). Cada modelo tem massa,
  força, velocidade máxima e aderência em `MODELS`.
- `city_driving.gd`: estaciona os carros, entrar/sair, motor, batidas, atropelamento (acima de 4,5 m/s mata e o corpo voa com a
  velocidade do carro; de 2,2 a 4,5 derruba; mais devagar, empurra).
- Congelar ou soltar um carro (`set_awake`, `reset`) só dentro do `_physics_process`: fora dele a posição do carro pode virar NaN.
- Na simulação os carros são caixas orientadas: bloqueiam pessoas, visão e balas.

**Estabilidade nas curvas** (`city_car.gd`): `COM_HEIGHT = .1` e `wheel_roll_influence = 0` impedem o tombamento numa curva, e
o ângulo do volante é limitado pela aceleração lateral (`LAT_ACCEL`): devagar usa o volante todo, rápido faz curva aberta.

## Testes
| teste | como | o que faz |
|---|---|---|
| `tests/mapa_v3_bake.gd` | headless, ≈ 70 s | gera o mapa V3, regrava o cache e a validação (30 verificações, `.qa/validacao_v3.txt`) |
| `tests/mapa_v3_drive.gd` | headless, `--fixed-fps 60`, ≈ 2 min | volta de carro de 4 km pela ilha com piloto automático (10 verificações) |
| `tests/volumetria_bake.gd` | headless, ≈ 15 s | refaz só as edificações, com a validação geométrica (19 verificações) e as quantidades por bairro |
| `tests/volumetria_test.gd` | headless, `--fixed-fps 60`, ≈ 10 s | desenho, física, simulação e câmera com as mesmas paredes; ruas livres; carro contra fachada |
| `tests/capture_volumetria.gd` | com janela, ≈ 30 s | a ilha, cada bairro e a câmera do jogo em `.qa/vol_*.png` (`GTA_VISTAS=a,b` limita) |
| `tests/plan_validation_v2.gd` | headless, ≈ 30 s | valida a planta e a reprodutibilidade |
| `tests/plan_mestre_v3.gd` | com janela, ≈ 1 min | planta V3 vista de cima em `.qa/plano_mestre_v3.png` |
| `tests/capture_v3.gd` | com janela | vistas do mapa em `.qa/v3_*.png` (`GTA_VISTAS=a,b` limita) |
| `tests/capture_deus.gd` | com janela | o modo deus a várias distâncias em `.qa/deus_*.png` |
| `tests/capture_personagens.gd` | com janela, ≈ 30 s (ou headless com `--fixed-fps 60`, só as conferências) | pessoas, soco, tiro, katana, atropelamento, V e Tab pelas teclas de verdade (26 conferências), imagens em `.qa/gente_*.png` |
| `tests/city_test.gd` | headless | começo, mapa montado, chão sob o herói, dano, morte, renascer, armas |
| `tests/drive_test.gd` | headless | entrar, acelerar, virar, frear e sair na Av. das Américas |
| `tests/rollover_test.gd` | headless | curvas de 90° de 8 a 28 m/s numa pista plana, inclinação máxima ≤ 12° |
| `tests/profile_parts.gd` | com janela | custo de cada parte do tick |

Comando: `godot --headless --path . --script res://tests/<teste>.gd`.

## Desempenho (regras que continuam valendo)
- **Fora da tela, sem fazer nada**: pessoas fora da tela e sem alerta dormem; carros fora da tela congelam depois de quase parar.
  Em terceira pessoa a câmera se vira num instante, então vale a distância (95 m); atrás da câmera ninguém é animado.
- **Busca de caminho racionada**: no máximo uma por tick para o mundo todo, nunca acima de 45 m (`MAX_PATH`).
- **Colisão e visão em grade espacial** (`city_sim.gd`).
- **Regras a 60 Hz, desenho no `_process`** (`max_physics_steps_per_frame=3`): nada pesado no `_physics_process`.
- Geometria grande vai em malha por pedaço espacial (nunca um MultiMesh ou uma malha só para a área toda: nunca sai da tela).
- Um material por modelo repetido (atlas), não um por peça.
- FPS oscila 15–20% entre rodadas nesta máquina: comparar só em A/B na mesma sessão.
