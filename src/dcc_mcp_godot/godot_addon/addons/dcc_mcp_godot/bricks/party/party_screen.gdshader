shader_type canvas_item;
// The whole screen, seen through party glasses. Every effect is off at 0.

uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform float flip = 0.0;
uniform float mirror = 0.0;
uniform float dizzy = 0.0;
uniform float disco = 0.0;
uniform float movie = 0.0;
uniform float pixels = 0.0;
uniform float tv = 0.0;
uniform float beat = 0.0;

float noise(vec2 at) {
	return fract(sin(dot(at, vec2(12.9898, 78.233))) * 43758.5453);
}

vec3 turn_hue(vec3 color, float angle) {
	const vec3 axis = vec3(0.57735);
	return color * cos(angle) + cross(axis, color) * sin(angle) + axis * dot(axis, color) * (1.0 - cos(angle));
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 size = 1.0 / SCREEN_PIXEL_SIZE;
	uv.y = mix(uv.y, 1.0 - uv.y, flip);
	uv.x = mix(uv.x, 1.0 - uv.x, mirror);
	if (dizzy > 0.0) {
		vec2 from_middle = uv - 0.5;
		float angle = sin(TIME * 0.9) * 0.09 * dizzy;
		from_middle.x *= size.x / size.y;
		from_middle = mat2(vec2(cos(angle), sin(angle)), vec2(-sin(angle), cos(angle))) * from_middle;
		from_middle.x *= size.y / size.x;
		uv = 0.5 + from_middle * (1.0 - 0.12 * dizzy);
		uv += dizzy * 0.012 * vec2(sin(uv.y * 13.0 + TIME * 2.1), cos(uv.x * 11.0 + TIME * 1.7));
	}
	if (tv > 0.0) {
		vec2 from_middle = uv - 0.5;
		uv = 0.5 + from_middle * (1.0 + dot(from_middle, from_middle) * 0.22 * tv);
	}
	if (movie > 0.0) uv += movie * 0.0016 * vec2(noise(vec2(floor(TIME * 14.0), 1.0)) - 0.5, noise(vec2(floor(TIME * 14.0), 2.0)) - 0.5);
	if (pixels > 0.0) {
		float rows = mix(size.y, 108.0, pixels);
		vec2 cells = vec2(rows * size.x / size.y, rows);
		uv = (floor(uv * cells) + 0.5) / cells;
	}
	vec3 color = textureLod(screen, uv, 0.0).rgb;
	if (dizzy > 0.0) color = mix(color, textureLod(screen, uv + vec2(0.012 * sin(TIME * 1.3), 0.004) * dizzy, 0.0).rgb, 0.45 * dizzy);
	if (tv > 0.0) {
		float split = 0.0022 * tv;
		color = vec3(textureLod(screen, uv + vec2(split, 0.0), 0.0).r, color.g, textureLod(screen, uv - vec2(split, 0.0), 0.0).b);
		color *= 1.0 - 0.22 * tv * (0.5 + 0.5 * sin(uv.y * 700.0));
		color += tv * 0.05 * (noise(uv + fract(TIME)) - 0.5);
		if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) color = vec3(0.02);
	}
	if (pixels > 0.0) color = mix(color, floor(color * 7.0 + 0.5) / 7.0, pixels);
	if (disco > 0.0) {
		color = mix(color, turn_hue(color, TIME * 2.2 + uv.x * 1.6), 0.75 * disco);
		// Spots that sweep the room, brighter just after the beat.
		for (int index = 0; index < 4; index++) {
			float place = float(index) * 1.57 + TIME * (0.7 + 0.13 * float(index));
			vec2 spot = 0.5 + vec2(cos(place) * 0.42, sin(place * 1.31) * 0.38);
			vec2 away = (uv - spot) * vec2(size.x / size.y, 1.0);
			vec3 tint = 0.5 + 0.5 * cos(6.2831 * (vec3(0.0, 0.33, 0.67) + float(index) * 0.25 + TIME * 0.1));
			color += tint * smoothstep(0.26, 0.0, length(away)) * (0.35 + 0.35 * (1.0 - beat)) * disco;
		}
	}
	if (movie > 0.0) {
		float grey = dot(color, vec3(0.3, 0.59, 0.11));
		vec3 old = mix(vec3(0.05, 0.04, 0.03), vec3(1.0, 0.95, 0.84), smoothstep(0.02, 0.92, grey));
		old *= 0.92 + 0.08 * noise(vec2(floor(TIME * 12.0), 5.0));
		old += 0.1 * (noise(uv * 0.7 + fract(TIME)) - 0.5);
		float line = noise(vec2(floor(TIME * 9.0), 3.0));
		old += step(0.72, line) * smoothstep(0.0016, 0.0, abs(uv.x - fract(line * 7.3))) * 0.35;
		old *= 1.0 - smoothstep(0.38, 0.86, length(uv - 0.5)) * 0.95;
		color = mix(color, old, movie);
	}
	COLOR = vec4(color, 1.0);
}
