# How the game updates itself

At every start the finished game asks this project's release page on GitHub, once, whether there is a newer version. If
there is, a window over the title offers it: **Install now**, **Install on quit** or **Skip**. Settings › Interface › New
versions turns this off, says which version runs, and has **Check now**.

It is silent when there is no connection, and it does nothing in the editor, in tests, in runs with options, or on CI.

## What happens

| Choice | What the game does |
|---|---|
| Install now | Downloads with a bar and Cancel, closes, and starts the new version |
| Install on quit | Downloads slowly while you play, and puts the new version in when you close the game |
| Skip | Does not offer this version again, but does offer the next one. Check now still shows it |
| Back | Asks again at the next start |

A download that breaks off goes on from there, also at the next start.

**Mac.** The new app is copied out of its disk image into a hidden folder, `.Farther-update`, beside the present one. There
its version, identifier and signature are checked. As the very last thing before the game closes, the two change places in
one step, so a power cut leaves either the old game or the new one. The old one stays in that folder until the new one has
run for 20 seconds. After Install now, it comes back by itself if the new one does not start.

**Windows, installed with the installer.** The new installer runs without a window. It waits until the game has closed,
unpacks into a folder beside the old files, then exchanges them, and puts them back if that fails.

**By hand.** A copy that runs from the disk image, from Downloads, from a folder you may not change, or from the Windows
.zip cannot replace itself. The game downloads the right file, opens or shows it, and says what to do.

Downloads are kept in the game's own folder under `updates` and removed after the update.

## What it checks

- Only this project's releases, over https, from `github.com`, `api.github.com` and `*.githubusercontent.com`. The
  project's name is fixed in `game/update/update_rules.gd`.
- The version must be higher. Drafts and pre-releases do not count.
- Size and SHA-256 must match `SHA256SUMS-<version>.txt`. What does not match is deleted, never opened.
- It sends `User-Agent: Farther/<version>` and nothing else about you or your computer.

The checksum comes from the same place as the file. It protects against damaged downloads, **not** against somebody who
gets into the GitHub account. Signing would, see below.

## For whoever makes releases

The updater needs what the workflow makes today: a tag `v1.2.3`, the files with their present names, and the checksum
list. Do not rename them: games that are already out look for those names. The news in the window is the first five points
under "Changes" on the release page, which come from `CHANGELOG.md`.

**Signing the Mac app** needs a paid Apple Developer membership and a "Developer ID Application" certificate. Its private key
belongs to the owner alone. In the workflow it would be a secret that only the release job can read, with notarisation
after signing. Once a signed version is out, the updater takes only versions signed by the same team. Signing also ends the
warning at the first start.

**Signing for Windows** needs a code signing certificate, or a signing service such as Azure Artifact Signing. The updater
does not check Windows signatures yet.

**Signing the checksum list** is free and protects both systems: the owner makes a key pair, keeps the private key off
GitHub, signs the list of each release by hand, and the public key goes into the game. It costs a step at each release.

## Trying it out

`tests/update_test.gd` runs the updater against a stand-in release page on 127.0.0.1, and `tests/update_mac_test.gd` swaps
small stand-in apps. A debug build also takes `-- --update-from=http://127.0.0.1:<port>`. The game that players get
ignores that option.
