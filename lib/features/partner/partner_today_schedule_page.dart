import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/sewa_label.dart';
import '../../data/repositories/partner_repository.dart';
import 'partner_orders_page.dart';
import 'partner_today_schedule.dart';

/// "Jadwal Hari Ini" di SEWAAN MITRA: semua pesanan mitra yang login
/// untuk hari ini (WIB), diurutkan jam menaik.
///
/// Pesanan yang sudah selesai/batal tetap tampil hari itu, tetapi
/// dicoret dan berikon centang/batal supaya mitra tahu mana yang masih
/// harus dikerjakan. Ketuk satu pesanan membuka halaman detail pesanan
/// mitra (`/partner/pesanan/:id`).
///
/// Warna memakai `Theme` (onSurface / onSurfaceVariant dan Chip bawaan,
/// seperti di Pesanan Mitra) supaya kontras tetap lolos di mode terang dan
/// gelap; pesanan selesai tidak dibuat redup dengan opacity, melainkan dicoret.
class PartnerTodaySchedulePage extends StatefulWidget {
  const PartnerTodaySchedulePage({super.key});

  @override
  State<PartnerTodaySchedulePage> createState() =>
      _PartnerTodaySchedulePageState();
}

class _PartnerTodaySchedulePageState extends State<PartnerTodaySchedulePage> {
  final _repo = PartnerRepository();
  bool _loading = true;
  bool _loadInFlight = false;
  String? _error;
  List<Map<String, dynamic>> _today = <Map<String, dynamic>>[];
  Map<String, String> _serviceNames = <String, String>{};
  Map<String, String> _customerNames = <String, String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_loadInFlight) return;
    _loadInFlight = true;
    if (mounted) setState(() => _loading = true);
    try {
      await _loadInner();
    } finally {
      _loadInFlight = false;
    }
  }

  Future<void> _loadInner() async {
    final profileResult = await _repo.myProfile();
    if (!mounted) return;
    if (!profileResult.isOk || profileResult.value == null) {
      setState(() {
        _loading = false;
        _error = profileResult.message ?? 'Profil mitra tidak ditemukan.';
      });
      return;
    }
    final partnerId = profileResult.value!['id']?.toString() ?? '';
    if (partnerId.isEmpty) {
      setState(() {
        _loading = false;
        _error = 'Profil mitra tidak ditemukan.';
      });
      return;
    }
    final bookingsResult = await _repo.myBookings(partnerId);
    if (!mounted) return;
    if (!bookingsResult.isOk) {
      setState(() {
        _loading = false;
        _error = bookingsResult.message ?? 'Jadwal hari ini tidak bisa dimuat.';
      });
      return;
    }
    final today = filterPartnerTodayBookings(
      bookingsResult.value ?? <Map<String, dynamic>>[],
      partnerId: partnerId,
      now: DateTime.now(),
    );
    final serviceNames = await _serviceNamesFor(partnerId);
    final customerNames = await _customerNamesFor(today);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = null;
      _today = today;
      _serviceNames = serviceNames;
      _customerNames = customerNames;
    });
  }

  Future<Map<String, String>> _serviceNamesFor(String partnerId) async {
    final result = await _repo.myServices(partnerId);
    if (!result.isOk) return <String, String>{};
    final names = <String, String>{};
    for (final row in result.value ?? <Map<String, dynamic>>[]) {
      final id = row['id']?.toString();
      final service = row['services'];
      final name = service is Map<String, dynamic>
          ? service['name']?.toString()
          : null;
      if (id != null && name != null && name.isNotEmpty) {
        names[id] = name;
      }
    }
    return names;
  }

  Future<Map<String, String>> _customerNamesFor(
    List<Map<String, dynamic>> bookings,
  ) async {
    final ids = <String>{};
    for (final booking in bookings) {
      final id = booking['customer_id']?.toString();
      if (id != null && id.isNotEmpty) ids.add(id);
    }
    if (ids.isEmpty) return <String, String>{};
    final result = await _repo.bookedCustomerNames(ids.toList());
    if (!result.isOk) return <String, String>{};
    return result.value ?? <String, String>{};
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Jadwal Hari Ini')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? _errorView()
            : _today.isEmpty
            ? _emptyView(scheme)
            : _listView(),
      ),
    );
  }

  Widget _errorView() => ListView(
    children: <Widget>[
      const SizedBox(height: 64),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Text(
          _error ?? 'Jadwal hari ini tidak bisa dimuat.',
          textAlign: TextAlign.center,
        ),
      ),
      const SizedBox(height: 16),
      Center(
        child: OutlinedButton(onPressed: _load, child: const Text('Coba lagi')),
      ),
    ],
  );

  Widget _emptyView(ColorScheme scheme) => ListView(
    children: <Widget>[
      const SizedBox(height: 64),
      Icon(Icons.calendar_today, size: 56, color: scheme.onSurfaceVariant),
      const SizedBox(height: 16),
      Text(
        'Belum ada pesanan hari ini',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: scheme.onSurface,
        ),
      ),
      const SizedBox(height: 8),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Text(
          'Tidak ada pesanan yang dijadwalkan untuk hari ini. '
          'Pesanan baru yang masuk untuk hari ini akan muncul di sini.',
          textAlign: TextAlign.center,
          style: TextStyle(color: scheme.onSurfaceVariant),
        ),
      ),
    ],
  );

  Widget _listView() => ListView.builder(
    padding: const EdgeInsets.all(12),
    itemCount: _today.length + 1,
    itemBuilder: (context, index) {
      if (index == 0) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: Text(
            '${_today.length} pesanan \u2022 '
            '${scheduleDateLabel(DateTime.now())} WIB',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        );
      }
      return _tile(context, _today[index - 1]);
    },
  );

  Widget _tile(BuildContext context, Map<String, dynamic> booking) {
    final scheme = Theme.of(context).colorScheme;
    final status = booking['status']?.toString() ?? 'pending';
    final finished = isFinishedBookingStatus(status);
    final scheduledAt = DateTime.tryParse(
      booking['scheduled_at']?.toString() ?? '',
    );
    final time = scheduledAt == null ? '--:--' : scheduleTimeLabel(scheduledAt);
    final serviceName =
        _serviceNames[booking['partner_service_id']?.toString()] ?? 'Layanan';
    final customerName = customerDisplayName(
      _customerNames[booking['customer_id']?.toString()],
    );
    final code = booking['booking_code']?.toString() ?? '';
    final subtitle = code.isEmpty
        ? sewaLabel(serviceName)
        : '${sewaLabel(serviceName)} \u2022 $code';
    final decoration = finished
        ? TextDecoration.lineThrough
        : TextDecoration.none;
    return Card(
      child: ListTile(
        leading: SizedBox(
          width: 52,
          child: Text(
            time,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: scheme.onSurface,
              decoration: decoration,
            ),
          ),
        ),
        title: Text(
          customerName,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: scheme.onSurface,
            decoration: decoration,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(
            color: scheme.onSurfaceVariant,
            decoration: decoration,
          ),
        ),
        trailing: Chip(label: Text(bookingStatusLabels[status] ?? status)),
        onTap: () => context.push('/partner/pesanan/${booking['id']}'),
      ),
    );
  }
}
