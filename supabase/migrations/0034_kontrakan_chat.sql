-- ============================================================================
-- SEWAAN - Migrasi 0034: Chat penyewa <-> pemilik per pesanan kontrakan
--
-- Tambahan ronde Phase 37 (Riki 11 Des 2026 17:10 WIB: "Fitur itu untuk
-- semua kategori kan? Termasuk sewa kontrakan?"). Kategori jasa sudah
-- tercakup tombol Chat Pelanggan; Kontrakan belum — layarnya terpisah
-- dan belum ada chat antara penyewa dan pemilik, padahal koordinasi
-- survei butuh chat.
--
-- Perubahan:
--   1. Kolom conversations.kontrakan_order_id (FK ke kontrakan_orders,
--      SET NULL bila order dihapus — sama seperti booking_id).
--   2. Indeks unik: satu thread kind 'partner' per penyewa+pemilik
--      untuk tiap pesanan kontrakan.
--   3. Indeks unik "tanpa booking" (0009) dibuat ulang dengan syarat
--      kontrakan_order_id IS NULL juga — tanpa ini thread kontrakan
--      (booking_id NULL) bertabrakan dengan chat dari kartu mitra
--      untuk pasangan penyewa+pemilik yang sama. Indeks lama lebih
--      ketat, jadi tidak mungkin ada duplikat yang menggagalkan
--      pembuatan ulang.
--   4. Kebijakan insert conversations diperluas lagi (menggantikan
--      versi 0033, klausul booking 0033 dipertahankan persis):
--      PEMILIK boleh membuat thread kind 'partner' hanya untuk
--      pesanan kontrakan miliknya, ke penyewa pesanan itu. Penyewa
--      sudah tercakup klausul dasar (customer_id = auth.uid()).
--
-- URUTAN: terapkan SETELAH 0033. Script run-push-0034.sh menerapkan
-- 0033 dulu lalu 0034, jadi satu perintah cukup dan aman diulang.
-- JANGAN edit migrasi 0001-0033. Satu transaksi; tanpa BEGIN/COMMIT.
-- ============================================================================

alter table public.conversations
  add column if not exists kontrakan_order_id uuid
    references public.kontrakan_orders (id) on delete set null;

comment on column public.conversations.kontrakan_order_id is
  'Pesanan kontrakan yang diikat thread ini (chat penyewa-pemilik, migrasi 0034). NULL untuk chat jasa/bantuan.';

create unique index if not exists conversations_partner_one_per_kontrakan_order
  on public.conversations (customer_id, partner_id, kontrakan_order_id)
  where kind = 'partner' and kontrakan_order_id is not null;

drop index if exists conversations_partner_one_without_booking;
create unique index conversations_partner_one_without_booking
  on public.conversations (customer_id, partner_id)
  where kind = 'partner' and booking_id is null and kontrakan_order_id is null;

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
    or (
      kind = 'partner'
      and partner_id = auth.uid()
      and kontrakan_order_id is not null
      and exists (
        select 1
        from public.kontrakan_orders o
        join public.kontrakan_listings l on l.id = o.listing_id
        join public.partner_profiles pp on pp.id = l.owner_id
        where o.id = conversations.kontrakan_order_id
          and o.renter_id = conversations.customer_id
          and pp.user_id = auth.uid()
      )
    )
  );
