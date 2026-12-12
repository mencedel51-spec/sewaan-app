-- SEWAAN — Migrasi 0049: Laundry Antar Jemput v1
-- (perintah Riki 12 Des 2026 17:24 WIB, SOP terkunci).
--
-- Pelanggan memilih mitra laundry sendiri. Kurir sama jemput +
-- antar balik satu paket, upah cair per tugas. Status:
-- menunggu_kurir -> dijemput -> ditimbang -> dicuci ->
-- disetrika -> siap_diantar -> diantar_kembali -> selesai.
-- Foto wajib di tiap serah terima. Label anti tertukar =
-- kode pesanan. Berat minimum 2 kg (server). Ongkos antar
-- jemput patokan admin (platform_settings), dibayar di muka
-- (dicatat lunas per tugas oleh admin/kurir konfirmasi tunai
-- disederhanakan: admin menandai cair).

insert into public.platform_settings (key, value, description)
values
  ('laundry_courier_fee', '10000',
   'Patokan upah antar jemput laundry per tugas (Rp)'),
  ('laundry_min_weight_kg', '2',
   'Berat minimum laundry antar jemput (kg)')
on conflict (key) do nothing;

create table if not exists public.laundry_orders (
  id uuid primary key default gen_random_uuid(),
  order_code text not null unique,
  customer_id uuid not null references public.users(id),
  laundry_partner_id uuid not null
    references public.partner_profiles(id),
  courier_partner_id uuid references public.partner_profiles(id),
  estimated_weight_kg numeric not null check (estimated_weight_kg >= 2),
  actual_weight_kg numeric check (actual_weight_kg > 0),
  perfume text not null default 'Original',
  pickup_slot text not null check (pickup_slot in ('pagi', 'sore')),
  pickup_date date not null,
  address_snapshot text not null,
  landmark text,
  price_per_kg int not null check (price_per_kg >= 0),
  courier_fee int not null check (courier_fee >= 0),
  laundry_amount int,
  payment_method text not null default 'cash'
    check (payment_method in ('cash', 'qris')),
  status text not null default 'menunggu_kurir' check (status in (
    'menunggu_kurir', 'dijemput', 'ditimbang', 'dicuci',
    'disetrika', 'siap_diantar', 'diantar_kembali', 'selesai',
    'batal')),
  pickup_photo_url text,
  scale_photo_url text,
  clothes_photo_url text,
  clean_photo_url text,
  handover_photo_url text,
  courier_pickup_done_at timestamptz,
  courier_pickup_paid_at timestamptz,
  courier_return_done_at timestamptz,
  courier_return_paid_at timestamptz,
  courier_forfeit_note text,
  customer_confirmed_at timestamptz,
  laundry_paid_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.laundry_orders enable row level security;

drop policy if exists laundry_select on public.laundry_orders;
create policy laundry_select on public.laundry_orders
  for select using (
    customer_id = auth.uid()
    or laundry_partner_id in (
      select id from public.partner_profiles where user_id = auth.uid())
    or courier_partner_id in (
      select id from public.partner_profiles where user_id = auth.uid())
    or status = 'menunggu_kurir'
    or exists (select 1 from public.users
               where id = auth.uid() and role = 'admin')
  );

drop policy if exists laundry_insert on public.laundry_orders;
create policy laundry_insert on public.laundry_orders
  for insert with check (customer_id = auth.uid());

-- Kode + label anti tertukar + patokan kurir dari server.
create or replace function public.laundry_before_insert()
returns trigger
  language plpgsql
  security definer
  set search_path = public
as $$
declare
  v_fee int;
  v_min numeric;
begin
  select value::int into v_fee from public.platform_settings
  where key = 'laundry_courier_fee';
  new.courier_fee := coalesce(v_fee, 10000);
  select value::numeric into v_min from public.platform_settings
  where key = 'laundry_min_weight_kg';
  if new.estimated_weight_kg < coalesce(v_min, 2) then
    raise exception 'Berat minimum laundry antar jemput % kg.', coalesce(v_min, 2);
  end if;
  new.order_code := 'LDY-' || to_char(now(), 'YYYYMMDD') || '-'
    || upper(substr(md5(random()::text || clock_timestamp()::text), 1, 6));
  new.status := 'menunggu_kurir';
  new.courier_partner_id := null;
  return new;
end;
$$;

drop trigger if exists laundry_before_insert on public.laundry_orders;
create trigger laundry_before_insert
  before insert on public.laundry_orders
  for each row execute function public.laundry_before_insert();

create or replace function public.laundry_transition(
  p_order_id uuid,
  p_action text,
  p_photo_url text default null,
  p_actual_weight_kg numeric default null,
  p_note text default null
) returns void
  language plpgsql
  security definer
  set search_path = public
as $$
declare
  v_order public.laundry_orders;
  v_my_partner uuid;
  v_is_admin boolean;
begin
  select * into v_order from public.laundry_orders
  where id = p_order_id for update;
  if not found then raise exception 'Pesanan laundry tidak ditemukan.'; end if;
  select id into v_my_partner from public.partner_profiles
  where user_id = auth.uid();
  v_is_admin := exists (select 1 from public.users
                        where id = auth.uid() and role = 'admin');

  if p_action = 'claim_courier' then
    if v_my_partner is null then
      raise exception 'Hanya mitra yang bisa mengambil tugas kurir.';
    end if;
    if v_order.status <> 'menunggu_kurir'
      or v_order.courier_partner_id is not null then
      raise exception 'Tugas kurir sudah diambil mitra lain.';
    end if;
    if v_my_partner = v_order.laundry_partner_id then
      raise exception 'Mitra laundry tidak bisa jadi kurir pesanannya sendiri.';
    end if;
    update public.laundry_orders
    set courier_partner_id = v_my_partner, updated_at = now()
    where id = p_order_id;

  elsif p_action = 'picked_up' then
    if v_my_partner is distinct from v_order.courier_partner_id then
      raise exception 'Hanya kurir pesanan ini yang bisa menandai dijemput.';
    end if;
    if v_order.status <> 'menunggu_kurir' then
      raise exception 'Status pesanan tidak sesuai.';
    end if;
    if coalesce(p_photo_url, '') = '' then
      raise exception 'Foto kantong dan timbangan wajib diunggah.';
    end if;
    update public.laundry_orders
    set status = 'dijemput', pickup_photo_url = p_photo_url,
        courier_pickup_done_at = now(), updated_at = now()
    where id = p_order_id;

  elsif p_action = 'weighed' then
    if v_my_partner is distinct from v_order.laundry_partner_id then
      raise exception 'Hanya mitra laundry pesanan ini.';
    end if;
    if v_order.status <> 'dijemput' then
      raise exception 'Status pesanan tidak sesuai.';
    end if;
    if coalesce(p_photo_url, '') = '' or p_actual_weight_kg is null
      or p_actual_weight_kg <= 0 then
      raise exception 'Foto timbangan dan berat asli wajib diisi.';
    end if;
    update public.laundry_orders
    set status = 'ditimbang', scale_photo_url = p_photo_url,
        actual_weight_kg = p_actual_weight_kg,
        laundry_amount = round(p_actual_weight_kg * price_per_kg)::int,
        updated_at = now()
    where id = p_order_id;

  elsif p_action in ('washing', 'ironing', 'ready') then
    if v_my_partner is distinct from v_order.laundry_partner_id then
      raise exception 'Hanya mitra laundry pesanan ini.';
    end if;
    if p_action = 'washing' and v_order.status = 'ditimbang' then
      update public.laundry_orders set status = 'dicuci',
        clothes_photo_url = coalesce(p_photo_url, clothes_photo_url),
        updated_at = now() where id = p_order_id;
    elsif p_action = 'ironing' and v_order.status = 'dicuci' then
      update public.laundry_orders set status = 'disetrika',
        updated_at = now() where id = p_order_id;
    elsif p_action = 'ready' and v_order.status = 'disetrika' then
      if coalesce(p_photo_url, '') = '' then
        raise exception 'Foto pakaian bersih berlabel wajib diunggah.';
      end if;
      update public.laundry_orders set status = 'siap_diantar',
        clean_photo_url = p_photo_url, updated_at = now()
      where id = p_order_id;
    else
      raise exception 'Status pesanan tidak sesuai.';
    end if;

  elsif p_action = 'returned' then
    if v_my_partner is distinct from v_order.courier_partner_id then
      raise exception 'Hanya kurir yang sama yang mengantar kembali.';
    end if;
    if v_order.status <> 'siap_diantar' then
      raise exception 'Status pesanan tidak sesuai.';
    end if;
    if coalesce(p_photo_url, '') = '' then
      raise exception 'Foto serah terima pakaian bersih wajib diunggah.';
    end if;
    update public.laundry_orders
    set status = 'diantar_kembali', handover_photo_url = p_photo_url,
        courier_return_done_at = now(), updated_at = now()
    where id = p_order_id;

  elsif p_action = 'customer_confirm' then
    if auth.uid() is distinct from v_order.customer_id then
      raise exception 'Hanya pelanggan pesanan ini.';
    end if;
    if v_order.status <> 'diantar_kembali' then
      raise exception 'Pakaian belum diantar kembali.';
    end if;
    update public.laundry_orders
    set status = 'selesai', customer_confirmed_at = now(),
        updated_at = now()
    where id = p_order_id;

  elsif p_action = 'reject_return' then
    if v_my_partner is distinct from v_order.courier_partner_id then
      raise exception 'Hanya kurir pesanan ini.';
    end if;
    if v_order.status not in ('siap_diantar', 'disetrika', 'dicuci',
                              'ditimbang', 'dijemput') then
      raise exception 'Status pesanan tidak sesuai.';
    end if;
    -- Sakit/motor rusak (note diawali 'darurat:') tanpa sanksi;
    -- tanpa alasan: upah antar balik hangus untuk pengganti.
    update public.laundry_orders
    set courier_partner_id = null,
        courier_forfeit_note = case
          when coalesce(p_note, '') like 'darurat:%' then p_note
          else 'Menolak antar balik tanpa alasan darurat — upah '
               'antar balik hangus untuk kurir pengganti. '
               || coalesce(p_note, '') end,
        status = case when status = 'siap_diantar'
                      then 'siap_diantar' else status end,
        updated_at = now()
    where id = p_order_id;

  elsif p_action = 'claim_return' then
    if v_my_partner is null
      or v_my_partner = v_order.laundry_partner_id then
      raise exception 'Hanya mitra kurir yang bisa mengambil antar balik.';
    end if;
    if v_order.courier_partner_id is not null
      or v_order.status <> 'siap_diantar' then
      raise exception 'Tugas antar balik tidak tersedia.';
    end if;
    update public.laundry_orders
    set courier_partner_id = v_my_partner, updated_at = now()
    where id = p_order_id;

  elsif p_action in ('admin_pay_courier_pickup',
                     'admin_pay_courier_return',
                     'admin_pay_laundry') then
    if not v_is_admin then
      raise exception 'Hanya admin yang bisa menandai cair.';
    end if;
    if p_action = 'admin_pay_courier_pickup' then
      if v_order.courier_pickup_done_at is null
        or v_order.courier_pickup_paid_at is not null then
        raise exception 'Upah jemput belum bisa dicairkan.';
      end if;
      update public.laundry_orders
      set courier_pickup_paid_at = now(), updated_at = now()
      where id = p_order_id;
    elsif p_action = 'admin_pay_courier_return' then
      if v_order.courier_return_done_at is null
        or v_order.courier_return_paid_at is not null then
        raise exception 'Upah antar balik belum bisa dicairkan.';
      end if;
      update public.laundry_orders
      set courier_return_paid_at = now(), updated_at = now()
      where id = p_order_id;
    else
      if v_order.customer_confirmed_at is null
        or v_order.laundry_paid_at is not null then
        raise exception 'Upah laundry cair setelah pelanggan konfirmasi.';
      end if;
      update public.laundry_orders
      set laundry_paid_at = now(), updated_at = now()
      where id = p_order_id;
    end if;
  else
    raise exception 'Aksi tidak dikenal.';
  end if;
end;
$$;

grant execute on function public.laundry_transition(
  uuid, text, text, numeric, text) to authenticated;
