# Fan Loop

Play with people at your level. A website, a mobile web app for players and a dashboard for venue
managers. All venues, people and prices are made up.

## Women's beginner padel

The headline feature. Women who are new to padel join a hosted group of four, matched on confidence 40%,
social preference 35% and padel experience 25%. The other sports work as before.

- Players open the **Padel** tab, say how much they have played and confirm they are a woman aged 18 or over.
  This is self-declared and not checked.
- Venues publish a session with **Events → Create event → Women's beginner padel session** and name a host.
- Run `supabase/womens-padel.sql` once in the SQL Editor (after `schema.sql`; for a new project, after
  `private/seed.sql` too). It only adds data, and is safe to run again.
- The group fit rule lives in `padel_fit` in that file and `groupScore` in `docs/js/matching.js`.
- `python3 scripts/womens_padel.py` regenerates its made-up demo data.

### Safety

Run `supabase/safety.sql` once, after `womens-padel.sql`.

- Before joining a women's session a player sees only each member's experience and her own fit with the group.
- New venues are hidden from players until you approve them: **Table Editor → venues → approved = true**.
- Players can report or block each other. Reports are in **Table Editor → reports**. Nobody is alerted, so
  check it regularly.

Limits: women confirm their status themselves, so someone who lies can still join a session and then see
names. Before real use, check who is joining, check hosts, and get advice on running a women-only service
under the Equality Act 2010.

## What's here

| Folder | Contents |
|---|---|
| `data/` | The two datasets: `customer_profiles.csv` and `sports_arenas.csv` |
| `docs/` | The website, player app (`app/`) and signed-in website (`web/`). GitHub Pages serves this folder |
| `supabase/` | `schema.sql`: tables, security rules and matching |
| `private/` | **Never upload.** `logins.csv` (demo passwords) and `seed.sql` (loads the demo data) |
| `scripts/` | Regenerates the demo data |

## Try it on your computer

From this folder:

```bash
python3 -m http.server 8765 --directory docs
```

Then open <http://localhost:8765>. With nothing configured it runs in **demo mode**: no passwords,
and changes are saved only in your browser. Log in as `player001@example.com` (player) or
`manager01@example.com` (venue).

## 1. Connect Supabase

1. Create a free project at <https://supabase.com>.
2. Open **SQL Editor**, paste all of `supabase/schema.sql` and press **Run**.
3. In a new query, paste all of `private/seed.sql` and press **Run**.
4. From the project's **API settings**, copy the **Project URL** and the **anon / publishable** key
   into `docs/js/config.js`.

The anon key is meant to be public. The **service_role / secret** key and your database password
must never go into any file here.

Now log in with any email and password from `private/logins.csv`.

To let new players sign up without a confirmation email, open **Authentication → Sign In / Providers →
Email**, turn **Confirm email** off and save. This is for the prototype only: nobody then has to prove
an email address is theirs.

## 2. Publish on GitHub Pages

1. On GitHub, create a new **public** repository called `FanLoop`, with no README.
2. In this folder, run these one at a time (these are for the `dawarriddhi081-collab` account):

```bash
git init -b main
```

```bash
git add .
```

```bash
git status
```

Check that nothing from `private/` is listed, then continue:

```bash
git commit -m "Fan Loop prototype"
```

```bash
git remote add origin https://github.com/dawarriddhi081-collab/FanLoop.git
```

```bash
git push -u origin main
```

3. In the repository: **Settings → Pages → Deploy from a branch**, choose `main` and `/docs`, then Save.
4. In Supabase, under **Authentication → URL Configuration**, set the **Site URL** to
   `https://dawarriddhi081-collab.github.io/FanLoop/app/index.html` so confirmation emails come back to the app.

If you upload by dragging files onto github.com instead, `.gitignore` is not applied, so leave the
`private` folder out yourself.

| Link | Address |
|---|---|
| Website | `https://dawarriddhi081-collab.github.io/FanLoop/` |
| App | `https://dawarriddhi081-collab.github.io/FanLoop/app/` |

Players and venues use the same accounts on both. The website's buttons open `web/` (website layout);
the app link opens `app/` (phone-style layout).
On a phone, open the app link and choose **Add to Home Screen**.

## Phone notifications

1. Run `supabase/notifications.sql` in the SQL Editor.
2. Under **Edge Functions**, deploy a new function **Via Editor**, name it `send-push` and paste in
   `supabase/functions/send-push/index.ts`.
3. Turn JWT verification off for that function.
4. Under **Edge Function Secrets**, add `VAPID_PRIVATE_KEY` with the `privateKey` value from
   `private/vapid.json`. Never put it in GitHub.
5. On a phone, open the app (iPhone: add it to the Home Screen first) and tap **Turn on**.

## How matching works

Both players must play the sport. Then: skill 50%, confidence 25%, social preference 25%
(same preference scores full; "balanced" with either of the others scores half; casual with
competitive scores nothing). Shared days and times only break ties.

The rule lives in two places that must stay the same: `get_matches` in `supabase/schema.sql` and
`docs/js/matching.js`.

## Venue accounts

Anyone can create one: choose **Create account → I run a venue**. If your database was set up before
this was added, run `supabase/venue-signup.sql` once in the SQL Editor.

## Before real people use it

- Delete the demo accounts:
  `delete from auth.users where email ~ '^(player|manager)\d+@example\.com$';`
- Replace the made-up venues with real ones that have agreed to be listed.
- Check new venue accounts before they go public. Today anyone can create one, add sports to the
  shared list and see the names of players who book with them.
- Turn **Confirm email** back on and connect an email-sending service (custom SMTP).
- Add a privacy notice and a way to delete an account. You will be holding personal data (UK GDPR).
- The 18+ rule relies on what people type.
- Replace the demo checkout with a payment provider such as Stripe. No card details are handled today.

## Not in this version

In-app chat, password reset, editing an event (cancel it and create a new one) and editing a venue's
name or address.
