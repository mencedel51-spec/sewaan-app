// SEWAAN — Beranda pelanggan (scaffold Phase 3; isi penuh Phase 5).
// Alur pesan standar (Phase 1 §9.1): kategori -> layanan -> mitra ->
// alamat + jadwal -> rincian biaya -> bayar -> lacak status.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sewaan/widgets/beranda_category_card.dart';
import 'package:sewaan/widgets/creator_supporter_card.dart';
import 'package:sewaan/widgets/guarantee_banner.dart';
import 'package:go_router/go_router.dart';

import '../../core/app_update.dart';
import '../../core/sewa_label.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/category.dart';
import '../../data/repositories/category_repository.dart';
import 'search_page.dart';
import '../../widgets/loading.dart';
import '../../widgets/sewaan_logo.dart';
import '../../data/models/display_settings.dart';
import '../../data/repositories/display_settings_repository.dart';
import '../../widgets/home_display_banner.dart';
import '../../core/customer_order_notifier.dart';
import '../../core/result.dart';
import '../../data/repositories/booking_repository.dart';
import '../notification/notification_bell.dart';

class CustomerHomePage extends ConsumerStatefulWidget {
  const CustomerHomePage({super.key});
  @override
  ConsumerState<CustomerHomePage> createState() => _CustomerHomePageState();
}

class _CustomerHomePageState extends ConsumerState<CustomerHomePage> {
  late Future<List<Category>> _categories;
  final _displayRepo = DisplaySettingsRepository();
  DisplaySettings _display = DisplaySettings.defaults;
  final _bookingsRepo = BookingRepository();
  Timer? _orderPollTimer;
  final _knownOrderStatuses = <String, String>{};
  bool _orderPollSeeded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) maybeShowAppUpdateNotice(context, isPartner: false);
    });
    _loadDisplay();
    _startOrderUpdatePolling();
    _categories = CategoryRepository().mainCategories().then((r) {
      if (r.isFail) throw Exception(r.message);
      return r.value!;
    });
  }

  @override
  void dispose() {
    _orderPollTimer?.cancel();
    super.dispose();
  }

  void _startOrderUpdatePolling() {
    _orderPollTimer?.cancel();
    _orderPollTimer = Timer.periodic(
      CustomerOrderNotifier.pollInterval,
      (_) => _pollCustomerOrders(),
    );
    unawaited(_pollCustomerOrders());
  }

  Future<void> _pollCustomerOrders() async {
    final result = await _bookingsRepo.myBookingsAsCustomer();
    if (!mounted) return;
    final bookings = switch (result) {
      Ok(:final value) => value,
      Fail() => null,
    };
    if (bookings == null) return;
    final currentStatuses = <String, String>{
      for (final booking in bookings) booking.id: booking.status,
    };
    if (!_orderPollSeeded) {
      _knownOrderStatuses
        ..clear()
        ..addAll(currentStatuses);
      _orderPollSeeded = true;
      return;
    }
    final updates = CustomerOrderNotifier.detectUpdates(
      previousStatuses: _knownOrderStatuses,
      current: bookings.map(
        (booking) =>
            (id: booking.id, status: booking.status, code: booking.bookingCode),
      ),
    );
    _knownOrderStatuses
      ..clear()
      ..addAll(currentStatuses);
    for (final update in updates) {
      await CustomerOrderNotifier.instance.showOrderUpdate(
        status: update.status,
        code: update.code,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${update.title}: ${update.body}')),
      );
    }
    // Phase 28: sampaikan notifikasi kotak masuk (mis. penolakan /
    // konfirmasi pembayaran admin). Gagal di sini tidak boleh
    // mematikan polling.
    await CustomerOrderNotifier.instance.deliverUnreadInbox();
  }

  Future<void> _loadDisplay() async {
    final cached = await _displayRepo.loadCached();
    if (cached != null && mounted) {
      setState(() => _display = cached);
    }
    final fresh = await _displayRepo.fetchFresh();
    if (mounted) {
      setState(() => _display = fresh);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [SewaanLogo(size: 36), SizedBox(width: 8), Text('SEWAAN')],
        ),
        actions: const [
          NotificationBell(route: '/customer/notifikasi'),
        ],
      ),
      body: Column(
        children: [
          // Banner hero Beranda DIHAPUS (perintah Riki 10 Des 17:59 WIB):
          // kotak hijau tua berisi tagline + tombol "Ayu jiihh..,
          // sewa sekarang!" dihapus supaya isi menu di bawahnya naik.
          // Modul Pengaturan Tampilan di Admin tetap ada; pengaturan
          // pengumuman masih dipakai di bawah ini.
          if (_display.hasAnnouncement)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: AnnouncementBar(text: _display.announcement!),
            ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: const GuaranteeBanner(),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: CreatorSupporterCard(),
          ),

          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: HomeSearchBar(),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.report),
                    label: const Text('Pengaduan'),
                    onPressed: () => context.push('/customer/pengaduan'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  // Bantuan (chat in-app dengan admin, 0009_chat.sql). Menggantikan
                  // tombol DARURAT (SIMULASI) di tempat yang sama, di samping Pengaduan.
                  child: FilledButton.icon(
                    onPressed: () => context.push('/customer/chat/bantuan'),
                    icon: const Icon(Icons.support_agent),
                    label: const Text('Bantuan'),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<List<Category>>(
              future: _categories,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const SewaanLoading(message: 'Memuat layanan...');
                }
                if (snapshot.hasError) {
                  return SewaanErrorView(
                    message:
                        'Tidak bisa memuat layanan. Periksa internet Anda.',
                    onRetry: () => setState(() {
                      _categories = CategoryRepository().mainCategories().then((
                        r,
                      ) {
                        if (r.isFail) throw Exception(r.message);
                        return r.value!;
                      });
                    }),
                  );
                }
                final categories = snapshot.data ?? const [];
                if (categories.isEmpty) {
                  return const SewaanEmptyState(
                    icon: Icons.home_repair_service,
                    title: 'Belum ada layanan',
                    subtitle: 'Kategori layanan akan tampil di sini setelah admin mengaturnya.',
                  );
                }
                return GridView.builder(
                  padding: const EdgeInsets.all(16),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 10,
                    // Phase 30: kartu lebih tinggi (0.72) supaya judul
                    // 2 baris + deskripsi 4 baris muat penuh tanpa
                    // terpotong, dengan ruang napas bila font sistem
                    // diperbesar. Dulu 0.85 — terlalu pendek untuk
                    // nama/deskripsi terpanjang (laporan Riki 04:34).
                    childAspectRatio: 0.72,
                  ),
                  // +1: kartu "Sewa Kontrakan" di posisi pertama (Phase 16).
                  // Kontrakan adalah kategori RENTAL pertama, bukan jasa —
                  // tidak ada di tabel categories, jadi kartunya dibuat
                  // langsung di sini, bukan dari database.
                  itemCount: categories.length + 1,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return BerandaCategoryCard(
                        icon: Icons.home,
                        title: 'Sewa Kontrakan',
                        description:
                            'Bayar dulu lewat aplikasi, survei dulu boleh',
                        onTap: () => context.push('/customer/kontrakan'),
                      );
                    }
                    final category = categories[index - 1];
                    return BerandaCategoryCard(
                      icon: Icons.home_repair_service,
                      title: sewaLabel(category.name),
                      description: category.description ?? '',
                      onTap: () =>
                          context.push('/customer/kategori/${category.slug}'),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: 0,
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.home), label: 'Beranda'),
          BottomNavigationBarItem(
            icon: Icon(Icons.receipt_long),
            label: 'Pesanan',
          ),
          BottomNavigationBarItem(icon: Icon(Icons.person), label: 'Profil'),
        ],
        onTap: (index) {
          if (index == 1) {
            context.push('/customer/pesanan');
          } else if (index == 2) {
            context.push('/customer/profil');
          }
        },
      ),
    );
  }
}
