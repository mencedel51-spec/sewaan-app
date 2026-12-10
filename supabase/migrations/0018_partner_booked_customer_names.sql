-- 0018 — Jadwal Hari Ini (mitra): nama pelanggan untuk pesanan mitra.
--
-- Alasan: layar "Jadwal Hari Ini" harus menampilkan nama pelanggan tiap
-- pesanan, tetapi kebijakan RLS lama (`customer_profiles_select`,
-- migrasi 0002) hanya mengizinkan pemilik profil itu sendiri dan admin
-- membaca `customer_profiles`. Mitra yang login tidak bisa membaca nama
-- pelanggannya sendiri, padahal ia butuh nama itu untuk mengerjakan
-- pesanan. Tidak ada kolom/tabel baru yang dibutuhkan: penyaringan
-- jadwal cukup memakai `bookings.partner_id` + `bookings.scheduled_at`
-- yang sudah ada.
--
-- Kebijakan baru ini SEMPIT: mitra hanya boleh SELECT baris
-- `customer_profiles` milik pelanggan yang punya minimal satu pesanan
-- (`bookings`) dengan mitra tersebut (mitra dikenali lewat
-- `partner_profiles.user_id = auth.uid()`). Pelanggan yang tidak pernah
-- memesan ke mitra itu tetap tidak terlihat oleh mitra tersebut, dan
-- kebijakan lama (pemilik + admin) tetap berlaku. Tidak ada perubahan
-- billing/limit.

drop policy if exists "customer_profiles_partner_booked_select"
  on public.customer_profiles;

create policy "customer_profiles_partner_booked_select"
  on public.customer_profiles
  for select
  using (
    exists (
      select 1
      from public.bookings b
      join public.partner_profiles pp on pp.id = b.partner_id
      where b.customer_id = customer_profiles.user_id
        and pp.user_id = auth.uid()
    )
  );
