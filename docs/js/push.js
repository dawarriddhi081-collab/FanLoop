// Phone notifications in the app: the on/off card.
(function () {
  const FL = window.FL;

  const publicKey = () => (window.FANLOOP_CONFIG || {}).VAPID_PUBLIC_KEY || "";
  const supported = () => "serviceWorker" in navigator && "PushManager" in window && "Notification" in window;
  const isIPhone = () => /iphone|ipad|ipod/i.test(navigator.userAgent) ||
    (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1);
  const onHomeScreen = () => window.matchMedia("(display-mode: standalone)").matches || navigator.standalone === true;

  function bytes(value) {
    const base64 = value.replace(/-/g, "+").replace(/_/g, "/") + "===".slice((value.length + 3) % 4);
    return Uint8Array.from(atob(base64), (c) => c.charCodeAt(0));
  }

  async function current() {
    if (!supported()) return null;
    const registration = await navigator.serviceWorker.getRegistration();
    return registration ? registration.pushManager.getSubscription() : null;
  }

  async function enable(api) {
    // Ask before anything else: iPhones only allow this straight after a tap.
    if ((await Notification.requestPermission()) !== "granted") throw new Error("Notifications were not allowed.");
    const registration = await navigator.serviceWorker.ready;
    const subscription = (await registration.pushManager.getSubscription()) ||
      (await registration.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: bytes(publicKey()) }));
    const { endpoint, keys } = subscription.toJSON();
    await api.savePush(endpoint, keys.p256dh, keys.auth);
  }

  // Also used on log out, so the next person on this phone does not get your messages.
  async function forget(api) {
    try {
      const subscription = await current();
      if (!subscription) return;
      try { await api.removePush(subscription.endpoint); } finally { await subscription.unsubscribe(); }
    } catch (error) {
      console.warn("Could not turn notifications off", error);
    }
  }

  // Draws into holder. With onlyIfOff, nothing is shown once notifications are on.
  async function card(holder, api, { onlyIfOff = false } = {}) {
    if (!holder || document.body.classList.contains("web") || api.mode !== "supabase" || !publicKey()) return;
    const box = (text, button = "") => `<div class="card notify"><div><b>Notifications</b>
      <p class="muted small">${text}</p></div>${button}</div>`;

    if (!supported()) {
      holder.innerHTML = isIPhone() && !onHomeScreen()
        ? box("On iPhone, tap Share, then <b>Add to Home Screen</b>, and open Fan Loop from that icon.")
        : "";
      return;
    }
    if (Notification.permission === "denied") {
      holder.innerHTML = box("Blocked. Allow notifications for Fan Loop in your phone's settings.");
      return;
    }
    const on = !!(await current()) && Notification.permission === "granted";
    if (on && onlyIfOff) { holder.innerHTML = ""; return; }
    holder.innerHTML = on
      ? box("On for this phone.", `<button class="btn" data-notify="off">Turn off</button>`)
      : box("Hear about invites and bookings, even when the app is closed.",
            `<button class="btn primary" data-notify="on">Turn on</button>`);

    const button = holder.querySelector("[data-notify]");
    button.onclick = async () => {
      button.disabled = true;
      await FL.try(async () => {
        if (button.dataset.notify === "on") {
          await enable(api);
          FL.toast("Notifications are on");
        } else {
          await forget(api);
        }
        await card(holder, api, { onlyIfOff });
      });
      button.disabled = false;
    };
  }

  FL.push = { card, forget };
})();
