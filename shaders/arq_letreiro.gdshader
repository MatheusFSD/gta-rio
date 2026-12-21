shader_type spatial;
// Letreiros pintados: o texto (40, em assets/arquitetura/atlases/letreiros.png) sobre a placa da loja ou direto na
// empena. INSTANCE_CUSTOM = id (mod 128, div 128), altura do pé, índice do texto (+ 64 se é na empena).
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
#include "res://shaders/arq_comum.gdshaderinc"

uniform sampler2D letras : filter_linear_mipmap_anisotropic, repeat_disable;
uniform float some = 95.0;
varying flat vec3 fundo;
varying flat vec3 tinta;
varying flat vec2 quadro;

void vertex() {
	int id = int(INSTANCE_CUSTOM.x + 0.5) + 128 * int(INSTANCE_CUSTOM.y + 0.5);
	int g = int(INSTANCE_CUSTOM.w + 0.5);
	bool empena = g >= 64;
	int k = g % 64;
	quadro = vec2(float(k % 2), float(k / 2));
	fundo = pal(id, 5).rgb;
	float lum = dot(fundo, vec3(0.3, 0.6, 0.1));
	tinta = lum < 0.44 ? vec3(0.90, 0.86, 0.74) : (id % 3 == 0 ? vec3(0.50, 0.14, 0.11) : (id % 3 == 1 ? vec3(0.14, 0.22, 0.38) : vec3(0.15, 0.15, 0.14)));
	if (empena) fundo = mix(fundo, pal(id, 0).rgb, 0.35);
	if (PROJECTION_MATRIX[3][3] < 0.5) {
		float d = distance((MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz, CAMERA_POSITION_WORLD);
		if (d > some * (empena ? 3.0 : 1.0)) VERTEX = vec3(0.0);
		float esc = length(MODEL_MATRIX[1].xyz);
		VERTEX.y -= max(0.0, INSTANCE_CUSTOM.z + VERTEX.y * esc - corte) * recolhida(id) / max(esc, 0.01);
	}
}

void fragment() {
	vec2 uv = (quadro + vec2(clamp(UV.x + 0.5, 0.004, 0.996), clamp(UV.y, 0.02, 0.98))) / vec2(2.0, 20.0);
	vec2 l = texture(letras, uv).rg;
	vec3 c = mix(fundo, tinta * 0.55, l.g * 0.75);
	ALBEDO = mix(c, tinta, l.r) * (0.88 + 0.24 * texture(ruido, UV * 0.8).r);
	EMISSION = ALBEDO * REBATE;
	ROUGHNESS = 0.6;
	SPECULAR = 0.3;
}
