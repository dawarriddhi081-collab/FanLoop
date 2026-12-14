// Shared helpers for the player app and the venue dashboard.
(function () {
  const FL = window.FL;

  FL.SKILLS = { 1: "New to it", 2: "Improver", 3: "Intermediate", 4: "Advanced", 5: "Competitive" };
  FL.SOCIAL = { casual: "Casual", balanced: "Balanced", competitive: "Competitive" };
  // Padel comes first wherever sports are listed.
  FL.padelFirst = (sports) => [...sports].sort((a, b) => (b.id === "padel") - (a.id === "padel"));
  FL.DAYS = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"];
  FL.TIMES = ["Morning", "Afternoon", "Evening"];

  // Everything that came from a person goes through this before it reaches the page.
  FL.esc = (value) => String(value == null ? "" : value).replace(/[&<>"']/g,
    (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]);

  const pad = (n) => String(n).padStart(2, "0");
  FL.hour = (h) => `${pad(h)}:00`;
  FL.money = (pence) => (pence ? "£" + (pence / 100).toFixed(2) : "Free");
  FL.iso = (d) => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
  FL.inDays = (n) => { const d = new Date(); d.setDate(d.getDate() + n); return FL.iso(d); };
  FL.date = (iso) => new Date(iso + "T12:00:00")
    .toLocaleDateString("en-GB", { weekday: "short", day: "numeric", month: "short" });
  FL.isUpcoming = (date, hour) => new Date(`${date}T${pad(hour)}:00:00`) > new Date();
  FL.options = (pairs, selected) => pairs.map(([value, label]) =>
    `<option value="${FL.esc(value)}" ${String(value) === String(selected) ? "selected" : ""}>${FL.esc(label)}</option>`).join("");
  FL.hourOptions = (from, to, selected) =>
    FL.options(Array.from({ length: to - from + 1 }, (_, i) => [from + i, FL.hour(from + i)]), selected);

  FL.logo = `<svg class="logo-mark" viewBox="0 0 48 28" aria-hidden="true">
    <circle cx="16" cy="14" r="10.5"/><circle cx="32" cy="14" r="10.5"/></svg>`;

  FL.initials = (name) => String(name || "?").trim().split(/\s+/).map((w) => w[0]).slice(0, 2).join("").toUpperCase();

  // Header, page banner and footer. "web-only" parts show on the website layout, "app-only" in the app.
  FL.topbar = (name, appRight, nav = "") => `
    <header class="topbar"><div class="bar-inner">
      <a class="brand" href="../index.html">${FL.logo}<span>Fan Loop</span></a>
      ${nav}
      <span class="app-only row">${appRight}</span>
      <span class="user web-only"><span class="avatar mini">${FL.esc(FL.initials(name))}</span>
        <span class="who">${FL.esc(name)}</span><button class="btn" data-logout>Log out</button></span>
    </div></header>`;
  FL.pageHead = (title, text, eyebrow) => `
    <div class="page-head"><div class="inner">
      ${eyebrow ? `<p class="eyebrow">${FL.esc(eyebrow)}</p>` : ""}
      <h1>${FL.esc(title)}</h1>
      ${text ? `<p class="muted web-only">${FL.esc(text)}</p>` : ""}
    </div></div>`;
  FL.footer = `<footer class="site-footer web-only">Fan Loop prototype. No real payments are taken.</footer>`;
  FL.wireLogout = (root, logOut) => root.querySelectorAll("[data-logout]").forEach((b) => { b.onclick = logOut; });

  // One illustrative photo per sport. Sports added later get the purple background alone.
  const PHOTOS = new Set(["badminton", "basketball", "boxing", "climbing", "cricket", "dodgeball", "football", "futsal", "golf", "handball", "hockey", "netball", "padel", "pickleball", "running", "squash", "swimming", "table-tennis", "tennis", "touch-rugby", "ultimate-frisbee", "volleyball"]);
  FL.photo = (sportId, extra = "") => `<div class="photo ${extra}">${PHOTOS.has(sportId)
    ? `<img src="../photos/${sportId}.jpg" alt="" loading="lazy" width="720" height="405">` : ""}</div>`;

  FL.toast = function (message, isError) {
    const old = document.querySelector(".toast");
    if (old) old.remove();
    const el = document.createElement("div");
    el.className = "toast" + (isError ? " error" : "");
    el.setAttribute("role", isError ? "alert" : "status");
    el.textContent = message;
    document.body.appendChild(el);
    setTimeout(() => el.remove(), 4000);
  };

  // Run an action and show any problem to the user instead of failing silently.
  FL.try = async function (action) {
    try { return await action(); } catch (error) { FL.toast(error.message, true); return undefined; }
  };

  FL.closeSheet = () => { const el = document.querySelector(".sheet-wrap"); if (el) el.remove(); };

  // A panel that slides up on phones and sits in the middle on larger screens.
  FL.sheet = function (title, html) {
    FL.closeSheet();
    const wrap = document.createElement("div");
    wrap.className = "sheet-wrap";
    wrap.innerHTML = `<div class="sheet" role="dialog" aria-modal="true" aria-label="${FL.esc(title)}">
      <header><h2>${FL.esc(title)}</h2><button class="icon-btn" data-close aria-label="Close">&times;</button></header>
      <div class="sheet-body">${html}</div></div>`;
    wrap.addEventListener("click", (e) => { if (e.target === wrap || e.target.closest("[data-close]")) FL.closeSheet(); });
    document.body.appendChild(wrap);
    return wrap.querySelector(".sheet-body");
  };
  document.addEventListener("keydown", (e) => { if (e.key === "Escape") FL.closeSheet(); });

  function isSecretKey(key) {
    if (key.startsWith("sb_secret_")) return true;
    try {
      return JSON.parse(atob(key.split(".")[1].replace(/-/g, "+").replace(/_/g, "/"))).role === "service_role";
    } catch (e) { return false; }
  }

  FL.createApi = async function () {
    const config = window.FANLOOP_CONFIG || {};
    if (!config.SUPABASE_URL || !config.SUPABASE_ANON_KEY) return FL.createDemoApi();
    if (isSecretKey(config.SUPABASE_ANON_KEY)) {
      throw new Error("config.js holds a SECRET key. Remove it, rotate it in Supabase and use the anon key.");
    }
    return FL.createSupabaseApi(config);
  };

  // One login for everyone. The account type is only chosen when creating an account.
  FL.renderLogin = function (root, api, onSignedIn) {
    const demo = api.mode === "demo";
    // The website links here with ?new or ?new=venue to open sign-up directly.
    const params = new URLSearchParams(location.search);
    let creating = params.has("new");
    let type = params.get("new") === "venue" ? "venue" : "player";
    if (location.search) history.replaceState(null, "", location.pathname + location.hash);

    function draw() {
      const accounts = demo ? api.demoEmails() : [];
      const choice = (value, label) => `<label class="pick"><input type="radio" name="type" value="${value}"
        ${type === value ? "checked" : ""}><span>${label}</span></label>`;
      root.innerHTML = `
      <main class="login">
        <a class="brand" href="../index.html">${FL.logo}<span>Fan Loop</span></a>
        <div class="login-pitch web-only">
          <h2>Women's sport. <em>Don't turn up alone.</em></h2>
          <p class="muted">Hosted groups and matching for women, starting with padel and covering 22 sports.
            Venues manage courts and sessions here too.</p>
        </div>
        <div class="card login-card">
          <h1>${creating ? "Create your account" : "Log in"}</h1>
          <p class="muted small">${creating ? "Player accounts are for women aged 18+." : "For players and venues."}</p>
          <form id="login-form" novalidate>
            ${creating ? `<div class="chips">${choice("player", "I'm a woman who wants to play")}${choice("venue", "I run a venue")}</div>
              <label>Your name<input name="name" autocomplete="name" required maxlength="80"></label>` : ""}
            <label>Email<input name="email" type="email" autocomplete="username" required
              ${demo && !creating ? `list="demo-emails"` : ""}></label>
            ${demo && !creating ? `<datalist id="demo-emails">${accounts.map((a) =>
              `<option value="${FL.esc(a.email)}">${FL.esc(a.name)}</option>`).join("")}</datalist>` : ""}
            <label>Password<input name="password" type="password" minlength="8"
              autocomplete="${creating ? "new-password" : "current-password"}"
              ${demo ? 'disabled placeholder="Not needed in demo mode"' : "required"}></label>
            <button class="btn primary wide" type="submit">${creating ? "Create account" : "Log in"}</button>
          </form>
          <button class="link" id="toggle">${creating ? "I already have an account" : "New here? Create account"}</button>
          ${demo ? `<p class="note">Demo mode: made-up data, saved only in this browser.
            Passwords start working when Supabase is connected.</p>` : ""}
        </div>
      </main>`;

      root.querySelector("#toggle").onclick = () => { creating = !creating; draw(); };

      root.querySelector("#login-form").onsubmit = async (e) => {
        e.preventDefault();
        const form = e.target;
        if (!form.reportValidity()) return;
        const f = new FormData(form);
        const button = form.querySelector("button[type=submit]");
        button.disabled = true;
        await FL.try(async () => {
          if (!creating) {
            await api.signIn(f.get("email"), f.get("password"));
            return onSignedIn();
          }
          type = f.get("type");
          const result = await api.signUp(f.get("email"), f.get("password"), f.get("name"), type === "venue");
          if (result.needsConfirmation) {
            creating = false;
            draw();
            return FL.toast("Check your email to confirm your account, then log in.");
          }
          return onSignedIn();
        });
        button.disabled = false;
      };
    }
    draw();
  };

  if ("serviceWorker" in navigator && location.protocol.startsWith("http")) {
    navigator.serviceWorker.register("../sw.js").catch(() => {});
  }
})();
