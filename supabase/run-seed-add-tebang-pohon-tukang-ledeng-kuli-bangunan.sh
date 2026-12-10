#!/usr/bin/env bash
# SEWAAN - Run the add Tebang Pohon, Tukang Ledeng and Kuli Bangunan to the service catalog (supabase/seed_add_tebang_pohon_tukang_ledeng_kuli_bangunan.sql) on Supabase Cloud.
# Owner only: it prompts for the database password (hidden) and writes to the cloud DB.
# Pattern follows supabase/run-seed-add-pengasuh-anak.sh (hidden password prompt, unset after).
# The password is never written to a file or a log.
set -euo pipefail

POOLER_HOST="aws-1-ap-southeast-1.pooler.supabase.com"
POOLER_PORT="5432"
DB_USER="postgres.sjcshnbazasrauszowqy"
DB_NAME="postgres"
SEED_FILE="supabase/seed_add_tebang_pohon_tukang_ledeng_kuli_bangunan.sql"

cd "$(dirname "$0")/.."

if [ ! -f "$SEED_FILE" ]; then
  echo "Seed file not found: $SEED_FILE (run from the repo root)" >&2
  exit 1
fi

read -rsp "Supabase database password: " PGPASSWORD
echo

export PGPASSWORD
trap 'unset PGPASSWORD' EXIT

psql "host=$POOLER_HOST port=$POOLER_PORT dbname=$DB_NAME user=$DB_USER sslmode=require" \
  -v ON_ERROR_STOP=1 -f "$SEED_FILE"

unset PGPASSWORD
trap - EXIT

echo "Done. Verify: services should have 21 active rows ( see the comments at the end of $SEED_FILE)."
