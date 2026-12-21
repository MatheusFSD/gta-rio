shader_type spatial;
render_mode cull_back, diffuse_lambert, specular_schlick_ggx;
// Pessoa RECOLORÍVEL. Veio do "Fall Guys Round 6". A textura não tem cor nenhuma:
//
//   textura_detalhe  cinza, só luz e sombra: dobras, costuras, trama, traços do rosto, fios do cabelo.
//                    0.5 é neutro; abaixo escurece, acima clareia (a conta é cor * detalhe * 2).
//   textura_regioes  canal R = índice da região * 16. Diz a que parte do corpo cada pixel pertence.
//
// Cada região é pintada com uma cor uniforme, sorteada em scripts/personagens/aparencia.gd. Uma pessoa nova é só
// outro conjunto de cores: a mesma malha e as mesmas duas imagens servem a cidade inteira.
//
// O mapa de regiões é importado SEM compressão e SEM mipmap, e lido com filtro "nearest": o índice
// precisa chegar exato. Uma média entre dois pixels vizinhos (calça 3, cinto 4) inventaria uma
// região que não existe.
//
// A gola, a manga e a barra são cortadas pela posição de cada ponto na pose de repouso
// (CUSTOM0, preenchido em body_parts.gd), não pelo UV. A borda sai lisa em qualquer distância,
// apesar do mapa de 256 px, e elas dobram junto com o tecido e continuam no pedaço arrancado.

// Detalhe sem suavização entre pixels (nearest): o rosto é pixel art e fica nítido de perto, como na
// referência. Com mipmap, para não "chiar" de longe.
uniform sampler2D textura_detalhe : hint_default_white, filter_nearest_mipmap, repeat_disable;
uniform sampler2D textura_regioes : hint_default_black, filter_nearest, repeat_disable;
// Índices (mesma ordem do gerador e de Aparencia.REGIOES)
// 0 pele | 1 cabelo (e sobrancelhas) | 2 camisa | 3 calça | 4 cinto | 5 sapato | 6 faixas | 7 metal
// 8 barba do maxilar | 9 queixo (cavanhaque) | 10 bigode. Sem barba = essas três na cor da pele.
// 11 gola da camisa.
uniform vec3 cor_pele : source_color = vec3(0.878, 0.675, 0.518);
uniform vec3 cor_cabelo : source_color = vec3(0.353, 0.227, 0.133);
uniform vec3 cor_camisa : source_color = vec3(0.847, 0.812, 0.722);
uniform vec3 cor_calca : source_color = vec3(0.353, 0.290, 0.227);
uniform vec3 cor_cinto : source_color = vec3(0.290, 0.188, 0.125);
uniform vec3 cor_sapato : source_color = vec3(0.231, 0.165, 0.114);
uniform vec3 cor_faixas : source_color = vec3(0.659, 0.604, 0.494);
uniform vec3 cor_metal : source_color = vec3(0.541, 0.541, 0.522);
uniform vec3 cor_barba : source_color = vec3(0.878, 0.675, 0.518);
uniform vec3 cor_queixo : source_color = vec3(0.353, 0.227, 0.133);
uniform vec3 cor_bigode : source_color = vec3(0.353, 0.227, 0.133);
uniform vec3 cor_gola : source_color = vec3(0.937, 0.929, 0.902);

// Gola: onde começa (m abaixo do anel do pescoço) e a largura da faixa. A soma dos dois vai até
// uns 0.06; acima disso, aumente a caixa testada no fragment().
uniform float gola_topo = 0.003;
uniform float gola_largura = 0.030;
const float DETALHE_PELE = 0.478;  // medianas do mapa de detalhe junto da gola
const float DETALHE_PANO = 0.510;
// O anel de vértices da base do pescoço no hero.glb (repouso): todos na altura ANEL_Y. É simétrico,
// então basta a metade de x positivo, em (x, z), da frente para as costas.
const float ANEL_Y = 1.535;
const vec2 ANEL[10] = {
	vec2(0.0, 0.054), vec2(0.008, 0.055), vec2(0.034, 0.052), vec2(0.042, 0.025), vec2(0.050, 0.002),
	vec2(0.038, -0.031), vec2(0.038, -0.041), vec2(0.036, -0.045), vec2(0.031, -0.048), vec2(0.0, -0.059)
};

// Até onde vai o pano, na pose de repouso (m): a manga pela distância ao meio do corpo, a barra da calça pela altura
// (daí para baixo é perna de fora). Além disso, pele. Manga longa: valor grande; calça comprida: negativo.
uniform float manga = 9.0;
uniform float barra = -1.0;

// Corte de cabelo (scripts/cabelo.gd). O couro cabeludo é a região 1 do mapa, menos as sobrancelhas:
// quanto dela aparece como cabelo no alto e dos lados (0 = pele lisa, meio = raspado). A malha do cabelo
// vem somada à da cabeça e se reconhece pelo repouso.y marcado: x = claro/escuro, z = elástico do coque.
uniform float couro_alto : hint_range(0.0, 1.0) = 1.0;
uniform float couro_lados : hint_range(0.0, 1.0) = 1.0;
uniform vec3 cor_elastico : source_color = vec3(1.0, 0.310, 0.620);
const float MARCA_CABELO = 5.0;

// Tinta extra multiplicada em tudo (efeitos: dano, sombra de cena, morte). Branco = sem efeito.
uniform vec3 tinta : source_color = vec3(1.0);

uniform float aspereza_tecido : hint_range(0.0, 1.0) = 0.95;
uniform float aspereza_couro : hint_range(0.0, 1.0) = 0.72;
uniform float aspereza_pele : hint_range(0.0, 1.0) = 0.68;
uniform float aspereza_cabelo : hint_range(0.0, 1.0) = 0.8;
uniform float aspereza_metal : hint_range(0.0, 1.0) = 0.45;

varying vec3 repouso;


// Distância (m) até o anel do pescoço: negativa no pescoço (acima dele), positiva no tronco.
float ao_anel_do_pescoco(vec3 p) {
	vec2 q = vec2(abs(p.x), p.z);
	float menor = 1.0;
	for (int i = 0; i < 9; i++) {
		vec2 lado = ANEL[i + 1] - ANEL[i];
		vec2 ate = q - ANEL[i] - lado * clamp(dot(q - ANEL[i], lado) / dot(lado, lado), 0.0, 1.0);
		menor = min(menor, dot(ate, ate));
	}
	float d = sqrt(menor + (p.y - ANEL_Y) * (p.y - ANEL_Y));
	return p.y > ANEL_Y + 0.0007 ? -d : d;
}


void vertex() {
	repouso = CUSTOM0.xyz;
}


void fragment() {
	float detalhe = texture(textura_detalhe, UV).r;
	int regiao = int(texture(textura_regioes, UV).r * 255.0 / 16.0 + 0.5);
	// Tamanho de um pixel da tela sobre o corpo (m), para suavizar as bordas desenhadas aqui. As
	// derivadas ficam fora dos "if".
	float pixel_no_corpo = max(length(fwidth(repouso)) * 0.5, 0.0002);

	vec3 cor = cor_camisa;
	float aspereza = aspereza_tecido;
	float metalico = 0.0;
	if (regiao == 0) { cor = cor_pele; aspereza = aspereza_pele; }
	else if (regiao == 1) {
		cor = cor_cabelo;
		aspereza = aspereza_cabelo;
		if (repouso.y > MARCA_CABELO) {
			cor = mix(cor_cabelo, cor_elastico, step(0.5, repouso.z)) * repouso.x;
		}
		else if (repouso.y > 1.695 || repouso.z < 0.08) {   // fora das sobrancelhas
			float coberto = mix(couro_lados, couro_alto, smoothstep(1.690, 1.712, repouso.y));
			cor = mix(cor_pele, cor_cabelo, coberto);
			aspereza = mix(aspereza_pele, aspereza_cabelo, coberto);
			detalhe = mix(DETALHE_PELE, detalhe, 0.25 + 0.75 * coberto);   // careca não tem fios
		}
	}
	else if (regiao == 3) { cor = cor_calca; }
	else if (regiao == 4) { cor = cor_cinto; aspereza = aspereza_couro; }
	else if (regiao == 5) { cor = cor_sapato; aspereza = aspereza_couro; }
	else if (regiao == 6) { cor = cor_faixas; }
	else if (regiao == 7) { cor = cor_metal; aspereza = aspereza_metal; metalico = 0.6; }
	else if (regiao == 8) { cor = cor_barba; aspereza = aspereza_cabelo; }
	else if (regiao == 9) { cor = cor_queixo; aspereza = aspereza_cabelo; }
	else if (regiao == 10) { cor = cor_bigode; aspereza = aspereza_cabelo; }
	// A gola só existe em volta do pescoço: num ponto pintado de gola fora dessa faixa (uma face grande
	// da malha passando por cima dos pixels da gola no mapa), vale a camisa.
	else if (regiao == 11) { cor = repouso.y > 1.44 ? cor_gola : cor_camisa; }
	// Manga curta e bermuda: a borda lisa sai da posição, e uma costura escura marca a dobra do pano.
	float sobra = 1.0;
	if (regiao == 2) { sobra = manga - abs(repouso.x); }
	else if (regiao == 3 || regiao == 6) { sobra = repouso.y - barra; }
	if (sobra < 1.0 && repouso.y < MARCA_CABELO) {
		float no_braco = 1.0 - smoothstep(-pixel_no_corpo, pixel_no_corpo, sobra);
		cor *= 1.0 - 0.3 * (1.0 - smoothstep(0.004, 0.012, sobra));
		cor = mix(cor, cor_pele, no_braco);
		detalhe = mix(detalhe, mix(DETALHE_PELE, detalhe, 0.35), no_braco);   // sem as dobras do pano
		aspereza = mix(aspereza, aspereza_pele, no_braco);
	}

	// Em volta do pescoço, quem decide é a distância ao anel: pele, gola e camisa.
	if (repouso.y > 1.44 && repouso.y < MARCA_CABELO && abs(repouso.x) < 0.14 && (regiao == 0 || regiao == 2 || regiao == 11)) {
		float ao_anel = ao_anel_do_pescoco(repouso);
		float fim = gola_topo + gola_largura;
		float na_gola = smoothstep(gola_topo - pixel_no_corpo, gola_topo + pixel_no_corpo, ao_anel);
		float no_pano = smoothstep(fim - pixel_no_corpo, fim + pixel_no_corpo, ao_anel);
		// Junto das bordas o detalhe é liso, senão os pixels do mapa serrilham o contorno.
		float pele_perto = 1.0 - smoothstep(0.004, 0.012, gola_topo - ao_anel);
		float pano_perto = 1.0 - smoothstep(0.004, 0.012, ao_anel - fim);
		// Sombra fina na pele e a costura embaixo: dão espessura à gola.
		float d_pele = mix(detalhe, DETALHE_PELE, pele_perto) * (1.0 - 0.14 * (1.0 - smoothstep(0.0, 0.005, gola_topo - ao_anel)));
		float d_pano = mix(detalhe, DETALHE_PANO, pano_perto) * (1.0 - 0.3 * (1.0 - smoothstep(0.001, 0.006, ao_anel - fim)));
		// Dois sulcos de malha canelada ao longo da faixa.
		float canelado = 0.5 - 0.5 * cos((ao_anel - gola_topo) / max(gola_largura, 0.001) * 3.0 * TAU);
		float d_gola = 0.5 - 0.04 * canelado;
		vec3 pele = cor_pele * d_pele * 2.0;
		vec3 pano = cor_camisa * d_pano * 2.0;
		cor = mix(mix(pele, cor_gola * d_gola * 2.0, na_gola), pano, no_pano);
		detalhe = 0.5;   // o detalhe já entrou em cada material
		aspereza = mix(aspereza_pele, aspereza_tecido, na_gola);
	}

	vec3 albedo = cor * detalhe * 2.0;

	ALBEDO = albedo * tinta;
	ROUGHNESS = aspereza;
	METALLIC = metalico;
}
