import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:sewaan/widgets/guarantee_banner.dart';

import '../../core/money.dart';
import '../../core/result.dart';
import '../../core/supabase_client.dart';
import '../../data/models/saved_address.dart';
import '../../data/repositories/address_repository.dart';
import '../../core/sewa_label.dart';
import '../../data/models/service.dart';
import '../../data/repositories/booking_repository.dart';
import '../../data/repositories/service_repository.dart';
import '../../widgets/loading.dart';
import '../booking/booking_detail_page.dart';
import '../maps/service_location_picker.dart';
import '../payment/qris_payment_page.dart';

/// Phase 5: checkout for one partner offer.
///
/// The customer picks the schedule, address, notes and payment method,
/// then this page calls [BookingRepository.createBooking], which re-reads
/// the price and the service fee from the server — the price shown here is
/// display only. Cash stays UNPAID (the partner confirms it in the app
/// after the job); QRIS continues to the QRIS payment page, whose payment
/// row createBooking already created. Transfer bank manual DIHAPUS dari
/// checkout (DIKUNCI Riki 10 Des 2026 08:58 WIB: Tunai + QRIS Shopee).
/// Virtual account / e-wallet belum tersedia.
class CheckoutPage extends StatefulWidget {
  const CheckoutPage({required this.partnerServiceId, super.key});

  final String partnerServiceId;

  @override
  State<CheckoutPage> createState() => _CheckoutPageState();
}

class _CheckoutPageState extends State<CheckoutPage> {
  final _services = ServiceRepository();
  final _bookings = BookingRepository();
  final _formKey = GlobalKey<FormState>();
  final _addressController = TextEditingController();
  final _notesController = TextEditingController();
  final _landmarkController = TextEditingController();
  late Future<PartnerService> _future;
  DateTime _date = DateTime.now().add(const Duration(days: 1));
  TimeOfDay _time = const TimeOfDay(hour: 9, minute: 0);
  String _paymentMethod = 'cash';
  int _quantity = 1;
  bool _submitting = false;
  final AddressRepository _addresses = AddressRepository();
  List<SavedAddress> _savedAddresses = <SavedAddress>[];
  SavedAddress? _selectedSavedAddress;
  bool _loadingAddresses = false;
  // Pin lokasi rumah di peta (Phase 15, opsional): diisi dari alamat
  // tersimpan bila ada pinnya, atau dari ketukan pelanggan di peta.
  double? _pinLat;
  double? _pinLng;

  @override
  void initState() {
    super.initState();
    _future = _load();
    _loadSavedAddresses();
  }

  Future<PartnerService> _load() async {
    final result = await _services.partnerServiceById(widget.partnerServiceId);
    switch (result) {
      case Ok(:final value):
        return value;
      case Fail(:final message):
        throw Exception(message);
    }
  }

  @override
  void dispose() {
    _addressController.dispose();
    _notesController.dispose();
    _landmarkController.dispose();
    super.dispose();
  }

  DateTime get _scheduledAt =>
      DateTime(_date.year, _date.month, _date.day, _time.hour, _time.minute);

  String get _dateLabel => '${_date.day}/${_date.month}/${_date.year}';
  String get _timeLabel =>
      '${_time.hour.toString().padLeft(2, '0')}:${_time.minute.toString().padLeft(2, '0')}';

  Future<void> _loadSavedAddresses() async {
    final userId = SewaanSupabase.userId;
    if (userId == null) {
      return;
    }
    setState(() => _loadingAddresses = true);
    final result = await _addresses.listForUser(userId);
    if (!mounted) {
      return;
    }
    switch (result) {
      case Ok(:final value):
        setState(() {
          _savedAddresses = value;
          _loadingAddresses = false;
        });
        final primary = defaultSavedAddress(value);
        if (primary != null) {
          _applySavedAddress(primary);
        }
      case Fail(:final message):
        setState(() => _loadingAddresses = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
    }
  }

  void _applySavedAddress(SavedAddress address) {
    final fill = address.toCheckoutFill();
    setState(() {
      _selectedSavedAddress = address;
      _addressController.text = fill.address;
      _landmarkController.text = fill.landmark ?? '';
      // Pin ikut alamat tersimpan (null bila alamat itu tidak punya pin).
      _pinLat = fill.lat;
      _pinLng = fill.lng;
    });
  }

  void _clearSavedAddress() {
    setState(() {
      _selectedSavedAddress = null;
      _addressController.clear();
      _landmarkController.clear();
      // Alamat baru = mulai dari pin kosong; pelanggan menandai sendiri.
      _pinLat = null;
      _pinLng = null;
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 60)),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: _time);
    if (picked != null) setState(() => _time = picked);
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_scheduledAt.isBefore(
      DateTime.now().add(const Duration(minutes: 30)),
    )) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pilih jadwal minimal 30 menit dari sekarang.'),
        ),
      );
      return;
    }
    setState(() => _submitting = true);
    final result = await _bookings.createBooking(
      partnerServiceId: widget.partnerServiceId,
      address: _addressController.text.trim(),
        addressId: _selectedSavedAddress?.id,
      latitude: _pinLat,
      longitude: _pinLng,
      scheduledAt: _scheduledAt,
      notes: _notesController.text.trim().isEmpty
          ? null
          : _notesController.text.trim(),
      landmark: _landmarkController.text.trim().isEmpty
          ? null
          : _landmarkController.text.trim(),
      paymentMethod: _paymentMethod,
      quantity: _quantity,
    );
    if (!mounted) return;
    setState(() => _submitting = false);
    switch (result) {
      case Ok(:final value):
        final booking = value;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Pesanan ${booking.bookingCode} dibuat. Status: ${booking.statusLabel}.',
            ),
          ),
        );
        if (_paymentMethod == 'qris') {
          await Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (_) => QrisPaymentPage(booking: booking),
            ),
          );
        } else {
          await Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (_) => BookingDetailPage(booking: booking),
            ),
          );
        }
      case Fail(:final message):
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  String _unitLabel(PartnerService offer) {
    final raw = offer.service?.unitText ?? 'per pekerjaan';
    return raw.startsWith('per ') ? raw.substring(4) : raw;
  }

  String _quantityTitle(PartnerService offer) {
    final unit = _unitLabel(offer);
    return unit == 'jam' || unit == 'hari'
        ? 'Durasi (' + unit + ')'
        : 'Jumlah (' + unit + ')';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Checkout')),
      body: FutureBuilder<PartnerService>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const SewaanLoading(message: 'Memuat checkout...');
          }
          if (snapshot.hasError || !snapshot.hasData) {
            return SewaanErrorView(
              message: 'Tidak bisa memuat checkout. Periksa internet Anda.',
              onRetry: () {
                final future = _load();
                setState(() {
                  _future = future;
                });
              },
            );
          }
          final offer = snapshot.data!;
          if (!offer.isAvailable) {
            return const SewaanEmptyState(
              icon: Icons.block,
              title: 'Tidak tersedia',
              subtitle: 'Penawaran ini sedang tidak tersedia.',
            );
          }
          final serviceName = offer.service == null
              ? 'Layanan'
              : sewaLabel(offer.service!.name);
          final partnerName = offer.partner?.displayName ?? 'Mitra SEWAAN';
          return Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: ListTile(
                    title: Text(serviceName),
                    subtitle: Text(partnerName),
                    trailing: Text(
                      formatRupiah(offer.price),
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text('Jadwal', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _pickDate,
                        icon: const Icon(Icons.calendar_today),
                        label: Text(_dateLabel),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _pickTime,
                        icon: const Icon(Icons.access_time),
                        label: Text(_timeLabel),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
              if (_loadingAddresses)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_savedAddresses.isNotEmpty) ...<Widget>[
                Text(
                  'Alamat Tersimpan',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                ..._savedAddresses.map(
                  (saved) => RadioListTile<SavedAddress?>(
                    value: saved,
                    groupValue: _selectedSavedAddress,
                    onChanged: (value) {
                      if (value != null) {
                        _applySavedAddress(value);
                      }
                    },
                    title: Text(
                      saved.isDefault
                          ? '${saved.label} (Utama)'
                          : saved.label,
                    ),
                    subtitle: Text(
                      <String>[
                        saved.address,
                        if (saved.landmark != null &&
                            saved.landmark!.trim().isNotEmpty)
                          'Patokan: ${saved.landmark!.trim()}',
                        if (saved.hasPin)
                          'Pin: ${saved.lat}, ${saved.lng}',
                      ].join('\n'),
                    ),
                    isThreeLine: true,
                  ),
                ),
                RadioListTile<SavedAddress?>(
                  value: null,
                  groupValue: _selectedSavedAddress,
                  onChanged: (value) {
                    if (value == null) {
                      _clearSavedAddress();
                    }
                  },
                  title: const Text('Alamat baru'),
                  subtitle: const Text('Tulis alamat baru di bawah.'),
                ),
              ],
                TextFormField(
                  controller: _addressController,
                onChanged: (value) {
                  if (_selectedSavedAddress != null &&
                      value.trim() != _selectedSavedAddress!.address) {
                    setState(() => _selectedSavedAddress = null);
                  }
                },
                  decoration: const InputDecoration(
                    labelText: 'Alamat pengerjaan',
                    hintText: 'Jalan, nomor rumah, patokan',
                    border: OutlineInputBorder(),
                  ),
                  maxLines: 3,
                  validator: (value) {
                    if (value == null || value.trim().length < 10) {
                      return 'Tulis alamat lengkap (minimal 10 karakter).';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _landmarkController,
                  decoration: const InputDecoration(
                    labelText: 'Patokan rumah (opsional)',
                    hintText: 'Gang Melati No. 12, sebelah warung Bu Ani, rumah cat hijau',
                    border: OutlineInputBorder(),
                  ),
                  maxLines: 2,
                ),
                const SizedBox(height: 16),
                // Pin lokasi rumah (Phase 15, opsional): pelanggan
                // menandai titik rumah di peta; pin tersimpan bersama
                // pesanan dan hanya terlihat mitra pemilik pesanan.
                // ValueKey memaksa picker dibangun ulang dengan pin awal
                // yang benar saat pelanggan ganti alamat tersimpan.
                Text(
                  'Pin Lokasi Rumah (opsional)',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                ServiceLocationPicker(
                  key: ValueKey(_selectedSavedAddress?.id ?? 'baru'),
                  initialLat: _pinLat,
                  initialLng: _pinLng,
                  title: 'Tandai titik rumah Anda',
                  subtitle:
                      'Ketuk peta untuk menandai titik rumah Anda, atau gunakan lokasi Anda saat ini. Pin ini membantu mitra menemukan rumah Anda.',
                  privacyNote:
                      'Privasi: pin ini hanya terlihat oleh mitra pemilik pesanan ini (dan admin).',
                  onChanged: (LatLng point) => setState(() {
                    _pinLat = point.latitude;
                    _pinLng = point.longitude;
                  }),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _notesController,
                  decoration: const InputDecoration(
                    labelText: 'Catatan untuk mitra (opsional)',
                    border: OutlineInputBorder(),
                  ),
                  maxLines: 2,
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _quantityTitle(offer),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            IconButton(
                              icon: const Icon(Icons.remove),
                              onPressed: _quantity > 1
                                  ? () => setState(() => _quantity--)
                                  : null,
                            ),
                            Text(
                              '$_quantity',
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.add),
                              onPressed: () => setState(() => _quantity++),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${formatRupiah(offer.price)}${offer.service?.unitText != null ? ' ${offer.service?.unitText}' : ''} x $_quantity ${_unitLabel(offer)} = ${formatRupiah(offer.price * _quantity)}',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Metode Pembayaran',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                RadioListTile<String>(
                  title: const Text('Tunai'),
                  subtitle: const Text(
                    'Bayar langsung ke mitra setelah pekerjaan selesai. Pesanan ini belum dibayar.',
                  ),
                  value: 'cash',
                  groupValue: _paymentMethod,
                  onChanged: (v) => setState(() => _paymentMethod = v!),
                ),
                RadioListTile<String>(
                  title: const Text('QRIS (Shopee)'),
                  subtitle: const Text(
                    'Scan kode QR SEWAAN - HOME SERVICE, lalu tandai sudah bayar di halaman berikutnya.',
                  ),
                  value: 'qris',
                  groupValue: _paymentMethod,
                  onChanged: (v) => setState(() => _paymentMethod = v!),
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Harga layanan'),
                            Text(formatRupiah(offer.price * _quantity)),
                          ],
                        ),
                        const SizedBox(height: 4),
                        const Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('Biaya layanan'),
                            Text('Dihitung server'),
                          ],
                        ),
                        const Divider(),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Total dibayar',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            Text(
                              'Minimal ${formatRupiah(offer.price * _quantity)}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Total akhir (harga + biaya layanan) dihitung server saat pesanan dibuat dan tampil di detail pesanan.',
                          style: TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: const GuaranteeBanner(),
                ),

                FilledButton(
                  onPressed: _submitting ? null : _submit,
                  child: _submitting
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Buat Pesanan'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
