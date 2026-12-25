#include "land.h"

#include "../util/noise.h"

#include <algorithm>
#include <atomic>
#include <cmath>
#include <condition_variable>
#include <deque>
#include <functional>
#include <mutex>
#include <thread>

namespace godot {

using namespace fnoise;

namespace {

inline int64_t ifloor(double v) { return (int64_t)std::floor(v); }

inline uint64_t key(int64_t a, int64_t b) { return ((uint64_t)(uint32_t)a << 32) | (uint64_t)(uint32_t)b; }

const int REACH = 24; // how many points up or down a stream anything is known
const int CLIMB = 10; // how many points up from a hollow its edge is looked for
const int SPILL = 14; // and how many down the far side
const int MARGIN = 2 * REACH + CLIMB + SPILL + 4;
const double NEAR = 900.0; // streams further than this have no say in the ground
const double GATHER = 11.0; // land draining through a point before a stream shows as water
const double NECKS = 50000.0; // from one neck of land between the seas to the next

inline double sqr(double v) { return v * v; }

// Ridges and gullies running down a slope: stripes across the direction (sx, sz)
// in patches that fade into one another.
double gullies(uint64_t seed, double x, double z, double sx, double sz) {
	double fx = std::floor(x), fz = std::floor(z);
	double sum = 0.0, wsum = 0.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			uint64_t h = hash_combine(seed, (int64_t)fx + i, (int64_t)fz + j);
			double cx = fx + i + 0.5 + ((double)(h & 0xffff) / 65536.0 - 0.5) * 0.8;
			double cz = fz + j + 0.5 + ((double)((h >> 16) & 0xffff) / 65536.0 - 0.5) * 0.8;
			double dx = x - cx, dz = z - cz;
			double d2 = dx * dx + dz * dz;
			if (d2 > 1.2) {
				continue; // no patch reaches past the nine squares looked at
			}
			double w = sqr(1.0 - d2 / 1.2);
			double phase = (dx * sx + dz * sz) * 6.2831853 + (double)((h >> 32) & 0xffff) / 65536.0 * 2.2;
			sum += std::cos(phase) * w;
			wsum += w;
		}
	}
	return wsum > 1e-9 ? sum / wsum : 0.0;
}

} // namespace

Land::Land(uint64_t p_seed, double p_hilliness) :
		seed(p_seed), hilliness(p_hilliness) {
	static std::atomic<uint64_t> next{ 1 };
	token = next.fetch_add(1);
}

// ---------------------------------------------------------------------------
// The slow fields: seas, ranges, climate
// ---------------------------------------------------------------------------

void Land::raw_fields(double x, double z, Fields &f, double *lift) const {
	double wx = x + 4200.0 * perlin(seed + 1, x / 24000.0, z / 24000.0) + 800.0 * perlin(seed + 2, x / 5700.0, z / 5700.0);
	double wz = z + 4200.0 * perlin(seed + 3, x / 24000.0, z / 24000.0) + 800.0 * perlin(seed + 4, x / 5700.0, z / 5700.0);
	f.cont = fbm(seed + 11, wx / 56000.0, wz / 56000.0, 5) + 0.10;
	if (f.cont < 0.12) {
		// Necks of land, a wide and well bent net of them, part one sea from the next, so
		// that no country is ever cut off from the others by road.
		const double nx = wx + 15000.0 * perlin(seed + 12, x / 66000.0, z / 66000.0) + 20000.0 * hash01(seed, 0, 0, 13);
		const double nz = wz + 15000.0 * perlin(seed + 14, x / 66000.0, z / 66000.0) + 20000.0 * hash01(seed, 0, 0, 15);
		const double off = std::min(std::fabs(nx - NECKS * std::round(nx / NECKS)), std::fabs(nz - NECKS * std::round(nz / NECKS)));
		const double neck = lerp(-0.30, 0.10, 1.0 - smoothstep(3500.0, 13000.0, off)) + 0.035 * perlin(seed + 16, x / 5200.0, z / 5200.0);
		f.cont = std::max(f.cont, neck);
	}
	f.coast = smoothstep(-0.20, -0.03, f.cont);
	f.inland = smoothstep(-0.03, 0.22, f.cont);
	// Ranges are long belts, broken into massifs, with foothills on both sides.
	double tx = x + 17000.0 * perlin(seed + 21, x / 62000.0, z / 62000.0) + 2.0 * (wx - x), tz = z + 17000.0 * perlin(seed + 22, x / 62000.0, z / 62000.0) + 2.0 * (wz - z);
	double belt = fbm(seed + 23, (tx * 0.891 + tz * 0.454) / 26000.0, (tz * 0.891 - tx * 0.454) / 74000.0, 3);
	f.mount = smoothstep(0.03, 0.33, belt + 0.25 * f.inland - 0.13) * smoothstep(-0.01, 0.12, f.cont);
	f.hfield = clamp01(0.48 + 0.95 * fbm(seed + 37, x / 21000.0, z / 21000.0, 2));
	f.moist = fbm(seed + 43, wx / 44000.0, wz / 44000.0, 3) + 0.08;
	f.temp = fbm(seed + 47, x / 78000.0, z / 78000.0, 2) - 0.10 * f.mount;
	f.desert = smoothstep(0.10, 0.22, -f.moist) * smoothstep(-0.20, 0.02, f.temp) * (1.0 - f.mount) * smoothstep(-0.01, 0.08, f.cont);
	f.dune = 0.0;
	f.mesa = 0.0;
	if (f.desert > 0.0) {
		double kind = perlin(seed + 48, x / 17000.0, z / 17000.0);
		f.dune = f.desert * smoothstep(0.06, 0.22, kind);
		f.mesa = f.desert * smoothstep(0.04, 0.22, -kind);
	}
	f.cliff = smoothstep(0.02, 0.24, perlin(seed + 49, x / 9000.0, z / 9000.0)) * (1.0 - f.dune);
	if (lift) {
		*lift = f.mount > 0.0 ? clamp01(0.5 + 1.1 * fbm(seed + 53, x / 10500.0, z / 10500.0, 3)) : 0.0;
	}
}

// How high the country lies, before water has cut into it.
double Land::lie(double x, double z, const Fields &f, double lift) const {
	double h = lerp(-75.0, 4.0, f.coast) + 56.0 * f.inland;
	double hills = fbm(seed + 41, x / 6100.0, z / 6100.0, 2);
	h += hills * lerp(9.0, 95.0, f.hfield * f.hfield) * hilliness * smoothstep(-0.03, 0.10, f.cont) * (1.0 - 0.7 * f.desert);
	// Uneven enough for streams to find each other rather than run side by side.
	h += fbm(seed + 42, x / 2600.0, z / 2600.0, 2) * (lerp(7.0, 34.0, f.hfield) * (1.0 - 0.6 * f.desert) + 30.0 * f.mesa) * hilliness * lerp(0.45, 1.0, smoothstep(-0.03, 0.03, f.cont)) * smoothstep(-0.12, -0.06, f.cont);
	// Capes, coves and skerries.
	h += fbm(seed + 45, x / 1100.0, z / 1100.0, 2) * 9.0 * smoothstep(-0.10, -0.05, f.cont) * (1.0 - smoothstep(-0.01, 0.03, f.cont));
	h += f.mesa * 90.0;
	if (f.mount > 0.0) {
		double massif = ridged(seed + 54, x / 5200.0, z / 5200.0, 3) - 0.4;
		h += (f.mount * (330.0 + 560.0 * massif) + f.mount * f.mount * (200.0 + 900.0 * lift * lift)) * hilliness;
	}
	return h;
}

// Streams and valleys wander: the net of points is straight, the land is bent.
void Land::bend(double x, double z, double mount, double &ox, double &oz) const {
	const double a = 62.0, b = lerp(29.0, 18.0, mount), c = 46.0 * (1.0 - mount);
	ox = a * perlin(seed + 5, x / 1150.0, z / 1150.0) + b * perlin(seed + 6, x / 310.0, z / 310.0) + c * perlin(seed + 7, x / 455.0, z / 455.0);
	oz = a * perlin(seed + 8, x / 1150.0, z / 1150.0) + b * perlin(seed + 9, x / 310.0, z / 310.0) + c * perlin(seed + 10, x / 455.0, z / 455.0);
}

// ---------------------------------------------------------------------------
// Drainage
// ---------------------------------------------------------------------------

void Land::neighbour(int64_t i, int64_t j, int k, int64_t &oi, int64_t &oj) {
	static const int DI[2][6] = { { 1, -1, 0, -1, -1, 0 }, { 1, -1, 1, 0, 0, 1 } };
	static const int DJ[6] = { 0, 0, 1, 1, -1, -1 };
	oi = i + DI[j & 1][k];
	oj = j + DJ[k];
}

bool Land::Once::claim(uint64_t k) {
	LockWatch::taken(this);
	std::unique_lock<std::mutex> lock(m);
	if (keys.insert(k).second) {
		return true;
	}
	QuickLock::wait(cv, lock, [&] { return keys.count(k) == 0; });
	LockWatch::given(this);
	return false;
}

void Land::Once::done(uint64_t k) {
	LockWatch::given(this);
	{
		std::lock_guard<std::mutex> lock(m);
		keys.erase(k);
	}
	cv.notify_all();
}

std::shared_ptr<const Land::Patch> Land::make_patch(int64_t pi, int64_t pj) const {
	auto made = std::make_shared<Patch>();
	for (int j = 0; j < PATCH; j++) {
		for (int i = 0; i < PATCH; i++) {
			const int64_t gi = pi * PATCH + i, gj = pj * PATCH + j;
			uint64_t h = hash_combine(seed, gi, gj, 701);
			RawPoint &p = (*made)[(size_t)j * PATCH + i];
			p.x = ((double)gi + ((gj & 1) ? 0.5 : 0.0) + ((double)(h & 0xffff) / 65536.0 - 0.5) * 0.46) * NET;
			p.z = ((double)gj + ((double)((h >> 16) & 0xffff) / 65536.0 - 0.5) * 0.46) * ROW;
			Fields f;
			double lift;
			raw_fields(p.x, p.z, f, &lift);
			p.e = (float)lie(p.x, p.z, f, lift);
			p.cut = (float)((3.0 + 16.0 * f.hfield * f.hfield + 150.0 * f.mount) * hilliness * (1.0 - f.desert) + 105.0 * f.mesa);
			p.wet = (float)((0.35 + 0.9 * smoothstep(-0.15, 0.25, f.moist) + 0.5 * f.mount) * (1.0 - 0.93 * f.desert));
			p.dry = (float)f.desert;
			p.deep = (float)(45.0 + 130.0 * f.mount + 60.0 * f.mesa + 25.0 * f.hfield);
		}
	}
	return made;
}

// The patches i0..i1 by j0..j1, row by row. The first ones of a new country are many, and
// everything else waits for them, so a few threads share the work.
void Land::patches_for(int64_t i0, int64_t j0, int64_t i1, int64_t j1, std::vector<std::shared_ptr<const Patch>> &out) const {
	const int64_t w = i1 - i0 + 1;
	out.assign((size_t)(w * (j1 - j0 + 1)), nullptr);
	std::vector<size_t> missing;
	{
		std::shared_lock<QuickLock> lock(net_mtx);
		for (size_t n = 0; n < out.size(); n++) {
			auto it = patches.find(key(i0 + (int64_t)n % w, j0 + (int64_t)n / w));
			if (it != patches.end()) {
				out[n] = it->second;
			} else {
				missing.push_back(n);
			}
		}
	}
	if (missing.empty()) {
		return;
	}
	std::atomic<size_t> turn{ 0 };
	auto work = [&]() {
		for (size_t m = turn.fetch_add(1); m < missing.size(); m = turn.fetch_add(1)) {
			const size_t n = missing[m];
			out[n] = make_patch(i0 + (int64_t)n % w, j0 + (int64_t)n / w);
		}
	};
	std::vector<std::thread> help;
	const size_t hands = std::min<size_t>({ missing.size() / 12, std::max(1u, std::thread::hardware_concurrency() / 2) - 1, 5 });
	for (size_t t = 0; t < hands; t++) {
		help.emplace_back(work);
	}
	work();
	for (std::thread &t : help) {
		t.join();
	}
	std::unique_lock<QuickLock> lock(net_mtx);
	for (size_t n : missing) {
		out[n] = patches.emplace(key(i0 + (int64_t)n % w, j0 + (int64_t)n / w), out[n]).first->second;
	}
}

std::shared_ptr<const Land::Block> Land::block(int64_t bi, int64_t bj) const {
	const uint64_t k = key(bi, bj);
	while (true) {
		{
			std::shared_lock<QuickLock> lock(net_mtx);
			auto it = blocks.find(k);
			if (it != blocks.end()) {
				return it->second;
			}
		}
		if (!blocks_made.claim(k)) {
			continue;
		}
		std::shared_ptr<const Block> made;
		{
			std::shared_lock<QuickLock> lock(net_mtx); // done between the look and the claim?
			auto it = blocks.find(k);
			if (it != blocks.end()) {
				made = it->second;
			}
		}
		if (!made) {
			made = make_block(bi, bj);
			std::unique_lock<QuickLock> lock(net_mtx);
			blocks.emplace(k, made);
		}
		blocks_made.done(k);
		return made;
	}
}

std::shared_ptr<const Land::Block> Land::make_block(int64_t bi, int64_t bj) const {
	// Everything here looks a fixed number of points far, and the margin is wider than
	// all of that together, so a point comes out the same whichever block asks.
	const int N = BLOCK + 2 * MARGIN;
	const int64_t i0 = bi * BLOCK - MARGIN, j0 = bj * BLOCK - MARGIN;
	const double cx = (double)(bi * BLOCK) * NET, cz = (double)(bj * BLOCK) * ROW;
	std::vector<NetPoint> p((size_t)N * N);
	std::vector<float> cut((size_t)N * N), wet((size_t)N * N), dry((size_t)N * N), deep((size_t)N * N);
	int step[2][6];
	for (int odd = 0; odd < 2; odd++) {
		for (int q = 0; q < 6; q++) {
			int64_t oi, oj;
			neighbour(0, odd, q, oi, oj);
			step[odd][q] = (int)((oj - odd) * N + oi);
		}
	}
	auto next = [&](size_t n, int q) { return (size_t)((int64_t)n + step[(j0 + (int64_t)(n / N)) & 1][q]); };
	auto roomy = [&](size_t n, int need) {
		int a = (int)(n % N), b = (int)(n / N);
		return a >= need && b >= need && a < N - need && b < N - need;
	};
	{
		auto fdiv = [](int64_t v) { return v >= 0 ? v / PATCH : -((-v + PATCH - 1) / PATCH); };
		const int64_t pi0 = fdiv(i0), pj0 = fdiv(j0), pi1 = fdiv(i0 + N - 1), pj1 = fdiv(j0 + N - 1);
		std::vector<std::shared_ptr<const Patch>> held;
		patches_for(pi0, pj0, pi1, pj1, held);
		for (int j = 0; j < N; j++) {
			for (int i = 0; i < N; i++) {
				const int64_t a = i0 + i - pi0 * PATCH, b = j0 + j - pj0 * PATCH;
				const RawPoint &q = (*held[(size_t)((b / PATCH) * (pi1 - pi0 + 1) + a / PATCH)])[(size_t)((b % PATCH) * PATCH + a % PATCH)];
				const size_t n = (size_t)j * N + i;
				p[n].x = (float)(q.x - cx);
				p[n].z = (float)(q.z - cz);
				p[n].e = q.e;
				cut[n] = q.cut;
				wet[n] = q.wet;
				dry[n] = q.dry;
				deep[n] = q.deep;
			}
		}
	}
	// Down to the lowest neighbour.
	std::vector<int8_t> down(p.size(), -1);
	std::vector<uint32_t> pits;
	for (size_t n = 0; n < p.size(); n++) {
		if (!roomy(n, 1) || p[n].e < 0.0f) {
			continue;
		}
		float low = p[n].e;
		for (int q = 0; q < 6; q++) {
			float e = p[next(n, q)].e;
			if (e < low) {
				low = e;
				down[n] = (int8_t)q;
			}
		}
		if (down[n] < 0) {
			pits.push_back((uint32_t)n);
		}
	}
	for (size_t n = 0; n < p.size(); n++) {
		p[n].to = down[n];
	}
	// A hollow fills and spills over the lowest place on its edge, if that is not
	// too high to cut through; the way out then runs down to somewhere lower.
	struct Way {
		std::vector<uint32_t> line; // from the hollow to where it ends
		float lake;
	};
	std::vector<Way> ways;
	std::vector<std::pair<uint32_t, uint32_t>> basin; // point, and which entry it was reached from
	for (uint32_t pit : pits) {
		if (!roomy(pit, CLIMB + SPILL + 3)) {
			continue;
		}
		uint64_t h = hash_combine(seed, i0 + (int64_t)(pit % N), j0 + (int64_t)(pit / N), 702);
		double r = (double)(h & 0xffff) / 65536.0, r2 = (double)((h >> 16) & 0xffff) / 65536.0;
		basin.assign(1, { pit, UINT32_MAX });
		size_t from = 0;
		for (int c = 0; c < CLIMB; c++) {
			size_t to = basin.size();
			for (size_t b = from; b < to; b++) {
				for (int q = 0; q < 6; q++) {
					size_t u = next(basin[b].first, q);
					if (roomy(u, 1) && down[u] >= 0 && next(u, down[u]) == basin[b].first) {
						basin.push_back({ (uint32_t)u, (uint32_t)b });
					}
				}
			}
			from = to;
		}
		float best = p[pit].e + deep[pit];
		float rim = 1e9f;
		size_t best_b = SIZE_MAX, best_s = 0;
		for (size_t b = 0; b < basin.size(); b++) {
			size_t m = basin[b].first;
			for (int q = 0; q < 6; q++) {
				size_t s = next(m, q);
				float edge = std::max(p[m].e, p[s].e);
				if (down[m] >= 0 && next(m, down[m]) == s) {
					continue;
				}
				if (edge < rim && !(down[s] >= 0 && next(s, down[s]) == m)) {
					rim = edge;
				}
				if (edge >= best) {
					continue;
				}
				size_t t = s;
				bool ok = false;
				for (int c = 0; c < SPILL; c++) {
					if (p[t].e < p[pit].e) {
						ok = true;
						break;
					}
					if (down[t] < 0) {
						break;
					}
					t = next(t, down[t]);
				}
				if (ok) {
					best = edge;
					best_b = b;
					best_s = s;
				}
			}
		}
		Way w;
		w.lake = -1e9f;
		const float bottom = p[pit].e - cut[pit] * 0.3f;
		if (dry[pit] < 0.45f && (best_b == SIZE_MAX || r < 0.42)) {
			w.lake = bottom + (float)(r2 < 0.2 ? 16.0 + 14.0 * r : 6.0 + 9.0 * r);
			w.lake = std::max(bottom + 3.0f, std::min(w.lake, rim - cut[pit] * 0.3f + 2.0f));
		}
		if (best_b != SIZE_MAX) {
			for (uint32_t b = (uint32_t)best_b; b != UINT32_MAX; b = basin[b].second) {
				w.line.push_back(basin[b].first);
			}
			std::reverse(w.line.begin(), w.line.end());
			size_t t = best_s;
			while (true) {
				w.line.push_back((uint32_t)t);
				if (p[t].e < p[pit].e) {
					break;
				}
				t = next(t, down[t]);
			}
		} else {
			w.line.push_back(pit);
		}
		ways.push_back(std::move(w));
	}
	// The points between a hollow and its edge turn round; past the edge the way already leads down.
	for (const Way &w : ways) {
		for (size_t c = 0; c + 1 < w.line.size(); c++) {
			size_t a = w.line[c], b = w.line[c + 1];
			if (down[a] >= 0 && next(a, down[a]) == b) {
				break;
			}
			for (int q = 0; q < 6; q++) {
				if (next(a, q) == b) {
					p[a].to = (int8_t)q;
				}
			}
		}
	}
	std::vector<uint32_t> into(p.size(), UINT32_MAX);
	for (size_t n = 0; n < p.size(); n++) {
		if (p[n].to >= 0) {
			into[n] = (uint32_t)next(n, p[n].to);
		}
	}
	// How far down its stream each point is, and how much land drains through it.
	std::vector<float> a(p.size(), 0.0f), b(p.size());
	for (int pass = 0; pass < REACH; pass++) {
		std::fill(b.begin(), b.end(), 0.0f);
		for (size_t n = 0; n < p.size(); n++) {
			if (into[n] != UINT32_MAX) {
				b[into[n]] = std::max(b[into[n]], a[n] + 1.0f);
			}
		}
		a.swap(b);
	}
	for (size_t n = 0; n < p.size(); n++) {
		p[n].len = a[n];
	}
	a = wet;
	for (int pass = 0; pass < REACH; pass++) {
		b = wet;
		for (size_t n = 0; n < p.size(); n++) {
			if (into[n] != UINT32_MAX) {
				b[into[n]] += a[n];
			}
		}
		a.swap(b);
	}
	std::vector<float> bed(p.size()), half(p.size()), lake(p.size(), -1e9f);
	std::vector<uint8_t> hollow(p.size(), 0);
	for (size_t n = 0; n < p.size(); n++) {
		p[n].gather = a[n];
		half[n] = a[n] >= GATHER ? (float)(1.8 + 1.7 * std::sqrt(a[n] - GATHER)) : 0.0f;
		bed[n] = p[n].e < 0.0f ? p[n].e : std::max(p[n].e - cut[n] * (float)(1.0 - std::exp(-p[n].len / 7.0)), -2.0f);
	}
	const std::vector<float> first_bed = bed;
	for (const Way &w : ways) {
		size_t pit = w.line[0], end = w.line.back();
		float base = p[pit].e - cut[pit] * 0.3f;
		bed[pit] = base;
		if (w.lake > -1e8f) {
			hollow[pit] = 1;
			lake[pit] = w.lake;
		}
		if (w.line.size() < 2) {
			continue;
		}
		float top = w.lake > -1e8f ? w.lake - 0.4f : base;
		float low = std::min(p[end].e < 0.0f ? -0.5f : first_bed[end], top - 0.5f);
		for (size_t c = 1; c + 1 < w.line.size(); c++) {
			bed[w.line[c]] = std::min(bed[w.line[c]], top + (low - top) * (float)c / (float)(w.line.size() - 1));
		}
	}
	// Water never runs uphill, and a river never narrows to nothing.
	for (int pass = 0; pass < REACH; pass++) {
		a = bed;
		b = half;
		for (size_t n = 0; n < p.size(); n++) {
			size_t t = into[n];
			if (t == UINT32_MAX) {
				continue;
			}
			if (!hollow[n] && p[t].e >= 0.0f) {
				a[t] = std::min(a[t], bed[n] - 0.05f);
			}
			b[t] = std::max(b[t], half[n]);
		}
		bed.swap(a);
		half.swap(b);
	}
	for (int pass = 0; pass < 8; pass++) {
		std::vector<float> more = lake;
		for (size_t n = 0; n < p.size(); n++) {
			if (into[n] != UINT32_MAX && !hollow[n] && lake[into[n]] > -1e8f && bed[n] < lake[into[n]]) {
				more[n] = lake[into[n]];
			}
		}
		lake.swap(more);
	}
	auto made = std::make_shared<Block>();
	made->bi = bi;
	made->bj = bj;
	made->pts.resize((size_t)BLOCK * BLOCK);
	for (int j = 0; j < BLOCK; j++) {
		for (int i = 0; i < BLOCK; i++) {
			size_t n = (size_t)(j + MARGIN) * N + (i + MARGIN);
			NetPoint q = p[n];
			q.bed = bed[n];
			q.half = half[n];
			q.lake = lake[n];
			q.ins = 0;
			for (int d = 0; d < 6; d++) {
				if (into[next(n, d)] == n) {
					q.ins |= (uint8_t)(1 << d);
				}
			}
			made->pts[(size_t)j * BLOCK + i] = q;
		}
	}
	return made;
}

// All bends of all streams whose middle point lies in a box.
void Land::curves_near(double minx, double minz, double maxx, double maxz, std::vector<Curve> &out) const {
	const int64_t i0 = ifloor(minx / NET) - 1, i1 = ifloor(maxx / NET) + 1;
	const int64_t j0 = ifloor(minz / ROW) - 1, j1 = ifloor(maxz / ROW) + 1;
	const int PAD = 2; // the points a stream runs to, and the others that run there too
	const int64_t W = i1 - i0 + 1 + 2 * PAD, H = j1 - j0 + 1 + 2 * PAD;
	struct P {
		double x, z;
		const NetPoint *n;
	};
	std::vector<P> pts((size_t)(W * H));
	std::vector<std::shared_ptr<const Block>> held;
	{
		auto fdiv = [](int64_t a, int64_t b) { return a >= 0 ? a / b : -((-a + b - 1) / b); };
		const int64_t bi0 = fdiv(i0 - PAD, BLOCK), bi1 = fdiv(i1 + PAD, BLOCK), bj0 = fdiv(j0 - PAD, BLOCK), bj1 = fdiv(j1 + PAD, BLOCK);
		for (int64_t bj = bj0; bj <= bj1; bj++) {
			for (int64_t bi = bi0; bi <= bi1; bi++) {
				held.push_back(block(bi, bj));
			}
		}
		for (int64_t j = j0 - PAD; j <= j1 + PAD; j++) {
			for (int64_t i = i0 - PAD; i <= i1 + PAD; i++) {
				int64_t bi = fdiv(i, BLOCK), bj = fdiv(j, BLOCK);
				const Block &bl = *held[(size_t)((bj - bj0) * (bi1 - bi0 + 1) + (bi - bi0))];
				const NetPoint &n = bl.pts[(size_t)((j - bj * BLOCK) * BLOCK + (i - bi * BLOCK))];
				pts[(size_t)((j - j0 + PAD) * W + (i - i0 + PAD))] = { (double)(bi * BLOCK) * NET + n.x, (double)(bj * BLOCK) * ROW + n.z, &n };
			}
		}
	}
	auto get = [&](int64_t i, int64_t j) -> const P & { return pts[(size_t)((j - j0 + PAD) * W + (i - i0 + PAD))]; };
	// The largest stream coming into a point is the river itself; the others join it.
	auto main_into = [&](int64_t i, int64_t j) {
		const NetPoint &n = *get(i, j).n;
		int best = -1;
		float most = -1.0f;
		for (int q = 0; q < 6; q++) {
			if (n.ins & (1 << q)) {
				int64_t oi, oj;
				neighbour(i, j, q, oi, oj);
				float g = get(oi, oj).n->gather;
				if (g > most) {
					most = g;
					best = q;
				}
			}
		}
		return best;
	};
	for (int64_t j = j0; j <= j1; j++) {
		for (int64_t i = i0; i <= i1; i++) {
			const P &n = get(i, j);
			if (n.x < minx || n.x > maxx || n.z < minz || n.z > maxz) {
				continue;
			}
			const int main_in = main_into(i, j);
			const P *t = nullptr;
			bool main_out = true;
			if (n.n->to >= 0) {
				int64_t ti, tj, oi, oj;
				neighbour(i, j, n.n->to, ti, tj);
				t = &get(ti, tj);
				int q = main_into(ti, tj);
				neighbour(ti, tj, q, oi, oj);
				main_out = oi == i && oj == j;
			}
			const float end_half = t ? (main_out ? (t->n->half + n.n->half) * 0.5f : n.n->half) : n.n->half * (n.n->e < 0.0f ? 1.6f : 1.0f);
			for (int q = main_in < 0 ? -1 : 0; q < 6; q++) {
				if (q >= 0 && !(n.n->ins & (1 << q))) {
					continue;
				}
				Curve c;
				c.len = n.n->len;
				c.lake = n.n->lake > -1e8f ? n.n->lake : (t ? t->n->lake : -1e9f);
				c.id = hash_combine((uint64_t)(q + 2), i, j);
				c.x1 = n.x;
				c.z1 = n.z;
				c.b1 = n.n->bed;
				if (q < 0) {
					c.x0 = n.x;
					c.z0 = n.z;
					c.b0 = c.b1;
					c.h0 = 0.0f;
					c.h1 = n.n->half;
					c.h2 = end_half;
				} else {
					int64_t oi, oj;
					neighbour(i, j, q, oi, oj);
					const P &u = get(oi, oj);
					c.x0 = (u.x + n.x) * 0.5;
					c.z0 = (u.z + n.z) * 0.5;
					c.b0 = (u.n->bed + c.b1) * 0.5f;
					if (u.n->lake > -1e8f && n.n->lake < -1e8f) {
						c.b0 = std::max(c.b1, u.n->lake - 0.2f); // out of a lake the water starts from the lake's own level
					}
					if (q == main_in) {
						c.h0 = u.n->half > 0.0f ? (u.n->half + n.n->half) * 0.5f : 0.0f;
						c.h1 = n.n->half;
						c.h2 = end_half;
					} else {
						c.h0 = c.h1 = c.h2 = u.n->half;
					}
				}
				if (t) {
					c.x2 = (t->x + n.x) * 0.5;
					c.z2 = (t->z + n.z) * 0.5;
					c.b2 = (t->n->bed + c.b1) * 0.5f;
				} else {
					c.x2 = n.x;
					c.z2 = n.z;
					c.x1 = (c.x0 + n.x) * 0.5;
					c.z1 = (c.z0 + n.z) * 0.5;
					c.b2 = c.b1;
				}
				if (c.h1 <= 0.0f) {
					c.h2 = 0.0f; // a dry fold does not turn into a river between two points
				}
				out.push_back(c);
			}
		}
	}
}

// ---------------------------------------------------------------------------
// Tiles
// ---------------------------------------------------------------------------

std::shared_ptr<const Land::Tile> Land::make_tile(int level, int64_t ix, int64_t iz) const {
	auto t = std::make_shared<Tile>();
	const double scale = (double)(1 << (2 * level));
	const double step = 32.0 * scale, size = TILE * scale;
	t->step = step;
	const double ox = (double)ix * size, oz = (double)iz * size;
	const int F = FCELLS + 3;
	t->field.resize((size_t)F * F * NF);
	for (int j = 0; j < F; j++) {
		for (int i = 0; i < F; i++) {
			Fields f;
			raw_fields(ox + (i - 1) * step * 4.0, oz + (j - 1) * step * 4.0, f);
			const double v[NF] = { f.cont, f.coast, f.inland, f.mount, f.hfield, f.moist, f.temp, f.desert, f.dune, f.mesa, f.cliff };
			for (int n = 0; n < NF; n++) {
				t->field[((size_t)j * F + i) * NF + n] = (float)v[n];
			}
		}
	}
	const int B = level == 0 ? 7 : 1; // extra samples all round: three passes of smoothing, three of banks, one for slopes
	const int G = CELLS + 3, R = G + 2 * B;
	std::vector<float> raw((size_t)R * R), calm((size_t)R * R, 900.0f), sharp((size_t)R * R), lake((size_t)R * R, -1e9f), steep((size_t)R * R);
	std::vector<Curve> curves;
	const double lo = -(B + 1) * step, hi = size + (B + 1) * step;
	curves_near(ox + lo - NEAR - 700.0, oz + lo - NEAR - 700.0, ox + hi + NEAR + 700.0, oz + hi + NEAR + 700.0, curves);
	// Each bend as three straight pieces.
	struct Piece {
		float x, z, dx, dz, il2, b0, b1, w0, w1, len, lake;
		bool water;
	};
	std::vector<Piece> pieces;
	pieces.reserve(curves.size() * 3);
	for (const Curve &c : curves) {
		double px = c.x0, pz = c.z0, pb = c.b0, ph = c.h0;
		for (int k = 1; k <= 3; k++) {
			double s = k / 3.0, w0 = (1 - s) * (1 - s), w1 = 2 * s * (1 - s), w2 = s * s;
			double x = c.x0 * w0 + c.x1 * w1 + c.x2 * w2, z = c.z0 * w0 + c.z1 * w1 + c.z2 * w2;
			double bd = c.b0 * w0 + c.b1 * w1 + c.b2 * w2, h = c.h0 * w0 + c.h1 * w1 + c.h2 * w2;
			double l2 = (x - px) * (x - px) + (z - pz) * (z - pz);
			pieces.push_back({ (float)(px - ox), (float)(pz - oz), (float)(x - px), (float)(z - pz), l2 > 1e-6 ? (float)(1.0 / l2) : 0.0f, (float)pb, (float)(bd - pb), (float)ph, (float)(h - ph), c.len, c.lake, ph > 0.0 || h > 0.0 });
			px = x;
			pz = z;
			pb = bd;
			ph = h;
		}
	}
	const int BL = 8;
	std::vector<const Piece *> near;
	struct Spot {
		Fields f;
		float px, pz;
		double land, side, cap, toe, floor_w;
	};
	std::vector<Spot> spots((size_t)BL * BL);
	Lattice edge;
	edge.i0 = ix * FCELLS - 4;
	edge.j0 = iz * FCELLS - 4;
	edge.w = FCELLS + 9;
	edge.known.assign((size_t)edge.w * edge.w, 0);
	edge.v.resize((size_t)edge.w * edge.w * NF);
	std::vector<float> nearest_to;
	// The pieces near a block, laid out number by number, so that all of them are measured at once.
	std::vector<float> nx, nz, ndx, ndz, nil, nb0, nb1, nw0, nw1, nin, dist2, least, bed;
	for (int bj = 0; bj < R; bj += BL) {
		for (int bi = 0; bi < R; bi += BL) {
			// Where the samples of this block lie, and the shape of the valleys there.
			double x0 = 1e18, x1 = -1e18, z0 = 1e18, z1 = -1e18;
			double side0 = 1e18, side1 = 0.0, cap0 = 1e18, cap1 = 0.0, toe0 = 1e18, toe1 = 0.0, floor1 = 0.0, floor0 = 1e18;
			for (int j = bj; j < std::min(bj + BL, R); j++) {
				for (int i = bi; i < std::min(bi + BL, R); i++) {
					Spot &o = spots[(size_t)(j - bj) * BL + (i - bi)];
					Fields &f = o.f;
					const double lx = (i - B - 1) * step, lz = (j - B - 1) * step;
					// The same whichever tile this sample belongs to, so that tiles meet exactly.
					if (lx >= 0.0 && lz >= 0.0 && lx <= size && lz <= size) {
						sample_fields(*t, lx, lz, f);
					} else {
						edge_fields(ox + lx, oz + lz, step * 4.0, f, &edge);
					}
					double bx, bz;
					bend(ox + lx, oz + lz, f.mount, bx, bz);
					o.px = (float)(lx + bx);
					o.pz = (float)(lz + bz);
					o.land = smoothstep(-0.055, 0.01, f.cont);
					const double hf2 = f.hfield * f.hfield;
					const double foot = smoothstep(0.0, 0.35, f.mount), high = smoothstep(0.25, 0.85, f.mount);
					double side = lerp(0.035, 0.2, hf2) * (1.0 - 0.55 * f.desert) + 0.2 * foot + 0.45 * high;
					double cap = (lerp(10.0, 74.0, hf2) * (1.0 - 0.5 * f.desert) + 110.0 * foot + 620.0 * high) * hilliness;
					double toe = lerp(110.0, 30.0, foot);
					o.side = lerp(side, 1.5, f.mesa) * o.land * std::sqrt(hilliness);
					o.cap = lerp(cap, 118.0, f.mesa) * o.land;
					o.toe = lerp(toe, 14.0, f.mesa);
					o.floor_w = lerp(lerp(5.0, 3.2, foot), 6.0, f.mesa);
					x0 = std::min(x0, (double)o.px);
					x1 = std::max(x1, (double)o.px);
					z0 = std::min(z0, (double)o.pz);
					z1 = std::max(z1, (double)o.pz);
					side0 = std::min(side0, o.side);
					side1 = std::max(side1, o.side);
					cap0 = std::min(cap0, std::max(o.cap, 0.0));
					cap1 = std::max(cap1, o.cap);
					toe0 = std::min(toe0, o.toe);
					toe1 = std::max(toe1, o.toe);
					floor0 = std::min(floor0, o.floor_w);
					floor1 = std::max(floor1, o.floor_w);
				}
			}
			near.clear();
			nearest_to.clear();
			// The lowest any one stream is sure to keep the whole block, and how near one is for sure.
			double sure = 1e18, reach = 1e18;
			for (const Piece &q : pieces) {
				double ax = std::min(q.x, q.x + q.dx), bx = std::max(q.x, q.x + q.dx), az = std::min(q.z, q.z + q.dz), bz = std::max(q.z, q.z + q.dz);
				double dx = std::max({ ax - x1, x0 - bx, 0.0 }), dz = std::max({ az - z1, z0 - bz, 0.0 });
				const double d2 = dx * dx + dz * dz;
				if (d2 >= NEAR * NEAR) {
					continue;
				}
				near.push_back(&q);
				nearest_to.push_back((float)std::sqrt(d2));
				double far2 = 0.0;
				for (int c = 0; c < 4; c++) {
					const double cx = (c & 1 ? x1 : x0) - q.x, cz = (c & 2 ? z1 : z0) - q.z;
					const double at = clamp01((cx * q.dx + cz * q.dz) * q.il2);
					const double ex = cx - q.dx * at, ez = cz - q.dz * at;
					far2 = std::max(far2, ex * ex + ez * ez);
				}
				const double far = std::sqrt(far2) + 0.1;
				reach = std::min(reach, far);
				if (far < 650.0) {
					const double out = std::max(0.0, far - std::min(q.w0, q.w0 + q.w1) * 1.5 - 8.0 - floor0 * q.len);
					const double up = side1 * out * out / (out + toe0);
					sure = std::min(sure, std::max(q.b0, q.b0 + q.b1) + (q.water ? 1.0 : 0.2) + (cap1 > 0.01 ? std::min(up, cap1) : 0.0));
				}
			}
			// The rest can make no difference to any sample here: they are left out.
			float at_most2 = (float)(NEAR * NEAR);
			if (reach < 649.0 && level != 1) {
				at_most2 = (float)(reach * reach);
				size_t kept = 0;
				for (size_t k = 0; k < near.size(); k++) {
					const Piece &q = *near[k];
					const double d = std::max(nearest_to[k] - 0.1, 0.0), wide = std::max(q.w0, q.w0 + q.w1);
					const double out = std::max(0.0, d - wide * 1.5 - 8.0 - floor1 * q.len);
					const double up = side0 * out * out / (out + toe1);
					const double low = std::min(q.b0, q.b0 + q.b1) + (q.water ? 1.0 : 0.2) + up * cap0 / (up + cap0 + 1e-3);
					if (low < sure + 0.2 || (q.water && d - wide < 201.0)) {
						near[kept++] = near[k];
					}
				}
				near.resize(kept);
			}
			const size_t many = near.size();
			for (std::vector<float> *v : { &nx, &nz, &ndx, &ndz, &nil, &nb0, &nb1, &nw0, &nw1, &nin, &dist2, &least, &bed }) {
				v->resize(many);
			}
			for (size_t k = 0; k < many; k++) {
				const Piece &q = *near[k];
				nx[k] = q.x;
				nz[k] = q.z;
				ndx[k] = q.dx;
				ndz[k] = q.dz;
				nil[k] = q.il2;
				nb0[k] = q.b0 + (q.water ? 1.0f : 0.2f);
				nb1[k] = q.b1;
				nw0[k] = q.w0 * 1.5f + 8.0f;
				nw1[k] = q.w1 * 1.5f;
				nin[k] = q.len;
			}
			for (int j = bj; j < std::min(bj + BL, R); j++) {
				for (int i = bi; i < std::min(bi + BL, R); i++) {
					const Spot &o = spots[(size_t)(j - bj) * BL + (i - bi)];
					const Fields &f = o.f;
					const double lx = (i - B - 1) * step, lz = (j - B - 1) * step;
					const float px = o.px, pz = o.pz;
					const double land = o.land, side = o.side, cap = o.cap, toe = o.toe, floor_w = o.floor_w;
					double best = 1e9, gap = 900.0, lk = -1e9;
					float nearest2 = at_most2;
					{
						// How far off each stream is, and the lowest the land could possibly lie because of it.
						const float fside = (float)side, fcap = (float)std::max(cap, 0.0), ftoe = (float)toe, ffloor = (float)floor_w;
						const float *ax = nx.data(), *az = nz.data(), *adx = ndx.data(), *adz = ndz.data(), *ail = nil.data(), *ab0 = nb0.data(), *ab1 = nb1.data(), *aw0 = nw0.data(), *aw1 = nw1.data(), *ain = nin.data();
						float *od = dist2.data(), *ol = least.data(), *ob = bed.data();
						for (size_t k = 0; k < many; k++) {
							float ex = px - ax[k], ez = pz - az[k];
							float s = (ex * adx[k] + ez * adz[k]) * ail[k];
							s = s < 0.0f ? 0.0f : s;
							s = s > 1.0f ? 1.0f : s;
							ex -= adx[k] * s;
							ez -= adz[k] * s;
							const float d2 = ex * ex + ez * ez;
							float out = std::sqrt(d2) - aw0[k] - aw1[k] * s - ffloor * ain[k];
							out = out < 0.0f ? 0.0f : out;
							const float up = fside * out * out / (out + ftoe);
							const float bottom = ab0[k] + ab1[k] * s;
							od[k] = d2;
							ob[k] = bottom;
							ol[k] = bottom + up * fcap / (up + fcap + 1e-3f); // 1 - exp(-t) is never less than t / (1 + t)
						}
					}
					// The likeliest first; after it few of the others need the exact sum.
					size_t first = 0;
					for (size_t k = 1; k < many; k++) {
						if (least[k] < least[first] && dist2[k] <= (float)(NEAR * NEAR)) {
							first = k;
						}
					}
					for (size_t turn = 0; turn <= many && many > 0; turn++) {
						const size_t k = turn == 0 ? first : turn - 1;
						const float d2 = dist2[k];
						if (d2 > (float)(NEAR * NEAR) || (turn > 0 && k == first)) {
							continue;
						}
						nearest2 = std::min(nearest2, d2);
						const Piece *q = near[k];
						const bool may_win = (double)least[k] < best + 0.05;
						if (!may_win && !q->water) {
							continue;
						}
						const float s = std::clamp(((px - q->x) * q->dx + (pz - q->z) * q->dz) * q->il2, 0.0f, 1.0f);
						const double d = std::sqrt((double)d2);
						const double w = q->w0 + q->w1 * s;
						if (q->water) {
							gap = std::min(gap, d - w);
						}
						if (!may_win) {
							continue;
						}
						const double bottom = q->b0 + q->b1 * s + (q->water ? 1.0 : 0.2);
						double out = std::max(0.0, d - w * 1.5 - 8.0 - floor_w * q->len);
						double up = side * out * out / (out + toe);
						up = cap > 0.01 ? cap * (1.0 - std::exp(-up / cap)) : 0.0;
						if (d > 650.0) {
							up += sqr((d - 650.0) / 250.0) * 300.0;
						}
						if (bottom + up < best) {
							best = bottom + up;
							lk = q->lake;
						}
					}
					const double nearest = std::sqrt((double)nearest2);
					const double plain = land < 1.0 || nearest > 650.0 ? lie(ox + lx, oz + lz, f, 0.0) : 0.0;
					if (nearest > 650.0) {
						// No stream near: the lie of the land itself is the limit.
						best = std::min(best, plain + 60.0 + 900.0 * f.mount + 140.0 * f.mesa + (NEAR - nearest) * 2.0);
					}
					if (land < 1.0) {
						best = lerp(plain, best, land); // the sea bed
						lk = -1e9;
					}
					size_t n = (size_t)j * R + i;
					raw[n] = (float)best;
					calm[n] = (float)gap;
					sharp[n] = (float)std::max(smoothstep(0.12, 0.45, f.mount), smoothstep(0.2, 0.6, f.mesa));
					steep[n] = (float)f.mount;
					lake[n] = (float)lk;
				}
			}
		}
	}
	// Farmland and moor are rounded; mountains keep their edges.
	std::vector<float> soft = raw, tmp, held((size_t)R * R, -1e9f);
	if (level == 0) {
		for (int pass = 0; pass < 3; pass++) {
			tmp = soft;
			for (int j = 1; j + 1 < R; j++) {
				for (int i = 1; i + 1 < R; i++) {
					size_t n = (size_t)j * R + i;
					soft[n] = tmp[n] * 0.25f + (tmp[n - 1] + tmp[n + 1] + tmp[n - R] + tmp[n + R]) * 0.125f + (tmp[n - R - 1] + tmp[n - R + 1] + tmp[n + R - 1] + tmp[n + R + 1]) * 0.0625f;
				}
			}
		}
		for (size_t n = 0; n < soft.size(); n++) {
			soft[n] += (raw[n] - soft[n]) * sharp[n];
		}
	}
	// Where a lake would run out over a low place that is not its outlet, a bank holds it.
	for (int ring = 0; ring < 3 && level == 0; ring++) {
		tmp = soft;
		const std::vector<float> was_held = held;
		for (int j = 1; j + 1 < R; j++) {
			for (int i = 1; i + 1 < R; i++) {
				const size_t n = (size_t)j * R + i;
				if (lake[n] > tmp[n]) {
					continue;
				}
				float top = -1e9f;
				for (int q = -R; q <= R; q += R) {
					for (int e = -1; e <= 1; e++) {
						const size_t o = (size_t)((int64_t)n + q + e);
						if (lake[o] > tmp[o]) {
							top = std::max(top, lake[o]);
						} else if (ring > 0) {
							top = std::max(top, was_held[o]);
						}
					}
				}
				soft[n] = std::max(soft[n], top + (ring == 0 ? 1.2f : (ring == 1 ? 0.7f : -0.6f)));
				if (ring < 2 && top > -1e8f) {
					held[n] = top;
				}
			}
		}
	}
	t->ground.resize((size_t)G * G);
	bool any_lake = false;
	for (int j = 0; j < G; j++) {
		for (int i = 0; i < G; i++) {
			const size_t n = (size_t)(j + B) * R + (i + B);
			double h = soft[n];
			const double m = steep[n];
			if (m > 0.03 && level < 2) {
				// Rain has cut gullies straight down the slopes, and smaller ones into those.
				const double x = ox + (i - 1) * step, z = oz + (j - 1) * step;
				const double gx = (raw[n + 1] - raw[n - 1]) / (2.0 * step), gz = (raw[n + R] - raw[n - R]) / (2.0 * step);
				const double g = std::sqrt(gx * gx + gz * gz) + 1e-6;
				const double keep = smoothstep(0.03, 0.3, m) * smoothstep(0.05, 0.4, g) * smoothstep(20.0, 200.0, calm[n]);
				if (keep > 0.0) {
					const double sx = -gz / g, sz = gx / g;
					const double k1 = gullies(seed + 55, x / 430.0, z / 430.0, sx * 1.15, sz * 1.15);
					h += keep * 34.0 * (k1 - 0.2) * std::min(g * 1.6, 1.0);
					if (level == 0) {
						const double turn = k1 * 0.5;
						const double k2 = gullies(seed + 56, x / 190.0, z / 190.0, sx + gx / g * turn, sz + gz / g * turn);
						h += keep * 13.0 * k2 * std::min(g * 1.6, 1.0);
					}
				}
			}
			t->ground[(size_t)j * G + i] = (float)h;
			any_lake = any_lake || lake[n] > h - 12.0;
		}
	}
	if (any_lake && level < 2) {
		t->lakes.resize((size_t)G * G);
		t->shore.resize((size_t)G * G * 2);
		for (int j = 0; j < G; j++) {
			for (int i = 0; i < G; i++) {
				size_t n = (size_t)(j + B) * R + (i + B);
				const size_t o = (size_t)j * G + i;
				t->lakes[o] = lake[n] > soft[n] ? lake[n] : -1e9f;
				t->shore[o * 2] = lake[n] > -1e8f ? (float)smoothstep(1.0, 14.0, std::fabs(soft[n] - lake[n])) : 1.0f;
				t->shore[o * 2 + 1] = lake[n] > -1e8f ? (float)smoothstep(0.0, 1.5, lake[n] - soft[n]) : 0.0f;
			}
		}
	}
	if (level == 1) {
		t->gaps.resize((size_t)G * G);
		for (int j = 0; j < G; j++) {
			for (int i = 0; i < G; i++) {
				t->gaps[(size_t)j * G + i] = calm[(size_t)(j + B) * R + (i + B)];
			}
		}
	}
	if (level > 0) {
		return t;
	}
	// The rivers themselves, point by point, each moved to where the bends of the land put it.
	const double pad = 110.0;
	for (const Curve &c : curves) {
		if (c.h0 <= 0.0f && c.h1 <= 0.0f && c.h2 <= 0.0f) {
			continue;
		}
		double ax = std::min({ c.x0, c.x1, c.x2 }) - 170.0 - pad, bx = std::max({ c.x0, c.x1, c.x2 }) + 170.0 + pad;
		double az = std::min({ c.z0, c.z1, c.z2 }) - 170.0 - pad, bz = std::max({ c.z0, c.z1, c.z2 }) + 170.0 + pad;
		if (bx < ox || ax > ox + size || bz < oz || az > oz + size) {
			continue;
		}
		auto r = std::make_shared<Reach>();
		r->id = c.id;
		double rough = std::hypot(c.x1 - c.x0, c.z1 - c.z0) + std::hypot(c.x2 - c.x1, c.z2 - c.z1);
		int parts = std::max(2, (int)std::ceil(rough / 15.0));
		double was = 1e9;
		for (int k = 0; k <= parts; k++) {
			double s = (double)k / parts, w0 = (1 - s) * (1 - s), w1 = 2 * s * (1 - s), w2 = s * s;
			double qx = c.x0 * w0 + c.x1 * w1 + c.x2 * w2, qz = c.z0 * w0 + c.z1 * w1 + c.z2 * w2;
			// Worked out from the place itself, so that where one bend ends the next begins.
			Fields here;
			raw_fields(qx, qz, here);
			double x = qx, z = qz, dx, dz;
			for (int it = 0; it < 14; it++) {
				bend(x, z, here.mount, dx, dz);
				x = qx - dx;
				z = qz - dz;
			}
			double lv = std::max({ c.b0 * w0 + c.b1 * w1 + c.b2 * w2, (double)c.lake, SEA });
			lv = std::min(lv, was);
			was = lv;
			r->line.push_back({ x, z, (float)lv, (float)std::max(c.h0 * w0 + c.h1 * w1 + c.h2 * w2, 0.4), 0.0f });
		}
		for (size_t k = 0; k < r->line.size(); k++) {
			const auto &p0 = r->line[k > 0 ? k - 1 : 0], &p1 = r->line[std::min(k + 1, r->line.size() - 1)];
			r->line[k].fall = (float)((p0.level - p1.level) / std::max(std::hypot(p1.x - p0.x, p1.z - p0.z), 1.0));
		}
		r->into_lake = c.lake > -1e8f;
		bool touches = false;
		for (size_t k = 0; k + 1 < r->line.size(); k++) {
			const auto &p0 = r->line[k], &p1 = r->line[k + 1];
			double room = std::max(p0.half, p1.half) + pad;
			if (std::max(p0.x, p1.x) + room < ox || std::min(p0.x, p1.x) - room > ox + size || std::max(p0.z, p1.z) + room < oz || std::min(p0.z, p1.z) - room > oz + size) {
				continue;
			}
			touches = true;
			float dx = (float)(p1.x - p0.x), dz = (float)(p1.z - p0.z);
			t->segs.push_back({ (float)(p0.x - ox), (float)(p0.z - oz), dx, dz, std::max(std::sqrt(dx * dx + dz * dz), 0.01f), p0.level, p1.level, p0.half, p1.half });
		}
		if (touches) {
			t->reaches.push_back(r);
		}
	}
	if (!t->segs.empty()) {
		std::vector<std::vector<uint32_t>> bins(32 * 32);
		for (size_t n = 0; n < t->segs.size(); n++) {
			const Seg &s = t->segs[n];
			double room = std::max(s.h0, s.h1) + 80.0;
			int x0 = std::max(0, (int)std::floor((std::min(s.x, s.x + s.dx) - room) / 64.0)), x1 = std::min(31, (int)std::floor((std::max(s.x, s.x + s.dx) + room) / 64.0));
			int z0 = std::max(0, (int)std::floor((std::min(s.z, s.z + s.dz) - room) / 64.0)), z1 = std::min(31, (int)std::floor((std::max(s.z, s.z + s.dz) + room) / 64.0));
			for (int z = z0; z <= z1; z++) {
				for (int x = x0; x <= x1; x++) {
					bins[(size_t)z * 32 + x].push_back((uint32_t)n);
				}
			}
		}
		for (size_t n = 0; n < 32 * 32; n++) {
			t->first[n] = (uint32_t)t->list.size();
			t->list.insert(t->list.end(), bins[n].begin(), bins[n].end());
		}
		t->first[32 * 32] = (uint32_t)t->list.size();
	}
	return t;
}

const Land::Tile &Land::tile(int level, int64_t ix, int64_t iz) const {
	// Each thread keeps hold of the last few tiles it used, so most calls need no lock.
	struct Hold {
		uint64_t token = 0;
		int64_t ix = 0, iz = 0;
		int level = 0;
		std::shared_ptr<const Tile> t;
	};
	static thread_local Hold hold[16];
	Hold &h = hold[(size_t)((ix & 3) | ((iz & 1) << 2) | ((level > 0) << 3))];
	if (h.token == token && h.ix == ix && h.iz == iz && h.level == level && h.t) {
		return *h.t;
	}
	const uint64_t k = key(ix, iz);
	std::shared_ptr<const Tile> found;
	auto look = [&]() {
		std::shared_lock<QuickLock> lock(mtx);
		auto it = tiles[level].find(k);
		if (it != tiles[level].end()) {
			found = it->second;
		}
		return found != nullptr;
	};
	while (!look()) {
		if (!tiles_made[level].claim(k)) {
			continue;
		}
		if (!look()) {
			found = make_tile(level, ix, iz);
			std::unique_lock<QuickLock> lock(mtx);
			tiles[level].emplace(k, found);
		}
		tiles_made[level].done(k);
		break;
	}
	h.token = token;
	h.ix = ix;
	h.iz = iz;
	h.level = level;
	h.t = found;
	return *h.t;
}

// A smooth surface through the samples. gx, gz count samples from the corner of the tile.
double Land::sample(const std::vector<float> &grid, double gx, double gz) {
	const int G = CELLS + 3;
	int i = std::clamp((int)gx, 0, CELLS - 1), j = std::clamp((int)gz, 0, CELLS - 1);
	double u = gx - i, v = gz - j;
	auto weights = [](double t, double *w) {
		double t2 = t * t, t3 = t2 * t;
		w[0] = -0.5 * t + t2 - 0.5 * t3;
		w[1] = 1.0 - 2.5 * t2 + 1.5 * t3;
		w[2] = 0.5 * t + 2.0 * t2 - 1.5 * t3;
		w[3] = -0.5 * t2 + 0.5 * t3;
	};
	double a[4], b[4];
	weights(u, a);
	weights(v, b);
	const float *p = &grid[(size_t)j * G + i];
	double sum = 0.0;
	for (int r = 0; r < 4; r++, p += G) {
		sum += b[r] * (p[0] * a[0] + p[1] * a[1] + p[2] * a[2] + p[3] * a[3]);
	}
	return sum;
}

// Straight between the samples.
double Land::sample_flat(const std::vector<float> &grid, double gx, double gz) {
	const int G = CELLS + 3;
	const int i = std::clamp((int)gx, 0, CELLS - 1), j = std::clamp((int)gz, 0, CELLS - 1);
	const double u = gx - i, v = gz - j;
	const float *p = &grid[(size_t)(j + 1) * G + i + 1];
	return (p[0] * (1.0 - u) + p[1] * u) * (1.0 - v) + (p[G] * (1.0 - u) + p[G + 1] * u) * v;
}

static void set_fields(const double *o, Land::Fields &f) {
	f.cont = o[0];
	f.coast = o[1];
	f.inland = o[2];
	f.mount = o[3];
	f.hfield = o[4];
	f.moist = o[5];
	f.temp = o[6];
	f.desert = o[7];
	f.dune = o[8];
	f.mesa = o[9];
	f.cliff = o[10];
}

void Land::sample_fields(const Tile &t, double lx, double lz, Fields &f) {
	const int F = FCELLS + 3;
	double gx = lx / (t.step * 4.0) + 1.0, gz = lz / (t.step * 4.0) + 1.0;
	int i = std::clamp((int)std::floor(gx), 0, F - 2), j = std::clamp((int)std::floor(gz), 0, F - 2);
	double u = gx - i, v = gz - j;
	const float *a = &t.field[((size_t)j * F + i) * NF], *b = a + NF, *c = a + (size_t)F * NF, *d = c + NF;
	double o[NF];
	const double w0 = (1 - u) * (1 - v), w1 = u * (1 - v), w2 = (1 - u) * v, w3 = u * v;
	for (int n = 0; n < NF; n++) {
		o[n] = a[n] * w0 + b[n] * w1 + c[n] * w2 + d[n] * w3;
	}
	set_fields(o, f);
}

// The same as sample_fields gives, for a place outside the tile being made.
void Land::edge_fields(double x, double z, double fstep, Fields &f, Lattice *kept) const {
	double gx = x / fstep, gz = z / fstep;
	double i = std::floor(gx), j = std::floor(gz), u = gx - i, v = gz - j;
	double o[NF] = {};
	for (int k = 0; k < 4; k++) {
		double w = ((k & 1) ? u : 1.0 - u) * ((k & 2) ? v : 1.0 - v);
		if (w < 1e-12) {
			continue;
		}
		const int64_t a = kept ? (int64_t)i + (k & 1) - kept->i0 : -1, b = kept ? (int64_t)j + (k >> 1) - kept->j0 : -1;
		const bool fits = kept && a >= 0 && b >= 0 && a < kept->w && b < kept->w;
		const size_t at = fits ? (size_t)(b * kept->w + a) : 0;
		double own[NF];
		double *q = fits ? &kept->v[at * NF] : own;
		if (!fits || !kept->known[at]) {
			Fields g;
			raw_fields((i + (k & 1)) * fstep, (j + (k >> 1)) * fstep, g);
			const double all[NF] = { g.cont, g.coast, g.inland, g.mount, g.hfield, g.moist, g.temp, g.desert, g.dune, g.mesa, g.cliff };
			std::copy(all, all + NF, q);
			if (fits) {
				kept->known[at] = 1;
			}
		}
		for (int n = 0; n < NF; n++) {
			o[n] += (double)(float)q[n] * w;
		}
	}
	set_fields(o, f);
}

void Land::fields(double x, double z, Fields &f) const {
	int64_t ix = ifloor(x / TILE), iz = ifloor(z / TILE);
	sample_fields(tile(0, ix, iz), x - (double)ix * TILE, z - (double)iz * TILE, f);
}

void Land::near_water(const Tile &t, double lx, double lz, double slope, Water &w) const {
	if (!t.lakes.empty()) {
		const int G = CELLS + 3;
		int i = std::clamp((int)(lx / t.step), 0, CELLS - 1) + 1, j = std::clamp((int)(lz / t.step), 0, CELLS - 1) + 1;
		const float *p = &t.lakes[(size_t)j * G + i];
		w.lake = std::max({ p[0], p[1], p[G], p[G + 1] });
		const float *q = &t.shore[((size_t)j * G + i) * 2];
		const double u = lx / t.step - (i - 1), v = lz / t.step - (j - 1);
		const double a = (1 - u) * (1 - v), b = u * (1 - v), c = (1 - u) * v, d = u * v;
		w.shore = q[0] * a + q[2] * b + q[G * 2] * c + q[G * 2 + 2] * d;
		w.under = q[1] * a + q[3] * b + q[G * 2 + 1] * c + q[G * 2 + 3] * d;
	}
	if (t.segs.empty()) {
		return;
	}
	size_t bin = (size_t)std::clamp((int)(lz / 64.0), 0, 31) * 32 + (size_t)std::clamp((int)(lx / 64.0), 0, 31);
	float best = 1e9f, bs = 0.0f;
	const Seg *from = nullptr;
	const float px = (float)lx, pz = (float)lz;
	for (uint32_t n = t.first[bin]; n < t.first[bin + 1]; n++) {
		const Seg &s = t.segs[t.list[n]];
		float ex = px - s.x, ez = pz - s.z;
		float k = std::clamp((ex * s.dx + ez * s.dz) / (s.len * s.len), 0.0f, 1.0f);
		ex -= s.dx * k;
		ez -= s.dz * k;
		float d = std::sqrt(ex * ex + ez * ez) - (s.h0 + (s.h1 - s.h0) * k);
		// Highest bank and deepest cutting over every piece near, so that nothing jumps halfway between two rivers.
		const float lv = s.l0 + (s.l1 - s.l0) * k, off = std::max(d, 0.0f);
		w.bank = std::max(w.bank, (double)(lv + 0.22f * std::min(off, 4.0f) - 0.35f * std::max(off - 15.0f, 0.0f)) - 0.03 * sqr(std::max(off - 20.0, 0.0)));
		w.cut = std::min(w.cut, lv + 0.05 + off * slope + 0.25 * sqr(std::max(off - 25.0, 0.0))); // no longer felt by the time a piece leaves its square
		if (d < best) {
			best = d;
			from = &s;
			bs = k;
		}
	}
	if (from) {
		w.gap = best;
		w.level = from->l0 + (from->l1 - from->l0) * bs;
		w.half = from->h0 + (from->h1 - from->h0) * bs;
		w.tx = from->dx / from->len;
		w.tz = from->dz / from->len;
		w.fall = (from->l0 - from->l1) / from->len;
	}
}

// Everything smaller than a tile's samples: crags, dunes, ledges, sea cliffs, and the beds of rivers.
double Land::roughen(double x, double z, double g, const Fields &f, const Water &w) const {
	double h = g;
	const double m = f.mount;
	const double quiet = std::min(smoothstep(2.0, 75.0, w.gap), 0.35 + 0.65 * w.shore);
	const double land = smoothstep(-0.05, 0.02, f.cont);
	if (m > 0.02) {
		h += m * (ridged(seed + 62, x / 145.0, z / 145.0, 3) - 0.42) * 19.0 * hilliness * quiet;
	}
	h += fbm(seed + 44, x / 330.0, z / 330.0, 2) * lerp(3.0, 13.0, f.hfield * f.hfield) * hilliness * land * quiet * (1.0 - 0.7 * f.desert) * (1.0 - 0.6 * m);
	h += fbm(seed + 61, x / 74.0, z / 74.0, 3) * (1.1 + 3.4 * m) * (0.3 + 0.7 * f.coast) * (0.15 + 0.85 * quiet);
	if (f.dune > 0.01) {
		// Long crests across the wind: a slow climb, then a steep face in the lee.
		double way = (x * 0.78 + z * 0.62) / 210.0 + 1.5 * perlin(seed + 71, x / 760.0, z / 760.0) + 0.35 * perlin(seed + 73, x / 190.0, z / 190.0);
		double s = way - std::floor(way);
		double crest = s < 0.73 ? smoothstep(0.0, 0.73, s) : 1.0 - smoothstep(0.73, 1.0, s);
		double tall = 0.35 + 0.65 * smoothstep(-0.35, 0.45, perlin(seed + 72, x / 520.0, z / 520.0));
		h += f.dune * crest * tall * 19.0 * quiet;
	}
	if (f.mesa > 0.02) {
		// Hard and soft layers of rock.
		double layer = 21.0, v = (h + 5.0 * perlin(seed + 74, x / 900.0, z / 900.0)) / layer;
		double n = std::floor(v);
		// No two layers are alike: most weather to a slope, a few stand as cliffs, and those crumble in places.
		double hard = hash01(seed + 76, (int64_t)n, 3, 977);
		hard = 0.12 + 0.88 * hard * hard;
		hard *= 0.25 + 0.75 * smoothstep(-0.25, 0.2, perlin(seed + 77, x / 240.0 + n * 7.3, z / 240.0));
		h += (n + smoothstep(0.34, 0.66, v - n) - v) * layer * 0.85 * hard * smoothstep(0.1, 0.6, f.mesa) * quiet;
	}
	if (f.cliff > 0.02 && h > 0.6 && h < 60.0 && f.cont < 0.06) {
		double up = 34.0 * f.cliff * (0.75 + 0.5 * perlin(seed + 75, x / 380.0, z / 380.0));
		double fade = (1.0 - smoothstep(0.03, 0.06, f.cont)) * smoothstep(20.0, 75.0, w.gap);
		h += up * fade * smoothstep(1.4, 3.6, h) * (1.0 - smoothstep(20.0, 60.0, h));
	}
	if (w.gap < 75.0) {
		const double depth = 0.55 + 0.13 * w.half;
		if (w.gap < 0.0) {
			double across = clamp01(1.0 + w.gap / std::max(w.half, 0.5)); // 0 in the middle, 1 at the edge
			h = std::min(h, w.level - depth * (1.0 - across * across));
			h = std::max(h, lerp(w.level - depth * 1.6, h, w.under)); // a river keeps its bed, but not along the floor of a lake
		} else {
			// The land beside a river never lies below its water, until it reaches a lake or the sea.
			if (h < w.bank) {
				h = lerp(h, w.bank, (1.0 - w.under) * smoothstep(SEA, SEA + 0.6, w.level));
			}
			h = std::min(h, w.cut);
		}
	}
	return h;
}

double Land::height(double x, double z, const Fields &f, Water *out) const {
	int64_t ix = ifloor(x / TILE), iz = ifloor(z / TILE);
	const Tile &t = tile(0, ix, iz);
	double lx = x - (double)ix * TILE, lz = z - (double)iz * TILE;
	double g = sample(t.ground, lx / t.step, lz / t.step);
	Water w;
	near_water(t, lx, lz, 0.34 + 0.6 * f.mount + 0.8 * f.mesa, w);
	if (out) {
		*out = w;
	}
	return roughen(x, z, g, f, w);
}

double Land::height(double x, double z) const {
	Fields f;
	fields(x, z, f);
	return height(x, z, f);
}

double Land::height_coarse(double x, double z, double step, Fields &f) const {
	const int level = step < 48.0 ? 0 : (step < 200.0 ? 1 : 2);
	if (level == 0) {
		fields(x, z, f);
		return height(x, z, f);
	}
	const double size = TILE * (double)(1 << (2 * level));
	int64_t ix = ifloor(x / size), iz = ifloor(z / size);
	const Tile &t = tile(level, ix, iz);
	double lx = x - (double)ix * size, lz = z - (double)iz * size;
	sample_fields(t, lx, lz, f);
	return sample(t.ground, lx / t.step, lz / t.step);
}

double Land::survey(double x, double z, Fields &f, double &gap, double &lake) const {
	const double size = TILE * 4.0;
	const int64_t ix = ifloor(x / size), iz = ifloor(z / size);
	const Tile &t = tile(1, ix, iz);
	const double lx = x - (double)ix * size, lz = z - (double)iz * size;
	sample_fields(t, lx, lz, f);
	gap = sample_flat(t.gaps, lx / t.step, lz / t.step);
	Water w;
	near_water(t, lx, lz, 0.5, w); // no rivers are kept at this level, only lakes
	lake = w.lake;
	return sample(t.ground, lx / t.step, lz / t.step);
}

double Land::outlook(double x, double z, Fields &f) const {
	double lift;
	raw_fields(x, z, f, &lift);
	return lie(x, z, f, lift);
}

void Land::water(double x, double z, Water &w) const {
	int64_t ix = ifloor(x / TILE), iz = ifloor(z / TILE);
	near_water(tile(0, ix, iz), x - (double)ix * TILE, z - (double)iz * TILE, 0.5, w);
}

double Land::water_level(double x, double z, double h) const {
	Water w;
	water(x, z, w);
	if (w.gap < 0.0 && h < w.level + 0.02) {
		return std::max(w.level, w.lake);
	}
	if (w.lake > h) {
		return w.lake;
	}
	return h < SEA ? SEA : NAN;
}

double Land::lake_square(int level, int64_t ix, int64_t iz) const {
	int64_t tx = ifloor((double)ix / CELLS), tz = ifloor((double)iz / CELLS);
	const Tile &t = tile(level, tx, tz);
	if (t.lakes.empty()) {
		return -1e9;
	}
	const int G = CELLS + 3;
	const float *p = &t.lakes[(size_t)(iz - tz * CELLS + 1) * G + (size_t)(ix - tx * CELLS + 1)];
	return std::max({ p[0], p[1], p[G], p[G + 1] });
}

void Land::reaches(double minx, double minz, double maxx, double maxz, std::vector<std::shared_ptr<const Reach>> &out) const {
	std::vector<uint64_t> seen;
	for (int64_t iz = ifloor(minz / TILE); iz <= ifloor(maxz / TILE); iz++) {
		for (int64_t ix = ifloor(minx / TILE); ix <= ifloor(maxx / TILE); ix++) {
			const Tile &t = tile(0, ix, iz);
			for (const auto &r : t.reaches) {
				if (std::find(seen.begin(), seen.end(), r->id) != seen.end()) {
					continue;
				}
				bool in = false;
				for (const auto &p : r->line) {
					in = in || (p.x + p.half > minx && p.x - p.half < maxx && p.z + p.half > minz && p.z - p.half < maxz);
				}
				if (in) {
					seen.push_back(r->id);
					out.push_back(r);
				}
			}
		}
	}
}

size_t Land::tile_count() const {
	std::shared_lock<QuickLock> lock(mtx);
	return tiles[0].size() + tiles[1].size() + tiles[2].size();
}

namespace {

// Two threads that lend a hand with new land. They are never joined: they sleep until the game ends.
class Helpers {
	std::mutex m;
	std::condition_variable cv;
	std::deque<std::function<void()>> jobs;

public:
	static const int COUNT = 2;
	Helpers() {
		for (int i = 0; i < COUNT; i++) {
			std::thread([this] {
				for (;;) {
					std::function<void()> job;
					{
						std::unique_lock<std::mutex> lock(m);
						cv.wait(lock, [this] { return !jobs.empty(); });
						job = std::move(jobs.front());
						jobs.pop_front();
					}
					job();
				}
			}).detach();
		}
	}
	void add(std::function<void()> job) {
		{
			std::lock_guard<std::mutex> lock(m);
			jobs.push_back(std::move(job));
		}
		cv.notify_one();
	}
	static Helpers &get() {
		static Helpers *all = new Helpers();
		return *all;
	}
};

} // namespace

void Land::share(size_t count, const std::function<void(size_t)> &work) {
	if (count < 2) {
		if (count == 1) {
			work(0);
		}
		return;
	}
	struct All {
		std::function<void(size_t)> work;
		std::mutex m;
		std::condition_variable cv;
		size_t next = 0, count = 0;
		int busy = 0;
	};
	auto all = std::make_shared<All>();
	all->work = work;
	all->count = count;
	// A helper that comes when everything has been taken already touches nothing but the count.
	auto lend = [all]() {
		std::unique_lock<std::mutex> lock(all->m);
		while (all->next < all->count) {
			const size_t k = all->next++;
			all->busy++;
			lock.unlock();
			all->work(k);
			lock.lock();
			all->busy--;
		}
		all->cv.notify_all();
	};
	for (int i = 0; i < std::min<int>(Helpers::COUNT, (int)count - 1); i++) {
		Helpers::get().add(lend);
	}
	lend();
	std::unique_lock<std::mutex> lock(all->m);
	all->cv.wait(lock, [&] { return all->busy == 0; });
}

void Land::prepare(double minx, double minz, double maxx, double maxz) const {
	struct Work {
		std::vector<std::pair<int64_t, int64_t>> list;
		std::mutex m;
		std::condition_variable cv;
		size_t next = 0;
		int busy = 0;
	};
	auto work = std::make_shared<Work>();
	{
		std::shared_lock<QuickLock> lock(mtx);
		for (int64_t iz = ifloor(minz / TILE); iz <= ifloor(maxz / TILE); iz++) {
			for (int64_t ix = ifloor(minx / TILE); ix <= ifloor(maxx / TILE); ix++) {
				if (tiles[0].find(key(ix, iz)) == tiles[0].end()) {
					work->list.push_back({ ix, iz });
				}
			}
		}
	}
	if (work->list.size() < 2) {
		return;
	}
	// A helper that comes when everything has been taken already touches nothing but the list.
	auto lend = [this, work]() {
		std::unique_lock<std::mutex> lock(work->m);
		while (work->next < work->list.size()) {
			const auto at = work->list[work->next++];
			work->busy++;
			lock.unlock();
			tile(0, at.first, at.second);
			lock.lock();
			work->busy--;
		}
		work->cv.notify_all();
	};
	for (int i = 0; i < std::min<int>(Helpers::COUNT, (int)work->list.size() - 1); i++) {
		Helpers::get().add(lend);
	}
	lend();
	std::unique_lock<std::mutex> lock(work->m);
	work->cv.wait(lock, [&] { return work->busy == 0; });
}

// Forgets land far from a point. What is far is looked up beside the readers, then taken out one
// piece at a time, and the memory is given back without the lock: the wheels feel for the
// ground all the while and must never wait.
void Land::evict_far(double x, double z, double radius) const {
	auto drop = [&](auto &map, QuickLock &m, double w, double d, double far) {
		std::vector<uint64_t> keys;
		{
			std::shared_lock<QuickLock> lock(m);
			for (const auto &kv : map) {
				const double cx = ((double)(int32_t)(uint32_t)(kv.first >> 32) + 0.5) * w - x, cz = ((double)(int32_t)(uint32_t)kv.first + 0.5) * d - z;
				if (cx * cx + cz * cz > far * far) {
					keys.push_back(kv.first);
				}
			}
		}
		for (uint64_t k : keys) {
			typename std::decay_t<decltype(map)>::node_type gone; // let go of after the lock
			{
				std::unique_lock<QuickLock> lock(m);
				gone = map.extract(k);
			}
			std::this_thread::yield();
		}
	};
	for (int level = 0; level < 3; level++) {
		const double size = TILE * (double)(1 << (2 * level));
		drop(tiles[level], mtx, size, size, radius + size);
	}
	drop(blocks, net_mtx, BLOCK * NET, BLOCK * ROW, radius + 30000.0);
	drop(patches, net_mtx, PATCH * NET, PATCH * ROW, radius + 110000.0);
}

bool Land::nearest_country(double x, double z, int want, double &ox, double &oz) const {
	const double STRIDE = 2000.0;
	auto score = [&](double px, double pz) {
		Fields f;
		raw_fields(px, pz, f);
		const double land = smoothstep(0.0, 0.05, f.cont);
		const double farm = (1.0 - smoothstep(0.22, 0.42, f.hfield)) * smoothstep(-0.1, 0.05, f.moist) * (1.0 - f.mount) * smoothstep(0.03, 0.12, f.cont);
		switch (want) {
			case 1:
				return land * smoothstep(0.05, 0.2, f.moist) * (1.0 - farm) * (1.0 - smoothstep(0.35, 0.6, f.mount));
			case 2:
				return smoothstep(0.35, 0.75, f.mount);
			case 3:
				return f.desert;
			case 4:
				return smoothstep(-0.03, 0.0, f.cont) * (1.0 - smoothstep(0.02, 0.05, f.cont)) * (1.0 - 0.5 * f.desert);
			case 5:
				return farm;
			default:
				return land * (1.0 - f.mount) * (1.0 - f.desert) * smoothstep(0.2, 0.45, f.hfield) * smoothstep(-0.06, 0.05, f.moist);
		}
	};
	double best = 0.0;
	bool found = false;
	for (int ring = 0; ring <= 60; ring++) {
		for (int j = -ring; j <= ring; j++) {
			for (int i = -ring; i <= ring; i += (std::abs(j) == ring ? 1 : std::max(2 * ring, 1))) {
				double px = x + i * STRIDE, pz = z + j * STRIDE;
				double s = score(px, pz);
				if (s > 0.8) {
					// Prefer the middle of a stretch to its edge.
					s += 0.25 * (score(px + STRIDE, pz) + score(px - STRIDE, pz) + score(px, pz + STRIDE) + score(px, pz - STRIDE));
				}
				s -= ring * 0.01;
				if (s > best) {
					best = s;
					ox = px;
					oz = pz;
					found = true;
				}
			}
		}
		if (best > 1.5 - ring * 0.012 && ring > 0) {
			break;
		}
	}
	return found;
}

} // namespace godot
