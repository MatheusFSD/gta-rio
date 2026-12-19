shader_type spatial;
// Modelos do Blender (casas, barracos, casebres): cada material virou uma célula de 64 x 64 px num atlas
// só, para a malha inteira ser uma superfície (uma chamada de desenho). UV repete a textura em
// coordenadas do mundo; UV2 diz qual célula (coluna, linha a partir de cima); o alfa é a rugosidade.
// Ver make_atlas em art/blender/kit.py.
uniform sampler2D atlas : source_color, filter_nearest_mipmap, repeat_disable;
uniform float cells = 4.0;

void fragment() {
	vec2 cell = floor(UV2 + vec2(0.5));
	vec2 inset = vec2(0.5 / 64.0);
	vec2 f = clamp(fract(UV), inset, vec2(1.0) - inset);
	// Derivadas do UV contínuo: sem o salto do fract, a borda da repetição não pega o mipmap errado.
	vec4 c = textureGrad(atlas, (cell + f) / cells, dFdx(UV) / cells, dFdy(UV) / cells);
	ALBEDO = c.rgb;
	ROUGHNESS = c.a;
}
