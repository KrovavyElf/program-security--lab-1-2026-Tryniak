#!/usr/bin/env python3
"""Lab 7-8: базовий моніторинг журналів CineVerse (формат Serilog CLEF, один JSON на рядок).

Виявляє:
  * підбір пароля      — багато "AUTH login failed" з одного IP за вікно часу;
  * сплеск 401/403     — "AUTH jwt validation failed" / "AUTH access forbidden";
  * помилки сервера    — рівень Error/Fatal (5xx, недоступність БД/Redis);
  * відмови команд     — "AUDIT ... result=denied" з одного суб'єкта/IP.
Код виходу: 0 — тривог немає, 1 — є тривоги (зручно для cron/CI).

Використання:
  python3 scripts/monitor/log_monitor.py [--logs backend/logs] [--window 300] [--max-failed-logins 5]
  # у docker: docker compose cp backend:/app/logs ./logs_copy  і  --logs ./logs_copy
"""
import argparse
import glob
import json
import os
import sys
from collections import Counter, defaultdict
from datetime import datetime, timedelta, timezone


def parse_time(value):
    # CLEF: 2026-11-27T08:19:10.1234567Z — Python розуміє максимум 6 знаків дробової частини
    value = value.rstrip("Z")
    if "." in value:
        head, frac = value.split(".", 1)
        value = f"{head}.{frac[:6]}"
    return datetime.fromisoformat(value).replace(tzinfo=timezone.utc)


def read_events(paths):
    for path in paths:
        with open(path, encoding="utf-8", errors="replace") as handle:
            for line in handle:
                line = line.strip()
                if not line.startswith("{"):
                    continue
                try:
                    event = json.loads(line)
                    event["_t"] = parse_time(event["@t"])
                except (ValueError, KeyError):
                    continue
                yield event


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--logs", default="backend/src/CineVerse.WebApi/logs", help="папка з cineverse-*.json")
    ap.add_argument("--window", type=int, default=300, help="вікно аналізу, секунд (за замовч. 300)")
    ap.add_argument("--max-failed-logins", type=int, default=5)
    ap.add_argument("--max-denied", type=int, default=10)
    ap.add_argument("--max-errors", type=int, default=3)
    args = ap.parse_args()

    files = sorted(glob.glob(os.path.join(args.logs, "cineverse-*.json")))
    if not files:
        print(f"Журнали не знайдено у {args.logs}", file=sys.stderr)
        return 2
    events = sorted(read_events(files), key=lambda e: e["_t"])
    if not events:
        print("Немає подій для аналізу")
        return 0

    window = timedelta(seconds=args.window)
    alerts = []

    # 1) ковзне вікно для невдалих входів по IP
    failed = defaultdict(list)
    for e in events:
        if e.get("@mt", "").startswith("AUTH login failed"):
            failed[e.get("ClientIp", "?")].append(e["_t"])
    for ip, times in failed.items():
        j = 0
        for i, t in enumerate(times):
            while t - times[j] > window:
                j += 1
            if i - j + 1 >= args.max_failed_logins:
                alerts.append(f"ПІДБІР ПАРОЛЯ: {i - j + 1}+ невдалих входів з {ip} за {args.window} с (до {t.isoformat()})")
                break

    # 2) сплески 401/403 по IP
    denied_http = Counter()
    for e in events:
        mt = e.get("@mt", "")
        if mt.startswith("AUTH jwt validation failed") or mt.startswith("AUTH access forbidden"):
            denied_http[e.get("ClientIp", "?")] += 1
    for ip, n in denied_http.items():
        if n >= args.max_denied:
            alerts.append(f"ВІДМОВИ ДОСТУПУ: {n} подій 401/403 з {ip}")

    # 3) відмовлені команди по суб'єкту
    denied_cmd = Counter()
    for e in events:
        if e.get("@mt", "").startswith("AUDIT") and "result=denied" in e.get("@mt", ""):
            denied_cmd[(e.get("ActorId", "?"), e.get("ClientIp", "?"))] += 1
    for (actor, ip), n in denied_cmd.items():
        if n >= args.max_denied:
            alerts.append(f"ВІДМОВЛЕНІ ОПЕРАЦІЇ: {n} для actor={actor} з {ip}")

    # 4) помилки рівня Error/Fatal
    errors = [e for e in events if e.get("@l") in ("Error", "Fatal")]
    if len(errors) >= args.max_errors:
        last = errors[-1]
        alerts.append(f"ПОМИЛКИ СЕРВЕРА: {len(errors)} подій Error/Fatal, остання {last['_t'].isoformat()} "
                      f"[{last.get('@mt', '')[:80]}]")

    print(f"Проаналізовано {len(events)} подій з {len(files)} файл(ів); період {events[0]['_t']:%F %T} – {events[-1]['_t']:%F %T} UTC")
    if alerts:
        print("ТРИВОГИ:")
        for a in alerts:
            print(" !", a)
        return 1
    print("Тривог немає")
    return 0


if __name__ == "__main__":
    sys.exit(main())
