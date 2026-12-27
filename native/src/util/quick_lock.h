#pragma once

#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdint>
#include <mutex>
#include <shared_mutex> // std::shared_lock
#include <thread>

#ifdef QUICK_LOCK_CHECK
#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <map>
#include <set>
#include <vector>

#if __has_include(<execinfo.h>) // not on Windows
#include <execinfo.h>
#define QUICK_LOCK_CALLS
#endif
#endif

// In which order the threads take the locks of the generator, and the claims on pieces of land that somebody makes. If
// one thread ever takes A and then B, and another B and then A, both can end up waiting for each other. Built with
// QUICK_LOCK_CHECK this is watched, whether or not it happens to go wrong this time; otherwise it costs nothing.
struct LockWatch {
#ifdef QUICK_LOCK_CHECK
	static std::vector<const void *> &held() {
		static thread_local std::vector<const void *> mine;
		return mine;
	}
	static inline std::mutex m;
	static inline std::map<const void *, std::set<const void *>> after; // what was ever taken while holding this

	static bool leads(const void *from, const void *to) {
		if (from == to) {
			return true;
		}
		for (const void *next : after[from]) {
			if (leads(next, to)) {
				return true;
			}
		}
		return false;
	}
	static void taken(const void *one) {
		for (const void *h : held()) {
			std::lock_guard<std::mutex> l(m);
			if (after[h].count(one)) {
				continue;
			}
			if (leads(one, h)) {
				std::fprintf(stderr, "FAIL  locks: %p is taken while %p is held, and somewhere else the other way round\n", one, h);
#ifdef QUICK_LOCK_CALLS
				void *calls[24];
				backtrace_symbols_fd(calls, backtrace(calls, 24), 2);
#endif
				std::abort();
			}
			after[h].insert(one);
		}
		held().push_back(one);
	}
	static void given(const void *one) {
		auto it = std::find(held().begin(), held().end(), one);
		if (it != held().end()) {
			held().erase(it);
		}
	}
#else
	static void taken(const void *) {}
	static void given(const void *) {}
#endif
};

// Many may read at a time, one may write. In std::shared_mutex a thread that wants to write holds up everybody who
// comes to read after it, and it waits itself until all who are reading have finished; the threads that shape the
// land read for as long as a whole piece takes them. So one of them adding a road to the list made the main thread,
// with a question of a microsecond, wait for all the others: up to a tenth of a second on a busy computer.
// Here the main thread, when it reads, waits only while somebody really writes, and that is short. All others take turns
// as before. So that a writer gets its turn whatever the main thread does, it may go in front of a waiting one only so
// many times when nobody else is reading any more.
// As with std::shared_mutex, a thread must never take a lock that it holds already, not even both times to read: a
// writer that comes in between would stop both for ever. Built with QUICK_LOCK_CHECK, that ends the game with a word.
class QuickLock {
	std::mutex m;
	std::condition_variable to_read, to_write;
	int readers = 0;
	int waiting = 0; // threads that want to write
	bool writing = false;
	int in_front = 0; // how often the main thread went in front of the writers that wait now
	static constexpr int MOST_IN_FRONT = 2000;

public:
	static inline std::thread::id main_thread;
	static inline std::atomic<int64_t> waited{ 0 }; // microseconds the main thread has waited for others, for the tests

	void taken() const { LockWatch::taken(this); }
	void given() const { LockWatch::given(this); }

	static bool on_main() { return std::this_thread::get_id() == main_thread; }

	template <typename Condition>
	static void wait(std::condition_variable &cv, std::unique_lock<std::mutex> &lock, Condition ready) {
		if (ready()) {
			return;
		}
		if (!on_main()) {
			cv.wait(lock, ready);
			return;
		}
		const auto from = std::chrono::steady_clock::now();
		cv.wait(lock, ready);
		waited += std::chrono::duration_cast<std::chrono::microseconds>(std::chrono::steady_clock::now() - from).count();
	}

	void lock() {
		taken();
		std::unique_lock<std::mutex> l(m);
		waiting++;
		wait(to_write, l, [this] { return !writing && readers == 0; });
		waiting--;
		writing = true;
		in_front = 0;
	}

	void unlock() {
		given();
		{
			std::lock_guard<std::mutex> l(m);
			writing = false;
		}
		to_write.notify_one();
		to_read.notify_all();
	}

	void lock_shared() {
		taken();
		std::unique_lock<std::mutex> l(m);
		const bool first = on_main();
		wait(to_read, l, [this, first] { return !writing && (waiting == 0 || (first && (readers > 0 || in_front < MOST_IN_FRONT))); });
		if (first && waiting > 0) {
			in_front++;
		}
		readers++;
	}

	void unlock_shared() {
		given();
		bool free;
		{
			std::lock_guard<std::mutex> l(m);
			readers--;
			free = readers == 0 && waiting > 0;
		}
		if (free) {
			to_write.notify_one();
		}
	}
};
