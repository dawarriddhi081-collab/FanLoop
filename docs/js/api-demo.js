// Demo backend: the same methods as api-supabase.js, with data kept in this browser.
(function () {
  const STORE = "fanloop-demo-v3";

  const pad = (n) => String(n).padStart(2, "0");
  const iso = (d) => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
  const inDays = (n) => { const d = new Date(); d.setDate(d.getDate() + n); return iso(d); };
  const weekdayOf = (date) => new Date(date + "T12:00:00").getDay();
  const isFuture = (date, hour) => new Date(`${date}T${pad(hour)}:00:00`) > new Date();
  const newId = () => Math.random().toString(36).slice(2, 10);
  const newRef = () => "FL-" + newId().toUpperCase();
  const copy = (x) => JSON.parse(JSON.stringify(x));
  const fail = (message) => { throw new Error(message); };

  function shortName(name) {
    const parts = name.trim().split(/\s+/);
    return parts.length < 2 ? parts[0] : `${parts[0]} ${parts[parts.length - 1][0]}.`;
  }

  // Has either of these two blocked the other?
  const isBlocked = (db, a, b) => (db.blocks || []).some((x) =>
    (x.blocker_id === a && x.blocked_id === b) || (x.blocker_id === b && x.blocked_id === a));
  // Venues made in this browser wait for approval; the sample ones are approved.
  const approved = (db, venueId) => (db.venues.find((v) => v.id === venueId) || {}).approved !== false;

  function freshDatabase() {
    const db = copy(window.FANLOOP_SEED);
    db.events.forEach((e) => { e.event_date = inDays(e.days_ahead); delete e.days_ahead; });
    db.bookings.forEach((b) => {
      b.booking_date = inDays(b.days_ahead);
      b.status = "confirmed";
      delete b.days_ahead;
    });
    db.signups.forEach((s) => { s.status = "confirmed"; });
    db.payments = [
      ...db.bookings.map((b) => ({
        booking_id: b.id, player_id: b.player_id, amount_pence: b.amount_pence,
        status: "demo_paid", reference: "FL-SEED-" + b.id.toUpperCase(),
      })),
      ...db.signups.map((s) => ({
        signup_id: s.id, player_id: s.player_id, amount_pence: s.amount_pence,
        status: "demo_paid", reference: "FL-SEED-" + s.id.toUpperCase(),
      })),
    ];
    return db;
  }

  window.FL.createDemoApi = function () {
    const SESSION = "fanloop-demo-session";

    // Re-read on every call so the player and manager tabs stay in step.
    function load() {
      try {
        const saved = JSON.parse(localStorage.getItem(STORE));
        if (saved) return saved;
      } catch (e) { /* unreadable: start again */ }
      const db = freshDatabase();
      save(db);
      return db;
    }
    function save(db) {
      try { localStorage.setItem(STORE, JSON.stringify(db)); } catch (e) { memory = db; }
    }
    let memory = null;
    const read = () => memory || load();

    let sessionId = null;
    try { sessionId = localStorage.getItem(SESSION); } catch (e) { /* private window */ }
    function setSession(id) {
      sessionId = id;
      try { id ? localStorage.setItem(SESSION, id) : localStorage.removeItem(SESSION); } catch (e) { /* ignore */ }
    }

    const accounts = (db) => [...db.players, ...db.managers];
    const player = (db, id) => db.players.find((p) => p.id === id);
    const hasProfile = (p) => p && p.age && Object.keys(p.sports || {}).length > 0;
    const myPlayer = (db) => {
      const p = player(db, sessionId);
      if (!hasProfile(p)) fail("Complete your player profile first");
      if (!p.woman) fail("Fan Loop is for women. Please confirm in the app first.");
      return p;
    };
    const myVenue = (db) => db.venues.find((v) => v.owner_id === sessionId) || fail("No venue for this account");
    const ownCourt = (db, id) => {
      const court = db.courts.find((c) => c.id === id);
      if (!court || court.venue_id !== myVenue(db).id) fail("That court is not at your venue");
      return court;
    };

    return {
      mode: "demo",

      demoEmails() { return accounts(read()).map((a) => ({ email: a.email, name: a.name })); },

      async me() {
        const db = read();
        const a = accounts(db).find((x) => x.id === sessionId);
        if (!a) return null;
        const role = db.managers.some((m) => m.id === a.id) ? "manager" : "player";
        return {
          id: a.id, role, name: a.name, email: a.email, venue_id: a.venue_id || null,
          venue_approved: a.venue_id ? approved(db, a.venue_id) : null,
          wants_venue: role === "player" && !!a.wants_venue,
          profile: role === "player" && hasProfile(a)
            ? copy({ age: a.age, area: a.area, confidence: a.confidence, social: a.social,
                     days: a.days, times: a.times, sports: a.sports, woman: !!a.woman })
            : null,
        };
      },

      async signIn(email) {
        const a = accounts(read()).find((x) => x.email.toLowerCase() === email.trim().toLowerCase());
        if (!a) fail("No account has that email. Choose Create account instead.");
        setSession(a.id);
      },

      async signUp(email, _password, name, wantsVenue) {
        const db = read();
        const clean = email.trim().toLowerCase();
        if (accounts(db).some((a) => a.email.toLowerCase() === clean)) fail("That email already has an account");
        const p = { id: newId(), email: clean, name: name.trim(), sports: {}, wants_venue: !!wantsVenue };
        db.players.push(p);
        save(db);
        setSession(p.id);
        return {};
      },

      async signOut() { setSession(null); },

      async registerVenue(venue) {
        const db = read();
        const a = player(db, sessionId);
        if (!a) fail("This account already has a venue or cannot create one");
        if (hasProfile(a)) fail("This is a player account. Use a different email for your venue.");
        if (venue.name.trim().length < 2) fail("Enter the venue name");
        if (venue.address.trim().length < 5) fail("Enter the venue address");
        const id = newId();
        db.venues.push({ id, name: venue.name.trim(), type: venue.type, area: venue.area,
                         address: venue.address.trim(), owner_id: a.id, approved: false });
        db.players = db.players.filter((p) => p.id !== a.id);
        db.managers.push({ id: a.id, email: a.email, name: a.name, venue_id: id });
        save(db);
      },

      resetDemo() {
        memory = null;
        try { localStorage.removeItem(STORE); } catch (e) { /* ignore */ }
        setSession(null);
      },

      async sports() { return copy(read().sports).sort((a, b) => a.name.localeCompare(b.name)); },

      async saveProfile(profile) {
        const db = read();
        const p = player(db, sessionId);
        if (!profile.name || profile.name.trim().length < 2) fail("Please enter your name");
        if (!(profile.age >= 18)) fail("You must be 18 or over to use Fan Loop");
        if (!profile.woman && !p.woman) fail("Fan Loop is for women. Please confirm to continue.");
        if (!Object.keys(profile.sports).length) fail("Choose at least one sport");
        Object.assign(p, copy(profile), { name: profile.name.trim(), woman: true });
        save(db);
      },

      async confirmWoman() {
        const db = read();
        const me = player(db, sessionId);
        if (!hasProfile(me)) fail("Complete your player profile first");
        me.woman = true;
        save(db);
      },

      async womensGroups() {
        const db = read();
        const me = player(db, sessionId);
        if (!me || !me.woman) return [];
        const fit = (p, sport) => ({ confidence: p.confidence, social: p.social, experience: p.sports[sport] || 1 });
        const open = db.events.filter((e) => e.women_only && e.status === "scheduled" &&
          e.event_date >= inDays(0) && approved(db, e.venue_id));
        return open.flatMap((e) => {
          const going = db.signups.filter((s) => s.event_id === e.id && s.status === "confirmed");
          const joined = going.some((s) => s.player_id === me.id);
          const members = going.map((s) => player(db, s.player_id)).filter((p) => p.woman);
          const score = (p) => window.FL.groupScore(fit(me, e.sport_id), fit(p, e.sport_id));
          const scores = members.filter((p) => p.id !== me.id).map(score);
          const groupFit = scores.length ? Math.round(scores.reduce((x, y) => x + y, 0) / scores.length) : null;
          return members.map((p) => {
            const isMe = p.id === me.id;
            const blocked = isBlocked(db, me.id, p.id);
            // Nothing that identifies anyone until you have joined the group.
            const visible = isMe || (joined && !blocked);
            const request = visible && db.requests.find((r) => r.sport_id === e.sport_id &&
              ((r.from_id === me.id && r.to_id === p.id) || (r.from_id === p.id && r.to_id === me.id)));
            return {
              event_id: e.id, player_id: visible ? p.id : null, is_me: isMe,
              name: visible ? shortName(p.name) : null, experience: p.sports[e.sport_id] || 1,
              confidence: visible ? p.confidence : null, social: visible ? p.social : null,
              score: isMe ? null : visible ? score(p) : joined ? null : groupFit,
              request_status: request ? request.status : null,
              unavailable: blocked && !joined,
              i_blocked: (db.blocks || []).some((x) => x.blocker_id === me.id && x.blocked_id === p.id),
            };
          });
        });
      },

      async block(id) {
        const db = read();
        const me = myPlayer(db);
        if (id === me.id || !player(db, id)) fail("That player cannot be blocked");
        db.blocks = db.blocks || [];
        if (!db.blocks.some((b) => b.blocker_id === me.id && b.blocked_id === id)) {
          db.blocks.push({ blocker_id: me.id, blocked_id: id });
        }
        db.requests = db.requests.filter((r) =>
          !((r.from_id === me.id && r.to_id === id) || (r.from_id === id && r.to_id === me.id)));
        save(db);
      },

      async unblock(id) {
        const db = read();
        db.blocks = (db.blocks || []).filter((b) => !(b.blocker_id === sessionId && b.blocked_id === id));
        save(db);
      },

      async blocks() {
        const db = read();
        return (db.blocks || []).filter((b) => b.blocker_id === sessionId)
          .map((b) => ({ player_id: b.blocked_id, name: shortName(player(db, b.blocked_id).name) }))
          .reverse();
      },

      async report(id, reason, details, block) {
        const db = read();
        const me = myPlayer(db);
        if (id === me.id || !player(db, id)) fail("That player cannot be reported");
        db.reports = db.reports || [];
        db.reports.push({ reporter_id: me.id, reported_id: id, reason, details: details.slice(0, 500) });
        save(db);
        if (block) await this.block(id);
      },

      async matches(sport) {
        const db = read();
        const me = myPlayer(db);
        const shared = (p) => p.days.filter((d) => me.days.includes(d)).length +
                              p.times.filter((t) => me.times.includes(t)).length;
        return db.players
          .filter((p) => p.id !== me.id && hasProfile(p) && p.woman && me.sports[sport] && p.sports[sport] &&
            !isBlocked(db, me.id, p.id))
          .map((p) => {
            const request = db.requests.find((r) => r.sport_id === sport &&
              ((r.from_id === me.id && r.to_id === p.id) || (r.from_id === p.id && r.to_id === me.id)));
            return {
              player_id: p.id, name: shortName(p.name), age: p.age, area: p.area, skill: p.sports[sport],
              confidence: p.confidence, social: p.social, days: p.days, times: p.times,
              score: window.FL.matchScore(me, p, sport), request_status: request ? request.status : null,
              shared: shared(p),
            };
          })
          .sort((a, b) => b.score - a.score || b.shared - a.shared || a.name.localeCompare(b.name))
          .slice(0, 30);
      },

      async sendRequest(toId, sport) {
        const db = read();
        const me = myPlayer(db);
        const them = player(db, toId);
        if (!them || them.id === me.id || !them.woman || !me.sports[sport] || !them.sports[sport]) {
          fail("You can only invite players who share this sport");
        }
        if (db.requests.some((r) => r.sport_id === sport &&
            [r.from_id, r.to_id].includes(me.id) && [r.from_id, r.to_id].includes(toId))) {
          fail("There is already a request between you for this sport");
        }
        if (isBlocked(db, me.id, toId)) fail("You cannot invite this player");
        db.requests.push({ id: newId(), from_id: me.id, to_id: toId, sport_id: sport, status: "pending" });
        save(db);
      },

      async respondRequest(id, accept) {
        const db = read();
        const r = db.requests.find((x) => x.id === id && x.to_id === sessionId && x.status === "pending");
        if (!r) fail("That request is no longer waiting for you");
        r.status = accept ? "accepted" : "declined";
        save(db);
      },

      async requests() {
        const db = read();
        return db.requests
          .filter((r) => r.from_id === sessionId || r.to_id === sessionId)
          .map((r) => {
            const incoming = r.to_id === sessionId;
            const other = player(db, incoming ? r.from_id : r.to_id);
            const open = r.status === "accepted";
            return {
              id: r.id, incoming, sport_id: r.sport_id, status: r.status,
              name: open ? other.name : shortName(other.name), email: open ? other.email : null,
              other_id: other.id,
            };
          })
          .reverse();
      },

      async venues() {
        const db = read();
        return copy(db.venues)
          .filter((v) => approved(db, v.id) || v.owner_id === sessionId)
          .map((v) => Object.assign(v, {
            courts: copy(db.courts.filter((c) => c.venue_id === v.id)).map((c) => Object.assign(c, {
              availability: copy(db.availability.filter((a) => a.court_id === c.id)),
            })),
            staff: copy(db.staff.filter((s) => s.venue_id === v.id)),
          }))
          .sort((a, b) => a.name.localeCompare(b.name));
      },

      async events() {
        const db = read();
        return db.events
          .filter((e) => e.status === "scheduled" && e.event_date >= inDays(0) && (approved(db, e.venue_id) ||
            db.venues.some((v) => v.id === e.venue_id && v.owner_id === sessionId)))
          .map((e) => {
            const going = db.signups.filter((s) => s.event_id === e.id && s.status === "confirmed");
            return Object.assign(copy(e), { joined: going.length, mine: going.some((s) => s.player_id === sessionId) });
          })
          .sort((a, b) => a.event_date.localeCompare(b.event_date) || a.start_hour - b.start_hour);
      },

      async bookedHours(courtId, date) {
        return read().bookings
          .filter((b) => b.court_id === courtId && b.booking_date === date && b.status === "confirmed")
          .map((b) => b.start_hour);
      },

      async bookCourt(courtId, date, hour) {
        const db = read();
        const me = myPlayer(db);
        const court = db.courts.find((c) => c.id === courtId && c.active) || fail("That court is not available");
        if (!approved(db, court.venue_id)) fail("That venue is not open for bookings yet");
        if (!isFuture(date, hour) || date > inDays(60)) fail("Choose a time in the next 60 days");
        if (!db.availability.some((a) => a.court_id === courtId && a.weekday === weekdayOf(date) &&
            hour >= a.start_hour && hour < a.end_hour)) fail("The court is closed at that time");
        if (db.bookings.some((b) => b.court_id === courtId && b.booking_date === date &&
            b.start_hour === hour && b.status === "confirmed")) fail("Someone has just booked that time");
        const booking = {
          id: newId(), player_id: me.id, court_id: courtId, booking_date: date, start_hour: hour,
          amount_pence: court.price_pence, status: "confirmed",
        };
        const reference = newRef();
        db.bookings.push(booking);
        db.payments.push({ booking_id: booking.id, player_id: me.id, amount_pence: court.price_pence,
                           status: "demo_paid", reference });
        save(db);
        return reference;
      },

      async cancelBooking(id) {
        const db = read();
        const b = db.bookings.find((x) => x.id === id && x.player_id === sessionId && x.status === "confirmed");
        if (!b || !isFuture(b.booking_date, b.start_hour)) fail("That booking cannot be cancelled");
        b.status = "cancelled";
        db.payments.filter((p) => p.booking_id === id).forEach((p) => { p.status = "demo_refunded"; });
        save(db);
      },

      async joinEvent(eventId) {
        const db = read();
        const me = myPlayer(db);
        const e = db.events.find((x) => x.id === eventId);
        if (!e || e.status !== "scheduled" || !isFuture(e.event_date, e.start_hour)) fail("That event is not open");
        const going = db.signups.filter((s) => s.event_id === eventId && s.status === "confirmed");
        if (!approved(db, e.venue_id)) fail("That venue is not open for bookings yet");
        if (e.women_only && going.some((s) => isBlocked(db, me.id, s.player_id))) fail("This session is not available to you");
        if (going.some((s) => s.player_id === me.id)) fail("You have already joined this event");
        if (going.length >= e.capacity) fail("That event is full");
        const signup = { id: newId(), event_id: eventId, player_id: me.id,
                         amount_pence: e.price_pence, status: "confirmed" };
        const reference = newRef();
        db.signups.push(signup);
        // a sport that is new to you joins your profile at level 1
        if (!me.sports[e.sport_id]) me.sports[e.sport_id] = 1;
        db.payments.push({ signup_id: signup.id, player_id: me.id, amount_pence: e.price_pence,
                           status: "demo_paid", reference });
        save(db);
        return reference;
      },

      async cancelSignup(id) {
        const db = read();
        const s = db.signups.find((x) => x.id === id && x.player_id === sessionId && x.status === "confirmed");
        const e = s && db.events.find((x) => x.id === s.event_id);
        if (!e || !isFuture(e.event_date, e.start_hour)) fail("That place cannot be cancelled");
        s.status = "cancelled";
        db.payments.filter((p) => p.signup_id === id).forEach((p) => { p.status = "demo_refunded"; });
        save(db);
      },

      async myActivity() {
        const db = read();
        const venueName = (id) => db.venues.find((v) => v.id === id).name;
        const courts = db.bookings.filter((b) => b.player_id === sessionId).map((b) => {
          const c = db.courts.find((x) => x.id === b.court_id);
          const pay = db.payments.find((p) => p.booking_id === b.id);
          return { kind: "court", id: b.id, title: c.name, venue: venueName(c.venue_id),
                   on_date: b.booking_date, start_hour: b.start_hour, amount_pence: b.amount_pence,
                   status: b.status, reference: pay && pay.reference };
        });
        const events = db.signups.filter((s) => s.player_id === sessionId).map((s) => {
          const e = db.events.find((x) => x.id === s.event_id);
          const pay = db.payments.find((p) => p.signup_id === s.id);
          return { kind: "event", id: s.id, title: e.title, venue: venueName(e.venue_id),
                   on_date: e.event_date, start_hour: e.start_hour, amount_pence: pay.amount_pence,
                   status: s.status, reference: pay.reference };
        });
        return [...courts, ...events].sort((a, b) => a.on_date.localeCompare(b.on_date) || a.start_hour - b.start_hour);
      },

      // ------------------------------------------------------------ manager

      async managerActivity() {
        const db = read();
        const venue = myVenue(db);
        const nameOf = (id) => player(db, id).name;
        const courts = db.bookings.flatMap((b) => {
          const c = db.courts.find((x) => x.id === b.court_id);
          if (c.venue_id !== venue.id) return [];
          const pay = db.payments.find((p) => p.booking_id === b.id);
          return [{ kind: "court", id: b.id, title: c.name, player: nameOf(b.player_id), on_date: b.booking_date,
                    start_hour: b.start_hour, amount_pence: b.amount_pence, status: b.status,
                    reference: pay && pay.reference, event_id: null }];
        });
        const events = db.signups.flatMap((s) => {
          const e = db.events.find((x) => x.id === s.event_id);
          if (e.venue_id !== venue.id) return [];
          const pay = db.payments.find((p) => p.signup_id === s.id);
          return [{ kind: "event", id: s.id, title: e.title, player: nameOf(s.player_id), on_date: e.event_date,
                    start_hour: e.start_hour, amount_pence: pay.amount_pence, status: s.status,
                    reference: pay.reference, event_id: e.id }];
        });
        return [...courts, ...events].sort((a, b) => a.on_date.localeCompare(b.on_date) || a.start_hour - b.start_hour);
      },

      async addSport(name) {
        const db = read();
        myVenue(db);
        const clean = name.trim();
        if (clean.length < 2) fail("Enter the sport's name");
        const existing = db.sports.find((s) => s.name.toLowerCase() === clean.toLowerCase());
        if (existing) return existing.id;
        const id = newId();
        db.sports.push({ id, name: clean, category: "Other" });
        save(db);
        return id;
      },

      async addCourt(venueId, court, hours) {
        const db = read();
        if (myVenue(db).id !== venueId) fail("That is not your venue");
        const id = newId();
        db.courts.push({ id, venue_id: venueId, sport_id: court.sport_id, name: court.name,
                         price_pence: court.price_pence, active: true });
        hours.forEach((h) => db.availability.push(Object.assign({ id: newId(), court_id: id }, h)));
        save(db);
      },

      async updateCourt(id, changes) {
        const db = read();
        Object.assign(ownCourt(db, id), changes);
        save(db);
      },

      async addHours(courtId, rows) {
        const db = read();
        ownCourt(db, courtId);
        rows.forEach((h) => db.availability.push(Object.assign({ id: newId(), court_id: courtId }, h)));
        save(db);
      },

      async removeHours(id) {
        const db = read();
        const row = db.availability.find((a) => a.id === id) || fail("Already removed");
        ownCourt(db, row.court_id);
        db.availability = db.availability.filter((a) => a.id !== id);
        save(db);
      },

      async addStaff(venueId, person) {
        const db = read();
        if (myVenue(db).id !== venueId) fail("That is not your venue");
        db.staff.push(Object.assign({ id: newId(), venue_id: venueId }, person));
        save(db);
      },

      async removeStaff(id) {
        const db = read();
        const venue = myVenue(db);
        db.staff = db.staff.filter((s) => !(s.id === id && s.venue_id === venue.id));
        db.events.forEach((e) => { if (e.staff_id === id) e.staff_id = null; });
        save(db);
      },

      async createEvent(venueId, event) {
        const db = read();
        if (myVenue(db).id !== venueId) fail("That is not your venue");
        if (!event.staff_id) fail("A session must have a named host");
        db.events.push(Object.assign({ id: newId(), venue_id: venueId, status: "scheduled", women_only: true }, event));
        save(db);
      },

      async cancelEvent(id) {
        const db = read();
        const venue = myVenue(db);
        const e = db.events.find((x) => x.id === id && x.venue_id === venue.id) || fail("Not your event");
        e.status = "cancelled";
        db.signups.filter((s) => s.event_id === id && s.status === "confirmed").forEach((s) => {
          s.status = "cancelled";
          db.payments.filter((p) => p.signup_id === s.id).forEach((p) => { p.status = "demo_refunded"; });
        });
        save(db);
      },
    };
  };
})();
