-- ============================================================================
-- SEWAAN - Migrasi 0019: Chat Bantuan untuk mitra (kind 'support_partner')
--
-- MASALAH: tombol "Butuh Bantuan" (Phase 11) harus membuka Chat Bantuan
-- ke admin dari layar pesanan aktif MITRA juga, bukan hanya pelanggan.
-- Skema chat lama (0009) tidak mengizinkan itu:
--   * kind 'support' WAJIB partner_id NULL (check
--     conversations_support_has_no_partner), dan satu percakapan support
--     per customer_id — mitra bukan pemilik percakapan itu;
--   * RLS chat_messages_insert_participant hanya mengizinkan mitra
--     mengirim dengan sender_role='partner' bila partner_id = auth.uid(),
--     dan partner_id di baris 'support' selalu NULL.
-- Jadi mitra tidak bisa membaca maupun mengirim di percakapan 'support'.
--
-- SOLUSI: jenis percakapan baru 'support_partner' — satu thread Bantuan
-- per mitra, sejajar dengan satu thread 'support' per pelanggan:
--   * customer_id = id pengguna mitra itu sendiri, partner_id = id yang
--     sama, booking_id NULL. Karena customer_id = auth.uid(), kebijakan
--     RLS yang SUDAH ADA (insert/select/update conversations dan
--     insert/select chat_messages) sudah mengizinkan mitra tanpa
--     perubahan kebijakan: mitra mengirim sebagai sender_role='partner'
--     karena partner_id = auth.uid(); admin membaca/membalas lewat
--     is_admin(). TIDAK ada perubahan kebijakan RLS di migrasi ini.
--   * Admin melihat thread ini di daftar Chat Bantuan karena
--     ChatService.listConversations(forAdmin: true) kini menyaring
--     kind IN ('support', 'support_partner') — perubahan kode aplikasi,
--     bukan skema.
--   * Thread ini privat antara mitra dan admin: pelanggan lain tidak
--     bisa melihatnya (bukan peserta), dan pelanggan yang sama UID-nya
--     (satu akun bisa jadi pelanggan sekaligus mitra) tetap punya thread
--     'support'-nya sendiri yang terpisah karena kind berbeda.
--
-- JANGAN edit migrasi 0001-0018. File ini HARUS dijalankan dalam SATU
-- transaksi (mis. `supabase db push`); JANGAN menyematkan BEGIN/COMMIT
-- di file ini.
-- ============================================================================

-- Perluas nilai kind yang diizinkan: tambah 'support_partner'.
-- Nama constraint diverifikasi dari cloud: conversations_kind_check.
alter table public.conversations
  drop constraint if exists conversations_kind_check;
alter table public.conversations
  add constraint conversations_kind_check
    check (kind in ('support', 'partner', 'support_partner'));

comment on table public.conversations is
  'Percakapan chat in-app: support (konsumen-admin), support_partner (mitra-admin), dan partner (konsumen-mitra).';

-- Bantuan mitra: partner_id wajib ada.
alter table public.conversations
  add constraint conversations_support_partner_has_partner
    check (kind <> 'support_partner' or partner_id is not null);

-- Satu percakapan Bantuan per mitra.
create unique index if not exists conversations_support_partner_one_per_partner
  on public.conversations (partner_id)
  where kind = 'support_partner';
