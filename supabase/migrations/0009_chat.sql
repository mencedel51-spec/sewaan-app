-- ============================================================================
-- SEWAAN - Migrasi 0009: Chat in-app (Bantuan + mitra)
--
-- SATU sistem chat bersama untuk kedua percakapan:
--   (1) Bantuan: konsumen <-> admin   (kind = 'support')
--   (2) Chat mitra: konsumen <-> mitra (kind = 'partner', MENGGANTIKAN chat
--       WhatsApp; nomor WhatsApp tidak lagi ditampilkan di aplikasi).
--
-- Tabel:
--   conversations: satu baris per percakapan.
--     - kind 'support' : customer_id = konsumen, partner_id NULL.
--     - kind 'partner' : customer_id = konsumen, partner_id = id pengguna
--       (auth.users / public.users.id) milik mitra, BUKAN id partner_profiles.
--       booking_id opsional: chat dari detail pesanan terikat ke satu booking.
--   chat_messages: satu baris per pesan, read_at NULL = belum dibaca lawan
--     bicara (dipakai badge belum dibaca di daftar percakapan dan Admin
--     Dashboard).
--
-- Pengiriman pesan: polling (Timer ~10 detik di aplikasi + refresh saat
-- dibuka/setelah kirim). Realtime Supabase bisa ditambahkan nanti.
--
-- RLS: percakapan/pesan hanya terlihat oleh pesertanya
-- (customer_id = auth.uid() OR partner_id = auth.uid() OR is_admin()).
-- Admin melihat semua percakapan 'support' (dan boleh membaca/membalasnya);
-- admin juga bisa melihat percakapan 'partner' (pengawasan), sesuai
-- is_admin() di kebijakan di bawah.
--
-- JANGAN edit migrasi 0001-0008. File ini HARUS dijalankan dalam SATU
-- transaksi (mis. `supabase db push`); JANGAN menyematkan BEGIN/COMMIT
-- di file ini.
--
-- PENTING: file ini BELUM diterapkan ke cloud. Pemilik harus menjalankan
-- `supabase/run-push-0009-chat.sh` (satu perintah, kata sandi database
-- diminta tersembunyi) SEBELUM chat berfungsi di APK.
-- ============================================================================

-- ---------------------------------------------------------------------------
-- Tabel conversations
-- ---------------------------------------------------------------------------
create table if not exists public.conversations (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('support', 'partner')),
  customer_id uuid not null references public.users (id) on delete cascade,
  partner_id uuid references public.users (id) on delete cascade,
  booking_id uuid references public.bookings (id) on delete set null,
  created_at timestamptz not null default now(),
  last_message_at timestamptz,
  constraint conversations_support_has_no_partner
    check (kind <> 'support' or partner_id is null),
  constraint conversations_partner_has_partner
    check (kind <> 'partner' or partner_id is not null)
);

comment on table public.conversations is
  'Percakapan chat in-app: support (konsumen-admin) dan partner (konsumen-mitra).';
comment on column public.conversations.partner_id is
  'Id pengguna (users.id) mitra. Bukan id partner_profiles.';
comment on column public.conversations.last_message_at is
  'Diperbarui otomatis oleh trigger chat_messages_set_last_message_at.';

-- Satu percakapan Bantuan per konsumen.
create unique index if not exists conversations_support_one_per_customer
  on public.conversations (customer_id)
  where kind = 'support';

-- Satu chat mitra per konsumen+mitra untuk tiap booking; satu chat mitra
-- tanpa booking per konsumen+mitra (dari kartu mitra).
create unique index if not exists conversations_partner_one_per_booking
  on public.conversations (customer_id, partner_id, booking_id)
  where kind = 'partner' and booking_id is not null;
create unique index if not exists conversations_partner_one_without_booking
  on public.conversations (customer_id, partner_id)
  where kind = 'partner' and booking_id is null;

create index if not exists conversations_customer_idx
  on public.conversations (customer_id, last_message_at desc);
create index if not exists conversations_partner_idx
  on public.conversations (partner_id, last_message_at desc);
create index if not exists conversations_kind_last_message_idx
  on public.conversations (kind, last_message_at desc);

-- ---------------------------------------------------------------------------
-- Tabel chat_messages
-- ---------------------------------------------------------------------------
create table if not exists public.chat_messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null
    references public.conversations (id) on delete cascade,
  sender_id uuid not null references public.users (id) on delete cascade,
  sender_role text not null check (sender_role in ('customer', 'partner', 'admin')),
  body text not null check (char_length(btrim(body)) > 0 and char_length(body) <= 2000),
  created_at timestamptz not null default now(),
  read_at timestamptz
);

comment on table public.chat_messages is
  'Pesan chat in-app. read_at NULL berarti belum dibaca oleh lawan bicara.';

create index if not exists chat_messages_conversation_idx
  on public.chat_messages (conversation_id, created_at);
create index if not exists chat_messages_unread_idx
  on public.chat_messages (conversation_id, created_at)
  where read_at is null;

-- ---------------------------------------------------------------------------
-- Trigger: last_message_at percakapan ikut pesan terbaru
-- ---------------------------------------------------------------------------
create or replace function public.update_conversation_last_message_at()
returns trigger
language plpgsql
as $$
begin
  update public.conversations
    set last_message_at = new.created_at
    where id = new.conversation_id;
  return new;
end;
$$;

drop trigger if exists chat_messages_set_last_message_at on public.chat_messages;
create trigger chat_messages_set_last_message_at
  after insert on public.chat_messages
  for each row
  execute function public.update_conversation_last_message_at();

-- ---------------------------------------------------------------------------
-- RLS: hanya peserta percakapan (dan admin) yang bisa melihat/mengirim
-- ---------------------------------------------------------------------------
alter table public.conversations enable row level security;
alter table public.chat_messages enable row level security;

-- conversations: baca oleh peserta atau admin.
create policy conversations_select_participants
  on public.conversations for select
  using (
    customer_id = auth.uid()
    or partner_id = auth.uid()
    or is_admin()
  );

-- conversations: dibuat oleh konsumen pemiliknya (atau admin).
create policy conversations_insert_owner
  on public.conversations for insert
  with check (
    customer_id = auth.uid()
    or is_admin()
  );

-- conversations: peserta boleh memperbarui (mis. last_message_at lewat
-- trigger saat pesan masuk); admin juga boleh.
create policy conversations_update_participants
  on public.conversations for update
  using (
    customer_id = auth.uid()
    or partner_id = auth.uid()
    or is_admin()
  );

-- chat_messages: baca oleh peserta percakapan atau admin.
create policy chat_messages_select_participants
  on public.chat_messages for select
  using (
    exists (
      select 1 from public.conversations c
      where c.id = chat_messages.conversation_id
        and (c.customer_id = auth.uid()
          or c.partner_id = auth.uid()
          or is_admin())
    )
  );

-- chat_messages: kirim hanya oleh peserta, dengan peran yang sesuai
-- (konsumen = customer_id, mitra = partner_id, admin = is_admin()).
create policy chat_messages_insert_participant
  on public.chat_messages for insert
  with check (
    sender_id = auth.uid()
    and exists (
      select 1 from public.conversations c
      where c.id = chat_messages.conversation_id
        and (
          (c.customer_id = auth.uid() and chat_messages.sender_role = 'customer')
          or (c.partner_id = auth.uid() and chat_messages.sender_role = 'partner')
          or (is_admin() and chat_messages.sender_role = 'admin')
        )
    )
  );

-- chat_messages: peserta boleh memperbarui (dipakai untuk menandai dibaca:
-- mengisi read_at pada pesan lawan bicara); admin juga boleh.
create policy chat_messages_update_participants
  on public.chat_messages for update
  using (
    exists (
      select 1 from public.conversations c
      where c.id = chat_messages.conversation_id
        and (c.customer_id = auth.uid()
          or c.partner_id = auth.uid()
          or is_admin())
    )
  );

-- Hak akses minimal untuk peran login (chat wajib login; tanpa peran anon).
-- Kebijakan RLS di atas yang menegakkan siapa boleh melihat apa.
grant select, insert, update on public.conversations to authenticated;
grant select, insert, update on public.chat_messages to authenticated;
