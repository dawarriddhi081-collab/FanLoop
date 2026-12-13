// The venue dashboard for owners and managers.
window.FL.startManager = async function (root, api, me, logOut) {
  const FL = window.FL;
  const { esc } = FL;
  const state = { tab: "overview", showPast: false };
  const TABS = [["overview", "Overview"], ["courts", "Courts"], ["staff", "Coaches & organisers"],
                ["events", "Events"], ["bookings", "Bookings & payments"]];
  const WEEK = [[1, "Mon"], [2, "Tue"], [3, "Wed"], [4, "Thu"], [5, "Fri"], [6, "Sat"], [0, "Sun"]];
  let data;

  const sportName = (id) => (data.sports.find((s) => s.id === id) || { name: id || "General" }).name;

  await refresh();

  async function refresh() {
    await FL.try(async () => {
      const [sports, venues, events, activity] = await Promise.all(
        [api.sports(), api.venues(), api.events(), api.managerActivity()]);
      const venue = venues.find((v) => v.id === me.venue_id);
      if (!venue) {
        root.innerHTML = `<main class="login"><p class="note">No venue is linked to this account yet.</p>
          <button class="btn" id="out">Log out</button></main>`;
        root.querySelector("#out").onclick = logOut;
        return;
      }
      venue.courts.sort((a, b) => a.name.localeCompare(b.name, "en", { numeric: true }));
      data = { sports, venue, activity, events: events.filter((e) => e.venue_id === venue.id) };
      render();
    });
  }

  function render() {
    root.innerHTML = `
      ${FL.topbar(me.name, `<span class="muted small">${esc(me.name)}</span><button class="btn" data-logout>Log out</button>`)}
      <div class="dash">
        ${FL.pageHead(data.venue.name, data.venue.address, data.venue.type)}
        <p class="muted small app-only">${esc(data.venue.address)}</p>
        ${data.venue.approved === false ? `<p class="note waiting"><b>Waiting for approval.</b> You can add courts, staff
          and events now. Players will not see them until Fan Loop approves your venue.</p>` : ""}
        <div class="page">
          <aside class="side"><nav class="dash-tabs" aria-label="Sections">${TABS.map(([id, label]) =>
            `<button class="chip ${state.tab === id ? "on" : ""}" data-tab="${id}">${label}</button>`).join("")}</nav></aside>
          <main class="results" id="panel"></main>
        </div>
      </div>
      ${FL.footer}`;
    FL.wireLogout(root, logOut);
    root.querySelector(".dash-tabs").onclick = (e) => {
      const button = e.target.closest("[data-tab]");
      if (button) { state.tab = button.dataset.tab; refresh(); }
    };
    const panel = root.querySelector("#panel");
    ({ overview, courts, staff, events, bookings })[state.tab](panel);
  }

  // Save a change, then reload the screen.
  async function change(action, message) {
    await FL.try(async () => {
      await action();
      FL.closeSheet();
      if (message) FL.toast(message);
      await refresh();
    });
  }

  // ---------------------------------------------------------------- overview

  function overview(panel) {
    const live = data.activity.filter((a) => a.status === "confirmed");
    const upcoming = live.filter((a) => FL.isUpcoming(a.on_date, a.start_hour));
    const takings = live.reduce((sum, a) => sum + a.amount_pence, 0);
    const week = upcoming.filter((a) => a.kind === "court" && a.on_date <= FL.inDays(7));

    const bySport = {};
    data.venue.courts.forEach((c) => { bySport[c.sport_id] = bySport[c.sport_id] || 0; });
    live.filter((a) => a.kind === "court").forEach((a) => {
      const court = data.venue.courts.find((c) => c.name === a.title);
      if (court) bySport[court.sport_id] += 1;
    });
    const top = Math.max(1, ...Object.values(bySport));

    panel.innerHTML = `
      <div id="notify"></div>
      <div class="stats">
        <div class="card stat"><span class="muted small">Takings (demo)</span><b>£${(takings / 100).toFixed(2)}</b></div>
        <div class="card stat"><span class="muted small">Court bookings, next 7 days</span><b>${week.length}</b></div>
        <div class="card stat"><span class="muted small">Upcoming event places sold</span><b>${upcoming.filter((a) => a.kind === "event").length}</b></div>
        <div class="card stat"><span class="muted small">Courts open for booking</span><b>${data.venue.courts.filter((c) => c.active).length}</b></div>
      </div>
      <div class="grid">
        <section class="card"><h3>Court bookings by sport</h3>
          ${Object.entries(bySport).sort((a, b) => b[1] - a[1]).map(([id, n]) => `
            <div class="row between small"><span>${esc(sportName(id))}</span><span>${n}</span></div>
            <div class="bar"><i style="width:${(n / top) * 100}%"></i></div>`).join("")}
        </section>
        <section class="card"><h3>Next up</h3>
          <ul class="list">${upcoming.slice(0, 8).map((a) => `<li class="small"><b>${esc(a.title)}</b><br>
            <span class="muted">${FL.date(a.on_date)} ${FL.hour(a.start_hour)} · ${esc(a.player)}</span></li>`).join("")
            || `<li class="empty">Nothing booked yet.</li>`}</ul>
        </section>
      </div>`;
    FL.push.card(panel.querySelector("#notify"), api);
  }

  // ---------------------------------------------------------------- courts

  function hoursSummary(court) {
    const lines = WEEK.map(([day, label]) => {
      const spans = court.availability.filter((a) => a.weekday === day).sort((a, b) => a.start_hour - b.start_hour)
        .map((a) => `${FL.hour(a.start_hour)}-${FL.hour(a.end_hour)}`).join(", ");
      return [label, spans || "Closed"];
    });
    const groups = [];
    lines.forEach(([label, spans]) => {
      const last = groups[groups.length - 1];
      if (last && last.spans === spans) last.to = label;
      else groups.push({ from: label, to: label, spans });
    });
    return groups.map((g) => `${g.from}${g.to !== g.from ? "-" + g.to : ""}: ${g.spans}`).join("<br>");
  }

  function courts(panel) {
    panel.innerHTML = `
      <div class="heading"><h2>Courts and availability</h2><button class="btn primary" id="add">Add court</button></div>
      <div class="grid">${data.venue.courts.map((c) => `
        <article class="card pic">
          ${FL.photo(c.sport_id, "slim")}
          <div class="row between"><h3>${esc(c.name)}</h3>
            <span class="tag ${c.active ? "good" : "bad"}">${c.active ? "Open" : "Closed"}</span></div>
          <p class="muted small">${esc(sportName(c.sport_id))} · ${FL.money(c.price_pence)} an hour</p>
          <p class="small">${hoursSummary(c)}</p>
          <button class="btn" data-edit="${esc(c.id)}">Edit</button>
        </article>`).join("") || `<p class="empty">No courts yet. Add your first one so players can book.</p>`}</div>`;
    panel.querySelector("#add").onclick = addCourt;
    panel.onclick = (e) => {
      const button = e.target.closest("[data-edit]");
      if (button) editCourt(button.dataset.edit);
    };
  }

  const dayChecks = (checked) => `<div class="chips">${WEEK.map(([day, label]) =>
    `<label class="pick"><input type="checkbox" name="day" value="${day}" ${checked.includes(day) ? "checked" : ""}><span>${label}</span></label>`).join("")}</div>`;
  const timeRange = (from, to) => `<div class="two">
    <label>From<select name="from">${FL.hourOptions(0, 23, from)}</select></label>
    <label>To<select name="to">${FL.hourOptions(1, 24, to)}</select></label></div>`;

  function readHours(form) {
    const f = new FormData(form);
    const start_hour = Number(f.get("from"));
    const end_hour = Number(f.get("to"));
    if (end_hour <= start_hour) throw new Error("The closing time must be after the opening time");
    return f.getAll("day").map((d) => ({ weekday: Number(d), start_hour, end_hour }));
  }

  const pounds = (value) => Math.round(Number(value) * 100);

  function addCourt() {
    const body = FL.sheet("Add court", `<form novalidate>
      <label>Sport<select name="sport">${FL.options([...data.sports.map((s) => [s.id, s.name]), ["new", "+ A new sport"]])}</select></label>
      <label id="new-sport" hidden>New sport name<input name="newSport" maxlength="40"></label>
      <label>Court name<input name="name" required maxlength="60" placeholder="Badminton Court 4"></label>
      <label>Price per hour (£)<input name="price" type="number" min="0" max="1000" step="0.5" required value="10"></label>
      <fieldset><legend>Open on</legend>${dayChecks([0, 1, 2, 3, 4, 5, 6])}${timeRange(9, 22)}</fieldset>
      <button class="btn primary wide">Add court</button></form>`);
    const form = body.querySelector("form");
    form.sport.onchange = () => { body.querySelector("#new-sport").hidden = form.sport.value !== "new"; };
    form.onsubmit = (e) => {
      e.preventDefault();
      if (!form.reportValidity()) return;
      change(async () => {
        const hours = readHours(form);
        let sport = form.sport.value;
        if (sport === "new") {
          if (form.newSport.value.trim().length < 2) throw new Error("Enter the new sport's name");
          sport = await api.addSport(form.newSport.value);
        }
        await api.addCourt(data.venue.id,
          { sport_id: sport, name: form.elements.name.value.trim(), price_pence: pounds(form.price.value) }, hours);
      }, "Court added");
    };
  }

  function editCourt(id) {
    const c = data.venue.courts.find((x) => x.id === id);
    const hours = [...c.availability].sort((a, b) => ((a.weekday + 6) % 7) - ((b.weekday + 6) % 7) || a.start_hour - b.start_hour);
    const dayName = Object.fromEntries(WEEK);
    const body = FL.sheet("Edit " + c.name, `
      <form id="details" novalidate>
        <label>Court name<input name="name" required maxlength="60" value="${esc(c.name)}"></label>
        <label>Price per hour (£)<input name="price" type="number" min="0" max="1000" step="0.5" required value="${c.price_pence / 100}"></label>
        <button class="btn primary wide">Save details</button>
      </form>
      <button class="btn wide ${c.active ? "danger" : ""}" id="toggle" style="margin-top:8px">${c.active ? "Close this court to bookings" : "Reopen this court"}</button>
      <h2>Opening hours</h2>
      <ul class="list">${hours.map((a) => `<li class="row between">
        <span>${dayName[a.weekday]} ${FL.hour(a.start_hour)}-${FL.hour(a.end_hour)}</span>
        <button class="btn danger" data-remove="${esc(a.id)}">Remove</button></li>`).join("") || `<li class="empty">No hours set.</li>`}</ul>
      <form id="hours" novalidate><h2>Add hours</h2>${dayChecks([])}${timeRange(9, 17)}
        <button class="btn wide">Add hours</button></form>`);

    const details = body.querySelector("#details");
    details.onsubmit = (e) => {
      e.preventDefault();
      if (!details.reportValidity()) return;
      change(() => api.updateCourt(id, { name: details.elements.name.value.trim(), price_pence: pounds(details.price.value) }), "Saved");
    };
    body.querySelector("#toggle").onclick = () =>
      change(() => api.updateCourt(id, { active: !c.active }), c.active ? "Court closed" : "Court reopened");
    body.querySelector("#hours").onsubmit = (e) => {
      e.preventDefault();
      change(async () => {
        const rows = readHours(e.target);
        if (!rows.length) throw new Error("Choose at least one day");
        await api.addHours(id, rows);
      }, "Hours added");
    };
    body.onclick = async (e) => {
      const button = e.target.closest("[data-remove]");
      if (!button) return;
      button.disabled = true;
      await FL.try(async () => {
        await api.removeHours(button.dataset.remove);
        await refresh();
        editCourt(id);
      });
    };
  }

  // ---------------------------------------------------------------- staff

  function staff(panel) {
    panel.innerHTML = `
      <div class="heading"><h2>Coaches and organisers</h2><button class="btn primary" id="add">Add person</button></div>
      <div class="grid">${data.venue.staff.map((s) => `
        <article class="card row between"><span><b>${esc(s.name)}</b><br>
          <span class="muted small">${s.role === "coach" ? "Coach" : "Organiser"} · ${esc(sportName(s.sport_id))}</span></span>
          <button class="btn danger" data-remove="${esc(s.id)}">Remove</button></article>`).join("")
        || `<p class="empty">No one listed yet.</p>`}</div>`;

    panel.querySelector("#add").onclick = () => {
      const body = FL.sheet("Add coach or organiser", `<form novalidate>
        <label>Name<input name="name" required maxlength="80"></label>
        <label>Role<select name="role">${FL.options([["coach", "Coach"], ["organiser", "Organiser"]])}</select></label>
        <label>Main sport<select name="sport">${FL.options(data.sports.map((s) => [s.id, s.name]))}</select></label>
        <button class="btn primary wide">Add</button></form>`);
      const form = body.querySelector("form");
      form.onsubmit = (e) => {
        e.preventDefault();
        if (!form.reportValidity()) return;
        change(() => api.addStaff(data.venue.id,
          { name: form.elements.name.value.trim(), role: form.role.value, sport_id: form.sport.value }), "Added");
      };
    };
    panel.onclick = (e) => {
      const button = e.target.closest("[data-remove]");
      if (button && confirm("Remove this person from the venue?")) {
        change(() => api.removeStaff(button.dataset.remove), "Removed");
      }
    };
  }

  // ---------------------------------------------------------------- events

  function events(panel) {
    panel.innerHTML = `
      <div class="heading"><h2>Upcoming events</h2><button class="btn primary" id="add">Create event</button></div>
      <div class="grid">${data.events.map((e) => {
        const going = data.activity.filter((a) => a.event_id === e.id && a.status === "confirmed");
        const lead = data.venue.staff.find((s) => s.id === e.staff_id);
        return `<article class="card pic">
          ${FL.photo(e.sport_id, "slim")}
          <p class="eyebrow">${FL.date(e.event_date)} · ${FL.hour(e.start_hour)}</p>
          ${e.women_only ? `<span class="tag good">Women's beginner padel</span>` : ""}
          <h3>${esc(e.title)}</h3>
          <p class="muted small">${esc(sportName(e.sport_id))} · ${FL.money(e.price_pence)} · ${lead ? esc(lead.name) : "No lead assigned"}</p>
          <p class="small"><b>${going.length}</b> of ${e.capacity} places taken</p>
          <div class="bar"><i style="width:${(going.length / e.capacity) * 100}%"></i></div>
          <details class="small"><summary>Who is coming</summary>${going.map((a) => esc(a.player)).join(", ") || "No one yet"}</details>
          <button class="btn danger" data-cancel="${esc(e.id)}">Cancel event</button>
        </article>`;
      }).join("") || `<p class="empty">No upcoming events.</p>`}</div>`;
    panel.querySelector("#add").onclick = addEvent;
    panel.onclick = (e) => {
      const button = e.target.closest("[data-cancel]");
      if (button && confirm("Cancel this event? Everyone who paid is refunded (demo).")) {
        change(() => api.cancelEvent(button.dataset.cancel), "Event cancelled and refunded");
      }
    };
  }

  function addEvent() {
    if (!data.venue.courts.length) return FL.toast("Add a court first", true);
    const mySports = [...new Set(data.venue.courts.map((c) => c.sport_id))];
    const levels = Object.entries(FL.SKILLS).map(([n, t]) => [n, `${n} ${t}`]);
    const hasPadel = mySports.includes("padel");
    const body = FL.sheet("Create event", `<form novalidate>
      ${hasPadel ? `<label class="check"><input type="checkbox" name="women"><span>Women's beginner padel session</span></label>
        <p class="muted small" id="women-note" hidden>A group session for women who are new to padel. Name a woman as host.</p>`
        : `<p class="muted small">Add a padel court to offer women's beginner padel sessions.</p>`}
      <label>Title<input name="title" required maxlength="100" placeholder="Friday Badminton Social"></label>
      <label>Sport<select name="sport">${FL.options(mySports.map((id) => [id, sportName(id)]))}</select></label>
      <label>Coach or organiser<select name="lead">${FL.options([["", "None yet"], ...data.venue.staff.map((s) => [s.id, `${s.name} (${s.role})`])])}</select></label>
      <div class="two">
        <label>Date<input name="date" type="date" required min="${FL.inDays(1)}" value="${FL.inDays(7)}"></label>
        <label>Start<select name="hour">${FL.hourOptions(6, 22, 18)}</select></label>
        <label>Places<input name="capacity" type="number" min="1" max="500" required value="12"></label>
        <label>Price (£)<input name="price" type="number" min="0" max="1000" step="0.5" required value="5"></label>
        <label>Lowest level<select name="low">${FL.options(levels, 1)}</select></label>
        <label>Highest level<select name="high">${FL.options(levels, 5)}</select></label>
      </div>
      <label>Style<select name="social">${FL.options(Object.entries(FL.SOCIAL), "balanced")}</select></label>
      <button class="btn primary wide">Publish event</button></form>`);
    const form = body.querySelector("form");
    if (form.women) form.women.onchange = () => {
      const on = form.women.checked;
      body.querySelector("#women-note").hidden = !on;
      form.sport.disabled = on;
      form.lead.required = on;
      if (!on) return;
      form.sport.value = "padel";
      form.capacity.value = 4;
      form.low.value = 1;
      form.high.value = 3;
      form.social.value = "casual";
      form.elements.title.placeholder = "First Game: never played before";
    };
    form.onsubmit = (e) => {
      e.preventDefault();
      if (!form.reportValidity()) return;
      const women = !!(form.women && form.women.checked);
      change(async () => {
        const low = Number(form.low.value);
        const high = Number(form.high.value);
        if (high < low) throw new Error("The highest level must not be below the lowest");
        await api.createEvent(data.venue.id, {
          title: form.elements.title.value.trim(), sport_id: form.sport.value, staff_id: form.lead.value || null,
          event_date: form.date.value, start_hour: Number(form.hour.value), capacity: Number(form.capacity.value),
          price_pence: pounds(form.price.value), min_skill: low, max_skill: high, social: form.social.value,
          ...(women ? { women_only: true } : {}),
        });
      }, "Event published");
    };
    return undefined;
  }

  // ---------------------------------------------------------------- bookings

  function bookings(panel) {
    const rows = data.activity.filter((a) => state.showPast || FL.isUpcoming(a.on_date, a.start_hour));
    panel.innerHTML = `
      <div class="heading"><h2>Bookings and payments</h2>
        <button class="chip ${state.showPast ? "on" : ""}" id="past">Include past</button></div>
      <p class="note">Demo payments only: no card details are collected and no money moves.</p>
      <div class="card table-wrap"><table>
        <thead><tr><th>Date</th><th>Time</th><th>Booking</th><th>Player</th><th>Amount</th><th>Status</th><th>Reference</th></tr></thead>
        <tbody>${rows.map((a) => `<tr>
          <td>${FL.date(a.on_date)}</td><td>${FL.hour(a.start_hour)}</td>
          <td>${esc(a.title)}${a.kind === "event" ? ' <span class="tag">Event</span>' : ""}</td>
          <td>${esc(a.player)}</td><td>${FL.money(a.amount_pence)}</td>
          <td><span class="tag ${a.status === "confirmed" ? "good" : "bad"}">${a.status === "confirmed" ? "Paid" : "Refunded"}</span></td>
          <td class="muted">${esc(a.reference)}</td></tr>`).join("") || `<tr><td colspan="7" class="empty">No bookings.</td></tr>`}
        </tbody></table></div>`;
    panel.onclick = null;
    panel.querySelector("#past").onclick = () => { state.showPast = !state.showPast; render(); };
  }
};
