shader_type spatial;
// Gota de sangue em voo (CombatEffects, numa MultiMesh): um quad virado para a câmera, esticado na
// direção em que a gota anda na tela. Cabeça redonda na frente, cauda afinando atrás e um ponto de
// brilho molhado. Substitui os cubinhos de antes. Veio do "Street of Rage".
//
//   INSTANCE_CUSTOM  xyz = velocidade no mundo (m/s), w = idade / vida (0..1)
//   escala do transform = raio da gota (m)
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec3 cor_escura : source_color = vec3(0.478, 0.024, 0.071);
uniform vec3 cor_viva : source_color = vec3(0.70, 0.05, 0.10);
uniform float estica_por_velocidade = 0.32;
uniform float estica_max = 3.4;
// Raio da gota desenhada = 0,4 × escala_quad × escala do transform (com 1,8: 0,72 da escala).
uniform float escala_quad = 1.8;

varying vec2 local;
varying float vida;


void vertex() {
	vec3 centro = (VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0)).xyz;
	float tam = length(MODEL_MATRIX[0].xyz) * escala_quad;
	vec2 v_tela = (VIEW_MATRIX * vec4(INSTANCE_CUSTOM.xyz, 0.0)).xy;
	float rapidez = length(v_tela);
	vec2 eixo = rapidez > 0.01 ? v_tela / rapidez : vec2(0.0, -1.0);
	float estica = 1.0 + min(rapidez * estica_por_velocidade, estica_max - 1.0);
	// Eixos do quad no espaço da câmera: x ao longo da velocidade (esticado), y de lado.
	MODELVIEW_MATRIX = mat4(vec4(vec3(eixo, 0.0) * tam * estica, 0.0), vec4(vec3(-eixo.y, eixo.x, 0.0) * tam, 0.0),
		vec4(0.0, 0.0, tam, 0.0), vec4(centro, 1.0));
	local = VERTEX.xy * 2.0;
	vida = INSTANCE_CUSTOM.w;
}


void fragment() {
	vec2 p = local;
	// A cauda (x < 0) afina; a cabeça (x > 0) é redonda.
	float largura = mix(0.22, 1.0, smoothstep(-1.0, 0.35, p.x));
	float d = length(vec2(p.x, p.y / max(largura, 0.05)));
	float aa = max(fwidth(d), 0.02);
	float forma = 1.0 - smoothstep(0.8 - aa, 0.8 + aa, d);
	vec3 cor = mix(cor_escura, cor_viva, smoothstep(-0.6, 0.5, p.x));
	float brilho = 1.0 - smoothstep(0.0, 0.3, length(p - vec2(0.32, 0.28)));
	cor += vec3(0.9, 0.6, 0.5) * brilho * 0.45;
	ALBEDO = cor;
	ALPHA = forma * (1.0 - smoothstep(0.8, 1.0, vida));
}
