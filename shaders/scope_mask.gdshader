shader_type canvas_item;
// Bronchoscope lens: round image, wide-angle barrel distortion, slight colour fringing,
// vignette and sensor noise.
uniform float barrel = 0.28;
uniform float fringe = 0.004;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 c = UV - vec2(0.5);
	float d = length(c);
	if (d > 0.5) {
		discard;
	}
	// Barrel distortion: the rendered view is wider than the lens shows at the edge
	vec2 uv = vec2(0.5) + c * (1.0 - barrel + barrel * (d * d) * 4.0) ;
	vec2 dir = c / max(d, 1e-4);
	float r = texture(TEXTURE, uv + dir * fringe * d).r;
	float g = texture(TEXTURE, uv).g;
	float b = texture(TEXTURE, uv - dir * fringe * d).b;
	vec3 col = vec3(r, g, b);
	col *= 0.25 + 0.75 * smoothstep(0.5, 0.28, d);
	col += (hash(UV * 512.0 + TIME) - 0.5) * 0.025;
	// Slight warm cast typical of video bronchoscopes
	col *= vec3(1.04, 0.98, 0.95);
	COLOR = vec4(col, 1.0);
}
