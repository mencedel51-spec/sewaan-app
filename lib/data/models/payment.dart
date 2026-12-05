// SEWAAN — Model: Payment (tabel payments).
// Metode nyata v1: 'cash' (tunai) dan 'bank_transfer' MANUAL.
// Metode online (qris/virtual_account/e_wallet) = SIMULASI SANDBOX saja.
class Payment {
  final String id;
  final String bookingId;
  final String method;
  final String status;
  final int amount;
  final String currency;
  final String? gateway; // 'xendit' | 'manual' | null (tunai)
  final String? gatewayRef;
  final String idempotencyKey;
  final String? proofStoragePath;
  final DateTime? paidAt;
  final DateTime? expiresAt;

  const Payment({
    required this.id,
    required this.bookingId,
    required this.method,
    required this.status,
    required this.amount,
    this.currency = 'IDR',
    this.gateway,
    this.gatewayRef,
    required this.idempotencyKey,
    this.proofStoragePath,
    this.paidAt,
    this.expiresAt,
  });

  bool get isManualTransfer => method == 'bank_transfer' && gateway == 'manual';
  bool get isSimulation => gateway == 'xendit';

  static const methodLabels = {
    'cash': 'Tunai',
    'bank_transfer': 'Transfer Bank (Manual)',
    'qris': 'QRIS (SIMULASI)',
    'virtual_account': 'Virtual Account (SIMULASI)',
    'e_wallet': 'E-Wallet (SIMULASI)',
    'card': 'Kartu (SIMULASI)',
  };

  String get methodLabel => methodLabels[method] ?? method;

  factory Payment.fromJson(Map<String, dynamic> json) => Payment(
        id: json['id'] as String,
        bookingId: json['booking_id'] as String,
        method: json['method'] as String,
        status: json['status'] as String,
        amount: (json['amount'] as num).toInt(),
        currency: json['currency'] as String? ?? 'IDR',
        gateway: json['gateway'] as String?,
        gatewayRef: json['gateway_ref'] as String?,
        idempotencyKey: json['idempotency_key'] as String,
        proofStoragePath: json['proof_storage_path'] as String?,
        paidAt: json['paid_at'] == null ? null : DateTime.parse(json['paid_at'] as String),
        expiresAt: json['expires_at'] == null ? null : DateTime.parse(json['expires_at'] as String),
      );
}
