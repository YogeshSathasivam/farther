// The lock of the world generator, by itself: many threads read and write, and the main thread asks all the while.
// Built and run by tools/quick_lock_test.sh, with the thread sanitizer where there is one.
#include "../../native/src/util/quick_lock.h"

#include <algorithm>
#include <cstdio>
#include <shared_mutex>
#include <vector>

using Clock = std::chrono::steady_clock;
static double ms_since(Clock::time_point t) { return std::chrono::duration<double, std::milli>(Clock::now() - t).count(); }
static int bad = 0;
static void check(bool ok, const char *what) {
	std::printf("  %s  %s\n", ok ? "ok  " : "FAIL", what);
	bad += !ok;
}

// Two plain numbers that must always be the same: whoever sees them differ was let in at the wrong time.
struct Shared {
	QuickLock lock;
	long a = 0, b = 0;
};

static void write(Shared &s) {
	std::unique_lock<QuickLock> l(s.lock);
	s.a++;
	std::this_thread::yield();
	s.b++;
}

static bool read(Shared &s) {
	std::shared_lock<QuickLock> l(s.lock);
	return s.a == s.b;
}

int main() {
	QuickLock::main_thread = std::this_thread::get_id();
	{ // everybody at once, the main thread writing now and then too
		Shared s;
		std::atomic<int> wrong{ 0 };
		std::vector<std::thread> all;
		for (int t = 0; t < 12; t++) {
			all.emplace_back([&, t] {
				for (int i = 0; i < 4000; i++) {
					if ((i + t) % 8 == 0) {
						write(s);
					} else {
						wrong += !read(s);
					}
				}
			});
		}
		for (int i = 0; i < 20000; i++) {
			if (i % 50 == 0) {
				write(s);
			} else {
				wrong += !read(s);
			}
		}
		for (std::thread &t : all) {
			t.join();
		}
		check(wrong == 0 && s.a == 12 * 500 + 400 && s.a == s.b, "nobody reads while another writes, and no write is lost");
	}
	{ // the main thread asks without a pause: a writer must get its turn all the same
		Shared s;
		std::atomic<bool> done{ false };
		double longest = 0.0;
		std::thread writer([&] {
			for (int i = 0; i < 200; i++) {
				const Clock::time_point t = Clock::now();
				write(s);
				longest = std::max(longest, ms_since(t));
			}
			done = true;
		});
		const Clock::time_point from = Clock::now();
		while (!done && ms_since(from) < 20000.0) {
			read(s);
		}
		const bool in_time = done;
		writer.join();
		std::printf("        the longest wait of a writer: %.1f ms\n", longest);
		check(in_time, "a writer gets its turn while the main thread asks without a pause");
	}
	// A machine shared with others may stop a thread that holds the lock: then it is measured again. Waiting for the
	// readers would show every time.
	bool good = false;
	for (int go = 0; go < 3 && !good; go++) { // slow readers and a writer that waits for them: the main thread must not wait for any of them
		Shared s;
		std::atomic<bool> done{ false };
		std::vector<std::thread> all;
		for (int t = 0; t < 4; t++) {
			all.emplace_back([&] {
				while (!done) {
					std::shared_lock<QuickLock> l(s.lock);
					std::this_thread::sleep_for(std::chrono::milliseconds(60));
				}
			});
		}
		all.emplace_back([&] {
			while (!done) {
				write(s);
				std::this_thread::sleep_for(std::chrono::milliseconds(3));
			}
		});
		int slow = 0;
		const long before = QuickLock::waited;
		for (int i = 0; i < 300; i++) {
			const Clock::time_point t = Clock::now();
			read(s);
			slow += ms_since(t) > 30.0;
			std::this_thread::sleep_for(std::chrono::milliseconds(5));
		}
		done = true;
		for (std::thread &t : all) {
			t.join();
		}
		std::printf("        of 300 questions, over 30 ms: %d; waited %.1f ms in all, for %ld writes\n", slow, (QuickLock::waited - before) / 1000.0, s.a);
		good = slow <= 3 && s.a > 5;
	}
	check(good, "the main thread does not wait for threads that read for long");
	std::printf(bad ? "FAILED\n" : "PASSED\n");
	return bad ? 1 : 0;
}
