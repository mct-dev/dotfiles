"""SketchyBar's next event and per-Mac calendar picker. No third-party Python modules."""

import fcntl
import hashlib
import json
import math
import os
import platform
import plistlib
import shlex
import shutil
import subprocess
import sys
import time
from datetime import datetime
from pathlib import Path

ENV = os.environ
STATE = Path(ENV.get("STATE_DIR", Path.home() / ".local/state/sketchybar"))
CACHE = STATE / "calendar.json"
CHOICE = STATE / "calendars.json"
DAYS = 30
REFRESH = 180


def read(path, default):
    try:
        return json.loads(path.read_text())
    except (OSError, ValueError):
        return default


def write(path, data):
    tmp = path.with_suffix(f".{os.getpid()}.tmp")
    tmp.write_text(json.dumps(data))
    tmp.replace(path)


def one_line(text):
    return " ".join((text or "").replace("\0", "").split())


def shorten(text, limit):
    return text if len(text) <= limit else text[:limit - 1].rstrip() + "…"


def countdown(seconds):
    if seconds < 60:
        return "<1m"
    minutes = math.ceil(seconds / 60)
    hours, minutes = divmod(minutes, 60)
    if hours >= 24:
        days, hours = divmod(hours, 24)
        return f"{days}d" + (f" {hours}h" if hours else "")
    if hours:
        return f"{hours}h" + (f" {minutes}m" if minutes else "")
    return f"{minutes}m"


def gog(*args):
    return json.loads(subprocess.check_output(
        ["gog", *args, "--json", "--no-input", "--readonly"],
        timeout=20, stderr=subprocess.DEVNULL,
    ))


def google_account():
    account = ENV.get("SKETCHYBAR_CALENDAR_ACCOUNT")
    if not account and shutil.which("gog"):
        accounts = gog("auth", "list").get("accounts") or []
        account = next((a["email"] for a in accounts if "calendar" in a.get("services", [])), None)
    return account


def google_calendars(account):
    calendars = gog("calendar", "calendars", "--account", account, "--all")["calendars"]
    return [
        dict(id=c["id"], name=one_line(c.get("summaryOverride") or c.get("summary") or c["id"]),
             selected=bool(c.get("selected") or c.get("primary")))
        for c in calendars if c.get("accessRole") not in ("none", "freeBusyReader")
    ]


def google_events(account, ids):
    if not ids:
        return []
    result = gog("calendar", "events", "--account", account, "--calendars", ",".join(ids),
                 "--from", "now", "--days", str(DAYS), "--max", "100", "--sort=start",
                 "--fields=items(summary,start,status,eventType,attendees(self,responseStatus),"
                 "htmlLink,hangoutLink,conferenceData(entryPoints(entryPointType,uri))),nextPageToken")
    events = []
    for e in result.get("events") or []:
        start = e.get("start", {}).get("dateTime")
        if not start or e.get("status") == "cancelled" or e.get("eventType") == "workingLocation":
            continue
        if any(a.get("self") and a.get("responseStatus") == "declined" for a in (e.get("attendees") or [])):
            continue
        points = (e.get("conferenceData") or {}).get("entryPoints") or []
        video = e.get("hangoutLink") or next((p.get("uri") for p in points
                                              if p.get("entryPointType") == "video"), "")
        events.append(dict(id=e["calendarId"], title=e.get("summary"),
                           start=datetime.fromisoformat(start.replace("Z", "+00:00")).timestamp(),
                           url=video or e.get("htmlLink") or "", video=bool(video)))
    return events


def mac_agenda(request=False):
    # Compile once. The usage description lets macOS explain the access request.
    source = Path(__file__).with_name("mac_events.swift")
    helper = STATE / "SketchyBarCalendar"
    if not helper.exists() or helper.stat().st_mtime < source.stat().st_mtime:
        info = STATE / "calendar.plist"
        info.write_bytes(plistlib.dumps({
            "CFBundleIdentifier": "local.sketchybar.calendar",
            "CFBundleName": "SketchyBar Calendar",
            "NSCalendarsFullAccessUsageDescription": "Show your next event and time remaining in SketchyBar.",
        }))
        subprocess.run(["/usr/bin/swiftc", "-target", platform.machine() + "-apple-macos14.0",
                        str(source), "-o", str(helper), "-Xlinker", "-sectcreate", "-Xlinker", "__TEXT",
                        "-Xlinker", "__info_plist", "-Xlinker", str(info)], check=True, timeout=90)
    args = [str(helper), json.dumps(read(CHOICE, None)), str(DAYS)]
    if request:
        args.append("--request")
    result = subprocess.run(args, stdout=subprocess.PIPE, timeout=90 if request else 15)
    if result.returncode in (2, 3):
        return {"permission": "request" if result.returncode == 2 else "settings",
                "calendars": [], "events": []}
    result.check_returncode()
    return json.loads(result.stdout)


def selected(calendars):
    preferred = read(CHOICE, [c["id"] for c in calendars if c["selected"]])
    return [c["id"] for c in calendars if c["id"] in preferred]


def upcoming(cache, ids, now):
    return min((e for e in cache.get("events", []) if e["id"] in ids and e["start"] > now),
               key=lambda e: e["start"], default=None)


def bar(*args):
    subprocess.run(["sketchybar", *args], check=True)


def render(cache, limit):
    ids = selected(cache.get("calendars", []))
    now = time.time()
    event = upcoming(cache, ids, now)
    soon = event and event["start"] - now <= 300
    if cache.get("permission"):
        label = "Connect Calendar"
    elif event:
        label = f'{shorten(event["title"], limit)} · in {countdown(event["start"] - now)}'
    elif cache.get("error"):
        label = "Calendar offline"
    elif not ids:
        label = "Choose calendars"
    else:
        label = f"No events in {DAYS}d"
    color = ENV["YELLOW"] if soon or cache.get("error") else ENV["ACCENT"]
    bar("--set", "meeting", f"label={label}", f"icon.color={color}",
        "background.drawing=" + ("on" if soon else "off"), "background.color=" + ENV["PILL_HI"])


def refresh(limit, force=False, request=False):
    # Only the fetch holds the lock. Menu clicks can always change the selection.
    with (STATE / "calendar.lock").open("w") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return
        cache = read(CACHE, {})
        now = time.time()
        changed = cache.get("ids") != selected(cache.get("calendars", []))
        fetch = force or changed or now - cache.get("checked", 0) >= REFRESH
        if fetch:
            try:
                cache.pop("permission", None)
                if force or now - cache.get("listed", 0) >= 3600:
                    account = google_account()
                    if account:
                        cache["calendars"] = google_calendars(account)
                    cache.update(account=account, listed=now)
                if cache.get("account"):
                    ids = selected(cache["calendars"])
                    events = google_events(cache["account"], ids)
                else:
                    cache.update(mac_agenda(request))
                    ids, events = selected(cache["calendars"]), cache["events"]
                # Only a few upcoming events are needed between refreshes.
                events = sorted((e for e in events if e["start"] > now), key=lambda e: e["start"])[:12]
                for e in events:
                    e["title"] = one_line(e["title"]) or "Untitled event"
                cache.update(ids=ids, events=events, synced=now, error=False)
            except (OSError, subprocess.SubprocessError, ValueError, KeyError):
                cache.update(error=True, ids=selected(cache.get("calendars", [])), listed=0)
                if now - cache.get("synced", 0) > 3600:
                    cache["events"] = []
            cache["checked"] = now
            write(CACHE, cache)
        render(cache, limit)
        if fetch:
            item = json.loads(subprocess.check_output(["sketchybar", "--query", "meeting"]))
            if item.get("popup", {}).get("drawing") == "on":
                menu(cache, limit)


def key(value):
    # Only a hex identifier crosses into click_script. Never interpolate calendar text or URLs.
    return hashlib.sha256(value.encode()).hexdigest()[:16]


def menu(cache, limit, toggle=False):
    calendars = cache.get("calendars", [])
    ids = selected(calendars)
    event = upcoming(cache, ids, time.time())
    plugin = shlex.quote(ENV["PLUGIN_DIR"] + "/meeting.sh")
    args = ["--remove", r"/^meeting\.p\..*/"]

    def row(name, title, icon="", action="", color="FG", font="Medium:13.0"):
        item = "meeting.p." + name
        args.extend(["--add", "item", item, "popup.meeting", "--set", item,
                     "label=" + shorten(title, 58), "label.font=" + ENV["TEXT_FONT"] + ":" + font,
                     "label.color=" + ENV[color], "label.padding_right=14", "icon=" + icon,
                     "icon.color=" + ENV["ACCENT"], "icon.width=30", "icon.align=center",
                     "icon.padding_left=4", "background.drawing=off"])
        if action:
            args.append(f"click_script={plugin} {action} {limit}")

    if event:
        when = datetime.fromtimestamp(event["start"]).strftime("%a %-I:%M %p")
        row("event", f'{when}  ·  {event["title"]}',
            ENV["ICON_VIDEO"] if event["video"] else ENV["ICON_MEETING"],
            "open-" + key(event["url"]), font="Semibold:13.0")
    if cache.get("permission"):
        row("connect", "Allow Calendar access…", ENV["ICON_MEETING"], cache["permission"])
    if calendars:
        row("header", "CALENDARS", color="FG_DIM", font="Bold:11.0")
    for cal in calendars:
        token = key(cal["id"])
        checked = cal["id"] in ids
        row(token, one_line(cal["name"]), ENV["ICON_DONE"] if checked else "",
            "toggle-" + token, "FG" if checked else "FG_DIM")
    if cache.get("error"):
        row("error", "Calendar unavailable. Check access and retry.", color="YELLOW")
    if CHOICE.exists():
        row("default", "Use default calendars", "", "default", "FG_DIM")
    row("refresh", "Refresh calendars", "↻", "refresh", "FG_DIM")
    if toggle:
        args.extend(["--set", "meeting", "popup.drawing=toggle"])
    bar(*args)


def main():
    os.umask(0o077)
    action = sys.argv[1] if len(sys.argv) > 1 else "update"
    limit = int(sys.argv[2]) if len(sys.argv) > 2 else 32
    if action == "update":
        refresh(limit, force=ENV.get("SENDER") == "system_woke")
        return
    cache = read(CACHE, {})
    calendars = cache.get("calendars", [])
    ids = selected(calendars)
    if action == "menu":
        menu(cache, limit, toggle=True)
        return
    if action.startswith("open-"):
        bar("--set", "meeting", "popup.drawing=off")
        event = next((e for e in cache.get("events", []) if key(e["url"]) == action[5:]), None)
        if event:
            if event["url"].startswith("https://"):
                subprocess.run(["open", event["url"]])
            elif not cache.get("account"):
                subprocess.run(["open", "-a", "Calendar"])
        return
    if action == "default":
        CHOICE.unlink(missing_ok=True)
        menu(cache, limit)
        render(cache, limit)
    elif action.startswith("toggle-"):
        for cal in calendars:
            if key(cal["id"]) == action[7:]:
                if cal["id"] in ids:
                    ids.remove(cal["id"])
                else:
                    ids.append(cal["id"])
                write(CHOICE, ids)
                menu(cache, limit)
                render(cache, limit)
                break
    if action in ("refresh", "request", "settings"):
        bar("--set", "meeting", "popup.drawing=off")
        if action == "settings":
            subprocess.run(["open", "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars"])
        refresh(limit, force=True, request=action == "request")
    else:
        refresh(limit)


if __name__ == "__main__":
    main()
