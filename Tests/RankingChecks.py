"""Cross-check Blood's exported search and merge functions against a full sort."""

import ctypes as c
from pathlib import Path
import random

lib = c.CDLL(str(Path(__file__).resolve().parents[1] / "build/libBloodSearch.dylib"))
u32, u64 = c.c_uint32, c.c_uint64
lib.bl_prepare.restype = lib.bl_merge.restype = lib.bl_rank.restype = u64


def slices(*arrays):
    return [v for a in arrays for v in (a, c.c_size_t(len(a)))]


def rank(names, query, capacity):
    data = b"".join(names)
    offsets = [0]
    for name in names:
        offsets.append(offsets[-1] + len(name))
    starts = (u32 * len(offsets))(*offsets)
    masks = (u64 * len(names))()
    assert lib.bl_prepare(*slices(data, starts, masks)) == len(names)
    assert lib.blood_last_trap_code() == 0
    kinds = bytes([1] * len(names))  # Files only, no fuzzy matching.
    hits = (u64 * capacity)()
    n = lib.bl_rank(*slices(query, data, starts, kinds, masks, hits))
    assert lib.blood_last_trap_code() == 0
    return (u64 * n)(*hits[:n])


def priority(row, name, query):
    if name == query:
        tier = 6
    elif name.startswith(query):
        tier = 5
    elif any(bytes([d]) + query in name for d in b" ._-/"):
        tier = 4
    else:
        tier = 3
    return tier, -len(name), -row


def check():
    rng = random.Random(2)
    for _ in range(500):
        names = [
            bytes(rng.choices(b"abc -_/.", k=rng.randrange(1, 35)))
            for _ in range(rng.randrange(1, 175))
        ]
        query = bytes(rng.choices(b"abc", k=rng.randrange(1, 4)))
        limit = rng.randrange(1, 25)
        expected = sorted(
            (i for i, name in enumerate(names) if query in name),
            key=lambda i: priority(i, names[i], query),
            reverse=True,
        )[:limit]
        cut = rng.randrange(len(names) + 1)
        warm = rank(names[:cut], query, limit)
        live = rank(names[cut:], query, limit)
        rows = (u32 * limit)()
        n = lib.bl_merge(*slices(warm, live, bytes(len(live)), rows))
        assert lib.blood_last_trap_code() == 0
        actual = [r if r < 2**31 else cut + r - 2**31 for r in rows[:n]]
        assert expected == actual, (expected, actual)
    print("500 randomized comparisons against full sort passed")


if __name__ == "__main__":
    check()
