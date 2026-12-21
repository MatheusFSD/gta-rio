shader_type spatial;
// Os marcos modelados no Blender (art/blender/arquitetura_marcos.py): cor por vértice em sRGB (o Compatibility a entrega
// linear), A = (camada do material + 0,5) / 16, UV em metros. id: a edificação da volumetria que ele veste.
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
#include "res://shaders/arq_comum.gdshaderinc"

uniform int id = 0;
varying flat float mat_f;
varying float alt;

void vertex() {
	mat_f = floor(COLOR.a * 16.0);
	alt = VERTEX.y;
	if (PROJECTION_MATRIX[3][3] < 0.5) VERTEX.y -= max(0.0, VERTEX.y - corte) * recolhida(id);
}

void fragment() {
	int m = clamp(int(mat_f + 0.5), 0, 15);
	vec4 t = textura_de(m, UV);
	vec4 man = texture(ruido, UV * vec2(0.05, 0.04));
	float esc = texture(ruido, vec2(UV.x * 0.2, UV.y * 0.03)).b;
	vec3 c = COLOR.rgb * 0.82 * t.rgb;
	float vid = m == 15 && COLOR.b > COLOR.r ? 1.0 : 0.0;
	c *= 1.0 - (1.0 - vid) * (0.16 * smoothstep(0.55, 0.88, esc) + 0.10 * smoothstep(0.5, 0.8, man.g) + 0.18 * smoothstep(1.4, 0.0, alt + man.r));
	float raspao = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = mix(c, vec3(0.42, 0.52, 0.60), vid * (0.06 + 0.5 * raspao));
	EMISSION = ALBEDO * REBATE;
	ROUGHNESS = mix(mix(0.95, 0.5, t.a), 0.14, vid);
	SPECULAR = 0.2 + 0.4 * vid;
}
