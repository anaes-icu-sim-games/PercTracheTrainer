shader_type spatial;
render_mode cull_disabled;
// Airway material. Cartilage colour outside, wet mucosa on the lumen side.
// The lumen side is found from the normal relative to the tracheal axis, because the
// printed model is a solid shell (its inner surface faces the lumen).
// The mucosa texture comes from a real bronchoscopy frame (tools/make_mucosa_texture.py,
// UAAL dataset, CC BY 4.0) and is wrapped round the tracheal axis.
// clip_x removes everything with model-space x > clip_x to give a sagittal cutaway.

uniform vec4 outer_color : source_color = vec4(0.93, 0.90, 0.80, 1.0);
uniform vec4 inner_color : source_color = vec4(0.78, 0.42, 0.40, 1.0);
uniform bool use_vertex_color = false;
uniform float clip_x = 10000.0;
uniform float axis_z = -11.0;
uniform sampler2D mucosa_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D mucosa_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform bool use_mucosa = false;
uniform float tile_mm = 22.0;
uniform float bump = 0.6;

varying float inner;
varying vec3 mpos;

void vertex() {
	mpos = VERTEX;
	vec2 radial = VERTEX.xz - vec2(0.0, axis_z);
	inner = dot(NORMAL.xz, radial) < 0.0 ? 1.0 : 0.0;
}

void fragment() {
	if (mpos.x > clip_x) {
		discard;
	}
	vec3 outer = use_vertex_color ? COLOR.rgb : outer_color.rgb;
	// How much this point is cartilage ring (vertex colour green channel: ring 0.90, membrane 0.55)
	float ring = use_vertex_color ? smoothstep(0.6, 0.85, COLOR.g) : 0.0;
	if (inner > 0.5) {
		vec3 lumen = inner_color.rgb;
		if (use_mucosa) {
			// Wrap round the axis; two scales blended to hide tiling
			vec2 rad = mpos.xz - vec2(0.0, axis_z);
			float ang = atan(rad.x, rad.y);
			float circ = max(round(2.0 * PI * 12.0 / tile_mm), 1.0);  // whole number of tiles: no seam
			vec2 uv = vec2(ang / (2.0 * PI) * circ, -mpos.y / tile_mm);
			vec2 uv2 = uv * 0.37 + vec2(0.31, 0.57);
			vec3 t = mix(texture(mucosa_albedo, uv).rgb, texture(mucosa_albedo, uv2).rgb, 0.35);
			lumen = t;
			vec3 n = texture(mucosa_normal, uv).xyz * 2.0 - 1.0;
			// Tangent frame for the wrap, in view space
			vec3 tan_m = normalize(vec3(cos(ang), 0.0, -sin(ang)));
			vec3 T = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(tan_m, 0.0)).xyz);
			vec3 B = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
			vec3 nn = (T * n.x + B * n.y) * bump;
			// Posterior membranous wall: fine longitudinal folds (as seen on bronchoscopy)
			float post = smoothstep(-18.0, -19.5, mpos.z) * (1.0 - ring);
			nn += T * cos(mpos.x * 2.4) * 0.35 * post;
			lumen *= 1.0 - 0.06 * post * (0.5 + 0.5 * sin(mpos.x * 2.4));
			NORMAL = normalize(NORMAL + nn);
		}
		// Rings show through the mucosa as pale cream arcs (clinical reference frame n_AI031_0057)
		lumen = mix(lumen, vec3(0.93, 0.82, 0.70) * (0.75 + 0.25 * lumen.r), ring * 0.6);
		ALBEDO = lumen;
		ROUGHNESS = 0.28;
		SPECULAR = 0.65;
		CLEARCOAT = 0.8;
		CLEARCOAT_ROUGHNESS = 0.08;
	} else {
		ALBEDO = outer;
		ROUGHNESS = 0.5;
		SPECULAR = 0.35;
	}
}
