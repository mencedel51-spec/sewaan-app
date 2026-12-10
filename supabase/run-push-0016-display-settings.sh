# Per 9 Des 2026 migrasi 0001-0015 sudah ada di cloud, jadi push ini
# menerapkan 0016. Jangan jalankan script seed.
# Migrasi 0016 membuat tabel display_settings (satu baris, id = 1: teks
# banner/tombol, pengumuman, URL gambar banner) + bucket publik
# banner_images. RLS: baca publik, tulis admin saja (role = 'admin' di
# public.users). Jalankan script ini DULU sebelum memasang APK baru --
# tanpa tabel/bucket ini, modul Pengaturan Tampilan di Admin gagal simpan
# dan Beranda memakai teks default dari kode.
set -eu
cd "$(dirname "$0")/.."
PROJECT_REF="sjcshnbazasrauszowqy"
POOLER_HOST="${POOLER_HOST:-aws-1-ap-southeast-1.pooler.supabase.com}"
read -rsp "Database password for postgres: " DB_PASSWORD
echo
ENCODED_PASSWORD="$(python3 -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.argv[1], safe=""))' "$DB_PASSWORD")"
DB_URL="postgres://postgres.${PROJECT_REF}:${ENCODED_PASSWORD}@${POOLER_HOST}:5432/postgres"
supabase db push --yes --db-url "$DB_URL"
unset DB_PASSWORD ENCODED_PASSWORD DB_URL
echo "Done. Tabel display_settings dan bucket banner_images kini ada di cloud; admin bisa mengubah teks banner, pengumuman, dan gambar banner dari Admin Dashboard."
