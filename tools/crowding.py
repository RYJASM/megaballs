"""Are marbles sitting inside one another? Reads dumps written by `round ... --dump=FOLDER`.
A pile of real marbles keeps its centres about one diameter apart. Run: python tools/crowding.py FILE..."""
import sys, numpy as np
from scipy.spatial import cKDTree
for path in sys.argv[1:]:
    raw = np.fromfile(path, np.float32); r, n = raw[0], int(raw[1])
    p = raw[2:2 + n * 4].reshape(n, 4)[:, :3]; st = raw[2 + n * 4:]
    p = p[(st == 1) | (st == 2)]
    d = cKDTree(p).query(p, k=2, workers=4)[0][:, 1] / (2 * r)
    print(f"{path.replace(chr(92), '/').split('/')[-1]:24s} {len(p):7d} marbles, nearest neighbour (1 = touching): median {np.median(d):.2f}, worst tenth {np.quantile(d, .1):.2f}; "
          f"deep inside another (<0.7): {np.mean(d < .7) * 100:.1f}%, merged (<0.4): {np.mean(d < .4) * 100:.1f}%")
