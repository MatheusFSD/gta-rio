shader_type spatial;
// Água do mapa V3. Ondas de Gerstner (soma de 4 trens) no vértice:
//   x += Σ Q·A·Dx·cos(k·D·x - ω t),  y += Σ A·sin(k·D·x - ω t),  k = 2π/λ, ω = √(g k)
// A amplitude vem do campo da costa (textura `campo`, 8 m por texel sobre o mapa):
//   R: distância à costa (0 na linha d'água .. 1 a 120 m), G: fator oceano (0 baía ao norte .. 1 oceano ao sul),
//   B: 1 dentro da lagoa. Fora da textura é oceano aberto. Perto da costa a onda morre e aparece a espuma.
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D campo : filter_linear, repeat_disable;
uniform vec2 tamanho = vec2(3000.0, 2000.0);
uniform vec3 cor_oceano : source_color = vec3(0.16, 0.36, 0.46);
uniform vec3 cor_baia : source_color = vec3(0.21, 0.40, 0.42);
uniform vec3 cor_raso : source_color = vec3(0.24, 0.50, 0.52);
uniform vec3 cor_lagoa : source_color = vec3(0.24, 0.45, 0.50);
uniform float amp_oceano = 0.35;
uniform float amp_baia = 0.12;
uniform float amp_lagoa = 0.03;
uniform float lagoa_malha = 0.0;   // 1 na malha da lagoa (espelho próprio, nível .8)

varying vec3 mundo;
varying float costa;
varying float oceano;
varying float lagoa;

vec4 amostra(vec2 xz) {
	vec2 uv = xz / tamanho;
	vec4 c = texture(campo, uv);
	float fora = step(uv.x, 0.0) + step(1.0, uv.x) + step(uv.y, 0.0) + step(1.0, uv.y);
	if (fora > 0.0) c = vec4(1.0, 0.0, 0.0, 1.0);
	// O fator oceano sai da posição (a baía é o norte), dentro e fora do mapa: sem costura na borda.
	c.g = smoothstep(800.0, 1400.0, xz.y);
	return c;
}

vec3 gerstner(vec2 xz, vec2 dir, float lambda, float amp, float q, float t, inout vec3 nrm) {
	float k = 6.28318 / lambda;
	float w = sqrt(9.8 * k);
	vec2 d = normalize(dir);
	float f = k * dot(d, xz) - w * t;
	float c = cos(f);
	float s = sin(f);
	nrm.x -= d.x * k * amp * c;
	nrm.z -= d.y * k * amp * c;
	nrm.y -= q * k * amp * s;
	return vec3(q * amp * d.x * c, amp * s, q * amp * d.y * c);
}

void vertex() {
	mundo = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec4 c = amostra(mundo.xz);
	costa = c.r;
	oceano = c.g;
	lagoa = max(c.b, lagoa_malha);
	float amp = mix(mix(amp_baia, amp_oceano, oceano), amp_lagoa, lagoa) * smoothstep(0.0, 0.5, costa);
	vec3 n = vec3(0.0, 1.0, 0.0);
	vec3 dsp = vec3(0.0);
	float t = TIME;
	dsp += gerstner(mundo.xz, vec2(0.2, 1.0), 64.0, amp, 0.55, t, n);
	dsp += gerstner(mundo.xz, vec2(-0.5, 0.8), 41.0, amp * 0.55, 0.5, t * 1.07, n);
	dsp += gerstner(mundo.xz, vec2(0.9, 0.4), 29.0, amp * 0.35, 0.45, t * 0.93, n);
	dsp += gerstner(mundo.xz, vec2(-0.8, -0.3), 37.0, amp * 0.25, 0.4, t * 1.11, n);
	VERTEX += dsp;
	mundo += dsp;
	NORMAL = normalize(n);
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float ruido(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

void fragment() {
	vec3 funda = mix(mix(cor_baia, cor_oceano, oceano), cor_lagoa, lagoa);
	vec3 cor = mix(cor_raso, funda, smoothstep(0.0, 0.14, costa));
	// Ondulação fina (normal) e espuma na arrebentação, que corre com o tempo.
	float t = TIME;
	float r1 = ruido(mundo.xz * 0.35 + vec2(t * 0.21, t * 0.13));
	float r2 = ruido(mundo.xz * 0.9 - vec2(t * 0.17, t * 0.29));
	NORMAL = normalize(NORMAL + vec3((r1 - 0.5) * 0.18, 0.0, (r2 - 0.5) * 0.18));
	float faixa = 1.0 - smoothstep(0.0, 0.045 * (1.0 - lagoa) + 0.015, costa);
	float espuma = faixa * smoothstep(0.35, 0.75, r1 * 0.6 + r2 * 0.4 + 0.25 * sin(costa * 90.0 - t * 1.6));
	espuma *= mix(0.5, 1.0, oceano) * (1.0 - lagoa * 0.8);
	ALBEDO = mix(cor, vec3(0.92, 0.95, 0.95), espuma);
	ROUGHNESS = mix(mix(0.22, 0.38, lagoa), 0.6, espuma);
	SPECULAR = 0.4;
	METALLIC = 0.0;
}
