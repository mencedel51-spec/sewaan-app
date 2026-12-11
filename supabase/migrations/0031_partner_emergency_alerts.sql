-- 0031_partner_emergency_alerts.sql
-- Phase 35 (11 Des 2026): Tombol Darurat Mitra
-- (kuncian Riki 9 Des 2026, 08:35 WIB, poin 12).
--
-- Kuncian: mitra dalam situasi tidak aman di lapangan menekan tombol
-- darurat; admin langsung menerima peringatan + lokasi live mitra.
--
-- Perubahan:
--   (a) Tabel baru partner_emergency_alerts: satu baris per
--       peringatan. lat/lng adalah LOKASI SAAT TOMBOL DITEKAN
--       (snapshot dari HP mitra; boleh null bila lokasi tidak bisa
--       didapat — peringatan tanpa lokasi tetap lebih baik daripada
--       tidak ada peringatan). booking_id (nullable) mengaitkan ke
--       pesanan aktif mitra saat itu, supaya admin bisa melihat
--       lokasi live terbaru dari partner_live_locations (0010).
--       status: 'active' sampai admin/mitra menandainya selesai.
--       TIDAK ADA penghapusan — peringatan adalah riwayat audit.
--   (b) RLS: mitra hanya bisa melihat/mengirim/menyelesaikan
--       peringatannya sendiri (lewat partner_profiles.user_id);
--       admin bisa melihat + menyelesaikan semuanya.
--   (c) Trigger AFTER INSERT (SECURITY DEFINER): setiap peringatan
--       baru langsung menulis satu baris notifications untuk
--       SETIAP admin (users.role='admin') lewat notify_user yang
--       sudah ada — jadi admin menerima peringatan lewat kotak
--       masuk + lonceng + polling 30 detik yang sama seperti
--       notifikasi lain (Phase 28). Tanpa FCM: admin yang
--       aplikasinya mati total tidak bisa dibangunkan — batasan
--       yang sama seperti semua notifikasi SEWAAN; selama aplikasi
--       admin terbuka, peringatan muncul dalam 30 detik + badge
--       di Dashboard Admin.
--   (d) TIDAK ada unique index "satu peringatan aktif per mitra":
--       mitra yang mengirim lagi dengan lokasi terbaru harus tetap
--       bisa (aplikasi mencegah duplikat tak sengaja lewat dialog
--       konfirmasi; halaman admin menampilkan semuanya).

create table public.partner_emergency_alerts (
  id uuid primary key default gen_random_uuid(),
  partner_id uuid not null references public.partner_profiles(id)
    on delete cascade,
  booking_id uuid references public.bookings(id) on delete set null,
  lat numeric(10, 7) check (lat is null or (lat between -90 and 90)),
  lng numeric(10, 7) check (lng is null or (lng between -180 and 180)),
  status text not null default 'active'
    check (status in ('active', 'resolved')),
  created_at timestamptz not null default now(),
  resolved_at timestamptz,
  resolved_by uuid references public.users(id) on delete set null,
  resolution_note text
);

create index partner_emergency_alerts_active_idx
  on public.partner_emergency_alerts (status, created_at desc);
create index partner_emergency_alerts_partner_idx
  on public.partner_emergency_alerts (partner_id, created_at desc);

alter table public.partner_emergency_alerts enable row level security;

grant select, insert, update on public.partner_emergency_alerts
  to authenticated;

-- Mitra: hanya barisnya sendiri. Admin: semuanya.
create policy partner_emergency_alerts_select
  on public.partner_emergency_alerts for select
  using (
    public.is_admin()
    or exists (
      select 1 from public.partner_profiles pp
      where pp.id = partner_emergency_alerts.partner_id
        and pp.user_id = auth.uid()
    )
  );

create policy partner_emergency_alerts_insert
  on public.partner_emergency_alerts for insert
  with check (
    exists (
      select 1 from public.partner_profiles pp
      where pp.id = partner_emergency_alerts.partner_id
        and pp.user_id = auth.uid()
    )
  );

create policy partner_emergency_alerts_update
  on public.partner_emergency_alerts for update
  using (
    public.is_admin()
    or exists (
      select 1 from public.partner_profiles pp
      where pp.id = partner_emergency_alerts.partner_id
        and pp.user_id = auth.uid()
    )
  )
  with check (
    public.is_admin()
    or exists (
      select 1 from public.partner_profiles pp
      where pp.id = partner_emergency_alerts.partner_id
        and pp.user_id = auth.uid()
    )
  );

-- (tidak ada policy delete: peringatan tidak pernah dihapus.)

-- Trigger: beri tahu semua admin lewat notifications.
create or replace function public.partner_emergency_alerts_notify_admins()
  returns trigger
  language plpgsql
  security definer
  set search_path = '' as $$
  declare
    v_name text;
    v_body text;
    v_admin_id uuid;
  begin
    select pp.display_name into v_name
      from public.partner_profiles pp
      where pp.id = new.partner_id;
    v_name := coalesce(v_name, 'Mitra');
    v_body := 'Mitra ' || v_name || ' menekan tombol darurat pada '
      || to_char(new.created_at at time zone 'Asia/Jakarta',
                 'DD Mon YYYY HH24:MI')
      || ' WIB.';
    if new.lat is not null and new.lng is not null then
      v_body := v_body || ' Lokasi saat tombol ditekan: '
        || 'https://maps.google.com/?q=' || new.lat::text
        || ',' || new.lng::text;
    else
      v_body := v_body || ' Lokasi tidak diketahui (GPS tidak didapat).';
    end if;
    v_body := v_body
      || ' Buka Peringatan Darurat di Dashboard Admin.';
    for v_admin_id in
      select u.id from public.users u where u.role = 'admin'
    loop
      perform public.notify_user(
        v_admin_id, new.booking_id,
        'DARURAT: Mitra butuh bantuan', v_body, 'emergency'
      );
    end loop;
    return new;
  end;
  $$;

create trigger partner_emergency_alerts_notify_admins
  after insert on public.partner_emergency_alerts
  for each row execute function
    public.partner_emergency_alerts_notify_admins();
