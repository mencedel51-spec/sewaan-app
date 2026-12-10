-- 0014_booking_quantity_and_transfer_claim.sql
-- (1) bookings.quantity: jumlah atau durasi yang dipesan.
--     Satuan mengikuti layanan: per jam, per kg, per hari,
--     per pekerjaan, per unit, per orang, per perjalanan.
--     Nilai lama otomatis 1 (default), sehingga total pesanan
--     lama (mis. SWN-20261209-0001/0002 Rp75.000) tidak berubah.
--     Aplikasi menghitung service_price sama dengan harga satuan
--     dikali quantity, dan total_price tetap sama dengan
--     service_price ditambah service_fee, sesuai constraint
--     amounts_consistent di 0001.
-- (2) payments.transfer_claimed_at: waktu pelanggan menekan
--     Saya Sudah Transfer. Dicatat oleh
--     PaymentRepository.markTransferred; status pembayaran tetap
--     unpaid sampai admin mengonfirmasi manual.

alter table public.bookings add column if not exists quantity integer not null default 1;
alter table public.payments add column if not exists transfer_claimed_at timestamptz;
