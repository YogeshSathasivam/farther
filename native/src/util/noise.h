// Deterministic noise used by world generation. Everything is computed in
// doubles from integer hashes, so the same seed gives the same world on every
// machine and compiler.
#pragma once
#include <cmath>
#include <cstdint>

namespace fnoise {

inline uint64_t hash64(uint64_t x) {
	x ^= x >> 33;
	x *= 0xff51afd7ed558ccdULL;
	x ^= x >> 33;
	x *= 0xc4ceb9fe1a85ec53ULL;
	x ^= x >> 33;
	return x;
}

inline uint64_t hash_combine(uint64_t seed, int64_t a, int64_t b, uint64_t salt = 0) {
	uint64_t h = seed ^ (salt * 0x9e3779b97f4a7c15ULL);
	h = hash64(h ^ (uint64_t)a * 0xd6e8feb86659fd93ULL);
	h = hash64(h ^ (uint64_t)b * 0xa0761d6478bd642fULL);
	return h;
}

// Uniform double in [0, 1).
inline double hash01(uint64_t seed, int64_t a, int64_t b, uint64_t salt = 0) {
	return (double)(hash_combine(seed, a, b, salt) >> 11) * (1.0 / 9007199254740992.0);
}

inline double fade(double t) { return t * t * t * (t * (t * 6.0 - 15.0) + 10.0); }
inline double lerp(double a, double b, double t) { return a + (b - a) * t; }
inline double clamp01(double v) { return v < 0.0 ? 0.0 : (v > 1.0 ? 1.0 : v); }
inline double smoothstep(double e0, double e1, double x) {
	double t = clamp01((x - e0) / (e1 - e0));
	return t * t * (3.0 - 2.0 * t);
}

inline double grad(uint64_t seed, int64_t ix, int64_t iz, double dx, double dz) {
	uint64_t h = hash_combine(seed, ix, iz);
	// 16 evenly spread gradient directions.
	static const double gx[16] = { 1.0, 0.9239, 0.7071, 0.3827, 0.0, -0.3827, -0.7071, -0.9239, -1.0, -0.9239, -0.7071, -0.3827, 0.0, 0.3827, 0.7071, 0.9239 };
	static const double gz[16] = { 0.0, 0.3827, 0.7071, 0.9239, 1.0, 0.9239, 0.7071, 0.3827, 0.0, -0.3827, -0.7071, -0.9239, -1.0, -0.9239, -0.7071, -0.3827 };
	int i = (int)(h & 15);
	return gx[i] * dx + gz[i] * dz;
}

// Gradient noise in roughly [-1, 1].
inline double perlin(uint64_t seed, double x, double z) {
	double fx = std::floor(x), fz = std::floor(z);
	int64_t ix = (int64_t)fx, iz = (int64_t)fz;
	double dx = x - fx, dz = z - fz;
	double u = fade(dx), v = fade(dz);
	double n00 = grad(seed, ix, iz, dx, dz);
	double n10 = grad(seed, ix + 1, iz, dx - 1.0, dz);
	double n01 = grad(seed, ix, iz + 1, dx, dz - 1.0);
	double n11 = grad(seed, ix + 1, iz + 1, dx - 1.0, dz - 1.0);
	return lerp(lerp(n00, n10, u), lerp(n01, n11, u), v) * 1.4142;
}

inline double fbm(uint64_t seed, double x, double z, int octaves, double lacunarity = 2.0, double gain = 0.5) {
	double sum = 0.0, amp = 1.0, norm = 0.0;
	for (int i = 0; i < octaves; i++) {
		sum += amp * perlin(seed + (uint64_t)i * 1013ULL, x, z);
		norm += amp;
		amp *= gain;
		// Rotate each octave a little to hide grid alignment.
		double nx = x * 0.8 - z * 0.6, nz = x * 0.6 + z * 0.8;
		x = nx * lacunarity;
		z = nz * lacunarity;
	}
	return sum / norm;
}

// Ridged noise in [0, 1], sharp crests for mountains.
inline double ridged(uint64_t seed, double x, double z, int octaves, double lacunarity = 2.0, double gain = 0.5) {
	double sum = 0.0, amp = 1.0, norm = 0.0, prev = 1.0;
	for (int i = 0; i < octaves; i++) {
		double n = 1.0 - std::fabs(perlin(seed + (uint64_t)i * 7919ULL, x, z));
		n *= n;
		sum += n * amp * prev;
		norm += amp;
		prev = n;
		amp *= gain;
		double nx = x * 0.8 - z * 0.6, nz = x * 0.6 + z * 0.8;
		x = nx * lacunarity;
		z = nz * lacunarity;
	}
	return sum / norm;
}

} // namespace fnoise
