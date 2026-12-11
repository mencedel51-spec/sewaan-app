-- SEWAAN — Migrasi 0037: alur kontrakan baru (keputusan Riki
-- 11 Des 2026 18:34 WIB, dari lapangan: penyewa takut transfer
-- duluan / listing palsu / DP hilang).
--
-- Aturan lama "bayar dulu di aplikasi, tanpa tunai" DILONGGARKAN
-- khusus kontrakan:
--   1. Survei dulu GRATIS, tanpa bayar apa pun. Pesanan jalur
--      survei langsung berstatus menunggu_survei; jadwal survei
--      diatur lewat fitur 0035. Tidak cocok = batal, tidak ada
--      uang bergerak.
--   2. Setelah survei dan cocok (menunggu_pembayaran), penyewa
--      memilih: TUNAI KE ADMIN (admin mengonfirmasi penerimaan)
--      atau QRIS (klaim penyewa + konfirmasi admin).
--   3. Uang ditahan SEWAAN/admin (terbayar_ditahan) sampai serah
--      terima kunci, lalu diteruskan ke pemilik dikurangi biaya
--      layanan bertingkat yang sama (dana_diteruskan, manual).
--   4. Jalur langsung tanpa survei tetap ada (menunggu_bayar ->
--      QRIS/tunai admin -> terbayar_ditahan).
--   5. Sudah bayar tapi deal batal -> refund penuh oleh admin.
--
-- Status lama 'deal' + 'survei_tidak_cocok' dipertahankan di
-- constraint untuk baris lama (sudah terlanjur bayar di alur
-- lama): cocok dari menunggu_survei yang SUDAH bayar langsung ke
-- terbayar_ditahan; tidak cocok yang sudah bayar ke
-- survei_tidak_cocok (refund); pencairan/refund dari 'deal' lama
-- tetap bisa.
--
-- Keamanan sekalian: trigger INSERT memaksa status awal menurut
-- alur dan mengosongkan cap pembayaran (klien tidak bisa membuat
-- pesanan langsung "sudah bayar"), dan kontrakan_transition
-- memakai auth.uid() bila ada (p_actor_id hanya cadangan).

-- Kolom metode pembayaran + status baru.
alter table public.kontrakan_orders
  add column if not exists payment_method text
    check (payment_method in ('tunai_admin', 'qris'));

alter table public.kontrakan_orders
  drop constraint if exists kontrakan_orders_status_check;
alter table public.kontrakan_orders
  add constraint kontrakan_orders_status_check check (status in (
    'menunggu_bayar', 'menunggu_konfirmasi', 'menunggu_survei',
    'menunggu_pembayaran', 'terbayar_ditahan',
    'deal', 'survei_tidak_cocok', 'refund', 'dana_diteruskan', 'batal'
  ));

-- Status awal dipaksa server: survei = langsung menunggu survei
-- (gratis), langsung = menunggu bayar. Cap pembayaran dikosongkan.
create or replace function public.kontrakan_order_initial_status()
  returns trigger
  language plpgsql
as $$
begin
  new.status := case when new.flow = 'survey'
                     then 'menunggu_survei'
                     else 'menunggu_bayar' end;
  new.payment_method := null;
  new.transfer_claimed_at := null;
  new.paid_at := null;
  new.refunded_at := null;
  new.payout_at := null;
  new.payout_note := null;
  return new;
end;
$$;

drop trigger if exists kontrakan_orders_initial_status
  on public.kontrakan_orders;
create trigger kontrakan_orders_initial_status
  before insert on public.kontrakan_orders
  for each row execute function public.kontrakan_order_initial_status();

-- Mesin status baru (menggantikan versi 0022).
create or replace function public.kontrakan_transition(
  p_order_id uuid,
  p_to_status text,
  p_actor_id uuid,
  p_note text default null
) returns void
  language plpgsql
  security definer
  set search_path = public
as $$
declare
  v_order public.kontrakan_orders;
  v_actor uuid;
  v_is_admin boolean;
  v_is_renter boolean;
begin
  select * into v_order
  from public.kontrakan_orders
  where id = p_order_id
  for update;

  if not found then
    raise exception 'Pesanan kontrakan tidak ditemukan.';
  end if;

  -- Pelaku sebenarnya dari token login; p_actor_id hanya cadangan
  -- (klien lama / pemanggilan internal tanpa JWT).
  v_actor := coalesce(auth.uid(), p_actor_id);
  v_is_admin := exists (
    select 1 from public.users
    where id = v_actor and role = 'admin'
  );
  v_is_renter := v_order.renter_id = v_actor;

  if p_to_status = 'menunggu_konfirmasi' then
    -- Penyewa: "Saya Sudah Bayar" via QRIS (dari menunggu bayar /
    -- menunggu pembayaran setelah cocok survei).
    if not v_is_renter
      or v_order.status not in ('menunggu_bayar', 'menunggu_pembayaran') then
      raise exception 'Tidak bisa menandai sudah bayar.';
    end if;
    update public.kontrakan_orders
    set status = 'menunggu_konfirmasi',
        payment_method = 'qris',
        transfer_claimed_at = now(),
        updated_at = now()
    where id = p_order_id;

  elsif p_to_status = 'terbayar_ditahan' then
    -- HANYA admin: QRIS terverifikasi (dari klaim) atau tunai
    -- diterima langsung oleh admin. Uang kini ditahan SEWAAN.
    if not v_is_admin then
      raise exception 'Hanya admin yang bisa mengonfirmasi pembayaran.';
    end if;
    if v_order.status = 'menunggu_konfirmasi' then
      update public.kontrakan_orders
      set status = 'terbayar_ditahan',
          paid_at = now(),
          updated_at = now()
      where id = p_order_id;
    elsif v_order.status in ('menunggu_bayar', 'menunggu_pembayaran') then
      update public.kontrakan_orders
      set status = 'terbayar_ditahan',
          payment_method = 'tunai_admin',
          paid_at = now(),
          updated_at = now()
      where id = p_order_id;
    else
      raise exception 'Pembayaran pesanan ini tidak bisa dikonfirmasi.';
    end if;

  elsif p_to_status = 'menunggu_pembayaran' then
    -- Penyewa: survei cocok, lanjut ke pembayaran. Pesanan lama
    -- yang sudah terlanjur bayar langsung terbayar_ditahan.
    if not v_is_renter or v_order.status <> 'menunggu_survei' then
      raise exception 'Survei belum selesai, belum bisa lanjut bayar.';
    end if;
    update public.kontrakan_orders
    set status = case when v_order.paid_at is not null
                      then 'terbayar_ditahan'
                      else 'menunggu_pembayaran' end,
        updated_at = now()
    where id = p_order_id;

  elsif p_to_status = 'survei_tidak_cocok' then
    -- Penyewa: survei tidak cocok. Belum bayar = batal bersih
    -- (tidak ada uang bergerak); sudah bayar (alur lama) =
    -- menunggu refund penuh.
    if not v_is_renter or v_order.status <> 'menunggu_survei' then
      raise exception 'Survei belum selesai, tidak bisa ditolak.';
    end if;
    update public.kontrakan_orders
    set status = case when v_order.paid_at is not null
                      then 'survei_tidak_cocok'
                      else 'batal' end,
        updated_at = now()
    where id = p_order_id;

  elsif p_to_status = 'batal' then
    -- Penyewa membatalkan sebelum bayar (termasuk sebelum survei).
    if not v_is_renter
      or v_order.status not in (
        'menunggu_bayar', 'menunggu_pembayaran', 'menunggu_survei'
      )
      or v_order.paid_at is not null then
      raise exception 'Pesanan ini tidak bisa dibatalkan.';
    end if;
    update public.kontrakan_orders
    set status = 'batal', updated_at = now()
    where id = p_order_id;

  elsif p_to_status = 'refund' then
    -- Admin: refund PENUH (sudah bayar tapi deal batal / survei
    -- tidak cocok alur lama). Tercatat refunded_at.
    if not v_is_admin
      or v_order.status not in (
        'survei_tidak_cocok', 'terbayar_ditahan', 'deal'
      )
      or v_order.paid_at is null then
      raise exception 'Tidak bisa menandai refund selesai.';
    end if;
    update public.kontrakan_orders
    set status = 'refund',
        refunded_at = now(),
        updated_at = now()
    where id = p_order_id;

  elsif p_to_status = 'dana_diteruskan' then
    -- Admin (Riki) meneruskan dana ke pemilik setelah serah
    -- terima kunci, dipotong biaya layanan. Hanya setelah
    -- terbayar (paid_at terisi).
    if not v_is_admin
      or v_order.status not in ('terbayar_ditahan', 'deal')
      or v_order.paid_at is null then
      raise exception 'Dana hanya bisa diteruskan setelah terbayar.';
    end if;
    update public.kontrakan_orders
    set status = 'dana_diteruskan',
        payout_at = now(),
        payout_note = p_note,
        updated_at = now()
    where id = p_order_id;

  else
    raise exception 'Status tidak dikenal: %', p_to_status;
  end if;
end;
$$;

grant execute on function
  public.kontrakan_transition(uuid, text, uuid, text)
  to authenticated;
