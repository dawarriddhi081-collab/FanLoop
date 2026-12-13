// Supabase backend: the same methods as api-demo.js.
(function () {
  const LIBRARY = "https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.45.4/dist/umd/supabase.js";

  function loadLibrary() {
    return new Promise((resolve, reject) => {
      const script = document.createElement("script");
      script.src = LIBRARY;
      script.onload = resolve;
      script.onerror = () => reject(new Error("Could not load Supabase. Check your connection."));
      document.head.appendChild(script);
    });
  }

  const pad = (n) => String(n).padStart(2, "0");
  const today = () => {
    const d = new Date();
    return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
  };

  window.FL.createSupabaseApi = async function (config) {
    await loadLibrary();
    const db = window.supabase.createClient(config.SUPABASE_URL, config.SUPABASE_ANON_KEY, {
      auth: { storageKey: "fanloop" },
    });

    async function run(query) {
      const { data, error } = await query;
      if (error) throw new Error(error.message);
      return data;
    }
    const rpc = (name, args) => run(db.rpc(name, args));
    const userId = async () => {
      const { data } = await db.auth.getSession();
      return data.session ? data.session.user.id : null;
    };

    return {
      mode: "supabase",

      async me() {
        const { data } = await db.auth.getSession();
        if (!data.session) return null;
        const me = await rpc("me");
        if (!me) {
          await db.auth.signOut({ scope: "local" });
          return null;
        }
        // Chosen at sign-up; only decides which set-up screen comes next.
        const type = (data.session.user.user_metadata || {}).account_type;
        me.wants_venue = me.role === "player" && type === "venue";
        return me;
      },

      async signIn(email, password) {
        const { error } = await db.auth.signInWithPassword({ email: email.trim(), password });
        if (error) {
          throw new Error(error.message === "Invalid login credentials"
            ? "Wrong email or password. New here? Choose Create account."
            : error.message);
        }
      },

      async signUp(email, password, name, wantsVenue) {
        const { data, error } = await db.auth.signUp({
          email: email.trim(),
          password,
          options: {
            data: { full_name: name.trim(), account_type: wantsVenue ? "venue" : "player" },
            emailRedirectTo: location.href.split("#")[0],
          },
        });
        if (error) throw new Error(error.message);
        return { needsConfirmation: !data.session };
      },

      async signOut() { await db.auth.signOut({ scope: "local" }); },
      registerVenue: (venue) => rpc("register_venue", { p: venue }),
      savePush: (endpoint, p256dh, auth) =>
        rpc("save_push_subscription", { p_endpoint: endpoint, p_p256dh: p256dh, p_auth: auth }),
      removePush: (endpoint) => rpc("delete_push_subscription", { p_endpoint: endpoint }),

      sports: () => run(db.from("sports").select("*").order("name")),
      saveProfile: (profile) => rpc("save_player_profile", { p: profile }),
      matches: (sport) => rpc("get_matches", { p_sport: sport }),
      joinWomensPadel: (experience) => rpc("join_womens_padel", { p_experience: experience }),
      womensGroups: () => rpc("womens_groups"),
      report: (id, reason, details, block) =>
        rpc("report_player", { p_id: id, p_reason: reason, p_details: details, p_block: block }),
      block: (id) => rpc("block_player", { p_id: id }),
      unblock: (id) => rpc("unblock_player", { p_id: id }),
      blocks: () => rpc("my_blocks"),
      sendRequest: (toId, sport) => rpc("send_play_request", { p_to: toId, p_sport: sport }),
      respondRequest: (id, accept) => rpc("respond_play_request", { p_id: id, p_accept: accept }),
      requests: () => rpc("my_play_requests"),
      venues: () => run(db.from("venues").select("*, courts(*, availability(*)), staff(*)").order("name")),

      async events() {
        const id = await userId();
        const [events, counts, mine] = await Promise.all([
          run(db.from("events").select("*").eq("status", "scheduled").gte("event_date", today())
            .order("event_date").order("start_hour")),
          rpc("event_counts"),
          run(db.from("event_signups").select("event_id").eq("status", "confirmed").eq("player_id", id)),
        ]);
        const joined = Object.fromEntries(counts.map((c) => [c.event_id, c.joined]));
        const going = new Set(mine.map((s) => s.event_id));
        return events.map((e) => ({ ...e, joined: joined[e.id] || 0, mine: going.has(e.id) }));
      },

      bookedHours: (court, date) => rpc("booked_hours", { p_court: court, p_date: date }),
      bookCourt: (court, date, hour) => rpc("book_court", { p_court: court, p_date: date, p_hour: hour }),
      cancelBooking: (id) => rpc("cancel_booking", { p_id: id }),
      joinEvent: (id) => rpc("join_event", { p_event: id }),
      cancelSignup: (id) => rpc("cancel_signup", { p_id: id }),
      myActivity: () => rpc("my_activity"),

      // ------------------------------------------------------------ manager

      managerActivity: () => rpc("manager_activity"),

      async addSport(name) {
        const clean = name.trim();
        const all = await run(db.from("sports").select("*"));
        const existing = all.find((s) => s.name.toLowerCase() === clean.toLowerCase());
        if (existing) return existing.id;
        const row = await run(db.from("sports").insert({ name: clean }).select().single());
        return row.id;
      },

      async addCourt(venueId, court, hours) {
        const row = await run(db.from("courts").insert({ ...court, venue_id: venueId }).select().single());
        if (hours.length) await run(db.from("availability").insert(hours.map((h) => ({ ...h, court_id: row.id }))));
      },

      updateCourt: (id, changes) => run(db.from("courts").update(changes).eq("id", id)),
      addHours: (courtId, rows) => run(db.from("availability").insert(rows.map((h) => ({ ...h, court_id: courtId })))),
      removeHours: (id) => run(db.from("availability").delete().eq("id", id)),
      addStaff: (venueId, person) => run(db.from("staff").insert({ ...person, venue_id: venueId })),
      removeStaff: (id) => run(db.from("staff").delete().eq("id", id)),
      createEvent: (venueId, event) => run(db.from("events").insert({ ...event, venue_id: venueId })),
      cancelEvent: (id) => rpc("cancel_event", { p_event: id }),
    };
  };
})();
