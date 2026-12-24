# Nachgestellter Google-Server: prüft Anfragen gegen die offizielle Beschreibung (disc.json) und liefert Beispielwerte.
import json, math, re, sys, os
from datetime import datetime, timedelta, timezone, date
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from urllib.parse import urlparse, parse_qs
D = json.load(open(os.path.join(os.path.dirname(__file__), "disc.json"))); S = D["schemas"]
M = D["resources"]["users"]["resources"]["dataTypes"]["resources"]["dataPoints"]["methods"]
TZ = timezone(timedelta(hours=1)); jetzt = datetime.now(TZ)
def z(t): return t.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
def log(*a): print(*a, file=open("/tmp/bilder/server.txt", "a"), flush=True)
def pruefe(schema, wert, ort=""):
    p = S[schema]["properties"]
    for k, v in wert.items():
        assert k in p, f"unbekanntes Feld {ort}{k}"
        if "$ref" in p[k]: pruefe(p[k]["$ref"], v, ort + k + ".")
        elif p[k]["type"] == "string": assert isinstance(v, str), k
        elif p[k]["type"] == "integer": assert isinstance(v, int), k
def dat(d): return {"year": d.year, "month": d.month, "day": d.day}
def nacht(tag):
    t = datetime(tag.year, tag.month, tag.day, 23, 40, tzinfo=TZ) - timedelta(days=1); start = t; st = []; kurz = []
    for art, m in [("AWAKE", 9), ("LIGHT", 22), ("DEEP", 41), ("LIGHT", 30), ("REM", 21), ("LIGHT", 48), ("AWAKE", 12), ("LIGHT", 25), ("DEEP", 33), ("REM", 38), ("LIGHT", 60), ("AWAKE", 4), ("REM", 45), ("LIGHT", 40 + tag.day % 20)]:
        e = t + timedelta(minutes=m); st.append((art, t, e))
        if art == "LIGHT" and m > 24: kurz.append(("AWAKE", t + timedelta(minutes=10), t + timedelta(minutes=11, seconds=30)))
        t = e
    f = lambda l: [{"type": a, "startTime": z(b), "startUtcOffset": "3600s", "endTime": z(c), "endUtcOffset": "3600s"} for a, b, c in l]
    return t, {"sleep": {"interval": {"startTime": z(start), "startUtcOffset": "3600s", "endTime": z(t), "endUtcOffset": "3600s"}, "type": "STAGES", "stages": f(st), "shortAwakenings": f(kurz), "summary": {"minutesAsleep": "400"}}}
def training(id, tage, h, m, dauer, art, **w):
    t = datetime(jetzt.year, jetzt.month, jetzt.day, h, m, tzinfo=TZ) - timedelta(days=tage); e = t + timedelta(minutes=dauer)
    x = {"exerciseType": art, "displayName": art.title(), "activeDuration": f"{dauer*60}s", "interval": {"startTime": z(t), "startUtcOffset": "3600s", "endTime": z(e), "endUtcOffset": "3600s"}, "metricsSummary": w}
    pruefe("Exercise", x); return t, {"dataPointName": "users/123/dataTypes/exercise/dataPoints/" + id, "exercise": x}
def zonen(*s): return dict(zip(["lightTime", "moderateTime", "vigorousTime", "peakTime"], [f"{x}s" for x in s]))
TR = [training("kraft", 1, 9, 0, 80, "STRENGTH_TRAINING", caloriesKcal=301.0, averageHeartRateBeatsPerMinute="110", steps="900", activeZoneMinutes="30", heartRateZoneDurations=zonen(3000, 1500, 300, 0)),
      training("rad", 1, 8, 0, 20, "BIKING", caloriesKcal=100.0, averageHeartRateBeatsPerMinute="115", distanceMillimeters=5000000.0),
      training("gehen", 1, 17, 0, 25, "WALKING", caloriesKcal=90.0, averageHeartRateBeatsPerMinute="95"),
      training("lauf", 3, 7, 0, 40, "RUNNING", caloriesKcal=400.0, averageHeartRateBeatsPerMinute="150", distanceMillimeters=7000000.0, steps="6500", activeZoneMinutes="60", heartRateZoneDurations=zonen(120, 480, 1500, 300))] + \
     [training(f"alt{i}", 5 + 2 * i, 16, 30, 60 + i, "STRENGTH_TRAINING", caloriesKcal=300.0 + i, averageHeartRateBeatsPerMinute="117") for i in range(30)]
class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def aus(self, code, d):
        b = json.dumps(d).encode(); self.send_response(code); self.send_header("Content-Type", "application/json"); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
    def tun(self, f):
        try:
            d = f(); log("OK", self.command, self.path[:230], "->", len(d.get("dataPoints", d.get("rollupDataPoints", []))), "Punkte", datetime.now().strftime("%H:%M:%S.%f")[:-3]); self.aus(200, d)
        except Exception as e: log("FEHLER", self.path, repr(e)); self.aus(400, {"error": {"code": 400, "message": str(e)}})
    def do_GET(self): self.tun(self.lesen)
    def do_POST(self): self.tun(self.senden)
    def lesen(self):
        assert self.headers["Authorization"] == "Bearer zugriff"
        u = urlparse(self.path); q = {k: v[0] for k, v in parse_qs(u.query, strict_parsing=True).items()}
        art = re.fullmatch(r"/v4/users/me/dataTypes/([a-z-]+)/dataPoints:reconcile", u.path).group(1)
        assert set(q) <= set(M["reconcile"]["parameters"]), q
        n = int(q["pageSize"]); feld = {"sleep": "sleep.interval.end_time", "daily-resting-heart-rate": "daily_resting_heart_rate.date", "daily-heart-rate-variability": "daily_heart_rate_variability.date", "exercise": "exercise.interval.civil_start_time", "daily-heart-rate-zones": "daily_heart_rate_zones.date"}[art]
        ab = re.fullmatch(re.escape(feld) + r' >= "([^"]+)"( AND ' + re.escape(feld) + r' < "([^"]+)")?', q["filter"]).group(1)
        heute = jetzt.date(); off = int(q.get("pageToken", 0)); alle = []
        if art == "sleep":
            assert n <= 25; ab = datetime.strptime(ab, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)
            for i in range(120):
                e, p = nacht(heute - timedelta(days=i))
                if e >= ab: alle.append(p)
        elif art == "exercise":
            assert n <= 25; ab = date.fromisoformat(ab); alle = [p for t, p in sorted(TR, key=lambda x: x[0], reverse=True) if t.date() >= ab]
        elif art == "daily-heart-rate-zones":
            alle = [{"dailyHeartRateZones": {"date": dat(date.fromisoformat(ab)), "heartRateZones": [{"heartRateZoneType": a, "minBeatsPerMinute": str(b), "maxBeatsPerMinute": str(c)} for a, b, c in [("LIGHT", 30, 116), ("MODERATE", 117, 144), ("VIGOROUS", 145, 179), ("PEAK", 180, 220)]]}}]
        else:
            ab = date.fromisoformat(ab)
            for i in range(120):
                t = heute - timedelta(days=i)
                if t >= ab: alle.append({"dailyRestingHeartRate": {"date": dat(t), "beatsPerMinute": str(55 + i % 4)}} if "resting" in art else {"dailyHeartRateVariability": {"date": dat(t), "averageHeartRateVariabilityMilliseconds": 41.5 + i % 9}})
        r = {"dataPoints": alle[off:off + n]}
        if off + n < len(alle): r["nextPageToken"] = str(off + n)
        return r
    def senden(self):
        roh = self.rfile.read(int(self.headers["Content-Length"])).decode()
        if self.path == "/token":
            q = {k: v[0] for k, v in parse_qs(roh, strict_parsing=True).items()}; assert q == {"client_id": "123-abc.apps.googleusercontent.com", "refresh_token": "dauer", "grant_type": "refresh_token"}, q
            return {"access_token": "zugriff", "expires_in": 3599, "token_type": "Bearer"}
        assert self.headers["Authorization"] == "Bearer zugriff"; k = json.loads(roh)
        art, was = re.fullmatch(r"/v4/users/me/dataTypes/([a-z-]+)/dataPoints:(\w+)", self.path).groups(); pruefe(M[was]["request"]["$ref"], k)
        if was == "rollUp":
            p = lambda s: datetime.strptime(s, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc); a, b = p(k["range"]["startTime"]), p(k["range"]["endTime"])
            assert art == "heart-rate" and b - a <= timedelta(days=14) and k["windowSize"] in ("300s", "10s"); fenster = int(k["windowSize"][:-1]); assert fenster == 10 or a.timestamp() % 300 == 0; o = []
            while a < b:
                h = a.astimezone(TZ).hour; x = a.timestamp() / 60; bpm = (52 if h < 7 else 74) + a.minute / 9
                for t, p in TR:
                    if t <= a < datetime.strptime(p["exercise"]["interval"]["endTime"], "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc): bpm = int(p["exercise"]["metricsSummary"]["averageHeartRateBeatsPerMinute"]) + 16 * math.sin(x / 4) + 14 * math.sin(x / 1.1) + (9 * math.sin(x * 5) if fenster == 10 else 0)
                o.append({"startTime": z(a), "endTime": z(a + timedelta(seconds=fenster)), "heartRate": {"beatsPerMinuteAvg": bpm, "beatsPerMinuteMax": bpm + 5, "beatsPerMinuteMin": bpm - 5}}); a += timedelta(seconds=fenster)
            off = int(k.get("pageToken", 0)); r = {"rollupDataPoints": o[off:off + k["pageSize"]]}
            if off + k["pageSize"] < len(o): r["nextPageToken"] = str(off + k["pageSize"])
            return r
        g = lambda d: date(d["date"]["year"], d["date"]["month"], d["date"]["day"]); a, b = g(k["range"]["start"]), g(k["range"]["end"])
        assert art == "steps" and was == "dailyRollUp" and (b - a).days <= 90, (a, b)
        return {"rollupDataPoints": [{"civilStartTime": {"date": dat(a + timedelta(days=i)), "time": {}}, "civilEndTime": {"date": dat(a + timedelta(days=i + 1)), "time": {}}, "steps": {"countSum": str(7000 + 613 * (i % 9))}} for i in range((b - a).days)]}
ThreadingHTTPServer(("127.0.0.1", 8765), H).serve_forever()
