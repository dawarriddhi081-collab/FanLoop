# Fan Loop

Play with people at your level. A website, a mobile web app for players and a dashboard for venue
managers. All venues, people and prices are made up.

## What's here

| Folder | Contents |
|---|---|
| `data/` | The two datasets: `customer_profiles.csv` and `sports_arenas.csv` |
| `docs/` | The website, player app (`player/`) and venue dashboard (`manager/`). GitHub Pages serves this folder |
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
   `https://dawarriddhi081-collab.github.io/FanLoop/player/index.html` so confirmation emails come back to the app.

If you upload by dragging files onto github.com instead, `.gitignore` is not applied, so leave the
`private` folder out yourself.

| Page | Address |
|---|---|
| Website for players | `https://dawarriddhi081-collab.github.io/FanLoop/` |
| Website for venues | `.../FanLoop/venues.html` |
| Player login (the mobile app) | `.../FanLoop/player/index.html` |
| Venue login | `.../FanLoop/manager/index.html` |

On a phone, open the player page and choose **Add to Home Screen**.

## How matching works

Both players must play the sport. Then: skill 50%, confidence 25%, social preference 25%
(same preference scores full; "balanced" with either of the others scores half; casual with
competitive scores nothing). Shared days and times only break ties.

The rule lives in two places that must stay the same: `get_matches` in `supabase/schema.sql` and
`docs/js/matching.js`.

## Adding a new venue manager

Ask them to create an account in the player app, then run this in the SQL Editor with their details:

```sql
update public.accounts set role = 'manager'
where id = (select id from auth.users where email = 'their@email.com');

insert into public.venues (name, type, area, address, owner_id)
values ('Venue name', 'Specialist club', 'Canley', 'Address',
        (select id from auth.users where email = 'their@email.com'));
```

## Before real people use it

- Delete the demo accounts:
  `delete from auth.users where email ~ '^(player|manager)\d+@example\.com$';`
- Replace the made-up venues with real ones that have agreed to be listed.
- Turn **Confirm email** back on and connect an email-sending service (custom SMTP).
- Add a privacy notice and a way to delete an account. You will be holding personal data (UK GDPR).
- The 18+ rule relies on what people type.
- Replace the demo checkout with a payment provider such as Stripe. No card details are handled today.

## Not in this version

In-app chat, password reset, editing an event (cancel it and create a new one) and editing a venue's
name or address.
