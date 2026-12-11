-- SEWAAN — Migrasi 0036: notifikasi in-app untuk admin saat mitra
-- baru mendaftar (perintah Riki 11 Des 2026 18:17 WIB: "Buat
-- sekalian").
--
-- Sebelumnya pendaftaran mitra menunggu diam di Admin Dashboard ->
-- Verifikasi Mitra tanpa pemberitahuan apa pun di aplikasi.
-- Sekarang: profil mitra baru berstatus 'pending' -> semua admin
-- menerima notifikasi (lonceng + halaman /notifikasi, polling
-- Phase 28). Ketuk notifikasi tipe 'verification' membuka
-- /admin/verifikasi-mitra (sisi aplikasi).
--
-- Aman dari duplikasi liar: trigger hanya AFTER INSERT (update
-- profil tidak memicu), dan partner_profiles.user_id UNIQUE
-- sehingga satu akun hanya bisa mendaftar sekali. Profil yang
-- dibuat langsung terverifikasi (bukan 'pending') tidak memicu.
-- SECURITY DEFINER karena notifications tidak punya kebijakan
-- INSERT untuk klien (hanya fungsi/trigger tepercaya yang menulis).
--
-- Cakupan sesuai permintaan: hanya pendaftaran mitra. Notifikasi
-- pengaduan baru / klaim pembayaran belum dibuat (opsi lanjutan).

create or replace function notify_admins_new_partner() returns trigger
  language plpgsql security definer set search_path = public as $$
begin
  insert into notifications (user_id, booking_id, title, body, type)
  select u.id,
         null,
         'Mitra baru mendaftar',
         new.display_name ||
           ' mendaftar sebagai mitra — menunggu verifikasi KTP.',
         'verification'
    from users u
   where u.role = 'admin'
     and u.id <> new.user_id;
  return new;
end;
$$;

drop trigger if exists partner_profiles_notify_admins on partner_profiles;
create trigger partner_profiles_notify_admins
  after insert on partner_profiles
  for each row
  when (new.verification_status = 'pending')
  execute function notify_admins_new_partner();
