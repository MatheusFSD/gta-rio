shader_type spatial;
// Terreno, vias e obras do mapa V3: a cor vem por vértice (sRGB; o Godot a converte para linear) e o shader só
// acrescenta um grão de ruído de valor em espaço de mundo (asfalto, terra, grama não ficam chapados) e a
// rugosidade. Sem texturas: o mapa inteiro é uma família de malhas com cor por vértice.
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform float grao : hint_range(0.0, 0.3) = 0.07;
uniform float escala_grao = 0.9;
uniform float rugosidade : hint_range(0.0, 1.0) = 0.93;

// O chão dos lotes (só no material do terreno): 1 m por texel, vermelho = classe (scripts/city/volumetria/gerador.gd).
uniform sampler2D solo : filter_nearest, repeat_disable, hint_default_black;
uniform vec2 solo_tam = vec2(0.0);
const vec3 CORES[9] = { vec3(0.0), vec3(0.37, 0.47, 0.25), vec3(0.49, 0.475, 0.44), vec3(0.47, 0.375, 0.27), vec3(0.60, 0.57, 0.50),
	vec3(0.34, 0.345, 0.35), vec3(0.62, 0.55, 0.39), vec3(0.57, 0.545, 0.49), vec3(0.42, 0.47, 0.27) };

varying vec3 mundo;
varying float plano;

// Hash sem seno (estável com coordenadas de mundo grandes: sin() de argumentos ~10^6 varia entre drivers).
float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float ruido(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

int classe(ivec2 t) {
	return int(texelFetch(solo, clamp(t, ivec2(0), ivec2(solo_tam) - 1), 0).r * 255.0 + 0.5);
}

// A classe que mais pesa entre os 4 texels em volta (pesos bilineares): a divisa sai reta na diagonal, sem degraus.
int classe_em(vec2 p) {
	vec2 q = p - 0.5;
	ivec2 i = ivec2(floor(q));
	vec2 f = fract(q);
	int c[4] = { classe(i), classe(i + ivec2(1, 0)), classe(i + ivec2(0, 1)), classe(i + ivec2(1, 1)) };
	float w[4] = { (1.0 - f.x) * (1.0 - f.y), f.x * (1.0 - f.y), (1.0 - f.x) * f.y, f.x * f.y };
	int m = c[0];
	float pm = -1.0;
	for (int a = 0; a < 4; a++) {
		float s = 0.0;
		for (int b = 0; b < 4; b++) if (c[b] == c[a]) s += w[b];
		if (s > pm) { pm = s; m = c[a]; }
	}
	return m;
}

// O paredão dos morros: granito com manchas de água escorrida (escuras, na vertical), veios quase na horizontal, manchas
// claras e tufos de mato onde a pedra segura terra. Só no terreno e só na encosta (a cor por vértice é uma só).
vec3 rocha(vec3 base, vec3 p, float n) {
	float ao_longo = p.x + p.z * 0.73;
	float torto = ruido(p.xz * 0.05) * 5.0 + ruido(p.xz * 0.21) * 1.4;
	float escorrido = ruido(vec2(ao_longo * 0.30 + torto * 0.25, p.y * 0.035)) * 0.6 + ruido(vec2(ao_longo * 0.95, p.y * 0.09 + 7.0)) * 0.4;
	float veio = ruido(vec2((p.y + torto) * 0.42, ao_longo * 0.02)) * 0.65 + ruido(vec2((p.y + torto * 0.6) * 1.35, ao_longo * 0.05 + 3.0)) * 0.35;
	float mancha = ruido(p.xz * 0.028 + p.y * 0.011);
	vec3 c = mix(vec3(0.335, 0.318, 0.292), vec3(0.420, 0.394, 0.352), smoothstep(0.25, 0.8, veio));
	c = mix(c, vec3(0.43, 0.41, 0.38), smoothstep(0.62, 0.85, mancha) * 0.5);
	c = mix(c, vec3(0.27, 0.19, 0.13), smoothstep(0.66, 0.9, 1.0 - mancha) * 0.3);
	c *= mix(0.80, 1.06, smoothstep(0.26, 0.66, escorrido));
	float fenda = smoothstep(0.055, 0.0, abs(ruido(vec2(ao_longo * 0.11 + torto * 0.12, p.y * 0.055 + 11.0)) - 0.5));
	c *= 1.0 - 0.26 * fenda;
	float mato = ruido(p.xz * 0.16 + p.y * 0.07) * 0.55 + ruido(vec2(ao_longo, p.y) * 0.5) * 0.45;
	c = mix(c, vec3(0.080, 0.130, 0.048) * (0.75 + 0.6 * n), 0.85 * smoothstep(0.58, 0.74, mato + 0.16 * (plano - 0.45)));
	return mix(c, base, 0.18);
}

void vertex() {
	mundo = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	plano = NORMAL.y;
}

void fragment() {
	float n = ruido(mundo.xz * escala_grao) * 0.6 + ruido(mundo.xz * escala_grao * 4.3) * 0.4;
	float m = ruido(mundo.xz * 0.045);
	vec3 cor = COLOR.rgb;
	if (solo_tam.x > 0.0) {
		// A divisa ondula um pouco (senão se vê a escada de 1 m dos texels); na encosta (rocha) o terreno fica como está.
		vec2 torto = vec2(ruido(mundo.xz * 0.8), ruido(mundo.xz * 0.8 + 37.0)) - 0.5;
		int k = classe_em(mundo.xz + torto * 0.6);
		float pedra = 1.0 - smoothstep(0.60, 0.80, plano + (n - 0.5) * 0.12);
		if (pedra > 0.0 && mundo.y > 3.0) cor = mix(cor, rocha(cor, mundo, n), pedra);
		if (k > 0 && k < 9) cor = mix(cor, CORES[k] * (0.92 + 0.16 * m), smoothstep(0.62, 0.8, plano) * 0.92);
	}
	ALBEDO = cor * (1.0 + grao * (n - 0.5) * 2.0) * (0.96 + 0.08 * m);
	ROUGHNESS = rugosidade;
	SPECULAR = 0.25;
}
