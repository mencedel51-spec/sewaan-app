// SEWAAN — Model: KontrakanOrder (tabel kontrakan_orders, migrasi
// 0022 + 0035 jadwal survei + 0037 alur survei gratis).
//
// Alur 0037: survei dulu gratis, setelah cocok bayar tunai ke
// admin / QRIS, uang ditahan SEWAAN sampai serah terima kunci.
// Status hanya berubah lewat kontrakan_transition() di database.
class KontrakanOrder {
  final String id;
  final String orderCode;
  final String listingId;
  final String renterId;
  final int rentAmount;
  final int serviceFee;
  final int ownerAmount;
  final String flow;
  final String status;
  final DateTime? transferClaimedAt;
  final DateTime? paidAt;

  /// Metode pembayaran (migrasi 0037): 'tunai_admin' / 'qris'.
  final String? paymentMethod;
  final DateTime? refundedAt;
  final DateTime? payoutAt;
  final String? payoutNote;
  final DateTime createdAt;

  /// Jadwal survei (migrasi 0035): usulan berjalan + pengusulnya +
  /// waktu yang disepakati. Null sebelum 0035 di-push / belum ada.
  final DateTime? surveyProposedAt;
  final String? surveyProposedBy;
  final DateTime? surveyAgreedAt;

  const KontrakanOrder({
    required this.id,
    required this.orderCode,
    required this.listingId,
    required this.renterId,
    required this.rentAmount,
    required this.serviceFee,
    required this.ownerAmount,
    required this.flow,
    required this.status,
    this.transferClaimedAt,
    this.paidAt,
    this.paymentMethod,
    this.refundedAt,
    this.payoutAt,
    this.payoutNote,
    required this.createdAt,
    this.surveyProposedAt,
    this.surveyProposedBy,
    this.surveyAgreedAt,
  });

  factory KontrakanOrder.fromJson(Map<String, dynamic> json) {
    DateTime? parse(Object? raw) =>
        raw == null ? null : DateTime.tryParse(raw as String);
    return KontrakanOrder(
      id: json['id'] as String,
      orderCode: json['order_code'] as String,
      listingId: json['listing_id'] as String,
      renterId: json['renter_id'] as String,
      rentAmount: (json['rent_amount'] as num).toInt(),
      serviceFee: (json['service_fee'] as num).toInt(),
      ownerAmount: (json['owner_amount'] as num).toInt(),
      flow: json['flow'] as String,
      status: json['status'] as String,
      transferClaimedAt: parse(json['transfer_claimed_at']),
      paidAt: parse(json['paid_at']),
      paymentMethod: json['payment_method'] as String?,
      refundedAt: parse(json['refunded_at']),
      payoutAt: parse(json['payout_at']),
      payoutNote: json['payout_note'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
      surveyProposedAt: parse(json['survey_proposed_at']),
      surveyProposedBy: json['survey_proposed_by'] as String?,
      surveyAgreedAt: parse(json['survey_agreed_at']),
    );
  }
}
