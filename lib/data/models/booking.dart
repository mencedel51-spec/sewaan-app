// SEWAAN — Model: Booking (tabel bookings).
// Status hanya berubah lewat transition_booking() — model ini read-only.
class Booking {
  final String id;
  final String bookingCode;
  final String customerId;
  final String partnerId;
  final String partnerServiceId;
  final String addressSnapshot;

  /// Patokan rumah pelanggan, ditulis saat checkout (opsional).
  /// Kolom `landmark` di tabel bookings (migrasi 0015); null untuk
  /// pesanan lama / pesanan tanpa patokan.
  final String? landmark;

  /// Pin lokasi rumah pelanggan saat checkout (opsional).
  /// Kolom `latitude`/`longitude` di tabel bookings (migrasi 0021);
  /// null untuk pesanan lama / pesanan tanpa pin.
  final double? latitude;
  final double? longitude;
  final DateTime scheduledAt;
  final String status;
  final int servicePrice;
  final int serviceFee;
  final int totalPrice;
  final int commissionAmount;
  final int partnerAmount;
  final int quantity;
  final String? paymentMethod;
  final String? notes;
  final DateTime createdAt;

  /// URL publik foto depan rumah (opsional, migrasi 0025).
  /// Null bila pelanggan tidak melampirkan foto saat checkout.
  final String? housePhotoUrl;

  /// Waktu pesanan menjadi 'completed' (diisi transition_booking,
  /// migrasi 0003; null untuk pesanan yang belum selesai). Dipakai
  /// pengingat penilaian (Phase 20) — BUKAN updated_at, supaya
  /// perubahan baris lain tidak menggeser pengingat.
  final DateTime? completedAt;

  /// Waktu admin menandai pencairan QRIS sudah ditransfer
  /// (migrasi 0041); null = menunggu pencairan.
  final DateTime? payoutAt;

  /// Alasan pembatalan/penolakan tercatat (0063 mengisi juga untuk
  /// rejected). null untuk pesanan aktif/selesai.
  final String? cancelReason;

  /// Bentrok jadwal terbukti sistem (0063): true = tanpa sanksi,
  /// false = tidak terbukti, null = bukan alasan bentrok.
  final bool? cancelConflictProven;
  final bool cancelNeedsAdminReview;

  const Booking({
    required this.id,
    required this.bookingCode,
    required this.customerId,
    required this.partnerId,
    required this.partnerServiceId,
    required this.addressSnapshot,
    this.landmark,
    this.latitude,
    this.longitude,
    required this.scheduledAt,
    required this.status,
    required this.servicePrice,
    required this.serviceFee,
    required this.totalPrice,
    required this.commissionAmount,
    required this.partnerAmount,
    required this.quantity,
    this.paymentMethod,
    this.notes,
    required this.createdAt,
    this.completedAt,
    this.payoutAt,
    this.housePhotoUrl,
    this.cancelReason,
    this.cancelConflictProven,
    this.cancelNeedsAdminReview = false,
  });

  /// Label status Bahasa Indonesia (selalu tampil bersama warna).
  static const statusLabels = {
    'pending': 'Menunggu mitra',
    'accepted': 'Diterima',
    'rejected': 'Ditolak mitra',
    'cancelled': 'Dibatalkan',
    'on_the_way': 'Mitra menuju lokasi',
    'in_progress': 'Sedang dikerjakan',
    'completed': 'Selesai',
    'disputed': 'Dalam sengketa',
  };

  String get statusLabel => statusLabels[status] ?? status;

  /// True bila pesanan ini punya pin lokasi (kedua koordinat ada).
  bool get hasPin => latitude != null && longitude != null;

  factory Booking.fromJson(Map<String, dynamic> json) => Booking(
    id: json['id'] as String,
    bookingCode: json['booking_code'] as String,
    customerId: json['customer_id'] as String,
    partnerId: json['partner_id'] as String,
    partnerServiceId: json['partner_service_id'] as String,
    addressSnapshot: json['address_snapshot'] as String,
    landmark: json['landmark'] as String?,
    latitude: (json['latitude'] as num?)?.toDouble(),
    longitude: (json['longitude'] as num?)?.toDouble(),
    scheduledAt: DateTime.parse(json['scheduled_at'] as String),
    status: json['status'] as String,
    servicePrice: (json['service_price'] as num).toInt(),
    serviceFee: (json['service_fee'] as num).toInt(),
    totalPrice: (json['total_price'] as num).toInt(),
    commissionAmount: (json['commission_amount'] as num).toInt(),
    partnerAmount: (json['partner_amount'] as num).toInt(),
    quantity: (json['quantity'] as num?)?.toInt() ?? 1,
    paymentMethod: json['payment_method'] as String?,
    notes: json['notes'] as String?,
    createdAt: DateTime.parse(json['created_at'] as String),
    payoutAt: json['payout_at'] == null
        ? null
        : DateTime.parse(json['payout_at'] as String),
    completedAt: json['completed_at'] == null
        ? null
        : DateTime.parse(json['completed_at'] as String),
    housePhotoUrl: json['house_photo_url'] as String?,
    cancelReason: json['cancel_reason'] as String?,
    cancelConflictProven: json['cancel_conflict_proven'] as bool?,
    cancelNeedsAdminReview: json['cancel_needs_admin_review'] as bool? ?? false,
  );
}
