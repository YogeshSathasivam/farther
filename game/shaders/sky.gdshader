shader_type sky;
// Sky: air that scatters sunlight (blue by day, red at dusk), sun, moon,
// stars, and two layers of drifting cloud lit by the sun.

uniform vec3 sun_dir = vec3(0.3, 0.8, 0.2);
uniform vec3 moon_dir = vec3(-0.3, -0.8, -0.2);
uniform float turbidity = 3.0;
uniform float rayleigh = 2.2;
uniform float brightness = 1.0;
uniform float cloud_cover = 0.35; // 0 clear .. 1 solid
uniform float cloud_dark = 0.0; // 0 fair-weather white .. 1 storm grey
uniform float high_cloud = 0.3;
uniform vec2 cloud_offset = vec2(0.0);
uniform float haze = 0.0; // fog or rain hiding the sky
uniform vec3 haze_color = vec3(0.6);
uniform float flash = 0.0;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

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
	return pow(c, vec3(1.5)) * 0.2;
}

float hash3(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float cloud_shape(vec2 uv, float detail) {
	float d = texture(noise_tex, uv * 0.11 + cloud_offset * 0.6).r * 0.56;
	d += texture(noise_tex, uv * 0.31 + cloud_offset * 1.1 + 0.37).r * 0.28;
	if (detail > 0.5) {
		d += texture(noise_tex, uv * 0.93 + cloud_offset * 1.9 + 0.71).r * 0.11;
		d += texture(noise_tex, uv * 2.7 + cloud_offset * 3.1).r * 0.05;
	} else {
		d += 0.08;
	}
	// Spread the values out, so cover from 0 to 1 means what it says.
	return (d - 0.5) * 1.55 + 0.5;
}

void sky() {
	vec3 dir = EYEDIR;
	vec3 sun = normalize(sun_dir);
	vec3 moon = normalize(moon_dir);
	float day = smoothstep(-0.12, 0.05, sun.y);
	float night = 1.0 - smoothstep(-0.22, -0.02, sun.y);
	vec3 up_dir = vec3(dir.x, max(dir.y, 0.0), dir.z);
	up_dir = normalize(up_dir);

	vec3 ext;
	vec3 col = air(up_dir, sun, ext);
	// Deep blue night sky with a faint glow where the moon is.
	float moon_up = smoothstep(-0.1, 0.1, moon.y);
	vec3 night_col = vec3(0.004, 0.007, 0.016) * (1.0 + 2.0 * (1.0 - up_dir.y)) * (0.5 + 0.8 * moon_up);
	night_col += vec3(0.01, 0.014, 0.022) * moon_up * pow(max(dot(dir, moon), 0.0), 6.0);
	col = col * (1.0 - night * 0.97) + night_col * night;
	// Twilight: the high air still catches sunlight and turns deep blue.
	float twilight = smoothstep(-0.3, -0.02, sun.y) * (1.0 - smoothstep(-0.02, 0.2, sun.y));
	col += vec3(0.006, 0.014, 0.045) * twilight * (0.4 + 0.6 * up_dir.y);

	float mu = dot(dir, sun);
	vec3 sun_ext;
	air(sun, sun, sun_ext);
	// Direct sunlight weakens and reddens as it passes through more air.
	float sun_strength = clamp(pow(max(sun_ext.r, max(sun_ext.g, sun_ext.b)), 0.6) * 1.25, 0.05, 1.0);
	// Low sun is orange rather than the deep red pure scattering gives.
	vec3 sun_tone = mix(normalize(sun_ext + 0.02), vec3(0.74, 0.56, 0.37), 0.45 * (1.0 - smoothstep(0.0, 0.3, sun.y)));
	vec3 sun_col = sun_tone * 1.6 * day * sun_strength;

	if (!AT_CUBEMAP_PASS && dir.y > -0.02) {
		// Stars.
		if (night > 0.01) {
			vec3 cell = floor(dir * 190.0);
			float h = hash3(cell);
			vec3 centre = (cell + 0.5 + (vec3(hash3(cell + 3.1), hash3(cell + 7.7), hash3(cell + 11.3)) - 0.5) * 0.6) / 190.0;
			float d = length(normalize(centre) - dir);
			float big = fract(h * 57.0);
			float star = step(0.988, h) * smoothstep(0.0011 + 0.0009 * big * big, 0.0003, d) * (0.8 + 0.2 * sin(TIME * (2.0 + h * 5.0) + h * 80.0));
			col += vec3(0.8, 0.85, 1.0) * star * night * (0.15 + 2.2 * big * big * big) * smoothstep(0.0, 0.2, dir.y);
		}
		// Sun disc with a soft edge, and its glare.
		float disc = smoothstep(0.99990, 0.99996, mu);
		col += sun_col * disc * 40.0;
		col += sun_col * pow(max(mu, 0.0), 900.0) * 2.5;
		// Moon.
		float mm = dot(dir, moon);
		float moon_disc = smoothstep(0.99985, 0.99992, mm);
		vec3 mn = normalize(dir - moon * mm);
		float crater = texture(noise_tex, mn.xy * 0.9 + 0.3).r;
		col = mix(col, vec3(0.75, 0.78, 0.82) * (0.55 + 0.6 * crater) * (0.25 + 0.75 * night), moon_disc * moon_up);
	}

	// Clouds on two flat layers overhead.
	if (dir.y > 0.005) {
		float detail = AT_CUBEMAP_PASS ? 0.0 : 1.0;
		float horizon = smoothstep(0.0, 0.16, dir.y);
		vec3 ambient = air(vec3(0.0, 1.0, 0.0), sun, ext) * 1.4 * (1.0 - night * 0.97) + night_col * 2.5 * night;
		// At sunrise and sunset only the clouds on the sun's side of the sky catch the colour.
		float toward_sun = 0.5 + 0.5 * dot(normalize(dir.xz + vec2(0.0001)), normalize(sun.xz + vec2(0.0001)));
		float low_sun = 1.0 - smoothstep(0.0, 0.35, sun.y);
		vec3 lit = (sun_col * 1.15 * mix(1.0, 0.12 + 0.88 * toward_sun * toward_sun, low_sun) + ambient * 0.9);
		// Thin high cloud.
		vec2 huv = dir.xz / (dir.y + 0.12) * 0.55;
		float hc = texture(noise_tex, huv * vec2(0.09, 0.22) + cloud_offset * 0.25 + 0.5).r;
		hc *= texture(noise_tex, huv * 0.05 - cloud_offset * 0.1).r * 1.8;
		hc = smoothstep(0.42 - high_cloud * 0.25, 0.75, hc) * high_cloud * horizon;
		col = mix(col, lit * 0.75 + col * 0.2, hc * 0.55);
		// Main layer.
		vec2 uv = dir.xz / (dir.y + 0.06);
		float edge = mix(0.8, 0.18, cloud_cover);
		float raw = cloud_shape(uv, detail);
		float density = smoothstep(edge, edge + mix(0.26, 0.45, cloud_cover), raw);
		if (density > 0.001) {
			// Thickness toward the sun shades the cloud.
			vec2 toward = normalize(sun.xz - dir.xz * 0.5 + vec2(0.0001)) * 0.45;
			float raw_sun = cloud_shape(uv + toward, 0.0);
			float shade = smoothstep(edge, edge + 0.5, raw_sun);
			float thick = smoothstep(edge, edge + 0.7, raw);
			float light = clamp(1.0 - shade * 0.75 - thick * 0.35, 0.0, 1.0);
			vec3 base = ambient * mix(0.75, 0.22, cloud_dark) * (1.0 - thick * 0.35);
			vec3 c = base + lit * light * mix(0.85, 0.2, cloud_dark);
			// Bright rim where the sun shines through thin edges.
			c += sun_col * pow(max(mu, 0.0), 10.0) * (1.0 - thick) * 1.6 * (1.0 - cloud_dark * 0.7);
			c += night_col * 1.5 * night;
			col = mix(col, c, density * horizon * mix(0.92, 1.0, cloud_dark));
		}
		// Overcast: a grey ceiling replaces what is left of the blue.
		float ceiling = smoothstep(0.75, 1.0, cloud_cover);
		vec3 grey = (ambient * 0.8 + sun_col * 0.25) * mix(0.9, 0.3, cloud_dark) * (0.85 + 0.3 * raw);
		col = mix(col, grey, ceiling * 0.85 * smoothstep(-0.02, 0.1, dir.y));
	}

	// Haze near the ground, and fog or rain closing in.
	float low = 1.0 - smoothstep(0.0, mix(0.12, 0.9, haze), abs(dir.y));
	col = mix(col, haze_color, clamp(low * (0.25 + haze) + haze * 0.6, 0.0, 1.0));
	if (dir.y < 0.0) {
		col = mix(col, haze_color * 0.6, smoothstep(0.0, -0.2, dir.y) * 0.7);
	}
	col += vec3(0.7, 0.75, 0.9) * flash * (0.5 + 0.5 * smoothstep(-0.1, 0.4, dir.y));
	COLOR = col * brightness;
}
