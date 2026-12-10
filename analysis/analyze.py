"""Analyze overnight NEPTUN log: duplicates, stale tracks, dedup filter effect, channel comparison."""
import gzip, json, math, re, collections, statistics, sys
from datetime import datetime, timezone

sys.stdout.reconfigure(encoding="utf-8")
D = "data/"
snaps = [json.loads(x) for x in gzip.open(D + "neptun_threats.jsonl.gz", "rt", encoding="utf-8")]


def ts(s):
    return datetime.fromisoformat(s.replace("Z", "+00:00")).timestamp() if s else None


def km(a, b):
    la1, lo1, la2, lo2 = map(math.radians, (a["lat"], a["lon"], b["lat"], b["lon"]))
    h = math.sin((la2 - la1) / 2) ** 2 + math.cos(la1) * math.cos(la2) * math.sin((lo2 - lo1) / 2) ** 2
    return 6371 * 2 * math.asin(math.sqrt(h))


def hdiff(a, b):
    if a is None or b is None:
        return 0
    d = abs(a - b) % 360
    return min(d, 360 - d)


def kind(t):
    return "uav" if t["type"] in ("uav", "recon") else t["type"]


def age_min(t, now):
    u = ts(t.get("updatedAt"))
    return (now - u) / 60 if u else 99


# ---------- 1. raw duplicate pairs ----------
def pairs(th, now, dist=15, hd=45, fresh=10):
    pts = [t for t in th if not t.get("areaOnly")]
    out = []
    for i in range(len(pts)):
        for j in range(i + 1, len(pts)):
            a, b = pts[i], pts[j]
            if kind(a) != kind(b):
                continue
            if km(a, b) > dist or hdiff(a.get("heading"), b.get("heading")) > hd:
                continue
            out.append((a, b))
    return out


# ---------- 2. dedup filter ----------
def dedup(th, now, dist=15, hd=45, stale=8):
    pts = []
    for t in th:
        if t.get("areaOnly"):
            continue
        pts.append(t)
    parent = list(range(len(pts)))

    def f(x):
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x

    for i in range(len(pts)):
        for j in range(i + 1, len(pts)):
            a, b = pts[i], pts[j]
            if kind(a) != kind(b):
                continue
            # stale track without heading merges with anything fresh nearby
            d = km(a, b)
            lim = dist
            if d <= lim and hdiff(a.get("heading"), b.get("heading")) <= hd:
                parent[f(i)] = f(j)
    groups = collections.defaultdict(list)
    for i, t in enumerate(pts):
        groups[f(i)].append(t)
    res = []
    for g in groups.values():
        g.sort(key=lambda t: ts(t["updatedAt"]) or 0, reverse=True)
        head = g[0]
        cnt = max([t.get("count") or 1 for t in g])
        src = max(t.get("sourceCount") or 0 for t in g)
        fresh = min(age_min(t, now) for t in g)
        weak = src <= 1 and (head.get("uncertaintyKm") or 0) >= 25
        res.append({"t": head, "n": len(g), "count": cnt, "src": src, "age": fresh, "weak": weak,
                    "stale": fresh > stale})
    return res


raw_counts, dd_counts, strong_counts, pair_counts = [], [], [], []
stale_counts = []
for s in snaps:
    now = s["t"]
    th = s["d"]["threats"]
    raw_counts.append(len(th))
    pair_counts.append(len(pairs(th, now)))
    r = dedup(th, now)
    dd_counts.append(len(r))
    strong_counts.append(sum(1 for g in r if not g["weak"] and not g["stale"]))
    stale_counts.append(sum(1 for t in th if age_min(t, now) > 15))

print("=== Обсяг ===")
print(f"знімків: {len(snaps)}, {datetime.fromtimestamp(snaps[0]['t']):%H:%M} – {datetime.fromtimestamp(snaps[-1]['t']):%H:%M}")
ids = {t["id"] for s in snaps for t in s["d"]["threats"]}
print(f"унікальних треків за ніч: {len(ids)}")
print()
print("=== Середнє / пік на один момент ===")
for name, arr in [("NEPTUN сирі цілі", raw_counts), ("після склеювання (≤15 км, курс ±45°)", dd_counts),
                  ("  з них впевнені і свіжі", strong_counts), ("пар-кандидатів у дублі", pair_counts),
                  ("треків, не оновлених >15 хв", stale_counts)]:
    print(f"{name:42s} сер {statistics.mean(arr):5.1f}  пік {max(arr):3d}")
red = 1 - sum(dd_counts) / sum(raw_counts)
print(f"\nскорочення кількості значків склеюванням: {red*100:.0f}%")
red2 = 1 - sum(strong_counts) / sum(raw_counts)
print(f"якщо ще сховати слабкі (1 джерело, ±25 км) і застарілі >8 хв: {red2*100:.0f}%")

# ---------- 3. track lifetime / staleness ----------
first, last, upd = {}, {}, {}
for s in snaps:
    for t in s["d"]["threats"]:
        first.setdefault(t["id"], s["t"])
        last[t["id"]] = s["t"]
        upd[t["id"]] = ts(t["updatedAt"])
hang = [(last[i] - upd[i]) / 60 for i in ids if upd[i]]
print("\n=== Скільки трек висить на карті після останнього оновлення ===")
print(f"медіана {statistics.median(hang):.0f} хв, 90-й перцентиль {sorted(hang)[int(len(hang)*.9)]:.0f} хв, макс {max(hang):.0f} хв")
one_src = sum(1 for i in ids if True)

# ---------- 4. channel comparison ----------
msgs = [json.loads(x) for x in open(D + "tg_kpszsu.jsonl", encoding="utf-8")]
msgs = [m for m in msgs if m["date"] and ts(m["date"]) >= snaps[0]["t"] - 60]
print(f"\n=== Канал ПС (kpszsu): {len(msgs)} повідомлень за час запису ===")
jet = [m for m in msgs if re.search(r"реактивн", m["text"], re.I)]
print(f"з них про реактивні БпЛА: {len(jet)}; NEPTUN типу 'реактивний' не має взагалі (усе 'uav')")

# latency: message names a locality → first NEPTUN snapshot where some track has that locality/updatedAt>=msg
lags = []
for m in msgs:
    mt = ts(m["date"])
    words = re.findall(r"(?:на|над|повз|біля)\s+([А-ЯІЇЄҐ][\w'’\-]+)", m["text"])
    if not words:
        continue
    stem = words[0][:5].lower()
    for s in snaps:
        if s["t"] < mt - 30:
            continue
        hit = [t for t in s["d"]["threats"] if (t.get("locality") or "").lower().startswith(stem)
               and (ts(t["updatedAt"]) or 0) >= mt - 30]
        if hit:
            lags.append(s["t"] - mt)
            break
        if s["t"] > mt + 900:
            break
print(f"повідомлень з населеним пунктом, які знайшлися в NEPTUN: {len(lags)}")
if lags:
    lags.sort()
    print(f"затримка NEPTUN після посту ПС: медіана {statistics.median(lags):.0f} с, 90% ≤ {lags[int(len(lags)*.9)]:.0f} с")

# ---------- 5. example moments ----------
print("\n=== Найгірші моменти (найбільше дублів) ===")
worst = sorted(range(len(snaps)), key=lambda i: pair_counts[i], reverse=True)[:3]
for i in sorted(worst):
    s = snaps[i]
    print(f"{datetime.fromtimestamp(s['t']):%H:%M:%S}: сирих {raw_counts[i]}, після склеювання {dd_counts[i]}, впевнених {strong_counts[i]}")
    for a, b in pairs(s["d"]["threats"], s["t"])[:4]:
        print(f"   {a.get('locality')!s:>14} ↔ {b.get('locality')!s:<14} {km(a,b):4.1f} км, "
              f"курс {a.get('heading') and round(a['heading'])}/{b.get('heading') and round(b['heading'])}, "
              f"джерел {a.get('sourceCount')}/{b.get('sourceCount')}")
