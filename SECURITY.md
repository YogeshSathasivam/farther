# Security

Please do not open a public issue for a security problem. Use
[Report a vulnerability](https://github.com/YogeshSathasivam/farther/security/advisories/new) instead, which only the
maintainer can see. Say what the problem is, how to reproduce it and which version or commit it affects.

Fixes go into the latest version on `main`; older versions are not updated.

Farther has no accounts. It goes online for one thing: at each start it asks this project's release page whether there is a
newer version, and downloads it if you say so ([how](docs/updates.md)). **Settings › Interface** turns that off. The
likeliest problems are there, in how it reads files (settings, your own music) or talks to steering wheels, and in the libraries it includes:
[Godot](https://github.com/godotengine/godot/security) and [SDL](https://github.com/libsdl-org/SDL/security).
