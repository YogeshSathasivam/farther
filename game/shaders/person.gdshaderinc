// People, near and far: bends the body with the bones of the pose sheet and dresses it in that person's colours.
// Pose sheet: one row a person, three dots a bone and hold, then (blink, mouth, wet, shown). Look sheet: one row a person.
render_mode cull_disabled;

uniform sampler2D pose_tex : filter_nearest, repeat_disable;
uniform sampler2D look_tex : filter_nearest, repeat_disable;
uniform sampler2DArray cloth_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2DArray surface_tex : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2DArray hair_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2DArray skin_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
#ifdef FAR
uniform sampler2D far_tex : filter_nearest, repeat_disable;
#endif

const float BROWS = 14.0; // the page of brows and lashes: after the styles in tools/art/people/wardrobe.py
varying flat vec4 kind; // page, sheet, slot, person
varying vec4 state; // shade, wet, shown, light from a lamp close above

const vec3 LAMP_LIGHT = vec3(0.92, 0.97, 1.0) * 0.35;
const int POSE_BONES = 37; // with the five places things are held at

#ifdef FAR
// A far triangle takes one colour from one place: that of a patch, not of a single thread.
#define PICK(tex, at) textureLod(tex, at, 4.5)
#else
#define PICK(tex, at) texture(tex, at)
#endif

#ifdef STILL
uniform vec4 looks[8];

void vertex() {
	// Blinks now and then.
	float t = TIME + 0.7 * sin(TIME * 0.37);
	float shut = 1.0 - smoothstep(0.03, 0.11, abs(mod(t, 3.9) - 0.2));
	VERTEX += CUSTOM2.xyz * (CUSTOM2.w > 1.5 ? 0.0 : (CUSTOM2.w > 0.5 ? shut : 0.0));
	vec4 code = floor(COLOR * 255.0 + 0.5);
	kind = vec4(code.xyz, 0.0);
	state = vec4(code.w / 255.0, 0.0, 1.0, 0.0);
}
#else
void bone(int row, int b, float w, inout vec4 a, inout vec4 c, inout vec4 d) {
	a += texelFetch(pose_tex, ivec2(b * 3, row), 0) * w;
	c += texelFetch(pose_tex, ivec2(b * 3 + 1, row), 0) * w;
	d += texelFetch(pose_tex, ivec2(b * 3 + 2, row), 0) * w;
}

void vertex() {
	int who = int(INSTANCE_CUSTOM.x + 0.5);
	vec4 more = texelFetch(pose_tex, ivec2(POSE_BONES * 3, who), 0);
	vec4 a = vec4(0.0), c = vec4(0.0), d = vec4(0.0);
#ifdef FAR
	int row = int(INSTANCE_CUSTOM.y + 0.5);
	int at = VERTEX_ID * 5;
	vec4 t0 = texelFetch(far_tex, ivec2(at, row), 0) * 255.0;
	vec4 t1 = texelFetch(far_tex, ivec2(at + 1, row), 0) * 255.0;
	vec4 t2 = texelFetch(far_tex, ivec2(at + 2, row), 0) * 255.0;
	vec4 code = floor(texelFetch(far_tex, ivec2(at + 3, row), 0) * 255.0 + 0.5);
	vec4 bw = texelFetch(far_tex, ivec2(at + 4, row), 0) * 255.0;
	vec3 p = vec3(t0.x + t0.y * 256.0, t0.z + t0.w * 256.0, t1.x + t1.y * 256.0) / 65535.0 * 4.0 - vec3(2.0, 1.0, 2.0);
	vec2 e = t1.zw / 255.0 * 2.0 - 1.0;
	vec3 n = vec3(e, 1.0 - abs(e.x) - abs(e.y));
	float under = max(-n.z, 0.0);
	n.xy += vec2(n.x >= 0.0 ? -under : under, n.y >= 0.0 ? -under : under);
	UV = vec2(t2.x + t2.y * 256.0, t2.z + t2.w * 256.0) / 65535.0;
	float w0 = bw.z / 255.0;
	bone(who, int(bw.x + 0.5), w0, a, c, d);
	bone(who, int(bw.y + 0.5), 1.0 - w0, a, c, d);
#else
	vec4 code = floor(COLOR * 255.0 + 0.5);
	vec3 p = VERTEX, n = NORMAL;
	p += CUSTOM2.xyz * (CUSTOM2.w > 1.5 ? more.y : (CUSTOM2.w > 0.5 ? more.x : 0.0));
	ivec4 b = ivec4(CUSTOM0 * 255.0 + 0.5);
	bone(who, b.x, CUSTOM1.x, a, c, d);
	bone(who, b.y, CUSTOM1.y, a, c, d);
	if (CUSTOM1.z > 0.0) {
		bone(who, b.z, CUSTOM1.z, a, c, d);
		bone(who, b.w, CUSTOM1.w, a, c, d);
	}
	vec3 t = TANGENT;
	TANGENT = normalize(vec3(dot(a.xyz, t), dot(c.xyz, t), dot(d.xyz, t)));
	t = BINORMAL;
	BINORMAL = normalize(vec3(dot(a.xyz, t), dot(c.xyz, t), dot(d.xyz, t)));
#endif
	VERTEX = vec3(dot(a, vec4(p, 1.0)), dot(c, vec4(p, 1.0)), dot(d, vec4(p, 1.0)));
	NORMAL = normalize(vec3(dot(a.xyz, n), dot(c.xyz, n), dot(d.xyz, n)));
	kind = vec4(code.xyz, float(who));
	state = vec4(code.w / 255.0, fract(more.z) / 0.98, more.w, floor(more.z) / 16.0);
}
#endif

void fragment() {
	if (state.z < 0.999) {
		// Coming or going far away: a fine pattern of holes rather than glass.
		float grain = fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715))));
		if (grain >= state.z) {
			discard;
		}
	}
	int who = int(kind.w + 0.5);
	int slot = int(kind.z + 0.5);
	int which = slot == 8 ? 7 : (slot == 7 || slot == 0 ? 0 : slot);
#ifdef STILL
	vec4 look = looks[which];
#else
	vec4 look = texelFetch(look_tex, ivec2(which, who), 0);
#endif
	float shade = state.x, wet = state.y;
	vec3 albedo;
	float rough = 0.85, shine = 0.4;
	if (kind.y < 0.5 || kind.y > 2.5) { // cloth, and the eyes on a page of their own
		vec4 t = PICK(cloth_tex, vec3(UV, kind.x));
		vec4 s = PICK(surface_tex, vec3(UV, kind.x));
		bool own = slot == 0;
		albedo = mix(t.rgb, own ? t.rgb : t.rgb * 4.0 * look.rgb, own ? 0.0 : t.a);
		rough = s.b;
		shade *= s.a;
#ifndef FAR
		NORMAL_MAP = vec3(s.rg, 1.0);
#endif
		if (kind.y > 2.5) {
			rough = 0.06;
			shine = 0.6;
			albedo *= 0.55 + 0.45 * state.x; // the lids shade the eye
		} else {
			albedo *= 1.0 - 0.45 * wet;
			rough = mix(rough, 0.42, wet * 0.7);
			BACKLIGHT = albedo * 0.1;
		}
	} else if (kind.y < 1.5) { // skin
#ifdef STILL
		vec4 tint = looks[0];
#else
		vec4 tint = texelFetch(look_tex, ivec2(0, who), 0);
#endif
		albedo = PICK(skin_tex, vec3(UV, tint.a >= 0.0 ? tint.a : kind.x)).rgb * tint.rgb;
		rough = mix(0.52, 0.3, wet);
		shine = 0.35;
		BACKLIGHT = albedo * vec3(0.17, 0.125, 0.105); // light goes a little way round and through
	} else { // hair, brows and lashes
		vec4 t = PICK(hair_tex, vec3(UV, kind.x));
#ifndef FAR
		if (t.a < 0.42) {
			discard;
		}
#endif
		albedo = t.rgb * 4.0 * look.rgb * (1.0 - 0.5 * wet);
		rough = mix(0.55, 0.32, wet);
		shine = 0.3;
		if (kind.x > BROWS - 0.5) { // hairs too fine to shine; lashes are always dark
			shine = 0.0;
			rough = 1.0;
			albedo = UV.y > 0.25 ? vec3(0.075, 0.045, 0.034) : mix(albedo * vec3(0.62, 0.58, 0.54), vec3(0.15, 0.095, 0.068), 0.4); // skin shows between them
		}
		BACKLIGHT = albedo * 0.25;
	}
	ALBEDO = albedo;
	if (state.w > 0.0) { // in a shelter with a lamp in its roof: no real light is worth it for so few
		float up = (mat3(INV_VIEW_MATRIX) * NORMAL).y;
		EMISSION = albedo * state.w * LAMP_LIGHT * (0.3 + 0.7 * smoothstep(-0.7, 0.9, up)) * max(shade, 0.3);
	}
	ROUGHNESS = rough;
	SPECULAR = shine;
	AO = max(shade, 0.3); // the deepest folds are dark, not black
	AO_LIGHT_AFFECT = 0.25;
}
