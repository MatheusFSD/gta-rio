shader_type spatial;
// Box buildings: stucco colour with a procedural grid of windows on the walls, darker roofs,
// a shop band on the ground floor. Works on any BoxMesh because it reads world position.
// vertex_color: a malha traz a cor da fachada por vértice (já em linear) em vez do uniform base_color, e o alfa 0 do
// vértice marca peça lisa, de cor chapada (a caixa-d'água): é como a ilha junta os prédios de uma quadra numa malha só.
uniform vec4 base_color : source_color = vec4(0.95, 0.85, 0.7, 1.0);
uniform vec4 glass_color : source_color = vec4(0.16, 0.22, 0.28, 1.0);
uniform float floor_height = 3.0;
uniform float bay_width = 2.4;
uniform bool vertex_color = false;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 color = vertex_color ? COLOR.rgb : base_color.rgb;
	bool plain = vertex_color && COLOR.a < 0.5;
	if (plain) {
		// flat colour: a rooftop tank, say
	} else if (abs(world_normal.y) < 0.5) {
		float u = abs(world_normal.x) > 0.5 ? world_pos.z : world_pos.x;
		float v = world_pos.y;
		float bay = fract(u / bay_width);
		float level = fract(v / floor_height);
		if (v < floor_height) {
			// Ground floor: a darker band with wide shop windows.
			color *= 0.78;
			if (bay > 0.12 && bay < 0.88 && v > 0.15 && v < 2.3) color = mix(glass_color.rgb, vec3(0.05), 0.35);
		} else if (bay > 0.28 && bay < 0.72 && level > 0.3 && level < 0.82) {
			color = glass_color.rgb;
		} else if (level < 0.06) {
			color *= 0.88; // slab line between floors
		}
	} else {
		color = mix(color, vec3(0.32, 0.31, 0.3), 0.7); // roof
	}
	ALBEDO = color;
	ROUGHNESS = 0.92;
	SPECULAR = 0.2;
}
