shader_type spatial;
// LOD 2: a edificação vista de longe, um quad por face com a cor média da fachada (parede, vidros, esquadrias) por vértice.
render_mode cull_back, diffuse_lambert, specular_disabled;
uniform sampler2D ocultos : filter_nearest, repeat_disable, hint_default_black;

void vertex() {
	int id = int(UV.x + 0.5);
	if (PROJECTION_MATRIX[3][3] < 0.5) VERTEX.y -= max(0.0, UV.y - 1.1) * texelFetch(ocultos, ivec2(id % 128, id / 128), 0).r;
}

void fragment() {
	ALBEDO = COLOR.rgb * 0.83;
	EMISSION = ALBEDO * 0.10;
	ROUGHNESS = 0.95;
}
