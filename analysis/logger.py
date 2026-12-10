"""Overnight logger: NEPTUN threats/alerts every 10 s + public Telegram channels every 60 s.

Output (in ./data next to this script):
  neptun_threats.jsonl.gz  - one line per *changed* snapshot: {"t": unix, "d": <response>}
  neptun_alerts.jsonl.gz   - same for /api/v1/alerts
  tg_<channel>.jsonl       - one line per new message: {"id", "date", "text", "seen"}
  log.txt                  - errors and heartbeat
"""
import gzip, hashlib, html, json, os, re, sys, time, urllib.request
from datetime import datetime

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(HERE, "data")
os.makedirs(DATA, exist_ok=True)

NEPTUN = {
    "threats": "https://neptun.in.ua/api/v1/threats",
    "alerts": "https://neptun.in.ua/api/v1/alerts",
}
CHANNELS = ["kpszsu", "war_monitor", "kyiv_airdef"]
NEPTUN_EVERY = 10
TG_EVERY = 60
MAX_HOURS = float(sys.argv[1]) if len(sys.argv) > 1 else 16
UA = "Mozilla/5.0 (personal research logger)"


def log(msg):
    line = f"{datetime.now().isoformat(timespec='seconds')} {msg}"
    print(line, flush=True)
    with open(os.path.join(DATA, "log.txt"), "a", encoding="utf-8") as f:
        f.write(line + "\n")


def get(url, timeout=20):
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "*/*"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read().decode("utf-8", errors="replace")


last_hash = {}


def poll_neptun():
    for name, url in NEPTUN.items():
        try:
            body = json.loads(get(url))
        except Exception as e:
            log(f"neptun {name} error: {e!r}")
            continue
        core = dict(body)
        for k in ("serverTime", "seq", "epoch", "version", "updatedAt"):
            core.pop(k, None)
        h = hashlib.sha1(json.dumps(core, sort_keys=True).encode()).hexdigest()
        if last_hash.get(name) == h:
            continue
        last_hash[name] = h
        with gzip.open(os.path.join(DATA, f"neptun_{name}.jsonl.gz"), "at", encoding="utf-8") as f:
            f.write(json.dumps({"t": int(time.time()), "d": body}, ensure_ascii=False) + "\n")


seen = {c: set() for c in CHANNELS}
for c in CHANNELS:
    p = os.path.join(DATA, f"tg_{c}.jsonl")
    if os.path.exists(p):
        with open(p, encoding="utf-8") as f:
            for line in f:
                try:
                    seen[c].add(json.loads(line)["id"])
                except Exception:
                    pass

POST_RE = re.compile(r'data-post="([^"]+)"')
TEXT_RE = re.compile(r'<div class="tgme_widget_message_text[^"]*"[^>]*>(.*?)</div>', re.S)
TIME_RE = re.compile(r'<time[^>]*datetime="([^"]+)"')


def strip(h):
    h = re.sub(r"<br\s*/?>", "\n", h)
    h = re.sub(r'<img[^>]*alt="([^"]*)"[^>]*>', r"\1", h)  # emoji images
    h = re.sub(r"<[^>]+>", "", h)
    return html.unescape(h).strip()


def poll_tg():
    for c in CHANNELS:
        try:
            page = get(f"https://t.me/s/{c}")
        except Exception as e:
            log(f"tg {c} error: {e!r}")
            continue
        chunks = POST_RE.split(page)
        new = 0
        with open(os.path.join(DATA, f"tg_{c}.jsonl"), "a", encoding="utf-8") as f:
            for i in range(1, len(chunks), 2):
                pid, body = chunks[i], chunks[i + 1]
                if pid in seen[c]:
                    continue
                tm = TIME_RE.search(body)
                tx = TEXT_RE.search(body)
                rec = {
                    "id": pid,
                    "date": tm.group(1) if tm else None,
                    "text": strip(tx.group(1)) if tx else "",
                    "seen": int(time.time()),
                }
                seen[c].add(pid)
                f.write(json.dumps(rec, ensure_ascii=False) + "\n")
                new += 1
        if new:
            log(f"tg {c}: +{new}")


def main():
    end = time.time() + MAX_HOURS * 3600
    log(f"start, running {MAX_HOURS} h")
    next_tg = 0
    beat = 0
    while time.time() < end:
        t0 = time.time()
        poll_neptun()
        if t0 >= next_tg:
            poll_tg()
            next_tg = t0 + TG_EVERY
        beat += 1
        if beat % 360 == 0:
            log("heartbeat")
        time.sleep(max(1, NEPTUN_EVERY - (time.time() - t0)))
    log("done")


if __name__ == "__main__":
    main()
