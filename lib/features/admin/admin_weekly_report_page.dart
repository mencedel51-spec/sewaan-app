import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'admin_guard.dart';
import 'admin_service.dart';
import 'weekly_report.dart';

// Admin > Laporan Mingguan: ringkasan mingguan untuk admin — pesanan
// selesai, mitra baru, dan pengaduan masuk pada minggu berjalan
// (Senin–Minggu, WIB), lengkap dengan daftar rincinya. Admin bisa
// melihat minggu lalu dan kembali ke minggu ini.
//
// Data diambil dari tabel yang sudah ada (bookings, partner_profiles,
// complaints) lewat AdminApi, sama seperti modul Laporan di
// admin_reports_page.dart; tidak ada tabel atau kolom baru. Nama
// pelanggan hanya ditampilkan pada pengaduan yang diajukan pelanggan
// itu sendiri, mengikuti pola admin_complaints_page.dart — tanpa
// nomor telepon atau alamat.
//
// Semua teks memakai warna tema (onSurface / onSurfaceVariant),
// tanpa warna hardcode, supaya kontras tetap lolos di mode terang
// dan gelap.
class AdminWeeklyReportPage extends ConsumerStatefulWidget {
  const AdminWeeklyReportPage({super.key});

  @override
  ConsumerState<AdminWeeklyReportPage> createState() =>
      _AdminWeeklyReportPageState();
}

class _AdminWeeklyReportPageState extends ConsumerState<AdminWeeklyReportPage> {
  bool _loading = true;
  String? _error;

  /// 0 = minggu ini, 1 = minggu lalu, dan seterusnya.
  int _weeksAgo = 0;

  List<Map<String, dynamic>> _bookings = [];
  List<Map<String, dynamic>> _partners = [];
  List<Map<String, dynamic>> _complaints = [];

  /// Nama pengguna (id -> nama lengkap atau email); mitra juga
  /// terdaftar di sini lewat user_id, dengan nama usahanya.
  Map<String, String> _names = {};

  /// Nama usaha mitra berdasarkan id partner_profiles.
  Map<String, String> _partnerNamesByProfileId = {};

  /// Nama layanan berdasarkan id partner_services.
  Map<String, String> _partnerServiceNames = {};

  /// Kategori layanan tiap mitra berdasarkan id partner_profiles.
  Map<String, List<String>> _partnerCategories = {};

  WeeklyReportWeek get _week {
    var week = weekContaining(DateTime.now());
    for (var i = 0; i < _weeksAgo; i++) {
      week = week.previous;
    }
    return week;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final bookings = await AdminApi.list('bookings', order: 'created_at');
      final partners = await AdminApi.list(
        'partner_profiles',
        order: 'created_at',
      );
      final complaints = await AdminApi.list('complaints', order: 'created_at');
      final users = await AdminApi.list('users', order: 'created_at');
      final partnerServices = await AdminApi.list(
        'partner_services',
        order: 'created_at',
      );
      final services = await AdminApi.list('services', order: 'created_at');
      final categories = await AdminApi.list('categories', order: 'created_at');
      if (!mounted) return;
      final names = <String, String>{};
      for (final user in users) {
        final id = adminStr(user, 'id');
        final fullName = adminStr(user, 'full_name');
        names[id] = fullName.isEmpty ? adminStr(user, 'email') : fullName;
      }
      final partnerNamesByProfileId = <String, String>{};
      for (final partner in partners) {
        final businessName = adminStr(partner, 'business_name');
        partnerNamesByProfileId[adminStr(partner, 'id')] = businessName;
        names[adminStr(partner, 'user_id')] = businessName;
      }
      final serviceNames = <String, String>{};
      final serviceCategoryIds = <String, String>{};
      for (final service in services) {
        serviceNames[adminStr(service, 'id')] = adminStr(service, 'name');
        serviceCategoryIds[adminStr(service, 'id')] = adminStr(
          service,
          'category_id',
        );
      }
      final categoryNames = <String, String>{};
      for (final category in categories) {
        categoryNames[adminStr(category, 'id')] = adminStr(category, 'name');
      }
      final partnerServiceNames = <String, String>{};
      final partnerCategories = <String, List<String>>{};
      for (final link in partnerServices) {
        final serviceId = adminStr(link, 'service_id');
        final serviceName = serviceNames[serviceId];
        if (serviceName != null && serviceName.isNotEmpty) {
          partnerServiceNames[adminStr(link, 'id')] = serviceName;
        }
        final categoryName = categoryNames[serviceCategoryIds[serviceId] ?? ''];
        final profileId = adminStr(link, 'partner_id');
        if (categoryName != null && categoryName.isNotEmpty) {
          final list = partnerCategories.putIfAbsent(
            profileId,
            () => <String>[],
          );
          if (!list.contains(categoryName)) list.add(categoryName);
        }
      }
      setState(() {
        _bookings = bookings;
        _partners = partners;
        _complaints = complaints;
        _names = names;
        _partnerNamesByProfileId = partnerNamesByProfileId;
        _partnerServiceNames = partnerServiceNames;
        _partnerCategories = partnerCategories;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Gagal memuat laporan mingguan: $e';
        _loading = false;
      });
    }
  }

  String _partnerName(String partnerId) =>
      _partnerNamesByProfileId[partnerId] ?? _names[partnerId] ?? partnerId;

  String _userName(String userId) => _names[userId] ?? userId;

  String _serviceName(String partnerServiceId) =>
      _partnerServiceNames[partnerServiceId] ?? 'Layanan';

  String _partnerCategory(String profileId) {
    final categories = _partnerCategories[profileId];
    if (categories == null || categories.isEmpty) {
      return 'Belum ada layanan';
    }
    return categories.join(', ');
  }

  @override
  Widget build(BuildContext context) {
    if (!isAdminRole(ref)) {
      return const AdminDeniedPage(title: 'Laporan Mingguan');
    }
    final week = _week;
    final data = WeeklyReportData.build(
      week: week,
      bookings: _bookings,
      partners: _partners,
      complaints: _complaints,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Laporan Mingguan')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: _load,
                      child: const Text('Coba lagi'),
                    ),
                  ],
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  weekLabel(week.monday),
                  style: Theme.of(context).textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 4),
                Text(
                  _weeksAgo == 0
                      ? 'Minggu ini (Senin–Minggu, WIB)'
                      : 'Minggu lalu ($_weeksAgo minggu yang lalu)',
                  style: Theme.of(context).textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => setState(() => _weeksAgo++),
                      icon: const Icon(Icons.chevron_left),
                      label: const Text('Minggu lalu'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _weeksAgo == 0
                          ? null
                          : () => setState(() => _weeksAgo = 0),
                      icon: const Icon(Icons.today),
                      label: const Text('Minggu ini'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (data.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'Belum ada data minggu ini. Tidak ada '
                        'pesanan selesai, mitra baru, atau pengaduan '
                        'masuk pada ${weekLabel(week.monday)}. '
                        'Angka di bawah tetap 0.',
                      ),
                    ),
                  ),
                if (data.isEmpty) const SizedBox(height: 16),
                _SummaryTile(
                  icon: Icons.check_circle_outline,
                  label: 'Pesanan selesai',
                  count: data.completedCount,
                ),
                _SummaryTile(
                  icon: Icons.person_add_outlined,
                  label: 'Mitra baru',
                  count: data.newPartnerCount,
                ),
                _SummaryTile(
                  icon: Icons.report_problem_outlined,
                  label: 'Pengaduan masuk',
                  count: data.complaintCount,
                ),
                const SizedBox(height: 16),
                _Section(
                  title: 'Pesanan selesai',
                  emptyText: 'Belum ada pesanan selesai minggu ini.',
                  children: [
                    for (final booking in data.completedBookings)
                      ListTile(
                        title: Text(
                          '${adminStr(booking, 'booking_code')} '
                          '• ${_serviceName(adminStr(booking, 'partner_service_id'))}',
                        ),
                        subtitle: Text(
                          '${_partnerName(adminStr(booking, 'partner_id'))} '
                          '• Selesai ${adminDate(completedInstant(booking)?.toIso8601String())}',
                        ),
                      ),
                  ],
                ),
                _Section(
                  title: 'Mitra baru',
                  emptyText: 'Belum ada mitra baru minggu ini.',
                  children: [
                    for (final partner in data.newPartners)
                      ListTile(
                        title: Text(adminStr(partner, 'business_name')),
                        subtitle: Text(
                          '${_partnerCategory(adminStr(partner, 'id'))} '
                          '• Daftar ${adminDate(adminStr(partner, 'created_at'))}',
                        ),
                      ),
                  ],
                ),
                _Section(
                  title: 'Pengaduan masuk',
                  emptyText: 'Belum ada pengaduan masuk minggu ini.',
                  children: [
                    for (final complaint in data.complaints)
                      ListTile(
                        title: Text(adminStr(complaint, 'category')),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Pelanggan: ${_userName(adminStr(complaint, 'filed_by'))} '
                              '• Status: ${adminStr(complaint, 'status')}',
                            ),
                            Text(
                              adminStr(complaint, 'description'),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Data dihitung Senin–Minggu WIB. Pesanan '
                  'dihitung dari tanggal selesai, mitra baru dari '
                  'tanggal daftar, dan pengaduan dari tanggal masuk.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
    );
  }
}

/// One summary row: label on the left, the week's count on the right.
/// Uses only theme colors, so the count stays readable in light and
/// dark mode.
class _SummaryTile extends StatelessWidget {
  const _SummaryTile({
    required this.icon,
    required this.label,
    required this.count,
  });

  final IconData icon;
  final String label;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: Icon(icon),
        title: Text(label),
        trailing: Text(
          '$count',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
      ),
    );
  }
}

/// A detail section with a heading. When the week has no rows for
/// this section, the count is 0 in the summary above and this text
/// explains it instead of leaving a blank area.
class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.emptyText,
    required this.children,
  });

  final String title;
  final String emptyText;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        if (children.isEmpty)
          Card(child: ListTile(title: Text(emptyText)))
        else
          Card(child: Column(children: children)),
      ],
    );
  }
}
