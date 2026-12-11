-- ============================================================================
-- SEWAAN - Migrasi 0033: Mitra boleh memulai chat pelanggan per pesanan
--
-- Perintah Riki 11 Des 2026 17:09 WIB ("Buatkan sekarang"): tombol
-- "Chat Pelanggan" di detail pesanan mitra. Aturan anti-pesanan-palsu
-- yang terkunci mewajibkan mitra mengonfirmasi via chat in-app sebelum
-- berangkat — itu tidak bisa jalan bila pelanggan tidak chat duluan.
--
-- Masalah: kebijakan insert conversations (migrasi 0009,
-- conversations_insert_owner) hanya mengizinkan customer_id =
-- auth.uid() (atau admin). Mitra yang membuat percakapan kind
-- 'partner' untuk pesanannya sendiri (customer_id = pelanggan) akan
-- DITOLAK RLS.
--
-- Perbaikan: perluas kebijakan insert dengan satu jalur sempit —
-- mitra boleh membuat percakapan kind 'partner' HANYA bila:
--   - partner_id = auth.uid() (dirinya sendiri),
--   - booking_id terisi, dan
--   - pesanan itu memang pesanannya (partner_profiles.user_id =
--     auth.uid()) DAN customer_id cocok dengan pelanggan pesanan itu.
-- Jadi mitra tidak bisa membuat percakapan ke pelanggan sembarangan
-- (anti-spam); hanya ke pelanggan pesanannya sendiri. Membuka
-- percakapan yang sudah ada tidak berubah (kebijakan select peserta
-- dari 0009 sudah mengizinkan mitra). Indeks unik 0009 tetap mencegah
-- thread ganda per pesanan.
--
-- JANGAN edit migrasi 0001-0032. File ini HARUS dijalankan dalam SATU
-- transaksi; JANGAN menyematkan BEGIN/COMMIT di file ini.
-- Terapkan dengan: bash supabase/run-push-0033.sh
-- ============================================================================

drop policy if exists conversations_insert_owner on public.conversations;

create policy conversations_insert_owner
  on public.conversations for insert
  with check (
    customer_id = auth.uid()
    or is_admin()
    or (
      kind = 'partner'
      and partner_id = auth.uid()
      and booking_id is not null
      and exists (
        select 1
        from public.bookings b
        join public.partner_profiles pp on pp.id = b.partner_id
        where b.id = conversations.booking_id
          and b.customer_id = conversations.customer_id
          and pp.user_id = auth.uid()
      )
    )
  );
