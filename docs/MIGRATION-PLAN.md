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
  becomes the **content creation system and content/resource API**. The BookStack feature set
  (books, chapters, pages, revisions, authoring, assets) is consumed into it. It has
  already superseded the content that lives in the old BookStack instance.
- **bible.exchange** (a **new application, in a new repo, on a new server**) becomes the
  **public hub of Bible knowledge and a sharing / social network**:
  - the **identity provider** for the whole ecosystem,
  - social features and public UI surfaces,
  - a **public proxy API** in front of deliverance.me.
  It caches content but does not own it.
- **Other clients** (local/desktop apps, other websites) can do anything bible.exchange
  does by calling the same proxy API. The bible.exchange UI is deliberately just one
  consumer and can be superseded by others.

```
                 ┌────────────────────────────┐
  authors ──────▶│ deliverance.me             │  content authoring, storage,
                 │ (content/resource server)  │  assets, revisions
                 └─────────────┬──────────────┘
                               │ content API (server-to-server)
                 ┌─────────────▼──────────────┐
  readers ──────▶│ bible.exchange (new server)│  identity (Passport), social graph,
  & members      │ public UI + proxy API      │  linked accounts, caching, public API
                 └─────────────┬──────────────┘
                               │ same public API + OAuth2
          ┌────────────────────┼────────────────────┐
     desktop/local apps   other websites      future UIs
```

## 2. What this repo is (and isn't)

This repo (`bibleexchange/notes`) is the **BookStack v22.02-dev install currently serving
https://www.bible.exchange** on the old cPanel host. As of commit `678be0a3` it is a
faithful copy of production code, taken from the server backup of 2026-11-03.

**It will never be deployed to the new server.** It is a **reference**:

- a source for understanding the current features, data model and URLs, while they are
  strangled out and split between the new bible.exchange and deliverance.me;
- a local, runnable copy of production, for reading the data model, testing the user
  export, and building the URL/content mapping.

The new bible.exchange is a **separate repo built from scratch**. Changes to this repo,
and to the old server, are kept to the absolute minimum (see §6.3).

## 3. Current state (facts, from the 2026-11-03 backup)

| Item | Value |
|---|---|
| Host | cPanel shared hosting (very limited), account `luke1915`, main domain bible.exchange |
| App code | `~/notes` (BookStack v22.02-dev, Laravel) |
| Web root | `~/public_html/index.php` — a hand-edited front controller pointing at `../notes` |
| Database | `dbi_notes` (MySQL, ~300 MB dump) |
| Users | 553 rows (includes Admin and BookStack's built-in `public` guest user) |
| Password hashes | bcrypt (`$2y$10$`), which Laravel's default hasher verifies natively |
| Social logins / MFA | none (`social_accounts` and `mfa_values` are empty) |
| API tokens | 3 |
| Roles | Admin, Editor, Viewer, Public, OwnerEditor (`role_user`: 565 assignments) |
| Registration | enabled; new users get the OwnerEditor role |
| Public (guest) role | view + export only, with no create/update/delete permissions |
| Content | 88 books, ~1,500 pages, 2 comments, 5 favourites |
| Shared host | also serves unrelated sites (church/deliverance.me aliases, dogwoodchurch.us, derocher.me, connexion.camp, delightfullabs.com, rupkeep.com, school sites) |

Because the content has already been superseded by deliverance.me, **what must be
preserved is the users, plus their relationship to the content they created**
(authorship, ownership, revisions, comments, favourites), not the content itself.

## 4. Approach: strangler fig, by subtraction, with a frozen old server

We don't rewrite bible.exchange in place. We build the new bible.exchange on a new
server. Features we don't intend to keep are **subtracted**: they're either served by
deliverance.me (content, assets) or dropped.

The old server is **not** gradually migrated and kept in sync. At cutover it is
**frozen**: no logins, no registrations, no content changes. It becomes a **read-only
surface** whose only job is to help people find their way to the new site. Because
nothing can change on it after the freeze, a **single, final export** of users is
complete and consistent, and **no sync machinery is needed**.

## 5. Phases

### Phase 0 — Make the reference trustworthy (in progress)
- [x] Capture production code into this repo; GitHub back in sync.
- [ ] Get a local instance running from the production DB dump (`composer install`, import `dbi_notes.sql`), for reference and for rehearsing the export.
- [ ] Restore the deploy pipeline local → GitHub → old server (`docs/DEPLOY.md`).
- [ ] Rotate the DB password that was in production's `.env.example`.

### Phase 1 — Inventory and decide
- [ ] Map every live bible.exchange URL and feature to one of: *deliverance.me*, *new bible.exchange*, *drop*.
- [ ] Map old BookStack books/pages to their replacements in deliverance.me, to drive redirects and preserve attribution.
- [ ] Classify the 553 users: real/active, dormant, spam/test, system. Decide which ones migrate.
- [ ] Map the 5 BookStack roles to the new permission model.
- [x] Identity owner: bible.exchange, via Laravel Passport (§6.1).

### Phase 2 — Build the new bible.exchange (new repo, new server)
- [ ] Provision the new server.
- [ ] Identity provider: Laravel Passport (OAuth2 authorization server), with user management.
- [ ] External-account linking (YouTube, Facebook, …) on the identity.
- [ ] A legacy user importer (§6.2), rehearsed repeatedly against local copies of the dump.
- [ ] Proxy API in front of the deliverance.me content API, with caching.
- [ ] Minimal public UI for reading and discovery.
- [ ] Redirect map from old URLs to their new homes.
- [ ] Runs on a staging hostname until cutover.

### Phase 3 — deliverance.me becomes a resource server
- [ ] deliverance.me logins go through bible.exchange (Passport). Existing deliverance.me accounts are linked to bible.exchange identities by verified email.
- [ ] Content and assets are served from deliverance.me to the new bible.exchange via its API.

### Phase 4 — Cutover (§6.3)
- [ ] Freeze the old server: logins and registration off, all sessions killed.
- [ ] Take the final DB export, then import users (with hashes) and content references into the new bible.exchange.
- [ ] DNS for bible.exchange → new server. The old surface is reachable read-only on a legacy hostname, if it's kept at all.
- [ ] The new site serves 301s for old URLs.

### Phase 5 — Retire
- [ ] The old read-only surface is decommissioned once traffic to it is negligible.
- [ ] The final export is archived (encrypted, off the shared host).
- [ ] This repo is archived. It remains a historical reference.

## 6. Identity and user migration (the biggest risk)

The goal: **no user is ever locked out, and no user has to re-register or reset their password.**

### 6.1 Decision: bible.exchange owns identity, via Laravel Passport (decided 2026-11-28)

- The new bible.exchange is the **OAuth2 authorization server** (Laravel Passport) for the
  ecosystem. deliverance.me and third-party clients sign in **through** it.
- Users **link external accounts** (YouTube, Facebook and others) to their bible.exchange
  identity. Those integrations (provider tokens, scopes, refresh) belong to the identity,
  which is why identity has to live at the hub and not in the content system.
- deliverance.me keeps only a local *profile* keyed to the bible.exchange user id, not its
  own passwords.

### 6.2 One-shot import at cutover

The import is possible because hashes are standard bcrypt (verified directly by
Laravel's hasher), there's no social login and no MFA to carry, and the user count is
small (~550). **Existing passwords keep working on the new site with no reset.**

The importer lives in the **new** bible.exchange repo and reads a **DB dump** (or a CSV
extracted from one). It needs nothing installed on the old server.

| new column | from old `users` | notes |
|---|---|---|
| `legacy_user_id` | `id` | unique; also drives content-reference mapping (§6.4) |
| `email` | `email` | unique; collision rule below |
| `name`, `slug` | `name`, `slug` | keep slugs so `/user/{slug}` redirects are trivial |
| `password` | `password` | bcrypt copied verbatim; Laravel rehashes on login if the cost changes |
| `email_verified_at` | `email_confirmed` | confirmed → `created_at`; unconfirmed → null |
| `legacy_roles` | `role_user` → `roles` | stored for the explicit role mapping, not applied 1:1 |
| `migrated_at` | — | import timestamp |

Skip the BookStack `public` guest user (`system_name = 'public'`) and anything classified
as spam in Phase 1. Admin accounts are recreated by hand, with fresh credentials and 2FA.

**Rehearse** the import many times before cutover:
1. Take a fresh cPanel backup.
2. Import into a staging copy of the new site.
3. Log in as test users.
4. Check that the counts and content references line up.

### 6.3 The freeze — minimal changes to the old server

The old host is very limited, so the freeze avoids code deploys wherever possible:

1. **Turn off registration.** In BookStack *Settings → Registration*, untick "Allow registration". This is a DB setting, not a code change.
2. **Block logins.** A few rewrite rules in `~/public_html/.htaccess` send `/login`,
   `/register`, `/password/*`, `/mfa/*` and `/oidc|saml2|login/service/*` to the new site
   (or to a "we've moved" page). This is a server-side config edit, not app code.
3. **Kill existing sessions** (clear `notes/storage/framework/sessions` or the `sessions`
   table), so nobody stays logged in and able to edit.
4. **Announce the move.** Add a banner via *Settings → Customization → Custom HTML Head Content*.
   This is also an admin setting, not a code change.
5. **Revoke the 3 API tokens** from the admin UI, so nothing can write through the API.

With no logged-in users, the old site **can't change**. The Public role only has view
and export permissions. (Before cutover, also check `entity_permissions` for any per-item
grants to the Public role.) The final backup taken after the freeze is therefore
authoritative.

**Cutover sequence (one maintenance window):**
1. Lower bible.exchange DNS TTL a few days ahead.
2. Freeze (steps 1–5 above).
3. Take the final backup.
4. Run the import on the new server and smoke-test logins.
5. Switch DNS.

The window between freeze and DNS switch is the only time nobody can log in. Keep it short.

### 6.4 Preserving the relationship to content
- Carry each user's authored and owned items over as **references**: their old ids and slugs mapped to new deliverance.me content ids, using the Phase 1 mapping. That covers `pages`/`books`/`chapters` `created_by`/`owned_by`, `page_revisions`, `comments`, `favourites`, `activities` and `views`.
- Profile URLs (`/user/{slug}`) and content URLs (`/books/{book}/page/{page}`, `/shelves/...`) get 301s on the new site.

### 6.5 Rules and risks
- *Email collision with an existing deliverance.me account:* don't auto-merge. Create the
  bible.exchange identity, then link the deliverance.me profile only after the user proves
  control of both.
- *Unconfirmed emails:* import them, but require verification before external-account
  linking or authoring rights.
- *Forgotten passwords:* the reset flow runs on the new site. Confirm email deliverability
  (SPF/DKIM for the new sender) before cutover.
- *Remember-me cookies* don't carry over. Users sign in once on the new site.
- *Privacy:* user data moves over TLS or encrypted at rest. Dumps never go into git.

## 7. Prerequisite chores (before Phase 2 can start)
- Phase 0 items above.
- Choose and provision the new server, plus its deployment pipeline.
- Create the new bible.exchange repo (Laravel + Passport).
- Define and version the deliverance.me content API that the proxy will consume.
- Separate the unrelated sites on the shared host from the bible.exchange cutover, so DNS changes for one don't break the others (including the deliverance.me / church aliases).

## 8. Non-goals
- Deploying this repo anywhere new, or adding features to it.
- Upgrading the old BookStack install.
- Large code changes on the old server. Changes there are small, migration-serving, and go through the pipeline in `DEPLOY.md`.
- Preserving the BookStack content itself. It has been superseded by deliverance.me.
