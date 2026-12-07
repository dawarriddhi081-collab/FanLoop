"""Generate the Fan Loop demo data (all people and venues are made up).

Run from anywhere:  python3 scripts/generate_data.py

Writes
  data/customer_profiles.csv   dataset 1: players
  data/sports_arenas.csv       dataset 2: courts, availability, staff, events
  docs/js/seed-data.js         the same data for the app's demo mode
  private/seed.sql             loads the data and demo accounts into Supabase
  private/logins.csv           demo emails and passwords (never commit this)
"""

import csv
import json
import random
import secrets
import uuid
from datetime import date, timedelta
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RNG = random.Random(2026)
TODAY = date.today()

DAYS = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
DAY_NUMBER = {"Sun": 0, "Mon": 1, "Tue": 2, "Wed": 3, "Thu": 4, "Fri": 5, "Sat": 6}
TIMES = ["Morning", "Afternoon", "Evening"]
SKILL_LABELS = {1: "Beginner", 2: "Improver", 3: "Intermediate", 4: "Advanced", 5: "Competitive"}

# id, name, category, what you book, popularity weight, price per hour in pence
SPORTS = [
    ("badminton", "Badminton", "Racket", "Court", 14, 1200),
    ("tennis", "Tennis", "Racket", "Court", 10, 1400),
    ("table-tennis", "Table Tennis", "Racket", "Table", 8, 600),
    ("squash", "Squash", "Racket", "Court", 6, 1000),
    ("padel", "Padel", "Racket", "Court", 8, 2400),
    ("pickleball", "Pickleball", "Racket", "Court", 4, 1000),
    ("football", "Football", "Team", "Pitch", 16, 4500),
    ("futsal", "Futsal", "Team", "Court", 4, 3600),
    ("basketball", "Basketball", "Team", "Court", 9, 3000),
    ("netball", "Netball", "Team", "Court", 6, 2800),
    ("volleyball", "Volleyball", "Team", "Court", 6, 2600),
    ("cricket", "Cricket", "Team", "Net", 7, 2000),
    ("hockey", "Hockey", "Team", "Pitch", 3, 5000),
    ("touch-rugby", "Touch Rugby", "Team", "Pitch", 3, 4000),
    ("handball", "Handball", "Team", "Court", 2, 3000),
    ("dodgeball", "Dodgeball", "Team", "Court", 2, 2500),
    ("ultimate-frisbee", "Ultimate Frisbee", "Team", "Pitch", 2, 3000),
    ("swimming", "Swimming", "Other", "Lane", 7, 800),
    ("running", "Running", "Other", "Track", 8, 500),
    ("climbing", "Climbing", "Other", "Wall", 5, 1100),
    ("boxing", "Boxing", "Other", "Ring", 4, 900),
    ("golf", "Golf", "Other", "Bay", 4, 1500),
]
SPORT_NAME = {s[0]: s[1] for s in SPORTS}
SPORT_UNIT = {s[0]: s[3] for s in SPORTS}
SPORT_PRICE = {s[0]: s[5] for s in SPORTS}

# id, name, type, area, address, sports
VENUES = [
    ("v01", "Loopside Leisure Centre", "Large leisure centre", "Canley", "1 Loopside Way, Canley, Coventry CV4",
     ["badminton", "basketball", "volleyball", "squash", "table-tennis", "swimming", "futsal", "netball"]),
    ("v02", "Violet Fields Sports Village", "Large leisure centre", "Coundon", "20 Violet Fields, Coundon, Coventry CV6",
     ["football", "hockey", "touch-rugby", "cricket", "ultimate-frisbee", "running", "tennis", "netball"]),
    ("v03", "Earlsdon Gate Sports Centre", "Mid-size sports centre", "Earlsdon", "8 Gatehouse Mews, Earlsdon, Coventry CV5",
     ["badminton", "tennis", "squash", "table-tennis", "pickleball"]),
    ("v04", "Foleshill Community Courts", "Mid-size sports centre", "Foleshill", "45 Weavers Yard, Foleshill, Coventry CV6",
     ["football", "basketball", "futsal", "handball", "dodgeball"]),
    ("v05", "Cheylesmore Active Hub", "Mid-size sports centre", "Cheylesmore", "3 Orchard Rise, Cheylesmore, Coventry CV3",
     ["badminton", "volleyball", "dodgeball", "handball", "boxing"]),
    ("v06", "Tile Hill Sports Barn", "Mid-size sports centre", "Tile Hill", "12 Barnfield Lane, Tile Hill, Coventry CV4",
     ["football", "cricket", "basketball", "climbing", "ultimate-frisbee"]),
    ("v07", "The Racket Room", "Specialist club", "City Centre", "6 Ribbon Court, City Centre, Coventry CV1",
     ["badminton", "squash", "table-tennis"]),
    ("v08", "Canalside Padel & Pickle", "Specialist club", "Longford", "2 Narrowboat Wharf, Longford, Coventry CV6",
     ["padel", "pickleball", "tennis"]),
    ("v09", "Walsgrave Fairways & Fitness", "Specialist club", "Walsgrave", "30 Fairway Drive, Walsgrave, Coventry CV2",
     ["golf", "running", "football"]),
    ("v10", "Radford Rock & Splash", "Specialist club", "Radford", "17 Summit Street, Radford, Coventry CV6",
     ["climbing", "swimming", "boxing"]),
]

AREAS = ["Canley", "Earlsdon", "Coundon", "Foleshill", "Cheylesmore", "Tile Hill", "City Centre",
         "Longford", "Walsgrave", "Radford", "Stoke", "Westwood Heath"]

FIRST_NAMES = """Aisha Arjun Amelia Ben Chloe Chen Daniel Divya Ethan Emma Farah Finn Grace George Hana Harry
Isla Ibrahim Jack Jasmine Kai Kavya Leo Lucy Mohammed Mia Noah Nia Oliver Olivia Priya Patrick Quinn Rohan Ruby
Sam Sofia Tariq Tess Umar Uma Victor Violet Will Wei Xander Yasmin Yusuf Zara Zain Adaeze Aaron Bella Bilal Callum
Carmen Dylan Dina Elliot Elena Freya Femi Gita Gabriel Holly Hugo Imogen Isaac Joel Jia Kofi Keira Liam Layla Marcus
Meera Nathan Nadia Oscar Orla Pooja Peter Rhys Rosa Sunil Sienna Theo Thandi Vikram Valentina Wren Wasim Yara Yuto
Zofia Zack Anika Mateo Ines""".split()

LAST_NAMES = """Khan Patel Smith Jones Taylor Brown Williams Wilson Evans Thomas Roberts Walker Wright Hughes Green
Hall Lewis Clarke Wood Harris Okafor Adeyemi Mensah Nowak Kowalski Singh Sharma Iyer Ahmed Hussain Ali Chen Wang Li
Nguyen Tanaka Garcia Rossi Silva Murphy Kelly Byrne Campbell Stewart Morgan Bennett Cooper Ward Foster Reid""".split()


def pence(value):
    return f"£{value / 100:.2f}"


def make_players():
    """100 made-up players, with enough people in every sport to match."""
    firsts = FIRST_NAMES[:]
    RNG.shuffle(firsts)
    names = []
    for i in range(100):
        names.append((firsts[i % len(firsts)], RNG.choice(LAST_NAMES)))
    names[0] = ("Aisha", "Khan")

    sport_ids = [s[0] for s in SPORTS]
    weights = [s[4] for s in SPORTS]
    players = []
    for i, (first, last) in enumerate(names, start=1):
        chosen = []
        for _ in range(RNG.choice([1, 2, 2, 3, 3])):
            pick = RNG.choices(sport_ids, weights=weights)[0]
            if pick not in chosen:
                chosen.append(pick)
        players.append({
            "no": i,
            "id": str(uuid.uuid5(uuid.NAMESPACE_URL, f"fanloop/player/{i}")),
            "name": f"{first} {last}",
            "email": f"player{i:03d}@example.com",
            "age": RNG.choices(range(18, 51), weights=[10] * 8 + [5] * 10 + [2] * 15)[0],
            "area": RNG.choice(AREAS),
            "social": RNG.choices(["casual", "balanced", "competitive"], weights=[4, 4, 3])[0],
            "days": sorted(RNG.sample(DAYS, RNG.randint(2, 4)), key=DAYS.index),
            "times": sorted(RNG.sample(TIMES, RNG.choice([1, 1, 2])), key=TIMES.index),
            "sports": {s: RNG.choices([1, 2, 3, 4, 5], weights=[2, 3, 4, 3, 2])[0] for s in chosen},
        })

    # The first player is the showcase demo account.
    players[0].update(age=24, area="Canley", social="balanced", days=["Tue", "Thu", "Sat"],
                      times=["Evening"], sports={"badminton": 3, "tennis": 2})

    # Guarantee at least five players per sport.
    for sport in sport_ids:
        while sum(sport in p["sports"] for p in players) < 5:
            candidate = RNG.choice(players[1:])
            if len(candidate["sports"]) < 4:
                candidate["sports"].setdefault(sport, RNG.randint(1, 5))

    for p in players:
        average = sum(p["sports"].values()) / len(p["sports"])
        p["confidence"] = max(1, min(5, round(average + RNG.choice([-1, 0, 0, 1]))))
    players[0]["confidence"] = 3
    return players


def make_arenas():
    courts, availability, staff, events = [], [], [], []
    staff_names = iter(RNG.sample([f"{f} {l}" for f in FIRST_NAMES for l in LAST_NAMES[:12]], 60))

    for venue_id, _, kind, _, _, sports in VENUES:
        for sport in sports:
            if kind == "Large leisure centre":
                count = 3 if sport in ("badminton", "football", "tennis") else 2
            elif kind == "Specialist club":
                count = 4 if sport in ("badminton", "padel", "golf") else 2
            else:
                count = 2 if sport in ("badminton", "football", "tennis", "table-tennis") else 1
            for number in range(1, count + 1):
                court_id = f"{venue_id}-{sport}-{number}"
                courts.append({
                    "id": court_id, "venue_id": venue_id, "sport_id": sport,
                    "name": f"{SPORT_NAME[sport]} {SPORT_UNIT[sport]} {number}",
                    "price_pence": SPORT_PRICE[sport], "active": True,
                })
                weekday_open = RNG.choice([8, 9, 12, 16, 17])
                weekend_close = RNG.choice([17, 18, 20])
                for day in DAYS:
                    if day in ("Sat", "Sun"):
                        start, end = 9, weekend_close
                    else:
                        start, end = weekday_open, 22
                    availability.append({
                        "id": f"{court_id}-{day.lower()}", "court_id": court_id,
                        "weekday": DAY_NUMBER[day], "start_hour": start, "end_hour": end,
                    })

        for index in range(RNG.randint(3, 4)):
            staff.append({
                "id": f"{venue_id}-s{index + 1}", "venue_id": venue_id, "name": next(staff_names),
                "role": "coach" if index < 2 else "organiser", "sport_id": sports[index % len(sports)],
            })

    styles = [
        ("casual", "{sport} Social", 1, 3, 400),
        ("casual", "Beginners' {sport} Taster", 1, 2, 300),
        ("balanced", "{sport} Mix & Match Night", 2, 4, 600),
        ("competitive", "{sport} Mini League", 3, 5, 900),
        ("balanced", "Coached {sport} Session", 1, 4, 1000),
    ]
    pairs = []
    covered = set()
    for venue in VENUES:  # one event for every sport somewhere
        for sport in venue[5]:
            if sport not in covered:
                covered.add(sport)
                pairs.append((venue[0], sport))
    for venue in VENUES:  # then two more per venue
        for sport in RNG.sample(venue[5], 2):
            pairs.append((venue[0], sport))

    for number, (venue_id, sport) in enumerate(pairs, start=1):
        social, title, low, high, price = RNG.choice(styles)
        people = [s for s in staff if s["venue_id"] == venue_id]
        lead = next((s for s in people if s["sport_id"] == sport), RNG.choice(people))
        events.append({
            "id": f"e{number:02d}", "venue_id": venue_id, "sport_id": sport, "staff_id": lead["id"],
            "title": title.format(sport=SPORT_NAME[sport]), "social": social,
            "min_skill": low, "max_skill": high, "days_ahead": RNG.randint(2, 42),
            "start_hour": RNG.choice([10, 12, 17, 18, 19, 20]), "capacity": RNG.choice([8, 12, 16, 20]),
            "price_pence": price, "status": "scheduled",
        })
    return courts, availability, staff, events


def make_activity(players, courts, availability, events):
    """Some existing bookings, sign-ups and play requests so screens are not empty."""
    bookings, signups, requests = [], [], []
    taken = set()
    windows = {(a["court_id"], a["weekday"]): a for a in availability}
    while len(bookings) < 60:
        player = RNG.choice(players)
        options = [c for c in courts if c["sport_id"] in player["sports"]]
        court = RNG.choice(options)
        ahead = RNG.randint(1, 13)
        weekday = ((TODAY + timedelta(days=ahead)).weekday() + 1) % 7
        window = windows[(court["id"], weekday)]
        hour = RNG.randrange(window["start_hour"], window["end_hour"])
        if (court["id"], ahead, hour) in taken:
            continue
        taken.add((court["id"], ahead, hour))
        bookings.append({
            "id": f"b{len(bookings) + 1:03d}", "player_id": player["id"], "court_id": court["id"],
            "days_ahead": ahead, "start_hour": hour, "amount_pence": court["price_pence"],
        })

    for event in events:
        keen = [p for p in players[1:] if event["sport_id"] in p["sports"]
                and event["min_skill"] <= p["sports"][event["sport_id"]] <= event["max_skill"]]
        for player in RNG.sample(keen, min(len(keen), RNG.randint(1, 6), event["capacity"] - 2)):
            signups.append({
                "id": f"g{len(signups) + 1:03d}", "event_id": event["id"], "player_id": player["id"],
                "amount_pence": event["price_pence"],
            })

    badminton_fans = [p for p in players[1:] if "badminton" in p["sports"]]
    for number, sender in enumerate(badminton_fans[:2], start=1):
        requests.append({"id": f"r{number}", "from_id": sender["id"], "to_id": players[0]["id"],
                         "sport_id": "badminton", "status": "pending"})
    return bookings, signups, requests


def availability_summary(court_id, availability):
    mine = {a["weekday"]: a for a in availability if a["court_id"] == court_id}
    week, weekend = mine[1], mine[6]
    return (f"Mon-Fri {week['start_hour']:02d}:00-{week['end_hour']:02d}:00; "
            f"Sat-Sun {weekend['start_hour']:02d}:00-{weekend['end_hour']:02d}:00")


def write_csvs(players, courts, availability, staff, events):
    (ROOT / "data").mkdir(exist_ok=True)
    with open(ROOT / "data" / "customer_profiles.csv", "w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f)
        w.writerow(["player_id", "name", "age", "area", "skills (1-5)", "confidence (1-5)",
                    "social_preference", "preferred_days", "preferred_times"])
        for p in players:
            w.writerow([
                f"P{p['no']:03d}", p["name"], p["age"], p["area"],
                "; ".join(f"{SPORT_NAME[s]}: {v} {SKILL_LABELS[v]}" for s, v in p["sports"].items()),
                p["confidence"], p["social"].title(), ", ".join(p["days"]), ", ".join(p["times"]),
            ])

    venue_by_id = {v[0]: v for v in VENUES}
    with open(ROOT / "data" / "sports_arenas.csv", "w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f)
        w.writerow(["venue", "venue_type", "court_name", "sport", "location", "price_per_hour",
                    "availability", "coaches_and_organisers", "events"])
        for c in courts:
            v = venue_by_id[c["venue_id"]]
            people = [s for s in staff if s["venue_id"] == c["venue_id"] and s["sport_id"] == c["sport_id"]]
            if not people:
                people = [s for s in staff if s["venue_id"] == c["venue_id"] and s["role"] == "organiser"]
            on = [e for e in events if e["venue_id"] == c["venue_id"] and e["sport_id"] == c["sport_id"]]
            w.writerow([
                v[1], v[2], c["name"], SPORT_NAME[c["sport_id"]], v[4], pence(c["price_pence"]),
                availability_summary(c["id"], availability),
                "; ".join(f"{s['name']} ({s['role']})" for s in people),
                "; ".join(f"{e['title']} on {(TODAY + timedelta(days=e['days_ahead'])):%d %b %Y} "
                          f"at {e['start_hour']:02d}:00" for e in on) or "None scheduled",
            ])


def write_seed_js(data):
    target = ROOT / "docs" / "js"
    target.mkdir(parents=True, exist_ok=True)
    (target / "seed-data.js").write_text(
        "// Generated by scripts/generate_data.py. Made-up demo data, no passwords.\n"
        "window.FANLOOP_SEED = " + json.dumps(data, separators=(",", ":"), ensure_ascii=False) + ";\n",
        encoding="utf-8",
    )


def q(value):
    """Quote a value for SQL."""
    if value is None:
        return "null"
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, (int, float)):
        return str(value)
    if isinstance(value, list):
        return "array[" + ",".join(q(v) for v in value) + "]::text[]"
    return "'" + str(value).replace("'", "''") + "'"


def insert(table, columns, rows, conflict="on conflict do nothing"):
    body = ",\n".join("  (" + ", ".join(row) + ")" for row in rows)
    return f"insert into {table} ({', '.join(columns)}) values\n{body}\n{conflict};\n"


def write_private(data, players, managers):
    private = ROOT / "private"
    private.mkdir(exist_ok=True)

    accounts = [(p["id"], p["email"], p["name"], "player") for p in players]
    accounts += [(m["id"], m["email"], m["name"], "manager") for m in managers]

    # Keep existing passwords when the script is run again.
    logins_file = private / "logins.csv"
    passwords = {}
    if logins_file.exists():
        with open(logins_file, encoding="utf-8-sig") as f:
            passwords = {row["email"]: row["password"] for row in csv.DictReader(f)}
    for _, email, _, _ in accounts:
        passwords.setdefault(email, "Loop-" + secrets.token_urlsafe(9))

    venue_of = {m["id"]: m["venue_name"] for m in managers}
    with open(logins_file, "w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f)
        w.writerow(["login_page", "name", "email", "password", "venue"])
        for user_id, email, name, role in accounts:
            w.writerow(["Player app" if role == "player" else "Venue manager", name, email,
                        passwords[email], venue_of.get(user_id, "")])

    sql = ["-- PRIVATE: contains demo passwords. Run once in the Supabase SQL editor, after schema.sql.",
           "begin;", ""]

    sql.append("create temporary table demo_accounts (id uuid, email text, name text, password text) on commit drop;")
    sql.append(insert("demo_accounts", ["id", "email", "name", "password"],
                      [[q(i), q(e), q(n), q(passwords[e])] for i, e, n, _ in accounts], ""))
    sql.append("""insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
  confirmation_token, email_change, email_change_token_new, recovery_token)
select '00000000-0000-0000-0000-000000000000', id, 'authenticated', 'authenticated', email,
  extensions.crypt(password, extensions.gen_salt('bf')), now(),
  '{"provider":"email","providers":["email"]}'::jsonb, jsonb_build_object('full_name', name), now(), now(),
  '', '', '', ''
from demo_accounts
on conflict do nothing;

insert into auth.identities (id, user_id, provider_id, provider, identity_data, last_sign_in_at, created_at, updated_at)
select gen_random_uuid(), id, id::text, 'email',
  jsonb_build_object('sub', id::text, 'email', email, 'email_verified', true), now(), now(), now()
from demo_accounts
on conflict do nothing;
""")
    sql.append("update public.accounts set role = 'manager' where id in ("
               + ", ".join(q(m["id"]) for m in managers) + ");\n")

    sql.append(insert("public.sports", ["id", "name", "category"],
                      [[q(s["id"]), q(s["name"]), q(s["category"])] for s in data["sports"]]))
    sql.append(insert("public.players",
                      ["id", "age", "area", "confidence", "social_preference", "preferred_days", "preferred_times"],
                      [[q(p["id"]), q(p["age"]), q(p["area"]), q(p["confidence"]), q(p["social"]),
                        q(p["days"]), q(p["times"])] for p in players]))
    sql.append(insert("public.player_sports", ["player_id", "sport_id", "skill"],
                      [[q(p["id"]), q(s), q(v)] for p in players for s, v in p["sports"].items()]))

    def table(name, rows):
        columns = list(rows[0].keys())
        return insert(name, columns, [[q(r[c]) for c in columns] for r in rows])

    sql.append(table("public.venues", data["venues"]))
    sql.append(table("public.courts", data["courts"]))
    sql.append(table("public.availability", data["availability"]))
    sql.append(table("public.staff", data["staff"]))

    sql.append(insert(
        "public.events",
        ["id", "venue_id", "sport_id", "staff_id", "title", "social", "min_skill", "max_skill",
         "event_date", "start_hour", "capacity", "price_pence", "status"],
        [[q(e["id"]), q(e["venue_id"]), q(e["sport_id"]), q(e["staff_id"]), q(e["title"]), q(e["social"]),
          q(e["min_skill"]), q(e["max_skill"]), f"current_date + {e['days_ahead']}", q(e["start_hour"]),
          q(e["capacity"]), q(e["price_pence"]), q(e["status"])] for e in data["events"]]))

    court_venue = {c["id"]: c["venue_id"] for c in data["courts"]}
    event_venue = {e["id"]: e["venue_id"] for e in data["events"]}
    # Bookings keep their weekday, so each one still falls inside the court's opening hours.
    sql.append(insert(
        "public.bookings", ["id", "player_id", "court_id", "booking_date", "start_hour", "amount_pence"],
        [[q(b["id"]), q(b["player_id"]), q(b["court_id"]),
          f"date '{TODAY + timedelta(days=b['days_ahead'])}' + "
          f"(greatest(0, current_date - date '{TODAY}' + 6) / 7) * 7",
          q(b["start_hour"]), q(b["amount_pence"])] for b in data["bookings"]]))
    sql.append(insert("public.event_signups", ["id", "event_id", "player_id"],
                      [[q(s["id"]), q(s["event_id"]), q(s["player_id"])] for s in data["signups"]]))

    payments = [[q("pay-" + b["id"]), q(b["player_id"]), q(court_venue[b["court_id"]]), q(b["id"]), "null",
                 q(b["amount_pence"]), q("FL-SEED-" + b["id"].upper())] for b in data["bookings"]]
    payments += [[q("pay-" + s["id"]), q(s["player_id"]), q(event_venue[s["event_id"]]), "null", q(s["id"]),
                  q(s["amount_pence"]), q("FL-SEED-" + s["id"].upper())] for s in data["signups"]]
    sql.append(insert("public.payments",
                      ["id", "player_id", "venue_id", "booking_id", "signup_id", "amount_pence", "reference"],
                      payments))
    sql.append(insert("public.play_requests", ["id", "from_id", "to_id", "sport_id", "status"],
                      [[q(r["id"]), q(r["from_id"]), q(r["to_id"]), q(r["sport_id"]), q(r["status"])]
                       for r in data["requests"]]))
    sql.append("commit;\n")
    (private / "seed.sql").write_text("\n".join(sql), encoding="utf-8")


def main():
    players = make_players()
    courts, availability, staff, events = make_arenas()
    bookings, signups, requests = make_activity(players, courts, availability, events)

    manager_names = ["Helen Marsh", "Dev Anand", "Ruth Okoro", "Imran Sheikh", "Paula Quinn",
                     "Martin Fell", "Sana Mirza", "Joe Lockwood", "Karen Dyer", "Luis Moreno"]
    managers = [{
        "id": str(uuid.uuid5(uuid.NAMESPACE_URL, f"fanloop/manager/{i}")),
        "email": f"manager{i:02d}@example.com", "name": manager_names[i - 1],
        "venue_id": venue[0], "venue_name": venue[1],
    } for i, venue in enumerate(VENUES, start=1)]
    owner = {m["venue_id"]: m["id"] for m in managers}

    data = {
        "sports": [{"id": s[0], "name": s[1], "category": s[2]} for s in SPORTS],
        "areas": AREAS,
        "players": [{k: p[k] for k in ("id", "name", "email", "age", "area", "confidence",
                                       "social", "days", "times", "sports")} for p in players],
        "managers": [{k: m[k] for k in ("id", "name", "email", "venue_id")} for m in managers],
        "venues": [{"id": v[0], "name": v[1], "type": v[2], "area": v[3], "address": v[4],
                    "owner_id": owner[v[0]]} for v in VENUES],
        "courts": courts, "availability": availability, "staff": staff, "events": events,
        "bookings": bookings, "signups": signups, "requests": requests,
    }

    write_csvs(players, courts, availability, staff, events)
    write_seed_js(data)
    write_private(data, players, managers)
    print(f"{len(players)} players, {len(VENUES)} venues, {len(courts)} courts, {len(staff)} staff, "
          f"{len(events)} events, {len(bookings)} bookings, {len(signups)} sign-ups")


if __name__ == "__main__":
    main()
