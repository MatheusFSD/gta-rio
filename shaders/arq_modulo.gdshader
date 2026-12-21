shader_type spatial;
// Os componentes 3D (LOD 0), repetidos por MultiMesh: UV2 = parte (0 escuro, 1 vidro, 2 esquadria,
// 3 acabamento) e oclusão, sobre a paleta da edificação. Perto do limite de distância o relevo encolhe até a parede, onde a casca já
// tem o mesmo desenho: não há salto na troca. INSTANCE_CUSTOM = id (mod 128, div 128), altura do pé, trio · 64 + sorteio.
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
#include "res://shaders/arq_comum.gdshaderinc"

uniform float some = 60.0;       // m: onde o componente termina
uniform float encolhe = 1.0;     // 1 = o relevo vai para a parede; 0 = a peça inteira diminui (as do telhado)

varying flat vec3 c_esq;
varying flat vec3 c_acab;
varying flat float sorte;
varying flat int parte;

void vertex() {
	int id = int(INSTANCE_CUSTOM.x + 0.5) + 128 * int(INSTANCE_CUSTOM.y + 0.5);
	int g = int(INSTANCE_CUSTOM.w + 0.5);
	c_esq = pal(id, TRIO_E[(g >> 6) & 3]).rgb;
	c_acab = pal(id, TRIO_A[(g >> 6) & 3]).rgb;
	sorte = float(g & 63) / 63.0;
	parte = int(UV2.x + 0.5);
	if (PROJECTION_MATRIX[3][3] < 0.5) {
		float d = distance((MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz, CAMERA_POSITION_WORLD);
		float k = clamp((some - d) / (some * 0.18), 0.0, 1.0);
		if (encolhe > 0.5) {
			VERTEX.z *= k;
			if (k <= 0.0) VERTEX = vec3(0.0);
		} else VERTEX *= k;
		float esc = length(MODEL_MATRIX[1].xyz);
		float alt = INSTANCE_CUSTOM.z + VERTEX.y * esc;
		VERTEX.y -= max(0.0, alt - corte) * recolhida(id) / max(esc, 0.01);
	}
}

void fragment() {
	float raspao = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	float grao = 0.86 + 0.28 * texture(ruido, UV * 0.37 + sorte).r;
	vec3 c = parte == 1 ? vidro(sorte) : (parte == 2 ? c_esq * grao : (parte == 3 ? c_acab * grao : vec3(0.10, 0.095, 0.09)));
	ALBEDO = c * UV2.y;
	EMISSION = (c * REBATE + (parte == 1 ? ceu_no_vidro(sorte, raspao) : vec3(0.0))) * UV2.y;
	ROUGHNESS = parte == 1 ? 0.12 : 0.85;
	SPECULAR = parte == 1 ? 0.6 : 0.25;
}
