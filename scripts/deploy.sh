#!/usr/bin/env bash
# Deploy the latest origin/main to the retiring cPanel server.
# Run ON the server:  ~/notes/scripts/deploy.sh [--migrate]
# Env: PHP (default: php), COMPOSER (default: ~/composer.phar)
set -euo pipefail

cd "$(dirname "$0")/.."
PHP="${PHP:-php}"
COMPOSER="${COMPOSER:-$HOME/composer.phar}"
MIGRATE=0
[ "${1:-}" = "--migrate" ] && MIGRATE=1

# Never deploy over hand edits made on the server; they must go through git.
if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
  echo "Refusing to deploy: tracked files were changed on the server:" >&2
  git status --short --untracked-files=no >&2
  echo "Commit them via GitHub (or discard with: git checkout -- <file>) first." >&2
  exit 1
fi

before="$(git rev-parse HEAD)"
git fetch --quiet origin main
git merge --ff-only origin/main
after="$(git rev-parse HEAD)"

if [ "$before" = "$after" ]; then
  echo "Already up to date at $(git log --oneline -1)"
  exit 0
fi

changed="$(git diff --name-only "$before" "$after")"
echo "Deploying $(git rev-parse --short "$before") -> $(git rev-parse --short "$after"):"
git log --oneline "$before..$after"

if grep -qE '^composer\.(json|lock)$' <<<"$changed"; then
  echo "composer.lock changed: installing dependencies"
  "$PHP" "$COMPOSER" install --no-dev --no-interaction --optimize-autoloader
fi

if grep -q '^database/migrations/' <<<"$changed"; then
  if [ "$MIGRATE" = 1 ]; then
    "$PHP" artisan migrate --force
  else
    echo "WARNING: new migrations arrived but were NOT run. Back up the DB, then rerun with --migrate." >&2
    "$PHP" artisan migrate:status | tail -n 20 || true
  fi
fi

"$PHP" artisan cache:clear
"$PHP" artisan config:clear
"$PHP" artisan view:clear

echo "Done: $(git log --oneline -1)"
