// SEWAAN — Rekening pencairan mitra + antrean pencairan admin
// (keputusan Riki 11 Des 2026 20:57 WIB, migrasi 0041).
import '../../core/result.dart';
import '../../core/supabase_client.dart';

class PayoutAccount {
  const PayoutAccount({
    required this.partnerProfileId,
    required this.method,
    required this.providerName,
    required this.accountNumber,
    required this.accountName,
  });

  final String partnerProfileId;

  /// 'bank' | 'ewallet'
  final String method;
  final String providerName;
  final String accountNumber;
  final String accountName;

  String get label =>
      '${method == 'bank' ? 'Bank' : 'E-wallet'} $providerName • '
      '$accountNumber • a.n. $accountName';

  factory PayoutAccount.fromJson(Map<String, dynamic> json) =>
      PayoutAccount(
        partnerProfileId: json['partner_profile_id'] as String,
        method: json['method'] as String,
        providerName: json['provider_name'] as String,
        accountNumber: json['account_number'] as String,
        accountName: json['account_name'] as String,
      );
}

/// Validasi formulir rekening pencairan (murni, teruji).
String? validatePayoutAccount({
  required String providerName,
  required String accountNumber,
  required String accountName,
}) {
  if (providerName.trim().length < 2) {
    return 'Nama bank / e-wallet wajib diisi.';
  }
  final digits = accountNumber.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.length < 5) {
    return 'Nomor rekening / nomor HP minimal 5 digit.';
  }
  if (accountName.trim().length < 3) {
    return 'Nama pemilik wajib diisi (sesuai KTP).';
  }
  return null;
}

class PayoutRepository {
  final _client = SewaanSupabase.client;

  Future<Result<PayoutAccount?>> myAccount(String partnerProfileId) async {
    try {
      final row = await _client
          .from('partner_payout_accounts')
          .select()
          .eq('partner_profile_id', partnerProfileId)
          .maybeSingle();
      if (row == null) return Result.ok(null);
      return Result.ok(
        PayoutAccount.fromJson(Map<String, dynamic>.from(row as Map)),
      );
    } catch (e) {
      return Result.fail('Rekening pencairan belum bisa dimuat: $e');
    }
  }

  Future<Result<void>> saveAccount(PayoutAccount account) async {
    try {
      await _client.from('partner_payout_accounts').upsert({
        'partner_profile_id': account.partnerProfileId,
        'method': account.method,
        'provider_name': account.providerName.trim(),
        'account_number': account.accountNumber.trim(),
        'account_name': account.accountName.trim(),
      });
      return Result.ok(null);
    } catch (e) {
      return Result.fail('Rekening pencairan gagal disimpan: $e');
    }
  }

  /// Semua rekening (admin, RLS admin select).
  Future<Result<Map<String, PayoutAccount>>> allAccounts() async {
    try {
      final rows = await _client.from('partner_payout_accounts').select();
      final map = <String, PayoutAccount>{};
      for (final row in rows as List<dynamic>) {
        final account = PayoutAccount.fromJson(
          Map<String, dynamic>.from(row as Map),
        );
        map[account.partnerProfileId] = account;
      }
      return Result.ok(map);
    } catch (e) {
      return Result.fail('Rekening pencairan belum bisa dimuat: $e');
    }
  }

  /// Antrean jasa: QRIS selesai, pembayaran terkonfirmasi, belum cair.
  Future<Result<List<Map<String, dynamic>>>> bookingQueue() async {
    try {
      final rows = await _client
          .from('bookings')
          .select(
            'id, booking_code, partner_id, partner_amount, '
            'completed_at, payout_at, payments(status)',
          )
          .eq('status', 'completed')
          .eq('payment_method', 'qris')
          .isFilter('payout_at', null)
          .order('completed_at', ascending: true);
      final queue = <Map<String, dynamic>>[];
      for (final row in rows as List<dynamic>) {
        final map = Map<String, dynamic>.from(row as Map);
        final payments = map['payments'];
        final paid =
            payments is List &&
            payments.any(
              (p) => p is Map && p['status'] == 'paid',
            );
        if (paid) queue.add(map);
      }
      return Result.ok(queue);
    } catch (e) {
      return Result.fail('Antrean pencairan belum bisa dimuat: $e');
    }
  }

  /// Antrean kontrakan: QRIS ditahan/deal, belum diteruskan.
  Future<Result<List<Map<String, dynamic>>>> kontrakanQueue() async {
    try {
      final rows = await _client
          .from('kontrakan_orders')
          .select(
            'id, order_code, listing_id, owner_amount, status, '
            'paid_at, kontrakan_listings(owner_id)',
          )
          .inFilter('status', ['terbayar_ditahan', 'deal'])
          .order('paid_at', ascending: true);
      return Result.ok(
        (rows as List<dynamic>)
            .map((r) => Map<String, dynamic>.from(r as Map))
            .toList(),
      );
    } catch (e) {
      return Result.fail('Antrean kontrakan belum bisa dimuat: $e');
    }
  }

  Future<Result<void>> markBookingPaid(String bookingId) async {
    try {
      await _client.rpc(
        'admin_mark_booking_payout',
        params: {'p_booking_id': bookingId, 'p_note': null},
      );
      return Result.ok(null);
    } catch (e) {
      return Result.fail('Gagal menandai cair: $e');
    }
  }
}
