-- ===========================================================================
-- SEWAAN — Migrasi 0020: Pembayaran QRIS Shopee (Tunai + QRIS)
-- Sumber: Perintah Riki 10 Des 2026 08:58 WIB — pembayaran online = Tunai +
-- QRIS Shopee (merchant "SEWAAN - HOME SERVICE", QR statis). Transfer bank
-- manual dihapus dari checkout (alur klaim/konfirmasi admin untuk pesanan
-- lama tetap dipertahankan).
--
-- Alur QRIS v1 (tanpa konfirmasi otomatis):
--   1. Pelanggan pilih "QRIS" di checkout -> createBooking membuat baris
--      payments (method='qris', gateway='shopee', status='unpaid').
--   2. Halaman QRIS menampilkan kode QR merchant + nominal persis.
--   3. Pelanggan scan QR, bayar, lalu ketuk "Saya Sudah Bayar" ->
--      transfer_claimed_at tercatat (sama seperti klaim transfer manual).
--   4. Admin mengonfirmasi lewat modul Pembayaran (jalur yang sama dengan
--      klaim transfer manual).
--
-- Yang ditambahkan migrasi ini:
--   a. Kebijakan RLS payments_insert_qris: pelanggan boleh INSERT baris
--      QRIS (mirip payments_insert_manual di 0006). Tanpa ini, insert
--      method='qris' ditolak RLS (hanya 'cash' dan 'bank_transfer' yang
--      punya kebijakan insert).
--   b. Kebijakan payments_update_proof diperluas ke method 'qris' supaya
--      pelanggan bisa menandai "Saya Sudah Bayar" (transfer_claimed_at)
--      pada pembayaran QRIS. Sebelumnya hanya 'bank_transfer'.
--      Trigger guard_payments_proof_update (0006) sudah mengizinkan
--      perubahan transfer_claimed_at untuk non-admin, jadi tidak diubah.
--   c. Kunci platform_settings qris_shopee_qr_url (nilai kosong): URL
--      gambar kode QR merchant. Admin mengisinya setelah Riki memberikan
--      gambar QR asli. Aplikasi menampilkan placeholder yang jelas bila
--      kunci ini masih kosong — TIDAK ADA kode QR palsu.
--
-- TIDAK diubah: status pembayaran tetap hanya diubah admin/sistem
-- (tidak ada kebijakan UPDATE status untuk klien). Konfirmasi admin
-- ujung-ke-ujung masih menunggu Edge Function confirm-manual-payment
-- di-deploy (sama seperti klaim transfer manual).
-- ===========================================================================

-- ---------- RLS: pelanggan boleh MEMBUAT payment QRIS Shopee ----------
create policy payments_insert_qris on payments for insert
  with check (
    method = 'qris' and gateway = 'shopee' and status = 'unpaid'
    and exists (select 1 from bookings b
                where b.id = payments.booking_id
                  and b.customer_id = auth.uid()
                  and b.total_price = payments.amount)
  );

-- ---------- RLS: pelanggan boleh menandai sudah bayar (QRIS juga) ----------
drop policy if exists payments_update_proof on public.payments;
create policy payments_update_proof on public.payments for update
  using (method in ('bank_transfer', 'qris') and exists (select 1 from public.bookings b
                 where b.id = payments.booking_id
                   and b.customer_id = auth.uid()))
  with check (method in ('bank_transfer', 'qris') and exists (select 1 from public.bookings b
                      where b.id = payments.booking_id
                        and b.customer_id = auth.uid()));

-- ---------- Slot URL kode QR merchant (diisi admin setelah gambar ada) ----------
insert into platform_settings (key, value, description) values
  ('qris_shopee_qr_url',
   '',
   'URL gambar kode QR QRIS merchant SEWAAN - HOME SERVICE (Shopee). Kosong = kode QR belum dipasang; aplikasi menampilkan placeholder. JANGAN isi dengan kode QR palsu — hanya QR merchant asli dari Riki.')
on conflict (key) do nothing;
