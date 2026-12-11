-- SEWAAN — Migrasi 0043: pemberitahuan pembaruan aplikasi
-- (perintah Riki 12 Des 2026 00:00 WIB).
--
-- Versi terbaru per aplikasi disimpan di platform_settings dan
-- bisa diubah admin tanpa APK baru. Baseline build 2 = APK yang
-- beredar saat fitur ini rilis, jadi tidak ada pengingat palsu;
-- pengingat pertama muncul pada rilis berikutnya (admin menaikkan
-- angka build di Admin Dashboard -> Pembaruan Aplikasi).
-- app_update_mandatory=1: pengingat tidak bisa ditutup (tetap ada
-- penjelasan + tombol unduh; aplikasi tidak dikunci total).

insert into public.platform_settings (key, value, description)
values
  ('app_update_consumer_build', '2',
   'Build terbaru SEWAAN (konsumen)'),
  ('app_update_partner_build', '2',
   'Build terbaru SEWAAN MITRA'),
  ('app_update_mandatory', '0',
   '1 = pembaruan wajib (pengingat tidak bisa ditutup)'),
  ('app_update_message',
   'Versi baru SEWAAN sudah tersedia. Unduh supaya tetap dapat '
   'fitur dan perbaikan terbaru.',
   'Pesan pengingat pembaruan aplikasi')
on conflict (key) do nothing;
