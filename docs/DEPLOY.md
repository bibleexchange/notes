# Deploying to the retiring server

The pipeline is **local → GitHub (`bibleexchange/notes`, `main`) → old cPanel server (`~/notes`)**.
It exists only to make the small changes the migration needs (see `MIGRATION-PLAN.md`).
This repo is never deployed anywhere else.

| | |
|---|---|
| Server | `bible.exchange`, SSH port 22, user `luke1915` (key auth only) |
| App dir | `~/notes` (git working copy) |
| Web root | `~/public_html` (**not** in git; `index.php` there is a hand-edited front controller pointing at `../notes`) |
| Pulls from | `https://github.com/bibleexchange/notes.git` (public, so no key needed on the server) |
| Server-only files | `~/notes/.env`, `~/notes/vendor/`, `~/notes/storage/*`, `~/notes/public/uploads/`, `~/public_html/*` |

## One-time setup

### 1. Let this machine SSH in
In cPanel → **SSH Access** → **Manage SSH Keys** → **Import Key**, paste the contents of
`~/.ssh/id_ed25519.pub` from your workstation, then **Manage → Authorize**. Test it:

```bash
ssh bible-exchange-old 'echo ok; git --version; php -v | head -1'
```

(`bible-exchange-old` is an alias in `~/.ssh/config` → `luke1915@bible.exchange`.)

### 2. Back up, then put `~/notes` under git without touching any files
```bash
cd ~
tar -czf ~/notes-pre-git-$(date +%F).tar.gz --exclude=notes/vendor --exclude=notes/storage/uploads notes
cd ~/notes
git init
git checkout -b main                 # harmless if already on main
git remote add origin https://github.com/bibleexchange/notes.git
git fetch origin main
git reset --mixed origin/main        # adopt history; working files unchanged
git status --short --untracked-files=no
```

Expected differences, and what to do about them:
- `M .env.example`: the repo copy has its credentials scrubbed. Accept it with `git checkout -- .env.example`.
- `D public/bible/...`: the live copy lives in `~/public_html/bible`. Restoring it here is harmless: `git checkout -- public/bible`.
- Anything else means production changed after the 2026-11-03 backup. Copy those files back to your workstation, commit them to GitHub, then re-run the status check.

The goal is for `git status --short --untracked-files=no` to print **nothing**.

### 3. Make the deploy script executable
```bash
chmod +x ~/notes/scripts/deploy.sh
```

## Every deploy
1. Commit and push to `main` locally.
2. Run:
   ```bash
   ssh bible-exchange-old '~/notes/scripts/deploy.sh'
   ```

The script:
- refuses to run if files were hand-edited on the server;
- fast-forwards to `origin/main`;
- runs `composer install` only if `composer.lock` changed;
- **does not run migrations** unless you pass `--migrate` (back up the DB first);
- clears the Laravel caches.

Set `PHP=/path/to/php` if the default CLI `php` isn't the version the site runs on.

## Server history (2026-11-28)
- `~/notes` was put under git, tracking `bibleexchange/notes` `main`. The pre-git backup is `~/notes-pre-git-2026-11-28.tar.gz`, and `core.fileMode=false` is set.
- The old home-directory monorepo (`~/.git`, remote `sgrjr/deliverance-center`, last commit 2022-10-16, which also tracked `notes/`) was retired by renaming it to `~/.git-monorepo-retired-2026-11-28`. To undo, rename it back.
- The other sites on this account (rupkeep, derocher.me, dogwoodchurch.us, and others, plus the `~/public_html` repo `bibleexchange/public_html`) are abandoned. Their code is preserved in the 2026-11-03 backup only. They're out of scope.

## Rules
- **No hand edits on the server.** Every change goes through GitHub.
- Changes to `~/public_html` (`.htaccess`, `index.php`) are outside git. Record them in this file when you make them.
- Keep changes to this server minimal. It's being retired.
