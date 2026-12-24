#!/usr/bin/env python3
"""Check ReserveCalifornia for campsite availability and email when some opens up.

Standard library only, so it runs on the Python that ships with macOS's
command line tools (3.9+). Configuration comes from CW_* environment variables;
see campwatch.env.example.
"""
import argparse
import json
import os
import smtplib
import ssl
import sys
import urllib.request
from datetime import date, datetime, timedelta
from email.message import EmailMessage
from pathlib import Path

# Undocumented backend used by reservecalifornia.com (run by Tyler Technologies):
# https://www.tylertech.com/solutions/public-administration/outdoor-recreation
ENDPOINT = "https://california-rdr.prod.cali.rd12.recreation-management.tylerapp.com/rdr/search/place"

HEADERS = {
    "accept": "application/json",
    "content-type": "application/json",
    "origin": "https://reservecalifornia.com",
    "referer": "https://reservecalifornia.com/",
    "tenantid": "cali",
    "user-agent": "campwatch/2.0",
}

LOG_PATH = Path("/tmp/campwatch.run.log")
STATE_PATH = Path(__file__).resolve().parent / ".campwatch-state.json"


def log_line(msg: str) -> None:
    line = f"{datetime.now():%Y-%m-%d %H:%M:%S} {msg}"
    with LOG_PATH.open("a") as f:
        f.write(line + "\n")
    if sys.stdout.isatty():
        print(line)


def pick_start_date() -> date:
    fixed = os.getenv("CW_START_DATE", "").strip()
    if fixed:
        return date.fromisoformat(fixed)
    return date.today() + timedelta(days=int(os.getenv("CW_START_IN_DAYS", "30")))


def fetch_place(place_id: int, start: date, nights: int) -> dict:
    payload = {"PlaceId": place_id, "StartDate": start.isoformat(), "Nights": str(nights)}
    req = urllib.request.Request(
        ENDPOINT, data=json.dumps(payload).encode(), headers=HEADERS, method="POST"
    )
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.load(r)


def parse_place(data: dict, place_id: int, start: date) -> tuple[str, list[str]]:
    """Return (park name, one line per unit type with availability).

    Raises ValueError if the response isn't for the park and date we asked about.
    """
    place = data.get("SelectedPlace") or {}
    if place.get("PlaceId") != place_id:
        raise ValueError(f"response is not for PlaceId {place_id}")
    # Given a past date, the API silently answers for today instead.
    answered = str(data.get("StartDate"))[:10]
    if answered != start.isoformat():
        raise ValueError(f"asked about {start} but got an answer for {answered}")

    hits = []
    for fac in (place.get("Facilities") or {}).values():
        for ut in (fac.get("UnitTypes") or {}).values():
            count = int(ut.get("AvailableCount") or 0)
            if count > 0:
                hits.append(f"{fac.get('Name')} | {ut.get('Name')} | {count} available")
    return place.get("Name") or f"PlaceId {place_id}", hits


def send_email(subject: str, body: str) -> None:
    user = os.environ["CW_SMTP_USER"]
    msg = EmailMessage()
    msg["From"] = os.getenv("CW_EMAIL_FROM") or user
    msg["To"] = os.environ["CW_EMAIL_TO"]
    msg["Subject"] = subject
    msg.set_content(body)

    port = int(os.getenv("CW_SMTP_PORT", "587"))
    with smtplib.SMTP(os.environ["CW_SMTP_HOST"], port, timeout=60) as server:
        server.starttls(context=ssl.create_default_context())
        server.login(user, os.environ["CW_SMTP_PASS"])
        server.send_message(msg)


def load_state() -> dict:
    try:
        return json.loads(STATE_PATH.read_text())
    except (OSError, ValueError):
        return {}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument(
        "--dry-run", action="store_true", help="print the result; send no email, save no state"
    )
    args = parser.parse_args()

    place_id = int(os.getenv("CW_PLACE_ID", "681"))
    nights = int(os.getenv("CW_NIGHTS", "1"))
    start = pick_start_date()
    if start < date.today():
        log_line(f"SKIPPED start date {start} has passed, update CW_START_DATE")
        return 0

    try:
        name, hits = parse_place(fetch_place(place_id, start, nights), place_id, start)
    except (OSError, ValueError) as e:  # network/HTTP errors are OSErrors
        log_line(f"ERROR PlaceId={place_id} {start} nights={nights} err={e!r}")
        return 1

    desc = f"{name} {start} nights={nights}"
    if args.dry_run:
        print(f"{'OPEN' if hits else 'CLOSED'} {desc}", *hits, sep="\n")
        return 0

    # Email when availability first appears, not on every run while it lasts.
    # If it closes and reopens, that's a new email.
    search = f"{place_id}/{start}/{nights}"
    already_notified = load_state().get("notified") == search

    if not hits:
        log_line(f"CLOSED {desc}")
        if already_notified:
            STATE_PATH.unlink()
    elif already_notified:
        log_line(f"OPEN {desc} (already emailed)")
    else:
        body = "\n".join([
            f"{name}, {start}, {nights} night(s):",
            "",
            *hits,
            "",
            f"Book: https://reservecalifornia.com/park/{place_id}",
        ])
        try:
            send_email(f"CampWatch OPEN {desc}", body)
        except (OSError, smtplib.SMTPException) as e:
            log_line(f"ERROR OPEN {desc} but email failed, will retry err={e!r}")
            return 1
        STATE_PATH.write_text(json.dumps({"notified": search}))
        log_line(f"OPEN {desc} emailed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
