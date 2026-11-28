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
- [ ] Decide the identity owner (see §6.1).

### Phase 2 — Build the new bible.exchange skeleton (new server)
- [ ] Identity and user management, with a `legacy_user_id` column mapped to old BookStack ids.
- [ ] Proxy API in front of the deliverance.me content API, with caching.
- [ ] Minimal public UI for reading and discovery.
- [ ] Not yet on the bible.exchange domain; use a staging hostname.

### Phase 3 — Content and assets come from deliverance.me
- [ ] New bible.exchange reads all content and assets via deliverance.me.
- [ ] Old URLs (`/books/{book}/page/{page}`, `/shelves/...`, `/uploads/...`) get 301s to their new homes, from the mapping in Phase 1.

### Phase 4 — User migration arc (see §6)
- [ ] Old site gets a migration banner and an account hand-off path.
- [ ] Users move over: by logging in on the new site (lazy migration) or by clicking through from the old site.
- [ ] Track migration progress per user.

### Phase 5 — Cutover
- [ ] DNS for bible.exchange points to the new server. The old instance stays reachable on a legacy hostname for stragglers, read-only.
- [ ] Remaining users are bulk-imported, or invited to set a new password.

### Phase 6 — Retire
- [ ] Old BookStack made read-only, then decommissioned.
- [ ] Final user/content export archived (encrypted, off the shared host).
- [ ] This repo archived.

## 6. User migration strategy (the biggest risk)

The goal: **no user is ever locked out, and no user has to re-register.**

### 6.1 Decision needed: who owns identity?

The vision has bible.exchange owning user management, but people who author content in
deliverance.me need accounts too. Options:

1. **bible.exchange is the identity provider** (OAuth2/OIDC). deliverance.me and
   third-party clients sign in through it. This fits "bible.exchange is the hub" best.
2. **deliverance.me is the identity provider**, and bible.exchange delegates to it.
   Simpler while deliverance.me is the more mature app, but it puts consumer identity
   inside the content system.
3. **Separate accounts** for authors (deliverance.me) and members (bible.exchange). Simplest, but duplicates people.

Leaning: **(1)**. Whatever we pick has to be settled before Phase 2, because it decides
where migrated users land.

### 6.2 Recommended mechanism: lazy migration with a hand-off, then bulk import

Facts that make this tractable: hashes are standard bcrypt, there's no social login and
no MFA, and the user count is small (~550).

1. **Lazy migration on first login (primary path).**
   The new site accepts an email and password it doesn't recognise, verifies them
   against the old system, then creates the local user, **copying the bcrypt hash**
   (no reset needed). It records `legacy_user_id` and `migrated_at`.
   - Verify via a **small authenticated endpoint added to the old BookStack** (this repo),
     *not* via remote MySQL access to the shared host. That keeps the old DB private and
     auth logic in one place. The endpoint is rate-limited, server-to-server only, and
     signed with a shared secret.
2. **Hand-off from the old site (secondary path).**
   A logged-in user on the old bible.exchange sees a banner: "bible.exchange is moving —
   continue to the new site". Clicking it issues a short-lived, signed, single-use token.
   The new site redeems it and creates or links the account without asking for a password.
3. **Freeze writes per migrated user.**
   Once a user has migrated, the old site redirects them to the new one, so their
   profile and password can't diverge between the two systems.
4. **Bulk import at cutover (tail).**
   Remaining unmigrated real users get imported with their hashes, so they can still log
   in. Anyone who can't is covered by password reset. Email deliverability (SPF/DKIM
   for the new sender) must be confirmed first.
5. **Old DB stays authoritative until cutover.** Nothing about the old site's logins
   changes until the very end.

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
- Decide the identity owner (§6.1).
- Separate the unrelated sites on the shared host from the bible.exchange cutover, so DNS changes for one don't break the others.

## 8. Non-goals
- Preserving the BookStack content itself. It has been superseded by deliverance.me.
- Upgrading this BookStack install beyond what the migration arc needs.
- Building new product features in this repo.
