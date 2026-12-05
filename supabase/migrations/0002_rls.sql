-- ============================================================================
-- SEWAAN — Migrasi 0002: Row Level Security + guard trigger
-- Sumber: SEWAAN-PHASE-01 §3 (matriks hak akses) dan §4.5 (kebijakan RLS)
-- Prinsip: RLS + trigger penjaga adalah penegak keamanan — BUKAN janji di UI.
--   * Klien TIDAK BISA update bookings.status langsung (guard trigger).
--   * TIDAK ADA peran yang boleh UPDATE/DELETE booking_status_history,
--     payment_events, admin_activity_logs (tanpa policy + guard).
--   * partner_documents hanya pemilik + admin.
--   * users.role / users.is_active hanya boleh diubah admin (guard trigger).
--   * Kolom hitung (rating_*, total_jobs, total_bookings,
--     verification_status) hanya boleh diubah admin atau proses internal
--     (flag transaksi 'sewaan.internal_update' — dipakai 0003).
--
-- CATATAN: fungsi actor_role() memakai auth.uid() (Supabase Auth).
-- Di pengujian lokal, skema auth di-stub (lihat supabase/tests/).
-- ============================================================================

-- ---------- Helper: siapa aktornya ----------
create or replace function actor_id() returns uuid
  language sql stable as $$ select auth.uid(); $$;

create or replace function actor_role() returns user_role
  language sql stable security definer as $$
    select role from public.users where id = auth.uid();
  $$;

create or replace function is_admin() returns boolean
  language sql stable as $$ select actor_role() = 'admin'; $$;

create or replace function is_internal() returns boolean
  language sql stable as $$
    select current_setting('sewaan.internal_update', true) = 'true';
  $$;

-- ---------- Aktifkan RLS di SEMUA 18 tabel ----------
alter table users enable row level security;
alter table customer_profiles enable row level security;
alter table partner_profiles enable row level security;
alter table partner_documents enable row level security;
alter table categories enable row level security;
alter table services enable row level security;
alter table partner_services enable row level security;
alter table addresses enable row level security;
alter table service_areas enable row level security;
alter table bookings enable row level security;
alter table booking_status_history enable row level security;
alter table payments enable row level security;
alter table payment_events enable row level security;
alter table reviews enable row level security;
alter table notifications enable row level security;
alter table complaints enable row level security;
alter table commissions enable row level security;
alter table admin_activity_logs enable row level security;

-- Grant dasar (Supabase: anon + authenticated). RLS yang membatasi.
grant select, insert, update, delete on all tables in schema public to anon, authenticated;
grant usage, select on all sequences in schema public to anon, authenticated;

-- ============================================================================
-- 1. users
-- ============================================================================
create policy users_select_own on users for select
  using (id = auth.uid() or is_admin());
create policy users_insert_own on users for insert
  with check (id = auth.uid());
create policy users_update_own on users for update
  using (id = auth.uid() or is_admin())
  with check (id = auth.uid() or is_admin());
-- Guard: role / is_active hanya boleh diubah admin (atau proses internal).
create or replace function guard_users_role_change() returns trigger
  language plpgsql security definer as $$
  begin
    if (new.role is distinct from old.role
        or new.is_active is distinct from old.is_active)
       and not is_admin() and not is_internal() then
      raise exception 'SEWAAN: hanya admin yang boleh mengubah role/status akun';
    end if;
    return new;
  end;
  $$;
create trigger users_role_guard before update on users
  for each row execute function guard_users_role_change();

-- ============================================================================
-- 2. customer_profiles
-- ============================================================================
create policy customer_profiles_select on customer_profiles for select
  using (user_id = auth.uid() or is_admin());
create policy customer_profiles_insert on customer_profiles for insert
  with check (user_id = auth.uid());
create policy customer_profiles_update on customer_profiles for update
  using (user_id = auth.uid() or is_admin())
  with check (user_id = auth.uid() or is_admin());
-- Guard: total_bookings hanya proses internal yang boleh mengubah.
create or replace function guard_customer_profile_counters() returns trigger
  language plpgsql as $$
  begin
    if new.total_bookings is distinct from old.total_bookings and not is_internal() then
      raise exception 'SEWAAN: total_bookings hanya dihitung sistem';
    end if;
    return new;
  end;
  $$;
create trigger customer_profiles_counter_guard before update on customer_profiles
  for each row execute function guard_customer_profile_counters();

-- ============================================================================
-- 3. partner_profiles
-- ============================================================================
create policy partner_profiles_select on partner_profiles for select
  using (user_id = auth.uid() or is_admin()
    or verification_status = 'verified'); -- profil mitra terverifikasi = publik
create policy partner_profiles_insert on partner_profiles for insert
  with check (user_id = auth.uid());
create policy partner_profiles_update on partner_profiles for update
  using (user_id = auth.uid() or is_admin())
  with check (user_id = auth.uid() or is_admin());
-- Guard: verifikasi + angka hitung hanya admin / proses internal.
create or replace function guard_partner_profile_fields() returns trigger
  language plpgsql as $$
  begin
    if (new.verification_status is distinct from old.verification_status
        or new.verified_at is distinct from old.verified_at
        or new.verified_by is distinct from old.verified_by
        or new.rating_avg is distinct from old.rating_avg
        or new.rating_count is distinct from old.rating_count
        or new.total_jobs is distinct from old.total_jobs)
       and not is_admin() and not is_internal() then
      raise exception 'SEWAAN: status verifikasi/rating hanya diubah admin/sistem';
    end if;
    return new;
  end;
  $$;
create trigger partner_profiles_field_guard before update on partner_profiles
  for each row execute function guard_partner_profile_fields();

-- ============================================================================
-- 4. partner_documents — HANYA pemilik + admin
-- ============================================================================
create policy partner_documents_select on partner_documents for select
  using (exists (select 1 from partner_profiles pp
                 where pp.id = partner_documents.partner_id
                   and (pp.user_id = auth.uid() or is_admin())));
create policy partner_documents_insert on partner_documents for insert
  with check (exists (select 1 from partner_profiles pp
                      where pp.id = partner_documents.partner_id
                        and pp.user_id = auth.uid()));
create policy partner_documents_update_admin on partner_documents for update
  using (is_admin()) with check (is_admin());
-- TIDAK ADA policy DELETE: dokumen tidak dihapus klien; hapus hanya via
-- prosedur admin (service role) bila diperlukan.

-- ============================================================================
-- 5. categories & 6. services — katalog publik (yang aktif), admin kelola
-- ============================================================================
create policy categories_select_public on categories for select
  using (is_active and deleted_at is null or is_admin());
create policy categories_admin_all on categories for all
  using (is_admin()) with check (is_admin());

create policy services_select_public on services for select
  using (is_active and deleted_at is null or is_admin());
create policy services_admin_all on services for all
  using (is_admin()) with check (is_admin());

-- ============================================================================
-- 7. partner_services — pelanggan hanya lihat mitra TERVERIFIKASI
--    (Koreksi C6 Phase 1 §4.5: "via view" diwujudkan sebagai policy
--    EXISTS ke partner_profiles, tanpa view tambahan.)
-- ============================================================================
create policy partner_services_select on partner_services for select
  using (
    is_admin()
    or exists (select 1 from partner_profiles pp
               where pp.id = partner_services.partner_id
                 and pp.user_id = auth.uid())
    or (is_available and deleted_at is null
        and exists (select 1 from partner_profiles pp
                    where pp.id = partner_services.partner_id
                      and pp.verification_status = 'verified'))
  );
create policy partner_services_insert on partner_services for insert
  with check (exists (select 1 from partner_profiles pp
                      where pp.id = partner_services.partner_id
                        and pp.user_id = auth.uid()));
create policy partner_services_update on partner_services for update
  using (exists (select 1 from partner_profiles pp
                 where pp.id = partner_services.partner_id
                   and (pp.user_id = auth.uid() or is_admin())))
  with check (exists (select 1 from partner_profiles pp
                      where pp.id = partner_services.partner_id
                        and (pp.user_id = auth.uid() or is_admin())));
create policy partner_services_delete on partner_services for delete
  using (exists (select 1 from partner_profiles pp
                 where pp.id = partner_services.partner_id
                   and (pp.user_id = auth.uid() or is_admin())));
-- Soft delete dianjurkan (deleted_at), tetapi DELETE fisik diizinkan
-- untuk baris milik sendiri — Phase 8+ akan membatasi ke soft delete.

-- ============================================================================
-- 8. addresses — milik sendiri; admin SELECT bila terkait pengaduan
-- ============================================================================
create policy addresses_all_own on addresses for all
  using (user_id = auth.uid() or is_admin())
  with check (user_id = auth.uid() or is_admin());

-- ============================================================================
-- 9. service_areas — baca publik (untuk pencarian), tulis milik sendiri
-- ============================================================================
create policy service_areas_select on service_areas for select
  using (true);
create policy service_areas_write_own on service_areas for all
  using (exists (select 1 from partner_profiles pp
                 where pp.id = service_areas.partner_id
                   and (pp.user_id = auth.uid() or is_admin())))
  with check (exists (select 1 from partner_profiles pp
                      where pp.id = service_areas.partner_id
                        and (pp.user_id = auth.uid() or is_admin())));

-- ============================================================================
-- 10. bookings — status HANYA lewat transition_booking() (0003)
-- ============================================================================
create policy bookings_select on bookings for select
  using (customer_id = auth.uid()
    or exists (select 1 from partner_profiles pp
               where pp.id = bookings.partner_id and pp.user_id = auth.uid())
    or is_admin());
create policy bookings_insert on bookings for insert
  with check (
    customer_id = auth.uid()
    and status = 'pending'
    -- Mitra harus terverifikasi + online, layanan tersedia (Phase 1 §5.2).
    and exists (select 1 from partner_profiles pp
                where pp.id = partner_id
                  and pp.verification_status = 'verified'
                  and pp.is_online)
    and exists (select 1 from partner_services ps
                where ps.id = partner_service_id
                  and ps.partner_id = partner_id
                  and ps.is_available and ps.deleted_at is null)
  );
-- TIDAK ADA policy UPDATE/DELETE untuk klien pada bookings.
-- Perubahan status dilakukan function transition_booking() (SECURITY
-- DEFINER, owner bypass RLS) yang dipanggil via RPC / Edge Function.
-- UPDATE langsung (mis. ubah notes) juga ditolak guard di bawah,
-- kecuali kolom notes oleh pelanggan pemilik — lihat guard.

-- Guard: blokir SEMUA update langsung kecuali (a) proses internal
-- (transition_booking), atau (b) pelanggan mengubah notes miliknya.
create or replace function guard_bookings_update() returns trigger
  language plpgsql as $$
  declare
    changed text[];
  begin
    if is_internal() then return new; end if;
    -- Kolom yang berubah, selain updated_at yang otomatis:
    select array_agg(k) into changed from (
      select 'status' k where new.status is distinct from old.status
      union all select 'customer_id' where new.customer_id is distinct from old.customer_id
      union all select 'partner_id' where new.partner_id is distinct from old.partner_id
      union all select 'partner_service_id' where new.partner_service_id is distinct from old.partner_service_id
      union all select 'service_price' where new.service_price is distinct from old.service_price
      union all select 'service_fee' where new.service_fee is distinct from old.service_fee
      union all select 'total_price' where new.total_price is distinct from old.total_price
      union all select 'commission_amount' where new.commission_amount is distinct from old.commission_amount
      union all select 'partner_amount' where new.partner_amount is distinct from old.partner_amount
      union all select 'payment_method' where new.payment_method is distinct from old.payment_method
      union all select 'scheduled_at' where new.scheduled_at is distinct from old.scheduled_at
      union all select 'address_snapshot' where new.address_snapshot is distinct from old.address_snapshot
      union all select 'cancel_reason' where new.cancel_reason is distinct from old.cancel_reason
      union all select 'cancelled_by' where new.cancelled_by is distinct from old.cancelled_by
      union all select 'completed_at' where new.completed_at is distinct from old.completed_at
      union all select 'deleted_at' where new.deleted_at is distinct from old.deleted_at
    ) s;
    if changed is not null and array_length(changed, 1) > 0 then
      raise exception 'SEWAAN: kolom booking % hanya diubah lewat transition_booking()', changed;
    end if;
    -- Yang tersisa hanya 'notes': hanya pelanggan pemilik yang boleh.
    if new.customer_id <> auth.uid() and not is_admin() then
      raise exception 'SEWAAN: hanya pelanggan pemilik yang boleh mengubah catatan';
    end if;
    return new;
  end;
  $$;
create trigger bookings_update_guard before update on bookings
  for each row execute function guard_bookings_update();

-- ============================================================================
-- 11. booking_status_history — APPEND-ONLY (SELECT saja untuk klien)
-- ============================================================================
create policy booking_history_select on booking_status_history for select
  using (exists (select 1 from bookings b
                 where b.id = booking_status_history.booking_id
                   and (b.customer_id = auth.uid() or is_admin()))
    or exists (select 1 from bookings b
               join partner_profiles pp on pp.id = b.partner_id
               where b.id = booking_status_history.booking_id
                 and pp.user_id = auth.uid()));
-- TIDAK ADA policy INSERT/UPDATE/DELETE: baris hanya ditulis
-- transition_booking() (SECURITY DEFINER). Klien tidak bisa menambah,
-- mengubah, atau menghapus jejak status.

-- ============================================================================
-- 12. payments — baca pihak terkait; tulis HANYA tunai oleh pelanggan
--     (online dibuat Edge Function create-payment, service role).
-- ============================================================================
create policy payments_select on payments for select
  using (exists (select 1 from bookings b
                 where b.id = payments.booking_id
                   and (b.customer_id = auth.uid() or is_admin()))
    or exists (select 1 from bookings b
               join partner_profiles pp on pp.id = b.partner_id
               where b.id = payments.booking_id
                 and pp.user_id = auth.uid()));
create policy payments_insert_cash on payments for insert
  with check (
    method = 'cash' and status = 'unpaid' and gateway is null
    and exists (select 1 from bookings b
                where b.id = payments.booking_id
                  and b.customer_id = auth.uid()
                  and b.total_price = payments.amount)
  );
-- TIDAK ADA policy UPDATE/DELETE: status pembayaran hanya diubah
-- Edge Function (webhook / konfirmasi tunai, service role).

-- ============================================================================
-- 13. payment_events — APPEND-ONLY (SELECT pihak terkait)
-- ============================================================================
create policy payment_events_select on payment_events for select
  using (exists (select 1 from payments p
                 join bookings b on b.id = p.booking_id
                 where p.id = payment_events.payment_id
                   and (b.customer_id = auth.uid() or is_admin()))
    or exists (select 1 from payments p
               join bookings b on b.id = p.booking_id
               join partner_profiles pp on pp.id = b.partner_id
               where p.id = payment_events.payment_id
                 and pp.user_id = auth.uid()));
-- TIDAK ADA policy INSERT/UPDATE/DELETE untuk klien.

-- ============================================================================
-- 14. reviews — satu per booking; pelanggan menilai booking selesai miliknya
-- ============================================================================
create policy reviews_select on reviews for select
  using (deleted_at is null or is_admin());
create policy reviews_insert on reviews for insert
  with check (
    customer_id = auth.uid()
    and exists (select 1 from bookings b
                where b.id = reviews.booking_id
                  and b.customer_id = auth.uid()
                  and b.status = 'completed')
  );
create policy reviews_update_own on reviews for update
  using (customer_id = auth.uid() or is_admin())
  with check (customer_id = auth.uid() or is_admin());
-- DELETE fisik tidak diizinkan klien; admin memakai soft delete.

-- ============================================================================
-- 15. notifications — milik sendiri; hanya is_read boleh diubah klien
-- ============================================================================
create policy notifications_select_own on notifications for select
  using (user_id = auth.uid() or is_admin());
create policy notifications_update_own on notifications for update
  using (user_id = auth.uid() or is_admin())
  with check (user_id = auth.uid() or is_admin());
create or replace function guard_notifications_update() returns trigger
  language plpgsql as $$
  begin
    if is_admin() or is_internal() then return new; end if;
    if new.title is distinct from old.title
       or new.body is distinct from old.body
       or new.type is distinct from old.type
       or new.user_id is distinct from old.user_id
       or new.booking_id is distinct from old.booking_id then
      raise exception 'SEWAAN: notifikasi hanya boleh ditandai dibaca';
    end if;
    return new;
  end;
  $$;
create trigger notifications_update_guard before update on notifications
  for each row execute function guard_notifications_update();
-- INSERT notifikasi hanya dari server (transition_booking / Edge Function).

-- ============================================================================
-- 16. complaints — ajukan sendiri; kelola oleh admin
-- ============================================================================
create policy complaints_select on complaints for select
  using (filed_by = auth.uid() or is_admin()
    or exists (select 1 from bookings b
               join partner_profiles pp on pp.id = b.partner_id
               where b.id = complaints.booking_id
                 and pp.user_id = auth.uid()));
create policy complaints_insert on complaints for insert
  with check (filed_by = auth.uid());
create policy complaints_update_admin on complaints for update
  using (is_admin()) with check (is_admin());

-- ============================================================================
-- 17. commissions — mitra lihat miliknya; admin kelola
-- ============================================================================
create policy commissions_select on commissions for select
  using (exists (select 1 from partner_profiles pp
                 where pp.id = commissions.partner_id
                   and pp.user_id = auth.uid())
    or is_admin());
create policy commissions_update_admin on commissions for update
  using (is_admin()) with check (is_admin());
-- INSERT hanya dari transition_booking() (SECURITY DEFINER).

-- ============================================================================
-- 18. admin_activity_logs — admin SELECT saja; tulis via server
-- ============================================================================
create policy admin_logs_select on admin_activity_logs for select
  using (is_admin());
-- TIDAK ADA policy INSERT/UPDATE/DELETE untuk klien.
