# bible.exchange — Migration & Architecture Plan

> **Status:** direction-setting document. Most of this is future work that depends on
> prerequisite chores (listed below). Only Phase 0 is actionable today.
> Last updated: 2026-11-28.

## 1. Why this exists

bible.exchange has been blocked from development because one BookStack install does
everything at once: content authoring, content storage, user accounts, and the public
reading surface. There is no separation of concerns, so any change risks all of it.

The target is to split those responsibilities:

- **deliverance.me** (the `bible_exchange` Laravel app, repo `sgrjr/bible_exchange`)
  becomes the **content creation system and content API**. The BookStack feature set
  (books, chapters, pages, revisions, authoring) is consumed into it. It has
  already superseded the content that lives in this BookStack instance.
- **bible.exchange** becomes the **public hub of Bible knowledge and a sharing / social
  network**: user identity and management, social features, public UI surfaces, and a
  **public proxy API** in front of deliverance.me. It caches content but does not own it.
- **Other clients** (local/desktop apps, other websites) can do anything bible.exchange
  does by calling the same proxy API. The bible.exchange UI is deliberately just one
  consumer and can be superseded by others.

```
                 ┌────────────────────────────┐
  authors ──────▶│ deliverance.me             │  content authoring, storage,
                 │ (content system + API)     │  assets, revisions
                 └─────────────┬──────────────┘
                               │ content API (server-to-server)
                 ┌─────────────▼──────────────┐
  readers ──────▶│ bible.exchange (new server)│  users, social graph, caching,
  & members      │ public UI + proxy API      │  public API for any client
                 └─────────────┬──────────────┘
                               │ same public API
          ┌────────────────────┼────────────────────┐
     desktop/local apps   other websites      future UIs
```

## 2. What this repo is (and isn't)

This repo (`bibleexchange/notes`) is the **BookStack v22.02-dev install currently serving
https://www.bible.exchange** on the old cPanel host. As of commit `678be0a3` it is a
faithful copy of production code, taken from the server backup of 2026-11-03.

It is **not** the future application. It is kept accurate so that we can:

1. develop locally against a true copy of production,
2. make the small, careful changes the live site needs to walk users to the new server
   (migration banners, account hand-off endpoints, redirects), and
3. retire it cleanly once users have moved.

No new product features go here.

## 3. Current state (facts, from the 2026-11-03 backup)

| Item | Value |
|---|---|
| Host | cPanel shared hosting, account `luke1915`, main domain bible.exchange |
| App code | `~/notes` (BookStack v22.02-dev, Laravel) |
| Web root | `~/public_html/index.php` — a hand-edited front controller pointing at `../notes` |
| Database | `dbi_notes` (MySQL, ~300 MB dump) |
| Users | 553 rows (includes Admin and BookStack's built-in `public` guest user) |
| Password hashes | bcrypt (`$2y$10$`), which Laravel's default hasher reads natively |
| Social logins | none (`social_accounts` empty) |
| MFA | none configured (`mfa_values` empty) |
| API tokens | 3 |
| Roles | 5 (`role_user`: 565 assignments) |
| Content | 88 books, ~1,500 pages, 2 comments, 5 favourites |
| Shared host | also serves other unrelated sites (church/deliverance.me aliases, dogwoodchurch.us, derocher.me, connexion.camp, delightfullabs.com, rupkeep.com, school sites) |

Because the content has already been superseded by deliverance.me, **what must be
preserved is the users, plus their relationship to the content they created**
(authorship, ownership, revisions, comments, favourites), not the content itself.

## 4. Approach: strangler fig, by subtraction

We don't rewrite bible.exchange in place. We stand up a new bible.exchange on a new
server and move traffic and users over gradually. Features we don't intend to keep are
**subtracted**: they stop being served by bible.exchange and are either served from
deliverance.me (e.g. content and assets) or dropped.

The old server keeps running, and keeps the **user database authoritative**, until the
user migration is complete. Logins don't break at any point.

## 5. Phases

### Phase 0 — Make the codebase trustworthy (in progress)
- [x] Capture production code into this repo; GitHub back in sync.
- [ ] Get a local instance running from the production DB dump (`composer install`, import `dbi_notes.sql`).
- [ ] Put the server's `~/notes` under git (adopt history without touching files) so deploys are `git pull`.
- [ ] Record server-only differences (`public_html/index.php`, `.env`, upload symlinks).
- [ ] Rotate the DB password that was in production's `.env.example`.

### Phase 1 — Inventory and decide
- [ ] Map every live bible.exchange URL and feature to one of: *move to deliverance.me*, *rebuild on new bible.exchange*, *drop*.
- [ ] Map old BookStack books/pages to their replacements in deliverance.me, to drive redirects and preserve attribution.
- [ ] Classify the 553 users: real/active, dormant, spam/test, system. Decide whether dormant and spam accounts migrate.
- [x] Decide the identity owner: bible.exchange (see §6.1).

### Phase 2 — Build the new bible.exchange skeleton (new server)
- [ ] Identity provider (OAuth2/OIDC server) and user management, with the legacy columns from §6.2.
- [ ] External-account linking (YouTube, Facebook, …) on the identity.
- [ ] Legacy user seed + delta sync from the old site's export endpoint (§6.2, steps 1–3).
- [ ] Proxy API in front of the deliverance.me content API, with caching.
- [ ] Minimal public UI for reading and discovery.
- [ ] Not yet on the bible.exchange domain; use a staging hostname.

### Phase 3 — Content and assets come from deliverance.me
- [ ] New bible.exchange reads all content and assets via deliverance.me.
- [ ] Old URLs (`/books/{book}/page/{page}`, `/shelves/...`, `/uploads/...`) get 301s to their new homes, from the mapping in Phase 1.

### Phase 4 — User migration arc (see §6)
- [ ] Old site: signed user-export endpoint, flipped-user cron and redirects, migration banner, hand-off token (§6.2, steps 1, 5, 6).
- [ ] Users flip to `native` by signing in on the new site or by clicking through from the old site.
- [ ] Track migration progress per user (`authority`, `migrated_at`).
- [ ] deliverance.me switches its login to bible.exchange OIDC; existing accounts are linked by verified email.

### Phase 5 — Cutover
- [ ] DNS for bible.exchange points to the new server. The old instance stays reachable on a legacy hostname for stragglers, read-only.
- [ ] Final delta sync. Remaining `legacy` users are bulk-flipped to `native`; their synced passwords keep working.

### Phase 6 — Retire
- [ ] Old BookStack made read-only, then decommissioned.
- [ ] Final user/content export archived (encrypted, off the shared host).
- [ ] This repo archived.

## 6. User migration strategy (the biggest risk)

The goal: **no user is ever locked out, and no user has to re-register.**

### 6.1 Decision: bible.exchange owns identity (decided 2026-11-28)

The new bible.exchange is the **identity provider** for the whole ecosystem.

- deliverance.me (authoring) and third-party clients sign in **through** bible.exchange,
  using OAuth2/OIDC with bible.exchange as the authorization server.
- Users **link external accounts** (YouTube, Facebook and others) to their bible.exchange
  identity. Those integrations (stored provider tokens, scopes, refresh) belong to the
  identity, which is why identity has to live at the hub and not in the content system.
- deliverance.me keeps only a local *profile* keyed to the bible.exchange subject id, not
  its own passwords. Existing deliverance.me accounts are linked to bible.exchange
  identities by verified email when the switch happens.

### 6.2 Mechanism: seed + delta sync + per-user authority flip

Facts that make a non-breaking migration possible: hashes are standard bcrypt (Laravel's
default hasher verifies `$2y$10$` directly), there's no social login and no MFA to carry,
and the user count is small (~550).

The idea: **copy every identity to the new server early, keep the copies current, and
switch each user's "source of truth" from old to new the first time they sign in on the
new site.** At no point does a user have a password that only works on one side.

**Data the new identity store needs per legacy user**

| new column | from old `users` | notes |
|---|---|---|
| `legacy_user_id` | `id` | unique; also drives content-reference mapping (§6.3) |
| `email` | `email` | unique; collision rule below |
| `name`, `slug` | `name`, `slug` | keep slugs so `/user/{slug}` redirects are trivial |
| `password` | `password` | bcrypt copied verbatim; rehash on first new-site login |
| `email_verified_at` | `email_confirmed` | confirmed → `created_at`; unconfirmed → null |
| `legacy_roles` | `role_user` → `roles` | stored for the explicit role mapping, not applied 1:1 |
| `authority` | — | `legacy` or `native` (the flip) |
| `legacy_synced_at` | `updated_at` | high-water mark for delta sync |

Skip the BookStack `public` guest user (`system_name = 'public'`) and anything classified
as spam in Phase 1.

**The scaffold, in order**

1. **Export endpoint on the old site (this repo).**
   This is one route plus a controller, e.g. `GET /migration/users?since=<timestamp>`.
   It returns the columns above for users with `updated_at > since`, plus a list of ids
   deleted since then (from `activities` of type `user_delete`).
   - Server-to-server only: HMAC-signed requests with a shared secret, IP allow-list, HTTPS.
   - Read-only. This avoids opening remote MySQL on the shared host.
   - Password changes and new registrations already bump `updated_at`, so they show up in the delta.
2. **Seed.** The new site pulls `since=0` once and creates every identity with
   `authority = legacy`. From this moment, **every legacy user can already log in on the new
   site with their existing password.**
3. **Delta sync.** The new site pulls deltas on a schedule (e.g. every 5–15 min). For users
   still `authority = legacy`, the old row wins: email, name and password are overwritten,
   and deletions are applied. For users who are `native`, deltas are ignored.
4. **Authority flip.** The first time a legacy user signs in on the new site, mark
   them `native` and rehash if needed. From then on, the new site is the only source of truth
   for that user.
5. **Tell the old site who has flipped.** The new site exposes a signed
   `GET /migration/flipped?since=` list. The old site pulls it via cron (cPanel cron is
   available) into a small local table. For a flipped user, the old site:
   - redirects their login, password reset and profile edit to the new site, and
   - optionally keeps serving them read-only pages via a hand-off link.
   This is what stops the two copies of an account from diverging.
6. **Hand-off link (convenience).** The old site's banner, "bible.exchange is moving —
   continue to the new site", issues a short-lived, signed, single-use token. The new site
   redeems it, flips the user, and signs them in without a password prompt.
7. **Cutover.** Point DNS at the new server and run a final delta. Every remaining
   `legacy` user is simply flipped to `native` in bulk. Their password still works because
   it was synced all along. The export endpoint and the old site are then retired.

**Why this doesn't break logins**
- Before the seed: nothing changes.
- Between the seed and a user's flip: the password works on both sites, and the old site wins on conflicts.
- After the flip: the old site defers to the new one for that user.
- At cutover: no reset emails are needed, except for users whose email bounced or collided.

**Edge cases and rules**
- *Email collision with an existing deliverance.me account:* don't auto-merge. Create the
  bible.exchange identity, then link the deliverance.me profile only after the user proves
  control of both (logs in to both, or verifies by email).
- *Unconfirmed emails:* import them, but require verification before external-account
  linking or authoring rights.
- *Password changed on the old site after the flip:* this can't happen, because step 5
  redirects that user's password changes to the new site.
- *Sync lag:* a password changed on the old site works on the new site after the next
  delta. Lagging by the sync interval is acceptable, and a "sync now" call can be made
  during login on a failed attempt for a `legacy` user.
- *Remember-me cookies* don't carry over. Users sign in once on the new site.
- *Admin accounts:* migrate them last and by hand, with fresh credentials and 2FA on the
  new site.

The old database stays authoritative for every un-flipped user until cutover. Nothing
about how the old site's logins work changes, apart from the redirect for flipped users.

### 6.3 Preserving the relationship to content
- Carry each user's authored and owned items over as **references**: their old ids and slugs mapped to new deliverance.me content ids, using the Phase 1 mapping. That covers `pages`/`books`/`chapters` `created_by`/`owned_by`, `page_revisions`, `comments`, `favourites`, `activities` and `views`.
- Profile URLs (`/user/{slug}`) redirect to the new profiles. Keep slugs where possible.
- Roles: map the 5 BookStack roles to the new permission model explicitly. Don't carry them over 1:1 by accident.

### 6.4 Risks to watch
- Shared-host limits (no remote DB, cron or PHP version constraints) when adding the hand-off endpoint to v22.02.
- Email address collisions between old bible.exchange users and existing deliverance.me users. These need a merge or link rule.
- Sessions: old `remember_token` cookies are not portable. Users re-login once, which is fine.
- Spam and test accounts inflating counts, or being migrated by accident.
- Privacy: user data moving between servers is done over TLS. Dumps never go into git.

## 7. Prerequisite chores (before Phase 2 can start)
- Phase 0 items above.
- Choose the new server/host and the deployment pipeline.
- Define and version the deliverance.me content API that the proxy will consume.
- Choose the OAuth2/OIDC server implementation for the new bible.exchange (e.g. Laravel Passport, or a dedicated IdP).
- Confirm the old host allows outbound HTTPS from cron and inbound signed requests (needed for §6.2).
- Separate the unrelated sites on the shared host from the bible.exchange cutover, so DNS changes for one don't break the others.

## 8. Non-goals
- Preserving the BookStack content itself. It has been superseded by deliverance.me.
- Upgrading this BookStack install beyond what the migration arc needs.
- Building new product features in this repo.
