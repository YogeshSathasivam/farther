"""Doors that open: the parts of a finished vehicle inside a door's outline become pieces of their own,
and both edges of the opening are closed so nothing hollow shows. A design lists them under "open":
name, poly (distance from the nose, height), kind (hinged, slide or plug), at (where its hinge or middle is)."""
from surf import *
from parts import on_side

KEEP = ("seat_side", "seat_insert", "seat_back", "belt", "carpet", "bus_floor", "pedal")  # these stay in the vehicle when a door opens


def even(poly, gap=.022):
    """The outline as points a steady distance apart."""
    p = A(poly, float)
    p = np.vstack([p, p[:1]])
    s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))])
    m = max(int(s[-1] / gap), 12)
    u = np.linspace(0, s[-1], m, endpoint=False)
    return np.stack([np.interp(u, s, p[:, 0]), np.interp(u, s, p[:, 1])], 1)


def inner_x(c, y, z, outer):
    """Where the cabin lining is, coming in from the outside."""
    x = outer - .02
    for _ in range(40):
        d = c.lining(x, y, z)
        x = x - np.clip(d, 0, .012)
    return np.clip(x, outer - .17, outer - .025)


def ribbon(piece, mat, a, b, n, ao, where=None):
    """A closed band between two rings of points."""
    m = len(a)
    v = np.vstack([a, b])
    i = np.arange(m) if where is None else np.flatnonzero(where)
    j = (i + 1) % m
    t = np.vstack([np.stack([i, j, i + m], 1), np.stack([j, j + m, i + m], 1)])
    piece.add(mat, v, np.vstack([n, n]), t, None, np.concatenate([np.full(m, ao[0]), np.full(m, ao[1])]))


def clip(v, n, uv, ao, t, field, side):
    """Cuts the triangles that lie across the outline, so that each piece is wholly inside or outside it."""
    d = field(v)
    d = np.where(np.abs(d) < 2e-4, 0.0, d)
    dt = d[t]
    over = (dt.min(1) < 0) & (dt.max(1) > 0) & (v[t][:, :, 0].mean(1) * side > .35)
    if not over.any():
        return v, n, uv, ao, t
    V, N, U, O, T = [v], [n], [uv], [ao], [t[~over]]
    base = len(v)
    new = {}
    fresh = []

    def cross(i, j):
        nonlocal base
        k = (i, j) if i < j else (j, i)
        if k not in new:
            i, j = k
            f = d[i] / (d[i] - d[j])
            fresh.append((i, j, f))
            new[k] = base
            base += 1
        return new[k]
    extra = []
    for tri in t[over]:
        for sign in (1, -1):
            ring = []
            for a in range(3):
                i, j = tri[a], tri[(a + 1) % 3]
                if d[i] * sign >= 0:
                    ring.append(i)
                if d[i] * d[j] < 0:
                    ring.append(cross(i, j))
            extra += [(ring[0], ring[k], ring[k + 1]) for k in range(1, len(ring) - 1)]
    i, j, f = (A([q[k] for q in fresh]) for k in range(3))
    i, j, f = i.astype(int), j.astype(int), f[:, None]
    V.append(v[i] + (v[j] - v[i]) * f)
    N.append(unit(n[i] + (n[j] - n[i]) * f))
    U.append(uv[i] + (uv[j] - uv[i]) * f)
    O.append(ao[i] + (ao[j] - ao[i]) * f[:, 0])
    T.append(np.array(extra, int).reshape(-1, 3))
    return np.vstack(V), np.vstack(N), np.vstack(U), np.concatenate(O), np.vstack(T)


def split_doors(b, cabin, pieces):
    made = []
    for e in b.D.get("open", []):
        poly = A(e["poly"], float)
        for s in e.get("sides", (-1, 1)):
            tag = "door_%s_%s" % (e["name"], "l" if s < 0 else "r")
            door, pane = Piece(tag), Piece(tag + "_glass")
            for p in pieces:
                if p.name not in ("body", "glass", "interior", "extras", "brightwork"):
                    continue
                for mat in list(p.parts):
                    keep = []
                    for v, n, uv, ao, t in p.parts[mat]:
                        v, n, uv, ao, t = clip(v, n, uv, ao, t, lambda q: outline_distance(poly, b.y0 - q[:, 1], q[:, 2]), s)
                        c = v[t].mean(1)
                        d = outline_distance(poly, b.y0 - c[:, 1], c[:, 2])
                        near = (c[:, 0] * s > .35) & (d < .0004)
                        if near.any():  # a door is a thin slab: what is further in (a seat's foot, the floor) belongs to the cabin
                            near[near] = c[near, 0] * s > on_side(b, c[near, 1], c[near, 2]) - .30
                        if near.any() and p.name == "interior":
                            near &= (mat not in KEEP) & (cabin.hollow(np.abs(c[:, 0]), c[:, 1], c[:, 2]) > -.125)
                        if near.any():
                            (pane if p.name == "glass" else door).add(mat, v, n, t[near].copy(), uv, ao)
                        if not near.all():
                            keep.append((v, n, uv, ao, t[~near]))
                    p.parts[mat] = keep
            for p in pieces:
                for mat in [m for m, i in p.parts.items() if not i]:
                    del p.parts[mat]
            # The two edges of the opening.
            q = even(poly)
            step_ = unit(np.roll(q, -1, 0) - np.roll(q, 1, 0))
            turn_ = np.sign(((np.roll(q[:, 0], -1) - q[:, 0]) * (np.roll(q[:, 1], -1) + q[:, 1])).sum())
            out = np.stack([-step_[:, 1], step_[:, 0]], 1) * turn_  # away from the middle of the door
            if ((q - q.mean(0)) * out).sum() < 0:
                out = -out
            for who, off, sign in ((door, -.003, 1.0), (next(p for p in pieces if p.name == "body"), .001, -1.0)):
                r = q + out * off
                y, z = b.y0 - r[:, 0], r[:, 1]
                xo = on_side(b, y, z) - .006
                xi = inner_x(cabin, y, z, xo)
                nn = np.stack([np.zeros(len(q)), -out[:, 0], out[:, 1]], 1) * sign
                high = z > b.belt(y) - .03  # beside the glass everything is black
                # Where two leaves meet there is no post: only the doors have an edge there.
                alone = np.ones(len(q), bool)
                if who is not door:
                    for other in b.D["open"]:
                        if other is not e:
                            alone &= outline_distance(A(other["poly"], float), r[:, 0], r[:, 1]) > .008
                for mat, k in ((e.get("edge", "paint"), ~high), ("seal", high)):
                    ribbon(who, mat, np.stack([xo * s, y, z], 1), np.stack([xi * s, y, z], 1), nn, (.75, .55), k & alone)
            hinge = b.y0 - e["at"]
            x = float(on_side(b, hinge, e.get("z", (.5,))[0] + .25)[0])
            for p in (door, pane):
                p.origin = A([x * s, hinge, 0.0])
                if p.parts:
                    made.append(p)
    pieces.extend(made)
