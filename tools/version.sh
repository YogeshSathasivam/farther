#!/bin/sh
# The game's version number, which is written in several files.
# Usage: tools/version.sh              prints it
#        tools/version.sh set 1.2.0    writes it everywhere
#        tools/version.sh next 1.1.4   prints the version to release when 1.1.4 is the newest one out:
#                                      the project's own if that is newer, otherwise 1.1.5
set -e
cd "$(dirname "$0")/.."
NOW="$(sed -n 's/^config\/version="\(.*\)"/\1/p' project.godot)"

check() {
	echo "$1" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || { echo "Not a version like 1.2.0: '$1'" >&2; exit 1; }
}

case "$1" in
"") echo "$NOW" ;;
set)
	check "$2"
	V="$2" perl -pi -e 's/^(config\/version=")[^"]*/$1$ENV{V}/' project.godot
	V="$2" perl -pi -e 's/^(application\/(?:short_version|version)=")[^"]*/$1$ENV{V}/; s/^(application\/(?:file_version|product_version)=")[^"]*/$1$ENV{V}.0/' export_presets.cfg
	V="$2" perl -pi -e 's/^Farther \d+\.\d+\.\d+/Farther $ENV{V}/ if $. == 1' tools/packaging/READ-ME-FIRST.txt
	;;
next)
	check "$NOW"
	[ -n "$2" ] || { echo "$NOW"; exit 0; }
	check "$2"
	echo "$NOW $2" | awk '{
		split($1, a, "."); split($2, b, ".")
		for (i = 1; i <= 3; i++) if (a[i] + 0 != b[i] + 0) { newer = (a[i] + 0 > b[i] + 0); break }
		print newer ? $1 : b[1] "." b[2] "." b[3] + 1
	}'
	;;
*) sed -n '2,6s/^# //p' "$0"; exit 1 ;;
esac
