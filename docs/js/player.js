// The player screens.
window.FL.startPlayer = async function (root, api, me, logOut) {
  const FL = window.FL;
  const { esc } = FL;
  const state = { tab: "matches", sport: null, courtSport: null, eventFilter: "mine" };
  let sports;

  const sportName = (id) => (sports.find((s) => s.id === id) || { name: id }).name;
  const initials = (name) => name.split(/\s+/).map((w) => w[0]).slice(0, 2).join("").toUpperCase();

  const TABS = [
    ["matches", "Matches", '<circle cx="9" cy="12" r="5"/><circle cx="15" cy="12" r="5"/>'],
    ["courts", "Courts", '<rect x="3" y="5" width="18" height="14" rx="1"/><path d="M12 5v14M3 12h18"/>'],
    ["events", "Events", '<rect x="4" y="5" width="16" height="15" rx="2"/><path d="M4 10h16M8 3v4M16 3v4"/>'],
    ["loop", "My Loop", '<path d="M20 12a8 8 0 1 1-3-6.2M17 2v4h-4"/>'],
    ["profile", "Profile", '<circle cx="12" cy="8" r="4"/><path d="M4 21c1-5 15-5 16 0"/>'],
  ];

  await start();

  async function start() {
    sports = await api.sports();
    if (!me.profile) return renderSetup();
    renderShell();
    await show(state.tab);
  }

  function renderSetup() {
    root.innerHTML = `
      ${FL.topbar(me.name, `<button class="link" data-logout>Log out</button>`)}
      <main class="screen">
        ${FL.pageHead("Set up your profile", "This is how we find people at your level.")}
        <div class="page narrow"><section class="results">
          <p class="muted app-only">This is how we find people at your level.</p>
          <div id="form"></div>
        </section></div>
      </main>
      ${FL.footer}`;
    FL.wireLogout(root, logOut);
    profileForm(root.querySelector("#form"), "Find my matches", async () => {
      me = await api.me();
      await start();
    });
  }

  function renderShell() {
    const nav = `<nav class="tabbar" aria-label="Main">${TABS.map(([id, label, icon]) =>
      `<button data-tab="${id}"><svg viewBox="0 0 24 24" aria-hidden="true">${icon}</svg>${label}</button>`).join("")}</nav>`;
    root.innerHTML = `
      ${FL.topbar(me.name, `<span class="muted small">Hi, ${esc(me.name.split(" ")[0])}</span>`, nav)}
      <main class="screen" id="screen"></main>
      ${FL.footer}`;
    FL.wireLogout(root, logOut);
    root.querySelector(".tabbar").onclick = (e) => {
      const button = e.target.closest("[data-tab]");
      if (button) show(button.dataset.tab);
    };
  }

  async function show(tab) {
    state.tab = tab;
    root.querySelectorAll(".tabbar button").forEach((b) => {
      b.classList.toggle("active", b.dataset.tab === tab);
      b.setAttribute("aria-current", b.dataset.tab === tab ? "page" : "false");
    });
    const screen = root.querySelector("#screen");
    window.scrollTo(0, 0);
    const views = { matches: viewMatches, courts: viewCourts, events: viewEvents, loop: viewLoop, profile: viewProfile };
    await FL.try(() => views[tab](screen));
  }

  // ---------------------------------------------------------------- matches

  async function viewMatches(screen) {
    const mine = Object.keys(me.profile.sports);
    if (!mine.includes(state.sport)) state.sport = mine[0];
    const list = await api.matches(state.sport);
    if (state.tab !== "matches") return;
    const level = FL.SKILLS[me.profile.sports[state.sport]];

    screen.innerHTML = `
      ${FL.pageHead("Your matches", "Players ranked by how well they fit the way you play.")}
      <div class="page">
      <aside class="side">
        <div class="card me-card web-only">
          <div class="avatar">${esc(FL.initials(me.name))}</div>
          <h3>${esc(me.name)}</h3>
          <p class="muted small">${esc(me.profile.area)} · confidence ${me.profile.confidence}/5 · ${FL.SOCIAL[me.profile.social]}</p>
          <button class="btn wide" data-go="profile">Edit profile</button>
        </div>
        <p class="eyebrow web-only">Sport</p>
        <div class="chips scroll">${mine.map((id) =>
          `<button class="chip ${id === state.sport ? "on" : ""}" data-sport="${esc(id)}">${esc(sportName(id))}</button>`).join("")}
        </div>
      </aside>
      <section class="results">
      <div id="notify"></div>
      <p class="muted small app-only">You: ${level} · confidence ${me.profile.confidence}/5 · ${FL.SOCIAL[me.profile.social]}</p>
      <h2 class="web-only">${list.length} players for ${esc(sportName(state.sport))} <span class="muted small">· your level: ${level}</span></h2>
      <div class="cards">
      ${list.length ? list.map((m) => {
        const days = m.days.filter((d) => me.profile.days.includes(d));
        const action = {
          pending: `<span class="tag">Request pending</span>`,
          accepted: `<span class="tag good">Connected</span>`,
          declined: `<span class="tag">Not this time</span>`,
        }[m.request_status] || `<button class="btn primary" data-invite="${esc(m.player_id)}">Invite to play</button>`;
        return `<article class="card match">
          <div class="avatar">${esc(initials(m.name))}</div>
          <div class="grow">
            <h3>${esc(m.name)}</h3>
            <p class="muted small">${m.age} · ${esc(m.area)}</p>
          </div>
          <div class="score" style="--score:${m.score}" aria-label="${m.score}% match"><b>${m.score}%</b></div>
          <div class="row wrap full">
            <span class="tag">${FL.SKILLS[m.skill]}</span>
            <span class="tag">Confidence ${m.confidence}/5</span>
            <span class="tag">${FL.SOCIAL[m.social]}</span>
          </div>
          <div class="row between full">
            <span class="muted small">${days.length ? "Both free: " + days.join(", ") : "No shared days yet"}</span>
            ${action}
          </div>
        </article>`;
      }).join("") : `<p class="empty">No one else plays this yet. Try another sport.</p>`}
      </div></section></div>`;

    FL.push.card(screen.querySelector("#notify"), api, { onlyIfOff: true });

    screen.onclick = async (e) => {
      if (e.target.closest("[data-go]")) return show("profile");
      const sport = e.target.closest("[data-sport]");
      if (sport) { state.sport = sport.dataset.sport; return show("matches"); }
      const invite = e.target.closest("[data-invite]");
      if (invite) {
        invite.disabled = true;
        await FL.try(async () => {
          await api.sendRequest(invite.dataset.invite, state.sport);
          FL.toast("Invite sent");
          await show("matches");
        });
        invite.disabled = false;
      }
      return undefined;
    };
  }

  // ---------------------------------------------------------------- courts

  async function viewCourts(screen) {
    const venues = await api.venues();
    if (state.tab !== "courts") return;
    if (!state.courtSport) state.courtSport = Object.keys(me.profile.sports)[0];

    const found = venues
      .map((v) => ({ venue: v, courts: v.courts.filter((c) => c.active && c.sport_id === state.courtSport)
        .sort((a, b) => a.name.localeCompare(b.name)) }))
      .filter((x) => x.courts.length)
      .sort((a, b) => (b.venue.area === me.profile.area) - (a.venue.area === me.profile.area));

    screen.innerHTML = `
      ${FL.pageHead("Book a court", "Choose a sport, then a venue and a time.")}
      <div class="page">
      <aside class="side"><label>Sport<select id="court-sport">${FL.options(sports.map((s) => [s.id, s.name]), state.courtSport)}</select></label></aside>
      <section class="results"><div class="cards">
      ${found.length ? found.map(({ venue, courts }) => `
        <article class="card pic">
          ${FL.photo(state.courtSport)}
          <h3>${esc(venue.name)}</h3>
          <p class="muted small">${esc(venue.address)}</p>
          ${venue.staff.some((s) => s.sport_id === state.courtSport) ? `<p class="small">${venue.staff
            .filter((s) => s.sport_id === state.courtSport)
            .map((s) => `${esc(s.name)} (${esc(s.role)})`).join(", ")}</p>` : ""}
          <ul class="list">${courts.map((c) => `<li class="row between">
            <span>${esc(c.name)}<br><span class="muted small">${FL.money(c.price_pence)} an hour</span></span>
            <button class="btn" data-court="${esc(c.id)}">Book</button></li>`).join("")}
          </ul>
        </article>`).join("") : `<p class="empty">No courts for this sport yet.</p>`}
      </div></section></div>`;

    screen.querySelector("#court-sport").onchange = (e) => { state.courtSport = e.target.value; show("courts"); };
    screen.onclick = (e) => {
      const button = e.target.closest("[data-court]");
      if (!button) return;
      for (const { venue, courts } of found) {
        const court = courts.find((c) => c.id === button.dataset.court);
        if (court) pickTime(venue, court);
      }
    };
  }

  function pickTime(venue, court) {
    const dates = Array.from({ length: 14 }, (_, i) => FL.inDays(i));
    const body = FL.sheet(court.name, `
      ${FL.photo(court.sport_id, "banner")}
      <p class="muted small">${esc(venue.name)} · ${FL.money(court.price_pence)} an hour</p>
      <div class="chips scroll">${dates.map((d) => `<button class="chip" data-date="${d}">${FL.date(d)}</button>`).join("")}</div>
      <div id="slots"></div>`);
    let chosen = dates[0];

    async function drawSlots() {
      body.querySelectorAll("[data-date]").forEach((b) => b.classList.toggle("on", b.dataset.date === chosen));
      const date = chosen;
      const taken = await FL.try(() => api.bookedHours(court.id, date));
      if (!taken || date !== chosen) return;
      const weekday = new Date(date + "T12:00:00").getDay();
      const hours = new Set();
      court.availability.filter((a) => a.weekday === weekday)
        .forEach((a) => { for (let h = a.start_hour; h < a.end_hour; h++) hours.add(h); });
      const open = [...hours].sort((a, b) => a - b).filter((h) => FL.isUpcoming(date, h));
      body.querySelector("#slots").innerHTML = open.length
        ? `<div class="slots">${open.map((h) =>
            `<button class="slot" data-hour="${h}" ${taken.includes(h) ? "disabled" : ""}>${FL.hour(h)}</button>`).join("")}</div>
           <p class="muted small">Greyed-out times are already booked.</p>`
        : `<p class="empty">No times left on this day.</p>`;
    }

    body.onclick = (e) => {
      const date = e.target.closest("[data-date]");
      if (date) { chosen = date.dataset.date; drawSlots(); }
      const slot = e.target.closest("[data-hour]");
      if (slot) {
        const hour = Number(slot.dataset.hour);
        checkout({
          title: court.name,
          lines: [venue.name, `${FL.date(chosen)}, ${FL.hour(hour)} to ${FL.hour(hour + 1)}`],
          pence: court.price_pence,
          pay: () => api.bookCourt(court.id, chosen, hour),
        });
      }
    };
    drawSlots();
  }

  // A pretend payment: no card details are asked for and no money moves.
  function checkout({ title, lines, pence, pay }) {
    const body = FL.sheet("Checkout", `
      <div class="card inner">
        <h3>${esc(title)}</h3>
        ${lines.map((l) => `<p class="muted small">${esc(l)}</p>`).join("")}
        <p class="total"><span>Total</span><b>${FL.money(pence)}</b></p>
      </div>
      <p class="note">Demo checkout: no card is needed and no money moves.</p>
      <button class="btn primary wide" id="pay">${pence ? `Pay ${FL.money(pence)} (demo)` : "Confirm place"}</button>`);
    const button = body.querySelector("#pay");
    button.onclick = async () => {
      button.disabled = true;
      const reference = await FL.try(pay);
      if (!reference) { button.disabled = false; return; }
      body.innerHTML = `<div class="success"><div class="tick">✓</div><h3>You're booked in</h3>
        <p class="muted">Reference ${esc(reference)}</p>
        <button class="btn primary wide" id="done">See My Loop</button></div>`;
      body.querySelector("#done").onclick = () => { FL.closeSheet(); show("loop"); };
      if (state.tab === "events") show("events");
    };
  }

  // ---------------------------------------------------------------- events

  async function viewEvents(screen) {
    const [events, venues] = await Promise.all([api.events(), api.venues()]);
    if (state.tab !== "events") return;
    const mine = me.profile.sports;
    const list = events.filter((e) => state.eventFilter === "all" || mine[e.sport_id]);

    screen.innerHTML = `
      ${FL.pageHead("Events", "Coached sessions, socials and mini leagues near you.")}
      <div class="page">
      <aside class="side">
        <p class="eyebrow web-only">Show</p>
        <div class="chips">
          <button class="chip ${state.eventFilter === "mine" ? "on" : ""}" data-filter="mine">My sports</button>
          <button class="chip ${state.eventFilter === "all" ? "on" : ""}" data-filter="all">All sports</button>
        </div>
      </aside>
      <section class="results"><div class="cards">
      ${list.length ? list.map((e) => {
        const venue = venues.find((v) => v.id === e.venue_id);
        const lead = venue.staff.find((s) => s.id === e.staff_id);
        const left = e.capacity - e.joined;
        const fits = mine[e.sport_id] >= e.min_skill && mine[e.sport_id] <= e.max_skill;
        return `<article class="card pic">
          ${FL.photo(e.sport_id)}
          <p class="eyebrow">${FL.date(e.event_date)} · ${FL.hour(e.start_hour)}</p>
          <h3>${esc(e.title)}</h3>
          <p class="muted small">${esc(venue.name)}, ${esc(venue.area)}${lead ? ` · with ${esc(lead.name)}` : ""}</p>
          <div class="row wrap">
            <span class="tag">${FL.SKILLS[e.min_skill]} to ${FL.SKILLS[e.max_skill]}</span>
            <span class="tag">${FL.SOCIAL[e.social]}</span>
            ${fits ? `<span class="tag good">Your level</span>` : ""}
          </div>
          <div class="row between">
            <span class="muted small">${left > 0 ? `${left} of ${e.capacity} places left` : "Full"}</span>
            ${e.mine ? `<span class="tag good">You're going</span>`
              : `<button class="btn primary" data-join="${esc(e.id)}" ${left > 0 ? "" : "disabled"}>Join · ${FL.money(e.price_pence)}</button>`}
          </div>
        </article>`;
      }).join("") : `<p class="empty">Nothing coming up for your sports. Try All sports.</p>`}
      </div></section></div>`;

    screen.onclick = (e) => {
      const filter = e.target.closest("[data-filter]");
      if (filter) { state.eventFilter = filter.dataset.filter; show("events"); }
      const join = e.target.closest("[data-join]");
      if (join) {
        const event = list.find((x) => x.id === join.dataset.join);
        const venue = venues.find((v) => v.id === event.venue_id);
        checkout({
          title: event.title,
          lines: [venue.name, `${FL.date(event.event_date)}, ${FL.hour(event.start_hour)}`],
          pence: event.price_pence,
          pay: () => api.joinEvent(event.id),
        });
      }
    };
  }

  // ---------------------------------------------------------------- my loop

  async function viewLoop(screen) {
    const [requests, activity] = await Promise.all([api.requests(), api.myActivity()]);
    if (state.tab !== "loop") return;
    const incoming = requests.filter((r) => r.incoming && r.status === "pending");
    const connected = requests.filter((r) => r.status === "accepted");
    const sent = requests.filter((r) => !r.incoming && r.status === "pending");
    const coming = activity.filter((a) => a.status === "confirmed" && FL.isUpcoming(a.on_date, a.start_hour));
    const refunded = activity.filter((a) => a.status === "cancelled");

    screen.innerHTML = `
      ${FL.pageHead("My Loop", "Your invites, connections and bookings.")}
      <div class="page split"><section>
      <h2>Invites for you</h2>
      ${incoming.length ? incoming.map((r) => `<article class="card">
        <p><b>${esc(r.name)}</b> wants to play ${esc(sportName(r.sport_id))}</p>
        <p class="muted small">Accepting shares your full name and email with each other.</p>
        <div class="row">
          <button class="btn primary" data-accept="${esc(r.id)}">Accept</button>
          <button class="btn" data-decline="${esc(r.id)}">Decline</button>
        </div></article>`).join("") : `<p class="empty">No new invites.</p>`}

      <h2>Connections</h2>
      ${connected.length ? connected.map((r) => `<article class="card row between">
        <span><b>${esc(r.name)}</b><br><span class="muted small">${esc(sportName(r.sport_id))}</span></span>
        <a class="btn" href="mailto:${esc(r.email)}">Email</a></article>`).join("")
        : `<p class="empty">Accepted invites appear here.</p>`}
      ${sent.length ? `<p class="muted small">Waiting on: ${sent.map((r) => esc(r.name)).join(", ")}</p>` : ""}

      </section><section>
      <h2>Coming up</h2>
      ${coming.length ? coming.map((a) => `<article class="card">
        <p class="eyebrow">${FL.date(a.on_date)} · ${FL.hour(a.start_hour)}</p>
        <h3>${esc(a.title)}</h3>
        <p class="muted small">${esc(a.venue)} · ${FL.money(a.amount_pence)} paid (demo) · ${esc(a.reference)}</p>
        <button class="btn" data-cancel="${esc(a.id)}" data-kind="${a.kind}">Cancel and refund</button>
      </article>`).join("") : `<p class="empty">No bookings yet. Try Courts or Events.</p>`}

      ${refunded.length ? `<h2>Cancelled</h2><ul class="list card">${refunded.map((a) =>
        `<li class="small">${esc(a.title)}, ${FL.date(a.on_date)} <span class="muted">· ${FL.money(a.amount_pence)} refunded (demo)</span></li>`).join("")}</ul>` : ""}
      </section></div>`;

    screen.onclick = async (e) => {
      const button = e.target.closest("button");
      if (!button) return;
      const { accept, decline, cancel, kind } = button.dataset;
      if (!accept && !decline && !cancel) return;
      if (cancel && !confirm("Cancel this booking?")) return;
      button.disabled = true;
      await FL.try(async () => {
        if (accept) await api.respondRequest(accept, true);
        if (decline) await api.respondRequest(decline, false);
        if (cancel) await (kind === "court" ? api.cancelBooking(cancel) : api.cancelSignup(cancel));
        await show("loop");
      });
      button.disabled = false;
    };
  }

  // ---------------------------------------------------------------- profile

  async function viewProfile(screen) {
    screen.onclick = null;
    screen.innerHTML = `
      ${FL.pageHead("Your profile", "Keep this accurate to get better matches.")}
      <div class="page narrow"><section class="results">
      <p class="muted small">${esc(me.email)}</p>
      <div id="notify"></div>
      <div id="form"></div>
      <button class="btn wide" id="out">Log out</button>
      ${api.mode === "demo" ? `<button class="link" id="reset">Reset demo data</button>` : ""}
      </section></div>`;
    FL.push.card(screen.querySelector("#notify"), api);
    profileForm(screen.querySelector("#form"), "Save changes", async () => {
      me = await api.me();
      FL.toast("Profile saved");
    });
    screen.querySelector("#out").onclick = logOut;
    const reset = screen.querySelector("#reset");
    if (reset) reset.onclick = () => {
      if (!confirm("Wipe your demo changes and start again?")) return;
      api.resetDemo();
      logOut();
    };
  }

  function profileForm(holder, label, onSaved) {
    const p = me.profile || { age: "", area: "", confidence: 3, social: "balanced", days: [], times: [], sports: {} };
    const areas = window.FANLOOP_SEED.areas;
    const choice = (name, value, text, checked, type) =>
      `<label class="pick"><input type="${type}" name="${name}" value="${esc(value)}" ${checked ? "checked" : ""}><span>${esc(text)}</span></label>`;
    const categories = [...new Set(sports.map((s) => s.category))];

    holder.innerHTML = `<form class="stack" novalidate>
      <label>Name<input name="name" required maxlength="80" value="${esc(me.name)}"></label>
      <div class="two">
        <label>Age (18+)<input name="age" type="number" min="18" max="99" required value="${esc(p.age)}"></label>
        <label>Area<select name="area" required><option value="">Choose</option>${FL.options(areas.map((a) => [a, a]), p.area)}</select></label>
      </div>
      <fieldset><legend>Confidence</legend><div class="chips">${[1, 2, 3, 4, 5].map((n) =>
        choice("confidence", n, n, p.confidence === n, "radio")).join("")}</div>
        <p class="muted small">1 = still nervous, 5 = happy to play with anyone</p></fieldset>
      <fieldset><legend>Social preference</legend><div class="chips">${Object.entries(FL.SOCIAL).map(([v, t]) =>
        choice("social", v, t, p.social === v, "radio")).join("")}</div></fieldset>
      <fieldset><legend>Days you can play</legend><div class="chips">${FL.DAYS.map((d) =>
        choice("days", d, d, p.days.includes(d), "checkbox")).join("")}</div></fieldset>
      <fieldset><legend>Times</legend><div class="chips">${FL.TIMES.map((t) =>
        choice("times", t, t, p.times.includes(t), "checkbox")).join("")}</div></fieldset>
      <fieldset><legend>Your sports and skill level</legend>
        <div class="sport-fields">${categories.map((cat) => `<div><p class="eyebrow">${esc(cat)}</p>
          ${sports.filter((s) => s.category === cat).map((s) => `<div class="sport-row">
            <span>${esc(s.name)}</span>
            <select data-skill="${esc(s.id)}" aria-label="${esc(s.name)} skill">
              ${FL.options([["", "Don't play"], ...Object.entries(FL.SKILLS).map(([n, t]) => [n, `${n} ${t}`])], p.sports[s.id] || "")}
            </select></div>`).join("")}</div>`).join("")}</div>
      </fieldset>
      <button class="btn primary wide" type="submit">${esc(label)}</button>
    </form>`;

    const form = holder.querySelector("form");
    form.onsubmit = async (e) => {
      e.preventDefault();
      if (!form.reportValidity()) return;
      const f = new FormData(form);
      const picked = {};
      form.querySelectorAll("[data-skill]").forEach((s) => { if (s.value) picked[s.dataset.skill] = Number(s.value); });
      await FL.try(async () => {
        await api.saveProfile({
          name: f.get("name").trim(), age: Number(f.get("age")), area: f.get("area"),
          confidence: Number(f.get("confidence")), social: f.get("social"),
          days: f.getAll("days"), times: f.getAll("times"), sports: picked,
        });
        await onSaved();
      });
    };
  }
};
