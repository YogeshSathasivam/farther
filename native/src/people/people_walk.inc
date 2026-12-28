// How people get about: along a line, past each other, up to a kerb, and out of the way of cars. Part of people_sim.cpp.

static constexpr float BODY = 0.27f; // half a person's width with some air
static constexpr float CLEAR = 0.55f; // what they like to have between themselves and a car that goes by
static constexpr float SEES = 1.9f; // seconds ahead they notice a car coming at them

void PeopleSim::follow(int id, const PackedFloat64Array &points, double speed, double lat, double room_left, double room_right) {
	ERR_FAIL_COND(!alive(id));
	ERR_FAIL_COND(points.size() < 6);
	Folk &f = folk[id];
	f.path.clear();
	float at = 0.0f;
	for (int i = 0; i + 2 < points.size(); i += 3) {
		Spot s{ points[i], points[i + 2], (float)points[i + 1], 0.0f };
		if (!f.path.empty()) {
			const float step = (float)std::hypot(s.x - f.path.back().x, s.z - f.path.back().z);
			if (step < 0.02f) {
				continue;
			}
			at += step;
		}
		s.at = at;
		f.path.push_back(s);
	}
	if (f.path.size() < 2) {
		f.path.push_back(f.path[0]);
		f.path[1].at = 0.01f;
		f.path[1].x += 0.01;
	}
	f.leg_i = 0;
	f.gone = 0.0f;
	f.pace = (float)speed;
	f.lat_own = f.lat_want = f.lat_free = (float)lat;
	f.room_l = (float)room_left;
	f.room_r = (float)room_right;
	f.hold_at = 1e9f;
	f.told_held = false;
	f.doing = WALKING;
	f.homing = false;
	// Start from where the person stands, not from the line.
	Vector3 dir;
	const Spot s = on_path(f, 0.0f, dir);
	f.lat = (float)((f.x - s.x) * -dir.z + (f.z - s.z) * dir.x);
}

static constexpr double POST_CELL = 6.0;

static int64_t post_key(double x, double z) {
	return ((int64_t)std::floor(x / POST_CELL) << 32) ^ ((int64_t)std::floor(z / POST_CELL) & 0xffffffffll);
}

void PeopleSim::add_posts(int way, const PackedFloat64Array &list) {
	for (int i = 0; i + 2 < list.size(); i += 3) {
		posts[post_key(list[i], list[i + 1])].push_back({ list[i], list[i + 1], (float)list[i + 2], way });
	}
}

void PeopleSim::drop_posts(int way) {
	for (auto it = posts.begin(); it != posts.end();) {
		std::vector<Post> &v = it->second;
		v.erase(std::remove_if(v.begin(), v.end(), [way](const Post &p) { return p.way == way; }), v.end());
		it = v.empty() ? posts.erase(it) : std::next(it);
	}
}

// Picks the part of the pavement nearest their own that is clear of posts, benches and shelters just ahead.
void PeopleSim::look_for_posts(Folk &f) {
	f.lat_free = f.lat_own;
	Vector3 dir;
	const Spot s = on_path(f, f.gone, dir);
	struct Block {
		float from, to, worth;
	};
	Block blocks[48];
	int n = 0;
	const double cx = s.x + dir.x * 2.2, cz = s.z + dir.z * 2.2;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			auto it = posts.find(post_key(cx + i * POST_CELL, cz + j * POST_CELL));
			if (it == posts.end()) {
				continue;
			}
			for (const Post &p : it->second) {
				float along = (float)((p.x - s.x) * dir.x + (p.z - s.z) * dir.z);
				if (along < -0.45f || along > 5.0f || n == 48) {
					continue;
				}
				Vector3 d2;
				const Spot q = on_path(f, std::clamp(f.gone + along, 0.0f, f.path.back().at), d2);
				const float side = (float)((p.x - q.x) * -d2.z + (p.z - q.z) * d2.x);
				const float broad = p.r + BODY + 0.03f;
				if (side + broad > -f.room_l - 0.6f && side - broad < f.room_r + 0.6f) {
					blocks[n++] = { side - broad, side + broad, 6.0f - std::max(along, 0.0f) };
				}
			}
		}
	}
	if (n == 0) {
		return;
	}
	float best = 1e9f;
	// A little past the usual edge only when nothing else is free.
	for (float c = -f.room_l - 0.45f; c <= f.room_r + 0.46f; c += 0.09f) {
		float cost = std::fabs(c - f.lat_own) + 0.35f * std::fabs(c - f.lat);
		const float past = std::max(std::max(-f.room_l - c, c - f.room_r), 0.0f);
		cost += past > 0.0f ? 1.5f + past * 2.0f : 0.0f;
		for (int i = 0; i < n; i++) {
			if (c > blocks[i].from && c < blocks[i].to) {
				cost += blocks[i].worth;
			}
		}
		if (cost < best) {
			best = cost;
			f.lat_free = c;
		}
	}
}

// Never inside something solid, whatever pushed them there.
void PeopleSim::keep_off_posts(Folk &f) {
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			// Only squares they could touch.
			const double qx = f.x + i * 0.5, qz = f.z + j * 0.5;
			if ((i || j) && post_key(qx, qz) == post_key(f.x, f.z)) {
				continue;
			}
			auto it = posts.find(post_key(qx, qz));
			if (it == posts.end()) {
				continue;
			}
			for (const Post &p : it->second) {
				const float dx = (float)(f.x - p.x), dz = (float)(f.z - p.z);
				const float d2 = dx * dx + dz * dz, r = p.r + 0.2f;
				if (d2 < r * r && d2 > 1e-6f) {
					const float d = std::sqrt(d2);
					f.x += dx / d * (r - d);
					f.z += dz / d * (r - d);
				}
			}
		}
	}
}

void PeopleSim::set_kerb(int id, double at, double drop) {
	ERR_FAIL_COND(!alive(id));
	folk[id].kerb = (float)at;
	folk[id].drop = (float)drop;
}

void PeopleSim::hold(int id, double at) {
	ERR_FAIL_COND(!alive(id));
	Folk &f = folk[id];
	f.hold_at = at < 0.0 ? 1e9f : (float)at;
	f.told_held = false;
	if (f.doing == HELD) {
		f.doing = WALKING;
	}
}

void PeopleSim::set_gait(int id, int style, int idle) {
	ERR_FAIL_COND(!alive(id));
	ERR_FAIL_INDEX(idle, CLIPS);
	folk[id].gait = style;
	folk[id].idle = idle;
}

double PeopleSim::path_left(int id) const {
	ERR_FAIL_COND_V(!alive(id), 0.0);
	const Folk &f = folk[id];
	return f.path.empty() ? 0.0 : f.path.back().at - f.gone;
}

double PeopleSim::path_done(int id) const {
	ERR_FAIL_COND_V(!alive(id), 0.0);
	return folk[id].gone;
}

int PeopleSim::doing(int id) const {
	ERR_FAIL_COND_V(!alive(id), BUSY);
	return folk[id].doing;
}

void PeopleSim::set_loose(int id, bool on) {
	ERR_FAIL_COND(!alive(id));
	folk[id].loose = on;
}

void PeopleSim::set_threats(const PackedFloat64Array &list) {
	std::vector<Threat> before;
	before.swap(threats);
	for (int i = 0; i + 8 < list.size(); i += 9) {
		const double *p = list.ptr() + i;
		Threat t{ p[0], p[1], (float)p[2], (float)p[3], (float)p[4], (float)p[5], (float)p[6], (float)p[7], p[8] > 0.5 };
		const float v = std::sqrt(t.vx * t.vx + t.vz * t.vz);
		if (v > 1.5f) {
			t.tx = t.vx / v;
			t.tz = t.vz / v;
			for (const Threat &b : before) {
				const float gone = (float)std::hypot(t.x - b.x, t.z - b.z);
				if (gone > 3.0f || b.player != t.player || b.half_l != t.half_l || (b.tx == 0.0f && b.tz == 0.0f)) {
					continue;
				}
				t.bend = b.bend;
				if (gone > 0.01f) {
					const float turned = std::atan2(b.tx * t.tz - b.tz * t.tx, b.tx * t.tx + b.tz * t.tz);
					const float k = std::clamp(turned / gone, -0.16f, 0.16f);
					t.bend += (k - t.bend) * std::min(gone * 0.5f, 1.0f); // settles over a few metres
				}
				break;
			}
		}
		threats.push_back(t);
	}
}

PackedInt32Array PeopleSim::take_news() {
	PackedInt32Array a = news;
	news = PackedInt32Array();
	return a;
}

// Who stands within half_width of a line on the ground (x, z, x, z), for drivers looking ahead.
PackedInt32Array PeopleSim::near_line(const PackedFloat64Array &a, double half_width) const {
	PackedInt32Array out;
	ERR_FAIL_COND_V(a.size() != 4, out);
	const double dx = a[2] - a[0], dz = a[3] - a[1];
	const double l2 = std::max(dx * dx + dz * dz, 1e-6);
	for (int id = 0; id < MOST; id++) {
		const Folk &f = folk[id];
		if (!f.used || f.frame >= 0 || f.shown < 0.1f) {
			continue;
		}
		const double t = std::clamp(((f.x - a[0]) * dx + (f.z - a[1]) * dz) / l2, 0.0, 1.0);
		if (std::hypot(f.x - a[0] - dx * t, f.z - a[1] - dz * t) < half_width + BODY) {
			out.push_back(id);
		}
	}
	return out;
}

PeopleSim::Spot PeopleSim::on_path(Folk &f, float at, Vector3 &dir) const {
	const int n = (int)f.path.size();
	int i = std::clamp(f.leg_i, 0, n - 2);
	while (i < n - 2 && f.path[i + 1].at < at) {
		i++;
	}
	while (i > 0 && f.path[i].at > at) {
		i--;
	}
	f.leg_i = i;
	const Spot &a = f.path[i], &b = f.path[i + 1];
	const float l = std::max(b.at - a.at, 1e-4f);
	const float t = std::clamp((at - a.at) / l, 0.0f, 1.0f);
	dir = Vector3((float)(b.x - a.x) / l, 0.0f, (float)(b.z - a.z) / l);
	return { a.x + (b.x - a.x) * t, a.z + (b.z - a.z) * t, a.y + (b.y - a.y) * t, at };
}

// Steps to choose from, slowest first, for each way of walking.
static const int GAITS[4][5] = {
	{ C_WALK_SLOW, C_WALK, C_WALK_FAST, C_JOG, C_RUN },
	{ C_WALK_SLOW, C_WALK_F, C_WALK_F_FAST, C_JOG, C_RUN },
	{ C_WALK_OLD, C_WALK_OLD, C_WALK_SLOW, C_JOG, C_RUN },
	{ C_WALK_CHILD, C_WALK_CHILD, C_WALK_CHILD, C_JOG, C_RUN },
};

void PeopleSim::gait_clip(Folk &f, float speed) {
	if (speed < 0.12f) {
		change(f, f.idle, 0.3f);
		return;
	}
	const Library &lib = library();
	const float v = speed / (models[f.model].rig.leg * f.scale);
	int best = f.clip;
	float near = 1e9f;
	for (int c : GAITS[std::clamp(f.gait, 0, 3)]) {
		// The one it already uses is kept a little longer, so nobody dithers between two.
		const float d = std::fabs(std::log(v * lib.clips[c].seconds / lib.clips[c].stride)) - (c == f.clip ? 0.08f : 0.0f);
		if (d < near - 1e-4f) {
			near = d;
			best = c;
		}
	}
	change(f, best, 0.28f);
}

// Passing others: keep right of those who come, go round those who are slower, and never through anybody.
void PeopleSim::make_room(Folk &f, int id) {
	f.lat_want = f.lat_free;
	f.slow_for = 0;
	if (f.pushing) {
		return;
	}
	const float fx = -std::sin(f.yaw), fz = -std::cos(f.yaw);
	float free = 1.0f;
	// Where it is too narrow for all, they turn a shoulder after a moment and squeeze by.
	const float squeeze = std::clamp((f.stuck - 0.5f) / 1.2f, 0.0f, 1.0f);
	const float gap = 0.72f - 0.30f * squeeze, broad = 0.55f - 0.27f * squeeze;
	for (int k = 0; k < MOST; k++) {
		const Folk &o = folk[k];
		if (!o.used || k == id || o.frame >= 0 || o.shown < 0.3f) {
			continue;
		}
		const float dx = (float)(o.x - f.x), dz = (float)(o.z - f.z);
		const float d2 = dx * dx + dz * dz;
		if (d2 > 12.0f) {
			continue;
		}
		const float ahead = dx * fx + dz * fz;
		const float side = dx * -fz + dz * fx; // to the right
		if (ahead < 0.05f || std::fabs(side) > 0.75f) {
			continue;
		}
		const float ox = -std::sin(o.yaw), oz = -std::cos(o.yaw);
		const bool meets = o.now > 0.2f && ox * fx + oz * fz < -0.3f;
		// To the side with more room; two who meet both go the same way round.
		const float to = meets ? 1.0f : (side > 0.0f ? -1.0f : 1.0f);
		const float need = gap - to * -side;
		float want = f.lat + to * std::max(0.0f, need);
		if (want > f.room_r || want < -f.room_l) {
			want = f.lat - to * std::max(0.0f, gap + to * -side);
		}
		f.lat_want = std::clamp(want, -f.room_l, f.room_r);
		if (std::fabs(side) < broad && ahead < 1.5f) {
			const float same = std::max(0.0f, o.now * (ox * fx + oz * fz));
			free = std::min(free, ahead < 0.62f ? 0.0f : std::max(same / std::max(f.pace, 0.1f), (ahead - 0.55f) / 1.0f));
		}
	}
	if (f.stuck > 3.0f) {
		free = std::max(free, 0.35f);
	}
	f.slow_for = (int)(1000.0f * (1.0f - std::clamp(free, 0.0f, 1.0f)));
}

// True while a car is coming at them and they see to nothing else.
// Whether a wall or a post stands within some metres that way.
bool PeopleSim::walled(const Folk &f, float dx, float dz, float far) const {
	for (float at = 0.3f; at < far + 0.3f; at += 0.35f) {
		const double x = f.x + dx * at, z = f.z + dz * at;
		auto it = posts.find(post_key(x, z));
		if (it == posts.end()) {
			continue;
		}
		for (const Post &p : it->second) {
			if (std::hypot(p.x - x, p.z - z) < p.r + 0.2) {
				return true;
			}
		}
	}
	return false;
}

bool PeopleSim::get_clear(Folk &f, int id, float dt) {
	int from = -1;
	float soon = 1e9f, out_x = 0.0f, out_z = 0.0f, need = 0.0f;
	for (int i = 0; i < (int)threats.size(); i++) {
		const Threat &t = threats[i];
		const float dx = (float)(f.x - t.x), dz = (float)(f.z - t.z);
		if (dx * dx + dz * dz > 150.0f * 150.0f) {
			continue;
		}
		const float v = std::sqrt(t.vx * t.vx + t.vz * t.vz);
		if (v < 0.6f) {
			continue;
		}
		float wx = t.vx / v, wz = t.vz / v;
		const float ahead = dx * wx + dz * wz;
		float side = dx * -wz + dz * wx;
		if (ahead > 0.0f && t.bend != 0.0f) {
			// It is in a bend: whoever stands beside the road there is not in its way.
			const float turned = std::clamp(ahead * t.bend, -0.9f, 0.9f);
			side -= 0.5f * turned * ahead;
			const float c = std::cos(turned), s = std::sin(turned), ox = wx;
			wx = ox * c - wz * s;
			wz = ox * s + wz * c;
		}
		// How wide and long the car is the way it moves; sliding sideways it sweeps with its length.
		const float c = std::fabs(t.vx * t.hx + t.vz * t.hz) / v, sn = std::sqrt(std::max(0.0f, 1.0f - c * c));
		const float wide = t.half_w * c + t.half_l * sn + BODY;
		const float along = t.half_l * c + t.half_w * sn;
		const float when = (ahead - along - BODY) / v;
		if (when > SEES || ahead < -along) {
			continue;
		}
		// The further off, the less sure where it will go: only what comes straight at them counts.
		const float margin = CLEAR * std::clamp(v / 6.0f, 0.35f, 1.0f);
		if (std::fabs(side) > wide + margin) {
			continue;
		}
		if (when < soon) {
			soon = when;
			from = i;
			const float k = side >= 0.0f ? 1.0f : -1.0f;
			out_x = -wz * k;
			out_z = wx * k;
			need = wide + margin + 0.15f - std::fabs(side);
		}
	}
	if (from < 0) {
		return false;
	}
	const bool fresh = f.doing != CLEARING;
	if (fresh) {
		if (f.doing == BUSY) {
			f.homing = true;
			f.home_x = f.x;
			f.home_z = f.z;
			f.home_yaw = f.yaw;
		}
		// Across in front of the car only when a wall stands in the shorter way out.
		if (!posts.empty() && walled(f, out_x, out_z, need)) {
			const Threat &t = threats[from];
			const float wide = 2.0f * (t.half_w + BODY + CLEAR) - need;
			if (wide / std::max(soon, 0.05f) < 7.5f && !walled(f, -out_x, -out_z, wide)) {
				out_x = -out_x;
				out_z = -out_z;
				need = wide + 0.15f;
			}
		}
		f.flee_x = out_x;
		f.flee_z = out_z;
		f.flee_from = from;
	} else if (out_x * f.flee_x + out_z * f.flee_z < 0.0f) {
		// Already on the way out to the other side: finish that.
		const Threat &t = threats[from];
		need = 2.0f * (t.half_w + BODY + CLEAR) - need + 0.3f;
		out_x = f.flee_x;
		out_z = f.flee_z;
	}
	f.flee_x = out_x;
	f.flee_z = out_z;
	const float v = std::clamp(need / std::max(soon * 0.8f, 0.10f), 1.2f, 8.5f);
	f.flee_v = std::max(f.flee_v, v);
	if (fresh) {
		f.flee_v = v;
		f.flee_t = 0.0f;
		news.push_back(id);
		news.push_back(v > 3.2f ? N_LEAP : N_FRIGHT);
		news.push_back(from);
		f.doing = CLEARING;
		if (v > 3.2f) {
			change(f, C_JUMP, 0.08f);
			f.clip_at = 0.12f;
		}
	}
	f.flee_t += dt;
	f.calm = 1.6f + 1.2f * roll(f);
	return true;
}

// The last word: nobody is ever inside a car.
void PeopleSim::keep_out(Folk &f, int id, float dt) {
	for (const Threat &t : threats) {
		const float dx = (float)(f.x - t.x), dz = (float)(f.z - t.z);
		const float a = dx * t.hx + dz * t.hz, b = dx * -t.hz + dz * t.hx;
		const float la = t.half_l + BODY, lb = t.half_w + BODY;
		if (std::fabs(a) >= la || std::fabs(b) >= lb) {
			continue;
		}
		const float ka = la - std::fabs(a), kb = lb - std::fabs(b);
		const float v = std::sqrt(t.vx * t.vx + t.vz * t.vz);
		float mx, mz;
		if (kb <= ka || v > 1.0f) {
			const float s = b >= 0.0f ? kb : -kb;
			mx = -t.hz * s;
			mz = t.hx * s;
		} else {
			const float s = a >= 0.0f ? ka : -ka;
			mx = t.hx * s;
			mz = t.hz * s;
		}
		f.x += mx;
		f.z += mz;
		// Moved further than legs could: they were as good as boxed in, so they are gone before anyone sees it.
		if (std::sqrt(mx * mx + mz * mz) > 0.10f + 9.0f * dt) {
			f.shown = 0.0f;
			if (f.kept) {
				news.push_back(id);
				news.push_back(N_HIDDEN);
				news.push_back(-1);
				continue;
			}
			f.used = false;
			living--;
			news.push_back(id);
			news.push_back(N_GONE);
			news.push_back(-1);
			return;
		}
	}
}

static inline float turn_to(float yaw, float want, float most) {
	const float d = std::remainder(want - yaw, 6.2831853f);
	return yaw + std::clamp(d, -most, most);
}

void PeopleSim::walk(Folk &f, int id, float dt) {
	if (dt <= 0.0f) {
		return;
	}
	const double ox = f.x, oz = f.z;
	if (!threats.empty() && get_clear(f, id, dt)) {
		const float run = std::min(f.flee_v, 2.5f + f.flee_t * 60.0f); // legs need a moment
		f.x += f.flee_x * run * dt;
		f.z += f.flee_z * run * dt;
		f.yaw = turn_to(f.yaw, std::atan2(-f.flee_x, -f.flee_z), 11.0f * dt);
		f.now = run;
		if (f.clip != C_JUMP) {
			gait_clip(f, run);
		} else if (f.clip_at >= 1.0f) {
			gait_clip(f, run);
		}
		f.speed = run;
	} else if (f.doing == CLEARING) {
		f.doing = SHAKEN;
		f.now = 0.0f;
		f.speed = 0.0f;
		f.flee_v = 0.0f;
		change(f, C_STARTLE, 0.2f);
	} else if (f.doing == SHAKEN) {
		f.calm -= dt;
		// Watching the car go.
		if (f.flee_from >= 0 && f.flee_from < (int)threats.size()) {
			const Threat &t = threats[f.flee_from];
			const float want = std::atan2((float)(f.x - t.x), (float)(f.z - t.z));
			f.want_yaw = std::clamp(std::remainder(want - f.yaw, 6.2831853f) * DEG, -70.0f, 70.0f);
		}
		if (f.clip == C_STARTLE && f.clip_at >= 1.0f) {
			change(f, f.idle, 0.4f);
		}
		if (f.calm <= 0.0f) {
			f.want_yaw = 0.0f;
			if (f.path.empty() && !f.homing) {
				f.doing = BUSY;
				change(f, f.idle, 0.4f);
			} else {
				f.doing = BACK;
				f.flee_t = 0.0f;
			}
		}
	} else if (f.doing == BACK && f.homing) {
		// Back to where they stood, and turned the same way.
		const float tx = (float)(f.home_x - f.x), tz = (float)(f.home_z - f.z), l = std::sqrt(tx * tx + tz * tz);
		f.flee_t += dt;
		if (l > 0.04f && f.flee_t < 9.0f) { // or something stands there now
			f.now = towards(f.now, std::min(std::max(f.pace, 1.6f), 0.35f + l * 1.6f), 3.0f, dt);
			const float step = std::min(f.now * dt, l);
			f.x += tx / l * step;
			f.z += tz / l * step;
			f.yaw = turn_to(f.yaw, std::atan2(-tx, -tz), 4.5f * dt);
			f.speed = f.now;
			gait_clip(f, f.now);
		} else {
			f.now = f.speed = 0.0f;
			change(f, f.idle, 0.4f);
			f.yaw = turn_to(f.yaw, f.home_yaw, 3.0f * dt);
			if (std::fabs(std::remainder(f.home_yaw - f.yaw, 6.2831853f)) < 0.03f) {
				f.homing = false;
				f.doing = BUSY;
			}
		}
	} else if (f.doing == BACK && !f.path.empty()) {
		// Back to their own line by the shortest way that still goes on.
		Vector3 dir;
		const Spot s = on_path(f, f.gone, dir);
		const float along = (float)((f.x - s.x) * dir.x + (f.z - s.z) * dir.z);
		f.gone = std::clamp(f.gone + along, 0.0f, f.path.back().at);
		const Spot g = on_path(f, std::min(f.gone + 1.6f, f.path.back().at), dir);
		const float tx = (float)(g.x - f.x) - dir.z * f.lat_own, tz = (float)(g.z - f.z) + dir.x * f.lat_own;
		const float l = std::sqrt(tx * tx + tz * tz);
		const Spot h = on_path(f, f.gone, dir);
		f.lat = (float)((f.x - h.x) * -dir.z + (f.z - h.z) * dir.x);
		// Who jumped on past the end of the line, or back before its start, is not on it, however straight ahead that was.
		const float beyond = std::fabs((float)((f.x - h.x) * dir.x + (f.z - h.z) * dir.z));
		f.flee_t += dt;
		if (l < 0.3f || f.flee_t > 9.0f || (beyond < 0.3f && f.lat > -f.room_l - 0.05f && f.lat < f.room_r + 0.05f)) {
			f.doing = WALKING;
		} else {
			f.now = towards(f.now, std::max(f.pace, 1.6f), 3.0f, dt);
			f.x += tx / l * f.now * dt;
			f.z += tz / l * f.now * dt;
			f.yaw = turn_to(f.yaw, std::atan2(-tx, -tz), 4.5f * dt);
			f.speed = f.now;
			gait_clip(f, f.now);
		}
	} else if ((f.doing == WALKING || f.doing == HELD || f.doing == ARRIVED) && !f.path.empty()) {
		if (!posts.empty() && (tick + id) % 8 == 0) {
			look_for_posts(f);
		}
		make_room(f, id);
		const float stop = std::min(f.hold_at, f.path.back().at);
		const float left = stop - f.gone;
		float want = f.pace * (1.0f - f.slow_for * 0.001f);
		want = std::min(want, std::sqrt(std::max(0.0f, left - 0.02f) * 1.8f));
		f.now += std::clamp(want - f.now, -2.4f * dt, 1.6f * dt);
		if (f.now < 0.05f && want < 0.05f) {
			f.now = 0.0f;
		}
		f.gone = std::min(f.gone + f.now * dt, stop);
		// Aside only while walking, and no faster than a stroll.
		f.stuck = f.slow_for > 600 && left > 0.4f ? std::min(f.stuck + dt, 4.0f) : std::max(0.0f, f.stuck - dt * 0.7f);
		const float aside = std::max(std::min(1.0f, f.now * 1.2f), std::min(0.6f, f.stuck));
		const float shift = std::clamp((f.lat_want - f.lat) * 2.0f, -1.0f, 1.0f) * aside * 0.6f;
		f.lat += shift * dt * 1.2f;
		Vector3 dir, dir2;
		const Spot s = on_path(f, f.gone, dir);
		on_path(f, std::min(f.gone + 0.45f, f.path.back().at), dir2);
		on_path(f, f.gone, dir);
		Vector3 d = dir + dir2;
		d = d.length_squared() > 0.01f ? d.normalized() : dir;
		const double tx = s.x - d.z * f.lat, tz = s.z + d.x * f.lat;
		// Bends in the line are walked round, not jumped.
		const float gap = (float)std::hypot(tx - f.x, tz - f.z);
		const float most = (f.now * 1.35f + 0.15f) * dt;
		const float k = gap > most ? most / gap : 1.0f;
		f.x += (tx - f.x) * k;
		f.z += (tz - f.z) * k;
		if (gap > 0.6f) {
			f.gone = std::max(0.0f, f.gone - f.now * dt * 0.8f); // the line waits for the legs
		}
		if (f.now > 0.1f) {
			const float mx = (float)(f.x - ox), mz = (float)(f.z - oz);
			const float ml = std::sqrt(mx * mx + mz * mz);
			if (ml > 0.02f * dt) {
				f.yaw = turn_to(f.yaw, std::atan2(-(mx / ml + d.x), -(mz / ml + d.z)), 4.0f * dt);
			}
		}
		const float real = (float)std::hypot(f.x - ox, f.z - oz) / dt;
		f.speed = towards(f.speed, real, 12.0f, dt);
		gait_clip(f, f.now < 0.02f ? 0.0f : std::max(f.speed, f.now * 0.6f));
		if (f.now <= 0.02f && left < 0.12f) {
			const bool end = f.hold_at > f.path.back().at;
			f.doing = end ? ARRIVED : HELD;
			if (!f.told_held) {
				f.told_held = true;
				news.push_back(id);
				news.push_back(end ? N_ARRIVED : N_HELD);
				news.push_back(-1);
			}
		} else {
			f.doing = WALKING;
		}
		const float down = f.lat > f.kerb ? f.drop : 0.0f;
		f.y_off = towards(f.y_off, down, 9.0f, dt);
		f.y = s.y + f.y_off;
	}
	if (f.doing == CLEARING || f.doing == SHAKEN || f.doing == BACK) {
		if (!f.path.empty() && !f.homing) {
			Vector3 dir;
			const Spot s = on_path(f, f.gone, dir);
			const float lat = (float)((f.x - s.x) * -dir.z + (f.z - s.z) * dir.x);
			f.y_off = towards(f.y_off, lat > f.kerb ? f.drop : 0.0f, 9.0f, dt);
			f.y = s.y + f.y_off;
		}
	}
	if (!posts.empty() && !f.pushing && (f.now > 0.05f || f.doing == CLEARING)) {
		keep_off_posts(f);
	}
	if (!threats.empty()) {
		keep_out(f, id, dt);
	}
}
