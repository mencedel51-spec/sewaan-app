import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:sewaan/widgets/guarantee_banner.dart';

import '../../core/booking_address.dart';
import '../../core/money.dart';
import '../../core/pin_confirmation.dart';
import '../../core/result.dart';
import '../../core/supabase_client.dart';
import '../../data/models/saved_address.dart';
import '../../data/repositories/address_repository.dart';
import '../../core/sewa_label.dart';
import '../../core/work_mode.dart';
import '../../data/models/service.dart';
import '../../data/repositories/booking_repository.dart';
import '../../data/repositories/service_repository.dart';
import '../../widgets/loading.dart';
import '../booking/booking_detail_page.dart';
import '../maps/service_location_picker.dart';
import '../maps/sewaan_map.dart';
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
  const CheckoutPage({
    required this.partnerServiceId,
    this.serviceRepository,
    this.bookingRepository,
    this.addressRepository,
    this.phoneChecker,
    super.key,
  });

  final String partnerServiceId;
  final ServiceRepository? serviceRepository;
  final BookingRepository? bookingRepository;
  final AddressRepository? addressRepository;

  /// Override gerbang nomor HP (hanya untuk test widget, sama
  /// seperti override repository di atas).
  final Future<bool> Function()? phoneChecker;

  @override
  State<CheckoutPage> createState() => _CheckoutPageState();
}

class _CheckoutPageState extends State<CheckoutPage> {
  late final ServiceRepository _services;
  late final BookingRepository _bookings;
  late final AddressRepository _addresses;
  final _formKey = GlobalKey<FormState>();
  final _addressController = TextEditingController();
  final _notesController = TextEditingController();
  bool _forOther = false;
  bool _routine = false;
  String _workMode = 'Di rumah pelanggan';
  final _recipientController = TextEditingController();
  final _landmarkController = TextEditingController();
  late Future<PartnerService> _future;

  /// Foto depan rumah (Phase 21, opsional): dipilih dari galeri,
  /// diunggah saat pesanan dibuat.
  XFile? _housePhoto;
  DateTime _date = DateTime.now().add(const Duration(days: 1));
  TimeOfDay _time = const TimeOfDay(hour: 9, minute: 0);
  String _paymentMethod = 'cash';
  int _quantity = 1;

  /// Biaya layanan dari platform_settings (kunci yang sama dengan
  /// yang dibaca server saat membuat pesanan, T-03). null = belum
  /// termuat / gagal dimuat — jangan tampilkan Rp0 karangan.
  int? _serviceFee;

  /// True bila biaya layanan Rp0 karena jatah gratis 3 pesanan
  /// pertama (migrasi 0076), untuk teks penjelasan di checkout.
  bool _serviceFeeFree = false;
  bool _submitting = false;
  List<SavedAddress> _savedAddresses = <SavedAddress>[];
  SavedAddress? _selectedSavedAddress;
  bool _loadingAddresses = false;
  // Pin lokasi rumah di peta (Phase 15, opsional): diisi dari alamat
  // tersimpan bila ada pinnya, atau dari ketukan pelanggan di peta.
  double? _pinLat;
  double? _pinLng;

  // Konfirmasi pin (Phase 37, kekhawatiran Riki 11 Des 17:17 WIB):
  // pin yang baru ditandai harus dikonfirmasi ("Ya, ini rumah saya")
  // sebelum pesanan dibuat; hanya pin terkonfirmasi yang tersimpan.
  // Pin alamat tersimpan dianggap sudah terkonfirmasi.
  bool _pinConfirmed = false;
  double? _pinAccuracyMeters;
  int _pinPickerEpoch = 0;

  bool get _hasPin => _pinLat != null && _pinLng != null;

  @override
  void initState() {
    super.initState();
    // Repository bisa di-override dari konstruktor (hanya untuk test
    // widget Phase 36); pemakaian normal memakai repository asli.
    _services = widget.serviceRepository ?? ServiceRepository();
    _bookings = widget.bookingRepository ?? BookingRepository();
    _addresses = widget.addressRepository ?? AddressRepository();
    _future = _load();
    _loadSavedAddresses();
    _loadServiceFee();
  }

  Future<void> _loadServiceFee() async {
    try {
      final row = await SewaanSupabase.client
          .from('platform_settings')
          .select('value')
          .eq('key', 'service_fee_default')
          .maybeSingle();
      var fee = int.tryParse('${row?['value']}') ?? 1000;
      var free = false;
      try {
        // Sama persis dengan guard server (migrasi 0076): gratis
        // untuk 3 pesanan pertama (aktif/selesai, bukan uji);
        // batal/ditolak tidak menghabiskan jatah.
        final orders = await SewaanSupabase.client
            .from('bookings')
            .select('id')
            .eq('customer_id', SewaanSupabase.userId ?? '')
            .eq('is_test', false)
            .inFilter('status', const [
              'pending',
              'accepted',
              'on_the_way',
              'in_progress',
              'completed',
              'disputed',
            ]);
        if ((orders as List).length < 3) {
          fee = 0;
          free = true;
        }
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _serviceFee = fee;
        _serviceFeeFree = free;
      });
    } catch (_) {
      // Tetap null: tampilan jujur bahwa biaya belum termuat,
      // total akhir tetap mengikuti server.
    }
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
    _recipientController.dispose();
    _landmarkController.dispose();
    super.dispose();
  }

  DateTime get _scheduledAt =>
      DateTime(_date.year, _date.month, _date.day, _time.hour, _time.minute);

  static const _hari = [
    'Senin',
    'Selasa',
    'Rabu',
    'Kamis',
    'Jumat',
    'Sabtu',
    'Minggu',
  ];
  static const _bulan = [
    'Januari',
    'Februari',
    'Maret',
    'April',
    'Mei',
    'Juni',
    'Juli',
    'Agustus',
    'September',
    'Oktober',
    'November',
    'Desember',
  ];

  String get _dateLabel =>
      '${_hari[_date.weekday - 1]}, ${_date.day} '
      '${_bulan[_date.month - 1]} ${_date.year}';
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
      // Pin tersimpan dianggap sudah terkonfirmasi pelanggan.
      _pinLat = fill.lat;
      _pinLng = fill.lng;
      _pinConfirmed = fill.lat != null && fill.lng != null;
      _pinAccuracyMeters = null;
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
      _pinConfirmed = false;
      _pinAccuracyMeters = null;
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 60)),
    );
    if (!mounted) return;
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: _time);
    if (!mounted) return;
    if (picked != null) setState(() => _time = picked);
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    // Konfirmasi pin (Phase 37): pin yang belum dikonfirmasi tidak
    // boleh ikut tersimpan — pelanggan harus memastikan titiknya.
    if (!pinAllowsSubmit(hasPin: _hasPin, pinConfirmed: _pinConfirmed)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(pinNotConfirmedMessage)),
      );
      return;
    }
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
    // Nomor HP pelanggan wajib (K-03): mitra/admin harus bisa
    // menghubungi soal pesanan ini.
    if (!await (widget.phoneChecker?.call() ?? _ensurePhone())) return;
    if (!mounted) return;
    setState(() => _submitting = true);
    // Foto depan rumah (Phase 21): unggah dulu supaya URL-nya bisa
    // tersimpan bersama pesanan. Bila unggah gagal, batalkan submit
    // dengan jujur — pelanggan bisa hapus foto lalu lanjut tanpa foto.
    String? housePhotoUrl;
    if (_housePhoto != null) {
      final upload = await _bookings.uploadHousePhoto(_housePhoto!);
      switch (upload) {
        case Ok(:final value):
          housePhotoUrl = value;
        case Fail(:final message):
          if (!mounted) return;
          setState(() => _submitting = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('$message Hapus foto untuk lanjut tanpa foto.'),
            ),
          );
          return;
      }
    }
    final result = await _bookings.createBooking(
      partnerServiceId: widget.partnerServiceId,
      address: _addressController.text.trim(),
        addressId: _selectedSavedAddress?.id,
      latitude: _pinLat,
      longitude: _pinLng,
      housePhotoUrl: housePhotoUrl,
      scheduledAt: _scheduledAt,
      notes: [
        _notesController.text.trim(),
        'Mode: $_workMode',
        if (_forOther && _recipientController.text.trim().isNotEmpty)
          'Untuk orang lain: ${_recipientController.text.trim()}',
        if (_routine) 'Pesanan rutin tiap minggu.',
      ].where((e) => e.isNotEmpty).join(' | '),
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
        // Bila kolom house_photo_url belum ada di cloud (migrasi 0025
        // belum didorong), beri pesan yang jelas — bukan error mentah.
        final friendly =
            _housePhoto != null && message.contains('house_photo_url')
            ? 'Foto depan rumah belum bisa disimpan (pengaturan database belum diperbarui). Hapus foto lalu coba lagi.'
            : message;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendly)));
    }
  }

  /// true bila nomor HP pelanggan sudah terisi (atau baru diisi
  /// lewat dialog dan tersimpan). Pesanan tidak dibuat sebelum ini.
  Future<bool> _ensurePhone() async {
    final userId = SewaanSupabase.userId;
    if (userId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Masuk dulu untuk membuat pesanan.')),
      );
      return false;
    }
    String? phone;
    try {
      final row = await SewaanSupabase.client
          .from('users')
          .select('phone')
          .eq('id', userId)
          .maybeSingle();
      phone = row?['phone'] as String?;
    } catch (_) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Tidak bisa memeriksa nomor HP. Periksa internet Anda, lalu coba lagi.',
          ),
        ),
      );
      return false;
    }
    if (phone != null && phone.trim().isNotEmpty) return true;
    if (!mounted) return false;
    final entered = await showDialog<String>(
      context: context,
      builder: (_) => const _PhoneDialog(),
    );
    if (entered == null || !mounted) return false;
    try {
      await SewaanSupabase.client
          .from('users')
          .update({'phone': entered})
          .eq('id', userId);
    } catch (_) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Nomor HP belum bisa disimpan. Periksa internet Anda, lalu coba lagi.',
          ),
        ),
      );
      return false;
    }
    return true;
  }

  Future<void> _pickHousePhoto() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 80,
    );
    if (picked == null || !mounted) return;
    setState(() => _housePhoto = picked);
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

  /// Baris tombol konfirmasi pin — dipakai di atas DAN di bawah
  /// peta konfirmasi supaya selalu terjangkau.
  Widget _pinConfirmButtons() {
    // Warna eksplisit kontras tinggi kedua mode (bug live Riki
    // 12 Des 02:08 WIB: tombol tak terlihat di mode gelap).
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      children: [
        Expanded(
          child: FilledButton.icon(
            onPressed: () => setState(() => _pinConfirmed = true),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF006B4F),
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 56),
              textStyle: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            icon: const Icon(Icons.check, color: Colors.white),
            label: const Text(
              'Ya, ini rumah saya',
              style: TextStyle(color: Colors.white),
            ),
          ),
        ),
        const SizedBox(width: 8),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: isDark
                ? const Color(0xFF20BD91)
                : const Color(0xFF006B4F),
            side: BorderSide(
              color: isDark
                  ? const Color(0xFF20BD91)
                  : const Color(0xFF006B4F),
              width: 1.5,
            ),
            minimumSize: const Size(0, 56),
          ),
          onPressed: () => setState(() {
            _pinLat = null;
            _pinLng = null;
            _pinConfirmed = false;
            _pinAccuracyMeters = null;
            _pinPickerEpoch++;
          }),
          icon: const Icon(Icons.delete_outline),
          label: const Text('Hapus pin'),
        ),
      ],
    );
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
                        if (saved.hasPin) 'Pin sudah ditandai \u2713',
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
                  validator: validateCheckoutAddress,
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
                  key: ValueKey(
                    '${_selectedSavedAddress?.id ?? 'baru'}-$_pinPickerEpoch',
                  ),
                  initialLat: _pinLat,
                  initialLng: _pinLng,
                  title: 'Tandai titik rumah Anda',
                  subtitle:
                      'Ketuk peta untuk menandai titik rumah Anda, atau gunakan lokasi Anda saat ini. Pin ini membantu mitra menemukan rumah Anda.',
                  privacyNote:
                      'Privasi: pin ini hanya terlihat oleh mitra pemilik pesanan ini (dan admin).',
                  onChangedWithAccuracy: (point, accuracyMeters) =>
                      setState(() {
                        _pinLat = point.latitude;
                        _pinLng = point.longitude;
                        // Pin baru/berubah wajib dikonfirmasi ulang.
                        _pinConfirmed = false;
                        _pinAccuracyMeters = accuracyMeters;
                      }),
                ),
                // Langkah konfirmasi pin (Phase 37): peta diperbesar,
                // instruksi menggeser pin tepat ke rumah, peringatan
                // akurasi GPS buruk. Hanya pin terkonfirmasi yang
                // tersimpan bersama pesanan.
                if (_hasPin && !_pinConfirmed) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Konfirmasi pin lokasi',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Geser pin tepat ke rumahmu — ketuk titik rumahmu '
                    'di peta besar ini sampai pinnya pas.',
                  ),
                  if (pinAccuracyWarning(_pinAccuracyMeters) != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      pinAccuracyWarning(_pinAccuracyMeters)!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  // Tombol DI ATAS peta juga (temuan live Riki
                  // 22:23 WIB): dua peta bertumpuk di dalam ListView
                  // menelan gestur gulir, tombol di bawah peta
                  // praktis tidak terjangkau. Baris yang sama tetap
                  // ada di bawah peta.
                  _pinConfirmButtons(),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 240,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: SewaanMap(
                        key: ValueKey('konfirmasi-$_pinLat-$_pinLng'),
                        center: LatLng(_pinLat!, _pinLng!),
                        zoom: 17,
                        markers: [
                          homeMarker(
                            point: LatLng(_pinLat!, _pinLng!),
                            label: 'Rumah saya',
                          ),
                        ],
                        onTap: (point) => setState(() {
                          _pinLat = point.latitude;
                          _pinLng = point.longitude;
                          _pinAccuracyMeters = null;
                        }),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _pinConfirmButtons(),
                ] else if (_hasPin && _pinConfirmed) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(
                        Icons.check_circle,
                        color: Theme.of(context).colorScheme.primary,
                        size: 20,
                      ),
                      const SizedBox(width: 6),
                      const Expanded(
                        child: Text(
                          'Pin lokasi terkonfirmasi. Ketuk peta di atas '
                          'bila ingin mengubahnya.',
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
                // Foto depan rumah (Phase 21, opsional): membantu mitra
                // menemukan rumah. Diunggah saat pesanan dibuat; mitra
                // melihatnya di detail pesanan.
                Text(
                  'Foto Depan Rumah (opsional)',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Foto tampak depan rumah Anda — mitra melihatnya di detail pesanan supaya lebih mudah menemukan rumah.',
                ),
                const SizedBox(height: 8),
                if (_housePhoto != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.file(
                      File(_housePhoto!.path),
                      height: 180,
                      width: double.infinity,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: _pickHousePhoto,
                        icon: const Icon(Icons.photo_library),
                        label: const Text('Ganti Foto'),
                      ),
                      const SizedBox(width: 8),
                      TextButton.icon(
                        onPressed: () =>
                            setState(() => _housePhoto = null),
                        icon: const Icon(Icons.delete_outline),
                        label: const Text('Hapus'),
                      ),
                    ],
                  ),
                ] else
                  OutlinedButton.icon(
                    onPressed: _pickHousePhoto,
                    icon: const Icon(Icons.add_a_photo),
                    label: const Text('Pilih Foto Depan Rumah'),
                  ),
                const SizedBox(height: 16),
                SwitchListTile(
                  title: const Text('Pesanan ini untuk orang lain'),
                  value: _forOther,
                  onChanged: (v) => setState(() => _forOther = v),
                ),
                if (_forOther)
                  TextFormField(
                    controller: _recipientController,
                    maxLength: 200,
                    decoration: const InputDecoration(
                      labelText: 'Nama, alamat, nomor HP penerima',
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) {
                      if (_forOther &&
                          (value == null || value.trim().isEmpty)) {
                        return 'Isi nama, alamat, dan nomor HP penerima.';
                      }
                      return null;
                    },
                  ),
                SwitchListTile(
                  title: const Text('Pesanan rutin tiap minggu'),
                  subtitle: const Text(
                    'Tetap lewat persetujuan mitra tiap pesanan.',
                  ),
                  value: _routine,
                  onChanged: (v) => setState(() => _routine = v),
                ),
                const Text(
                  'Mode layanan',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    // Mode per layanan (21 Des 2026): Online hanya
                    // pendidikan; Urut/Pijit tanpa Online/guru.
                    for (final mode in workModesForService(
                      slug: offer.service?.slug,
                      name: offer.service?.name,
                    ))
                      ChoiceChip(
                        label: Text(mode),
                        selected: _workMode == mode,
                        onSelected: (_) =>
                            setState(() => _workMode = mode),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _notesController,
                  maxLength: 500,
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
                              onPressed: _quantity < 100
                                  ? () => setState(() => _quantity++)
                                  : null,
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
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Biaya layanan'),
                            Text(
                              _serviceFee == null
                                  ? 'Memuat\u2026'
                                  : formatRupiah(_serviceFee!),
                            ),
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
                              _serviceFee == null
                                  ? '${formatRupiah(offer.price * _quantity)} + biaya layanan'
                                  : formatRupiah(
                                      offer.price * _quantity + _serviceFee!,
                                    ),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _serviceFee == null
                              ? 'Biaya layanan belum bisa dimuat. Total akhir mengikuti rincian pesanan setelah dibuat.'
                              : _serviceFeeFree
                              ? 'Biaya layanan gratis untuk 3 pesanan pertama Anda. Upah mitra utuh tanpa potongan.'
                              : _serviceFee == 0
                              ? 'Harga sudah termasuk semuanya — tidak ada biaya tambahan.'
                              : 'Total sudah termasuk biaya layanan di atas. Upah mitra utuh tanpa potongan.',
                          style: const TextStyle(fontSize: 12),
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
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text(
                    'Pesan dan bayar lewat SEWAAN supaya bergaransi 7 hari. '
                    'Transaksi di luar aplikasi tidak bergaransi dan '
                    'tidak bisa dibantu admin.',
                  ),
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

/// Dialog isi nomor HP wajib sebelum pesanan dibuat (K-03).
/// Mengembalikan nomor ternormalisasi +62 yang valid, atau null
/// bila dibatalkan. Controller dimiliki dialog ini dan di-dispose
/// bersamanya.
class _PhoneDialog extends StatefulWidget {
  const _PhoneDialog();

  @override
  State<_PhoneDialog> createState() => _PhoneDialogState();
}

class _PhoneDialogState extends State<_PhoneDialog> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    var value = _controller.text.replaceAll(RegExp(r'[^0-9+]'), '');
    if (value.startsWith('0')) value = '+62${value.substring(1)}';
    if (value.startsWith('62')) value = '+$value';
    if (!RegExp(r'^\+62[0-9]{8,13}$').hasMatch(value)) {
      setState(
        () => _error =
            'Nomor belum benar. Contoh: 081234567890.',
      );
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Nomor HP/WhatsApp wajib'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Mitra dan admin perlu nomor Anda untuk menghubungi '
            'soal pesanan ini. Tidak ditampilkan bebas ke publik.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            keyboardType: TextInputType.phone,
            autofocus: true,
            decoration: InputDecoration(
              labelText: 'Nomor HP/WhatsApp',
              hintText: '08xxxxxxxxxx',
              errorText: _error,
            ),
            onSubmitted: (_) => _save(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(onPressed: _save, child: const Text('Simpan')),
      ],
    );
  }
}
