#include "app_swap.h"

#include <godot_cpp/core/class_db.hpp>

using namespace godot;

#ifdef __APPLE__
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string>
#include <sys/mount.h>
#include <sys/stat.h>
#include <unistd.h>

static std::string late_a, late_b, late_note; // not Godot's own strings: those are gone by the end

static std::string plain(const String &s) {
	return std::string(s.utf8().get_data());
}

static std::string parent_of(const std::string &path) {
	size_t cut = path.find_last_of('/');
	return cut == std::string::npos || cut == 0 ? std::string("/") : path.substr(0, cut);
}

static bool to_disk(const std::string &path, bool all_the_way) {
	int f = open(path.c_str(), O_RDONLY | O_NOFOLLOW);
	if (f < 0) {
		return false;
	}
	// F_FULLFSYNC also empties the drive's own memory. Not every drive knows it.
	bool ok = (all_the_way && fcntl(f, F_FULLFSYNC) == 0) || fsync(f) == 0;
	close(f);
	return ok;
}

static int swap_now(const std::string &a, const std::string &b) {
	if (renamex_np(a.c_str(), b.c_str(), RENAME_SWAP) != 0) {
		return errno;
	}
	to_disk(parent_of(a), false);
	to_disk(parent_of(b), true);
	return 0;
}

static bool settle_all(const std::string &folder) {
	DIR *d = opendir(folder.c_str());
	if (!d) {
		return false;
	}
	bool ok = true;
	while (dirent *e = readdir(d)) {
		std::string name = e->d_name;
		if (name == "." || name == "..") {
			continue;
		}
		std::string path = folder + "/" + name;
		struct stat s;
		if (lstat(path.c_str(), &s) != 0) {
			ok = false;
		} else if (S_ISDIR(s.st_mode)) {
			ok = settle_all(path) && ok;
		} else if (S_ISREG(s.st_mode)) {
			ok = to_disk(path, false) && ok;
		}
	}
	closedir(d);
	return to_disk(folder, false) && ok;
}

bool AppSwap::possible_in(const String &folder) {
	std::string a = plain(folder) + "/swap-a", b = plain(folder) + "/swap-b";
	rmdir(a.c_str());
	rmdir(b.c_str());
	bool ok = mkdir(a.c_str(), 0700) == 0 && mkdir(b.c_str(), 0700) == 0 && renamex_np(a.c_str(), b.c_str(), RENAME_SWAP) == 0;
	rmdir(a.c_str());
	rmdir(b.c_str());
	return ok;
}

bool AppSwap::may_replace(const String &folder) {
	std::string path = plain(folder), above = parent_of(path);
	struct statfs disk;
	struct stat own, up;
	if (statfs(path.c_str(), &disk) != 0 || (disk.f_flags & MNT_RDONLY) || lstat(path.c_str(), &own) != 0 || !S_ISDIR(own.st_mode) || stat(above.c_str(), &up) != 0) {
		return false;
	}
	if ((up.st_mode & S_ISVTX) && own.st_uid != geteuid() && up.st_uid != geteuid()) {
		return false; // a shared folder where only the owner may move a thing
	}
	return access(above.c_str(), W_OK) == 0 && access(path.c_str(), W_OK) == 0;
}

bool AppSwap::settle(const String &folder) {
	std::string path = plain(folder);
	return settle_all(path) && to_disk(path, true);
}

int AppSwap::swap(const String &a, const String &b) {
	return swap_now(plain(a), plain(b));
}

void AppSwap::swap_at_end(const String &a, const String &b, const String &note) {
	late_a = plain(a);
	late_b = plain(b);
	late_note = plain(note);
}

void AppSwap::the_end() {
	if (late_a.empty() || late_b.empty()) {
		return;
	}
	int result = swap_now(late_a, late_b);
	late_a.clear();
	if (FILE *f = fopen(late_note.c_str(), "w")) {
		fprintf(f, "%d\n", result);
		fclose(f);
	}
}
#else
bool AppSwap::possible_in(const String &folder) {
	return false;
}
bool AppSwap::may_replace(const String &folder) {
	return false;
}
bool AppSwap::settle(const String &folder) {
	return false;
}
int AppSwap::swap(const String &a, const String &b) {
	return -1;
}
void AppSwap::swap_at_end(const String &a, const String &b, const String &note) {
}
void AppSwap::the_end() {
}
#endif

void AppSwap::_bind_methods() {
	ClassDB::bind_static_method("AppSwap", D_METHOD("possible_in", "folder"), &AppSwap::possible_in);
	ClassDB::bind_static_method("AppSwap", D_METHOD("may_replace", "folder"), &AppSwap::may_replace);
	ClassDB::bind_static_method("AppSwap", D_METHOD("settle", "folder"), &AppSwap::settle);
	ClassDB::bind_static_method("AppSwap", D_METHOD("swap", "a", "b"), &AppSwap::swap);
	ClassDB::bind_static_method("AppSwap", D_METHOD("swap_at_end", "a", "b", "note"), &AppSwap::swap_at_end);
}
