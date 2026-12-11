-- ============================================================================
-- SEWAAN - Migrasi 0035: Penjadwalan survei Kontrakan
--
-- Perintah Riki 11 Des 2026 17:11 WIB: "Buatkan juga fitur jadwal
-- survey mereka". Penyewa mengusulkan tanggal+jam survei, pemilik
-- menyetujui atau mengusulkan jadwal lain, bolak-balik sampai sepakat.
--
-- Kolom baru di kontrakan_orders:
--   survey_proposed_at  : waktu survei yang sedang diusulkan
--   survey_proposed_by  : users.id pengusul (penyewa atau pemilik)
--   survey_agreed_at    : waktu survei yang sudah disepakati kedua pihak
-- Keadaan diturunkan: agreed terisi = disepakati; proposed terisi =
-- menunggu pihak lain; keduanya kosong = belum ada usulan.
--
-- kontrakan_orders TIDAK punya kebijakan UPDATE (status hanya lewat
-- kontrakan_transition). Jadwal survei memakai pola yang sama: RPC
-- kontrakan_survey_schedule() SECURITY DEFINER adalah satu-satunya
-- jalan mengubah ketiga kolom ini. Validasi di RPC:
--   - pemanggil (auth.uid()) harus penyewa ATAU pemilik pesanan itu
--   - alur pesanan harus 'survey'
--   - status masih berjalan: menunggu_bayar / menunggu_konfirmasi /
--     menunggu_survei (sesudah deal jadwal tidak diubah lagi)
--   - usulan: waktu di masa depan, paling cepat besok, paling lambat
--     14 hari, jam 08.00-17.00 WIB (jam survei masuk akal)
--   - setuju: hanya pihak yang BUKAN pengusul, dan ada usulan berjalan
--   - usulan baru mengosongkan kesepakatan lama
--
-- Terapkan SETELAH 0033+0034. run-push-0035.sh menerapkan ketiganya
-- berurutan (satu perintah, aman diulang). JANGAN edit migrasi lama.
-- Satu transaksi; tanpa BEGIN/COMMIT di file ini.
-- ============================================================================

alter table public.kontrakan_orders
  add column if not exists survey_proposed_at timestamptz,
  add column if not exists survey_proposed_by uuid references public.users (id),
  add column if not exists survey_agreed_at timestamptz;

comment on column public.kontrakan_orders.survey_proposed_at is
  'Usulan waktu survei yang sedang menunggu persetujuan pihak lain (migrasi 0035).';
comment on column public.kontrakan_orders.survey_proposed_by is
  'users.id pengusul jadwal survei terakhir (penyewa atau pemilik).';
comment on column public.kontrakan_orders.survey_agreed_at is
  'Waktu survei yang sudah disepakati penyewa dan pemilik.';

create or replace function public.kontrakan_survey_schedule(
  p_order_id uuid,
  p_action text,
  p_at timestamptz default null
) returns void
  language plpgsql
  security definer
  set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_order public.kontrakan_orders%rowtype;
  v_owner_user_id uuid;
  v_local timestamp;
begin
  if v_uid is null then
    raise exception 'Anda belum login.';
  end if;
  if p_action not in ('propose', 'approve') then
    raise exception 'Aksi jadwal survei tidak dikenal.';
  end if;

  select * into v_order
    from public.kontrakan_orders
   where id = p_order_id
   for update;
  if not found then
    raise exception 'Pesanan kontrakan tidak ditemukan.';
  end if;

  select pp.user_id into v_owner_user_id
    from public.kontrakan_listings l
    join public.partner_profiles pp on pp.id = l.owner_id
   where l.id = v_order.listing_id;

  if v_uid <> v_order.renter_id and v_uid <> v_owner_user_id then
    raise exception 'Pesanan kontrakan ini bukan pesanan Anda.';
  end if;
  if v_order.flow <> 'survey' then
    raise exception 'Pesanan ini alur bayar langsung, tanpa survei.';
  end if;
  if v_order.status not in (
    'menunggu_bayar', 'menunggu_konfirmasi', 'menunggu_survei'
  ) then
    raise exception 'Jadwal survei tidak bisa diubah pada status ini.';
  end if;

  if p_action = 'propose' then
    if p_at is null then
      raise exception 'Pilih tanggal dan jam survei dulu.';
    end if;
    v_local := p_at at time zone 'Asia/Jakarta';
    if p_at <= now() then
      raise exception 'Jadwal survei harus di masa depan.';
    end if;
    if v_local::date < (now() at time zone 'Asia/Jakarta')::date + 1 then
      raise exception 'Survei paling cepat besok.';
    end if;
    if v_local::date > (now() at time zone 'Asia/Jakarta')::date + 14 then
      raise exception 'Survei paling lambat 14 hari ke depan.';
    end if;
    if extract(hour from v_local) < 8 or extract(hour from v_local) > 17
       or (extract(hour from v_local) = 17 and extract(minute from v_local) > 0) then
      raise exception 'Jam survei antara 08.00 sampai 17.00.';
    end if;
    update public.kontrakan_orders
       set survey_proposed_at = p_at,
           survey_proposed_by = v_uid,
           survey_agreed_at = null,
           updated_at = now()
     where id = p_order_id;
  else
    -- approve: hanya pihak yang bukan pengusul.
    if v_order.survey_proposed_at is null then
      raise exception 'Belum ada usulan jadwal survei.';
    end if;
    if v_order.survey_proposed_by = v_uid then
      raise exception 'Usulan Anda sendiri menunggu persetujuan pihak lain.';
    end if;
    update public.kontrakan_orders
       set survey_agreed_at = survey_proposed_at,
           updated_at = now()
     where id = p_order_id;
  end if;
end;
$$;

revoke all on function public.kontrakan_survey_schedule(uuid, text, timestamptz) from public;
grant execute on function public.kontrakan_survey_schedule(uuid, text, timestamptz) to authenticated;
