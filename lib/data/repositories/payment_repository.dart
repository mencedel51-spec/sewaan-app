// SEWAAN — Repository: pembayaran.
// Metode nyata v1: TUNAI + TRANSFER BANK MANUAL.
// Online (Xendit) = SIMULASI SANDBOX saja — label wajib di UI.
import 'dart:convert';

import '../../core/result.dart';
import '../../core/supabase_client.dart';
import '../models/payment.dart';

class ManualBankAccount {
  final String bank;
  final String accountNumber;
  final String holder;
  const ManualBankAccount({
    required this.bank,
    required this.accountNumber,
    required this.holder,
  });
  factory ManualBankAccount.fromJson(Map<String, dynamic> json) =>
      ManualBankAccount(
        bank: json['bank'] as String,
        accountNumber: json['account_number'] as String,
        holder: json['holder'] as String,
      );
}

class PaymentRepository {
  /// Rekening tujuan transfer manual (dari platform_settings).
  /// Nilai CONTOH sampai Riki mengisi nomor asli (K-14).
  Future<Result<List<ManualBankAccount>>> manualBankAccounts() async {
    try {
      final row = await SewaanSupabase.client
          .from('platform_settings')
          .select('value')
          .eq('key', 'manual_bank_accounts')
          .single();
      final raw = (row['value'] as String?) ?? '[]';
      final decoded = jsonDecode(raw) as List;
      return Result.ok(
        decoded
            .map((e) => ManualBankAccount.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
    } catch (e) {
      return Result.fail(e.toString());
    }
  }

  /// Buat payment transfer manual (status unpaid, gateway manual).
  Future<Result<Payment>> createManualPayment({
    required String bookingId,
    required int amount,
  }) async {
    try {
      final userId = SewaanSupabase.userId;
      if (userId == null) return Result.fail('Anda belum masuk.');
      final existing = await SewaanSupabase.client
          .from('payments')
          .select()
          .eq('booking_id', bookingId)
          .eq('method', 'bank_transfer')
          .maybeSingle();
      if (existing != null) {
        return Result.ok(Payment.fromJson(existing));
      }
      try {
        final row = await SewaanSupabase.client
            .from('payments')
            .insert({
              'booking_id': bookingId,
              'method': 'bank_transfer',
              'gateway': 'manual',
              'status': 'unpaid',
              'amount': amount,
              'currency': 'IDR',
              'idempotency_key': '$bookingId:bank_transfer:1',
            })
            .select()
            .single();
        return Result.ok(Payment.fromJson(row));
      } catch (_) {
        final retry = await SewaanSupabase.client
            .from('payments')
            .select()
            .eq('booking_id', bookingId)
            .eq('method', 'bank_transfer')
            .maybeSingle();
        if (retry != null) {
          return Result.ok(Payment.fromJson(retry));
        }
        rethrow;
      }
    } catch (e) {
      return Result.fail(e.toString());
    }
  }

  /// Pelanggan menandai "Saya sudah transfer" (+ path bukti bila ada).
  /// Status TIDAK berubah di sini — tetap pending sampai admin konfirmasi.
  /// Membuat baris pembayaran tunai untuk pesanan (status 'unpaid').
  ///
  /// Tunai dibayar langsung ke mitra. RLS (payments_insert_cash)
  /// mensyaratkan method 'cash', status 'unpaid', gateway NULL, dan
  /// amount sama dengan total pesanan. Tidak ada kebijakan UPDATE pada
  /// tabel payments, jadi aplikasi TIDAK BISA menandai tunai menjadi
  /// 'paid' sendiri: konfirmasi ke PAID hanya bisa dilakukan oleh
  /// Edge Function confirm-cash-payment (service role), yang masih
  /// DRAFT dan belum di-deploy — pemilik belum menjawab siapa yang
  /// boleh mengonfirmasi, apakah perlu verifikasi admin, bagaimana
  /// bila ada pembayaran tunai ganda, dan apakah konfirmasi boleh
  /// dilakukan sebelum pekerjaan selesai. Sampai jawaban itu ada,
  /// pembayaran tunai tetap 'unpaid' di aplikasi.
  Future<Result<Payment>> createCashPayment({
    required String bookingId,
    required int amount,
  }) async {
    try {
      final userId = SewaanSupabase.userId;
      if (userId == null) return Result.fail('Anda belum masuk.');
      final row = await SewaanSupabase.client
          .from('payments')
          .insert({
            'booking_id': bookingId,
            'method': 'cash',
            'gateway': null,
            'status': 'unpaid',
            'amount': amount,
            'currency': 'IDR',
            'idempotency_key': '$bookingId:cash:1',
          })
          .select()
          .single();
      return Result.ok(Payment.fromJson(row));
    } catch (e) {
      return Result.fail(e.toString());
    }
  }

  Future<Result<void>> markTransferred({
    required String paymentId,
    String? proofStoragePath,
  }) async {
    try {
      final claimedAt = DateTime.now().toUtc().toIso8601String();
      try {
        await SewaanSupabase.client
            .from('payments')
            .update({
              'transfer_claimed_at': claimedAt,
              if (proofStoragePath != null)
                'proof_storage_path': proofStoragePath,
            })
            .eq('id', paymentId);
      } catch (_) {
        if (proofStoragePath == null) {
          rethrow;
        }
        await SewaanSupabase.client
            .from('payments')
            .update({'proof_storage_path': proofStoragePath})
            .eq('id', paymentId);
      }
      return Result.ok(null);
    } catch (e) {
      return Result.fail(e.toString());
    }
  }

  /// Buat pembayaran online SIMULASI (Xendit Sandbox) via Edge Function.
  Future<Result<Map<String, dynamic>>> createSimulatedPayment({
    required String bookingId,
    required String method, // qris | virtual_account | e_wallet
  }) async {
    try {
      final res = await SewaanSupabase.client.functions.invoke(
        'create-payment',
        body: {'booking_id': bookingId, 'method': method},
      );
      final data = res.data as Map<String, dynamic>;
      if (data['error'] != null) return Result.fail(data['error'].toString());
      return Result.ok(data);
    } catch (e) {
      return Result.fail(e.toString());
    }
  }
}
