-- 0029_customer_completed_orders_count.sql
-- Phase 32 (11 Des 2026): Info Pelanggan untuk Mitra
-- (kuncian Riki 9 Des 2026, 08:35 WIB).
--
-- Kuncian: sebelum menerima pesanan, mitra melihat nama pelanggan,
-- jumlah pesanan selesai pelanggan itu, dan apakah pelanggan baru —
-- TANPA data pribadi (tanpa nomor HP, email, atau alamat lengkap di
-- luar yang sudah ada di pesanan).
--
-- Masalah yang dipecahkan migrasi ini: kebijakan RLS bookings_select
-- (migrasi 0002) hanya mengizinkan mitra melihat pesanan yang
-- partner_id-nya = mitra itu sendiri. Hitungan langsung dari klien
-- (`select ... where customer_id = X and status = 'completed'`)
-- karena itu hanya menghitung pesanan selesai DENGAN MITRA INI —
-- pelanggan yang sudah 10x selesai dengan mitra lain akan salah
-- tampil sebagai "Pelanggan baru". Itu menyesatkan untuk tujuan
-- fitur ini (menilai apakah pelanggan sudah mapan di SEWAAN atau
-- akun baru — bagian dari anti-pesanan-palsu).
--
-- Perbaikan: RPC public.customer_completed_orders_count(p_customer_id)
-- SECURITY DEFINER — menghitung SEMUA pesanan 'completed' pelanggan
-- itu di SEWAAN, dan mengembalikan SATU angka saja (bukan data
-- pesanan). Guard privasi (prinsip migrasi 0018): hanya yang berhak
-- yang boleh menghitung — mitra yang pernah/sedang punya pesanan
-- dengan pelanggan ini, pelanggan itu sendiri, atau admin. Tanpa
-- guard, sembarang pengguna terautentikasi bisa menghitung pesanan
-- selesai pelanggan mana pun.
--
-- Pola function mengikuti 0027 (plpgsql, security definer,
-- set search_path = '', nama skema ditulis eksplisit).
-- Tidak ada tabel/kolom baru; tidak ada perubahan RLS.

create or replace function public.customer_completed_orders_count(
  p_customer_id uuid
) returns integer
  language plpgsql security definer
  set search_path = '' as $$
  declare
    v_count integer;
  begin
    if auth.uid() is null then
      raise exception 'SEWAAN: harus masuk dulu';
    end if;
    -- Guard: mitra pemilik pesanan dengan pelanggan ini, pelanggan
    -- itu sendiri, atau admin. Selain itu -> tolak (bukan 0, supaya
    -- tidak salah tampil sebagai "Pelanggan baru").
    if not (
      auth.uid() = p_customer_id
      or public.is_admin()
      or exists (
        select 1 from public.bookings b
        where b.customer_id = p_customer_id
          and exists (
            select 1 from public.partner_profiles pp
            where pp.id = b.partner_id and pp.user_id = auth.uid()
          )
      )
    ) then
      raise exception 'SEWAAN: tidak diizinkan melihat info pelanggan ini';
    end if;
    select count(*)::integer into v_count
    from public.bookings
    where customer_id = p_customer_id
      and status = 'completed';
    return v_count;
  end;
$$;

grant execute on function public.customer_completed_orders_count(uuid)
  to authenticated;
