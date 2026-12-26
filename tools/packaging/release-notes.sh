#!/bin/sh
# Prints the text of a release page: how to install, then what the changelog says about that version, if anything.
# Usage: tools/packaging/release-notes.sh 1.2.0
set -e
cd "$(dirname "$0")/../.."
V="$1"
cat <<TEXT
An endless open-world driving game for Windows and Mac. Free, with no accounts and no internet needed.

Designed and built by Yogesh, [yogeshdesign.com](https://yogeshdesign.com).

| | Download |
|---|---|
| Windows 10 or 11 | \`Farther-$V-windows-x64-setup.exe\` (installer) or \`Farther-$V-windows-x64.zip\` |
| Mac, Apple silicon or Intel | \`Farther-$V-macos-universal.dmg\` |

The game is not signed with paid certificates, so both systems warn you the first time:

- **Windows:** choose **More info**, then **Run anyway**.
- **Mac:** drag Farther to Applications, right-click it and choose **Open**. On macOS 15 and later you may need **System Settings › Privacy & Security › Open Anyway**.

At each start the game looks here for a newer version and offers it. **Settings › Interface** turns that off.

Before you play, see the [known limits](https://github.com/YogeshSathasivam/farther/blob/v$V/README.md#known-limits).
TEXT
awk -v head="## [$V]" '
	index($0, head) == 1 { on = 1; print "\n## Changes"; next }
	/^## / || /^\[[^]]*\]: / { on = 0 }
	on { sub(/^### /, "#### "); print }
' CHANGELOG.md
