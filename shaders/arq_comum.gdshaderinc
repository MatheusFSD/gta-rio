// Arquitetura (Etapa 3): o que a casca, os módulos, os letreiros e os marcos têm em comum. A paleta tem 8 cores por edificação
// (materiais.gd), em sRGB: o Compatibility ilumina e mostra direto nesse espaço; "ocultos" é a edificação recolhida para não tapar o herói.
uniform sampler2D ocultos : filter_nearest, repeat_disable, hint_default_black;
uniform sampler2D paleta : filter_nearest, repeat_disable;
uniform sampler2DArray materiais : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ruido : filter_linear_mipmap, repeat_enable;
uniform float corte = 1.1;
const float ESCALA[16] = { 3.0, 2.4, 1.6, 1.2, 0.8, 2.4, 1.6, 1.77, 1.2, 1.5, 4.0, 1.2, 1.6, 1.5, 1.6, 3.0 };
// Quanto da textura aparece em cada material (as lajes e os rebocos são discretos; cantaria, telha e azulejo, não).
const float FORCA[16] = { 0.55, 0.5, 0.75, 0.8, 0.8, 0.75, 0.85, 0.8, 0.7, 0.75, 0.32, 0.9, 0.75, 0.6, 0.75, 0.5 };
// A luz que a rua devolve às fachadas: sem ela a face na sombra vira um buraco preto.
const vec3 REBATE = vec3(0.10, 0.102, 0.110);
const float CLARO = 0.83;      // nenhuma parede ao sol chega ao branco (o mesmo valor em arq_longe)
const int TRIO_E[4] = { 3, 3, 6, 3 };
const int TRIO_A[4] = { 2, 5, 2, 0 };

vec4 pal(int id, int k) {
	vec4 c = texelFetch(paleta, ivec2((id % 64) * 8 + k, id / 64), 0);
	return vec4(c.rgb * CLARO, c.a);
}

float recolhida(int id) {
	return texelFetch(ocultos, ivec2(id % 128, id / 128), 0).r;
}

// rgb: razão entre a cor do ponto e a cor média; a: brilho.
vec4 textura_de(int m, vec2 metros) {
	vec4 t = texture(materiais, vec3(metros / ESCALA[m], float(m)));
	t.rgb *= 2.0;
	return vec4(mix(vec3(1.0), t.rgb, FORCA[m]), t.a);
}

// O vidro, sem interior: escuro de frente, com o céu de raspão; umas janelas têm cortina (por sorteio).
vec3 vidro(float sorte) {
	vec3 c = vec3(0.152, 0.190, 0.215);
	c = mix(c, vec3(0.584, 0.552, 0.485), step(0.62, sorte) * 0.38);
	c = mix(c, vec3(0.396, 0.449, 0.461), step(sorte, 0.16) * 0.55);
	return c;
}

// O céu no vidro não depende do sol bater na fachada: é luz que se soma.
vec3 ceu_no_vidro(float sorte, float raspao) {
	return vec3(0.34, 0.45, 0.54) * (0.07 + 0.07 * sorte + 0.55 * raspao);
}
