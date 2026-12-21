shader_type spatial;
// Mancha de sangue no chão (CombatEffects, numa MultiMesh de quads deitados). Veio do "Street of Rage"
// (asfalto à noite) e foi ajustada aqui para o vinil claro de dia. Substitui o leque de
// 10 triângulos, que deixava toda mancha com o mesmo polígono. Aqui cada uma tem a sua forma:
//   - borda orgânica (soma de ondas com fase sorteada pela semente), sem serrilhado;
//   - beira mais escura e fosca (sangue secando) e miolo brilhante (molhado, reflete o céu);
//   - nas poças grandes, respingos-satélite em volta.
//
//   COLOR            cor (sRGB, convertida aqui)
//   INSTANCE_CUSTOM  x = semente, y = 1 com respingos / 0 sem, z = quanto a borda é recortada (0..1)
//   escala do transform: a borda média fica a 0,3 da escala (o CombatEffects usa ESCALA_MANCHA).
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled, specular_schlick_ggx;

// 1,6 no Street of Rage; com o sol daqui, o vermelho estourava em rosa.
uniform float clareia = 1.05;
// Menisco: a borda da poça é arredondada e pega o sol só do lado dele. rumo_sol = de onde vem a luz (xz).
uniform vec2 rumo_sol = vec2(0.6, 0.8);
uniform float menisco = 0.5;

varying vec2 local;
// flat: a semente passa por um sin() enorme em sorteio(); interpolada, o erro mínimo viraria chuvisco.
varying flat vec4 dados;
varying vec3 cor;
varying vec2 no_mundo;   // do centro da mancha ao ponto, nos eixos do mundo


float sorteio(float n) {
	return fract(sin(n * 12.9898) * 43758.5453);
}


void vertex() {
	local = VERTEX.xz * 2.0;
	dados = INSTANCE_CUSTOM;
	no_mundo = (mat3(MODEL_MATRIX) * VERTEX).xz;
	cor = pow(COLOR.rgb, vec3(2.2)) * clareia;
}


void fragment() {
	vec2 p = local;
	float r = length(p);
	float a = atan(p.y, p.x);
	float s = dados.x;
	float borda = 0.6 + dados.z * (0.09 * sin(a * 3.0 + s) + 0.06 * sin(a * 5.0 + s * 1.7) + 0.035 * sin(a * 11.0 + s * 2.9));
	float aa = fwidth(r) * 1.2 + 0.004;
	float mancha = 1.0 - smoothstep(borda - aa, borda + aa, r);

	float satelite = 0.0;
	if (dados.y > 0.5) {
		for (int i = 0; i < 7; i++) {
			float fi = float(i);
			float ang = sorteio(s + fi * 3.1) * TAU;
			float dist = mix(0.7, 0.9, sorteio(s + fi * 7.3));
			float raio = mix(0.03, 0.075, sorteio(s + fi * 1.9));
			vec2 c = vec2(cos(ang), sin(ang)) * dist;
			satelite = max(satelite, 1.0 - smoothstep(raio - aa, raio + aa, length(p - c)));
		}
	}
	float forma = max(mancha, satelite);
	if (forma < 0.01) {
		discard;
	}
	float beira = smoothstep(borda - 0.16, borda, r) * mancha;
	ALBEDO = mix(cor, cor * 0.55, beira);
	ROUGHNESS = mix(0.06, 0.4, beira);
	// Baixo: o céu do jogo já entra no reflexo, e muito dele pinta o sangue de azul.
	SPECULAR = 0.22;
	// Um fio de brilho próprio: na sombra, a poça não vira um buraco preto.
	EMISSION = cor * 0.3 * (1.0 - 0.5 * beira);
	// Opaca: sobre o vinil claro, qualquer transparência puxa o vermelho para o roxo.
	float faixa = smoothstep(borda - 0.17, borda - 0.11, r) * (1.0 - smoothstep(borda - 0.11, borda - 0.05, r));
	float lado = smoothstep(0.35, 1.0, dot(normalize(no_mundo + vec2(1e-5)), normalize(rumo_sol)));
	EMISSION += vec3(1.0, 0.72, 0.68) * faixa * lado * menisco;
	ALPHA = forma;
}
