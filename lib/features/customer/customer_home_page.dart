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
import '../../core/supabase_client.dart';
import '../../core/result.dart';
import '../../data/repositories/booking_repository.dart';
import '../notification/notification_bell.dart';


/// Ikon khas per kategori (Riki 13 Des 2026).
IconData _categoryIcon(String name) {
  final n = name.toLowerCase();
  if (n.contains('kontrakan')) return Icons.key;
  if (n.contains('kebutuhan harian')) return Icons.shopping_basket;
  if (n.contains('rumah tangga')) return Icons.cleaning_services;
  if (n.contains('cleaning')) return Icons.local_car_wash;
  if (n.contains('teknisi') || n.contains('perbaikan')) return Icons.build;
  if (n.contains('otomotif')) return Icons.directions_car;
  if (n.contains('laundry')) return Icons.local_laundry_service;
  if (n.contains('kesehatan') || n.contains('kecantikan')) return Icons.spa;
  if (n.contains('pendidikan') || n.contains('belajar')) {
    return Icons.menu_book;
  }
  if (n.contains('kurir')) return Icons.delivery_dining;
  if (n.contains('makanan') || n.contains('kuliner')) {
    return Icons.restaurant;
  }
  if (n.contains('acara') || n.contains('hiburan')) {
    return Icons.celebration;
  }
  if (n.contains('angkut')) return Icons.local_shipping;
  if (n.contains('pengiriman') || n.contains('kirim')) {
    return Icons.inventory_2;
  }
  if (n.contains('profesional')) return Icons.photo_camera;
  if (n.contains('lainnya')) return Icons.apps;
  if (n.contains('sewa barang') || n.contains('rental')) {
    return Icons.chair;
  }
  if (n.contains('olahraga') || n.contains('silat')) {
    return Icons.sports_martial_arts;
  }
  if (n.contains('hewan')) return Icons.pets;
  if (n.contains('taman') || n.contains('pekarangan')) {
    return Icons.yard;
  }
  if (n.contains('keamanan')) return Icons.shield;
  if (n.contains('desain') || n.contains('kreatif')) {
    return Icons.palette;
  }
  return Icons.apps;
}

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

  /// Kartu Lengkapi Nomor HP hanya tampil bila nomor memang
  /// kosong (K-03); hilang begitu terisi.
  bool _phoneMissing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) maybeShowAppUpdateNotice(context, isPartner: false);
    });
    _loadDisplay();
    _loadPhone();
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

  Future<void> _loadPhone() async {
    final userId = SewaanSupabase.userId;
    if (userId == null) return;
    try {
      final row = await SewaanSupabase.client
          .from('users')
          .select('phone')
          .eq('id', userId)
          .maybeSingle();
      if (!mounted) return;
      final phone = row?['phone'] as String?;
      setState(
        () => _phoneMissing = phone == null || phone.trim().isEmpty,
      );
    } catch (_) {
      // Gagal memeriksa: jangan tampilkan kartu yang mungkin
      // tidak perlu; gerbang nomor HP di checkout tetap menjaga.
    }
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
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: Theme.of(context).brightness == Brightness.dark
                ? const [Color(0xFF0B3D2E), Color(0xFF122019)]
                : const [Color(0xFFDFF5E6), Color(0xFFF7FAF8)],
          ),
        ),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          children: [
            if (_display.hasAnnouncement) ...[
              AnnouncementBar(text: _display.announcement!),
              const SizedBox(height: 8),
            ],
            const HomeSearchBar(),
            const SizedBox(height: 8),
            HomeDisplayBanner(
              settings: _display,
            ),
            const SizedBox(height: 8),
            const CreatorSupporterCard(),
            const SizedBox(height: 12),
            Text(
              'Pilih Layanan',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Card(
              child: ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFF006B4F),
                  child: Icon(
                    Icons.local_laundry_service,
                    color: Colors.white,
                  ),
                ),
                title: const Text('Laundry Antar Jemput'),
                subtitle: const Text(
                  'Dijemput, ditimbang berfoto, diantar kembali bersih.',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/customer/laundry'),
              ),
            ),
            const SizedBox(height: 8),
            FutureBuilder<List<Category>>(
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
                    icon: Icons.apps,
                    title: 'Belum ada layanan',
                    subtitle: 'Kategori layanan akan tampil di sini setelah admin mengaturnya.',
                  );
                }
                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  padding: EdgeInsets.zero,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 10,
                    // Phase 30: kartu lebih tinggi (0.72) supaya judul
                    // 2 baris + deskripsi 4 baris muat penuh tanpa
                    // terpotong, dengan ruang napas bila font sistem
                    // diperbesar. Dulu 0.85 — terlalu pendek untuk
                    // nama/deskripsi terpanjang (laporan Riki 04:34).
                    childAspectRatio: 0.95,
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
                            'Survei dulu gratis, cocok baru bayar',
                        onTap: () => context.push('/customer/kontrakan'),
                      );
                    }
                    final category = categories[index - 1];
                    return BerandaCategoryCard(
                      icon: _categoryIcon(category.name),
                      title: sewaLabel(category.name),
                      description: category.description ?? '',
                      onTap: () =>
                          context.push('/customer/kategori/${Uri.encodeComponent(category.slug)}'),
                    );
                  },
                );
              },
            ),
            const SizedBox(height: 12),
            const GuaranteeBanner(),
            const SizedBox(height: 8),
            Row(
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
                  child: FilledButton.icon(
                    onPressed: () =>
                        context.push('/customer/bagikan-bantuan'),
                    icon: const Icon(Icons.share),
                    label: const Text('Bagikan & Bantuan'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_phoneMissing) ...[
              Card(
                child: ListTile(
                  leading: const Icon(Icons.phone_android),
                  title: const Text('Lengkapi Nomor HP/WhatsApp'),
                  subtitle: const Text(
                    'Nomor wajib agar mitra dan admin bisa '
                    'menghubungi Anda soal pesanan. Tidak '
                    'ditampilkan bebas ke publik.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    await context.push('/customer/profil');
                    if (mounted) _loadPhone();
                  },
                ),
              ),
              const SizedBox(height: 8),
            ],
            OutlinedButton.icon(
              onPressed: () => context.push('/customer/dompet'),
              icon: const Icon(Icons.account_balance_wallet),
              label: const Text('Dompet Saldo'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => context.push('/customer/chat'),
              icon: const Icon(Icons.chat_bubble_outline),
              label: const Text('Chat Mitra'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => context.push('/customer/chat/bantuan'),
              icon: const Icon(Icons.support_agent),
              label: const Text('Chat Bantuan Admin'),
            ),
          ],
        ),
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
