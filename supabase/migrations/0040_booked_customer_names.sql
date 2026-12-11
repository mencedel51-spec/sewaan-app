-- SEWAAN — Migrasi 0040: nama pelanggan untuk mitra (perbaikan).
--
-- Akar masalah nama generik "Pelanggan": aplikasi membaca
-- customer_profiles.full_name, padahal kolom itu tidak pernah ada
-- (nama ada di users.full_name) — query selalu gagal dan layar
-- jatuh ke pengganti generik.
--
-- Perbaikan sempit mengikuti pola 0029: RPC SECURITY DEFINER yang
-- hanya mengembalikan id + nama, dan hanya untuk pelanggan yang
-- punya pesanan dengan mitra pemanggil (atau diri sendiri/admin).
-- Nomor HP tidak ikut terbuka.

create or replace function public.booked_customer_names(
  p_customer_ids uuid[]
) returns table (user_id uuid, full_name text)
  language sql stable security definer set search_path = public
as $$
  select u.id, u.full_name
  from public.users u
  where u.id = any (p_customer_ids)
    and (
      u.id = auth.uid()
      or exists (
        select 1 from public.users a
        where a.id = auth.uid() and a.role = 'admin'
      )
      or exists (
        select 1
        from public.bookings b
        join public.partner_profiles pp on pp.id = b.partner_id
        where b.customer_id = u.id
          and pp.user_id = auth.uid()
      )
    );
$$;

grant execute on function public.booked_customer_names(uuid[])
  to authenticated;
