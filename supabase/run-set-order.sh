#!/usr/bin/env bash
# SEWAAN - set the initial Home category order (sort_order) on Supabase Cloud.
# Owner-run only. Asks for the database password, updates sort_order for the
# 11 main categories to the owner's initial order, prints the result, then
# forgets the password. It changes NOTHING else (no other seed data).
#
#   1  Sewa Kebutuhan Harian
#   2  Sewa Rumah Tangga
#   3  Cleaning Service
#   4  Teknisi & Perbaikan
#   5  Otomotif
#   6  Kecantikan
#   7  Pendidikan
#   8  Pengiriman
#   9  Jasa Angkut
#  10  Jasa Profesional
#  11  Sewa Lainnya
#
# Usage:  ./run-set-order.sh
# Requires: psql. Connection: Supabase transaction pooler (port 6543).
# Pooler host and user are embedded below (aws-1-ap-southeast-1.pooler.supabase.com,
# user postgres.<project ref>). Just run the script; no setup is needed.
# Override only if the project moves region: POOLER_HOST=<host> ./run-set-order.sh
set -euo pipefail

PROJECT_REF="sjcshnbazasrauszowqy"
POOLER_HOST="${POOLER_HOST:-aws-1-ap-southeast-1.pooler.supabase.com}"

read -rsp "Database password for postgres: " PGPASSWORD
echo
export PGPASSWORD

psql "host=$POOLER_HOST port=6543 dbname=postgres user=postgres.$PROJECT_REF sslmode=require" \
  -v ON_ERROR_STOP=1 <<'SQL'
update categories set sort_order = 1 where slug = 'kebutuhan-harian';
update categories set sort_order = 2 where slug = 'rumah-tangga';
update categories set sort_order = 3 where slug = 'cleaning-service';
update categories set sort_order = 4 where slug = 'teknisi-perbaikan';
update categories set sort_order = 5 where slug = 'otomotif';
update categories set sort_order = 6 where slug = 'kecantikan';
update categories set sort_order = 7 where slug = 'pendidikan';
update categories set sort_order = 8 where slug = 'pengiriman';
update categories set sort_order = 9 where slug = 'jasa-angkut';
update categories set sort_order = 10 where slug = 'jasa-profesional';
update categories set sort_order = 11 where slug = 'lainnya';
select slug, name, sort_order from categories where parent_id is null order by sort_order;
SQL

unset PGPASSWORD
echo "Done. sort_order is now the owner's initial order (see the table above)."
