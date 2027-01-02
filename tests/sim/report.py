"""Middle, fastest and slowest run of every target: python3 tests/sim/report.py FILE..."""
import json, statistics as st, sys
from collections import Counter, defaultdict

KEYS = ["25 bees", "35 bees", "40 bees", "45 bees", "47 bees", "50 bees", "level 10", "level 12", "level 15", "level 18", "first mythic bee",
        "Diamond Mask", "Petal Wand", "Petal Belt", "Coconut Canister", "Tide Popper", "Gummy Mask", "Dark Scythe", "Gummyballer", "Coconut Belt",
        "Gold Star Amulet", "Supreme Star Amulet", "passive Pop Star", "passive Guiding Star", "the switch", "finished"]
for path in sys.argv[1:]:
    runs = defaultdict(list)
    for r in map(json.loads, open(path)):
        runs[r["Target"]].append(r)
    print("==", path)
    for target, rs in runs.items():
        good = [r for r in rs if "Crash" not in r]
        print(f"{target}: {len(rs)} seeds, {len(rs) - len(good)} crashed, {sum('finished' in r['Times'] for r in good)} finished")
        for r in rs:
            if "Crash" in r: print("   crash:", r["Crash"][:300]); break
        if not good: continue
        for k in KEYS:
            v = sorted(r["Times"][k] for r in good if k in r["Times"])
            if v: print(f"   {k:22} middle {st.median(v):6.1f}  fastest {v[0]:6.1f}  slowest {v[-1]:6.1f}  reached by {len(v)}/{len(good)}")
        def add(key, scale=1):
            c = Counter()
            for r in good:
                for k, v in (r.get(key) or {}).items(): c[k] += v * scale / len(good)
            return c
        days = sum(r["End"]["Days"] for r in good) / len(good)
        print("   end: level %.1f, %.1f bees, %.1f mythic, %.3g honey left" % tuple(sum(r["End"][k] for r in good) / len(good) for k in ("Level", "Bees", "Mythics", "Left")))
        print("   days on:", ", ".join(f"{k} {v:.0f}" for k, v in add("Goals").most_common(7)))
        print("   fields:", ", ".join(f"{k} {v / days / 24:.0%}" for k, v in add("Fields").most_common(6)))
        print("   honey for:", ", ".join(f"{k} {v:.2g}" for k, v in add("Spent").most_common(7)))
        print("   idle honey: %.0f%%, longest pause %.0f days, e.g. %s" % (sum(r["Idle"] or 0 for r in good) / len(good) / days / 24 * 100, max(r["Pause"] for r in good), max(good, key=lambda r: r["Pause"]).get("PausedAt")))
        for kind in ("Problems", "Errors"):
            for k, v in add(kind).most_common(5): print(f"   {kind}: {k[:160]} x{v:.1f}")
