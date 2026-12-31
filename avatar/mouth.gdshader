shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never;
// Procedural anime mouth, window 480 x 320 px, y down.
uniform float jaw_open : hint_range(0.0, 1.0) = 0.0;
uniform float width : hint_range(0.3, 1.4) = 1.0;
uniform float smile : hint_range(-1.0, 1.0) = 0.35;
uniform float round_shape : hint_range(0.0, 1.0) = 0.0; // 0 = flat top "D", 1 = oval
uniform float shift_x : hint_range(-1.0, 1.0) = 0.0;
uniform vec3 line_color : source_color = vec3(0.42, 0.16, 0.15);
uniform vec3 inner_color : source_color = vec3(0.70, 0.35, 0.35);
uniform vec3 tongue_color : source_color = vec3(0.91, 0.59, 0.56);
const vec2 SIZE = vec2(480.0, 320.0);

// x: upper lip y, y: lower lip y
vec2 lips(float x, float w, float h) {
	float t2 = min(x * x / (w * w), 1.0);
	float mid = smile * 44.0 * width * (1.0 - t2) * mix(1.0, 0.25, jaw_open);
	float arc = pow(max(1.0 - t2, 0.0), mix(0.75, 0.5, round_shape));
	return vec2(mid - round_shape * h * 0.35 * arc, mid + h * mix(1.0, 0.65, round_shape) * arc);
}

void fragment() {
	vec2 p = UV * SIZE - vec2(240.0 + shift_x * 40.0, 88.0);
	float w = 150.0 * width;
	float t2 = min(p.x * p.x / (w * w), 1.0);
	float h = 165.0 * jaw_open;
	vec2 l = lips(p.x, w, h);
	vec2 slope = (lips(p.x + 1.0, w, h) - lips(p.x - 1.0, w, h)) * 0.5;
	float top = l.x;
	float bottom = l.y;
	float aa = 1.3;
	// Slope correction keeps the outline width even.
	float dt = (p.y - top) / sqrt(1.0 + slope.x * slope.x);
	float db = (bottom - p.y) / sqrt(1.0 + slope.y * slope.y);
	float side = w - abs(p.x);
	float d = min(min(dt, db), side);
	float fill = smoothstep(-aa, aa, d) * smoothstep(2.0, 8.0, h);
	float thick = mix(5.5, 3.2, smoothstep(0.0, 0.3, jaw_open)) * mix(0.45, 1.0, sqrt(max(1.0 - t2, 0.0)));
	float line = (1.0 - smoothstep(thick - aa, thick + aa, min(abs(dt), abs(db)))) * smoothstep(-aa, aa, side);
	float ty = bottom - h * 0.62 * (1.0 - 0.45 * t2);
	vec3 col = mix(inner_color, tongue_color, smoothstep(-aa, aa, p.y - ty));
	float teeth = min(h * 0.16, 15.0) * (1.0 - t2) * (1.0 - round_shape);
	col = mix(col, vec3(1.0), smoothstep(-aa, aa, top + teeth - p.y) * step(1.0, teeth));
	ALBEDO = mix(col, line_color, line);
	ALPHA = max(fill, line);
}
