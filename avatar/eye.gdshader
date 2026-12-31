shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never;
// All positions are in window pixels (680 x 480), y down.
uniform sampler2D iris : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D lash_upper : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D lash_lower : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D lids : filter_linear, repeat_disable; // R upper lid, G lower lid (0..1)
uniform vec2 iris_center = vec2(382.0, 265.0);
uniform float blink : hint_range(0.0, 1.0) = 0.0;
uniform float wide : hint_range(0.0, 1.0) = 0.0;
uniform float smile : hint_range(0.0, 1.0) = 0.0; // raises the lower lid
uniform float outer = -1.0; // side of the window holding the outer corner
uniform vec3 lash_color : source_color = vec3(0.13, 0.05, 0.05);
uniform vec2 look = vec2(0.0); // -1..1, +x viewer right, +y up
const vec2 SIZE = vec2(680.0, 480.0);

vec4 over(vec4 top, vec4 base) {
	float a = top.a + base.a * (1.0 - top.a);
	return vec4((top.rgb * top.a + base.rgb * base.a * (1.0 - top.a)) / max(a, 1e-4), a);
}

// Closed-eye lash: a tapered downward arc plus two short outer lashes.
float seg(vec2 p, vec2 a, vec2 b, float r0, float r1) {
	vec2 d = b - a;
	float t = clamp(dot(p - a, d) / dot(d, d), 0.0, 1.0);
	return length(p - a - d * t) - mix(r0, r1, t);
}

float closed_lash(vec2 p) {
	float x = (outer < 0.0 ? p.x : SIZE.x - p.x); // 0 = outer side
	float t = (x - 75.0) / 520.0;
	float k = 4.0 * t * (1.0 - t);
	float y = 292.0 + 88.0 * k + 22.0 * t;
	float slope = (88.0 * 4.0 * (1.0 - 2.0 * t) + 22.0) / 520.0;
	float thick = 12.0 * pow(max(k, 0.0), 0.45) * mix(1.15, 0.7, clamp(t, 0.0, 1.0));
	float d = abs(p.y - y) / sqrt(1.0 + slope * slope) - thick;
	d = max(d, max(75.0 - x, x - 595.0));
	vec2 q = vec2(x, p.y);
	d = min(d, seg(q, vec2(118.0, 322.0), vec2(66.0, 336.0), 8.0, 1.0));
	d = min(d, seg(q, vec2(160.0, 346.0), vec2(112.0, 374.0), 8.0, 1.0));
	return 1.0 - smoothstep(-1.3, 1.3, d);
}

void fragment() {
	vec2 p = UV * SIZE;
	vec2 lid = texture(lids, vec2(UV.x, 0.5)).rg * SIZE.y;
	float open_h = lid.y - lid.x;
	float lower = lid.y - smile * 0.22 * open_h;
	float closed_y = lid.y;
	float upper = mix(lid.x - wide * 0.05 * open_h, min(closed_y, lower), blink);
	float shift = upper - lid.x;
	float inside = smoothstep(-1.2, 1.2, p.y - upper) * smoothstep(-1.2, 1.2, lower - p.y) * step(1.0, open_h);
	inside *= smoothstep(0.0, 6.0, lower - upper);
	vec3 white = mix(vec3(0.80, 0.74, 0.76), vec3(1.0), smoothstep(0.0, 45.0, p.y - upper));
	vec2 iuv = (p - iris_center - vec2(look.x * 62.0, -look.y * 42.0)) / 400.0 + 0.5;
	vec4 ir = texture(iris, iuv);
	vec4 c = vec4(mix(white, ir.rgb, ir.a), inside);
	float shut = smoothstep(0.72, 0.92, blink);
	c.a *= 1.0 - shut;
	vec4 low = texture(lash_lower, UV);
	low.a *= 1.0 - shut;
	c = over(low, c);
	float sy = p.y - shift;
	vec4 up = texture(lash_upper, vec2(UV.x, sy / SIZE.y));
	// Loose lash tips would smear along the steep corner while the lid moves.
	up.a *= mix(1.0, smoothstep(72.0, 52.0, lid.x - sy), smoothstep(0.05, 0.3, blink)) * (1.0 - shut);
	c = over(up, c);
	c = over(vec4(lash_color, closed_lash(p) * shut), c);
	ALBEDO = c.rgb;
	ALPHA = c.a;
}
