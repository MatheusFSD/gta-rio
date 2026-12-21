shader_type spatial;
// Terreno, vias e obras do mapa V3: a cor vem por vértice (sRGB; o Godot a converte para linear) e o shader só
// acrescenta um grão de ruído de valor em espaço de mundo (asfalto, terra, grama não ficam chapados) e a
// rugosidade. Sem texturas: o mapa inteiro é uma família de malhas com cor por vértice.
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform float grao : hint_range(0.0, 0.3) = 0.07;
uniform float escala_grao = 0.9;
uniform float rugosidade : hint_range(0.0, 1.0) = 0.93;

varying vec3 mundo;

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

void vertex() {
	mundo = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float n = ruido(mundo.xz * escala_grao) * 0.6 + ruido(mundo.xz * escala_grao * 4.3) * 0.4;
	float m = ruido(mundo.xz * 0.045);
	ALBEDO = COLOR.rgb * (1.0 + grao * (n - 0.5) * 2.0) * (0.96 + 0.08 * m);
	ROUGHNESS = rugosidade;
	SPECULAR = 0.25;
}
