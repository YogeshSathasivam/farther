shader_type sky;
// Sky: air that scatters sunlight (blue by day, red at dusk), sun, moon,
// stars, thin high cloud, and a layer of solid cloud with real depth, which
// CloudDome draws into a picture of the whole sky a little at a time.

#include "res://game/shaders/clouds.gdshaderinc"

uniform sampler2D dome_new : filter_linear, repeat_disable;
uniform sampler2D dome_old : filter_linear, repeat_disable;
uniform vec2 dome_new_shift = vec2(0.0); // the drift when each picture was made
uniform vec2 dome_old_shift = vec2(0.0);
uniform float dome_fade = 1.0;

uniform float brightness = 1.0;
uniform float high_cloud = 0.3;
uniform vec2 cloud_offset = vec2(0.0);
uniform vec3 haze_color = vec3(0.6);
uniform float flash = 0.0;
uniform mat3 star_turn = mat3(1.0); // the slow turn of the stars through the night
uniform float moon_lit = 1.0; // share of the moon's face in sunlight
uniform float aurora = 0.0; // northern lights
uniform float rainbow = 0.0;

float hash3(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

// The band of the Milky Way: brightest towards its centre, split by a dark lane.
vec3 milky_way(vec3 d) {
	const vec3 POLE = vec3(0.62, 0.38, 0.686);
	const vec3 CENTRE = vec3(0.742, -0.0, -0.6706);
	float b = dot(d, POLE);
	float band = exp(-b * b * 26.0);
	if (band < 0.02) {
		return vec3(0.0);
	}
	vec2 at = vec2(atan(dot(d, cross(POLE, CENTRE)), dot(d, CENTRE)), asin(clamp(b, -1.0, 1.0))) / TAU; // the same scale both ways, or it looks combed
	float puff = textureLod(noise_tex, at * 2.0 + 0.2, 1.0).r;
	float fine = textureLod(noise_tex, at * 7.0 + 0.6, 0.0).r;
	float lane = smoothstep(0.1, 0.0, abs(b + (puff - 0.5) * 0.16)) * smoothstep(0.35, 0.6, fine * 0.55 + puff * 0.45);
	float heart = 0.45 + 0.55 * pow(max(dot(d, CENTRE), 0.0), 2.0);
	float glow = band * heart * (0.3 + 0.7 * smoothstep(0.25, 0.8, puff * 0.6 + fine * 0.45)) * (1.0 - 0.7 * lane);
	return mix(vec3(0.55, 0.65, 1.0), vec3(1.0, 0.86, 0.7), heart * band) * glow * 0.055;
}

// Curtains of light about a hundred kilometres up, green below and red to violet above.
vec3 northern_lights(vec3 dir, int steps) {
	vec3 sum = vec3(0.0);
	float grain = steps > 8 ? fract(52.98 * fract(dot(dir.xz, vec2(671.1, 58.37)))) : 0.5;
	for (int i = 0; i < steps; i++) {
		float h = (float(i) + grain) / float(steps);
		vec2 p = dir.xz / (dir.y + 0.06) * (1.0 + 0.55 * h);
		// Folds that wander slowly; the light lies along their edges.
		vec2 bend = textureLod(noise_tex, p * 0.035 + TIME * vec2(0.0011, 0.0007), 0.0).rg;
		float fold = textureLod(noise_tex, p * vec2(0.028, 0.075) + bend.x * 0.32 - TIME * vec2(0.0016, 0.0004), 0.0).r;
		float edge = pow(clamp(1.0 - abs(fold - 0.52) * 9.0, 0.0, 1.0), 2.0);
		float rays = 0.45 + 0.9 * textureLod(noise_tex, vec2(p.x * 0.55 + bend.x * 2.0, TIME * 0.006), 0.0).r;
		float fall = smoothstep(0.0, 0.08, h) * exp(-h * 3.2);
		vec3 tone = mix(vec3(0.12, 1.0, 0.38), vec3(0.62, 0.16, 0.75), smoothstep(0.25, 0.85, h));
		sum += tone * edge * rays * fall;
	}
	// Strongest in the north.
	float north = 0.35 + 0.65 * smoothstep(-0.5, 0.7, dir.z / max(length(dir.xz), 0.001));
	return sum / float(steps) * north * smoothstep(0.02, 0.22, dir.y) * 0.62;
}

// Colours of the bow by angle from the point opposite the sun: 0 at its inner edge, 1 at the outer.
vec3 bow(float t) {
	vec3 c = clamp(1.0 - abs(vec3(t) - vec3(0.82, 0.5, 0.2)) * vec3(3.4, 3.6, 3.4), 0.0, 1.0);
	c.r += 0.35 * clamp(1.0 - abs(t - 0.04) * 9.0, 0.0, 1.0);
	return c * c * (3.0 - 2.0 * c);
}

// The solid clouds in one direction, from a picture made a moment ago: look
// where that piece of cloud was then.
vec4 dome(sampler2D tex, vec3 dir, vec2 drift) {
	vec3 p = dir * shell(dir.y, CLOUD_LOW + 250.0);
	p.xz += drift;
	return texture(tex, dome_uv(normalize(p)));
}

void sky() {
	vec3 dir = EYEDIR;
	vec3 sun = normalize(sun_dir);
	vec3 moon = normalize(moon_dir);
	float night = 1.0 - smoothstep(-0.22, -0.02, sun.y);
	vec3 up_dir = vec3(dir.x, max(dir.y, 0.0), dir.z);
	up_dir = normalize(up_dir);

	vec3 ext;
	vec3 col = air(up_dir, sun, ext);
	vec3 sun_col;
	vec3 lit;
	vec3 ambient;
	vec3 night_col;
	sky_colors(up_dir, dir, sun, moon, sun_col, lit, ambient, night_col);
	float moon_up = smoothstep(-0.1, 0.1, moon.y);
	col = col * (1.0 - night * 0.97) + night_col * night;
	// Twilight: the high air still catches sunlight and turns deep blue.
	float twilight = smoothstep(-0.3, -0.02, sun.y) * (1.0 - smoothstep(-0.02, 0.2, sun.y));
	col += vec3(0.006, 0.014, 0.045) * twilight * (0.4 + 0.6 * up_dir.y);

	float mu = dot(dir, sun);
	vec3 heaven = vec3(0.0); // what stands behind every cloud: stars, the Milky Way

	if (!AT_CUBEMAP_PASS && dir.y > -0.02) {
		// Stars.
		if (night > 0.01) {
			vec3 sd = star_turn * dir;
			heaven += milky_way(sd) * night * (1.0 - 0.8 * moon_lit * moon_up) * smoothstep(0.02, 0.3, dir.y);
			vec3 cell = floor(sd * 190.0);
			float h = hash3(cell);
			vec3 centre = (cell + 0.5 + (vec3(hash3(cell + 3.1), hash3(cell + 7.7), hash3(cell + 11.3)) - 0.5) * 0.6) / 190.0;
			float d = length(normalize(centre) - sd);
			float big = fract(h * 57.0);
			float star = step(0.988, h) * smoothstep(0.0011 + 0.0009 * big * big, 0.0003, d) * (0.8 + 0.2 * sin(TIME * (2.0 + h * 5.0) + h * 80.0));
			heaven += vec3(0.8, 0.85, 1.0) * star * night * (0.15 + 2.2 * big * big * big) * smoothstep(0.0, 0.2, dir.y);
			// Now and then a shooting star.
			float slot = floor(TIME / 9.0);
			float when = (TIME - slot * 9.0 - 6.0 * hash3(vec3(slot, 1.7, 5.1))) / 0.7;
			if (when > 0.0 && when < 1.0 && hash3(vec3(slot, 8.3, 2.9)) > 0.45) {
				float round_ = hash3(vec3(slot, 3.1, 9.7)) * TAU;
				vec3 from = normalize(vec3(cos(round_), 0.5 + 0.9 * hash3(vec3(slot, 6.6, 4.4)), sin(round_)));
				vec3 way = normalize(cross(from, vec3(hash3(vec3(slot, 2.2, 7.7)) - 0.5, 0.35, hash3(vec3(slot, 9.1, 1.3)) - 0.5)));
				float along = dot(dir - from, way) - when * 0.34;
				float across = length(dir - from - way * dot(dir - from, way));
				float trail = smoothstep(-0.11, 0.0, along) * step(along, 0.0);
				heaven += vec3(0.85, 0.95, 1.0) * trail * smoothstep(0.0016, 0.0004, across) * sin(when * PI) * night * 2.2;
			}
		}
		// Sun disc with a soft edge, and its glare.
		float disc = smoothstep(0.99990, 0.99996, mu);
		col += sun_col * disc * 40.0;
		col += sun_col * pow(max(mu, 0.0), 900.0) * 2.5;
		// Moon: a ball lit by the sun, so its phase is always the right one.
		float mm = dot(dir, moon);
		float moon_disc = smoothstep(0.99990, 0.99993, mm) * moon_up;
		heaven *= 1.0 - moon_disc;
		if (moon_disc > 0.0) {
			vec3 rel = (dir - moon * mm) / 0.0141;
			vec3 mn = normalize(rel - moon * sqrt(max(1.0 - dot(rel, rel), 0.0)));
			vec3 side = normalize(cross(moon, vec3(0.0, 1.0, 0.01)));
			vec2 face = vec2(dot(rel, side), dot(rel, cross(side, moon)));
			float seas = smoothstep(0.35, 0.65, textureLod(noise_tex, face * 0.16 + 0.31, 2.0).r);
			float fine = textureLod(noise_tex, face * 0.6 + 0.7, 0.0).r;
			float sunny = smoothstep(-0.04, 0.22, dot(mn, sun));
			vec3 ground = vec3(0.8, 0.79, 0.75) * (0.5 + 0.4 * seas + 0.25 * fine);
			col = mix(col, max(col * (1.0 - 0.9 * night), vec3(0.0)) + ground * (sunny * (0.3 + 0.9 * night) + 0.012 * night), moon_disc);
		}
		if (aurora > 0.005 && dir.y > 0.02) {
			col += northern_lights(dir, 14) * aurora * night;
		}
	}

	// The ground is lit green by strong northern lights.
	if (AT_CUBEMAP_PASS && aurora > 0.005 && dir.y > 0.02) {
		col += northern_lights(dir, 5) * aurora * night;
	}
	// When the sun is just under the horizon, red and gold lie along its side of the sky, and
	// a rosy belt over the earth's own blue shadow along the other.
	float dusk = smoothstep(-0.2, -0.03, sun.y) * (1.0 - smoothstep(0.02, 0.2, sun.y));
	if (dusk > 0.0 && dir.y > -0.05) {
		float side = clamp(0.5 + 0.5 * dot(normalize(dir.xz + vec2(0.0001)), normalize(sun.xz + vec2(0.0001))), 0.0, 1.0); // never past 1: a power of less than nothing turns the whole land black
		float up = max(dir.y, 0.0);
		vec3 gold = mix(vec3(0.62, 0.17, 0.045), vec3(0.42, 0.24, 0.1), smoothstep(0.0, 0.13, up)) * exp(-up * 7.5) * pow(side, 3.0);
		vec3 rose = vec3(0.17, 0.075, 0.09) * smoothstep(0.02, 0.12, up) * exp(-up * 6.0) * pow(1.0 - side, 1.5);
		col += (gold * 0.55 + rose * 0.5) * dusk * (1.0 - 0.8 * smoothstep(0.7, 1.0, cloud_cover));
	}

	// Clouds overhead.
	if (dir.y > 0.005) {
		float horizon = smoothstep(0.0, 0.16, dir.y);
		// Thin high cloud, drawn out by the wind.
		vec2 huv = dir.xz / (dir.y + 0.12) * 0.55;
		float hc = texture(noise_tex, huv * vec2(0.09, 0.3) + cloud_offset * 0.25 + 0.5).r;
		hc *= texture(noise_tex, huv * 0.05 - cloud_offset * 0.1).r * 1.8;
		hc = smoothstep(0.42 - high_cloud * 0.25, 0.8, hc) * high_cloud * horizon;
		col = mix(col, lit * 0.8 + ambient * 0.6 + col * 0.2, hc * 0.45);
		vec4 c = mix(dome(dome_old, dir, cloud_shift - dome_old_shift), dome(dome_new, dir, cloud_shift - dome_new_shift), dome_fade);
		col = mix(col, c.rgb, c.a);
		float open = 1.0 - c.a;
		heaven *= open * open * open * (1.0 - 0.7 * hc);
		// Overcast: a grey ceiling replaces what is left of the blue.
		float ceiling = smoothstep(0.75, 1.0, cloud_cover);
		vec3 grey = (ambient * 0.8 + sun_col * 0.25) * mix(0.9, 0.3, cloud_dark);
		col = mix(col, mix(grey, c.rgb, c.a * 0.6), ceiling * 0.85 * smoothstep(-0.02, 0.1, dir.y));
		heaven *= 1.0 - ceiling;
	}
	col += heaven;
	// Haze near the ground, and fog or rain closing in.
	float low = 1.0 - smoothstep(0.0, mix(0.12, 0.9, haze), abs(dir.y));
	col = mix(col, haze_color, clamp(low * (0.25 + haze) + haze * 0.6, 0.0, 1.0));
	if (dir.y < 0.0) {
		col = mix(col, haze_color * 0.6, smoothstep(0.0, -0.2, dir.y) * 0.7);
	}
	// A rainbow stands opposite the sun, with a fainter one outside it, the colours turned round.
	if (rainbow > 0.005 && !AT_CUBEMAP_PASS && dir.y > -0.05) {
		float angle = degrees(acos(clamp(dot(dir, -sun), -1.0, 1.0)));
		vec3 first = bow((angle - 40.3) / 2.3) * step(39.5, angle) * step(angle, 44.0);
		vec3 second = bow((53.6 - angle) / 3.4) * step(49.0, angle) * step(angle, 54.5) * 0.32;
		// The sky is lighter inside the bow and darker between the two.
		float inside = (1.0 - smoothstep(38.5, 41.0, angle)) * 0.05 - smoothstep(42.4, 43.4, angle) * (1.0 - smoothstep(49.0, 51.0, angle)) * 0.035;
		col = max(col + (first * 0.2 + second * 0.2 + vec3(inside)) * rainbow, vec3(0.0));
	}
	col += vec3(0.7, 0.75, 0.9) * flash * (0.5 + 0.5 * smoothstep(-0.1, 0.4, dir.y));
	COLOR = col * brightness;
}
