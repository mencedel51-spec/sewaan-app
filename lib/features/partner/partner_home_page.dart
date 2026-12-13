// SEWAAN MITRA - Partner home (dashboard).
//
// Replaces the Phase 5 TODO stub. Shows the partner's verification
// status, today's orders and earnings from the SAME Supabase backend as
// the consumer app. Honest empty states: with 0 orders / 0 services in
// the cloud the dashboard says so instead of inventing data.

import '../../widgets/creator_supporter_card.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/theme.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/app_update.dart';
import '../../core/dnd_access.dart';
import '../../core/notification_permission.dart';
import '../../core/emergency_alert.dart';
import '../../core/money.dart';
import '../../core/partner_notified_orders.dart';
import '../../core/partner_order_notifier.dart';
import '../../core/result.dart';
import '../maps/live_location_service.dart';
import '../notification/notification_bell.dart';
import '../../data/repositories/emergency_alert_repository.dart';
import '../../data/repositories/partner_repository.dart';
import 'emergency_button.dart';
import 'incoming_order_page.dart';
import '../chat/chat_service.dart';
import '../auth/auth_provider.dart';
import '../../data/models/display_settings.dart';
import '../../data/repositories/display_settings_repository.dart';
import '../../widgets/home_display_banner.dart';

class PartnerHomePage extends ConsumerStatefulWidget {
  const PartnerHomePage({super.key});

  @override
  ConsumerState<PartnerHomePage> createState() => _PartnerHomePageState();
}

class _PartnerHomePageState extends ConsumerState<PartnerHomePage>
    with WidgetsBindingObserver {
  final _repo = PartnerRepository();
  final _alertRepo = EmergencyAlertRepository();
  late Future<Result<Map<String, dynamic>?>> _profile;
  Timer? _pollTimer;

  /// Phase 35: peringatan darurat AKTIF milik mitra ini (null bila
  /// tidak ada). Dimuat setelah profil; tombol DARURAT memakai ini
  /// untuk mencegah duplikat tak sengaja.
  EmergencyAlert? _activeAlert;
  bool _emergencyBusy = false;
  bool _cancelBusy = false;

  /// Phase 18: ID pesanan yang sudah dinotifikasi, PERSISTEN
  /// (SharedPreferences). Dulu hanya di memori + seed saat halaman
  /// dibuka menelan semua pesanan pending — pesanan yang masuk saat
  /// aplikasi tutup tidak pernah dibunyikan.
  List<String> _notifiedIds = [];
  bool _notifiedLoaded = false;
  String? _pollPartnerId;
  late Future<Result<List<Map<String, dynamic>>>> _orders;
  final _displayRepo = DisplaySettingsRepository();
  DisplaySettings _display = DisplaySettings.defaults;

  /// Phase 26: status izin "Akses Jangan Ganggu" untuk notifikasi
  /// keras. null = belum dicek. Diperbarui saat halaman dibuka,
  /// saat aplikasi kembali dari Pengaturan sistem, dan saat
  /// pull-to-refresh.
  bool? _dndGranted;
  bool _dndGuideShown = false;

  /// Phase 36: status izin NOTIFIKASI sistem Android (null = belum
  /// dicek). Kartu lama hanya memeriksa DND — padahal tanpa izin ini
  /// notifikasi sistem tidak tampil sama sekali (temuan uji live
  /// 11 Des 2026, pesanan 0013). Diperbarui bersama status DND.
  bool? _notifEnabled;

  /// Phase 36: pesanan baru yang SUDAH otomatis dibuka ke layar
  /// "pesanan masuk" (sekali per pesanan, hanya di memori).
  final Set<String> _autoOpenedIds = {};

  /// Phase 29: jumlah peringatan (bunyi + getar) yang sudah dikirim
  /// per pesanan, HANYA di memori. Dipakai untuk pengingat berkala
  /// gaya ojol: pesanan yang masih pending dan belum direspons
  /// diingatkan ulang tiap polling (30 detik) sampai
  /// [maxNewOrderAlerts] kali, lalu berhenti. Restart aplikasi
  /// mengulang hitungan dari 0 — dapat diterima (pesanan yang masih
  /// pending memang pantas diingatkan lagi saat aplikasi dibuka).
  final Map<String, int> _alertCounts = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) maybeShowAppUpdateNotice(context, isPartner: true);
    });
    WidgetsBinding.instance.addObserver(this);
    // Phase 29: aksi dari notifikasi orderan baru (TERIMA / TOLAK /
    // ketuk badan). Callback plugin hanya menyimpan; halaman ini yang
    // mengeksekusi setelah aplikasi siap (lihat
    // PartnerOrderNotifier.pendingAction).
    PartnerOrderNotifier.instance.pendingAction.addListener(
      _onPendingOrderAction,
    );
    _loadDisplay();
    _loadDndStatus();
    _loadNotificationStatus();
    _profile = _repo.myProfile();
    _orders = _repo.myBookings('__none__');
    _profile.then((result) {
      if (!mounted) return;
      if (result is Ok<Map<String, dynamic>?> && result.value != null) {
        _startPolling(result.value!['id'] as String);
        _loadActiveAlert(result.value!['id'] as String);
      }
    });
  }

  /// Phase 35: muat peringatan darurat aktif milik mitra (best-effort
  /// — gagal tidak boleh merusak Beranda).
  Future<void> _loadActiveAlert(String partnerId) async {
    final result = await _alertRepo.myActiveAlert(partnerId);
    if (!mounted) return;
    if (result is Ok<EmergencyAlert?>) {
      setState(() {
        _activeAlert = result.value;
      });
    }
  }

  /// Phase 35: kirim peringatan darurat.
  /// - Bila sudah ada peringatan aktif -> tawarkan kirim lagi dengan
  ///   lokasi terbaru (bukan duplikat diam-diam).
  /// - Bila belum ada -> dialog konfirmasi dulu (ketukan tak sengaja
  ///   tidak boleh membangunkan admin).
  /// - Lokasi: posisi saat ini dulu; gagal -> posisi terakhir yang
  ///   diketahui; gagal juga -> kirim TANPA lokasi (peringatan tetap
  ///   lebih baik daripada tidak ada) + beri tahu mitra jujur.
  /// - booking_id: pesanan aktif mitra saat itu (bila ada), supaya
  ///   admin bisa melihat lokasi live dari pesanan itu.
  Future<void> _sendEmergency(String partnerId) async {
    if (_emergencyBusy) return;
    final alreadyActive = _activeAlert != null;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Kirim peringatan darurat?'),
        content: Text(
          alreadyActive
              ? 'Peringatan daruratmu sudah aktif sejak '
                  '${emergencyAlertTimeText((_activeAlert!['created_at'] as String?) ?? '')}. '
                  'Admin sudah diberitahu. Kirim lagi dengan lokasi terbaru?'
              : emergencyConfirmText,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Colors.red.shade700,
              foregroundColor: Colors.white,
            ),
            child: Text(alreadyActive ? 'Kirim lagi' : 'Ya, kirim darurat'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() {
      _emergencyBusy = true;
    });
    double? lat;
    double? lng;
    var locationKnown = false;
    try {
      final position = await LiveLocationService().currentPosition();
      lat = position.latitude;
      lng = position.longitude;
      locationKnown = true;
    } on LocationPermissionException {
      // GPS mati / izin ditolak -> coba posisi terakhir.
      try {
        final last = await Geolocator.getLastKnownPosition();
        if (last != null) {
          lat = last.latitude;
          lng = last.longitude;
          locationKnown = true;
        }
      } catch (_) {
        // Tetap kirim tanpa lokasi.
      }
    } catch (_) {
      // Tetap kirim tanpa lokasi.
    }
    String? bookingId;
    try {
      final ordersResult = await _orders;
      if (ordersResult is Ok<List<Map<String, dynamic>>>) {
        for (final b in ordersResult.value) {
          final status = b['status'] as String?;
          if (status == 'accepted' ||
              status == 'on_the_way' ||
              status == 'in_progress') {
            bookingId = b['id'] as String?;
            break;
          }
        }
      }
    } catch (_) {
      // Tanpa booking_id pun peringatan tetap dikirim.
    }
    final result = await _alertRepo.sendAlert(
      partnerId: partnerId,
      bookingId: bookingId,
      lat: lat,
      lng: lng,
    );
    if (!mounted) return;
    setState(() {
      _emergencyBusy = false;
    });
    switch (result) {
      case Ok():
        await _loadActiveAlert(partnerId);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              locationKnown
                  ? 'Peringatan darurat terkirim — admin sudah diberitahu.'
                  : 'Peringatan darurat terkirim, tapi lokasi tidak bisa '
                      'didapat — admin diberitahu tanpa lokasi. Hubungi '
                      'admin lewat chat bila bisa.',
            ),
          ),
        );
      case Fail(:final message):
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
    }
  }

  /// Phase 35: batalkan peringatan darurat aktif milik sendiri
  /// (situasi sudah aman).
  Future<void> _cancelEmergency() async {
    final alertId = _activeAlert?['id'] as String?;
    if (alertId == null || _cancelBusy) return;
    setState(() {
      _cancelBusy = true;
    });
    final result = await _alertRepo.resolveAlert(
      alertId: alertId,
      note: 'Dibatalkan mitra (situasi sudah aman).',
    );
    if (!mounted) return;
    setState(() {
      _cancelBusy = false;
      if (result is Ok) _activeAlert = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result is Ok
              ? 'Peringatan darurat dibatalkan.'
              : (result as Fail).message,
        ),
      ),
    );
  }

  /// Aksi notifikasi masuk -> konsumsi sekali pakai lalu tangani.
  void _onPendingOrderAction() {
    final action = PartnerOrderNotifier.instance.consumePendingAction();
    if (action == null || !mounted) return;
    unawaited(_handleNotificationAction(action));
  }

  /// Tangani aksi dari notifikasi orderan baru.
  /// - TERIMA: coba transisi langsung dari notifikasi. Berhasil ->
  ///   batalkan notifikasi + beri tahu + buka detail. Gagal (mis.
  ///   gate QRIS: pelanggan belum klaim bayar / offline) -> buka
  ///   layar "pesanan masuk" (Phase 31): mitra melihat kartu
  ///   orderan + hitung mundur dan bisa mengetuk TERIMA lagi di
  ///   sana; pesan gagal ditampilkan jujur, bukan sukses palsu.
  /// - TOLAK / ketuk badan: buka layar "pesanan masuk" (Phase 31).
  ///   TOLAK butuh alasan di dialog (Phase 25) yang tidak bisa
  ///   diketik dari notifikasi — dialog itu ada di layar pesanan
  ///   masuk, dan detail lengkap tinggal satu ketukan dari sana.
  Future<void> _handleNotificationAction(PendingOrderAction action) async {
    if (action.kind == OrderActionKind.accept) {
      final result = await _repo.transitionBooking(
        bookingId: action.bookingId,
        toStatus: 'accepted',
      );
      if (!mounted) return;
      if (result.isOk) {
        await PartnerOrderNotifier.instance.cancelNewOrder(action.bookingId);
        _alertCounts.remove(action.bookingId);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Pesanan diterima.')),
        );
        if (!mounted) return;
        context.push('/partner/pesanan/${action.bookingId}');
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.message ?? 'Pesanan gagal diterima.')),
      );
    }
    if (!mounted) return;
    context.push(incomingOrderRoute(action.bookingId));
  }

  Future<void> _loadDndStatus() async {
    final granted = await DndAccess.isGranted();
    final prefs = await SharedPreferences.getInstance();
    final shown = prefs.getBool(DndAccess.guideShownKey) ?? false;
    if (!mounted) return;
    setState(() {
      _dndGranted = granted;
      _dndGuideShown = shown;
    });
  }

  /// Phase 36: status izin notifikasi sistem (lihat _notifEnabled).
  /// null = tidak bisa diperiksa (di test / platform lain) — kartu
  /// menampilkan "belum bisa diperiksa", bukan mengklaim aktif.
  Future<void> _loadNotificationStatus() async {
    final enabled =
        await PartnerOrderNotifier.instance.areNotificationsEnabled();
    if (!mounted) return;
    setState(() {
      _notifEnabled = enabled;
    });
  }

  Future<void> _openNotificationSettings() async {
    await NotificationPermission.openSettings();
  }

  Future<void> _markDndGuideShown() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(DndAccess.guideShownKey, true);
    if (mounted) setState(() => _dndGuideShown = true);
  }

  Future<void> _openDndSettings() async {
    await _markDndGuideShown();
    await DndAccess.openSettings();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Mitra kembali dari Pengaturan sistem setelah memberi / menolak
    // izin — perbarui statusnya supaya yang tampil selalu jujur.
    if (state == AppLifecycleState.resumed) {
      _loadDndStatus();
      _loadNotificationStatus();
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

  Future<void> _reload() async {
    await _loadDisplay();
    await _loadDndStatus();
    await _loadNotificationStatus();
    final profile = await _repo.myProfile();
    setState(() {
      _profile = Future.value(profile);
      if (profile is Ok<Map<String, dynamic>?> && profile.value != null) {
        _orders = _repo.myBookings(profile.value!['id'] as String);
        _startPolling(profile.value!['id'] as String);
        _loadActiveAlert(profile.value!['id'] as String);
      }
    });
  }

  Future<void> _startPolling(String partnerId) async {
    if (_pollPartnerId == partnerId && _pollTimer != null) return;
    _pollTimer?.cancel();
    _pollPartnerId = partnerId;
    // Muat daftar yang sudah dinotifikasi SEBELUM polling pertama:
    // bila polling jalan dengan daftar kosong, semua pesanan pending
    // lama akan dibunyikan ulang.
    // Phase 36: bila memuat daftar GAGAL, jangan diam-diam matikan
    // polling — mulai dengan daftar kosong (semua pending lama akan
    // dibunyikan sekali, itu lebih baik daripada tidak ada peringatan
    // sama sekali) + catat kegagalannya di diagnostik.
    try {
      _notifiedIds = await PartnerNotifiedOrderStore.load();
    } catch (e) {
      _notifiedIds = <String>[];
      PartnerOrderNotifier.instance.recordPoll(
        at: DateTime.now(),
        error: 'Gagal memuat daftar yang sudah dinotifikasi: $e',
      );
    }
    if (!mounted) return;
    _notifiedLoaded = true;
    _pollTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _pollNewOrders(partnerId),
    );
    // Polling pertama langsung saat halaman dibuka (Phase 18): pesanan
    // yang masuk saat aplikasi tutup ikut dibunyikan di sini — bukan
    // ditelan seperti seed dulu.
    unawaited(_pollNewOrders(partnerId));
  }

  Future<void> _pollNewOrders(String partnerId) async {
    final result = await _repo.myBookings(partnerId);
    if (!mounted) return;
    if (partnerId != _pollPartnerId) return;
    if (result is! Ok<List<Map<String, dynamic>>>) {
      // Phase 36: kegagalan polling HARUS terlihat (temuan uji live
      // 11 Des 2026) — sebelumnya polling diam-diam return tanpa
      // peringatan apa pun. Dicatat di diagnostik (kartu di Beranda).
      PartnerOrderNotifier.instance.recordPoll(
        at: DateTime.now(),
        error: result.message ?? 'Gagal memuat pesanan.',
      );
      return;
    }
    // Daftar belum dimuat — jangan bunyikan apa-apa dulu.
    if (!_notifiedLoaded) return;
    final orders = result.value;
    final pendingIds = orders
        .where((b) => b['status'] == 'pending')
        .map((b) => b['id'] as String)
        .toSet();
    final notifiedSet = _notifiedIds.toSet();
    final fresh = freshPendingIds(
      pendingIds: pendingIds,
      notifiedIds: notifiedSet,
    );
    // Phase 36: catat hasil polling ke diagnostik (kartu di Beranda).
    PartnerOrderNotifier.instance.recordPoll(
      at: DateTime.now(),
      pendingCount: pendingIds.length,
      freshCount: fresh.length,
    );
    // Phase 36b (diagnosis 11 Des 2026, pesanan 0017): polling
    // mencatat "8 pending, 4 baru" tapi TIDAK ADA peringatan untuk
    // pesanan sungguhan — padahal tombol tes membuktikan show() +
    // getar sehat. Artinya jalur OTOMATIS berhenti di tengah (antara
    // recordPoll di atas dan loop peringatan di bawah) TANPA JEJAK.
    // Sejak ronde ini SETIAP langkah dibungkus try/catch sendiri:
    // kegagalan satu langkah TIDAK BOLEH mematikan langkah lain, dan
    // kegagalan itu DICATAT (lastPollError) beserta jumlah peringatan
    // yang benar-benar terkirim (lastPollAlerted). Bila fresh > 0
    // tapi alerted = 0, kartu diagnostik menunjukkan di langkah mana
    // berhentinya.
    var alerted = 0;
    String? stepError;
    // Phase 28: sampaikan notifikasi kotak masuk (mis. penolakan /
    // konfirmasi pembayaran admin) — JALAN SELALU, bukan hanya bila
    // ada orderan baru. Gagal di sini tidak boleh mematikan polling.
    try {
      await PartnerOrderNotifier.instance.deliverUnreadInbox();
    } catch (e) {
      stepError ??= 'inbox: $e';
    }
    // Phase 29: batalkan notifikasi orderan yang sudah tidak pending
    // (diterima/ditolak/dibatalkan pihak lain) supaya pengingat
    // ongoing tidak tertinggal; bersihkan juga hitungan ulangnya.
    // Per-ID: satu pembatalan gagal tidak boleh menghentikan yang lain.
    for (final id in staleAlertedIds(
      pendingIds: pendingIds,
      notifiedIds: notifiedSet,
    )) {
      try {
        await PartnerOrderNotifier.instance.cancelNewOrder(id);
      } catch (e) {
        stepError ??= 'batal $id: $e';
        continue;
      }
      _alertCounts.remove(id);
    }
    // Phase 29: pengingat berkala gaya ojol — pesanan yang masih
    // pending dan belum direspons dibunyikan + digetarkan ulang tiap
    // polling (30 detik), maks 10x total (~5 menit). Gagal di satu
    // pesanan tidak boleh menghentikan yang lain.
    for (final id in stillPendingAlertedIds(
      pendingIds: pendingIds,
      notifiedIds: notifiedSet,
    )) {
      final count = _alertCounts[id] ?? 0;
      if (!shouldRepeatAlert(alertCount: count)) continue;
      try {
        final order = orders.firstWhere((b) => b['id'] == id);
        await PartnerOrderNotifier.instance.showNewOrder(
          bookingId: id,
          code: (order['booking_code'] as String?) ?? 'Orderan baru',
          totalLabel: formatRupiah(
            (order['total_price'] as num?)?.toInt() ?? 0,
          ),
        );
      } catch (e) {
        stepError ??= 'ulang $id: $e';
        continue;
      }
      _alertCounts[id] = count + 1;
    }
    if (fresh.isEmpty) {
      // Tidak ada yang baru — tetap catat hasil akhir polling
      // (alerted 0, error langkah bila ada) supaya kartu diagnostik
      // tidak menampilkan angka "baru" dari polling yang jalurnya
      // berhenti di tengah.
      PartnerOrderNotifier.instance.recordPoll(
        at: DateTime.now(),
        pendingCount: pendingIds.length,
        freshCount: 0,
        alertedCount: 0,
        error: stepError,
      );
      return;
    }
    for (final id in fresh) {
      try {
        final order = orders.firstWhere((b) => b['id'] == id);
        await PartnerOrderNotifier.instance.showNewOrder(
          bookingId: id,
          code: (order['booking_code'] as String?) ?? 'Orderan baru',
          totalLabel: formatRupiah(
            (order['total_price'] as num?)?.toInt() ?? 0,
          ),
        );
      } catch (e) {
        stepError ??= 'peringatan $id: $e';
        continue;
      }
      // Peringatan pertama = hitungan 1; pengulangan di atas
      // menghitung dari sini sampai maks 10.
      _alertCounts[id] = 1;
      alerted++;
    }
    // Catat PERSISTEN sebelum refresh UI, supaya restart di tengah
    // jalan tidak membunyikan ulang pesanan yang sama.
    _notifiedIds = mergeNotifiedIds(existing: _notifiedIds, fresh: fresh);
    try {
      await PartnerNotifiedOrderStore.save(_notifiedIds);
    } catch (e) {
      stepError ??= 'simpan: $e';
    }
    // Catat hasil akhir polling: berapa peringatan yang benar-benar
    // terkirim + error langkah bila ada.
    PartnerOrderNotifier.instance.recordPoll(
      at: DateTime.now(),
      pendingCount: pendingIds.length,
      freshCount: fresh.length,
      alertedCount: alerted,
      error: stepError,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Orderan baru masuk: ${fresh.length} pesanan menunggu.'),
      ),
    );
    setState(() {
      _orders = Future.value(result);
    });
    // Phase 36 (temuan uji live 11 Des 2026, pesanan 0013): layar
    // "pesanan masuk" HANYA bisa dibuka dari ketukan notifikasi —
    // bila notifikasi sistem tidak tampil (izin ditolak), mitra
    // tidak mendapat apa-apa walau aplikasi terbuka. Sejak ronde ini,
    // pesanan baru OTOMATIS membuka layar "pesanan masuk" saat
    // terdeteksi polling (sekali per pesanan). Ini jalan masuk
    // dalam aplikasi yang tidak bergantung pada notifikasi sistem.
    final toOpen = fresh.where((id) => !_autoOpenedIds.contains(id));
    if (toOpen.isNotEmpty) {
      final first = toOpen.first;
      _autoOpenedIds.add(first);
      if (mounted) {
        try {
          context.push(incomingOrderRoute(first));
        } catch (e) {
          PartnerOrderNotifier.instance.recordPoll(
            at: DateTime.now(),
            error: 'buka layar $first: $e',
          );
        }
      }
    }
  }

  @override
  void dispose() {
    PartnerOrderNotifier.instance.pendingAction.removeListener(
      _onPendingOrderAction,
    );
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authStateProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('SEWAAN MITRA'),
        actions: [
          const NotificationBell(route: '/partner/notifikasi'),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Muat ulang',
            onPressed: _reload,
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Keluar',
            onPressed: () async {
              await ref.read(authServiceProvider).signOut();
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_display.hasAnnouncement)
              AnnouncementBar(text: _display.announcement!),
            HomeDisplayBanner(
              settings: _display,
              onButtonPressed: () {},
            ),
            const SizedBox(height: 8),
            const CreatorSupporterCard(),
            const SizedBox(height: 12),
            Card(
              child: ListTile(
                leading: const Icon(Icons.local_laundry_service),
                title: const Text('Laundry Antar Jemput'),
                subtitle: const Text(
                  'Tugas mitra laundry + kurir antar jemput.',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/partner/laundry'),
              ),
            ),
            const SizedBox(height: 12),
            if (!auth.isLoggedIn)
              _notice(
                context,
                'Anda belum masuk.',
                'Masuk dulu untuk melihat pesanan dan penghasilan mitra.',
                'Masuk',
                () => context.push('/auth/login'),
              )
            else
              FutureBuilder<Result<Map<String, dynamic>?>>(
                future: _profile,
                builder: (context, snap) {
                  if (snap.connectionState == ConnectionState.waiting) {
                    return const Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  final result = snap.data;
                  if (result is Fail<Map<String, dynamic>?>) {
                    return _notice(
                      context,
                      'Belum bisa memuat profil mitra.',
                      result.message,
                      'Coba lagi',
                      _reload,
                    );
                  }
                  final profile = (result as Ok<Map<String, dynamic>?>?)?.value;
                  if (profile == null) {
                    return _notice(
                      context,
                      'Anda belum terdaftar sebagai mitra.',
                      'Daftar jadi mitra: isi profil dan unggah KTP. '
                          'Status Anda "menunggu verifikasi" sampai admin '
                          'menyetujuinya.',
                      'Daftar jadi Mitra',
                      () => context.push('/partner/daftar'),
                    );
                  }
                  return _dashboard(context, profile);
                },
              ),
          ],
        ),
      ),
    );
  }

  /// Phase 26 + 29 + 36: status jujur notifikasi keras.
  /// Phase 36 MEMPERBAIKI kebohongan kartu lama: kartu lama hanya
  /// memeriksa izin DND dan mengklaim "aktif" — padahal bila izin
  /// NOTIFIKASI sistem Android ditolak, show() diam-diam tidak
  /// menampilkan apa-apa (temuan uji live 11 Des 2026, pesanan
  /// 0013: tidak ada bunyi/getar/kartu). Sejak ronde ini kartu
  /// menampilkan DUA status terpisah:
  ///  - Izin notifikasi sistem ditolak -> kartu peringatan merah
  ///    dengan tombol "Buka Pengaturan" (didahulukan atas DND).
  ///  - Izin notifikasi diizinkan + DND diberikan -> hijau "aktif".
  ///  - Izin notifikasi diizinkan + DND belum -> kartu panduan DND
  ///    (seperti sebelumnya).
  ///  - Belum bisa diperiksa (null) -> kartu netral, bukan klaim aktif.
  Widget _loudNotificationCard() {
    final notif = _notifEnabled;
    final granted = _dndGranted;
    if (notif == false) {
      return Card(
        color: Colors.red.shade50,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Notifikasi sistem mati',
                style: TextStyle(
                  color: SewaanColors.onLight,
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Izin notifikasi SEWAAN MITRA dimatikan di Pengaturan '
                'sistem HP ini — orderan baru TIDAK akan bunyi, '
                'bergetar lewat notifikasi, atau tampil di layar '
                'kunci. Layar "pesanan masuk" tetap terbuka otomatis '
                'saat aplikasi dibuka, tapi peringatan saat aplikasi '
                'tertutup tidak akan datang. Nyalakan izinnya supaya '
                'orderan tidak terlewat.',
                style: TextStyle(color: SewaanColors.onLightSoft),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _openNotificationSettings,
                child: const Text('Buka Pengaturan'),
              ),
            ],
          ),
        ),
      );
    }
    if (granted == null || notif == null) return const SizedBox.shrink();
    if (granted) {
      return Card(
        color: Colors.green.shade50,
        child: const ListTile(
          leading: Icon(Icons.volume_up, color: SewaanColors.emerald),
          title: Text(
            'Notifikasi keras: aktif',
            style: TextStyle(
              color: SewaanColors.onLight,
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: Text(
            'Izin notifikasi + Akses Jangan Ganggu diizinkan. Orderan '
            'baru tetap bunyi + getar walau HP senyap.',
            style: TextStyle(color: SewaanColors.onLightSoft),
          ),
        ),
      );
    }
    if (shouldShowDndGuide(granted: granted, guideShown: _dndGuideShown)) {
      return Card(
        color: Colors.amber.shade50,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Notifikasi keras belum diizinkan',
                style: TextStyle(
                  color: SewaanColors.onLight,
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Supaya orderan baru tetap bunyi dan bergetar walau HP '
                'dalam mode senyap atau Jangan Ganggu, SEWAAN MITRA '
                'memakai suara alarm + getar langsung — keduanya tetap '
                'jalan saat HP senyap. Izin "Akses Jangan Ganggu" di '
                'Pengaturan sistem adalah lapisan tambahan supaya '
                'channel notifikasi juga menembus mode Jangan Ganggu.',
                style: TextStyle(color: SewaanColors.onLightSoft),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  FilledButton(
                    onPressed: _openDndSettings,
                    child: const Text('Buka Pengaturan'),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: _markDndGuideShown,
                    child: const Text('Nanti saja'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }
    return Card(
      color: Colors.amber.shade50,
      child: ListTile(
        leading: const Icon(
          Icons.volume_off,
          color: SewaanColors.pendingOnLight,
        ),
        title: const Text(
          'Notifikasi keras: belum diizinkan',
          style: TextStyle(
            color: SewaanColors.onLight,
            fontWeight: FontWeight.w700,
          ),
        ),
        subtitle: const Text(
          'Bunyi + getar langsung tetap jalan saat HP senyap; izin ini '
          'lapisan tambahan untuk mode Jangan Ganggu.',
          style: TextStyle(color: SewaanColors.onLightSoft),
        ),
        trailing: TextButton(
          onPressed: _openDndSettings,
          child: const Text('Izinkan'),
        ),
      ),
    );
  }

  /// Phase 36: kartu diagnostik peringatan orderan — bisa dibaca
  /// dari HP (temuan uji live 11 Des 2026: tidak ada yang bisa
  /// menjelaskan kenapa 0013 tidak bunyi). Menampilkan polling
  /// terakhir, percobaan peringatan terakhir, dan error init bila ada.
  /// Warna merah hanya bila ada error / peringatan terakhir gagal.
  Widget _diagnosticsCard() {
    return ValueListenableBuilder<AlertDiagnostics>(
      valueListenable: PartnerOrderNotifier.instance.diagnostics,
      builder: (context, diag, _) {
        final hasError =
            diag.initError != null ||
            (diag.lastAlertShowOk == false) ||
            (diag.lastAlertVibrateOk == false);
        final poll = diag.lastPollAt;
        final pollText = poll == null
            ? 'Polling belum pernah jalan.'
            : 'Polling terakhir ${_twoDigits(poll.hour)}:${_twoDigits(poll.minute)}:${_twoDigits(poll.second)} — ${diag.lastPollPending} pending, ${diag.lastPollFresh} baru, peringatan dikirim ${diag.lastPollAlerted}.';
        final alertText =
            diag.lastAlertSummary ??
            'Belum ada percobaan peringatan orderan.';
        return Card(
          color: hasError ? Colors.red.shade50 : Colors.grey.shade50,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Diagnostik notifikasi orderan',
                  style: TextStyle(
                    color: SewaanColors.onLight,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  pollText,
                  style: const TextStyle(color: SewaanColors.onLightSoft),
                ),
                const SizedBox(height: 4),
                Text(
                  'Peringatan terakhir: $alertText',
                  style: const TextStyle(color: SewaanColors.onLightSoft),
                ),
                if (diag.lastAlertError != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Error: ${diag.lastAlertError}',
                    style: const TextStyle(color: SewaanColors.onLightSoft),
                  ),
                ],
                if (diag.lastPollError != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Polling gagal: ${diag.lastPollError}',
                    style: const TextStyle(color: SewaanColors.onLightSoft),
                  ),
                ],
                if (diag.initError != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Init notifier gagal: ${diag.initError}',
                    style: const TextStyle(color: SewaanColors.onLightSoft),
                  ),
                ],
                if (diag.notificationsEnabled == false) ...[
                  const SizedBox(height: 4),
                  const Text(
                    'Izin notifikasi sistem: DITOLAK (lihat kartu di '
                    'atas).',
                    style: TextStyle(color: SewaanColors.onLightSoft),
                  ),
                ],
                const SizedBox(height: 12),
                // Phase 36: tombol Tes Notifikasi — memanggil
                // showTestAlert (bunyi + getar, tanpa membuat pesanan)
                // supaya Riki bisa menguji di HP-nya sendiri. Hasilnya
                // tampil di kartu ini (baris "Peringatan terakhir").
                // Dua varian: DENGAN layar penuh (seperti orderan asli)
                // dan TANPA layar penuh — diagnosis 11 Des 2026: izin
                // "notifikasi layar penuh" di HP Riki MATI, dan ada
                // kemungkinan show() dengan fullScreenIntent justru
                // gagal total di Infinix Android 14 ini. Bila varian
                // tanpa layar penuh tampil tapi yang layar penuh tidak,
                // fullScreenIntent adalah penyebabnya.
                OutlinedButton.icon(
                  onPressed: () =>
                      _runTestAlert(context, fullScreenIntent: true),
                  icon: const Icon(Icons.notifications_active),
                  label: const Text('Tes Notifikasi'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () =>
                      _runTestAlert(context, fullScreenIntent: false),
                  icon: const Icon(Icons.notification_important),
                  label: const Text('Tes (tanpa layar penuh)'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Menjalankan satu varian tes notifikasi lalu melaporkan hasilnya
  /// lewat SnackBar (getar + tampil OK/GAGAL).
  Future<void> _runTestAlert(
    BuildContext context, {
    required bool fullScreenIntent,
  }) async {
    await PartnerOrderNotifier.instance.showTestAlert(
      fullScreenIntent: fullScreenIntent,
    );
    if (!context.mounted) return;
    final d = PartnerOrderNotifier.instance.diagnostics.value;
    final vibrate = d.lastAlertVibrateOk == true
        ? 'getar OK'
        : 'getar GAGAL';
    final shown = d.lastAlertShowOk == true ? 'tampil OK' : 'tampil GAGAL';
    final variant = fullScreenIntent
        ? 'Tes notifikasi (layar penuh)'
        : 'Tes (tanpa layar penuh)';
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('$variant: $vibrate, $shown.')));
  }

  String _twoDigits(int v) => v.toString().padLeft(2, '0');

  Widget _dashboard(BuildContext context, Map<String, dynamic> profile) {
    final status = (profile['verification_status'] as String?) ?? 'pending';
    final rating = (profile['rating_avg'] as num?)?.toDouble() ?? 0;
    final jobs = (profile['total_jobs'] as num?)?.toInt() ?? 0;
    final isOnline = profile['is_online'] == true;
    final statusText = switch (status) {
      'verified' => 'Terverifikasi - Anda bisa menerima pesanan.',
      'rejected' =>
        'Verifikasi ditolak - periksa catatan admin di '
            'halaman Verifikasi.',
      _ =>
        'Menunggu verifikasi - profil dan KTP Anda sedang '
            'diperiksa admin. Layanan dan pesanan aktif setelah disetujui.',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Halo, mitra Sewan! Siap terima pesanan hari ini?',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 4),
        Text('Rating ${rating.toStringAsFixed(1)}  -  $jobs pekerjaan selesai'),
        const SizedBox(height: 12),
        Card(
          color: status == 'verified'
              ? Colors.green.shade50
              : Colors.amber.shade50,
          child: ListTile(
            textColor: SewaanColors.onLight,

            iconColor: status == 'verified'
                ? SewaanColors.emerald
                : SewaanColors.pendingOnLight,

            leading: Icon(
              status == 'verified' ? Icons.verified : Icons.hourglass_top,
            ),
            title: Text(
              'Status: $status',

              style: const TextStyle(
                color: SewaanColors.onLight,
                fontWeight: FontWeight.w700,
              ),
            ),
            subtitle: Text(
              statusText,

              style: const TextStyle(color: SewaanColors.onLightSoft),
            ),
          ),
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          title: const Text('Online - siap menerima pesanan'),
          value: isOnline,
          onChanged: (v) async {
            final r = await _repo.updateProfile(profile['id'] as String, {
              'is_online': v,
            });
            if (!context.mounted) return;
            if (r is Fail<void>) {
              ScaffoldMessenger.of(context)
                  .showSnackBar(SnackBar(content: Text(r.message)));
            } else {
              _reload();
            }
          },
        ),
        const SizedBox(height: 8),
        _loudNotificationCard(),
        const SizedBox(height: 8),
        _diagnosticsCard(),
        const SizedBox(height: 8),
        FutureBuilder<Result<List<Map<String, dynamic>>>>(
          future: _orders,
          builder: (context, snap) {
            var today = 0;
            var earned = 0;
            final rows = snap.data;
            if (rows is Ok<List<Map<String, dynamic>>>) {
              final now = DateTime.now();
              for (final b in rows.value) {
                final created = DateTime.tryParse(
                  (b['created_at'] as String?) ?? '',
                );
                if (created != null &&
                    created.year == now.year &&
                    created.month == now.month &&
                    created.day == now.day) {
                  today++;
                }
                if (b['status'] == 'completed') {
                  earned += (b['partner_amount'] as num?)?.toInt() ?? 0;
                }
              }
            }
            return Row(
              children: [
                Expanded(child: _stat(context, 'Pesanan hari ini', '$today')),
                const SizedBox(width: 12),
                Expanded(
                  child: _stat(
                    context,
                    'Penghasilan (selesai)',
                    formatRupiah(earned),
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        // Phase 35: Tombol Darurat — selalu terlihat di Beranda Mitra.
        // Banner dulu bila sudah ada peringatan aktif.
        if (_activeAlert != null) ...[
          ActiveEmergencyBanner(
            sinceText: emergencyAlertTimeText(
              (_activeAlert!['created_at'] as String?) ?? '',
            ),
            onCancel: _cancelEmergency,
            busy: _cancelBusy,
          ),
          const SizedBox(height: 12),
        ],
        EmergencyButton(
          onPressed: () => _sendEmergency(profile['id'] as String),
          busy: _emergencyBusy,
        ),
        const SizedBox(height: 16),
        // Chat in-app (0009_chat.sql) - mitra membalas chat pelanggan.
        _chatMenu(context),
        _menu(
          context,
          Icons.calendar_today,
          'Jadwal Hari Ini',
          'Pesanan hari ini, urut jam',
          '/partner/jadwal-hari-ini',
        ),
        _menu(
          context,
          Icons.inbox,
          'Pesanan',
          'Terima dan kelola pesanan',
          '/partner/pesanan',
        ),
        _menu(
          context,
          Icons.build,
          'Layanan & Harga',
          'Atur layanan dan harga Anda',
          '/partner/layanan',
        ),
        _menu(
          context,
          Icons.home,
          'Kontrakan Saya',
          'Pasang & kelola listing kontrakan',
          '/partner/kontrakan',
        ),
        _menu(
          context,
          Icons.help_outline,
          'Panduan Mitra Kontrakan',
          'Alur, biaya layanan, dan aturan',
          '/partner/kontrakan/panduan',
        ),
        _menu(
          context,
          Icons.account_balance_wallet,
          'Dompet',
          'Penghasilan, riwayat pesanan, dan pemasukan',
          '/partner/dompet',
        ),
        _menu(
          context,
          Icons.badge,
          'Verifikasi (KTP)',
          'Unggah KTP / foto dan lihat status verifikasi',
          '/partner/verifikasi',
        ),
        _menu(
          context,
          Icons.person,
          'Profil Mitra',
          'Nama, bio, dan area layanan',
          '/partner/profil',
        ),
      ],
    );
  }

  Widget _stat(BuildContext context, String label, String value) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 4),
          Text(value, style: Theme.of(context).textTheme.titleMedium),
        ],
      ),
    ),
  );

  // Chat in-app: daftar percakapan dari pelanggan + badge pesan yang
  // belum dibaca. Dipasang paling atas karena mitra membalas chat dulu
  // (urutan bangun/uji: sisi mitra dulu, lalu sisi konsumen).
  Widget _chatMenu(BuildContext context) {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.chat_bubble_outline),
        title: const Text('Chat'),
        subtitle: const Text('Balas pesan pelanggan'),
        trailing: FutureBuilder<int>(
          future: ChatService.totalUnread(forAdmin: false),
          builder: (context, snap) {
            final unread = snap.data ?? 0;
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (unread > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.error,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '$unread',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onError,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                const Icon(Icons.chevron_right),
              ],
            );
          },
        ),
        onTap: () => context.push('/partner/chat'),
      ),
    );
  }

  Widget _menu(
    BuildContext context,
    IconData icon,
    String title,
    String subtitle,
    String route,
  ) => Card(
    child: ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(route),
    ),
  );

  Widget _notice(
    BuildContext context,
    String title,
    String body,
    String actionLabel,
    VoidCallback onAction,
  ) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(body),
          const SizedBox(height: 12),
          FilledButton(onPressed: onAction, child: Text(actionLabel)),
        ],
      ),
    ),
  );
}
