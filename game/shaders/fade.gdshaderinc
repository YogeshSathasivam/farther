// Fading things in and out without a sudden change, for shaders of solid things.
//
// The trick everywhere is the same grain: a fine even noise fixed to the screen. A thing that is 30% faded
// leaves out the 30% of its pixels with the lowest grain. Two things handing over to one another use
// fade_out() on the one that goes and fade_in() on the one that comes with the same share: every pixel then
// belongs to exactly one of them, and there is never a hole or a double.
//
// In vertex():   varying flat or smooth float share = fade_share(distance, start, room);
// In fragment(): if (fade_out(share, FRAGCOORD.xy)) { discard; }

float fade_grain(vec2 frag) {
	return fract(52.9829189 * fract(dot(floor(frag), vec2(0.06711056, 0.00583715))));
}

// 0 nearer than start, 1 farther than start + room, even in between.
float fade_share(float dist, float start, float room) {
	return clamp((dist - start) / max(room, 0.001), 0.0, 1.0);
}

// True where the thing that goes must leave its pixel out.
bool fade_out(float share, vec2 frag) {
	return share > 0.0 && fade_grain(frag) < share;
}

// True where the thing that comes must leave its pixel out.
bool fade_in(float share, vec2 frag) {
	return share < 1.0 && fade_grain(frag) >= share;
}
