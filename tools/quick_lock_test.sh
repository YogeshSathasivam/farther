#!/bin/sh
# Builds and runs the test of the world generator's lock, with the thread sanitizer where the compiler has one.
cd "$(dirname "$0")/.."
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
CXX="${CXX:-c++}"
FLAGS="-std=c++17 -O1 -g -pthread -DQUICK_LOCK_CHECK tests/native/quick_lock_test.cpp -o $OUT/test"
if $CXX $FLAGS -fsanitize=thread 2> /dev/null && "$OUT/test" > "$OUT/said" 2>&1; then
	echo "with the thread sanitizer"
elif grep -q "FAIL\|WARNING: ThreadSanitizer" "$OUT/said" 2> /dev/null; then
	head -60 "$OUT/said"; echo "FAILED"; exit 1
else
	echo "without the thread sanitizer"
	$CXX $FLAGS || { echo "FAILED: it does not build"; exit 1; }
	"$OUT/test" > "$OUT/said" 2>&1 || { cat "$OUT/said"; echo "FAILED"; exit 1; }
fi
cat "$OUT/said"
