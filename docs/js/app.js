// The one app: log in, then show the player screens or the venue dashboard.
(async function () {
  const FL = window.FL;
  const { esc } = FL;
  const root = document.getElementById("app");
  // web/ is the website layout; app/ is the phone-style app. Same accounts and screens.
  const web = document.body.classList.contains("web");
  const column = web ? "web-body" : "app-body";
  const TYPES = ["Large leisure centre", "Mid-size sports centre", "Specialist club"];
  let api;

  try {
    api = await FL.createApi();
  } catch (error) {
    root.innerHTML = `<main class="login"><p class="note">${esc(error.message)}</p></main>`;
    return;
  }
  await start();

  async function start() {
    const me = await FL.try(() => api.me());
    root.className = "";
    if (!me) return FL.renderLogin(root, api, start);
    if (me.role === "manager") {
      root.className = web ? "" : "app-body";
      return FL.startManager(root, api, me, logOut);
    }
    if (!me.profile && me.wants_venue) return renderVenueSetup(me);
    root.className = column;
    return FL.try(() => FL.startPlayer(root, api, me, logOut));
  }

  async function logOut() {
    FL.closeSheet();
    await FL.push.forget(api);
    await FL.try(() => api.signOut());
    // The website goes back to its home page; the phone app stays on its own login screen.
    if (web) return location.replace("../");
    await start();
  }

  function renderVenueSetup(me) {
    root.className = column;
    root.innerHTML = `
      ${FL.topbar(me.name, `<button class="link" data-logout>Log out</button>`)}
      <main class="screen">
        ${FL.pageHead("Set up your venue", "We check new venues before players can see them. You can add courts next.")}
        <div class="page narrow"><section class="results">
        <p class="muted app-only">We check new venues before players can see them. You can add courts next.</p>
        <form id="venue" novalidate>
          <label>Venue name<input name="venue" required minlength="2" maxlength="80"></label>
          <label>Type<select name="type">${FL.options(TYPES.map((t) => [t, t]), "Specialist club")}</select></label>
          <label>Area<select name="area" required><option value="">Choose</option>${FL.options(
            window.FANLOOP_SEED.areas.map((a) => [a, a]))}</select></label>
          <label>Address<input name="address" required minlength="5" maxlength="200" autocomplete="street-address"></label>
          <button class="btn primary wide" type="submit">Create my venue</button>
        </form>
        </section></div>
      </main>
      ${FL.footer}`;
    FL.wireLogout(root, logOut);
    const form = root.querySelector("#venue");
    form.onsubmit = async (e) => {
      e.preventDefault();
      if (!form.reportValidity()) return;
      const f = new FormData(form);
      const button = form.querySelector("button[type=submit]");
      button.disabled = true;
      await FL.try(async () => {
        await api.registerVenue({ name: f.get("venue"), type: f.get("type"), area: f.get("area"), address: f.get("address") });
        FL.toast(`Venue created for ${me.name.split(" ")[0]}`);
        await start();
      });
      button.disabled = false;
    };
  }
})();
