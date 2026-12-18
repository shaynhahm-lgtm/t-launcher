#!/usr/bin/env python3
"""Secure Front bait server log shipper.

Reads Cowrie's JSON log as it's written and sends it OFF the box to ntfy:
  - an alert when someone gets into the bait, or tries to download/upload a file
  - a quiet log batch every 15 minutes (who knocked, what logins they tried)
  - a short digest every 6 hours, and a warning if the bait stops
So if an attacker wrecks the server, what it caught is already on your phone.

  shipper.py run              the service (systemd runs this)
  shipper.py report [hours]   plain-text summary of the last N hours (default 24)
  shipper.py test             send a test alert
Standard library only.
"""

import collections
import datetime
import glob
import json
import os
import re
import signal
import subprocess
import sys
import time
import urllib.error
import urllib.request

CONF = os.environ.get("HP_CONF", "/etc/honeypot/honeypot.conf")
LOG_DIR = os.environ.get("HP_LOG_DIR", "/opt/cowrie/var/log/cowrie")
LOG = os.path.join(LOG_DIR, "cowrie.json")
STATE = os.path.join(os.environ.get("STATE_DIRECTORY", "/var/lib/hpship"), "state.json")
BATCH_SECS = int(os.environ.get("HP_BATCH_SECS", "900"))      # 15 min
DIGEST_HOURS = (0, 6, 12, 18)                                  # local time
ALERT_CAP = int(os.environ.get("HP_ALERT_CAP", "40"))          # loud alerts per day
MAX_BODY = 3900                                                # ntfy turns >4096 bytes into a file


def load_conf():
    c = {"NTFY": "https://ntfy.sh", "TOPIC": "", "TZ": "UTC", "PHASE": "1", "ADMIN_PORT": "22222"}
    try:
        with open(CONF, encoding="utf-8") as f:
            for ln in f:
                m = re.match(r"^([A-Z_]+)=(.*)$", ln.strip())
                if m:
                    c[m.group(1)] = m.group(2).strip()
    except OSError:
        pass
    c["NTFY"] = c["NTFY"].rstrip("/")
    return c


def tz(c):
    try:
        from zoneinfo import ZoneInfo
        return ZoneInfo(c.get("TZ") or "UTC")
    except Exception:  # noqa: BLE001
        return datetime.timezone.utc


def clean(s, n=120):
    """Attacker text: printable only, one line, cut short. It's data, never run."""
    s = "" if s is None else str(s)
    s = "".join(ch if ch.isprintable() else " " for ch in s)
    s = re.sub(r"\s+", " ", s).strip()
    return s if len(s) <= n else s[: n - 1] + "…"


def ascii_title(s):
    return s.encode("ascii", "replace").decode("ascii")[:120]


# ── sending ───────────────────────────────────────────────────────────────
class Sender:
    """Posts to ntfy, spaced out (ntfy.sh allows ~1 message per 10 s after a burst)."""

    def __init__(self, c):
        self.c = c
        self.last = 0.0
        self.day = None
        self.loud_today = 0
        self.held = 0  # loud alerts folded into the next batch because of the cap

    def post(self, title, body, prio=3, tags=""):
        if not self.c.get("TOPIC"):
            print("no TOPIC set; not sending:", title, flush=True)
            return False
        body = body.encode("utf-8")[:MAX_BODY].decode("utf-8", "ignore")
        url = "%s/%s" % (self.c["NTFY"], self.c["TOPIC"])
        for attempt in range(5):
            gap = time.time() - self.last
            if gap < 11:
                time.sleep(11 - gap)
            req = urllib.request.Request(url, data=body.encode("utf-8"), method="POST", headers={
                "Title": ascii_title(title), "Priority": str(prio), "Tags": tags,
                "User-Agent": "securefront-bait/1"})
            try:
                with urllib.request.urlopen(req, timeout=20) as r:
                    r.read()
                self.last = time.time()
                return True
            except urllib.error.HTTPError as e:
                self.last = time.time()
                wait = 60 if e.code == 429 else 15
                print("ntfy said %s; retry in %ss" % (e.code, wait * (attempt + 1)), flush=True)
                time.sleep(wait * (attempt + 1))
            except Exception as e:  # noqa: BLE001
                self.last = time.time()
                print("send failed (%s); retrying" % e, flush=True)
                time.sleep(15 * (attempt + 1))
        return False

    def loud(self, title, body, tags, prio=4):
        today = datetime.date.today()
        if today != self.day:
            self.day, self.loud_today = today, 0
        if self.loud_today >= ALERT_CAP:
            self.held += 1
            return False
        self.loud_today += 1
        if self.loud_today == ALERT_CAP:
            body += "\n(That's %d alerts today. More get folded into the quiet 15-minute logs.)" % ALERT_CAP
        return self.post(title, body, prio, tags)


# ── reading the log ───────────────────────────────────────────────────────
class Follower:
    """tail -F for cowrie.json, surviving restarts (saved offset) and daily rotation."""

    def __init__(self, path, state):
        self.path = path
        self.f = None
        self.ino = None
        self.buf = b""
        self.saved = state.get("follow") or {}

    def _open(self, resume):
        try:
            f = open(self.path, "rb")
        except OSError:
            return False
        st = os.fstat(f.fileno())
        self.f, self.ino, self.buf = f, st.st_ino, b""
        if resume and self.saved.get("ino") == st.st_ino and 0 <= self.saved.get("pos", 0) <= st.st_size:
            f.seek(self.saved["pos"])
        self.saved = {}
        return True

    def lines(self):
        if self.f is None and not self._open(resume=True):
            return []
        chunk = self.f.read()
        if chunk:
            self.buf += chunk
            *done, self.buf = self.buf.split(b"\n")
            return [x.decode("utf-8", "replace") for x in done]
        try:
            st = os.stat(self.path)
            if st.st_ino != self.ino or st.st_size < self.f.tell():
                self.f.close()
                self.f = None
                self._open(resume=False)
        except OSError:
            pass
        return []

    def pos(self):
        if self.f is None:
            return {}
        return {"ino": self.ino, "pos": self.f.tell() - len(self.buf)}


# ── making sense of events ────────────────────────────────────────────────
def new_window():
    return {"start": time.time(), "connects": 0, "tries": 0, "ips": collections.Counter(),
            "creds": collections.Counter(), "got_in": [], "files": []}


def session_line(s):
    who = "%s (%s)" % (s["ip"], s.get("proto") or "ssh")
    if s.get("login"):
        who += " as %s / %s" % s["login"]
    cmds = "; ".join(s["cmds"][:12])
    if len(s["cmds"]) > 12:
        cmds += "; …%d more" % (len(s["cmds"]) - 12)
    return who + (": " + cmds if cmds else ": no commands")


class Brain:
    def __init__(self, sender, c):
        self.tx = sender
        self.c = c
        self.sessions = {}
        self.win = new_window()
        self.day_key = None
        self.day = {"tries": 0, "ips": set(), "got_in": 0, "files": 0}

    def _day(self):
        k = datetime.datetime.now(tz(self.c)).date()
        if k != self.day_key:
            self.day_key = k
            self.day = {"tries": 0, "ips": set(), "got_in": 0, "files": 0}
        return self.day

    def feed(self, e):
        ev = e.get("eventid", "")
        sid = e.get("session") or "?"
        ip = clean(e.get("src_ip"), 45)
        s = self.sessions.get(sid)
        if s is None:
            s = self.sessions[sid] = {"ip": ip or "?", "proto": e.get("protocol"), "login": None,
                                      "cmds": [], "files": [], "t": time.time()}
        d = self._day()
        if ev == "cowrie.session.connect":
            s["proto"] = e.get("protocol") or s["proto"]
            self.win["connects"] += 1
            self.win["ips"][s["ip"]] += 1
            d["ips"].add(s["ip"])
        elif ev in ("cowrie.login.failed", "cowrie.login.success"):
            u, p = clean(e.get("username"), 40), clean(e.get("password"), 40)
            self.win["tries"] += 1
            self.win["creds"]["%s / %s" % (u, p)] += 1
            d["tries"] += 1
            if ev == "cowrie.login.success":
                s["login"] = (u, p)
        elif ev == "cowrie.command.input":
            s["cmds"].append(clean(e.get("input"), 160))
        elif ev in ("cowrie.session.file_download", "cowrie.session.file_upload"):
            what = clean(e.get("url") or e.get("filename") or e.get("outfile"), 200)
            sha = clean(e.get("shasum"), 64)
            verb = "download" if ev.endswith("download") else "upload"
            s["files"].append(what)
            self.win["files"].append("%s %s %s" % (s["ip"], verb, what))
            d["files"] += 1
            self.tx.loud("Bait caught a file %s" % verb,
                         "From %s: %s\nsha256 %s\nKept on the server, never run." % (s["ip"], what, sha or "?"),
                         "package,warning")
        elif ev == "cowrie.session.closed":
            self.sessions.pop(sid, None)
            if s.get("login"):
                line = session_line(s)
                self.win["got_in"].append(line)
                d["got_in"] += 1
                self.tx.loud("Someone got into the bait", line + "\nFake shell only; nothing real was touched.",
                             "rotating_light")
        # forget sessions that never closed
        if len(self.sessions) > 500:
            cut = time.time() - 7200
            for k in [k for k, v in self.sessions.items() if v["t"] < cut]:
                self.sessions.pop(k, None)

    def flush_batch(self, force=False):
        w = self.win
        if time.time() - w["start"] < BATCH_SECS and not force:
            return
        self.win = new_window()
        if not (w["connects"] or w["tries"] or w["got_in"] or w["files"] or self.tx.held):
            return
        zone = tz(self.c)
        a = datetime.datetime.fromtimestamp(w["start"], zone).strftime("%-I:%M")
        b = datetime.datetime.now(zone).strftime("%-I:%M %p")
        title = "Bait log %s-%s: %d tries, %d IPs" % (a, b, w["tries"], len(w["ips"]))
        lines = []
        if w["got_in"]:
            lines.append("GOT IN (%d):" % len(w["got_in"]))
            lines += ["  " + x for x in w["got_in"]]
        if w["files"]:
            lines.append("FILES:")
            lines += ["  " + x for x in w["files"]]
        if w["ips"]:
            lines.append("Top IPs: " + ", ".join("%s x%d" % kv for kv in w["ips"].most_common(10)))
        if w["creds"]:
            lines.append("Logins tried: " + ", ".join("%s x%d" % kv for kv in w["creds"].most_common(12)))
        if self.tx.held:
            lines.append("(%d alerts held back by the daily cap are in this log)" % self.tx.held)
            self.tx.held = 0
        body = "\n".join(lines)
        if len(body.encode("utf-8")) > MAX_BODY:
            body = body.encode("utf-8")[: MAX_BODY - 60].decode("utf-8", "ignore") + "\n…cut; full log on the server"
        self.tx.post(title, body or "Only connections, no logins tried.", 1, "card_index")

    def digest(self):
        d = self._day()
        self.tx.post("Bait today: %d tries from %d IPs" % (d["tries"], len(d["ips"])),
                     "%d got in, %d file grabs so far today." % (d["got_in"], d["files"]), 2, "bar_chart")


def service_state(name):
    try:
        return subprocess.run(["systemctl", "is-active", name], capture_output=True, text=True,
                              timeout=10).stdout.strip()
    except Exception:  # noqa: BLE001
        return "unknown"


def load_state():
    try:
        with open(STATE, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def save_state(st):
    try:
        tmp = STATE + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(st, f)
        os.replace(tmp, STATE)
    except OSError as e:
        print("couldn't save state:", e, flush=True)


def run():
    c = load_conf()
    st = load_state()
    tx = Sender(c)
    brain = Brain(tx, c)
    fol = Follower(LOG, st)
    stop = {"now": False}

    def bye(*_):
        stop["now"] = True
    signal.signal(signal.SIGTERM, bye)
    signal.signal(signal.SIGINT, bye)

    phase = "LIVE on ports 22 and 23" if c.get("PHASE") == "2" else "set up, waiting for activate (bait on 2222/2223)"
    tx.post("Bait server online", "Bait is %s. Quiet logs every 15 min, alerts when someone gets in." % phase,
            2, "white_check_mark")

    last_digest = st.get("last_digest", "")
    bait_was = service_state("cowrie")
    last_health = time.time()
    last_save = time.time()
    while not stop["now"]:
        got = False
        for ln in fol.lines():
            ln = ln.strip()
            if not ln:
                continue
            got = True
            try:
                brain.feed(json.loads(ln))
            except ValueError:
                continue
        brain.flush_batch()
        now = datetime.datetime.now(tz(c))
        key = now.strftime("%Y-%m-%d ") + str(now.hour)
        if now.hour in DIGEST_HOURS and now.minute < 10 and key != last_digest:
            last_digest = key
            brain.digest()
        if time.time() - last_health > 120:
            last_health = time.time()
            s = service_state("cowrie")
            if s != bait_was:
                if s != "active":
                    tx.post("Bait stopped (%s)" % s, "The bait isn't running. It restarts by itself; "
                            "if this keeps coming, check: sudo honeypot status", 4, "warning")
                elif bait_was not in ("active", "unknown"):
                    tx.post("Bait running again", "Back up.", 2, "white_check_mark")
                bait_was = s
        if time.time() - last_save > 30:
            last_save = time.time()
            save_state({"follow": fol.pos(), "last_digest": last_digest})
        if not got:
            time.sleep(2)
    brain.flush_batch(force=True)
    save_state({"follow": fol.pos(), "last_digest": last_digest})


# ── report (for `honeypot recent` / Secure Front on the phone) ────────────
def iter_events(hours):
    since = time.time() - hours * 3600
    files = sorted(glob.glob(LOG + ".*"), key=os.path.getmtime) + [LOG]
    for p in files:
        try:
            if os.path.getmtime(p) < since:
                continue
            with open(p, encoding="utf-8", errors="replace") as f:
                for ln in f:
                    try:
                        e = json.loads(ln)
                    except ValueError:
                        continue
                    ts = e.get("timestamp", "")
                    try:
                        t = datetime.datetime.fromisoformat(ts.replace("Z", "+00:00")).timestamp()
                    except ValueError:
                        t = 0
                    if t >= since:
                        e["_t"] = t
                        yield e
        except OSError:
            continue


def report(hours=24, short=False):
    c = load_conf()
    zone = tz(c)
    ips, creds, sessions, files = collections.Counter(), collections.Counter(), {}, []
    tries = connects = 0
    for e in iter_events(hours):
        ev, sid = e.get("eventid", ""), e.get("session", "?")
        s = sessions.setdefault(sid, {"ip": clean(e.get("src_ip"), 45), "proto": e.get("protocol"),
                                      "login": None, "cmds": [], "t": e["_t"]})
        if ev == "cowrie.session.connect":
            connects += 1
            ips[s["ip"]] += 1
        elif ev in ("cowrie.login.failed", "cowrie.login.success"):
            tries += 1
            u, p = clean(e.get("username"), 40), clean(e.get("password"), 40)
            creds["%s / %s" % (u, p)] += 1
            if ev == "cowrie.login.success":
                s["login"] = (u, p)
        elif ev == "cowrie.command.input":
            s["cmds"].append(clean(e.get("input"), 160))
        elif ev in ("cowrie.session.file_download", "cowrie.session.file_upload"):
            files.append((e["_t"], s["ip"], clean(e.get("url") or e.get("filename"), 200)))
    got_in = sorted((s for s in sessions.values() if s["login"]), key=lambda s: s["t"])
    print("Last %dh: %d connections, %d login tries from %d IPs, %d got in, %d file grabs"
          % (hours, connects, tries, len(ips), len(got_in), len(files)))
    if short:
        return 0
    if got_in:
        print("\nGot in (newest last):")
        for s in got_in[-15:]:
            when = datetime.datetime.fromtimestamp(s["t"], zone).strftime("%b %-d %-I:%M %p")
            print("  %s  %s" % (when, session_line(s)))
    if files:
        print("\nFiles they tried to grab (kept, never run):")
        for t, ip, what in files[-10:]:
            print("  %s  %s  %s" % (datetime.datetime.fromtimestamp(t, zone).strftime("%b %-d %-I:%M %p"), ip, what))
    if ips:
        print("\nBusiest IPs:")
        for ip, n in ips.most_common(10):
            print("  %-40s %d" % (ip, n))
    if creds:
        print("\nLogins they tried most:")
        for cr, n in creds.most_common(10):
            print("  %-40s %d" % (cr, n))
    return 0


def main(argv):
    cmd = argv[1] if len(argv) > 1 else "run"
    if cmd == "run":
        run()
        return 0
    if cmd == "report":
        hours = int(argv[2]) if len(argv) > 2 and argv[2].isdigit() else 24
        return report(hours, short="--short" in argv)
    if cmd == "test":
        ok = Sender(load_conf()).post("Bait test alert", "If you see this, alerts from your bait server reach your phone.",
                                      3, "test_tube")
        print("Test alert sent." if ok else "Test alert didn't go through (check internet / topic).")
        return 0 if ok else 1
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
