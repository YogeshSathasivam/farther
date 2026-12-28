#!/usr/bin/env python3
"""Lists every MakeHuman file the people are made from, with the licence and author written in the file itself.

Runs all steps that read the originals and notes each file they open, so nothing can be left out. Stops with an
error when a file names a licence that is not CC0, or when nothing in its folder says that it is CC0.

    python3 -I tools/art/people/licences.py [--all]
"""
import os
import re
import site
import sys
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.append(site.getusersitepackages())
sys.path.insert(0, HERE)
sys.dont_write_bytecode = True
TEXT = (".target", ".obj", ".mhclo", ".mhmat", ".mhw", ".json", ".mhpxy", ".mhskel")
opened = set()


def note(event, args):
    if event == "open" and isinstance(args[0], str) and "/_downloads/makehuman/" in args[0]:
        opened.add(os.path.abspath(args[0]))


def says(path):
    """What a file says about itself: (True CC0, False another licence, None nothing, the line, the authors)."""
    with open(path, "rb") as f:
        data = f.read()
    if path.endswith(TEXT):
        lines = [x for x in data.decode("utf-8", "replace").splitlines() if x[:1] in "#/\"{" or re.match(r"\s*(licen[cs]e|author|copyright)", x, re.I)]
    else:
        lines = [m.group(0).decode("latin-1") for m in re.finditer(rb"(?i)(copyright|licen[cs]e|author)[ -~]{3,120}", data[:4000] + data[-4000:])]
    who = []
    free, line = None, ""
    for x in lines:
        a = re.match(r'(?i)\W*(?:author|copyright)"?\W*(?:\(c\)\s*)?(?:20\d\d\W*)?(.{2,80})', x)
        if a and "holder" not in x and "transfer" not in x:
            who.append(a.group(1).strip(' ",'))
        if "explicitly released as CC0" in x:
            free, line = True, "explicitly released as CC0"
        elif re.match(r'(?i)\W*licen[cs]e\b', x) and "text for CC0" not in x and free is not True:
            free, line = bool(re.search(r"CC-?0", x, re.I)), x.strip(' #/",')
    return free, line, who


def main():
    import cast
    import mh
    import textures
    sys.addaudithook(note)
    for name in ("bpy", "bmesh", "mathutils", "mathutils.bvhtree"):
        sys.modules[name] = mock.MagicMock()
    with open(os.path.join(HERE, "build.py")) as f:
        code = f.read()
    build = {"__file__": os.path.join(HERE, "build.py"), "__name__": "build"}
    exec(compile(code[:code.rindex("\nmain()")], "build.py", "exec"), build)
    wd = build["wd"]
    for name, who in cast.CAST.items():
        v = mh.ease_hands(mh.body(who["look"]))
        floor = mh.floor_of(v)
        build["J"] = build["skeleton"](v, floor)[2]
        build["face_morphs"](who["look"], None, floor)
        mh.base_weights()
        for n in [x for x in who["wear"] if x in wd.GARMENTS] + ["low-poly", who["brow"], who.get("lash", "eyelashes01"), who.get("hair")]:
            if n:
                mh.worn(n)
    textures.save = lambda *a: None
    textures.cloth()
    textures.hair()
    textures.skin()

    folders = {}
    bad = 0
    for path in sorted(opened):
        folders.setdefault(os.path.dirname(path), []).append(path)
    made = {}
    for folder, files in sorted(folders.items()):
        own = "/base/" in folder
        # A picture cannot say much: the item's own text files speak for it.
        texts = [os.path.join(folder, x) for x in sorted(os.listdir(folder)) if x.endswith(TEXT)] if not own else []
        every = {p: says(p) for p in set(files) | set(texts)}
        wrong = [(p, e) for p, e in every.items() if e[0] is False]
        silent = [p for p in files if every[p][0] is None and (own or not any(e[0] for e in every.values()))]
        for p, e in wrong:
            bad += 1
            print("NOT CC0  %s: %s" % (os.path.relpath(p, mh.SRC), e[1]))
        for p in silent:
            bad += 1
            print("SILENT   %s" % os.path.relpath(p, mh.SRC))
        who = sorted({a for e in every.values() for a in e[2]})
        made.setdefault(" / ".join(who), []).append((os.path.relpath(folder, mh.SRC), len(files)))
        if "--all" in sys.argv:
            for p in sorted(every):
                print("  ", os.path.relpath(p, mh.SRC), "| opened" if p in opened else "| beside it", "|", every[p][1])
    print("%d files opened in %d folders, %d not clearly CC0" % (len(opened), len(folders), bad))
    for who, items in sorted(made.items()):
        print("%s\n    %s" % (who or "(no author named)", ", ".join("%s (%d)" % i for i in items)))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
