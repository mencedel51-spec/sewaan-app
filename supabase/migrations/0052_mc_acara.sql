-- SEWAAN — Migrasi 0052: Setrika diganti MC Acara
-- (perintah Riki 12 Des 2026 19:47 WIB).
--
-- Layanan Setrika (slug setrika) diganti nama menjadi
-- 'MC Acara' (pembawa acara hajatan dan acara warga), slug
-- mc-acara, unit per acara, patokan awal Rp300.000 per acara
-- (bisa diubah admin; tarif bayar = tarif mitra). Baris layanan
-- yang sama diubah (id tetap), jadi pesanan lama dan layanan
-- mitra yang menunjuk id ini tidak rusak. Kategori tetap
-- kategori layanan itu sekarang (Rumah Tangga) supaya tidak
-- memutus tautan kategori; admin bisa memindah bila mau.

update public.services
set name = 'MC Acara',
    slug = 'mc-acara',
    description = 'Pembawa acara (MC) untuk hajatan, pengajian, '
      || 'dan acara warga — memandu acara dari awal sampai selesai.',
    unit = 'per acara',
    base_price = 300000,
    is_active = true
where slug = 'setrika'
  and not exists (
    select 1 from public.services s2
    where s2.slug = 'mc-acara'
      and s2.category_id = services.category_id
      and s2.id <> services.id
  );
