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

  const Booking({
    required this.id,
    required this.bookingCode,
    required this.customerId,
    required this.partnerId,
    required this.partnerServiceId,
    required this.addressSnapshot,
    this.landmark,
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

  factory Booking.fromJson(Map<String, dynamic> json) => Booking(
    id: json['id'] as String,
    bookingCode: json['booking_code'] as String,
    customerId: json['customer_id'] as String,
    partnerId: json['partner_id'] as String,
    partnerServiceId: json['partner_service_id'] as String,
    addressSnapshot: json['address_snapshot'] as String,
    landmark: json['landmark'] as String?,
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
  );
}
