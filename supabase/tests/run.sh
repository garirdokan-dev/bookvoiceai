#!/usr/bin/env bash
# Applies the migration to a throwaway local Postgres (with a minimal stub of
# Supabase's auth/storage schemas) and checks Row Level Security isolation.
# Requires PostgreSQL 15+ binaries (initdb, pg_ctl, psql) on PATH or in PGBIN.
set -euo pipefail
PGBIN="${PGBIN:-$(dirname "$(command -v initdb || echo /usr/lib/postgresql/16/bin/initdb)")}"
DIR="$(mktemp -d)"
PORT="${PGPORT_TEST:-54329}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cleanup() { "$PGBIN/pg_ctl" -D "$DIR/data" stop -m fast >/dev/null 2>&1 || true; rm -rf "$DIR"; }
trap cleanup EXIT

"$PGBIN/initdb" -D "$DIR/data" -U postgres -A trust >/dev/null
"$PGBIN/pg_ctl" -D "$DIR/data" -o "-p $PORT -k $DIR" -l "$DIR/log" start >/dev/null
PSQL=(psql -h "$DIR" -p "$PORT" -U postgres -v ON_ERROR_STOP=1 -q)

"${PSQL[@]}" -f "$ROOT/supabase/tests/00_supabase_stub.sql"
for f in "$ROOT"/supabase/migrations/*.sql; do "${PSQL[@]}" -f "$f" 2>&1 | grep -v NOTICE || true; done
echo "Migration applied. Re-applying to check it is idempotent…"
for f in "$ROOT"/supabase/migrations/*.sql; do "${PSQL[@]}" -f "$f" 2>&1 | grep -v NOTICE || true; done

OUT="$(psql -h "$DIR" -p "$PORT" -U postgres -q -t -f "$ROOT/supabase/tests/10_rls_test.sql" 2>&1 || true)"
echo "$OUT" | sed '/^\s*$/d'
echo "$OUT" | grep -q "bob sees books: 0" && echo "$OUT" | grep -q "bob sees objects: 0" \
  && [ "$(echo "$OUT" | grep -c 'violates row-level security')" -eq 5 ] \
  && echo "✅ RLS isolation checks passed" || { echo "❌ RLS checks failed"; exit 1; }
