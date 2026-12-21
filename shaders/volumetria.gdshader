shader_type spatial;
// As edificações da maquete: cor quase branca por vértice, o pé da parede um pouco mais escuro. UV.x é o id da
// edificação e UV.y a altura acima da soleira. A textura "ocultos" (um texel por edificação, escrita por city_world.gd)
// diz quanto a edificação está recolhida: 1 = baixa até CORTE, para não tapar o herói. A sombra dela continua inteira.
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D ocultos : filter_nearest, repeat_disable, hint_default_black;
uniform float corte = 1.1;
varying float alt;

void vertex() {
	int id = int(UV.x + 0.5);
	float oc = texelFetch(ocultos, ivec2(id % 128, id / 128), 0).r;
	// Projeção ortogonal = passe de sombra do sol: ali o volume fica inteiro.
	if (PROJECTION_MATRIX[3][3] < 0.5) VERTEX.y -= max(0.0, UV.y - corte) * oc;
	alt = UV.y;
}

void fragment() {
	float pe = smoothstep(-0.2, 3.0, alt);
	ALBEDO = COLOR.rgb * mix(0.8, 1.0, pe);
	ROUGHNESS = 0.92;
	SPECULAR = 0.2;
}
