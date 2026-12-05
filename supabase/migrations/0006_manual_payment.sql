-- ============================================================================
-- SEWAAN — Migrasi 0006: Pembayaran transfer bank MANUAL
-- Sumber: Perintah Riki (transfer manual) + temuan audit B3 (5 Des 2026).
-- Alur:
--   1. Pelanggan pilih "Transfer Bank" -> aplikasi INSERT payments
--      (method='bank_transfer', gateway='manual', status='unpaid').
--   2. Aplikasi menampilkan instruksi dari platform_settings
--      (key manual_bank_accounts) + jumlah persis + kode booking.
--   3. Pelanggan menandai "Saya sudah transfer" (boleh unggah bukti ke
--      bucket payment_proofs). Status TETAP pending/unpaid.
--   4. ADMIN mengonfirmasi via Edge Function confirm-manual-payment
--      (service role) -> status 'paid' + payment_events.
-- Transfer manual BUKAN pembayaran gateway: tidak ada webhook, tidak
-- ada gateway_ref. Jangan pernah menyebutnya transaksi gateway.
--
-- Rekening tujuan disimpan di platform_settings sebagai JSON CONTOH.
-- JANGAN isi nomor rekening asli di repo — Riki yang mengisinya (K-14)
-- lewat Supabase Dashboard / admin, setelah migrasi ini jalan.
-- ============================================================================

-- ---------- Kolom bukti + konfirmasi di payments ----------
alter table payments
  add column if not exists proof_storage_path text,
  add column if not exists confirmed_by uuid references users(id);

-- ---------- Rekening tujuan (CONTOH — wajib diganti Riki) ----------
insert into platform_settings (key, value, description) values
  ('manual_bank_accounts',
   '[{"bank":"BCA (CONTOH — GANTI)","account_number":"0000000000","holder":"CONTOH NAMA PEMILIK"},{"bank":"BRI (CONTOH — GANTI)","account_number":"1111111111","holder":"CONTOH NAMA PEMILIK"}]',
   'CONTOH SAJA — daftar rekening tujuan transfer manual (JSON). Riki mengisi nomor + nama pemilik ASLI lewat Dashboard/admin (K-14). JANGAN commit nomor rekening asli ke repo.')
on conflict (key) do nothing;

-- ---------- RLS: pelanggan boleh MEMBUAT payment transfer manual ----------
create policy payments_insert_manual on payments for insert
  with check (
    method = 'bank_transfer' and gateway = 'manual' and status = 'unpaid'
    and exists (select 1 from bookings b
                where b.id = payments.booking_id
                  and b.customer_id = auth.uid()
                  and b.total_price = payments.amount)
  );

-- ---------- RLS + guard: pelanggan hanya boleh melampirkan bukti ----------
create policy payments_update_proof on payments for update
  using (exists (select 1 from bookings b
                 where b.id = payments.booking_id
                   and b.customer_id = auth.uid()))
  with check (exists (select 1 from bookings b
                      where b.id = payments.booking_id
                        and b.customer_id = auth.uid()));

create or replace function guard_payments_proof_update() returns trigger
  language plpgsql as $$
  begin
    if is_admin() or is_internal() then return new; end if;
    -- Klien hanya boleh mengubah proof_storage_path, dan hanya saat
    -- status masih unpaid/pending. Status TIDAK BOLEH diubah klien.
    if new.status is distinct from old.status
       or new.amount is distinct from old.amount
       or new.method is distinct from old.method
       or new.gateway is distinct from old.gateway
       or new.gateway_ref is distinct from old.gateway_ref
       or new.paid_at is distinct from old.paid_at
       or new.booking_id is distinct from old.booking_id then
      raise exception 'SEWAAN: status pembayaran hanya diubah admin/sistem';
    end if;
    if old.status not in ('unpaid', 'pending') then
      raise exception 'SEWAAN: bukti hanya bisa dilampirkan sebelum pembayaran dikonfirmasi';
    end if;
    return new;
  end;
  $$;
create trigger payments_proof_guard before update on payments
  for each row execute function guard_payments_proof_update();

-- ---------- Bucket bukti transfer (PRIVAT) ----------
insert into storage.buckets (id, name, public)
values ('payment_proofs', 'payment_proofs', false)
on conflict (id) do nothing;

-- Bukti hanya bisa dilihat pengunggah (pelanggan pemilik) + admin.
create policy "payment_proofs_select" on storage.objects for select
  using (bucket_id = 'payment_proofs'
    and (owner = auth.uid() or exists (
      select 1 from public.users where id = auth.uid() and role = 'admin')));
create policy "payment_proofs_insert" on storage.objects for insert
  with check (bucket_id = 'payment_proofs' and owner = auth.uid());
create policy "payment_proofs_delete" on storage.objects for delete
  using (bucket_id = 'payment_proofs'
    and (owner = auth.uid() or exists (
      select 1 from public.users where id = auth.uid() and role = 'admin')));
