"""forge-calendar: the next week's events for the clock popover.

Fetches the private iCal address in ~/.config/forge/calendar.env
(CALENDAR_ICS=...), keeps a copy in ~/.cache/forge/calendar.ics and writes
~/.cache/forge/calendar.json: today and the next 7 days. Weekly, daily and
monthly repeats are followed; other repeat rules show the first date only.
Without the file it writes an empty list.
"""
import datetime as dt
import json
import os
import sys
import urllib.request
from zoneinfo import ZoneInfo

home = os.path.expanduser("~")
cfg = os.path.join(os.environ.get("XDG_CONFIG_HOME", home + "/.config"), "forge/calendar.env")
cache = os.path.join(os.environ.get("XDG_CACHE_HOME", home + "/.cache"), "forge")
os.makedirs(cache, exist_ok=True)
ics_path, out_path = cache + "/calendar.ics", cache + "/calendar.json"
local = dt.datetime.now().astimezone().tzinfo


def url():
    try:
        for line in open(cfg):
            k, _, v = line.strip().partition("=")
            if k == "CALENDAR_ICS":
                return v.strip().strip('"')
    except OSError:
        return None


def fetch(u):
    try:
        with urllib.request.urlopen(u, timeout=20) as r:
            data = r.read()
        with open(ics_path, "wb") as f:
            f.write(data)
    except OSError as e:
        print("fetch failed, using the cached copy:", e, file=sys.stderr)


def unfold(text):
    lines = []
    for raw in text.splitlines():
        if raw[:1] in (" ", "\t") and lines:
            lines[-1] += raw[1:]
        else:
            lines.append(raw)
    return lines


def when(name, value):
    params = dict(p.split("=", 1) for p in name.split(";")[1:] if "=" in p)
    if params.get("VALUE") == "DATE" or len(value) == 8:
        return dt.datetime.strptime(value[:8], "%Y%m%d").replace(tzinfo=local), True
    if value.endswith("Z"):
        t = dt.datetime.strptime(value, "%Y%m%dT%H%M%SZ").replace(tzinfo=dt.timezone.utc)
    else:
        try:
            tz = ZoneInfo(params["TZID"]) if "TZID" in params else local
        except Exception:
            tz = local
        t = dt.datetime.strptime(value[:15], "%Y%m%dT%H%M%S").replace(tzinfo=tz)
    return t.astimezone(local), False


def events(lines):
    ev = None
    for line in lines:
        if line == "BEGIN:VEVENT":
            ev = {}
        elif line == "END:VEVENT" and ev is not None:
            yield ev
            ev = None
        elif ev is not None and ":" in line:
            name, _, value = line.partition(":")
            key = name.split(";")[0]
            if key in ("DTSTART", "DTEND"):
                ev[key] = when(name, value)
            elif key in ("SUMMARY", "LOCATION", "RRULE", "STATUS"):
                ev[key] = value.replace("\\,", ",").replace("\\n", " ").replace("\\;", ";")


def occurrences(ev, start, end):
    s, allday = ev["DTSTART"]
    rule = dict(p.split("=", 1) for p in ev.get("RRULE", "").split(";") if "=" in p)
    step = {"DAILY": dt.timedelta(days=1), "WEEKLY": dt.timedelta(weeks=1)}.get(rule.get("FREQ"))
    step = step and step * int(rule.get("INTERVAL", 1))
    until = None
    if "UNTIL" in rule:
        until = when("UNTIL", rule["UNTIL"])[0]
    count = int(rule.get("COUNT", 0)) or None
    n, t = 0, s
    while t < end:
        if until and t > until or count and n >= count:
            break
        if t + dt.timedelta(hours=23 if allday else 0) >= start:
            yield t, allday
        n += 1
        if rule.get("FREQ") == "MONTHLY":
            m = t.month + int(rule.get("INTERVAL", 1))
            try:
                t = t.replace(year=t.year + (m - 1) // 12, month=(m - 1) % 12 + 1)
            except ValueError:
                break
        elif step:
            t += step
        else:
            break


def main():
    u = url()
    if not u:
        json.dump([], open(out_path, "w"))
        return
    if "--no-fetch" not in sys.argv:
        fetch(u)
    try:
        text = open(ics_path, encoding="utf-8", errors="replace").read()
    except OSError:
        json.dump([], open(out_path, "w"))
        return
    today = dt.datetime.now(local).replace(hour=0, minute=0, second=0, microsecond=0)
    end = today + dt.timedelta(days=8)
    found = []
    for ev in events(unfold(text)):
        if "DTSTART" not in ev or ev.get("STATUS") == "CANCELLED":
            continue
        for t, allday in occurrences(ev, today, end):
            day = (t.date() - today.date()).days
            label = "Today" if day == 0 else "Tomorrow" if day == 1 else t.strftime("%a %d")
            found.append({
                "ts": t.timestamp(),
                "day": label,
                "time": "All day" if allday else t.strftime("%H:%M"),
                "title": ev.get("SUMMARY", "(no title)"),
                "where": ev.get("LOCATION", ""),
            })
    found.sort(key=lambda e: e["ts"])
    json.dump(found[:30], open(out_path, "w"))


main()
