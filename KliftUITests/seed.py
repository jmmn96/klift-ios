"""Replaces the log of a local Klift dev server with the data the UI tests expect.

    python3 KliftUITests/seed.py http://localhost:8000

It deletes what is there, so it refuses any other host and any server that has sign-in.
"""
import json
import sys
from datetime import date, datetime, time, timedelta
from urllib.parse import urlsplit
from urllib.request import Request, urlopen

if len(sys.argv) != 2 or urlsplit(sys.argv[1]).hostname not in ("localhost", "127.0.0.1"):
    sys.exit(__doc__)
BASE = sys.argv[1].rstrip("/") + "/api/v1/"


def call(method, path, body=None):
    data = None if body is None else json.dumps(body).encode()
    answer = urlopen(Request(BASE + path, data, {"Content-Type": "application/json"}, method=method), timeout=10).read()
    return json.loads(answer) if answer else None


if call("GET", "config") != {"auth_mode": "dev"}:
    sys.exit("This server is not in dev mode")


def day(ago):
    return (date.today() - timedelta(ago)).isoformat()


def session(ago, title, minutes, lifts, wod=None):
    """lifts: name -> sets of (kg, reps, rpe or None, "W" for a warm-up)."""
    start = datetime.combine(date.today() - timedelta(ago), time(17, 30)).astimezone()
    made = call("POST", "sessions", {"performed_on": day(ago), "title": title, "started_at": start.isoformat(),
                                     "ended_at": (start + timedelta(minutes=minutes)).isoformat()})
    for name, sets in lifts.items():
        call("POST", "entries", {"session_id": made["id"], "exercise_id": exercises[name], "sets": [
            {"weight_kg": s[0], "reps": s[1], "rpe": s[2] if len(s) > 2 else None, "is_warmup": s[-1] == "W"} for s in sets]})
    if wod:
        call("POST", "wod-results", {"session_id": made["id"], **wod})


for old in call("GET", "bootstrap")["sessions"]:
    call("DELETE", "sessions/" + old["id"])
for old in call("GET", "routines"):
    call("DELETE", "routines/" + old["id"])
for old in call("GET", "planned"):
    call("DELETE", "planned/" + old["id"])
for old in call("GET", "runs"):
    call("DELETE", "runs/" + old["id"])
for old in call("GET", "activities"):
    call("DELETE", "activities/" + old["id"])
stretching = call("GET", "bootstrap").get("stretching")  # a server without it has none
if stretching:
    if stretching["plan"]:
        call("DELETE", "stretching/plan")
    for old in stretching["checks"]:
        call("DELETE", f"stretching/checks/{old['goal']}/{old['measured_on']}")
if call("GET", "profile"):
    call("PUT", "gym-week", {"days": []})
if call("GET", "profile"):  # it can't be deleted: only a new server shows the first questions as a card
    call("PUT", "profile", {"level": "lifts", "other_days": []})
for old in call("GET", "exercises"):
    if old["custom"]:
        call("DELETE", f"exercises/{old['id']}")
for old in call("GET", "bodyweight"):
    call("DELETE", "bodyweight/" + old["measured_on"])

exercises = {e["name"]: e["id"] for e in call("GET", "exercises")}
fran = next(w["id"] for w in call("GET", "wods") if w["name"] == "Fran")
session(33, "Test day", 95, {"Snatch": [(40, 3, None, "W"), (62, 1)], "Clean & jerk": [(50, 3, None, "W"), (85, 1, 8)],
                             "Back squat": [(60, 5, None, "W"), (90, 5, 8)]})
session(20, "Pull day", 50, {"Deadlift": [(100, 5, None, "W"), (130, 5, 7)], "Pull-up": [(0, 6)]}, {"wod_id": fran, "time_s": 305})
session(13, "Snatch + squat", 70, {"Snatch": [(40, 3, None, "W"), (65, 2)], "Back squat": [(60, 5, None, "W"), (95, 5, 8), (95, 5, 8)]})
session(6, "Pull day", 52, {"Deadlift": [(100, 5, None, "W"), (140, 5, 7), (140, 5, 8)], "Pull-up": [(0, 8), (0, 6)]})
session(3, "Snatch + squat", 74, {"Snatch": [(40, 3, None, "W"), (60, 2), (65, 2), (70, 1, 9)],
                                  "Back squat": [(60, 5, None, "W"), (100, 5, 8), (100, 5, 8), (100, 5, 8.5)]}, {"wod_id": fran, "time_s": 272})
for ago, kg in [(34, 88.4), (30, 88.1), (27, 87.9), (21, 87.6), (16, 87.9), (12, 87.2), (8, 87.0), (5, 86.9), (3, 87.1), (1, 86.6)]:
    call("PUT", "bodyweight/" + day(ago), {"weight_kg": kg})
call("PUT", "settings", {"body_type": "male"})
log = call("GET", "bootstrap")
print(*(f"{len(log[k])} {k}" for k in ("sessions", "entries", "results", "bodyweight")), sep=", ")
