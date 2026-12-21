shader_type spatial;
// A casca das edificações (LOD 1): paredes, coroamentos e telhados de um pedaço da cidade numa malha só, com um material
// só. Cada faixa de fachada (embasamento, pavimentos, coroamento) é um quad que sabe a sua malha de células; a textura
// "grade" diz que módulo há em cada célula, e o desenho dele vem do atlas feito no Blender. De perto, os mesmos módulos
// aparecem em 3D por cima (arq_modulo.gdshader), no mesmo lugar.
//   UV.x = id + 8192 · código (material, cor, desenho); UV.y = altura acima da soleira; UV2 = metros na superfície
//   CUSTOM0 = primeira célula (mod 2048, div 2048), colunas, margem; CUSTOM1 = largura da célula, y0, altura da linha, linhas
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
#include "res://shaders/arq_comum.gdshaderinc"

uniform sampler2D grade : filter_nearest, repeat_disable;
uniform int grade_larg = 1024;
uniform sampler2DArray modulos : filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 tabela[64];     // x = largura do módulo (m), y = 1 se estica
uniform vec4 estrutura = vec4(0.62, 0.60, 0.56, 1.0);

varying flat ivec4 cel;      // primeira célula, colunas, linhas, código
varying flat vec4 med;       // margem, largura, y0, altura
varying flat vec4 parede;
varying flat vec4 acab;
varying flat float uso;      // 0 = conservada
varying flat int vid;
varying vec3 xya;

void vertex() {
	int k = int(UV.x + 0.5);
	vid = k % 8192;
	int cod = k / 8192;
	if (PROJECTION_MATRIX[3][3] < 0.5) VERTEX.y -= max(0.0, UV.y - corte) * recolhida(vid);
	cel = ivec4(int(CUSTOM0.x + 0.5) + 2048 * int(CUSTOM0.y + 0.5), int(CUSTOM0.z + 0.5), int(CUSTOM1.w + 0.5), cod);
	med = vec4(CUSTOM0.w, CUSTOM1.xyz);
	parede = pal(vid, (cod >> 4) & 7);
	acab = pal(vid, 2);
	uso = 1.0 - pal(vid, 0).a;
	xya = vec3(UV2, UV.y);
}

void fragment() {
	vec2 q = xya.xy;
	float alt = xya.z;
	int mat = cel.w & 15;
	int des = cel.w >> 7;
	vec4 t = textura_de(mat, vec2(q.x, -q.y));
	vec4 bruto = textura_de(des == 5 ? 2 : 1, vec2(q.x, -q.y));
	float sid = float(vid) * 0.137;
	vec4 man = texture(ruido, q * vec2(0.055, 0.042) + sid);
	float esc = texture(ruido, vec2(q.x * 0.13 + sid, q.y * 0.035)).b;
	vec3 cor = parede.rgb * t.rgb;
	float brilho = t.a;
	bool vert = abs(NORMAL.y) >= 0.0 && cel.z > 0;
	float fy = (q.y - med.z) / max(med.w, 0.1);
	float f = fract(fy);
	float dy = fwidth(q.y) / max(med.w, 0.1);
	if (des == 1 && cel.z > 0) {                 // peitoril de outra cor
		float b = smoothstep(0.30 + dy, 0.30 - dy, f) + smoothstep(0.985 - dy, 0.985 + dy, f);
		cor = mix(cor, acab.rgb * t.rgb, clamp(b, 0.0, 1.0));
	} else if (des == 2) {                       // lajes e pilares de concreto à vista
		float dx = fwidth(q.x) / 3.1;
		float b = max(smoothstep(0.075 + dy, 0.075 - dy, f), smoothstep(0.455 - dx, 0.455 + dx, abs(fract(q.x / 3.1) - 0.5)));
		cor = mix(cor, estrutura.rgb * bruto.rgb, b);
	} else if (des == 3) {                       // rústica: fiadas de cantaria
		vec2 c = vec2(q.x / 1.2, q.y / 0.55);
		c.x += 0.5 * mod(floor(c.y), 2.0);
		vec2 d = min(fract(c), 1.0 - fract(c)) * vec2(1.2, 0.55);
		cor *= 1.0 - 0.45 * smoothstep(0.045, 0.015, min(d.x, d.y)) * smoothstep(0.10, 0.02, fwidth(q.y));
	} else if (des == 4) {                       // caneluras
		cor *= 1.0 - 0.09 * smoothstep(0.30, 0.42, abs(fract(q.x / 0.42) - 0.5)) * smoothstep(0.16, 0.04, fwidth(q.x));
	} else if (des == 5) {                       // pintura que não chegou ao fim: tijolo à vista
		float ate = 1.5 + 3.4 * texture(ruido, vec2(q.x * 0.03 + sid, sid)).r + (man.a - 0.5) * 0.12;
		float b = smoothstep(ate, ate + 0.05, fract(fy + 0.001) * med.w + (cel.z > 1 ? floor(fy) * 1.3 : 0.0));
		b = max(b, smoothstep(0.66, 0.70, man.r + 0.1 * uso));
		cor = mix(cor, vec3(0.66, 0.42, 0.30) * bruto.rgb, b);
	} else if (des == 6) {                       // frisos por andar
		float b = 0.0;
		for (int k = 0; k < 3; k++) { float d = abs(f - 0.05 - 0.055 * float(k)); b = max(b, smoothstep(0.016 + dy, 0.016, d)); }
		cor = mix(cor, acab.rgb * t.rgb, b);
	} else if (des == 7) {                       // barrado
		float w = fwidth(alt);
		cor = mix(cor, acab.rgb * t.rgb, smoothstep(1.1 + w, 1.1 - w, alt));
	}
	// Desgaste: escorridos, manchas e a umidade do pé da parede; mais forte onde a conservação é pior.
	cor *= 1.0 - uso * (0.15 * smoothstep(0.45, 0.95, esc) + 0.20 * smoothstep(0.48, 0.80, man.g));
	float pe = smoothstep(1.5, -0.1, alt + (man.r - 0.5) * 1.4);
	cor *= 1.0 - pe * (0.10 + 0.22 * uso);
	vec3 luz = vec3(0.0);
	float rug = mix(0.96, 0.45, brilho);
	float esp = 0.12 + 0.35 * brilho;

	float fx = (q.x - med.x) / max(med.y, 0.1);
	int cx = int(floor(fx));
	int cy = int(floor(fy));
	if (cel.y > 0 && cx >= 0 && cx < cel.y && cy >= 0 && cy < cel.z) {
		int i = cel.x + cy * cel.y + cx;
		ivec2 g = ivec2(texelFetch(grade, ivec2(i % grade_larg, i / grade_larg), 0).rg * 255.0 + 0.5);
		if (g.x < 64) {
			float larg = tabela[g.x].y > 0.5 ? med.y : min(med.y, tabela[g.x].x);
			float u = (fract(fx) - 0.5) * med.y / larg + 0.5;
			if (u > 0.0 && u < 1.0) {
				vec4 a = textureGrad(modulos, vec3(u, 1.0 - f, float(g.x)), vec2(dFdx(q.x) / larg, -dFdx(q.y) / med.w), vec2(dFdy(q.x) / larg, -dFdy(q.y) / med.w));
				int tr = g.y >> 6;
				float raspao = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
				cor = a.r * vidro(float(g.y & 63) / 63.0) + a.g * pal(vid, TRIO_E[tr]).rgb + a.b * pal(vid, TRIO_A[tr]).rgb * mix(vec3(1.0), t.rgb, 0.5) + (1.0 - a.a) * cor;
				luz = a.r * ceu_no_vidro(float(g.y & 63) / 63.0, raspao);
				rug = mix(rug, 0.14, a.r);
				esp = mix(esp, 0.6, a.r);
			}
		}
	}
	ALBEDO = cor;
	EMISSION = cor * REBATE + luz;
	ROUGHNESS = rug;
	SPECULAR = esp;
}
