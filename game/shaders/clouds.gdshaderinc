// Air, sunlight and solid cloud, shared by the sky itself and by the dome
// picture that the clouds are drawn into beforehand.

uniform vec3 sun_dir = vec3(0.3, 0.8, 0.2);
uniform vec3 moon_dir = vec3(-0.3, -0.8, -0.2);
uniform float moon_glow = 1.0; // how much light the moon gives, by its phase
uniform float turbidity = 3.0;
uniform float rayleigh = 2.2;
uniform float cloud_cover = 0.35; // 0 clear .. 1 solid
uniform float cloud_dark = 0.0; // 0 fair-weather white .. 1 storm grey
uniform float haze = 0.0; // fog or rain hiding the sky
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler3D cloud_tex : filter_linear, repeat_enable;
uniform vec2 cloud_shift = vec2(0.0); // how far the clouds have drifted, metres

const vec3 TOTAL_RAYLEIGH = vec3(5.8045e-6, 1.3563e-5, 3.0266e-5);
const vec3 MIE_CONST = vec3(1.83999e14, 2.7798e14, 4.07905e14);

float sun_energy(float h) {
	return 1000.0 * max(0.0, 1.0 - exp(-((1.6110731557 - acos(clamp(h, -1.0, 1.0))) / 1.5)));
}

vec3 air(vec3 dir, vec3 sun, out vec3 extinction) {
	float sunfade = 1.0 - clamp(1.0 - exp(sun.y), 0.0, 1.0);
	float sun_e = sun_energy(sun.y);
	vec3 beta_r = TOTAL_RAYLEIGH * (rayleigh - (1.0 - sunfade));
	vec3 beta_m = 0.434 * (0.2 * turbidity * 1e-17) * MIE_CONST * 0.005;
	float zen = acos(max(0.0, dir.y));
	float inv = 1.0 / (cos(zen) + 0.15 * pow(93.885 - degrees(zen), -1.253));
	vec3 fex = exp(-(beta_r * 8.4e3 * inv + beta_m * 1.25e3 * inv));
	extinction = fex;
	float mu = dot(dir, sun);
	float r_phase = (3.0 / (16.0 * PI)) * (1.0 + pow(mu * 0.5 + 0.5, 2.0));
	float g = 0.8;
	float m_phase = (1.0 / (4.0 * PI)) * ((1.0 - g * g) / pow(1.0 - 2.0 * g * mu + g * g, 1.5));
	vec3 scatter = (beta_r * r_phase + beta_m * m_phase) / (beta_r + beta_m);
	vec3 lin = pow(sun_e * scatter * (1.0 - fex), vec3(1.5));
	lin *= mix(vec3(1.0), pow(sun_e * scatter * fex, vec3(0.5)), clamp(pow(1.0 - sun.y, 5.0), 0.0, 1.0));
	vec3 c = (lin + vec3(0.1) * fex) * 0.04 + vec3(0.0, 0.0003, 0.00075);
	c = pow(c, vec3(1.0 / (1.2 + 1.2 * sunfade)));
	// Scaled so a midday sky is about a sixth as bright as direct sun.
	vec3 o = pow(c, vec3(1.5)) * 0.2;
	// A clean, deep blue overhead.
	return max(mix(vec3(dot(o, vec3(0.2126, 0.7152, 0.0722))), o, mix(1.0, 1.22, sunfade)), vec3(0.0));
}

const float CLOUD_LOW = 900.0;
const float CLOUD_HIGH = 2100.0;
const float EARTH = 600000.0; // smaller than the real one, so clouds sink to the horizon sooner

// How solid the cloud is at a point (metres; y above the cloud base from 0 to 1).
float cloud_at(vec3 p, float h, bool fine) {
	vec2 w = p.xz + cloud_shift;
	// Where on the map clouds gather, in patches several kilometres wide.
	float patchy = texture(noise_tex, w / 17000.0).r * 0.65 + texture(noise_tex, w / 6100.0 + 0.37).r * 0.35;
	float cover = clamp((patchy - 0.5) * 1.5 + mix(-0.02, 1.12, cloud_cover), 0.0, 1.0);
	// Flat below, rounded above; only the strongest rise high.
	float shape = smoothstep(0.0, 0.1, h) * (1.0 - smoothstep(0.25 + 0.5 * cover, 0.5 + 0.55 * cover, h));
	float body = texture(cloud_tex, vec3(w.x, p.y * 1.25, w.y) / 3300.0).r;
	float d = body * shape - (1.0 - cover);
	if (d <= 0.0) {
		return 0.0;
	}
	if (fine) {
		float wisp = texture(cloud_tex, vec3(w.x, p.y - cloud_shift.x * 0.3, w.y) / 760.0).g;
		d -= (1.0 - wisp) * 0.24 * (1.0 - smoothstep(0.1, 0.5, d));
	}
	return clamp(d * 3.2, 0.0, 1.0);
}

float shell(float up, float height) {
	float b = EARTH * up;
	return sqrt(b * b + 2.0 * EARTH * height + height * height) - b;
}

// Walks the ray through the cloud layer. Returns light (rgb) and how much is hidden (a).
vec4 clouds(vec3 dir, vec3 sun, vec3 sun_light, vec3 sky_light, int steps, float start) {
	float t0 = shell(dir.y, CLOUD_LOW);
	float t1 = min(shell(dir.y, CLOUD_HIGH), t0 + 5200.0);
	if (t0 > 45000.0) {
		return vec4(0.0);
	}
	float span = (t1 - t0) / float(steps);
	float mu = dot(dir, sun);
	// Light carries on forwards through cloud (the silver lining), and a little bounces back.
	float phase = mix(0.55, 1.0, 0.5 + 0.5 * mu) + 1.6 * pow(max(mu, 0.0), 14.0);
	vec3 light_way = normalize(vec3(sun.x, max(sun.y, 0.12), sun.z));
	float through = 1.0;
	vec3 light = vec3(0.0);
	float t = t0 + span * start;
	float thick = mix(0.0042, 0.0075, cloud_dark);
	for (int i = 0; i < steps; i++) {
		vec3 p = dir * t;
		float alt = p.y + dot(p.xz, p.xz) / (2.0 * EARTH);
		float h = (alt - CLOUD_LOW) / (CLOUD_HIGH - CLOUD_LOW);
		float d = cloud_at(vec3(p.x, alt, p.z), h, true);
		if (d > 0.003) {
			// How much cloud lies between here and the sun.
			float over = 0.0;
			for (int k = 1; k <= 3; k++) {
				float reach = 90.0 * float(k * k);
				vec3 q = vec3(p.x, alt, p.z) + light_way * reach;
				over += cloud_at(q, (q.y - CLOUD_LOW) / (CLOUD_HIGH - CLOUD_LOW), false) * (90.0 * float(2 * k - 1));
			}
			float depth = over * thick;
			float sunlit = 0.72 * exp(-depth) + 0.28 * exp(-depth * 0.22);
			// Thin edges scatter less light towards us than the body does.
			float powder = mix(1.0, 1.0 - exp(-d * 5.0), 0.45);
			vec3 c = sun_light * sunlit * phase * powder + sky_light * mix(0.5, 1.15, clamp(h * 1.3, 0.0, 1.0));
			float here = exp(-d * span * thick);
			light += through * (1.0 - here) * c;
			through *= here;
			if (through < 0.03) {
				through = 0.0;
				break;
			}
		}
		t += span;
	}
	// Far clouds melt into the haze.
	float clear = exp(-t0 / mix(26000.0, 9000.0, clamp(haze, 0.0, 1.0)));
	float a = (1.0 - through) * smoothstep(0.0, 0.03, dir.y);
	return vec4(light / max(1.0 - through, 0.001), a * mix(0.0, 1.0, clear));
}


// Colours that light the clouds: the sun's own, the open sky above, and the night.
void sky_colors(vec3 up_dir, vec3 dir, vec3 sun, vec3 moon, out vec3 sun_col, out vec3 lit, out vec3 ambient, out vec3 night_col) {
	float day = smoothstep(-0.12, 0.05, sun.y);
	float night = 1.0 - smoothstep(-0.22, -0.02, sun.y);
	// Deep blue night sky with a faint glow where the moon is.
	float moon_up = smoothstep(-0.1, 0.1, moon.y) * moon_glow;
	night_col = vec3(0.004, 0.007, 0.016) * (1.0 + 2.0 * (1.0 - up_dir.y)) * (0.5 + 0.8 * moon_up);
	night_col += vec3(0.01, 0.014, 0.022) * moon_up * pow(max(dot(dir, moon), 0.0), 6.0);
	vec3 ext;
	air(sun, sun, ext);
	// Direct sunlight weakens and reddens as it passes through more air.
	float sun_strength = clamp(pow(max(ext.r, max(ext.g, ext.b)), 0.6) * 1.25, 0.05, 1.0);
	// Low sun is orange rather than the deep red pure scattering gives.
	vec3 sun_tone = mix(normalize(ext + 0.02), vec3(0.74, 0.56, 0.37), 0.45 * (1.0 - smoothstep(0.0, 0.3, sun.y)));
	sun_col = sun_tone * 1.6 * day * sun_strength;
	ambient = air(vec3(0.0, 1.0, 0.0), sun, ext) * 1.4 * (1.0 - night * 0.97) + night_col * 2.5 * night;
	// At sunrise and sunset only the clouds on the sun's side of the sky catch the colour.
	float toward_sun = 0.5 + 0.5 * dot(normalize(dir.xz + vec2(0.0001)), normalize(sun.xz + vec2(0.0001)));
	float low_sun = 1.0 - smoothstep(0.0, 0.35, sun.y);
	lit = sun_col * mix(1.0, 0.12 + 0.88 * toward_sun * toward_sun, low_sun);
}

// The upper half of the sky folded onto a square, and back.
vec2 dome_uv(vec3 dir) {
	vec2 p = dir.xz / (abs(dir.x) + abs(dir.z) + dir.y);
	return vec2(p.x + p.y, p.x - p.y) * 0.5 + 0.5;
}

vec3 dome_dir(vec2 uv) {
	vec2 e = uv * 2.0 - 1.0;
	vec2 p = vec2(e.x + e.y, e.x - e.y) * 0.5;
	return normalize(vec3(p.x, max(1.0 - abs(p.x) - abs(p.y), 0.0), p.y));
}
